import Foundation
import CoreGraphics

/// Cúbica de entrada y salida: x<0.5 ? 4x³ : 1 − (−2x+2)³/2. Limita x a 0…1.
func suave(_ x: Double) -> Double {
    let x = min(max(x, 0), 1)
    return x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
}

/// Los clics que pueden crear un zoom automático: los que cayeron dentro de lo grabado. Uno fuera (otra ventana, otro
/// monitor, la barra de menús al parar) acercaría el video a un borde donde no pasa nada. En pantalla completa la barra
/// de menús sí es parte del cuadro: ahí se saca el último clic si cae en ella justo antes del final, que es el de abrir el
/// panel para parar.
func clicsParaZoom(_ e: Eventos) -> [Clic] {
    let area = e.tamanoPuntos
    var clics = e.clics.filter { $0.x >= 0 && $0.y >= 0 && $0.x <= area.width && $0.y <= area.height }
    let altoBarraDeMenus = 40.0, segundosParaParar = 5.0
    if e.fuente == "pantalla", let i = clics.lastIndex(where: { $0.boton == .izquierdo && $0.baja }),
       clics[i].y < altoBarraDeMenus, e.duracion - clics[i].t < segundosParaParar {
        clics.remove(at: i)
    }
    return clics
}

/// Bloques de zoom automáticos a partir de los clics izquierdos que bajan. Se le pasan los de `clicsParaZoom`; solo la
/// migración de la versión 1 usa todos, para reconocer los zooms que se crearon así.
func zoomsAutomaticos(clics: [Clic], duracion: Double) -> [BloqueZoom] {
    let ts = clics.filter { $0.boton == .izquierdo && $0.baja }.map(\.t).sorted()
    guard !ts.isEmpty else { return [] }

    // Agrupar clics a 3,0 s o menos del anterior.
    var grupos: [(Double, Double)] = []
    var primero = ts[0], ultimo = ts[0]
    for t in ts.dropFirst() {
        if t - ultimo <= 3.0 { ultimo = t } else { grupos.append((primero, ultimo)); primero = t; ultimo = t }
    }
    grupos.append((primero, ultimo))

    var bloques: [BloqueZoom] = []
    for (p, u) in grupos {
        var inicio = max(0, p - 0.6)
        var fin = min(duracion, u + 2.0)
        if fin - inicio < 1.5 {
            fin = inicio + 1.5
            if fin > duracion { fin = duracion; inicio = max(0, fin - 1.5) }
        }
        // Unir con el anterior si empieza menos de 1,0 s después de su fin.
        if let ant = bloques.last, inicio - ant.fin < 1.0 {
            bloques[bloques.count - 1].fin = max(ant.fin, fin)
        } else {
            bloques.append(BloqueZoom(inicio: inicio, fin: fin, nivel: 2, modo: .sigueMouse))
        }
    }
    return bloques
}

/// La pista del mouse que sigue el zoom; el Motor y el editor la arman con esto y no por su cuenta. Corta en seco en los
/// empalmes de las pausas: el zoom no viaja entre dos lugares sin relación.
func pistaDeZoom(_ e: Eventos) -> PistaMouse { suavizar(e.muestras, frecuencia: 1.0, empalmes: e.empalmes ?? []) }

/// Decisión 6: la posición de la pista a mitad del bloque, normalizada al área y limitada a [0, 1]. Sin muestras o sin
/// área, el centro.
func centroAlFijar(_ z: BloqueZoom, pista: PistaMouse, area: CGSize) -> CGPoint {
    guard !pista.muestras.isEmpty, area.width > 0, area.height > 0 else { return CGPoint(x: 0.5, y: 0.5) }
    let p = pista.posicion(en: (z.inicio + z.fin) / 2)
    return CGPoint(x: min(max(p.x / area.width, 0), 1), y: min(max(p.y / area.height, 0), 1))
}

/// Calcula el rectángulo visible (normalizado 0…1, origen arriba-izquierda) en cada instante.
/// El contenido (qué bloque está activo, hacia dónde mira el zoom) sigue el tiempo de la grabación;
/// las transiciones duran lo mismo en el video final a cualquier velocidad (`Instante.final`).
/// Cada llamada a `rect(en:)` es O(log n): los bloques se ordenan una vez al crear el encuadre.
struct Encuadre {
    private let zooms: [BloqueZoom]
    private let iniciosFinal: [Double]  // aFinal(inicio) de cada bloque, calculado una vez
    private let finesFinal: [Double]    // aFinal(fin)
    private let finMaximo: [Double]     // máximo de `fin` de zooms[0...i], para bloques superpuestos
    private let pista: PistaMouse
    private let area: CGSize
    private let mapa: MapaTiempo?       // nil: identidad

    init(zooms: [BloqueZoom], pistaCamara: PistaMouse, tamanoPuntos: CGSize, mapa: MapaTiempo? = nil) {
        let orden = zooms.sorted { $0.inicio < $1.inicio }
        self.zooms = orden
        var m = -Double.infinity
        self.finMaximo = orden.map { m = max(m, $0.fin); return m }
        self.iniciosFinal = orden.map { mapa?.aFinal($0.inicio) ?? $0.inicio }
        self.finesFinal = orden.map { mapa?.aFinal($0.fin) ?? $0.fin }
        self.pista = pistaCamara
        self.area = tamanoPuntos
        self.mapa = mapa
    }

