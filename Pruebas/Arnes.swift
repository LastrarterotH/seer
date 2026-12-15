import Foundation
import CoreGraphics

// Arnés mínimo de pruebas: sin XCTest, solo Command Line Tools.

var fallos = 0
var total = 0

struct Falla: Error, CustomStringConvertible { let description: String }

func prueba(_ nombre: String, _ cuerpo: () throws -> Void) {
    total += 1
    do { try autoreleasepool { try cuerpo() }; print("  ok    \(nombre)") }
    catch { fallos += 1; print("  FALLA \(nombre)\n        \(error)") }
}

func esperar(_ condicion: @autoclosure () -> Bool, _ mensaje: @autoclosure () -> String = "", linea: Int = #line) throws {
    if !condicion() { throw Falla(description: "línea \(linea): \(mensaje())") }
}

func igual<T: Equatable>(_ obtenido: T, _ esperado: T, linea: Int = #line) throws {
    if obtenido != esperado { throw Falla(description: "línea \(linea): esperaba \(esperado), obtuve \(obtenido)") }
}

func cerca(_ obtenido: Double, _ esperado: Double, _ tolerancia: Double, linea: Int = #line) throws {
    if abs(obtenido - esperado) > tolerancia {
        throw Falla(description: "línea \(linea): esperaba \(esperado) ± \(tolerancia), obtuve \(obtenido)")
    }
}

/// Una huella de los bits de cada valor (FNV-1a sobre palabras de 64 bits): dos listas con la misma huella son iguales bit
/// a bit. Sirve para comparar con lo que daba una versión anterior del código.
func huellaBits(_ valores: [Double]) -> UInt64 {
    var h: UInt64 = 0xcbf29ce484222325
    for v in valores { h = (h ^ v.bitPattern) &* 0x100000001b3 }
    return h
}

/// Los dos lados de una pausa reanudada en 2 s, como los deja el registro: el mouse en `desde` hasta `2 − antes` y en
/// `hasta` desde `2 + despues`, cada 1/120 s entre 0 y 4 s, sin ninguna muestra en el empalme (las de la pausa se
/// descartan).
func muestrasConEmpalme(desde a: CGPoint = .zero, hasta b: CGPoint = CGPoint(x: 1000, y: 600),
                        antes: Double = 0.004, despues: Double = 0.004) -> [MuestraMouse] {
    let previas = stride(from: 2 - antes, through: 0, by: -1.0 / 120).reversed()
        .map { MuestraMouse(t: $0, x: a.x, y: a.y, forma: .flecha) }
    let siguientes = stride(from: 2 + despues, through: 4, by: 1.0 / 120)
        .map { MuestraMouse(t: $0, x: b.x, y: b.y, forma: .flecha) }
    return previas + siguientes
}

func cercaRect(_ a: CGRect, _ b: CGRect, _ tol: Double = 1e-4, linea: Int = #line) throws {
    let ok = abs(a.minX - b.minX) <= tol && abs(a.minY - b.minY) <= tol
        && abs(a.width - b.width) <= tol && abs(a.height - b.height) <= tol
    if !ok { throw Falla(description: "línea \(linea): esperaba \(b) ± \(tol), obtuve \(a)") }
}

/// Alfa (0 a 1) del píxel (x, y) de una imagen, con origen arriba a la izquierda.
func alfaEn(_ img: CGImage, x: Int, y: Int) -> Double {
    guard x >= 0, y >= 0, x < img.width, y < img.height,
          let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                              space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return 0 }
    ctx.clear(CGRect(x: 0, y: 0, width: 1, height: 1))
    ctx.draw(img, in: CGRect(x: -x, y: -(img.height - 1 - y), width: img.width, height: img.height))
    guard let d = ctx.data else { return 0 }
    return Double(d.load(fromByteOffset: 3, as: UInt8.self)) / 255.0
}

// MARK: Color de una imagen de Core Image

import CoreImage

/// Color del píxel (x, y) de una imagen de Core Image, con origen arriba a la izquierda.
/// Renderiza un solo píxel con `Motor.contexto()`.
func colorEn(_ img: CIImage, x: Int, y: Int) -> RGBA {
    let alto = Int(img.extent.height.rounded())
    var px = [UInt8](repeating: 0, count: 4)
    let espacio = CGColorSpace(name: CGColorSpace.sRGB)!
    Motor.contexto().render(img, toBitmap: &px, rowBytes: 4,
                            bounds: CGRect(x: Int(img.extent.minX) + x, y: Int(img.extent.minY) + alto - 1 - y, width: 1, height: 1),
                            format: CIFormat.RGBA8, colorSpace: espacio)
    return RGBA(r: Double(px[0]) / 255, g: Double(px[1]) / 255, b: Double(px[2]) / 255, a: Double(px[3]) / 255)
}

