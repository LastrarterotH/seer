import Foundation
import AVFoundation
import CoreMedia

/// Buffer de audio PCM float32 entrelazado con un seno de 440 Hz.
private func bufferSeno(cuadros: Int, desde: Int, pts: Double, frecuencia: Double = 48000, canales: Int = 2) -> CMSampleBuffer {
    var asbd = AudioStreamBasicDescription(
        mSampleRate: frecuencia, mFormatID: kAudioFormatLinearPCM,
        mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
        mBytesPerPacket: UInt32(4 * canales), mFramesPerPacket: 1, mBytesPerFrame: UInt32(4 * canales),
        mChannelsPerFrame: UInt32(canales), mBitsPerChannel: 32, mReserved: 0)
    var formato: CMAudioFormatDescription?
    CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0,
                                   magicCookie: nil, extensions: nil, formatDescriptionOut: &formato)
    var datos = [Float](repeating: 0, count: cuadros * canales)
    for i in 0..<cuadros {
        let v = Float(0.5 * sin(2 * Double.pi * 440 * Double(desde + i) / frecuencia))
        for c in 0..<canales { datos[i * canales + c] = v }
    }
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

/// Escribe 2 s de seno a `hz` y `canales` con un `EscritorDeAudio` de 128 kbps (como el micrófono) y devuelve la
/// duración y la tasa de muestreo de la pista guardada.
private func guardarSeno2s(hz: Double, canales: Int) throws -> (duracion: Double, tasa: Double) {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("audio-\(Int(hz))-\(canales)-\(UUID().uuidString).mov")
    defer { try? FileManager.default.removeItem(at: url) }
    let e = EscritorDeAudio(url: url, bitrate: 128_000)
    let total = Int(hz * 2), bloque = Int(hz / 48)
    var desde = 0
    while desde < total {
        e.agregar(bufferSeno(cuadros: min(bloque, total - desde), desde: desde, pts: 100.0 + Double(desde) / hz,
                             frecuencia: hz, canales: canales))
        desde += bloque
        if (desde / bloque) % 8 == 0 { Thread.sleep(forTimeInterval: 0.005) }
    }
    try esperarAsync { try await e.terminar() }
    try esperar(FileManager.default.fileExists(atPath: url.path), "no hay archivo")
    let asset = AVURLAsset(url: url)
    let pistas = try esperarAsync { try await asset.loadTracks(withMediaType: .audio) }
    try igual(pistas.count, 1)
    let formatos = try esperarAsync { try await pistas[0].load(.formatDescriptions) }
    let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(formatos[0])?.pointee
    let dur = try esperarAsync { try await asset.load(.duration) }
    return (dur.seconds, asbd?.mSampleRate ?? 0)
}

