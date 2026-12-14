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

func pruebasPausa() {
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
}
