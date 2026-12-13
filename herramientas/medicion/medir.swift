// Herramienta de medición para la prueba en vivo (no es parte de la app).
//   medir destellos <video> [x0 y0 x1 y1]      cuadros donde la zona se ilumina (fracciones, y desde arriba)
//   medir picos <archivo> [umbral]             comienzos de sonidos fuertes (umbral relativo al máximo, 0.3)
//   medir tonos <archivo> [hz] [ms]            comienzos de pitidos (filtro adaptado, 1000 Hz, 60 ms)
//   medir golpes <archivo> [factor]            subidas bruscas sobre el fondo (aplausos, clics; factor 6)
//   medir hoja <video> <t0> <t1> <salida.jpg> [columnas] [desfase] [x0 y0 x1 y1]   grilla de cuadros con su tiempo
//   medir nivel <archivo>                      volumen (dBFS) cada 250 ms
//   medir cuadros <video> <t0> <t1> <carpeta> [x0 y0 x1 y1]   guarda en JPEG los cuadros entre t0 y t1
// Los tiempos t son relativos a la primera muestra del archivo; entre paréntesis va el PTS crudo.
import AVFoundation
import CoreImage
import ImageIO
import UniformTypeIdentifiers
import CoreText

setvbuf(stdout, nil, _IOLBF, 0)

final class Caja<T>: @unchecked Sendable { var r: Result<T, Error>? }

func esperar<T>(_ f: @escaping () async throws -> T) throws -> T {
    let sem = DispatchSemaphore(value: 0)
    let caja = Caja<T>()
    Task.detached {
        do { caja.r = .success(try await f()) } catch { caja.r = .failure(error) }
        sem.signal()
    }
    sem.wait()
    return try caja.r!.get()
}

struct Fallo: Error, CustomStringConvertible { let description: String }

func abrir(_ url: URL, _ tipo: AVMediaType) throws -> (AVURLAsset, AVAssetTrack) {
    let asset = AVURLAsset(url: url)
    guard let p = try esperar({ try await asset.loadTracks(withMediaType: tipo).first }) else {
        throw Fallo(description: "\(url.lastPathComponent) no tiene pista de \(tipo.rawValue)")
    }
    return (asset, p)
}

func region(_ a: [String], desde i: Int, porDefecto: CGRect) -> CGRect {
    guard a.count >= i + 4, let x0 = Double(a[i]), let y0 = Double(a[i + 1]),
          let x1 = Double(a[i + 2]), let y1 = Double(a[i + 3]) else { return porDefecto }
    return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
}

