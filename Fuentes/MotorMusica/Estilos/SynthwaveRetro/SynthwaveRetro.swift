// Estilo "Synthwave retro" (synthwave, versión 1): manejar de noche por una ciudad de neón en 1985, pero relajado.
//
// Todo sintetizado con los instrumentos del motor, sin muestras: pad ancho de sierras con chorus, arpegio de
// cuerda pulsada filtrada en semicorcheas con eco de corchea con puntillo (la firma del estilo), bajo en
// corcheas con saltos de octava y una caja de ritmos (bombo en 1 y 3, caja en 2 y 4 con una reverb grande y
// oscura, charles casi ausente). Menor, dos compases por acorde, de 96 a 112 BPM según la semilla.
//
// Forma: una entrada de 8 compases (el pad abre solo medio compás, el arpegio entra en el pulso 2 del compás 0, el
// bajo y el bombo en el compás 1 y la caja en el 2: se arma en dos compases para que las piezas cortas no den un
// salto; la cadencia dentro de la entrada respeta ese orden) y secciones de 8 compases que rotan A, B y C (con A' y C' al volver). A es i - VI - III -
// VII; B, el estribillo, va por VI, VII, i y v y suma charles en todas las corcheas y un bombo sincopado; C, el
// puente, baja la energía (sin caja ni charles, bombo solo en el 1, bajo sin saltos) sobre III, VII, iv y v.
// Cada sección trae su densidad y su variante (figura del arpegio). La semilla 2 es la referencia: 104 BPM y La
// menor. Final: cadencia VI - VII, cierre en la tónica con un golpe de bombo y bajo que se apaga solo y el
// arpegio perdiéndose en el eco.

import Foundation

enum SynthwaveRetro {
    private static let PULSOS_ACORDE = 8.0   // un acorde cada 2 compases

    /// La semilla de referencia conserva el tempo, la tonalidad, la figura y el golpe fantasma del primer diseño.
    private static let SEMILLA_REFERENCIA: UInt64 = 2
    private static let BPM_REFERENCIA = 104.0
    private static let TONICA_REFERENCIA = 9
    /// Tempo de las demás semillas (BPM enteros, alrededor de la referencia).
    private static let TEMPO_MIN = 96, TEMPO_MAX = 112
    /// Tónicas posibles: La, Mi y Sol menor (Re y Si menor dejaban la octava de 31,5 Hz en el borde: sus ciclos tocan La1 y las notas más graves del bajo).
    private static let TONICAS = [9, 4, 7]
    /// Densidad de cada tipo de sección y cuánto se mueve por semilla.
    private static let DENSIDAD_A = 0.7, DENSIDAD_B = 0.85, DENSIDAD_C = 0.55, MOVIMIENTO_DENSIDAD = 0.1
    /// La primera A conserva el material del primer diseño (densidad 0,7 y sin extras).
    private static let DENSIDAD_PRIMERA_A = 0.7
    private static let COMPASES_SECCION = 8
    /// Compás de la entrada donde entran el arpegio (desde el pulso 2), el bajo con el bombo y la caja.
    private static let COMPAS_ARPEGIO = 0, COMPAS_BAJO = 1, COMPAS_CAJA = 2
    /// Compás impar (desde este, dentro de la entrada) donde empiezan los golpes fantasma de la referencia.
    private static let COMPAS_FANTASMA = 7
    /// Paso alto del bus de graves (Hz), el del primer diseño. La nota más grave del bajo es La1 (55 Hz, en La menor;
    /// de 58 a 65 Hz en las otras tónicas) y pierde unos 3 dB; más arriba el bajo quedaba flaco.
    private static let HP_GRAVES = 46.0
    /// Segundos que tarda el bus de graves en llegar a su nivel al empezar la pieza.
    private static let ENTRADA_GRAVES = 0.03
    /// Ganancia del máster (dB): con 15 la sonoridad pasaba de −15 LUFS; el bajo va 1,5 dB más suave que en el primer
    /// diseño y el paso alto del máster es de dos etapas a 36 Hz, para dejar margen en la octava de 31,5 Hz.
    private static let GANANCIA_MASTER = 15.0

