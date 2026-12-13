// Azar con semilla: SplitMix64, determinista bit a bit.
// Nunca usa Float.random, SystemRandomNumberGenerator ni el Hasher de Swift
// (que cambia en cada ejecución). Los subgeneradores se derivan de la semilla
// base con un hash propio, así lo que se consume en un lugar no altera otro.

import Foundation

/// Generador SplitMix64 con semilla. Es un valor (struct): copiarlo duplica la secuencia.
struct Azar {
    /// Semilla con la que se creó. `derivar` parte siempre de ella, no del estado actual.
    let semilla: UInt64
    private var estado: UInt64

    init(semilla: UInt64) {
        self.semilla = semilla
        self.estado = semilla
    }

    /// Siguiente entero de 64 bits.
    mutating func siguiente() -> UInt64 {
        estado &+= 0x9E37_79B9_7F4A_7C15
        return Azar.mezclar64(estado)
    }

    /// Real uniforme en [0, 1).
    mutating func unidad() -> Double {
        Double(siguiente() >> 11) * (1.0 / 9_007_199_254_740_992.0)
    }

    /// Real uniforme en [a, b).
    mutating func rango(_ a: Double, _ b: Double) -> Double {
        a + (b - a) * unidad()
    }

    /// Entero uniforme en [a, b], ambos incluidos.
    mutating func entero(_ a: Int, _ b: Int) -> Int {
        if b <= a { return a }
        let n = UInt64(b - a + 1)
        return a + Int(siguiente() % n)
    }

    /// Verdadero con probabilidad p.
    mutating func prob(_ p: Double) -> Bool {
        unidad() < p
    }

    /// +1 o -1 con igual probabilidad.
    mutating func signo() -> Double {
        (siguiente() & 1) == 0 ? 1 : -1
    }

    /// Un elemento al azar (la lista no puede estar vacía: en los estilos son constantes).
    mutating func elegir<T>(_ opciones: [T]) -> T {
        opciones[entero(0, opciones.count - 1)]
    }

    /// Índice al azar según pesos (no negativos; si todos son 0, uniforme).
    mutating func indiceConPesos(_ pesos: [Double]) -> Int {
        var total = 0.0
        for p in pesos { total += max(0, p) }
        if total <= 0 { return entero(0, pesos.count - 1) }
        var x = unidad() * total
        for (i, p) in pesos.enumerated() {
            x -= max(0, p)
            if x < 0 { return i }
        }
        return pesos.count - 1
    }

    /// Elección con pesos: [(opción, peso)].
    mutating func elegirConPesos<T>(_ opciones: [(T, Double)]) -> T {
        opciones[indiceConPesos(opciones.map { $0.1 })].0
    }

    /// Gaussiana (Box-Muller).
    mutating func gaussiana(media: Double = 0, desvio: Double = 1) -> Double {
        let u1 = 1.0 - unidad()          // (0, 1]
        let u2 = unidad()
        let z = (-2.0 * log(u1)).squareRoot() * cos(2.0 * Double.pi * u2)
        return media + desvio * z
    }

    /// Gaussiana recortada a ±limite (útil para humanizar sin valores extremos).
    mutating func gaussianaRecortada(desvio: Double, limite: Double) -> Double {
        min(limite, max(-limite, gaussiana(media: 0, desvio: desvio)))
    }

    /// Baraja en el lugar (Fisher-Yates).
    mutating func barajar<T>(_ a: inout [T]) {
        if a.count < 2 { return }
        for i in stride(from: a.count - 1, to: 0, by: -1) {
            let j = entero(0, i)
            if i != j { a.swapAt(i, j) }
        }
    }

    /// Subgenerador independiente para (semilla base, clave, índices...).
    /// Ej.: `azar.derivar("piano", compas)`. No depende de cuánto se haya consumido.
    func derivar(_ clave: String, _ indices: Int...) -> Azar {
        derivar(clave, indices: indices)
    }

    func derivar(_ clave: String, indices: [Int]) -> Azar {
        var h = Azar.combinar(semilla, Azar.hash(clave))
        for i in indices {
            h = Azar.combinar(h, UInt64(bitPattern: Int64(i)))
        }
        return Azar(semilla: h)
    }

    // MARK: hashing propio (estable entre ejecuciones)

    /// FNV-1a de 64 bits sobre los bytes UTF-8.
    static func hash(_ texto: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in texto.utf8 {
            h ^= UInt64(b)
            h = h &* 0x0000_0100_0000_01B3
        }
        return h
    }

    /// Finalizador de SplitMix64 (mezcla de bits).
    @inline(__always)
    static func mezclar64(_ x: UInt64) -> UInt64 {
        var z = x
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Combina dos valores en uno nuevo, sensible al orden.
    static func combinar(_ a: UInt64, _ b: UInt64) -> UInt64 {
        mezclar64(a ^ mezclar64(b &+ 0x9E37_79B9_7F4A_7C15))
    }
}

/// Ruido blanco rápido para dentro de los bucles por muestra (xorshift32).
/// Determinista; se siembra con un valor derivado de Azar.
struct RuidoRapido {
    private var s: UInt32

    init(semilla: UInt64) {
        let m = Azar.mezclar64(semilla)
        let v = UInt32(truncatingIfNeeded: m ^ (m >> 32))
        s = v == 0 ? 0x9E37_79B9 : v
    }

    /// Uniforme en [-1, 1).
    @inline(__always)
    mutating func siguiente() -> Float {
        s ^= s << 13
        s ^= s >> 17
        s ^= s << 5
        return Float(Int32(bitPattern: s)) * (1.0 / 2_147_483_648.0)
    }

    /// Uniforme en [0, 1).
    @inline(__always)
    mutating func unidad() -> Float {
        s ^= s << 13
        s ^= s >> 17
        s ^= s << 5
        return Float(s >> 8) * (1.0 / 16_777_216.0)
    }
}
