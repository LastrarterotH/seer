// Voces propias del estilo "Épico electrónico": el sinte del arpegio y el bajo pulsante. Las dos son instrumentos del
// motor (una voz con su envolvente por nota) y viven aquí: no tocan los instrumentos comunes.
//
// El corte del filtro de cada nota llega en `color` (0...1, escala logarítmica entre el corte mínimo y el máximo de
// los ajustes) y la envolvente del filtro va dentro de la voz: nada de rampas de `Parametro` por nota.

import Foundation

/// `color` (0...1) para un corte en Hz, en la escala logarítmica entre `minimo` y `maximo`.
private func colorDeCorte(_ hz: Double, _ minimo: Double, _ maximo: Double) -> Double {
    min(1, max(0, log(max(hz, minimo) / minimo) / log(maximo / minimo)))
}

/// Corte en Hz de un `color` (0...1).
private func corteDeColor(_ c: Double, _ minimo: Double, _ maximo: Double) -> Double {
    minimo * pow(maximo / minimo, min(1, max(0, c)))
}

/// Sierra con PolyBLEP (fase en [0, 1)).
@inline(__always) private func sierra(_ t: Double, _ dt: Double) -> Float {
    Float(2 * t - 1 - polyBLEP(t, dt))
}

/// Cuadrada con PolyBLEP en sus dos flancos.
@inline(__always) private func cuadrada(_ t: Double, _ dt: Double) -> Float {
    var s = t < 0.5 ? 1.0 : -1.0
    s += polyBLEP(t, dt)
    var t2 = t + 0.5
    if t2 >= 1 { t2 -= 1 }
    s -= polyBLEP(t2, dt)
    return Float(s)
}

/// Cada cuántas muestras se recalcula el corte del filtro (la envolvente es lenta frente a eso y `tan` es caro).
private let PASO_FILTRO = 16

// MARK: - Sinte del arpegio

/// Ajustes del sinte del arpegio: sierra y cuadrada desafinadas (más una sierra a la octava, bajita) por un paso bajo
/// resonante con su envolvente por nota.
struct AjustesSinteArpegio {
    /// Niveles de la sierra, la cuadrada y la sierra a la octava, y su desafinación en cents.
    var nivelSierra: Double = 0.45
    var nivelCuadrada: Double = 0.3
    var nivelOctava: Double = 0.15
    var desafinacion: Double = 7
    /// Resonancia del paso bajo (Q). El tráiler usaba 7; más baja deja menos pico en la banda de la voz.
    var resonancia: Double = 3
    /// Escala del corte que llega en `color` (Hz).
    var corteMinimo: Double = 150
    var corteMaximo: Double = 9000
    /// El filtro cae desde el corte de la nota hasta esta fracción, con esta constante de tiempo (s).
    var fraccionBase: Double = 0.3
    var caidaFiltro: Double = 0.06
    /// Envolvente de amplitud: ataque (s), caída (T60 s) hasta el sostenido y liberación (T60 s).
    var ataque: Double = 0.002
    var caida: Double = 0.55
    var sostenido: Double = 0.3
    var liberacion: Double = 0.04
}

final class SinteArpegio: InstrumentoPolifonico {
    let ajustes: AjustesSinteArpegio
    init(_ ajustes: AjustesSinteArpegio = AjustesSinteArpegio(), polifonia: Int = 4) {
        self.ajustes = ajustes
        super.init(polifonia: polifonia)
    }
    override func crearVoz() -> Voz { VozArpegio(self) }

    /// El `color` de una nota con este corte (Hz).
    func color(corte hz: Double) -> Double { colorDeCorte(hz, ajustes.corteMinimo, ajustes.corteMaximo) }
}

private final class VozArpegio: Voz {
    unowned let inst: SinteArpegio
    private var f1 = 0.0, f2 = 0.0, f3 = 0.0
    private var d1 = 0.0, d2 = 0.0, d3 = 0.0
    private var corte = 1000.0, base = 300.0, kCorte = 0.0
    private var lp = SVF()
    private var cuenta = 0
    private var amp: Float = 0
    private var gl: Float = 1, gr: Float = 1

    init(_ inst: SinteArpegio) { self.inst = inst }

