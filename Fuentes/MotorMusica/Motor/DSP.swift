// Piezas básicas de señal: tabla de seno, PolyBLEP, envolventes, líneas de retardo
// e interpolación. Todo con búferes preasignados (nada de memoria nueva por muestra).

import Foundation

@inline(__always) func dbALineal(_ db: Double) -> Double { pow(10.0, db / 20.0) }
@inline(__always) func linealADb(_ x: Double) -> Double { 20.0 * log10(max(x, 1e-12)) }

/// Coeficiente de un decaimiento exponencial que cae 60 dB en `t60` segundos.
@inline(__always) func coefT60(_ t60: Double, _ fs: Double = FRECUENCIA_MUESTREO) -> Double {
    if t60 <= 0 { return 0 }
    return exp(-6.907755278982137 / (t60 * fs))
}

/// Coeficiente de un filtro de un polo con constante de tiempo `tau` segundos.
@inline(__always) func coefTau(_ tau: Double, _ fs: Double = FRECUENCIA_MUESTREO) -> Double {
    if tau <= 0 { return 0 }
    return exp(-1.0 / (tau * fs))
}

/// Tabla de seno compartida (4096 puntos + guarda), interpolación lineal (error < -120 dB).
final class TablaSeno {
    static let compartida = TablaSeno()
    static let n = 4096
    let p: UnsafeMutablePointer<Float>

    private init() {
        p = UnsafeMutablePointer<Float>.allocate(capacity: TablaSeno.n + 2)
        for i in 0...(TablaSeno.n + 1) {
            p[i] = Float(sin(2.0 * Double.pi * Double(i) / Double(TablaSeno.n)))
        }
    }
}

/// Seno de una fase en ciclos (cualquier real). `t` = TablaSeno.compartida.p
@inline(__always) func senoT(_ t: UnsafeMutablePointer<Float>, _ fase: Double) -> Float {
    let x = fase - fase.rounded(.down)
    let idx = x * 4096.0
    let i = Int(idx)
    let f = Float(idx - Double(i))
    let a = t[i]
    return a + (t[i + 1] - a) * f
}

/// Corrección PolyBLEP de dos muestras. t = fase en [0, 1), dt = incremento por muestra.
@inline(__always) func polyBLEP(_ t: Double, _ dt: Double) -> Double {
    if t < dt {
        let x = t / dt
        return x + x - x * x - 1.0
    } else if t > 1.0 - dt {
        let x = (t - 1.0) / dt
        return x * x + x + x + 1.0
    }
    return 0
}

/// Saturación suave racional (aprox. de tanh, exacta en 0 y acotada a ±1).
@inline(__always) func saturarSuave(_ x: Float) -> Float {
    let c = min(3, max(-3, x))
    let c2 = c * c
    return c * (27 + c2) / (27 + 9 * c2)
}

/// Interpolación cúbica de Hermite entre y0 e y1 (ym1 y y2 son los vecinos).
@inline(__always) func hermite(_ ym1: Float, _ y0: Float, _ y1: Float, _ y2: Float, _ t: Float) -> Float {
    let c1 = 0.5 * (y1 - ym1)
    let c2 = ym1 - 2.5 * y0 + 2 * y1 - 0.5 * y2
    let c3 = 0.5 * (y2 - ym1) + 1.5 * (y0 - y1)
    return ((c3 * t + c2) * t + c1) * t + y0
}

/// Paneo de potencia constante con ganancia 1 al centro: devuelve (gL, gR) para pan en [-1, 1].
@inline(__always) func panPotencia(_ pan: Double) -> (Float, Float) {
    let p = min(1, max(-1, pan))
    let th = (p + 1) * Double.pi / 4
    return (Float(cos(th) * 2.0.squareRoot()), Float(sin(th) * 2.0.squareRoot()))
}

// MARK: - Envolvente ADSR sin clics

/// ADSR por muestra. Ataque ≥ 2 ms (curva suave de coseno o lineal), caída exponencial al
/// sostenido, sostenido que puede decaer lento, liberación exponencial ≥ 20 ms (T60).
struct Envolvente {
    enum Etapa { case inactiva, ataque, caida, sostenido, liberacion }

    var etapa: Etapa = .inactiva
    var nivel: Double = 0
    private var faseAtaque: Double = 0
    private var incAtaque: Double = 0
    private var ataqueSuave = false
    private var objetivoSostenido: Double = 1
    private var coefCaida: Double = 0
    private var coefSostenido: Double = 1
    private var coefLiberacion: Double = 0

    /// ataque (s), caida (T60 s hacia el sostenido), sostenido (0...1), caidaSostenida (T60 s, 0 = sin caída),
    /// liberacion (T60 s), ataqueSuave (curva de coseno, ideal para pads).
    mutating func configurar(ataque: Double, caida: Double, sostenido: Double, caidaSostenida: Double = 0,
                             liberacion: Double, ataqueSuave: Bool = false) {
        let a = max(0.002, ataque)
        incAtaque = 1.0 / (a * FRECUENCIA_MUESTREO)
        self.ataqueSuave = ataqueSuave
        objetivoSostenido = min(1, max(0, sostenido))
        coefCaida = coefT60(max(0.001, caida))
        coefSostenido = caidaSostenida > 0 ? coefT60(caidaSostenida) : 1
        coefLiberacion = coefT60(max(0.02, liberacion))
    }

