import Foundation

// Los colores de la pestaña Fondo: el hexadecimal que se escribe y se muestra, el HSV del selector (como `hexHsv` y
// `hsvHex` de la maqueta), el degradado que sale de un color (`desdeColor`, en HSL), los preajustes, las muestras y los
// tonos de la maqueta, y cuándo sigue valiendo la base de "Desde un color" (decisión 18).

/// "#RRGGBB", "RRGGBB", "#RGB" o "RGB" (sin espacios a los lados); nil si no.
func rgbaDesdeHex(_ s: String) -> RGBA? {
    var t = Substring(s.trimmingCharacters(in: .whitespaces))
    if t.hasPrefix("#") { t = t.dropFirst() }
    guard t.count == 3 || t.count == 6, t.allSatisfy(\.isHexDigit) else { return nil }
    let cifras = t.count == 3 ? String(t.flatMap { [$0, $0] }) : String(t)
    guard let n = UInt32(cifras, radix: 16) else { return nil }
    return RGBA(r: Double((n >> 16) & 0xFF) / 255, g: Double((n >> 8) & 0xFF) / 255, b: Double(n & 0xFF) / 255, a: 1)
}

/// "#1C1C22": en mayúsculas, cada canal dentro de 0…255 y redondeado. El alfa no cuenta.
func hexDesdeRGBA(_ c: RGBA) -> String {
    "#" + [c.r, c.g, c.b].map { x -> String in
        let cifras = String(canal8(x), radix: 16, uppercase: true)
        return cifras.count < 2 ? "0" + cifras : cifras
    }.joined()
}

/// Un canal de 0 a 1 llevado a 0…255, redondeado como `rgbHex` de la maqueta (un valor que no es número da 0).
private func canal8(_ x: Double) -> Int { x.isNaN ? 0 : Int((min(max(x, 0), 1) * 255).rounded()) }

/// El color redondeado a 8 bits por canal, opaco: lo mismo que muestra su hexadecimal.
private func redondeado(_ r: Double, _ g: Double, _ b: Double) -> RGBA {
    RGBA(r: Double(canal8(r)) / 255, g: Double(canal8(g)) / 255, b: Double(canal8(b)) / 255, a: 1)
}

/// Tono en grados (0…360), saturación y brillo de 0 a 1.
struct HSV: Equatable { var h, s, v: Double }

/// El HSV de un color (`hexHsv` de la maqueta). Un gris tiene tono 0.
func hsv(_ c: RGBA) -> HSV {
    let r = min(max(c.r, 0), 1), g = min(max(c.g, 0), 1), b = min(max(c.b, 0), 1)
    let mx = max(r, g, b), d = mx - min(r, g, b)
    return HSV(h: tono(r, g, b, mx, d), s: mx > 0 ? d / mx : 0, v: mx)
}