func parecido(_ a: RGBA, _ b: RGBA, _ tol: Double = 0.03) -> Bool {
    abs(a.r - b.r) <= tol && abs(a.g - b.g) <= tol && abs(a.b - b.b) <= tol
}

func cercaColor(_ a: RGBA, _ b: RGBA, _ tol: Double = 0.03, linea: Int = #line) throws {
    if !parecido(a, b, tol) { throw Falla(description: "línea \(linea): esperaba color \(b) ± \(tol), obtuve \(a)") }
}

// MARK: Videos de prueba

import AVFoundation
import CoreVideo

private final class CajaPrueba<V>: @unchecked Sendable { var valor: Result<V, Error>? }
func esperarAsyncPrueba<T>(_ trabajo: @escaping () async throws -> T) throws -> T {
    let caja = CajaPrueba<T>()
    let semaforo = DispatchSemaphore(value: 0)
    Task {
        do { caja.valor = .success(try await trabajo()) } catch { caja.valor = .failure(error) }
        semaforo.signal()
    }
    semaforo.wait()
    return try caja.valor!.get()
}

/// Escribe un H.264 con un cuadro en cada `t` listado (cada color se mantiene hasta el siguiente).
/// La sesión empieza en 0 y termina en `duracion`.
func escribirVideoPrueba(_ url: URL, ancho: Int, alto: Int, cuadros: [(t: Double, color: RGBA)], duracion: Double) throws {
    try? FileManager.default.removeItem(at: url)
    let escritor = try AVAssetWriter(outputURL: url, fileType: .mov)
    let entrada = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: ancho, AVVideoHeightKey: alto,
        AVVideoColorPropertiesKey: [
            AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
            AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
            AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2]])
    let adaptador = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: entrada, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: ancho, kCVPixelBufferHeightKey as String: alto])
    escritor.add(entrada)
    guard escritor.startWriting() else { throw Falla(description: "no pude escribir \(url.lastPathComponent)") }
    escritor.startSession(atSourceTime: .zero)
    for c in cuadros {
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, adaptador.pixelBufferPool!, &buffer)
        guard let b = buffer else { throw Falla(description: "sin buffer") }
        CVPixelBufferLockBaseAddress(b, [])
        let base = CVPixelBufferGetBaseAddress(b)!.assumingMemoryBound(to: UInt8.self)
        let paso = CVPixelBufferGetBytesPerRow(b)
        let px: [UInt8] = [UInt8(c.color.b * 255), UInt8(c.color.g * 255), UInt8(c.color.r * 255), 255]   // BGRA
        for y in 0..<alto { for x in 0..<ancho { for k in 0..<4 { base[y * paso + x * 4 + k] = px[k] } } }
        CVPixelBufferUnlockBaseAddress(b, [])
        while !entrada.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.001) }
        guard adaptador.append(b, withPresentationTime: CMTime(seconds: c.t, preferredTimescale: 600)) else {
            throw Falla(description: "no pude agregar cuadro: \(escritor.error?.localizedDescription ?? "")")
        }
    }
    entrada.markAsFinished()
    escritor.endSession(atSourceTime: CMTime(seconds: duracion, preferredTimescale: 600))
    let semaforo = DispatchSemaphore(value: 0)
    escritor.finishWriting { semaforo.signal() }
    semaforo.wait()
    guard escritor.status == .completed else { throw Falla(description: "no terminó \(url.lastPathComponent): \(escritor.error?.localizedDescription ?? "")") }
}

/// Corre `/opt/homebrew/bin/ffmpeg` con estos argumentos; falla si no está, si le falta libx264 cuando se pide o si
/// termina con error.
func correrFFmpeg(_ argumentos: [String]) throws {
    let ruta = "/opt/homebrew/bin/ffmpeg"
    guard FileManager.default.isExecutableFile(atPath: ruta) else { throw Falla(description: "falta ffmpeg en /opt/homebrew/bin") }
    if argumentos.contains("libx264"), !(try ffmpegTieneCodificador(ruta, "libx264")) {
        throw Falla(description: "a ffmpeg le falta libx264")
    }
    let proceso = Process()
    proceso.executableURL = URL(fileURLWithPath: ruta)
    proceso.arguments = ["-y", "-loglevel", "error"] + argumentos
    try proceso.run()
    proceso.waitUntilExit()
    guard proceso.terminationStatus == 0 else { throw Falla(description: "ffmpeg terminó con error: \(argumentos)") }
}