    mutating func disparar() {
        etapa = .ataque
        faseAtaque = 0
        nivel = 0
    }

    /// Pasa a liberación desde el nivel actual (sin saltos).
    mutating func soltar() {
        if etapa != .inactiva { etapa = .liberacion }
    }

    /// Liberación con otro T60 (por ejemplo, 0,02 s al robar la voz).
    mutating func soltar(t60: Double) {
        coefLiberacion = coefT60(max(0.02, t60))
        if etapa != .inactiva { etapa = .liberacion }
    }

    var activa: Bool { etapa != .inactiva }

    /// Avanza una muestra y devuelve el nivel.
    @inline(__always)
    mutating func paso() -> Double {
        switch etapa {
        case .ataque:
            faseAtaque += incAtaque
            if faseAtaque >= 1 {
                nivel = 1
                etapa = .caida
            } else if ataqueSuave {
                nivel = 0.5 - 0.5 * cos(Double.pi * faseAtaque)
            } else {
                nivel = faseAtaque
            }
        case .caida:
            nivel = objetivoSostenido + (nivel - objetivoSostenido) * coefCaida
            if nivel - objetivoSostenido < 1e-4 { etapa = .sostenido }
        case .sostenido:
            nivel *= coefSostenido
        case .liberacion:
            nivel *= coefLiberacion
            if nivel < 1e-5 {
                nivel = 0
                etapa = .inactiva
            }
        case .inactiva:
            nivel = 0
        }
        return nivel
    }
}

// MARK: - Línea de retardo

/// Línea de retardo circular (potencia de 2) con lectura entera, lineal y de Hermite.
final class LineaDeRetardo {
    let capacidad: Int
    let mascara: Int
    let b: UnsafeMutablePointer<Float>
    var pos = 0

    init(maximo: Int) {
        var c = 4
        while c < maximo + 4 { c <<= 1 }
        capacidad = c
        mascara = c - 1
        b = UnsafeMutablePointer<Float>.allocate(capacity: c)
        b.initialize(repeating: 0, count: c)
    }

    deinit { b.deallocate() }

    func limpiar() {
        b.update(repeating: 0, count: capacidad)
        pos = 0
    }

    @inline(__always) func escribir(_ x: Float) {
        b[pos] = x
        pos = (pos + 1) & mascara
    }

    /// Valor escrito hace `d` muestras (d ≥ 1).
    @inline(__always) func leer(_ d: Int) -> Float {
        b[(pos - d) & mascara]
    }

    /// Lectura fraccionaria de Hermite (d ≥ 2).
    @inline(__always) func leerHermite(_ d: Double) -> Float {
        let di = Int(d)
        let f = Float(d - Double(di))
        // posición del valor escrito hace d muestras: entre (pos - di) y (pos - di - 1)
        let i0 = (pos - di) & mascara
        let y0 = b[i0]
        let y1 = b[(i0 - 1) & mascara]
        let ym1 = b[(i0 + 1) & mascara]
        let y2 = b[(i0 - 2) & mascara]
        return hermite(ym1, y0, y1, y2, f)
    }

    /// Lectura fraccionaria lineal.
    @inline(__always) func leerLineal(_ d: Double) -> Float {
        let di = Int(d)
        let f = Float(d - Double(di))
        let i0 = (pos - di) & mascara
        let y0 = b[i0]
        let y1 = b[(i0 - 1) & mascara]
        return y0 + (y1 - y0) * f
    }
}

// MARK: - Filtros de un polo

/// Paso bajo de un polo (y += a·(x - y)).
struct PasoBajo1 {
    var a: Float = 1
    var y: Float = 0
    mutating func configurar(_ hz: Double) {
        a = Float(1.0 - exp(-2.0 * Double.pi * min(hz, 0.49 * FRECUENCIA_MUESTREO) / FRECUENCIA_MUESTREO))
    }
    @inline(__always) mutating func procesar(_ x: Float) -> Float {
        y += a * (x - y)
        return y
    }
}

/// Paso alto de un polo (x - pasoBajo(x)).
struct PasoAlto1 {
    var lp = PasoBajo1()
    mutating func configurar(_ hz: Double) { lp.configurar(hz) }
    @inline(__always) mutating func procesar(_ x: Float) -> Float {
        x - lp.procesar(x)
    }
}

/// Oscilador lento de ruido suave (valor aleatorio interpolado con coseno), para derivas y wow.
struct RuidoLento {
    private var azar: Azar
    private var a: Double = 0
    private var b: Double = 0
    private var fase: Double = 0
    private var inc: Double = 0

    init(semilla: UInt64, frecuencia: Double) {
        azar = Azar(semilla: semilla)
        a = azar.rango(-1, 1)
        b = azar.rango(-1, 1)
        inc = frecuencia / FRECUENCIA_MUESTREO
    }

    /// Avanza `n` muestras y devuelve el valor en [-1, 1].
    @inline(__always) mutating func avanzar(_ n: Int = 1) -> Double {
        fase += inc * Double(n)
        while fase >= 1 {
            fase -= 1
            a = b
            b = azar.rango(-1, 1)
        }
        let w = 0.5 - 0.5 * cos(Double.pi * fase)
        return a + (b - a) * w
    }
}