func destellos(_ url: URL, _ r: CGRect) throws {
    let (asset, p) = try abrir(url, .video)
    let lector = try AVAssetReader(asset: asset)
    let salida = AVAssetReaderTrackOutput(track: p, outputSettings: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
    salida.alwaysCopiesSampleData = false
    lector.add(salida)
    guard lector.startReading() else { throw Fallo(description: "no puedo leer: \(String(describing: lector.error))") }
    var valores: [(Double, Double)] = []
    while let m = salida.copyNextSampleBuffer() {
        guard let pb = CMSampleBufferGetImageBuffer(m) else { continue }
        let t = CMSampleBufferGetPresentationTimeStamp(m).seconds
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        let w = CVPixelBufferGetWidthOfPlane(pb, 0), h = CVPixelBufferGetHeightOfPlane(pb, 0)
        let bpr = CVPixelBufferGetBytesPerRowOfPlane(pb, 0)
        let base = CVPixelBufferGetBaseAddressOfPlane(pb, 0)!.assumingMemoryBound(to: UInt8.self)
        let x0 = max(0, Int(r.minX * Double(w))), x1 = min(w, Int(r.maxX * Double(w)))
        let y0 = max(0, Int(r.minY * Double(h))), y1 = min(h, Int(r.maxY * Double(h)))
        var suma = 0, n = 0
        var y = y0
        while y < y1 {
            var x = x0
            while x < x1 { suma += Int(base[y * bpr + x]); n += 1; x += 4 }
            y += 4
        }
        CVPixelBufferUnlockBaseAddress(pb, .readOnly)
        valores.append((t, Double(suma) / Double(max(n, 1))))
    }
    guard let primero = valores.first?.0 else { throw Fallo(description: "sin cuadros") }
    if ProcessInfo.processInfo.environment["LUMAS"] != nil {
        for (t, v) in valores { print(String(format: "luma %.4f %.2f", t - primero, v)) }
        return
    }
    let lumas = valores.map { $0.1 }
    let mn = lumas.min()!, mx = lumas.max()!, mitad = (mn + mx) / 2
    print(String(format: "%d cuadros, luma mín %.1f máx %.1f, primer PTS %.4f", valores.count, mn, mx, primero))
    var arriba = false
    var previo = primero
    for (t, v) in valores {
        if !arriba && v > mitad {
            print(String(format: "destello  t=%.4f s  (cuadro anterior %.4f, PTS %.4f)", t - primero, previo - primero, t))
            arriba = true
        } else if arriba && v < mitad { arriba = false }
        previo = t
    }
}

func picos(_ url: URL, umbral: Double) throws {
    let (asset, p) = try abrir(url, .audio)
    let lector = try AVAssetReader(asset: asset)
    let salida = AVAssetReaderTrackOutput(track: p, outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
        AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false,
        AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1])
    lector.add(salida)
    guard lector.startReading() else { throw Fallo(description: "no puedo leer: \(String(describing: lector.error))") }
    var muestras: [Float] = []
    var t0: Double?
    while let m = salida.copyNextSampleBuffer() {
        if t0 == nil { t0 = CMSampleBufferGetPresentationTimeStamp(m).seconds }
        guard let bloque = CMSampleBufferGetDataBuffer(m) else { continue }
        let largo = CMBlockBufferGetDataLength(bloque)
        var datos = [Float](repeating: 0, count: largo / 4)
        _ = datos.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(bloque, atOffset: 0, dataLength: largo, destination: $0.baseAddress!) }
        muestras.append(contentsOf: datos)
    }
    guard let base = t0, !muestras.isEmpty else { throw Fallo(description: "sin audio") }
    let ventana = 48   // 1 ms
    var env: [Float] = []
    env.reserveCapacity(muestras.count / ventana + 1)
    var i = 0
    while i < muestras.count {
        let fin = min(i + ventana, muestras.count)
        var m: Float = 0
        for j in i..<fin { m = max(m, abs(muestras[j])) }
        env.append(m)
        i = fin
    }
    let mx = env.max()!
    let alto = mx * Float(umbral), bajo = mx * Float(umbral) * 0.3
    print(String(format: "%.2f s de audio, máximo %.3f, primer PTS %.4f", Double(muestras.count) / 48000, mx, base))
    var quietos = 1000      // ventanas seguidas bajo `bajo`
    var armado = false      // empezó una subida tras 150 ms de silencio y aún no llega a `alto`
    var subida = 0          // ventana donde empezó la subida
    for (k, v) in env.enumerated() {
        if v >= bajo {
            if quietos >= 150 { armado = true; subida = k }
            quietos = 0
        } else {
            quietos += 1
            if quietos > 50 { armado = false }
        }
        if armado && v >= alto {
            var s = max(0, (k - 1) * ventana)
            while s < min(muestras.count, (k + 1) * ventana) && abs(muestras[s]) < alto { s += 1 }
            let t = Double(s) / 48000
            print(String(format: "sonido    t=%.4f s  (PTS %.4f)  nivel %.2f  (subida desde %.4f)", t, base + t, v / mx, Double(subida) / 1000))
            armado = false
        }
    }
}

