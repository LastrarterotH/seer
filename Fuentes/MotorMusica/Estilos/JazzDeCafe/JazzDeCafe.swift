// Estilo "Jazz de café" (cafe, versión 1): un cuarteto de bossa nova suave, todo con muestras grabadas.
//
// Rhodes, vibráfono, bajo y una batería de escobillas (barrido en cada pulso, aro de bossa en la caja,
// pedal en el 2 y el 4, bombo leve). Sin swing: la bossa va recta, en dos.
// Forma: una entrada de 4 compases (escobillas y bajo, y el Rhodes desde el compás 2) y secciones de 8
// compases que rotan A, B y C (con A' y C' al volver). A es el ciclo Gm9 | C13 | Fmaj9 | D7(♭9) (en Fa);
// B pasa por el IV y el iii; C baja por el II9. El vibráfono entra con la primera A (compás 4).
// Las decisiones por semilla son el tempo y la tonalidad; cada sección trae su densidad y su variante
// (aro, comping del Rhodes y dibujo del bajo). La semilla 1 es la referencia: 132 BPM y Fa mayor.
// Final: cadencia ii-V, cierre en la tónica con maj9 y un último golpe de escobilla que se apaga solo.

import Foundation

enum JazzDeCafe {
    /// La semilla de referencia conserva el tempo y la tonalidad del primer diseño.
    private static let SEMILLA_REFERENCIA: UInt64 = 1
    private static let BPM_REFERENCIA = 132.0
    private static let TONICA_REFERENCIA = 5
    /// Tempo de las demás semillas (BPM enteros, alrededor de la referencia).
    private static let TEMPO_MIN = 120, TEMPO_MAX = 138
    /// Tónicas posibles: Fa, Si♭, Do, Mi♭ y Sol.
    private static let TONICAS = [5, 10, 0, 3, 7]
    /// Densidad de cada tipo de sección y cuánto se mueve por semilla.
    private static let DENSIDAD_A = 0.75, DENSIDAD_B = 0.85, DENSIDAD_C = 0.65, MOVIMIENTO_DENSIDAD = 0.1
    /// La primera A conserva la densidad del primer diseño (vibráfono con probabilidad 0,8).
    private static let DENSIDAD_PRIMERA_A = 0.8
    private static let COMPASES_SECCION = 8
    /// La entrada dura un ciclo de A: se arma pronto para que el cuerpo llegue antes en las piezas cortas.
    private static let COMPASES_ENTRADA = 4
    /// Compás (dentro de la entrada) donde entra el Rhodes.
    private static let COMPAS_RHODES = 2
    /// Primera A (compás donde empieza, tras la entrada): el vibráfono entra aquí siempre.
    private static let COMPAS_PRIMERA_A = COMPASES_ENTRADA
    /// Densidad desde la que el vibráfono también asoma en el tercer compás de cada ciclo.
    private static let UMBRAL_VIBRA_TERCERO = 0.85
    /// Ganancia del máster bajo la del lo-fi (dB). Con 1,6 las semillas más graves quedaban bajo −17,5 LUFS.
    private static let AJUSTE_MASTER = 0.6
    /// Paso bajo del bajo (Hz): los saltos del bajo aparecían en las notas graves con la velocidad cerca del
    /// cambio de capa; cortar el agudo los quitó. La causa (el chasquido de la pulsación en esa capa del
    /// muestreador) es la hipótesis más probable y no se comprobó.
    private static let LP_BAJO = 1800.0
    /// Segundos que tarda el bus de graves en llegar a su nivel al empezar la pieza.
    private static let ENTRADA_GRAVES = 0.03

    private struct Decisiones {
        let ton: Tonalidad
        let bpm: Double
        let tiempo: Tiempo
        let ii, V, I, VI: Acorde
        /// Clases de altura del voicing del D7(b9) (sin raíz): ese tipo de acorde no existe en la teoría del motor.
        let clasesVI: [Int]
        let cicloA: [AcordeEnCiclo], cicloB: [AcordeEnCiclo], cicloC: [AcordeEnCiclo]
    }

