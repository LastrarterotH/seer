import CoreGraphics

// Geometría del selector de zona y de su marco. Todo en coordenadas de AppKit
// (origen abajo a la izquierda), en puntos. Sin pantalla: se prueba en el núcleo.

/// Proporción de la zona. `.libre` no restringe nada.
enum Proporcion: CaseIterable, Equatable {
    case libre, r16x9, r1x1, r9x16

    /// Alto dividido por ancho; nil si es libre.
    var razon: Double? {
        switch self {
        case .libre: return nil
        case .r16x9: return 9.0 / 16.0
        case .r1x1: return 1
        case .r9x16: return 16.0 / 9.0
        }
    }

    var texto: String {
        switch self {
        case .libre: return L("Libre")
        case .r16x9: return "16:9"
        case .r1x1: return "1:1"
        case .r9x16: return "9:16"
        }
    }

    /// La proporción que ya tiene la zona (con un uno por ciento de margen); si no es ninguna, `.libre`.
    static func detectada(en r: CGRect) -> Proporcion {
        guard r.width > 0, r.height > 0 else { return .libre }
        let k = r.height / r.width
        return allCases.first { p in p.razon.map { abs($0 - k) / $0 < 0.01 } ?? false } ?? .libre
    }
}

enum Tirador: CaseIterable {
    case arribaIzq, arriba, arribaDer, derecha, abajoDer, abajo, abajoIzq, izquierda

    /// -1 izquierda, 0 centro, 1 derecha.
    fileprivate var horizontal: Int {
        switch self {
        case .arribaIzq, .abajoIzq, .izquierda: return -1
        case .arribaDer, .abajoDer, .derecha: return 1
        case .arriba, .abajo: return 0
        }
    }
    /// -1 abajo, 0 centro, 1 arriba.
    fileprivate var vertical: Int {
        switch self {
        case .arribaIzq, .arribaDer, .arriba: return 1
        case .abajoIzq, .abajoDer, .abajo: return -1
        case .derecha, .izquierda: return 0
        }
    }

    /// Dónde está el tirador sobre la zona.
    func punto(en r: CGRect) -> CGPoint {
        CGPoint(x: horizontal < 0 ? r.minX : horizontal > 0 ? r.maxX : r.midX,
                y: vertical < 0 ? r.minY : vertical > 0 ? r.maxY : r.midY)
    }
}

let ladoMinimoZona: Double = 64

private func entre(_ v: Double, _ a: Double, _ b: Double) -> Double { min(max(v, a), b) }

/// Desplaza la zona; siempre queda entera dentro del límite.
func mover(_ r: CGRect, por d: CGVector, dentro: CGRect) -> CGRect {
    let l = dentro.standardized
    let x = entre(r.minX + d.dx, l.minX, max(l.minX, l.maxX - r.width))
    let y = entre(r.minY + d.dy, l.minY, max(l.minY, l.maxY - r.height))
    return CGRect(x: x, y: y, width: r.width, height: r.height)
}

