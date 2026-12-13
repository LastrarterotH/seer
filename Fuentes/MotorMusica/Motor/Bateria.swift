// Batería sintetizada suave: bombo, caja/escobilla, aro, charles y shaker.
// Todo responde a la velocidad (nivel y brillo). Cada golpe es una voz de un disparo.
// `color` (0...1) de la nota cambia el timbre: en el charles abre el sonido (0 cerrado, 1 abierto).

import Foundation

// MARK: - Bombo

struct AjustesBombo {
    /// Tono al golpe y tono final (Hz), y constante de tiempo de la caída de tono (s).
    var tonoInicial: Double = 130
    var tonoFinal: Double = 50
    var caidaTono: Double = 0.04
    /// T60 (s) del cuerpo.
    var decaimiento: Double = 0.75
    /// Nivel del chasquido del mazo (ruido grave y corto).
    var golpe: Double = 0.12
    /// Saturación suave (0 = limpio).
    var calidez: Double = 0.5
}

final class Bombo: InstrumentoPolifonico {
    let ajustes: AjustesBombo
    init(_ ajustes: AjustesBombo = AjustesBombo(), polifonia: Int = 3) {
        self.ajustes = ajustes
        super.init(polifonia: polifonia)
    }
    override func crearVoz() -> Voz { VozBombo(self) }
}

private final class VozBombo: Voz {
    unowned let inst: Bombo
    private var fase = 0.0
    private var f0 = 0.0, f1 = 0.0, eT = 1.0, kT = 0.0
    private var eG: Float = 1, kG: Float = 0, nivG: Float = 0
    private var amp: Float = 0
    private var drive: Float = 0
    private var ruido = RuidoRapido(semilla: 1)
    private var lp = PasoBajo1()
    private var gl: Float = 1, gr: Float = 1

    init(_ inst: Bombo) { self.inst = inst }
    override var unDisparo: Bool { true }

    override func iniciar(_ e: EventoNota) {
        let a = inst.ajustes
        let v = min(1, max(0, e.velocidad))
        f1 = a.tonoFinal * (0.97 + 0.06 * e.color)
        f0 = a.tonoInicial * (0.85 + 0.25 * v)
        eT = 1
        kT = coefTau(a.caidaTono)
        fase = 0
        eG = 1
        kG = Float(coefTau(0.004))
        nivG = Float(a.golpe * (0.4 + 0.6 * v))
        ruido = RuidoRapido(semilla: e.semilla)
        lp = PasoBajo1()
        lp.configurar(2200 + 1500 * v)
        amp = Float(0.55 * (0.15 + 0.85 * pow(v, 1.3)))
        drive = Float(a.calidez)
        env.configurar(ataque: 0.002, caida: a.decaimiento * (0.8 + 0.3 * v), sostenido: 0, liberacion: 0.05)
        env.disparar()
        (gl, gr) = panPotencia(e.pan)
    }

    override func generar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ desde: Int, _ hasta: Int) {
        let t = TablaSeno.compartida.p
        var p = fase, et = eT
        var eg = eG
        var rn = ruido, lpf = lp
        let a0 = f0, a1 = f1, kt = kT, kg = kG, ng = nivG, am = amp, dr = drive, gL = gl, gR = gr
        let fs = FRECUENCIA_MUESTREO
        var e = env
        var i = desde
        while i < hasta {
            let nv = e.paso()
            if !e.activa {
                activa = false
                break
            }
            let f = a1 + (a0 - a1) * et
            var s = senoT(t, p)
            if ng > 0.0001 { s += ng * eg * lpf.procesar(rn.siguiente()) }
            if dr > 0 { s = saturarSuave(s * (1 + dr)) / (1 + 0.3 * dr) }
            let o = s * am * Float(nv)
            l[i] += o * gL
            r[i] += o * gR
            p += f / fs
            if p >= 1 { p -= 1 }
            et *= kt
            eg *= kg
            i += 1
        }
        fase = p
        eT = et
        eG = eg
        ruido = rn
        lp = lpf
        env = e
    }
}

// MARK: - Caja y escobilla

