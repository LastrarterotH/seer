// Lo que musica-medir mide en Swift de un render, en flujo: nada del audio queda guardado.
// Los controles y sus umbrales son los del diseño 3.8 y el juez 2 (D10); los umbrales viven en Informe.swift.

import CryptoKit
import Foundation

let FRECUENCIA: Double = 48_000

/// dB de una amplitud o de una razón de potencias, con piso para no escribir infinitos en el JSON.
func dbAmplitud(_ x: Double) -> Double { 20 * log10(max(x, 1e-20)) }
func dbPotencia(_ x: Double) -> Double { 10 * log10(max(x, 1e-40)) }

/// Biquad en Double (forma directa II transpuesta) con los coeficientes del libro de recetas de RBJ,
/// los mismos que usan los filtros `highpass`, `lowpass` y `bandpass` de ffmpeg.
struct Biquad {
    private let b0, b1, b2, a1, a2: Double
    private var s1 = 0.0, s2 = 0.0

    private init(_ b0: Double, _ b1: Double, _ b2: Double, _ a0: Double, _ a1: Double, _ a2: Double) {
        self.b0 = b0 / a0; self.b1 = b1 / a0; self.b2 = b2 / a0
        self.a1 = a1 / a0; self.a2 = a2 / a0
    }

    /// Butterworth de 2 polos (Q = 1/√2).
    static func pasoAlto(_ f: Double, q: Double = 0.5.squareRoot()) -> Biquad {
        let w = 2 * Double.pi * f / FRECUENCIA, c = cos(w), alfa = sin(w) / (2 * q)
        return Biquad((1 + c) / 2, -(1 + c), (1 + c) / 2, 1 + alfa, -2 * c, 1 - alfa)
    }

    static func pasoBajo(_ f: Double, q: Double = 0.5.squareRoot()) -> Biquad {
        let w = 2 * Double.pi * f / FRECUENCIA, c = cos(w), alfa = sin(w) / (2 * q)
        return Biquad((1 - c) / 2, 1 - c, (1 - c) / 2, 1 + alfa, -2 * c, 1 - alfa)
    }

    /// Paso banda de ganancia 0 dB en el centro, con el ancho en octavas.
    static func pasoBanda(_ f: Double, octavas: Double) -> Biquad {
        let w = 2 * Double.pi * f / FRECUENCIA, c = cos(w), s = sin(w)
        let alfa = s * sinh(log(2) / 2 * octavas * w / s)
        return Biquad(alfa, 0, -alfa, 1 + alfa, -2 * c, 1 - alfa)
    }

    @inline(__always)
    mutating func procesar(_ x: Double) -> Double {
        let y = b0 * x + s1
        s1 = b1 * x - a1 * y + s2
        s2 = b2 * x - a2 * y
        return y
    }
}

/// Detector de saltos de la PdC (`herramientas/saltos.swift`) en flujo: por cada bloque de 1 ms, el
/// máximo de la segunda diferencia de los dos canales, comparado con el mayor de los percentiles 90 de
/// los 25 bloques anteriores y los 25 posteriores. Un bloque se evalúa cuando ya llegaron sus 25
/// posteriores; los últimos, al cerrar. Igual que allá, hay `cuadros / 48 + 1` bloques.
struct DetectorSaltos {
    static let porBloque = 48
    static let vecinos = 25
    private static let anilloTamano = 64

    let umbral: Double
    let piso: Double
    private var a1 = (0.0, 0.0), a2 = (0.0, 0.0)
    private var i = 0
    private var maximoActual = 0.0
    private var anillo = [Double](repeating: 0, count: DetectorSaltos.anilloTamano)
    private var bloques = 0
    private(set) var cantidad = 0
    /// Los primeros hallazgos, como "12.345 s (+18 dB)".
    private(set) var ejemplos: [String] = []

    init(umbralDB: Double, pisoDBFS: Double) {
        umbral = pow(10, umbralDB / 20)
        piso = pow(10, pisoDBFS / 20)
    }

    @inline(__always)
    mutating func agregar(_ l: Double, _ r: Double) {
        let d = max(abs(l - 2 * a1.0 + a2.0), abs(r - 2 * a1.1 + a2.1))
        if i >= 2 && d > maximoActual { maximoActual = d }
        a2 = a1
        a1 = (l, r)
        i += 1
        if i % DetectorSaltos.porBloque == 0 { cerrarBloque() }
    }

