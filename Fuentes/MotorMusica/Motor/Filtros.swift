// Filtros: SVF de topología preservada (TPT, Zavalishin/Simper), biquads RBJ y filtro de CC.

import Foundation

// MARK: - SVF (bloque interno, mono)

/// Filtro de estado variable TPT. Estable aunque el corte se mueva rápido.
struct SVF {
    private var k: Float = 1.414
    private var a1: Float = 0
    private var a2: Float = 0
    private var a3: Float = 0
    private var ic1: Float = 0
    private var ic2: Float = 0

    /// hz: corte (se limita a 0,45·fs). q: resonancia (0,5 suave, 0,707 Butterworth, >2 resonante).
    mutating func configurar(_ hz: Double, _ q: Double) {
        let f = min(max(hz, 10), 0.45 * FRECUENCIA_MUESTREO)
        let g = tan(Double.pi * f / FRECUENCIA_MUESTREO)
        let kk = 1.0 / max(q, 0.05)
        let aa1 = 1.0 / (1.0 + g * (g + kk))
        k = Float(kk)
        a1 = Float(aa1)
        a2 = Float(g * aa1)
        a3 = Float(g * g * aa1)
    }

    mutating func reiniciar() {
        ic1 = 0
        ic2 = 0
    }

    @inline(__always) mutating func pasoBajo(_ v0: Float) -> Float {
        let v3 = v0 - ic2
        let v1 = a1 * ic1 + a2 * v3
        let v2 = ic2 + a2 * ic1 + a3 * v3
        ic1 = 2 * v1 - ic1
        ic2 = 2 * v2 - ic2
        return v2
    }

    @inline(__always) mutating func pasoAlto(_ v0: Float) -> Float {
        let v3 = v0 - ic2
        let v1 = a1 * ic1 + a2 * v3
        let v2 = ic2 + a2 * ic1 + a3 * v3
        ic1 = 2 * v1 - ic1
        ic2 = 2 * v2 - ic2
        return v0 - k * v1 - v2
    }

    /// Pasa banda con ganancia 1 en el centro.
    @inline(__always) mutating func pasaBanda(_ v0: Float) -> Float {
        let v3 = v0 - ic2
        let v1 = a1 * ic1 + a2 * v3
        let v2 = ic2 + a2 * ic1 + a3 * v3
        ic1 = 2 * v1 - ic1
        ic2 = 2 * v2 - ic2
        return k * v1
    }
}

// MARK: - Biquad RBJ (bloque interno, Double)

enum TipoBiquad {
    case pasoBajo
    case pasoAlto
    case pasaBanda
    /// Estante grave con ganancia en dB.
    case estanteBajo(Double)
    /// Estante agudo con ganancia en dB.
    case estanteAlto(Double)
    /// Campana (ecualizador paramétrico) con ganancia en dB.
    case campana(Double)
}

struct CoeficientesBiquad {
    var b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0

    /// Fórmulas del "Audio EQ Cookbook" de Robert Bristow-Johnson.
    init(_ tipo: TipoBiquad, _ hz: Double, q: Double = 0.7071) {
        let f = min(max(hz, 5), 0.49 * FRECUENCIA_MUESTREO)
        let w0 = 2 * Double.pi * f / FRECUENCIA_MUESTREO
        let cw = cos(w0), sw = sin(w0)
        let alpha = sw / (2 * max(q, 0.05))
        var b0 = 1.0, b1 = 0.0, b2 = 0.0, a0 = 1.0, a1 = 0.0, a2 = 0.0
        switch tipo {
        case .pasoBajo:
            b0 = (1 - cw) / 2; b1 = 1 - cw; b2 = (1 - cw) / 2
            a0 = 1 + alpha; a1 = -2 * cw; a2 = 1 - alpha
        case .pasoAlto:
            b0 = (1 + cw) / 2; b1 = -(1 + cw); b2 = (1 + cw) / 2
            a0 = 1 + alpha; a1 = -2 * cw; a2 = 1 - alpha
        case .pasaBanda:
            b0 = alpha; b1 = 0; b2 = -alpha
            a0 = 1 + alpha; a1 = -2 * cw; a2 = 1 - alpha
        case .campana(let db):
            let A = pow(10, db / 40)
            b0 = 1 + alpha * A; b1 = -2 * cw; b2 = 1 - alpha * A
            a0 = 1 + alpha / A; a1 = -2 * cw; a2 = 1 - alpha / A
        case .estanteBajo(let db):
            let A = pow(10, db / 40)
            let s = 2 * A.squareRoot() * alpha
            b0 = A * ((A + 1) - (A - 1) * cw + s)
            b1 = 2 * A * ((A - 1) - (A + 1) * cw)
            b2 = A * ((A + 1) - (A - 1) * cw - s)
            a0 = (A + 1) + (A - 1) * cw + s
            a1 = -2 * ((A - 1) + (A + 1) * cw)
            a2 = (A + 1) + (A - 1) * cw - s
        case .estanteAlto(let db):
            let A = pow(10, db / 40)
            let s = 2 * A.squareRoot() * alpha
            b0 = A * ((A + 1) + (A - 1) * cw + s)
            b1 = -2 * A * ((A - 1) + (A + 1) * cw)
            b2 = A * ((A + 1) + (A - 1) * cw - s)
            a0 = (A + 1) - (A - 1) * cw + s
            a1 = 2 * ((A - 1) - (A + 1) * cw)
            a2 = (A + 1) - (A - 1) * cw - s
        }
        self.b0 = b0 / a0; self.b1 = b1 / a0; self.b2 = b2 / a0
        self.a1 = a1 / a0; self.a2 = a2 / a0
    }
}

