import CoreGraphics
import Foundation

// El tamaño del video al exportar: la opción "Original", que en una grabación de una pantalla sin Retina exporta al doble
// exacto para que el texto se vea nítido aunque el reproductor agrande el video.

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

/// Si "Original" exporta al doble: cuando la grabación viene de una pantalla sin Retina (un píxel por punto) y el doble
/// cabe en `maximoOriginal`. Lo que se duplica es el alto del video. La grabación queda al doble justo solo con el Tamaño
/// en 100 %: con el margen por defecto (Tamaño 84 %) queda a 1,68 veces dentro del cuadro.
///
/// Un video con el texto a un píxel por punto se ve blando en cuanto el reproductor lo agranda un poco (pantalla completa,
/// una ventana más grande): mezcla cada píxel con su vecino. Al doble, el reproductor achica en vez de agrandar. Medido con
/// una página de texto grabada a 1.552 × 970 y vista a pantalla completa en un monitor de 1080p: 78 % del contraste de los
/// bordes exportada a su tamaño, 99 % exportada al doble (con el Tamaño en 100 %; con el margen por defecto, 71 % y 93 %).
/// Cuesta unas tres veces más de tiempo y de peso.
func originalAlDoble(estilo: Estilo, eventos: Eventos) -> Bool {
    guard eventos.escala < 1.5, eventos.altoPixeles > 0, eventos.anchoPixeles > 0 else { return false }
    let alto = Double(eventos.altoPixeles) * 2
    let proporcion = proporcionDelCuadro(estilo: estilo, eventos: eventos)
    return alto <= Double(maximoOriginal.height) && alto * proporcion <= Double(maximoOriginal.width) + 1
}

/// Ancho / alto del cuadro: el de la grabación con "Como la grabación", 16:9 si no.
private func proporcionDelCuadro(estilo: Estilo, eventos: Eventos) -> Double {
    let puntos = eventos.tamanoPuntos
    return estilo.proporcion == .grabacion && puntos.width > 0 && puntos.height > 0 ? Double(puntos.width / puntos.height) : 16.0 / 9.0
}

/// "Original": el alto del video igual al de la grabación en píxeles, para que no se agrande (con Tamaño 100 % queda
/// píxel por píxel), o el doble si la grabación es de una pantalla sin Retina (`originalAlDoble`). Par, y sin que el cuadro
/// pase de `maximoOriginal`.
func altoOriginal(estilo: Estilo, eventos: Eventos) -> Int {
    let proporcion = proporcionDelCuadro(estilo: estilo, eventos: eventos)
    let veces = originalAlDoble(estilo: estilo, eventos: eventos) ? 2.0 : 1.0
    var alto = min(Double(eventos.altoPixeles) * veces, Double(maximoOriginal.height))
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

/// La frase de la hoja de Exportar con "Original" elegido: por qué el video sale al doble, o que sale al tamaño de la
/// grabación cuando 1080p o 1440p la agrandarían más de un 5 %. nil si no hay nada que decir (una grabación más grande que
/// 1440p).
///
/// Con 1080p o 1440p ya no hay aviso: el filtro que agranda (`Reescalador`) deja el texto al 98 % o más del contraste de
/// los bordes hasta el doble, que es hasta donde se midió.
func fraseOriginal(estilo: Estilo, eventos: Eventos, locale: Locale = .current) -> String? {
    let medidas = "Tu grabación mide \(medidasGrabacion(eventos, locale: locale))."
    if originalAlDoble(estilo: estilo, eventos: eventos) {
        return medidas + " Se exporta al doble para que el texto se vea nítido aunque lo agranden."
    }
    func agranda(_ ancho: Int, _ alto: Int) -> Bool {
        var s = Salida()
        s.ancho = ancho; s.alto = alto
        return agrandamiento(salida: s, estilo: estilo, eventos: eventos) > 1.05
    }
    guard agranda(1920, 1080) || agranda(2560, 1440) else { return nil }
    return medidas + " Así no se agranda y el texto se ve nítido."
}

/// Si la hoja de Exportar abre con "Original" marcado: cuando el proyecto ya lo tenía elegido (un alto que no es 1080 ni
/// 1440) o cuando todavía no se eligió nada (nunca se exportó y la salida es la de fábrica) y "Original" exporta al doble,
/// que es lo que se ve más nítido.
func abreEnOriginal(_ proyecto: Proyecto, eventos: Eventos) -> Bool {
    let s = proyecto.salida
    if s.alto != 1080 && s.alto != 1440 { return true }
    guard originalAlDoble(estilo: proyecto.estilo, eventos: eventos) else { return false }
    // Una grabación de 540 o 720 de alto: el doble es justo 1080 o 1440 y el video es el mismo; se muestra "Original",
    // que es la que explica por qué sale a esa medida.
    if s.alto == altoOriginal(estilo: proyecto.estilo, eventos: eventos) { return true }
    return proyecto.ultimoVideo == nil && s == Salida()
}
