import Foundation
import CoreGraphics

/// Lo que el intérprete no entiende o no pudo leer.
enum ErrorTrazado: Error, Equatable {
    case comando(String)        // un comando de trazado que no está en el subconjunto
    case numero(String)         // un número que no se pudo leer, con lo que quedaba
    case transformacion(String)
    case color(String)
    case etiqueta(String)       // un elemento que no es g ni path
    case atributo(String)       // un atributo o un valor fuera del subconjunto
    case xml
}

/// Un `<path>` ya interpretado, con la transformación aplicada al trazado.
struct CapaTrazo {
    let trazado: CGPath
    let relleno: CGColor?            // nil con fill="none"
    let parImpar: Bool               // fill-rule="evenodd"
    let trazo: CGColor?              // nil sin stroke o con stroke="none"
    let grosor: Double               // stroke-width, en unidades de la caja (1 por defecto)
    let extremoRedondo: Bool         // stroke-linecap="round"
    let unionRedonda: Bool           // stroke-linejoin="round"
}

/// Intérprete del subconjunto de SVG que usa el arte de los cursores: `g` y `path` con
/// `M L H V C Q A Z`, transformaciones `translate`, `rotate` y `scale`, y colores simples.
enum TrazadosSVG {
    static func capas(_ svg: String) throws -> [CapaTrazo] {
        let lector = LectorCapas()
        let analizador = XMLParser(data: Data("<svg>\(svg)</svg>".utf8))
        analizador.delegate = lector
        if !analizador.parse() {
            throw lector.error ?? ErrorTrazado.xml
        }
        if let e = lector.error { throw e }
        return lector.capas
    }

    static func trazado(_ d: String) throws -> CGPath {
        var l = Lector(Array(d.unicodeScalars))
        let p = CGMutablePath()
        var actual = CGPoint.zero
        var inicio = CGPoint.zero
        var ordena: Character? = nil
        l.saltarEspacios()
        while !l.fin {
            if let c = l.comandoSiguiente() {
                ordena = c
                // Se compara antes de pasar a mayúscula: "ß".uppercased() es "SS" y no cabe en un Character.
                guard "MLHVCQAZmlhvcqaz".contains(c) else { throw ErrorTrazado.comando(String(c)) }
                if c == "Z" || c == "z" {
                    p.closeSubpath()
                    actual = inicio
                    l.saltarEspacios()
                    continue
                }
            } else if ordena == nil || ordena == "Z" || ordena == "z" {
                throw ErrorTrazado.numero(l.resto)
            }
            let c = ordena!     // sin comando previo, la rama de arriba ya lanzó
            let rel = c.isLowercase
            let base = rel ? actual : .zero
            switch Character(c.uppercased()) {
            case "M":
                let q = CGPoint(x: base.x + (try l.numero()), y: base.y + (try l.numero()))
                p.move(to: q); actual = q; inicio = q
                ordena = rel ? "l" : "L"        // los pares siguientes son rectas
            case "L":
                let q = CGPoint(x: base.x + (try l.numero()), y: base.y + (try l.numero()))
                p.addLine(to: q); actual = q
            case "H":
                let q = CGPoint(x: base.x + (try l.numero()), y: actual.y)
                p.addLine(to: q); actual = q
            case "V":
                let q = CGPoint(x: actual.x, y: base.y + (try l.numero()))
                p.addLine(to: q); actual = q
            case "C":
                let c1 = CGPoint(x: base.x + (try l.numero()), y: base.y + (try l.numero()))
                let c2 = CGPoint(x: base.x + (try l.numero()), y: base.y + (try l.numero()))
                let q = CGPoint(x: base.x + (try l.numero()), y: base.y + (try l.numero()))
                p.addCurve(to: q, control1: c1, control2: c2); actual = q
            case "Q":
                let c1 = CGPoint(x: base.x + (try l.numero()), y: base.y + (try l.numero()))
                let q = CGPoint(x: base.x + (try l.numero()), y: base.y + (try l.numero()))
                p.addQuadCurve(to: q, control: c1); actual = q
            default: // "A"
                let rx = try l.numero(), ry = try l.numero(), giro = try l.numero()
                let grande = try l.bandera(), barrido = try l.bandera()
                let q = CGPoint(x: base.x + (try l.numero()), y: base.y + (try l.numero()))
                arco(p, desde: actual, a: q, rx: rx, ry: ry, giro: giro, grande: grande, barrido: barrido)
                actual = q
            }
            l.saltarEspacios()
        }
        return p
    }

