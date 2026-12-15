// Estilo "Épico electrónico" (epico, versión 1): un himno electrónico en Re menor, con aire de tráiler.
//
// Todo sintetizado, sin muestras: arpegio de semicorcheas de sierra y cuadrada con paso bajo resonante (cada nota abre
// y cierra su filtro), bajo pulsante de semicorcheas (una rama saturada y un sub senoidal) con acentos de 3 + 3 + 2,
// bombo firme a negras, caja en el 2 y el 4, charles bajito y un colchón de sierras. El vocabulario es el de la música
// A del tráiler de Seer (sus acordes con el La mayor, sus escaleras, sus figuras de arpegio y su bajo), con la mezcla
// suave de Seer: sin guitarras, platillos, palmas ni barridos de ruido, y el arpegio una octava más abajo para dejar
// libre la voz.
//
// Forma: una entrada de 2 compases (el colchón se abre sobre un pulso grave filtrado y el arpegio entra en el compás 1)
// y rondas de cuatro secciones de 8 compases en el orden que elige la semilla: A (Re m, Si♭, Fa, La), B (Re m, Si♭,
// Sol m, La, con saltos de octava en el bajo), C (Sol m, Si♭, Fa, La, la más suave) y D (Re m y luego Si♭ y La en medio
// compás, la más alta). Entre rondas puede entrar un bajón de 2 compases: un golpe grave sobre Si♭maj7 y la subida por
// Sol m y La que lleva de vuelta. Cada sección trae su densidad (bombo extra) y su variante (charles abierto).
// La semilla 1 es la referencia: 104 BPM, swing 0,50 y la primera ronda en el orden del tráiler, con su bajón. Final:
// cadencia Sol m · La con la subida, golpe en Re menor con bombo grande, el bajo en Re, el colchón que se apaga y una
// nota del arpegio que se pierde en el eco.

import Foundation

enum EpicoElectronico {
    private typealias V = VocabularioEpico

    /// La semilla de referencia toca a 104 BPM y su primera ronda va en el orden del tráiler (A, B, C, D y el bajón).
    private static let SEMILLA_REFERENCIA: UInt64 = 1
    private static let BPM_REFERENCIA = 104
    /// Tempo de las demás semillas (BPM enteros, alrededor de la referencia).
    private static let TEMPO_MIN = 102, TEMPO_MAX = 106
    /// Densidad de cada tipo de sección y cuánto se mueve por semilla: la probabilidad del bombo extra antes del
    /// compás siguiente (en B y D).
    private static let DENSIDAD_A = 0.75, DENSIDAD_B = 0.85, DENSIDAD_C = 0.6, DENSIDAD_D = 0.9
    private static let MOVIMIENTO_DENSIDAD = 0.08
    /// Probabilidad de que entre un bajón entre dos rondas.
    private static let PROB_BAJON = 0.5
    private static let COMPASES_ENTRADA = 2, COMPASES_SECCION = 8, COMPASES_BAJON = 2
    /// Segundos que tardan el bus de graves, el arpegio y el charles en llegar a su nivel al empezar la pieza: las
    /// piezas cortas empiezan en la cadencia, con todo sonando, y así los primeros 10 ms quedan bajo −60 dBFS.
    private static let ENTRADA = 0.03
    /// El arpegio y el bajo van con los cortes del tráiler multiplicados por estas escalas (más cerrados: la voz).
    private static let ESCALA_CORTE_ARP = 0.6, ESCALA_CORTE_BAJO = 0.7
    /// Las velocidades del tráiler llegan hasta 1,35: se escalan para que quepan en 0...1.
    private static let ESCALA_VEL = 0.7
    /// Empuje de cada tipo de sección (el tráiler usaba 0,85 en su sección suave).
    private static let FUERZA_A = 0.84, FUERZA_B = 0.84, FUERZA_C = 0.76, FUERZA_D = 1.1
    /// El compás de la cadencia antes de la subida es la cima de la pieza: más arriba que D.
    private static let FUERZA_CIMA = 1.35
    /// La cima crece dentro del compás: el bajo de −20 % a +20 % de su empuje (el techo de `min(1, …)` en Sintes.swift
    /// aplana en parte ese +20 % al final del compás) y el arpegio de −40 % hasta el empuje de D. En las piezas de 12 s, que solo miden el comienzo de la cadencia, la sonoridad corta sigue subiendo
    /// hasta el final del tramo medido.
    private static let CRECE_CIMA = 0.4

