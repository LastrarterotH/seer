// Estilo "Ambient luminoso" (ambient, versión 1): el estilo ambient-mixta de la prueba de concepto.
//
// La composición es la misma del ambient sintetizado (misma semilla, forma, acordes y final); cambia
// el sonido. Siguen sintetizados el pad ancho de sierras con un corte que respira, la capa de aire,
// el brillo una octava arriba de las secciones B, el zumbido grave en la tónica y la reverb.
// Las campanas FM pasan a un piano vertical grabado (Upright Piano KW, capa suave, registro agudo):
// las mismas figuras escasas que arpegian el acorde, por el mismo delay ping-pong (corchea con
// puntillo) hacia la misma reverb, como gotas de piano. Entra una capa nueva de cuerdas grabadas
// (VSCO 2 CE, sección de violín, viola y cello) que sostiene el acorde bajo el pad.
// Armonía mayor con color lidio sobre pedal de tónica: un acorde cada 2 compases (7 a 8 s).
// Final: IVmaj7 → Isus2 → Imaj9, con la figura 9-5-1 o 5-3-1 en el piano.
//
// Era el main.swift de la prueba: `planear` hace solo lo que el plan necesita (sin muestras) y
// `armar`, todo lo demás. Las dos parten de las mismas decisiones globales, y `armar` sigue usando el
// azar "global" donde lo dejaron (el pad y el zumbido): partir el código no cambia un bit.

import Foundation

enum AmbientLuminoso {
    static let PULSOS_ACORDE = 8.0   // un acorde cada 2 compases

    /// Decisiones globales (solo dependen de la semilla, nunca de la duración).
    private struct Decisiones {
        let ton: Tonalidad
        let tiempo: Tiempo
        let Imaj9: Acorde, Isus2: Acorde, IVmaj7: Acorde
        let cicloA: [AcordeEnCiclo], cicloB: [AcordeEnCiclo], cicloC: [AcordeEnCiclo]
        /// El azar "global" tal como queda tras estas decisiones: `armar` lo sigue usando.
        let azarGlobal: Azar
    }

    /// Tipo de sección. `variante`: 0 = A, 1 = B (registro alto y brillo), 2 = A', 3 = C.
    private struct TipoSeccion {
        let nombre: String
        let ciclo: [AcordeEnCiclo]
        let densidad: Double
        let variante: Int
    }

    private static func decidir(semilla: UInt64) -> Decisiones {
        var azarGlobal = Azar(semilla: semilla).derivar("global")
        let tonica = azarGlobal.elegirConPesos([(2, 1.0), (4, 1.0), (5, 1.0), (7, 1.0), (9, 0.8), (0, 0.8), (3, 0.7)])
        let ton = Tonalidad(tonica: tonica, escala: .mayor)
        let tiempo = Tiempo(bpm: azarGlobal.rango(60, 68).rounded())

        // Acordes: mayor con color lidio (II(add9) sobre la tónica e IVmaj7(♯11)).
        let Imaj9 = ton.grado(1, .maj9)
        let Imaj7 = ton.grado(1, .maj7)
        let Iadd9 = ton.grado(1, .add9)
        let Isus2 = ton.grado(1, .sus2)
        let IVmaj7s11 = ton.grado(4, .maj7s11)
        let IVmaj9 = ton.grado(4, .maj9)
        let IVadd9 = ton.grado(4, .add9)
        let IVmaj7 = ton.grado(4, .maj7)
        let viAdd9 = ton.grado(6, .madd9)
        let IIsobreI = ton.grado(2, .add9, sobreGrado: 1)

        func ciclo(_ acordes: [Acorde]) -> [AcordeEnCiclo] { acordes.map { AcordeEnCiclo($0, PULSOS_ACORDE) } }

        // Ciclos de 4 acordes (8 compases). Los "mayores" van en A y C; los "lidios" (con II/I) en B.
        let mayores: [[Acorde]] = [
            [Imaj9, IVmaj7s11, viAdd9, IVadd9],
            [Imaj9, IVmaj9, Isus2, IVmaj7s11],
            [Isus2, IVmaj7s11, Iadd9, IVmaj9],
        ]
        let lidios: [[Acorde]] = [
            [Iadd9, IIsobreI, Imaj7, IVmaj9],
            [Imaj9, IIsobreI, IVmaj7s11, IIsobreI],
        ]
        let indiceA = azarGlobal.entero(0, mayores.count - 1)
        var indiceC = azarGlobal.entero(0, mayores.count - 2)
        if indiceC >= indiceA { indiceC += 1 }
        let indiceB = azarGlobal.entero(0, lidios.count - 1)
        let cicloA = ciclo(mayores[indiceA]), cicloB = ciclo(lidios[indiceB]), cicloC = ciclo(mayores[indiceC])
        return Decisiones(ton: ton, tiempo: tiempo, Imaj9: Imaj9, Isus2: Isus2, IVmaj7: IVmaj7, cicloA: cicloA,
                          cicloB: cicloB, cicloC: cicloC, azarGlobal: azarGlobal)
    }

