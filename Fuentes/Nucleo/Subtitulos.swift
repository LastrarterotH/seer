import Foundation
import CoreText
import CoreImage

// Subtítulos (1.5): la voz se transcribe en el Mac (sin internet ni permisos nuevos, `TranscriptorVoz`) y las palabras, con
// su tiempo, se juntan en subtítulos de hasta dos líneas. Se corrigen en su barra; al exportar se dibujan en el video, se
// escriben en un .srt junto a él, o las dos cosas. Lógica pura, con pruebas.

/// Un subtítulo: de `inicio` a `fin` (segundos de la grabación) y su texto.
struct Subtitulo: Codable, Equatable {
    var inicio, fin: Double
    var texto: String
}

/// El fondo de un subtítulo: una caja oscura o clara detrás del texto, o sin caja y con un contorno alrededor de las letras.
enum FondoSubtitulo: String, Codable, CaseIterable { case oscuro, claro, contorno }
/// Dónde va un subtítulo en el área de la grabación.
enum PosicionSubtitulo: String, Codable, CaseIterable { case abajo, medio, arriba }

/// Cómo se ven los subtítulos (1.5): va en el `Estilo`, así que se guarda en los estilos como el fondo y el cursor.
struct EstiloSubtitulos: Codable, Equatable {
    /// Veces el tamaño de entrada (4,2 % del lado corto): de 0,6 a 1,8.
    var tamano = 1.0
    var color = RGBA(r: 1, g: 1, b: 1, a: 1)
    var fondo = FondoSubtitulo.oscuro
    var posicion = PosicionSubtitulo.abajo
    static let colores: [(color: RGBA, nombre: String)] = [
        (RGBA(r: 1, g: 1, b: 1, a: 1), L("Blanco")), (RGBA(r: 1, g: 0xD6 / 255.0, b: 0x0A / 255.0, a: 1), L("Amarillo")),
        (RGBA(r: 0x7F / 255.0, g: 0xD1 / 255.0, b: 1, a: 1), L("Celeste")), (RGBA(r: 0x11 / 255.0, g: 0x11 / 255.0, b: 0x13 / 255.0, a: 1), L("Negro")),
    ]
}

extension EstiloSubtitulos {
    /// Lo que falta o no se entiende toma el valor de entrada.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = EstiloSubtitulos()
        tamano = (try? c.decodeIfPresent(Double.self, forKey: .tamano)) ?? d.tamano
        color = (try? c.decodeIfPresent(RGBA.self, forKey: .color)) ?? d.color
        fondo = (try? c.decodeIfPresent(FondoSubtitulo.self, forKey: .fondo)) ?? d.fondo
        posicion = (try? c.decodeIfPresent(PosicionSubtitulo.self, forKey: .posicion)) ?? d.posicion
    }
}

/// Una palabra de la transcripción con su tiempo (segundos de la grabación). El texto puede traer espacios a los lados.
struct PalabraVoz: Equatable {
    var texto: String
    var inicio, fin: Double
}

/// Cuántos caracteres caben en una línea, y en un subtítulo (dos líneas).
let caracteresPorLinea = 42
let caracteresPorSubtitulo = 84
/// Lo más largo que dura un subtítulo, y lo mínimo que se deja a la vista (si el siguiente no empieza antes).
let duracionMaximaSubtitulo = 6.0
let duracionMinimaSubtitulo = 1.0
/// Un silencio entre dos palabras de al menos esto empieza otro subtítulo.
let pausaEntreSubtitulos = 0.8

