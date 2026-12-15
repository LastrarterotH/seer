// Estilo "Steampunk techno" (steampunk, versión 1): una máquina de relojería que late.
//
// Re menor (u otra tónica menor según la semilla), de 112 a 124 BPM. Todo sintetizado, sin muestras: tictac metálico
// en semicorcheas con swing mecánico (tres tonos que giran como un engranaje), soplidos de vapor que crecen y se
// apagan, bombo redondo en los cuatro tiempos, bajo de pistón en corcheas, caja de música de campanas FM y un
// colchón bajito de sierras filtradas.
//
// Forma: una entrada de 4 compases (el tictac abre solo con un soplido de vapor que prepara lo que viene; en el
// compás 1 entran, juntos, el bombo con el bajo y la caja de música con el colchón, y el bombo sube de a poco) y
// secciones de 8 compases que rotan A, B y C (con A' y C' al volver). A, el engranaje, sigue el ciclo Do · Si♭ · La
// · Re m con la caja de música del primer diseño; B, la presión, va por Si♭, Do, La y Re m con la caja arpegiando el
// acorde y un bombo sincopado; C, el respiro, afloja la máquina (sin dientes de engranaje, sin bombo, bajo largo y
// caja de música lenta) y prepara la vuelta con un soplido de vapor y dos bombos suaves. Cada sección trae su
// densidad y su variante. La semilla 2 es la referencia: 118 BPM, Re menor y swing 0,58. Final: cadencia Si♭ · La,
// cierre en la tónica con un golpe de bombo y bajo que se apaga solo, la caja de música arpegiando y un último
// suspiro de vapor.

import Foundation

enum SteampunkTechno {
    /// La semilla de referencia conserva el tempo, la tonalidad, el swing y los tonos del primer diseño.
    private static let SEMILLA_REFERENCIA: UInt64 = 2
    private static let BPM_REFERENCIA = 118.0
    private static let TONICA_REFERENCIA = 2
    /// Tempo de las demás semillas (BPM enteros, alrededor de la referencia).
    private static let TEMPO_MIN = 112, TEMPO_MAX = 124
    /// Tónicas posibles: Re, Mi y Sol menor.
    private static let TONICAS = [2, 4, 7]
    /// Densidad de cada tipo de sección y cuánto se mueve por semilla. En A es la probabilidad de cada diente del
    /// engranaje; en B, la de los extras (bombo sincopado y notas de la caja de música). La entrada y la primera A
    /// conservan el 0,9 del primer diseño. En C no hay nada que sortear con ella (ningún compás de C lee la
    /// densidad), así que DENSIDAD_C no cambia el sonido; queda por simetría con las otras dos secciones.
    private static let DENSIDAD_A = 0.9, DENSIDAD_B = 0.85, DENSIDAD_C = 0.8, MOVIMIENTO_DENSIDAD = 0.07
    private static let COMPASES_SECCION = 8
    /// La entrada dura un ciclo de A: se arma pronto para que el cuerpo llegue antes en las piezas cortas.
    private static let COMPASES_ENTRADA = 4
    /// Compás de la entrada donde entran el bombo con el bajo y la caja de música con el colchón.
    private static let COMPAS_RITMO = 1, COMPAS_MUSICA = 1
    /// Las frases de la caja de música alternan cada 4 compases desde este compás (el mismo reparto de la entrada de 8).
    private static let COMPAS_BASE_FRASE = 3
    /// Segundos que tarda el bus de graves en llegar a su nivel al empezar la pieza, y compases que tarda el bombo en
    /// subir a su nivel desde su entrada (la entrada del bombo no puede saltar más de 6 LU).
    private static let ENTRADA_GRAVES = 0.03
    private static let COMPASES_SUBIDA_BOMBO = 2.0
    private static let DB_BOMBO_ENTRADA = -9.0

