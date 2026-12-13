// Instrumentos melódicos: piano eléctrico FM, campanas FM, pad de sierras, bajo suave y cuerda
// pulsada (Karplus-Strong). Cada nota es una voz con su envolvente; las voces se reparten con
// robo de la más vieja (con fundido de 20 ms, sin clic).

import Foundation

/// Una nota ya convertida a muestras (la crea el motor a partir de `Pista.nota`).
struct EventoNota {
    var inicio: Int
    var duracion: Int
    var tono: Double
    var velocidad: Double
    var pan: Double
    var color: Double
    var semilla: UInt64
    var orden: Int
}

/// Algo que suena: recibe notas y genera audio por bloques (o, si es generador, suena solo).
protocol Instrumento: AnyObject {
    /// true para las texturas (vinilo, siseo): no reciben notas.
    var esGenerador: Bool { get }
    func preparar()
    /// Una nota que empieza `desfase` cuadros después del inicio del bloque actual.
    func recibir(_ e: EventoNota, desfase: Int)
    /// Suma su salida en l y r (n cuadros). `muestra0` = cuadro absoluto del inicio del bloque.
    func renderizar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int, _ muestra0: Int)
    var parametros: [Parametro] { get }
    /// Semilla propia (la pone el motor al crear la pista; solo la usan los generadores).
    func sembrar(_ s: UInt64)
}

extension Instrumento {
    func sembrar(_ s: UInt64) {}
}

// MARK: - Voz base

class Voz {
    enum Accion { case ninguna, soltar, cortar }

    final var activa = false
    final var orden = 0
    final var cortada = false
    final var soltada = false
    final var env = Envolvente()
    private final var espera = 0
    private final var hastaEvento = 0
    private final var accion: Accion = .ninguna

    /// true en las voces de golpe (batería): no tienen liberación por duración.
    var unDisparo: Bool { false }

    func preparar() {}
    /// Configura la nota (frecuencias, envolventes). Debe llamar a env.disparar().
    func iniciar(_ e: EventoNota) {}
    /// Genera y suma [desde, hasta). Pone `activa = false` cuando termina.
    func generar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ desde: Int, _ hasta: Int) {}
    func alSoltar() { env.soltar() }
    func alCortar() { env.soltar(t60: 0.02) }

    final func comenzar(_ e: EventoNota, desfase: Int, orden: Int) {
        activa = true
        self.orden = orden
        espera = max(0, desfase)
        soltada = false
        cortada = false
        if unDisparo {
            accion = .ninguna
            hastaEvento = 0
        } else {
            accion = .soltar
            hastaEvento = max(1, e.duracion)
        }
        iniciar(e)
    }

    /// Apaga la voz con un fundido corto a partir de `desfase` (cuadros desde el inicio del bloque).
    final func cortar(desfase: Int) {
        cortada = true
        let rel = max(0, desfase - espera)
        if accion == .cortar && hastaEvento <= rel { return }
        hastaEvento = rel
        accion = .cortar
    }

    final func procesarBloque(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int) {
        var i = 0
        if espera > 0 {
            if espera >= n {
                espera -= n
                return
            }
            i = espera
            espera = 0
        }
        while i < n && activa {
            if accion != .ninguna && hastaEvento <= 0 {
                if accion == .soltar { alSoltar() } else { alCortar() }
                soltada = true
                accion = .ninguna
            }
            var fin = n
            if accion != .ninguna { fin = min(n, i + hastaEvento) }
            if fin > i {
                generar(l, r, i, fin)
                if accion != .ninguna { hastaEvento -= fin - i }
            }
            i = fin
        }
    }
}

// MARK: - Instrumento polifónico base

class InstrumentoPolifonico: Instrumento {
    /// Voces que pueden sonar a la vez sin robo.
    let polifonia: Int
    private(set) var voces: [Voz] = []
    private var contador = 0

    init(polifonia: Int) {
        self.polifonia = max(1, polifonia)
    }

    var esGenerador: Bool { false }
    var parametros: [Parametro] { [] }

    /// Cada instrumento la reemplaza con su voz; la base es muda.
    func crearVoz() -> Voz { Voz() }

    func preparar() {
        voces = (0..<(polifonia + 4)).map { _ in crearVoz() }
        for v in voces { v.preparar() }
        contador = 0
    }