/// Verdadero si el ffmpeg de `ruta` trae el codificador `nombre` (según `ffmpeg -encoders`).
private func ffmpegTieneCodificador(_ ruta: String, _ nombre: String) throws -> Bool {
    let proceso = Process()
    proceso.executableURL = URL(fileURLWithPath: ruta)
    proceso.arguments = ["-hide_banner", "-encoders"]
    let tubo = Pipe()
    proceso.standardOutput = tubo
    proceso.standardError = FileHandle.nullDevice
    try proceso.run()
    let salida = String(decoding: tubo.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    proceso.waitUntilExit()
    return salida.split(separator: "\n").contains { $0.split(separator: " ").dropFirst().first == Substring(nombre) }
}

/// HEVC de 320 × 200 con un solo cuadro clave, el de 0, como una pantalla quieta grabada con ScreenCaptureKit:
/// cuadros en 0 (azul), 0,5 (verde), 31 de 1,5 a 2,5 s (verde), 3,0 (magenta), 6,0 y 7,967 s (amarillo).
/// El cuadro vigente a los 5 s es el magenta de 3,0, que depende del primero.
func escribirPantallaEspaciadaHEVC(_ url: URL) throws {
    try? FileManager.default.removeItem(at: url)
    // Azul en 0, verde en 0,5 y una ráfaga de cuadros de 1,5 a 2,5, magenta quieto desde 3 y amarillo desde 6.
    try correrFFmpeg([
        "-f", "lavfi", "-i", "color=c=0x0000FF:s=320x200:r=30:d=0.5,format=yuv420p",
        "-f", "lavfi", "-i", "color=c=0x00FF00:s=320x200:r=30:d=2.5,format=yuv420p",
        "-f", "lavfi", "-i", "color=c=0xFF00FF:s=320x200:r=30:d=3,format=yuv420p",
        "-f", "lavfi", "-i", "color=c=0xFFFF00:s=320x200:r=30:d=2,format=yuv420p",
        "-filter_complex", "[0][1][2][3]concat=n=4:v=1,select='eq(n\\,0)+eq(n\\,15)+between(n\\,45\\,75)+eq(n\\,90)+eq(n\\,180)+eq(n\\,239)'",
        "-fps_mode", "passthrough", "-c:v", "hevc_videotoolbox", "-tag:v", "hvc1", "-g", "600",
        // Sin etiqueta de color, AVFoundation lo convierte con otra matriz (el verde sale con rojo 0,28 aun leyéndolo entero).
        "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709", url.path])
}

/// Todos los cuadros decodificados de un video, en orden.
func leerCuadros(_ url: URL) throws -> [CIImage] {
    let asset = AVURLAsset(url: url)
    guard let pista = try esperarAsyncPrueba({ try await asset.loadTracks(withMediaType: .video).first }) else {
        throw Falla(description: "sin pista de video")
    }
    let lector = try AVAssetReader(asset: asset)
    let salida = AVAssetReaderTrackOutput(track: pista, outputSettings: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
    lector.add(salida)
    guard lector.startReading() else { throw Falla(description: "no pude leer: \(lector.error?.localizedDescription ?? "")") }
    var cuadros: [CIImage] = []
    while let m = salida.copyNextSampleBuffer() {
        if let b = CMSampleBufferGetImageBuffer(m) { cuadros.append(CIImage(cvPixelBuffer: b)) }
    }
    return cuadros
}

/// PTS de todos los cuadros decodificados, en el tiempo de la pista, como los entrega el lector.
func ptsLeidos(_ url: URL) throws -> [Double] {
    let asset = AVURLAsset(url: url)
    guard let pista = try esperarAsyncPrueba({ try await asset.loadTracks(withMediaType: .video).first }) else {
        throw Falla(description: "sin pista de video")
    }
    let lector = try AVAssetReader(asset: asset)
    let salida = AVAssetReaderTrackOutput(track: pista, outputSettings: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
    lector.add(salida)
    guard lector.startReading() else { throw Falla(description: "no pude leer \(url.lastPathComponent)") }
    var pts: [Double] = []
    while let m = salida.copyNextSampleBuffer() {
        if CMSampleBufferGetImageBuffer(m) != nil { pts.append(CMSampleBufferGetPresentationTimeStamp(m).seconds) }
    }
    return pts
}

/// Duración de la pista de video, en segundos.
func duracionDe(_ url: URL) throws -> Double {
    let asset = AVURLAsset(url: url)
    guard let pista = try esperarAsyncPrueba({ try await asset.loadTracks(withMediaType: .video).first }) else {
        throw Falla(description: "sin pista de video")
    }
    return try esperarAsyncPrueba { try await pista.load(.timeRange) }.duration.seconds
}

// MARK: Audio de prueba

/// Buffer de audio PCM float32 entrelazado con un seno de 440 Hz.
func bufferSeno(cuadros: Int, desde: Int, pts: Double, frecuencia: Double = 48000, canales: Int = 2) -> CMSampleBuffer {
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

/// Escribe un seno de `amplitud` en `canales` canales (48 kHz) en un .mov AAC con `EscritorDeAudio`:
/// buffers de 1024 cuadros, con PTS desde `inicio`.
func escribirAudioPrueba(_ url: URL, frecuencia: Double, duracion: Double, inicio: Double,
                         amplitud: Double = 0.3, canales: Int = 2) throws {
    let escritor = EscritorDeAudio(url: url, bitrate: 192_000)
    let porCuadro = UInt32(4 * canales)
    var asbd = AudioStreamBasicDescription(
        mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
        mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
        mBytesPerPacket: porCuadro, mFramesPerPacket: 1, mBytesPerFrame: porCuadro, mChannelsPerFrame: UInt32(canales),
        mBitsPerChannel: 32, mReserved: 0)
    var formato: CMAudioFormatDescription?
    CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil,
                                   magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &formato)
    guard let f = formato else { throw Falla(description: "sin formato de audio") }
    let totalCuadros = Int(duracion * 48_000)
    var hecho = 0
    while hecho < totalCuadros {
        let n = min(1024, totalCuadros - hecho)
        var muestras = [Float](repeating: 0, count: n * canales)
        for k in 0..<n {
            let v = Float(amplitud * sin(2 * Double.pi * frecuencia * Double(hecho + k) / 48_000))
            for c in 0..<canales { muestras[canales * k + c] = v }
        }
        var bloque: CMBlockBuffer?
        let bytes = n * 4 * canales
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil,
                                           customBlockSource: nil, offsetToData: 0, dataLength: bytes, flags: 0, blockBufferOut: &bloque)
        guard let b = bloque else { throw Falla(description: "sin bloque") }
        muestras.withUnsafeBytes { _ = CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: b, offsetIntoDestination: 0, dataLength: bytes) }
        var muestra: CMSampleBuffer?
        let pts = CMTime(seconds: inicio + Double(hecho) / 48_000, preferredTimescale: 48_000)
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: nil, dataBuffer: b, formatDescription: f, sampleCount: n, presentationTimeStamp: pts,
            packetDescriptions: nil, sampleBufferOut: &muestra)
        guard let m = muestra else { throw Falla(description: "sin buffer de audio") }
        escritor.agregar(m)
        hecho += n
    }
    try esperarAsyncPrueba { try await escritor.terminar() }
}