    private mutating func cerrarBloque() {
        anillo[bloques % DetectorSaltos.anilloTamano] = maximoActual
        maximoActual = 0
        bloques += 1
        let ultimo = bloques - 1
        if ultimo - DetectorSaltos.vecinos >= 0 { evaluar(ultimo - DetectorSaltos.vecinos, ultimo: ultimo) }
    }

    /// Cierra el último bloque (parcial o vacío) y evalúa los que faltaban.
    mutating func cerrar() {
        cerrarBloque()
        let total = bloques
        for k in max(0, total - DetectorSaltos.vecinos)..<total { evaluar(k, ultimo: total - 1) }
    }

    private func percentil90(_ a: Int, _ b: Int) -> Double {
        if a > b { return 0 }
        let v = (a...b).map { anillo[$0 % DetectorSaltos.anilloTamano] }.sorted()
        return v[(v.count * 9) / 10]
    }

    private mutating func evaluar(_ k: Int, ultimo: Int) {
        let m = anillo[k % DetectorSaltos.anilloTamano]
        if m < piso { return }
        let v = DetectorSaltos.vecinos
        let med = max(percentil90(max(0, k - v), k - 2), percentil90(k + 2, min(ultimo, k + v)))
        if m > umbral * max(med, 1e-7) {
            cantidad += 1
            if ejemplos.count < 8 {
                let t = Double(k * DetectorSaltos.porBloque) / FRECUENCIA
                ejemplos.append(String(format: "%.3f s (+%.0f dB)", t, dbAmplitud(m / max(med, 1e-9))))
            }
        }
    }
}

/// Dos biquads en serie.
struct Cadena2 {
    var a: Biquad, b: Biquad
    @inline(__always) mutating func procesar(_ x: Double) -> Double { b.procesar(a.procesar(x)) }
}

/// Cuatro biquads en serie.
struct Cadena4 {
    var a: Biquad, b: Biquad, c: Biquad, d: Biquad
    @inline(__always) mutating func procesar(_ x: Double) -> Double { d.procesar(c.procesar(b.procesar(a.procesar(x)))) }
}

/// Cuánto sobresale un ritmo de la modulación de una envolvente (en dB). Resta la media y, para f de 1,00 a
/// 20,00 Hz cada 0,05 Hz, calcula `|Σ x_k e^(−2πi f k / hz)| / N`; devuelve el máximo dentro de `pico` menos la
/// mediana dentro de `referencia`, los dos en dB. Un pulso parejo da un pico alto sobre un piso bajo; una
/// envolvente sin ritmo, un pico parecido al piso. nil con menos de 4 s de envolvente: no alcanza para separar
/// 6,9 Hz de sus vecinas.
func prominenciaModulacion(envolventeDB: [Double], hz: Double, pico: ClosedRange<Double>,
                           referencia: ClosedRange<Double>) -> Double? {
    let n = envolventeDB.count
    guard Double(n) >= 4 * hz else { return nil }
    let media = envolventeDB.reduce(0, +) / Double(n)
    let x = envolventeDB.map { $0 - media }
    var maxPico = 0.0
    var enReferencia: [Double] = []
    // 381 frecuencias: cada una gira un fasor en vez de llamar a sin y cos por muestra (45 millones de llamadas)
    for paso in 0...380 {
        let f = 1 + 0.05 * Double(paso)
        let w = -2 * Double.pi * f / hz
        let (cs, sn) = (cos(w), sin(w))
        var (c, s) = (1.0, 0.0)
        var re = 0.0, im = 0.0
        for v in x {
            re += v * c
            im += v * s
            (c, s) = (c * cs - s * sn, c * sn + s * cs)
        }
        let magnitud = (re * re + im * im).squareRoot() / Double(n)
        if pico.contains(f + 1e-9) || pico.contains(f - 1e-9) { maxPico = max(maxPico, magnitud) }
        if referencia.contains(f + 1e-9) || referencia.contains(f - 1e-9) { enReferencia.append(magnitud) }
    }
    guard !enReferencia.isEmpty else { return nil }
    let orden = enReferencia.sorted()
    let mediana = orden.count % 2 == 1 ? orden[orden.count / 2] : (orden[orden.count / 2 - 1] + orden[orden.count / 2]) / 2
    return 20 * log10(maxPico + 1e-9) - 20 * log10(mediana + 1e-9)
}

/// Todo lo que se mide en Swift del render principal, bloque a bloque.
final class Analizador {
    let cuadrosPedidos: Int
    /// Cuadros del comienzo que se comparan con otros largos (0: no hay comienzo que comparar).
    let cuadrosPrefijo: Int