    private struct Decisiones {
        let ton: Tonalidad
        let tiempo: Tiempo
        let i: Acorde, v: Acorde, iv: Acorde, VI: Acorde, III: Acorde, VII: Acorde
        /// Qué figura del arpegio (0 o 1) y si la caja lleva un golpe fantasma antes del 4.
        let figura: Int
        let fantasma: Bool
        let cicloA: [AcordeEnCiclo], cicloB: [AcordeEnCiclo], cicloC: [AcordeEnCiclo]
    }

    private static func decidir(semilla: UInt64) -> Decisiones {
        // Las decisiones del primer diseño (figura y golpe fantasma) siguen saliendo del mismo azar y en el mismo
        // orden; el tempo de aquel sorteo se descarta.
        var g = Azar(semilla: semilla).derivar("global")
        _ = g.rango(100, 108)
        let figura = g.entero(0, 1)
        let fantasma = g.prob(0.5)
        // Decisiones nuevas de la 1.3: un azar aparte. Se sortean siempre y la referencia las pisa con sus valores.
        var nuevo = Azar(semilla: semilla).derivar("global-1.3")
        var bpm = Double(nuevo.entero(TEMPO_MIN, TEMPO_MAX))
        var tonica = nuevo.elegir(TONICAS)
        if semilla == SEMILLA_REFERENCIA { bpm = BPM_REFERENCIA; tonica = TONICA_REFERENCIA }
        let ton = Tonalidad(tonica: tonica, escala: .menor)
        let i = ton.grado(1, .menor), v = ton.grado(5, .menor), iv = ton.grado(4, .menor)
        let VI = ton.grado(6, .mayor), III = ton.grado(3, .mayor), VII = ton.grado(7, .mayor)
        func ciclo(_ acordes: [Acorde]) -> [AcordeEnCiclo] { acordes.map { AcordeEnCiclo($0, PULSOS_ACORDE) } }
        return Decisiones(ton: ton, tiempo: Tiempo(bpm: bpm), i: i, v: v, iv: iv, VI: VI, III: III, VII: VII,
                          figura: figura, fantasma: fantasma,
                          cicloA: ciclo([i, VI, III, VII]), cicloB: ciclo([VI, VII, i, v]),
                          cicloC: ciclo([III, VII, iv, v]))
    }

    /// Tipo de sección i: 0 es la entrada y de ahí rotan A, B y C. Nunca mira el largo.
    private static func seccion(_ i: Int, _ d: Decisiones, _ azar: inout Azar) -> Seccion {
        let sorteo = azar.rango(-MOVIMIENTO_DENSIDAD, MOVIMIENTO_DENSIDAD)
        if i == 0 {
            return Seccion(nombre: "Entrada", compases: COMPASES_SECCION, ciclo: d.cicloA, densidad: DENSIDAD_PRIMERA_A,
                           variante: 0, esIntro: true)
        }
        let vuelta = (i - 1) / 3
        let primas = String(repeating: "'", count: min(2, vuelta))
        func dens(_ base: Double) -> Double { min(1, max(0.4, base + sorteo)) }
        switch (i - 1) % 3 {
        case 0:
            return Seccion(nombre: "A" + primas, compases: COMPASES_SECCION, ciclo: d.cicloA,
                           densidad: i == 1 ? DENSIDAD_PRIMERA_A : dens(DENSIDAD_A), variante: vuelta % 2 == 0 ? 0 : 1)
        case 1:
            return Seccion(nombre: "B" + primas, compases: COMPASES_SECCION, ciclo: d.cicloB, densidad: dens(DENSIDAD_B),
                           variante: vuelta % 2 == 0 ? 1 : 2)
        default:
            return Seccion(nombre: "C" + primas, compases: COMPASES_SECCION, ciclo: d.cicloC, densidad: dens(DENSIDAD_C),
                           variante: vuelta % 2 == 0 ? 2 : 0)
        }
    }

