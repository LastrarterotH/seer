import Foundation
import CoreGraphics

// Los 24 fondos que Seer dibuja por código (Aurora, Ondas y Noche), portados de las recetas de canvas 2D de la maqueta
// (`genAurora`, `genOndas`, `genNoche` y `pintarFondo` en docs/estilos/maquetas/estilos.html). Se dibujan con Core Graphics
// con el origen arriba a la izquierda, como el canvas, y con el mismo generador aleatorio, así que salen iguales en la
// maqueta, la vista previa y la exportación.

enum CategoriaPropia: String, CaseIterable { case aurora, ondas, noche }

struct FondoPropio: Equatable {
    let id: String          // "aurora:amanecer", "ondas:oceano", "noche:seer"
    let nombre: String
    let categoria: CategoriaPropia
}

/// El `rng` de la maqueta: s = s·1664525 + 1013904223 en 32 bits; devuelve s / 2^32.
struct AleatorioMaqueta {
    private var s: UInt32
    init(semilla: UInt32) { s = semilla }
    mutating func siguiente() -> Double {
        s = s &* 1664525 &+ 1013904223
        return Double(s) / 4294967296
    }
}

enum FondosPropios {
    static let todos: [FondoPropio] = catalogo.map { $0.fondo }

    static func buscar(_ id: String) -> FondoPropio? { recetas[id]?.fondo }

