// Dinámica: compresor RMS de rodilla suave y limitador con anticipación y detección de pico verdadero.

import Foundation

/// Compresor RMS estéreo enlazado, con rodilla suave (Giannoulis, Massberg y Reiss, 2012).
final class Compresor: Efecto {
    /// Umbral en dBFS.
    var umbral: Double
    /// Relación (2 = 2:1).
    var relacion: Double
    /// Ancho de la rodilla en dB.
    var rodilla: Double
    /// Ataque y liberación en segundos (constantes de tiempo de la ganancia).
    var ataque: Double
    var liberacion: Double
    /// Ventana del detector RMS en segundos.
    var ventanaRMS: Double
    /// Ganancia de compensación en dB.
    var compensacion: Double

    private var e = 0.0
    private var gs = 0.0
    private var aRMS = 0.0, aAt = 0.0, aRel = 0.0
    /// Reducción de ganancia máxima observada (dB, para informes).
    private(set) var reduccionMaxima = 0.0

    init(umbral: Double = -18, relacion: Double = 2, rodilla: Double = 6, ataque: Double = 0.02,
         liberacion: Double = 0.25, ventanaRMS: Double = 0.03, compensacion: Double = 0) {
        self.umbral = umbral
        self.relacion = relacion
        self.rodilla = rodilla
        self.ataque = ataque
        self.liberacion = liberacion
        self.ventanaRMS = ventanaRMS
        self.compensacion = compensacion
    }

    func preparar() {
        e = 0
        gs = 0
        aRMS = coefTau(ventanaRMS)
        aAt = coefTau(max(0.0005, ataque))
        aRel = coefTau(max(0.005, liberacion))
        reduccionMaxima = 0
    }

    @inline(__always) private func curva(_ x: Double) -> Double {
        let T = umbral, R = max(1, relacion), W = max(0, rodilla)
        let d = x - T
        if 2 * d < -W { return x }
        if W > 0 && 2 * abs(d) <= W {
            let z = d + W / 2
            return x + (1 / R - 1) * z * z / (2 * W)
        }
        return T + d / R
    }

    func procesar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int, _ t0: Double) {
        let comp = compensacion
        var ee = e, g = gs
        let ar = aRMS, aa = aAt, al = aRel
        var maxRed = reduccionMaxima
        for i in 0..<n {
            let xl = Double(l[i]), xr = Double(r[i])
            let p = 0.5 * (xl * xl + xr * xr)
            ee = ar * ee + (1 - ar) * p
            let xdb = 10 * log10(ee + 1e-12)
            let objetivo = curva(xdb) - xdb     // ≤ 0
            if objetivo < g { g = aa * g + (1 - aa) * objetivo } else { g = al * g + (1 - al) * objetivo }
            if g < maxRed { maxRed = g }
            let ganancia = Float(pow(10, (g + comp) / 20))
            l[i] = Float(xl) * ganancia
            r[i] = Float(xr) * ganancia
        }
        e = ee
        gs = g
        reduccionMaxima = maxRed
    }
}

/// Limitador estéreo con anticipación. Detecta el pico verdadero (sobremuestreo 4x) y baja la
/// ganancia con una rampa suave que llega a tiempo; luego se recupera lento.
/// Agrega latencia (el motor la compensa en el máster).
final class Limitador: Efecto {
    /// Techo en dBTP (pico verdadero).
    var techo: Double
    /// Anticipación en segundos (largo de la rampa de bajada).
    var anticipacion: Double
    /// Liberación en segundos (constante de tiempo de la recuperación).
    var liberacion: Double

    private static let mitad = 8                   // medio largo del interpolador
    private var L = 240
    private var c: Float = 0.87
    // historia de entrada para el interpolador (por canal)
    private var hl = [Float](repeating: 0, count: 16)
    private var hr = [Float](repeating: 0, count: 16)
    private var hpos = 0
    // coeficientes del interpolador: 3 fases × 16 tomas
    private var fir = [Float](repeating: 0, count: 48)
    // línea de audio retrasada
    private var al = LineaDeRetardo(maximo: 8)
    private var ar = LineaDeRetardo(maximo: 8)
    // mínimo deslizante (deque monótono)
    private var dqV = [Float](repeating: 1, count: 8)
    private var dqI = [Int](repeating: 0, count: 8)
    private var dqCab = 0, dqCola = 0, dqCap = 8
    private var paso = 0
    // recuperación y suavizado en caja
    private var rel: Float = 1
    private var aRel: Float = 0.999
    private var caja = [Float](repeating: 1, count: 8)
    private var cajaPos = 0
    private var suma = 0.0
    /// Reducción máxima observada (dB).
    private(set) var reduccionMaxima = 0.0

