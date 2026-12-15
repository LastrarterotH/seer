// Sonidos nuevos del estilo "Steampunk techno": el tictac metálico de la relojería y el soplido de vapor.
// Los dos son instrumentos del motor (voces con envolvente) y viven aquí: no tocan los instrumentos comunes.

import Foundation

// MARK: - Tictac (engranaje metálico)

/// Ajustes del tictac: un clic FM inarmónico muy corto, con un chasquido de contacto y un paso bajo
/// que controla el agudo (el estilo va debajo de una voz).
struct AjustesTictac {
    /// Relación portadora/moduladora base (inarmónica). `color` (0...1) la mueve hasta un 60 % más.
    var relacion: Double = 2.76
    /// Índice de modulación inicial a velocidad máxima y constante de tiempo (s) de su caída.
    var indice: Double = 2.4
    var caidaIndice: Double = 0.007
    /// T60 (s) del clic.
    var decaimiento: Double = 0.055
    /// Nivel del chasquido de contacto (ruido muy corto) y paso bajo final (Hz).
    var chasquido: Double = 0.22
    var pasoBajo: Double = 5200
}

final class Tictac: InstrumentoPolifonico {
    let ajustes: AjustesTictac
    init(_ ajustes: AjustesTictac = AjustesTictac(), polifonia: Int = 6) {
        self.ajustes = ajustes
        super.init(polifonia: polifonia)
    }
    override func crearVoz() -> Voz { VozTictac(self) }
}

private final class VozTictac: Voz {
    unowned let inst: Tictac
    private var fc = 0.0, fm = 0.0
    private var ic = 0.0, im = 0.0
    private var ind0 = 0.0, eI = 1.0, kI = 0.0
    private var eG: Float = 1, kG: Float = 0, nivG: Float = 0
    private var ruido = RuidoRapido(semilla: 1)
    private var lp = SVF(), hp = SVF()
    private var amp: Float = 0
    private var gl: Float = 1, gr: Float = 1

    init(_ inst: Tictac) { self.inst = inst }
    override var unDisparo: Bool { true }

    override func iniciar(_ e: EventoNota) {
        let a = inst.ajustes
        let v = min(1, max(0, e.velocidad))
        let f = Nota.hz(e.tono)
        let rel = a.relacion * (1 + 0.6 * min(1, max(0, e.color)))
        ic = f / FRECUENCIA_MUESTREO
        im = f * rel / FRECUENCIA_MUESTREO
        fc = 0
        fm = 0
        ind0 = min(a.indice * (0.4 + 0.6 * v), indiceSinAliasing(f, rel))
        eI = 1
        kI = coefTau(a.caidaIndice)
        eG = 1
        kG = Float(coefTau(0.0016))
        nivG = Float(a.chasquido * (0.4 + 0.6 * v))
        ruido = RuidoRapido(semilla: e.semilla)
        lp = SVF()
        lp.configurar(a.pasoBajo, 0.6)
        hp = SVF()
        hp.configurar(900, 0.6)
        amp = Float(0.5 * (0.12 + 0.88 * pow(v, 1.2)))
        env.configurar(ataque: 0.002, caida: a.decaimiento * (0.8 + 0.4 * v), sostenido: 0, liberacion: 0.015)
        env.disparar()
        (gl, gr) = panPotencia(e.pan)
    }

    override func generar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ desde: Int, _ hasta: Int) {
        let t = TablaSeno.compartida.p
        let inv2pi = 1.0 / (2.0 * Double.pi)
        var c = fc, m = fm, ei = eI, eg = eG
        var rn = ruido, lpf = lp, hpf = hp
        let ic_ = ic, im_ = im, i0 = ind0 * inv2pi, ki = kI, kg = kG, ng = nivG, am = amp, gL = gl, gR = gr
        var e = env
        var i = desde
        while i < hasta {
            let nv = e.paso()
            if !e.activa {
                activa = false
                break
            }
            let mm = Double(senoT(t, m))
            var s = senoT(t, c + i0 * ei * mm)
            if ng > 0.0001 { s += ng * eg * rn.siguiente() }
            s = lpf.pasoBajo(hpf.pasoAlto(s))
            let o = s * am * Float(nv)
            l[i] += o * gL
            r[i] += o * gR
            c += ic_; if c >= 1 { c -= 1 }
            m += im_; if m >= 1 { m -= 1 }
            ei *= ki
            eg *= kg
            i += 1
        }
        fc = c; fm = m; eI = ei; eG = eg
        ruido = rn; lp = lpf; hp = hpf
        env = e
    }
}

