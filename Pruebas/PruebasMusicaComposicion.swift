import Foundation
import AVFoundation

// La música de fondo en la composición de la vista previa (y de la exportación) y la regla con que entra un archivo nuevo
// mientras se reproduce. La música de prueba es un tono de 997 Hz escrito con `EscritorMusica`.

private func pedazo(_ i: Double, _ f: Double) -> Pedazo {
    Pedazo(inicio: i, fin: f, cortado: false, velocidad: 1, sonido: .automatico)
}

/// Sin micrófono: sin intervalos de voz ni niveles (V es `vSinVoz`).
private let actividadMuda = ActividadVoz(segmentos: [], intervalos: [], vCruda: nil)

private func receta(semilla: UInt32 = 42, encendida: Bool = true, volumen: Double = 1) -> MusicaProyecto {
    var m = MusicaProyecto(estilo: "lofi", version: 1, semilla: semilla)
    m.encendida = encendida
    m.volumen = volumen
    return m
}

private func archivoMusica(segundos: Double, semilla: UInt32 = 42) -> ArchivoMusica {
    ArchivoMusica(estilo: "lofi", version: 1, semilla: semilla, cuadros: cuadrosMusica(segundos))
}

/// La ganancia de pausa con V = −16 (sin voz): −12 dB.
private let gananciaPausa = pow(10, -12.0 / 20)

/// El volumen de la pista `id` en el tiempo 0 según `mezcla` (`getVolumeRamp`); nil si la pista no está en la mezcla.
private func volumenEnCero(_ mezcla: AVAudioMix?, _ id: CMPersistentTrackID) -> Float? {
    guard let par = mezcla?.inputParameters.first(where: { $0.trackID == id }) else { return nil }
    var inicio: Float = -1, fin: Float = -1
    var rango = CMTimeRange()
    guard par.getVolumeRamp(for: .zero, startVolume: &inicio, endVolume: &fin, timeRange: &rango) else { return nil }
    return inicio
}

/// Escribe todo el largo de `a` como un tono de 997 Hz (amplitud 0,2, L = R) en `<carpeta>/musica/<a.nombre>`.
private func escribirMusica(_ carpeta: URL, _ a: ArchivoMusica, amplitud: Double = 0.2) throws -> URL {
    let dir = carpeta.appendingPathComponent(ArchivoMusica.carpeta)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let url = dir.appendingPathComponent(a.nombre)
    let e = try EscritorMusica(url: url)
    let tono = (0..<a.cuadros).map { Float(amplitud * sin(2 * Double.pi * 997 * Double($0) / 48_000)) }
    try tono.withUnsafeBufferPointer { try e.escribir($0.baseAddress!, $0.baseAddress!, a.cuadros) }
    e.cerrar()
    return url
}

/// Carpeta con pantalla de `duracion` s (pantallaInicio 1000) y, si se pide, un micrófono de 440 Hz desde el comienzo.
private func carpetaMusica(_ nombre: String, duracion: Double, conMicrofono: Bool = false) throws -> URL {
    let c = try prepararCarpeta("musica-\(nombre)", pantalla: [(0, azul)], duracion: duracion)
    if conMicrofono {
        var e = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
        try escribirAudioPrueba(c.appendingPathComponent("microfono.mov"), frecuencia: 440, duracion: duracion, inicio: 1000)
        e.microfonoInicio = 1000
        try e.guardar(c.appendingPathComponent("eventos.json"))
    }
    return c
}

/// La composición de toda la grabación a ×1, sin video, con `musica`; `audio` cambia el audio del proyecto antes.
private func componer(_ c: URL, musica: PistaMusica?, musicaSiempre: Bool = false,
                      audio: (inout AudioProyecto) -> Void = { _ in }) throws -> (comp: ComposicionEditada, audio: AudioProyecto, mapa: MapaTiempo) {
    let e = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
    var p = try Proyecto.cargar(c.appendingPathComponent("proyecto.json"), eventos: e)
    p.contenido = normalizarContenido([pedazo(0, e.duracion)], duracion: e.duracion)
    audio(&p.audio)
    let mapa = MapaTiempo(contenido: p.contenido, duracion: e.duracion)
    let comp = try ComposicionEditada(proyecto: p, eventos: e, carpeta: c, mapa: mapa, conVideo: false,
                                      musica: musica, musicaSiempre: musicaSiempre)
    return (comp, p.audio, mapa)
}

/// RMS de una mezcla mono a 48 kHz entre `desde` y `hasta`.
private func energia(_ m: [Float], desde: Double, hasta: Double) -> Double {
    let a = max(0, Int(desde * 48_000)), b = min(m.count, Int(hasta * 48_000))
    guard b > a else { return 0 }
    var suma = 0.0
    for i in a..<b { suma += Double(m[i]) * Double(m[i]) }
    return (suma / Double(b - a)).squareRoot()
}

/// Máximo absoluto de una mezcla mono a 48 kHz entre `desde` y `hasta`.
private func pico(_ m: [Float], desde: Double, hasta: Double) -> Double {
    let a = max(0, Int(desde * 48_000)), b = min(m.count, Int(hasta * 48_000))
    guard b > a else { return 0 }
    return Double(m[a..<b].reduce(0) { max($0, abs($1)) })
}

/// La mayor diferencia absoluta entre dos mezclas (infinita si no tienen el mismo largo).
private func diferenciaMaxima(_ a: [Float], _ b: [Float]) -> Float {
    guard a.count == b.count else { return .infinity }
    var m: Float = 0
    for k in a.indices { m = max(m, abs(a[k] - b[k])) }
    return m
}

private func dB(_ x: Double) -> Double { 20 * log10(x) }

/// Simulación de la vista previa con ticks de 0,1 s a ×1 desde 0 y D = 300: la receta se enciende en 0, el adelanto
/// (P = 60) llega en 2 s y el completo en `completoLlega`. Cada tick, lo que llegó espera hasta que `entraYa` lo deja
/// entrar. Devuelve en qué segundos entró cada archivo y cuántas entradas fueron sonando (cortes).
private func simularEntradas(completoLlega: Double, sonando: Bool) -> (entradas: [Double], cortes: Int) {
    let d = 300.0
    let r = receta()
    let identidad = archivoMusica(segundos: d)
    func pista(_ hasta: Double, _ nombre: String) -> PistaMusica {
        PistaMusica(archivo: URL(fileURLWithPath: "/no-existe/\(nombre)"), identidad: identidad, validaHasta: hasta,
                    actividad: actividadMuda)
    }
    var enUso: PistaMusica?
    var pendiente: PistaMusica?
    var entradas: [Double] = []
    var cortes = 0
    for k in 0...Int(d * 10) {
        let t = Double(k) / 10
        let cabezal = sonando ? t : 0
        if k == 20 { pendiente = pista(60, identidad.nombreAdelanto) }
        if k == Int((completoLlega * 10).rounded()) { pendiente = pista(identidad.segundos, identidad.nombre) }
        guard let nueva = pendiente else { continue }
        let delante = musicaValidaDelante(enUso, receta: r, cabezalFinal: cabezal)
        if ReglaMusicaPrevia.entraYa(reproduciendo: sonando, enBucle: false, validaDelante: delante) {
            enUso = nueva
            pendiente = nil
            entradas.append(t)
            if sonando { cortes += 1 }
        }
    }
    return (entradas, cortes)
}