    func recibir(_ e: EventoNota, desfase: Int) {
        // robo: si ya suenan `polifonia` voces (sin contar las que se apagan), se apaga la más vieja,
        // prefiriendo las que ya están en liberación
        var sonando = 0
        var victima: Voz? = nil
        for v in voces where v.activa && !v.cortada {
            sonando += 1
            if let w = victima {
                if (v.soltada && !w.soltada) || (v.soltada == w.soltada && v.orden < w.orden) { victima = v }
            } else {
                victima = v
            }
        }
        if sonando >= polifonia, let v = victima { v.cortar(desfase: desfase) }
        var libre: Voz? = nil
        for v in voces where !v.activa {
            libre = v
            break
        }
        if libre == nil {
            // todas ocupadas (caso extremo): se reutiliza la más silenciosa de las que se apagan
            var mejor: Voz? = nil
            for v in voces where v.cortada {
                if mejor == nil || v.env.nivel < mejor!.env.nivel { mejor = v }
            }
            libre = mejor ?? voces[0]
        }
        libre!.comenzar(e, desfase: desfase, orden: contador)
        contador += 1
    }

    func renderizar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int, _ muestra0: Int) {
        for v in voces where v.activa { v.procesarBloque(l, r, n) }
        postProceso(l, r, n, muestra0)
    }

    /// Procesamiento del instrumento completo (filtro del pad, trémolo del piano...).
    func postProceso(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int, _ muestra0: Int) {}
}

/// Ganancias de paneo de una nota (potencia constante, 1 al centro).
@inline(__always) private func panNota(_ p: Double) -> (Float, Float) { panPotencia(p) }

/// Índice de FM máximo para que ninguna banda lateral significativa (> -60 dB) pase de 23 kHz y se
/// doble: las bandas están en f·(1 + relacion·n). Con orden permitido n, el siguiente (n+1) debe ser
/// despreciable: J(n+1)(I) ≈ (I/2)^(n+1)/(n+1)! ≤ 0,001 (-60 dB).
func indiceSinAliasing(_ f: Double, _ relacion: Double) -> Double {
    let nOk = Int(floor((23000.0 / max(1, f) - 1) / max(0.01, relacion)))
    if nOk < 0 { return 0 }
    let n = Double(nOk + 1)
    var fact = 1.0
    var k = 2.0
    while k <= n { fact *= k; k += 1 }
    return 2 * pow(0.001 * fact, 1 / n)
}

// MARK: - Piano eléctrico FM

/// Ajustes del piano eléctrico FM estilo DX7 "E.Piano".
struct AjustesPiano {
    /// Escala del índice del cuerpo (1:1). Más = más "ladrido" en fuerte.
    var brillo: Double = 1.0
    /// Escala del índice de la campana del tine (14:1).
    var campana: Double = 1.0
    /// Relación de la campana (14 en el DX7).
    var relacionCampana: Double = 14.0
    /// Nivel del portador de la pila de la campana respecto del cuerpo.
    var nivelCampana: Double = 0.3
    /// Desafinación de la pila de la campana, en cents.
    var desafinacion: Double = 4.0
    /// Decaimiento (T60 en s) del sonido sostenido en Do4; los agudos caen antes.
    var decaimiento: Double = 6.0
    /// Liberación (T60 en s) al soltar.
    var liberacion: Double = 0.4
    /// Ancho estéreo por altura (graves a la izquierda, agudos a la derecha).
    var ancho: Double = 0.3
    /// Trémolo/autopan del instrumento: profundidad (0 = apagado) y frecuencia.
    var tremolo: Double = 0.2
    var frecuenciaTremolo: Double = 4.2
}

final class PianoElectrico: InstrumentoPolifonico {
    let ajustes: AjustesPiano
    private let trem: Tremolo

    init(_ ajustes: AjustesPiano = AjustesPiano(), polifonia: Int = 16) {
        self.ajustes = ajustes
        self.trem = Tremolo(frecuencia: ajustes.frecuenciaTremolo, profundidad: ajustes.tremolo, autopan: true)
        super.init(polifonia: polifonia)
    }

    override func crearVoz() -> Voz { VozPiano(self) }

    override func preparar() {
        super.preparar()
        trem.preparar()
    }