/// El lado o la esquina opuesta queda fija. Si el puntero cruza el lado fijo, la zona se invierte.
/// Con proporción, el alto sigue al ancho (con un tirador de arriba o abajo, el ancho sigue al alto, centrado).
func redimensionar(_ r: CGRect, tirador: Tirador, a p: CGPoint, proporcion: Proporcion, dentro: CGRect) -> CGRect {
    let l = dentro.standardized
    let q = CGPoint(x: entre(p.x, l.minX, l.maxX), y: entre(p.y, l.minY, l.maxY))
    let hx = tirador.horizontal, hy = tirador.vertical
    // El borde que no se mueve: el opuesto al tirador.
    let fijoX = hx > 0 ? r.minX : r.maxX
    let fijoY = hy > 0 ? r.minY : r.maxY

    guard let k = proporcion.razon else {
        let (x0, x1) = hx == 0 ? (r.minX, r.maxX) : (min(fijoX, q.x), max(fijoX, q.x))
        let (y0, y1) = hy == 0 ? (r.minY, r.maxY) : (min(fijoY, q.y), max(fijoY, q.y))
        return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    if hx != 0 && hy != 0 {
        let sx: Double = q.x >= fijoX ? 1 : -1
        let sy: Double = hy > 0 ? 1 : -1
        let disponibleX = sx > 0 ? l.maxX - fijoX : fijoX - l.minX
        let disponibleY = sy > 0 ? l.maxY - fijoY : fijoY - l.minY
        let ancho = max(0, min(abs(q.x - fijoX), disponibleX, disponibleY / k))
        let alto = ancho * k
        return CGRect(x: sx > 0 ? fijoX : fijoX - ancho, y: sy > 0 ? fijoY : fijoY - alto, width: ancho, height: alto)
    }
    if hx != 0 {
        // Lado izquierdo o derecho: el alto sigue al ancho, centrado en vertical.
        let sx: Double = q.x >= fijoX ? 1 : -1
        let disponibleX = sx > 0 ? l.maxX - fijoX : fijoX - l.minX
        let disponibleY = 2 * min(r.midY - l.minY, l.maxY - r.midY)
        let ancho = max(0, min(abs(q.x - fijoX), disponibleX, disponibleY / k))
        let alto = ancho * k
        return CGRect(x: sx > 0 ? fijoX : fijoX - ancho, y: r.midY - alto / 2, width: ancho, height: alto)
    }
    // Lado de arriba o de abajo: el ancho sigue al alto, centrado en horizontal.
    let sy: Double = q.y >= fijoY ? 1 : -1
    let disponibleY = sy > 0 ? l.maxY - fijoY : fijoY - l.minY
    let disponibleX = 2 * min(r.midX - l.minX, l.maxX - r.midX)
    let alto = max(0, min(abs(q.y - fijoY), disponibleY, disponibleX * k))
    let ancho = alto / k
    return CGRect(x: r.midX - ancho / 2, y: sy > 0 ? fijoY : fijoY - alto, width: ancho, height: alto)
}

/// Conserva el centro y el ancho; si se sale, se desplaza adentro; si aun así no cabe, se achica con la proporción.
func aplicarProporcion(_ r: CGRect, _ p: Proporcion, dentro: CGRect) -> CGRect {
    guard let k = p.razon, r.width > 0 else { return r }
    let l = dentro.standardized
    var ancho = r.width, alto = r.width * k
    if ancho > l.width || alto > l.height {
        let f = min(l.width / ancho, l.height / alto)
        ancho *= f; alto *= f
    }
    let x = entre(r.midX - ancho / 2, l.minX, l.maxX - ancho)
    let y = entre(r.midY - alto / 2, l.minY, l.maxY - alto)
    return CGRect(x: x, y: y, width: ancho, height: alto)
}

/// Ancho o alto de menos de 64 pt: no se puede confirmar.
func esMuyChica(_ r: CGRect) -> Bool { r.width < ladoMinimoZona || r.height < ladoMinimoZona }

/// Separación entre la zona y el trazo del marco.
let separacionMarco: Double = 4

/// Trazos del marco (lados finos de `grosor` y esquinas en L de `largoEsquina`, el doble de gruesas),
/// a 4 pt por fuera de la zona: el borde de adentro de cada trazo queda a 4 pt, así que nada cae sobre
/// lo que se graba. Sin el lado que está a menos de 4 pt del borde de la pantalla, y todo recortado a la pantalla.
func trazosMarco(zona: CGRect, pantalla: CGRect, grosor: Double, largoEsquina: Double) -> [CGRect] {
    let z = zona.standardized, p = pantalla.standardized
    let g = separacionMarco
    let izquierdo = z.minX - p.minX >= g, derecho = p.maxX - z.maxX >= g
    let inferior = z.minY - p.minY >= g, superior = p.maxY - z.maxY >= g
    let r = z.insetBy(dx: -g, dy: -g)
    let c = grosor * 2
    var trazos: [CGRect] = []

    if superior { trazos.append(CGRect(x: r.minX, y: r.maxY, width: r.width, height: grosor)) }
    if inferior { trazos.append(CGRect(x: r.minX, y: r.minY - grosor, width: r.width, height: grosor)) }
    if izquierdo { trazos.append(CGRect(x: r.minX - grosor, y: r.minY, width: grosor, height: r.height)) }
    if derecho { trazos.append(CGRect(x: r.maxX, y: r.minY, width: grosor, height: r.height)) }

    for (sx, ladoX) in [(-1.0, izquierdo), (1.0, derecho)] {
        for (sy, ladoY) in [(-1.0, inferior), (1.0, superior)] {
            let cx = sx < 0 ? r.minX : r.maxX, cy = sy < 0 ? r.minY : r.maxY
            if ladoY {   // brazo horizontal, sobre el lado de arriba o de abajo
                let x = sx < 0 ? cx - c : cx + c - largoEsquina
                trazos.append(CGRect(x: x, y: sy > 0 ? cy : cy - c, width: largoEsquina, height: c))
            }
            if ladoX {   // brazo vertical, sin repetir el cuadrado de la esquina
                let largo = max(0, largoEsquina - c)
                trazos.append(CGRect(x: sx < 0 ? cx - c : cx, y: sy > 0 ? cy - largo : cy, width: c, height: largo))
            }
        }
    }
    return trazos.map { $0.intersection(p) }.filter { !$0.isNull && $0.width > 0 && $0.height > 0 }
}

/// Dónde va la etiqueta "● Zona …": arriba a la izquierda por fuera de la zona; si no cabe, abajo por fuera;
/// si tampoco cabe, adentro arriba a la izquierda.
func ubicacionEtiqueta(zona: CGRect, pantalla: CGRect, tamano: CGSize) -> CGRect {
    let z = zona.standardized, p = pantalla.standardized
    let x = min(max(z.minX - 7, p.minX), max(p.minX, p.maxX - tamano.width))
    let arriba = CGRect(x: x, y: z.maxY + 11, width: tamano.width, height: tamano.height)
    if arriba.maxY <= p.maxY { return arriba }
    let abajo = CGRect(x: x, y: z.minY - 11 - tamano.height, width: tamano.width, height: tamano.height)
    if abajo.minY >= p.minY { return abajo }
    return CGRect(x: z.minX + 8, y: z.maxY - 8 - tamano.height, width: tamano.width, height: tamano.height)
}

/// Cuál de las pantallas lleva los controles del selector (medida, tiradores y barra de proporciones): la que
/// contiene el centro de la zona. Si ninguna lo contiene, la primera; nil si no hay pantallas.
func pantallaConControles(zona: CGRect, pantallas: [CGRect]) -> Int? {
    guard !pantallas.isEmpty else { return nil }
    let c = CGPoint(x: zona.midX, y: zona.midY)
    return pantallas.firstIndex { $0.contains(c) } ?? 0
}

/// Alguna pantalla contiene el centro de la zona.
func zonaCabe(_ zona: CGRect, pantallas: [CGRect]) -> Bool {
    let c = CGPoint(x: zona.midX, y: zona.midY)
    return pantallas.contains { $0.contains(c) }
}

/// Cómo se ve el marco en el instante `t` (segundos desde que apareció).
/// `escala` es el pulso al empezar a grabar; `visible` es falso cuando el parpadeo ya terminó.
/// Con "Reducir movimiento" no hay pulso y el parpadeo queda fijo hasta terminar.
func animacionMarco(modo: ModoMarcoGeometria, t: Double, sinMovimiento: Bool) -> (alfa: Double, escala: Double, visible: Bool) {
    switch modo {
    case .cuenta: return (1, 1, true)
    case .grabando:
        if sinMovimiento || t >= duracionPulsoMarco { return (1, 1, true) }
        let p = max(0, t / duracionPulsoMarco)
        let suave = 1 - (1 - p) * (1 - p)                     // salida suave
        return (min(1, p / 0.35), 1.035 - 0.035 * suave, true)
    case .parpadeo:
        if t >= duracionParpadeoMarco { return (1, 1, false) }
        if sinMovimiento { return (1, 1, true) }
        // Dos parpadeos en 2 s: cada segundo, 0,6 s encendido y 0,4 s apagado.
        let fase = t.truncatingRemainder(dividingBy: 1)
        return (1, 1, fase < 0.6)
    }
}

/// Lo que `animacionMarco` necesita saber del modo (el tipo de la interfaz vive en `Fuentes/App`).
enum ModoMarcoGeometria { case cuenta, grabando, parpadeo }
let duracionPulsoMarco = 0.6
let duracionParpadeoMarco = 2.0
