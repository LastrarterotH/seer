import Foundation
import AVFoundation
import AudioToolbox

/// Decisión 15: la voz limpia de cada segmento del micrófono se guarda junto a la grabación, en `voz-limpia/`, un CAF por
/// segmento ("microfono.mov.caf"). Se escribe en "microfono.mov.parcial.caf" y se renombra al terminar, así que un archivo
/// sin ".parcial" en el nombre es uno que terminó; igual se comprueba que se pueda leer y que dure lo mismo que el original.
enum VozLimpia {
    static let carpeta = "voz-limpia"
    /// Lo que puede diferir la duración del limpio de la del original para darlo por completo.
    static let toleranciaDuracion = 0.05

    /// voz-limpia/microfono.mov.caf
    static func archivo(para original: String, en carpeta: URL) -> URL {
        carpeta.appendingPathComponent(Self.carpeta).appendingPathComponent(original + ".caf")
    }

    /// voz-limpia/microfono.mov.parcial.caf
    static func parcial(para original: String, en carpeta: URL) -> URL {
        parcial(de: archivo(para: original, en: carpeta))
    }

    /// "x.caf" → "x.parcial.caf": `.caf` queda al final para que `AVAudioFile` sepa el tipo de archivo.
    fileprivate static func parcial(de destino: URL) -> URL {
        destino.deletingPathExtension().appendingPathExtension("parcial").appendingPathExtension("caf")
    }

    /// No lleva ".parcial" en el nombre, existe, se puede leer y su duración está a 0,05 s de la del original.
    static func completo(_ limpio: URL, original: URL) -> Bool {
        guard !limpio.lastPathComponent.contains(".parcial"),
              FileManager.default.fileExists(atPath: limpio.path),
              let leido = try? AVAudioFile(forReading: limpio), leido.fileFormat.sampleRate > 0,
              let duracion = duracionDeAudio(original) else { return false }
        return abs(Double(leido.length) / leido.fileFormat.sampleRate - duracion) <= toleranciaDuracion
    }

    /// Original → su limpio, solo de los segmentos del micrófono cuyo limpio está completo (puede quedar vacío).
    static func disponibles(eventos: Eventos, carpeta: URL) -> [String: URL] {
        var resultado: [String: URL] = [:]
        for s in segmentos(eventos: eventos, carpeta: carpeta) {
            let limpio = archivo(para: s, en: carpeta)
            if completo(limpio, original: carpeta.appendingPathComponent(s)) { resultado[s] = limpio }
        }
        return resultado
    }

    /// Los segmentos sin limpio completo, en orden.
    static func pendientes(eventos: Eventos, carpeta: URL) -> [String] {
        segmentos(eventos: eventos, carpeta: carpeta).filter {
            !completo(archivo(para: $0, en: carpeta), original: carpeta.appendingPathComponent($0))
        }
    }

    /// Los segmentos del micrófono (los del carril Voz, `archivosDeCarril`) cuyo archivo existe.
    private static func segmentos(eventos: Eventos, carpeta: URL) -> [String] {
        archivosDeCarril(.voz, eventos: eventos).map(\.archivo).filter {
            FileManager.default.fileExists(atPath: carpeta.appendingPathComponent($0).path)
        }
    }
}

/// La duración de la primera pista de audio, en segundos; nil si no se puede leer.
fileprivate func duracionDeAudio(_ url: URL) -> Double? {
    let asset = AVURLAsset(url: url)
    guard let pista = try? esperarAsync({ try await asset.loadTracks(withMediaType: .audio).first }),
          let rango = try? esperarAsync({ try await pista.load(.timeRange) }) else { return nil }
    return rango.duration.seconds
}

enum ErrorVozLimpia: Error, LocalizedError {
    case cancelada
    case falla(String)

    var errorDescription: String? {
        switch self {
        case .cancelada: return L("Se canceló la limpieza de la voz.")
        case .falla(let motivo): return L("No se pudo limpiar la voz: \(motivo).")
        }
    }
}

/// El aislamiento de voz de macOS (`AUSoundIsolation`).
private let descripcionAislamiento = AudioComponentDescription(
    componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_AUSoundIsolation,
    componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)

/// Las muestras mono que esperan entrar a la unidad. La fuente del motor las toma dentro de `renderOffline`, en el mismo
/// hilo que las agrega: no necesita candado.
private final class ColaMuestras {
    private var muestras: [Float] = []
    private var inicio = 0
    /// El lector ya entregó todo: lo que se pida de más es el silencio del final.
    var terminada = false
    /// La unidad pidió más de lo que había antes del final (no debería: pide lo mismo que se renderiza).
    private(set) var faltaron = false
    var disponibles: Int { muestras.count - inicio }

