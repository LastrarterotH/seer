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
    // Redes: la grabación, recortada a la forma del cuadro, lo llena entero (el margen no se usa).
    if estilo.proporcion.recortaLaGrabacion { return CGRect(x: 0, y: 0, width: ancho, height: alto) }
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
    // Sin margen y casi de la proporción del cuadro: lo llena entero, estirada lo que le falte (menos de un 1 %). Si no,
    // una ventana casi 16:9 dejaría arriba y abajo franjas de fondo de pocos píxeles, que se ven como un defecto.
    if estilo.margen <= 0, ancho - Double(w) <= ancho * holguraParaLlenar, alto - Double(h) <= alto * holguraParaLlenar {
        return CGRect(x: 0, y: 0, width: ancho, height: alto)
    }
    // Calce al tamaño real: si el área queda a menos de un píxel de la grabación en puntos (o de su doble justo), toma
    // esas medidas y cae en píxeles enteros. Así la grabación sale píxel por píxel, sin pasar por el reescalador. Si
    // llenaba el lienzo, no: quedaría una rendija de fondo.
    let llena = w >= ancho - 1e-6 && h >= alto - 1e-6
    for n in [1.0, 2.0] where !llena {
        let wn = Double(puntos.width) * n, hn = Double(puntos.height) * n
        guard abs(wn - wn.rounded()) < 1e-6, abs(hn - hn.rounded()) < 1e-6, wn <= ancho, hn <= alto,
              abs(Double(w) - wn) <= 1, abs(Double(h) - hn) <= 1 else { continue }
        return CGRect(x: ((ancho - wn) / 2).rounded(.down), y: ((alto - hn) / 2).rounded(.down), width: wn, height: hn)
    }
    return CGRect(x: (ancho - w) / 2, y: (alto - h) / 2, width: w, height: h)
}

// MARK: Tamaño real

/// La marca de "tamaño real" del deslizador de Tamaño: el valor (en la unidad del panel, de 50 a 100) con el que, al
/// exportar a `alto` (1080 o 1440), cada punto de la pantalla grabada ocupa justo un píxel del video. Una grabación de una
/// pantalla sin Retina sale píxel por píxel; una de Retina, a la mitad justa.
struct TamanoReal: Equatable {
    let tamano: Double
    let alto: Int
}

/// El cuadro de 1080p o de 1440p que ofrece la hoja de Exportar.
func salidaFija(alto: Int, desde s: Salida = Salida()) -> Salida {
    var r = s
    r.alto = alto >= 1440 ? 1440 : 1080
    r.ancho = alto >= 1440 ? 2560 : 1920
    return r
}

/// La marca de tamaño real de esta grabación: en 1080p si cabe y, si no, en 1440p. nil si no cabe en ninguna de las dos
/// o si el valor queda fuera del deslizador (una ventana muy chica).
///
/// Medido con una página de texto grabada a 1.552 × 970 y vista a pantalla completa en un monitor de 1080p: 98 % del
/// contraste de los bordes con el Tamaño en la marca, 96 % con el Tamaño de fábrica (84 %).
func tamanoReal(estilo: Estilo, eventos: Eventos) -> TamanoReal? {
    let puntos = eventos.tamanoPuntos
    let w = Double(puntos.width), h = Double(puntos.height)
    guard !estilo.proporcion.recortaLaGrabacion, eventos.anchoPixeles > 0, eventos.altoPixeles > 0, eventos.escala > 0,
          abs(w - w.rounded()) < 1e-6, abs(h - h.rounded()) < 1e-6 else { return nil }
    let rango = AjusteEstilo.margen.rango
    for alto in [1080, 1440] {
        let lienzo = lienzoSalida(salidaFija(alto: alto), proporcion: estilo.proporcion, grabacion: puntos)
        let ancho = Double(lienzo.width)
        guard w <= ancho, h <= Double(alto) else { continue }
        // 16:9: el margen es el mismo por los cuatro lados y manda el lado que queda más justo. "Como la grabación": el
        // Tamaño es el mismo porcentaje del ancho y del alto.
        let tamano = estilo.proporcion == .grabacion ? h / Double(alto) * 100
                                                     : (1 - min(ancho - w, Double(alto) - h) / Double(alto)) * 100
        guard tamano >= rango.minimo - 1e-9, tamano <= rango.maximo + 1e-9 else { continue }
        // Solo vale si con ese Tamaño el motor deja la grabación justo a su medida.
        var e = estilo
        e.margen = (100 - tamano) / 200
        let area = areaGrabacion(lienzo: lienzo, estilo: e, puntos: puntos)
        guard abs(Double(area.width) - w) < 1e-6, abs(Double(area.height) - h) < 1e-6 else { continue }
        return TamanoReal(tamano: rango.tope(tamano), alto: alto)
    }
    return nil
}

