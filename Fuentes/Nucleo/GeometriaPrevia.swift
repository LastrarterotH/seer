import Foundation
import CoreGraphics

// La geometría del recuadro del zoom sobre la vista previa. Lógica pura, con pruebas.

/// La escena de la vista previa: su marco en puntos de la vista y el lienzo del Motor en píxeles. Los orígenes de todos los
/// rects son arriba-izquierda.
struct EscenaPrevia: Equatable {
    var marco: CGRect
    var lienzo: CGSize
    /// La de `Motor.areaContenido`, en píxeles del lienzo.
    var areaContenido: CGRect

    private var escalaX: Double { lienzo.width > 0 ? marco.width / lienzo.width : 0 }
    private var escalaY: Double { lienzo.height > 0 ? marco.height / lienzo.height : 0 }

    /// Un rect en píxeles del lienzo, a puntos de la vista.
    func aVista(lienzo r: CGRect) -> CGRect {
        CGRect(x: marco.minX + r.minX * escalaX, y: marco.minY + r.minY * escalaY,
               width: r.width * escalaX, height: r.height * escalaY)
    }

    /// Un rect normalizado 0…1 en el área de contenido, a puntos de la vista.
    func aVista(contenido r: CGRect) -> CGRect {
        aVista(lienzo: CGRect(x: areaContenido.minX + r.minX * areaContenido.width,
                              y: areaContenido.minY + r.minY * areaContenido.height,
                              width: r.width * areaContenido.width, height: r.height * areaContenido.height))
    }

    /// Un punto de la vista, en píxeles del lienzo (sin limitar).
    func aLienzo(vista p: CGPoint) -> CGPoint {
        guard escalaX > 0, escalaY > 0 else { return .zero }
        return CGPoint(x: (p.x - marco.minX) / escalaX, y: (p.y - marco.minY) / escalaY)
    }

    /// Un punto de la vista, normalizado al área de contenido y sin limitar (puede salir de 0…1).
    func aContenido(vista p: CGPoint) -> CGPoint {
        guard escalaX > 0, escalaY > 0, areaContenido.width > 0, areaContenido.height > 0 else { return CGPoint(x: 0.5, y: 0.5) }
        let lx = (p.x - marco.minX) / escalaX, ly = (p.y - marco.minY) / escalaY
        return CGPoint(x: (lx - areaContenido.minX) / areaContenido.width, y: (ly - areaContenido.minY) / areaContenido.height)
    }
}

/// El rect del zoom a nivel pleno: lado 1/nivel, centrado en `objetivo` y metido en [0, 1]. Es el que el Motor muestra
/// en medio de un bloque.
func rectZoomPleno(nivel: Double, objetivo: CGPoint) -> CGRect {
    let lado = 1 / max(nivel, 1)
    let x = min(max(objetivo.x - lado / 2, 0), 1 - lado)
    let y = min(max(objetivo.y - lado / 2, 0), 1 - lado)
    return CGRect(x: x, y: y, width: lado, height: lado)
}

/// El centro tras arrastrar el recuadro, limitado a [lado/2, 1 − lado/2] para que el rect quepa.
func centroArrastrado(_ centro: CGPoint, delta: CGPoint, nivel: Double) -> CGPoint {
    let medio = 0.5 / max(nivel, 1)
    return CGPoint(x: min(max(centro.x + delta.x, medio), 1 - medio), y: min(max(centro.y + delta.y, medio), 1 - medio))
}

/// Estirar desde una esquina: 0,5 / max(|e.x − c.x|, |e.y − c.y|), en 1,1…4, al décimo.
func nivelPorEsquina(centro: CGPoint, esquina: CGPoint) -> Double {
    let medio = max(abs(esquina.x - centro.x), abs(esquina.y - centro.y))
    guard medio > 0 else { return Proyecto.nivelZoomMaximo }
    let n = min(max(0.5 / medio, Proyecto.nivelZoomMinimo), Proyecto.nivelZoomMaximo)
    return (n * 10).rounded() / 10
}

/// Lo que dice la pastilla del recuadro: el nivel y el modo, con los textos de siempre.
func rotuloRecuadro(_ z: BloqueZoom) -> (nivel: String, modo: String) { (formatoNivel(z.nivel), nombreModo(z.modo)) }

// MARK: La cámara arrastrable

/// Decisión 8: el centro (normalizado al lienzo) en el tercio central de los dos ejes deja la cámara grande; si no, va a la
/// esquina de su cuadrante (x ≥ 0,5 derecha, y ≥ 0,5 inferior; fuera del lienzo cuenta igual).
func posicionAlSoltar(_ centro: CGPoint) -> PosicionCamara {
    let tercio = 1.0 / 3...2.0 / 3
    if tercio.contains(centro.x) && tercio.contains(centro.y) { return .grande }
    switch (centro.x >= 0.5, centro.y >= 0.5) {
    case (false, false): return .esquina(.superiorIzquierda)
    case (true, false): return .esquina(.superiorDerecha)
    case (false, true): return .esquina(.inferiorIzquierda)
    case (true, true): return .esquina(.inferiorDerecha)
    }
}

/// El bloque que cambia el arrastre (diseño 3.2): el elegido si es de cámara; si no, el que contiene el cabezal.
func bloqueCamaraParaArrastre(seleccion: Seleccion?, cabezal: Double, camara: [BloqueCamara]) -> Int? {
    if case .camara(let i)? = seleccion, camara.indices.contains(i) { return i }
    return camara.firstIndex { $0.inicio <= cabezal && cabezal < $0.fin }
}

/// El punto (píxeles del lienzo) toca la cámara: dentro del rect (en `.circulo`, dentro de la elipse inscrita) y con
/// opacidad mayor que 0,5.
func tocaCamara(_ p: CGPoint, disposicion d: Disposicion, forma: FormaCamara) -> Bool {
    guard d.opacidad > 0.5, d.rect.width > 0, d.rect.height > 0 else { return false }
    switch forma {
    case .redondeado, .cuadrado: return d.rect.contains(p)
    case .circulo:
        let nx = (p.x - d.rect.midX) / (d.rect.width / 2), ny = (p.y - d.rect.midY) / (d.rect.height / 2)
        return nx * nx + ny * ny <= 1
    }
}

/// El tamaño de la cámara en una esquina (el de la silueta del arrastre), el mismo que dibuja el Motor.
func tamanoCamaraEsquina(estilo: EstiloCamara, lienzo: CGSize) -> CGSize {
    disposicionCamara(en: 0.5, bloques: [BloqueCamara(inicio: 0, fin: 1, posicion: .esquina(.superiorIzquierda))],
                      estilo: estilo, lienzo: lienzo).rect.size
}