func pruebasAudio() {
    prueba("appsParaAudio separa las abiertas de las que faltan y respeta el orden") {
        let r = appsParaAudio(["a", "b"], abiertas: ["b", "c"])
        try igual(r.incluidas, ["b"])
        try igual(r.faltantes, ["a"])
        let o = appsParaAudio(["z", "y", "x"], abiertas: ["x", "z"])
        try igual(o.incluidas, ["z", "x"])
        try igual(o.faltantes, ["y"])
    }

    prueba("EscritorDeAudio escribe 2 s de seno AAC y primerPTS es el del primer buffer") {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("audio-prueba-\(UUID().uuidString).mov")
        defer { try? FileManager.default.removeItem(at: url) }
        let e = EscritorDeAudio(url: url, bitrate: 128_000)
        var desde = 0
        while desde < 96_000 {
            e.agregar(bufferSeno(cuadros: 1024, desde: desde, pts: 100.0 + Double(desde) / 48000))
            desde += 1024
            if desde % 8192 == 0 { Thread.sleep(forTimeInterval: 0.005) }
        }
        try igual(e.primerPTS, 100.0)
        try esperarAsync { try await e.terminar() }
        try esperar(FileManager.default.fileExists(atPath: url.path), "no hay archivo")
        let asset = AVURLAsset(url: url)
        let pistas = try esperarAsync { try await asset.loadTracks(withMediaType: .audio) }
        try igual(pistas.count, 1)
        let formatos = try esperarAsync { try await pistas[0].load(.formatDescriptions) }
        try igual(CMFormatDescriptionGetMediaSubType(formatos[0]), kAudioFormatMPEG4AAC)
        let dur = try esperarAsync { try await asset.load(.duration) }
        try cerca(dur.seconds, 2.0, 0.05)
    }

    prueba("EscritorDeAudio guarda 2 s de audio mono a 24 kHz (AirPods) con 128 kbps, a 48 kHz") {
        let r = try guardarSeno2s(hz: 24000, canales: 1)
        try cerca(r.duracion, 2.0, 0.1)
        try igual(r.tasa, 48000)
    }

    prueba("EscritorDeAudio guarda 2 s de audio mono a 16 kHz con 128 kbps, a 48 kHz") {
        let r = try guardarSeno2s(hz: 16000, canales: 1)
        try cerca(r.duracion, 2.0, 0.1)
        try igual(r.tasa, 48000)
    }

    prueba("EscritorDeAudio guarda 2 s a 44,1 y 48 kHz, en mono y en estéreo, siempre a 48 kHz") {
        for (hz, canales) in [(44100.0, 1), (44100.0, 2), (48000.0, 1), (48000.0, 2), (24000.0, 2), (16000.0, 2)] {
            let r = try guardarSeno2s(hz: hz, canales: canales)
            try cerca(r.duracion, 2.0, 0.1)
            try igual(r.tasa, 48000)
        }
    }

    prueba("EscritorDeAudio: mono a 320 kbps falla sin reintento; con el reintento sin tasa de bits se guarda completo") {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("reintento-\(UUID().uuidString).mov")
        defer { try? FileManager.default.removeItem(at: url) }
        let e = EscritorDeAudio(url: url, bitrate: 320_000)
        var avisos = 0
        e.alFallar = { _ in avisos += 1 }
        for k in 0..<100 {
            e.agregar(bufferSeno(cuadros: 960, desde: k * 960, pts: 100 + Double(k * 960) / 48000, canales: 1))
            if k % 8 == 7 { Thread.sleep(forTimeInterval: 0.005) }
        }
        try esperarAsync { try await e.terminar() }
        try igual(avisos, 0)
        let asset = AVURLAsset(url: url)
        let dur = try esperarAsync { try await asset.load(.duration) }
        try cerca(dur.seconds, 2.0, 0.15)
        try cerca(e.primerPTS ?? 0, 100, 1e-9)
    }

    prueba("EscritorDeAudio: un escritor que falla llama a alFallar una sola vez") {
        let url = URL(fileURLWithPath: "/no-existe-\(UUID().uuidString)/audio.mov")
        let e = EscritorDeAudio(url: url, bitrate: 128_000)
        var motivos: [String] = []
        e.alFallar = { motivos.append($0) }
        for k in 0..<30 { e.agregar(bufferSeno(cuadros: 960, desde: k * 960, pts: 100 + Double(k * 960) / 48000, canales: 1)) }
        try igual(motivos.count, 1)
        try esperar(!(motivos.first ?? "").isEmpty)
    }

    prueba("EscritorDeAudio sin buffers no deja archivo") {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("audio-vacio-\(UUID().uuidString).mov")
        defer { try? FileManager.default.removeItem(at: url) }
        let e = EscritorDeAudio(url: url, bitrate: 128_000)
        try igual(e.primerPTS, nil)
        _ = try? esperarAsync { try await e.terminar() }
        try esperar(!FileManager.default.fileExists(atPath: url.path), "dejó archivo")
    }

    prueba("CorteDeBuffers: lo anterior al corte se descarta y se cuenta; igual o posterior pasa; sin corte pasa todo") {
        var sin = CorteDeBuffers()
        try esperar(sin.deja(pasar: 5)); try igual(sin.descartados, 0)
        var c = CorteDeBuffers(corte: 100)
        try esperar(!c.deja(pasar: 99.99))
        try esperar(!c.deja(pasar: 50))
        try igual(c.descartados, 2)
        try esperar(c.deja(pasar: 100))
        try esperar(c.deja(pasar: 100.5))
        try igual(c.descartados, 2)
    }
}