    /// Arco de extremos a centro (SVG 1.1, F.6.5), con radios agrandados si no alcanzan (F.6.6).
    private static func arco(_ p: CGMutablePath, desde a: CGPoint, a b: CGPoint, rx rx0: Double, ry ry0: Double,
                             giro: Double, grande: Bool, barrido: Bool) {
        var rx = abs(rx0), ry = abs(ry0)
        if a == b { return }
        if rx == 0 || ry == 0 { p.addLine(to: b); return }
        let phi = giro * .pi / 180
        let cosP = cos(phi), sinP = sin(phi)
        let dx = (a.x - b.x) / 2, dy = (a.y - b.y) / 2
        let x1 = cosP * dx + sinP * dy
        let y1 = -sinP * dx + cosP * dy
        let lambda = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry)
        if lambda > 1 { let s = lambda.squareRoot(); rx *= s; ry *= s }
        let num = rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1
        let den = rx * rx * y1 * y1 + ry * ry * x1 * x1
        var k = den == 0 ? 0 : max(0, num / den).squareRoot()
        if grande == barrido { k = -k }
        let cxp = k * rx * y1 / ry
        let cyp = -k * ry * x1 / rx
        let cx = cosP * cxp - sinP * cyp + (a.x + b.x) / 2
        let cy = sinP * cxp + cosP * cyp + (a.y + b.y) / 2
        let t1 = atan2((y1 - cyp) / ry, (x1 - cxp) / rx)
        let t2 = atan2((-y1 - cyp) / ry, (-x1 - cxp) / rx)
        var delta = t2 - t1
        if barrido && delta < 0 { delta += 2 * .pi }
        if !barrido && delta > 0 { delta -= 2 * .pi }
        let t = CGAffineTransform(translationX: cx, y: cy).rotated(by: phi).scaledBy(x: rx, y: ry)
        p.addRelativeArc(center: .zero, radius: 1, startAngle: t1, delta: delta, transform: t)
    }

    static func transformacion(_ s: String) throws -> CGAffineTransform {
        var resultado = CGAffineTransform.identity
        var l = Lector(Array(s.unicodeScalars))
        l.saltarEspacios()
        while !l.fin {
            var nombre = ""
            while let c = l.actual, c.properties.isAlphabetic { nombre.unicodeScalars.append(c); l.avanzar() }
            l.saltarEspacios()
            guard !nombre.isEmpty, l.actual == "(" else { throw ErrorTrazado.transformacion(s) }
            l.avanzar()
            var args: [Double] = []
            l.reiniciarComa()
            l.saltarEspacios()
            while l.actual != ")" {
                if l.fin { throw ErrorTrazado.transformacion(s) }
                do { args.append(try l.numero()) } catch { throw ErrorTrazado.transformacion(s) }
                l.saltarEspacios()
            }
            l.avanzar()
            let t: CGAffineTransform
            switch (nombre, args.count) {
            case ("translate", 1): t = CGAffineTransform(translationX: args[0], y: 0)
            case ("translate", 2): t = CGAffineTransform(translationX: args[0], y: args[1])
            case ("rotate", 1): t = CGAffineTransform(rotationAngle: args[0] * .pi / 180)
            case ("scale", 1): t = CGAffineTransform(scaleX: args[0], y: args[0])
            case ("scale", 2): t = CGAffineTransform(scaleX: args[0], y: args[1])
            default: throw ErrorTrazado.transformacion(s)
            }
            resultado = t.concatenating(resultado)   // de izquierda a derecha, como SVG
            l.saltarEspacios()
            if l.actual == "," {
                l.avanzar()
                l.saltarEspacios()
                if l.fin { throw ErrorTrazado.transformacion(s) }   // una coma al final no separa nada
            }
        }
        return resultado
    }

    static func color(_ s: String) throws -> CGColor? {
        let t = s.trimmingCharacters(in: .whitespaces)
        let espacio = CGColorSpace(name: CGColorSpace.sRGB)!
        if t == "none" { return nil }
        if t.hasPrefix("#") {
            var h = Array(t.dropFirst())
            guard h.count == 3 || h.count == 6, h.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { throw ErrorTrazado.color(s) }
            if h.count == 3 { h = h.flatMap { [$0, $0] } }
            guard let v = UInt32(String(h), radix: 16) else { throw ErrorTrazado.color(s) }
            let r = Double((v >> 16) & 255) / 255, g = Double((v >> 8) & 255) / 255, b = Double(v & 255) / 255
            return CGColor(colorSpace: espacio, components: [r, g, b, 1])
        }
        if t.hasPrefix("rgba("), t.hasSuffix(")") {
            var l = Lector(Array(t.dropFirst(5).dropLast().unicodeScalars))
            var v: [Double] = []
            do {
                for _ in 0..<4 { v.append(try l.numero()) }
                l.saltarEspacios()
            } catch { throw ErrorTrazado.color(s) }
            guard l.fin, v[0...2].allSatisfy({ $0 >= 0 && $0 <= 255 }), v[3] >= 0, v[3] <= 1 else { throw ErrorTrazado.color(s) }
            return CGColor(colorSpace: espacio, components: [v[0] / 255, v[1] / 255, v[2] / 255, v[3]])
        }
        throw ErrorTrazado.color(s)
    }

    static func dibujar(_ capas: [CapaTrazo], en ctx: CGContext) {
        for capa in capas {
            if let relleno = capa.relleno {
                ctx.beginPath()
                ctx.addPath(capa.trazado)
                ctx.setFillColor(relleno)
                ctx.fillPath(using: capa.parImpar ? .evenOdd : .winding)
            }
            if let trazo = capa.trazo {
                ctx.beginPath()
                ctx.addPath(capa.trazado)
                ctx.setStrokeColor(trazo)
                ctx.setLineWidth(capa.grosor)
                ctx.setLineCap(capa.extremoRedondo ? .round : .butt)
                ctx.setLineJoin(capa.unionRedonda ? .round : .miter)
                ctx.setMiterLimit(4)
                ctx.strokePath()
            }
        }
    }
}