    /// Lo que la semilla decide (nunca el largo).
    private struct Decisiones {
        let ton: Tonalidad
        let tiempo: Tiempo
        let i: Acorde, VII: Acorde, VI: Acorde, V: Acorde
        let tonosTictac: [Double]
        let frasesInvertidas: Bool
        let bajoAlterno: Bool
        let cicloA: [AcordeEnCiclo], cicloB: [AcordeEnCiclo], cicloC: [AcordeEnCiclo]
        /// Semitonos sobre Re: transporta las frases de la caja de música y el final.
        var transporte: Int { ton.tonica - 2 }
    }

    private static func decidir(_ semilla: UInt64) -> Decisiones {
        // Las decisiones del primer diseño siguen saliendo del mismo azar y en el mismo orden.
        var g = Azar(semilla: semilla).derivar("global")
        var bpm = g.rango(116, 120).rounded()
        let swing = (g.rango(0.54, 0.59) * 100).rounded() / 100
        let tonos = g.elegir([[86.0, 81.0, 89.0], [84.0, 79.0, 88.0], [89.0, 84.0, 81.0]])
        let invertidas = g.prob(0.5)
        let alterno = g.prob(0.5)
        // Decisiones nuevas de la 1.3: un azar aparte. Se sortean siempre y la referencia las pisa con sus valores.
        var nuevo = Azar(semilla: semilla).derivar("global-1.3")
        var tonica = nuevo.elegir(TONICAS)
        let bpmNuevo = Double(nuevo.entero(TEMPO_MIN, TEMPO_MAX))
        if semilla == SEMILLA_REFERENCIA { tonica = TONICA_REFERENCIA } else { bpm = bpmNuevo }
        let ton = Tonalidad(tonica: tonica, escala: .menor)
        let i = ton.grado(1, .menor), VII = ton.grado(7, .mayor), VI = ton.grado(6, .mayor), V = ton.grado(5, .mayor)
        func ciclo(_ acordes: [Acorde]) -> [AcordeEnCiclo] { acordes.map { AcordeEnCiclo($0, 4) } }
        return Decisiones(ton: ton, tiempo: Tiempo(bpm: bpm, swing: swing), i: i, VII: VII, VI: VI, V: V,
                          tonosTictac: tonos, frasesInvertidas: invertidas, bajoAlterno: alterno,
                          cicloA: ciclo([VII, VI, V, i]), cicloB: ciclo([VI, VII, V, i]), cicloC: ciclo([i, VI, VII, V]))
    }

    /// Tipo de sección i: 0 es la entrada y de ahí rotan A, B y C. Nunca mira el largo.
    private static func seccion(_ i: Int, _ d: Decisiones, _ azar: inout Azar) -> Seccion {
        let sorteo = azar.rango(-MOVIMIENTO_DENSIDAD, MOVIMIENTO_DENSIDAD)
        if i == 0 {
            return Seccion(nombre: "Entrada", compases: COMPASES_ENTRADA, ciclo: d.cicloA, densidad: DENSIDAD_A,
                           variante: 0, esIntro: true)
        }
        let vuelta = (i - 1) / 3
        let primas = String(repeating: "'", count: min(2, vuelta))
        func dens(_ base: Double) -> Double { min(1, max(0.5, base + sorteo)) }
        switch (i - 1) % 3 {
        case 0:
            return Seccion(nombre: "A" + primas, compases: COMPASES_SECCION, ciclo: d.cicloA,
                           densidad: i == 1 ? DENSIDAD_A : dens(DENSIDAD_A), variante: vuelta % 2)
        case 1:
            return Seccion(nombre: "B" + primas, compases: COMPASES_SECCION, ciclo: d.cicloB, densidad: dens(DENSIDAD_B),
                           variante: vuelta % 2)
        default:
            return Seccion(nombre: "C" + primas, compases: COMPASES_SECCION, ciclo: d.cicloC, densidad: dens(DENSIDAD_C),
                           variante: vuelta % 2)
        }
    }