struct AjustesCaja {
    /// Cuerpo: tono (Hz), nivel y constante de tiempo (s).
    var cuerpo: Double = 185
    var nivelCuerpo: Double = 0.45
    var caidaCuerpo: Double = 0.045
    /// Ruido: centro del pasa banda (Hz), Q, ataque (s) y T60 (s).
    var centro: Double = 2400
    var q: Double = 0.7
    var ataque: Double = 0.002
    var decaimiento: Double = 0.32
    /// Paso alto y paso bajo del ruido (Hz): el paso bajo la mantiene suave.
    var pasoAlto: Double = 350
    var pasoBajo: Double = 8000

    /// Caja suave con palillo.
    static let suave = AjustesCaja()
    /// Escobilla: casi sin cuerpo, ataque arrastrado y cola de ruido más larga.
    static let escobilla = AjustesCaja(cuerpo: 165, nivelCuerpo: 0.14, caidaCuerpo: 0.04, centro: 3300, q: 0.5,
                                       ataque: 0.012, decaimiento: 0.42, pasoAlto: 600, pasoBajo: 7000)
}

final class Caja: InstrumentoPolifonico {
    let ajustes: AjustesCaja
    init(_ ajustes: AjustesCaja = .suave, polifonia: Int = 4) {
        self.ajustes = ajustes
        super.init(polifonia: polifonia)
    }
    override func crearVoz() -> Voz { VozCaja(self) }
}

private final class VozCaja: Voz {
    unowned let inst: Caja
    private var fase = 0.0, inc = 0.0
    private var eB: Float = 1, kB: Float = 0, nivB: Float = 0
    private var rampa: Float = 0, incRampa: Float = 0
    private var bp = SVF(), hp = SVF(), lp = SVF()
    private var ruido = RuidoRapido(semilla: 1)
    private var amp: Float = 0
    private var gl: Float = 1, gr: Float = 1

    init(_ inst: Caja) { self.inst = inst }
    override var unDisparo: Bool { true }

    override func iniciar(_ e: EventoNota) {
        let a = inst.ajustes
        let v = min(1, max(0, e.velocidad))
        inc = a.cuerpo * (0.98 + 0.04 * e.color) / FRECUENCIA_MUESTREO
        fase = 0
        eB = 1
        kB = Float(coefTau(a.caidaCuerpo))
        nivB = Float(a.nivelCuerpo)
        rampa = 0
        incRampa = Float(1.0 / (0.002 * FRECUENCIA_MUESTREO))
        bp = SVF()
        bp.configurar(a.centro * (0.8 + 0.35 * v) * (0.95 + 0.1 * e.color), a.q)
        hp = SVF()
        hp.configurar(a.pasoAlto, 0.6)
        lp = SVF()
        lp.configurar(a.pasoBajo * (0.8 + 0.3 * v), 0.6)
        ruido = RuidoRapido(semilla: e.semilla)
        amp = Float(0.5 * (0.12 + 0.88 * pow(v, 1.4)))
        env.configurar(ataque: a.ataque, caida: a.decaimiento * (0.85 + 0.3 * v), sostenido: 0, liberacion: 0.05)
        env.disparar()
        (gl, gr) = panPotencia(e.pan)
    }

    override func generar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ desde: Int, _ hasta: Int) {
        let t = TablaSeno.compartida.p
        var p = fase
        var eb = eB, ra = rampa
        var b = bp, h = hp, lo = lp
        var rn = ruido
        let kb = kB, nb = nivB, ir = incRampa, am = amp, dI = inc, gL = gl, gR = gr
        var e = env
        var i = desde
        while i < hasta {
            let nv = e.paso()
            if !e.activa {
                activa = false
                break
            }
            if ra < 1 { ra = min(1, ra + ir) }
            let ruidoF = lo.pasoBajo(h.pasoAlto(b.pasaBanda(rn.siguiente()))) * 1.8 * Float(nv)
            let cuerpo = senoT(t, p) * nb * eb * ra
            let o = (ruidoF + cuerpo) * am
            l[i] += o * gL
            r[i] += o * gR
            p += dI * Double(1 + 0.15 * eb)
            if p >= 1 { p -= 1 }
            eb *= kb
            i += 1
        }
        fase = p
        eB = eb
        rampa = ra
        bp = b
        hp = h
        lp = lo
        ruido = rn
        env = e
    }
}

