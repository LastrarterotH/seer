// Estilo "Lo-fi tranquilo" (lofi, versión 1): el estilo lofi-mixta de la prueba de concepto.
//
// La misma composición que el lo-fi sintetizado: Lofi.swift es idéntico (armonía, forma y patrones)
// y este archivo escribe las mismas notas, con el mismo azar, la misma cadencia y el mismo final.
// Cambia el sonido: los acordes los toca un Rhodes grabado (jRhodes3d), el bajo es un eléctrico
// grabado (Swagbass), la batería es una batería con escobillas grabada (Big Rusty Drums) y el adorno
// es un vibráfono grabado (VCSL). Siguen sintetizados el vinilo, el siseo, el wow, la saturación,
// el paso bajo del máster y la compresión. Las muestras se leen de la carpeta que llega en `muestras`.
//
// Era el main.swift de la prueba: `planear` hace solo lo que el plan necesita (sin muestras) y
// `armar`, todo lo demás. Las dos parten de las mismas decisiones globales: como todo el azar sale de
// `pieza.azar(clave, índices)`, partir el código no cambia un bit.

import Foundation

enum LofiTranquilo {
    /// Decisiones globales (las mismas de la versión sintetizada: dependen de la semilla).
    private struct Decisiones {
        let ton: Tonalidad
        let bpm: Double
        let swing: Double
        let tiempo: Tiempo
        let h: ArmoniaLofi
        let ciclos: CiclosLofi
        let forma: FormaLofi
        let arreglo: ArregloLofi
    }

    private static func decidir(semilla: UInt64) -> Decisiones {
        var global = Azar(semilla: semilla).derivar("global")
        let ton = Tonalidad(tonica: global.elegir([5, 3, 2, 8, 0]), escala: .mayor)   // Fa, Mi♭, Re, La♭, Do
        let bpm = global.rango(70, 78).rounded()
        let swing = (global.rango(0.58, 0.62) * 100).rounded() / 100
        let tiempo = Tiempo(bpm: bpm, swing: swing)
        let h = ArmoniaLofi(ton)
        let ciclos = CiclosLofi(h, semilla: semilla)
        let forma = FormaLofi(semilla: semilla, ciclos: ciclos)
        let arreglo = ArregloLofi(semilla: semilla, forma: forma, h: h)
        return Decisiones(ton: ton, bpm: bpm, swing: swing, tiempo: tiempo, h: h, ciclos: ciclos, forma: forma,
                          arreglo: arreglo)
    }

    private static func planear(_ d: Decisiones, semilla: UInt64, segundos: Double) throws -> Plan {
        // Cola mínima de 3 s: el acorde final tiene al menos 1,5 s para apagarse solo antes del fundido.
        let reglas = ReglasDeFinal(cadencia: [AcordeEnCiclo(d.h.ii, 2), AcordeEnCiclo(d.h.V13s, 2)],
                                   acordeFinal: d.ciclos.final, colaMinima: 3.0, granularidad: 4, fundido: 1.5)
        return try Planificador.planear(semilla: semilla, segundos: segundos, tiempo: d.tiempo, final: reglas,
                                        tonalidad: d.ton) { i, _, _ in d.forma.seccion(i).paraPlanificador }
    }

    /// Solo el plan de forma: no carga muestras ni crea pistas.
    static func planear(semilla: UInt64, segundos: Double) throws -> Plan {
        try planear(decidir(semilla: semilla), semilla: semilla, segundos: segundos)
    }