    /// La forma rota A → B → C (8 compases cada una): A' y C' vuelven con otro registro de campanas.
    private static func tipoSeccion(_ i: Int, _ d: Decisiones) -> TipoSeccion {
        let vuelta = i / 3
        let primas = String(repeating: "'", count: min(2, vuelta))
        let mas = min(0.1, 0.05 * Double(vuelta))
        switch i % 3 {
        case 0: return TipoSeccion(nombre: "A" + primas, ciclo: d.cicloA, densidad: 0.55 + mas,
                                   variante: vuelta % 2 == 0 ? 0 : 2)
        case 1: return TipoSeccion(nombre: "B" + primas, ciclo: d.cicloB, densidad: 0.75 + mas, variante: 1)
        default: return TipoSeccion(nombre: "C" + primas, ciclo: d.cicloC, densidad: 0.6 + mas, variante: 3)
        }
    }

    private static func planear(_ d: Decisiones, semilla: UInt64, segundos: Double) throws -> Plan {
        // La cola mínima crece con la pieza (el acorde final necesita tiempo para abrirse y apagarse),
        // pero solo mueve el golpe final: el comienzo no depende de ella.
        let colaMinima = min(7.0, max(4.0, 0.18 * segundos))
        let reglas = ReglasDeFinal(cadencia: [AcordeEnCiclo(d.IVmaj7, 4), AcordeEnCiclo(d.Isus2, 4)],
                                   acordeFinal: d.Imaj9, colaMinima: colaMinima, granularidad: 4, fundido: 1.5)
        return try Planificador.planear(semilla: semilla, segundos: segundos, tiempo: d.tiempo, final: reglas,
                                        tonalidad: d.ton) { i, _, azar in
            let tipo = tipoSeccion(i, d)
            let densidad = min(0.85, max(0.3, tipo.densidad + azar.rango(-0.08, 0.08)))
            return Seccion(nombre: tipo.nombre, compases: 8, ciclo: tipo.ciclo, densidad: densidad,
                           variante: tipo.variante, esIntro: i == 0)
        }
    }

    /// Solo el plan de forma: no carga muestras ni crea pistas.
    static func planear(semilla: UInt64, segundos: Double) throws -> Plan {
        try planear(decidir(semilla: semilla), semilla: semilla, segundos: segundos)
    }

