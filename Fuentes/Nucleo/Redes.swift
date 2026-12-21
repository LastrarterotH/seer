import Foundation
import CoreGraphics

// Los formatos para redes: 9:16 (vertical) y 4:5. La grabación se recorta a la forma del cuadro, lo llena entero y el
// recorte sigue al mouse; los zooms acercan desde ahí. En 9:16 con cámara se puede poner la cámara abajo, a lo ancho, y
// la pantalla arriba (`repartoAbajo`). Lógica pura, con pruebas.

extension ProporcionCuadro {
    /// Las de redes: recortan la grabación a la forma del cuadro.
    var recortaLaGrabacion: Bool { self == .nueveDieciseis || self == .cuatroQuintos }

    /// Alto / ancho del cuadro en las de redes (16/9 en 9:16, 5/4 en 4:5); 9/16 en las demás, que no lo usan.
    var altoPorAncho: Double {
        switch self {
        case .nueveDieciseis: return 16.0 / 9
        case .cuatroQuintos: return 5.0 / 4
        case .dieciseisNovenos, .grabacion: return 9.0 / 16
        }
    }
}

/// Si la cámara va abajo: 9:16, el estilo lo pide y la grabación tiene cámara.
func camaraAbajoAplica(_ e: Estilo, hayCamara: Bool) -> Bool {
    e.proporcion == .nueveDieciseis && e.camaraAbajo && hayCamara
}

/// El tamaño del recorte sin zoom, normalizado a la grabación: lo más grande de la forma del área (ancho / alto,
/// `aspectoArea`) que cabe en la grabación (`aspectoGrabacion`). (1, 1) si tienen la misma forma, que es lo de siempre.
func recorteBase(aspectoArea: Double, aspectoGrabacion: Double) -> CGSize {
    guard aspectoArea.isFinite, aspectoGrabacion.isFinite, aspectoArea > 0, aspectoGrabacion > 0,
          abs(aspectoArea / aspectoGrabacion - 1) > 1e-9 else { return CGSize(width: 1, height: 1) }
    if aspectoArea < aspectoGrabacion { return CGSize(width: aspectoArea / aspectoGrabacion, height: 1) }
    return CGSize(width: 1, height: aspectoGrabacion / aspectoArea)
}

/// Dónde va cada cosa en 9:16 con la cámara abajo, en píxeles del lienzo (origen arriba-izquierda).
struct RepartoAbajo: Equatable {
    /// El área de la grabación.
    var pantalla: CGRect
    /// La cámara, que llena su rect. Oculta queda justo debajo del cuadro: entra y sale deslizándose.
    var camara: CGRect
}

extension RepartoAbajo {
    /// Los dos rects llevados a píxeles enteros hacia afuera.
    var redondeado: RepartoAbajo { RepartoAbajo(pantalla: pantalla.integral, camara: camara.integral) }
}

/// El reparto de una posición de la cámara: oculta, la pantalla llena el cuadro; en una esquina, la pantalla es el cuadrado
/// de arriba y la cámara el resto, abajo; grande, la cámara llena el cuadro (la pantalla queda debajo, entera). Entre una y
/// otra, el borde de arriba de la cámara nunca baja del de abajo de la pantalla: no se asoma el fondo.
func repartoAbajo(_ p: PosicionCamara, lienzo: CGSize) -> RepartoAbajo {
    let w = Double(lienzo.width), h = Double(lienzo.height)
    let corte = min(w, h)
    let entero = CGRect(x: 0, y: 0, width: w, height: h)
    switch p {
    case .oculta: return RepartoAbajo(pantalla: entero, camara: CGRect(x: 0, y: h, width: w, height: h - corte))
    case .esquina: return RepartoAbajo(pantalla: CGRect(x: 0, y: 0, width: w, height: corte),
                                       camara: CGRect(x: 0, y: corte, width: w, height: h - corte))
    case .grande: return RepartoAbajo(pantalla: entero, camara: entero)
    }
}