    private static func planDe(_ d: Decisiones, semilla: UInt64, segundos: Double) throws -> Plan {
        let cola = min(6.5, max(3.5, 0.17 * segundos))
        let reglas = ReglasDeFinal(cadencia: [AcordeEnCiclo(d.VI, 4), AcordeEnCiclo(d.V, 4)], acordeFinal: d.i,
                                   colaMinima: cola, granularidad: 4, fundido: 1.5)
        return try Planificador.planear(semilla: semilla, segundos: segundos, tiempo: d.tiempo, final: reglas,
                                        tonalidad: d.ton) { i, _, azar in seccion(i, d, &azar) }
    }

    /// Solo el plan de forma: no crea pistas.
    static func planear(semilla: UInt64, segundos: Double) throws -> Plan {
        try planDe(decidir(semilla), semilla: semilla, segundos: segundos)
    }

    static func armar(_ pieza: Pieza, muestras: URL) throws {
        pieza.nombre = "Steampunk techno"
        let d = decidir(pieza.semilla)
        let plan = try planDe(d, semilla: pieza.semilla, segundos: pieza.segundos)
        pieza.plan = plan
        let tiempo = plan.tiempo
        let compasS = tiempo.segundosPorCompas
        let transporte = d.transporte

        // MARK: Mezcla

        let reverb = pieza.retorno("reverb", ReverbPlaca(decaimiento: 1.7, predelay: 0.012, amortiguacion: 3600,
                                                         anchoDeBanda: 6000, pasoAltoEntrada: 300, tamano: 0.8,
                                                         modulacion: 8, frecuenciaModulacion: 0.6, ancho: 1.0),
                                   volumen: -3)
        let eco = pieza.retorno("eco", DelayPingPong(tiempo: tiempo.duracion(pulsos: 0.75), realimentacion: 0.3,
                                                     pasoBajo: 2600, pasoAlto: 400, ancho: 0.8), volumen: -4)
        eco.enviar(a: reverb, db: -10)

        // Tictac: clic metálico con el agudo controlado (paso alto y paso bajo propios, más el del instrumento).
        let tictac = pieza.pista("tictac", Tictac(), volumen: ST_VOL_TICTAC)
        tictac.inserciones = [Biquad(.pasoAlto, 500, q: 0.7), Biquad(.pasoBajo, 3200, q: 0.6), Biquad(.pasoBajo, 3200, q: 0.6),
                              Biquad(.pasoBajo, 3200, q: 0.6), Biquad(.pasoBajo, 3200, q: 0.6),
                              Biquad(.pasoBajo, 3200, q: 0.6)]
        tictac.enviar(a: reverb, db: -20)

        // Vapor: ruido filtrado, bajo y paneado, con mucha sala.
        let vapor = pieza.pista("vapor", Vapor(), volumen: ST_VOL_VAPOR)
        vapor.inserciones = [Biquad(.pasoBajo, 3600, q: 0.6), Biquad(.pasoBajo, 3600, q: 0.6), Biquad(.pasoBajo, 3600, q: 0.6)]
        vapor.enviar(a: reverb, db: -6)

        // Bombo y bajo comparten un bus con una saturación suave (la suma se redondea ahí y no en el limitador).
        let graves = pieza.bus("graves", volumen: 0)
        graves.inserciones = [Saturacion(impulso: 2.0, mezcla: 0.6), Biquad(.pasoAlto, 36, q: 0.7)]
        // el primer golpe (sobre todo en las piezas cortas, que empiezan en la cadencia) entra en 30 ms
        graves.volumen.rampa(0, ENTRADA_GRAVES, hasta: 0, desde: -12)
        let bombo = pieza.pista("bombo", Bombo(AjustesBombo(tonoInicial: 110, tonoFinal: 54, caidaTono: 0.05,
                                                            decaimiento: 0.42, golpe: 0.05, calidez: 0.4)),
                                volumen: ST_VOL_BOMBO, salida: graves)
        bombo.inserciones = [Biquad(.pasoAlto, 46, q: 0.7), Biquad(.pasoAlto, 46, q: 0.7),
                             Biquad(.pasoBajo, 4500, q: 0.7), Biquad(.pasoBajo, 4500, q: 0.7)]
        let bajo = pieza.pista("bajo", Bajo(AjustesBajo(armonico2: 0.5, armonico3: 0.2, ataque: 0.004, caida: 0.14,
                                                        sostenido: 0.0, decaimiento: 0, liberacion: 0.05,
                                                        calidez: 1.0, asentamiento: 4)),
                               volumen: ST_VOL_BAJO, salida: graves)
        bajo.inserciones = [Biquad(.campana(-4), 300, q: 0.9), Biquad(.pasoBajo, 2200, q: 0.6)]

        // Caja de música: campanas FM de una nota, con eco y reverb.
        let cajaMusica = pieza.pista("caja de música", CampanasFM(AjustesCampana(
            relacion: 4.0, indice: 1.0, indiceSostenido: 0.04, caidaIndice: 0.05, decaimiento: 1.5, liberacion: 0.5,
            ataque: 0.002, relacionParcial: 5.4, nivelParcial: 0.1, tremolo: 0, frecuenciaTremolo: 5,
            desafinacion: 1.5), polifonia: 10), volumen: ST_VOL_CAJA, pan: 0.05)
        cajaMusica.inserciones = [Biquad(.pasoAlto, 250, q: 0.7), Biquad(.pasoBajo, 4200, q: 0.6), Biquad(.pasoBajo, 4200, q: 0.6),
                                    Biquad(.pasoBajo, 4200, q: 0.6)]
        cajaMusica.enviar(a: reverb, db: -7)
        cajaMusica.enviar(a: eco, db: -9)

        // Colchón de sierras: bajito, con el corte cerrado.
        let colchon = Pad(AjustesPad(sierras: 3, desafinacion: 9, ancho: 0.35, ataque: 1.2, liberacion: 1.6, corte: 650,
                                     resonancia: 0.5, respiracion: 0.35, periodoRespiracion: 9, deriva: 2), polifonia: 8)
        let pad = pieza.pista("colchón", colchon, volumen: ST_VOL_PAD)
        pad.enviar(a: reverb, db: -9)

        pieza.master.inserciones = [
            Biquad(.pasoAlto, 36, q: 0.7), Biquad(.pasoAlto, 36, q: 0.7),
            Compresor(umbral: -21, relacion: 2, rodilla: 8, ataque: 0.03, liberacion: 0.3),
            Saturacion(impulso: 1.25, mezcla: 0.5),
            Biquad(.pasoBajo, 9000, q: 0.6),
        ]
        pieza.master.ganancia = ST_GANANCIA_MASTER

        // MARK: Estructura (sale de la forma, nunca del largo)

        let tCad = tiempo.segundosRecto(pulsos: Double(plan.compasCadencia * tiempo.pulsosPorCompas))
        let tFinal = plan.golpeFinal
        let compasFinal = plan.compasGolpeFinal

        // En la entrada el tictac va solo con el vapor: sube su nivel para que la entrada del bombo no sea un salto
        // grande, y lo baja a su lugar en el compás en que entra el ritmo. El bombo, además, sube de a poco.
        let realceIntro = 8.0
        let tRitmo = tiempo.segundos(compas: COMPAS_RITMO)
        tictac.volumen.valor = ST_VOL_TICTAC + realceIntro
        tictac.volumen.rampa(max(0, tRitmo - 0.1), tRitmo + compasS, hasta: ST_VOL_TICTAC, desde: ST_VOL_TICTAC + realceIntro)
        bombo.volumen.valor = ST_VOL_BOMBO + DB_BOMBO_ENTRADA
        bombo.volumen.rampa(tRitmo, tRitmo + COMPASES_SUBIDA_BOMBO * compasS, hasta: ST_VOL_BOMBO,
                            desde: ST_VOL_BOMBO + DB_BOMBO_ENTRADA, curva: .suave)

        /// Entrada: solo el primer tramo de la forma, con los instrumentos que van entrando por compás.
        func enEntrada(_ c: CompasPlan) -> Bool { c.indiceSeccion == 0 }
        func esB(_ c: CompasPlan) -> Bool { c.seccion.nombre.hasPrefix("B") && c.rol == .normal }
        func esC(_ c: CompasPlan) -> Bool { c.seccion.nombre.hasPrefix("C") && c.rol == .normal }
        func hayRitmo(_ c: CompasPlan) -> Bool { !enEntrada(c) || c.compasEnSeccion >= COMPAS_RITMO }
        func hayMusica(_ c: CompasPlan) -> Bool { !enEntrada(c) || c.compasEnSeccion >= COMPAS_MUSICA }
        func acordeDe(_ c: CompasPlan) -> Acorde { plan.segmento(enPulso: c.inicioPulso).acorde }

        /// Raíz del bajo de cada acorde en el registro grave (Re, Do, Si♭, La en Re menor: 38, 36, 34, 33).
        func raizBajo(_ a: Acorde) -> Int { a.notaGrave(registro: 33...44) }

        /// Quinta y octava del colchón sobre la raíz (en Re menor: Re3 La3 Re4, Do3 Sol3 Do4, Si♭2 Fa3 Si♭3, La2 Mi3 La3).
        func colchonNotas(_ a: Acorde) -> [Int] {
            let r = Nota.cercana(a.raiz, a: 48)
            return [r, r + 7, r + 12]
        }

        // Tictac: tres tonos que giran como un engranaje y, a contratiempo, el golpe del eje.
        let tonosTictac = d.tonosTictac
        let paneoTictac: [Double] = [-0.3, 0.3, 0.0]
        /// `espejo` voltea el panorama (en el respiro, que no tiene dientes, el péndulo cambia de lado cada tiempo
        /// para que el balance no se cargue a un lado).
        func tic(_ t: Double, _ k: Int, _ v: Double, color: Double, espejo: Bool = false) {
            let pan = paneoTictac[((k % 3) + 3) % 3]
            tictac.nota(t, tonosTictac[((k % 3) + 3) % 3], v, 0.05, pan: espejo ? -pan : pan, color: color)
        }

        let figurasArp: [[Int]] = [[0, 1, 2, 3, 2, 1, 2, 1], [0, 2, 1, 3, 2, 4, 3, 2]]

        for c in plan.compases where c.rol == .normal {
            let b = c.indice
            let k = c.compasEnSeccion
            let entrada = enEntrada(c)
            let b_ = esB(c), c_ = esC(c)
            let a = acordeDe(c)
            let densidad = c.seccion.densidad
            var az = pieza.azar("tictac", b)
            var ax = pieza.azar("steampunk-extra", b)
            for s in 0..<16 {
                let t = tiempo.segundos(compas: b, semicorchea: Double(s))
                let g = b * 16 + s
                if s % 4 == 0 {
                    // el pulso: el golpe seco del péndulo
                    tic(t, 0, 0.62 + az.rango(-0.04, 0.04), color: 0.0, espejo: c_ && (s / 4) % 2 == 1)
                } else if s % 2 == 0 {
                    // en el respiro el tictac queda en los pulsos y las corcheas
                    tic(t, 1, 0.42 + az.rango(-0.04, 0.04), color: 0.4, espejo: c_ && (s / 4) % 2 == 1)
                } else if !c_ && b >= 1 {
                    // los dientes del engranaje: casi siempre, con un salto de vez en cuando
                    if az.prob(densidad) {
                        tic(t, g / 2, 0.2 + 0.05 * Double(s % 4 == 3 ? 1 : 0) + az.rango(-0.03, 0.03), color: 0.8)
                    }
                }
            }
            // el engranaje que encaja: un doble tic al cerrar cada cuarto compás
            if b % 4 == 3 && b >= 1 && !c_ {
                tic(tiempo.segundos(compas: b, semicorchea: 14.0) + 0.012, 2, 0.34, color: 0.6)
            }

            // vapor: un soplido que sube y se apaga
            // en la entrada hay un solo soplido, en el último compás antes del bombo: lo prepara
            if entrada && k == COMPAS_RITMO - 1 {
                vapor.nota(tiempo.segundos(compas: b, pulso: 2), 60, 0.95, 1.35, pan: 0.45, color: 0.5)
            }
            if c.indiceSeccion >= 1 && !b_ && !c_ && k == 1 {
                vapor.nota(tiempo.segundos(compas: b, pulso: 1), 60, 0.55, 1.15, pan: -0.4, color: 0.5)
            }
            if b_ && k == 0 {
                vapor.nota(tiempo.segundos(compas: b, pulso: 0), 60, 0.6, 1.0, pan: 0.4, color: 0.5)
            }
            if c_ && (k == 0 || k == 4) {
                vapor.nota(tiempo.segundos(compas: b, pulso: 0), 60, k == 0 ? 0.7 : 0.5, 1.8, pan: k == 0 ? -0.2 : 0.2, color: 0.5)
            }
            // el soplido que prepara la vuelta, en el último compás de cada sección salvo la entrada y la primera A
            if c.indiceSeccion >= 2 && k == COMPASES_SECCION - 1 {
                vapor.nota(tiempo.segundos(compas: b, pulso: 2), 60, 0.8, 1.35, pan: k % 2 == 0 ? 0.4 : -0.4, color: 0.5)
            }

            // bombo y bajo
            if hayRitmo(c) {
                let suave = (entrada && k == COMPAS_RITMO) ? 0.85 : 1.0
                if !c_ {
                    for p in 0..<4 {
                        bombo.nota(tiempo.segundos(compas: b, pulso: Double(p)), 36, (p == 0 ? 0.72 : 0.64) * suave, 0.1)
                    }
                } else if k == COMPASES_SECCION - 1 {
                    // la preparación de la vuelta: dos bombos suaves
                    bombo.nota(tiempo.segundos(compas: b, pulso: 2), 36, 0.5, 0.1)
                    bombo.nota(tiempo.segundos(compas: b, pulso: 3), 36, 0.58, 0.1)
                }
                if b_ && b % 2 == 0 && ax.prob(densidad) {
                    // el bombo sincopado de la presión, en el "y" del 2
                    bombo.nota(tiempo.segundos(compas: b, semicorchea: 6), 36, 0.45, 0.1)
                }
                let r = raizBajo(a)
                if c_ {
                    // bajo largo: la raíz el compás entero y su octava a mitad
                    bajo.nota(tiempo.segundos(compas: b), Double(r), 0.72, tiempo.duracion(pulsos: 2.0))
                    bajo.nota(tiempo.segundos(compas: b, pulso: 2), Double(r + 12), 0.5, tiempo.duracion(pulsos: 1.8))
                } else {
                    let alterno = (c.seccion.variante == 1) ? !d.bajoAlterno : d.bajoAlterno
                    let normal: [Int] = alterno ? [0, 12, 0, 12, 0, 7, 12, 7] : [0, 0, 12, 0, 0, 12, 7, 12]
                    let patron: [Int] = (b % 4 == 3) ? [0, 0, 12, 0, 7, 0, 12, 7] : normal
                    let vels: [Double] = [0.8, 0.5, 0.72, 0.52, 0.76, 0.58, 0.64, 0.7]
                    for (kk, semis) in patron.enumerated() {
                        let t = tiempo.segundos(compas: b, semicorchea: Double(kk * 2))
                        bajo.nota(t, Double(r + semis), vels[kk] * suave, tiempo.duracion(pulsos: 0.4))
                    }
                    // empuje de pistón: dos semicorcheas antes del siguiente compás
                    if b % 4 == 3 {
                        bajo.nota(tiempo.segundos(compas: b, semicorchea: 15.0), Double(r + 12), 0.5, tiempo.duracion(pulsos: 0.2))
                    }
                }
            }

            // colchón y caja de música
            if hayMusica(c) {
                for n in colchonNotas(a) {
                    pad.nota(tiempo.segundos(compas: b), Double(n), c_ ? 0.72 : 0.6, compasS * 0.98)
                }
                if b_ {
                    // la presión: la caja arpegia el acorde en corcheas
                    let pool = a.notas(en: 62...86)
                    let figura = figurasArp[c.seccion.variante % figurasArp.count]
                    for kk in 0..<8 where ax.prob(densidad) {
                        let idx = min(pool.count - 1, figura[kk])
                        cajaMusica.nota(tiempo.segundos(compas: b, semicorchea: Double(kk * 2)), Double(pool[idx]),
                                        kk % 2 == 0 ? 0.5 : 0.38, 0.2)
                    }
                } else if c_ {
                    // el respiro: dos notas largas del acorde por compás
                    let pool = a.notas(en: 62...86)
                    let idx = min(pool.count - 1, (b % 3) + (c.seccion.variante == 1 ? 1 : 0))
                    cajaMusica.nota(tiempo.segundos(compas: b), Double(pool[idx]), 0.46, 1.0)
                    cajaMusica.nota(tiempo.segundos(compas: b, pulso: 2), Double(pool[min(pool.count - 1, idx + 2)]), 0.4, 1.0)
                } else {
                    let frase = (((b - COMPAS_BASE_FRASE) / 4) + (d.frasesInvertidas ? 1 : 0) + c.seccion.variante) % 2
                    let idx = ((b % 4) + 4) % 4
                    for f in FRASES[frase][idx] {
                        cajaMusica.nota(tiempo.segundos(compas: b, semicorchea: Double(f.0)), Double(f.1 + transporte), 0.5, 0.2)
                    }
                }
            }
        }

        // Cadencia: el tictac se frena (los intervalos crecen y el golpe se apaga) y el bombo se afloja.
        var tf = tCad
        var intervalo = tiempo.duracion(pulsos: 0.5)
        var vel = 0.4
        var kt = 0
        let fin = plan.segundos - 1.4
        while vel > 0.05 && tf < fin {
            tic(tf, kt, vel, color: kt % 2 == 0 ? 0.0 : 0.4)
            tf += intervalo
            intervalo *= 1.22
            vel *= 0.82
            kt += 1
        }
        for c in plan.compases where c.rol == .cadencia {
            let b = c.indice
            let a = acordeDe(c)
            let r = raizBajo(a)
            for p in [0, 2] {
                bombo.nota(tiempo.segundos(compas: b, pulso: Double(p)), 36, p == 0 ? 0.6 : 0.5, 0.1)
            }
            // en la cadencia el bajo no baja de los 60 Hz (La1 y Si♭1 dejaban la octava de 31,5 Hz en el borde)
            bajo.nota(tiempo.segundos(compas: b), Double(r < 36 ? r + 12 : r), 0.7, compasS * 0.9)
            bajo.nota(tiempo.segundos(compas: b, pulso: 2), Double(r + 12), 0.5, tiempo.duracion(pulsos: 1.2))
            if hayMusica(c) {
                for n in colchonNotas(a) { pad.nota(tiempo.segundos(compas: b), Double(n), 0.5, compasS * 0.98) }
                let pool = a.notas(en: 62...86)
                cajaMusica.nota(tiempo.segundos(compas: b), Double(pool[min(pool.count - 1, 2)]), 0.46, 0.5)
                cajaMusica.nota(tiempo.segundos(compas: b, pulso: 2), Double(pool[min(pool.count - 1, 1)]), 0.42, 0.5)
            }
            vapor.nota(tiempo.segundos(compas: b, pulso: 0), 60, 0.3, 1.0, pan: 0.3, color: 0.5)
        }

        // Final: la máquina se detiene. Un golpe de bombo, el bajo en la tónica, la caja de música arpegia el acorde
        // y un último suspiro de vapor; todo se apaga solo antes del fundido.
        if compasFinal >= 0, plan.segmentos.last?.rol == .final {
            bombo.nota(tFinal, 36, 0.6, 0.1)
            bajo.nota(tFinal, Double(raizBajo(d.i)), 0.7, 1.8)
            for (j, n) in [62, 69, 74, 77].enumerated() {
                cajaMusica.nota(tFinal + 0.012 + Double(j) * 0.06, Double(n + transporte), 0.34 - 0.03 * Double(j), 0.5)
            }
            if plan.compasCadencia >= COMPAS_MUSICA {
                for n in colchonNotas(d.i) { pad.nota(tFinal, Double(n), 0.45, 1.8) }
            }
            vapor.nota(max(0, tFinal - 0.1), 60, 0.4, 0.45, pan: -0.25, color: 0.8)
        }

        func coma(_ x: Double) -> String { String(format: "%.0f", x) }
        plan.notas.append("Estilo Steampunk techno · \(d.ton.nombre) · \(coma(d.tiempo.bpm)) BPM · swing de semicorcheas \(d.tiempo.swing)")
        plan.notas.append("Ciclo de A: VII, VI, V, i (un compás cada uno); B va por VI, VII, V, i y C por i, VI, VII, V; cadencia VI-V y final en la tónica")
        plan.notas.append("Sonidos propios: tictac FM inarmónico de tres tonos (Relojeria.swift) y soplido de vapor de ruido filtrado con pasa banda que se abre")
        plan.notas.append("Forma: entrada de 4 compases (tictac y un soplido de vapor en el 0; bombo, bajo, caja de música y colchón en el 1, con el bombo subiendo de a poco), luego A, B y C de 8 compases que rotan con A' y C' al volver; B es la presión (caja arpegiando, bombo sincopado) y C el respiro (sin dientes de engranaje ni bombo, con un soplido que prepara la vuelta); en la cadencia el tictac se frena")
    }

