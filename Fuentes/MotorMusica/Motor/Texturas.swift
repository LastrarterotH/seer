// Texturas continuas: crujido de vinilo y siseo de cinta. Suenan solas desde el cuadro 0
// (no reciben notas); su nivel se maneja con el volumen de la pista (automatizable).
// (El wow y flutter de cinta está en Efectos.swift: `WowFlutter`.)

import Foundation

/// Crujido de vinilo: impulsos esporádicos de distinto tamaño, filtrados, más un fondo de
/// superficie muy bajo. Estéreo (cada crujido cae en un lugar distinto).
struct AjustesVinilo {
    /// Crujidos por segundo (pequeños y medianos).
    var crujidos: Double = 12
    /// Chasquidos grandes por segundo (más graves y más raros).
    var chasquidos: Double = 0.2
    /// Nivel del fondo de superficie respecto de los crujidos (dB).
    var fondo: Double = -30
    /// Corte del paso bajo de los crujidos (Hz). Más bajo = más polvoriento, menos áspero.
    var brillo: Double = 5500
    /// Reparto estéreo (0...1).
    var ancho: Double = 0.6
}

final class Vinilo: Instrumento {
    let ajustes: AjustesVinilo
    private var azar = RuidoRapido(semilla: 3)
    private var ruidoFondo = RuidoRapido(semilla: 5)
    // hasta 4 crujidos a la vez
    private var amp = [Float](repeating: 0, count: 4)
    private var largo = [Float](repeating: 1, count: 4)
    private var j = [Int](repeating: 1 << 30, count: 4)
    private var gL = [Float](repeating: 0, count: 4)
    private var gR = [Float](repeating: 0, count: 4)
    private var grave = [Bool](repeating: false, count: 4)
    private var hpL = PasoAlto1(), hpR = PasoAlto1()
    private var lpL = SVF(), lpR = SVF()
    private var lpGrave = PasoBajo1(), lpGraveR = PasoBajo1()
    private var fLp = PasoBajo1(), fLpR = PasoBajo1(), fHp = PasoAlto1(), fHpR = PasoAlto1()
    private var pC: Float = 0, pP: Float = 0, nFondo: Float = 0

    init(_ ajustes: AjustesVinilo = AjustesVinilo()) {
        self.ajustes = ajustes
    }

    var esGenerador: Bool { true }
    var parametros: [Parametro] { [] }
    private var semilla: UInt64 = 1

    func sembrar(_ s: UInt64) { semilla = s }

    func preparar() {
        azar = RuidoRapido(semilla: Azar.combinar(semilla, 1))
        ruidoFondo = RuidoRapido(semilla: Azar.combinar(semilla, 2))
        for k in 0..<4 { j[k] = 1 << 30; amp[k] = 0 }
        hpL = PasoAlto1(); hpR = PasoAlto1()
        hpL.configurar(500); hpR.configurar(500)
        lpL = SVF(); lpR = SVF()
        lpL.configurar(ajustes.brillo, 0.6); lpR.configurar(ajustes.brillo, 0.6)
        lpGrave = PasoBajo1(); lpGraveR = PasoBajo1()
        lpGrave.configurar(1800); lpGraveR.configurar(1800)
        fLp = PasoBajo1(); fLpR = PasoBajo1(); fHp = PasoAlto1(); fHpR = PasoAlto1()
        fLp.configurar(2500); fLpR.configurar(2500); fHp.configurar(180); fHpR.configurar(180)
        pC = Float(ajustes.crujidos / FRECUENCIA_MUESTREO)
        pP = Float(ajustes.chasquidos / FRECUENCIA_MUESTREO)
        nFondo = Float(dbALineal(ajustes.fondo)) * 0.35
    }

    func recibir(_ e: EventoNota, desfase: Int) {}

    private func nuevo(_ esGrave: Bool) {
        var k = 0
        for q in 1..<4 where j[q] > j[k] { k = q }   // el más viejo (o libre)
        let u = azar.unidad()
        let s: Float = azar.unidad() < 0.5 ? -1 : 1
        if esGrave {
            amp[k] = s * (0.25 + 0.45 * azar.unidad())
            largo[k] = 60 + 140 * azar.unidad()
        } else {
            amp[k] = s * (0.04 + 0.5 * u * u * u)
            largo[k] = 6 + 40 * azar.unidad()
        }
        j[k] = 0
        grave[k] = esGrave
        let pan = Double(azar.siguiente()) * ajustes.ancho
        let g = panPotencia(pan)
        gL[k] = g.0
        gR[k] = g.1
    }

