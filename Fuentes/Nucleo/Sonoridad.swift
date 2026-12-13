// Sonoridad según BS.1770 a 48 kHz: el filtro K, las energías de 10 ms y la integrada con sus dos
// compuertas, más el byte de nivel de la caché de niveles (decisiones 16 y 17 del plan 6).
// No depende de ningún otro archivo del Núcleo: `herramientas/musica/medir` lo compila con su propio
// código, así el cruce con ffmpeg prueba el mismo medidor que usa Seer.

import Foundation

/// Filtro K de BS.1770 a 48 kHz: el estante de cabeza y el paso alto RLB, dos biquads en serie.
/// Trabaja en Double (forma directa II transpuesta).
struct FiltroK {
    // estante: b = [1.53512485958697, −2.69169618940638, 1.19839281085285], a = [1, −1.69065929318241, 0.73248077421585]
    private static let eb0 = 1.53512485958697, eb1 = -2.69169618940638, eb2 = 1.19839281085285
    private static let ea1 = -1.69065929318241, ea2 = 0.73248077421585
    // paso alto: b = [1, −2, 1], a = [1, −1.99004745483398, 0.99007225036621]
    private static let pa1 = -1.99004745483398, pa2 = 0.99007225036621

    private var e1 = 0.0, e2 = 0.0
    private var p1 = 0.0, p2 = 0.0

    @inline(__always)
    mutating func procesar(_ x: Float) -> Double {
        let u = Double(x)
        let y = FiltroK.eb0 * u + e1
        e1 = FiltroK.eb1 * u - FiltroK.ea1 * y + e2
        e2 = FiltroK.eb2 * u - FiltroK.ea2 * y
        let z = y + p1
        p1 = -2 * y - FiltroK.pa1 * z + p2
        p2 = y - FiltroK.pa2 * z
        return z
    }
}

/// Mide en flujo: cada canal pasa por su filtro K y cada 480 cuadros (10 ms) se cierra una energía,
/// la suma de los cuadrados medios de los canales (pesos G = 1). Un resto de menos de 10 ms al final
/// no cuenta.
struct MedidorSonoridad {
    static let cuadrosPorEnergia = 480

    private var filtros: [FiltroK]
    private var suma = 0.0
    private var enCurso = 0
    private(set) var energias10ms: [Double] = []

    init(canales: Int) {
        filtros = [FiltroK](repeating: FiltroK(), count: max(1, canales))
    }

    /// Un puntero por canal, con `cuadros` muestras cada uno.
    mutating func agregar(_ canales: [UnsafePointer<Float>], cuadros: Int) {
        let n = min(canales.count, filtros.count)
        var i = 0
        while i < cuadros {
            let k = min(cuadros - i, MedidorSonoridad.cuadrosPorEnergia - enCurso)
            for c in 0..<n {
                var f = filtros[c]
                let x = canales[c] + i
                var s = 0.0
                for j in 0..<k {
                    let y = f.procesar(x[j])
                    s += y * y
                }
                filtros[c] = f
                suma += s
            }
            enCurso += k
            i += k
            if enCurso == MedidorSonoridad.cuadrosPorEnergia {
                energias10ms.append(suma / Double(MedidorSonoridad.cuadrosPorEnergia))
                suma = 0
                enCurso = 0
            }
        }
    }

    /// La integrada de lo medido hasta ahora, en LUFS; nil si ningún bloque pasa −70 LUFS.
    var integrada: Double? { sonoridadIntegrada(energias10ms: energias10ms) }
}

/// Integrada de BS.1770 desde energías de 10 ms: bloques de 40 energías (400 ms) con paso de 10
/// (100 ms), cada uno con `−0,691 + 10·log10` de su media; compuerta absoluta de −70 LUFS y relativa
/// de −10 LU bajo la media de los que pasan la absoluta (`compuertaAbsoluta`, −70 por defecto). nil si ningún bloque pasa la absoluta.
func sonoridadIntegrada(energias10ms e: [Double], compuertaAbsoluta: Double = -70) -> Double? {
    let porBloque = 40, paso = 10
    guard e.count >= porBloque else { return nil }
    var acumulada = [Double](repeating: 0, count: e.count + 1)
    for i in 0..<e.count { acumulada[i + 1] = acumulada[i] + e[i] }
    var bloques: [Double] = []
    bloques.reserveCapacity((e.count - porBloque) / paso + 1)
    var inicio = 0
    while inicio + porBloque <= e.count {
        bloques.append((acumulada[inicio + porBloque] - acumulada[inicio]) / Double(porBloque))
        inicio += paso
    }
    func lufs(_ z: Double) -> Double { -0.691 + 10 * log10(z) }
    let absolutos = bloques.filter { $0 > 0 && lufs($0) > compuertaAbsoluta }
    guard !absolutos.isEmpty else { return nil }
    let relativa = lufs(absolutos.reduce(0, +) / Double(absolutos.count)) - 10
    let pasan = absolutos.filter { lufs($0) > relativa }
    guard !pasan.isEmpty else { return nil }
    return lufs(pasan.reduce(0, +) / Double(pasan.count))
}

/// Nivel en un byte (decisión 16): `round(2·(nivel + 120))` recortado a 0...255, pasos de 0,5 dB de
/// −120 a +7,5 dB. NaN y −∞ dan 0.
func nivelEnByte(_ db: Double) -> UInt8 {
    if db.isNaN { return 0 }
    let b = (2 * (db + 120)).rounded()
    return UInt8(min(255, max(0, b)))
}

/// El nivel en dB que representa un byte de `nivelEnByte`.
func dbDeByte(_ b: UInt8) -> Double { Double(b) / 2 - 120 }
