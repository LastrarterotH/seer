// Zumbido grave del estilo "Ambient luminoso". Es un instrumento propio del estilo: el motor no
// tiene uno equivalente (su Bajo es una nota que decae, no un pedal que respira).
//
// Cuatro parciales armónicos: fundamental, octava, quinta de arriba y doble octava. Cada parcial
// suena con dos osciladores senoidales apenas desafinados, que baten muy lento, y respira con su
// propio período (todos distintos). Así el color cambia de a poco y nunca queda como un seno quieto.
// La fundamental va al centro (graves en mono); los parciales de arriba se abren un poco en estéreo.
// El ataque de cada nota sale de `color`: 0 = ataqueCorto, 1 = ataqueLargo.

import Foundation

struct AjustesZumbido {
    /// Nivel de los parciales 1 a 4 (fundamental, octava, quinta de arriba, doble octava).
    var parciales: [Double] = [1.0, 0.42, 0.15, 0.06]
    /// Desafinación total en cents entre los dos osciladores de cada parcial (batido lento).
    var batido: Double = 2.4
    /// Nivel del segundo oscilador respecto del primero (0...1): cuánto se nota el batido.
    var nivelSegundo: Double = 0.4
    /// Respiración de cada parcial: profundidad (0...1) y período base en segundos.
    var respiracion: Double = 0.45
    var periodo: Double = 19
    /// Ataque en segundos con color 0 y con color 1 (curva de coseno, sin clic).
    var ataqueCorto: Double = 0.8
    var ataqueLargo: Double = 7
    /// Liberación (T60 en segundos).
    var liberacion: Double = 3.5
    /// Apertura estéreo de los parciales de arriba (0...1).
    var ancho: Double = 0.5
}

final class Zumbido: InstrumentoPolifonico {
    let ajustes: AjustesZumbido

    init(_ ajustes: AjustesZumbido = AjustesZumbido(), polifonia: Int = 4) {
        self.ajustes = ajustes
        super.init(polifonia: polifonia)
    }

    override func crearVoz() -> Voz { VozZumbido(self) }
}

/// Estado de un parcial: dos osciladores (fase en Double) y su respiración.
private struct Parcial {
    var fa = 0.0, fb = 0.0
    var ia = 0.0, ib = 0.0
    var nivel = 0.0
    var lfo = 0.0, lfoInc = 0.0
    var aL: Float = 0, aR: Float = 0, bL: Float = 0, bR: Float = 0
    var g: Float = 0, dg: Float = 0
}

private final class VozZumbido: Voz {
    unowned let inst: Zumbido
    private var ps = [Parcial](repeating: Parcial(), count: 4)
    private var cuantos = 0
    private var amp = 0.0
    private var resp = 0.45
    private var nB: Float = 0.4
    private static let factores = [1.0, 0.73, 1.29, 0.61]

    init(_ inst: Zumbido) { self.inst = inst }

    override func iniciar(_ e: EventoNota) {
        let a = inst.ajustes
        var az = Azar(semilla: e.semilla)
        let f0 = Nota.hz(e.tono)
        let fs = FRECUENCIA_MUESTREO
        cuantos = 0
        var suma = 0.0
        for k in 0..<4 {
            var p = Parcial()
            let fk = f0 * Double(k + 1)
            let nivel = k < a.parciales.count ? a.parciales[k] : 0
            if nivel > 0 && fk < 16000 {
                let c = a.batido * 0.5 * (0.75 + 0.5 * az.unidad())
                p.ia = fk * pow(2.0, -c / 1200) / fs
                p.ib = fk * pow(2.0, c / 1200) / fs
                p.fa = az.unidad()
                p.fb = az.unidad()
                p.nivel = nivel
                let periodo = max(2, a.periodo * VozZumbido.factores[k] * (0.9 + 0.2 * az.unidad()))
                p.lfoInc = 1 / (periodo * fs)
                p.lfo = az.unidad()
                let w = k == 0 ? 0 : min(1, a.ancho * (0.6 + 0.2 * Double(k)))
                let ga = panPotencia(-w), gb = panPotencia(w)
                p.aL = ga.0; p.aR = ga.1
                p.bL = gb.0; p.bR = gb.1
                suma += nivel
                cuantos = k + 1
            }
            ps[k] = p
        }
        resp = min(1, max(0, a.respiracion))
        nB = Float(min(1, max(0, a.nivelSegundo)))
        let v = min(1, max(0, e.velocidad))
        amp = 0.3 * v / max(1, suma)
        let col = min(1, max(0, e.color))
        let ataque = a.ataqueCorto + (a.ataqueLargo - a.ataqueCorto) * col
        env.configurar(ataque: ataque, caida: 1, sostenido: 1, liberacion: a.liberacion, ataqueSuave: true)
        env.disparar()
    }

    /// Ganancia de un parcial según su respiración: entre nivel·(1 − resp) y nivel.
    @inline(__always) private func ganancia(_ p: Parcial) -> Double {
        p.nivel * (1 - resp * 0.5 * (1 + sin(2 * Double.pi * p.lfo)))
    }

    override func generar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ desde: Int, _ hasta: Int) {
        let n = hasta - desde
        if n <= 0 { return }
        // la respiración es lenta: se calcula al principio y al final del tramo y se interpola
        for k in 0..<cuantos {
            let g0 = ganancia(ps[k])
            var f = ps[k].lfo + ps[k].lfoInc * Double(n)
            f -= f.rounded(.down)
            ps[k].lfo = f
            let g1 = ganancia(ps[k])
            ps[k].g = Float(g0)
            ps[k].dg = Float((g1 - g0) / Double(n))
        }
        let t = TablaSeno.compartida.p
        var e = env
        let am = amp
        let nb = nB
        let c = cuantos
        ps.withUnsafeMutableBufferPointer { q in
            var i = desde
            while i < hasta {
                let nv = e.paso()
                if !e.activa {
                    activa = false
                    break
                }
                var sl: Float = 0, sr: Float = 0
                for k in 0..<c {
                    let gk = q[k].g
                    let sa = senoT(t, q[k].fa) * gk
                    let sb = senoT(t, q[k].fb) * gk * nb
                    sl += sa * q[k].aL + sb * q[k].bL
                    sr += sa * q[k].aR + sb * q[k].bR
                    var x = q[k].fa + q[k].ia
                    if x >= 1 { x -= 1 }
                    q[k].fa = x
                    var y = q[k].fb + q[k].ib
                    if y >= 1 { y -= 1 }
                    q[k].fb = y
                    q[k].g = gk + q[k].dg
                }
                let o = Float(am * nv)
                l[i] += sl * o
                r[i] += sr * o
                i += 1
            }
        }
        env = e
    }
}