    func agregar(_ p: UnsafePointer<Float>, _ n: Int) {
        if inicio > 0 { muestras.removeFirst(inicio); inicio = 0 }
        muestras.append(contentsOf: UnsafeBufferPointer(start: p, count: n))
    }

    /// Copia `n` muestras a `destino`; lo que falta, en cero.
    func sacar(_ n: Int, a destino: UnsafeMutablePointer<Float>) {
        let k = min(n, disponibles)
        muestras.withUnsafeBufferPointer { b in
            if k > 0 { destino.update(from: b.baseAddress! + inicio, count: k) }
        }
        if k < n {
            (destino + k).update(repeating: 0, count: n - k)
            if !terminada { faltaron = true }
        }
        inicio += k
    }
}

/// Un archivo: AUSoundIsolation (`kAUSoundIsolationSoundType_HighQualityVoice`, mezcla 100 %) en render manual offline de
/// AVAudioEngine; lee con AVAssetReader y escribe con AVAudioFile por partes; compensa la latencia de la unidad
/// (`AUAudioUnit.latency`: descarta esas muestras al comienzo y empuja silencio al final). Escribe en `parcial(para:)`
/// (extensión `.caf` al final, para que `AVAudioFile` sepa el tipo), lo renombra a `destino` al terminar y lo borra si
/// se cancela o falla.
/// La entrada es un `AVAudioSourceNode` y no un `AVAudioPlayerNode`: el jugador suma al comienzo un retraso igual al primer
/// render (medido: 1024 muestras con renders de 1024, 4096 con renders de 4096), además de la latencia; con la fuente el
/// retraso es exactamente `latency` (4440 muestras en macOS 26.6), sea cual sea el tamaño del render.
/// La unidad trabaja en mono a 48 kHz: un original estéreo se lee en sus dos canales y se promedia (L = R da lo mismo que
/// un canal; la bajada a mono de AVFoundation sumaría 3 dB). El resultado es PCM de 16 bits, mono, 48 kHz.
/// `progreso` avisa de 0 a 1 en pasos de medio por ciento; `cancelado` se mira en cada bloque leído.
func limpiarVoz(_ original: URL, a destino: URL, progreso: (Double) -> Void, cancelado: () -> Bool) throws {
    let parcial = VozLimpia.parcial(de: destino)
    try? FileManager.default.removeItem(at: parcial)
    var terminado = false
    defer { if !terminado { try? FileManager.default.removeItem(at: parcial) } }

    let tasa = 48_000.0
    let bloque = 4096
    // La pista y sus canales.
    let asset = AVURLAsset(url: original)
    guard let pista = try esperarAsync({ try await asset.loadTracks(withMediaType: .audio).first }) else {
        throw ErrorVozLimpia.falla(L("el archivo no tiene audio"))
    }
    let rango = try esperarAsync { try await pista.load(.timeRange) }
    let formatos = try esperarAsync { try await pista.load(.formatDescriptions) }
    let canalesArchivo = formatos.first.flatMap { CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee.mChannelsPerFrame } ?? 1
    let canales = max(1, min(Int(canalesArchivo), 2))
    let lector = try AVAssetReader(asset: asset)
    let salida = AVAssetReaderTrackOutput(track: pista, outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: tasa, AVNumberOfChannelsKey: canales,
        AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false,
        AVLinearPCMIsBigEndianKey: false])
    salida.alwaysCopiesSampleData = false
    guard lector.canAdd(salida) else { throw ErrorVozLimpia.falla(L("no se puede leer el audio")) }
    lector.add(salida)

    if cancelado() { throw ErrorVozLimpia.cancelada }
    // La unidad, en render manual offline: fuente → aislamiento → mezclador principal.
    var buscada = descripcionAislamiento
    guard AudioComponentFindNext(nil, &buscada) != nil else { throw ErrorVozLimpia.falla(L("este Mac no tiene AUSoundIsolation")) }
    guard let formato = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: tasa, channels: 1, interleaved: false) else {
        throw ErrorVozLimpia.falla(L("formato de audio"))
    }
    let cola = ColaMuestras()
    let fuente = AVAudioSourceNode(format: formato) { _, _, cuadros, lista -> OSStatus in
        guard let datos = UnsafeMutableAudioBufferListPointer(lista).first?.mData else { return kAudio_ParamError }
        cola.sacar(Int(cuadros), a: datos.assumingMemoryBound(to: Float.self))
        return noErr
    }
    let motor = AVAudioEngine()
    let unidad = AVAudioUnitEffect(audioComponentDescription: descripcionAislamiento)
    motor.attach(fuente)
    motor.attach(unidad)
    try motor.enableManualRenderingMode(.offline, format: formato, maximumFrameCount: AVAudioFrameCount(bloque))
    motor.connect(fuente, to: unidad, format: formato)
    motor.connect(unidad, to: motor.mainMixerNode, format: formato)
    guard let arbol = unidad.auAudioUnit.parameterTree,
          let tipo = arbol.parameter(withAddress: AUParameterAddress(kAUSoundIsolationParam_SoundToIsolate)),
          let mezcla = arbol.parameter(withAddress: AUParameterAddress(kAUSoundIsolationParam_WetDryMixPercent)) else {
        throw ErrorVozLimpia.falla(L("AUSoundIsolation no tiene sus parámetros"))
    }
    tipo.value = AUValue(kAUSoundIsolationSoundType_HighQualityVoice)
    mezcla.value = 100
    try motor.start()
    defer { motor.stop() }
    // La latencia se conoce recién con la unidad lista (antes de `start` vale 0).
    let latencia = max(0, Int((unidad.auAudioUnit.latency * tasa).rounded()))
    guard let renderizado = AVAudioPCMBuffer(pcmFormat: motor.manualRenderingFormat, frameCapacity: AVAudioFrameCount(bloque)),
          let canal = renderizado.floatChannelData?[0] else { throw ErrorVozLimpia.falla(L("sin memoria para el audio")) }

    let escrito = try AVAudioFile(forWriting: parcial, settings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: tasa, AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
        AVLinearPCMIsNonInterleaved: false], commonFormat: .pcmFormatFloat32, interleaved: false)
    var porDescartar = latencia
    /// Renderiza `n` muestras en bloques (la fuente las toma de la cola); las primeras `latencia` se descartan.
    func renderizar(_ n: Int) throws {
        var faltan = n
        while faltan > 0 {
            let k = min(faltan, bloque)
            let estado = try motor.renderOffline(AVAudioFrameCount(k), to: renderizado)
            guard estado == .success else { throw ErrorVozLimpia.falla(L("la unidad no entregó audio (\(estado.rawValue))")) }
            guard !cola.faltaron else { throw ErrorVozLimpia.falla(L("la unidad pidió más audio del que había")) }
            faltan -= k
            let hechas = Int(renderizado.frameLength)
            let quitar = min(porDescartar, hechas)
            porDescartar -= quitar
            guard quitar < hechas else { continue }
            if quitar > 0 {
                memmove(canal, canal + quitar, (hechas - quitar) * MemoryLayout<Float>.size)
                renderizado.frameLength = AVAudioFrameCount(hechas - quitar)
            }
            try escrito.write(from: renderizado)
        }
    }

    guard lector.startReading() else {
        throw ErrorVozLimpia.falla(L("no se pudo leer el audio (\(lector.error?.localizedDescription ?? L("sin detalle")))"))
    }
    defer { if lector.status == .reading { lector.cancelReading() } }
    let esperadas = max(rango.duration.seconds * tasa, 1)
    var leidas = 0
    var avisado = 0
    var leido: [Float] = []
    progreso(0)
    while true {
        if cancelado() { throw ErrorVozLimpia.cancelada }
        let seguir = try autoreleasepool { () -> Bool in
            guard let muestra = salida.copyNextSampleBuffer() else { return false }
            let n = CMSampleBufferGetNumSamples(muestra)
            guard n > 0, let datos = CMSampleBufferGetDataBuffer(muestra) else { return true }
            if leido.count < n * canales { leido = [Float](repeating: 0, count: n * canales) }
            let estado = leido.withUnsafeMutableBytes {
                CMBlockBufferCopyDataBytes(datos, atOffset: 0, dataLength: n * 4 * canales, destination: $0.baseAddress!)
            }
            guard estado == noErr else { throw ErrorVozLimpia.falla(L("no se pudo copiar el audio (\(estado))")) }
            if canales == 2 { for i in 0..<n { leido[i] = 0.5 * (leido[2 * i] + leido[2 * i + 1]) } }
            leido.withUnsafeBufferPointer { cola.agregar($0.baseAddress!, n) }
            leidas += n
            // Se renderiza en bloques enteros; el resto espera al siguiente buffer.
            let enteros = cola.disponibles / bloque * bloque
            if enteros > 0 { try renderizar(enteros) }
            return true
        }
        guard seguir else { break }
        let paso = Int(min(Double(leidas) / esperadas, 0.995) * 200)
        if paso > avisado { avisado = paso; progreso(Double(paso) / 200) }
    }
    if lector.status == .failed {
        throw ErrorVozLimpia.falla(L("no se pudo leer el audio (\(lector.error?.localizedDescription ?? L("sin detalle")))"))
    }
    if cancelado() { throw ErrorVozLimpia.cancelada }
    // Lo que queda en la cola y, con la cola vacía, el silencio que saca lo que la unidad retenía por la latencia.
    cola.terminada = true
    try renderizar(cola.disponibles + latencia)
    escrito.close()
    try? FileManager.default.removeItem(at: destino)
    try FileManager.default.moveItem(at: parcial, to: destino)
    terminado = true
    progreso(1)
}