    private static func decidir(semilla: UInt64) -> Decisiones {
        // Decisiones nuevas de la 1.3: un azar aparte. Se sortean siempre y la referencia las pisa con sus valores.
        var global = Azar(semilla: semilla).derivar("global-1.3")
        var bpm = Double(global.entero(TEMPO_MIN, TEMPO_MAX))
        var tonica = global.elegir(TONICAS)
        if semilla == SEMILLA_REFERENCIA { bpm = BPM_REFERENCIA; tonica = TONICA_REFERENCIA }
        let ton = Tonalidad(tonica: tonica, escala: .mayor)
        let ii = ton.grado(2, .m9)
        let V = ton.grado(5, .dom13)
        let I = ton.grado(1, .maj9)
        let IV = ton.grado(4, .maj9)
        let iii = ton.grado(3, .m7)
        let II9 = Acorde(raiz: ton.raiz(grado: 2), tipo: .dom9, romano: "II9")
        let VI = Acorde(raiz: ton.raiz(grado: 6), tipo: .dom7, romano: "VI7(♭9)")
        let clasesVI = [Nota.clase(VI.raiz + 4), Nota.clase(VI.raiz + 10), Nota.clase(VI.raiz + 13), Nota.clase(VI.raiz + 7)]
        func ciclo(_ acordes: [Acorde]) -> [AcordeEnCiclo] { acordes.map { AcordeEnCiclo($0, 4) } }
        return Decisiones(ton: ton, bpm: bpm, tiempo: Tiempo(bpm: bpm), ii: ii, V: V, I: I, VI: VI, clasesVI: clasesVI,
                          cicloA: ciclo([ii, V, I, VI]),
                          cicloB: ciclo([IV, iii, VI, ii, V, I, IV, V]),
                          cicloC: ciclo([I, II9, ii, V, iii, VI, ii, V]))
    }

    /// Tipo de sección i: 0 es la entrada y de ahí rotan A, B y C. Nunca mira el largo.
    private static func seccion(_ i: Int, _ d: Decisiones, _ azar: inout Azar) -> Seccion {
        let sorteo = azar.rango(-MOVIMIENTO_DENSIDAD, MOVIMIENTO_DENSIDAD)
        if i == 0 {
            return Seccion(nombre: "Entrada", compases: COMPASES_ENTRADA, ciclo: d.cicloA, densidad: 1, variante: 0,
                           esIntro: true)
        }
        let vuelta = (i - 1) / 3
        let primas = String(repeating: "'", count: min(2, vuelta))
        func dens(_ base: Double) -> Double { min(1, max(0.4, base + sorteo)) }
        switch (i - 1) % 3 {
        case 0:
            return Seccion(nombre: "A" + primas, compases: COMPASES_SECCION, ciclo: d.cicloA,
                           densidad: i == 1 ? DENSIDAD_PRIMERA_A : dens(DENSIDAD_A), variante: vuelta % 2 == 0 ? 0 : 2)
        case 1:
            return Seccion(nombre: "B" + primas, compases: COMPASES_SECCION, ciclo: d.cicloB, densidad: dens(DENSIDAD_B),
                           variante: 1)
        default:
            return Seccion(nombre: "C" + primas, compases: COMPASES_SECCION, ciclo: d.cicloC, densidad: dens(DENSIDAD_C),
                           variante: vuelta % 2 == 0 ? 2 : 1)
        }
    }

    private static func planear(_ d: Decisiones, semilla: UInt64, segundos: Double) throws -> Plan {
        let reglas = ReglasDeFinal(cadencia: [AcordeEnCiclo(d.ii, 4), AcordeEnCiclo(d.V, 4)], acordeFinal: d.I,
                                   colaMinima: 3.0, granularidad: 4, fundido: 1.5)
        return try Planificador.planear(semilla: semilla, segundos: segundos, tiempo: d.tiempo, final: reglas,
                                        tonalidad: d.ton) { i, _, azar in seccion(i, d, &azar) }
    }

    static func planear(semilla: UInt64, segundos: Double) throws -> Plan {
        try planear(decidir(semilla: semilla), semilla: semilla, segundos: segundos)
    }