    private(set) var cuadros = 0
    private var sha = SHA256()
    private(set) var shaPrefijo: String?
    private(set) var noFinitos = 0
    private var sumaL = 0.0, sumaR = 0.0
    private var energiaTotal = 0.0, energiaVoz = 0.0, energiaGraves = 0.0, energiaGraves40 = 0.0
    // banda de la voz: paso alto de 1 kHz y paso bajo de 4 kHz, cada uno dos biquads en serie
    private static let cadenaVoz = Cadena4(a: .pasoAlto(1000), b: .pasoAlto(1000), c: .pasoBajo(4000), d: .pasoBajo(4000))
    private var vozL = Analizador.cadenaVoz, vozR = Analizador.cadenaVoz
    // octava de 31,5 Hz: paso banda doble
    private static let cadenaGraves = Cadena2(a: .pasoBanda(31.5, octavas: 1), b: .pasoBanda(31.5, octavas: 1))
    private var gravesL = Analizador.cadenaGraves, gravesR = Analizador.cadenaGraves
    // graves de 40 a 120 Hz (el cuerpo del épico): paso alto y paso bajo, cada uno dos biquads en serie
    private static let cadenaGraves40 = Cadena4(a: .pasoAlto(40), b: .pasoAlto(40), c: .pasoBajo(120), d: .pasoBajo(120))
    private var graves40L = Analizador.cadenaGraves40, graves40R = Analizador.cadenaGraves40
    // envolvente de los ataques: de 150 Hz a 3 kHz, en bloques de 5 ms (200 Hz). Solo en el cuerpo de la pieza
    // (de 3 s a T − 8 s, como el estéreo) y como mucho 600 s de ese tramo, para que el costo no crezca con el largo.
    private static let cadenaAtaques = Cadena4(a: .pasoAlto(150), b: .pasoAlto(150), c: .pasoBajo(3000), d: .pasoBajo(3000))
    private var ataquesL = Analizador.cadenaAtaques, ataquesR = Analizador.cadenaAtaques
    private static let cuadrosEnvolvente = 240
    private static let maxBloquesEnvolvente = 600 * 200
    private let finEnvolvente: Int
    private var energiaBloque = 0.0, enBloqueEnvolvente = 0
    private var envolventeDB: [Double] = []
    // ventanas de agudos de medir.sh: paso alto de 4 polos en 11 kHz, pico cada 10 ms
    private static let cadenaAgudos = Cadena2(a: .pasoAlto(11_000), b: .pasoAlto(11_000))
    private var agudosL = Analizador.cadenaAgudos, agudosR = Analizador.cadenaAgudos
    private var picoAgudos = 0.0
    private var enVentanaAgudos = 0
    private var picosAgudosDB: [Float] = []
    private var saltos = DetectorSaltos(umbralDB: 15, pisoDBFS: -60)
    private var picoInicio = 0.0, picoFinal = 0.0
    // estéreo, en ventanas de 3 s solo en el cuerpo de la pieza: como la momentánea y la corta, sin los
    // primeros 3 s ni los últimos 8 s (la cola de la reverb del cierre se descorrelaciona por naturaleza).
    // Las ventanas empiezan en 3 s; la que no termina antes de T − 8 s no cuenta.
    private static let cuadrosEstereo = 144_000
    private static let inicioEstereo = 144_000
    private let finEstereo: Int
    private var sll = 0.0, srr = 0.0, slr = 0.0, enVentanaEstereo = 0
    private(set) var ventanasEstereo = 0
    private(set) var balanceMax: Double?
    private(set) var balanceMaxEn = 0.0
    private(set) var correlacionMin: Double?
    private(set) var correlacionMinEn = 0.0
    private(set) var medidor = MedidorSonoridad(canales: 2)

    init(cuadrosPedidos: Int, cuadrosPrefijo: Int) {
        self.cuadrosPedidos = cuadrosPedidos
        self.cuadrosPrefijo = cuadrosPrefijo
        finEstereo = cuadrosPedidos - 8 * 48_000
        // los bloques son enteros y empiezan en 3 s (144 000 es múltiplo de 240); el último no pasa de T − 8 s
        let enteros = max(0, (finEstereo - Analizador.inicioEstereo) / Analizador.cuadrosEnvolvente)
        finEnvolvente = Analizador.inicioEstereo + min(enteros, Analizador.maxBloquesEnvolvente) * Analizador.cuadrosEnvolvente
    }