/// RMS de la primera pista de audio entre `desde` y `hasta` (segundos desde el inicio de la pista), leída en mono o,
/// con `porCanal`, en los canales del archivo (en mono, un estéreo con L = R mide √2 de más; ver `picoAudio`).
func energiaAudio(_ url: URL, desde: Double, hasta: Double, porCanal: Bool = false) throws -> Double {
    let datos = try muestrasEntre(url, desde: desde, hasta: hasta, mono: !porCanal)
    return datos.isEmpty ? 0 : (datos.reduce(0) { $0 + Double($1) * Double($1) } / Double(datos.count)).squareRoot()
}

/// Máximo absoluto de la primera pista de audio entre `desde` y `hasta`, como `energiaAudio` pero en los canales del
/// archivo: leída en mono, AVFoundation baja el estéreo a 0,707·(L + R) y un archivo con L = R daría 3 dB de más.
func picoAudio(_ url: URL, desde: Double, hasta: Double) throws -> Double {
    Double(try muestrasEntre(url, desde: desde, hasta: hasta, mono: false).reduce(0) { max($0, abs($1)) })
}

/// Las muestras de la primera pista de audio entre `desde` y `hasta` a 48 kHz: en mono o, si no, en los canales del
/// archivo, intercaladas.
private func muestrasEntre(_ url: URL, desde: Double, hasta: Double, mono: Bool = true) throws -> [Float] {
    let asset = AVURLAsset(url: url)
    guard let pista = try esperarAsyncPrueba({ try await asset.loadTracks(withMediaType: .audio).first }) else {
        throw Falla(description: "sin pista de audio")
    }
    let inicioPista = try esperarAsyncPrueba { try await pista.load(.timeRange) }.start.seconds
    let lector = try AVAssetReader(asset: asset)
    var ajustes: [String: Any] = [
        AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
        AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false, AVSampleRateKey: 48_000]
    if mono { ajustes[AVNumberOfChannelsKey] = 1 }
    let salida = AVAssetReaderTrackOutput(track: pista, outputSettings: ajustes)
    lector.timeRange = CMTimeRange(start: CMTime(seconds: inicioPista + desde, preferredTimescale: 48_000),
                                   duration: CMTime(seconds: hasta - desde, preferredTimescale: 48_000))
    lector.add(salida)
    guard lector.startReading() else { throw Falla(description: "no pude leer audio: \(lector.error?.localizedDescription ?? "")") }
    var todas: [Float] = []
    while let m = salida.copyNextSampleBuffer() {
        guard let b = CMSampleBufferGetDataBuffer(m) else { continue }
        let largo = CMBlockBufferGetDataLength(b)
        var datos = [Float](repeating: 0, count: largo / 4)
        datos.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(b, atOffset: 0, dataLength: largo, destination: $0.baseAddress!) }
        todas += datos
    }
    return todas
}

