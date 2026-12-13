// Reverb de placa estilo Dattorro (1997, "Effect Design Part 1", J. AES).
// Entrada mono (L+R)/2 → predelay → paso alto → ancho de banda → 4 difusores → tanque en "8"
// con dos all-pass modulados, amortiguación y salidas por tomas. Devuelve solo la señal húmeda.

import Foundation

/// All-pass de Schroeder sobre una línea de retardo (convención de Dattorro: g negativo invierte el signo).
private struct AllPass {
    let linea: LineaDeRetardo
    let largo: Int
    let g: Float

    init(largo: Int, g: Float, extra: Int = 0) {
        self.linea = LineaDeRetardo(maximo: largo + extra + 4)
        self.largo = largo
        self.g = g
    }

    @inline(__always) func procesar(_ x: Float) -> Float {
        let d = linea.leer(largo)
        let v = x - g * d
        linea.escribir(v)
        return d + g * v
    }

    /// Versión con retardo fraccionario modulado (Hermite).
    @inline(__always) func procesar(_ x: Float, retardo: Double) -> Float {
        let d = linea.leerHermite(retardo)
        let v = x - g * d
        linea.escribir(v)
        return d + g * v
    }

    @inline(__always) func toma(_ k: Int) -> Float { linea.leer(k) }
}

final class ReverbPlaca: Efecto {
    /// Tiempo de decaimiento RT60 en segundos (en graves y medios).
    var decaimiento: Double
    /// Predelay en segundos.
    var predelay: Double
    /// Amortiguación: corte (Hz) del paso bajo dentro del tanque. Más bajo = más oscuro.
    var amortiguacion: Double
    /// Ancho de banda de entrada: corte (Hz) del paso bajo antes de los difusores.
    var anchoDeBanda: Double
    /// Paso alto de entrada (Hz), para que la cola no embarre los graves.
    var pasoAltoEntrada: Double
    /// Escala de las líneas (0,6 a 1,4). Más grande = espacio más grande.
    var tamano: Double
    /// Excursión de la modulación en muestras (a la tasa original de 29761 Hz). Dattorro sugiere hasta 16.
    var modulacion: Double
    var frecuenciaModulacion: Double
    /// Ancho estéreo de la salida (0 = mono, 1 = normal).
    var ancho: Double

    private var pre = LineaDeRetardo(maximo: 8)
    private var preD = 1
    private var hp = CoeficientesBiquad(.pasoAlto, 150)
    private var hpE = EstadoBiquad()
    private var bw: Float = 0.5
    private var bwY: Float = 0
    private var dif: [AllPass] = []
    private var apM1 = AllPass(largo: 4, g: 0)
    private var apM2 = AllPass(largo: 4, g: 0)
    private var ap1 = AllPass(largo: 4, g: 0)
    private var ap2 = AllPass(largo: 4, g: 0)
    private var del1 = LineaDeRetardo(maximo: 8)
    private var del2 = LineaDeRetardo(maximo: 8)
    private var del3 = LineaDeRetardo(maximo: 8)
    private var del4 = LineaDeRetardo(maximo: 8)
    private var L1 = 0, L2 = 0, L3 = 0, L4 = 0
    private var M1 = 0.0, M2 = 0.0, exc = 0.0
    private var damp: Float = 0
    private var d1y: Float = 0, d2y: Float = 0
    private var decay: Float = 0.5
    private var tomasL: [Int] = []
    private var tomasR: [Int] = []
    private var muestra = 0

    init(decaimiento: Double = 3.0, predelay: Double = 0.025, amortiguacion: Double = 5000,
         anchoDeBanda: Double = 9000, pasoAltoEntrada: Double = 150, tamano: Double = 1.0,
         modulacion: Double = 10, frecuenciaModulacion: Double = 0.7, ancho: Double = 1.0) {
        self.decaimiento = decaimiento
        self.predelay = predelay
        self.amortiguacion = amortiguacion
        self.anchoDeBanda = anchoDeBanda
        self.pasoAltoEntrada = pasoAltoEntrada
        self.tamano = tamano
        self.modulacion = modulacion
        self.frecuenciaModulacion = frecuenciaModulacion
        self.ancho = ancho
    }