/// Junta las palabras en subtítulos: uno nuevo empieza cuando el actual se pasaría de dos líneas o de 6 s, tras un silencio
/// de 0,8 s, o tras un punto (o ?, !) si el actual ya tiene media línea. Un subtítulo corto se queda a la vista hasta 1 s
/// si el siguiente no empieza antes.
func armarSubtitulos(_ palabras: [PalabraVoz]) -> [Subtitulo] {
    var r: [Subtitulo] = []
    var actual: [PalabraVoz] = []
    func cerrar() {
        guard let a = actual.first, let z = actual.last else { return }
        let texto = actual.map { $0.texto.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
        if !texto.isEmpty { r.append(Subtitulo(inicio: a.inicio, fin: z.fin, texto: texto)) }
        actual = []
    }
    // La transcripción a veces entrega la puntuación de cierre al comienzo de la palabra siguiente (". Hola", o un "."
    // suelto): va pegada a la palabra anterior, y el subtítulo que sigue no empieza con un punto.
    let cierre = CharacterSet(charactersIn: ".,;:?!…")
    var limpias: [PalabraVoz] = []
    for p in palabras.sorted(by: { $0.inicio < $1.inicio }) where p.fin >= p.inicio && p.inicio.isFinite && p.fin.isFinite {
        var t = p.texto.trimmingCharacters(in: .whitespaces)
        var prefijo = String.UnicodeScalarView()
        while let c = t.unicodeScalars.first, cierre.contains(c) { prefijo.append(c); t.unicodeScalars.removeFirst() }
        t = t.trimmingCharacters(in: .whitespaces)
        if !prefijo.isEmpty, !limpias.isEmpty { limpias[limpias.count - 1].texto += String(prefijo) }
        guard !t.isEmpty else { continue }
        limpias.append(PalabraVoz(texto: t, inicio: p.inicio, fin: p.fin))
    }
    for p in limpias {
        let palabra = p.texto
        if let ultima = actual.last, let primera = actual.first {
            let largo = actual.map { $0.texto.trimmingCharacters(in: .whitespaces).count + 1 }.reduce(0, +) + palabra.count
            let finDeFrase = [".", "?", "!", "…"].contains { ultima.texto.trimmingCharacters(in: .whitespaces).hasSuffix($0) }
            if largo > caracteresPorSubtitulo || p.fin - primera.inicio > duracionMaximaSubtitulo
                || p.inicio - ultima.fin >= pausaEntreSubtitulos || (finDeFrase && largo - palabra.count > caracteresPorLinea / 2) {
                cerrar()
            }
        }
        actual.append(p)
    }
    cerrar()
    for k in r.indices where r[k].fin - r[k].inicio < duracionMinimaSubtitulo {
        let tope = k + 1 < r.count ? r[k + 1].inicio : .infinity
        r[k].fin = max(r[k].fin, min(r[k].inicio + duracionMinimaSubtitulo, tope))
    }
    return r
}

/// El texto en una o dos líneas: si pasa de una línea, se corta en el espacio más cercano a la mitad.
func lineasSubtitulo(_ texto: String) -> [String] {
    let t = texto.trimmingCharacters(in: .whitespacesAndNewlines)
    guard t.count > caracteresPorLinea else { return t.isEmpty ? [] : [t] }
    let chars = Array(t)
    let mitad = chars.count / 2
    let espacios = chars.indices.filter { chars[$0] == " " }
    guard let corte = espacios.min(by: { abs($0 - mitad) < abs($1 - mitad) }) else { return [t] }
    return [String(chars[..<corte]), String(chars[(corte + 1)...])]
}

/// Las líneas que caben en `anchoMaximo` (en la unidad de `medir`): las de `lineasSubtitulo` si caben; si no, palabra por
/// palabra, las que hagan falta. Una palabra sola más ancha que todo queda en su línea (quien dibuja achica la letra).
func lineasParaAncho(_ texto: String, anchoMaximo: Double, medir: (String) -> Double) -> [String] {
    let preferidas = lineasSubtitulo(texto)
    if preferidas.allSatisfy({ medir($0) <= anchoMaximo }) { return preferidas }
    var lineas: [String] = [], actual = ""
    for p in texto.split(separator: " ").map(String.init) where !p.isEmpty {
        let prueba = actual.isEmpty ? p : actual + " " + p
        if actual.isEmpty || medir(prueba) <= anchoMaximo { actual = prueba } else { lineas.append(actual); actual = p }
    }
    if !actual.isEmpty { lineas.append(actual) }
    return lineas
}

/// El subtítulo que se ve en `t` (segundos de la grabación): [inicio, fin).
func subtituloEn(_ subs: [Subtitulo], t: Double) -> Int? {
    var bajo = 0, alto = subs.count            // primero con inicio > t
    while bajo < alto {
        let m = (bajo + alto) / 2
        if subs[m].inicio <= t { bajo = m + 1 } else { alto = m }
    }
    let i = bajo - 1
    guard i >= 0, t < subs[i].fin, !subs[i].texto.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
    return i
}

/// "00:01:02,500".
func tiempoSRT(_ s: Double) -> String {
    let ms = Int((max(0, s) * 1000).rounded())
    return String(format: "%02d:%02d:%02d,%03d", ms / 3_600_000, ms / 60_000 % 60, ms / 1000 % 60, ms % 1000)
}

/// El archivo .srt en el tiempo del video final: cada subtítulo con sus tiempos pasados por `mapa` (lo cortado no sale; lo
/// acelerado dura menos) y su texto en una o dos líneas. Un subtítulo que cae entero en un corte no va.
/// `hasta`: lo que dura el video exportado (si la pantalla terminó antes que la grabación, el video es más corto y lo que
/// cae después no va en el .srt).
func textoSRT(_ subs: [Subtitulo], mapa: MapaTiempo, hasta: Double = .infinity) -> String {
    var r = "", n = 0
    for s in subs {
        let a = mapa.aFinal(s.inicio), b = min(mapa.aFinal(s.fin), hasta)
        let lineas = lineasSubtitulo(s.texto)
        guard b - a >= 0.05, !lineas.isEmpty else { continue }
        n += 1
        r += "\(n)\n\(tiempoSRT(a)) --> \(tiempoSRT(b))\n\(lineas.joined(separator: "\n"))\n\n"
    }
    return r
}

private let tolerancia = 1e-9
private func limitar(_ x: Double, _ bajo: Double, _ alto: Double) -> Double { min(max(x, bajo), alto) }

extension Proyecto {
    var bloquesSubtitulos: [Subtitulo] {
        get { subtitulos ?? [] }
        set { subtitulos = newValue.isEmpty ? nil : newValue }
    }
    /// Si se dibujan en el video (y en la vista previa): de entrada, sí.
    var dibujaSubtitulos: Bool { subtitulosEnVideo ?? true }
    /// Si al exportar se escribe además un .srt: de entrada, no.
    var escribeSubtitulos: Bool { subtitulosEnArchivo ?? false }

    private func minimoSubtitulo(_ fps: Int) -> Double { Double(Proyecto.cuadrosMinimos) / Double(max(fps, 1)) }

    mutating func quitarSubtitulo(_ i: Int) {
        guard bloquesSubtitulos.indices.contains(i) else { return }
        bloquesSubtitulos.remove(at: i)
    }

    mutating func cambiarTextoSubtitulo(_ i: Int, _ texto: String) {
        guard bloquesSubtitulos.indices.contains(i) else { return }
        bloquesSubtitulos[i].texto = texto
    }

    /// El subtítulo entero, sin pisar a sus vecinos ni salir de [0, duracion].
    mutating func moverSubtitulo(_ i: Int, aInicio t: Double, duracion: Double) {
        var b = bloquesSubtitulos
        guard b.indices.contains(i), t.isFinite else { return }
        let largo = b[i].fin - b[i].inicio
        let bajo = i > 0 ? b[i - 1].fin : 0
        let alto = (i + 1 < b.count ? b[i + 1].inicio : duracion) - largo
        guard bajo <= alto + tolerancia else { return }
        let inicio = limitar(t, bajo, max(bajo, alto))
        guard inicio != b[i].inicio else { return }
        b[i].inicio = inicio
        b[i].fin = inicio + largo
        bloquesSubtitulos = b
    }

    /// Un borde: queda a 6 cuadros o más del otro y sin pisar al vecino.
    mutating func fijarBordeSubtitulo(_ i: Int, inicio: Bool, a t: Double, duracion: Double, fps: Int) {
        var b = bloquesSubtitulos
        guard b.indices.contains(i), t.isFinite else { return }
        let m = minimoSubtitulo(fps)
        if inicio {
            let bajo = i > 0 ? b[i - 1].fin : 0, alto = b[i].fin - m
            guard bajo <= alto + tolerancia else { return }
            b[i].inicio = limitar(t, bajo, max(bajo, alto))
        } else {
            let bajo = b[i].inicio + m, alto = i + 1 < b.count ? b[i + 1].inicio : duracion
            guard bajo <= alto + tolerancia else { return }
            b[i].fin = limitar(t, bajo, max(bajo, alto))
        }
        bloquesSubtitulos = b
    }
}

// MARK: Textos

let tituloBarraSubtitulos = L("Subtítulos")
let subtituloBarraSubtitulos = L("Desde tu voz")
let textoGenerarSubtitulos = L("Generar subtítulos")
let textoRegenerarSubtitulos = L("Generar de nuevo")
let ayudaFilaSubtitulos = L("Corrige el texto aquí; en la barra, mueve o estira el bloque")
let textoEstiloSubtitulos = L("Estilo")
let ayudaEstiloSubtitulos = L("Tamaño, color, fondo y posición de los subtítulos")
func nombreFondoSubtitulo(_ f: FondoSubtitulo) -> String {
    switch f { case .oscuro: L("Caja oscura"); case .claro: L("Caja clara"); case .contorno: L("Contorno") }
}
func nombrePosicionSubtitulo(_ p: PosicionSubtitulo) -> String {
    switch p { case .abajo: L("Abajo"); case .medio: L("Al medio"); case .arriba: L("Arriba") }
}
let ayudaGenerarSubtitulos = L("Transcribe tu voz en este Mac, sin internet. Después corriges lo que haga falta.")
let ayudaSubtitulosSinMacOS26 = L("Los subtítulos necesitan macOS 26 o más nuevo")
/// "Transcribiendo… 40 %".
func textoTranscribiendo(_ p: Double) -> String { L("Transcribiendo… \(Int((min(max(p, 0), 1) * 100).rounded())) %") }

// MARK: El dibujo

/// El arte de un subtítulo: texto seminegrita y centrado, del color del estilo, en una caja oscura (negra al 72 %) o clara
/// (blanca al 88 %) con esquinas redondeadas, o sin caja y con un contorno que contrasta con el color del texto.
/// `letra` es el tamaño en píxeles; la caja deja media letra a los lados y un tercio arriba y abajo.
enum ArteSubtitulo {
    private static func fuente(_ letra: CGFloat) -> CTFont {
        let base = CTFontCreateUIFontForLanguage(.system, letra, nil) ?? CTFontCreateWithName("Helvetica" as CFString, letra, nil)
        return CTFontCreateCopyWithSymbolicTraits(base, letra, nil, .traitBold, .traitBold) ?? base
    }

    /// El texto partido para que la caja quepa en `anchoMaximo` píxeles (lo que mide de ancho el cuadro, menos un margen): las
    /// líneas de `lineasParaAncho` y, si aun así una palabra no cabe, la letra más chica (hasta la mitad).
    static func imagen(texto: String, letra: CGFloat, estilo: EstiloSubtitulos = EstiloSubtitulos(), anchoMaximo: CGFloat) -> CGImage? {
        var letra = letra
        for _ in 0..<2 {
            let f = fuente(letra)
            let medir: (String) -> Double = { s in
                let a = NSAttributedString(string: s, attributes: [kCTFontAttributeName as NSAttributedString.Key: f])
                return Double(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(a), nil, nil, nil))
            }
            let util = Double(anchoMaximo - 2 * letra * 0.55)
            let lineas = lineasParaAncho(texto, anchoMaximo: util, medir: medir)
            let mas = lineas.map(medir).max() ?? 0
            if mas <= util + 0.5 || letra <= 2 { return imagen(lineas, letra: letra, estilo: estilo) }
            letra = max(letra / 2, (letra * CGFloat(util / mas)).rounded(.down))
        }
        return imagen(lineasParaAncho(texto, anchoMaximo: .infinity, medir: { _ in 0 }), letra: letra, estilo: estilo)
    }

    static func imagen(_ lineas: [String], letra: CGFloat, estilo: EstiloSubtitulos = EstiloSubtitulos()) -> CGImage? {
        guard !lineas.isEmpty, letra > 1 else { return nil }
        let fuente = fuente(letra)
        let c = estilo.color
        let tinta = CGColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 1)
        // El contorno contrasta con la tinta: negro con letras claras, blanco con letras oscuras.
        let clara = 0.299 * c.r + 0.587 * c.g + 0.114 * c.b > 0.5
        let contorno = clara ? CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1) : CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        let atributos: [NSAttributedString.Key: Any] = [kCTFontAttributeName as NSAttributedString.Key: fuente,
                                                        kCTForegroundColorAttributeName as NSAttributedString.Key: tinta]
        let ctLineas = lineas.map { CTLineCreateWithAttributedString(NSAttributedString(string: $0, attributes: atributos)) }
        // El contorno se dibuja primero, solo el trazo (ancho positivo) y grueso, y la letra va encima: así queda por fuera.
        let atributosContorno: [NSAttributedString.Key: Any] = [kCTFontAttributeName as NSAttributedString.Key: fuente,
                                                                kCTStrokeColorAttributeName as NSAttributedString.Key: contorno,
                                                                kCTStrokeWidthAttributeName as NSAttributedString.Key: 18.0]
        let lineasContorno = lineas.map { CTLineCreateWithAttributedString(NSAttributedString(string: $0, attributes: atributosContorno)) }
        let anchos = ctLineas.map { CGFloat(CTLineGetTypographicBounds($0, nil, nil, nil)) }
        let alto = letra * 1.25
        let margenX = letra * 0.55, margenY = letra * 0.35
        let w = Int(((anchos.max() ?? 0) + 2 * margenX).rounded(.up)), h = Int((alto * CGFloat(lineas.count) + 2 * margenY).rounded(.up))
        guard w > 0, h > 0, let espacio = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: espacio,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let radio = letra * 0.3
        switch estilo.fondo {
        case .oscuro, .claro:
            ctx.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: w, height: h), cornerWidth: radio, cornerHeight: radio, transform: nil))
            ctx.setFillColor(estilo.fondo == .oscuro ? CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.72)
                                                     : CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.88))
            ctx.fillPath()
        case .contorno:
            ctx.setLineJoin(.round)
        }
        let descenso = CTFontGetDescent(fuente)
        for (k, l) in ctLineas.enumerated() {
            // De arriba a abajo; Core Graphics cuenta desde abajo.
            let yLinea = CGFloat(h) - margenY - alto * CGFloat(k + 1) + (alto - letra) / 2 + descenso
            if estilo.fondo == .contorno {
                ctx.textPosition = CGPoint(x: (CGFloat(w) - anchos[k]) / 2, y: yLinea)
                CTLineDraw(lineasContorno[k], ctx)
            }
            ctx.textPosition = CGPoint(x: (CGFloat(w) - anchos[k]) / 2, y: yLinea)
            CTLineDraw(l, ctx)
        }
        return ctx.makeImage()
    }
}

/// Las imágenes de los subtítulos ya dibujadas, por texto. Las usan varios hilos: todo pasa bajo el candado.
final class CacheSubtitulos: @unchecked Sendable {
    private let candado = NSLock()
    private var imagenes: [String: CIImage] = [:]
    let letra: CGFloat
    let estilo: EstiloSubtitulos
    /// Lo más ancha que puede salir la caja, en píxeles.
    let anchoMaximo: CGFloat
    init(letra: CGFloat, estilo: EstiloSubtitulos = EstiloSubtitulos(), anchoMaximo: CGFloat = .greatestFiniteMagnitude) {
        self.letra = letra; self.estilo = estilo; self.anchoMaximo = anchoMaximo
    }

    func imagen(_ texto: String) -> CIImage? {
        candado.lock()
        if let i = imagenes[texto] { candado.unlock(); return i }
        candado.unlock()
        guard let cg = ArteSubtitulo.imagen(texto: texto, letra: letra, estilo: estilo, anchoMaximo: anchoMaximo) else { return nil }
        let i = CIImage(cgImage: cg)
        candado.lock()
        if imagenes.count > 64 { imagenes.removeAll() }
        imagenes[texto] = i
        candado.unlock()
        return i
    }
}