    override func iniciar(_ e: EventoNota) {
        let a = inst.ajustes
        let v = min(1, max(0, e.velocidad))
        let f = Nota.hz(e.tono)
        let det = pow(2.0, a.desafinacion / 1200)
        d1 = f / det / FRECUENCIA_MUESTREO
        d2 = f * det / FRECUENCIA_MUESTREO
        d3 = 2 * f * pow(2.0, 4.0 / 1200) / FRECUENCIA_MUESTREO
        var az = Azar(semilla: e.semilla)
        f1 = az.unidad(); f2 = az.unidad(); f3 = az.unidad()
        corte = corteDeColor(e.color, a.corteMinimo, a.corteMaximo)
        base = corte * a.fraccionBase
        kCorte = pow(coefTau(a.caidaFiltro), Double(PASO_FILTRO))
        lp = SVF()
        lp.configurar(corte, a.resonancia)
        cuenta = PASO_FILTRO
        // la resonancia sube el pico: el nivel se compensa para que el corte no cambie tanto el volumen
        amp = Float(0.32 * v / (0.6 + 0.4 * a.resonancia.squareRoot()))
        env.configurar(ataque: a.ataque, caida: a.caida, sostenido: a.sostenido, liberacion: a.liberacion)
        env.disparar()
        (gl, gr) = panPotencia(e.pan)
    }

    override func generar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ desde: Int, _ hasta: Int) {
        let a = inst.ajustes
        let n1 = Float(a.nivelSierra), n2 = Float(a.nivelCuadrada), n3 = Float(a.nivelOctava)
        let q = a.resonancia
        var p1 = f1, p2 = f2, p3 = f3
        let i1 = d1, i2 = d2, i3 = d3
        var c = corte, cnt = cuenta
        let b = base, k = kCorte
        var filtro = lp
        let am = amp, gL = gl, gR = gr
        var e = env
        var i = desde
        while i < hasta {
            let nv = e.paso()
            if !e.activa {
                activa = false
                break
            }
            cnt -= 1
            if cnt <= 0 {
                c = b + (c - b) * k
                filtro.configurar(c, q)
                cnt = PASO_FILTRO
            }
            let x = n1 * sierra(p1, i1) + n2 * cuadrada(p2, i2) + n3 * sierra(p3, i3)
            let o = filtro.pasoBajo(x) * am * Float(nv)
            l[i] += o * gL
            r[i] += o * gR
            p1 += i1; if p1 >= 1 { p1 -= 1 }
            p2 += i2; if p2 >= 1 { p2 -= 1 }
            p3 += i3; if p3 >= 1 { p3 -= 1 }
            i += 1
        }
        f1 = p1; f2 = p2; f3 = p3
        corte = c; cuenta = cnt
        lp = filtro
        env = e
    }
}

// MARK: - Bajo pulsante

/// Ajustes del bajo pulsante: dos sierras desafinadas y una cuadrada una octava abajo por un paso bajo resonante con
/// envolvente; de ahí, una rama saturada (sin graves, cerrada con paso bajo) y un sub senoidal limpio.
struct AjustesBajoPulsante {
    var desafinacion: Double = 9
    var nivelCuadrada: Double = 0.3
    var resonancia: Double = 3
    var corteMinimo: Double = 80
    var corteMaximo: Double = 6000
    var fraccionBase: Double = 0.3
    var caidaFiltro: Double = 0.06
    /// Rama saturada: paso alto antes de saturar (Hz), impulso y asimetría de la saturación, paso bajo final (Hz) y nivel.
    var pasoAltoSaturada: Double = 130
    var impulso: Double = 6
    var asimetria: Double = 0.2
    var pasoBajoSaturada: Double = 2000
    var nivelSaturada: Double = 0.42
    /// Sub senoidal: nivel, y la nota MIDI bajo la cual sube una octava (deja libre la octava de 31,5 Hz).
    var nivelSub: Double = 0.55
    var subMinimo: Double = 36
    /// Envolvente de amplitud: ataque (s), caída (T60 s) hasta el sostenido y liberación (T60 s). El sostenido a la
    /// mitad marca el ataque de cada semicorchea.
    var ataque: Double = 0.002
    var caida: Double = 0.5
    var sostenido: Double = 0.5
    var liberacion: Double = 0.04
}

final class BajoPulsante: InstrumentoPolifonico {
    let ajustes: AjustesBajoPulsante
    init(_ ajustes: AjustesBajoPulsante = AjustesBajoPulsante(), polifonia: Int = 3) {
        self.ajustes = ajustes
        super.init(polifonia: polifonia)
    }
    override func crearVoz() -> Voz { VozBajoPulsante(self) }

    /// El `color` de una nota con este corte (Hz).
    func color(corte hz: Double) -> Double { colorDeCorte(hz, ajustes.corteMinimo, ajustes.corteMaximo) }
}