/// Duración de la pista de audio, en segundos (nil si no hay pista).
func duracionAudio(_ url: URL) throws -> Double? {
    let asset = AVURLAsset(url: url)
    guard let pista = try esperarAsyncPrueba({ try await asset.loadTracks(withMediaType: .audio).first }) else { return nil }
    return try esperarAsyncPrueba { try await pista.load(.timeRange) }.duration.seconds
}

// MARK: Carpetas de grabación de prueba

let rojo = RGBA(r: 1, g: 0, b: 0, a: 1)
let azul = RGBA(r: 0, g: 0, b: 1, a: 1)
let verde = RGBA(r: 0, g: 1, b: 0, a: 1)
let amarillo = RGBA(r: 1, g: 1, b: 0, a: 1)

func carpetaNueva(_ nombre: String) throws -> URL {
    let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("grabadora-exp-\(nombre)-\(getpid())")
    try? FileManager.default.removeItem(at: url)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// Carpeta con pantalla.mov, eventos.json y proyecto.json (salida 192×108 a 30 fps, fondo rojo).
func prepararCarpeta(_ nombre: String, pantalla: [(t: Double, color: RGBA)], duracion: Double,
                             camara: Bool = false, zoomAutomatico: Bool = false) throws -> URL {
    let c = try carpetaNueva(nombre)
    try escribirVideoPrueba(c.appendingPathComponent("pantalla.mov"), ancho: 320, alto: 200, cuadros: pantalla, duracion: duracion)
    if camara {
        let cuadros = stride(from: 0.0, to: 2.0, by: 1.0 / 30).map { (t: $0, color: amarillo) }
        try escribirVideoPrueba(c.appendingPathComponent("camara.mov"), ancho: 160, alto: 90, cuadros: cuadros, duracion: 2)
    }
    let e = Eventos(anchoPixeles: 320, altoPixeles: 200, escala: 1, duracion: duracion,
                    pantallaInicio: 1000, camaraInicio: camara ? 1001 : nil, muestras: [], clics: [])
    var estilo = Estilo.porDefecto
    estilo.fondo = .color(rojo)
    estilo.zoomAutomatico = zoomAutomatico
    var p = Proyecto.inicial(eventos: e, estilo: estilo)
    p.salida = Salida(ancho: 192, alto: 108, fps: 30, codec: .h264)
    try e.guardar(c.appendingPathComponent("eventos.json"))
    try p.guardar(c.appendingPathComponent("proyecto.json"))
    return c
}

// MARK: Mezcla de una composición editada

/// La mezcla de audio de la composición, mono a 48 kHz, de 0 a `duracionFinal`, con `mezcla` o, si no se da, con
/// `mezclaAudio`. Cada buffer se copia en el índice de su PTS: el lector no entrega silencio en los huecos. Sin
/// audio, todo ceros.
/// Con `tras`, `accion` corre una vez, en cuanto un buffer entregado termina en `segundos` o más (con el tap ya preparado).
func leerMezcla(_ c: ComposicionEditada, mezcla otra: AVAudioMix? = nil,
                tras: (segundos: Double, accion: () -> Void)? = nil) throws -> [Float] {
    var pendiente = tras?.accion
    var mezcla = [Float](repeating: 0, count: Int((c.duracionFinal * 48_000).rounded()))
    let pistas = c.composicion.tracks(withMediaType: .audio)
    guard let audioMix = otra ?? c.mezclaAudio, !pistas.isEmpty else { return mezcla }
    let lector = try AVAssetReader(asset: c.composicion)
    let salida = AVAssetReaderAudioMixOutput(audioTracks: pistas, audioSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
        AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false,
        AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1])
    salida.audioMix = audioMix
    salida.audioTimePitchAlgorithm = ComposicionEditada.algoritmoTono
    lector.add(salida)
    guard lector.startReading() else { throw Falla(description: "no pude leer la mezcla: \(lector.error?.localizedDescription ?? "")") }
    while let m = salida.copyNextSampleBuffer() {
        guard let b = CMSampleBufferGetDataBuffer(m) else { continue }
        let largo = CMBlockBufferGetDataLength(b)
        var datos = [Float](repeating: 0, count: largo / 4)
        datos.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(b, atOffset: 0, dataLength: largo, destination: $0.baseAddress!) }
        let inicio = Int((CMSampleBufferGetPresentationTimeStamp(m).seconds * 48_000).rounded())
        for (k, v) in datos.enumerated() where inicio + k >= 0 && inicio + k < mezcla.count { mezcla[inicio + k] = v }
        if let tras, let accion = pendiente, Double(inicio + datos.count) / 48_000 >= tras.segundos {
            pendiente = nil
            accion()
        }
    }
    if lector.status == .failed { throw Falla(description: "falló la lectura de la mezcla: \(lector.error?.localizedDescription ?? "")") }
    return mezcla
}