    /// Índice del bloque que contiene a t; si hay varios, el de inicio más tardío.
    private func bloque(en t: Double) -> Int? {
        var bajo = 0, alto = zooms.count          // primer índice con inicio > t
        while bajo < alto {
            let medio = (bajo + alto) / 2
            if zooms[medio].inicio <= t { bajo = medio + 1 } else { alto = medio }
        }
        var i = bajo - 1
        while i >= 0 && finMaximo[i] >= t {
            if zooms[i].fin >= t { return i }
            i -= 1
        }
        return nil
    }

    func rect(en t: Double) -> CGRect {
        rect(en: mapa?.instante(grabacion: t) ?? Instante(grabacion: t, final: t))
    }

    /// `base` es el recorte sin zoom (`recorteBase`): (1, 1) muestra la grabación entera, como siempre. Más chico (las
    /// proporciones de redes), el recorte tiene esa forma, sigue a la pista del mouse aunque no haya zoom, y un zoom de
    /// nivel n lo achica n veces yendo de la posición del mouse a la suya.
    func rect(en instante: Instante, base: CGSize) -> CGRect {
        guard base.width < 1 - 1e-12 || base.height < 1 - 1e-12 else { return rect(en: instante) }
        let t = instante.grabacion
        let raton: CGPoint
        if pista.muestras.isEmpty || area.width <= 0 || area.height <= 0 {
            raton = CGPoint(x: 0.5, y: 0.5)
        } else {
            let p = pista.posicion(en: t)
            raton = CGPoint(x: p.x / area.width, y: p.y / area.height)
        }
        var escala = 1.0, e = 0.0, objetivo = raton
        if let i = bloque(en: t) {
            let z = zooms[i]
            let fi = iniciosFinal[i], ff = finesFinal[i]
            let trans = min(z.transicion, (ff - fi) / 2)
            let entrada = trans > 0 ? suave((instante.final - fi) / trans) : 1
            let salida = trans > 0 ? suave((ff - instante.final) / trans) : 1
            e = min(entrada, salida)
            escala = 1 + (z.nivel - 1) * e
            if case .fijo(let c) = z.modo { objetivo = c }
        }
        let w = base.width / escala, h = base.height / escala
        let cx = raton.x + (objetivo.x - raton.x) * e
        let cy = raton.y + (objetivo.y - raton.y) * e
        let x = min(max(cx - w / 2, 0), 1 - w)
        let y = min(max(cy - h / 2, 0), 1 - h)
        return CGRect(x: x, y: y, width: w, height: h)
    }

    func rect(en instante: Instante) -> CGRect {
        let t = instante.grabacion
        guard let i = bloque(en: t) else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        let z = zooms[i]
        let fi = iniciosFinal[i], ff = finesFinal[i]
        let trans = min(z.transicion, (ff - fi) / 2)
        let entrada = trans > 0 ? suave((instante.final - fi) / trans) : 1
        let salida = trans > 0 ? suave((ff - instante.final) / trans) : 1
        let e = min(entrada, salida)
        let escala = 1 + (z.nivel - 1) * e
        let lado = 1 / escala

        let objetivo: CGPoint
        switch z.modo {
        case .fijo(let c): objetivo = c
        case .sigueMouse:
            let p = pista.posicion(en: t)
            objetivo = CGPoint(x: p.x / area.width, y: p.y / area.height)
        }
        let cx = 0.5 + (objetivo.x - 0.5) * e
        let cy = 0.5 + (objetivo.y - 0.5) * e
        let x = min(max(cx - lado / 2, 0), 1 - lado)
        let y = min(max(cy - lado / 2, 0), 1 - lado)
        return CGRect(x: x, y: y, width: lado, height: lado)
    }
}

extension Proyecto {
    static func inicial(eventos: Eventos, estilo: Estilo = .porDefecto) -> Proyecto {
        var bloques: [BloqueCamara] = []
        if let ci = eventos.camaraInicio {
            let desfase = max(0, ci - eventos.pantallaInicio)
            if desfase + 0.5 >= eventos.duracion {
                bloques = [BloqueCamara(inicio: 0, fin: eventos.duracion, posicion: .oculta)]
            } else {
                bloques = [BloqueCamara(inicio: 0, fin: desfase + 0.5, posicion: .oculta),
                           BloqueCamara(inicio: desfase + 0.5, fin: eventos.duracion, posicion: .esquina(.inferiorDerecha))]
            }
        }
        let automaticos = estilo.zoomAutomatico
            ? zoomsAutomaticos(clics: clicsParaZoom(eventos), duracion: eventos.duracion).map { z -> BloqueZoom in
                var z = z; z.origen = .automatico; return z }
            : []
        return Proyecto(
            estilo: estilo,
            contenido: [Pedazo(inicio: 0, fin: eventos.duracion)],
            zooms: automaticos,
            zoomAutomatico: estilo.zoomAutomatico,
            camara: bloques,
            salida: Salida())
    }
}