    /// Un bloque del render: los dos canales y el mismo bloque intercalado (para el SHA).
    func agregar(_ l: UnsafePointer<Float>, _ r: UnsafePointer<Float>, _ n: Int, intercalado: UnsafeRawBufferPointer) {
        // SHA-256 de las muestras intercaladas en float32 little endian, con la foto del comienzo
        let g0 = cuadros
        if cuadrosPrefijo > 0 && shaPrefijo == nil && g0 + n >= cuadrosPrefijo {
            let k = cuadrosPrefijo - g0
            sha.update(bufferPointer: UnsafeRawBufferPointer(rebasing: intercalado[0..<(8 * k)]))
            shaPrefijo = hex16(sha)
            sha.update(bufferPointer: UnsafeRawBufferPointer(rebasing: intercalado[(8 * k)..<(8 * n)]))
        } else {
            sha.update(bufferPointer: UnsafeRawBufferPointer(rebasing: intercalado[0..<(8 * n)]))
        }
        medidor.agregar([l, r], cuadros: n)
        let desdeFinal = cuadrosPedidos - 2400
        let finEstereo = self.finEstereo
        // el estado pasa a variables locales durante el bloque (sin accesos a la clase por muestra)
        var vozL = self.vozL, vozR = self.vozR, gravesL = self.gravesL, gravesR = self.gravesR
        var agudosL = self.agudosL, agudosR = self.agudosR, saltos = self.saltos
        var sumaL = self.sumaL, sumaR = self.sumaR
        var energiaTotal = self.energiaTotal, energiaVoz = self.energiaVoz, energiaGraves = self.energiaGraves
        var graves40L = self.graves40L, graves40R = self.graves40R, energiaGraves40 = self.energiaGraves40
        var ataquesL = self.ataquesL, ataquesR = self.ataquesR
        var energiaBloque = self.energiaBloque, enBloqueEnvolvente = self.enBloqueEnvolvente
        let finEnvolvente = self.finEnvolvente
        var picoInicio = self.picoInicio, picoFinal = self.picoFinal, picoAgudos = self.picoAgudos
        var enVentanaAgudos = self.enVentanaAgudos
        for j in 0..<n {
            let a = Double(l[j]), b = Double(r[j])
            if !a.isFinite || !b.isFinite {
                noFinitos += 1
                continue
            }
            let g = g0 + j
            sumaL += a
            sumaR += b
            energiaTotal += a * a + b * b
            let pico = max(abs(a), abs(b))
            if g < 480 { picoInicio = max(picoInicio, pico) }
            if g >= desdeFinal { picoFinal = max(picoFinal, pico) }
            let vl = vozL.procesar(a), vr = vozR.procesar(b)
            energiaVoz += vl * vl + vr * vr
            let gl = gravesL.procesar(a), gr = gravesR.procesar(b)
            energiaGraves += gl * gl + gr * gr
            let g40l = graves40L.procesar(a), g40r = graves40R.procesar(b)
            energiaGraves40 += g40l * g40l + g40r * g40r
            if g < finEnvolvente {
                let el = ataquesL.procesar(a), er = ataquesR.procesar(b)
                if g >= Analizador.inicioEstereo {
                    energiaBloque += el * el + er * er
                    enBloqueEnvolvente += 1
                    if enBloqueEnvolvente == Analizador.cuadrosEnvolvente {
                        let rms = (energiaBloque / Double(2 * Analizador.cuadrosEnvolvente)).squareRoot()
                        envolventeDB.append(max(-100, dbAmplitud(rms)))
                        energiaBloque = 0
                        enBloqueEnvolvente = 0
                    }
                }
            }
            let al = agudosL.procesar(a), ar = agudosR.procesar(b)
            picoAgudos = max(picoAgudos, max(abs(al), abs(ar)))
            enVentanaAgudos += 1
            if enVentanaAgudos == 480 {
                picosAgudosDB.append(picoAgudos > 0 ? Float(dbAmplitud(picoAgudos)) : -.infinity)
                picoAgudos = 0
                enVentanaAgudos = 0
            }
            saltos.agregar(a, b)
            if g >= Analizador.inicioEstereo && g < finEstereo {
                sll += a * a
                srr += b * b
                slr += a * b
                enVentanaEstereo += 1
                if enVentanaEstereo == Analizador.cuadrosEstereo { cerrarVentanaEstereo(fin: g + 1) }
            }
        }
        self.vozL = vozL; self.vozR = vozR; self.gravesL = gravesL; self.gravesR = gravesR
        self.agudosL = agudosL; self.agudosR = agudosR; self.saltos = saltos
        self.sumaL = sumaL; self.sumaR = sumaR
        self.energiaTotal = energiaTotal; self.energiaVoz = energiaVoz; self.energiaGraves = energiaGraves
        self.graves40L = graves40L; self.graves40R = graves40R; self.energiaGraves40 = energiaGraves40
        self.ataquesL = ataquesL; self.ataquesR = ataquesR
        self.energiaBloque = energiaBloque; self.enBloqueEnvolvente = enBloqueEnvolvente
        self.picoInicio = picoInicio; self.picoFinal = picoFinal; self.picoAgudos = picoAgudos
        self.enVentanaAgudos = enVentanaAgudos
        cuadros += n
    }

