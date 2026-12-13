// Video de sincronía: negro, con 3 cuadros blancos y un pitido de 1 kHz (60 ms) exactamente al empezar cada segundo.
import AVFoundation
let url = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.removeItem(at: url)
let segundos = 30, fps = 30, w = 1280, h = 720, tasa = 48000
let escritor = try AVAssetWriter(outputURL: url, fileType: .mp4)
let vIn = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h])
let adaptador = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vIn, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h])
let aIn = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: tasa, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192000])
vIn.expectsMediaDataInRealTime = false; aIn.expectsMediaDataInRealTime = false
escritor.add(vIn); escritor.add(aIn)
escritor.startWriting(); escritor.startSession(atSourceTime: .zero)
var formato = AudioStreamBasicDescription(mSampleRate: Float64(tasa), mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8, mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
var desc: CMAudioFormatDescription?
CMAudioFormatDescriptionCreate(allocator: nil, asbd: &formato, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &desc)
let cuadrosTotal = segundos * fps, total = segundos * tasa, bloque = 1024
var vi = 0, ai = 0
var vFin = false, aFin = false
func ponerVideo() {
    var pb: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, adaptador.pixelBufferPool!, &pb)
    CVPixelBufferLockBaseAddress(pb!, [])
    let blanco = vi >= fps && (vi % fps) < 3
    memset(CVPixelBufferGetBaseAddress(pb!), blanco ? 255 : 0, CVPixelBufferGetDataSize(pb!))
    CVPixelBufferUnlockBaseAddress(pb!, [])
    adaptador.append(pb!, withPresentationTime: CMTime(value: CMTimeValue(vi), timescale: CMTimeScale(fps)))
    vi += 1
}
func ponerAudio() {
    let cuantos = min(bloque, total - ai)
    var datos = [Float](repeating: 0, count: cuantos * 2)
    for k in 0..<cuantos {
        let s = ai + k, enSeg = s % tasa
        if s >= tasa && enSeg < tasa * 60 / 1000 {
            let v = Float(0.8 * sin(2 * Double.pi * 1000 * Double(enSeg) / Double(tasa)))
            datos[2 * k] = v; datos[2 * k + 1] = v
        }
    }
    var bb: CMBlockBuffer?
    let bytes = datos.count * 4
    CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: bytes, flags: 0, blockBufferOut: &bb)
    _ = datos.withUnsafeBytes { CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: bb!, offsetIntoDestination: 0, dataLength: bytes) }
    var sb: CMSampleBuffer?
    CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: bb!, formatDescription: desc!, sampleCount: cuantos, presentationTimeStamp: CMTime(value: CMTimeValue(ai), timescale: CMTimeScale(tasa)), packetDescriptions: nil, sampleBufferOut: &sb)
    aIn.append(sb!)
    ai += cuantos
}
// Intercalado: siempre se alimenta primero la entrada más atrasada en el tiempo.
while !(vFin && aFin) {
    if !vFin && vi >= cuadrosTotal { vIn.markAsFinished(); vFin = true }
    if !aFin && ai >= total { aIn.markAsFinished(); aFin = true }
    let vt = vFin ? Double.infinity : Double(vi) / Double(fps)
    let at = aFin ? Double.infinity : Double(ai) / Double(tasa)
    if vt <= at {
        if !vFin && vIn.isReadyForMoreMediaData { ponerVideo() }
        else if !aFin && aIn.isReadyForMoreMediaData { ponerAudio() }
        else { usleep(500) }
    } else {
        if !aFin && aIn.isReadyForMoreMediaData { ponerAudio() }
        else if !vFin && vIn.isReadyForMoreMediaData { ponerVideo() }
        else { usleep(500) }
    }
}
let sem = DispatchSemaphore(value: 0)
escritor.finishWriting { sem.signal() }
sem.wait()
print(escritor.status == .completed ? "listo: \(url.path)" : "falló: \(String(describing: escritor.error))")