/// Limpia los segmentos pendientes de una grabación, uno tras otro. Cancelable desde cualquier hilo.
final class LimpiadorVoz: @unchecked Sendable {
    private let carpeta: URL
    private let eventos: Eventos
    /// Una sola cola serial para todos los limpiadores: uno nuevo (al reabrir el editor) empieza recién cuando el cancelado
    /// terminó y borró su parcial; si corrieran a la vez, cada uno borraría el parcial del otro.
    private static let cola = DispatchQueue(label: "seer.voz-limpia", qos: .utility)
    private let candado = NSLock()                      // protege lo de abajo
    private var _cancelado = false
    private var _detalle: String?

    init(carpeta: URL, eventos: Eventos) {
        self.carpeta = carpeta
        self.eventos = eventos
    }

    /// Por qué terminó con false, para el registro (nil si no falló o se canceló).
    var detalleDelFallo: String? { candado.lock(); defer { candado.unlock() }; return _detalle }

    private var cancelado: Bool { candado.lock(); defer { candado.unlock() }; return _cancelado }

    /// Limpia en orden los `pendientes` en la cola compartida, después de los limpiadores anteriores; avisa el avance total (0…1) y al final (true si todo quedó).
    /// Si la carpeta de la grabación ya no existe, no crea nada y termina con false. Los dos avisos llegan desde esa cola.
    /// Sin pendientes termina enseguida con true, sin avisar avance.
    func empezar(progreso: @escaping (Double) -> Void, listo: @escaping (Bool) -> Void) {
        Self.cola.async { [self] in listo(correr(progreso)) }
    }