func pruebasMusicaComposicion() {
    pruebasMusicaExportacion()
    prueba("composición: música encendida sin voz ni apps") {
        let c = try carpetaMusica("sola", duracion: 6)
        let a = archivoMusica(segundos: 6)
        let url = try escribirMusica(c, a)
        let pista = PistaMusica(archivo: url, identidad: a, validaHasta: a.segundos, actividad: actividadMuda)
        let (comp, _, _) = try componer(c, musica: pista) { $0.musica = receta() }
        try igual(comp.composicion.tracks(withMediaType: .audio).count, 1)
        try esperar(comp.mezclaAudio != nil, "sin mezclaAudio")
        try igual(comp.pistasDeMezcla.map(\.esMusica), [true])
        try igual(comp.pistasDeMezcla.first?.volumen, 1)
        try igual(comp.pistaMusica, pista)
        try esperar(comp.memoriaMusica != nil, "sin memoria de la música")
        // La referencia por el mismo camino: el archivo solo, en la misma composición, con una mezcla sin envolvente.
        let referencia = energia(try leerMezcla(comp, mezcla: AVMutableAudioMix()), desde: 1, hasta: 5)
        try esperar(referencia > 0.01, "la referencia mide silencio: \(referencia)")
        let musica = energia(try leerMezcla(comp), desde: 1, hasta: 5)
        try cerca(dB(musica / referencia), -12, 0.2)
        // El volumen de Apps no toca la música.
        let (conAppsBajas, _, _) = try componer(c, musica: pista) {
            $0.musica = receta()
            $0.general.volumenApps = 0.2
        }
        try igual(conAppsBajas.pistasDeMezcla.first?.volumen, 1)
        let conApps = energia(try leerMezcla(conAppsBajas), desde: 1, hasta: 5)
        try cerca(dB(conApps / musica), 0, 0.01)
    }

    prueba("composición: la exportación no lleva la música apagada") {
        // Con voz: la misma cantidad de pistas que sin música.
        let cv = try carpetaMusica("apagada-voz", duracion: 4, conMicrofono: true)
        let av = archivoMusica(segundos: 4)
        let pistaVoz = PistaMusica(archivo: try escribirMusica(cv, av), identidad: av, validaHasta: av.segundos,
                                   actividad: actividadMuda)
        let sinMusica = try componer(cv, musica: nil).comp
        let exportacion = try componer(cv, musica: pistaVoz) { $0.musica = receta(encendida: false) }.comp
        try igual(exportacion.pistasDeMezcla.count, sinMusica.pistasDeMezcla.count)
        try igual(exportacion.composicion.tracks(withMediaType: .audio).count,
                  sinMusica.composicion.tracks(withMediaType: .audio).count)
        try esperar(!exportacion.pistasDeMezcla.contains { $0.esMusica }, "la exportación apagada lleva la música")
        try esperar(exportacion.pistaMusica == nil && exportacion.memoriaMusica == nil, "la música apagada quedó registrada")
        // Sin voz: con musicaSiempre la pista está y la mezcla da silencio.
        let c = try carpetaMusica("apagada", duracion: 4)
        let a = archivoMusica(segundos: 4)
        let pista = PistaMusica(archivo: try escribirMusica(c, a), identidad: a, validaHasta: a.segundos, actividad: actividadMuda)
        let (previa, audio, mapa) = try componer(c, musica: pista, musicaSiempre: true) { $0.musica = receta(encendida: false) }
        try igual(previa.pistasDeMezcla.map(\.esMusica), [true])
        try igual(previa.pistaMusica, pista)
        let deExportacion = pico(try leerMezcla(previa), desde: 0, hasta: 4)
        try esperar(deExportacion < 1e-6, "la mezcla de exportación suena: \(deExportacion)")
        guard let mc = previa.mezclaCompartida(para: audio, mapa: mapa) else { throw Falla(description: "sin mezcla compartida") }
        let compartida = pico(try leerMezcla(previa, mezcla: mc.mezcla), desde: 0, hasta: 4)
        try esperar(compartida < 1e-6, "la mezcla compartida suena: \(compartida)")
    }

    prueba("composición: validaHasta y fundido") {
        let c = try carpetaMusica("fundido", duracion: 8)
        let a = archivoMusica(segundos: 12)
        let url = try escribirMusica(c, a)
        let pista = PistaMusica(archivo: url, identidad: a, validaHasta: 5, actividad: actividadMuda)
        let (comp, audio, mapa) = try componer(c, musica: pista) { $0.musica = receta() }
        guard let memoria = comp.memoriaMusica, let id = comp.pistasDeMezcla.first(where: \.esMusica)?.id,
              let destino = comp.composicion.track(withTrackID: id) else { throw Falla(description: "sin pista de música") }
        try cerca(destino.timeRange.end.seconds, 5, 1.0 / 48_000)
        let e = memoria.envolvente(audio, mapa: mapa)
        for t in [5.0, 5.001, 5.5, 6, 7.9, 8] { try igual(e.ganancia(en: t), 0) }
        try cerca(e.ganancia(en: 4.95) / gananciaPausa, 0.5, 0.05)
        for t in [0.0, 1, 4.5, 4.89] { try cerca(e.ganancia(en: t), gananciaPausa, 1e-9) }
        let m = try leerMezcla(comp)
        try esperar(energia(m, desde: 1, hasta: 4) > 0.01, "la música no suena antes del fundido")
        try esperar(pico(m, desde: 5, hasta: 8) == 0, "después de 5 s suena: \(pico(m, desde: 5, hasta: 8))")
        // Con todo el archivo válido, la pista llega hasta el final del video (más corto que el archivo) y no hay fundido.
        let entera = PistaMusica(archivo: url, identidad: a, validaHasta: a.segundos, actividad: actividadMuda)
        let (larga, audioLarga, mapaLarga) = try componer(c, musica: entera) { $0.musica = receta() }
        guard let idLarga = larga.pistasDeMezcla.first(where: \.esMusica)?.id,
              let pistaLarga = larga.composicion.track(withTrackID: idLarga),
              let memoriaLarga = larga.memoriaMusica else { throw Falla(description: "sin pista de música entera") }
        try cerca(pistaLarga.timeRange.end.seconds, 8, 1.0 / 48_000)
        try cerca(memoriaLarga.envolvente(audioLarga, mapa: mapaLarga).ganancia(en: 7.99), gananciaPausa, 1e-9)
    }

    prueba("composición: la música falla aparte") {
        let c = try carpetaMusica("falla", duracion: 4, conMicrofono: true)
        let a = archivoMusica(segundos: 4)
        let dir = c.appendingPathComponent(ArchivoMusica.carpeta)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(a.nombre)
        try Data("esto no es audio".utf8).write(to: url)
        let pista = PistaMusica(archivo: url, identidad: a, validaHasta: a.segundos, actividad: actividadMuda)
        let sinMusica = try componer(c, musica: nil) { $0.musica = receta() }.comp
        let conMusica = try componer(c, musica: pista) { $0.musica = receta() }.comp
        try igual(conMusica.pistasDeMezcla.count, sinMusica.pistasDeMezcla.count)
        try igual(conMusica.composicion.tracks(withMediaType: .audio).count,
                  sinMusica.composicion.tracks(withMediaType: .audio).count)
        try esperar(conMusica.pistaMusica == nil && conMusica.memoriaMusica == nil, "la música que falló quedó registrada")
        let voz = try leerMezcla(sinMusica)
        try esperar(energia(voz, desde: 1, hasta: 3) > 0.01, "la voz no suena")
        let d = diferenciaMaxima(voz, try leerMezcla(conMusica))
        try esperar(d < 1e-6, "la voz cambió: \(d)")
        let tecnicos = conMusica.avisos.compactMap { aviso -> String? in
            if case .tecnico(let t) = aviso { return t } else { return nil }
        }
        try esperar(tecnicos.contains { $0.hasPrefix("Se exportó sin música: ") }, "sin aviso técnico: \(conMusica.avisos)")
    }

    prueba("composición: sin el tap de la música, su pista queda en 0") {
        let c = try carpetaMusica("sin-tap", duracion: 4)
        let a = archivoMusica(segundos: 4)
        let pista = PistaMusica(archivo: try escribirMusica(c, a), identidad: a, validaHasta: a.segundos, actividad: actividadMuda)
        let e = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
        var p = try Proyecto.cargar(c.appendingPathComponent("proyecto.json"), eventos: e)
        p.contenido = normalizarContenido([pedazo(0, e.duracion)], duracion: e.duracion)
        p.audio.musica = receta()
        let mapa = MapaTiempo(contenido: p.contenido, duracion: e.duracion)
        let comp = try ComposicionEditada(proyecto: p, eventos: e, carpeta: c, mapa: mapa, conVideo: false, musica: pista,
                                          musicaSiempre: true, crearTapMusica: { _ in nil })
        guard let id = comp.pistasDeMezcla.first(where: \.esMusica)?.id else { throw Falla(description: "sin pista de música") }
        try igual(volumenEnCero(comp.mezclaAudio, id), 0)
        let deExportacion = pico(try leerMezcla(comp), desde: 0, hasta: 4)
        try esperar(deExportacion < 1e-6, "la mezcla de exportación suena: \(deExportacion)")
        guard let mc = comp.mezclaCompartida(para: p.audio, mapa: mapa) else { throw Falla(description: "sin mezcla compartida") }
        try igual(volumenEnCero(mc.mezcla, id), 0)
        let compartida = pico(try leerMezcla(comp, mezcla: mc.mezcla), desde: 0, hasta: 4)
        try esperar(compartida < 1e-6, "la mezcla compartida suena: \(compartida)")
        try esperar(comp.avisos.contains { esAviso($0, "Se exportó sin música: no se pudo mezclar la música.") }, "\(comp.avisos)")
    }

    prueba("composición: la música cambia en vivo") {
        var base = AudioProyecto()
        base.musica = receta()
        func con(_ f: (inout MusicaProyecto) -> Void) -> AudioProyecto { var a = base; f(&a.musica!); return a }
        try esperar(seCambiaEnVivo(base, con { $0.encendida = false }), "encendida")
        try esperar(seCambiaEnVivo(base, con { $0.volumen = 0.5 }), "volumen")
        try esperar(seCambiaEnVivo(base, con { $0.semilla = 7 }), "semilla")
        var general = base
        general.general.volumenMicrofono = 0.5
        try esperar(!seCambiaEnVivo(base, general), "general")

        let c = try carpetaMusica("en-vivo", duracion: 4)
        let a = archivoMusica(segundos: 4)
        let pista = PistaMusica(archivo: try escribirMusica(c, a), identidad: a, validaHasta: a.segundos, actividad: actividadMuda)
        let (comp, audio, mapa) = try componer(c, musica: pista, musicaSiempre: true) { $0.musica = receta() }
        guard let mc = comp.mezclaCompartida(para: audio, mapa: mapa) else { throw Falla(description: "sin mezcla compartida") }
        try esperar(mc.musica != nil, "la mezcla compartida no trae la fuente de la música")
        try igual(mc.pistaMusica, pista)
        try esperar(mc.memoriaMusica === comp.memoriaMusica, "otra memoria")
        let mezclaAntes = mc.mezcla
        let encendida = try leerMezcla(comp, mezcla: mc.mezcla)
        try esperar(energia(encendida, desde: 1, hasta: 3) > 0.01, "encendida no suena")
        var apagado = audio
        apagado.musica?.encendida = false
        mc.actualizar(apagado, mapa: mapa)
        let apagada = pico(try leerMezcla(comp, mezcla: mc.mezcla), desde: 0, hasta: 4)
        try esperar(apagada < 1e-6, "apagada suena: \(apagada)")
        mc.actualizar(audio, mapa: mapa)
        let otraVez = try leerMezcla(comp, mezcla: mc.mezcla)
        let d = diferenciaMaxima(encendida, otraVez)
        try esperar(d < 1e-6, "al volver a encender cambió: \(d)")
        try esperar(mc.mezcla === mezclaAntes, "la mezcla se reemplazó")
    }

    prueba("composición: misma previa con otra música") {
        func proyecto(_ cambiar: (inout Proyecto) -> Void = { _ in }) -> Proyecto {
            var p = Proyecto(estilo: .porDefecto, zooms: [], camara: [], salida: Salida(ancho: 384, alto: 216, fps: 60, codec: .h264))
            cambiar(&p)
            return p
        }
        let a = archivoMusica(segundos: 10)
        let pista = PistaMusica(archivo: URL(fileURLWithPath: "/no-existe/\(a.nombre)"), identidad: a, validaHasta: 10,
                                actividad: actividadMuda)
        let base = proyecto()
        try esperar(mismaComposicionPrevia(base, base, musicaA: pista, musicaB: pista), "la misma música")
        var otroArchivo = pista
        otroArchivo.archivo = URL(fileURLWithPath: "/no-existe/\(a.nombreAdelanto)")
        try esperar(!mismaComposicionPrevia(base, base, musicaA: pista, musicaB: otroArchivo), "otro archivo")
        var otraValida = pista
        otraValida.validaHasta = 9
        try esperar(!mismaComposicionPrevia(base, base, musicaA: pista, musicaB: otraValida), "otro validaHasta")
        try esperar(!mismaComposicionPrevia(base, base, musicaA: nil, musicaB: pista), "sin música y con música")
        // Sin pistas, lo de hoy.
        try esperar(mismaComposicionPrevia(base, base), "iguales")
        try esperar(mismaComposicionPrevia(base, proyecto { $0.audio.musica = receta() }), "solo la receta")
        try esperar(!mismaComposicionPrevia(base, proyecto { $0.contenido = [pedazo(0, 1)] }), "contenido")
        try esperar(!mismaComposicionPrevia(base, proyecto { $0.audio.general.volumenMicrofono = 0.5 }), "audio general")
    }

    prueba("composición: receta distinta, música muda") {
        let a = archivoMusica(segundos: 10)
        let pista = PistaMusica(archivo: URL(fileURLWithPath: "/no-existe/\(a.nombre)"), identidad: a, validaHasta: a.segundos,
                                actividad: actividadMuda)
        let memoria = MemoriaBajadaMusica(pista: pista)
        let mapa = MapaTiempo.identidad(duracion: 10)
        var audio = AudioProyecto()
        audio.musica = receta()
        try cerca(memoria.envolvente(audio, mapa: mapa).ganancia(en: 5), gananciaPausa, 1e-9)
        var otraVersion = receta(); otraVersion.version = 2
        var otroEstilo = receta(); otroEstilo.estilo = "ambient"
        for r in [receta(semilla: 7), otraVersion, otroEstilo, receta(encendida: false)] {
            audio.musica = r
            let e = memoria.envolvente(audio, mapa: mapa)
            for k in 0...100 { try igual(e.ganancia(en: Double(k) / 10), 0) }
        }
        audio.musica = nil
        try igual(memoria.envolvente(audio, mapa: mapa).ganancia(en: 5), 0)
    }

    prueba("composición: la memoria de la bajada solo se rehace con la voz") {
        let a = archivoMusica(segundos: 20)
        let actividad = ActividadVoz(segmentos: [SegmentoNiveles(enVideo: 0, recorte: 0,
                                                                 niveles: [UInt8](repeating: nivelEnByte(-30), count: 2000))],
                                     intervalos: [IntervaloVoz(inicio: 2, fin: 6), IntervaloVoz(inicio: 12, fin: 15)], vCruda: -30)
        let pista = PistaMusica(archivo: URL(fileURLWithPath: "/no-existe/\(a.nombre)"), identidad: a, validaHasta: a.segundos,
                                actividad: actividad)
        let memoria = MemoriaBajadaMusica(pista: pista)
        let mapa = MapaTiempo.identidad(duracion: 20)
        /// La curva de la memoria es la que dan `vozQueSeOye`, `sonoridadVoz` y `curvaMusica` llamadas de nuevo.
        func comoSinMemoria(_ x: AudioProyecto, _ m: MapaTiempo, linea: Int = #line) throws {
            let voz = vozQueSeOye(actividad, audio: x, mapa: m, ajustes: .deSeer)
            let v = sonoridadVoz(actividad, audio: x, mapa: m, ajustes: .deSeer)
            let esperada = Envolvente(curva: curvaMusica(voz: voz, v: v, volumen: x.musica?.volumen ?? 1, duracion: m.duracionFinal,
                                                         ajustes: .deSeer))
            let e = memoria.envolvente(x, mapa: m)
            for k in 0...200 { try cerca(e.ganancia(en: Double(k) / 10), esperada.ganancia(en: Double(k) / 10), 1e-12, linea: linea) }
        }
        var audio = AudioProyecto()
        audio.musica = receta()
        try comoSinMemoria(audio, mapa)
        try igual(memoria.calculos, 1)
        // Apps (volumen, silencio y tramos), Limpiar voz y la receta no la invalidan: un arrastre de Apps no recalcula nada.
        audio.general.volumenApps = 0.3
        audio.apps = [TramoAudio(inicio: 1, fin: 3, volumen: 1.5)]
        try comoSinMemoria(audio, mapa)
        audio.general.silencioApps = true
        audio.limpiarVoz = true
        audio.limpiarVozCuanto = 0.3
        audio.musica?.volumen = 1.5
        try comoSinMemoria(audio, mapa)
        try igual(memoria.calculos, 1)
        // Cada cosa de la voz sí, y los tramos del mapa también.
        audio.voz = [TramoAudio(inicio: 3, fin: 5, volumen: 0.5)]
        try comoSinMemoria(audio, mapa)
        try igual(memoria.calculos, 2)
        audio.gananciasVoz = [GananciaVoz(inicio: 0, fin: 20, ganancia: 2)]
        try comoSinMemoria(audio, mapa)
        try igual(memoria.calculos, 3)
        audio.emparejarVolumen = true
        try comoSinMemoria(audio, mapa)
        try igual(memoria.calculos, 4)
        audio.general.volumenMicrofono = 0.5
        try comoSinMemoria(audio, mapa)
        try igual(memoria.calculos, 5)
        let otroMapa = MapaTiempo(contenido: [pedazo(0, 10), Pedazo(inicio: 10, fin: 20, cortado: false, velocidad: 2,
                                                                     sonido: .automatico)], duracion: 20)
        try comoSinMemoria(audio, otroMapa)
        try igual(memoria.calculos, 6)
        audio.general.silencioMicrofono = true
        try comoSinMemoria(audio, otroMapa)
        try igual(memoria.calculos, 7)
    }

    prueba("regla previa: cuándo entra") {
        try igual(ReglaMusicaPrevia.margen, 3)
        for v in [0.0, 2.9, 3, 10, 1000] {
            try esperar(ReglaMusicaPrevia.entraYa(reproduciendo: false, enBucle: false, validaDelante: v), "en pausa con \(v)")
            try esperar(ReglaMusicaPrevia.entraYa(reproduciendo: true, enBucle: true, validaDelante: v), "en bucle con \(v)")
        }
        try esperar(ReglaMusicaPrevia.entraYa(reproduciendo: true, enBucle: false, validaDelante: 2.9), "sonando con 2,9")
        try esperar(!ReglaMusicaPrevia.entraYa(reproduciendo: true, enBucle: false, validaDelante: 3), "sonando con 3")
        try esperar(!ReglaMusicaPrevia.entraYa(reproduciendo: true, enBucle: false, validaDelante: 10), "sonando con 10")
    }

    prueba("regla previa: música válida delante") {
        let a = archivoMusica(segundos: 300)
        let pista = PistaMusica(archivo: URL(fileURLWithPath: "/no-existe/\(a.nombreAdelanto)"), identidad: a, validaHasta: 60,
                                actividad: actividadMuda)
        try cerca(musicaValidaDelante(pista, receta: receta(), cabezalFinal: 20), 40, 1e-9)
        try igual(musicaValidaDelante(nil, receta: receta(), cabezalFinal: 20), 0)
        try igual(musicaValidaDelante(pista, receta: nil, cabezalFinal: 20), 0)
        try igual(musicaValidaDelante(pista, receta: receta(encendida: false), cabezalFinal: 20), 0)
        try igual(musicaValidaDelante(pista, receta: receta(semilla: 7), cabezalFinal: 20), 0)
        try igual(musicaValidaDelante(pista, receta: receta(volumen: 0), cabezalFinal: 20), 0)
        // Lo válido nunca es negativo: con el cabezal pasado de validaHasta, 0.
        try igual(musicaValidaDelante(pista, receta: receta(), cabezalFinal: 60), 0)
        try igual(musicaValidaDelante(pista, receta: receta(), cabezalFinal: 75), 0)
    }

    prueba("regla previa: sonando, como mucho dos entradas") {
        let llegaPronto = simularEntradas(completoLlega: 20, sonando: true)
        try igual(llegaPronto.cortes, 2)
        try igual(llegaPronto.entradas.count, 2)
        try cerca(llegaPronto.entradas[0], 2, 1e-9)
        try cerca(llegaPronto.entradas[1], 57, 0.2)
        let llegaTarde = simularEntradas(completoLlega: 70, sonando: true)
        try igual(llegaTarde.cortes, 2)
        try igual(llegaTarde.entradas.count, 2)
        try cerca(llegaTarde.entradas[1], 70, 1e-9)
        let enPausa = simularEntradas(completoLlega: 20, sonando: false)
        try igual(enPausa.entradas.count, 2)
        try igual(enPausa.cortes, 0)
    }

    prueba("transición: tras cambiar el largo") {
        let a = archivoMusica(segundos: 120)
        let enUso = PistaMusica(archivo: URL(fileURLWithPath: "/no-existe/\(a.nombre)"), identidad: a, validaHasta: 120,
                                actividad: actividadMuda)
        let corta = pistaTrasEdicion(enUso, inicioCadenciaViejo: 100, inicioCadenciaNuevo: 80)
        try cerca(corta.validaHasta, 79.9, 1e-9)
        try igual(corta.archivo, enUso.archivo)
        try igual(corta.identidad, enUso.identidad)
        try cerca(pistaTrasEdicion(enUso, inicioCadenciaViejo: 100, inicioCadenciaNuevo: 130).validaHasta, 99.9, 1e-9)
        // Aplicada dos veces seguidas no sube.
        let dosVeces = pistaTrasEdicion(corta, inicioCadenciaViejo: 100, inicioCadenciaNuevo: 80)
        try esperar(dosVeces.validaHasta <= corta.validaHasta, "subió: \(dosVeces.validaHasta)")
        let deVuelta = pistaTrasEdicion(corta, inicioCadenciaViejo: 80, inicioCadenciaNuevo: 130)
        try esperar(deVuelta.validaHasta <= corta.validaHasta, "subió al alargar: \(deVuelta.validaHasta)")
        // Lo válido nunca es negativo: una cadencia que empieza antes del margen deja 0.
        try igual(pistaTrasEdicion(enUso, inicioCadenciaViejo: 100, inicioCadenciaNuevo: 0.05).validaHasta, 0)
        try igual(pistaTrasEdicion(enUso, inicioCadenciaViejo: 0, inicioCadenciaNuevo: 0).validaHasta, 0)
    }

    prueba("estado de la música: video corto") {
        var jazz = receta()
        jazz.estilo = "jazz"
        // Con D < 10 manda `.videoCorto`: encendida, preparando, con falla, apagada, sin receta o con un estilo desconocido.
        for r in [receta(), receta(encendida: false), jazz, nil] as [MusicaProyecto?] {
            for (preparando, fallo) in [(true, false), (false, false), (false, true), (true, true)] {
                try igual(estadoMusica(receta: r, duracionFinal: 9.99, preparando: preparando, avance: 0.4, fallo: fallo),
                          .videoCorto)
            }
        }
        try igual(estadoMusica(receta: receta(), duracionFinal: 0, preparando: false, avance: nil, fallo: false), .videoCorto)
        // Con D = 10, lo demás.
        try igual(estadoMusica(receta: receta(), duracionFinal: 10, preparando: true, avance: 0.4, fallo: false), .preparando(0.4))
        try igual(estadoMusica(receta: receta(), duracionFinal: 10, preparando: true, avance: nil, fallo: false), .preparando(nil))
        try igual(estadoMusica(receta: receta(), duracionFinal: 10, preparando: false, avance: nil, fallo: false), .lista)
        try igual(estadoMusica(receta: receta(), duracionFinal: 10, preparando: false, avance: nil, fallo: true), .fallo)
        try igual(estadoMusica(receta: receta(), duracionFinal: 10, preparando: true, avance: 0.4, fallo: true), .fallo)
        try igual(estadoMusica(receta: receta(encendida: false), duracionFinal: 10, preparando: false, avance: nil, fallo: false),
                  .apagada)
        try igual(estadoMusica(receta: nil, duracionFinal: 10, preparando: false, avance: nil, fallo: false), .apagada)
    }

    prueba("estado de la música: estilo desconocido") {
        for estilo in ["jazz", ""] {
            var r = receta()
            r.estilo = estilo
            for (preparando, fallo) in [(true, false), (false, false), (false, true), (true, true)] {
                for avance in [nil, 0.4] as [Double?] {
                    try igual(estadoMusica(receta: r, duracionFinal: 30, preparando: preparando, avance: avance, fallo: fallo),
                              .estiloDesconocido)
                }
            }
            r.encendida = false
            try igual(estadoMusica(receta: r, duracionFinal: 30, preparando: true, avance: nil, fallo: false), .apagada)
        }
    }

    prueba("rebote del largo") {
        var r = Rebote(espera: 0.5)
        try igual(r.alVencer(ahora: 0), .nada)
        try igual(r.aviso(ahora: 0), .esperar(0.5))
        try igual(r.aviso(ahora: 0.3), .esperar(0.5))
        guard case .esperar(let falta) = r.alVencer(ahora: 0.5) else {
            throw Falla(description: "al vencer en 0,5 no esperó")
        }
        try cerca(falta, 0.3, 1e-9)
        try igual(r.alVencer(ahora: 0.8), .ahora)
        try igual(r.alVencer(ahora: 0.9), .nada)
        // Un aviso nuevo vuelve a empezar la espera.
        try igual(r.aviso(ahora: 2), .esperar(0.5))
        try igual(r.alVencer(ahora: 2.6), .ahora)
    }

    prueba("previa: la pista en uso tras cambiar el largo") {
        let a = archivoMusica(segundos: 12)
        let enUso = PistaMusica(archivo: URL(fileURLWithPath: "/no-existe/\(a.nombre)"), identidad: a, validaHasta: 12,
                                actividad: actividadMuda)
        var pedidas: [Int] = []
        func cadencia(_ x: ArchivoMusica) -> Double {
            pedidas.append(x.cuadros)
            return x.segundos - 2
        }
        // Del mismo largo queda como está, sin planear.
        try igual(musicaTrasCambioDeLargo(enUso, duracionFinal: 12, inicioCadencia: cadencia), enUso)
        try igual(pedidas, [])
        // Más corto, pero de 10 s o más: hasta 0,1 s antes de la cadencia que empiece primero.
        try cerca(musicaTrasCambioDeLargo(enUso, duracionFinal: 11, inicioCadencia: cadencia).validaHasta, 8.9, 1e-9)
        try igual(Set(pedidas), [cuadrosMusica(12), cuadrosMusica(11)])
        // Bajo 10 s no hay música: la pista queda muda.
        let corta = musicaTrasCambioDeLargo(enUso, duracionFinal: 9.5, inicioCadencia: cadencia)
        try igual(corta.validaHasta, 0)
        try igual(corta.identidad, enUso.identidad)
        try igual(musicaTrasCambioDeLargo(enUso, duracionFinal: 0, inicioCadencia: cadencia).validaHasta, 0)
    }

    prueba("previa: un archivo que espera entra solo si sigue disponible") {
        let a = archivoMusica(segundos: 300), b = archivoMusica(segundos: 290)
        func pista(_ x: ArchivoMusica, _ hasta: Double) -> PistaMusica {
            PistaMusica(archivo: URL(fileURLWithPath: "/no-existe/\(x.nombre)"), identidad: x, validaHasta: hasta,
                        actividad: actividadMuda)
        }
        let enUso = pista(a, 60), nueva = pista(a, 300), otroLargo = pista(b, 290)
        func paso(_ disponible: PistaMusica?, cabezal: Double, sonando: Bool) -> PasoMusicaEsperando {
            pasoMusicaEsperando(nueva, disponible: disponible, enUso: enUso, receta: receta(), cabezalFinal: cabezal,
                                reproduciendo: sonando, enBucle: false)
        }
        try igual(paso(nueva, cabezal: 10, sonando: false), .entra)
        try igual(paso(nueva, cabezal: 10, sonando: true), .espera)
        try igual(paso(nueva, cabezal: 58, sonando: true), .entra)
        // El modelo ya ofrece otro (el largo cambió) o nada: el que esperaba se descarta.
        try igual(paso(otroLargo, cabezal: 10, sonando: false), .descarta)
        try igual(paso(nil, cabezal: 10, sonando: false), .descarta)
    }

    prueba("música disponible: sin actividad no hay pista y la actividad no cambia") {
        let a = archivoMusica(segundos: 20)
        let completo = URL(fileURLWithPath: "/no-existe/\(a.nombre)")
        var m = MusicaRecibida()
        m.archivo = ArchivoRecibido(identidad: a, url: completo, hasta: nil)
        try igual(m.pista(receta: receta(), duracionFinal: 20), nil)
        try esperar(!m.lista(receta: receta(), duracionFinal: 20), "lista sin actividad")
        let primera = ActividadVoz(segmentos: [], intervalos: [IntervaloVoz(inicio: 1, fin: 2)], vCruda: -20)
        m.fijarActividad(primera)
        try igual(m.pista(receta: receta(), duracionFinal: 20),
                  PistaMusica(archivo: completo, identidad: a, validaHasta: a.segundos, actividad: primera))
        try esperar(m.lista(receta: receta(), duracionFinal: 20), "con completo y actividad no está lista")
        // Una vez fijada, la actividad no cambia: la pista armada sigue con la primera.
        let otra = ActividadVoz(segmentos: [], intervalos: [IntervaloVoz(inicio: 5, fin: 9)], vCruda: -30)
        m.fijarActividad(otra)
        try igual(m.actividad, primera)
        try igual(m.pista(receta: receta(), duracionFinal: 20)?.actividad, primera)
        // Un adelanto sirve hasta donde llega y no está listo.
        let adelanto = URL(fileURLWithPath: "/no-existe/\(a.nombreAdelanto)")
        m.archivo = ArchivoRecibido(identidad: a, url: adelanto, hasta: 12)
        try igual(m.pista(receta: receta(), duracionFinal: 20),
                  PistaMusica(archivo: adelanto, identidad: a, validaHasta: 12, actividad: primera))
        try esperar(!m.lista(receta: receta(), duracionFinal: 20), "lista con el adelanto")
        // De otra receta, de otro largo o sin receta: nada.
        try igual(m.pista(receta: receta(semilla: 7), duracionFinal: 20), nil)
        try igual(m.pista(receta: receta(), duracionFinal: 25), nil)
        try igual(m.pista(receta: nil, duracionFinal: 20), nil)
        m.archivo = nil
        try igual(m.pista(receta: receta(), duracionFinal: 20), nil)
    }

    prueba("pestaña Música: el estilo que se resalta sin receta") {
        try igual(estiloMusicaInicial(recordado: "ambient"), "ambient")
        try igual(estiloMusicaInicial(recordado: "lofi"), "lofi")
        try igual(estiloMusicaInicial(recordado: "epico"), "epico")
        try igual(estiloMusicaInicial(recordado: "jazz"), "lofi")
        try igual(estiloMusicaInicial(recordado: ""), "lofi")
        try igual(estiloMusicaInicial(recordado: nil), "lofi")
        // La receta nueva usa la misma regla.
        try igual(recetaTrasAccion(nil, .alternar, estiloRecordado: "ambient", semillaNueva: 5)?.estilo, "ambient")
        try igual(recetaTrasAccion(nil, .alternar, estiloRecordado: "jazz", semillaNueva: 5)?.estilo, "lofi")
    }

    prueba("pestaña Música: qué controles quedan activos") {
        let todos: [EstadoMusica] = [.apagada, .preparando(nil), .preparando(0.4), .lista, .fallo, .videoCorto, .estiloDesconocido]
        for e in todos {
            let corto = e == .videoCorto, desconocido = e == .estiloDesconocido
            try igual(e.interruptorActivo, !corto)
            try igual(e.estiloActivo, !corto)
            try igual(e.versionYVolumenActivos, !corto && !desconocido)
            try igual(e.notaEsAviso, e == .fallo || desconocido)
        }
    }
}


