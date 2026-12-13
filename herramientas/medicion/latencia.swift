import CoreAudio
func prop<T>(_ id: AudioObjectID, _ sel: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope, _ v: T) -> T? {
    var dir = AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    var valor = v; var tam = UInt32(MemoryLayout<T>.size)
    return AudioObjectGetPropertyData(id, &dir, 0, nil, &tam, &valor) == noErr ? valor : nil
}
func nombre(_ id: AudioObjectID) -> String {
    var dir = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var n: Unmanaged<CFString>?; var tam = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(id, &dir, 0, nil, &tam, &n) == noErr, let s = n?.takeRetainedValue() else { return "?" }
    return s as String
}
for (titulo, sel, scope) in [("salida", kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeOutput), ("entrada", kAudioHardwarePropertyDefaultInputDevice, kAudioObjectPropertyScopeInput)] {
    guard let dev = prop(AudioObjectID(kAudioObjectSystemObject), sel, kAudioObjectPropertyScopeGlobal, AudioObjectID(0)) else { continue }
    let tasa = prop(dev, kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal, Float64(0)) ?? 48000
    let lat = prop(dev, kAudioDevicePropertyLatency, scope, UInt32(0)) ?? 0
    let seg = prop(dev, kAudioDevicePropertySafetyOffset, scope, UInt32(0)) ?? 0
    let buf = prop(dev, kAudioDevicePropertyBufferFrameSize, scope, UInt32(0)) ?? 0
    var latStream: UInt32 = 0
    var dir = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    var tam: UInt32 = 0
    if AudioObjectGetPropertyDataSize(dev, &dir, 0, nil, &tam) == noErr, tam > 0 {
        var ids = [AudioStreamID](repeating: 0, count: Int(tam) / MemoryLayout<AudioStreamID>.size)
        if AudioObjectGetPropertyData(dev, &dir, 0, nil, &tam, &ids) == noErr, let s = ids.first {
            latStream = prop(s, kAudioStreamPropertyLatency, kAudioObjectPropertyScopeGlobal, UInt32(0)) ?? 0
        }
    }
    let ms = { (f: UInt32) in Double(f) / tasa * 1000 }
    print(String(format: "%@ (%@): dispositivo %.1f ms + stream %.1f ms + seguridad %.1f ms + búfer %.1f ms = %.1f ms (a %.0f Hz)", titulo, nombre(dev), ms(lat), ms(latStream), ms(seg), ms(buf), ms(lat + latStream + seg + buf), tasa))
}