    override func postProceso(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int, _ muestra0: Int) {
        if ajustes.tremolo > 0 { trem.procesar(l, r, n, Double(muestra0) / FRECUENCIA_MUESTREO) }
    }
}

private final class VozPiano: Voz {
    unowned let inst: PianoElectrico
    private var fMA = 0.0, fCA = 0.0, fMB = 0.0, fCB = 0.0
    private var iMA = 0.0, iCA = 0.0, iMB = 0.0, iCB = 0.0
    private var indA0 = 0.0, indAs = 0.3, eA = 1.0, kA = 0.0
    private var indB0 = 0.0, eB = 1.0, kB = 0.0
    private var nivB: Float = 0.3
    private var amp: Float = 0
    private var gl: Float = 1, gr: Float = 1

    init(_ inst: PianoElectrico) { self.inst = inst }

    override func iniciar(_ e: EventoNota) {
        let a = inst.ajustes
        let f = Nota.hz(e.tono)
        let v = min(1, max(0, e.velocidad))
        let fs = FRECUENCIA_MUESTREO
        let det = pow(2.0, a.desafinacion / 1200)
        iMA = f / fs
        iCA = f / fs
        iCB = f * det / fs
        iMB = f * det * a.relacionCampana / fs
        fMA = 0; fCA = 0; fMB = 0; fCB = 0
        // el brillo depende de la velocidad (con tope para que no haya aliasing en los agudos)
        indA0 = min(a.brillo * (0.35 + 2.1 * v * v), indiceSinAliasing(f, 1))
        indAs = 0.28
        eA = 1
        kA = coefTau(0.22 + 0.25 * (1 - v))
        // campana del tine: muy corta; en los agudos el índice baja para no doblar sobre Nyquist
        indB0 = min(a.campana * (0.5 + 0.9 * v), indiceSinAliasing(f * det, a.relacionCampana))
        eB = 1
        kB = coefTau(0.03 + 0.02 * (1 - v))
        nivB = Float(a.nivelCampana)
        amp = Float(0.22 * (0.12 + 0.88 * pow(v, 1.4)))
        // decaimiento: más largo en los graves
        let semis = e.tono - 60
        let t60 = a.decaimiento * pow(2.0, -semis / 24.0)
        env.configurar(ataque: 0.0025, caida: 1.1, sostenido: 0.55, caidaSostenida: max(0.8, t60),
                       liberacion: a.liberacion)
        env.disparar()
        let p = min(1, max(-1, (e.tono - 64) / 30 * a.ancho + e.pan))
        (gl, gr) = panNota(p)
    }

    override func generar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ desde: Int, _ hasta: Int) {
        let t = TablaSeno.compartida.p
        let inv2pi = 1.0 / (2.0 * Double.pi)
        var fma = fMA, fca = fCA, fmb = fMB, fcb = fCB
        var ea = eA, eb = eB
        let ima = iMA, ica = iCA, imb = iMB, icb = iCB
        let ka = kA, kb = kB
        let a0 = indA0 * inv2pi, asus = indAs
        let b0 = indB0 * inv2pi
        let nb = nivB, am = amp, gL = gl, gR = gr
        var e = env
        var i = desde
        while i < hasta {
            let nv = e.paso()
            if !e.activa {
                activa = false
                break
            }
            let ia = a0 * (asus + (1 - asus) * ea)
            let ib = b0 * eb
            let ma = Double(senoT(t, fma))
            let ca = senoT(t, fca + ia * ma)
            let mb = Double(senoT(t, fmb))
            let cb = senoT(t, fcb + ib * mb)
            let s = (ca + nb * cb) * am * Float(nv)
            l[i] += s * gL
            r[i] += s * gR
            fma += ima; if fma >= 1 { fma -= 1 }
            fca += ica; if fca >= 1 { fca -= 1 }
            fmb += imb; if fmb >= 1 { fmb -= 1 }
            fcb += icb; if fcb >= 1 { fcb -= 1 }
            ea *= ka
            eb *= kb
            i += 1
        }
        fMA = fma; fCA = fca; fMB = fmb; fCB = fcb
        eA = ea; eB = eb
        env = e
    }
}

// MARK: - Campanas y mazas FM