// MARK: Lectura de texto

private struct Lector {
    let t: [Unicode.Scalar]
    var i = 0
    /// Una coma solo vale entre dos números: tras un número o una bandera, no al empezar ni tras un comando.
    private var puedeComa = false
    init(_ t: [Unicode.Scalar]) { self.t = t }

    var fin: Bool { i >= t.count }
    var actual: Unicode.Scalar? { i < t.count ? t[i] : nil }
    var resto: String { var s = String.UnicodeScalarView(); s.append(contentsOf: t[min(i, t.count)...]); return String(s) }
    mutating func avanzar() { i += 1 }

    mutating func saltarEspacios() {
        while let c = actual, c == " " || c == "\n" || c == "\t" || c == "\r" { i += 1 }
    }
    mutating func reiniciarComa() { puedeComa = false }
    /// Si lo que viene es una letra, la consume y la devuelve como comando.
    mutating func comandoSiguiente() -> Character? {
        guard let c = actual, c.properties.isAlphabetic else { return nil }
        i += 1
        saltarEspacios()
        puedeComa = false
        return Character(c)
    }

    /// Salta espacios y la coma que separa dos números. Devuelve dónde empezó la coma, si la hubo.
    private mutating func separador() throws -> Int? {
        saltarEspacios()
        guard actual == "," else { return nil }
        guard puedeComa else { throw ErrorTrazado.numero(resto) }
        let coma = i
        i += 1
        saltarEspacios()
        return coma
    }

    /// El error de un número que no se pudo leer. Si lo que falta viene tras una coma (y no es otra coma),
    /// la sobrante es esa coma y el resto parte de ella.
    private mutating func fallo(desde inicio: Int, coma: Int?) -> ErrorTrazado {
        let otraComa = inicio < t.count && t[inicio] == ","
        i = (coma != nil && !otraComa) ? coma! : inicio
        return ErrorTrazado.numero(resto)
    }

    private func esDigito(_ c: Unicode.Scalar?) -> Bool { c.map { $0.value >= 48 && $0.value <= 57 } ?? false }

    mutating func numero() throws -> Double {
        let coma = try separador()
        let inicio = i
        if actual == "+" || actual == "-" { i += 1 }
        var digitos = 0
        while esDigito(actual) { i += 1; digitos += 1 }
        if actual == "." {
            i += 1
            while esDigito(actual) { i += 1; digitos += 1 }
        }
        guard digitos > 0 else { throw fallo(desde: inicio, coma: coma) }
        if actual == "e" || actual == "E" {
            let antes = i
            i += 1
            if actual == "+" || actual == "-" { i += 1 }
            if esDigito(actual) { while esDigito(actual) { i += 1 } } else { i = antes }
        }
        var s = String.UnicodeScalarView(); s.append(contentsOf: t[inicio..<i])
        guard let v = Double(String(s)), v.isFinite else { throw fallo(desde: inicio, coma: coma) }
        puedeComa = true
        return v
    }