// MARK: - Soplido de vapor

/// Ajustes del vapor: ruido estéreo con un pasa banda que se abre mientras crece y se cierra al apagarse.
struct AjustesVapor {
    /// Centro del pasa banda (Hz) en silencio y a pleno nivel, y su resonancia.
    var corteBajo: Double = 450
    var corteAlto: Double = 2300
    var resonancia: Double = 0.8
    /// Paso bajo (Hz) que evita el siseo agudo y paso alto (Hz) que quita el retumbe.
    var pasoBajo: Double = 3600
    var pasoAlto: Double = 260
    /// Liberación (T60 s) al terminar la nota.
    var liberacion: Double = 1.3
}

final class Vapor: InstrumentoPolifonico {
    let ajustes: AjustesVapor
    init(_ ajustes: AjustesVapor = AjustesVapor(), polifonia: Int = 3) {
        self.ajustes = ajustes
        super.init(polifonia: polifonia)
    }
    override func crearVoz() -> Voz { VozVapor(self) }
}

private final class VozVapor: Voz {
    unowned let inst: Vapor
    private var bpL = SVF(), bpR = SVF(), lpL = SVF(), lpR = SVF(), hpL = SVF(), hpR = SVF()
    private var rl = RuidoRapido(semilla: 1), rr = RuidoRapido(semilla: 2)
    private var amp: Float = 0
    private var gl: Float = 1, gr: Float = 1
    private var cuenta = 0

    init(_ inst: Vapor) { self.inst = inst }

    override func iniciar(_ e: EventoNota) {
        let a = inst.ajustes
        let v = min(1, max(0, e.velocidad))
        rl = RuidoRapido(semilla: e.semilla)
        rr = RuidoRapido(semilla: Azar.combinar(e.semilla, 77))
        lpL = SVF(); lpR = SVF(); hpL = SVF(); hpR = SVF(); bpL = SVF(); bpR = SVF()
        lpL.configurar(a.pasoBajo, 0.6); lpR.configurar(a.pasoBajo, 0.6)
        hpL.configurar(a.pasoAlto, 0.6); hpR.configurar(a.pasoAlto, 0.6)
        cuenta = 0
        amp = Float(1.1 * (0.15 + 0.85 * v))
        // el ataque lo manda la duración de la nota (la pista la pide como ataque más una pausa corta)
        let ataque = max(0.15, Double(e.duracion) / FRECUENCIA_MUESTREO - 0.15)
        env.configurar(ataque: ataque, caida: 1, sostenido: 1, liberacion: a.liberacion, ataqueSuave: true)
        env.disparar()
        (gl, gr) = panPotencia(e.pan)
    }

    override func generar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ desde: Int, _ hasta: Int) {
        let a = inst.ajustes
        var bl = bpL, br = bpR, ll = lpL, lr = lpR, hl = hpL, hr = hpR
        var nl = rl, nr = rr
        var cnt = cuenta
        let am = amp, gL = gl, gR = gr
        var e = env
        var i = desde
        while i < hasta {
            let nv = e.paso()
            if !e.activa {
                activa = false
                break
            }
            if cnt <= 0 {
                let fc = a.corteBajo + (a.corteAlto - a.corteBajo) * pow(nv, 0.8)
                bl.configurar(fc, a.resonancia)
                br.configurar(fc * 1.04, a.resonancia)
                cnt = 32
            }
            cnt -= 1
            let xl = ll.pasoBajo(hl.pasoAlto(bl.pasaBanda(nl.siguiente())))
            let xr = lr.pasoBajo(hr.pasoAlto(br.pasaBanda(nr.siguiente())))
            let g = am * Float(nv)
            l[i] += xl * g * gL
            r[i] += xr * g * gR
            i += 1
        }
        bpL = bl; bpR = br; lpL = ll; lpR = lr; hpL = hl; hpR = hr
        rl = nl; rr = nr
        cuenta = cnt
        env = e
    }
}