/// El reparto en `instante`, con las transiciones de los bloques de cámara (`tramoCamara`). Sin bloques, como oculta.
func repartoAbajo(en instante: Instante, bloques: [BloqueCamara], lienzo: CGSize, inicioFinal: (Int) -> Double,
                  finFinal: (Int) -> Double) -> RepartoAbajo {
    guard let tramo = tramoCamara(en: instante, bloques: bloques, inicioFinal: inicioFinal, finFinal: finFinal) else {
        return repartoAbajo(.oculta, lienzo: lienzo)
    }
    let actual = repartoAbajo(bloques[tramo.actual].posicion, lienzo: lienzo)
    guard let a = tramo.anterior else { return actual }
    let antes = repartoAbajo(bloques[a].posicion, lienzo: lienzo)
    return RepartoAbajo(pantalla: mezclaRect(antes.pantalla, actual.pantalla, tramo.mezcla),
                        camara: mezclaRect(antes.camara, actual.camara, tramo.mezcla))
}

/// El área de la grabación del proyecto en el tiempo `t` de la grabación, en píxeles de `lienzo`: la de `areaGrabacion`, o
/// la del reparto con la cámara abajo. Sirve al editor, que no tiene el `Motor` del proyecto entero a mano (la vista previa
/// se arma sin el zoom o la tapa elegida).
func areaDelProyecto(_ proyecto: Proyecto, eventos: Eventos, lienzo: CGSize, en t: Double, mapa: MapaTiempo?) -> CGRect {
    let e = proyecto.estilo.acotado
    let area = areaGrabacion(lienzo: lienzo, estilo: e, puntos: eventos.tamanoPuntos)
    guard camaraAbajoAplica(e, hayCamara: eventos.camaraInicio != nil) else { return area }
    let bloques = proyecto.camara.sorted { $0.inicio < $1.inicio }
    let instante = mapa?.instante(grabacion: t) ?? Instante(grabacion: t, final: t)
    return repartoAbajo(en: instante, bloques: bloques, lienzo: lienzo,
                        inicioFinal: { mapa?.aFinal(bloques[$0].inicio) ?? bloques[$0].inicio },
                        finFinal: { mapa?.aFinal(bloques[$0].fin) ?? bloques[$0].fin }).pantalla
}

/// El recorte sin zoom del proyecto en `t` (ver `recorteBase`): lo que muestra el cuadro de redes ahí, y la forma que toma el
/// recuadro de un zoom. (1, 1) fuera de las proporciones de redes.
func recorteBaseDelProyecto(_ proyecto: Proyecto, eventos: Eventos, en t: Double, mapa: MapaTiempo?) -> CGSize {
    guard proyecto.estilo.proporcion.recortaLaGrabacion else { return CGSize(width: 1, height: 1) }
    let puntos = eventos.tamanoPuntos
    let lienzo = lienzoSalida(proyecto.salida, proporcion: proyecto.estilo.proporcion, grabacion: puntos)
    let area = areaDelProyecto(proyecto, eventos: eventos, lienzo: lienzo, en: t, mapa: mapa)
    guard area.height > 0, puntos.height > 0 else { return CGSize(width: 1, height: 1) }
    return recorteBase(aspectoArea: Double(area.width / area.height), aspectoGrabacion: Double(puntos.width / puntos.height))
}

// MARK: Textos

/// La nota de los ajustes del fondo que no hacen nada en las proporciones de redes.
let textoLlenaElCuadro = L("Llena el cuadro")

/// La ayuda del selector de proporción.
let ayudaProporcion = L("9:16 es vertical, para Reels, TikTok y Shorts; 4:5, para el feed de Instagram. En las dos la grabación llena el cuadro y el recorte sigue al mouse")

/// La ayuda de la fila Cámara en 9:16.
let ayudaCamaraAbajo = L("Abajo: la pantalla arriba y la cámara abajo, a lo ancho. La fila Cámara decide cuándo se ve: oculta, la pantalla llena el cuadro; grande, la cámara llena el cuadro")

/// La ayuda de la fila de un bloque de cámara con la cámara abajo.
let ayudaFilaCamaraAbajo = L("Con la cámara abajo, una esquina la pone abajo y grande llena el cuadro")