// MARK: Exportación con música (tarea 8)

/// Anota lo que recibe; se puede tocar desde cualquier hilo.
private final class Anotador<T>: @unchecked Sendable {
    private let c = NSLock()
    private var _v: [T] = []
    func agregar(_ x: T) { c.lock(); _v.append(x); c.unlock() }
    var todo: [T] { c.lock(); defer { c.unlock() }; return _v }
}

/// Carpeta de `duracion` s con micrófono en `voz` ((inicio, largo) en s; 220 Hz, amplitud 0,3, estéreo). Cada tramo es su
/// propio archivo: lo que queda entre ellos es silencio claro.
private func carpetaExp(_ nombre: String, duracion: Double, voz: [(Double, Double)] = []) throws -> URL {
    let c = try prepararCarpeta("exp-musica-\(nombre)", pantalla: [(0, azul)], duracion: duracion)
    guard !voz.isEmpty else { return c }
    var e = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
    for (k, (inicio, largo)) in voz.enumerated() {
        let archivo = k == 0 ? "microfono.mov" : "microfono-\(k + 1).mov"
        try escribirAudioPrueba(c.appendingPathComponent(archivo), frecuencia: 220, duracion: largo, inicio: 1000 + inicio,
                                amplitud: 0.3, canales: 2)
        if k == 0 { e.microfonoInicio = 1000 + inicio }
        else { e.microfonoSegmentos = (e.microfonoSegmentos ?? []) + [SegmentoAudio(archivo: archivo, inicio: 1000 + inicio)] }
    }
    try e.guardar(c.appendingPathComponent("eventos.json"))
    return c
}

