// Efectos de modulación y color: chorus, delay ping-pong, saturación, trémolo/autopan, wow y flutter.
// Todos los osciladores parten de la muestra 0: el resultado no depende de la duración.

import Foundation

// MARK: - Chorus

/// Chorus estéreo de una línea por canal, modulada en cuadratura (L y R a 90°).
final class Chorus: Efecto {
    /// Retardo base en segundos.
    var retardo: Double
    /// Profundidad de la modulación en segundos (pico).
    var profundidad: Double
    /// Frecuencia del LFO en Hz.
    var frecuencia: Double
    /// Mezcla húmeda (0...1).
    let mezcla: Parametro
    private var dl = LineaDeRetardo(maximo: 8)
    private var dr = LineaDeRetardo(maximo: 8)
    private var muestra = 0

    init(retardo: Double = 0.012, profundidad: Double = 0.0025, frecuencia: Double = 0.45, mezcla: Double = 0.35) {
        self.retardo = retardo
        self.profundidad = profundidad
        self.frecuencia = frecuencia
        self.mezcla = Parametro(mezcla)
    }

    var parametros: [Parametro] { [mezcla] }

    func preparar() {
        let m = Int((retardo + profundidad) * FRECUENCIA_MUESTREO) + 8
        dl = LineaDeRetardo(maximo: m)
        dr = LineaDeRetardo(maximo: m)
        muestra = 0
    }

    func procesar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int, _ t0: Double) {
        let t = TablaSeno.compartida.p
        let w = Float(mezcla.valor(en: t0))
        let base = retardo * FRECUENCIA_MUESTREO
        let prof = profundidad * FRECUENCIA_MUESTREO
        let inc = frecuencia / FRECUENCIA_MUESTREO
        var fase = Double(muestra) * inc
        fase -= fase.rounded(.down)
        for i in 0..<n {
            let xl = l[i], xr = r[i]
            dl.escribir(xl)
            dr.escribir(xr)
            let ml = Double(senoT(t, fase))
            let mr = Double(senoT(t, fase + 0.25))
            let yl = dl.leerHermite(max(2, base + prof * ml))
            let yr = dr.leerHermite(max(2, base + prof * mr))
            l[i] = xl + w * (yl - xl)
            r[i] = xr + w * (yr - xr)
            fase += inc
            if fase >= 1 { fase -= 1 }
        }
        muestra += n
    }
}

// MARK: - Delay ping-pong

/// Delay ping-pong con realimentación filtrada (paso bajo y paso alto en el lazo).
/// Pensado como retorno (envío): devuelve solo la señal húmeda. Las repeticiones alternan
/// izquierda y derecha y cada una se oscurece un poco más.
final class DelayPingPong: Efecto {
    /// Tiempo de cada repetición en segundos (por ejemplo, corchea con puntillo = 0,75 pulsos).
    var tiempo: Double
    /// Realimentación (0...0,9).
    let realimentacion: Parametro
    var pasoBajo: Double
    var pasoAlto: Double
    /// Ancho estéreo de las repeticiones (0 = mono, 1 = extremos).
    var ancho: Double
    private var dl = LineaDeRetardo(maximo: 8)
    private var dr = LineaDeRetardo(maximo: 8)
    private var lpL = SVF(), lpR = SVF(), hpL = SVF(), hpR = SVF()
    private var d = 1

    init(tiempo: Double, realimentacion: Double = 0.35, pasoBajo: Double = 3500, pasoAlto: Double = 250,
         ancho: Double = 0.9) {
        self.tiempo = tiempo
        self.realimentacion = Parametro(realimentacion)
        self.pasoBajo = pasoBajo
        self.pasoAlto = pasoAlto
        self.ancho = ancho
    }

    var parametros: [Parametro] { [realimentacion] }

    func preparar() {
        d = max(2, Int((tiempo * FRECUENCIA_MUESTREO).rounded()))
        dl = LineaDeRetardo(maximo: d + 4)
        dr = LineaDeRetardo(maximo: d + 4)
        lpL = SVF(); lpR = SVF(); hpL = SVF(); hpR = SVF()
        lpL.configurar(pasoBajo, 0.6); lpR.configurar(pasoBajo, 0.6)
        hpL.configurar(pasoAlto, 0.6); hpR.configurar(pasoAlto, 0.6)
    }