/// Frecuencia (Hz) de una mezcla mono a 48 kHz entre `desde` y `hasta`, contando cruces por cero.
func frecuencia(_ m: [Float], desde: Double, hasta: Double) -> Double {
    let a = max(0, Int(desde * 48_000)), b = min(m.count, Int(hasta * 48_000))
    guard b - a > 1 else { return 0 }
    var cruces = 0
    for i in (a + 1)..<b where (m[i - 1] < 0) != (m[i] < 0) { cruces += 1 }
    return Double(cruces) / 2 / (Double(b - a) / 48_000)
}

// MARK: Voz con ruido (Limpiar voz)

/// Corre `ruta` con estos argumentos; falla si no está o si termina con error.
private func correrPrograma(_ ruta: String, _ argumentos: [String]) throws {
    guard FileManager.default.isExecutableFile(atPath: ruta) else { throw Falla(description: "falta \(ruta)") }
    let proceso = Process()
    proceso.executableURL = URL(fileURLWithPath: ruta)
    proceso.arguments = argumentos
    try proceso.run()
    proceso.waitUntilExit()
    guard proceso.terminationStatus == 0 else { throw Falla(description: "\(ruta) terminó con error: \(argumentos)") }
}

/// Un .mov AAC mono de 48 kHz: 1 s de ruido blanco a −30 dBFS (RMS), la frase "Hola, esta es una prueba de la voz limpia"
/// (`/usr/bin/say` con la voz por defecto, escrita a un archivo: no suena por los parlantes) con el mismo ruido debajo y 1 s
/// más de ruido. Devuelve dónde está la frase, en segundos del archivo.
func escribirVozConRuido(_ url: URL) throws -> ClosedRange<Double> {
    let frase = url.deletingLastPathComponent().appendingPathComponent(url.lastPathComponent + "-frase.aiff")
    defer { try? FileManager.default.removeItem(at: frase) }
    try correrPrograma("/usr/bin/say", ["-o", frase.path, "Hola, esta es una prueba de la voz limpia"])
    let leida = try AVAudioFile(forReading: frase)
    let largo = Double(leida.length) / leida.fileFormat.sampleRate
    // Ruido uniforme de amplitud a: RMS a/√3; −30 dBFS de RMS es 0,0316.
    let amplitud = 0.0316 * 3.0.squareRoot()
    try correrFFmpeg(["-f", "lavfi", "-i", "anoisesrc=color=white:amplitude=\(amplitud):sample_rate=48000:duration=\(largo + 2)",
                      "-i", frase.path,
                      "-filter_complex", "[1:a]aresample=48000,adelay=1000:all=1,apad[v];[0:a][v]amix=inputs=2:duration=first:normalize=0[a]",
                      "-map", "[a]", "-ac", "1", "-c:a", "aac", "-b:a", "128k", url.path])
    return 1...(1 + largo)
}