/// Ajustes de campanas/mazas FM (portador 1, modulador `relacion`).
struct AjustesCampana {
    var relacion: Double = 3.5
    /// Índice de modulación inicial a velocidad máxima.
    var indice: Double = 1.6
    /// Fracción del índice que queda después de la caída.
    var indiceSostenido: Double = 0.15
    /// Constante de tiempo (s) de la caída del índice (el brillo del golpe).
    var caidaIndice: Double = 0.18
    /// T60 (s) del sonido en La4; los agudos caen antes.
    var decaimiento: Double = 2.4
    /// Liberación (T60 s) si la nota se suelta antes.
    var liberacion: Double = 1.2
    /// Ataque en segundos (≥ 0,002; 0,004 suena a maza blanda).
    var ataque: Double = 0.004
    /// Parcial extra (relación y nivel), por ejemplo 2,76 para un color de marimba. Nivel 0 = sin parcial.
    var relacionParcial: Double = 2.0
    var nivelParcial: Double = 0.0
    /// Trémolo por voz (motor de vibráfono): profundidad 0...1 y frecuencia.
    var tremolo: Double = 0.0
    var frecuenciaTremolo: Double = 5.0
    /// Desafinación aleatoria por nota en cents (±).
    var desafinacion: Double = 2.0

    /// Campana suave y luminosa.
    static let suave = AjustesCampana()
    /// Vibráfono: modulador 4:1 suave, trémolo del motor.
    static let vibrafono = AjustesCampana(relacion: 4.0, indice: 0.55, indiceSostenido: 0.1, caidaIndice: 0.05,
                                          decaimiento: 3.2, liberacion: 0.8, ataque: 0.003, relacionParcial: 4.0,
                                          nivelParcial: 0.06, tremolo: 0.28, frecuenciaTremolo: 5.2,
                                          desafinacion: 1.0)
    /// Celesta: más brillo, más corta.
    static let celesta = AjustesCampana(relacion: 4.0, indice: 1.1, indiceSostenido: 0.05, caidaIndice: 0.08,
                                        decaimiento: 1.6, liberacion: 0.6, ataque: 0.002, relacionParcial: 2.0,
                                        nivelParcial: 0.12, tremolo: 0, frecuenciaTremolo: 5, desafinacion: 1.5)
    /// Maza de madera (tipo marimba): corta y redonda.
    static let maza = AjustesCampana(relacion: 1.0, indice: 0.9, indiceSostenido: 0.0, caidaIndice: 0.02,
                                     decaimiento: 0.9, liberacion: 0.3, ataque: 0.003, relacionParcial: 3.93,
                                     nivelParcial: 0.18, tremolo: 0, frecuenciaTremolo: 5, desafinacion: 1.0)
}

final class CampanasFM: InstrumentoPolifonico {
    let ajustes: AjustesCampana

    init(_ ajustes: AjustesCampana = .suave, polifonia: Int = 12) {
        self.ajustes = ajustes
        super.init(polifonia: polifonia)
    }

    override func crearVoz() -> Voz { VozCampana(self) }
}

private final class VozCampana: Voz {
    unowned let inst: CampanasFM
    private var fc = 0.0, fm = 0.0, fp = 0.0, ft = 0.0
    private var ic = 0.0, im = 0.0, ip = 0.0, it = 0.0
    private var ind0 = 0.0, indS = 0.0, eI = 1.0, kI = 0.0
    private var nP: Float = 0, eP: Float = 1, kP: Float = 0
    private var trem: Float = 0
    private var amp: Float = 0
    private var gl: Float = 1, gr: Float = 1

    init(_ inst: CampanasFM) { self.inst = inst }