    /// Una ventana muda queda como −∞: no entra en la mediana, pero el tiempo de las demás es exacto.
    private func cerrarVentanaAgudos() {
        picosAgudosDB.append(picoAgudos > 0 ? Float(dbAmplitud(picoAgudos)) : -.infinity)
        picoAgudos = 0
        enVentanaAgudos = 0
    }

    /// Solo ventanas completas y con sonido (RMS de los dos canales sobre −60 dBFS).
    private func cerrarVentanaEstereo(fin: Int) {
        let n = Double(Analizador.cuadrosEstereo)
        if (sll + srr) / (2 * n) > 1e-6 && sll > 0 && srr > 0 {
            ventanasEstereo += 1
            let t = Double(fin) / FRECUENCIA - 3
            let balance = dbPotencia(sll / srr)
            if balanceMax == nil || abs(balance) > abs(balanceMax!) {
                balanceMax = balance
                balanceMaxEn = t
            }
            let correlacion = slr / (sll * srr).squareRoot()
            if correlacionMin == nil || correlacion < correlacionMin! {
                correlacionMin = correlacion
                correlacionMinEn = t
            }
        }
        sll = 0; srr = 0; slr = 0; enVentanaEstereo = 0
    }

    struct Resultado {
        var sha: String
        var shaPrefijo: String?
        var noFinitos: Int
        var continuaL: Double, continuaR: Double
        var banda1a4kDB: Double, octava31DB: Double
        var graves40a120DB: Double, modulacionSemicorcheaDB: Double?
        var saltos: Int, saltosEjemplos: [String]
        var ventanasAgudos: Int, agudosMedianaDB: Double?, agudosEjemplos: [String]
        var inicio10msDB: Double, final50msDB: Double
    }

    /// Cierra lo pendiente y devuelve lo medido.
    func cerrar() -> Resultado {
        if enVentanaAgudos > 0 { cerrarVentanaAgudos() }
        saltos.cerrar()
        // ventanas de agudos de medir.sh: más de 24 dB sobre la mediana y sobre −70 dBFS
        var mediana: Double?
        var sospechosas = 0
        var ejemplos: [String] = []
        let conSonido = picosAgudosDB.filter { $0.isFinite }
        if !conSonido.isEmpty {
            let orden = conSonido.sorted()
            let med = Double(orden[(orden.count + 1) / 2 - 1])
            mediana = med
            for (k, v) in picosAgudosDB.enumerated() where v.isFinite && Double(v) > med + 24 && Double(v) > -70 {
                sospechosas += 1
                if ejemplos.count < 20 {
                    ejemplos.append(String(format: "%.2f s, %.0f dBFS", Double(k) * 0.01, Double(v))
                        .replacingOccurrences(of: ".", with: ","))
                }
            }
        }
        let c = Double(max(1, cuadros))
        let total = max(energiaTotal, 1e-40)
        return Resultado(sha: hex16(sha), shaPrefijo: shaPrefijo, noFinitos: noFinitos,
                         continuaL: sumaL / c, continuaR: sumaR / c,
                         banda1a4kDB: dbPotencia(energiaVoz / total), octava31DB: dbPotencia(energiaGraves / total),
                         graves40a120DB: dbPotencia(energiaGraves40 / total),
                         modulacionSemicorcheaDB: prominenciaModulacion(envolventeDB: envolventeDB, hz: 200,
                                                                        pico: 6.0...8.0, referencia: 1.0...20.0),
                         saltos: saltos.cantidad, saltosEjemplos: saltos.ejemplos,
                         ventanasAgudos: sospechosas, agudosMedianaDB: mediana, agudosEjemplos: ejemplos,
                         inicio10msDB: dbAmplitud(picoInicio), final50msDB: dbAmplitud(picoFinal))
    }
}

/// Los 16 primeros caracteres del SHA-256 de lo que lleva el hasher (no lo cierra).
func hex16(_ h: SHA256) -> String {
    let copia = h
    return copia.finalize().map { String(format: "%02x", $0) }.joined().prefix(16).description
}
