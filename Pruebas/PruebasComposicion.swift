import Foundation
import AVFoundation

private func ped(_ i: Double, _ f: Double, _ v: Double = 1, cortado: Bool = false,
                 sonido: SonidoPedazo = .automatico) -> Pedazo {
    Pedazo(inicio: i, fin: f, cortado: cortado, velocidad: v, sonido: sonido)
}

private func ins(_ fuente: Double, _ duracion: Double, _ enFinal: Double, _ velocidad: Double) -> Insercion {
    Insercion(fuente: fuente, duracion: duracion, enFinal: enFinal, velocidad: velocidad)
}

private func cercaInserciones(_ a: [Insercion], _ b: [Insercion], linea: Int = #line) throws {
    let ok = a.count == b.count && zip(a, b).allSatisfy {
        abs($0.fuente - $1.fuente) < 1e-9 && abs($0.duracion - $1.duracion) < 1e-9
            && abs($0.enFinal - $1.enFinal) < 1e-9 && abs($0.velocidad - $1.velocidad) < 1e-9
    }
    if !ok { throw Falla(description: "línea \(linea): esperaba \(b), obtuve \(a)") }
}

/// RMS de una mezcla mono a 48 kHz entre `desde` y `hasta`.
private func energia(_ m: [Float], desde: Double, hasta: Double) -> Double {
    let a = max(0, Int(desde * 48_000)), b = min(m.count, Int(hasta * 48_000))
    guard b > a else { return 0 }
    var suma = 0.0
    for i in a..<b { suma += Double(m[i]) * Double(m[i]) }
    return (suma / Double(b - a)).squareRoot()
}

/// El volumen de la pista `id` en el tiempo 0 según la mezcla (`getVolumeRamp`); nil si la pista no está en la mezcla.
private func volumenInicial(_ mezcla: AVAudioMix?, _ id: CMPersistentTrackID) -> Float? {
    guard let par = mezcla?.inputParameters.first(where: { $0.trackID == id }) else { return nil }
    var inicio: Float = -1, fin: Float = -1
    var rango = CMTimeRange()
    guard par.getVolumeRamp(for: .zero, startVolume: &inicio, endVolume: &fin, timeRange: &rango) else { return nil }
    return inicio
}

/// Como `leerMezcla`, pero guarda los buffers y los copia recién al final: el lector se vacía tan rápido como entrega,
/// el ritmo con que AVFoundation más perdía audio junto a un pedazo acelerado cuando todo iba en una pista.
private func leerMezclaDeCorrido(_ c: ComposicionEditada) throws -> [Float] {
    var mezcla = [Float](repeating: 0, count: Int((c.duracionFinal * 48_000).rounded()))
    let pistas = c.composicion.tracks(withMediaType: .audio)
    guard let audioMix = c.mezclaAudio, !pistas.isEmpty else { return mezcla }
    let lector = try AVAssetReader(asset: c.composicion)
    let salida = AVAssetReaderAudioMixOutput(audioTracks: pistas, audioSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
        AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false,
        AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1])
    salida.audioMix = audioMix
    salida.audioTimePitchAlgorithm = ComposicionEditada.algoritmoTono
    lector.add(salida)
    guard lector.startReading() else { throw Falla(description: "no pude leer la mezcla: \(lector.error?.localizedDescription ?? "")") }
    var buffers: [CMSampleBuffer] = []
    while let m = salida.copyNextSampleBuffer() { buffers.append(m) }
    if lector.status == .failed { throw Falla(description: "falló la lectura de la mezcla: \(lector.error?.localizedDescription ?? "")") }
    for m in buffers {
        guard let b = CMSampleBufferGetDataBuffer(m) else { continue }
        let inicio = Int((CMSampleBufferGetPresentationTimeStamp(m).seconds * 48_000).rounded())
        let n = min(CMSampleBufferGetNumSamples(m), mezcla.count - inicio)
        guard inicio >= 0, n > 0 else { continue }
        mezcla.withUnsafeMutableBytes {
            _ = CMBlockBufferCopyDataBytes(b, atOffset: 0, dataLength: n * 4, destination: $0.baseAddress! + inicio * 4)
        }
    }
    return mezcla
}

/// Carpeta con pantalla de `duracion` s (30 cps, pantallaInicio 1000) y, si se pide, un micrófono de 440 Hz
/// (de `amplitud` y en `canales` canales) que empieza `micDesde` s después de la pantalla y dura `micLargo` s.
private func carpetaComposicion(_ nombre: String, duracion: Double, micDesde: Double? = nil, micLargo: Double? = nil,
                                registrarInicio: Bool = true, amplitud: Double = 0.3, canales: Int = 2) throws -> URL {
    let cuadros = stride(from: 0.0, to: duracion, by: 1.0 / 30).map { (t: $0, color: azul) }
    let c = try prepararCarpeta("comp-\(nombre)", pantalla: cuadros, duracion: duracion)
    if let desde = micDesde {
        var e = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
        try escribirAudioPrueba(c.appendingPathComponent("microfono.mov"), frecuencia: 440,
                                duracion: micLargo ?? (duracion - desde), inicio: 1000 + desde,
                                amplitud: amplitud, canales: canales)
        if registrarInicio { e.microfonoInicio = 1000 + desde }
        try e.guardar(c.appendingPathComponent("eventos.json"))
    }
    return c
}

/// `audio` cambia el audio del proyecto antes de componer (tramos, Emparejar).
private func componer(_ c: URL, contenido: [Pedazo], conVideo: Bool = true, limpiaSiempre: Bool = false,
                      audio: (inout AudioProyecto) -> Void = { _ in }) throws -> ComposicionEditada {
    let e = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
    var p = try Proyecto.cargar(c.appendingPathComponent("proyecto.json"), eventos: e)
    p.contenido = normalizarContenido(contenido, duracion: e.duracion)
    audio(&p.audio)
    let mapa = MapaTiempo(contenido: p.contenido, duracion: e.duracion)
    return try ComposicionEditada(proyecto: p, eventos: e, carpeta: c, mapa: mapa, conVideo: conVideo,
                              limpiaSiempre: limpiaSiempre)
}

/// Segmentos no vacíos de una pista: (inicio en el video final, duración en el final, inicio en el archivo).
private func segmentos(_ c: ComposicionEditada, _ id: CMPersistentTrackID?, archivo: URL, tipo: AVMediaType) throws
    -> [(enFinal: Double, duracion: Double, fuente: Double)] {
    guard let id, let pista = c.composicion.track(withTrackID: id) else { throw Falla(description: "sin pista \(tipo.rawValue)") }
    let asset = AVURLAsset(url: archivo)
    guard let original = try esperarAsyncPrueba({ try await asset.loadTracks(withMediaType: tipo).first }) else {
        throw Falla(description: "sin pista en \(archivo.lastPathComponent)")
    }
    let origen = try esperarAsyncPrueba { try await original.load(.timeRange) }.start.seconds
    return pista.segments.filter { !$0.isEmpty }.map {
        ($0.timeMapping.target.start.seconds, $0.timeMapping.target.duration.seconds, $0.timeMapping.source.start.seconds - origen)
    }
}

/// La mayor diferencia absoluta entre dos mezclas de la misma duración, desde la muestra `desde`.
private func diferenciaMaxima(_ a: [Float], _ b: [Float], desde: Int) -> Float {
    var m: Float = a.count == b.count ? 0 : .infinity
    for k in desde..<min(a.count, b.count) { m = max(m, abs(a[k] - b[k])) }
    return m
}

/// Máximo absoluto de una mezcla mono a 48 kHz entre `desde` y `hasta`.
private func pico(_ m: [Float], desde: Double, hasta: Double) -> Double {
    let a = max(0, Int(desde * 48_000)), b = min(m.count, Int(hasta * 48_000))
    guard b > a else { return 0 }
    return Double(m[a..<b].reduce(0) { max($0, abs($1)) })
}

/// Contenido con dos pistas de composición para el micrófono: ×1 de 0 a 2, ×2 con sonido de 2 a 4 y ×1 de 4 a 6
/// (en el video final: 0 a 2, 2 a 3 y 3 a 5).
private let contenidoAcelerado = [ped(0, 2), ped(2, 4, 2, sonido: .acelerado), ped(4, 6)]