    private static func planear(_ d: Decisiones, semilla: UInt64, segundos: Double) throws -> Plan {
        let cola = min(6.5, max(3.5, 0.17 * segundos))
        let reglas = ReglasDeFinal(cadencia: [AcordeEnCiclo(d.VI, 4), AcordeEnCiclo(d.VII, 4)], acordeFinal: d.i,
                                   colaMinima: cola, granularidad: 4, fundido: 1.5)
        return try Planificador.planear(semilla: semilla, segundos: segundos, tiempo: d.tiempo, final: reglas,
                                        tonalidad: d.ton) { i, _, azar in seccion(i, d, &azar) }
    }

    static func planear(semilla: UInt64, segundos: Double) throws -> Plan {
        try planear(decidir(semilla: semilla), semilla: semilla, segundos: segundos)
    }

    static func armar(_ pieza: Pieza, muestras: URL) throws {
        pieza.nombre = "Synthwave retro"
        let d = decidir(semilla: pieza.semilla)
        let tiempo = d.tiempo
        let plan = try planear(d, semilla: pieza.semilla, segundos: pieza.segundos)
        pieza.plan = plan
        let fin = plan.segundos
        let golpe = plan.golpeFinal
        let compasFinal = plan.compasGolpeFinal
        let compasS = tiempo.segundosPorCompas
        let ppc = Double(tiempo.pulsosPorCompas)
        func seg(_ pulsos: Double) -> Double { tiempo.segundosRecto(pulsos: pulsos) }

        // MARK: - Mezcla

        let sala = pieza.retorno("sala", ReverbPlaca(decaimiento: 3.4, predelay: 0.028, amortiguacion: 4800,
                                                     anchoDeBanda: 8500, pasoAltoEntrada: 220, tamano: 1.2,
                                                     modulacion: 12, frecuenciaModulacion: 0.5), volumen: -2)
        // La reverb de la caja: grande y oscura, al estilo ochentero.
        let salaCaja = pieza.retorno("sala-caja", ReverbPlaca(decaimiento: 2.6, predelay: 0.012, amortiguacion: 2400,
                                                              anchoDeBanda: 5200, pasoAltoEntrada: 260, tamano: 1.5,
                                                              modulacion: 6, frecuenciaModulacion: 0.35), volumen: -1)
        // Eco a corchea con puntillo (0,75 pulsos): la firma del estilo.
        let ecoInst = DelayPingPong(tiempo: tiempo.duracion(pulsos: 0.75), realimentacion: 0.42,
                                    pasoBajo: 2600, pasoAlto: 420, ancho: 0.8)
        let eco = pieza.retorno("eco", ecoInst, volumen: -3)
        eco.enviar(a: sala, db: -5)

        // Pad de sierras, ancho, con chorus y valles en la banda de la voz.
        var ajPad = AjustesPad()
        ajPad.sierras = 6
        ajPad.desafinacion = 15
        // Pad menos ancho que el del primer diseño (0,6) y con las notas menos abiertas en el panorama, y eco de 0,8:
        // en la entrada solo suenan el pad y el arpegio, y la correlación L/R de la semilla 12 bajaba de 0,3 (0,29).
        // Con 0,6 daba 0,302 y con 0,5 daba 0,325 en esa semilla (no llegaba a 0,33); con 0,3, 0,359.
        ajPad.ancho = 0.3
        ajPad.ataque = 1.1
        ajPad.liberacion = 3.2
        ajPad.corte = 2000
        ajPad.resonancia = 0.5
        ajPad.respiracion = 0.25
        ajPad.periodoRespiracion = 15
        ajPad.deriva = 3
        let padInst = Pad(ajPad, polifonia: 24)
        let pad = pieza.pista("pad", padInst, volumen: -12)
        pad.inserciones = [Biquad(.pasoAlto, 170, q: 0.6), Biquad(.campana(-3), 320, q: 0.9),
                           Biquad(.campana(-4), 700, q: 1.0), Biquad(.campana(-4.5), 1400, q: 1.0),
                           Biquad(.campana(-4), 2500, q: 0.9),
                           Chorus(retardo: 0.016, profundidad: 0.0035, frecuencia: 0.28, mezcla: 0.45)]
        pad.enviar(a: sala, db: -6)

        // Arpegio: cuerda pulsada filtrada (el paso bajo se abre despacio) y eco a corchea con puntillo.
        var ajCuerda = AjustesCuerda()
        ajCuerda.brillo = 0.5
        ajCuerda.posicion = 0.2
        ajCuerda.decaimiento = 1.3
        ajCuerda.perdida = 0.45
        ajCuerda.liberacion = 0.1
        let arpInst = CuerdaPulsada(ajCuerda, polifonia: 10)
        let filtroArp = FiltroSVF(.pasoBajo, corte: 900, resonancia: 0.6, polos: 4)
        let VOL_ARP = -11.0
        let arp = pieza.pista("arpegio", arpInst, volumen: VOL_ARP, pan: -0.1)
        arp.inserciones = [Biquad(.pasoAlto, 260, q: 0.7), filtroArp, Biquad(.campana(-4), 1800, q: 0.9),
                           Chorus(retardo: 0.012, profundidad: 0.002, frecuencia: 0.4, mezcla: 0.25)]
        arp.enviar(a: eco, db: -4)
        arp.enviar(a: sala, db: -8)
        let tEntraArp = (Double(COMPAS_ARPEGIO) + 0.5) * compasS
        let tAbre = Double(COMPAS_BAJO) * compasS
        filtroArp.corte.rampa(tEntraArp, tAbre + 2 * compasS, hasta: 2300, desde: 1100, curva: .exponencial)
        arp.volumen.rampa(tEntraArp, tEntraArp + compasS, hasta: VOL_ARP, desde: VOL_ARP - 10, curva: .suave)

        // Bajo sintetizado, redondo y con algo de armónicos.
        var ajBajo = AjustesBajo()
        ajBajo.armonico2 = 0.5
        ajBajo.armonico3 = 0.22
        ajBajo.ataque = 0.006
        ajBajo.caida = 0.25
        ajBajo.sostenido = 0.6
        ajBajo.liberacion = 0.1
        ajBajo.calidez = 0.7
        let graves = pieza.bus("graves", volumen: -4)
        graves.inserciones = [Saturacion(impulso: 1.3, mezcla: 0.5), Biquad(.pasoAlto, HP_GRAVES, q: 0.8),
                              Biquad(.pasoAlto, HP_GRAVES, q: 0.8)]
        // el primer golpe (bajo y bombo en el tiempo 0, sobre todo en las piezas cortas, que empiezan en la cadencia)
        // entra en 30 ms: los primeros 10 ms quedan bajo −60 dBFS
        graves.volumen.rampa(0, ENTRADA_GRAVES, hasta: -4, desde: -16)
        let bajo = pieza.pista("bajo", Bajo(ajBajo, polifonia: 3), volumen: -8, salida: graves)
        bajo.inserciones = [Biquad(.pasoBajo, 1100, q: 0.7)]

        // Caja de ritmos.
        let bateria = pieza.bus("batería", volumen: -2)
        bateria.inserciones = [Biquad(.pasoAlto, 40), Biquad(.pasoBajo, 6000, q: 0.7)]
        var ajBombo = AjustesBombo()
        ajBombo.tonoInicial = 120
        ajBombo.tonoFinal = 68
        ajBombo.decaimiento = 0.4
        ajBombo.golpe = 0.1
        let bombo = pieza.pista("bombo", Bombo(ajBombo), volumen: -6.5, salida: graves)
        var ajCaja = AjustesCaja.suave
        ajCaja.cuerpo = 190
        ajCaja.nivelCuerpo = 0.6
        ajCaja.centro = 1900
        ajCaja.q = 0.6
        ajCaja.decaimiento = 0.26
        ajCaja.pasoAlto = 300
        ajCaja.pasoBajo = 3800
        let caja = pieza.pista("caja", Caja(ajCaja), volumen: -8, pan: 0.03, salida: bateria)
        // la caja era la única fuente de las ventanas de agudos sobre 11 kHz (silenciada, bajaban de 600 a 45):
        // dos pasos bajos de 5 kHz las dejan en menos de 100 y no se oyen, porque la caja ya vive bajo 3,8 kHz
        caja.inserciones = [Biquad(.campana(-4), 2600, q: 0.8), Biquad(.pasoBajo, 5000, q: 0.7), Biquad(.pasoBajo, 5000, q: 0.7)]
        caja.enviar(a: salaCaja, db: -2)
        var ajCharles = AjustesCharles()
        ajCharles.corte = 6000
        ajCharles.brillo = 8000
        ajCharles.pasoBajo = 9000
        let charles = pieza.pista("charles", Charles(ajCharles), volumen: -26, pan: 0.2, salida: bateria)
        charles.inserciones = [Biquad(.pasoAlto, 500, q: 0.7)]

        pieza.master.inserciones = [
            Biquad(.pasoAlto, 36, q: 0.7), Biquad(.pasoAlto, 36, q: 0.7),
            Biquad(.campana(-1.5), 300, q: 0.7),
            Compresor(umbral: -22, relacion: 2, rodilla: 8, ataque: 0.03, liberacion: 0.3),
            Biquad(.pasoBajo, 9500, q: 0.6),
        ]
        pieza.master.ganancia = GANANCIA_MASTER

        // MARK: - Pad: un voicing por acorde, encadenados

        var previo: [Int]? = nil
        for s in plan.segmentos {
            let v = ConduccionDeVoces.voicing(s.acorde, notas: 4, sinRaiz: false, sinQuinta: false, previo: previo,
                                              registro: 53...74, aperturaMaxima: 14)
            previo = v
            let ini = seg(s.inicioPulso)
            let finNota = s.rol == .final ? max(ini + 0.5, fin - 0.8) : seg(s.finPulso) + 0.4
            var az = pieza.azar("pad", s.indice)
            for (k, n) in v.enumerated() {
                pad.nota(ini, Double(n), 0.5 * (1 + az.rango(-0.06, 0.06)), finNota - ini,
                         pan: (Double(k) / Double(max(1, v.count - 1)) - 0.5) * 0.3)
            }
        }
        // El corte del pad se abre en la entrada y se cierra en la cola.
        padInst.corte.rampa(0, 1.5 * compasS, hasta: 2200, desde: 900, curva: .exponencial)
        padInst.corte.rampa(golpe, fin, hasta: 800, curva: .exponencial)
        pad.volumen.rampa(max(golpe + 1, fin - 3.5), fin, hasta: pad.volumen.valor - 20, curva: .suave)

        // MARK: - Qué suena en cada compás (sale de la forma, nunca del largo)

        /// Entrada: solo el primer tramo de la forma, con los instrumentos que van entrando por compás.
        func enEntrada(_ c: CompasPlan) -> Bool { c.indiceSeccion == 0 && c.rol == .normal }
        /// Puente (C) en compases normales: sin caja ni charles, bombo solo en el 1, bajo sin saltos.
        func esPuente(_ c: CompasPlan) -> Bool { c.seccion.nombre.hasPrefix("C") && c.rol == .normal }
        /// El estribillo (B) suma charles en todas las corcheas y un bombo sincopado.
        func esEstribillo(_ c: CompasPlan) -> Bool { c.seccion.nombre.hasPrefix("B") && c.rol == .normal }
        /// Compases "llenos": todo salvo la entrada y el puente. La cadencia solo cierra a pleno si la pieza ya
        /// pasó la entrada: en una pieza corta cae en la sección 0, donde no hay compases llenos ni charles.
        func esLleno(_ c: CompasPlan) -> Bool { c.indiceSeccion > 0 && !esPuente(c) }

        // MARK: - Arpegio

        let humanoArp = Humanizador(desfase: 0.004, variacion: 0.1)
        let figuras: [[Int]] = [[0, 1, 2, 3, 2, 1, 2, 1], [0, 2, 1, 3, 2, 4, 3, 2], [0, 2, 3, 1, 4, 2, 3, 1]]
        func notasArp(_ a: Acorde) -> [Int] {
            let base = Nota.cercana(a.raiz, a: 57)
            let todas = a.notas(en: base...(base + 28))
            return Array(todas.prefix(5))
        }
        let pasoS = tiempo.duracion(pulsos: 0.25)
        /// Un compás de semicorcheas con el acorde que suena en cada paso. Cada sección trae su figura (por su
        /// variante); en los compases llenos la figura sube una octava al final del compás, y en el estribillo desde
        /// la mitad.
        func arpegiarCompas(_ c: CompasPlan, fuerza: Double, _ az: inout Azar) {
            let figura = figuras[(d.figura + c.seccion.variante) % figuras.count]
            let desde = esEstribillo(c) ? 8 : 12
            let sube = esLleno(c)
            // en el primer compás de la entrada el arpegio entra en el pulso 2 (el pad abre solo medio compás)
            let primero = enEntrada(c) && c.compasEnSeccion == 0 ? 8 : 0
            for k in primero..<16 {
                let pulso = Double(c.indice) * ppc + Double(k) / 4
                let s = plan.segmento(enPulso: pulso)
                let pool = notasArp(s.acorde)
                let idx = min(pool.count - 1, figura[k % figura.count])
                var nota = pool[idx]
                if sube && k >= desde && k % 4 >= 2 { nota += 12 }
                let acento = k % 4 == 0 ? 1.0 : (k % 4 == 2 ? 0.82 : 0.68)
                let (t, v) = humanoArp.aplicar(seg(pulso), 0.55 * acento * fuerza, &az)
                arp.nota(t, Double(nota), v, pasoS * 1.6)
            }
        }
        for c in plan.compases where c.indice < compasFinal {
            if enEntrada(c) && c.compasEnSeccion < COMPAS_ARPEGIO { continue }
            var az = pieza.azar("arpegio", c.indice)
            arpegiarCompas(c, fuerza: esPuente(c) ? 0.85 : 1, &az)
        }
        // cierre: el arpegio sigue sobre la tónica un compás y medio, cada vez más suave, y se pierde en el eco
        var afin = pieza.azar("arpegio-final")
        let nFinal = 24
        let figuraFinal = figuras[d.figura]
        for k in 0..<nFinal {
            let pulso = plan.golpeFinalPulso + Double(k) / 4
            let pool = notasArp(d.i)
            let nota = pool[min(pool.count - 1, figuraFinal[k % figuraFinal.count])]
            let caida = pow(1 - Double(k) / Double(nFinal), 1.3)
            let (t, v) = humanoArp.aplicar(seg(pulso), 0.5 * caida + 0.03, &afin)
            arp.nota(t, Double(nota), v, pasoS * 1.6)
        }
        // el eco se abre un poco al final para que las repeticiones sigan sonando cuando ya no hay notas
        ecoInst.realimentacion.rampa(golpe + 1.0, golpe + 3.0, hasta: 0.56)
        filtroArp.corte.rampa(golpe, fin, hasta: 1500, curva: .exponencial)

        // MARK: - Bajo y batería

        var ultimo: Int? = nil
        for c in plan.compases where c.indice < compasFinal {
            let b = c.indice
            let k = c.compasEnSeccion
            let entrada = enEntrada(c)
            let puente = esPuente(c)
            let lleno = esLleno(c)
            // la cadencia que cae dentro de la entrada sigue el mismo orden de entradas (no suma el cuerpo de golpe)
            let enPrimeraSeccion = c.indiceSeccion == 0
            let hayBajo = !enPrimeraSeccion || k >= COMPAS_BAJO
            let hayCaja = (!enPrimeraSeccion || k >= COMPAS_CAJA) && !puente
            let hayCharles = c.indiceSeccion > 0 && !puente
            if !hayBajo { continue }
            var ab = pieza.azar("bajo", b)
            var ad = pieza.azar("bateria", b)
            var ax = pieza.azar("synthwave-extra", b)
            let humanoB = Humanizador(desfase: 0.004, variacion: 0.08)
            for kk in 0..<8 {
                let pulso = Double(b) * ppc + Double(kk) / 2
                let s = plan.segmento(enPulso: pulso)
                let raiz = s.acorde.notaGrave(registro: 33...44, cercaDe: ultimo ?? 38)
                ultimo = raiz
                // octava en el "y" del 2 y del 4; en los compases llenos, también un salto antes del 3
                // (el puente toca solo la fundamental)
                var n = raiz
                if !puente && (kk == 3 || kk == 7) { n = raiz + 12 }
                if kk == 5 && lleno { n = raiz + 12 }
                let acento = (kk % 2 == 0 ? 0.78 : 0.6) * (puente ? 0.85 : 1)
                let (t, v) = humanoB.aplicar(seg(pulso), acento, &ab)
                bajo.nota(t, Double(n), v, tiempo.duracion(pulsos: 0.5) * 0.85)
            }
            for p in (puente ? [0.0] : [0.0, 2.0]) {
                let (t, v) = humanoB.aplicar(seg(Double(b) * ppc + p), 0.8, &ad)
                bombo.nota(t, 36, v, 0.1)
            }
            let fantasmaOk = c.indiceSeccion > 0 || k >= COMPAS_FANTASMA
            if fantasmaOk && !puente && !d.fantasma && b % 2 == 1 {
                let (t, v) = humanoB.aplicar(seg(Double(b) * ppc + 3.5), 0.55, &ad)
                bombo.nota(t, 36, v, 0.1)
            }
            if hayCaja {
                for p in [1.0, 3.0] {
                    let (t, v) = humanoB.aplicar(seg(Double(b) * ppc + p) + 0.004, 0.72, &ad)
                    caja.nota(t, 38, v, 0.1)
                }
                if d.fantasma && fantasmaOk && b % 2 == 1 {
                    let (t, v) = humanoB.aplicar(seg(Double(b) * ppc + 3.75), 0.3, &ad)
                    caja.nota(t, 38, v, 0.1)
                }
            }
            if hayCharles {
                for kk in 0..<8 where kk % 2 == 1 {
                    let (t, v) = humanoB.aplicar(seg(Double(b) * ppc + Double(kk) / 2), 0.35, &ad)
                    charles.nota(t, 42, v, 0.05)
                }
            }
            // estribillo: charles también en los tiempos, suave, y un bombo sincopado en el "y" del 2 (compases pares)
            if esEstribillo(c) {
                for kk in 0..<8 where kk % 2 == 0 && ax.prob(c.seccion.densidad) {
                    let (t, v) = humanoB.aplicar(seg(Double(b) * ppc + Double(kk) / 2), 0.2, &ax)
                    charles.nota(t, 42, v, 0.05)
                }
                if b % 2 == 0 && ax.prob(c.seccion.densidad) {
                    let (t, v) = humanoB.aplicar(seg(Double(b) * ppc + 1.5), 0.5, &ax)
                    bombo.nota(t, 36, v, 0.1)
                }
            }
            // relleno de caja en el último compás antes del cierre
            if b == compasFinal - 1 && hayCaja {
                for kk in 0..<4 {
                    let v = 0.4 + 0.12 * Double(kk)
                    caja.nota(seg(Double(b) * ppc + 3.0 + Double(kk) / 4) + 0.004, 38, min(1, v), 0.1)
                }
            }
        }
        // golpe final: bombo y bajo sobre la tónica, que se apagan solos
        let rFinal = d.i.notaGrave(registro: 33...44, cercaDe: ultimo ?? 38)
        bombo.nota(golpe, 36, 0.7, 0.1)
        bajo.nota(golpe, Double(rFinal), 0.7, 3.0)
        bajo.nota(golpe + seg(2.0), Double(rFinal + 12), 0.4, 1.2)
        bajo.volumen.rampa(golpe + 0.5, min(fin, golpe + 3.5), hasta: bajo.volumen.valor - 24, curva: .suave)

        func coma(_ x: Double) -> String { String(format: "%.0f", x) }
        plan.notas.append("Estilo Synthwave retro · \(d.ton.nombre) · \(coma(d.tiempo.bpm)) BPM · ciclo de A: i VI III VII, dos compases por acorde")
        plan.notas.append("Instrumentos sintetizados: pad de sierras, arpegio de cuerda pulsada con eco, bajo, bombo, caja y charles")
        plan.notas.append("Forma: entrada de 8 compases (arpegio en el pulso 2 del compás 0, bajo y bombo en el 1, caja en el 2), luego A, B y C de 8 compases que rotan con A' y C' al volver; B es el estribillo (VI VII i v) y C el puente (III VII iv v, sin caja ni charles); cada sección trae su figura de arpegio")
        plan.notas.append("Final: cadencia VI-VII y cierre en la tónica con un golpe de bombo y bajo que se apaga solo y el arpegio perdiéndose en el eco")
    }
}