    /// Frases de la caja de música de A, por compás del ciclo (índice = compás % 4): (semicorchea, nota MIDI en Re menor).
    /// La segunda vuelta sube y adorna la primera.
    private static let FRASES: [[[(Int, Int)]]] = [
        [
            [(0, 69), (4, 74), (6, 77), (8, 76), (14, 74)],
            [(0, 72), (4, 76), (6, 74), (8, 72), (12, 67)],
            [(0, 74), (4, 72), (6, 70), (8, 69)],
            [(0, 73), (4, 76), (8, 81), (10, 76), (12, 73)],
        ],
        [
            [(0, 77), (4, 74), (6, 77), (8, 81), (14, 77)],
            [(0, 76), (4, 72), (8, 76), (10, 79), (12, 76)],
            [(0, 74), (4, 77), (8, 74), (10, 70), (12, 69)],
            [(0, 73), (2, 76), (4, 81), (8, 76), (12, 73)],
        ],
    ]
}

// Niveles del estilo (calibración de mezcla).
let ST_VOL_TICTAC: Double = -14
let ST_VOL_VAPOR: Double = -21
let ST_VOL_BOMBO: Double = -2
let ST_VOL_BAJO: Double = -1
let ST_VOL_CAJA: Double = -12
let ST_VOL_PAD: Double = -14
let ST_GANANCIA_MASTER: Double = 11.3