    func cancelar() { candado.lock(); _cancelado = true; candado.unlock() }

    private func fallar(_ detalle: String) -> Bool {
        candado.lock(); _detalle = detalle; candado.unlock()
        return false
    }

    private func correr(_ progreso: (Double) -> Void) -> Bool {
        guard !cancelado else { return false }
        guard FileManager.default.fileExists(atPath: carpeta.path) else { return fallar(L("la carpeta de la grabación ya no existe")) }
        let pendientes = VozLimpia.pendientes(eventos: eventos, carpeta: carpeta)
        guard !pendientes.isEmpty else { return true }
        guard !cancelado else { return false }
        do {
            guard try crearDirectorioSiExiste(carpeta.appendingPathComponent(VozLimpia.carpeta), dentroDe: carpeta) else {
                return fallar(L("la carpeta de la grabación ya no existe"))
            }
        } catch { return fallar(L("no pude crear la carpeta de la voz limpia (\(error.localizedDescription))")) }
        // El avance total pesa cada segmento por su duración.
        let pesos = pendientes.map { max(duracionDeAudio(carpeta.appendingPathComponent($0)) ?? 1, 0.001) }
        let suma = pesos.reduce(0, +)
        var hecho = 0.0
        progreso(0)
        for (archivo, peso) in zip(pendientes, pesos) {
            guard !cancelado else { return false }
            do {
                try limpiarVoz(carpeta.appendingPathComponent(archivo), a: VozLimpia.archivo(para: archivo, en: carpeta),
                               progreso: { p in progreso(min((hecho + p * peso) / suma, 1)) },
                               cancelado: { [self] in cancelado })
            } catch ErrorVozLimpia.cancelada {
                return false
            } catch {
                return cancelado ? false : fallar("\(archivo): \(detalleTecnico(error))")
            }
            hecho += peso
        }
        return true
    }
}