func nivel(_ url: URL) throws {
    let (asset, p) = try abrir(url, .audio)
    let lector = try AVAssetReader(asset: asset)
    let salida = AVAssetReaderTrackOutput(track: p, outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
        AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false,
        AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1])
    lector.add(salida)
    guard lector.startReading() else { throw Fallo(description: "no puedo leer: \(String(describing: lector.error))") }
    var muestras: [Float] = []
    while let m = salida.copyNextSampleBuffer() {
        guard let bloque = CMSampleBufferGetDataBuffer(m) else { continue }
        let largo = CMBlockBufferGetDataLength(bloque)
        var datos = [Float](repeating: 0, count: largo / 4)
        _ = datos.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(bloque, atOffset: 0, dataLength: largo, destination: $0.baseAddress!) }
        muestras.append(contentsOf: datos)
    }
    let ventana = 12000
    var linea: [String] = []
    var i = 0
    while i < muestras.count {
        let fin = min(i + ventana, muestras.count)
        var suma: Double = 0
        for j in i..<fin { suma += Double(muestras[j]) * Double(muestras[j]) }
        let rms = (suma / Double(fin - i)).squareRoot()
        linea.append(String(format: "%.2f:%.0f", Double(i) / 48000, 20 * log10(max(rms, 1e-9))))
        i = fin
    }
    print("dBFS por cada 250 ms (t:dB): " + linea.joined(separator: " "))
}

func leerAudio(_ url: URL) throws -> (muestras: [Float], t0: Double) {
    let (asset, p) = try abrir(url, .audio)
    let lector = try AVAssetReader(asset: asset)
    let salida = AVAssetReaderTrackOutput(track: p, outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
        AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false,
        AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1])
    lector.add(salida)
    guard lector.startReading() else { throw Fallo(description: "no puedo leer: \(String(describing: lector.error))") }
    var muestras: [Float] = []
    var t0: Double?
    while let m = salida.copyNextSampleBuffer() {
        if t0 == nil { t0 = CMSampleBufferGetPresentationTimeStamp(m).seconds }
        guard let bloque = CMSampleBufferGetDataBuffer(m) else { continue }
        let largo = CMBlockBufferGetDataLength(bloque)
        var datos = [Float](repeating: 0, count: largo / 4)
        _ = datos.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(bloque, atOffset: 0, dataLength: largo, destination: $0.baseAddress!) }
        muestras.append(contentsOf: datos)
    }
    guard let base = t0, !muestras.isEmpty else { throw Fallo(description: "sin audio") }
    return (muestras, base)
}

/// Filtro adaptado a un tono de `hz` y `ms` de largo: los comienzos de cada pitido, aunque haya música de fondo.
func tonos(_ url: URL, hz: Double, ms: Double) throws {
    let (x, base) = try leerAudio(url)
    let largo = Int(ms * 48), paso = 48
    var c = [Float](repeating: 0, count: largo), sn = [Float](repeating: 0, count: largo)
    for j in 0..<largo { c[j] = Float(cos(2 * .pi * hz * Double(j) / 48000)); sn[j] = Float(sin(2 * .pi * hz * Double(j) / 48000)) }
    var mag: [Float] = []
    var n = 0
    while n + largo <= x.count {
        var i: Float = 0, q: Float = 0
        x.withUnsafeBufferPointer { b in
            for j in 0..<largo { let v = b[n + j]; i += v * c[j]; q += v * sn[j] }
        }
        mag.append((i * i + q * q).squareRoot())
        n += paso
    }
    guard let mx = mag.max(), mx > 0 else { print("sin tonos"); return }
    print(String(format: "%.2f s de audio, primer PTS %.4f, tono %.0f Hz", Double(x.count) / 48000, base, hz))
    var k = 1
    while k < mag.count - 1 {
        if mag[k] >= 0.35 * mx && mag[k] >= mag[k - 1] && mag[k] >= mag[k + 1] {
            // máximo local: el mayor dentro de ±150 ms
            let ini = max(0, k - 150), fin = min(mag.count - 1, k + 150)
            if mag[ini...fin].max()! <= mag[k] {
                let a = mag[k - 1], b = mag[k], d = mag[k + 1]
                let den = a - 2 * b + d
                let delta = den != 0 ? 0.5 * (a - d) / den : 0
                let t = (Double(k) + Double(delta)) * Double(paso) / 48000
                print(String(format: "tono      t=%.4f s  (PTS %.4f)  nivel %.2f", t, base + t, b / mx))
                k += 300
                continue
            }
        }
        k += 1
    }
}