    override func iniciar(_ e: EventoNota) {
        let a = inst.ajustes
        let v = min(1, max(0, e.velocidad))
        var az = Azar(semilla: e.semilla)
        let det = pow(2.0, az.rango(-a.desafinacion, a.desafinacion) / 1200)
        let f = Nota.hz(e.tono) * det
        let fs = FRECUENCIA_MUESTREO
        ic = f / fs
        im = f * a.relacion / fs
        ip = f * a.relacionParcial / fs
        it = a.frecuenciaTremolo / fs
        fc = 0; fm = 0; fp = 0; ft = 0
        // índice según la velocidad, con tope para que no haya aliasing en los agudos
        ind0 = min(a.indice * (0.35 + 0.65 * v), indiceSinAliasing(f, a.relacion))
        indS = a.indiceSostenido
        eI = 1
        kI = coefTau(max(0.003, a.caidaIndice))
        nP = f * a.relacionParcial < 20000 ? Float(a.nivelParcial) : 0
        eP = 1
        kP = Float(coefTau(0.25))
        trem = Float(a.tremolo)
        amp = Float(0.2 * (0.15 + 0.85 * pow(v, 1.3)))
        let semis = e.tono - 69
        let t60 = a.decaimiento * pow(2.0, -semis / 18.0)
        env.configurar(ataque: a.ataque, caida: max(0.1, t60), sostenido: 0, liberacion: a.liberacion)
        env.disparar()
        (gl, gr) = panNota(e.pan)
    }

    override func generar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ desde: Int, _ hasta: Int) {
        let t = TablaSeno.compartida.p
        let inv2pi = 1.0 / (2.0 * Double.pi)
        var c = fc, m = fm, p = fp, tt = ft
        var ei = eI
        var ep = eP
        let ic_ = ic, im_ = im, ip_ = ip, it_ = it
        let i0 = ind0 * inv2pi, isus = indS
        let ki = kI, kp = kP
        let np = nP, tr = trem, am = amp, gL = gl, gR = gr
        var e = env
        var i = desde
        while i < hasta {
            let nv = e.paso()
            if !e.activa {
                activa = false
                break
            }
            let ind = i0 * (isus + (1 - isus) * ei)
            let mm = Double(senoT(t, m))
            var s = senoT(t, c + ind * mm)
            if np > 0 { s += np * ep * senoT(t, p) }
            if tr > 0 { s *= 1 - tr * (0.5 + 0.5 * senoT(t, tt)) }
            let o = s * am * Float(nv)
            l[i] += o * gL
            r[i] += o * gR
            c += ic_; if c >= 1 { c -= 1 }
            m += im_; if m >= 1 { m -= 1 }
            p += ip_; if p >= 1 { p -= 1 }
            tt += it_; if tt >= 1 { tt -= 1 }
            ei *= ki
            ep *= kp
            i += 1
        }
        fc = c; fm = m; fp = p; ft = tt
        eI = ei; eP = ep
        env = e
    }
}

// MARK: - Pad de sierras

/// Ajustes del pad: sierras PolyBLEP desafinadas, repartidas en estéreo, con paso bajo SVF.
struct AjustesPad {
    /// Sierras por nota (3 a 7).
    var sierras: Int = 5
    /// Desafinación máxima en cents (las sierras se reparten en ±desafinacion).
    var desafinacion: Double = 10
    /// Reparto estéreo de las sierras (0...1).
    var ancho: Double = 0.8
    /// Ataque (s) y liberación (T60 s).
    var ataque: Double = 2.0
    var liberacion: Double = 3.5
    /// Corte base del filtro (Hz) y resonancia.
    var corte: Double = 1600
    var resonancia: Double = 0.6
    /// Respiración del corte: profundidad en octavas y período en segundos.
    var respiracion: Double = 0.5
    var periodoRespiracion: Double = 17
    /// Deriva lenta de afinación por sierra (cents).
    var deriva: Double = 2.5
}

final class Pad: InstrumentoPolifonico {
    let ajustes: AjustesPad
    /// Corte del filtro (automatizable, en Hz). La respiración se multiplica encima.
    let corte: Parametro
    private let filtro: FiltroSVF
    private var muestras = 0

    init(_ ajustes: AjustesPad = AjustesPad(), polifonia: Int = 12) {
        self.ajustes = ajustes
        self.corte = Parametro(ajustes.corte)
        self.filtro = FiltroSVF(.pasoBajo, corte: ajustes.corte, resonancia: ajustes.resonancia, polos: 4)
        super.init(polifonia: polifonia)
    }

    override var parametros: [Parametro] { [corte] }

    override func crearVoz() -> Voz { VozPad(self) }

    override func preparar() {
        super.preparar()
        filtro.preparar()
        muestras = 0
    }

    override func postProceso(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int, _ muestra0: Int) {
        let t = Double(muestra0) / FRECUENCIA_MUESTREO
        let fase = t / max(1, ajustes.periodoRespiracion)
        let resp = pow(2.0, ajustes.respiracion * sin(2 * Double.pi * fase))
        filtro.corte.valor = min(18000, max(60, corte.valor(en: t) * resp))
        filtro.procesar(l, r, n, t)
    }
}