    func preparar() {
        let k = FRECUENCIA_MUESTREO / 29761.0
        let s = min(1.6, max(0.5, tamano))
        func n(_ x: Double) -> Int { max(1, Int((x * k * s).rounded())) }
        func nf(_ x: Double) -> Int { max(1, Int((x * k).rounded())) }  // difusores de entrada sin escalar

        preD = max(1, Int((predelay * FRECUENCIA_MUESTREO).rounded()))
        pre = LineaDeRetardo(maximo: preD + 4)
        hp = CoeficientesBiquad(.pasoAlto, pasoAltoEntrada, q: 0.6)
        hpE = EstadoBiquad()
        bw = Float(1 - exp(-2 * Double.pi * anchoDeBanda / FRECUENCIA_MUESTREO))
        bwY = 0
        dif = [AllPass(largo: nf(142), g: 0.75), AllPass(largo: nf(107), g: 0.75),
               AllPass(largo: nf(379), g: 0.625), AllPass(largo: nf(277), g: 0.625)]
        exc = modulacion * k
        let ex = Int(exc) + 4
        M1 = Double(n(672))
        M2 = Double(n(908))
        apM1 = AllPass(largo: n(672), g: -0.7, extra: ex)
        apM2 = AllPass(largo: n(908), g: -0.7, extra: ex)
        L1 = n(4453); L2 = n(3720); L3 = n(4217); L4 = n(3163)
        del1 = LineaDeRetardo(maximo: L1)
        del2 = LineaDeRetardo(maximo: L2)
        del3 = LineaDeRetardo(maximo: L3)
        del4 = LineaDeRetardo(maximo: L4)
        ap1 = AllPass(largo: n(1800), g: 0.5)
        ap2 = AllPass(largo: n(2656), g: 0.5)
        damp = Float(exp(-2 * Double.pi * amortiguacion / FRECUENCIA_MUESTREO))
        d1y = 0; d2y = 0
        // RT60: en una vuelta completa del tanque la señal pasa 4 veces por "decay"
        let vuelta = (672.0 + 4453 + 1800 + 3720 + 908 + 4217 + 2656 + 3163) / 29761.0 * s
        let dd = pow(10.0, -3.0 * vuelta / (4.0 * max(0.2, decaimiento)))
        decay = Float(min(0.98, dd))
        // tomas de salida (tabla 2 de Dattorro), escaladas
        tomasL = [n(266), n(2974), n(1913), n(1996), n(1990), n(187), n(1066)]
        tomasR = [n(353), n(3627), n(1228), n(2673), n(2111), n(335), n(121)]
        muestra = 0
    }

    func procesar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int, _ t0: Double) {
        let t = TablaSeno.compartida.p
        let inc = frecuenciaModulacion / FRECUENCIA_MUESTREO
        var fase = Double(muestra) * inc
        fase -= fase.rounded(.down)
        let tl = tomasL, tr = tomasR
        let gOut: Float = 0.6
        let w = Float(min(1, max(0, ancho)))
        let gA = 0.5 + 0.5 * w, gB = 0.5 - 0.5 * w
        var e = hpE
        let c = hp
        let dec = decay
        let dmp = damp
        for i in 0..<n {
            // entrada
            let x = 0.5 * (l[i] + r[i])
            pre.escribir(x)
            var v = pre.leer(preD)
            v = Float(e.procesar(Double(v), c))
            bwY += bw * (v - bwY)
            v = bwY
            v = dif[0].procesar(v)
            v = dif[1].procesar(v)
            v = dif[2].procesar(v)
            v = dif[3].procesar(v)
            // finales de cada mitad (del pasado)
            let finIzq = del2.leer(L2)
            let finDer = del4.leer(L4)
            let m1 = M1 + exc * Double(senoT(t, fase))
            let m2 = M2 + exc * Double(senoT(t, fase + 0.25))
            // mitad izquierda
            var a = v + dec * finDer
            a = apM1.procesar(a, retardo: m1)
            del1.escribir(a)
            var b = del1.leer(L1)
            d1y = (1 - dmp) * b + dmp * d1y
            b = d1y * dec
            b = ap1.procesar(b)
            del2.escribir(b)
            // mitad derecha
            var cc = v + dec * finIzq
            cc = apM2.procesar(cc, retardo: m2)
            del3.escribir(cc)
            var d = del3.leer(L3)
            d2y = (1 - dmp) * d + dmp * d2y
            d = d2y * dec
            d = ap2.procesar(d)
            del4.escribir(d)
            // salidas
            let yl = del3.leer(tl[0]) + del3.leer(tl[1]) - ap2.toma(tl[2]) + del4.leer(tl[3])
                - del1.leer(tl[4]) - ap1.toma(tl[5]) - del2.leer(tl[6])
            let yr = del1.leer(tr[0]) + del1.leer(tr[1]) - ap1.toma(tr[2]) + del2.leer(tr[3])
                - del3.leer(tr[4]) - ap2.toma(tr[5]) - del4.leer(tr[6])
            l[i] = gOut * (gA * yl + gB * yr)
            r[i] = gOut * (gB * yl + gA * yr)
            fase += inc
            if fase >= 1 { fase -= 1 }
        }
        hpE = e
        muestra += n
    }
}