private func ajustarMusica(_ c: URL, _ m: MusicaProyecto?) throws {
    let e = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
    var p = try Proyecto.cargar(c.appendingPathComponent("proyecto.json"), eventos: e)
    p.audio.musica = m
    try p.guardar(c.appendingPathComponent("proyecto.json"))
}

private func leerEstereo(_ url: URL) throws -> (l: [Float], r: [Float]) {
    let f = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
    guard f.processingFormat.channelCount == 2,
          let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 65_536) else {
        throw Falla(description: "el archivo no es estéreo: \(url.lastPathComponent)")
    }
    var l: [Float] = [], r: [Float] = []
    while f.framePosition < f.length {
        try f.read(into: b)
        if b.frameLength == 0 { break }
        let n = Int(b.frameLength)
        l += UnsafeBufferPointer(start: b.floatChannelData![0], count: n)
        r += UnsafeBufferPointer(start: b.floatChannelData![1], count: n)
    }
    return (l, r)
}

private func sonoridad(_ l: [Float], _ r: [Float]) -> Double? {
    var m = MedidorSonoridad(canales: 2)
    l.withUnsafeBufferPointer { lp in
        r.withUnsafeBufferPointer { rp in m.agregar([lp.baseAddress!, rp.baseAddress!], cuadros: min(l.count, r.count)) }
    }
    return m.integrada
}