    init(techo: Double = -1.3, anticipacion: Double = 0.005, liberacion: Double = 0.12) {
        self.techo = techo
        self.anticipacion = anticipacion
        self.liberacion = liberacion
    }

    var latencia: Int { Limitador.mitad + max(16, Int((anticipacion * FRECUENCIA_MUESTREO).rounded())) - 1 }

    func preparar() {
        L = max(16, Int((anticipacion * FRECUENCIA_MUESTREO).rounded()))
        c = Float(dbALineal(techo))
        // interpolador de sinc con ventana de Blackman, 16 tomas por fase (fases 1/4, 2/4, 3/4)
        let D = Limitador.mitad
        for f in 1...3 {
            let frac = Double(f) / 4.0
            var taps = [Double](repeating: 0, count: 2 * D)
            var s = 0.0
            for j in 0..<(2 * D) {
                // muestra x[m - D + 1 + j], posición relativa al punto m + frac
                let tt = Double(j - D + 1) - frac
                let sinc = tt == 0 ? 1.0 : sin(Double.pi * tt) / (Double.pi * tt)
                let u = (tt + Double(D)) / Double(2 * D)   // 0...1 dentro de la ventana
                let w = 0.42 - 0.5 * cos(2 * Double.pi * u) + 0.08 * cos(4 * Double.pi * u)
                taps[j] = sinc * w
                s += taps[j]
            }
            for j in 0..<(2 * D) { fir[(f - 1) * 16 + j] = Float(taps[j] / s) }
        }
        hl = [Float](repeating: 0, count: 16)
        hr = [Float](repeating: 0, count: 16)
        hpos = 0
        al = LineaDeRetardo(maximo: L + D + 8)
        ar = LineaDeRetardo(maximo: L + D + 8)
        dqCap = L + 4
        dqV = [Float](repeating: 1, count: dqCap)
        dqI = [Int](repeating: 0, count: dqCap)
        dqCab = 0
        dqCola = 0
        paso = 0
        rel = 1
        aRel = Float(coefTau(max(0.01, liberacion)))
        caja = [Float](repeating: 1, count: L)
        cajaPos = 0
        suma = Double(L)
        reduccionMaxima = 0
    }

    func procesar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int, _ t0: Double) {
        let D = Limitador.mitad
        let retardoAudio = D + L - 1
        let cc = c
        var minG: Float = 1
        fir.withUnsafeBufferPointer { h in
            hl.withUnsafeMutableBufferPointer { bl in
                hr.withUnsafeMutableBufferPointer { br in
                    for i in 0..<n {
                        let xl = l[i], xr = r[i]
                        // historia circular de 16 muestras (la más nueva en hpos)
                        bl[hpos] = xl
                        br[hpos] = xr
                        hpos = (hpos + 1) & 15
                        // pico verdadero alrededor de m = (más nueva) - D: muestras m-D+1 ... m+D
                        // en la historia: la más vieja está en hpos
                        var pk = max(abs(bl[(hpos + D - 1) & 15]), abs(br[(hpos + D - 1) & 15]))
                        for f in 0..<3 {
                            var sl: Float = 0, sr: Float = 0
                            let base = f * 16
                            for j in 0..<16 {
                                let idx = (hpos + j) & 15
                                sl += h[base + j] * bl[idx]
                                sr += h[base + j] * br[idx]
                            }
                            pk = max(pk, max(abs(sl), abs(sr)))
                        }
                        let req: Float = pk > cc ? cc / pk : 1
                        // mínimo deslizante de las últimas L ganancias requeridas
                        while dqCola != dqCab {
                            let ult = (dqCola - 1 + dqCap) % dqCap
                            if dqV[ult] >= req { dqCola = ult } else { break }
                        }
                        dqV[dqCola] = req
                        dqI[dqCola] = paso
                        dqCola = (dqCola + 1) % dqCap
                        while dqI[dqCab] <= paso - L { dqCab = (dqCab + 1) % dqCap }
                        let w = dqV[dqCab]
                        // recuperación lenta, bajada inmediata
                        if w < rel { rel = w } else { rel = w + (rel - w) * aRel }
                        // caja de largo L: rampa de bajada que llega a tiempo
                        suma += Double(rel) - Double(caja[cajaPos])
                        caja[cajaPos] = rel
                        cajaPos += 1
                        if cajaPos == L { cajaPos = 0 }
                        let g = Float(suma / Double(L))
                        if g < minG { minG = g }
                        // audio retrasado D + L - 1
                        al.escribir(xl)
                        ar.escribir(xr)
                        l[i] = al.leer(retardoAudio + 1) * g
                        r[i] = ar.leer(retardoAudio + 1) * g
                        paso += 1
                    }
                }
            }
        }
        let red = linealADb(Double(minG))
        if red < reduccionMaxima { reduccionMaxima = red }
    }
}