    // Niveles (dB) de la mezcla.
    private static let VOL_COLCHON = -9.0, VOL_ARPEGIO = -6.0, VOL_ARPEGIO_FINAL = -8.0
    private static let VOL_BAJO = -4.5, VOL_BOMBO = -5.5, VOL_GOLPE = -6.0, VOL_CAJA = -14.0, VOL_CHARLES = -28.0
    private static let GANANCIA_MASTER = 6.0

    // MARK: - Decisiones y forma

    private struct Decisiones {
        let tiempo: Tiempo
    }

    private static func decidir(_ semilla: UInt64) -> Decisiones {
        var g = Azar(semilla: semilla).derivar("global-1.3")
        var bpm = g.entero(TEMPO_MIN, TEMPO_MAX)
        if semilla == SEMILLA_REFERENCIA { bpm = BPM_REFERENCIA }
        return Decisiones(tiempo: Tiempo(bpm: Double(bpm), swing: 0.5))
    }

    private enum Tipo { case entrada, a, b, c, d, bajon }

    /// El orden de las secciones: la entrada y después rondas de A, B, C y D barajadas por la semilla, con un bajón
    /// posible entre rondas. Se arma de izquierda a derecha sin mirar el largo.
    private struct Orden {
        private var tipos: [(tipo: Tipo, ronda: Int)] = [(.entrada, 0)]
        private var azar: Azar
        private var ronda = 0
        let referencia: Bool

        init(semilla: UInt64) {
            azar = Azar(semilla: semilla).derivar("epico-rondas")
            referencia = semilla == EpicoElectronico.SEMILLA_REFERENCIA
        }

        mutating func tipo(_ i: Int) -> (tipo: Tipo, ronda: Int) {
            while tipos.count <= i { agregarRonda() }
            return tipos[i]
        }

        private mutating func agregarRonda() {
            var r: [Tipo] = [.a, .b, .c, .d]
            azar.barajar(&r)
            var bajon = azar.prob(EpicoElectronico.PROB_BAJON)
            if ronda == 0 && referencia {
                // la referencia abre como el tráiler: A, B, C, D y el bajón
                r = [.a, .b, .c, .d]
                bajon = true
            } else if ronda == 0, r[0] == .c || r[0] == .d, let k = r.firstIndex(where: { $0 == .a || $0 == .b }) {
                // la primera ronda abre con A o B: el bombo no entra en la sección más suave y la cima (D) llega
                // después, para que la pieza crezca
                r.swapAt(0, k)
            } else if r[0] == tipos[tipos.count - 1].tipo {
                // ninguna sección se repite al pasar de una ronda a la otra
                r.swapAt(0, 1)
            }
            for t in r { tipos.append((t, ronda)) }
            if bajon { tipos.append((.bajon, ronda)) }
            ronda += 1
        }
    }

    private static func ciclo(_ t: Tipo) -> [AcordeEnCiclo] {
        switch t {
        case .entrada: return [AcordeEnCiclo(V.reMenor, 6), AcordeEnCiclo(V.la, 2)]
        case .a: return [V.reMenor, V.siBemol, V.fa, V.la].map { AcordeEnCiclo($0, 4) }
        case .b: return [V.reMenor, V.siBemol, V.solMenor, V.la].map { AcordeEnCiclo($0, 4) }
        case .c: return [V.solMenor, V.siBemol, V.fa, V.la].map { AcordeEnCiclo($0, 4) }
        case .d: return [AcordeEnCiclo(V.reMenor, 4), AcordeEnCiclo(V.siBemol, 2), AcordeEnCiclo(V.la, 2)]
        case .bajon: return [AcordeEnCiclo(V.siBemolMaj7, 4), AcordeEnCiclo(V.solMenor, 2), AcordeEnCiclo(V.la, 2)]
        }
    }

