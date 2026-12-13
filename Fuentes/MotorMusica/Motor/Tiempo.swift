// Tiempo musical: compases y pulsos a segundos, swing y humanización con semilla.

import Foundation

/// Frecuencia de muestreo fija del motor.
let FRECUENCIA_MUESTREO: Double = 48_000

struct Tiempo {
    /// Pulsos (negras) por minuto. Fijo en toda la pieza.
    let bpm: Double
    /// Pulsos por compás (4 = 4/4).
    let pulsosPorCompas: Int
    /// Swing de semicorcheas: 0,5 = recto; 0,6 = la primera dura el 60 % del par.
    var swing: Double
    /// Swing de corcheas (0,5 = recto). Úsalo en lugar del de semicorcheas, no ambos.
    var swingCorcheas: Double

    init(bpm: Double, pulsosPorCompas: Int = 4, swing: Double = 0.5, swingCorcheas: Double = 0.5) {
        self.bpm = bpm
        self.pulsosPorCompas = pulsosPorCompas
        self.swing = swing
        self.swingCorcheas = swingCorcheas
    }

    var segundosPorPulso: Double { 60.0 / bpm }
    var segundosPorCompas: Double { segundosPorPulso * Double(pulsosPorCompas) }

    /// Deforma una posición dentro de pares de unidades (swing lineal por tramos).
    @inline(__always)
    private static func deformar(_ x: Double, _ s: Double) -> Double {
        if s == 0.5 { return x }
        let base = floor(x / 2.0) * 2.0
        let f = x - base
        let g = f < 1.0 ? f * 2.0 * s : 2.0 * s + (f - 1.0) * 2.0 * (1.0 - s)
        return base + g
    }

    /// Pulso global (desde el inicio) con swing aplicado, en pulsos.
    func pulsosConSwing(_ pulsos: Double) -> Double {
        var p16 = pulsos * 4.0
        p16 = Tiempo.deformar(p16, swing)
        var p8 = p16 / 2.0
        p8 = Tiempo.deformar(p8, swingCorcheas)
        return p8 / 2.0
    }

    /// Segundos de un pulso global (fraccionario), con swing.
    func segundos(pulsos: Double) -> Double {
        pulsosConSwing(pulsos) * segundosPorPulso
    }

    /// Segundos de (compás, pulso dentro del compás), con swing.
    func segundos(compas: Int, pulso: Double = 0) -> Double {
        segundos(pulsos: Double(compas * pulsosPorCompas) + pulso)
    }

    /// Segundos de (compás, semicorchea 0...15 dentro del compás), con swing.
    func segundos(compas: Int, semicorchea: Double) -> Double {
        segundos(pulsos: Double(compas * pulsosPorCompas) + semicorchea / 4.0)
    }

    /// Segundos de un pulso global, sin swing.
    func segundosRecto(pulsos: Double) -> Double {
        pulsos * segundosPorPulso
    }

    /// Duración en segundos de una cantidad de pulsos (sin swing).
    func duracion(pulsos: Double) -> Double {
        pulsos * segundosPorPulso
    }

    /// Compás que contiene un instante (sin swing; los compases empiezan en tiempo recto).
    func compas(en segundos: Double) -> Int {
        Int(floor(segundos / segundosPorCompas + 1e-9))
    }
}

/// Humanización con semilla: microdesfase y variación de velocidad.
struct Humanizador {
    /// Desfase máximo en segundos (±). El encargo pide entre 0,005 y 0,012.
    var desfase: Double
    /// Variación máxima de velocidad como fracción (±). El encargo pide entre 0,08 y 0,15.
    var variacion: Double

    init(desfase: Double = 0.008, variacion: Double = 0.12) {
        self.desfase = desfase
        self.variacion = variacion
    }

    /// Devuelve (tiempo, velocidad) humanizados. Gaussiana recortada; nunca antes de 0 ni fuera de (0, 1].
    func aplicar(_ t: Double, _ v: Double, _ azar: inout Azar) -> (t: Double, v: Double) {
        let dt = azar.gaussianaRecortada(desvio: desfase * 0.5, limite: desfase)
        let dv = azar.gaussianaRecortada(desvio: variacion * 0.5, limite: variacion)
        let nt = max(0, t + dt)
        let nv = min(1, max(0.02, v * (1 + dv)))
        return (nt, nv)
    }

    /// Solo el tiempo.
    func tiempo(_ t: Double, _ azar: inout Azar) -> Double {
        aplicar(t, 1, &azar).t
    }
}