/// La marca de tamaño real, si el Tamaño del estilo está justo en ella.
func tamanoRealElegido(estilo: Estilo, eventos: Eventos) -> TamanoReal? {
    guard let real = tamanoReal(estilo: estilo, eventos: eventos),
          abs(AjusteEstilo.margen.valor(en: estilo) - real.tamano) < 1e-6 else { return nil }
    return real
}

/// El imán de una caja o de un deslizador con marcas: el valor que muestra el mismo texto que una marca es la marca (con
/// la marca en 89,8 la caja dice "90", y escribir 90 o llegar a 90 con las flechas cae en ella), y también el que queda a
/// `cerca` o menos de ella (el arrastre del deslizador).
func conIman(_ v: Double, marcas: [Double], rango: RangoAjuste, cerca: Double = 0) -> Double {
    for m in marcas where abs(v - m) <= cerca || rango.texto(v) == rango.texto(m) { return m }
    return v
}

/// La frase de la hoja de Exportar con 1080p o 1440p elegido: que la grabación sale a tamaño real, cuando el Tamaño está
/// en la marca de esa resolución. nil si no.
func fraseTamanoReal(alto: Int, estilo: Estilo, eventos: Eventos) -> String? {
    guard let real = tamanoRealElegido(estilo: estilo, eventos: eventos), real.alto == alto else { return nil }
    return L("La grabación sale a tamaño real y el texto se ve nítido.")
}

/// La ayuda del deslizador de Tamaño cuando tiene la marca.
func ayudaTamanoReal(_ real: TamanoReal) -> String {
    L("La marca es el tamaño real en \(real.alto)p: la grabación sale sin agrandarse ni achicarse.")
}

/// Cuánto puede faltarle a la grabación, sin margen, para llenar el cuadro y que lo llene igual: un 1 % del lado.
let holguraParaLlenar = 0.01