// MARK: - Aro (rim click)

struct AjustesAro {
    /// Dos resonadores (Hz y Q) excitados por un golpe corto de ruido.
    var tono: Double = 1700
    var q: Double = 24
    var tono2: Double = 820
    var q2: Double = 12
    /// T60 (s).
    var decaimiento: Double = 0.09
}

final class Aro: InstrumentoPolifonico {
    let ajustes: AjustesAro
    init(_ ajustes: AjustesAro = AjustesAro(), polifonia: Int = 3) {
        self.ajustes = ajustes
        super.init(polifonia: polifonia)
    }
    override func crearVoz() -> Voz { VozAro(self) }
}

private final class VozAro: Voz {
    unowned let inst: Aro
    private var r1 = SVF(), r2 = SVF()
    private var ruido = RuidoRapido(semilla: 1)
    private var n = 0
    private var largoExc = 120
    private var amp: Float = 0
    private var gl: Float = 1, gr: Float = 1
    private var g1: Float = 1, g2: Float = 1

    init(_ inst: Aro) { self.inst = inst }
    override var unDisparo: Bool { true }

    override func iniciar(_ e: EventoNota) {
        let a = inst.ajustes
        let v = min(1, max(0, e.velocidad))
        r1 = SVF()
        r1.configurar(a.tono * (0.97 + 0.06 * e.color), a.q)
        r2 = SVF()
        r2.configurar(a.tono2, a.q2)
        g1 = Float(a.q.squareRoot() * 1.4)
        g2 = Float(a.q2.squareRoot() * 1.0)
        ruido = RuidoRapido(semilla: e.semilla)
        n = 0
        largoExc = Int(0.004 * FRECUENCIA_MUESTREO)
        amp = Float(0.5 * (0.12 + 0.88 * pow(v, 1.4)))
        env.configurar(ataque: 0.002, caida: a.decaimiento, sostenido: 0, liberacion: 0.03)
        env.disparar()
        (gl, gr) = panPotencia(e.pan)
    }

    override func generar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ desde: Int, _ hasta: Int) {
        var a = r1, b = r2
        var rn = ruido
        var k = n
        let le = largoExc
        let am = amp, ga = g1, gb = g2
        var e = env
        var i = desde
        while i < hasta {
            let nv = e.paso()
            if !e.activa {
                activa = false
                break
            }
            var x: Float = 0
            if k < le {
                // ventana seno² de 4 ms: sube en 2 ms, baja en 2 ms
                let u = Float(k) / Float(le)
                let w = sin(Float.pi * u)
                x = rn.siguiente() * w * w
            }
            k += 1
            let s = a.pasaBanda(x) * ga + b.pasaBanda(x) * gb
            let o = s * am * Float(nv)
            l[i] += o * gl
            r[i] += o * gr
            i += 1
        }
        r1 = a
        r2 = b
        ruido = rn
        n = k
        env = e
    }
}

// MARK: - Charles (hi-hat)

struct AjustesCharles {
    /// Paso alto del ruido (Hz) y centro del brillo (Hz).
    var corte: Double = 6500
    var brillo: Double = 9500
    /// T60 (s) cerrado; con `color` = 1 (abierto) se multiplica por `apertura`.
    var decaimiento: Double = 0.11
    var apertura: Double = 5
    /// Paso bajo final (Hz): quita el filo de los extremos agudos.
    var pasoBajo: Double = 13000
}

final class Charles: InstrumentoPolifonico {
    let ajustes: AjustesCharles
    init(_ ajustes: AjustesCharles = AjustesCharles(), polifonia: Int = 4) {
        self.ajustes = ajustes
        super.init(polifonia: polifonia)
    }
    override func crearVoz() -> Voz { VozCharles(self) }
}

private final class VozCharles: Voz {
    unowned let inst: Charles
    private var hp = SVF(), bp = SVF(), lp = SVF()
    private var ruido = RuidoRapido(semilla: 1)
    private var amp: Float = 0
    private var gl: Float = 1, gr: Float = 1

