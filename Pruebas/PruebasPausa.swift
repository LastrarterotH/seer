import Foundation
import AVFoundation
import CoreMedia
import CoreVideo

/// Un cuadro BGRA gris de 64x64 en un CMSampleBuffer listo, con PTS `t` en segundos (escala de nanosegundos, como
/// los de ScreenCaptureKit).
private func cuadroDePrueba(t: Double) -> CMSampleBuffer {
    var pixeles: CVPixelBuffer?
    CVPixelBufferCreate(nil, 64, 64, kCVPixelFormatType_32BGRA,
                        [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()] as CFDictionary, &pixeles)
    let p = pixeles!
    CVPixelBufferLockBaseAddress(p, [])
    memset(CVPixelBufferGetBaseAddress(p)!, 128, CVPixelBufferGetBytesPerRow(p) * 64)
    CVPixelBufferUnlockBaseAddress(p, [])
    var formato: CMVideoFormatDescription?
    CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: p, formatDescriptionOut: &formato)
    var tiempo = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMTime(seconds: t, preferredTimescale: 1_000_000_000),
                                    decodeTimeStamp: .invalid)
    var buffer: CMSampleBuffer?
    CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: p, formatDescription: formato!,
                                             sampleTiming: &tiempo, sampleBufferOut: &buffer)
    return buffer!
}

/// Entrega un cuadro y deja respirar al codificador (en tiempo real descarta si no está listo).
private func entregar(_ e: EscritorDeVideo, _ t: Double) {
    e.agregar(cuadroDePrueba(t: t))
    Thread.sleep(forTimeInterval: 0.004)
}

/// Un escritor de video de prueba en una carpeta nueva.
private func escritorDePrueba(_ nombre: String, reloj: RelojPausa, retener: Bool = false) throws -> (EscritorDeVideo, URL) {
    let url = try carpetaNueva(nombre).appendingPathComponent("pantalla.mov")
    return (EscritorDeVideo(url: url, codec: .h264, bitrate: 2_000_000, reloj: reloj, retener: retener), url)
}

private func crecientes(_ xs: [Double]) -> Bool { zip(xs, xs.dropFirst()).allSatisfy { $0 < $1 } }

/// Los PTS leídos (tiempo de la pista, desde 0) pasados al reloj del sistema con el primer cuadro escrito.
private func ptsEnReloj(_ url: URL, _ e: EscritorDeVideo) throws -> [Double] {
    let inicio = e.estado.primerPTS ?? .nan
    return try ptsLeidos(url).map { $0 + inicio }
}

/// Un buffer PCM float32 estéreo (L = R) de `cuadros` a 48 kHz desde `pts`, entrelazado o no. `valor(τ)` da la muestra
/// en el instante τ del reloj del sistema.
private func bufferAudio(cuadros: Int, pts: Double, entrelazado: Bool = true, valor: (Double) -> Float) -> CMSampleBuffer {
    let hz = 48000.0
    var asbd = AudioStreamBasicDescription(
        mSampleRate: hz, mFormatID: kAudioFormatLinearPCM,
        mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | (entrelazado ? 0 : kAudioFormatFlagIsNonInterleaved),
        mBytesPerPacket: entrelazado ? 8 : 4, mFramesPerPacket: 1, mBytesPerFrame: entrelazado ? 8 : 4,
        mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
    var formato: CMAudioFormatDescription?
    CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0,
                                   magicCookie: nil, extensions: nil, formatDescriptionOut: &formato)
    let v = (0..<cuadros).map { valor(pts + Double($0) / hz) }
    let datos = entrelazado ? v.flatMap { [$0, $0] } : v + v
    let bytes = datos.count * 4
    var bloque: CMBlockBuffer?
    CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil,
                                       customBlockSource: nil, offsetToData: 0, dataLength: bytes, flags: 0, blockBufferOut: &bloque)
    datos.withUnsafeBytes { _ = CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: bloque!, offsetIntoDestination: 0, dataLength: bytes) }
    var buffer: CMSampleBuffer?
    CMAudioSampleBufferCreateReadyWithPacketDescriptions(
        allocator: nil, dataBuffer: bloque!, formatDescription: formato!, sampleCount: cuadros,
        presentationTimeStamp: CMTime(seconds: pts, preferredTimescale: 48000), packetDescriptions: nil, sampleBufferOut: &buffer)
    return buffer!
}

