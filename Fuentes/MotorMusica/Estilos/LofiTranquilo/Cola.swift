// Cola del bajo: las muestras de Swagbass duran 2 s y una nota más larga se quedaba muda a los
// 1,85 s (en el groove, 23 s de 105 sin bajo). Esta voz sintetizada continúa la nota grabada: entra
// mientras la muestra se suelta, con la fundamental y un poco de segundo y tercer armónico (lo que
// queda de una cuerda al final de su caída), sigue cayendo al ritmo de la cuerda y se suelta con la
// nota. El ataque y el cuerpo siguen siendo la grabación.
//
// Su nivel sale de la propia muestra: un medidor al final de las inserciones del bajo sigue el nivel
// (RMS) de lo que suena, y la cola lo toma en el instante en que empieza a entrar. Así cada nota
// sigue con el nivel que traía, sea cual sea la muestra, la capa o la alternancia que tocó (medido:
// a la misma velocidad, el final de las muestras varía 8 dB de una nota a otra). Es determinista:
// la pista del bajo se procesa antes que la de la cola en cada bloque.

import Foundation

/// Sigue el nivel RMS (constante de tiempo `tau`) de la señal que pasa, sin cambiarla.
final class MedidorNivel: Efecto {
    private(set) var rms = 0.0
    private var potencia = 0.0
    private let k: Double
    init(tau: Double = 0.05) { k = coefTau(tau) }
    func preparar() {}
    func procesar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int, _ t0: Double) {
        var p = potencia
        for i in 0..<n {
            let m = 0.5 * (Double(l[i]) + Double(r[i]))
            p = k * p + (1 - k) * m * m
        }
        potencia = p
        rms = p.squareRoot()
    }
}

struct AjustesCola {
    /// Segundos desde el inicio de la nota en que la cola empieza a entrar y en que llega a su nivel.
    var entrada: Double = 1.45
    var plena: Double = 1.75
    /// Caída de la nota (dB por segundo) desde que la cola entra.
    var caida: Double = 3
    /// Liberación (T60, s) al soltar la nota.
    var liberacion: Double = 0.25
    /// Segundo y tercer armónico, relativos a la fundamental.
    var armonico2: Double = 0.6
    var armonico3: Double = 0.25
    /// Nivel de la cola respecto del RMS de la muestra al empezar a entrar (dB).
    var ajuste: Double = 0
}

final class ColaBajo: InstrumentoPolifonico {
    let ajustes: AjustesCola
    let medidor: MedidorNivel
    init(_ ajustes: AjustesCola, medidor: MedidorNivel, polifonia: Int = 4) {
        self.ajustes = ajustes
        self.medidor = medidor
        super.init(polifonia: polifonia)
    }
    override func crearVoz() -> Voz { VozCola(self) }
}

private final class VozCola: Voz {
    unowned let inst: ColaBajo
    private var fase = 0.0, inc = 0.0
    private var cuadro = 0
    private var amp = 0.0
    private var caida = 1.0, kCaida = 1.0
    private var n0 = 0, n1 = 1

    init(_ inst: ColaBajo) { self.inst = inst }

    override func iniciar(_ e: EventoNota) {
        let a = inst.ajustes
        inc = Nota.hz(e.tono) / FRECUENCIA_MUESTREO
        fase = 0
        cuadro = 0
        amp = 0
        caida = 1
        kCaida = dbALineal(-a.caida / FRECUENCIA_MUESTREO)
        n0 = Int(a.entrada * FRECUENCIA_MUESTREO)
        n1 = max(n0 + 1, Int(a.plena * FRECUENCIA_MUESTREO))
        env.configurar(ataque: 0.002, caida: 1, sostenido: 1, liberacion: a.liberacion)
        env.disparar()
    }

    override func generar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ desde: Int, _ hasta: Int) {
        let t = TablaSeno.compartida.p
        let a = inst.ajustes
        let h2 = Float(a.armonico2), h3 = Float(a.armonico3)
        var e = env
        var p = fase
        var c = caida
        var k = cuadro
        let n0 = self.n0, n1 = self.n1
        // el nivel de la muestra se toma una vez, en el bloque en que la cola empieza a entrar
        if amp == 0 && k + (hasta - desde) > n0 {
            let rmsOnda = ((1 + a.armonico2 * a.armonico2 + a.armonico3 * a.armonico3) / 2).squareRoot()
            amp = max(1e-9, inst.medidor.rms / rmsOnda * dbALineal(a.ajuste))
        }
        let inv = 1.0 / Double(n1 - n0)
        var i = desde
        while i < hasta {
            let nv = e.paso()
            if !e.activa {
                activa = false
                break
            }
            // entrada de coseno entre `entrada` y `plena`; antes, nada
            var w = 1.0
            if k < n0 {
                w = 0
            } else if k < n1 {
                w = 0.5 - 0.5 * cos(Double.pi * Double(k - n0) * inv)
            }
            if w > 0 {
                let s = senoT(t, p) + h2 * senoT(t, 2 * p) + h3 * senoT(t, 3 * p)
                let o = s * Float(amp * w * c * nv)
                l[i] += o
                r[i] += o
                c *= kCaida
            }
            p += inc
            if p >= 1 { p -= 1 }
            k += 1
            i += 1
        }
        fase = p
        caida = c
        cuadro = k
        env = e
    }
}