private func cercaSegmentos(_ s: [(enFinal: Double, duracion: Double, fuente: Double)],
                            _ esperado: [(Double, Double, Double)], linea: Int = #line) throws {
    let ok = s.count == esperado.count && zip(s, esperado).allSatisfy {
        abs($0.enFinal - $1.0) <= 1e-3 && abs($0.duracion - $1.1) <= 1e-3 && abs($0.fuente - $1.2) <= 1e-3
    }
    if !ok { throw Falla(description: "línea \(linea): esperaba \(esperado), obtuve \(s)") }
}

/// Una voz "limpia" de prueba en voz-limpia/: un seno de 440 Hz mono de `duracion` s y `amplitud`, en CAF de 32 bits
/// flotante, con la misma fase que el de `escribirAudioPrueba` (las dos señales van juntas, como la voz y su limpia).
private func escribirLimpiaSeno(_ carpeta: URL, duracion: Double, amplitud: Double) throws {
    try FileManager.default.createDirectory(at: carpeta.appendingPathComponent(VozLimpia.carpeta), withIntermediateDirectories: true)
    let formato = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
    let archivo = try AVAudioFile(forWriting: VozLimpia.archivo(para: "microfono.mov", en: carpeta),
                                  settings: formato.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
    let n = Int(duracion * 48_000)
    guard let b = AVAudioPCMBuffer(pcmFormat: formato, frameCapacity: AVAudioFrameCount(n)) else { throw Falla(description: "sin buffer") }
    b.frameLength = AVAudioFrameCount(n)
    for k in 0..<n { b.floatChannelData![0][k] = Float(amplitud * sin(2 * Double.pi * 440 * Double(k) / 48_000)) }
    try archivo.write(from: b)
}

/// Reemplaza la pantalla de la carpeta por un H.264 de 3 s con cuadros B hecho con ffmpeg. Sin lista de ediciones,
/// el primer cuadro queda en 2/30 s del tiempo de la pista; con la lista que ffmpeg pone por defecto, queda en 0 de
/// la pista aunque el cursor (tiempo del medio) diga 2/30 s. En los dos casos timeRange.start es 0.
private func pantallaConCuadrosB(_ carpeta: URL, listaDeEdiciones: Bool) throws {
    let destino = carpeta.appendingPathComponent("pantalla.mov")
    try? FileManager.default.removeItem(at: destino)
    let proceso = Process()
    proceso.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    var entorno = ProcessInfo.processInfo.environment
    entorno["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (entorno["PATH"] ?? "/usr/bin:/bin")
    proceso.environment = entorno
    proceso.arguments = ["ffmpeg", "-y", "-loglevel", "error", "-f", "lavfi", "-i", "color=blue:s=320x200:r=30", "-t", "3",
                         "-c:v", "libx264", "-bf", "2", "-pix_fmt", "yuv420p"]
        + (listaDeEdiciones ? [] : ["-use_editlist", "0"]) + [destino.path]
    try proceso.run()
    proceso.waitUntilExit()
    guard proceso.terminationStatus == 0 else { throw Falla(description: "ffmpeg no pudo fabricar la pantalla de prueba") }
}

/// PTS del primer cuadro decodificado, leído como hoy lo lee la exportación (`LectorPista`: 420v, se saltan los
/// buffers sin imagen).
private func primerCuadroLeido(_ url: URL) throws -> CMTime {
    let asset = AVURLAsset(url: url)
    guard let pista = try esperarAsyncPrueba({ try await asset.loadTracks(withMediaType: .video).first }) else {
        throw Falla(description: "sin pista de video")
    }
    let lector = try AVAssetReader(asset: asset)
    let salida = AVAssetReaderTrackOutput(track: pista, outputSettings: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
    lector.add(salida)
    guard lector.startReading() else { throw Falla(description: "no pude leer \(url.lastPathComponent)") }
    defer { lector.cancelReading() }
    while let m = salida.copyNextSampleBuffer() {
        if CMSampleBufferGetImageBuffer(m) != nil { return CMSampleBufferGetPresentationTimeStamp(m) }
    }
    throw Falla(description: "\(url.lastPathComponent) no tiene cuadros")
}

/// Pantalla con cuadros B: `origenDeVideo` da el primer PTS del lector y la primera inserción toma el archivo desde ahí.
private func probarOrigen(_ nombre: String, listaDeEdiciones: Bool, esperado valor: Double) throws {
    let c = try carpetaComposicion(nombre, duracion: 3)
    try pantallaConCuadrosB(c, listaDeEdiciones: listaDeEdiciones)
    let url = c.appendingPathComponent("pantalla.mov")
    let esperado = try primerCuadroLeido(url).seconds
    try cerca(esperado, valor, 1e-6)
    let asset = AVURLAsset(url: url)
    guard let pista = try esperarAsyncPrueba({ try await asset.loadTracks(withMediaType: .video).first }) else {
        throw Falla(description: "sin pista de video")
    }
    try cerca(try esperarAsyncPrueba { try await pista.load(.timeRange) }.start.seconds, 0, 1e-9)
    // El archivo es el caso trampa: el cursor, en tiempo del medio, dice 2/30 s en los dos.
    if let cursor = pista.makeSampleCursorAtFirstSampleInDecodeOrder() {
        try cerca(cursor.presentationTimeStamp.seconds, 2.0 / 30, 1e-6)
    }
    var avisos: [Aviso] = []
    try cerca(origenDeVideo(pista, de: asset, avisos: &avisos).seconds, esperado, 1e-6)
    try esperar(avisos.isEmpty, "\(avisos)")
    let comp = try componer(c, contenido: [ped(0, 3)])
    guard let id = comp.pistaPantalla, let p = comp.composicion.track(withTrackID: id),
          let primera = p.segments.first(where: { !$0.isEmpty }) else { throw Falla(description: "sin pista de pantalla") }
    try cerca(primera.timeMapping.target.start.seconds, 0, 1e-9)
    try cerca(primera.timeMapping.source.start.seconds, esperado, 1.0 / 48_000)
    try cerca(p.timeRange.end.seconds, 3 - esperado, 1.0 / 48_000)
}

func pruebasComposicion() {
    prueba("inserciones: cortes y velocidades") {
        let m = MapaTiempo(contenido: contenidoC, duracion: 10)
        try cercaInserciones(inserciones(mapa: m, enVideo: 0, recorte: 0, largo: 10, soloQueSuenan: true),
                             [ins(0, 2, 0, 1), ins(4, 4, 2, 2), ins(8, 2, 4, 1)])
    }
    prueba("inserciones: pista que empieza tarde y termina antes") {
        let m = MapaTiempo(contenido: contenidoC, duracion: 10)
        try cercaInserciones(inserciones(mapa: m, enVideo: 3, recorte: 0.5, largo: 6, soloQueSuenan: true),
                             [ins(1.5, 4, 2, 2), ins(5.5, 1, 4, 1)])
    }
    prueba("inserciones: lo que no suena no entra al audio") {
        let m = MapaTiempo(contenido: [ped(0, 2), ped(2, 6, 8)], duracion: 6)
        try cercaInserciones(inserciones(mapa: m, enVideo: 0, recorte: 0, largo: 6, soloQueSuenan: true),
                             [ins(0, 2, 0, 1)])
        try cercaInserciones(inserciones(mapa: m, enVideo: 0, recorte: 0, largo: 6, soloQueSuenan: false),
                             [ins(0, 2, 0, 1), ins(2, 4, 2, 8)])
    }
    prueba("pistaPorVelocidad: una pista por velocidad, en el orden en que aparecen") {
        try igual(pistaPorVelocidad([ins(0, 2, 0, 1), ins(2, 4, 2, 4), ins(6, 2, 3, 1), ins(8, 2, 5, 2), ins(10, 4, 6, 4)]),
                  [0, 1, 0, 2, 1])
        try igual(pistaPorVelocidad([ins(0, 2, 0, 1), ins(4, 2, 2, 1)]), [0, 0])   // un corte no separa
        try igual(pistaPorVelocidad([]), [])
    }
    prueba("inserciones: todo cortado") {
        let m = MapaTiempo(contenido: [ped(0, 4, cortado: true)], duracion: 4)
        try igual(inserciones(mapa: m, enVideo: 0, recorte: 0, largo: 4, soloQueSuenan: false), [])
    }

    prueba("composición: duración y tramos") {
        let c = try carpetaComposicion("tramos", duracion: 6, micDesde: 0)
        let comp = try componer(c, contenido: [ped(0, 2), ped(2, 3, cortado: true), ped(3, 5, 2), ped(5, 6)])
        try cerca(comp.composicion.duration.seconds, 4, 0.001)
        try cerca(comp.duracionFinal, 4, 1e-9)
        try igual(comp.piezasDeAudio, [.microfono])
        let audio = comp.composicion.tracks(withMediaType: .audio)
        try igual(audio.count, 2)   // una por velocidad
        try cercaSegmentos(try segmentos(comp, audio.first?.trackID, archivo: c.appendingPathComponent("microfono.mov"), tipo: .audio),
                           [(0, 2, 0), (3, 1, 5)])
        try cercaSegmentos(try segmentos(comp, audio.last?.trackID, archivo: c.appendingPathComponent("microfono.mov"), tipo: .audio),
                           [(2, 1, 3)])
        try cercaSegmentos(try segmentos(comp, comp.pistaPantalla, archivo: c.appendingPathComponent("pantalla.mov"), tipo: .video),
                           [(0, 2, 0), (2, 1, 3), (3, 1, 5)])
        try esperar(comp.pistaCamara == nil, "no hay cámara")
    }
    // De caracterización (ya pasaba antes de la barra Cámara): la cámara sigue los cortes del contenido.
    prueba("composición: la cámara sigue los cortes") {
        let cuadros = stride(from: 0.0, to: 6.0, by: 1.0 / 30).map { (t: $0, color: azul) }
        let c = try prepararCarpeta("comp-camara-cortes", pantalla: cuadros, duracion: 6, camara: true)
        let comp = try componer(c, contenido: [ped(0, 1.5), ped(1.5, 2, cortado: true), ped(2, 6)])
        try esperar(comp.pistaCamara != nil, "no hay pista de cámara")
        // camara.mov dura 2 s y empieza a 1 s de la grabación: cubre de 1 a 3 s.
        try cercaSegmentos(try segmentos(comp, comp.pistaCamara, archivo: c.appendingPathComponent("camara.mov"), tipo: .video),
                           [(1, 0.5, 0), (1.5, 1, 1)])
    }
    prueba("composición: sin video no hay pista de pantalla") {
        let c = try carpetaComposicion("sinvideo", duracion: 4, micDesde: 0)
        let comp = try componer(c, contenido: [ped(0, 4)], conVideo: false)
        try esperar(comp.pistaPantalla == nil && comp.composicion.tracks(withMediaType: .video).isEmpty, "hay video")
        try cerca(comp.composicion.duration.seconds, 4, 0.001)
    }
    prueba("composición: lo acelerado conserva el tono") {
        let c = try carpetaComposicion("tono", duracion: 6, micDesde: 0)
        let comp = try componer(c, contenido: [ped(0, 2), ped(2, 6, 2, sonido: .acelerado)])
        let m = try leerMezcla(comp)
        let f = frecuencia(m, desde: 2.3, hasta: 3.7)
        try esperar(abs(f - 440) <= 20, "frecuencia \(f)")
        let e = energia(m, desde: 2.3, hasta: 3.7)
        try esperar(e > 0.01, "energía \(e)")
    }
    prueba("composición: cada velocidad del audio va en su propia pista") {
        let c = try carpetaComposicion("velocidades", duracion: 8, micDesde: 0)
        let comp = try componer(c, contenido: [ped(0, 2), ped(2, 6, 4, sonido: .acelerado), ped(6, 8)], conVideo: false)
        let mic = c.appendingPathComponent("microfono.mov")
        let audio = comp.composicion.tracks(withMediaType: .audio)
        try igual(audio.count, 2)
        try cercaSegmentos(try segmentos(comp, audio[0].trackID, archivo: mic, tipo: .audio), [(0, 2, 0), (3, 2, 6)])
        try cercaSegmentos(try segmentos(comp, audio[1].trackID, archivo: mic, tipo: .audio), [(2, 1, 2)])
        try igual(comp.piezasDeAudio, [.microfono])
        try igual(comp.mezclaAudio?.inputParameters.count, 2)
    }
    prueba("composición: junto a un pedazo acelerado el audio no se corta") {
        // ×1 de 0 a 2, ×4 de 2 a 3 y ×1 desde 3. Con las tres partes en una sola pista, AVFoundation devolvía a veces
        // silencio desde 3 s (hasta medio segundo con este archivo) o desde 2 s, distinto en cada lectura.
        let c = try carpetaComposicion("junto-acelerado", duracion: 8, micDesde: 0)
        let comp = try componer(c, contenido: [ped(0, 2), ped(2, 6, 4, sonido: .acelerado), ped(6, 8)], conVideo: false)
        for lectura in 1...4 {
            let m = try leerMezclaDeCorrido(comp)
            for k in 0..<160 {
                let desde = 1.9 + Double(k) * 0.01
                let e = energia(m, desde: desde, hasta: desde + 0.01)
                try esperar(e > 0.05, "lectura \(lectura): sin sonido en \(String(format: "%.2f", desde)) s (energía \(e))")
            }
        }
    }
    prueba("composición: sobre ×4 queda en silencio por defecto") {
        let c = try carpetaComposicion("x8", duracion: 6, micDesde: 0)
        let auto = try leerMezcla(try componer(c, contenido: [ped(0, 2), ped(2, 6, 8)]))
        let e1 = energia(auto, desde: 2.05, hasta: 2.45)
        try esperar(e1 < 1e-4, "energía automático \(e1)")
        let acel = try leerMezcla(try componer(c, contenido: [ped(0, 2), ped(2, 6, 8, sonido: .acelerado)]))
        let e2 = energia(acel, desde: 2.05, hasta: 2.45)
        try esperar(e2 > 0.01, "energía acelerado \(e2)")
    }
    prueba("composición: audio que empieza tarde, con un corte donde no hay audio") {
        let c = try carpetaComposicion("tarde", duracion: 6, micDesde: 1.5)
        let comp = try componer(c, contenido: [ped(0, 1, cortado: true), ped(1, 6)])
        let audio = comp.composicion.tracks(withMediaType: .audio)
        try igual(audio.count, 1)
        let s = try segmentos(comp, audio.first?.trackID, archivo: c.appendingPathComponent("microfono.mov"), tipo: .audio)
        try cercaSegmentos(s, [(0.5, 4.5, 0)])
        let m = try leerMezcla(comp)
        let antes = energia(m, desde: 0.05, hasta: 0.45)
        try esperar(antes < 1e-4, "energía antes \(antes)")
        let despues = energia(m, desde: 0.7, hasta: 4.8)
        try esperar(despues > 0.01, "energía después \(despues)")
    }
    prueba("composición: el audio que no suena no figura entre las piezas de la mezcla") {
        let c = try carpetaComposicion("piezas", duracion: 4, micDesde: 1, micLargo: 2)
        let cortado = try componer(c, contenido: [ped(0, 1), ped(1, 3, cortado: true), ped(3, 4)])
        try esperar(cortado.mezclaAudio == nil && cortado.piezasDeAudio.isEmpty, "piezas: \(cortado.piezasDeAudio)")
        try esperar(cortado.avisos.isEmpty, "\(cortado.avisos)")
        try igual(try componer(c, contenido: [ped(0, 4)]).piezasDeAudio, [.microfono])
    }
    prueba("composición: avisos de audio como hoy") {
        let c = try carpetaComposicion("avisos", duracion: 2, micDesde: 0, registrarInicio: false)
        let comp = try componer(c, contenido: [ped(0, 2)])
        try igual(comp.avisos.count, 2)
        try igual(comp.avisos.first, .falta(Falta(pieza: .microfono, motivo: .noEstaEnLaGrabacion)))
        if case .tecnico = comp.avisos.last {} else { throw Falla(description: "falta el aviso técnico: \(comp.avisos)") }
        try esperar(comp.mezclaAudio == nil && comp.piezasDeAudio.isEmpty, "no debería haber audio")
    }
    prueba("composición: leerMezcla ubica por PTS") {
        let c = try carpetaComposicion("pts", duracion: 6, micDesde: 3)
        let m = try leerMezcla(try componer(c, contenido: [ped(0, 6)]))
        let hueco = energia(m, desde: 0.5, hasta: 2.5)
        try esperar(hueco < 1e-4, "energía en el hueco \(hueco)")
        let sonido = energia(m, desde: 3.5, hasta: 5.5)
        try esperar(sonido > 0.01, "energía con sonido \(sonido)")
    }
    prueba("composición: origen del video con cuadros B sin lista de ediciones") {
        try probarOrigen("origen-b", listaDeEdiciones: false, esperado: 2.0 / 30)
    }
    prueba("composición: origen del video con cuadros B y lista de ediciones") {
        try probarOrigen("origen-b-lista", listaDeEdiciones: true, esperado: 0)
    }
    prueba("composición: sin tramos no hay procesador") {
        let c = try carpetaComposicion("sin-procesador", duracion: 4, micDesde: 0)
        let comp = try componer(c, contenido: [ped(0, 4)], conVideo: false)
        guard let mezcla = comp.mezclaAudio else { throw Falla(description: "sin mezcla") }
        try esperar(!mezcla.inputParameters.isEmpty, "sin parámetros")
        try esperar(mezcla.inputParameters.allSatisfy { $0.audioTapProcessor == nil }, "hay un procesador sin tramos")
    }
    prueba("composición: el volumen sigue el video final") {
        let c = try carpetaComposicion("volumen-final", duracion: 6, micDesde: 0)
        // (4,5, 5,5) de la grabación queda en (3,5, 4,5) del video final.
        let comp = try componer(c, contenido: contenidoAcelerado, conVideo: false) {
            $0.voz = [TramoAudio(inicio: 4.5, fin: 5.5, volumen: 0)]
        }
        let m = try leerMezcla(comp)
        let callado = energia(m, desde: 3.55, hasta: 4.45)
        try esperar(callado < 1e-4, "energía en el tramo al 0 % \(callado)")
        let acelerado = energia(m, desde: 2.2, hasta: 2.8)
        try esperar(acelerado > 0.01, "energía en lo acelerado \(acelerado)")
        let f = frecuencia(m, desde: 2.2, hasta: 2.8)
        try esperar(abs(f - 440) <= 20, "frecuencia \(f)")
    }
    prueba("composición: 200 % duplica") {
        let c = try carpetaComposicion("doble", duracion: 6, micDesde: 0)
        // (2,5, 3,5) de la grabación, dentro de lo acelerado, queda en (2,25, 2,75).
        let comp = try componer(c, contenido: contenidoAcelerado, conVideo: false) {
            $0.voz = [TramoAudio(inicio: 2.5, fin: 3.5, volumen: 2)]
        }
        let m = try leerMezcla(comp)
        let razon = energia(m, desde: 2.3, hasta: 2.7) / energia(m, desde: 0.5, hasta: 1.5)
        try cerca(razon, 2, 0.1)
    }
    prueba("composición: el limitador") {
        let c = try carpetaComposicion("limitador", duracion: 4, micDesde: 0, amplitud: 0.6, canales: 1)
        let comp = try componer(c, contenido: [ped(0, 4)], conVideo: false) {
            $0.voz = [TramoAudio(inicio: 1, fin: 3, volumen: 2)]
        }
        let m = try leerMezcla(comp)
        let maximo = pico(m, desde: 1.2, hasta: 2.8), rms = energia(m, desde: 1.2, hasta: 2.8)
        try esperar(maximo <= 0.9, "máximo \(maximo)")
        try esperar(rms > 0.55, "RMS \(rms)")
    }
    prueba("composición: ganancias acumuladas no saturan") {
        let c = try carpetaComposicion("acumuladas", duracion: 4, micDesde: 0, amplitud: 0.3, canales: 1)
        let comp = try componer(c, contenido: [ped(0, 4)], conVideo: false) {
            $0.emparejarVolumen = true
            $0.gananciasVoz = [GananciaVoz(inicio: 0, fin: 4, ganancia: 5)]
            $0.voz = [TramoAudio(inicio: 1, fin: 3, volumen: 2)]
        }
        let m = try leerMezcla(comp)
        let maximo = pico(m, desde: 1.2, hasta: 2.8), rms = energia(m, desde: 1.2, hasta: 2.8)
        try esperar(maximo <= 0.9, "máximo \(maximo)")
        try esperar(rms > 0.55, "RMS \(rms)")
    }
    prueba("emparejar: dos micrófonos") {
        let c = try carpetaComposicion("emparejar-dos", duracion: 8)
        try escribirAudioPrueba(c.appendingPathComponent("microfono.mov"), frecuencia: 440, duracion: 4, inicio: 1000,
                                amplitud: 0.03, canales: 1)
        try escribirAudioPrueba(c.appendingPathComponent("microfono-2.mov"), frecuencia: 440, duracion: 4, inicio: 1004,
                                amplitud: 0.3, canales: 1)
        var e = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
        e.microfonoInicio = 1000
        e.microfonoSegmentos = [SegmentoAudio(archivo: "microfono-2.mov", inicio: 1004)]
        try e.guardar(c.appendingPathComponent("eventos.json"))
        let g = try medirVoz(eventos: e, carpeta: c, cancelado: { false })
        try igual(g.count, 2)
        try cerca(g[0].inicio, 0, 1e-3); try cerca(g[0].fin, 4, 0.2)
        try cerca(g[0].ganancia, 7.50, 7.50 * 0.03)
        try cerca(g[1].inicio, 4, 1e-3); try cerca(g[1].fin, 8, 0.2)
        try cerca(g[1].ganancia, 0.750, 0.750 * 0.03)
        let contenido = [ped(0, 8)]
        let sin = try leerMezcla(try componer(c, contenido: contenido, conVideo: false) { _ in })
        let con = try leerMezcla(try componer(c, contenido: contenido, conVideo: false) {
            $0.emparejarVolumen = true
            $0.gananciasVoz = g
        })
        func dB(_ m: [Float], _ a: Double, _ b: Double) -> Double { 20 * log10(energia(m, desde: a, hasta: b)) }
        try esperar(abs(dB(sin, 1, 3) - dB(sin, 5, 7)) > 15, "sin emparejar: \(dB(sin, 1, 3)) y \(dB(sin, 5, 7)) dB")
        let diferencia = abs(dB(con, 1, 3) - dB(con, 5, 7))
        try esperar(diferencia < 1, "emparejado: \(dB(con, 1, 3)) y \(dB(con, 5, 7)) dB")
        // Cancelar corta la lectura.
        do { _ = try medirVoz(eventos: e, carpeta: c, cancelado: { true }); throw Falla(description: "no cortó") }
        catch ErrorEmparejar.cancelado {}
    }
    prueba("composición: todas las pistas del archivo llevan procesador") {
        let c = try carpetaComposicion("dos-procesadores", duracion: 6, micDesde: 0)
        let comp = try componer(c, contenido: contenidoAcelerado, conVideo: false) {
            $0.voz = [TramoAudio(inicio: 1, fin: 2, volumen: 0.5)]
        }
        try igual(comp.pistasDeMezcla.count, 2)
        for p in comp.pistasDeMezcla {
            try esperar(p.carril == .voz && p.archivo == "microfono.mov" && !p.limpia && p.volumen == 1, "\(p)")
        }
        let parametros = comp.mezclaAudio?.inputParameters ?? []
        try igual(parametros.map(\.trackID), comp.pistasDeMezcla.map(\.id))
        try esperar(parametros.allSatisfy { $0.audioTapProcessor != nil }, "falta un procesador")
    }
    prueba("composición: la mezcla cambia sin rearmar") {
        let c = try carpetaComposicion("sin-rearmar", duracion: 4, micDesde: 0)
        let comp = try componer(c, contenido: [ped(0, 4)], conVideo: false)
        var audio = AudioProyecto()
        audio.voz = [TramoAudio(inicio: 1, fin: 2, volumen: 0)]
        let otra = comp.mezcla(para: audio, mapa: .identidad(duracion: 4))
        let callada = energia(try leerMezcla(comp, mezcla: otra), desde: 1.2, hasta: 1.8)
        try esperar(callada < 1e-4, "con la mezcla nueva \(callada)")
        let igualQueAntes = energia(try leerMezcla(comp), desde: 1.2, hasta: 1.8)
        try esperar(igualQueAntes > 0.01, "con mezclaAudio \(igualQueAntes)")
    }
    prueba("composición: la mezcla compartida cambia el volumen sin reemplazar la mezcla") {
        let c = try carpetaComposicion("compartida", duracion: 4, micDesde: 0, amplitud: 0.6, canales: 1)
        let comp = try componer(c, contenido: [ped(0, 4)], conVideo: false)
        let mapa = MapaTiempo.identidad(duracion: 4)
        guard let mc = comp.mezclaCompartida(para: AudioProyecto(), mapa: mapa) else { throw Falla(description: "sin mezcla compartida") }
        let parametros = mc.mezcla.inputParameters
        try esperar(!parametros.isEmpty && parametros.allSatisfy { $0.audioTapProcessor != nil }, "la neutra debe traer taps")
        let neutra = energia(try leerMezcla(comp, mezcla: mc.mezcla), desde: 1.2, hasta: 1.8)
        try esperar(neutra > 0.01, "neutra \(neutra)")
        var audio = AudioProyecto()
        audio.voz = [TramoAudio(inicio: 1, fin: 2, volumen: 0)]
        mc.actualizar(audio, mapa: mapa)
        let callada = energia(try leerMezcla(comp, mezcla: mc.mezcla), desde: 1.2, hasta: 1.8)
        try esperar(callada < 1e-4, "en 0 % \(callada)")
        audio.voz = [TramoAudio(inicio: 1, fin: 2, volumen: 2)]
        mc.actualizar(audio, mapa: mapa)
        let fuerte = try leerMezcla(comp, mezcla: mc.mezcla)
        try esperar(energia(fuerte, desde: 1.2, hasta: 1.8) > neutra, "en 200 % no sube")
        let maximo = pico(fuerte, desde: 1.2, hasta: 1.8)
        try esperar(maximo <= 0.9, "máximo \(maximo)")
    }
    /// Una composición de 2 s con micrófono de tono y un empalme en 1 s.
    func conEmpalme(_ nombre: String) throws -> ComposicionEditada {
        let c = try carpetaComposicion(nombre, duracion: 2, micDesde: 0)
        var e = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
        e.empalmes = [1.0]
        try e.guardar(c.appendingPathComponent("eventos.json"))
        return try componer(c, contenido: [ped(0, 2)], conVideo: false)
    }
    prueba("la mezcla lleva el fundido del empalme") {
        let comp = try conEmpalme("empalme")
        try igual(comp.empalmes, [1.0])
        let m = try leerMezcla(comp)
        try esperar(pico(m, desde: 0.999, hasta: 1.001) < 0.05, "en el empalme \(pico(m, desde: 0.999, hasta: 1.001))")
        try esperar(pico(m, desde: 0.5, hasta: 0.6) > 0.3, "lejos del empalme \(pico(m, desde: 0.5, hasta: 0.6))")
    }
    prueba("la mezcla compartida lleva el fundido del empalme y actualizar lo conserva") {
        let comp = try conEmpalme("empalme-compartida")
        let mapa = MapaTiempo.identidad(duracion: 2)
        guard let mc = comp.mezclaCompartida(para: AudioProyecto(), mapa: mapa) else { throw Falla(description: "sin mezcla compartida") }
        try igual(mc.empalmes, [1.0])
        try cerca(mc.voz.actual.ganancia(en: 1), 0, 1e-9); try cerca(mc.apps.actual.ganancia(en: 1), 0, 1e-9)
        var audio = AudioProyecto()
        audio.voz = [TramoAudio(inicio: 0, fin: 0.3, volumen: 0.5)]
        mc.actualizar(audio, mapa: mapa)
        try cerca(mc.voz.actual.ganancia(en: 1), 0, 1e-9); try cerca(mc.apps.actual.ganancia(en: 1), 0, 1e-9)
        try cerca(mc.voz.actual.ganancia(en: 0.1), 0.5, 1e-9)
        let m = try leerMezcla(comp, mezcla: mc.mezcla)
        try esperar(pico(m, desde: 0.999, hasta: 1.001) < 0.05, "en el empalme \(pico(m, desde: 0.999, hasta: 1.001))")
        try esperar(pico(m, desde: 0.5, hasta: 0.6) > 0.3, "lejos del empalme \(pico(m, desde: 0.5, hasta: 0.6))")
    }
    prueba("composición: la mezcla compartida toma el cambio a mitad de la lectura") {
        let c = try carpetaComposicion("compartida-lectura", duracion: 8, micDesde: 0, canales: 1)
        let comp = try componer(c, contenido: [ped(0, 8)], conVideo: false)
        let mapa = MapaTiempo.identidad(duracion: 8)
        guard let mc = comp.mezclaCompartida(para: AudioProyecto(), mapa: mapa) else { throw Falla(description: "sin mezcla compartida") }
        let lector = try AVAssetReader(asset: comp.composicion)
        let salida = AVAssetReaderAudioMixOutput(audioTracks: comp.composicion.tracks(withMediaType: .audio), audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false,
            AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1])
        salida.audioMix = mc.mezcla
        salida.audioTimePitchAlgorithm = ComposicionEditada.algoritmoTono
        lector.add(salida)
        guard lector.startReading() else { throw Falla(description: "no pude leer: \(lector.error?.localizedDescription ?? "")") }
        var m = [Float](repeating: 0, count: 8 * 48_000)
        var buffers = 0
        while let b = salida.copyNextSampleBuffer() {
            if buffers == 1 {
                var audio = AudioProyecto()
                audio.voz = [TramoAudio(inicio: 5, fin: 6, volumen: 0)]
                mc.actualizar(audio, mapa: mapa)
            }
            buffers += 1
            guard let d = CMSampleBufferGetDataBuffer(b) else { continue }
            let largo = CMBlockBufferGetDataLength(d)
            var datos = [Float](repeating: 0, count: largo / 4)
            datos.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(d, atOffset: 0, dataLength: largo, destination: $0.baseAddress!) }
            let inicio = Int((CMSampleBufferGetPresentationTimeStamp(b).seconds * 48_000).rounded())
            for (k, v) in datos.enumerated() where inicio + k >= 0 && inicio + k < m.count { m[inicio + k] = v }
        }
        if lector.status == .failed { throw Falla(description: "falló la lectura: \(lector.error?.localizedDescription ?? "")") }
        try esperar(buffers > 1, "un solo buffer: la prueba no mide nada")
        let tramo = energia(m, desde: 5.2, hasta: 5.8), antes = energia(m, desde: 3, hasta: 4)
        let despues = energia(m, desde: 6.5, hasta: 7.5)
        try esperar(tramo < 1e-4, "tramo en 0 % \(tramo)")
        try esperar(antes > 0.01, "antes del tramo \(antes)")
        try esperar(despues > 0.01, "después del tramo \(despues)")
    }
    prueba("composición: la mezcla compartida limita a mitad de la lectura") {
        let c = try carpetaComposicion("compartida-limite", duracion: 8, micDesde: 0, amplitud: 0.6, canales: 1)
        let comp = try componer(c, contenido: [ped(0, 8)], conVideo: false)
        let mapa = MapaTiempo.identidad(duracion: 8)
        guard let mc = comp.mezclaCompartida(para: AudioProyecto(), mapa: mapa) else { throw Falla(description: "sin mezcla compartida") }
        let lector = try AVAssetReader(asset: comp.composicion)
        let salida = AVAssetReaderAudioMixOutput(audioTracks: comp.composicion.tracks(withMediaType: .audio), audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false,
            AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1])
        salida.audioMix = mc.mezcla
        salida.audioTimePitchAlgorithm = ComposicionEditada.algoritmoTono
        lector.add(salida)
        guard lector.startReading() else { throw Falla(description: "no pude leer: \(lector.error?.localizedDescription ?? "")") }
        var m = [Float](repeating: 0, count: 8 * 48_000)
        var buffers = 0
        while let b = salida.copyNextSampleBuffer() {
            if buffers == 1 {
                var audio = AudioProyecto()
                audio.voz = [TramoAudio(inicio: 4, fin: 7, volumen: 2)]
                mc.actualizar(audio, mapa: mapa)
            }
            buffers += 1
            guard let d = CMSampleBufferGetDataBuffer(b) else { continue }
            let largo = CMBlockBufferGetDataLength(d)
            var datos = [Float](repeating: 0, count: largo / 4)
            datos.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(d, atOffset: 0, dataLength: largo, destination: $0.baseAddress!) }
            let inicio = Int((CMSampleBufferGetPresentationTimeStamp(b).seconds * 48_000).rounded())
            for (k, v) in datos.enumerated() where inicio + k >= 0 && inicio + k < m.count { m[inicio + k] = v }
        }
        if lector.status == .failed { throw Falla(description: "falló la lectura: \(lector.error?.localizedDescription ?? "")") }
        try esperar(buffers > 1, "un solo buffer: la prueba no mide nada")
        let maximo = pico(m, desde: 4.2, hasta: 6.8), rms = energia(m, desde: 4.2, hasta: 6.8)
        try esperar(maximo <= 0.9, "máximo \(maximo)")
        try esperar(rms > 0.55, "RMS \(rms): sin la ganancia del 200 %")
    }
    prueba("seCambiaEnVivo") {
        let base = AudioProyecto()
        func con(_ f: (inout AudioProyecto) -> Void) -> AudioProyecto { var a = base; f(&a); return a }
        try esperar(seCambiaEnVivo(base, base), "iguales")
        try esperar(seCambiaEnVivo(base, con { $0.voz = [TramoAudio(inicio: 1, fin: 2, volumen: 0)] }), "tramos de voz")
        try esperar(seCambiaEnVivo(base, con { $0.apps = [TramoAudio(inicio: 1, fin: 2, volumen: 0)] }), "tramos de apps")
        try esperar(seCambiaEnVivo(base, con { $0.gananciasVoz = [GananciaVoz(inicio: 0, fin: 1, ganancia: 2)] }), "ganancias")
        try esperar(seCambiaEnVivo(base, con { $0.emparejarVolumen = true }), "interruptor de Emparejar")
        try esperar(seCambiaEnVivo(base, con { $0.limpiarVoz = true }), "limpiarVoz")
        try esperar(seCambiaEnVivo(base, con { $0.limpiarVozCuanto = 0.2 }), "limpiarVozCuanto")
        try esperar(!seCambiaEnVivo(base, con { $0.general.volumenMicrofono = 0.5 }), "general")
    }
    prueba("previa: misma composición") {
        func proyecto(_ cambiar: (inout Proyecto) -> Void = { _ in }) -> Proyecto {
            var p = Proyecto(estilo: .porDefecto, zooms: [], camara: [], salida: Salida(ancho: 384, alto: 216, fps: 60, codec: .h264))
            cambiar(&p)
            return p
        }
        let base = proyecto()
        try esperar(mismaComposicionPrevia(base, base), "iguales")
        try esperar(mismaComposicionPrevia(base, proyecto {
            $0.audio.limpiarVoz = true; $0.audio.limpiarVozCuanto = 0.2
            $0.audio.voz = [TramoAudio(inicio: 1, fin: 2, volumen: 0)]
        }), "Limpiar voz, cuánto y tramos")
        try esperar(!mismaComposicionPrevia(base, proyecto { $0.contenido = [ped(0, 1)] }), "contenido")
        try esperar(!mismaComposicionPrevia(base, proyecto { $0.audio.general.volumenMicrofono = 0.5 }), "audio general")
    }
    prueba("limpiar voz en vivo: los factores") {
        for c in [0.0, 0.3, 1, 5] {
            let f = factoresLimpiarVoz(encendido: false, cuanto: c)
            try esperar(f.original == 1 && f.limpia == 0, "apagado con \(c): \(f)")
        }
        let setenta = factoresLimpiarVoz(encendido: true, cuanto: 0.7)
        try cerca(Double(setenta.original), 0.3, 1e-6); try cerca(Double(setenta.limpia), 0.7, 1e-6)
        let alto = factoresLimpiarVoz(encendido: true, cuanto: 1.5)
        try esperar(alto.original == 0 && alto.limpia == 1, "1,5: \(alto)")
        let bajo = factoresLimpiarVoz(encendido: true, cuanto: -1)
        try esperar(bajo.original == 1 && bajo.limpia == 0, "-1: \(bajo)")
        let nan = factoresLimpiarVoz(encendido: true, cuanto: .nan)
        try esperar(nan.original == 1 && nan.limpia == 0, "NaN: \(nan)")
        let apagadoNaN = factoresLimpiarVoz(encendido: false, cuanto: .nan)
        try esperar(apagadoNaN.original == 1 && apagadoNaN.limpia == 0, "apagado con NaN")
    }
    prueba("limpiar voz en vivo: apagado suena como la exportación") {
        let c = try carpetaConVoz("vivo-apagado", duracion: 5, conLimpio: true)
        let exportacion = try componer(c, contenido: [ped(0, 5)], conVideo: false)
        let previa = try componer(c, contenido: [ped(0, 5)], conVideo: false, limpiaSiempre: true)
        try esperar(previa.pistasDeMezcla.count > exportacion.pistasDeMezcla.count, "la previa lleva la limpia")
        guard let mc = previa.mezclaCompartida(para: AudioProyecto(), mapa: .identidad(duracion: 5)) else {
            throw Falla(description: "sin mezcla compartida")
        }
        let a = try leerMezcla(exportacion), b = try leerMezcla(previa, mezcla: mc.mezcla)
        try esperar(energia(a, desde: 0.1, hasta: 0.9) > 0.01, "la prueba no mide silencio")
        let d = diferenciaMaxima(a, b, desde: 0)
        try esperar(d < 1e-4, "diferencia máxima \(d)")
    }
    prueba("limpiar voz en vivo: al 70 % suena como la exportación") {
        let c = try carpetaConVoz("vivo-setenta", duracion: 5, conLimpio: true)
        func setenta(_ a: inout AudioProyecto) { a.limpiarVoz = true; a.limpiarVozCuanto = 0.7 }
        let exportacion = try componer(c, contenido: [ped(0, 5)], conVideo: false, audio: setenta)
        let previa = try componer(c, contenido: [ped(0, 5)], conVideo: false, limpiaSiempre: true, audio: setenta)
        var audio = AudioProyecto(); setenta(&audio)
        guard let mc = previa.mezclaCompartida(para: audio, mapa: .identidad(duracion: 5)) else {
            throw Falla(description: "sin mezcla compartida")
        }
        let d = diferenciaMaxima(try leerMezcla(exportacion), try leerMezcla(previa, mezcla: mc.mezcla), desde: 0)
        try esperar(d < 1e-4, "diferencia máxima \(d)")
    }
    prueba("limpiar voz en vivo: cambiar no reemplaza la mezcla") {
        let c = try carpetaConVoz("vivo-cambiar", duracion: 5, conLimpio: true)
        func setenta(_ a: inout AudioProyecto) { a.limpiarVoz = true; a.limpiarVozCuanto = 0.7 }
        let apagada = try leerMezcla(try componer(c, contenido: [ped(0, 5)], conVideo: false))
        let alSetenta = try leerMezcla(try componer(c, contenido: [ped(0, 5)], conVideo: false, audio: setenta))
        let previa = try componer(c, contenido: [ped(0, 5)], conVideo: false, limpiaSiempre: true)
        guard let mc = previa.mezclaCompartida(para: AudioProyecto(), mapa: .identidad(duracion: 5)) else {
            throw Falla(description: "sin mezcla compartida")
        }
        let mezclaAntes = mc.mezcla
        var audio = AudioProyecto(); setenta(&audio)
        // El cambio llega con el tap ya preparado y leyendo: el lector procesa por adelantado, así que no se fija en qué
        // muestra cae; se busca el punto de cambio.
        let m = try leerMezcla(previa, mezcla: mc.mezcla, tras: (1, { mc.actualizar(audio, mapa: .identidad(duracion: 5)) }))
        try esperar(mc.mezcla === mezclaAntes, "la mezcla se reemplazó")
        try esperar(m.count == apagada.count && m.count == alSetenta.count, "largos distintos")
        // El cambio empieza en la primera muestra que deja de parecerse a A (la exportación apagada) y termina en la última que
        // aún no se parece a B (la del 70 %). Antes todo es A y después todo es B; en medio, cada muestra queda entre las dos
        // exportaciones, y donde difieren lo bastante, su posición entre ellas (t) solo sube. Donde las dos casi coinciden no
        // se distingue un lado del otro y no entran en la comprobación de t.
        let tol: Float = 1e-4
        var primera = -1, ultima = -1
        for k in 0..<m.count {
            let bajo = min(apagada[k], alSetenta[k]) - tol, alto = max(apagada[k], alSetenta[k]) + tol
            try esperar(m[k] >= bajo && m[k] <= alto, "la muestra \(k) no está entre las dos exportaciones: \(m[k])")
            if primera < 0, abs(m[k] - apagada[k]) >= tol { primera = k }
            if abs(m[k] - alSetenta[k]) >= tol { ultima = k }
        }
        try esperar(primera > 0, "no hay cambio, o cae en la muestra 0 (primera \(primera))")
        try esperar(ultima >= primera && ultima < m.count - 1000, "el cambio no termina: última \(ultima)")
        try esperar(ultima - primera + 1 <= 480, "la transición dura \(ultima - primera + 1) muestras")
        var mayorT: Float = 0
        for k in primera...ultima where abs(alSetenta[k] - apagada[k]) > 2e-3 {
            let t = (m[k] - apagada[k]) / (alSetenta[k] - apagada[k])
            try esperar(t >= mayorT - 0.15, "el cambio no pasa una sola vez: t \(t) tras \(mayorT) en la muestra \(k)")
            mayorT = max(mayorT, t)
        }
    }
    prueba("limpiar voz en vivo: el par cambia en el mismo ciclo") {
        let tol = 0.5 / 48_000
        func igualPar(_ p: (original: Float, limpia: Float), _ o: Float, _ l: Float) -> Bool { p.original == o && p.limpia == l }
        // Una escritura entre las lecturas de dos taps del mismo ciclo no cambia lo que recibe el segundo; el ciclo siguiente lo
        // reciben los dos, lea primero cualquiera (el par entero es lo mismo para el original y la limpia).
        for ordenInvertido in [false, true] {
            let par = ParFactores(original: 1, limpia: 0)
            func lee(_ inicio: Double) -> (original: Float, limpia: Float) { par.paraCiclo(inicio: inicio, tolerancia: tol) }
            let a = lee(0)
            try esperar(igualPar(a, 1, 0), "primer ciclo: \(a)")
            par.fijar(original: 0.3, limpia: 0.7)
            let b = lee(0)
            try esperar(igualPar(b, 1, 0), "mismo ciclo después de escribir (orden invertido \(ordenInvertido)): \(b)")
            let c1 = lee(0.01), c2 = lee(0.01)
            try esperar(ordenInvertido ? (c2.limpia == c1.limpia) : true, "pares distintos")
            try esperar(igualPar(c1, 0.3, 0.7) && igualPar(c2, 0.3, 0.7), "ciclo siguiente: \(c1) \(c2)")
            // Un inicio con una diferencia menor que la tolerancia es el mismo ciclo.
            par.fijar(original: 1, limpia: 0)
            let d = lee(0.01 + tol / 4)
            try esperar(igualPar(d, 0.3, 0.7), "diferencia dentro de la tolerancia: \(d)")
        }
        // Un inicio anterior al último (buscar hacia atrás) es otro ciclo y toma lo pendiente.
        let par = ParFactores(original: 1, limpia: 0)
        _ = par.paraCiclo(inicio: 5, tolerancia: tol)
        par.fijar(original: 0.3, limpia: 0.7)
        let atras = par.paraCiclo(inicio: 2, tolerancia: tol)
        try esperar(igualPar(atras, 0.3, 0.7), "buscar hacia atrás: \(atras)")
        // Un inicio sin valor (NaN) también es otro ciclo.
        par.fijar(original: 0, limpia: 1)
        let nan = par.paraCiclo(inicio: .nan, tolerancia: tol)
        try esperar(igualPar(nan, 0, 1), "inicio NaN: \(nan)")
    }
    prueba("limpiar voz en vivo: la exportación no lleva la limpia apagada") {
        let c = try carpetaConVoz("vivo-exportacion", duracion: 5, conLimpio: true)
        let exportacion = try componer(c, contenido: [ped(0, 5)], conVideo: false)
        try esperar(!exportacion.pistasDeMezcla.contains { $0.limpia }, "la exportación apagada lleva la limpia")
        try esperar(!exportacion.pistasDeMezcla.isEmpty, "sin pistas")
    }
    prueba("composición con voz limpia") {
        let c = try carpetaConVoz("comp-voz-limpia", duracion: 5, conLimpio: true)
        let sin = try componer(c, contenido: [ped(0, 5)], conVideo: false)
        let con = try componer(c, contenido: [ped(0, 5)], conVideo: false) {
            $0.limpiarVoz = true
            $0.limpiarVozCuanto = 1
        }
        try igual(con.pistasDeMezcla.map(\.limpia), [false, true])
        try igual(con.pistasDeMezcla.map(\.archivo), ["microfono.mov", "microfono.mov"])
        let ruidoSin = energia(try leerMezcla(sin), desde: 0.1, hasta: 0.9)
        let ruidoCon = energia(try leerMezcla(con), desde: 0.1, hasta: 0.9)
        try esperar(ruidoSin > 0.01, "sin ruido de base: \(ruidoSin)")
        try esperar(ruidoCon < 0.3 * ruidoSin, "ruido sin limpiar \(ruidoSin), limpio \(ruidoCon)")
        var audio = AudioProyecto()
        audio.limpiarVoz = true
        audio.limpiarVozCuanto = 0.5
        let mitad = con.mezcla(para: audio, mapa: .identidad(duracion: 5))
        for p in con.pistasDeMezcla {
            try cerca(Double(volumenInicial(mitad, p.id) ?? -1), 0.5, 1e-6)
        }
    }
    prueba("composición: la voz y su limpia juntas no pasan del umbral en la vista previa") {
        // Picos cerca de 0 dBFS, Limpiar voz a mitad y una ganancia sobre 100 %: por el camino de la vista previa
        // (`mezcla(para:)`, sin el limitador final de la exportación) la suma de las dos no pasa de 0,891. Pasa porque el
        // volumen de la mezcla se aplica después del tap: cada limitador ve la señal entera y acota a 0,891 antes del
        // reparto v·(1 − p) y v·p, así que la suma queda en 0,891 (medido el 2026-12-09: 0,8910 en los tres casos).
        let c = try carpetaComposicion("voz-limpia-pico", duracion: 4, micDesde: 0, amplitud: 0.85, canales: 1)
        try escribirLimpiaSeno(c, duracion: 4, amplitud: 0.85)
        let comp = try componer(c, contenido: [ped(0, 4)], conVideo: false) { $0.limpiarVoz = true }
        try igual(comp.pistasDeMezcla.map(\.limpia), [false, true])
        func picoCon(_ cambiar: (inout AudioProyecto) -> Void) throws -> Double {
            var audio = AudioProyecto()
            audio.limpiarVoz = true
            audio.limpiarVozCuanto = 0.5
            cambiar(&audio)
            return pico(try leerMezcla(comp, mezcla: comp.mezcla(para: audio, mapa: .identidad(duracion: 4))),
                        desde: 1.3, hasta: 2.7)
        }
        let tramo = try picoCon { $0.voz = [TramoAudio(inicio: 1, fin: 3, volumen: 2)] }
        try esperar(tramo <= 0.891 + 0.02, "tramo al 200 %: pico \(tramo)")
        let emparejado = try picoCon {
            $0.emparejarVolumen = true
            $0.gananciasVoz = [GananciaVoz(inicio: 0, fin: 4, ganancia: 1.6)]
        }
        try esperar(emparejado <= 0.891 + 0.02, "Emparejar con ganancia 1,6: pico \(emparejado)")
        // El ejemplo de la revisión final: 70 % con una ganancia de 1,26 (+2 dB).
        let setenta = try picoCon {
            $0.limpiarVozCuanto = 0.7
            $0.voz = [TramoAudio(inicio: 1, fin: 3, volumen: 1.26)]
        }
        try esperar(setenta <= 0.891 + 0.02, "70 % con 1,26: pico \(setenta)")
        // Sin ganancia sobre 100 % nada se limita: la suma suena entera (0,85).
        let normal = try picoCon { _ in }
        try cerca(normal, 0.85, 0.05)
    }
    prueba("composición: la voz y su limpia juntas no pasan del umbral en la vista previa (mezcla compartida)") {
        // Picos cerca de 0 dBFS, Limpiar voz a mitad y una ganancia sobre 100 %: por el camino de la vista previa
        // (`mezclaCompartida(para:)`, el camino real de la vista previa, sin el limitador final de la exportación) la suma de las dos no pasa de 0,891. Pasa porque el
        // volumen de la mezcla se aplica después del tap: cada limitador ve la señal entera y acota a 0,891 antes del
        // reparto v·(1 − p) y v·p, así que la suma queda en 0,891 (medido el 2026-12-09: 0,8910 en los tres casos).
        let c = try carpetaComposicion("voz-limpia-pico-compartida", duracion: 4, micDesde: 0, amplitud: 0.85, canales: 1)
        try escribirLimpiaSeno(c, duracion: 4, amplitud: 0.85)
        let comp = try componer(c, contenido: [ped(0, 4)], conVideo: false) { $0.limpiarVoz = true }
        try igual(comp.pistasDeMezcla.map(\.limpia), [false, true])
        func mezclaCompartidaDe(_ comp: ComposicionEditada, _ audio: AudioProyecto) throws -> MezclaCompartida {
            guard let mc = comp.mezclaCompartida(para: audio, mapa: .identidad(duracion: 4)) else {
                throw Falla(description: "sin mezcla compartida")
            }
            return mc
        }
        func picoCon(_ cambiar: (inout AudioProyecto) -> Void) throws -> Double {
            var audio = AudioProyecto()
            audio.limpiarVoz = true
            audio.limpiarVozCuanto = 0.5
            cambiar(&audio)
            return pico(try leerMezcla(comp, mezcla: try mezclaCompartidaDe(comp, audio).mezcla),
                        desde: 1.3, hasta: 2.7)
        }
        let tramo = try picoCon { $0.voz = [TramoAudio(inicio: 1, fin: 3, volumen: 2)] }
        try esperar(tramo <= 0.891 + 0.02, "tramo al 200 %: pico \(tramo)")
        let emparejado = try picoCon {
            $0.emparejarVolumen = true
            $0.gananciasVoz = [GananciaVoz(inicio: 0, fin: 4, ganancia: 1.6)]
        }
        try esperar(emparejado <= 0.891 + 0.02, "Emparejar con ganancia 1,6: pico \(emparejado)")
        // El ejemplo de la revisión final: 70 % con una ganancia de 1,26 (+2 dB).
        let setenta = try picoCon {
            $0.limpiarVozCuanto = 0.7
            $0.voz = [TramoAudio(inicio: 1, fin: 3, volumen: 1.26)]
        }
        try esperar(setenta <= 0.891 + 0.02, "70 % con 1,26: pico \(setenta)")
        // Sin ganancia sobre 100 % nada se limita: la suma suena entera (0,85).
        let normal = try picoCon { _ in }
        try cerca(normal, 0.85, 0.05)
    }
    prueba("composición: sin voz limpia la original va entera") {
        let c = try carpetaConVoz("comp-sin-limpia", duracion: 5, conLimpio: false)
        let base = try componer(c, contenido: [ped(0, 5)], conVideo: false)
        let con = try componer(c, contenido: [ped(0, 5)], conVideo: false) {
            $0.limpiarVoz = true
            $0.limpiarVozCuanto = 0.7
        }
        try igual(con.pistasDeMezcla.map(\.limpia), [false])
        try cerca(Double(volumenInicial(con.mezclaAudio, con.pistasDeMezcla[0].id) ?? -1), 1, 1e-6)
        let rmsBase = energia(try leerMezcla(base), desde: 0, hasta: 5)
        let rmsCon = energia(try leerMezcla(con), desde: 0, hasta: 5)
        try esperar(rmsBase > 0.01 && abs(rmsCon - rmsBase) <= 0.01 * rmsBase, "RMS sin limpiar \(rmsBase), encendido \(rmsCon)")
        // Dos segmentos y solo el primero limpio: el segundo suena entero.
        let d = try carpetaConVoz("comp-dos-segmentos", duracion: 12, conLimpio: true)
        try FileManager.default.copyItem(at: d.appendingPathComponent("microfono.mov"), to: d.appendingPathComponent("microfono-2.mov"))
        var e = try Eventos.cargar(d.appendingPathComponent("eventos.json"))
        e.microfonoSegmentos = [SegmentoAudio(archivo: "microfono-2.mov", inicio: 1006)]
        try e.guardar(d.appendingPathComponent("eventos.json"))
        let dos = try componer(d, contenido: [ped(0, 12)], conVideo: false) {
            $0.limpiarVoz = true
            $0.limpiarVozCuanto = 0.7
        }
        func volumen(_ archivo: String, limpia: Bool) throws -> Double {
            guard let p = dos.pistasDeMezcla.first(where: { $0.archivo == archivo && $0.limpia == limpia }) else {
                throw Falla(description: "falta la pista de \(archivo) (limpia: \(limpia)): \(dos.pistasDeMezcla)")
            }
            return Double(volumenInicial(dos.mezclaAudio, p.id) ?? -1)
        }
        try igual(dos.pistasDeMezcla.count, 3)
        try cerca(try volumen("microfono.mov", limpia: false), 0.3, 1e-6)
        try cerca(try volumen("microfono.mov", limpia: true), 0.7, 1e-6)
        try cerca(try volumen("microfono-2.mov", limpia: false), 1, 1e-6)
    }
    prueba("composición: si no se puede leer el primer cuadro, el origen es el comienzo de la pista y queda anotado") {
        let c = try carpetaComposicion("origen-respaldo", duracion: 1)
        let otra = c.appendingPathComponent("otra.mov")
        try escribirVideoPrueba(otra, ancho: 64, alto: 40, cuadros: [(0, azul)], duracion: 1)
        let asset = AVURLAsset(url: c.appendingPathComponent("pantalla.mov"))
        guard let pista = try esperarAsyncPrueba({ try await asset.loadTracks(withMediaType: .video).first }) else {
            throw Falla(description: "sin pista de video")
        }
        let inicio = try esperarAsyncPrueba { try await pista.load(.timeRange) }.start
        // Un lector de otro archivo no puede leer esta pista: se cae al respaldo.
        var avisos: [Aviso] = []
        let origen = withExtendedLifetime(asset) { origenDeVideo(pista, de: AVURLAsset(url: otra), avisos: &avisos) }
        try cerca(origen.seconds, inicio.seconds, 1e-9)
        try igual(avisos.count, 1)
        if case .tecnico(let t)? = avisos.first { try esperar(t.contains("comienzo de la pista"), t) }
        else { throw Falla(description: "falta el aviso técnico: \(avisos)") }
    }
}