private final class VozBajoPulsante: Voz {
    unowned let inst: BajoPulsante
    private var f1 = 0.0, f2 = 0.0, f3 = 0.0, fs = 0.0
    private var d1 = 0.0, d2 = 0.0, d3 = 0.0, ds = 0.0
    private var corte = 1000.0, base = 300.0, kCorte = 0.0
    private var lp = SVF(), hpSat = SVF(), lpSat = SVF(), cc = SVF()
    private var cuenta = 0
    private var ampSat: Float = 0, ampSub: Float = 0
    private var desvio: Float = 0, norma: Float = 1

    init(_ inst: BajoPulsante) { self.inst = inst }

    override func iniciar(_ e: EventoNota) {
        let a = inst.ajustes
        let v = min(1, max(0, e.velocidad))
        let f = Nota.hz(e.tono)
        let det = pow(2.0, a.desafinacion / 1200)
        d1 = f / det / FRECUENCIA_MUESTREO
        d2 = f * det / FRECUENCIA_MUESTREO
        d3 = 0.5 * f / FRECUENCIA_MUESTREO
        ds = (e.tono < a.subMinimo ? 2 * f : f) / FRECUENCIA_MUESTREO
        var az = Azar(semilla: e.semilla)
        f1 = az.unidad(); f2 = az.unidad(); f3 = az.unidad()
        fs = 0
        corte = corteDeColor(e.color, a.corteMinimo, a.corteMaximo)
        base = corte * a.fraccionBase
        kCorte = pow(coefTau(a.caidaFiltro), Double(PASO_FILTRO))
        lp = SVF()
        lp.configurar(corte, a.resonancia)
        hpSat = SVF()
        hpSat.configurar(a.pasoAltoSaturada, 0.707)
        lpSat = SVF()
        lpSat.configurar(a.pasoBajoSaturada, 0.707)
        cc = SVF()
        cc.configurar(45, 0.707)
        cuenta = PASO_FILTRO
        desvio = saturarSuave(Float(a.asimetria))
        norma = saturarSuave(Float(a.impulso + abs(a.asimetria)))
        ampSat = Float(0.4 * a.nivelSaturada * v)
        ampSub = Float(0.4 * a.nivelSub * v)
        env.configurar(ataque: a.ataque, caida: a.caida, sostenido: a.sostenido, liberacion: a.liberacion)
        env.disparar()
    }

    override func generar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ desde: Int, _ hasta: Int) {
        let a = inst.ajustes
        let t = TablaSeno.compartida.p
        let nCuad = Float(a.nivelCuadrada), q = a.resonancia
        let k6 = Float(a.impulso), asim = Float(a.asimetria), dv = desvio, nm = norma
        var p1 = f1, p2 = f2, p3 = f3, ps = fs
        let i1 = d1, i2 = d2, i3 = d3, iS = ds
        var c = corte, cnt = cuenta
        let b = base, k = kCorte
        var filtro = lp, hp = hpSat, lps = lpSat, ccf = cc
        let aSat = ampSat, aSub = ampSub
        var e = env
        var i = desde
        while i < hasta {
            let nv = e.paso()
            if !e.activa {
                activa = false
                break
            }
            cnt -= 1
            if cnt <= 0 {
                c = b + (c - b) * k
                filtro.configurar(c, q)
                cnt = PASO_FILTRO
            }
            let x = 0.5 * sierra(p1, i1) + 0.5 * sierra(p2, i2) + nCuad * cuadrada(p3, i3)
            let vca = filtro.pasoBajo(x) * Float(nv)
            // rama saturada: sin graves antes de saturar, sin la continua de la asimetría y cerrada arriba
            let sat = (saturarSuave(k6 * hp.pasoAlto(vca) + asim) - dv) / nm
            let o = lps.pasoBajo(ccf.pasoAlto(sat)) * aSat + senoT(t, ps) * Float(nv) * aSub
            l[i] += o
            r[i] += o
            p1 += i1; if p1 >= 1 { p1 -= 1 }
            p2 += i2; if p2 >= 1 { p2 -= 1 }
            p3 += i3; if p3 >= 1 { p3 -= 1 }
            ps += iS; if ps >= 1 { ps -= 1 }
            i += 1
        }
        f1 = p1; f2 = p2; f3 = p3; fs = ps
        corte = c; cuenta = cnt
        lp = filtro; hpSat = hp; lpSat = lps; cc = ccf
        env = e
    }
}