    /// Bandera de arco: un solo 0 o 1, que puede ir pegada a lo siguiente.
    mutating func bandera() throws -> Bool {
        let coma = try separador()
        guard let c = actual, c == "0" || c == "1" else { throw fallo(desde: i, coma: coma) }
        i += 1
        puedeComa = true
        return c == "1"
    }
}

// MARK: Recorrido del XML

private final class LectorCapas: NSObject, XMLParserDelegate {
    var capas: [CapaTrazo] = []
    var error: ErrorTrazado?
    private var pila: [CGAffineTransform] = []
    private var profundidad = 0

    func parser(_ parser: XMLParser, didStartElement nombre: String, namespaceURI: String?,
                qualifiedName: String?, attributes a: [String: String]) {
        profundidad += 1
        if profundidad == 1 { return }      // el <svg> que envuelve el fragmento
        do {
            let padre = pila.last ?? .identity
            switch nombre {
            case "g":
                if let otro = a.keys.sorted().first(where: { $0 != "transform" }) { throw ErrorTrazado.atributo(otro) }
                let local = try a["transform"].map { try TrazadosSVG.transformacion($0) } ?? .identity
                pila.append(local.concatenating(padre))
            case "path":
                pila.append(padre)
                capas.append(try capa(a, padre))
            default:
                throw ErrorTrazado.etiqueta(nombre)
            }
        } catch let e as ErrorTrazado {
            error = e
            parser.abortParsing()
        } catch {
            self.error = .xml
            parser.abortParsing()
        }
    }

    func parser(_ parser: XMLParser, didEndElement nombre: String, namespaceURI: String?, qualifiedName: String?) {
        if profundidad > 1 { pila.removeLast() }
        profundidad -= 1
    }

    private static let atributosPath: Set<String> = ["d", "fill", "fill-rule", "stroke", "stroke-width",
                                                     "stroke-linecap", "stroke-linejoin", "opacity"]

    private func numero(_ s: String?, por valor: Double) throws -> Double {
        guard let s = s else { return valor }
        var l = Lector(Array(s.unicodeScalars))
        let v = try l.numero()
        l.saltarEspacios()
        guard l.fin else { throw ErrorTrazado.numero(l.resto) }
        return v
    }

    private func capa(_ a: [String: String], _ t: CGAffineTransform) throws -> CapaTrazo {
        if let otro = a.keys.sorted().first(where: { !LectorCapas.atributosPath.contains($0) }) {
            throw ErrorTrazado.atributo(otro)
        }
        func opcion(_ clave: String, _ permitidos: [String]) throws -> String? {
            guard let v = a[clave] else { return nil }
            guard permitidos.contains(v) else { throw ErrorTrazado.atributo("\(clave)=\(v)") }
            return v
        }
        let regla = try opcion("fill-rule", ["evenodd", "nonzero"])
        let extremo = try opcion("stroke-linecap", ["round", "butt"])
        let union = try opcion("stroke-linejoin", ["round", "miter"])
        let base = try TrazadosSVG.trazado(a["d"] ?? "")
        let trazado = CGMutablePath()
        trazado.addPath(base, transform: t)
        let opacidad = try numero(a["opacity"], por: 1)
        guard opacidad >= 0, opacidad <= 1 else { throw ErrorTrazado.atributo("opacity=\(a["opacity"] ?? "")") }
        let grosor = try numero(a["stroke-width"], por: 1)
        guard grosor >= 0 else { throw ErrorTrazado.atributo("stroke-width=\(a["stroke-width"] ?? "")") }
        let escala = abs(t.a * t.d - t.b * t.c).squareRoot()
        func conAlfa(_ c: CGColor?) -> CGColor? { c?.copy(alpha: c!.alpha * CGFloat(opacidad)) }
        let relleno = conAlfa(try TrazadosSVG.color(a["fill"] ?? "#000"))
        let trazo = conAlfa(try a["stroke"].map { try TrazadosSVG.color($0) } ?? nil)
        return CapaTrazo(trazado: trazado, relleno: relleno, parImpar: regla == "evenodd",
                         trazo: trazo, grosor: grosor * escala,
                         extremoRedondo: extremo == "round", unionRedonda: union == "round")
    }
}