/// Paso banda de 997 Hz con Q 10 (dos biquads en serie).
private func bandaDe997(_ x: [Float]) -> [Float] {
    let w0 = 2 * Double.pi * 997 / 48_000, alfa = sin(w0) / 20
    let b0 = alfa / (1 + alfa), b2 = -alfa / (1 + alfa)
    let a1 = -2 * cos(w0) / (1 + alfa), a2 = (1 - alfa) / (1 + alfa)
    var y = x
    for _ in 0..<2 {
        var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
        for i in y.indices {
            let u = Double(y[i])
            let s = b0 * u + b2 * x2 - a1 * y1 - a2 * y2
            x2 = x1; x1 = u; y2 = y1; y1 = s
            y[i] = Float(s)
        }
    }
    return y
}

private func nivelBanda(_ x: [Float], desde: Double, hasta: Double) -> Double {
    dB(energia(x, desde: desde, hasta: hasta))
}

/// El archivo de música de prueba, a −16 LUFS (se mide un tono de prueba y se escala).
private func escribirMusicaCalibrada(_ c: URL, _ a: ArchivoMusica) throws -> URL {
    let tono = (0..<(48_000 * 5)).map { Float(0.2 * sin(2 * Double.pi * 997 * Double($0) / 48_000)) }
    guard let l = sonoridad(tono, tono) else { throw Falla(description: "no medí el tono") }
    return try escribirMusica(c, a, amplitud: 0.2 * pow(10, (-16 - l) / 20))
}