private final class VozPad: Voz {
    unowned let inst: Pad
    private let maxS = 7
    private var fase = [Double](repeating: 0, count: 7)
    private var inc = [Double](repeating: 0, count: 7)
    private var base = [Double](repeating: 0, count: 7)
    private var lfoF = [Double](repeating: 0, count: 7)
    private var lfoI = [Double](repeating: 0, count: 7)
    private var pl = [Float](repeating: 0, count: 7)
    private var pr = [Float](repeating: 0, count: 7)
    private var ns = 5
    private var amp: Float = 0
    private var deriva = 0.0

    init(_ inst: Pad) { self.inst = inst }

    override func iniciar(_ e: EventoNota) {
        let a = inst.ajustes
        ns = min(maxS, max(3, a.sierras))
        var az = Azar(semilla: e.semilla)
        let f = Nota.hz(e.tono)
        deriva = a.deriva
        for k in 0..<ns {
            // reparto simétrico de la desafinación y del estéreo
            let u = ns == 1 ? 0 : Double(k) / Double(ns - 1) * 2 - 1      // -1...1
            let cents = u * a.desafinacion + az.rango(-1.5, 1.5)
            base[k] = f * pow(2.0, cents / 1200) / FRECUENCIA_MUESTREO
            inc[k] = base[k]
            fase[k] = az.unidad()
            lfoF[k] = az.unidad()
            lfoI[k] = az.rango(0.07, 0.19) / FRECUENCIA_MUESTREO
            let pan = (k % 2 == 0 ? -1.0 : 1.0) * abs(u) * a.ancho + e.pan
            let g = panPotencia(min(1, max(-1, pan)))
            pl[k] = g.0
            pr[k] = g.1
        }
        let v = min(1, max(0, e.velocidad))
        amp = Float(0.16 * (0.45 + 0.55 * v) / Double(ns).squareRoot())
        env.configurar(ataque: a.ataque, caida: 1, sostenido: 1, liberacion: a.liberacion, ataqueSuave: true)
        env.disparar()
    }

    override func generar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ desde: Int, _ hasta: Int) {
        let n = hasta - desde
        // deriva lenta de afinación por sierra, por bloque
        for k in 0..<ns {
            lfoF[k] += lfoI[k] * Double(n)
            if lfoF[k] >= 1 { lfoF[k] -= 1 }
            let c = deriva * sin(2 * Double.pi * lfoF[k])
            inc[k] = base[k] * (1 + c * 0.000577789)
        }
        var e = env
        let am = amp
        let cuantos = ns
        fase.withUnsafeMutableBufferPointer { fz in
            inc.withUnsafeBufferPointer { dz in
                pl.withUnsafeBufferPointer { gl in
                    pr.withUnsafeBufferPointer { gr in
                        var i = desde
                        while i < hasta {
                            let nv = e.paso()
                            if !e.activa {
                                activa = false
                                break
                            }
                            var sl: Float = 0, sr: Float = 0
                            for k in 0..<cuantos {
                                let t = fz[k], dt = dz[k]
                                let s = Float(2 * t - 1 - polyBLEP(t, dt))
                                var nt = t + dt
                                if nt >= 1 { nt -= 1 }
                                fz[k] = nt
                                sl += s * gl[k]
                                sr += s * gr[k]
                            }
                            let g = am * Float(nv)
                            l[i] += sl * g
                            r[i] += sr * g
                            i += 1
                        }
                    }
                }
            }
        }
        env = e
    }
}

// MARK: - Bajo suave

/// Ajustes del bajo: seno con segundo y tercer armónico, ataque redondo, calidez suave. Mono.
struct AjustesBajo {
    var armonico2: Double = 0.22
    var armonico3: Double = 0.05
    /// Ataque en s (≥ 0,002).
    var ataque: Double = 0.008
    /// Caída (T60 s) hacia el sostenido y nivel de sostenido.
    var caida: Double = 1.2
    var sostenido: Double = 0.7
    /// Caída lenta del sostenido (T60 s, 0 = sin caída).
    var decaimiento: Double = 7
    /// Liberación (T60 s).
    var liberacion: Double = 0.14
    /// Calidez (saturación suave, 0 = limpio).
    var calidez: Double = 0.6
    /// Afinación inicial algo alta que se asienta (cents), como una cuerda.
    var asentamiento: Double = 8
}