    /// Arma la pieza entera (plan, mezcla y notas) con las muestras de `muestras/<instrumento>`.
    static func armar(_ pieza: Pieza, muestras: URL) throws {
        pieza.nombre = "Lo-fi tranquilo (mixta)"
        let d = decidir(semilla: pieza.semilla)
        let ton = d.ton, bpm = d.bpm, swing = d.swing, tiempo = d.tiempo
        let h = d.h, ciclos = d.ciclos, forma = d.forma, arreglo = d.arreglo
        let plan = try planear(d, semilla: pieza.semilla, segundos: pieza.segundos)
        pieza.plan = plan

        // MARK: - Mezcla

        let compasS = tiempo.segundosPorCompas

        let reverb = pieza.retorno("reverb", ReverbPlaca(decaimiento: 2.0, predelay: 0.018, amortiguacion: 4200,
                                                         anchoDeBanda: 7000, pasoAltoEntrada: 280, tamano: 0.85,
                                                         modulacion: 8, frecuenciaModulacion: 0.6, ancho: 1.0),
                                   volumen: -3)
        let eco = pieza.retorno("eco", DelayPingPong(tiempo: tiempo.duracion(pulsos: 0.75), realimentacion: 0.3,
                                                     pasoBajo: 2800, pasoAlto: 400, ancho: 0.8), volumen: -4)
        eco.enviar(a: reverb, db: -10)

        /// Instrumento grabado de la carpeta de muestras (si falla, lanza `ErrorMusica.muestras`). Las cuatro
        /// cargas de la batería comparten las zonas en el banco de la pieza.
        func cargar(_ nombre: String, _ aj: AjustesMuestreador) throws -> Muestreador {
            try Muestreador.cargar(muestras.appendingPathComponent(nombre).path, aj, banco: pieza.banco)
        }

        // Rhodes: el mismo wow de cinta, la misma calidez y el mismo autopan del piano FM (0,22 a tres ciclos
        // por pulso, con la misma fase, y graves a la izquierda y agudos a la derecha con 0,55). El paso bajo
        // se abre en la intro igual que antes.
        let filtroPiano = FiltroSVF(.pasoBajo, corte: CORTE_INICIAL_RHODES, resonancia: 0.62, polos: 4)
        filtroPiano.corte.rampa(0.1, compasS * Double(FormaLofi.compasesIntro) - 0.1, hasta: CORTE_RHODES,
                                desde: CORTE_INICIAL_RHODES,
                                curva: .exponencial)
        var ajRhodes = AjustesMuestreador()
        ajRhodes.ganancia = GANANCIA_RHODES
        ajRhodes.rangoVelocidad = RANGO_RHODES
        ajRhodes.liberacion = LIBERACION_RHODES
        ajRhodes.autopan = AUTOPAN_RHODES
        ajRhodes.frecuenciaAutopan = bpm / 60 * 3
        ajRhodes.faseLFO = 0.75          // fase del LFO de paneo = la del Tremolo del piano FM (seno desde el cuadro 0)
        ajRhodes.panPorAltura = 0.55
        let piano = try pieza.pista("rhodes", cargar("rhodes", ajRhodes), volumen: VOL_RHODES)
        piano.inserciones = [
            WowFlutter(wow: 5, frecuenciaWow: 0.45, flutter: 0.7, frecuenciaFlutter: 6.5, deriva: 0.6, semilla: pieza.semilla),
            Saturacion(impulso: SAT_RHODES, mezcla: 0.5),
            Biquad(.pasoAlto, 110, q: 0.6),
            Biquad(.campana(BARRO_RHODES), FREC_BARRO_RHODES, q: 0.8),
            Biquad(.campana(PRESENCIA_RHODES), FREC_PRESENCIA_RHODES, q: 0.8),
            Biquad(.campana(BRILLO_RHODES), FREC_BRILLO_RHODES, q: 0.7),
            filtroPiano,
            Chorus(retardo: 0.011, profundidad: 0.0022, frecuencia: 0.37, mezcla: 0.3),
        ]
        piano.enviar(a: reverb, db: -7)
        piano.enviar(a: eco, db: -26)

        /// Ganancia extra (dB) antes de las saturaciones del bajo y de la batería: entran calientes, así la
        /// saturación redondea los picos de la pulsación, del bombo y de la escobilla como una cinta, y el fader
        /// del bus la descuenta. Sin esto, el bombo y la pulsación del bajo coincidían en cada 1 y el limitador
        /// del máster trabajaba 6 dB.
        let caliente = 14.0
        /// El bajo y el bombo comparten un bus "graves" con su propia saturación: cuando coinciden en el 1, la
        /// suma se redondea ahí (como en una cinta) y no en el limitador. Entran `calienteGraves` dB más fuertes.
        let calienteGraves = 11.0
        let graves = pieza.bus("graves", volumen: -calienteGraves)
        graves.inserciones = [Saturacion(impulso: SAT_GRAVES, mezcla: 0.7), Biquad(.pasoAlto, 35)]

        // Bajo eléctrico con cuerdas planas (Swagbass). Muestras de 2 s: las notas se sueltan antes.
        var ajBajo = AjustesMuestreador()
        ajBajo.ganancia = -6 + caliente
        ajBajo.liberacion = LIBERACION_BAJO   // un dedo que apaga la cuerda, no un corte: también funde con la cola
        let bajo = try pieza.pista("bajo", cargar("bajo", ajBajo), volumen: VOL_BAJO - caliente + calienteGraves, salida: graves)
        bajo.inserciones = [Saturacion(impulso: SAT_BAJO, mezcla: 0.8), Biquad(.pasoAlto, 36, q: 0.7),
                            Biquad(.estanteBajo(GRAVE_BAJO), FREC_GRAVE_BAJO, q: 0.7), Biquad(.campana(BARRO_BAJO), FREC_BARRO_BAJO, q: 1.0)]
        // Cola del bajo (Cola.swift): sostiene las notas que duran más que la muestra (2 s), al ritmo de su
        // caída y con el nivel que la muestra traía (lo mide al final de las inserciones del bajo).
        let medidorBajo = MedidorNivel()
        bajo.inserciones.append(medidorBajo)
        let cola = pieza.pista("bajo-cola", ColaBajo(AjustesCola(entrada: ENTRADA_COLA, plena: PLENA_COLA, caida: CAIDA_COLA,
                                                                 ajuste: VOL_COLA), medidor: medidorBajo),
                               volumen: bajo.volumen.valor, salida: graves)
        /// Una nota del bajo: la muestra (hasta 1,85 s) y, si la nota dura más, su cola.
        func notaBajo(_ t: Double, _ nota: Int, _ v: Double, _ dur: Double) {
            bajo.nota(t, Double(nota), velBajo(v), durBajo(dur))
            if dur > PLENA_COLA { cola.nota(t, Double(nota), velBajo(v), dur) }
        }

        // Batería con escobillas: una pista por pieza (cada una con su nivel) en un bus con saturación y
        // paso bajo, como la sintetizada; el bombo va al bus de graves, junto al bajo.
        let bateria = pieza.bus("batería", volumen: -caliente)
        bateria.inserciones = [Saturacion(impulso: SAT_BATERIA, mezcla: 0.6), Biquad(.pasoBajo, LP_BATERIA, q: 0.6),
                               Biquad(.pasoAlto, 35)]
        bateria.enviar(a: reverb, db: -21)
        var ajGolpe = AjustesMuestreador()
        ajGolpe.unDisparo = true
        ajGolpe.ganancia = -6 + caliente
        let bombo = try pieza.pista("bombo", cargar("bateria", ajGolpe), volumen: VOL_BOMBO - caliente + calienteGraves,
                                salida: graves)
        // el bombo grabado trae mucho bajo 45 Hz (retumbe que no se oye en parlantes chicos y gasta margen)
        bombo.inserciones = (0..<Int(ETAPAS_HP_BOMBO)).map { _ in Biquad(.pasoAlto, HP_BOMBO, q: 0.7) }
        var ajCaja = ajGolpe
        ajCaja.rangoVelocidad = RANGO_CAJA
        let caja = try pieza.pista("caja", cargar("bateria", ajCaja), volumen: VOL_CAJA, pan: 0.04, salida: bateria)
        if HP_CAJA > 0 { caja.inserciones = [Biquad(.pasoAlto, HP_CAJA, q: 0.7)] }
        // barrido: la mano izquierda de las escobillas, un roce continuo. Entra suave (ataque de 0,12 s)
        // y se le baja la zona de las consonantes de la voz.
        var ajBarrido = ajGolpe
        ajBarrido.ataque = 0.12
        let barrido = try pieza.pista("barrido", cargar("bateria", ajBarrido), volumen: VOL_BARRIDO, pan: -0.06,
                                  salida: bateria)
        barrido.inserciones = [Biquad(.pasoAlto, 400, q: 0.7), Biquad(.campana(DIP_BARRIDO), 2400, q: 0.6)]
        var ajCharles = ajGolpe
        ajCharles.gruposDeCorte = [[42, 46]]
        ajCharles.rangoVelocidad = RANGO_CHARLES
        let charles = try pieza.pista("charles", cargar("bateria", ajCharles), volumen: VOL_CHARLES, pan: 0.22, salida: bateria)
        // los micrófonos de sala del charles traen cuerpo de toda la batería bajo 300 Hz: se limpia
        charles.inserciones = [Biquad(.pasoAlto, 320, q: 0.7), Biquad(.campana(DIP_CHARLES), 2200, q: 0.7)]

        // Vibráfono con mazas suaves, solo su capa suave. Con 24 dB de rango por velocidad, la velocidad
        // empareja el nivel de sus muestras (vienen desparejas entre notas vecinas).
        var ajVib = AjustesMuestreador()
        ajVib.ganancia = 0
        ajVib.rangoVelocidad = 24
        let vibMuestras = try cargar("vibrafono", ajVib)
        let vibrafono = pieza.pista("vibráfono", vibMuestras, volumen: VOL_VIB, pan: -0.3)
        vibrafono.inserciones = [Biquad(.pasoBajo, 6000)]
        vibrafono.enviar(a: reverb, db: -6)
        vibrafono.enviar(a: eco, db: -9)

        // Vinilo y siseo: los mismos de la versión sintetizada.
        // Se compensan con la diferencia de ganancia del máster, para que suenen igual de fuertes que allá.
        let compensaMaster = GANANCIA_MASTER - 11
        let vinilo = pieza.pista("vinilo", Vinilo(AjustesVinilo(crujidos: 6, chasquidos: 0, fondo: -32, brillo: 3800,
                                                                ancho: 0.7)), volumen: -18 - compensaMaster)
        vinilo.volumen.rampa(0, 1.5, hasta: -18 - compensaMaster, desde: -45 - compensaMaster)
        let siseo = pieza.pista("siseo", SiseoCinta(AjustesSiseo(pasoAlto: 1800, pasoBajo: 9000)),
                                volumen: -36 - compensaMaster)
        siseo.volumen.rampa(0, 2, hasta: -36 - compensaMaster, desde: -60 - compensaMaster)

        pieza.master.inserciones = [
            Biquad(.pasoAlto, 30, q: 0.7),
            Biquad(.campana(BARRO_MASTER), 280, q: 0.7),
            Compresor(umbral: -21, relacion: 2, rodilla: 8, ataque: 0.03, liberacion: 0.3),
            Saturacion(impulso: 1.25, mezcla: 0.5),
            Biquad(.pasoBajo, 9000, q: 0.6),
        ]
        pieza.master.ganancia = GANANCIA_MASTER   // fija para el estilo: calibrada con el render de 120 s

        // MARK: - Voicings del piano, encadenados de izquierda a derecha (sin raíz: la toca el bajo)

        var voicings: [[Int]] = []
        var previo: [Int]? = nil
        for s in plan.segmentos {
            let v = ConduccionDeVoces.voicing(s.acorde, notas: 4, sinRaiz: true, sinQuinta: false, previo: previo,
                                              registro: 52...74, aperturaMaxima: 16)
            voicings.append(v)
            previo = v
        }

        // MARK: - Traducción de los patrones a las muestras

        /// Velocidades: los patrones son los de la versión sintetizada; aquí se llevan a las capas de cada
        /// banco. Rhodes: capas 1 a 3 de jRhodes3d (las del "ladrido" no se prepararon). Bajo, bombo y caja
        /// caen casi siempre en el fundido entre sus dos capas, así que cada golpe tiene un timbre algo distinto.
        func velRhodes(_ v: Double) -> Double { min(1, ESCALA_VEL_RHODES * v) }
        func velBajo(_ v: Double) -> Double { 0.12 + 0.62 * v }
        func velBombo(_ v: Double) -> Double { 0.2 + 0.4 * v }
        func velCaja(_ v: Double) -> Double { 0.85 * v }
        /// Las muestras del bajo duran 2 s: la nota se suelta antes para que la apague la liberación.
        func durBajo(_ d: Double) -> Double { min(d, CORTE_BAJO) }
        /// Variación mínima de afinación por golpe (en semitonos), como un muestreador que no repite el golpe.
        func desvio(_ u: Double, _ cents: Double) -> Double { (u - 0.5) * 2 * cents / 100 }

        /// Nivel (dB RMS de los primeros 0,5 s) de la capa suave de una nota del vibráfono.
        func nivelCapaSuave(_ m: Muestreador, _ nota: Int) -> Double {
            guard nota >= 0 && nota < 128, let capa = m.mapa[nota].first, let zi = capa.zonas.first else { return -30 }
            let z = m.zonas[zi]
            let n = min(z.largo, Int(0.5 * z.frecuencia))
            if n <= 0 { return -30 }
            var s = 0.0
            for k in 0..<n { s += Double(z.l[k] * z.l[k] + z.r[k] * z.r[k]) }
            return 10 * log10(max(1e-12, s / Double(2 * n))) + linealADb(Double(z.ganancia))
        }
        /// Velocidad del vibráfono: siempre dentro de su capa suave (bajo 0,35, donde empieza el fundido con
        /// la fuerte, que suena 18 dB más), compensando el nivel de cada muestra y con la misma caída de la figura.
        func velVibrafono(_ nota: Int, _ v: Double) -> Double {
            let compensa = (-33.0 - nivelCapaSuave(vibMuestras, nota)) / ajVib.rangoVelocidad
            return min(0.33, max(0.02, 0.12 + compensa + (v - 0.36) * 0.5))
        }

        // MARK: - Ayudas

        let humanoPiano = Humanizador(desfase: 0.007, variacion: 0.10)
        let humanoBajo = Humanizador(desfase: 0.005, variacion: 0.08)
        let humanoBateria = Humanizador(desfase: 0.006, variacion: 0.12)
        /// Pequeños retrasos fijos: el piano y la caja tocan apenas detrás del pulso (sensación relajada).
        let retrasoPiano = 0.006, retrasoBajo = 0.003, retrasoCaja = 0.012, retrasoCharles = 0.012

        /// Un acorde del piano con un rasgueo suave (4 a 11 ms entre notas) y la voz de arriba algo más presente.
        func tocarAcorde(_ notas: [Int], _ t0: Double, _ dur: Double, _ vel: Double, _ az: inout Azar) {
            let (t, v) = humanoPiano.aplicar(t0 + retrasoPiano, vel, &az)
            let paso = az.rango(0.004, 0.011)
            let orden = az.prob(0.8) ? notas : Array(notas.reversed())
            let arriba = notas.max() ?? 0
            for (k, n) in orden.enumerated() {
                var vn = v * (1 + az.rango(-0.06, 0.06))
                if n == arriba { vn *= 1.06 }
                piano.nota(t + Double(k) * paso, Double(n), velRhodes(min(1, vn)), max(0.05, dur - Double(k) * paso))
            }
        }

        /// Raíz del bajo (respeta la inversión) cerca de la nota anterior, sin irse a los extremos.
        func notaDeBajo(_ a: Acorde, cerca: Int?) -> Int {
            let ref = cerca.map { ($0 * 2 + 42) / 3 } ?? 42
            return a.notaGrave(registro: 36...48, cercaDe: ref)
        }

        /// Barridos de un compás: uno por pulso, solapados (cada muestra dura 1,5 s), con el 2 y el 4 apenas
        /// más marcados. `pulsos` limita cuántos suenan (en una parada, solo los dos primeros).
        func barridos(compas b: Int, pulsos: Int, fuerza: Double, _ az: inout Azar) {
            for p in 0..<pulsos {
                let t = tiempo.segundos(compas: b, pulso: Double(p)) - 0.02 + az.rango(-0.008, 0.008)
                let v = (p % 2 == 1 ? 0.44 : 0.36) * fuerza * (1 + az.rango(-0.1, 0.1))
                barrido.nota(max(0, t), 40 + desvio(az.unidad(), 8), v, 1.5)
            }
        }

        // MARK: - Compases normales (idénticos en cualquier duración)

        var anteriorAnticipo = false
        var ultimoBajo: Int? = nil
        let ppc = Double(tiempo.pulsosPorCompas)

        for c in plan.compases where c.rol == .normal {
            let b = c.indice

            // piano
            let dp = arreglo.piano(compas: b, anteriorAnticipo: anteriorAnticipo)
            var ap = pieza.azar("piano-humano", b)
            for (ig, gp) in dp.golpes.enumerated() {
                var seg = plan.segmento(enPulso: Double(b) * ppc + gp.semi / 4)
                if gp.siguiente, let sig = plan.siguiente(a: seg) { seg = sig }
                let t0 = tiempo.segundos(compas: b, semicorchea: gp.semi)
                var dur = tiempo.duracion(pulsos: max(0.3, gp.largo - 0.4) / 4)
                // En la intro (solo Rhodes) el acorde se sostiene hasta el siguiente golpe del mismo compás,
                // o hasta el final del compás: sin batería ni bajo, el hueco entre acordes se oía como un corte.
                if b < FormaLofi.compasesIntro {
                    let siguienteSemi = ig + 1 < dp.golpes.count ? dp.golpes[ig + 1].semi : ppc * 4
                    dur = max(dur, tiempo.duracion(pulsos: (siguienteSemi - gp.semi) / 4) - 0.03)
                }
                tocarAcorde(voicings[seg.indice], t0, dur, gp.vel, &ap)
            }
            anteriorAnticipo = dp.anticipa

            // bajo
            var ab = pieza.azar("bajo-humano", b)
            for nb in arreglo.bajo(compas: b) {
                let seg = plan.segmento(enPulso: Double(b) * ppc + nb.semi / 4)
                let raiz = notaDeBajo(seg.acorde, cerca: ultimoBajo)
                var nota = raiz
                switch nb.funcion {
                case .raiz, .raizSegundo:
                    ultimoBajo = raiz
                case .quinta:
                    nota = raiz + 7 <= 50 ? raiz + 7 : raiz - 5
                case .octava:
                    nota = raiz + 12 <= 52 ? raiz + 12 : raiz
                case .aproximacion:
                    let sig = plan.siguiente(a: seg) ?? seg
                    let destino = notaDeBajo(sig.acorde, cerca: raiz)
                    nota = ab.elegir([destino - 1, destino - 2, destino + 2])
                }
                let (t, v) = humanoBajo.aplicar(tiempo.segundos(compas: b, semicorchea: nb.semi) + retrasoBajo, nb.vel, &ab)
                notaBajo(t, nota, v, tiempo.duracion(pulsos: nb.largo / 4))
            }

            // batería (mismos golpes y mismo azar que la sintetizada; el color del bombo y la caja, que las
            // muestras no usan, mueve unos cents la afinación de cada golpe)
            var ad = pieza.azar("bateria-humano", b)
            var at = pieza.azar("bateria-timbre", b)
            let golpes = arreglo.bateria(compas: b)
            for x in golpes {
                let t0 = tiempo.segundos(compas: b, semicorchea: x.semi)
                switch x.pieza {
                case 0:
                    let (t, v) = humanoBateria.aplicar(t0, x.vel, &ad)
                    bombo.nota(t, 36 + desvio(ad.unidad(), 5), velBombo(v), 0.1)
                case 1:
                    let (t, v) = humanoBateria.aplicar(t0 + retrasoCaja, x.vel, &ad)
                    caja.nota(t, 38 + desvio(ad.unidad(), 8), velCaja(v), 0.1)
                default:
                    // las corcheas a contratiempo del charles van apenas tarde: corcheas con algo de swing
                    let tarde = x.semi.truncatingRemainder(dividingBy: 4) == 2 ? retrasoCharles : 0
                    let (t, v) = humanoBateria.aplicar(t0 + tarde, x.vel, &ad)
                    let golpe = x.color > 0.3 ? 46.0 : 42.0      // el "abierto" de B es el charles abierto
                    charles.nota(t, golpe + desvio(at.unidad(), 6), v, 0.05)
                }
            }

            // barridos (nuevos: la otra mano de las escobillas), solo donde suena la batería
            if !golpes.isEmpty {
                let (i, k) = forma.ubicar(b)
                let s = forma.seccion(i)
                let parar = k == s.compases - 1 && s.parada
                let entrada = (i == 1 && k == 0) ? 0.75 : 1.0
                var az = pieza.azar("barrido", b)
                barridos(compas: b, pulsos: parar ? 2 : 4, fuerza: entrada, &az)
            }

            // vibráfono (solo en B, muy de vez en cuando)
            var av = pieza.azar("vibrafono-humano", b)
            for f in arreglo.vibrafono(compas: b) {
                let (t, v) = humanoPiano.aplicar(tiempo.segundos(compas: b, semicorchea: f.semi) + retrasoPiano, f.vel, &av)
                vibrafono.nota(t, Double(f.nota), velVibrafono(f.nota, v), f.largo, pan: av.rango(-0.15, 0.15))
            }
        }

        // MARK: - Cadencia y final (lo único que depende de la duración)

        var af = pieza.azar("final")
        let compasCadencia = plan.compasCadencia
        /// ¿Sonaba la batería antes de la cadencia? (en piezas muy cortas la cadencia llega en la intro)
        let habiaBateria = compasCadencia - 1 >= FormaLofi.compasesIntro

        var acordeCadencia = 0
        for (j, s) in plan.segmentos.enumerated() where s.rol == .cadencia {
            let t0 = tiempo.segundos(pulsos: s.inicioPulso)
            let dur = tiempo.duracion(pulsos: s.pulsos)
            // si el compás anterior anticipó el ii9, ya está sonando (sostenido hasta el pulso 3)
            let yaSuena = anteriorAnticipo && s.acorde == h.ii && j > 0 && plan.segmentos[j - 1].rol == .normal
            // la cadencia ya va bajando: 0,48 y luego 0,44, para llegar suave al acorde final
            let velCadencia = acordeCadencia == 0 ? 0.48 : 0.44
            acordeCadencia += 1
            if !yaSuena { tocarAcorde(voicings[s.indice], t0, dur - 0.04, velCadencia, &af) }
            let r = notaDeBajo(s.acorde, cerca: ultimoBajo)
            let (tb, vb) = humanoBajo.aplicar(t0 + retrasoBajo, 0.72, &af)
            notaBajo(tb, r, vb, dur * 0.96)
            ultimoBajo = r
        }

        var afb = pieza.azar("barrido-final")
        for c in plan.compases where c.rol == .cadencia && habiaBateria {
            let b = c.indice
            bombo.nota(tiempo.segundos(compas: b, semicorchea: 0), 36 + desvio(af.unidad(), 5), velBombo(0.62), 0.1)
            caja.nota(tiempo.segundos(compas: b, semicorchea: 4) + retrasoCaja, 38 + desvio(af.unidad(), 8), velCaja(0.46), 0.1)
            caja.nota(tiempo.segundos(compas: b, semicorchea: 12) + retrasoCaja, 38 + desvio(af.unidad(), 8), velCaja(0.34),
                      0.1)
            for n in 0..<8 {
                let v = (n % 2 == 0 ? 0.36 : 0.26) * (1 - 0.07 * Double(n))
                let (t, vh) = humanoBateria.aplicar(tiempo.segundos(compas: b, semicorchea: Double(n * 2)), v, &af)
                charles.nota(t, 42 + desvio(afb.unidad(), 6), vh, 0.05)
            }
            // los barridos acompañan la cadencia y se van apagando
            barridos(compas: b, pulsos: 4, fuerza: 0.8, &afb)
        }

        if let fin = plan.segmentos.last, fin.rol == .final {
            let tGolpe = tiempo.segundos(pulsos: fin.inicioPulso)
            let t = tGolpe + retrasoPiano
            let resto = plan.segundos - t
            // piano: Imaj9 o I6/9 arpegiado de abajo hacia arriba (50 ms entre notas), más suave que el
            // groove, con la tónica abajo (más suave aún, ya la toca el bajo) si cabe una quinta por debajo
            let v = voicings[fin.indice]
            var arpegio = v
            let bajoVoicing = v.min() ?? 60
            var raizPiano = Nota.cercana(ciclos.final.raiz, a: bajoVoicing - 9)
            while raizPiano > bajoVoicing - 7 { raizPiano -= 12 }
            let conRaiz = raizPiano >= 43
            if conRaiz { arpegio.insert(raizPiano, at: 0) }
            let paso = 0.05
            for (k, n) in arpegio.enumerated() {
                let vel = conRaiz && k == 0 ? 0.33 : 0.40 - 0.01 * Double(k)
                piano.nota(t + Double(k) * paso, Double(n), velRhodes(vel), resto)
            }
            // El acorde se apaga solo: el Rhodes grabado ya decae por sí mismo, y desde que suena la última
            // nota del arpegio la pista baja a ritmo constante (lineal en dB) para que el cierre llegue al
            // fundido ya apagado. El envío a la reverb es post-fader: la sala se apaga con el instrumento.
            let caePiano = t + Double(arpegio.count - 1) * paso + 0.2
            piano.volumen.rampa(caePiano, plan.segundos, hasta: piano.volumen.valor - CAIDA_RHODES * (plan.segundos - caePiano),
                                curva: .lineal)
            // bajo en la tónica (la muestra dura 2 s y se apaga sola)
            let r = ciclos.final.notaGrave(registro: 36...48, cercaDe: ultimoBajo ?? 42)
            let tBajo = tGolpe + retrasoBajo
            bajo.nota(tBajo, Double(r), velBajo(0.6), durBajo(plan.segundos - tBajo))
            let caeBajo = tBajo + 0.3
            bajo.volumen.rampa(caeBajo, plan.segundos, hasta: bajo.volumen.valor - 10 * (plan.segundos - caeBajo),
                               curva: .lineal)
            // la batería se despide con un bombo suave en el 1 del último compás
            if habiaBateria { bombo.nota(tGolpe, 36, velBombo(0.4), 0.1) }
        }

        // MARK: - Notas del plan

        plan.notas.append("Estilo Lo-fi tranquilo (mixta) · \(ton.nombre) · \(Int(bpm)) BPM · swing de semicorcheas \(swing)")
        plan.notas.append(contentsOf: ciclos.descripcion)
        func db(_ c: Canal) -> String { String(format: "%.1f", c.volumen.valor).replacingOccurrences(of: ".", with: ",") }
        plan.notas.append("Instrumentos grabados: Rhodes jRhodes3d (capas 1 a 3), bajo Swagbass, batería con escobillas Big Rusty Drums, vibráfono VCSL (mazas suaves, capa suave)")
        plan.notas.append("Mezcla (dB): rhodes \(db(piano)) con wow, autopan, saturación, chorus y paso bajo · bajo \(db(bajo)) · bombo \(db(bombo)) con el bajo en un bus de graves saturado · caja \(db(caja)), barrido \(db(barrido)) y charles \(db(charles)) en un bus con saturación y paso bajo de 8,5 kHz · vibráfono \(db(vibrafono)), solo en B · vinilo \(db(vinilo)), siseo \(db(siseo)) · reverb de placa de 2 s")
        plan.notas.append("Máster: paso alto de 30 Hz, compresor 2:1 de pegamento, saturación leve, paso bajo de 9 kHz, ganancia fija de \(String(format: "%.1f", pieza.master.ganancia).replacingOccurrences(of: ".", with: ",")) dB y limitador de -1,3 dBTP")
        plan.notas.append("Bajo: la muestra (2 s) se suelta a los \(String(format: "%.2f", CORTE_BAJO).replacingOccurrences(of: ".", with: ",")) s y una cola sintetizada (fundamental y armónicos 2 y 3) continúa las notas largas con el nivel que la muestra traía · intro: el rhodes sostiene cada acorde hasta el siguiente")
        plan.notas.append("Piano: una figura base por frase de 4 compases, con variaciones; anticipa solo hacia el ii9 (el mismo acorde con que empieza la cadencia)")
        plan.notas.append("Final: cadencia que ya baja (0,48 y 0,44), acorde final arpegiado más suave que el groove; el rhodes decae solo y además baja \(Int(CAIDA_RHODES)) dB/s, el bajo 10 dB/s; cola mínima de 3 s · vinilo sin chasquidos grandes")
    }
}