    init(_ inst: Charles) { self.inst = inst }
    override var unDisparo: Bool { true }

    override func iniciar(_ e: EventoNota) {
        let a = inst.ajustes
        let v = min(1, max(0, e.velocidad))
        hp = SVF()
        hp.configurar(a.corte * (0.9 + 0.2 * v), 0.6)
        bp = SVF()
        bp.configurar(a.brillo * (0.9 + 0.2 * v), 1.1)
        lp = SVF()
        lp.configurar(a.pasoBajo, 0.6)
        ruido = RuidoRapido(semilla: e.semilla)
        amp = Float(0.36 * (0.1 + 0.9 * pow(v, 1.5)))
        let t60 = a.decaimiento * (1 + (a.apertura - 1) * min(1, max(0, e.color))) * (0.8 + 0.35 * v)
        env.configurar(ataque: 0.002, caida: t60, sostenido: 0, liberacion: 0.04)
        env.disparar()
        (gl, gr) = panPotencia(e.pan)
    }

    override func generar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ desde: Int, _ hasta: Int) {
        var h = hp, b = bp, lo = lp
        var rn = ruido
        let am = amp, gL = gl, gR = gr
        var e = env
        var i = desde
        while i < hasta {
            let nv = e.paso()
            if !e.activa {
                activa = false
                break
            }
            let x = rn.siguiente()
            let s = lo.pasoBajo(h.pasoAlto(x) * 0.7 + b.pasaBanda(x) * 0.6)
            let o = s * am * Float(nv)
            l[i] += o * gL
            r[i] += o * gR
            i += 1
        }
        hp = h
        bp = b
        lp = lo
        ruido = rn
        env = e
    }
}

// MARK: - Shaker

struct AjustesShaker {
    var centro: Double = 5500
    var q: Double = 0.9
    /// Ataque (s): un shaker "arrastra" el grano.
    var ataque: Double = 0.014
    /// T60 (s).
    var decaimiento: Double = 0.14
    /// Paso bajo final (Hz).
    var pasoBajo: Double = 11000
}

final class Shaker: InstrumentoPolifonico {
    let ajustes: AjustesShaker
    init(_ ajustes: AjustesShaker = AjustesShaker(), polifonia: Int = 4) {
        self.ajustes = ajustes
        super.init(polifonia: polifonia)
    }
    override func crearVoz() -> Voz { VozShaker(self) }
}

private final class VozShaker: Voz {
    unowned let inst: Shaker
    private var bp = SVF(), lp = SVF()
    private var ruido = RuidoRapido(semilla: 1)
    private var amp: Float = 0
    private var gl: Float = 1, gr: Float = 1

    init(_ inst: Shaker) { self.inst = inst }
    override var unDisparo: Bool { true }

    override func iniciar(_ e: EventoNota) {
        let a = inst.ajustes
        let v = min(1, max(0, e.velocidad))
        bp = SVF()
        bp.configurar(a.centro * (0.9 + 0.2 * e.color), a.q)
        lp = SVF()
        lp.configurar(a.pasoBajo, 0.6)
        ruido = RuidoRapido(semilla: e.semilla)
        amp = Float(0.4 * (0.1 + 0.9 * pow(v, 1.4)))
        env.configurar(ataque: a.ataque, caida: a.decaimiento * (0.8 + 0.4 * v), sostenido: 0, liberacion: 0.04)
        env.disparar()
        (gl, gr) = panPotencia(e.pan)
    }

    override func generar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ desde: Int, _ hasta: Int) {
        var b = bp, lo = lp
        var rn = ruido
        let am = amp, gL = gl, gR = gr
        var e = env
        var i = desde
        while i < hasta {
            let nv = e.paso()
            if !e.activa {
                activa = false
                break
            }
            let o = lo.pasoBajo(b.pasaBanda(rn.siguiente())) * am * Float(nv)
            l[i] += o * gL
            r[i] += o * gR
            i += 1
        }
        bp = b
        lp = lo
        ruido = rn
        env = e
    }
}