/// Golpes (aplauso, clic): subidas bruscas sobre el fondo de los 200 ms anteriores.
func golpes(_ url: URL, factor: Double) throws {
    let (x, base) = try leerAudio(url)
    let ventana = 48
    var env: [Float] = []
    var i = 0
    while i < x.count {
        let fin = min(i + ventana, x.count)
        var m: Float = 0
        for j in i..<fin { m = max(m, abs(x[j])) }
        env.append(m); i = fin
    }
    print(String(format: "%.2f s de audio, primer PTS %.4f", Double(x.count) / 48000, base))
    var k = 220
    while k < env.count {
        let fondo = env[(k - 220)..<(k - 20)].sorted()[100]
        if env[k] >= Float(factor) * max(fondo, 1e-4) {
            var s = (k - 1) * ventana
            let alto = Float(factor) * max(fondo, 1e-4)
            while s < min(x.count, (k + 1) * ventana) && abs(x[s]) < alto { s += 1 }
            let t = Double(s) / 48000
            print(String(format: "golpe     t=%.4f s  (PTS %.4f)  %.1f veces el fondo", t, base + t, Double(env[k] / max(fondo, 1e-4))))
            k += 300
            continue
        }
        k += 1
    }
}

/// Hoja de contacto: todos los cuadros entre t0 y t1 en una grilla, con su tiempo escrito.
func hoja(_ url: URL, desde: Double, hasta: Double, salidaURL: URL, columnas: Int, recorte: CGRect?, desfase: Double) throws {
    let (asset, p) = try abrir(url, .video)
    let lector = try AVAssetReader(asset: asset)
    let salida = AVAssetReaderTrackOutput(track: p, outputSettings: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
    lector.add(salida)
    guard lector.startReading() else { throw Fallo(description: "no puedo leer: \(String(describing: lector.error))") }
    let ci = CIContext()
    var imagenes: [(CGImage, Double)] = []
    var t0: Double?
    while let m = salida.copyNextSampleBuffer() {
        guard let pb = CMSampleBufferGetImageBuffer(m) else { continue }
        let t = CMSampleBufferGetPresentationTimeStamp(m).seconds
        if t0 == nil { t0 = t }
        let rel = t - t0! + desfase
        if rel < desde { continue }
        if rel > hasta { break }
        if let paso = Double(ProcessInfo.processInfo.environment["PASO"] ?? ""), let ultimo = imagenes.last?.1, rel - ultimo < paso { continue }
        var img = CIImage(cvPixelBuffer: pb)
        let e = img.extent
        if let r = recorte {
            img = img.cropped(to: CGRect(x: e.minX + r.minX * e.width, y: e.minY + (1 - r.maxY) * e.height,
                                         width: r.width * e.width, height: r.height * e.height))
        }
        let k = 300 / img.extent.width
        img = img.transformed(by: CGAffineTransform(scaleX: k, y: k))
        if let cg = ci.createCGImage(img, from: img.extent) { imagenes.append((cg, rel)) }
    }
    guard let primera = imagenes.first?.0 else { throw Fallo(description: "sin cuadros en ese rango") }
    let w = primera.width, h = primera.height + 22
    let filas = (imagenes.count + columnas - 1) / columnas
    guard let ctx = CGContext(data: nil, width: w * columnas, height: h * filas, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
    ctx.setFillColor(CGColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: w * columnas, height: h * filas))
    for (i, (img, t)) in imagenes.enumerated() {
        let x = (i % columnas) * w, y = (filas - 1 - i / columnas) * h
        ctx.draw(img, in: CGRect(x: x, y: y, width: img.width, height: img.height))
        let texto = NSAttributedString(string: String(format: "%.3f s", t), attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Menlo" as CFString, 15, nil),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 1, green: 1, blue: 0.3, alpha: 1)])
        let linea = CTLineCreateWithAttributedString(texto)
        ctx.textPosition = CGPoint(x: x + 6, y: y + img.height + 5)
        CTLineDraw(linea, ctx)
    }
    guard let final = ctx.makeImage(),
          let destino = CGImageDestinationCreateWithURL(salidaURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(destino, final, [kCGImageDestinationLossyCompressionQuality: 0.75] as CFDictionary)
    CGImageDestinationFinalize(destino)
    print("Hoja con \(imagenes.count) cuadros: \(salidaURL.path)")
}

func cuadros(_ url: URL, desde: Double, hasta: Double, carpeta: URL, recorte: CGRect?) throws {
    let (asset, p) = try abrir(url, .video)
    let lector = try AVAssetReader(asset: asset)
    let salida = AVAssetReaderTrackOutput(track: p, outputSettings: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
    lector.add(salida)
    guard lector.startReading() else { throw Fallo(description: "no puedo leer: \(String(describing: lector.error))") }
    try FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
    let ci = CIContext()
    var t0: Double?
    var n = 0
    while let m = salida.copyNextSampleBuffer() {
        guard let pb = CMSampleBufferGetImageBuffer(m) else { continue }
        let t = CMSampleBufferGetPresentationTimeStamp(m).seconds
        if t0 == nil { t0 = t }
        let rel = t - t0!
        if rel < desde { continue }
        if rel > hasta { break }
        var img = CIImage(cvPixelBuffer: pb)
        let e = img.extent
        if let r = recorte {
            img = img.cropped(to: CGRect(x: e.minX + r.minX * e.width, y: e.minY + (1 - r.maxY) * e.height,
                                         width: r.width * e.width, height: r.height * e.height))
        }
        if img.extent.width > 900 {
            let k = 900 / img.extent.width
            img = img.transformed(by: CGAffineTransform(scaleX: k, y: k))
        }
        guard let cg = ci.createCGImage(img, from: img.extent) else { continue }
        let nombre = String(format: "t%06.0fms.jpg", rel * 1000)
        guard let destino = CGImageDestinationCreateWithURL(carpeta.appendingPathComponent(nombre) as CFURL,
                                                            UTType.jpeg.identifier as CFString, 1, nil) else { continue }
        CGImageDestinationAddImage(destino, cg, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        CGImageDestinationFinalize(destino)
        n += 1
    }
    print("Guardé \(n) cuadros en \(carpeta.path)")
}

let a = CommandLine.arguments
func uso() -> Never {
    print("uso: medir destellos <video> [x0 y0 x1 y1] | picos <archivo> [umbral] | cuadros <video> <t0> <t1> <carpeta> [x0 y0 x1 y1]")
    exit(2)
}
guard a.count >= 3 else { uso() }
do {
    switch a[1] {
    case "destellos":
        try destellos(URL(fileURLWithPath: a[2]), region(a, desde: 3, porDefecto: CGRect(x: 0.35, y: 0.35, width: 0.3, height: 0.3)))
    case "picos":
        try picos(URL(fileURLWithPath: a[2]), umbral: a.count > 3 ? (Double(a[3]) ?? 0.3) : 0.3)
    case "tonos":
        try tonos(URL(fileURLWithPath: a[2]), hz: a.count > 3 ? (Double(a[3]) ?? 1000) : 1000, ms: a.count > 4 ? (Double(a[4]) ?? 60) : 60)
    case "golpes":
        try golpes(URL(fileURLWithPath: a[2]), factor: a.count > 3 ? (Double(a[3]) ?? 6) : 6)
    case "hoja":
        // hoja <video> <t0> <t1> <salida.jpg> [columnas] [desfase] [x0 y0 x1 y1]
        guard a.count >= 6, let d = Double(a[3]), let h = Double(a[4]) else { uso() }
        try hoja(URL(fileURLWithPath: a[2]), desde: d, hasta: h, salidaURL: URL(fileURLWithPath: a[5]),
                 columnas: a.count > 6 ? (Int(a[6]) ?? 6) : 6, recorte: a.count >= 12 ? region(a, desde: 8, porDefecto: .zero) : nil,
                 desfase: a.count > 7 ? (Double(a[7]) ?? 0) : 0)
    case "nivel":
        try nivel(URL(fileURLWithPath: a[2]))
    case "cuadros":
        guard a.count >= 6, let d = Double(a[3]), let h = Double(a[4]) else { uso() }
        try cuadros(URL(fileURLWithPath: a[2]), desde: d, hasta: h, carpeta: URL(fileURLWithPath: a[5]),
                    recorte: a.count >= 10 ? region(a, desde: 6, porDefecto: .zero) : nil)
    default:
        uso()
    }
} catch {
    print("Error: \(error)")
    exit(1)
}