/// La grabación ocupa el cuadro entero: nada del fondo queda a la vista alrededor.
func grabacionLlenaElCuadro(area: CGRect, lienzo: CGSize) -> Bool {
    area.minX <= 1e-6 && area.minY <= 1e-6 && area.maxX >= lienzo.width - 1e-6 && area.maxY >= lienzo.height - 1e-6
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

/// Ancho / alto del cuadro: el de la grabación con "Como la grabación", el suyo en las de redes, 16:9 si no.
private func proporcionDelCuadro(estilo: Estilo, eventos: Eventos) -> Double {
    let puntos = eventos.tamanoPuntos
    if estilo.proporcion.recortaLaGrabacion { return 1 / estilo.proporcion.altoPorAncho }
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

/// "1.630 × 850": un ancho y un alto en píxeles, con los miles del idioma de la app (`Idioma.formatoNumeros`).
func medidasEnPixeles(_ ancho: Int, _ alto: Int, locale: Locale = Idioma.formatoNumeros) -> String {
    let f = NumberFormatter()
    f.locale = locale
    f.numberStyle = .decimal
    func n(_ v: Int) -> String { f.string(from: NSNumber(value: v)) ?? String(v) }
    return "\(n(ancho)) × \(n(alto))"
}

/// Las medidas de la grabación, escritas igual que la línea "Medidas del video" de la hoja.
func medidasGrabacion(_ eventos: Eventos, locale: Locale = Idioma.formatoNumeros) -> String {
    medidasEnPixeles(eventos.anchoPixeles, eventos.altoPixeles, locale: locale)
}

/// La frase de la hoja de Exportar con "Original" elegido: por qué el video sale al doble, o que sale al tamaño de la
/// grabación cuando 1080p o 1440p la agrandarían más de un 5 %. nil si no hay nada que decir (una grabación más grande que
/// 1440p).
///
/// Con 1080p o 1440p ya no hay aviso: el filtro que agranda (`Reescalador`) deja el texto al 98 % o más del contraste de
/// los bordes hasta el doble, que es hasta donde se midió.
func fraseOriginal(estilo: Estilo, eventos: Eventos, locale: Locale = Idioma.formatoNumeros) -> String? {
    let medidas = L("Tu grabación mide \(medidasGrabacion(eventos, locale: locale)).")
    if originalAlDoble(estilo: estilo, eventos: eventos) {
        return medidas + L(" Se exporta al doble para que el texto se vea nítido aunque lo agranden.")
    }
    func agranda(_ ancho: Int, _ alto: Int) -> Bool {
        var s = Salida()
        s.ancho = ancho; s.alto = alto
        return agrandamiento(salida: s, estilo: estilo, eventos: eventos) > 1.05
    }
    guard agranda(1920, 1080) || agranda(2560, 1440) else { return nil }
    return medidas + L(" Así no se agranda y el texto se ve nítido.")
}

/// Si la hoja de Exportar abre con "Original" marcado: cuando el proyecto ya lo tenía elegido (un alto que no es 1080 ni
/// 1440) o cuando todavía no se eligió nada (nunca se exportó y la salida es la de fábrica) y "Original" exporta al doble,
/// que es lo que se ve más nítido.
func abreEnOriginal(_ proyecto: Proyecto, eventos: Eventos) -> Bool {
    let s = proyecto.salida
    // El Tamaño en la marca de tamaño real: la hoja abre en la resolución de la marca (`altoAlAbrir`).
    if marcaQueDecideLaHoja(proyecto, eventos: eventos) != nil { return false }
    if s.alto != 1080 && s.alto != 1440 { return true }
    guard originalAlDoble(estilo: proyecto.estilo, eventos: eventos) else { return false }
    // Una grabación de 540 o 720 de alto: el doble es justo 1080 o 1440 y el video es el mismo; se muestra "Original",
    // que es la que explica por qué sale a esa medida.
    if s.alto == altoOriginal(estilo: proyecto.estilo, eventos: eventos) { return true }
    return proyecto.ultimoVideo == nil && s == Salida()
}

/// El alto (1080 o 1440) con que abre la hoja de Exportar: el de la marca de tamaño real si el Tamaño está en ella; si
/// no, el último elegido.
func altoAlAbrir(_ proyecto: Proyecto, eventos: Eventos) -> Int {
    if let real = marcaQueDecideLaHoja(proyecto, eventos: eventos) { return real.alto }
    return proyecto.salida.alto >= 1440 ? 1440 : 1080
}

/// La marca de tamaño real cuando el Tamaño está en ella a propósito. En el 100 % no cuenta: ahí la marca es también el
/// tope del deslizador, y un estilo sin margen no dice nada sobre la resolución.
private func marcaQueDecideLaHoja(_ proyecto: Proyecto, eventos: Eventos) -> TamanoReal? {
    guard let real = tamanoRealElegido(estilo: proyecto.estilo, eventos: eventos), real.tamano < 100 - 1e-6 else { return nil }
    return real
}