    func procesar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int, _ t0: Double) {
        let fb = Float(min(0.92, max(0, realimentacion.valor(en: t0))))
        let w = Float(min(1, max(0, ancho)))
        let gA = 0.5 + 0.5 * w, gB = 0.5 - 0.5 * w
        var a = lpL, b = lpR, c = hpL, e = hpR
        for i in 0..<n {
            let entrada = 0.5 * (l[i] + r[i])
            let sl = dl.leer(d)
            let sr = dr.leer(d)
            // izquierda recibe la entrada y lo que vuelve de la derecha; derecha recibe lo de la izquierda
            var il = entrada + fb * sr
            il = c.pasoAlto(a.pasoBajo(il))
            var ir = fb * sl
            ir = e.pasoAlto(b.pasoBajo(ir))
            dl.escribir(saturarSuave(il))
            dr.escribir(saturarSuave(ir))
            l[i] = gA * sl + gB * sr
            r[i] = gB * sl + gA * sr
        }
        lpL = a; lpR = b; hpL = c; hpR = e
    }
}

// MARK: - Saturación tanh con antialias (ADAA de primer orden)

/// Saturación tanh con antiderivada (ADAA), sin aliasing audible.
/// `impulso` = ganancia antes de la curva (1 = leve, 3 = notoria). Ganancia de pequeña señal = 1.
final class Saturacion: Efecto {
    let impulso: Parametro
    /// Mezcla con la señal limpia (0...1).
    var mezcla: Double
    private var xl = 0.0, xr = 0.0

    init(impulso: Double = 1.5, mezcla: Double = 1) {
        self.impulso = Parametro(impulso)
        self.mezcla = mezcla
    }

    var parametros: [Parametro] { [impulso] }

    func preparar() {
        xl = 0
        xr = 0
    }

    @inline(__always) private static func lnCosh(_ x: Double) -> Double {
        let a = abs(x)
        return a + log1p(exp(-2 * a)) - 0.6931471805599453
    }

    @inline(__always) private static func adaa(_ x: Double, _ x1: Double) -> Double {
        let dx = x - x1
        if abs(dx) < 1e-6 { return tanh(0.5 * (x + x1)) }
        return (lnCosh(x) - lnCosh(x1)) / dx
    }

    func procesar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int, _ t0: Double) {
        let k = max(0.05, impulso.valor(en: t0))
        let inv = 1.0 / k
        let m = mezcla
        var a = xl, b = xr
        for i in 0..<n {
            let x = Double(l[i]) * k
            let y = Double(r[i]) * k
            let sx = Saturacion.adaa(x, a) * inv
            let sy = Saturacion.adaa(y, b) * inv
            a = x; b = y
            l[i] = Float(m * sx + (1 - m) * Double(l[i]))
            r[i] = Float(m * sy + (1 - m) * Double(r[i]))
        }
        xl = a; xr = b
    }
}

// MARK: - Trémolo y autopan

/// Trémolo (volumen) o autopan (potencia constante) con un LFO senoidal.
final class Tremolo: Efecto {
    var frecuencia: Double
    /// Profundidad 0...1.
    let profundidad: Parametro
    /// true: autopan; false: trémolo de volumen.
    var autopan: Bool
    private var muestra = 0

    init(frecuencia: Double = 4.0, profundidad: Double = 0.25, autopan: Bool = true) {
        self.frecuencia = frecuencia
        self.profundidad = Parametro(profundidad)
        self.autopan = autopan
    }

    var parametros: [Parametro] { [profundidad] }

    func preparar() { muestra = 0 }

    func procesar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int, _ t0: Double) {
        let t = TablaSeno.compartida.p
        let d = min(1, max(0, profundidad.valor(en: t0)))
        let inc = frecuencia / FRECUENCIA_MUESTREO
        var fase = Double(muestra) * inc
        fase -= fase.rounded(.down)
        let s2 = Float(2.0.squareRoot())
        for i in 0..<n {
            let s = Double(senoT(t, fase))
            if autopan {
                // ángulo de paneo alrededor del centro; ganancia 1 en el centro
                let th = 0.125 + 0.125 * d * s    // en ciclos: 0,125 = 45°
                let gl = senoT(t, th + 0.25) * s2  // cos
                let gr = senoT(t, th) * s2         // sin
                l[i] *= gl
                r[i] *= gr
            } else {
                let g = Float(1 - d * (0.5 + 0.5 * s))
                l[i] *= g
                r[i] *= g
            }
            fase += inc
            if fase >= 1 { fase -= 1 }
        }
        muestra += n
    }
}