/// Las muestras mono a 48 kHz de la primera pista de audio entre `desde` y `hasta`.
func muestrasMono(_ url: URL, desde: Double, hasta: Double) throws -> [Float] {
    try muestrasEntre(url, desde: desde, hasta: hasta, mono: true)
}

/// La voz con ruido de `escribirVozConRuido` y su voz limpia (`limpiarVoz`), calculadas una sola vez por corrida.
private var vozDePruebaHecha: (original: URL, limpio: URL, frase: ClosedRange<Double>)?
func vozDePrueba() throws -> (original: URL, limpio: URL, frase: ClosedRange<Double>) {
    if let v = vozDePruebaHecha { return v }
    let c = try carpetaNueva("voz-de-prueba")
    let original = c.appendingPathComponent("microfono.mov")
    let frase = try escribirVozConRuido(original)
    let limpio = c.appendingPathComponent("microfono.mov.caf")
    try limpiarVoz(original, a: limpio, progreso: { _ in }, cancelado: { false })
    vozDePruebaHecha = (original, limpio, frase)
    return (original, limpio, frase)
}

/// Carpeta con pantalla.mov de `duracion` s (inicio 1000), la voz de `vozDePrueba` como microfono.mov desde el comienzo y,
/// si `conLimpio`, su voz limpia ya calculada en voz-limpia/.
func carpetaConVoz(_ nombre: String, duracion: Double, conLimpio: Bool) throws -> URL {
    let voz = try vozDePrueba()
    let c = try prepararCarpeta(nombre, pantalla: [(0, azul)], duracion: duracion)
    try FileManager.default.copyItem(at: voz.original, to: c.appendingPathComponent("microfono.mov"))
    if conLimpio {
        try FileManager.default.createDirectory(at: c.appendingPathComponent(VozLimpia.carpeta), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: voz.limpio, to: VozLimpia.archivo(para: "microfono.mov", en: c))
    }
    var e = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
    e.microfonoInicio = 1000
    try e.guardar(c.appendingPathComponent("eventos.json"))
    return c
}

/// Verdadero si las pruebas corren como administrador, donde chmod 000 no impide leer.
func corriendoComoAdministrador() -> Bool { geteuid() == 0 }

/// Corre `cuerpo` con un `UserDefaults` de un dominio propio. El dominio es una ruta absoluta dentro de
/// `<repo>/.build/preferencias-de-prueba/` (`grabadora-prueba-<UUID>`), así su plist no cae en `~/Library/Preferences`, donde
/// `cfprefsd` deja un archivo vacío por cada dominio por nombre. `nombre` es esa ruta. Al salir, también si `cuerpo` lanza,
/// borra el dominio y su `<nombre>.plist`. `probar.sh` corre desde la raíz del repo, de ahí `currentDirectoryPath`.
func conDominioPrueba(_ cuerpo: (_ nombre: String, _ d: UserDefaults) throws -> Void) rethrows {
    let carpeta = FileManager.default.currentDirectoryPath + "/.build/preferencias-de-prueba"
    try? FileManager.default.createDirectory(atPath: carpeta, withIntermediateDirectories: true)
    let nombre = carpeta + "/grabadora-prueba-\(UUID().uuidString)"
    let d = UserDefaults(suiteName: nombre)!
    defer {
        d.removePersistentDomain(forName: nombre)
        if FileManager.default.fileExists(atPath: nombre + ".plist") { try? FileManager.default.removeItem(atPath: nombre + ".plist") }
    }
    try cuerpo(nombre, d)
}