/// Los canales de un buffer PCM float32 (uno por AudioBuffer si no es entrelazado; uno solo, entrelazado, si lo es).
private func canalesDe(_ b: CMSampleBuffer) -> [[Float]] {
    var tamano = 0
    CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(b, bufferListSizeNeededOut: &tamano, bufferListOut: nil, bufferListSize: 0,
                                                            blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, blockBufferOut: nil)
    let memoria = UnsafeMutableRawPointer.allocate(byteCount: tamano, alignment: 16)
    defer { memoria.deallocate() }
    let lista = memoria.bindMemory(to: AudioBufferList.self, capacity: 1)
    var bloque: CMBlockBuffer?
    CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(b, bufferListSizeNeededOut: nil, bufferListOut: lista, bufferListSize: tamano,
                                                            blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, blockBufferOut: &bloque)
    return withExtendedLifetime(bloque) {
        UnsafeMutableAudioBufferListPointer(lista).map { a in
            Array(UnsafeBufferPointer(start: a.mData?.assumingMemoryBound(to: Float.self), count: Int(a.mDataByteSize) / 4))
        }
    }
}

/// Espera a que el escritor acepte otro buffer (en tiempo real descarta el que llega sin lugar), sin suponer cuánto
/// tarda el codificador.
private func esperarListo(_ e: EscritorDeAudio, linea: Int = #line) throws {
    let limite = Date().addingTimeInterval(5)
    while !e.listoParaMas {
        if Date() > limite { throw Falla(description: "línea \(linea): el escritor de audio no quedó listo en 5 s") }
        Thread.sleep(forTimeInterval: 0.0002)
    }
}

/// El mismo buffer sin duración (CMSampleBufferGetDuration inválida), como llegan algunos.
private func sinDuracion(_ b: CMSampleBuffer) -> CMSampleBuffer {
    var tiempo = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMSampleBufferGetPresentationTimeStamp(b), decodeTimeStamp: .invalid)
    var copia: CMSampleBuffer?
    CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: b, sampleTimingEntryCount: 1, sampleTimingArray: &tiempo, sampleBufferOut: &copia)
    return copia!
}

/// Graba con un `EscritorDeAudio` con reloj 200 buffers de 1024 cuadros desde 1000 con tres pausas que empiezan y
/// terminan a mitad de un buffer. Dentro de las pausas suena un tono fuerte de 1 kHz; fuera hay silencio, salvo un
/// tono de 440 Hz de 80 ms que empieza justo al reanudar. Cada pausa se aplica antes del buffer en que cae (como llegan
/// de ScreenCaptureKit, después de su instante). Devuelve el archivo y los empalmes.
private func grabarConTresPausas(entrelazado: Bool) throws -> (url: URL, empalmes: [Double], escritor: EscritorDeAudio) {
    let L = 1024.0 / 48000
    func en(_ buffers: Int, _ cuadros: Int) -> Double { 1000 + (Double(buffers) * 1024 + Double(cuadros)) / 48000 }
    let pausas = [(en(20, 512), en(40, 256)), (en(70, 700), en(95, 400)), (en(120, 333), en(150, 800))]
    let valor: (Double) -> Float = { tau in
        if pausas.contains(where: { tau >= $0.0 && tau < $0.1 }) { return Float(0.8 * sin(2 * Double.pi * 1000 * tau)) }
        if let p = pausas.first(where: { tau >= $0.1 && tau < $0.1 + 0.08 }) { return Float(0.8 * sin(2 * Double.pi * 440 * (tau - p.1))) }
        return 0
    }
    let url = try carpetaNueva("pausa-audio-recorte-\(entrelazado)").appendingPathComponent("microfono.mov")
    let r = RelojPausa()
    let e = EscritorDeAudio(url: url, bitrate: 128_000, reloj: r)
    var eventos = pausas.flatMap { [($0.0, true), ($0.1, false)] }
    for k in 0..<200 {
        let t = 1000 + Double(k) * L
        while let ev = eventos.first, ev.0 < t + L {
            if ev.1 { _ = r.pausar(en: ev.0) } else { _ = r.reanudar(en: ev.0) }
            eventos.removeFirst()
        }
        try esperarListo(e)
        e.agregar(bufferAudio(cuadros: 1024, pts: t, entrelazado: entrelazado, valor: valor))
    }
    try esperarAsyncPrueba { try await e.terminar() }
    return (url, r.empalmes, e)
}