// MARK: - Wow y flutter

/// Wow y flutter de cinta: retardo modulado (Hermite) que mueve la afinación.
/// `wow` y `flutter` en cents de desviación pico; `deriva` (0...1) agrega irregularidad lenta.
final class WowFlutter: Efecto {
    var wow: Double
    var frecuenciaWow: Double
    var flutter: Double
    var frecuenciaFlutter: Double
    var deriva: Double
    /// Cantidad global (0 = sin efecto). Automatizable.
    let cantidad: Parametro
    private var dl = LineaDeRetardo(maximo: 8)
    private var dr = LineaDeRetardo(maximo: 8)
    private var muestra = 0
    private var ruido = RuidoLento(semilla: 7, frecuencia: 0.3)
    private var ruido2 = RuidoLento(semilla: 11, frecuencia: 0.11)
    private var aw = 0.0, af = 0.0, base = 0.0
    private var prevW = 0.0, prevOff = 0.0, iniciado = false
    private let semilla: UInt64

    init(wow: Double = 3, frecuenciaWow: Double = 0.5, flutter: Double = 0.6, frecuenciaFlutter: Double = 7.5,
         deriva: Double = 0.5, semilla: UInt64 = 1) {
        self.wow = wow
        self.frecuenciaWow = frecuenciaWow
        self.flutter = flutter
        self.frecuenciaFlutter = frecuenciaFlutter
        self.deriva = deriva
        self.cantidad = Parametro(1)
        self.semilla = semilla
    }

    var parametros: [Parametro] { [cantidad] }

    func preparar() {
        // amplitud del retardo (s) para una desviación de c cents a frecuencia f: c / (1731,23 · 2π f)
        aw = wow / (1731.234 * 2 * Double.pi * max(0.05, frecuenciaWow)) * FRECUENCIA_MUESTREO
        af = flutter / (1731.234 * 2 * Double.pi * max(0.5, frecuenciaFlutter)) * FRECUENCIA_MUESTREO
        base = (aw * (1 + deriva) + af) * 1.6 + 4
        let m = Int(base * 2) + 16
        dl = LineaDeRetardo(maximo: m)
        dr = LineaDeRetardo(maximo: m)
        ruido = RuidoLento(semilla: Azar.combinar(semilla, 101), frecuencia: 0.3)
        ruido2 = RuidoLento(semilla: Azar.combinar(semilla, 202), frecuencia: 0.11)
        muestra = 0
        iniciado = false
    }

    func procesar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int, _ t0: Double) {
        let t = TablaSeno.compartida.p
        let c = min(1, max(0, cantidad.valor(en: t0)))
        let incW = frecuenciaWow / FRECUENCIA_MUESTREO
        let incF = frecuenciaFlutter / FRECUENCIA_MUESTREO
        var fw = Double(muestra) * incW
        fw -= fw.rounded(.down)
        var ff = Double(muestra) * incF
        ff -= ff.rounded(.down)
        // la irregularidad lenta se calcula por bloque y se interpola por muestra
        if !iniciado {
            prevW = aw * c * (1 + deriva * 0.5 * ruido.avanzar(0))
            prevOff = aw * c * deriva * 0.6 * ruido2.avanzar(0)
            iniciado = true
        }
        let r1 = ruido.avanzar(n)
        let r2 = ruido2.avanzar(n)
        let nuevoW = aw * c * (1 + deriva * 0.5 * r1)
        let nuevoOff = aw * c * deriva * 0.6 * r2
        let pasoW = (nuevoW - prevW) / Double(n)
        let pasoOff = (nuevoOff - prevOff) / Double(n)
        var ampW = prevW, off = prevOff
        prevW = nuevoW
        prevOff = nuevoOff
        let ampF = af * c
        for i in 0..<n {
            ampW += pasoW
            off += pasoOff
            dl.escribir(l[i])
            dr.escribir(r[i])
            let d = base + off + ampW * Double(senoT(t, fw)) + ampF * Double(senoT(t, ff))
            l[i] = dl.leerHermite(d)
            r[i] = dr.leerHermite(d)
            fw += incW
            if fw >= 1 { fw -= 1 }
            ff += incF
            if ff >= 1 { ff -= 1 }
        }
        muestra += n
    }
}