    /// El fondo a ancho × alto px en sRGB; nil si el id no existe. Sale igual en cada llamada.
    static func imagen(_ id: String, ancho: Int, alto: Int, grano: Bool = true) -> CGImage? {
        guard ancho > 0, alto > 0, let receta = recetas[id]?.receta,
              let ctx = CGContext(data: nil, width: ancho, height: alto, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        // Volteado para dibujar con el origen arriba a la izquierda, como el canvas.
        ctx.translateBy(x: 0, y: CGFloat(alto))
        ctx.scaleBy(x: 1, y: -1)
        let lienzo = CGSize(width: ancho, height: alto)
        switch receta {
        case .aurora(let colores, let semilla):
            pintarAurora(ctx, lienzo, colores: colores, semilla: semilla)
        case .ondas(let cielo, let capas, let semilla, let oscuro):
            pintarOndas(ctx, lienzo, cielo: cielo, capas: capas, semilla: semilla, oscuro: oscuro)
        case .noche(let base, let fondo2, let brillo, let cinta, let semilla):
            pintarNoche(ctx, lienzo, base: base, fondo2: fondo2, brillo: brillo, cinta: cinta, semilla: semilla)
        }
        // Como en la maqueta, el grano solo va desde 300 px de ancho.
        if grano && ancho >= 300 { pintarGrano(ctx, lienzo, alfa: receta.grano) }
        return ctx.makeImage()
    }

    // MARK: Catálogo (los valores de AURORA, ONDAS y NOCHE de la maqueta, en su orden)

    private static let catalogo: [(fondo: FondoPropio, receta: Receta)] = [
        aurora("amanecer", L("Amanecer"), [0xFFC4A8, 0xFF7A9A, 0xFFD9A8, 0xFF9A8B, 0xC3A1FF], 3),
        aurora("laguna", L("Laguna"), [0x0B4F6C, 0x14B8A6, 0x7DE2D1, 0x1D4E89, 0xA7F3D0], 7),
        aurora("lavanda", L("Lavanda"), [0xC9BBFF, 0x8A86E0, 0xE7CCFF, 0x9BE7E2, 0xA78BFA], 11),
        aurora("citrico", L("Cítrico"), [0xFFE58A, 0xFFA987, 0xF6D365, 0xA2E8A8, 0xFFF3B0], 5),
        aurora("indigo", L("Índigo"), [0x2B1E6B, 0x0E7C86, 0x5B3FD9, 0x1FA2A8, 0xD25FA6], 13),
        aurora("menta", L("Menta"), [0xDAFB8E, 0x43C6AC, 0x9BE7A8, 0xF6FFB8, 0x2BB3A0], 17),
        aurora("coral", L("Coral"), [0xFF5E62, 0xFF9966, 0xFFC371, 0xC94B7C, 0xFF7A85], 19),
        aurora("glaciar", L("Glaciar"), [0xE6EEFF, 0xCFDEF3, 0xA9C8FF, 0xC6ECFB, 0xF4F6FF], 23),
        ondas("oceano", L("Océano"), [0xBFE3FF, 0xEAF6FF], [0x86BDF2, 0x4A90D9, 0x2B6CB8, 0x174A8B, 0x0D2F5E], 31),
        ondas("atardecer", L("Atardecer"), [0xFFD2A6, 0xFFF0DD], [0xFFB08A, 0xFF8A80, 0xE86A92, 0xB24C9A, 0x6E3A8E], 37),
        ondas("bosque", L("Bosque"), [0xDDF5E3, 0xF4FBF5], [0x9ED9A8, 0x5FB57A, 0x3A8F5C, 0x236B45, 0x12462F], 41),
        ondas("ciruela", L("Ciruela"), [0xF1D8FF, 0xFBF2FF], [0xD7A6F2, 0xB57BE0, 0x8C55C7, 0x6337A1, 0x3D1F6E], 43),
        ondas("pizarra", L("Pizarra"), [0xE3E8EF, 0xF6F8FB], [0xBAC6D6, 0x8C9BB1, 0x64738C, 0x435069, 0x262F44], 47),
        ondas("turquesa", L("Turquesa"), [0xCFFAF3, 0xF0FFFC], [0x7FE0D2, 0x3CC5B6, 0x1A9E98, 0x0E7377, 0x084B53], 53),
        ondas("nocturno", L("Nocturno"), [0x151A38, 0x272B58], [0x3B3F7A, 0x2E3168, 0x232554, 0x181A40, 0x0E1030], 59, oscuro: true),
        ondas("rosa", L("Rosa"), [0xFFE1EC, 0xFFF5F9], [0xFFB3CB, 0xFF85A9, 0xEC5F8C, 0xC24273, 0x8C2A55], 61),
        noche("seer", L("Seer"), 0x0A0A0D, 0x1C0B0C, [0xE5281F, 0x6B1410], [0xFF7A6E, 0xE5281F], 71),
        noche("abismo", L("Abismo"), 0x050A17, 0x0D1B3A, [0x2F6BFF, 0x14B8A6], [0x6BA4FF, 0x5EEAD4], 73),
        noche("boreal", L("Boreal"), 0x04100D, 0x0B2A22, [0x22C55E, 0x0EA5E9], [0x86EFAC, 0x67E8F9], 79),
        noche("magenta", L("Magenta"), 0x0E0614, 0x2A0F33, [0xC026D3, 0x6D28D9], [0xF0ABFC, 0xA78BFA], 83),
        noche("ambar", L("Ámbar"), 0x0F0A05, 0x2B1A08, [0xF59E0B, 0xB45309], [0xFCD34D, 0xFB923C], 89),
        noche("grafito", L("Grafito"), 0x0D0E11, 0x1F2229, [0x6B7280, 0x374151], [0xE5E7EB, 0x9CA3AF], 97),
        noche("cosmos", L("Cosmos"), 0x07051A, 0x1B1446, [0x7C3AED, 0xEC4899], [0xC4B5FD, 0xF9A8D4], 101),
        noche("marea", L("Marea"), 0x03111A, 0x08303F, [0x0891B2, 0x0E7C86], [0x67E8F9, 0x99F6E4], 103),
    ]

    private static let recetas: [String: (fondo: FondoPropio, receta: Receta)] =
        Dictionary(uniqueKeysWithValues: catalogo.map { ($0.fondo.id, $0) })

    private enum Receta {
        case aurora(colores: [ColorMaqueta], semilla: UInt32)
        case ondas(cielo: [ColorMaqueta], capas: [ColorMaqueta], semilla: UInt32, oscuro: Bool)
        case noche(base: ColorMaqueta, fondo2: ColorMaqueta, brillo: [ColorMaqueta], cinta: [ColorMaqueta], semilla: UInt32)

        /// El alfa del grano de cada categoría (`PALETA` de la maqueta).
        var grano: Double {
            switch self {
            case .aurora: return 0.06
            case .ondas: return 0.05
            case .noche: return 0.08
            }
        }
    }

    private static func aurora(_ id: String, _ nombre: String, _ c: [UInt32], _ semilla: UInt32) -> (FondoPropio, Receta) {
        (FondoPropio(id: "aurora:" + id, nombre: nombre, categoria: .aurora), .aurora(colores: c.map(ColorMaqueta.init), semilla: semilla))
    }

    private static func ondas(_ id: String, _ nombre: String, _ cielo: [UInt32], _ capas: [UInt32], _ semilla: UInt32,
                              oscuro: Bool = false) -> (FondoPropio, Receta) {
        (FondoPropio(id: "ondas:" + id, nombre: nombre, categoria: .ondas),
         .ondas(cielo: cielo.map(ColorMaqueta.init), capas: capas.map(ColorMaqueta.init), semilla: semilla, oscuro: oscuro))
    }

    private static func noche(_ id: String, _ nombre: String, _ base: UInt32, _ fondo2: UInt32, _ brillo: [UInt32],
                              _ cinta: [UInt32], _ semilla: UInt32) -> (FondoPropio, Receta) {
        (FondoPropio(id: "noche:" + id, nombre: nombre, categoria: .noche),
         .noche(base: ColorMaqueta(base), fondo2: ColorMaqueta(fondo2), brillo: brillo.map(ColorMaqueta.init),
                cinta: cinta.map(ColorMaqueta.init), semilla: semilla))
    }

    // MARK: Recetas

    private static func pintarAurora(_ c: CGContext, _ lienzo: CGSize, colores: [ColorMaqueta], semilla: UInt32) {
        let w = Double(lienzo.width), h = Double(lienzo.height), d = max(w, h)
        var r = AleatorioMaqueta(semilla: semilla)
        lineal(c, desde: CGPoint(x: 0, y: 0), hasta: CGPoint(x: w, y: h), [(0, colores[0].cg()), (1, colores[1].cg())])
        for i in 0..<7 {
            let col = colores[(i + 2) % colores.count]
            let x = (0.06 + r.siguiente() * 0.88) * w, y = (0.06 + r.siguiente() * 0.88) * h
            let radio = d * (0.26 + r.siguiente() * 0.3)
            radial(c, centro: CGPoint(x: x, y: y), desde: 0, hasta: radio, [(0, col.cg(0.88)), (0.5, col.cg(0.36)), (1, col.cg(0))])
        }
        radial(c, centro: CGPoint(x: w * 0.26, y: h * 0.16), desde: 0, hasta: d * 0.55,
               [(0, ColorMaqueta.blanco.cg(0.2)), (1, ColorMaqueta.blanco.cg(0))])
    }

    private static func pintarOndas(_ c: CGContext, _ lienzo: CGSize, cielo: [ColorMaqueta], capas: [ColorMaqueta],
                                    semilla: UInt32, oscuro: Bool) {
        let w = Double(lienzo.width), h = Double(lienzo.height)
        var r = AleatorioMaqueta(semilla: semilla)
        lineal(c, desde: CGPoint(x: 0, y: 0), hasta: CGPoint(x: 0, y: h), [(0, cielo[0].cg()), (1, cielo[1].cg())])
        let brilloSol = oscuro ? ColorMaqueta(0xA0AAFF).cg(0.22) : ColorMaqueta.blanco.cg(0.6)
        radial(c, centro: CGPoint(x: w * 0.74, y: h * 0.22), desde: 0, hasta: max(w, h) * 0.5,
               [(0, brilloSol), (1, ColorMaqueta.blanco.cg(0))])
        for (i, col) in capas.enumerated() {
            let base = h * (0.3 + Double(i) * 0.15), a = h * (0.04 + 0.012 * Double(i))
            let f = 0.55 + r.siguiente() * 0.5, ph = r.siguiente() * 6.283, ph2 = r.siguiente() * 6.283
            let yEn = { (x: Double) in
                base + a * sin(x / w * 6.283 * f + ph) + a * 0.42 * sin(x / w * 6.283 * f * 2.3 + ph2) - (x / w - 0.5) * h * 0.15
            }
            let traza = CGMutablePath()
            for k in 0...72 {
                let x = Double(k) / 72 * w
                if k == 0 { traza.move(to: CGPoint(x: x, y: yEn(x))) } else { traza.addLine(to: CGPoint(x: x, y: yEn(x))) }
            }
            let relleno = traza.mutableCopy()!
            relleno.addLine(to: CGPoint(x: w + 2, y: h + 2))
            relleno.addLine(to: CGPoint(x: -2, y: h + 2))
            relleno.closeSubpath()

            // La capa con su sombra hacia arriba. El desplazamiento de la sombra no sigue la transformación del contexto:
            // con el contexto volteado, su y lleva el signo contrario al de la maqueta (shadowOffsetY = -H·0,012).
            c.saveGState()
            c.setShadow(offset: CGSize(width: 0, height: h * 0.012), blur: h * 0.05,
                        color: ColorMaqueta.negro.cg(oscuro ? 0.4 : 0.2))
            c.beginTransparencyLayer(in: relleno.boundingBox, auxiliaryInfo: nil)
            c.addPath(relleno)
            c.clip()
            lineal(c, desde: CGPoint(x: 0, y: base - a * 2 - h * 0.1), hasta: CGPoint(x: 0, y: h),
                   [(0, col.aclarado(0.16).cg()), (0.42, col.cg()), (1, col.oscurecido(0.28).cg())])
            c.endTransparencyLayer()
            c.restoreGState()

            c.saveGState()
            c.addPath(traza)
            c.setStrokeColor(ColorMaqueta.blanco.cg(oscuro ? 0.1 : 0.24))
            c.setLineWidth(max(1, h * 0.0028))
            c.strokePath()
            c.restoreGState()
        }
    }

    private static func pintarNoche(_ c: CGContext, _ lienzo: CGSize, base: ColorMaqueta, fondo2: ColorMaqueta,
                                    brillo: [ColorMaqueta], cinta: [ColorMaqueta], semilla: UInt32) {
        let w = Double(lienzo.width), h = Double(lienzo.height), d = max(w, h)
        var r = AleatorioMaqueta(semilla: semilla)
        c.setFillColor(base.cg())
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        radial(c, centro: CGPoint(x: w * 0.5, y: h * 1.15), desde: 0, hasta: d * 0.95, [(0, fondo2.cg()), (1, fondo2.cg(0))])
        let x0 = 0.2 + r.siguiente() * 0.1, x1 = 0.78 + r.siguiente() * 0.08
        for (x, y, radio, i) in [(x0, 0.26, 0.42, 0), (x1, 0.74, 0.48, 1)] {
            radial(c, centro: CGPoint(x: w * x, y: h * y), desde: 0, hasta: d * radio, [(0, brillo[i].cg(0.4)), (1, brillo[i].cg(0))])
        }
        let j = (0..<4).map { _ in (r.siguiente() - 0.5) * 0.12 }

        // Dos cintas en X: cruzan detrás de la pantalla y asoman en las cuatro esquinas y en los costados.
        // `puntos(t)` da los cuatro puntos de la curva número t (0…1) en fracciones del lienzo.
        func pintarCinta(_ n: Int, alfa: Double, ancho: Double, de c0: ColorMaqueta, a c1: ColorMaqueta,
                         _ puntos: (Double) -> [(Double, Double)]) {
            c.setLineWidth(max(0.9, h * ancho))
            for k in 0..<n {
                let t = Double(k) / Double(n - 1)
                let a = alfa * (0.35 + 0.65 * pow(1 - abs(t - 0.5) * 2, 1.1))
                let p = puntos(t).map { CGPoint(x: w * $0.0, y: h * $0.1) }
                c.setStrokeColor(c0.mezclado(con: c1, t).cg(a))
                c.move(to: p[0])
                c.addCurve(to: p[3], control1: p[1], control2: p[2])
                c.strokePath()
            }
        }
        c.saveGState()
        c.setBlendMode(.plusLighter)
        pintarCinta(56, alfa: 0.3, ancho: 0.0042, de: cinta[0], a: cinta[1]) { t in
            [(-0.06, 1.08 - 0.42 * t + j[0]), (0.22 + j[1], 0.98 - 0.92 * t), (0.72 + j[2], 0.12 + 0.62 * t), (1.06, -0.1 + 0.42 * t + j[3])]
        }
        pintarCinta(36, alfa: 0.17, ancho: 0.0034, de: cinta[1], a: cinta[0]) { t in
            [(-0.06, -0.08 + 0.36 * t), (0.3, 0.16 + 0.55 * t), (0.76, 1.02 - 0.6 * t), (1.06, 0.74 + 0.36 * t)]
        }
        c.restoreGState()

        for (x, y) in [(0.07, 0.84), (0.93, 0.14)] {
            radial(c, centro: CGPoint(x: w * x, y: h * y), desde: 0, hasta: d * 0.2, [(0, brillo[0].cg(0.28)), (1, brillo[0].cg(0))])
        }
        radial(c, centro: CGPoint(x: w / 2, y: h / 2), desde: d * 0.3, hasta: d * 0.8,
               [(0, ColorMaqueta.negro.cg(0)), (1, ColorMaqueta.negro.cg(0.38))])
    }

    // MARK: Grano

    /// `TEX_GRANO` de la maqueta: 160 × 160 grises, un valor del aleatorio con semilla 5 por píxel.
    private static let texturaGrano: CGImage? = {
        let lado = 160
        var r = AleatorioMaqueta(semilla: 5)
        var px = [UInt8](repeating: 255, count: lado * lado * 4)
        for i in stride(from: 0, to: px.count, by: 4) {
            let v = UInt8(redondeoMaqueta(r.siguiente() * 255))
            px[i] = v; px[i + 1] = v; px[i + 2] = v
        }
        guard let datos = CGDataProvider(data: Data(px) as CFData) else { return nil }
        return CGImage(width: lado, height: lado, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: lado * 4, space: sRGB,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: datos,
                       decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }()

    /// La textura repetida desde la esquina superior izquierda, en modo `overlay`.
    private static func pintarGrano(_ c: CGContext, _ lienzo: CGSize, alfa: Double) {
        guard let tex = texturaGrano else { return }
        let lado = Double(tex.width)
        c.saveGState()
        c.setBlendMode(.overlay)
        c.setAlpha(alfa)
        c.interpolationQuality = .none
        for y in stride(from: 0, to: Double(lienzo.height), by: lado) {
            for x in stride(from: 0, to: Double(lienzo.width), by: lado) {
                // `draw` pone la primera fila de la imagen arriba solo si se deshace el volteo localmente.
                c.saveGState()
                c.translateBy(x: x, y: y + lado)
                c.scaleBy(x: 1, y: -1)
                c.draw(tex, in: CGRect(x: 0, y: 0, width: lado, height: lado))
                c.restoreGState()
            }
        }
        c.restoreGState()
    }

    // MARK: Degradados

    private static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    private static func degradado(_ paradas: [(Double, CGColor)]) -> CGGradient? {
        CGGradient(colorsSpace: sRGB, colors: paradas.map { $0.1 } as CFArray, locations: paradas.map { CGFloat($0.0) })
    }

    /// Un degradado lineal sobre todo el lienzo (o el recorte vigente), extendido antes y después como el canvas.
    private static func lineal(_ c: CGContext, desde: CGPoint, hasta: CGPoint, _ paradas: [(Double, CGColor)]) {
        guard let g = degradado(paradas) else { return }
        c.drawLinearGradient(g, start: desde, end: hasta, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    /// Un degradado radial sobre todo el lienzo; sigue pintando su último color después del radio, como el canvas.
    private static func radial(_ c: CGContext, centro: CGPoint, desde r0: Double, hasta r1: Double, _ paradas: [(Double, CGColor)]) {
        guard let g = degradado(paradas) else { return }
        c.drawRadialGradient(g, startCenter: centro, startRadius: r0, endCenter: centro, endRadius: r1,
                             options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
}

/// `Math.round` de JavaScript: redondea las mitades hacia arriba.
private func redondeoMaqueta(_ v: Double) -> Double { (v + 0.5).rounded(.down) }

/// Un color de la maqueta con canales enteros de 0 a 255, como `hexRgb`.
private struct ColorMaqueta {
    let r, g, b: Double

    init(_ hex: UInt32) {
        r = Double(hex >> 16 & 255); g = Double(hex >> 8 & 255); b = Double(hex & 255)
    }
    private init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }

    static let blanco = ColorMaqueta(0xFFFFFF)
    static let negro = ColorMaqueta(0x000000)

    /// `mezclar` de la maqueta: interpola y redondea cada canal como `rgbHex`.
    func mezclado(con otro: ColorMaqueta, _ t: Double) -> ColorMaqueta {
        let canal = { (a: Double, b: Double) in redondeoMaqueta(min(255, max(0, a + (b - a) * t))) }
        return ColorMaqueta(r: canal(r, otro.r), g: canal(g, otro.g), b: canal(b, otro.b))
    }
    func aclarado(_ t: Double) -> ColorMaqueta { mezclado(con: .blanco, t) }
    func oscurecido(_ t: Double) -> ColorMaqueta { mezclado(con: .negro, t) }

    /// El color en sRGB con el alfa dado (`hexA`).
    func cg(_ alfa: Double = 1) -> CGColor {
        CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: alfa)
    }
}