private func pistasDelArchivo(_ url: URL) throws -> Int {
    try esperarAsyncPrueba { try await AVURLAsset(url: url).load(.tracks).count }
}

private func esAviso(_ a: Aviso, _ texto: String) -> Bool {
    if case .tecnico(let t) = a { return t == texto }
    return false
}

private func hayAvisoSinMusica(_ avisos: [Aviso]) -> Bool {
    avisos.contains { if case .tecnico(let t) = $0 { return t.hasPrefix("Se exportó sin música: ") }; return false }
}

/// Un generador que espera una puerta antes de cada bloque y anota qué archivos empezó, terminó y le cancelaron.
private final class GeneradorDeEspera: @unchecked Sendable {
    private let c = NSCondition()
    private var abierta = false
    private var _llamadas: [ArchivoMusica] = [], _completos: [ArchivoMusica] = [], _cancelados: [ArchivoMusica] = []
    var llamadas: [ArchivoMusica] { c.lock(); defer { c.unlock() }; return _llamadas }
    var completos: [ArchivoMusica] { c.lock(); defer { c.unlock() }; return _completos }
    var cancelados: [ArchivoMusica] { c.lock(); defer { c.unlock() }; return _cancelados }
    func abrir() { c.lock(); abierta = true; c.broadcast(); c.unlock() }
    func esperarLlamadas(_ n: Int) -> Bool { esperar { _llamadas.count >= n } }
    func esperarCompleto(_ a: ArchivoMusica) -> Bool { esperar { _completos.contains(a) } }
    /// Espera con el candado tomado: `cond` lee el estado interno, nunca los accesores públicos.
    private func esperar(_ cond: () -> Bool) -> Bool {
        c.lock(); defer { c.unlock() }
        let limite = Date().addingTimeInterval(30)
        while !cond() { if !c.wait(until: limite) { break } }
        return cond()
    }
    var generar: GenerarMusica {
        { [self] a, entregar, cancelado in
            c.lock(); _llamadas.append(a); c.broadcast(); c.unlock()
            let l = UnsafeMutablePointer<Float>.allocate(capacity: 4096)
            defer { l.deallocate() }
            var i = 0
            while i < a.cuadros {
                c.lock()
                let limite = Date().addingTimeInterval(30)
                while !abierta && c.wait(until: limite) {}
                c.unlock()
                if cancelado() {
                    c.lock(); _cancelados.append(a); c.broadcast(); c.unlock()
                    throw ErrorPreparador.cancelado
                }
                let n = min(4096, a.cuadros - i)
                for k in 0..<n { l[k] = Float(0.2 * sin(2 * Double.pi * 997 * Double(i + k) / 48_000)) }
                try entregar(l, l, n)
                i += n
            }
            c.lock(); _completos.append(a); c.broadcast(); c.unlock()
        }
    }
}

