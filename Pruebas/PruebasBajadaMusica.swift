import Foundation

// Pruebas de la actividad de la voz, la sonoridad V y la curva que baja la música (tarea 6 del plan 6).
// Los niveles de las pruebas de lógica se arman a mano; solo la caché y `cargar` usan audio sintético.

private let ajustes = AjustesBajadaMusica.deSeer

/// Niveles de `total` segundos con `fondo` dB y, encima, cada tramo (desde, hasta, dB) en segundos.
private func niveles(total: Double, fondo: Double, _ tramos: [(Double, Double, Double)]) -> [UInt8] {
    var n = [UInt8](repeating: nivelEnByte(fondo), count: Int((total * 100).rounded()))
    for (desde, hasta, db) in tramos {
        let a = Int((desde * 100).rounded()), b = min(n.count, Int((hasta * 100).rounded()))
        guard a < b else { continue }
        for i in a..<b { n[i] = nivelEnByte(db) }
    }
    return n
}


/// Niveles de `dur` segundos: `ruido` dB (nil = byte 0, sin audio; `ruido2` desde `cambio` s) con cada voz (desde, hasta, dB)
/// sumada en potencia.
private func constante(_ dur: Double, ruido: Double?, voz: [(Double, Double, Double)], ruido2: Double? = nil,
                       cambio: Double? = nil) -> [UInt8] {
    let largo = Int((dur * 100).rounded())
    var n = [UInt8](repeating: 0, count: largo)
    var fuera = [Double](repeating: 0, count: largo)
    for k in 0..<largo {
        let t = Double(k) / 100
        let r = (cambio.map { t >= $0 } ?? false) ? ruido2 : ruido
        fuera[k] = r.map { pow(10, $0 / 10) } ?? 0
    }
    for (desde, hasta, db) in voz {
        let p = pow(10, db / 10)
        for k in Int((desde * 100).rounded())..<min(largo, Int((hasta * 100).rounded())) { fuera[k] += p }
    }
    for k in 0..<largo where fuera[k] > 0 { n[k] = nivelEnByte(10 * log10(fuera[k])) }
    return n
}

/// `cuantas` frases de `largo` s, la primera en `desde` y una cada `cada` s, con `db` dB.
private func frasesCada(cuantas: Int, desde: Double, cada: Double, largo: Double, db: Double) -> [(Double, Double, Double)] {
    var salida: [(Double, Double, Double)] = []
    for i in 0..<cuantas {
        let inicio = desde + cada * Double(i)
        salida.append((inicio, inicio + largo, db))
    }
    return salida
}

private func segmento(_ n: [UInt8]) -> [SegmentoNiveles] { [SegmentoNiveles(enVideo: 0, recorte: 0, niveles: n)] }

/// Los intervalos con su inicio y fin, para comparar con tolerancia.
private func cercaIntervalos(_ obtenido: [IntervaloVoz], _ esperado: [(Double, Double)], _ tol: Double, linea: Int = #line) throws {
    try igual(obtenido.count, esperado.count, linea: linea)
    for (o, e) in zip(obtenido, esperado) {
        try cerca(o.inicio, e.0, tol, linea: linea)
        try cerca(o.fin, e.1, tol, linea: linea)
    }
}

/// La ganancia de la curva en `t`, en dB.
private func dB(_ curva: [PuntoCurva], _ t: Double) -> Double {
    20 * log10(Envolvente(curva: curva).ganancia(en: t))
}

private func pedazo(_ i: Double, _ f: Double, cortado: Bool = false, velocidad: Double = 1) -> Pedazo {
    Pedazo(inicio: i, fin: f, cortado: cortado, velocidad: velocidad, sonido: .automatico)
}

/// Verdadero si `cuerpo` lanza (cualquier error).
private func lanza(_ cuerpo: () throws -> Void) -> Bool {
    do { try cuerpo(); return false } catch { return true }
}