    /// La sección i de la forma. Nunca mira el largo.
    private static func seccion(_ t: (tipo: Tipo, ronda: Int), referencia: Bool, _ azar: inout Azar) -> Seccion {
        let sorteo = azar.rango(-MOVIMIENTO_DENSIDAD, MOVIMIENTO_DENSIDAD)
        let variante = azar.entero(0, 1)
        // la primera ronda de la referencia conserva el tráiler: densidad base y sin charles abierto
        let fija = referencia && t.ronda == 0
        let primas = String(repeating: "'", count: min(2, t.ronda))
        func dens(_ base: Double) -> Double { fija ? base : min(1, max(0.5, base + sorteo)) }
        let v = fija ? 0 : variante
        switch t.tipo {
        case .entrada:
            return Seccion(nombre: "Intro", compases: COMPASES_ENTRADA, ciclo: ciclo(.entrada), densidad: 1, variante: 0,
                           esIntro: true)
        case .a:
            return Seccion(nombre: "A" + primas, compases: COMPASES_SECCION, ciclo: ciclo(.a), densidad: dens(DENSIDAD_A),
                           variante: v)
        case .b:
            return Seccion(nombre: "B" + primas, compases: COMPASES_SECCION, ciclo: ciclo(.b), densidad: dens(DENSIDAD_B),
                           variante: v)
        case .c:
            return Seccion(nombre: "C" + primas, compases: COMPASES_SECCION, ciclo: ciclo(.c), densidad: dens(DENSIDAD_C),
                           variante: v)
        case .d:
            return Seccion(nombre: "D" + primas, compases: COMPASES_SECCION, ciclo: ciclo(.d), densidad: dens(DENSIDAD_D),
                           variante: v)
        case .bajon:
            return Seccion(nombre: "Bajón", compases: COMPASES_BAJON, ciclo: ciclo(.bajon), densidad: 1, variante: 0)
        }
    }

    private static func planDe(_ d: Decisiones, semilla: UInt64, segundos: Double) throws -> Plan {
        // la cola crece con el largo hasta 6,5 s: desde 15 s, el compás de la cima cae siempre antes de los últimos
        // 8 s, el tramo que la medición de sonoridad deja afuera, y la pieza muestra su punto más alto
        let cola = min(6.5, max(3.5, 0.3 * segundos))
        let reglas = ReglasDeFinal(cadencia: [AcordeEnCiclo(V.solMenor, 4), AcordeEnCiclo(V.la, 4)],
                                   acordeFinal: V.reMenor, colaMinima: cola, granularidad: 4, fundido: 1.5)
        var orden = Orden(semilla: semilla)
        return try Planificador.planear(semilla: semilla, segundos: segundos, tiempo: d.tiempo, final: reglas,
                                        tonalidad: V.tonalidad) { i, _, azar in
            seccion(orden.tipo(i), referencia: orden.referencia, &azar)
        }
    }

    /// Solo el plan de forma: no crea pistas.
    static func planear(semilla: UInt64, segundos: Double) throws -> Plan {
        try planDe(decidir(semilla), semilla: semilla, segundos: segundos)
    }

    // MARK: - Pieza