/// Estado de un biquad en forma directa II transpuesta (Double).
struct EstadoBiquad {
    var z1 = 0.0, z2 = 0.0
    @inline(__always) mutating func procesar(_ x: Double, _ c: CoeficientesBiquad) -> Double {
        let y = c.b0 * x + z1
        z1 = c.b1 * x - c.a1 * y + z2
        z2 = c.b2 * x - c.a2 * y
        return y
    }
}

// MARK: - Efectos de filtro

/// Filtro SVF estéreo con corte y resonancia automatizables. `polos: 4` encadena dos (24 dB/oct).
final class FiltroSVF: Efecto {
    enum Modo { case pasoBajo, pasoAlto, pasaBanda }

    let modo: Modo
    let polos: Int
    /// Corte en Hz (automatizable; usa curva .exponencial en las rampas).
    let corte: Parametro
    /// Resonancia Q (0,5 a 0,707 suave).
    let resonancia: Parametro
    private var f = [SVF](repeating: SVF(), count: 4)

    init(_ modo: Modo, corte: Double, resonancia: Double = 0.707, polos: Int = 2) {
        self.modo = modo
        self.polos = polos == 4 ? 4 : 2
        self.corte = Parametro(corte)
        self.resonancia = Parametro(resonancia)
    }

    var parametros: [Parametro] { [corte, resonancia] }

    func preparar() {
        for i in 0..<4 { f[i].reiniciar() }
    }

    func procesar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int, _ t0: Double) {
        let hz = corte.valor(en: t0 + Double(n) * 0.5 / FRECUENCIA_MUESTREO)
        let q = resonancia.valor(en: t0)
        // con 4 polos, Q de Butterworth de 4.º orden repartida
        let q1 = polos == 4 ? q * 0.7654 : q
        let q2 = polos == 4 ? q * 1.8478 : q
        f[0].configurar(hz, q1); f[1].configurar(hz, q1)
        f[2].configurar(hz, q2); f[3].configurar(hz, q2)
        var a = f[0], b = f[1], c = f[2], d = f[3]
        switch modo {
        case .pasoBajo:
            for i in 0..<n {
                var x = a.pasoBajo(l[i]); var y = b.pasoBajo(r[i])
                if polos == 4 { x = c.pasoBajo(x); y = d.pasoBajo(y) }
                l[i] = x; r[i] = y
            }
        case .pasoAlto:
            for i in 0..<n {
                var x = a.pasoAlto(l[i]); var y = b.pasoAlto(r[i])
                if polos == 4 { x = c.pasoAlto(x); y = d.pasoAlto(y) }
                l[i] = x; r[i] = y
            }
        case .pasaBanda:
            for i in 0..<n {
                l[i] = a.pasaBanda(l[i]); r[i] = b.pasaBanda(r[i])
            }
        }
        f[0] = a; f[1] = b; f[2] = c; f[3] = d
    }
}

/// Biquad estéreo fijo (paso bajo, paso alto, pasa banda, estantes y campana).
final class Biquad: Efecto {
    let tipo: TipoBiquad
    let hz: Double
    let q: Double
    private var c = CoeficientesBiquad(.pasoBajo, 1000)
    private var el = EstadoBiquad()
    private var er = EstadoBiquad()

    init(_ tipo: TipoBiquad, _ hz: Double, q: Double = 0.7071) {
        self.tipo = tipo
        self.hz = hz
        self.q = q
    }

    func preparar() {
        c = CoeficientesBiquad(tipo, hz, q: q)
        el = EstadoBiquad()
        er = EstadoBiquad()
    }

    func procesar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int, _ t0: Double) {
        let cc = c
        var a = el, b = er
        for i in 0..<n {
            l[i] = Float(a.procesar(Double(l[i]), cc))
            r[i] = Float(b.procesar(Double(r[i]), cc))
        }
        el = a; er = b
    }
}

/// Filtro de CC: paso alto de un polo muy bajo (por defecto 5 Hz), en Double.
final class FiltroCC: Efecto {
    let hz: Double
    private var R = 0.9993
    private var xl = 0.0, yl = 0.0, xr = 0.0, yr = 0.0

    init(hz: Double = 5) { self.hz = hz }

    func preparar() {
        R = 1 - 2 * Double.pi * hz / FRECUENCIA_MUESTREO
        xl = 0; yl = 0; xr = 0; yr = 0
    }

    func procesar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int, _ t0: Double) {
        var a = xl, b = yl, c = xr, d = yr
        let k = R
        for i in 0..<n {
            let x = Double(l[i])
            b = x - a + k * b
            a = x
            l[i] = Float(b)
            let y = Double(r[i])
            d = y - c + k * d
            c = y
            r[i] = Float(d)
        }
        xl = a; yl = b; xr = c; yr = d
    }
}