func pruebasBajadaMusica() {
    prueba("niveles: caché en disco") {
        let c = try carpetaNueva("niveles")
        try escribirAudioPrueba(c.appendingPathComponent("microfono.mov"), frecuencia: 440, duracion: 2, inicio: 1000)
        let cache = CacheNiveles(carpeta: c)
        let primera = try cache.niveles("microfono.mov", cancelado: { false })
        try esperar(abs(primera.count - 200) <= 3, "100 niveles por segundo: \(primera.count)")
        try igual(cache.calculados, 1)
        // Un seno de 0,3 en los dos canales: 10·log10(0,045) = −13,5 dB, con el filtro K unas décimas más.
        let medio = dbDeByte(primera[100])
        try esperar(medio > -15 && medio < -12, "nivel medio \(medio)")
        // La segunda lectura (y la de otra instancia) salen sin calcular otra vez.
        try igual(try cache.niveles("microfono.mov", cancelado: { false }), primera)
        try igual(cache.calculados, 1)
        let desdeDisco = CacheNiveles(carpeta: c)
        try igual(try desdeDisco.niveles("microfono.mov", cancelado: { false }), primera)
        try igual(desdeDisco.calculados, 0)
        // Un archivo de caché dañado se recalcula y se repara.
        let ruta = c.appendingPathComponent("cache/niveles/microfono.mov.niveles")
        try esperar(FileManager.default.fileExists(atPath: ruta.path), "no escribió la caché")
        try Data("basura".utf8).write(to: ruta)
        let reparada = CacheNiveles(carpeta: c)
        try igual(try reparada.niveles("microfono.mov", cancelado: { false }), primera)
        try igual(reparada.calculados, 1)
        let otraVez = CacheNiveles(carpeta: c)
        _ = try otraVez.niveles("microfono.mov", cancelado: { false })
        try igual(otraVez.calculados, 0)
        // Cancelar corta con un error, también si la caché ya estaba.
        try esperar(lanza { _ = try CacheNiveles(carpeta: c).niveles("microfono.mov", cancelado: { true }) }, "no cortó al cancelar")
    }

    prueba("niveles: sin la carpeta de la grabación no se crea nada") {
        let origen = try carpetaNueva("niveles-origen")
        try escribirAudioPrueba(origen.appendingPathComponent("microfono.mov"), frecuencia: 440, duracion: 1, inicio: 0)
        let borrada = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("grabadora-exp-niveles-borrada-\(getpid())")
        try? FileManager.default.removeItem(at: borrada)
        let cache = CacheNiveles(carpeta: borrada, origen: origen)
        let n = try cache.niveles("microfono.mov", cancelado: { false })
        try esperar(n.count > 90, "sin niveles")
        try esperar(!FileManager.default.fileExists(atPath: borrada.path), "revivió la carpeta")
    }

    prueba("niveles: un estéreo con canales iguales da los mismos bytes que el mono") {
        // La decisión 16 promedia la potencia de los canales: las energías de dos canales iguales son el doble
        // (el medidor las suma) y el nivel es el mismo. Los +3 dB van solo en V.
        let mono: [Double] = [1e-3, 2.5e-4, 1e-6, 0, 3e-2]
        let estereo = mono.map { $0 * 2 }
        try igual(CacheNiveles.bytes(energias: mono, canales: 1), CacheNiveles.bytes(energias: estereo, canales: 2))
        try igual(CacheNiveles.bytes(energias: [1e-3], canales: 1), [nivelEnByte(-30)])
        try igual(CacheNiveles.bytes(energias: [0], canales: 1), [0])
        // Con audio real, el mono y el estéreo coinciden salvo el ruido del codificador (a lo más un byte).
        let c = try carpetaNueva("niveles-canales")
        try escribirAudioPrueba(c.appendingPathComponent("mono.mov"), frecuencia: 440, duracion: 1.5, inicio: 0, canales: 1)
        try escribirAudioPrueba(c.appendingPathComponent("estereo.mov"), frecuencia: 440, duracion: 1.5, inicio: 0, canales: 2)
        let cache = CacheNiveles(carpeta: c)
        let a = try cache.niveles("mono.mov", cancelado: { false }), b = try cache.niveles("estereo.mov", cancelado: { false })
        try esperar(abs(a.count - b.count) <= 2, "largos \(a.count) y \(b.count)")
        for i in 20..<(min(a.count, b.count) - 20) {
            try esperar(abs(Int(a[i]) - Int(b[i])) <= 1, "nivel \(i): \(a[i]) contra \(b[i])")
        }
    }

    prueba("actividad: ráfagas y huecos (sin cambio)") {
        // Ruido −80 durante 6 s y voz −20 en [1; 2), [2,2; 3) y [5; 5,1) (esta última, una ráfaga que no cuenta).
        let n = constante(6, ruido: -80, voz: [(1, 2, -20), (2.2, 3, -20), (5, 5.1, -20)])
        let a = ActividadVoz.calcular(segmentos: segmento(n), ajustes: ajustes)
        try cercaIntervalos(a.intervalos, [(1.0, 3.0)], 0.05)
        try cerca(a.vCruda ?? .nan, -22.2, 0.1)
        // Un hueco de 0,5 s no se une.
        let separado = constante(8, ruido: -80, voz: [(1, 2, -20), (2.5, 3.5, -20)])
        try cercaIntervalos(ActividadVoz.calcular(segmentos: segmento(separado), ajustes: ajustes).intervalos,
                            [(1.0, 2.0), (2.5, 3.5)], 0.05)
        // Sin niveles no hay nada.
        try igual(ActividadVoz.calcular(segmentos: [], ajustes: ajustes), ActividadVoz(segmentos: [], intervalos: [], vCruda: nil))
    }

    prueba("actividad: umbral relativo a Vcruda (volver a 25 dB)") {
        // 1) Ruido −55 con voz −30 sumada en potencia: el ruido no entra ni mantiene abierto el intervalo.
        let con = constante(12, ruido: -55, voz: [(1, 3, -30), (6, 8, -30)])
        try cercaIntervalos(ActividadVoz.calcular(segmentos: segmento(con), ajustes: ajustes).intervalos, [(1, 3), (6, 8)], 0.05)
        // 2) Solo ruido −55: nada y sin Vcruda.
        let soloRuido = ActividadVoz.calcular(segmentos: segmento(constante(12, ruido: -55, voz: [])), ajustes: ajustes)
        try igual(soloRuido.intervalos.count, 0)
        try esperar(soloRuido.vCruda == nil, "Vcruda debe ser nil")
        // 3) Voz −60 sobre −80: debajo de la entrada.
        try igual(ActividadVoz.calcular(segmentos: segmento(constante(8, ruido: -80, voz: [(1, 5, -60)])), ajustes: ajustes)
                    .intervalos.count, 0)
        // 4) Histéresis: −52, una caída a −58 durante 0,5 s y −52: un solo intervalo; sin histéresis, dos.
        let h = constante(7, ruido: -80, voz: [(1, 2.5, -52), (2.5, 3, -58), (3, 5, -52)])
        try cercaIntervalos(ActividadVoz.calcular(segmentos: segmento(h), ajustes: ajustes).intervalos, [(1, 5)], 0.05)
        var sin = ajustes
        sin.histeresis = 0
        try igual(ActividadVoz.calcular(segmentos: segmento(h), ajustes: sin).intervalos.count, 2)
    }

    prueba("actividad: fondo en byte 0") {
        // Lo que no es voz en byte 0 (sin audio) da lo mismo que con el ruido a −80.
        let a = ActividadVoz.calcular(segmentos: segmento(constante(6, ruido: nil, voz: [(1, 2, -20), (2.2, 3, -20), (5, 5.1, -20)])),
                                      ajustes: ajustes)
        try cercaIntervalos(a.intervalos, [(1, 3)], 0.05)
        try igual(ActividadVoz.calcular(segmentos: segmento(constante(8, ruido: nil, voz: [(1, 5, -60)])), ajustes: ajustes)
                    .intervalos.count, 0)
        let h = constante(7, ruido: nil, voz: [(1, 2.5, -52), (2.5, 3, -58), (3, 5, -52)])
        try cercaIntervalos(ActividadVoz.calcular(segmentos: segmento(h), ajustes: ajustes).intervalos, [(1, 5)], 0.05)
    }

    prueba("actividad: voz escasa no queda pegada") {
        // 20 min de ruido −48 con diez frases de 3 s: la compuerta de −70 daría Vcruda −43,3 y un solo intervalo.
        let frases = frasesCada(cuantas: 10, desde: 10, cada: 120, largo: 3, db: -28.0)
        let a = ActividadVoz.calcular(segmentos: segmento(constante(1200, ruido: -48, voz: frases)), ajustes: ajustes)
        try cercaIntervalos(a.intervalos, frases.map { ($0.0, $0.1) }, 0.05)
        try cerca(a.vCruda ?? .nan, -29.1, 0.2)
    }

    prueba("actividad: ruido que sube a mitad") {
        // 10 min de ruido −60 que pasa a −47 a los 300 s, con 40 frases de 3 s cada 15 s.
        let frases = frasesCada(cuantas: 40, desde: 5, cada: 15, largo: 3, db: -28.0)
        let a = ActividadVoz.calcular(segmentos: segmento(constante(600, ruido: -60, voz: frases, ruido2: -47, cambio: 300)),
                                      ajustes: ajustes)
        try igual(a.intervalos.count, 40)
        try cerca(a.intervalos.reduce(0) { $0 + ($1.fin - $1.inicio) }, 131.5, 1)
        let largos = a.intervalos.filter { $0.fin - $0.inicio > 3.1 }
        try igual(largos.count, 1)
        try cerca(largos[0].inicio, 300, 0.2); try cerca(largos[0].fin, 313, 0.2)
        for (iv, f) in zip(a.intervalos, frases) where iv.fin - iv.inicio <= 3.1 {
            try cerca(iv.inicio, f.0, 0.05); try cerca(iv.fin, f.1, 0.05)
        }
    }

    prueba("actividad: solo ruido da cero intervalos") {
        for ruido in [-50.0, -42.0] {
            let a = ActividadVoz.calcular(segmentos: segmento(constante(120, ruido: ruido, voz: [])), ajustes: ajustes)
            try igual(a.intervalos.count, 0)
            try esperar(a.vCruda == nil, "Vcruda con ruido \(ruido)")
        }
    }

    prueba("actividad: SNR 12 no queda pegada") {
        let frases = frasesCada(cuantas: 11, desde: 5, cada: 10, largo: 3, db: -30.0)
        let a = ActividadVoz.calcular(segmentos: segmento(constante(120, ruido: -42, voz: frases)), ajustes: ajustes)
        try cercaIntervalos(a.intervalos, frases.map { ($0.0, $0.1) }, 0.05)
    }

    prueba("actividad: ruido bajo da lo mismo que hoy") {
        let frases = frasesCada(cuantas: 11, desde: 5, cada: 10, largo: 3, db: -30.0)
        let a = ActividadVoz.calcular(segmentos: segmento(constante(120, ruido: -80, voz: frases)), ajustes: ajustes)
        try cercaIntervalos(a.intervalos, frases.map { ($0.0, $0.1) }, 0.05)
    }

    prueba("sonoridadIntegrada con compuerta") {
        let frases = frasesCada(cuantas: 10, desde: 10, cada: 120, largo: 3, db: -28.0)
        let e = constante(1200, ruido: -48, voz: frases).map { ActividadVoz.potencia($0) }
        try cerca(sonoridadIntegrada(energias10ms: e) ?? .nan, -43.3, 0.2)
        try cerca(sonoridadIntegrada(energias10ms: e, compuertaAbsoluta: -70) ?? .nan, sonoridadIntegrada(energias10ms: e) ?? .nan, 1e-12)
        try cerca(sonoridadIntegrada(energias10ms: e, compuertaAbsoluta: -38) ?? .nan, -29.1, 0.2)
    }

    prueba("AjustesBajadaMusica.deSeer") {
        let a = AjustesBajadaMusica.deSeer
        try igual(a.percentilRuido, 10); try igual(a.ventanaRuido, 30); try igual(a.pasoRuido, 1)
        try igual(a.margenVoz, 10); try igual(a.sobreRuidoEntra, 6); try igual(a.sobreRuidoSale, 3)
        try igual(a.pisoEntrada, -55); try igual(a.bajoVcruda, 20); try igual(a.histeresis, 6); try igual(a.ventanaNivel, 0.05)
    }

    prueba("actividad: segmentos con recorte") {
        let c = try carpetaNueva("actividad-segmentos")
        // microfono.mov empieza 1 s después de la pantalla (voz de 1 a 2 s); microfono-2.mov empezó 3 s antes que ella:
        // sus primeros 3 s se descartan y lo que queda de su voz (0,5 s) cae al comienzo de la grabación.
        try escribirAudioPrueba(c.appendingPathComponent("microfono.mov"), frecuencia: 440, duracion: 1, inicio: 1001)
        try escribirAudioPrueba(c.appendingPathComponent("microfono-2.mov"), frecuencia: 440, duracion: 3.5, inicio: 997)
        var e = Eventos(anchoPixeles: 1, altoPixeles: 1, escala: 1, duracion: 5, pantallaInicio: 1000, muestras: [], clics: [])
        e.microfonoInicio = 1001
        e.microfonoSegmentos = [SegmentoAudio(archivo: "microfono-2.mov", inicio: 997)]
        let a = try ActividadVoz.cargar(eventos: e, carpeta: c, ajustes: ajustes, cancelado: { false })
        try igual(a.segmentos.count, 2)
        try cerca(a.segmentos[0].enVideo, 1, 1e-9); try cerca(a.segmentos[0].recorte, 0, 1e-9)
        try cerca(a.segmentos[1].enVideo, 0, 1e-9); try cerca(a.segmentos[1].recorte, 3, 1e-9)
        try cercaIntervalos(a.intervalos, [(0.0, 0.5), (1.0, 2.0)], 0.05)
        try esperar(a.vCruda != nil, "sin Vcruda")
        try esperar(lanza { _ = try ActividadVoz.cargar(eventos: e, carpeta: c, ajustes: ajustes, cancelado: { true }) },
                    "no cortó al cancelar")
    }

    prueba("voz que se oye: cortes, silencio y tramos bajos") {
        let contenido = [pedazo(0, 9), pedazo(9, 13, cortado: true), pedazo(13, 19), pedazo(19, 23, velocidad: 8),
                         pedazo(23, 39), pedazo(39, 43, velocidad: 2), pedazo(43, 50)]
        let mapa = MapaTiempo(contenido: contenido, duracion: 50)
        let a = ActividadVoz(segmentos: [], intervalos: [1, 10, 20, 30, 40].map { IntervaloVoz(inicio: $0, fin: $0 + 2) }, vCruda: -20)
        var audio = AudioProyecto()
        audio.voz = [TramoAudio(inicio: 29, fin: 33, volumen: 0.05)]
        // [10, 12] está cortado, [20, 22] va a ×8 en automático (no suena), [30, 32] está bajo un tramo al 5 %.
        let r = vozQueSeOye(a, audio: audio, mapa: mapa, ajustes: ajustes)
        try cercaIntervalos(r, [(1, 3), (mapa.aFinal(40), mapa.aFinal(42))], 1e-9)
        try cerca(r[1].fin - r[1].inicio, 1, 1e-9)                       // ×2: la mitad de largo
        // Con el tramo al 10 % vuelve.
        audio.voz = [TramoAudio(inicio: 29, fin: 33, volumen: 0.1)]
        let con10 = vozQueSeOye(a, audio: audio, mapa: mapa, ajustes: ajustes)
        try cercaIntervalos(con10, [(1, 3), (mapa.aFinal(30), mapa.aFinal(32)), (mapa.aFinal(40), mapa.aFinal(42))], 1e-9)
        // El volumen del micrófono multiplica: al 50 % el tramo al 10 % da 5 % y no cuenta.
        audio.general.volumenMicrofono = 0.5
        try igual(vozQueSeOye(a, audio: audio, mapa: mapa, ajustes: ajustes).count, 2)
        // Un tramo que cubre solo parte de un intervalo deja el resto.
        var parcial = AudioProyecto()
        parcial.voz = [TramoAudio(inicio: 0, fin: 2, volumen: 0)]
        let medio = vozQueSeOye(ActividadVoz(segmentos: [], intervalos: [IntervaloVoz(inicio: 1, fin: 3)], vCruda: -20),
                                audio: parcial, mapa: .identidad(duracion: 10), ajustes: ajustes)
        try igual(medio.count, 1)
        try esperar(medio[0].inicio > 2 && medio[0].inicio < 2.12 + 1e-9, "inicio \(medio[0].inicio)")
        try cerca(medio[0].fin, 3, 1e-9)
        // Con el micrófono en silencio, nada.
        var callado = AudioProyecto()
        callado.general.silencioMicrofono = true
        try igual(vozQueSeOye(a, audio: callado, mapa: mapa, ajustes: ajustes).count, 0)
    }

    prueba("V: con las ganancias de Seer") {
        func constantes(_ db: Double) -> ActividadVoz {
            ActividadVoz(segmentos: segmento(niveles(total: 20, fondo: db, [])), intervalos: [IntervaloVoz(inicio: 0, fin: 20)], vCruda: nil)
        }
        let mapa = MapaTiempo.identidad(duracion: 20)
        let base = sonoridadVoz(constantes(-30), audio: AudioProyecto(), mapa: mapa, ajustes: ajustes)
        try cerca(base, -30 - 0.691 + 3, 0.1)
        var medio = AudioProyecto()
        medio.general.volumenMicrofono = 0.5
        try cerca(sonoridadVoz(constantes(-30), audio: medio, mapa: mapa, ajustes: ajustes), base - 6.02, 0.1)
        // Emparejar con una ganancia de +6 dB en todo el video.
        var emparejado = AudioProyecto()
        emparejado.emparejarVolumen = true
        emparejado.gananciasVoz = [GananciaVoz(inicio: 0, fin: 20, ganancia: pow(10, 6.0 / 20))]
        try cerca(sonoridadVoz(constantes(-30), audio: emparejado, mapa: mapa, ajustes: ajustes), base + 6, 0.1)
        // Con Emparejar apagado la ganancia no cuenta.
        emparejado.emparejarVolumen = false
        try cerca(sonoridadVoz(constantes(-30), audio: emparejado, mapa: mapa, ajustes: ajustes), base, 0.1)
        // La mitad del video a −10 dB bajo un tramo al 5 % no entra: queda la otra mitad a −30.
        let mezcla = ActividadVoz(segmentos: segmento(niveles(total: 20, fondo: -30, [(0, 10, -10)])),
                                intervalos: [IntervaloVoz(inicio: 0, fin: 20)], vCruda: nil)
        var bajo = AudioProyecto()
        bajo.voz = [TramoAudio(inicio: 0, fin: 10, volumen: 0.05)]
        try cerca(sonoridadVoz(mezcla, audio: bajo, mapa: mapa, ajustes: ajustes), -27.69, 0.1)
        // Sin voz, −16: nada sobre la compuerta, micrófono en silencio o sin niveles.
        try igual(sonoridadVoz(constantes(-100), audio: AudioProyecto(), mapa: mapa, ajustes: ajustes), -16)
        var callado = AudioProyecto()
        callado.general.silencioMicrofono = true
        try igual(sonoridadVoz(constantes(-30), audio: callado, mapa: mapa, ajustes: ajustes), -16)
        try igual(sonoridadVoz(ActividadVoz(segmentos: [], intervalos: [], vCruda: nil), audio: AudioProyecto(), mapa: mapa,
                               ajustes: ajustes), -16)
    }

    prueba("V: solo ruido da −16") {
        let a = ActividadVoz.calcular(segmentos: segmento(constante(120, ruido: -50, voz: [])), ajustes: ajustes)
        try igual(a.intervalos.count, 0)
        try igual(sonoridadVoz(a, audio: AudioProyecto(), mapa: .identidad(duracion: 120), ajustes: ajustes), -16)
    }

    prueba("V: voz escasa mide la voz") {
        let frases = frasesCada(cuantas: 10, desde: 10, cada: 120, largo: 3, db: -28.0)
        let a = ActividadVoz.calcular(segmentos: segmento(constante(1200, ruido: -48, voz: frases)), ajustes: ajustes)
        try cerca(sonoridadVoz(a, audio: AudioProyecto(), mapa: .identidad(duracion: 1200), ajustes: ajustes), -25.69, 0.3)
    }

    prueba("curva: rampas que no se pisan") {
        var largo = ajustes
        largo.subida = 1.5
        let c = curvaMusica(voz: [IntervaloVoz(inicio: 10, fin: 12), IntervaloVoz(inicio: 14, fin: 15)], v: -20, volumen: 1,
                            duracion: 30, ajustes: largo)
        try esperar(zip(c, c.dropFirst()).allSatisfy { $0.t < $1.t }, "t no estrictamente creciente")
        var salto = 0.0
        for (p, q) in zip(c, c.dropFirst()) { salto = max(salto, abs(20 * log10(q.valor / p.valor))) }
        try esperar(salto < 2, "salto de \(salto) dB entre puntos")
        // (La bajada de 8 dB en 0,3 s da pasos de 1,33 dB; un salto de verdad serían 8.) El hueco (2 s) es menor que anticipo + espera + subida (2,3 s): se unen y quedan abajo entre los dos.
        try cerca(dB(c, 13), -24, 0.01)
    }

    prueba("curva: tiempos exactos") {
        let c = curvaMusica(voz: [IntervaloVoz(inicio: 10, fin: 12)], v: -20, volumen: 1, duracion: 30, ajustes: ajustes)
        try cerca(dB(c, 0), -16, 0.01); try cerca(dB(c, 9.7), -16, 0.01)
        try cerca(dB(c, 9.85), -20, 0.1)
        try cerca(dB(c, 10), -24, 0.01); try cerca(dB(c, 12.5), -24, 0.01)
        try cerca(dB(c, 13.0), -20, 0.1)
        try cerca(dB(c, 13.5), -16, 0.01); try cerca(dB(c, 30), -16, 0.01)
        try esperar(c.first?.t == 0 && c.last?.t == 30, "extremos")
        // Las esquinas llevan su punto y las rampas, uno cada 0,05 s.
        for t in [9.7, 10, 12.5, 13.5] { try esperar(c.contains { abs($0.t - t) < 1e-9 }, "falta el punto de \(t)") }
        try esperar(c.count < 80, "\(c.count) puntos")
    }

    prueba("curva: pausas de menos de 2 s no suben") {
        let junto = curvaMusica(voz: [IntervaloVoz(inicio: 10, fin: 12), IntervaloVoz(inicio: 13.9, fin: 15)], v: -20, volumen: 1,
                                duracion: 30, ajustes: ajustes)
        for t in stride(from: 10.0, through: 15.5, by: 0.25) { try cerca(dB(junto, t), -24, 0.01) }
        let separados = curvaMusica(voz: [IntervaloVoz(inicio: 10, fin: 12), IntervaloVoz(inicio: 14, fin: 15)], v: -20, volumen: 1,
                                    duracion: 30, ajustes: ajustes)
        try cerca(dB(separados, 13.5), -16, 0.01)
        try cerca(dB(separados, 13.7), -16, 0.01)
        try cerca(dB(separados, 13.85), -20, 0.1)
        try cerca(dB(separados, 14.0), -24, 0.01)
    }

    prueba("curva: un hueco justo del largo de las rampas se une sin repetir t") {
        var cortas = ajustes
        cortas.anticipo = 0.25; cortas.espera = 0.5; cortas.subida = 1; cortas.pausaQueNoSube = 1
        // El hueco (1,75 s) mide justo anticipo + espera + subida: la subida terminaría donde empieza la bajada.
        let c = curvaMusica(voz: [IntervaloVoz(inicio: 10, fin: 12), IntervaloVoz(inicio: 13.75, fin: 15)], v: -20, volumen: 1,
                            duracion: 30, ajustes: cortas)
        try esperar(zip(c, c.dropFirst()).allSatisfy { $0.t < $1.t }, "t repetido: \(c.map(\.t))")
        for t in stride(from: 10.0, through: 15.5, by: 0.25) { try cerca(dB(c, t), -24, 0.01) }
    }

    prueba("curva: nivel y volumen") {
        let uno = [IntervaloVoz(inicio: 10, fin: 12)]
        let alta = curvaMusica(voz: uno, v: -8, volumen: 1, duracion: 30, ajustes: ajustes)
        try cerca(dB(alta, 0), -6, 0.01); try cerca(dB(alta, 11), -14, 0.01)             // tope de las pausas
        let baja = curvaMusica(voz: uno, v: -50, volumen: 1, duracion: 30, ajustes: ajustes)
        try cerca(dB(baja, 0), -40, 0.01); try cerca(dB(baja, 11), -48, 0.01)            // piso
        let fuerte = curvaMusica(voz: uno, v: -8, volumen: 2, duracion: 30, ajustes: ajustes)
        try esperar(fuerte.allSatisfy { $0.valor <= 1 }, "pasa de 1")
        try cerca(fuerte[0].valor, 1, 1e-9)                                              // 0,5 × 2: nunca más que 1
        let mudo = curvaMusica(voz: uno, v: -20, volumen: 0, duracion: 30, ajustes: ajustes)
        try esperar(mudo.allSatisfy { $0.valor == 0 }, "el volumen 0 debe dar todo 0")
        let sinVoz = curvaMusica(voz: [], v: -16, volumen: 1, duracion: 30, ajustes: ajustes)
        try igual(sinVoz.count, 2)
        try cerca(dB(sinVoz, 5), -12, 0.01)
        // Una voz que pasa del borde se recorta a [0, D].
        let borde = curvaMusica(voz: [IntervaloVoz(inicio: 0, fin: 1), IntervaloVoz(inicio: 29.9, fin: 31)], v: -20, volumen: 1,
                                duracion: 30, ajustes: ajustes)
        try esperar(borde.first?.t == 0 && borde.last?.t == 30, "extremos \(borde.first?.t ?? -1) \(borde.last?.t ?? -1)")
        try cerca(dB(borde, 0), -24, 0.01)
        try cerca(dB(borde, 30), -24, 0.01)
        try esperar(borde.allSatisfy { $0.t >= 0 && $0.t <= 30 }, "fuera de [0, D]")
        try esperar(zip(borde, borde.dropFirst()).allSatisfy { $0.t <= $1.t }, "desordenados")
    }

    prueba("curva: video de 2 h") {
        let voz = (0..<1200).map { IntervaloVoz(inicio: Double($0) * 6, fin: Double($0) * 6 + 3) }
        let c = curvaMusica(voz: voz, v: -20, volumen: 1, duracion: 7200, ajustes: ajustes)
        try esperar(c.count < 50_000, "\(c.count) puntos")
        try esperar(c.count > 1000, "muy pocos puntos: \(c.count)")
        try esperar(zip(c, c.dropFirst()).allSatisfy { $0.t <= $1.t }, "desordenados")
        try esperar(c.allSatisfy { $0.valor <= 1 && $0.valor >= 0 }, "valor fuera de rango")
        try esperar((c.last?.t ?? 0) <= 7200, "pasa de D")
        try esperar(c.allSatisfy { $0.t.isFinite && $0.valor.isFinite }, "no finito")
    }
}
