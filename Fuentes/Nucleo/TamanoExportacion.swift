import CoreGraphics
import Foundation

// El tamaño del video al exportar: la opción "Original" y el aviso cuando el video agranda la grabación (por ejemplo, una
// ventana grabada en un monitor externo sin Retina exportada a 1440p: el texto se ve blando).

/// El área que ocupa la grabación dentro del lienzo, en píxeles del lienzo con origen arriba a la izquierda: el aspecto de
/// la grabación dentro del lienzo menos el margen, centrada. En 16:9 el margen es `margen * alto` por los cuatro lados;
/// con "Como la grabación" es el lienzo escalado por (1 - 2·margen): el Tamaño es el mismo porcentaje del ancho y del alto.
/// El motor la usa tal cual para `areaContenido`.
func areaGrabacion(lienzo: CGSize, estilo: Estilo, puntos: CGSize) -> CGRect {
    let ancho = Double(lienzo.width), alto = Double(lienzo.height)
    let disponible: CGSize
    if estilo.proporcion == .grabacion {
        disponible = CGSize(width: ancho * (1 - 2 * estilo.margen), height: alto * (1 - 2 * estilo.margen))
    } else {
        let m = estilo.margen * alto
        disponible = CGSize(width: ancho - 2 * m, height: alto - 2 * m)
    }
    let k = min(disponible.width / puntos.width, disponible.height / puntos.height)
    var w = puntos.width * k, h = puntos.height * k
    // El ancho del lienzo "como la grabación" se redondea al par: si falta menos de un píxel, la grabación llena el
    // cuadro justo (sin una rendija de fondo en los bordes).
    if abs(w - disponible.width) <= 1 { w = disponible.width }
    if abs(h - disponible.height) <= 1 { h = disponible.height }
    return CGRect(x: (ancho - w) / 2, y: (alto - h) / 2, width: w, height: h)
}

/// El video más grande que ofrece "Original": lo que aceptan H.264 y casi todos los reproductores.
let maximoOriginal = CGSize(width: 3840, height: 2160)

/// "Original": el alto del video igual al de la grabación en píxeles, para que no se agrande (con Tamaño 100 % queda
/// píxel por píxel). Par, y sin que el cuadro pase de `maximoOriginal`.
func altoOriginal(estilo: Estilo, eventos: Eventos) -> Int {
    let puntos = eventos.tamanoPuntos
    let proporcion = estilo.proporcion == .grabacion && puntos.width > 0 && puntos.height > 0
        ? Double(puntos.width / puntos.height) : 16.0 / 9.0
    var alto = min(Double(eventos.altoPixeles), Double(maximoOriginal.height))
    if alto * proporcion > Double(maximoOriginal.width) { alto = Double(maximoOriginal.width) / proporcion }
    return max(2, Int((alto / 2).rounded(.down)) * 2)
}

/// `s` con el alto de "Original" y, para 16:9, el ancho que le corresponde (con "Como la grabación" el ancho lo pone
/// `lienzoSalida`).
func salidaOriginal(_ s: Salida, estilo: Estilo, eventos: Eventos) -> Salida {
    var r = s
    r.alto = altoOriginal(estilo: estilo, eventos: eventos)
    r.ancho = max(2, Int((Double(r.alto) * 16 / 9 / 2).rounded()) * 2)
    return r
}

/// Cuántas veces se agranda la grabación en el video, sin contar el zoom: el alto que ocupa en el cuadro dividido por su
/// alto en píxeles. Mayor que 1 es que se estira y pierde nitidez.
func agrandamiento(salida: Salida, estilo: Estilo, eventos: Eventos) -> Double {
    guard eventos.altoPixeles > 0 else { return 1 }
    let e = estilo.acotado, puntos = eventos.tamanoPuntos
    let lienzo = lienzoSalida(salida, proporcion: e.proporcion, grabacion: puntos)
    return Double(areaGrabacion(lienzo: lienzo, estilo: e, puntos: puntos).height) / Double(eventos.altoPixeles)
}

/// "1.630 × 850": las medidas de la grabación en píxeles, con los miles como la línea "Medidas del video" de la hoja.
func medidasGrabacion(_ eventos: Eventos, locale: Locale = .current) -> String {
    let f = NumberFormatter()
    f.locale = locale
    f.numberStyle = .decimal
    func n(_ v: Int) -> String { f.string(from: NSNumber(value: v)) ?? String(v) }
    return "\(n(eventos.anchoPixeles)) × \(n(eventos.altoPixeles))"
}

/// El aviso de la hoja de Exportar si la resolución `nombre` agranda la grabación más de un 5 %; nil si no.
func avisoAgrandamiento(salida: Salida, nombre: String, estilo: Estilo, eventos: Eventos, locale: Locale = .current) -> String? {
    let f = agrandamiento(salida: salida, estilo: estilo, eventos: eventos)
    guard f > 1.05 else { return nil }
    let veces = String(format: "%.1f", f).replacingOccurrences(of: ".", with: ",")
    return "Tu grabación mide \(medidasGrabacion(eventos, locale: locale)). A \(nombre) se agranda \(veces) veces "
        + "y el texto se verá menos nítido. Con \"Original\" queda a su tamaño."
}