final class Bajo: InstrumentoPolifonico {
    let ajustes: AjustesBajo
    init(_ ajustes: AjustesBajo = AjustesBajo(), polifonia: Int = 3) {
        self.ajustes = ajustes
        super.init(polifonia: polifonia)
    }
    override func crearVoz() -> Voz { VozBajo(self) }
}

private final class VozBajo: Voz {
    unowned let inst: Bajo
    private var fase = 0.0, inc = 0.0
    private var h2: Float = 0, h3: Float = 0
    private var brillo = 1.0, kBrillo = 0.0
    private var desv = 0.0, kDesv = 0.0
    private var amp: Float = 0
    private var drive: Float = 0

    init(_ inst: Bajo) { self.inst = inst }

    override func iniciar(_ e: EventoNota) {
        let a = inst.ajustes
        let v = min(1, max(0, e.velocidad))
        inc = Nota.hz(e.tono) / FRECUENCIA_MUESTREO
        fase = 0
        h2 = Float(a.armonico2 * (0.6 + 0.6 * v))
        h3 = Float(a.armonico3 * (0.5 + 0.8 * v))
        brillo = 1
        kBrillo = coefTau(0.35)
        desv = a.asentamiento * 0.000577789
        kDesv = coefTau(0.03)
        amp = Float(0.3 * (0.25 + 0.75 * pow(v, 1.2)))
        drive = Float(a.calidez)
        env.configurar(ataque: a.ataque, caida: a.caida, sostenido: a.sostenido, caidaSostenida: a.decaimiento,
                       liberacion: a.liberacion)
        env.disparar()
    }

    override func generar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ desde: Int, _ hasta: Int) {
        let t = TablaSeno.compartida.p
        var p = fase
        var b = brillo, d = desv
        let kb = kBrillo, kd = kDesv, base = inc
        let a2 = h2, a3 = h3, am = amp, dr = drive
        var e = env
        var i = desde
        while i < hasta {
            let nv = e.paso()
            if !e.activa {
                activa = false
                break
            }
            let bf = Float(0.45 + 0.55 * b)
            var s = senoT(t, p) + a2 * bf * senoT(t, 2 * p) + a3 * bf * bf * senoT(t, 3 * p)
            if dr > 0 { s = saturarSuave(s * (1 + dr)) / (1 + 0.35 * dr) }
            let o = s * am * Float(nv)
            l[i] += o
            r[i] += o
            p += base * (1 + d)
            if p >= 1 { p -= 1 }
            b *= kb
            d *= kd
            i += 1
        }
        fase = p
        brillo = b
        desv = d
        env = e
    }
}

// MARK: - Cuerda pulsada (Karplus-Strong extendido)

/// Ajustes de la cuerda pulsada (Karplus-Strong con afinación fina por all-pass, Jaffe y Smith 1983).
struct AjustesCuerda {
    /// Brillo de la excitación (0...1).
    var brillo: Double = 0.55
    /// Posición de la púa (0,05 a 0,5; 0,13 suena a guitarra).
    var posicion: Double = 0.13
    /// T60 (s) en La3; más corto en los agudos.
    var decaimiento: Double = 3.5
    /// Peso del filtro de pérdidas (0,5 = más opaco; 0,15 = más brillante y largo).
    var perdida: Double = 0.5
    /// Liberación (T60 s) al soltar (apagado con la mano).
    var liberacion: Double = 0.12
}

final class CuerdaPulsada: InstrumentoPolifonico {
    let ajustes: AjustesCuerda
    init(_ ajustes: AjustesCuerda = AjustesCuerda(), polifonia: Int = 8) {
        self.ajustes = ajustes
        super.init(polifonia: polifonia)
    }
    override func crearVoz() -> Voz { VozCuerda(self) }
}