/// El color de un HSV (`hsvHex` de la maqueta, sin redondear), opaco.
func rgba(_ c: HSV) -> RGBA {
    let h = (c.h.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
    let s = min(max(c.s, 0), 1), v = min(max(c.v, 0), 1)
    func f(_ n: Double) -> Double {
        let k = (n + h / 60).truncatingRemainder(dividingBy: 6)
        return v - v * s * max(0, min(k, 4 - k, 1))
    }
    return RGBA(r: f(5), g: f(3), b: f(1), a: 1)
}

/// El tono (0…360) de r, g y b con su máximo y su rango, igual en HSV y en HSL; 0 si es un gris.
private func tono(_ r: Double, _ g: Double, _ b: Double, _ mx: Double, _ d: Double) -> Double {
    guard d > 0 else { return 0 }
    let h: Double
    if mx == r { h = ((g - b) / d).truncatingRemainder(dividingBy: 6) }
    else if mx == g { h = (b - r) / d + 2 }
    else { h = (r - g) / d + 4 }
    return h * 60 < 0 ? h * 60 + 360 : h * 60
}

/// Un color en HSL (`hslHex` de la maqueta), redondeado a 8 bits.
private func desdeHSL(_ h0: Double, _ s0: Double, _ l0: Double) -> RGBA {
    let h = (h0.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
    let s = min(max(s0, 0), 1), l = min(max(l0, 0), 1)
    let c = (1 - abs(2 * l - 1)) * s, x = c * (1 - abs((h / 60).truncatingRemainder(dividingBy: 2) - 1)), m = l - c / 2
    let (r, g, b): (Double, Double, Double) = h < 60 ? (c, x, 0) : h < 120 ? (x, c, 0) : h < 180 ? (0, c, x)
        : h < 240 ? (0, x, c) : h < 300 ? (x, 0, c) : (c, 0, x)
    return redondeado(r + m, g + m, b + m)
}

/// La fórmula de la maqueta (`desdeColor`, en HSL): (h−24, min(1, s·1,05), l+0,16 entre 0,3 y 0,82)
/// y (h+30, min(1, s·1,1), l−0,2 entre 0,12 y 0,6). Dos tonos vecinos de la base, uno más claro y otro más hondo,
/// redondeados a 8 bits como el hexadecimal de la maqueta.
func desdeColor(_ base: RGBA) -> (RGBA, RGBA) {
    let r = min(max(base.r, 0), 1), g = min(max(base.g, 0), 1), b = min(max(base.b, 0), 1)
    let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn, l = (mx + mn) / 2
    let s = d > 0 ? d / (1 - abs(2 * l - 1)) : 0
    let h = tono(r, g, b, mx, d)
    return (desdeHSL(h - 24, min(1, s * 1.05), min(max(l + 0.16, 0.3), 0.82)),
            desdeHSL(h + 30, min(1, s * 1.1), min(max(l - 0.2, 0.12), 0.6)))
}

/// "Desde un color" (decisión 18): la base que eligió el panel vale mientras el fondo sea el degradado que sale de ella,
/// con cualquier ángulo. Si un ⌘Z u otro cambio lo deja distinto, no vale (nil) y el panel muestra "Dos colores" con los
/// colores del fondo.
func baseVigente(_ base: RGBA?, en fondo: Fondo) -> RGBA? {
    guard let base, case .degradado(let a, let b, _) = fondo else { return nil }
    let (x, y) = desdeColor(base)
    return hexDesdeRGBA(a) == hexDesdeRGBA(x) && hexDesdeRGBA(b) == hexDesdeRGBA(y) ? base : nil
}

/// Los colores de la maqueta (`PREAJ`, `MUESTRAS` y `TONOS`).
enum ColoresMaqueta {
    /// Los preajustes de degradado; se ven a 135°.
    static let preajustes: [(a: String, b: String, nombre: String)] = [
        ("#2B1E6B", "#0E7C86", L("Seer")), ("#FF7E5F", "#FEB47B", L("Durazno")), ("#4158D0", "#C850C0", L("Neón suave")),
        ("#0F2027", "#2C5364", L("Petróleo")), ("#11998E", "#38EF7D", L("Brote")), ("#FC466B", "#3F5EFB", L("Eléctrico")),
        ("#F7971E", "#FFD200", L("Sol")), ("#232526", "#414345", L("Carbón")),
    ]
    /// Las muestras de la sección Color, en dos filas de ocho.
    static let muestras = [
        "#FFFFFF", "#F2F2F5", "#C7CAD1", "#8E8E93", "#3A3A3F", "#1C1C22", "#0B0B0D", "#E5281F",
        "#FF8A3D", "#F5C542", "#34C77B", "#14B8A6", "#2F6BFF", "#5B4BDB", "#A855F7", "#EC4899",
    ]
    /// Los tonos de "Desde un color".
    static let tonos = ["#E5281F", "#FF8A3D", "#F5C542", "#34C77B", "#14B8A6", "#2F6BFF", "#5B3FD9", "#EC4899"]
}