    /// Arma la pieza entera (plan, mezcla y notas) con las muestras de `muestras/<instrumento>`.
    static func armar(_ pieza: Pieza, muestras: URL) throws {
        pieza.nombre = "Ambient luminoso (mixta)"
        let d = decidir(semilla: pieza.semilla)
        var azarGlobal = d.azarGlobal
        let ton = d.ton, tiempo = d.tiempo
        let cicloA = d.cicloA, cicloB = d.cicloB, cicloC = d.cicloC
        let duracionCompas = tiempo.segundosPorCompas

        /// Pulsos globales a segundos (pulso recto: este estilo no usa swing).
        func aSegundos(_ pulsos: Double) -> Double { tiempo.segundosRecto(pulsos: pulsos) }

        let plan = try planear(d, semilla: pieza.semilla, segundos: pieza.segundos)
        pieza.plan = plan
        let finPieza = plan.segundos
        let golpe = plan.golpeFinal
        let inicioCadencia = plan.inicioCadencia

        // MARK: - Mezcla

        // Pulido: amortiguación y ancho de banda algo más abiertos, para que la cola tenga brillo sin aspereza.
        let reverb = pieza.retorno("reverb", ReverbPlaca(decaimiento: 5.2, predelay: 0.032, amortiguacion: 5000,
                                                          anchoDeBanda: 9500, pasoAltoEntrada: 200, tamano: 1.25,
                                                          modulacion: 14, frecuenciaModulacion: 0.45), volumen: 0)
        let eco = pieza.retorno("delay", DelayPingPong(tiempo: tiempo.duracion(pulsos: 0.75), realimentacion: 0.42,
                                                       pasoBajo: 3200, pasoAlto: 380, ancho: 0.95), volumen: -5)
        eco.enviar(a: reverb, db: -3)

        var ajustesPad = AjustesPad()
        ajustesPad.sierras = 6
        ajustesPad.desafinacion = 11
        ajustesPad.ancho = 0.7
        ajustesPad.ataque = 2.2
        ajustesPad.liberacion = 5.5
        ajustesPad.corte = 2300
        ajustesPad.resonancia = 0.55
        ajustesPad.respiracion = 0.32
        ajustesPad.periodoRespiracion = azarGlobal.rango(17, 23)
        ajustesPad.deriva = 3
        let padInstrumento = Pad(ajustesPad, polifonia: 20)
        let pad = pieza.pista("pad", padInstrumento, volumen: -7)
        // Pulido: el cuerpo del pad concentraba la energía entre 500 Hz y 2,5 kHz, la zona de la voz.
        // Tres valles anchos (650 Hz, 1,3 kHz y 2,4 kHz) le hacen lugar a la voz; el brillo de arriba
        // ahora lo pone la capa "aire", sobre 4,5 kHz.
        pad.inserciones = [Biquad(.pasoAlto, 190, q: 0.6), Biquad(.campana(-3), 300, q: 0.9),
                           Biquad(.campana(-2.5), 650, q: 1.0), Biquad(.campana(-3), 1300, q: 1.0),
                           Biquad(.campana(-2.5), 2400, q: 0.9),
                           Chorus(retardo: 0.014, profundidad: 0.003, frecuencia: 0.21, mezcla: 0.25)]
        pad.enviar(a: reverb, db: -5)

        var ajustesBrillo = AjustesPad()
        ajustesBrillo.sierras = 4
        ajustesBrillo.desafinacion = 7
        ajustesBrillo.ancho = 1.0
        ajustesBrillo.ataque = 4.0
        ajustesBrillo.liberacion = 5.0
        ajustesBrillo.corte = 2800
        ajustesBrillo.resonancia = 0.5
        ajustesBrillo.respiracion = 0.3
        ajustesBrillo.periodoRespiracion = 13
        ajustesBrillo.deriva = 2
        let brilloInstrumento = Pad(ajustesBrillo, polifonia: 12)
        let brillo = pieza.pista("brillo", brilloInstrumento, volumen: -60)
        brillo.inserciones = [Biquad(.pasoAlto, 700, q: 0.6),
                              Chorus(retardo: 0.018, profundidad: 0.004, frecuencia: 0.13, mezcla: 0.35)]
        brillo.enviar(a: reverb, db: 0)

        // Pulido: "aire". El cuerpo del pad pasa por un paso bajo de 4 polos cerca de 2,5 kHz y la mezcla
        // quedaba casi vacía sobre 5 kHz (más oscura que el lo-fi). Esta capa toca las mismas notas que el
        // pad con sierras abiertas y un paso alto de 4 polos en 4,5 kHz: suma solo los armónicos de arriba,
        // que con la desafinación se vuelven un velo suave, y deja libre la zona de la voz (1 a 4 kHz).
        var ajustesAire = AjustesPad()
        ajustesAire.sierras = 5
        ajustesAire.desafinacion = 14
        ajustesAire.ancho = 1.0
        ajustesAire.ataque = 3.0
        ajustesAire.liberacion = 5.5
        ajustesAire.corte = 11000
        ajustesAire.resonancia = 0.5
        ajustesAire.respiracion = 0.35
        ajustesAire.periodoRespiracion = 29
        ajustesAire.deriva = 4
        let aireInstrumento = Pad(ajustesAire, polifonia: 20)
        // Mixta: +1 dB. El piano grabado es mucho más oscuro que las campanas FM (casi nada sobre 4 kHz) y
        // la mezcla perdía 1,3 dB en 4 a 8 kHz; con esto queda con la misma inclinación que la sintetizada.
        let VOLUMEN_AIRE = -24.5
        let aire = pieza.pista("aire", aireInstrumento, volumen: VOLUMEN_AIRE)
        aire.inserciones = [Biquad(.pasoAlto, 4500, q: 0.541), Biquad(.pasoAlto, 4500, q: 1.307)]
        aire.enviar(a: reverb, db: -6)

        // Pulido: el batido (0,4) y la respiración (0,45) hacían subir y bajar el grave unos 10 dB cada
        // 8 a 19 s. Con menos de los dos sigue respirando, pero sostiene el piso de la pieza.
        var ajustesZumbido = AjustesZumbido(periodo: azarGlobal.rango(16, 22))
        ajustesZumbido.respiracion = 0.28
        ajustesZumbido.nivelSegundo = 0.18
        let zumbido = pieza.pista("zumbido", Zumbido(ajustesZumbido), volumen: -17.5)
        zumbido.enviar(a: reverb, db: -20)

        // Mixta: las campanas FM pasan a piano grabado (Upright Piano KW, FreePats, CC0). Las mismas
        // figuras y los mismos envíos al delay y a la reverb que tenían las campanas.
        // - Siempre la capa fuerte del banco (pulido). La suave es muy oscura en el agudo (en La5, el 2.º
        //   armónico queda 34 dB bajo el 1.º; en la fuerte, 25) y en La5, Re♯6 y Fa♯6 dura menos (1,1 a
        //   1,5 s contra 1,2 a 2,4); fundir las dos capas cambiaba el color de nota a nota. La velocidad solo
        //   fija el nivel: ver `tocarPiano`.
        // - Ancho 0,3 (pulido): la grabación estéreo (Zoom H1) pone cada nota en otro lugar (Do5 suave
        //   11 dB a la derecha, Fa♯5 7 dB a la izquierda) y la imagen saltaba hasta 22 dB entre notas
        //   seguidas. Casi mono, cada nota queda donde la pone su paneo (±0,45), como las campanas.
        // - Microataque de 5 ms (como las campanas, 6 ms): redondea el primer golpe del martillo.
        // - Liberación de 1,4 s al soltar, como un pedal a medias; las notas agudas se apagan antes solas.
        // - Paso alto de 4 polos en 400 Hz: las notas agudas de este banco traen el golpe de la mecánica
        //   (en Fa♯6, entre 30 y 500 Hz suena más fuerte que la propia nota en los primeros 0,2 s).
        var ajustesPiano = AjustesMuestreador()
        ajustesPiano.fundidoCapas = 0            // sin fundido: la capa la decide la velocidad, siempre ≥ 0,76
        ajustesPiano.ataque = 0.005
        ajustesPiano.liberacion = 1.4
        ajustesPiano.ancho = 0.3
        let RANGO_PIANO = 52.0                   // dB por unidad de velocidad: dB = RANGO_PIANO · (v − 1)
        ajustesPiano.rangoVelocidad = RANGO_PIANO
        let pianoInstrumento = try Muestreador.cargar(muestras.appendingPathComponent("piano").path, ajustesPiano,
                                                       polifonia: 16, banco: pieza.banco)
        // Pulido: tan presente como lo estaban las campanas (picos de sonoridad 6 dB bajo el lecho), no más.
        let VOLUMEN_PIANO = -9.5
        let piano = pieza.pista("piano", pianoInstrumento, volumen: VOLUMEN_PIANO)
        piano.inserciones = [Biquad(.pasoAlto, 400, q: 0.541), Biquad(.pasoAlto, 400, q: 1.307)]
        piano.enviar(a: eco, db: -6)
        piano.enviar(a: reverb, db: -1)

        // Mixta: capa nueva de cuerdas grabadas (VSCO 2 CE, violín, viola y cello con vibrato, CC0).
        // Sostienen el acorde bajo el pad, entre Re3 y La4, con la voz de abajo (casi siempre Fa3) por
        // debajo del pad, cuyo paso alto está en 190 Hz: ahí dan la calidez. Entran con el segundo acorde,
        // con un arco lento (ataque de 1,8 s), unos 8,5 LU bajo el lecho, con un valle de 5 dB en 2,5 kHz y un
        // paso bajo en 5,5 kHz para dejarle a la voz la zona de 1 a 4 kHz.
        // Pulido: +3 dB. A −19 quedaban 8 a 15 dB bajo el lecho en todas sus bandas (en 315 Hz, la mejor,
        // 8 dB): casi tapadas. A −16 quedan 5 a 6 dB bajo el pad en 250 a 500 Hz y 9 dB o más bajo él en 1 a 4 kHz.
        var ajustesCuerdas = AjustesMuestreador()
        ajustesCuerdas.ataque = 1.8
        ajustesCuerdas.liberacion = 3.2
        ajustesCuerdas.rangoVelocidad = 8
        let cuerdasInstrumento = try Muestreador.cargar(muestras.appendingPathComponent("cuerdas").path, ajustesCuerdas,
                                                        polifonia: 24, banco: pieza.banco)
        let VOLUMEN_CUERDAS = -16.0
        let cuerdas = pieza.pista("cuerdas", cuerdasInstrumento, volumen: VOLUMEN_CUERDAS)
        cuerdas.inserciones = [Biquad(.pasoAlto, 100, q: 0.6), Biquad(.campana(-5), 2500, q: 0.6),
                               Biquad(.pasoBajo, 5500, q: 0.6)]
        cuerdas.enviar(a: reverb, db: -8)

        pieza.master.inserciones = [
            Biquad(.pasoAlto, 30),
            Biquad(.estanteAlto(2.5), 7000, q: 0.6),
            Compresor(umbral: -33, relacion: 1.6, rodilla: 10, ataque: 0.1, liberacion: 0.8),
        ]
        pieza.master.ganancia = 11.8   // calibrado para ~-16 LUFS en 120 s (pulido: -0,2 dB por el piano y las cuerdas más presentes)

        /// Lo que suena sostenido (para la tabla del final del plan).
        var sostenidas: [(pista: String, inicio: Double, fin: Double, tono: Int)] = []

        // MARK: - Pad y brillo: voicings encadenados de izquierda a derecha, notas comunes ligadas

        let finPad = max(golpe + 2.5, finPieza - 5.0)
        var bloquesPad: [Bloque] = []
        var bloquesBrillo: [Bloque] = []
        var previo: [Int]? = nil
        var voicingsPad: [[Int]] = []   // por segmento (mixta: las cuerdas evitan chocar con ellos)
        for s in plan.segmentos {
            let v = VoicingAmbient.abierto(s.acorde, voces: 5, registro: 55...84, centro: 68, previo: previo,
                                           pesoBajo: s.rol == .final ? 5 : 1)
            previo = v
            voicingsPad.append(v)
            let ini = aSegundos(s.inicioPulso)
            let fin = s.rol == .final ? max(ini + 0.5, finPad) : aSegundos(s.finPulso)
            bloquesPad.append(Bloque(inicio: ini, fin: fin, notas: v))
            if s.rol == .normal && plan.secciones[s.seccion].seccion.variante == 1 {
                var arriba = v.suffix(3).map { $0 + 12 }.filter { $0 <= 93 }
                if arriba.count < 2 { arriba = v.suffix(2).map { $0 + 12 } }
                bloquesBrillo.append(Bloque(inicio: ini, fin: fin, notas: arriba))
            }
        }
        let notasPad = ligar(bloquesPad, solape: 0.6)
        for nl in notasPad {
            var az = pieza.azar("pad", Int((nl.inicio * 1000).rounded()), nl.tono)
            let base = nl.posicion == 0 ? 0.42 : (nl.posicion == nl.voces - 1 ? 0.56 : 0.5)
            pad.nota(nl.inicio, Double(nl.tono), base * (1 + az.rango(-0.06, 0.06)), nl.fin - nl.inicio,
                     pan: az.rango(-0.15, 0.15))
            sostenidas.append(("pad", nl.inicio, nl.fin, nl.tono))
        }
        // El aire toca las mismas notas ligadas que el pad (otro azar: otras fases y otra desafinación).
        for nl in notasPad {
            var az = pieza.azar("aire", Int((nl.inicio * 1000).rounded()), nl.tono)
            aire.nota(nl.inicio, Double(nl.tono), 0.5 * (1 + az.rango(-0.06, 0.06)), nl.fin - nl.inicio,
                      pan: az.rango(-0.2, 0.2))
        }
        for nl in ligar(bloquesBrillo) {
            var az = pieza.azar("brillo", Int((nl.inicio * 1000).rounded()), nl.tono)
            brillo.nota(nl.inicio, Double(nl.tono), 0.5 * (1 + az.rango(-0.06, 0.06)), nl.fin - nl.inicio,
                        pan: az.rango(-0.3, 0.3))
            sostenidas.append(("brillo", nl.inicio, nl.fin, nl.tono))
        }

        // Corte del pad: se abre en la entrada, cambia despacio por sección y se cierra en la cola final.
        let cortes = [2300.0, 2900.0, 2500.0, 2700.0]
        padInstrumento.corte.rampa(0, 3 * duracionCompas, hasta: cortes[0], desde: 420, curva: .exponencial)
        for sp in plan.secciones where sp.indice > 0 && sp.compases > 0 {
            let t0 = Double(sp.compasInicio) * duracionCompas
            padInstrumento.corte.rampa(t0, t0 + 2 * duracionCompas, hasta: cortes[sp.seccion.variante], curva: .exponencial)
        }
        padInstrumento.corte.rampa(golpe, finPieza, hasta: 650, curva: .exponencial)

        // El aire se abre junto con el filtro del pad (3 compases) y en la cola final se retira antes que
        // el cuerpo, para que el acorde final se oscurezca mientras se apaga.
        aire.volumen.rampa(0, 3 * duracionCompas, hasta: VOLUMEN_AIRE, desde: VOLUMEN_AIRE - 24, curva: .suave)
        aire.volumen.rampa(golpe, finPieza, hasta: VOLUMEN_AIRE - 18, curva: .suave)

        // Brillo: crece en 4 compases al entrar una sección B y se va en sus últimos 4 (con el largo
        // nominal de la sección, así no depende de dónde cae la cadencia). En la cadencia se retira.
        let VOLUMEN_BRILLO = -12.0
        for sp in plan.secciones where sp.seccion.variante == 1 && sp.compases > 0 {
            let t0 = Double(sp.compasInicio) * duracionCompas
            let t1 = Double(sp.compasInicio + sp.seccion.compases) * duracionCompas
            brillo.volumen.rampa(t0, t0 + 4 * duracionCompas, hasta: VOLUMEN_BRILLO, desde: -40, curva: .suave)
            if t1 - 4 * duracionCompas < inicioCadencia {
                brillo.volumen.rampa(t1 - 4 * duracionCompas, t1, hasta: -40, curva: .suave)
            }
        }
        brillo.volumen.rampa(inicioCadencia, inicioCadencia + 4, hasta: -60, curva: .suave)

        // MARK: - Zumbido: pedal de tónica; en la cadencia baja al IV y vuelve a la tónica

        let tonicaGrave: Int = {
            var m = Nota.cercana(ton.tonica, a: 41)
            while m < 36 { m += 12 }
            while m > 47 { m -= 12 }
            return m
        }()
        let finZumbido = max(golpe + 2.0, finPieza - 4.5)
        var bloquesZumbido: [(inicio: Double, fin: Double, tono: Int)] = []
        if inicioCadencia > 0.01 { bloquesZumbido.append((0, inicioCadencia, tonicaGrave)) }
        for s in plan.segmentos where s.rol != .normal {
            let ini = aSegundos(s.inicioPulso)
            let fin = s.rol == .final ? max(ini + 0.5, finZumbido) : aSegundos(s.finPulso)
            let tono = s.acorde.raiz == ton.tonica ? tonicaGrave : tonicaGrave + 5
            if let u = bloquesZumbido.last, u.tono == tono, abs(u.fin - ini) < 1e-6 {
                bloquesZumbido[bloquesZumbido.count - 1].fin = fin
            } else {
                bloquesZumbido.append((ini, fin, tono))
            }
        }
        // Pulido: cada nota del pedal se suelta 1,2 s después de que entra la siguiente (que tarda 2 s en
        // abrirse). Sin ese solape, el grave hacía un hueco de unos 6 dB en cada cambio de la cadencia.
        let SOLAPE_ZUMBIDO = 1.2
        for (k, b) in bloquesZumbido.enumerated() {
            let fin = k < bloquesZumbido.count - 1 ? b.fin + SOLAPE_ZUMBIDO : b.fin
            zumbido.nota(b.inicio, Double(b.tono), 0.8, fin - b.inicio, color: b.inicio < 1 ? 0.6 : 0.2)
            sostenidas.append(("zumbido", b.inicio, fin, b.tono))
        }

        // MARK: - Cuerdas (mixta): el mismo acorde bajo el pad, con su propia conducción de voces

        // Tres voces en Re3 a La4, con la raíz o la quinta abajo, sin segundas ni novenas menores contra el
        // pad ni contra los parciales del zumbido (`VoicingAmbient.cuerdas`). El voicing se encadena desde el
        // primer acorde, así no depende de cuándo entran. Una nota común se liga a lo más por un cambio de
        // acorde (unos 15 s) y después se vuelve a tocar, como un cambio de arco: el bucle de las muestras
        // dura unos 4 s y así no se repite tantas veces. Al cambiar de acorde, la nota vieja se suelta 1,2 s
        // después de que entra la nueva (que tarda 1,8 s en llegar): el acorde pasa sin valle.
        let PRIMER_ACORDE_CUERDAS = 1
        let inicioCuerdas = plan.segmentos.count > PRIMER_ACORDE_CUERDAS
            ? aSegundos(plan.segmentos[PRIMER_ACORDE_CUERDAS].inicioPulso) : 0
        let finCuerdas = max(golpe + 2.0, finPad - 1.5)
        var bloquesCuerdas: [Bloque] = []
        var previoCuerdas: [Int]? = nil
        for (i, s) in plan.segmentos.enumerated() {
            let grave = s.rol == .normal || s.acorde.raiz == ton.tonica ? tonicaGrave : tonicaGrave + 5
            let parciales = [grave + 12, grave + 19, grave + 24]
            let v = VoicingAmbient.cuerdas(s.acorde, voces: 3, registro: 50...69, centro: 59, previo: previoCuerdas,
                                           contra: voicingsPad[i] + parciales)
            previoCuerdas = v
            if s.indice < PRIMER_ACORDE_CUERDAS { continue }
            let ini = aSegundos(s.inicioPulso)
            let fin = s.rol == .final ? max(ini + 0.5, finCuerdas) : aSegundos(s.finPulso)
            bloquesCuerdas.append(Bloque(inicio: ini, fin: fin, notas: v))
        }
        for nl in ligarConLimite(bloquesCuerdas, solape: 1.2, largoMaximo: 14.0) {
            var az = pieza.azar("cuerdas", Int((nl.inicio * 1000).rounded()), nl.tono)
            // la voz de abajo (más cello) un poco más presente; la de arriba (más violín), más suave
            let base = nl.posicion == 0 ? 0.56 : (nl.posicion == nl.voces - 1 ? 0.44 : 0.5)
            let lado = nl.posicion == 0 ? 0.15 : (nl.posicion == nl.voces - 1 ? -0.15 : 0.0)
            let velCuerda = base * (1 + az.rango(-0.05, 0.05))
            let panCuerda = lado + az.rango(-0.05, 0.05)
            cuerdas.nota(nl.inicio, Double(nl.tono), velCuerda, nl.fin - nl.inicio, pan: panCuerda)
            sostenidas.append(("cuerdas", nl.inicio, nl.fin, nl.tono))
        }
        // Entran en 2 compases sobre su propio ataque lento; en la cola final se retiran antes que el pad.
        cuerdas.volumen.rampa(inicioCuerdas, inicioCuerdas + 2 * duracionCompas, hasta: VOLUMEN_CUERDAS,
                              desde: VOLUMEN_CUERDAS - 12, curva: .suave)
        cuerdas.volumen.rampa(golpe, finPieza, hasta: VOLUMEN_CUERDAS - 8, curva: .suave)

        // MARK: - Piano (antes campanas): figuras escasas que arpegian el acorde

        // Las figuras, sus notas, sus tiempos y su azar ("campanas") son los de la versión sintetizada;
        // solo cambia el instrumento que las toca. Las duraciones son hasta que se suelta la tecla
        // (después, la liberación de 1,4 s).
        let DURACION_PIANO = 2.5
        let DURACION_PIANO_FINAL = 3.0

        /// Compensación por nota en dB (pulido), medida con la cadena de esta pista (capa fuerte, ancho 0,3,
        /// paso alto de 400 Hz) y ponderación K. Suma dos cosas:
        /// - Zona: las muestras de KW vienen normalizadas al pico, así que la sonoridad saltaba hasta 6,6 dB
        ///   entre zonas vecinas (zona de La5 −21,4 LUFS, zona de Do6 −28,0). Esto las deja parejas (−24).
        /// - Máscara: el pad concentra su energía entre Re5 y Fa♯5 (banda de 635 Hz, 5 dB sobre la de 800).
        ///   Ahí la nota se tapaba; sube 3 a 3,5 dB para asomar como las demás.
        func compensacionPiano(_ nota: Int) -> Double {
            switch nota {
            case ...70: return 1.9       // zona de La4 (+0,4) y máscara (+1,5)
            case 71...73: return 0.5     // Do5: −1,0 y +1,5
            case 74...75: return 1.0     // Re♯5: −2,0 y +3,0
            case 76: return 1.5          // Mi5: −2,0 y +3,5
            case 77: return 4.6          // Fa5: +1,1 y +3,5
            case 78: return 4.1          // Fa♯5: +1,1 y +3,0
            case 79: return 1.6          // Sol5: +1,1 y +0,5
            case 80...82: return -2.6    // La5: −2,6
            case 83...85: return 5.5     // Do6: +4,0 y +1,5
            case 86...88: return 1.6     // Re♯6: +0,1 y +1,5
            case 89...91: return 3.4     // Fa♯6: +2,4 y +1,0
            default: return 3.65         // La6: +2,65 y +1,0
            }
        }

        /// La velocidad de la figura (0,25 a 0,47) se vuelve dB: 20·log10(v / 0,42), así la figura conserva su
        /// dinámica y su humanización, más la compensación de la nota. Ese nivel se lleva a una velocidad de
        /// la capa fuerte (0,77 a 1; el corte entre capas está en 0,638).
        func tocarPiano(_ t: Double, _ nota: Int, _ v: Double, _ duracion: Double, _ pan: Double) {
            let db = 20 * log10(max(0.05, v) / 0.42) + compensacionPiano(nota) - 6.5
            let vel = min(1, max(0.76, 1 + db / RANGO_PIANO))
            piano.nota(t, Double(nota), vel, duracion, pan: pan)
        }

        let hum = Humanizador(desfase: 0.010, variacion: 0.12)
        func registroCampanas(_ variante: Int) -> ClosedRange<Int> {
            switch variante {
            case 1: return 76...88
            case 2: return 74...86
            case 3: return 72...86
            default: return 72...84
            }
        }
        let velocidadCampanas = [0.36, 0.42, 0.38, 0.40]
        // Ninguna nota de la sección suena desde la cadencia; el azar se consume igual en cualquier
        // duración (la nota se calcula siempre y solo se omite), así el prefijo no cambia.
        let limiteNormal = inicioCadencia - 0.02

        for s in plan.segmentos where s.rol == .normal {
            let sp = plan.secciones[s.seccion]
            let sec = sp.seccion
            let hueco = Int(((s.inicioPulso - Double(sp.compasInicio) * 4) / PULSOS_ACORDE + 1e-9).rounded(.down))
            if sec.esIntro && hueco < 2 { continue }      // las campanas entran después de dos acordes
            var az = pieza.azar("campanas", s.indice)
            let notas = s.acorde.notas(en: registroCampanas(sec.variante))
            if notas.count < 2 { continue }
            let velBase = velocidadCampanas[sec.variante]
            var ultimo = -1.0
            // la entrada (tercer acorde de la intro) es segura; después, por probabilidad
            let figura = az.prob(sec.densidad) || (sec.esIntro && hueco == 2)
            if figura {
                let cuantas = az.elegirConPesos([(2, 0.35), (3, 0.45), (4, 0.2)])
                let paso = az.elegirConPesos([(0.75, 0.4), (1.0, 0.3), (1.5, 0.3)])
                let maxInicio = max(0.5, 7.0 - Double(cuantas - 1) * paso)
                let inicio = (az.rango(0.5, maxInicio) * 2).rounded(.down) / 2
                var baja = az.prob(0.6)
                var idx = baja ? az.entero(notas.count / 2, notas.count - 1) : az.entero(0, (notas.count - 1) / 2)
                for k in 0..<cuantas {
                    let p = s.inicioPulso + inicio + Double(k) * paso
                    let (t, v) = hum.aplicar(tiempo.segundos(pulsos: p), velBase * (1 - 0.07 * Double(k)), &az)
                    let pan = az.rango(-0.45, 0.45)
                    if aSegundos(p) < limiteNormal { tocarPiano(t, notas[idx], v, DURACION_PIANO, pan) }
                    ultimo = inicio + Double(k) * paso
                    let salto = az.prob(0.75) ? 1 : 2
                    var j = idx + (baja ? -salto : salto)
                    if j < 0 || j >= notas.count {
                        baja.toggle()
                        j = idx + (baja ? -salto : salto)
                    }
                    idx = min(notas.count - 1, max(0, j))
                }
            }
            // a veces, una nota suelta en el segundo compás del acorde (solo si la figura ya terminó)
            let suelta = az.prob(sec.densidad * 0.3)
            let pSuelta = s.inicioPulso + 4 + (az.rango(0.5, 2.5) * 2).rounded(.down) / 2
            let nSuelta = notas[az.entero(notas.count / 2, notas.count - 1)]
            let (tS, vS) = hum.aplicar(tiempo.segundos(pulsos: pSuelta), velBase * 0.8, &az)
            let panS = az.rango(-0.5, 0.5)
            if suelta && ultimo < 3.5 && aSegundos(pSuelta) < limiteNormal {
                tocarPiano(tS, nSuelta, vS, DURACION_PIANO, panS)
            }
        }

        // Cadencia: dos notas suaves sobre el IV; final: figura descendente 9-5-1 o 5-3-1 hacia la tónica.
        var azarFinal = pieza.azar("campanas-final")
        for s in plan.segmentos where s.rol == .cadencia && s.acorde.raiz != ton.tonica {
            let notas = s.acorde.notas(en: 72...86)
            let toca = azarFinal.prob(0.7)
            // En piezas muy cortas la cadencia empieza en 0 s: sin campanas hasta que el pad abra.
            if notas.count >= 2 && toca && s.inicioPulso >= 8 {
                let i0 = notas.count - 1 - azarFinal.entero(0, 1)
                let figura = [(notas[i0], 1.0), (notas[max(0, i0 - 1)], 2.5)]
                for (k, (n, p)) in figura.enumerated() {
                    let (t, v) = hum.aplicar(tiempo.segundos(pulsos: s.inicioPulso + p), 0.36 - 0.03 * Double(k), &azarFinal)
                    tocarPiano(t, n, v, DURACION_PIANO, k == 0 ? -0.3 : 0.3)
                }
            }
        }
        let tonicaAguda = Nota.cercana(ton.tonica, a: 74)
        let nueveCincoUno = azarFinal.prob(0.5)
        let figuraFinal = nueveCincoUno ? [14, 7, 0] : [7, 4, 0]
        let posicionesFinal = [-1.0, 0.5, 2.0]
        let velocidadesFinal = [0.40, 0.36, 0.40]
        let panesFinal = [-0.25, 0.25, 0.0]
        for k in 0..<3 {
            let p = plan.golpeFinalPulso + posicionesFinal[k]
            if p < 0 { continue }
            let (t, v) = hum.aplicar(tiempo.segundos(pulsos: p), velocidadesFinal[k], &azarFinal)
            tocarPiano(t, tonicaAguda + figuraFinal[k], v, DURACION_PIANO_FINAL, panesFinal[k])
        }

        // MARK: - Plan y render

        func nombresCiclo(_ c: [AcordeEnCiclo]) -> String { c.map { $0.acorde.romano }.joined(separator: " – ") }
        plan.notas.append("Estilo ambient luminoso (mixta): \(ton.nombre) con color lidio, pulso interno de \(Int(tiempo.bpm)) BPM, un acorde cada 2 compases, sin batería. Misma composición que la versión sintetizada.")
        plan.notas.append("Grabados: piano vertical (Upright Piano KW) en las figuras que tocaban las campanas; cuerdas (VSCO 2 CE) sosteniendo el acorde bajo el pad desde el segundo acorde. Sintetizados: pad, aire, brillo, zumbido y reverb.")
        plan.notas.append("Ciclo A: \(nombresCiclo(cicloA)) · ciclo B: \(nombresCiclo(cicloB)) · ciclo C: \(nombresCiclo(cicloC)).")
        var lineaSecciones = "Secciones (densidad de las figuras del piano, registro):"
        for sp in plan.secciones where sp.compases > 0 {
            let r = registroCampanas(sp.seccion.variante)
            lineaSecciones += " \(sp.seccion.nombre) \(String(format: "%.2f", sp.seccion.densidad)) \(Nota.nombreConOctava(r.lowerBound))–\(Nota.nombreConOctava(r.upperBound))"
            lineaSecciones += sp.seccion.variante == 1 ? " con brillo;" : ";"
        }
        plan.notas.append(lineaSecciones)
        plan.notas.append("Zumbido en \(Nota.nombreConOctava(tonicaGrave)) sostenido desde 0 s; en la cadencia baja a \(Nota.nombreConOctava(tonicaGrave + 5)) (IV) y vuelve a la tónica (cada cambio se solapa \(String(format: "%.1f", SOLAPE_ZUMBIDO)) s).")
        plan.notas.append("Aire: las mismas notas del pad, solo sus armónicos sobre 4,5 kHz; entra en 3 compases con el filtro del pad y baja 18 dB durante la cola final. En la tabla, sus notas son las del pad.")
        plan.notas.append("Cuerdas: tres voces entre Re3 y La4 bajo el pad, con ataque de arco lento (1,8 s); entran a los \(String(format: "%.2f", inicioCuerdas)) s y se sueltan a los \(String(format: "%.2f", finCuerdas)) s, antes que el pad.")
        plan.notas.append("Final: IVmaj7 → Isus2 → Imaj9; piano \(nueveCincoUno ? "9-5-1" : "5-3-1") hacia \(Nota.nombreConOctava(tonicaAguda)); el pad se suelta a los \(String(format: "%.2f", finPad)) s y se apaga con la reverb.")
        plan.notas.append("Las voces sostenidas (pad, brillo, zumbido, cuerdas) cuentan solo en el compás donde empiezan; la tabla del final muestra lo que suena en cada compás.")

        // Al final del plan, la tabla de voces sostenidas (la prueba la agregaba al archivo de --plan).
        // Se arma solo si se pide el texto; no captura el plan (así no hay un ciclo de referencias).
        let compasesPlan = plan.compases
        let sostenidasPlan = sostenidas
        plan.anexo = {
            var t = "#\n# Voces sostenidas que suenan a mitad de cada compás (aunque hayan empezado antes)\n"
            t += "# compás | pad | brillo | zumbido | cuerdas\n"
            for c in compasesPlan {
                let medio = c.inicio + duracionCompas * 0.5
                func sonando(_ nombre: String) -> String {
                    let ns = sostenidasPlan.filter { $0.pista == nombre && $0.inicio <= medio && $0.fin > medio }.map { $0.tono }.sorted()
                    return ns.isEmpty ? "(nada)" : ns.map { Nota.nombreConOctava($0) }.joined(separator: " ")
                }
                t += String(format: "%4d | ", c.indice) + sonando("pad") + " | " + sonando("brillo") + " | " + sonando("zumbido")
                    + " | " + sonando("cuerdas") + "\n"
            }
            return t
        }
    }
}