    static func armar(_ pieza: Pieza, muestras: URL) throws {
        pieza.nombre = "Jazz de café (bossa suave)"
        let d = decidir(semilla: pieza.semilla)
        let tiempo = d.tiempo
        let plan = try planear(d, semilla: pieza.semilla, segundos: pieza.segundos)
        pieza.plan = plan
        let ppc = Double(tiempo.pulsosPorCompas)

        // MARK: - Mezcla

        let reverb = pieza.retorno("reverb", ReverbPlaca(decaimiento: 1.6, predelay: 0.014, amortiguacion: 4000,
                                                         anchoDeBanda: 6500, pasoAltoEntrada: 300, tamano: 0.75,
                                                         modulacion: 8, frecuenciaModulacion: 0.6, ancho: 1.0),
                                   volumen: -3)
        func cargar(_ nombre: String, _ aj: AjustesMuestreador) throws -> Muestreador {
            try Muestreador.cargar(muestras.appendingPathComponent(nombre).path, aj, banco: pieza.banco)
        }

        // Rhodes: más suave y menos brillante que el del lo-fi, con la banda de la voz recortada.
        var ajRhodes = AjustesMuestreador()
        ajRhodes.ganancia = GANANCIA_RHODES
        ajRhodes.rangoVelocidad = RANGO_RHODES
        ajRhodes.liberacion = 0.35
        ajRhodes.autopan = 0.12
        ajRhodes.frecuenciaAutopan = 0.5
        ajRhodes.panPorAltura = 0.4
        let piano = try pieza.pista("rhodes", cargar("rhodes", ajRhodes), volumen: VOL_RHODES - 1.5)
        piano.inserciones = [
            WowFlutter(wow: 3, frecuenciaWow: 0.4, flutter: 0.4, frecuenciaFlutter: 6.0, deriva: 0.5, semilla: pieza.semilla),
            Saturacion(impulso: 1.6, mezcla: 0.4),
            Biquad(.pasoAlto, 140, q: 0.6),
            Biquad(.campana(-5), 300, q: 0.8),
            Biquad(.campana(3), 800, q: 0.8),
            Biquad(.campana(-4), 2400, q: 0.7),
            Biquad(.pasoBajo, 5200, q: 0.6),
        ]
        piano.enviar(a: reverb, db: -9)

        let caliente = 14.0
        let calienteGraves = 11.0
        let graves = pieza.bus("graves", volumen: -calienteGraves)
        graves.inserciones = [Saturacion(impulso: SAT_GRAVES, mezcla: 0.7), Biquad(.pasoAlto, 35)]
        // el primer golpe (bajo y bombo juntos en el 1) entra en 30 ms: los primeros 10 ms quedan bajo −60 dBFS
        graves.volumen.rampa(0, ENTRADA_GRAVES, hasta: -calienteGraves, desde: -calienteGraves - 12)

        var ajBajo = AjustesMuestreador()
        ajBajo.ganancia = -6 + caliente
        ajBajo.liberacion = LIBERACION_BAJO
        let bajo = try pieza.pista("bajo", cargar("bajo", ajBajo), volumen: VOL_BAJO - caliente + calienteGraves,
                                   salida: graves)
        bajo.inserciones = [Saturacion(impulso: SAT_BAJO, mezcla: 0.8), Biquad(.pasoAlto, 36, q: 0.7),
                            Biquad(.estanteBajo(GRAVE_BAJO), FREC_GRAVE_BAJO, q: 0.7),
                            Biquad(.campana(BARRO_BAJO), FREC_BARRO_BAJO, q: 1.0),
                            Biquad(.pasoBajo, LP_BAJO, q: 0.7)]

        let bateria = pieza.bus("batería", volumen: -caliente)
        bateria.inserciones = [Saturacion(impulso: SAT_BATERIA, mezcla: 0.6), Biquad(.pasoBajo, LP_BATERIA, q: 0.6),
                               Biquad(.pasoAlto, 35)]
        bateria.enviar(a: reverb, db: -22)
        var ajGolpe = AjustesMuestreador()
        ajGolpe.unDisparo = true
        ajGolpe.ganancia = -6 + caliente
        let bombo = try pieza.pista("bombo", cargar("bateria", ajGolpe),
                                    volumen: VOL_BOMBO - caliente + calienteGraves - 2, salida: graves)
        bombo.inserciones = (0..<Int(ETAPAS_HP_BOMBO)).map { _ in Biquad(.pasoAlto, HP_BOMBO, q: 0.7) }
        var ajCaja = ajGolpe
        ajCaja.rangoVelocidad = RANGO_CAJA
        // el aro de bossa: la caja muy suave, sin cuerpo grave
        let caja = try pieza.pista("aro", cargar("bateria", ajCaja), volumen: VOL_CAJA - 2, pan: 0.06, salida: bateria)
        caja.inserciones = [Biquad(.pasoAlto, 220, q: 0.7), Biquad(.campana(-5), 2400, q: 0.7)]
        var ajBarrido = ajGolpe
        ajBarrido.ataque = 0.12
        let barrido = try pieza.pista("barrido", cargar("bateria", ajBarrido), volumen: VOL_BARRIDO + 1.5, pan: -0.06,
                                      salida: bateria)
        barrido.inserciones = [Biquad(.pasoAlto, 400, q: 0.7), Biquad(.pasoBajo, 6000, q: 0.7), Biquad(.campana(DIP_BARRIDO), 2400, q: 0.6)]
        var ajPedal = ajGolpe
        ajPedal.rangoVelocidad = RANGO_CHARLES
        let pedal = try pieza.pista("pedal", cargar("bateria", ajPedal), volumen: VOL_CHARLES - 2, pan: 0.2,
                                    salida: bateria)
        pedal.inserciones = [Biquad(.pasoAlto, 320, q: 0.7), Biquad(.pasoBajo, 5500, q: 0.7), Biquad(.campana(DIP_CHARLES), 2200, q: 0.7)]

        var ajVib = AjustesMuestreador()
        ajVib.ganancia = 0
        ajVib.rangoVelocidad = 24
        let vibMuestras = try cargar("vibrafono", ajVib)
        let vibrafono = pieza.pista("vibráfono", vibMuestras, volumen: VOL_VIB - 1, pan: -0.25)
        vibrafono.inserciones = [Biquad(.pasoBajo, 5000), Biquad(.campana(-3), 2400, q: 0.7)]
        vibrafono.enviar(a: reverb, db: -5)

        pieza.master.inserciones = [
            Biquad(.pasoAlto, 30, q: 0.7),
            Compresor(umbral: -21, relacion: 2, rodilla: 8, ataque: 0.03, liberacion: 0.3),
            Saturacion(impulso: 1.2, mezcla: 0.4),
            Biquad(.pasoBajo, 9000, q: 0.6),
        ]
        pieza.master.ganancia = GANANCIA_MASTER - AJUSTE_MASTER

        // MARK: - Ayudas

        func velRhodes(_ v: Double) -> Double { min(1, ESCALA_VEL_RHODES * v) }
        func velBajo(_ v: Double) -> Double { 0.12 + 0.62 * v }
        func velBombo(_ v: Double) -> Double { 0.2 + 0.4 * v }
        func velCaja(_ v: Double) -> Double { 0.85 * v }
        func nivelCapaSuave(_ m: Muestreador, _ nota: Int) -> Double {
            guard nota >= 0 && nota < 128, let capa = m.mapa[nota].first, let zi = capa.zonas.first else { return -30 }
            let z = m.zonas[zi]
            let n = min(z.largo, Int(0.5 * z.frecuencia))
            if n <= 0 { return -30 }
            var s = 0.0
            for k in 0..<n { s += Double(z.l[k] * z.l[k] + z.r[k] * z.r[k]) }
            return 10 * log10(max(1e-12, s / Double(2 * n))) + linealADb(Double(z.ganancia))
        }
        func velVibrafono(_ nota: Int, _ v: Double) -> Double {
            let compensa = (-33.0 - nivelCapaSuave(vibMuestras, nota)) / ajVib.rangoVelocidad
            return min(0.33, max(0.02, 0.12 + compensa + (v - 0.36) * 0.5))
        }
        func desvio(_ u: Double, _ cents: Double) -> Double { (u - 0.5) * 2 * cents / 100 }

        let humanoPiano = Humanizador(desfase: 0.007, variacion: 0.10)
        let humanoBajo = Humanizador(desfase: 0.005, variacion: 0.08)
        let humanoBateria = Humanizador(desfase: 0.006, variacion: 0.12)
        let retrasoPiano = 0.008, retrasoBajo = 0.004, retrasoAro = 0.010

        // Voicings sin raíz, encadenados (registro medio-grave del Rhodes).
        var voicings: [[Int]] = []
        var previo: [Int]? = nil
        for s in plan.segmentos {
            let clases = s.acorde == d.VI ? d.clasesVI : s.acorde.clases(maxNotas: 4, sinRaiz: true, sinQuinta: false)
            let v = ConduccionDeVoces.voicing(clases, previo: previo, registro: 53...70, aperturaMaxima: 14)
            voicings.append(v)
            previo = v
        }

        func tocarAcorde(_ notas: [Int], _ t0: Double, _ dur: Double, _ vel: Double, _ az: inout Azar) {
            let (t, v) = humanoPiano.aplicar(t0 + retrasoPiano, vel, &az)
            let paso = az.rango(0.004, 0.010)
            let arriba = notas.max() ?? 0
            for (k, n) in notas.enumerated() {
                var vn = v * (1 + az.rango(-0.06, 0.06))
                if n == arriba { vn *= 1.05 }
                piano.nota(t + Double(k) * paso, Double(n), velRhodes(min(1, vn)), max(0.05, dur - Double(k) * paso))
            }
        }

        func raizBajo(_ a: Acorde, cerca: Int?) -> Int { a.notaGrave(registro: 36...47, cercaDe: cerca ?? 41) }
        func quintaBajo(_ r: Int) -> Int { r + 7 <= 50 ? r + 7 : r - 5 }
        func pulsosDeSemis(_ s: Double) -> Double { s / 4 }

        // MARK: - Compases normales

        /// Acorde hacia el que el bajo anticipa en el 4-y de este compás, o nil si no anticipa. Sale de la forma y
        /// no de la cadencia, así el compás suena igual a cualquier largo: dentro de una sección es el acorde del
        /// compás siguiente; en el último compás de una sección, solo si la que viene empieza con el ii (la cadencia
        /// también empieza con el ii, y la nota es la misma en una pieza corta y en una larga).
        func acordeAnticipado(_ c: CompasPlan) -> Acorde? {
            let sec = c.seccion
            if c.compasEnSeccion + 1 < sec.compases { return sec.ciclo[(c.compasEnSeccion + 1) % sec.ciclo.count].acorde }
            // la entrada sigue como una C: la que viene es A; después de A, B; de B, C; de C, A
            let tipo = c.indiceSeccion == 0 ? 2 : (c.indiceSeccion - 1) % 3
            let primero = [d.cicloA, d.cicloB, d.cicloC][(tipo + 1) % 3][0].acorde
            return primero == d.ii ? primero : nil
        }

        var ultimoBajo: Int? = nil
        var anticipado = false     // el 1 de este compás ya lo tocó el bajo en el 4-y del anterior

        for c in plan.compases where c.rol == .normal {
            let b = c.indice
            let sec = c.seccion
            let k = c.compasEnSeccion
            let par = k % 2 == 0
            let variante = sec.variante

            // batería: barrido en cada pulso (el 2 y el 4 apenas más marcados) y otro más leve en cada contratiempo
            var ad = pieza.azar("cafe-bateria", b)
            for p in 0..<4 {
                let t = tiempo.segundos(compas: b, pulso: Double(p)) - 0.02 + ad.rango(-0.008, 0.008)
                let v = (p % 2 == 1 ? 0.42 : 0.34) * (b == 0 ? 0.8 : 1) * (1 + ad.rango(-0.1, 0.1))
                barrido.nota(max(0, t), 40 + desvio(ad.unidad(), 8), v, 1.5)
            }
            for p in 0..<4 {
                let t = tiempo.segundos(compas: b, pulso: Double(p) + 0.5) - 0.02 + ad.rango(-0.008, 0.008)
                barrido.nota(max(0, t), 40 + desvio(ad.unidad(), 8), 0.26 * (1 + ad.rango(-0.15, 0.15)), 1.2)
            }
            // aro de bossa (clave de dos compases): 1, 2y, 4 | 2, 3y; las variantes le suman un golpe suave
            var aro: [Double] = par ? [0, 6, 12] : [4, 10]
            if variante == 1 && !par { aro.append(14) }
            if variante == 2 && par { aro.append(9) }
            for s in aro {
                let (t, v) = humanoBateria.aplicar(tiempo.segundos(compas: b, semicorchea: s) + retrasoAro, 0.30, &ad)
                caja.nota(t, 38 + desvio(ad.unidad(), 8), velCaja(v), 0.1)
            }
            // pedal del charles en el 2 y el 4
            for p in [1.0, 3.0] {
                let (t, v) = humanoBateria.aplicar(tiempo.segundos(compas: b, pulso: p), 0.30, &ad)
                pedal.nota(t, 44 + desvio(ad.unidad(), 6), v, 0.05)
            }
            // bombo muy leve en el 1 y el 3
            for s in [0.0, 8.0] {
                let (t, v) = humanoBateria.aplicar(tiempo.segundos(compas: b, semicorchea: s), s == 0 ? 0.40 : 0.30, &ad)
                bombo.nota(t, 36 + desvio(ad.unidad(), 5), velBombo(v), 0.1)
            }

            // bajo: fundamental en el 1 y la anticipación del acorde que viene; en medio, según la variante
            var ab = pieza.azar("cafe-bajo", b)
            let seg = plan.segmento(enPulso: Double(b) * ppc)
            let raiz = raizBajo(seg.acorde, cerca: ultimoBajo)
            func nb(_ semi: Double, _ nota: Int, _ vel: Double, _ largo: Double) {
                let (t, v) = humanoBajo.aplicar(tiempo.segundos(compas: b, semicorchea: semi) + retrasoBajo, vel, &ab)
                bajo.nota(t, Double(nota), velBajo(v), tiempo.duracion(pulsos: pulsosDeSemis(largo)))
            }
            if !anticipado { nb(0, raiz, 0.80, 5.5) }
            switch variante {
            case 1:   // quinta en el 2 y la octava en el 3y
                nb(4, quintaBajo(raiz), 0.58, 5.5)
                nb(10, raiz + 12 <= 52 ? raiz + 12 : raiz, 0.56, 3.5)
            case 2:   // la fundamental se repite en el 2y y la quinta cae en el 3
                nb(6, raiz, 0.60, 3.5)
                nb(8, quintaBajo(raiz), 0.60, 5)
            default:
                nb(6, quintaBajo(raiz), 0.62, 5.5)
                nb(8, raiz, 0.60, 5)
            }
            ultimoBajo = raiz
            // Si la cadencia empieza a mitad de una sección, este compás anticipa el acorde de la forma y puede
            // chocar con el ii de la cadencia una semicorchea: se acepta. El 1 del compás siguiente solo se omite
            // cuando el acorde anticipado es el que de verdad suena.
            let sig = plan.segmento(enPulso: Double(b + 1) * ppc)
            let anticipo = acordeAnticipado(c)
            if let anticipo { nb(14, raizBajo(anticipo, cerca: raiz), 0.66, 3) }
            anticipado = anticipo != nil && anticipo == sig.acorde && sig.rol != .final

            // Rhodes: el ritmo sincopado de la bossa, apoyado en la clave; entra en el compás 2 de la entrada
            if c.indiceSeccion > 0 || k >= COMPAS_RHODES {
                var ap = pieza.azar("cafe-piano", b)
                let golpes: [(Double, Double, Double)]
                switch variante {
                case 1:
                    golpes = par ? [(0, 0.38, 6), (10, 0.34, 4)] : [(6, 0.36, 4), (12, 0.32, 3)]
                case 2:
                    golpes = par ? [(4, 0.36, 5), (12, 0.34, 3.5)] : [(0, 0.38, 5), (6, 0.34, 3), (10, 0.34, 4)]
                default:
                    golpes = par ? [(0, 0.40, 5), (6, 0.36, 3), (12, 0.34, 3.5)] : [(4, 0.38, 5), (10, 0.36, 5)]
                }
                for (s, v, largo) in golpes {
                    let sg = plan.segmento(enPulso: (Double(b) * ppc * 4 + s) / 4)
                    tocarAcorde(voicings[sg.indice], tiempo.segundos(compas: b, semicorchea: s),
                                tiempo.duracion(pulsos: pulsosDeSemis(largo)), v, &ap)
                }
            }

            // vibráfono: frases cortas y espaciadas en los dos primeros compases de cada ciclo, desde la primera A;
            // en las secciones densas también asoma en el tercero
            let faseVibra = k % 4
            let vibra = c.indiceSeccion > 0 && (faseVibra < 2 || (faseVibra == 2 && sec.densidad >= UMBRAL_VIBRA_TERCERO))
            if vibra {
                var av = pieza.azar("cafe-vibra", b)
                let prob = b == COMPAS_PRIMERA_A ? 1.0 : (faseVibra == 2 ? 0.5 * sec.densidad : sec.densidad)
                if av.prob(prob) {
                    let figuras: [[(Double, Double)]] = [
                        [(2, 3), (6, 2), (10, 6)],
                        [(4, 3), (7, 3), (12, 4)],
                        [(6, 4), (10, 6)],
                        [(3, 2), (6, 2), (8, 6)],
                    ]
                    let fig = av.elegir(figuras)
                    let candidatas = seg.acorde.notas(en: 60...76)
                    var nota = av.elegir(candidatas)
                    for (s, largo) in fig {
                        let (t, v) = humanoPiano.aplicar(tiempo.segundos(compas: b, semicorchea: s) + retrasoPiano, 0.36, &av)
                        vibrafono.nota(t, Double(nota), velVibrafono(nota, v), tiempo.duracion(pulsos: pulsosDeSemis(largo)),
                                       pan: av.rango(-0.15, 0.1))
                        let vecinas = candidatas.filter { $0 != nota && abs($0 - nota) <= 5 }
                        if !vecinas.isEmpty { nota = av.elegir(vecinas) }
                    }
                }
            }
        }

        // MARK: - Cadencia y final

        var af = pieza.azar("cafe-final")
        for s in plan.segmentos where s.rol == .cadencia {
            let t0 = tiempo.segundos(pulsos: s.inicioPulso)
            let r = raizBajo(s.acorde, cerca: ultimoBajo)
            // el primer acorde de la cadencia ya lo anticipó el bajo del compás anterior
            let yaSuena = anticipado && s.inicioPulso == plan.inicioCadenciaPulso
            if !yaSuena {
                let (tb, vb) = humanoBajo.aplicar(t0 + retrasoBajo, 0.60, &af)
                bajo.nota(tb, Double(r), velBajo(vb), tiempo.duracion(pulsos: 1.4))
            }
            let (tb2, vb2) = humanoBajo.aplicar(t0 + tiempo.duracion(pulsos: 1.5) + retrasoBajo, 0.58, &af)
            bajo.nota(tb2, Double(quintaBajo(r)), velBajo(vb2), tiempo.duracion(pulsos: 1.4))
            ultimoBajo = r
            // Rhodes: dos acordes, cada vez más suave
            tocarAcorde(voicings[s.indice], t0, tiempo.duracion(pulsos: 1.3), 0.26, &af)
            tocarAcorde(voicings[s.indice], t0 + tiempo.duracion(pulsos: 1.5), tiempo.duracion(pulsos: 1.3), 0.22, &af)
            tocarAcorde(voicings[s.indice], t0 + tiempo.duracion(pulsos: 3), tiempo.duracion(pulsos: 0.9), 0.20, &af)
            let (tb3, vb3) = humanoBajo.aplicar(t0 + tiempo.duracion(pulsos: 3) + retrasoBajo, 0.5, &af)
            bajo.nota(tb3, Double(r), velBajo(vb3), tiempo.duracion(pulsos: 0.9))
        }
        // escobillas de la cadencia: más leves y sin el bombo
        for c in plan.compases where c.rol == .cadencia {
            let b = c.indice
            var afb = pieza.azar("cafe-barrido-final", b)
            for p in 0..<4 {
                let t = tiempo.segundos(compas: b, pulso: Double(p)) - 0.02 + afb.rango(-0.008, 0.008)
                barrido.nota(max(0, t), 40 + desvio(afb.unidad(), 8), (p % 2 == 1 ? 0.34 : 0.28) * 0.85, 1.5)
            }
            for p in [1.0, 3.0] {
                let (t, v) = humanoBateria.aplicar(tiempo.segundos(compas: b, pulso: p), 0.24, &afb)
                pedal.nota(t, 44, v, 0.05)
            }
            // el bombo muy leve en el 1: sostiene el pulso y cubre el ataque del bajo
            let (tk, vk) = humanoBateria.aplicar(tiempo.segundos(compas: b, pulso: 0), 0.34, &afb)
            bombo.nota(tk, 36 + desvio(afb.unidad(), 5), velBombo(vk), 0.1)
        }

        if let fin = plan.segmentos.last, fin.rol == .final {
            let tGolpe = tiempo.segundos(pulsos: fin.inicioPulso)
            let t = tGolpe + retrasoPiano
            let resto = plan.segundos - t
            let v = voicings[fin.indice]
            var arpegio = v
            let bajoVoicing = v.min() ?? 60
            var raizPiano = Nota.cercana(d.I.raiz, a: bajoVoicing - 9)
            while raizPiano > bajoVoicing - 7 { raizPiano -= 12 }
            if raizPiano >= 43 { arpegio.insert(raizPiano, at: 0) }
            let paso = 0.06
            for (k, n) in arpegio.enumerated() {
                piano.nota(t + Double(k) * paso, Double(n), velRhodes(0.38 - 0.01 * Double(k)), resto)
            }
            let caePiano = t + Double(arpegio.count - 1) * paso + 0.2
            piano.volumen.rampa(caePiano, plan.segundos, hasta: piano.volumen.valor - CAIDA_RHODES * (plan.segundos - caePiano),
                                curva: .lineal)
            let r = raizBajo(d.I, cerca: ultimoBajo)
            let tBajo = tGolpe + retrasoBajo
            bajo.nota(tBajo, Double(r), velBajo(0.6), min(1.6, plan.segundos - tBajo))
            let caeBajo = tBajo + 0.3
            bajo.volumen.rampa(caeBajo, plan.segundos, hasta: bajo.volumen.valor - 10 * (plan.segundos - caeBajo),
                               curva: .lineal)
            // último golpe de escobilla (barrido y aro) y un bombo apenas
            barrido.nota(max(0, tGolpe - 0.02), 40, 0.40, 2.0)
            caja.nota(tGolpe + retrasoAro, 38, velCaja(0.3), 0.1)
            bombo.nota(tGolpe, 36, velBombo(0.3), 0.1)
            // una nota del vibráfono, la novena de la tónica, como adorno del cierre
            let nv = Nota.cercana(d.I.raiz + 2, a: 72)
            let tVib = tGolpe + 0.35
            vibrafono.nota(tVib, Double(nv), velVibrafono(nv, 0.34), min(2.5, plan.segundos - tVib), pan: -0.1)
        }

        func entero(_ x: Double) -> String { String(format: "%.0f", x) }
        plan.notas.append("Estilo Jazz de café (bossa suave) · \(d.ton.nombre) · \(entero(d.bpm)) BPM, en dos · ciclo de A: ii9 | V13 | Imaj9 | VI7(♭9)")
        plan.notas.append("Instrumentos grabados: Rhodes, bajo, batería con escobillas (barrido, aro de bossa, pedal y bombo leve), vibráfono")
        plan.notas.append("Forma: entrada de 4 compases (escobillas y bajo, Rhodes desde el compás 2), luego A, B y C de 8 compases que rotan con A' y C' al volver; el vibráfono entra con la primera A (compás 4); cada sección trae su variante de aro, comping y bajo")
        plan.notas.append("Final: cadencia ii-V y cierre en la tónica con maj9; el Rhodes, el bajo y el vibráfono se apagan solos antes del fundido, con un último golpe de escobilla")
    }
}