func pruebasMusicaExportacion() {
    prueba("exportación: la música a V − 12 y V − 20") {
        let d = 20.0
        let c = try carpetaExp("niveles", duracion: d, voz: [(2, 4), (14, 4)])
        let a = archivoMusica(segundos: d)
        let url = try escribirMusicaCalibrada(c, a)
        let referencia = try leerEstereo(url)
        guard let lufsMusica = sonoridad(referencia.l, referencia.r) else { throw Falla(description: "no medí la música") }
        try cerca(lufsMusica, -16, 0.5)
        let nivelReferencia = nivelBanda(bandaDe997(referencia.l), desde: 3, hasta: 5)
        try ajustarMusica(c, nil)
        let sinMusica = c.appendingPathComponent("sin.mp4")
        _ = try Exportador(carpeta: c).exportar(a: sinMusica)
        let voz = try leerEstereo(sinMusica)
        guard let v = sonoridad(voz.l, voz.r) else { throw Falla(description: "no medí la voz") }
        try ajustarMusica(c, receta())
        let conMusica = c.appendingPathComponent("con.mp4")
        let r = try Exportador(carpeta: c).exportar(a: conMusica)
        try esperar(!hayAvisoSinMusica(r.avisos), "\(r.avisos)")
        let mezcla = try leerEstereo(conMusica)
        let banda = bandaDe997(mezcla.l)
        let enPausa = lufsMusica + nivelBanda(banda, desde: 8, hasta: 13.5) - nivelReferencia
        let bajoVoz = lufsMusica + nivelBanda(banda, desde: 2.5, hasta: 5.5) - nivelReferencia
        try esperar(abs(enPausa - (v - 12)) <= 1.5, "pausa \(enPausa), esperado \(v - 12) (V \(v))")
        try esperar(abs(bajoVoz - (v - 20)) <= 1.5, "bajo la voz \(bajoVoz), esperado \(v - 20) (V \(v))")
    }
    prueba("exportación: la música falla y la voz queda") {
        let c = try carpetaExp("falla", duracion: 12, voz: [(2, 4)])
        try ajustarMusica(c, nil)
        let base = c.appendingPathComponent("base.mp4")
        _ = try Exportador(carpeta: c).exportar(a: base)
        try ajustarMusica(c, receta())
        let exportador = try Exportador(carpeta: c)
        exportador.prepararMusica = { _, _, _, _ in throw ErrorPreparador.noSeGenero }
        let salida = c.appendingPathComponent("falla.mp4")
        let r = try exportador.exportar(a: salida)
        try esperar(r.avisos.contains { esAviso($0, "Se exportó sin música: no se pudo generar la música.") }, "\(r.avisos)")
        let (a, b) = (try leerEstereo(base), try leerEstereo(salida))
        try igual(a.l.count, b.l.count)
        // Dos exportaciones del mismo material no siempre dan el mismo AAC bit a bit: la mezcla del sistema
        // puede variar el PCM en 2e-7 y el codificador lo lleva a 9e-5 como mucho (medido en un M4 con macOS 27).
        try esperar(diferenciaMaxima(a.l, b.l) < 3e-4 && diferenciaMaxima(a.r, b.r) < 3e-4, "la voz cambió")
        try esperar(energia(b.l, desde: 2.5, hasta: 5.5) > 0.05, "no hay voz")
    }
    prueba("exportación: apagada sale igual que sin receta") {
        let c = try carpetaExp("apagada", duracion: 12, voz: [(2, 4)])
        _ = try escribirMusicaCalibrada(c, archivoMusica(segundos: 12))
        let llamadas = Anotador<ArchivoMusica>()
        func exportar(_ m: MusicaProyecto?, _ nombre: String) throws -> URL {
            try ajustarMusica(c, m)
            let exportador = try Exportador(carpeta: c)
            exportador.prepararMusica = { a, _, _, _ in llamadas.agregar(a); throw ErrorPreparador.noSeGenero }
            let salida = c.appendingPathComponent(nombre)
            let r = try exportador.exportar(a: salida)
            try esperar(!hayAvisoSinMusica(r.avisos), "\(r.avisos)")
            return salida
        }
        let apagada = try exportar(receta(encendida: false), "apagada.mp4")
        let sinReceta = try exportar(nil, "sin.mp4")
        try esperar(llamadas.todo.isEmpty, "se pidió música: \(llamadas.todo)")
        let (a, b) = (try leerEstereo(apagada), try leerEstereo(sinReceta))
        try igual(a.l.count, b.l.count)
        // El mismo margen que en la prueba de arriba: lo que no puede pasar es que se cuele música, y eso daría
        // una diferencia mucho mayor.
        try esperar(diferenciaMaxima(a.l, b.l) < 3e-4 && diferenciaMaxima(a.r, b.r) < 3e-4, "no salen iguales")
        try igual(try pistasDelArchivo(apagada), try pistasDelArchivo(sinReceta))
    }
    prueba("exportación: pide la música que falta") {
        let c = try carpetaExp("pide", duracion: 12)
        try ajustarMusica(c, receta())
        let pedidos = Anotador<ArchivoMusica>()
        let avances = Anotador<Double>()
        let tramoMusica = Anotador<Int>()   // cuántos avances vio el llamador al terminar la espera
        let exportador = try Exportador(carpeta: c)
        exportador.prepararMusica = { a, carpeta, avance, _ in
            pedidos.agregar(a)
            for x in [0.2, 0.2, 0.6, 1.0] { avance(x) }
            tramoMusica.agregar(avances.todo.count)
            return try escribirMusica(carpeta, a)
        }
        let salida = c.appendingPathComponent("pide.mp4")
        let r = try exportador.exportar(a: salida) { avances.agregar($0) }
        try esperar(!hayAvisoSinMusica(r.avisos), "\(r.avisos)")
        try igual(pedidos.todo.map(\.cuadros), [cuadrosMusica(12)])
        let v = avances.todo
        try esperar(zip(v, v.dropFirst()).allSatisfy { $0 <= $1 }, "el avance bajó: \(v)")
        try esperar(v.contains { $0 > 0 && $0 < 0.9 } && v.last == 1, "avance: \(v)")
        // La música ocupa el primer 15 % de la barra (decisión 25) y el render sigue desde ahí.
        guard let n = tramoMusica.todo.first, n > 0, n < v.count else { throw Falla(description: "sin avances de la música: \(v)") }
        try esperar(v[n - 1] <= 0.15 + 1e-9, "la música pasó del 15 %: \(v[n - 1])")
        try esperar(v[n] >= v[n - 1] && v[n] >= 0.15 - 1e-9, "el render no arranca desde el 15 %: \(v[n])")
        let nivelSalida = try energiaAudio(salida, desde: 3, hasta: 8); try esperar(nivelSalida > 0.01, "el video no lleva música")
        // Cancelar mientras espera.
        let control = ControlExportacion()
        let espera = try Exportador(carpeta: c)
        espera.prepararMusica = { _, _, _, cancelado in
            let limite = Date().addingTimeInterval(15)
            while !cancelado() && Date() < limite { Thread.sleep(forTimeInterval: 0.01) }
            throw ErrorPreparador.cancelado
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { control.cancelar() }
        let cortada = c.appendingPathComponent("cortada.mp4")
        do {
            _ = try espera.exportar(a: cortada, control: control)
            throw Falla(description: "debía cancelarse")
        } catch ErrorExportador.cancelada {}
        try esperar(!FileManager.default.fileExists(atPath: cortada.path), "quedó el destino")
        let sobras = try FileManager.default.contentsOfDirectory(atPath: c.path).filter { $0.contains("parcial") }
        try esperar(sobras.isEmpty, "quedó un parcial: \(sobras)")
    }
    prueba("exportación: el mapa más corto pide su largo") {
        let c = try carpetaExp("mapa-corto", duracion: 10.5)
        var e = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
        e.duracion = 12
        try e.guardar(c.appendingPathComponent("eventos.json"))
        try ajustarMusica(c, receta())
        let pedidos = Anotador<ArchivoMusica>()
        let exportador = try Exportador(carpeta: c)
        exportador.prepararMusica = { a, carpeta, _, _ in pedidos.agregar(a); return try escribirMusica(carpeta, a) }
        let r = try exportador.exportar(a: c.appendingPathComponent("corto.mp4"))
        try esperar(!hayAvisoSinMusica(r.avisos), "\(r.avisos)")
        guard let pedido = pedidos.todo.first else { throw Falla(description: "no pidió música") }
        
        let pantalla = try duracionDe(c.appendingPathComponent("pantalla.mov"))
        let exportable = Exportador.duracionExportable(grabacion: 12, pantalla: pantalla, fps: 30)
        try igual(pedido.cuadros, cuadrosMusica(exportable))
        try esperar(pedido.cuadros != cuadrosMusica(12), "pidió el largo de la previa")
    }
    prueba("exportación: versión y estilo del pedido") {
        let c = try carpetaNueva("exp-musica-pedido")
        var m = MusicaProyecto(estilo: "lofi", version: 7, semilla: 5)
        m.encendida = true
        let version = estiloMusica("lofi")?.version ?? -1
        let cuadros = cuadrosMusica(12)
        func pedido(_ m: MusicaProyecto?, _ d: Double = 12) -> Result<ArchivoMusica, MotivoSinMusica>? {
            pedidoMusicaExportacion(m, duracionFinal: d, carpeta: c)
        }
        try esperar(pedido(m) == .success(ArchivoMusica(estilo: "lofi", version: version, semilla: 5, cuadros: cuadros)),
                    "sin completo: \(String(describing: pedido(m)))")
        let v7 = ArchivoMusica(estilo: "lofi", version: 7, semilla: 5, cuadros: cuadros)
        _ = try escribirMusica(c, v7)
        try esperar(pedido(m) == .success(v7), "con completo: \(String(describing: pedido(m)))")
        // Un completo de otro largo no sirve.
        try esperar(pedido(m, 13) == .success(ArchivoMusica(estilo: "lofi", version: version, semilla: 5, cuadros: cuadrosMusica(13))))
        var apagada = m
        apagada.encendida = false
        try esperar(pedido(apagada) == nil && pedido(nil) == nil, "apagada o sin receta")
        try esperar(pedido(m, 8) == .failure(.videoCorto), "corto")
        var jazz = MusicaProyecto(estilo: "jazz", version: 1, semilla: 1)
        jazz.encendida = true
        try esperar(pedido(jazz) == .failure(.estiloDesconocido), "jazz")
        // De punta a punta: sale sin música, con voz y con su aviso.
        let e = try carpetaExp("jazz", duracion: 12, voz: [(2, 4)])
        try ajustarMusica(e, jazz)
        let llamadas = Anotador<ArchivoMusica>()
        let exportador = try Exportador(carpeta: e)
        exportador.prepararMusica = { a, _, _, _ in llamadas.agregar(a); throw ErrorPreparador.noSeGenero }
        let salida = e.appendingPathComponent("jazz.mp4")
        let r = try exportador.exportar(a: salida)
        try esperar(llamadas.todo.isEmpty, "pidió música")
        try esperar(r.avisos.contains { esAviso($0, "Se exportó sin música: el estilo no está en esta versión de Seer.") }, "\(r.avisos)")
        let nivelSalida = try energiaAudio(salida, desde: 2.5, hasta: 5.5); try esperar(nivelSalida > 0.05, "no hay voz")
    }
    prueba("exportación: otra versión del catálogo suena, no sale muda") {
        // Receta v7 sin completo v7: el pedido es la versión del catálogo, y la curva debe seguirlo (decisión 26).
        let d = 12.0
        let c = try carpetaExp("version", duracion: d)
        var m = receta()
        m.version = 7
        try ajustarMusica(c, m)
        let pedidos = Anotador<ArchivoMusica>()
        let exportador = try Exportador(carpeta: c)
        exportador.prepararMusica = { a, carpeta, _, _ in pedidos.agregar(a); return try escribirMusicaCalibrada(carpeta, a) }
        let salida = c.appendingPathComponent("version.mp4")
        let r = try exportador.exportar(a: salida)
        try esperar(!hayAvisoSinMusica(r.avisos), "\(r.avisos)")
        try esperar(pedidos.todo.first.map { $0.version != 7 } == true, "pidió la v7: \(pedidos.todo)")
        let referencia = try leerEstereo(c.appendingPathComponent(ArchivoMusica.carpeta).appendingPathComponent(pedidos.todo[0].nombre))
        let nivelReferencia = nivelBanda(bandaDe997(referencia.l), desde: 3, hasta: 8)
        let mezcla = try leerEstereo(salida)
        // Sin voz V = −16 y la música queda a V − 12 = −28 LUFS: 12 dB bajo su archivo.
        let ganancia = nivelBanda(bandaDe997(mezcla.l), desde: 3, hasta: 8) - nivelReferencia
        try esperar(abs(ganancia + 12) <= 1.5, "la música quedó a \(ganancia) dB de su archivo, esperado −12")
        // El proyecto guardado no cambia.
        let e = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
        let guardado = try Proyecto.cargar(c.appendingPathComponent("proyecto.json"), eventos: e)
        try igual(guardado.audio.musica?.version, 7)
    }
    prueba("exportación: el completo que usa se rejuvenece y cancelar antes no pide música") {
        let c = try carpetaExp("usar", duracion: 12)
        let a = archivoMusica(segundos: 12)
        let url = try escribirMusicaCalibrada(c, a)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-3600)], ofItemAtPath: url.path)
        try ajustarMusica(c, receta())
        let r = try Exportador(carpeta: c).exportar(a: c.appendingPathComponent("usar.mp4"))
        try esperar(!hayAvisoSinMusica(r.avisos), "\(r.avisos)")
        let fecha = try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        try esperar(fecha.map { Date().timeIntervalSince($0) < 300 } == true, "el completo conserva su fecha vieja: \(String(describing: fecha))")
        // Cancelada antes de pedir: no se registra ningún pedido.
        let control = ControlExportacion()
        control.cancelar()
        let pedidos = Anotador<ArchivoMusica>()
        let cancelada = try Exportador(carpeta: c)
        cancelada.prepararMusica = { a, _, _, _ in pedidos.agregar(a); throw ErrorPreparador.noSeGenero }
        do {
            _ = try cancelada.exportar(a: c.appendingPathComponent("cancelada.mp4"), control: control)
            throw Falla(description: "debía cancelarse")
        } catch ErrorExportador.cancelada {}
        try esperar(pedidos.todo.isEmpty, "pidió música estando cancelada: \(pedidos.todo)")
    }
    prueba("exportación: un archivo de música ilegible avisa con una frase fija") {
        let c = try carpetaExp("ilegible", duracion: 12, voz: [(2, 4)])
        try ajustarMusica(c, receta())
        let exportador = try Exportador(carpeta: c)
        exportador.prepararMusica = { a, carpeta, _, _ in
            let dir = carpeta.appendingPathComponent(ArchivoMusica.carpeta)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appendingPathComponent("roto.m4a")
            try Data("esto no es audio".utf8).write(to: url)
            return url
        }
        let salida = c.appendingPathComponent("ilegible.mp4")
        let r = try exportador.exportar(a: salida)
        try esperar(r.avisos.contains { esAviso($0, "Se exportó sin música: no se pudo leer la música.") }, "\(r.avisos)")
        let nivelSalida = try energiaAudio(salida, desde: 2.5, hasta: 5.5)
        try esperar(nivelSalida > 0.05, "no hay voz")
    }
    prueba("exportación: sin el tap de la música sale sin música y avisa con una frase fija") {
        let c = try carpetaExp("sin-tap", duracion: 12, voz: [(2, 4)])
        _ = try escribirMusicaCalibrada(c, archivoMusica(segundos: 12))
        try ajustarMusica(c, nil)
        let base = c.appendingPathComponent("base.mp4")
        _ = try Exportador(carpeta: c).exportar(a: base)
        try ajustarMusica(c, receta())
        let exportador = try Exportador(carpeta: c)
        exportador.armarAudio = { p, e, carpeta, m, musica in
            try ComposicionEditada(proyecto: p, eventos: e, carpeta: carpeta, mapa: m, conVideo: false, musica: musica,
                                   crearTapMusica: { _ in nil })
        }
        let salida = c.appendingPathComponent("sin-tap.mp4")
        let r = try exportador.exportar(a: salida)
        try esperar(r.avisos.contains { esAviso($0, "Se exportó sin música: no se pudo mezclar la música.") }, "\(r.avisos)")
        let (a, b) = (try leerEstereo(base), try leerEstereo(salida))
        try igual(a.l.count, b.l.count)
        try esperar(diferenciaMaxima(a.l, b.l) < 3e-4 && diferenciaMaxima(a.r, b.r) < 3e-4, "suena la música o cambió la voz")
    }
    prueba("exportación: falla la actividad de voz") {
        let c = try carpetaExp("actividad", duracion: 12, voz: [(2, 4)])
        _ = try escribirMusicaCalibrada(c, archivoMusica(segundos: 12))
        try ajustarMusica(c, nil)
        let base = c.appendingPathComponent("base.mp4")
        _ = try Exportador(carpeta: c).exportar(a: base)
        try ajustarMusica(c, receta())
        let exportador = try Exportador(carpeta: c)
        exportador.cargarActividad = { _, _, _ in throw ErrorExportador.lectura("niveles rotos a propósito") }
        let salida = c.appendingPathComponent("actividad.mp4")
        let r = try exportador.exportar(a: salida)
        try esperar(hayAvisoSinMusica(r.avisos), "\(r.avisos)")
        try esperar(!r.avisos.contains { if case .tecnico(let t) = $0 { return t.contains("/") }; return false }, "lleva rutas: \(r.avisos)")
        let (a, b) = (try leerEstereo(base), try leerEstereo(salida))
        try igual(a.l.count, b.l.count)
        try esperar(diferenciaMaxima(a.l, b.l) < 3e-4, "la voz cambió")
    }
    prueba("exportación: video de menos de 10 s") {
        let c = try carpetaExp("corto", duracion: 8, voz: [(2, 4)])
        try ajustarMusica(c, receta())
        let llamadas = Anotador<ArchivoMusica>()
        let exportador = try Exportador(carpeta: c)
        exportador.prepararMusica = { a, _, _, _ in llamadas.agregar(a); throw ErrorPreparador.noSeGenero }
        let salida = c.appendingPathComponent("corto.mp4")
        let r = try exportador.exportar(a: salida)
        try esperar(llamadas.todo.isEmpty, "pidió música")
        try esperar(r.avisos.contains { esAviso($0, "Se exportó sin música: el video dura menos de 10 s.") }, "\(r.avisos)")
        let nivelSalida = try energiaAudio(salida, desde: 2.5, hasta: 5.5); try esperar(nivelSalida > 0.05, "no hay voz")
    }
    prueba("exportación: espera su música aunque el editor cambie de receta") {
        let c = try carpetaExp("editor", duracion: 12)
        try ajustarMusica(c, receta(semilla: 1))
        let x = ArchivoMusica(estilo: "lofi", version: 1, semilla: 1, cuadros: cuadrosMusica(12))
        let y = ArchivoMusica(estilo: "lofi", version: 1, semilla: 2, cuadros: cuadrosMusica(12))
        let gen = GeneradorDeEspera()
        let preparador = PreparadorMusica(generar: gen.generar)
        let editor = UUID()
        preparador.pedir(x, en: c, para: .editor(editor), cabezal: 0, aviso: { _ in })
        try esperar(gen.esperarLlamadas(1), "el generador no empezó X")
        let entro = Anotador<Bool>()
        let exportador = try Exportador(carpeta: c)
        exportador.prepararMusica = { a, carpeta, avance, cancelado in
            entro.agregar(true)
            return try preparador.esperar(a, en: carpeta, para: .exportacion(UUID()), avance: avance, cancelado: cancelado)
        }
        let resultado = Anotador<Result<ResultadoExportacion, Error>>()
        let hecho = DispatchSemaphore(value: 0)
        let salida = c.appendingPathComponent("editor.mp4")
        DispatchQueue.global().async {
            resultado.agregar(Result { try exportador.exportar(a: salida) })
            hecho.signal()
        }
        let limite = Date().addingTimeInterval(20)
        while entro.todo.isEmpty && Date() < limite { Thread.sleep(forTimeInterval: 0.01) }
        try esperar(!entro.todo.isEmpty, "la exportación no pidió la música")
        Thread.sleep(forTimeInterval: 0.3)
        preparador.pedir(y, en: c, para: .editor(editor), cabezal: 0, aviso: { _ in })
        gen.abrir()
        try esperar(hecho.wait(timeout: .now() + 60) == .success, "la exportación no terminó")
        let r = try resultado.todo[0].get()
        try esperar(!hayAvisoSinMusica(r.avisos), "\(r.avisos)")
        try esperar(gen.completos.contains(x) && !gen.cancelados.contains(x),
                    "X: completos \(gen.completos), cancelados \(gen.cancelados)")
        let nivelSalida = try energiaAudio(salida, desde: 3, hasta: 8); try esperar(nivelSalida > 0.01, "el video no lleva música")
        _ = gen.esperarCompleto(y)
    }
    prueba("exportación: retiene su música hasta terminar, fallar o cancelar") {
        let c = try carpetaExp("retiene", duracion: 12)
        let url = try escribirMusicaCalibrada(c, archivoMusica(segundos: 12))
        try ajustarMusica(c, receta())
        let prep = PreparadorMusica(generar: { _, _, _ in throw ErrorPreparador.noSeGenero })
        let durante = Anotador<Bool>()
        /// Un exportador que recibe `url` y anota, al armar el audio, si la tenía retenida; `antes` corre en ese momento.
        func exportador(antes: @escaping () throws -> Void = {}) throws -> Exportador {
            let x = try Exportador(carpeta: c)
            x.preparadorMusica = prep
            x.prepararMusica = { _, _, _, _ in url }
            let armar = x.armarAudio
            x.armarAudio = { p, e, carpeta, m, musica in
                durante.agregar(prep.retenido(url))
                try antes()
                return try armar(p, e, carpeta, m, musica)
            }
            return x
        }
        _ = try exportador().exportar(a: c.appendingPathComponent("bien.mp4"))
        try esperar(!prep.retenido(url), "sigue retenida al terminar")
        // Falla el audio: sale sin audio y la suelta igual.
        _ = try exportador(antes: { throw ErrorExportador.lectura("falla de prueba") }).exportar(a: c.appendingPathComponent("falla.mp4"))
        try esperar(!prep.retenido(url), "sigue retenida tras la falla")
        let control = ControlExportacion()
        do {
            _ = try exportador(antes: { control.cancelar() }).exportar(a: c.appendingPathComponent("cancelada.mp4"), control: control)
            throw Falla(description: "debía cancelarse")
        } catch ErrorExportador.cancelada {}
        try esperar(!prep.retenido(url), "sigue retenida al cancelar")
        try igual(durante.todo, [true, true, true])
    }
}