    func renderizar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int, _ muestra0: Int) {
        for i in 0..<n {
            if azar.unidad() < pC { nuevo(false) }
            if azar.unidad() < pP { nuevo(true) }
            var cl: Float = 0, cr: Float = 0, gl: Float = 0, gr: Float = 0
            for k in 0..<4 where j[k] < 1 << 29 {
                let jj = Float(j[k])
                let env = exp(-jj / (largo[k] * 0.25))
                if env < 1e-4 {
                    j[k] = 1 << 30
                    continue
                }
                let alterna: Float = (j[k] & 1) == 0 ? 1 : -0.6
                let v = amp[k] * env * (grave[k] ? 1 : alterna)
                if grave[k] {
                    gl += v * gL[k]; gr += v * gR[k]
                } else {
                    cl += v * gL[k]; cr += v * gR[k]
                }
                j[k] += 1
            }
            // crujidos finos: paso alto + paso bajo; chasquidos: paso bajo más grave
            let xl = lpL.pasoBajo(hpL.procesar(cl)) + lpGrave.procesar(gl)
            let xr = lpR.pasoBajo(hpR.procesar(cr)) + lpGraveR.procesar(gr)
            // fondo de superficie
            let fl = fHp.procesar(fLp.procesar(ruidoFondo.siguiente())) * nFondo
            let fr = fHpR.procesar(fLpR.procesar(ruidoFondo.siguiente())) * nFondo
            l[i] += xl + fl
            r[i] += xr + fr
        }
    }
}

/// Siseo de cinta: ruido rosado suave entre ~1,5 y ~11 kHz, estéreo sin correlación.
struct AjustesSiseo {
    var pasoAlto: Double = 1500
    var pasoBajo: Double = 11000
}

final class SiseoCinta: Instrumento {
    let ajustes: AjustesSiseo
    private var rl = RuidoRapido(semilla: 1), rr = RuidoRapido(semilla: 2)
    // rosado de Paul Kellet (versión económica), por canal
    private var b0l: Float = 0, b1l: Float = 0, b2l: Float = 0
    private var b0r: Float = 0, b1r: Float = 0, b2r: Float = 0
    private var hpL = SVF(), hpR = SVF(), lpL = SVF(), lpR = SVF()
    private var semilla: UInt64 = 1

    init(_ ajustes: AjustesSiseo = AjustesSiseo()) {
        self.ajustes = ajustes
    }

    var esGenerador: Bool { true }
    var parametros: [Parametro] { [] }
    func sembrar(_ s: UInt64) { semilla = s }

    func preparar() {
        rl = RuidoRapido(semilla: Azar.combinar(semilla, 11))
        rr = RuidoRapido(semilla: Azar.combinar(semilla, 12))
        b0l = 0; b1l = 0; b2l = 0; b0r = 0; b1r = 0; b2r = 0
        hpL = SVF(); hpR = SVF(); lpL = SVF(); lpR = SVF()
        hpL.configurar(ajustes.pasoAlto, 0.6); hpR.configurar(ajustes.pasoAlto, 0.6)
        lpL.configurar(ajustes.pasoBajo, 0.6); lpR.configurar(ajustes.pasoBajo, 0.6)
    }

    func recibir(_ e: EventoNota, desfase: Int) {}

    func renderizar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int, _ muestra0: Int) {
        var a = hpL, b = hpR, c = lpL, d = lpR
        for i in 0..<n {
            let wl = rl.siguiente(), wr = rr.siguiente()
            b0l = 0.99765 * b0l + wl * 0.0990460
            b1l = 0.96300 * b1l + wl * 0.2965164
            b2l = 0.57000 * b2l + wl * 1.0526913
            let pl = b0l + b1l + b2l + wl * 0.1848
            b0r = 0.99765 * b0r + wr * 0.0990460
            b1r = 0.96300 * b1r + wr * 0.2965164
            b2r = 0.57000 * b2r + wr * 1.0526913
            let pr = b0r + b1r + b2r + wr * 0.1848
            l[i] += c.pasoBajo(a.pasoAlto(pl)) * 0.12
            r[i] += d.pasoBajo(b.pasoAlto(pr)) * 0.12
        }
        hpL = a; hpR = b; lpL = c; lpR = d
    }
}