    static func armar(_ pieza: Pieza, muestras: URL) throws {
        pieza.nombre = "Épico electrónico"
        let d = decidir(pieza.semilla)
        let plan = try planDe(d, semilla: pieza.semilla, segundos: pieza.segundos)
        pieza.plan = plan
        let tiempo = plan.tiempo
        let compasS = tiempo.segundosPorCompas
        let s16 = tiempo.duracion(pulsos: 0.25)
        let golpe = plan.golpeFinal
        let compasFinal = plan.compasGolpeFinal
        var orden = Orden(semilla: pieza.semilla)

        // MARK: Mezcla

        let sala = pieza.retorno("sala", ReverbPlaca(decaimiento: 2.8, predelay: 0.022, amortiguacion: 4500,
                                                     anchoDeBanda: 7000, pasoAltoEntrada: 220, tamano: 1.2,
                                                     modulacion: 8, frecuenciaModulacion: 0.5, ancho: 0.9),
                                 volumen: -3)
        // eco a corchea con puntillo, como el del tráiler
        let eco = pieza.retorno("eco", DelayPingPong(tiempo: tiempo.duracion(pulsos: 0.75), realimentacion: 0.36,
                                                     pasoBajo: 2600, pasoAlto: 350, ancho: 0.7), volumen: -4)
        eco.enviar(a: sala, db: -8)

        // Colchón de sierras: se abre en la entrada y se cierra en la sección suave.
        let colchonInst = Pad(AjustesPad(sierras: 3, desafinacion: 12, ancho: 0.45, ataque: 0.04, liberacion: 0.5,
                                         corte: 300, resonancia: 0.5, respiracion: 0.08, periodoRespiracion: 13,
                                         deriva: 1.5), polifonia: 12)
        let colchon = pieza.pista("colchón", colchonInst, volumen: VOL_COLCHON)
        colchon.inserciones = [Biquad(.pasoAlto, 120, q: 0.7), Biquad(.pasoBajo, 6000, q: 0.7),
                               Biquad(.pasoBajo, 6000, q: 0.7)]
        colchon.enviar(a: sala, db: -8)

        // Arpegio: el sinte propio, con eco y sala; el paso alto deja los graves al bajo.
        let arpInst = SinteArpegio(AjustesSinteArpegio(), polifonia: 4)
        let arp = pieza.pista("arpegio", arpInst, volumen: VOL_ARPEGIO, pan: -0.05)
        arp.inserciones = [Biquad(.pasoAlto, 120, q: 0.7), Biquad(.pasoBajo, 3500, q: 0.7), Biquad(.pasoBajo, 3500, q: 0.7),
                           Biquad(.pasoBajo, 3500, q: 0.7)]
        arp.volumen.rampa(0, ENTRADA, hasta: VOL_ARPEGIO, desde: VOL_ARPEGIO - 12)
        arp.enviar(a: eco, db: -5)
        arp.enviar(a: sala, db: -11)
        // la última nota del arpegio, sobre el golpe final: sin sostenido, se apaga sola en el eco
        var ajFinal = AjustesSinteArpegio()
        ajFinal.sostenido = 0
        ajFinal.caida = 2.6
        ajFinal.liberacion = 0.4
        ajFinal.caidaFiltro = 0.45
        let arpFinalInst = SinteArpegio(ajFinal, polifonia: 2)
        let arpFinal = pieza.pista("arpegio final", arpFinalInst, volumen: VOL_ARPEGIO_FINAL)
        arpFinal.inserciones = [Biquad(.pasoAlto, 120, q: 0.7), Biquad(.pasoBajo, 4000, q: 0.7),
                                Biquad(.pasoBajo, 4000, q: 0.7), Biquad(.pasoBajo, 4000, q: 0.7)]
        arpFinal.enviar(a: eco, db: -3)
        arpFinal.enviar(a: sala, db: -7)

        // Bombo, golpe grave y bajo comparten un bus con una saturación suave.
        let graves = pieza.bus("graves", volumen: 0)
        // la saturación agrega armónicos: el paso bajo después la deja sin brillo sobre 5 kHz
        graves.inserciones = [Saturacion(impulso: 1.6, mezcla: 0.5), Biquad(.pasoAlto, 36, q: 0.7),
                              Biquad(.pasoBajo, 5000, q: 0.7), Biquad(.pasoBajo, 5000, q: 0.7)]
        graves.volumen.rampa(0, ENTRADA, hasta: 0, desde: -12)
        let bajoInst = BajoPulsante(AjustesBajoPulsante(), polifonia: 3)
        let bajo = pieza.pista("bajo", bajoInst, volumen: VOL_BAJO, salida: graves)
        let bombo = pieza.pista("bombo", Bombo(AjustesBombo(tonoInicial: 150, tonoFinal: 56, caidaTono: 0.035,
                                                            decaimiento: 0.45, golpe: 0.1, calidez: 0.6)),
                                volumen: VOL_BOMBO, salida: graves)
        bombo.inserciones = [Biquad(.pasoAlto, 46, q: 0.7), Biquad(.pasoAlto, 46, q: 0.7),
                             Biquad(.pasoBajo, 4500, q: 0.7), Biquad(.pasoBajo, 4500, q: 0.7)]
        // el golpe grave: el bombo grande del bajón y del final, largo y sin subgraves bajo 48 Hz
        let golpeGrave = pieza.pista("golpe", Bombo(AjustesBombo(tonoInicial: 190, tonoFinal: 54, caidaTono: 0.07,
                                                                 decaimiento: 1.6, golpe: 0.12, calidez: 0.5)),
                                     volumen: VOL_GOLPE, salida: graves)
        golpeGrave.inserciones = [Biquad(.pasoAlto, 48, q: 0.7), Biquad(.pasoAlto, 48, q: 0.7),
                                  Biquad(.pasoBajo, 3000, q: 0.7), Biquad(.pasoBajo, 3000, q: 0.7)]
        golpeGrave.enviar(a: sala, db: -16)

        // Caja en el 2 y el 4, oscura (bajo 3,5 kHz), y charles bajito con el agudo extremo recortado.
        let caja = pieza.pista("caja", Caja(AjustesCaja(cuerpo: 200, nivelCuerpo: 0.6, caidaCuerpo: 0.05, centro: 1700,
                                                        q: 0.7, ataque: 0.002, decaimiento: 0.22, pasoAlto: 250,
                                                        pasoBajo: 3000)),
                               volumen: VOL_CAJA, pan: 0.03)
        caja.inserciones = [Biquad(.pasoBajo, 3500, q: 0.7), Biquad(.pasoBajo, 3500, q: 0.7),
                            Biquad(.pasoBajo, 3500, q: 0.7)]
        caja.enviar(a: sala, db: -8)
        let charles = pieza.pista("charles", Charles(AjustesCharles(corte: 7000, brillo: 9000, decaimiento: 0.06,
                                                                    apertura: 4, pasoBajo: 10000)),
                                  volumen: VOL_CHARLES, pan: 0.2)
        charles.inserciones = [Biquad(.pasoBajo, 7000, q: 0.7), Biquad(.pasoBajo, 7000, q: 0.7),
                               Biquad(.pasoBajo, 7000, q: 0.7)]
        charles.volumen.rampa(0, ENTRADA, hasta: VOL_CHARLES, desde: VOL_CHARLES - 12)

        pieza.master.inserciones = [
            Biquad(.pasoAlto, 36, q: 0.7), Biquad(.pasoAlto, 36, q: 0.7),
            // compresor de pegamento con el umbral alto: comprime poco, para no aplanar la subida de la forma
            Compresor(umbral: -16, relacion: 2, rodilla: 8, ataque: 0.03, liberacion: 0.3),
        ]
        pieza.master.ganancia = GANANCIA_MASTER

        // MARK: Ayudas

        func t16(_ b: Int, _ s: Double) -> Double { tiempo.segundos(compas: b, semicorchea: s) }
        func acordeEn(_ b: Int, _ s: Double) -> Acorde { plan.acorde(enPulso: Double(b * 4) + s / 4) }
        /// Cuánto empuja cada sección (velocidades del arpegio, del bajo, de la caja y del colchón): C es el respiro y
        /// D la cima, para que la sonoridad corta suba y baje con la forma.
        func fuerza(_ t: Tipo) -> Double {
            switch t {
            case .a: return FUERZA_A
            case .b: return FUERZA_B
            case .c: return FUERZA_C
            case .d: return FUERZA_D
            case .entrada: return 0.9
            case .bajon: return 1
            }
        }
        func patron(_ t: Tipo) -> V.Patron {
            switch t {
            case .b: return .p2
            case .c: return .p3
            case .d: return .p4
            default: return .p1
            }
        }

        /// Un compás de arpegio en semicorcheas: el corte sube de `corte0` a `corte1` y los pulsos van acentuados.
        /// `realce` sube la primera nota y le abre el filtro (la entrada del arpegio).
        func arpegio(_ b: Int, _ p: V.Patron, corte0: Double, corte1: Double? = nil, v: Double = 1, hasta: Int = 16,
                     realce: Double? = nil, crece: Double = 0) {
            let figura = V.figura(p)
            let c1 = corte1 ?? corte0
            for s in 0..<hasta {
                let escalera = V.escalera(acordeEn(b, Double(s)))
                let acento = s % 4 == 0
                var corte = (corte0 + (c1 - corte0) * Double(s) / 15) * (acento ? 1.35 : 1)
                var vel = (acento ? 1 : 0.7) * v * (1 + crece * (Double(s) / 15 - 1))
                if s == 0, let r = realce {
                    vel *= r
                    corte = 4500
                }
                arp.nota(t16(b, Double(s)), Double(escalera[figura[s]]), vel * ESCALA_VEL, s16 * 0.62,
                         color: arpInst.color(corte: corte * ESCALA_CORTE_ARP))
            }
        }

        /// Una nota del bajo pulsante con su corte (Hz, antes de la escala del estilo).
        func notaBajo(_ t: Double, _ n: Int, _ v: Double, _ dur: Double, corte: Double) {
            bajo.nota(t, Double(n), v * ESCALA_VEL, dur, color: bajoInst.color(corte: corte * ESCALA_CORTE_BAJO))
        }

        /// Un compás del bajo pulsante: 16 semicorcheas con los acentos y las octavas del patrón. Las notas duran algo
        /// más de media semicorchea: cada una se oye como un golpe y el pulso empuja debajo de la voz.
        func bajoCompas(_ b: Int, _ p: V.Patron, suave: Bool, v: Double = 1, crece: Double = 0, hasta: Int = 16) {
            let octavas = V.octavasBajo(p)
            for s in 0..<hasta {
                let r = V.raizBajo(acordeEn(b, Double(s)))
                let acento = V.ACENTOS[s]
                let vs = v * (1 + crece * (Double(s) / 15 - 0.5))
                notaBajo(t16(b, Double(s)), r + octavas[s], (acento ? 1 : 0.78) * vs, s16 * 0.55,
                         corte: (acento ? 2600 : 1500) * (suave ? 0.75 : 1))
            }
        }

        /// La subida que lleva a un golpe (el segundo compás del bajón y el último de la cadencia): bombo que crece,
        /// redoble de caja que se acelera, bajo que se abre y el arpegio de la subida.
        func subida(_ b: Int, desde: Double) {
            for s in [0, 4, 8, 12] {
                bombo.nota(t16(b, Double(s)), 36, (desde + 0.08 * Double(s) / 4) * ESCALA_VEL, 0.1)
            }
            for s in stride(from: 0, to: 8, by: 2) { caja.nota(t16(b, Double(s)), 38, 0.15 + 0.04 * Double(s) / 2, 0.1) }
            for s in 8..<12 { caja.nota(t16(b, Double(s)), 38, 0.3 + 0.05 * Double(s - 8), 0.1) }
            for j in 0..<8 { caja.nota(t16(b, 12 + Double(j) * 0.5), 38, 0.45 + 0.05 * Double(j), 0.1) }
            var s = 0
            while s < 16 {
                let r = V.raizBajo(acordeEn(b, Double(s)))
                let n = r + (s >= 12 && s % 2 == 1 ? 12 : 0)
                notaBajo(t16(b, Double(s)), n, desde + 0.4 * Double(s) / 15, s < 8 ? s16 * 1.6 : s16 * 0.78,
                         corte: 500 + 2500 * Double(s) / 15)
                s += s < 8 ? 2 : 1
            }
            arpegio(b, .subida, corte0: 800, corte1: 3500, v: 0.6 + desde)
        }

        /// Un compás de A, B, C o D: bombo a negras (y uno extra en B y D), caja en el 2 y el 4 (solo en el 4 en C) con
        /// un redoble al cerrar la sección, charles en corcheas en B y D, el bajo pulsante y el arpegio del patrón de
        /// la sección. `hasta` corta el bajo y el arpegio antes del bajón.
        func compasDeSeccion(_ b: Int, _ tipo: Tipo, densidad: Double, variante: Int, impar: Bool, ultimo: Bool,
                             hasta: Int, fuerzaPropia: Double? = nil, crece: Double = 0, _ az: inout Azar) {
            let p = patron(tipo)
            let grande = tipo == .b || tipo == .d
            let f = fuerzaPropia ?? fuerza(tipo)
            for s in [0, 4, 8, 12] { bombo.nota(t16(b, Double(s)), 36, s == 0 ? 0.7 : 0.63, 0.1) }
            if grande && impar && hasta == 16 && az.prob(densidad) {
                bombo.nota(t16(b, 14), 36, 0.55, 0.1)
            }
            let relleno = ultimo ? (tipo == .c ? 8 : 12) : 16
            for s in (tipo == .c ? [12] : [4, 12]) where s < relleno { caja.nota(t16(b, Double(s)), 38, 0.9 * f, 0.1) }
            if ultimo {
                for s in relleno..<16 {
                    caja.nota(t16(b, Double(s)), 38, 0.4 + 0.45 * Double(s - relleno) / Double(15 - relleno), 0.1)
                }
            }
            // charles solo en corcheas de B y D: cada nota es un evento guardado hasta el render, y con el arpegio y el
            // bajo en semicorcheas la memoria de una hora no cabe con más
            if grande {
                for s in stride(from: 0, to: min(16, relleno), by: 2) {
                    if s % 4 == 2 {
                        // a contratiempo, abierto con la variante 1
                        let abierto = variante == 1
                        charles.nota(t16(b, Double(s)), 42, abierto ? 0.42 : 0.5, 0.05, color: abierto ? 1 : 0)
                    } else {
                        charles.nota(t16(b, Double(s)), 42, 0.32, 0.05, color: 0)
                    }
                }
            }
            bajoCompas(b, p, suave: tipo == .c, v: f, crece: crece, hasta: hasta)
            // el arpegio no pasa del empuje de D: más fuerte, sus acentos asoman sobre 11 kHz
            arpegio(b, p, corte0: V.corteArpegio(p), v: min(f, FUERZA_D), hasta: hasta, crece: crece)
        }

        // MARK: Colchón (un voicing por acorde) y su filtro

        for s in plan.segmentos where s.rol != .final {
            let ini = tiempo.segundosRecto(pulsos: s.inicioPulso)
            let finSeg = tiempo.segundosRecto(pulsos: s.finPulso)
            let tipo: Tipo? = s.rol == .normal ? orden.tipo(s.seccion).tipo : nil
            let grave = tipo == .bajon && s.acorde == V.siBemolMaj7
            let vel = 0.6 * (tipo.map(fuerza) ?? 1)
            for n in V.colchon(s.acorde, grave: grave) {
                colchon.nota(ini, Double(n), vel, finSeg - ini + 0.02)
            }
        }
        // la entrada: el colchón aparece en casi 2 s y su filtro se abre de 300 a 1300 Hz y después hasta 2600 Hz
        colchon.volumen.valor = VOL_COLCHON - 30
        colchon.volumen.rampa(0, 1.9, hasta: VOL_COLCHON, desde: VOL_COLCHON - 30, curva: .suave)
        // en las piezas cortas la cadencia empieza en el compás 0 o en el 1: una rampa de la entrada que arranque en
        // la cadencia o después le ganaría a la del colchón de la cadencia (gana la que empieza más tarde) y cerraría
        // el filtro de golpe en medio de ella
        if 0 < plan.inicioCadencia {
            colchonInst.corte.rampa(0, t16(1, 8), hasta: 1300, desde: 300, curva: .exponencial)
        }
        if t16(1, 8) < plan.inicioCadencia {
            colchonInst.corte.rampa(t16(1, 8), t16(2, 0), hasta: 2600, desde: 1300, curva: .exponencial)
        }
        for sp in plan.secciones where sp.indice > 0 && sp.compases > 0 {
            let t0 = t16(sp.compasInicio, 0)
            switch orden.tipo(sp.indice).tipo {
            case .c: colchonInst.corte.fijar(t0, 1100)
            case .d: colchonInst.corte.fijar(t0, 2200)
            case .bajon:
                colchonInst.corte.rampa(t0, t0 + compasS, hasta: 900, desde: 1500, curva: .exponencial)
                if sp.compases > 1 {
                    let t1 = t0 + compasS
                    colchonInst.corte.rampa(t1, t1 + compasS / 2, hasta: 1800, desde: 900, curva: .exponencial)
                    colchonInst.corte.rampa(t1 + compasS / 2, t1 + compasS, hasta: 3500, desde: 1800, curva: .exponencial)
                }
            default: colchonInst.corte.fijar(t0, 1700)
            }
        }

        // MARK: Lo que suena en cada compás (sale de la forma, nunca del largo)

        for c in plan.compases where c.rol == .normal {
            let b = c.indice
            let k = c.compasEnSeccion
            let tipo = orden.tipo(c.indiceSeccion).tipo
            var az = pieza.azar("epico-extra", b)
            switch tipo {
            case .entrada:
                // compás 0: pulso grave filtrado en corcheas sobre Re que se va abriendo; compás 1: semicorcheas que
                // crecen hacia la primera sección
                if k == 0 {
                    for s in stride(from: 0, to: 16, by: 2) {
                        notaBajo(t16(b, Double(s)), V.raizBajo(acordeEn(b, Double(s))), 0.08 + 0.14 * Double(s) / 16,
                                 s16 * 1.5, corte: 230 + 500 * Double(s) / 16)
                    }
                } else {
                    for s in 0..<16 {
                        notaBajo(t16(b, Double(s)), V.raizBajo(acordeEn(b, Double(s))), 0.4 + 0.35 * Double(s) / 15,
                                 s16 * 0.75, corte: 600 + 1900 * Double(s) / 15)
                    }
                    // la pupila: el arpegio entra en el pulso 1 con un golpe grave suave
                    arpegio(b, .pupila, corte0: 1500, corte1: 2800, realce: 1.35)
                    golpeGrave.nota(t16(b, 0), 36, 0.45, 0.1)
                }
            case .a, .b, .c, .d:
                let ultimo = k == COMPASES_SECCION - 1
                // el compás antes de un bajón deja dos semicorcheas de aire antes del golpe grave
                let siguiente = orden.tipo(c.indiceSeccion + 1).tipo
                compasDeSeccion(b, tipo, densidad: c.seccion.densidad, variante: c.seccion.variante,
                                impar: k % 2 == 1, ultimo: ultimo, hasta: ultimo && siguiente == .bajon ? 14 : 16, &az)
            case .bajon:
                if k == 0 {
                    // el bajón: un golpe grave, el bajo largo en Si♭ y el arpegio en corcheas, lento y cerrado
                    golpeGrave.nota(t16(b, 0), 36, 0.7, 0.1)
                    notaBajo(t16(b, 0), V.raizBajo(acordeEn(b, 0)), 0.5, compasS - 0.05, corte: 260)
                    let escalera = V.escalera(acordeEn(b, 0))
                    for (j, idx) in V.FIGURA_BAJON.enumerated() {
                        arp.nota(t16(b, Double(2 * j)), Double(escalera[idx]), 0.3 * ESCALA_VEL, s16 * 1.4,
                                 color: arpInst.color(corte: 1100 * ESCALA_CORTE_ARP))
                    }
                } else {
                    subida(b, desde: 0.45)
                }
            }
        }

        // MARK: Cadencia y final

        for c in plan.compases where c.rol == .cadencia {
            let b = c.indice
            if b == compasFinal - 1 {
                // la subida de la cadencia parte más arriba que la del bajón: viene de una sección llena
                subida(b, desde: 0.6)
            } else {
                // la cima de la pieza: un compás como los de D sobre el acorde de la cadencia
                var az = pieza.azar("epico-extra", b)
                compasDeSeccion(b, .d, densidad: 1, variante: 1, impar: false, ultimo: false, hasta: 16,
                                fuerzaPropia: FUERZA_CIMA, crece: CRECE_CIMA, &az)
            }
        }
        colchonInst.corte.fijar(plan.inicioCadencia, 1700)
        if compasFinal >= 1 {
            let t1 = tiempo.segundosRecto(pulsos: Double((compasFinal - 1) * tiempo.pulsosPorCompas))
            if t1 >= plan.inicioCadencia { colchonInst.corte.rampa(t1, golpe, hasta: 3000, curva: .exponencial) }
        }

        // Final: bombo grande, el bajo en Re, el colchón que se apaga y una nota del arpegio. Todo se apaga solo
        // antes del fundido.
        let apagado = max(golpe + 0.6, plan.inicioFundido - 0.2)
        golpeGrave.nota(golpe, 36, 0.7, 0.1)
        bombo.nota(golpe, 36, 0.6, 0.1)
        notaBajo(golpe, V.raizBajo(V.reMenor), 0.7, apagado - golpe, corte: 2600)
        bajo.volumen.rampa(golpe + 0.3, apagado, hasta: VOL_BAJO - 30, curva: .suave)
        for n in V.colchon(V.reMenor, grave: true) { colchon.nota(golpe, Double(n), 0.55, apagado - golpe) }
        colchonInst.corte.rampa(golpe, golpe + 6, hasta: 700, desde: 2600, curva: .exponencial)
        colchon.volumen.rampa(golpe + 0.2, apagado, hasta: VOL_COLCHON - 30, curva: .suave)
        arpFinal.nota(golpe, 62, 0.8, min(1.2, apagado - golpe), color: arpFinalInst.color(corte: 3500 * ESCALA_CORTE_ARP))

        plan.notas.append("Estilo Épico electrónico · \(V.tonalidad.nombre) · \(Int(tiempo.bpm)) BPM · swing de semicorcheas 0.50")
        plan.notas.append("Ciclos: A Re m, Si♭, Fa, La; B Re m, Si♭, Sol m, La; C Sol m, Si♭, Fa, La; D Re m y luego Si♭ y La en medio compás; bajón Si♭maj7, Sol m y La; cadencia Sol m y La, final en Re menor")
        plan.notas.append("Sonidos propios (Sintes.swift): sinte de arpegio de sierra y cuadrada con paso bajo resonante por nota, y bajo pulsante con una rama saturada y un sub senoidal")
        plan.notas.append("Forma: entrada de 2 compases (colchón que se abre, pulso grave filtrado y el arpegio en el compás 1), luego rondas de A, B, C y D de 8 compases en el orden de la semilla, con un bajón de 2 compases que puede entrar entre rondas; bombo a negras en todo compás normal salvo el del bajón")
    }
}