private final class VozCuerda: Voz {
    unowned let inst: CuerdaPulsada
    private let capacidad = 2400              // hasta ~20 Hz
    private let buf: UnsafeMutablePointer<Float>
    private var largo = 100, pos = 0
    private var S: Float = 0.5
    private var rho: Float = 0.99
    private var C: Float = 0
    private var xPrev: Float = 0, apX: Float = 0, apY: Float = 0
    private var dcX: Float = 0, dcY: Float = 0
    private var amp: Float = 0
    private var gl: Float = 1, gr: Float = 1
    private var maxBloque: Float = 0
    private var edad = 0

    init(_ inst: CuerdaPulsada) {
        self.inst = inst
        buf = UnsafeMutablePointer<Float>.allocate(capacity: 2400)
        buf.initialize(repeating: 0, count: 2400)
    }

    deinit { buf.deallocate() }

    override func iniciar(_ e: EventoNota) {
        let a = inst.ajustes
        let v = min(1, max(0, e.velocidad))
        let f = min(4000, max(25, Nota.hz(e.tono)))
        let L = FRECUENCIA_MUESTREO / f
        S = Float(min(0.5, max(0.05, a.perdida)))
        let N = max(4, min(capacidad - 1, Int(floor(L - Double(S) - 0.1))))
        let delta = L - Double(S) - Double(N)
        C = Float((1 - delta) / (1 + delta))
        largo = N
        pos = 0
        // pérdidas para el T60 pedido en la fundamental
        let t60 = a.decaimiento * pow(2.0, -(e.tono - 57) / 24.0)
        let gPeriodo = pow(10.0, -3.0 / (max(0.1, t60) * f))
        let gFiltro = abs(cos(Double.pi * f / FRECUENCIA_MUESTREO))
        rho = Float(min(0.99995, gPeriodo / max(0.5, gFiltro)))
        // excitación: ruido filtrado según velocidad y brillo, con peine de posición de púa
        var ruido = RuidoRapido(semilla: e.semilla)
        var lp = PasoBajo1()
        lp.configurar(400 + 7000 * a.brillo * (0.3 + 0.7 * v))
        var media: Float = 0
        for k in 0..<N {
            let x = lp.procesar(ruido.siguiente())
            buf[k] = x
            media += x
        }
        media /= Float(N)
        for k in 0..<N { buf[k] -= media }
        let off = max(1, Int(Double(N) * min(0.5, max(0.02, a.posicion))))
        var peine = [Float](repeating: 0, count: N)
        for k in 0..<N { peine[k] = buf[k] - (k >= off ? buf[k - off] : 0) }
        var pico: Float = 1e-6
        for k in 0..<N { pico = max(pico, abs(peine[k])) }
        for k in 0..<N { buf[k] = peine[k] / pico }
        xPrev = 0; apX = 0; apY = 0; dcX = 0; dcY = 0
        amp = Float(0.22 * (0.2 + 0.8 * pow(v, 1.2)))
        (gl, gr) = panNota(e.pan)
        maxBloque = 1
        edad = 0
        env.configurar(ataque: 0.002, caida: 1, sostenido: 1, liberacion: a.liberacion)
        env.disparar()
    }

    override func alSoltar() {
        env.soltar()
        rho *= 0.995
    }

    override func generar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ desde: Int, _ hasta: Int) {
        var p = pos
        let N = largo
        let s = S, c = C, ro = rho
        var xp = xPrev, ax = apX, ay = apY, dx = dcX, dy = dcY
        let am = amp, gL = gl, gR = gr
        var e = env
        var pico: Float = 0
        var i = desde
        while i < hasta {
            let nv = e.paso()
            if !e.activa {
                activa = false
                break
            }
            let x = buf[p]
            // pérdidas (promedio ponderado) y all-pass de afinación fina
            let lpv = (1 - s) * x + s * xp
            xp = x
            let ap = c * lpv + ax - c * ay
            ax = lpv
            ay = ap
            buf[p] = ro * ap
            p += 1
            if p >= N { p = 0 }
            // filtro de CC a la salida
            dy = x - dx + 0.995 * dy
            dx = x
            let o = dy * am * Float(nv)
            pico = max(pico, abs(dy))
            l[i] += o * gL
            r[i] += o * gR
            i += 1
        }
        pos = p
        xPrev = xp; apX = ax; apY = ay; dcX = dx; dcY = dy
        env = e
        edad += hasta - desde
        // si la cuerda ya se apagó sola, se libera la voz
        if pico < 2e-5 && edad > 4800 { activa = false }
    }
}
