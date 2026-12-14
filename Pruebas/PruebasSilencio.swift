import Foundation
import CoreMedia
import AudioToolbox

/// Buffer PCM entrelazado de `cuadros` cuadros con todas las muestras iguales a `valor`.
private func bufferConstante<T>(_ valor: T, cuadros: Int, canales: Int, bits: UInt32, flotante: Bool) -> CMSampleBuffer {
    var asbd = AudioStreamBasicDescription(
        mSampleRate: 48000, mFormatID: kAudioFormatLinearPCM,
        mFormatFlags: (flotante ? kAudioFormatFlagIsFloat : kAudioFormatFlagIsSignedInteger) | kAudioFormatFlagIsPacked,
        mBytesPerPacket: UInt32(MemoryLayout<T>.size * canales), mFramesPerPacket: 1,
        mBytesPerFrame: UInt32(MemoryLayout<T>.size * canales),
        mChannelsPerFrame: UInt32(canales), mBitsPerChannel: bits, mReserved: 0)
    var formato: CMAudioFormatDescription?
    CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0,
                                   magicCookie: nil, extensions: nil, formatDescriptionOut: &formato)
    let datos = [T](repeating: valor, count: cuadros * canales)
    let bytes = datos.count * MemoryLayout<T>.size
    var bloque: CMBlockBuffer?
    CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil,
                                       customBlockSource: nil, offsetToData: 0, dataLength: bytes, flags: 0, blockBufferOut: &bloque)
    datos.withUnsafeBytes { _ = CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: bloque!, offsetIntoDestination: 0, dataLength: bytes) }
    var buffer: CMSampleBuffer?
    CMAudioSampleBufferCreateReadyWithPacketDescriptions(
        allocator: nil, dataBuffer: bloque!, formatDescription: formato!, sampleCount: cuadros,
        presentationTimeStamp: CMTime(seconds: 1, preferredTimescale: 48000), packetDescriptions: nil, sampleBufferOut: &buffer)
    return buffer!
}

private func pico(_ m: [Float]) -> Double { m.withUnsafeBufferPointer { picoDBFS($0) } }