func pruebasPausa() {
    prueba("marcar da ids seguidos y tiempos corridos; en pausa no marca") {
        let r = RelojPausa(); var c = ContadorMarcadores()
        try igual(c.marcar(en: 5, reloj: r), Marcador(id: 1, t: 5))
        _ = r.pausar(en: 10); try igual(c.marcar(en: 12, reloj: r), nil); _ = r.reanudar(en: 14)
        try igual(c.marcar(en: 20, reloj: r), Marcador(id: 2, t: 16))
        // Justo al reanudar queda en el empalme (tiempo corrido).
        _ = r.pausar(en: 30); _ = r.reanudar(en: 33)
        try igual(c.marcar(en: 33, reloj: r), Marcador(id: 3, t: 26))
    }

    prueba("RelojPausa: una pausa de 10 a 14") {
        let r = RelojPausa(); _ = r.pausar(en: 10); try igual(r.reanudar(en: 14), 10)
        try igual(r.corrido(9), 9); try igual(r.corrido(12), nil); try igual(r.corrido(14), 10); try igual(r.corrido(15), 11)
        try igual(r.limitado(12), 10); try igual(r.limitado(15), 11)
        try esperar(!r.enPausa)
    }

    prueba("RelojPausa: pausa abierta descarta todo desde su inicio") {
        let r = RelojPausa()
        try esperar(!r.enPausa)
        try esperar(r.pausar(en: 10))
        try esperar(r.enPausa)
        try igual(r.corrido(9), 9)
        try igual(r.corrido(12), nil); try igual(r.corrido(100), nil)
        try igual(r.limitado(100), 10)
        try igual(r.empalmes, [])
    }

    prueba("RelojPausa: dos pausas y sus empalmes") {
        let r = RelojPausa()
        _ = r.pausar(en: 10); try igual(r.reanudar(en: 14), 10)
        _ = r.pausar(en: 20); try igual(r.reanudar(en: 25), 16)
        try igual(r.empalmes, [10, 16])
        try igual(r.corrido(30), 21)
        try igual(r.corrido(22), nil)
        try igual(r.limitado(22), 16)
    }

    prueba("RelojPausa: pausar dos veces o reanudar sin pausa no hace nada") {
        let r = RelojPausa()
        try igual(r.reanudar(en: 5), nil)
        try igual(r.pausar(en: 10), true)
        try igual(r.pausar(en: 11), false)
        try igual(r.reanudar(en: 14), 10)
        try igual(r.reanudar(en: 15), nil)
        try igual(r.empalmes, [10])
        try igual(r.corrido(15), 11)
    }

    prueba("RelojPausa: un buffer que toca la pausa se descarta") {
        let r = RelojPausa(); _ = r.pausar(en: 10); _ = r.reanudar(en: 14)
        try igual(r.corrido(9.99, duracion: 0.02), nil)
        try igual(r.corrido(9.98, duracion: 0.02), 9.98)
        try igual(r.corrido(13.99, duracion: 0.02), nil)
        try igual(r.corrido(14, duracion: 0.02), 10)
        let abierta = RelojPausa(); _ = abierta.pausar(en: 10)
        try igual(abierta.corrido(9.99, duracion: 0.02), nil)
        try igual(abierta.corrido(9.98, duracion: 0.02), 9.98)
    }

    prueba("correr descarta las muestras de la pausa y corre las demás") {
        let r = RelojPausa(); _ = r.pausar(en: 10); _ = r.reanudar(en: 14)
        let m = [9.0, 12, 15].map { MuestraMouse(t: $0, x: $0, y: 1, forma: .flecha) }
        let corridas = r.correr(m, tiempo: \.t)
        try igual(corridas.map(\.t), [9, 11])
        try igual(corridas.map(\.x), [9, 15])     // solo cambia el tiempo
    }

    prueba("cerrarClicsEnEmpalmes: un clic bajado antes de la pausa se suelta en el empalme") {   // Review Focus 3
        let abajo = Clic(t: 1, x: 5, y: 6, boton: .izquierdo, baja: true)
        try igual(cerrarClicsEnEmpalmes([abajo], empalmes: [2]), [abajo, Clic(t: 2, x: 5, y: 6, boton: .izquierdo, baja: false)])
        // Un par bajada y subida antes del empalme no cambia.
        let arriba = Clic(t: 1.5, x: 7, y: 8, boton: .izquierdo, baja: false)
        try igual(cerrarClicsEnEmpalmes([abajo, arriba], empalmes: [2]), [abajo, arriba])
        // Un derecho abierto se cierra aparte, con su propia posición.
        let derecho = Clic(t: 1.2, x: 9, y: 9, boton: .derecho, baja: true)
        try igual(cerrarClicsEnEmpalmes([abajo, derecho, arriba], empalmes: [2]),
                  [abajo, derecho, arriba, Clic(t: 2, x: 9, y: 9, boton: .derecho, baja: false)])
        // Una bajada después del empalme no se toca.
        let despues = Clic(t: 3, x: 1, y: 1, boton: .izquierdo, baja: true)
        try igual(cerrarClicsEnEmpalmes([despues], empalmes: [2]), [despues])
        // Con dos empalmes, cada uno cierra lo que quedó abierto antes de él.
        try igual(cerrarClicsEnEmpalmes([abajo, despues], empalmes: [2, 4]),
                  [abajo, Clic(t: 2, x: 5, y: 6, boton: .izquierdo, baja: false), despues,
                   Clic(t: 4, x: 1, y: 1, boton: .izquierdo, baja: false)])
        try igual(cerrarClicsEnEmpalmes([abajo], empalmes: []), [abajo])
    }

    prueba("EscritorDeAudio con reloj no guarda la pausa y el archivo es continuo") {
        let url = try carpetaNueva("pausa-audio").appendingPathComponent("microfono.mov")
        let r = RelojPausa()
        let e = EscritorDeAudio(url: url, bitrate: 128_000, reloj: r)
        for k in 0..<40 {
            let t = 1000 + Double(k) * 0.1
            if k == 10 { _ = r.pausar(en: 1001) }
            if k == 20 { _ = r.reanudar(en: 1002) }
            e.agregar(bufferSeno(cuadros: 4800, desde: k * 4800, pts: t))
            Thread.sleep(forTimeInterval: 0.003)
        }
        try esperarAsyncPrueba { try await e.terminar() }
        try igual(e.primerPTS, 1000)
        guard let d = try duracionAudio(url) else { throw Falla(description: "sin pista de audio") }
        try cerca(d, 3.0, 0.05)
    }

    prueba("audio sin duración en el buffer: el que cruza el inicio de la pausa no pasa entero") {
        let url = try carpetaNueva("pausa-audio-sin-duracion").appendingPathComponent("microfono.mov")
        let r = RelojPausa()
        let e = EscritorDeAudio(url: url, bitrate: 128_000, reloj: r)
        for k in 0..<40 {
            let t = 1000 + Double(k) * 0.1
            if k == 10 { _ = r.pausar(en: 1001.05) }      // a mitad del buffer de 1001,0 a 1001,1
            if k == 20 { _ = r.reanudar(en: 1002) }
            let b = sinDuracion(bufferSeno(cuadros: 4800, desde: k * 4800, pts: t))
            try esperar(!CMSampleBufferGetDuration(b).isValid, "el buffer de prueba debía venir sin duración")
            try esperarListo(e)
            e.agregar(b)
        }
        try esperarAsyncPrueba { try await e.terminar() }
        try igual(e.descartados, 0)
        guard let d = try duracionAudio(url) else { throw Falla(description: "sin pista de audio") }
        // 1 s antes de la pausa, la mitad del buffer que la cruza y 2 s después: 3,05 s (entero serían 3,10).
        try cerca(d, 3.05, 0.02)
    }

    prueba("EscritorDeVideo con reloj corre los tiempos y descarta la pausa") {
        let r = RelojPausa()
        let (e, url) = try escritorDePrueba("pausa-video", reloj: r)
        for k in 0..<90 {
            let t = 1000 + Double(k) / 30
            if t >= 1001, !r.enPausa, r.empalmes.isEmpty { _ = r.pausar(en: 1001) }
            if t >= 1002, r.enPausa { _ = r.reanudar(en: 1002) }
            entregar(e, t)
        }
        try esperarAsyncPrueba { try await e.terminar(fin: r.limitado(1003)) }
        try igual(e.estado.descartados, 0)
        let pts = try ptsEnReloj(url, e)
        try igual(pts.count, 60)
        try esperar(crecientes(pts), "PTS no crecientes: \(pts)")
        let saltos = zip(pts, pts.dropFirst()).map { $1 - $0 }
        try esperar(saltos.allSatisfy { $0 <= 1.0 / 30 + 0.002 }, "hay un salto: \(saltos.max() ?? 0)")
        try esperar((pts.last ?? 9999) < 1002, "último \(pts.last ?? -1)")
        try igual(e.estado.primerPTS, 1000)
        try cerca(pts.first ?? 0, 1000, 1e-6)
    }

    prueba("pantalla quieta tras reanudar: el último cuadro de la pausa va en el empalme") {   // Review Focus 2
        let r = RelojPausa()
        let (e, url) = try escritorDePrueba("pausa-quieta", reloj: r, retener: true)
        for k in 0..<30 { entregar(e, 1000 + Double(k) / 30) }
        _ = r.pausar(en: 1001)
        entregar(e, 1001.5)
        try igual(r.reanudar(en: 1002), 1001)
        e.reanudar(empalme: 1001)
        try esperarAsyncPrueba { try await e.terminar(fin: r.limitado(1002.5)) }
        let pts = try ptsEnReloj(url, e)
        try igual(pts.count, 31)
        try cerca(pts.last ?? 0, 1001, 0.001)
        try cerca(duracionDe(url), 1.5, 0.04)
    }

    prueba("un cuadro que llega antes de reanudar no rompe el orden") {   // Review Focus 2
        let r = RelojPausa()
        let (e, url) = try escritorDePrueba("pausa-orden", reloj: r, retener: true)
        for k in 0..<30 { entregar(e, 1000 + Double(k) / 30) }
        _ = r.pausar(en: 1001)
        entregar(e, 1001.5)
        try igual(r.reanudar(en: 1002), 1001)
        entregar(e, 1002.0)
        entregar(e, 1002.0 + 1.0 / 30)
        e.reanudar(empalme: 1001)
        try esperarAsyncPrueba { try await e.terminar(fin: r.limitado(1002.5)) }
        try igual(e.estado.fallo, nil)
        let pts = try ptsEnReloj(url, e)
        try esperar(crecientes(pts), "PTS no crecientes: \(pts)")
        try igual(pts.count, 32)
        try cerca(pts.last ?? 0, 1001 + 1.0 / 30, 0.001)
    }

    prueba("parar en pausa: la duración acaba en el inicio de la pausa y el cuadro retenido no se escribe") {   // Review Focus 1
        let r = RelojPausa()
        let (e, url) = try escritorDePrueba("pausa-parar", reloj: r, retener: true)
        for k in 0..<30 { entregar(e, 1000 + Double(k) / 30) }
        _ = r.pausar(en: 1001)
        entregar(e, 1001.5)
        try esperarAsyncPrueba { try await e.terminar(fin: r.limitado(1003)) }
        try cerca(duracionDe(url), 1.0, 0.04)
        let pts = try ptsEnReloj(url, e)
        try igual(pts.count, 30)
        try esperar((pts.last ?? 9999) < 1001, "último \(pts.last ?? -1)")
        // Reanudar después de terminar tampoco lo escribe.
        e.reanudar(empalme: 1001)
        try igual(e.estado.cuadros, 30)
    }

    prueba("pausa antes del primer cuadro: el primero es el retenido, en el empalme") {
        let r = RelojPausa()
        let (e, _) = try escritorDePrueba("pausa-primero", reloj: r, retener: true)
        var recibido: Double?
        e.alPrimerCuadro = { pts, _, _ in recibido = pts }
        _ = r.pausar(en: 999)
        entregar(e, 999.5)
        try igual(e.estado.primerPTS, nil)
        try igual(r.reanudar(en: 1000), 999)
        e.reanudar(empalme: 999)
        try igual(e.estado.primerPTS, 999)
        try igual(recibido, 999)
        try esperarAsyncPrueba { try await e.terminar(fin: 999.5) }
    }

    prueba("recortarAudio deja exactamente las muestras del rango, entrelazado o no") {
        for entrelazado in [true, false] {
            let b = bufferAudio(cuadros: 10, pts: 5, entrelazado: entrelazado) { Float(($0 - 5) * 48000) }
            guard let r = recortarAudio(b, desde: 3, hasta: 7, pts: CMTime(value: 123, timescale: 48000)) else {
                throw Falla(description: "no recortó (entrelazado: \(entrelazado))")
            }
            try igual(CMSampleBufferGetNumSamples(r), 4)
            try igual(CMSampleBufferGetPresentationTimeStamp(r), CMTime(value: 123, timescale: 48000))
            try cerca(CMSampleBufferGetDuration(r).seconds, 4.0 / 48000, 1e-9)
            let canales = canalesDe(r)
            if entrelazado { try igual(canales, [[3, 3, 4, 4, 5, 5, 6, 6]]) } else { try igual(canales, [[3, 4, 5, 6], [3, 4, 5, 6]]) }
        }
        try esperar(recortarAudio(bufferAudio(cuadros: 10, pts: 5) { _ in 0 }, desde: 4, hasta: 11, pts: .zero) == nil)
    }

    prueba("RelojPausa.fuera da los tramos de un buffer que quedan fuera de las pausas") {
        let r = RelojPausa(); _ = r.pausar(en: 10); _ = r.reanudar(en: 14)
        func tramos(_ t: Double, _ d: Double) -> [[Double]] { r.fuera(t, duracion: d).map { [$0.inicio, $0.fin] } }
        try igual(tramos(8, 1), [[8, 9]])
        try igual(tramos(9.5, 1), [[9.5, 10]])
        try igual(tramos(13.5, 1), [[14, 14.5]])
        try igual(tramos(11, 1), [])
        try igual(tramos(9.5, 5), [[9.5, 10], [14, 14.5]])     // una pausa más corta que el buffer
        try igual(tramos(9.98, 0.02), [[9.98, 10]])
        let abierta = RelojPausa(); _ = abierta.pausar(en: 10)
        try igual(abierta.fuera(9.5, duracion: 1).map { [$0.inicio, $0.fin] }, [[9.5, 10]])
    }

    prueba("audio con pausas a mitad de buffer: el tono tras cada empalme empieza en su tiempo corrido y no se acumula") {
        // Antes se descartaba entero el buffer que cruzaba cada borde y AVAssetWriter cerraba ese hueco al codificar:
        // lo de después del empalme se adelantaba unos 20 ms por pausa. La tolerancia de 2 ms cubre la detección
        // por umbral (0,05 de un seno de 0,8 a 440 Hz se pasa en menos de 0,1 ms) y el redondeo a una muestra en
        // cada corte; el cebado del AAC lo descuenta el lector (sin pausas el tono cae en su muestra exacta).
        for entrelazado in [true, false] {
            let g = try grabarConTresPausas(entrelazado: entrelazado)
            try igual(g.escritor.descartados, 0)
            try igual(g.empalmes.count, 3)
            guard let dur = try duracionAudio(g.url) else { throw Falla(description: "sin pista de audio") }
            let pausado: Int = (20 * 1024 - 256) + (25 * 1024 - 300) + (30 * 1024 + 467)     // en cuadros
            let esperada = Double(200 * 1024 - pausado) / 48000
            try cerca(dur, esperada, 0.003)
            let m = try muestrasMono(g.url, desde: 0, hasta: dur)
            var errores: [Double] = []
            for e in g.empalmes {
                let esperado = e - 1000
                let desde = Int((esperado - 0.015) * 48000)
                guard let k = (desde..<min(m.count, desde + 2400)).first(where: { abs(m[$0]) > 0.05 }) else {
                    throw Falla(description: "sin tono tras el empalme \(esperado)")
                }
                errores.append(Double(k) / 48000 - esperado)
                // Justo antes del empalme hay silencio: ninguna muestra de la pausa (el tono de 1 kHz) se escribió.
                let antes = m[max(0, desde)..<Int((esperado - 0.002) * 48000)].map { abs($0) }.max() ?? 0
                try esperar(antes < 0.05, "sonido antes del empalme \(esperado): \(antes) (entrelazado: \(entrelazado))")
            }
            try esperar(errores.allSatisfy { abs($0) <= 0.002 }, "el tono no cae en el empalme: \(errores) (entrelazado: \(entrelazado))")
            try esperar(abs(errores[2] - errores[0]) <= 0.001, "el desfase se acumula: \(errores)")
            // En ningún lado del archivo suena el tono de 1 kHz de las pausas.
            try esperar(m.indices.allSatisfy { k in abs(m[k]) <= 0.05 || g.empalmes.contains { e in
                let x = Double(k) / 48000 - (e - 1000); return x >= -0.003 && x < 0.085 } },
                        "hay sonido fuera de los tonos tras los empalmes (entrelazado: \(entrelazado))")
        }
    }

    prueba("RegistroPista con reloj no cuenta la pausa, no anota su formato y da los huecos en tiempo corrido") {
        let L = 1024.0 / 48000
        let r = RelojPausa()
        let a = 1000 + 50.5 * L, b = 1000 + 100.5 * L
        var reg = RegistroPista()
        for k in 0..<150 where !(120..<126).contains(k) {      // un hueco de verdad de 6 buffers después de la pausa
            let t = 1000 + Double(k) * L
            if t + L > a, !r.enPausa, r.empalmes.isEmpty { _ = r.pausar(en: a) }
            if t + L > b, r.enPausa { _ = r.reanudar(en: b) }
            let enPausa = (51...99).contains(k)                  // en la pausa llega otro formato
            reg.buffer(pts: t, duracion: L, hz: enPausa ? 24000 : 48000, canales: enPausa ? 1 : 2, reloj: r)
        }
        try igual(reg.buffers, 150 - 51 - 6)                    // ni los de la pausa ni los dos que la cruzan
        try igual(reg.formatos, ["48000 Hz, 2 canales"])
        try igual(reg.huecos.count, 1)
        try cerca(reg.huecos[0].segundo, 120 * L - (b - a), 1e-9)
        try cerca(reg.huecos[0].duracion, 6 * L, 1e-9)
    }

    prueba("marcos en pausa: ninguno llega al diario durante la pausa; solo el último, en el empalme al reanudar") {
        let r = RelojPausa()
        var f = MarcosEnPausa()
        func marco(_ t: Double, _ x: Double) -> MarcoEnTiempo { MarcoEnTiempo(t: t, marco: CGRect(x: x, y: 0, width: 100, height: 80)) }
        try igual(f.pasar([marco(5, 1)], reloj: r), [marco(5, 1)])
        _ = r.pausar(en: 10)
        try igual(f.pasar([marco(11, 2), marco(12, 3)], reloj: r), [])
        try igual(f.pasar([marco(13, 4)], reloj: r), [])
        try igual(f.pasar([], reloj: r), [])
        _ = r.reanudar(en: 14)
        try igual(f.pasar([marco(15, 5)], reloj: r), [marco(10, 4), marco(11, 5)])
        try igual(f.pasar([], reloj: r), [])                    // el de la pausa se escribe una sola vez
        // Pausa, reanudar y otra pausa antes de volcar: el de la primera sale en su empalme y el de la segunda espera.
        _ = r.pausar(en: 20); let m1 = marco(21, 6)
        _ = r.reanudar(en: 22); _ = r.pausar(en: 23)
        try igual(f.pasar([m1, marco(24, 7)], reloj: r), [marco(16, 6)])      // 20 − 4 de la primera pausa
        // Si se para en pausa, el último marco de la pausa nunca se escribe.
        try igual(f.pasar([marco(25, 8)], reloj: r), [])
        try igual(f.pasar([], reloj: r), [])
    }
}