func pruebasSilencio() {
    prueba("picoDBFS: el máximo en valor absoluto, 0 dBFS a plena escala, silencio digital en −160") {
        try cerca(pico([0.5, -1, 0.25]), 0, 1e-9)
        try cerca(pico([0.1]), -20, 1e-6)
        try cerca(pico([0.5]), -6.0206, 1e-3)
        try igual(pico([0, 0, 0]), -160)
        try igual(pico([]), -160)
    }

    prueba("picoDBFS de un CMSampleBuffer Float32 con muestras de 0,5 da unos −6,02") {
        let b = bufferConstante(Float(0.5), cuadros: 480, canales: 2, bits: 32, flotante: true)
        try cerca(picoDBFS(b) ?? 0, -6.0206, 1e-3)
        let mudo = bufferConstante(Float(0), cuadros: 480, canales: 1, bits: 32, flotante: true)
        try igual(picoDBFS(mudo), -160)
    }

    prueba("picoDBFS de un CMSampleBuffer Int16 usa el fondo de escala 32768") {
        let b = bufferConstante(Int16(16384), cuadros: 480, canales: 1, bits: 16, flotante: false)
        try cerca(picoDBFS(b) ?? 0, -6.0206, 1e-3)
    }

    prueba("picoDBFS de un formato que no sabe leer (Int32) da nil") {
        let b = bufferConstante(Int32(1000), cuadros: 480, canales: 1, bits: 32, flotante: false)
        try esperar(picoDBFS(b) == nil)
    }

    prueba("NivelSuavizado sube al instante y baja 200 dB/s") {
        var n = NivelSuavizado()
        try cerca(n.actualizar(pico: -10, dt: 0.016), -10, 1e-9)
        try cerca(n.actualizar(pico: -60, dt: 0.1), -30, 1e-9)
        try cerca(n.actualizar(pico: -60, dt: 0.2), -60, 1e-9)
        try cerca(n.actualizar(pico: -20, dt: 0.016), -20, 1e-9)       // sube de golpe otra vez
    }

    prueba("segmentosEncendidos: 12 segmentos de −60 a 0 dBFS") {
        try igual(segmentosEncendidos(-61), 0)
        try igual(segmentosEncendidos(-60), 0)
        try igual(segmentosEncendidos(-30), 6)
        try igual(segmentosEncendidos(-0.1), 11)
        try igual(segmentosEncendidos(0), 12)
        try igual(segmentosEncendidos(6), 12)
        try igual(segmentosEncendidos(-160), 0)
    }

    prueba("AgrupadorDePicos entrega como mucho 15 por segundo y conserva el máximo de cada intervalo") {
        var a = AgrupadorDePicos()
        let primero = a.agregar(pico: -40, t: 0)
        try esperar(primero != nil && primero?.pico == -40)
        try esperar(a.agregar(pico: -20, t: 0.02) == nil)
        try esperar(a.agregar(pico: -50, t: 0.04) == nil)
        let segundo = a.agregar(pico: -45, t: 0.07)
        try esperar(segundo != nil)
        try cerca(segundo?.pico ?? 0, -20, 1e-9)        // el golpe de −20 no se perdió
        try cerca(segundo?.t ?? 0, 0.07, 1e-9)
        try esperar(a.agregar(pico: -45, t: 0.08) == nil)        // empieza otro intervalo desde cero
    }

    prueba("DetectorSilencio: con sonido que vuelve, cuenta los segundos seguidos y cierra el tramo") {
        var d = DetectorSilencio(inicio: 0)
        d.muestra(t: 1, pico: -20)
        for t in 2...24 { d.muestra(t: Double(t), pico: -80) }
        try cerca(d.silencio(en: 22), 21, 1e-9)
        d.muestra(t: 25, pico: -30)
        try igual(d.cerrar(en: 30), [1...25])
    }

    prueba("DetectorSilencio con RelojPausa no cuenta la pausa") {
        let r = RelojPausa(); var d = DetectorSilencio(inicio: 0)
        d.muestra(t: r.limitado(1), pico: -90)
        _ = r.pausar(en: 5); _ = r.reanudar(en: 30)
        try igual(d.silencio(en: r.limitado(20)), 5)
        try igual(d.silencio(en: r.limitado(35)), 10)
    }

    prueba("DetectorSilencio: reiniciar conserva el silencio anterior y reinicia solo la cuenta de ahora") {
        var d = DetectorSilencio(inicio: 0)
        try cerca(d.silencio(en: 25), 25, 1e-9)
        d.reiniciar(en: 25)
        try cerca(d.silencio(en: 26), 1, 1e-9)
        d.muestra(t: 27, pico: -30)
        try igual(d.cerrar(en: 30), [0...25])
        var corto = DetectorSilencio(inicio: 0)
        corto.reiniciar(en: 10)                    // 10 s no es tramo
        try cerca(corto.silencio(en: 11), 1, 1e-9)
        try igual(corto.cerrar(en: 12), [])
    }

    prueba("DetectorSilencio: sin ningún buffer también es silencio (micrófono dormido)") {
        var d = DetectorSilencio(inicio: 0)
        try cerca(d.silencio(en: 30), 30, 1e-9)
        try igual(d.cerrar(en: 30), [0...30])
    }

    prueba("DetectorSilencio: un silencio de 10 s no es tramo") {
        var d = DetectorSilencio(inicio: 0)
        d.muestra(t: 5, pico: -10)
        d.muestra(t: 15, pico: -10)
        d.muestra(t: 25, pico: -10)
        try igual(d.cerrar(en: 30), [])
    }

    prueba("DetectorSilencio: un silencio que sigue abierto al parar se cierra en la hora de parada") {
        var d = DetectorSilencio(inicio: 0)
        d.muestra(t: 10, pico: -10)
        try igual(d.cerrar(en: 45), [10...45])
    }

    prueba("resumenSilencio: todo, un tramo o nada") {
        try igual(resumenSilencio([0...28], duracion: 30), .todo)
        try igual(resumenSilencio([10...34], duracion: 120), .tramo(24))
        try igual(resumenSilencio([], duracion: 120), nil)
        try igual(resumenSilencio([0...10, 50...64], duracion: 100), .tramo(24))
    }

    prueba("vigilarDisco: bien sobre 2 GB, poco bajo 2 GB, parar con 1 GB o menos") {
        try igual(vigilarDisco(bytesLibres: 3_000_000_000), .bien)
        try igual(vigilarDisco(bytesLibres: 2_000_000_000), .bien)
        try igual(vigilarDisco(bytesLibres: 1_900_000_000), .poco)
        try igual(vigilarDisco(bytesLibres: 1_000_000_000), .parar)
        try igual(vigilarDisco(bytesLibres: 500_000_000), .parar)
    }

    prueba("RegistroPista anota formatos y huecos de más de 100 ms con su segundo") {
        var r = RegistroPista()
        r.buffer(pts: 100, duracion: 0.01, hz: 48000, canales: 1)
        r.buffer(pts: 100.01, duracion: 0.01, hz: 48000, canales: 1)
        r.buffer(pts: 105.02, duracion: 0.01, hz: 24000, canales: 2)      // hueco de 5 s en el segundo 0,02
        r.buffer(pts: 105.03, duracion: 0.01, hz: 24000, canales: 2)
        try igual(r.buffers, 4)
        try igual(r.formatos, ["48000 Hz, 1 canal", "24000 Hz, 2 canales"])
        try igual(r.huecos.count, 1)
        try cerca(r.huecos[0].segundo, 5.02 - 5, 1e-6)       // 100.02 − 100
        try cerca(r.huecos[0].duracion, 5, 1e-6)
        try esperar(r.linea("del micrófono").contains("48000 Hz, 1 canal"))
        try esperar(r.linea("del micrófono").contains("5,00 s en el segundo 0,02"))
        try igual(RegistroPista().linea("de apps"), "Pista de apps: no llegó ningún buffer.")
    }

    prueba("HistorialNivel: guarda los últimos 16, rellena con silencio y entrega fracciones de 0 a 1") {
        var h = HistorialNivel(capacidad: 16)
        for i in 1...17 { h.agregar(-Double(i)) }
        try igual(h.valores.count, 16)
        try igual(h.valores.first, -2)
        try igual(h.valores.last, -17)

        var corto = HistorialNivel(capacidad: 16)
        for db in [-30.0, -20, -10] { corto.agregar(db) }
        try igual(corto.valores.count, 16)
        try igual(Array(corto.valores[0..<13]), Array(repeating: -160.0, count: 13))
        try igual(Array(corto.valores[13...]), [-30.0, -20, -10])
        corto.vaciar()
        try igual(corto.valores, Array(repeating: -160.0, count: 16))

        var f = HistorialNivel(capacidad: 5)
        for db in [-60.0, -30, 0, -160, 3] { f.agregar(db) }
        try igual(f.fracciones, [0, 0.5, 1, 0, 1])
    }
}
