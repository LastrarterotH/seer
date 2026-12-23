import Foundation
import AVFoundation
import CoreImage
import CoreVideo
import VideoToolbox

struct ResultadoExportacion {
    var destino: URL            // dónde quedó el video
    var duracionVideo, segundosExportando: Double
    var cuadros: Int
    var velocidad: Double       // duracionVideo / segundosExportando
    var avisos: [Aviso] = []   // pistas que no se pudieron incluir
    var cuadrosLeidos = 0       // cuadros decodificados de la pantalla
}

/// Tramos lógicos de un archivo cuyo tiempo es el de la grabación más `desfase`: por cada tramo del mapa,
/// [max(0, inicio + desfase), fin + desfase + margen]; se omiten los que terminan en 0 o antes; unidos si se tocan.
/// Sin margen antes: el comienzo lo corrige `conCuadroVigente` (decisión 11).
func tramosDeLectura(_ mapa: MapaTiempo, desfase: Double, margen: Double = 0.1) -> [ClosedRange<Double>] {
    var resultado: [ClosedRange<Double>] = []
    for t in mapa.tramos {
        let fin = t.fin + desfase + margen
        guard fin > 0 else { continue }
        let inicio = max(0, t.inicio + desfase)
        if let ultimo = resultado.last, inicio <= ultimo.upperBound {
            resultado[resultado.count - 1] = ultimo.lowerBound...max(ultimo.upperBound, fin)
        } else {
            resultado.append(inicio...fin)
        }
    }
    return resultado
}

/// Baja el comienzo de cada tramo al cuadro vigente: lower = min(lower, vigente(lower) ?? lower); después une los
/// que se tocan o se pisan. `vigente(t)` es el PTS (relativo al origen) del último cuadro con PTS <= t, o nil.
func conCuadroVigente(_ tramos: [ClosedRange<Double>], vigente: (Double) -> Double?) -> [ClosedRange<Double>] {
    var resultado: [ClosedRange<Double>] = []
    for t in tramos {
        var nuevo = min(t.lowerBound, vigente(t.lowerBound) ?? t.lowerBound)...t.upperBound
        // Si baja mucho, puede alcanzar a más de uno de los anteriores.
        while let ultimo = resultado.last, nuevo.lowerBound <= ultimo.upperBound {
            nuevo = min(ultimo.lowerBound, nuevo.lowerBound)...max(ultimo.upperBound, nuevo.upperBound)
            resultado.removeLast()
        }
        resultado.append(nuevo)
    }
    return resultado
}

/// Busca el cuadro vigente de una pista de video con `AVSampleCursor`. Los PTS del cursor están en el tiempo del
/// medio y los de afuera en el de la pista, relativos a `origen`: se convierte en los dos sentidos con el
/// `timeMapping` del segmento de la pista que contiene el tiempo pedido.
final class BuscadorVigente {
    private let pista: AVAssetTrack
    private let origen: Double, fin: Double       // tiempo de la pista

    /// nil si la pista no da cursores.
    init?(pista: AVAssetTrack, origen: CMTime, fin: CMTime) {
        guard (try? esperarAsync({ try await pista.load(.canProvideSampleCursors) })) == true else { return nil }
        self.pista = pista
        self.origen = origen.seconds
        self.fin = fin.seconds
    }

    /// El PTS (relativo al origen) del último cuadro con PTS <= t, o nil si no hay. Lanza si el segmento de ese
    /// tiempo no sirve para convertir (vacío o sin largo) o si el cursor no se puede ubicar.
    func vigente(_ t: Double) throws -> Double? {
        if t <= 0 { return t < 0 ? nil : 0 }            // el origen es el primer cuadro
        let noSirve = ErrorExportador.lectura(L("No pude ubicar el cuadro vigente de \(t) s con el cursor."))
        // Pasado el final, el vigente es el último cuadro: se busca un milisegundo antes del final de la pista.
        let enPista = min(origen + t, fin - 0.001)
        let pista = self.pista
        guard let segmento = try esperarAsync({
            try await pista.loadSegment(forTrackTime: CMTime(seconds: enPista, preferredTimescale: 1_000_000_000))
        }), !segmento.isEmpty else { throw noSirve }
        let medio = segmento.timeMapping.source, enLaPista = segmento.timeMapping.target
        guard medio.duration.seconds > 0, enLaPista.duration.seconds > 0 else { throw noSirve }
        let escala = medio.duration.seconds / enLaPista.duration.seconds
        let enMedio = medio.start.seconds + (enPista - enLaPista.start.seconds) * escala
        // Un microsegundo de holgura: un cuadro justo en `enMedio` no se pierde por el redondeo de los tiempos.
        let holgura = 1e-6
        guard let c = pista.makeSampleCursor(presentationTimeStamp: CMTime(seconds: enMedio + holgura, preferredTimescale: 1_000_000_000))
        else { throw noSirve }
        while c.presentationTimeStamp.seconds > enMedio + holgura, c.stepInPresentationOrder(byCount: -1) == -1 {}
        let pts = c.presentationTimeStamp.seconds
        guard pts.isFinite else { throw noSirve }
        guard pts <= enMedio + holgura else { return nil }
        // De vuelta al tiempo de la pista. Un cuadro anterior al segmento se muestra recortado desde el origen.
        return max(0, enLaPista.start.seconds + (pts - medio.start.seconds) / escala - origen)
    }
}

/// Dónde cae un audio dentro del video: `enVideo` es el segundo del video donde empieza (si empezó después
/// que la pantalla) y `recorte` los segundos del audio que se descartan (si empezó antes).
func ubicarAudio(inicio: Double, pantallaInicio: Double) -> (enVideo: Double, recorte: Double) {
    let desfase = inicio - pantallaInicio
    return desfase >= 0 ? (desfase, 0) : (0, -desfase)
}

enum ErrorExportador: Error, CustomStringConvertible {
    case falta(String)
    case lectura(String)
    case escritura(String)
    case cancelada
    case sinContenido

    var description: String {
        switch self {
        case .falta(let m), .lectura(let m), .escritura(let m): return m
        case .cancelada: return L("Exportación cancelada")
        case .sinContenido: return L("No queda nada que exportar: todo el contenido está cortado.")
        }
    }
}

/// Pausa y cancelación de una exportación en curso. La interfaz lo maneja desde el hilo principal mientras la
/// exportación corre en otra cola, así que todo el estado va detrás de una condición.
final class ControlExportacion: @unchecked Sendable {
    private let condicion = NSCondition()
    private var _cancelada = false
    private var _pausada = false

    func cancelar() { condicion.lock(); _cancelada = true; condicion.broadcast(); condicion.unlock() }
    func pausar() { condicion.lock(); _pausada = true; condicion.unlock() }
    func reanudar() { condicion.lock(); _pausada = false; condicion.broadcast(); condicion.unlock() }
    var cancelada: Bool { condicion.lock(); defer { condicion.unlock() }; return _cancelada }
    var pausada: Bool { condicion.lock(); defer { condicion.unlock() }; return _pausada }

    /// Si está en pausa espera (sin consumir CPU) hasta que reanuden o cancelen. Devuelve true si hay que cancelar.
    fileprivate func esperarTurno() -> Bool {
        condicion.lock(); defer { condicion.unlock() }
        while _pausada && !_cancelada { condicion.wait() }
        return _cancelada
    }
}

/// Ejecuta un trabajo asíncrono y espera su resultado (las APIs modernas de AVFoundation son async).
private final class Caja<V>: @unchecked Sendable { var valor: Result<V, Error>? }
func esperarAsync<T>(_ trabajo: @escaping () async throws -> T) throws -> T {
    let caja = Caja<T>()
    let semaforo = DispatchSemaphore(value: 0)
    Task {
        do { caja.valor = .success(try await trabajo()) } catch { caja.valor = .failure(error) }
        semaforo.signal()
    }
    semaforo.wait()
    return try caja.valor!.get()
}

/// Un video de la grabación ya abierto: su pista con su asset (la pista no lo retiene), el origen del tiempo (el
/// primer cuadro, de `origenDeVideo`) y el final de la pista, los dos en el tiempo de la pista.
private struct VideoGrabado {
    let nombre: String
    let asset: AVURLAsset
    let pista: AVAssetTrack
    let origen: CMTime, fin: CMTime
    var duracion: Double { (fin - origen).seconds }     // de la pista, desde su primer cuadro

    init(url: URL, avisos: inout [Aviso]) throws {
        let nombre = url.lastPathComponent
        let asset = AVURLAsset(url: url)
        guard let pista = try esperarAsync({ try await asset.loadTracks(withMediaType: .video).first }) else {
            throw ErrorExportador.lectura(L("No hay pista de video en \(nombre)."))
        }
        fin = try esperarAsync { try await pista.load(.timeRange) }.end
        origen = origenDeVideo(pista, de: asset, avisos: &avisos)
        self.nombre = nombre
        self.asset = asset
        self.pista = pista
    }
}

/// Lee una pista de video en orden y mantiene el último cuadro con tiempo <= t (relativo al origen).
/// Con tramos (relativos al origen) lee solo esos rangos, cada uno desde su cuadro vigente: lo demás no se decodifica.
/// Sin tramos, o si la pista no da cursores o sus segmentos no sirven, lee todo de corrido (correcto, más lento).
/// Las muestras son IOSurface 420v sin copiar; solo se retiene el cuadro vigente y el siguiente.
private final class LectorPista {
    let duracion: Double                    // de la pista, relativa a su primer cuadro
    private(set) var cuadrosLeidos = 0
    private let nombre: String
    private let origen: Double
    private let lector: AVAssetReader
    private let salida: AVAssetReaderTrackOutput
    private var pendientes: [CMTimeRange] = []   // rangos que faltan, en el tiempo de la pista
    private var actual: (buffer: CVPixelBuffer, t: Double)?
    private var siguiente: (buffer: CVPixelBuffer, t: Double)?
    private var terminado = false

    init(_ video: VideoGrabado, tramos: [ClosedRange<Double>]?) throws {
        nombre = video.nombre
        duracion = video.duracion
        origen = video.origen.seconds
        lector = try AVAssetReader(asset: video.asset)
        salida = AVAssetReaderTrackOutput(track: video.pista, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ])
        salida.alwaysCopiesSampleData = false
        if let tramos, !tramos.isEmpty, let ajustados = LectorPista.desdeElVigente(tramos, video) {
            let rangos = LectorPista.rangos(ajustados, origen: origen)
            lector.timeRange = rangos[0]
            pendientes = Array(rangos.dropFirst())
            salida.supportsRandomAccess = !pendientes.isEmpty
        }
        guard lector.canAdd(salida) else { throw ErrorExportador.lectura(L("No puedo leer \(nombre).")) }
        lector.add(salida)
        guard lector.startReading() else {
            throw ErrorExportador.lectura(L("No puedo leer \(nombre): \(lector.error?.localizedDescription ?? L("error desconocido"))."))
        }
        guard let primero = try leer() else { throw ErrorExportador.lectura(L("\(nombre) no tiene cuadros.")) }
        actual = (primero.buffer, primero.t - origen)
        siguiente = try leer().map { ($0.buffer, $0.t - origen) }
    }

    /// Los tramos con el comienzo bajado al cuadro vigente; nil si no se puede buscar con cursores.
    private static func desdeElVigente(_ tramos: [ClosedRange<Double>], _ video: VideoGrabado) -> [ClosedRange<Double>]? {
        guard let buscador = BuscadorVigente(pista: video.pista, origen: video.origen, fin: video.fin) else { return nil }
        var sirve = true
        let ajustados = conCuadroVigente(tramos) { t in
            guard sirve else { return nil }
            do { return try buscador.vigente(t) } catch { sirve = false; return nil }
        }
        return sirve ? ajustados : nil
    }

    /// Los tramos (relativos al origen) en el tiempo de la pista. Los que el redondeo deja pegados se unen: cada
    /// rango tiene que empezar después del final del anterior.
    private static func rangos(_ tramos: [ClosedRange<Double>], origen: Double) -> [CMTimeRange] {
        func tiempo(_ s: Double) -> CMTime { CMTime(seconds: origen + s, preferredTimescale: 1_000_000_000) }
        var resultado: [CMTimeRange] = []
        for t in tramos {
            let r = CMTimeRange(start: tiempo(t.lowerBound), end: tiempo(t.upperBound))
            if let ultimo = resultado.last, CMTimeCompare(r.start, ultimo.end) <= 0 {
                resultado[resultado.count - 1] = CMTimeRange(start: ultimo.start, end: CMTimeMaximum(ultimo.end, r.end))
            } else {
                resultado.append(r)
            }
        }
        return resultado
    }

    private func leer() throws -> (buffer: CVPixelBuffer, t: Double)? {
        guard !terminado else { return nil }
        while true {
            if let muestra = salida.copyNextSampleBuffer() {
                guard let buffer = CMSampleBufferGetImageBuffer(muestra) else { continue }
                cuadrosLeidos += 1
                return (buffer, CMSampleBufferGetPresentationTimeStamp(muestra).seconds)
            }
            if lector.status == .failed || pendientes.isEmpty { break }
            // Se agotó un rango: sigue el próximo, de a uno (con varios rangos juntos, el lector se traba).
            salida.reset(forReadingTimeRanges: [NSValue(timeRange: pendientes.removeFirst())])
            if pendientes.isEmpty { salida.markConfigurationAsFinal() }
        }
        terminado = true
        if lector.status == .failed {
            throw ErrorExportador.lectura(L("Falló la lectura de \(nombre): \(lector.error?.localizedDescription ?? L("error desconocido"))."))
        }
        return nil
    }

    /// `t` debe ser no decreciente entre llamadas.
    func imagen(en t: Double) throws -> CIImage? {
        if t < 0 || t > duracion { return nil }
        while let s = siguiente, s.t <= t + 1e-9 {
            actual = s
            siguiente = try leer().map { ($0.buffer, $0.t - origen) }
        }
        return actual.map { CIImage(cvPixelBuffer: $0.buffer) }
    }

    func terminar() { lector.cancelReading() }
}

/// La mezcla del audio de la composición editada (micrófono y apps, ya con sus cortes, velocidades, silencios y tramos
/// de volumen) como LPCM float 48 kHz estéreo, rellenada con silencio en los huecos y al final para cubrir de 0 a
/// `duracion`. Decisión 12: cada muestra de la suma pasa por un `Limitador` por canal antes del codificador, así el
/// archivo nunca satura aunque la voz y las apps juntas pasen de 1 (la vista previa no lo tiene).
private final class MezclaAudio {
    private static let tasa = 48_000.0
    private let lector: AVAssetReader
    private let salida: AVAssetReaderAudioMixOutput
    private var cursor = 0                       // cuadros ya entregados
    private let total: Int
    private let finAudio: Int                    // cuadro donde termina el audio de la composición: después, solo silencio
    private var retenido: CMSampleBuffer?        // buffer leído que espera a que se rellene un hueco
    private var pendiente: CMSampleBuffer?       // siguiente buffer listo para escribir
    private var agotado = false
    private(set) var aviso: String?
    private let formato: CMAudioFormatDescription
    private var limitadores = [Limitador(frecuencia: tasa), Limitador(frecuencia: tasa)]

    /// La composición tiene que traer `mezclaAudio`: sin audio que suene no se crea la mezcla.
    init(composicion c: ComposicionEditada, duracion: Double) throws {
        guard let mezcla = c.mezclaAudio else { throw ErrorExportador.lectura(L("no hay audio que mezclar")) }
        total = Int((duracion * Self.tasa).rounded())
        finAudio = min(total, Int((c.composicion.duration.seconds * Self.tasa).rounded()))
        lector = try AVAssetReader(asset: c.composicion)
        salida = AVAssetReaderAudioMixOutput(audioTracks: c.composicion.tracks(withMediaType: .audio), audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false,
            AVSampleRateKey: Self.tasa, AVNumberOfChannelsKey: 2])
        salida.audioMix = mezcla
        salida.audioTimePitchAlgorithm = ComposicionEditada.algoritmoTono
        // Solo hasta donde la composición tiene audio: más allá, si lo último que suena va a otra velocidad, AVFoundation a
        // veces repite sus últimos 50 ms dentro del silencio (más con el Mac ocupado). El resto lo rellena `preparar`, y lo
        // que igual llegue de más lo descarta `hastaElFinal`.
        lector.timeRange = CMTimeRange(start: .zero, duration: min(CMTime(seconds: duracion, preferredTimescale: 48_000),
                                                                   c.composicion.duration))
        lector.add(salida)
        var asbd = AudioStreamBasicDescription(
            mSampleRate: Self.tasa, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8, mChannelsPerFrame: 2,
            mBitsPerChannel: 32, mReserved: 0)
        var f: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil,
                                       magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &f)
        guard let ff = f else { throw ErrorExportador.lectura(L("no pude describir el formato de audio")) }
        formato = ff
        guard lector.startReading() else {
            throw ErrorExportador.lectura(lector.error?.localizedDescription ?? L("no pude leer el audio"))
        }
    }

    func cancelar() { lector.cancelReading() }

    private func silencio(cuadros: Int) -> CMSampleBuffer? {
        let bytes = cuadros * 8
        var bloque: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil,
                customBlockSource: nil, offsetToData: 0, dataLength: bytes, flags: 0, blockBufferOut: &bloque) == noErr,
              let b = bloque, CMBlockBufferFillDataBytes(with: 0, blockBuffer: b, offsetIntoDestination: 0, dataLength: bytes) == noErr
        else { return nil }
        var m: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: nil, dataBuffer: b, formatDescription: formato, sampleCount: cuadros,
            presentationTimeStamp: CMTime(value: Int64(cursor), timescale: 48_000), packetDescriptions: nil, sampleBufferOut: &m)
        return m
    }

    /// Una copia de `m` (LPCM float intercalado) con cada muestra pasada por el limitador de su canal; `m` si no se
    /// puede copiar. El silencio también pasa, para que los limitadores sigan el tiempo.
    private func limitado(_ m: CMSampleBuffer) -> CMSampleBuffer {
        guard let origen = CMSampleBufferGetDataBuffer(m), let f = CMSampleBufferGetFormatDescription(m),
              let canales = CMAudioFormatDescriptionGetStreamBasicDescription(f)?.pointee.mChannelsPerFrame, canales > 0
        else { return m }
        let bytes = CMBlockBufferGetDataLength(origen)
        var bloque: CMBlockBuffer?
        var datos: UnsafeMutablePointer<CChar>?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil,
                customBlockSource: nil, offsetToData: 0, dataLength: bytes, flags: kCMBlockBufferAssureMemoryNowFlag,
                blockBufferOut: &bloque) == noErr, let b = bloque,
              CMBlockBufferGetDataPointer(b, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: nil, dataPointerOut: &datos) == noErr,
              let datos, CMBlockBufferCopyDataBytes(origen, atOffset: 0, dataLength: bytes, destination: datos) == noErr
        else { return m }
        let muestras = UnsafeMutableRawPointer(datos).assumingMemoryBound(to: Float.self)
        let n = Int(canales)
        for i in 0..<(bytes / 4) where i % n < limitadores.count {
            muestras[i] = limitadores[i % n].procesar(muestras[i])
        }
        var nuevo: CMSampleBuffer?
        guard CMAudioSampleBufferCreateReadyWithPacketDescriptions(
                allocator: nil, dataBuffer: b, formatDescription: f, sampleCount: CMSampleBufferGetNumSamples(m),
                presentationTimeStamp: CMSampleBufferGetPresentationTimeStamp(m), packetDescriptions: nil,
                sampleBufferOut: &nuevo) == noErr, let nuevo
        else { return m }
        return nuevo
    }

    /// `m` sin lo que pase de `finAudio`; nil si empieza ahí o después.
    private func hastaElFinal(_ m: CMSampleBuffer) -> CMSampleBuffer? {
        let inicio = Int((CMSampleBufferGetPresentationTimeStamp(m).seconds * Self.tasa).rounded())
        let n = CMSampleBufferGetNumSamples(m), caben = finAudio - inicio
        if caben >= n { return m }
        guard caben > 0 else { return nil }
        var corto: CMSampleBuffer?
        guard CMSampleBufferCopySampleBufferForRange(allocator: nil, sampleBuffer: m, sampleRange: CFRange(location: 0, length: caben),
                                                     sampleBufferOut: &corto) == noErr else { return nil }
        return corto
    }

    /// Prepara `pendiente`: el siguiente buffer en orden, con silencio donde falte audio, ya por el limitador.
    private func preparar() {
        guard pendiente == nil else { return }
        let maximo = 4_800
        if let r = retenido {
            let inicio = Int((CMSampleBufferGetPresentationTimeStamp(r).seconds * Self.tasa).rounded())
            if inicio - cursor > 64 {
                pendiente = silencio(cuadros: min(maximo, inicio - cursor)).map(limitado)
            } else { pendiente = limitado(r); retenido = nil }
        } else if !agotado {
            while let m = salida.copyNextSampleBuffer() {
                guard let util = hastaElFinal(m) else { continue }
                retenido = util
                preparar()
                return
            }
            agotado = true
            if lector.status == .failed { aviso = lector.error?.localizedDescription ?? L("falló la lectura") }
            preparar()
            return
        } else if total - cursor > 0 {
            pendiente = silencio(cuadros: min(maximo, total - cursor)).map(limitado)
        }
    }

    var terminada: Bool { cerrada }

    private var cerrada = false

    /// Agrega audio mientras la entrada acepte y el siguiente buffer empiece antes de `hasta` (segundos).
    /// Con `hasta == nil` agrega todo lo que acepte. Al entregar el último buffer cierra la entrada, para que el
    /// escritor no retenga el video esperando audio que no va a llegar. Devuelve false si el escritor rechazó un
    /// buffer; `progreso` se pone en true si se agregó algo.
    func alimentar(_ entrada: AVAssetWriterInput, hasta: Double?, progreso: inout Bool) -> Bool {
        while !cerrada && entrada.isReadyForMoreMediaData {
            preparar()
            guard let p = pendiente else {
                entrada.markAsFinished(); cerrada = true; progreso = true
                return true
            }
            if let h = hasta, CMSampleBufferGetPresentationTimeStamp(p).seconds >= h { return true }
            guard entrada.append(p) else { return false }
            // El cursor sigue al PTS real del buffer, no solo al conteo de cuadros.
            cursor = Int((CMSampleBufferGetPresentationTimeStamp(p).seconds * Self.tasa).rounded())
                + CMSampleBufferGetNumSamples(p)
            pendiente = nil
            progreso = true
        }
        return true
    }
}

final class Exportador {
    let carpeta: URL
    let eventos: Eventos
    let proyecto: Proyecto
    /// Arma la composición del audio (solo audio). Las pruebas la reemplazan para simular una falla técnica.
    var armarAudio: (Proyecto, Eventos, URL, MapaTiempo, PistaMusica?) throws -> ComposicionEditada = { p, e, c, m, musica in
        try ComposicionEditada(proyecto: p, eventos: e, carpeta: c, mapa: m, conVideo: false, musica: musica)
    }
    /// Busca o genera el completo de la música (decisión 25). Cada exportación espera con un interesado propio. Las
    /// pruebas la reemplazan.
    var prepararMusica: (ArchivoMusica, URL, _ avance: (Double) -> Void, _ cancelado: () -> Bool) throws -> URL = { a, c, avance, cancelado in
        // Con la fecha de ahora, la limpieza de otro trabajo no lo borra antes de que la exportación lo abra.
        if let hecho = completoMusica(a, en: c) { PreparadorMusica.compartido.usar(hecho); return hecho }
        let url = try PreparadorMusica.compartido.esperar(a, en: c, para: .exportacion(UUID()), avance: avance, cancelado: cancelado)
        PreparadorMusica.compartido.usar(url)
        return url
    }
    /// El preparador en que la exportación retiene la música que usa (`retener`), para que su poda no la borre a mitad. Las
    /// pruebas ponen el suyo.
    var preparadorMusica = PreparadorMusica.compartido
    /// `ActividadVoz.cargar`; las pruebas la reemplazan para simular una falla (decisión 28).
    var cargarActividad: (Eventos, URL, () -> Bool) throws -> ActividadVoz = { e, c, cancelado in
        try ActividadVoz.cargar(eventos: e, carpeta: c, ajustes: .deSeer, cancelado: cancelado)
    }
    /// Mide la voz para Emparejar volumen cuando el proyecto lo pide y no trae ganancias (`medirVoz`). Las pruebas la
    /// reemplazan para simular una falla.
    var medirVozParaEmparejar: (Eventos, URL, @escaping () -> Bool) throws -> [GananciaVoz] = { e, c, cancelado in
        try medirVoz(eventos: e, carpeta: c, cancelado: cancelado)
    }

    /// Con `proyecto` exporta ese (lo que había al apretar Exportar) y no el guardado en `proyecto.json`.
    init(carpeta: URL, proyecto recibido: Proyecto? = nil) throws {
        self.carpeta = carpeta
        let ev = carpeta.appendingPathComponent("eventos.json")
        let pr = carpeta.appendingPathComponent("proyecto.json")
        guard FileManager.default.fileExists(atPath: ev.path) else { throw ErrorExportador.falta("No encuentro eventos.json en \(carpeta.path).") }
        guard recibido != nil || FileManager.default.fileExists(atPath: pr.path) else {
            throw ErrorExportador.falta("No encuentro proyecto.json en \(carpeta.path). Prepáralo con --preparar.")
        }
        eventos = try Eventos.cargar(ev)
        proyecto = try recibido ?? Proyecto.cargar(pr, eventos: eventos)
    }

    /// Cuánto del avance del llamador ocupa preparar la música cuando hay que generarla (decisión 25: el primer 15 % de la
    /// barra); el resto es el video.
    static let pesoMusicaEnAvance = 0.15

    static func tasaDeBits(_ s: Salida) -> Int {
        let base = 16_000_000.0 * Double(s.ancho * s.alto) / (1920.0 * 1080.0) * (Double(s.fps) / 60.0)
        return Int((s.codec == .hevc ? base * 0.7 : base).rounded())
    }

    private var urlPantalla: URL { carpeta.appendingPathComponent("pantalla.mov") }
    private var urlCamara: URL { carpeta.appendingPathComponent("camara.mov") }

    /// `duracion` es la exportable; nil = `eventos.duracion`.
    private func motor(salida: Salida?, duracion: Double? = nil) throws -> Motor {
        var p = proyecto
        if let s = salida { p.salida = s }
        return try Motor(proyecto: p, eventos: eventos, carpeta: carpeta, duracion: duracion)
    }

    /// Archivos de la grabación que una exportación nunca puede pisar.
    private static let archivosProtegidos: Set<String> = ["pantalla.mov", "camara.mov", "eventos.json", "proyecto.json"]


    /// Hasta dónde se puede exportar: la duración de la grabación, o la del video de la pantalla si es más corta
    /// (con media cuadro de tolerancia por el redondeo de los tiempos).
    static func duracionExportable(grabacion: Double, pantalla: Double, fps: Int) -> Double {
        pantalla < grabacion - 0.5 / Double(max(fps, 1)) ? max(pantalla, 0) : grabacion
    }

    /// A una ruta elegida a mano (el panel de guardar de la app o --salida): si ya hay un archivo ahí, el nuevo lo
    /// reemplaza solo al terminar bien (`Exportados.colocar`). El panel ya le preguntó a la persona si reemplazarlo.
    func exportar(a destino: URL, ajustes: Salida? = nil, control: ControlExportacion? = nil,
                  progreso: (Double) -> Void = { _ in }) throws -> ResultadoExportacion {
        let r = try autoreleasepool { try exportarInterno(a: destino, video: nil, ajustes: ajustes, control: control, progreso: progreso) }
        escribirSubtitulos(junto: r.destino, duracionVideo: r.duracionVideo)
        return r
    }

    /// Con "Archivo .srt" elegido y subtítulos, el .srt va junto al video, con su mismo nombre (si ya había uno, lo reemplaza:
    /// es el de ese video). Un error al escribirlo no deshace el video.
    func escribirSubtitulos(junto video: URL, duracionVideo: Double) {
        guard proyecto.escribeSubtitulos, !proyecto.bloquesSubtitulos.isEmpty else { return }
        let mapa = MapaTiempo(contenido: proyecto.contenido, duracion: eventos.duracion)
        let srt = video.deletingPathExtension().appendingPathExtension("srt")
        try? textoSRT(proyecto.bloquesSubtitulos, mapa: mapa, hasta: duracionVideo).write(to: srt, atomically: true, encoding: .utf8)
    }

    /// Al video que Seer nombra solo: el primer nombre libre, sin reemplazar ni mandar a la Papelera nada, tampoco un
    /// video anterior del mismo proyecto. El destino real va en el resultado.
    func exportar(como video: VideoDelProyecto, ajustes: Salida? = nil, control: ControlExportacion? = nil,
                  progreso: (Double) -> Void = { _ in }) throws -> ResultadoExportacion {
        let destino = Exportados.destino(nombre: video.nombre, en: video.carpeta)
        let r = try autoreleasepool { try exportarInterno(a: destino, video: video, ajustes: ajustes, control: control, progreso: progreso) }
        escribirSubtitulos(junto: r.destino, duracionVideo: r.duracionVideo)
        return r
    }

    private func exportarInterno(a destino: URL, video: VideoDelProyecto?, ajustes: Salida?, control: ControlExportacion?, progreso: (Double) -> Void) throws -> ResultadoExportacion {
        // El archivo sale con las medidas reales del cuadro (con "Como la grabación" el ancho sale de la grabación).
        let ajustes = salidaReal(ajustes ?? proyecto.salida, proporcion: proyecto.estilo.proporcion, grabacion: eventos.tamanoPuntos)
        let carpetaDestino = destino.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL.path
        if carpetaDestino == carpeta.resolvingSymlinksInPath().standardizedFileURL.path
            && Exportador.archivosProtegidos.contains(destino.lastPathComponent) {
            throw ErrorExportador.escritura(L("\(destino.lastPathComponent) es un archivo de la grabación y no se puede usar como salida. Elige otro nombre para el video."))
        }
        // Se escribe en un temporal de la misma carpeta y solo al terminar bien reemplaza al destino.
        let salida = destino.deletingLastPathComponent()
            .appendingPathComponent(".\(destino.lastPathComponent).parcial-\(UUID().uuidString).mp4")
        guard FileManager.default.fileExists(atPath: urlPantalla.path) else {
            throw ErrorExportador.falta("No encuentro pantalla.mov en \(carpeta.path).")
        }
        let inicio = Date()
        var avisos: [Aviso] = []
        let videoPantalla = try VideoGrabado(url: urlPantalla, avisos: &avisos)
        // Si el video de la pantalla termina antes que la grabación (p. ej. el escritor falló al cerrar),
        // se exporta hasta donde llega en vez de fallar.
        let duracionTotal = Exportador.duracionExportable(grabacion: eventos.duracion, pantalla: videoPantalla.duracion, fps: ajustes.fps)
        if duracionTotal < eventos.duracion {
            avisos.append(.tecnico(L("El video de la pantalla termina antes que la grabación: se exportó hasta donde llega.")))
        }
        // El mapa se arma con la duración exportable y el motor anima con ese mismo mapa.
        let motor = try self.motor(salida: ajustes, duracion: duracionTotal)
        let mapa = motor.mapa
        guard !mapa.tramos.isEmpty else { throw ErrorExportador.sinContenido }
        var lectorPantalla: LectorPista?, lectorCamara: LectorPista?
        defer { lectorPantalla?.terminar(); lectorCamara?.terminar() }
        lectorPantalla = try LectorPista(videoPantalla, tramos: tramosDeLectura(mapa, desfase: 0))
        let desfaseCamara = eventos.pantallaInicio - (eventos.camaraInicio ?? eventos.pantallaInicio)
        if eventos.camaraInicio != nil && FileManager.default.fileExists(atPath: urlCamara.path) {
            // Una cámara que no cae en ningún tramo nunca se ve: no se lee.
            let tramosCamara = tramosDeLectura(mapa, desfase: desfaseCamara)
            if !tramosCamara.isEmpty {
                lectorCamara = try LectorPista(VideoGrabado(url: urlCamara, avisos: &avisos), tramos: tramosCamara)
            }
        }
        let pantalla = lectorPantalla!, camara = lectorCamara

        let escritor = try AVAssetWriter(outputURL: salida, fileType: .mp4)
        var compresion: [String: Any] = [
            AVVideoAverageBitRateKey: Exportador.tasaDeBits(ajustes),
            AVVideoExpectedSourceFrameRateKey: ajustes.fps,
            AVVideoMaxKeyFrameIntervalKey: ajustes.fps * 2,
        ]
        compresion[AVVideoProfileLevelKey] = ajustes.codec == .hevc
            ? kVTProfileLevel_HEVC_Main_AutoLevel as String : AVVideoProfileLevelH264HighAutoLevel
        let entrada = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: ajustes.codec == .hevc ? AVVideoCodecType.hevc : AVVideoCodecType.h264,
            AVVideoWidthKey: ajustes.ancho, AVVideoHeightKey: ajustes.alto,
            AVVideoCompressionPropertiesKey: compresion,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ])
        entrada.expectsMediaDataInRealTime = false
        let adaptador = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: entrada, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: ajustes.ancho,
            kCVPixelBufferHeightKey as String: ajustes.alto,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ])
        guard escritor.canAdd(entrada) else { throw ErrorExportador.escritura(L("No puedo configurar el escritor de video.")) }
        escritor.add(entrada)

        let fps = Double(ajustes.fps)
        let n = max(1, Int((mapa.duracionFinal * fps).rounded()))
        let duracionVideo = Double(n) / fps
        // La música que usa esta exportación queda retenida en el preparador hasta salir de aquí (bien, con falla o
        // cancelada): la poda de otro trabajo no la borra mientras se lee. Se suelta después de cancelar la mezcla.
        var musicaRetenida: URL?
        defer { if let u = musicaRetenida { preparadorMusica.liberar(u) } }
        var mezcla: MezclaAudio?
        var entradaAudio: AVAssetWriterInput?
        defer { mezcla?.cancelar() }
        // El audio, ya acelerado o en silencio, sale de la composición editada (solo audio: el video lo leen los
        // lectores). Si no se puede armar, el video sale igual, sin audio, y el motivo queda para el registro.
        var composicionAudio: ComposicionEditada?
        // Emparejar encendido sin ganancias (el editor se cerró antes de medir, o se exporta desde Grabaciones o con
        // --exportar): se mide aquí, solo para esta exportación; el proyecto no cambia. Si falla, sale sin emparejar.
        var proyectoAudio = proyecto
        if proyecto.audio.emparejarVolumen, proyecto.audio.gananciasVoz.isEmpty {
            do {
                proyectoAudio.audio.gananciasVoz = try medirVozParaEmparejar(eventos, carpeta, { control?.cancelada ?? false })
            } catch ErrorEmparejar.cancelado {
                // Cancelaron la exportación: se corta en el primer cuadro.
            } catch {
                avisos.append(.tecnico(textoExportadoSinEmparejar(detalleTecnico(error))))
            }
        }
        // La música de fondo (decisión 25): se prepara aquí, antes de armar el audio y de empezar a escribir. Si falla,
        // el video sale con su audio de siempre y un aviso; solo cancelar corta la exportación.
        var pistaMusica: PistaMusica?
        var tramoMusica = 0.0     // lo que ocupa preparar la música en el avance del llamador (solo si hubo espera)
        var ultimoAvance = 0.0
        func informar(_ x: Double) {
            ultimoAvance = max(ultimoAvance, min(max(x, 0), 1))
            progreso(ultimoAvance)
        }
        // Cancelada durante Emparejar: no se registra ningún pedido en el preparador compartido.
        if control?.cancelada == true { throw ErrorExportador.cancelada }
        if let pedido = pedidoMusicaExportacion(proyecto.audio.musica, duracionFinal: mapa.duracionFinal, carpeta: carpeta) {
            let cancelado = { control?.cancelada ?? false }
            switch pedido {
            case .failure(let motivo):
                avisos.append(.tecnico(textoExportadoSinMusica(motivo.frase)))
            case .success(let archivo):
                do {
                    let url = try prepararMusica(archivo, carpeta, { x in
                        tramoMusica = Exportador.pesoMusicaEnAvance
                        informar(x * Exportador.pesoMusicaEnAvance)
                    }, cancelado)
                    preparadorMusica.retener(url)
                    musicaRetenida = url
                    let actividad = try cargarActividad(eventos, carpeta, cancelado)
                    pistaMusica = PistaMusica(archivo: url, identidad: archivo, validaHasta: archivo.segundos, actividad: actividad)
                } catch ErrorPreparador.cancelado {
                    throw ErrorExportador.cancelada
                } catch ErrorExportador.cancelada {
                    throw ErrorExportador.cancelada
                } catch ErrorPreparador.falla(let frase) {
                    avisos.append(.tecnico(textoExportadoSinMusica(frase)))
                } catch {
                    if cancelado() { throw ErrorExportador.cancelada }
                    NSLog("Seer: la música no entró en la exportación: \(detalleTecnico(error))")
                    avisos.append(.tecnico(textoExportadoSinMusica(L("no se pudo preparar la música"))))
                }
            }
        }
        // La curva solo suena si la receta es la del archivo (`mismaReceta` compara la versión): con otra versión (decisión
        // 26) la copia de esta exportación lleva la del archivo. El proyecto no cambia.
        if let pista = pistaMusica { proyectoAudio.audio.musica?.version = pista.identidad.version }
        do {
            composicionAudio = try armarAudio(proyectoAudio, eventos, carpeta, mapa, pistaMusica)
        } catch {
            // Sin composición no se sabe qué entró: faltan las piezas que habrían sonado. Lo que el usuario cortó o
            // silenció no L("faltó"), igual que cuando la composición sale bien.
            var avisosAudio: [Aviso] = []
            let queSonarian = pistasDeAudio(eventos: eventos, carpeta: carpeta, ajustes: proyecto.audio.general,
                                            avisos: &avisosAudio).filter {
                !inserciones(mapa: mapa, enVideo: $0.enVideo, recorte: $0.recorte,
                             largo: $0.rango.duration.seconds - $0.recorte, soloQueSuenan: true).isEmpty
            }
            avisos += avisosAudio
            avisos += queSonarian.map { .falta(Falta(pieza: $0.pieza, motivo: .noSeIncluyo)) }
            avisos.append(.tecnico(L("Se exportó sin audio: \(detalleTecnico(error)).")))
        }
        // Sin audio que suene (todo en cortes o en pedazos en silencio) no hay pista de audio: no es falla ni aviso.
        if let composicion = composicionAudio {
            avisos += composicion.avisos
            // Lo que no tiene su voz limpia calculada suena con la original (decisión 11).
            if proyecto.audio.limpiarVoz, !VozLimpia.pendientes(eventos: eventos, carpeta: carpeta).isEmpty {
                avisos.append(.tecnico(L("Se exportó con la voz original: la voz limpia no está calculada.")))
            }
        }
        if let composicion = composicionAudio, composicion.mezclaAudio != nil {
            // Solo las piezas que suenan en el video: lo que se cortó o se silenció no L("faltó").
            func sinAudio(_ motivo: String) {
                avisos += composicion.piezasDeAudio.map { .falta(Falta(pieza: $0, motivo: .noSeIncluyo)) }
                avisos.append(.tecnico(L("Se exportó sin audio: \(motivo).")))
                mezcla = nil
            }
            do {
                mezcla = try MezclaAudio(composicion: composicion, duracion: duracionVideo)
                var disposicion = AudioChannelLayout()
                disposicion.mChannelLayoutTag = kAudioChannelLayoutTag_Stereo
                let ea = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2,
                    AVChannelLayoutKey: Data(bytes: &disposicion, count: MemoryLayout<AudioChannelLayout>.size),
                    AVEncoderBitRateKey: 192_000])
                ea.expectsMediaDataInRealTime = false
                if escritor.canAdd(ea) { escritor.add(ea); entradaAudio = ea }
                else { sinAudio(L("no pude configurar la pista de audio")) }
            } catch {
                sinAudio(error.localizedDescription)
            }
        }

        func fallar(_ mensaje: String) -> ErrorExportador {
            escritor.cancelWriting()
            try? FileManager.default.removeItem(at: salida)
            return .escritura(mensaje)
        }
        guard escritor.startWriting() else {
            throw fallar(L("No puedo escribir \(destino.path): \(escritor.error?.localizedDescription ?? L("error desconocido"))."))
        }
        escritor.startSession(atSourceTime: .zero)
        guard let pool = adaptador.pixelBufferPool else { throw fallar(L("El codificador no abrió su pool de cuadros.")) }

        let contexto = Motor.contexto()
        let espacio = CGColorSpace(name: CGColorSpace.sRGB)!
        let rect = CGRect(x: 0, y: 0, width: ajustes.ancho, height: ajustes.alto)

        /// Los lectores se cancelan al salir (defer); aquí se limpia el parcial.
        func cancelarSiCorresponde() throws {
            if control?.esperarTurno() == true {
                _ = fallar("")
                throw ErrorExportador.cancelada
            }
        }

        // Un cuadro por cada 1/fps del video final; cada uno lee la grabación en su instante.
        for i in 0..<n {
            try cancelarSiCorresponde()
            try autoreleasepool {
                let t = Double(i) / fps
                let instante = mapa.instante(final: t)
                let quietaOpt: CIImage?, imgCamara: CIImage?
                do {
                    quietaOpt = try pantalla.imagen(en: instante.grabacion)
                    imgCamara = try camara?.imagen(en: instante.grabacion + desfaseCamara)
                } catch { _ = fallar(""); throw error }   // limpia el parcial y deja pasar el error de lectura
                guard let quieta = quietaOpt else { throw fallar(L("La pantalla no tiene cuadro en \(instante.grabacion) s.")) }
                let compuesto = motor.cuadro(en: instante, pantalla: quieta, camara: imgCamara)
                var ultimoProgreso = ProcessInfo.processInfo.systemUptime
                while !entrada.isReadyForMoreMediaData {
                    if control?.cancelada == true { _ = fallar(""); throw ErrorExportador.cancelada }
                    if escritor.status != .writing { throw fallar(L("Falló la escritura: \(escritor.error?.localizedDescription ?? "el escritor se detuvo").")) }
                    // El escritor puede retener el video hasta que el audio lo alcance: se alimenta mientras se espera.
                    var avanzo = false
                    if let m = mezcla, let ea = entradaAudio, !m.alimentar(ea, hasta: nil, progreso: &avanzo) {
                        throw fallar(L("Falló la escritura del audio: \(escritor.error?.localizedDescription ?? L("error desconocido"))."))
                    }
                    if avanzo { ultimoProgreso = ProcessInfo.processInfo.systemUptime }
                    else if ProcessInfo.processInfo.systemUptime - ultimoProgreso > 15 {
                        throw fallar(L("La exportación se trabó: el escritor no aceptó más video en el segundo \(t) y el audio \(mezcla?.terminada == false ? L("seguía pendiente") : "ya estaba entregado")."))
                    }
                    Thread.sleep(forTimeInterval: 0.0005)
                }
                var destino: CVPixelBuffer?
                guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &destino) == kCVReturnSuccess, let buffer = destino else {
                    throw fallar(L("No hay memoria para otro cuadro."))
                }
                contexto.render(compuesto, to: buffer, bounds: rect, colorSpace: espacio)
                guard adaptador.append(buffer, withPresentationTime: CMTime(value: Int64(i), timescale: CMTimeScale(ajustes.fps))) else {
                    throw fallar(L("Falló la escritura: \(escritor.error?.localizedDescription ?? L("error desconocido"))."))
                }
                var avanzoAudio = false
                if let m = mezcla, let ea = entradaAudio, !m.alimentar(ea, hasta: t + 0.5, progreso: &avanzoAudio) {
                    throw fallar(L("Falló la escritura del audio: \(escritor.error?.localizedDescription ?? L("error desconocido"))."))
                }
                progreso(tramoMusica + (1 - tramoMusica) * Double(i + 1) / Double(n))
            }
        }
        try cancelarSiCorresponde()
        entrada.markAsFinished()
        if let m = mezcla, let ea = entradaAudio {
            var ultimoProgreso = ProcessInfo.processInfo.systemUptime
            while !m.terminada {
                if escritor.status != .writing { throw fallar(L("Falló la escritura: \(escritor.error?.localizedDescription ?? "el escritor se detuvo").")) }
                var avanzo = false
                if !m.alimentar(ea, hasta: nil, progreso: &avanzo) {
                    throw fallar(L("Falló la escritura del audio: \(escritor.error?.localizedDescription ?? L("error desconocido"))."))
                }
                if avanzo { ultimoProgreso = ProcessInfo.processInfo.systemUptime; continue }
                if ProcessInfo.processInfo.systemUptime - ultimoProgreso > 15 {
                    throw fallar(L("La exportación se trabó: el escritor no aceptó más audio."))
                }
                Thread.sleep(forTimeInterval: 0.0005)
            }
            if let a = m.aviso { avisos.append(.tecnico(L("El audio quedó incompleto: \(a)."))) }
        }
        escritor.endSession(atSourceTime: CMTime(value: Int64(n), timescale: CMTimeScale(ajustes.fps)))
        let semaforo = DispatchSemaphore(value: 0)
        escritor.finishWriting { semaforo.signal() }
        semaforo.wait()
        guard escritor.status == .completed else {
            throw fallar(L("No pude terminar el archivo: \(escritor.error?.localizedDescription ?? L("error desconocido"))."))
        }
        // Una cancelación que llegó durante el cierre: nunca se vuelve con éxito después de cancelar().
        if control?.cancelada == true {
            _ = fallar("")
            throw ErrorExportador.cancelada
        }
        var final = destino
        do {
            if let video {
                // El nombre libre se busca otra vez: en lo que tardó la exportación otro archivo pudo ocupar el primero.
                // Mover nunca reemplaza: si justo aparece otro con ese nombre, falla en vez de pisarlo.
                final = Exportados.destino(nombre: video.nombre, en: video.carpeta)
                try FileManager.default.moveItem(at: salida, to: final)
            } else {
                try Exportados.colocar(salida, en: destino)
            }
        } catch {
            try? FileManager.default.removeItem(at: salida)
            throw ErrorExportador.escritura(L("No pude guardar \(destino.path): \(error.localizedDescription)"))
        }
        let segundos = Date().timeIntervalSince(inicio)
        return ResultadoExportacion(destino: final, duracionVideo: duracionVideo, segundosExportando: segundos, cuadros: n,
                                    velocidad: duracionVideo / max(segundos, 1e-9), avisos: avisos,
                                    cuadrosLeidos: pantalla.cuadrosLeidos)
    }

    /// Compone el cuadro del segundo `t` y lo guarda como PNG (con `AVAssetImageGenerator`, tolerancia cero).
    func guardarCuadro(en t: Double, a png: URL) throws {
        func extraer(_ url: URL, _ t: Double) throws -> CIImage? {
            let asset = AVURLAsset(url: url)
            guard let pista = try esperarAsync({ try await asset.loadTracks(withMediaType: .video).first }) else { return nil }
            let rango = try esperarAsync { try await pista.load(.timeRange) }
            if t < 0 || t > rango.duration.seconds { return nil }
            let generador = AVAssetImageGenerator(asset: asset)
            generador.appliesPreferredTrackTransform = true
            generador.requestedTimeToleranceBefore = .zero
            generador.requestedTimeToleranceAfter = .zero
            let momento = CMTime(seconds: rango.start.seconds + t, preferredTimescale: 6000)
            let imagen: CGImage
            do { imagen = try esperarAsync { try await generador.image(at: momento).image } } catch let error as NSError
                where error.domain == AVFoundationErrorDomain && error.code == AVError.noImageAtTime.rawValue {
                // Un video con cuadros espaciados no tiene cuadro exacto: se toma el vigente.
                generador.requestedTimeToleranceBefore = .positiveInfinity
                generador.requestedTimeToleranceAfter = .zero
                imagen = try esperarAsync { try await generador.image(at: momento).image }
            }
            return CIImage(cgImage: imagen)
        }
        guard FileManager.default.fileExists(atPath: urlPantalla.path) else {
            throw ErrorExportador.falta("No encuentro pantalla.mov en \(carpeta.path).")
        }
        guard let pantalla = try extraer(urlPantalla, t) else { throw ErrorExportador.lectura(L("El segundo \(t) está fuera de la grabación.")) }
        var camara: CIImage?
        if let ci = eventos.camaraInicio, FileManager.default.fileExists(atPath: urlCamara.path) {
            camara = try extraer(urlCamara, t + eventos.pantallaInicio - ci)
        }
        let cuadro = try motor(salida: nil).cuadro(en: t, pantalla: pantalla, camara: camara)
        let espacio = CGColorSpace(name: CGColorSpace.sRGB)!
        try Motor.contexto().writePNGRepresentation(of: cuadro, to: png, format: .RGBA8, colorSpace: espacio)
    }
}

/// Por qué un video con la receta encendida sale sin música (decisión 25).
enum MotivoSinMusica: Error, Equatable {
    case videoCorto, estiloDesconocido

    /// La frase que sigue a "Se exportó sin música: ".
    var frase: String {
        switch self {
        case .videoCorto: return L("el video dura menos de \(Int(duracionMinimaMusica)) s")
        case .estiloDesconocido: return L("el estilo no está en esta versión de Seer")
        }
    }
}

/// Lo menos que dura un video para llevar música.
let duracionMinimaMusica = 10.0

/// El archivo que pide la exportación, o el motivo para no llevar música; nil sin receta o con la receta apagada. La
/// versión es la de la receta si su completo del largo pedido existe en `carpeta`; si no, la del catálogo (decisión 26).
func pedidoMusicaExportacion(_ m: MusicaProyecto?, duracionFinal: Double, carpeta: URL) -> Result<ArchivoMusica, MotivoSinMusica>? {
    guard let m, m.encendida else { return nil }
    guard duracionFinal >= duracionMinimaMusica else { return .failure(.videoCorto) }
    guard let estilo = estiloMusica(m.estilo) else { return .failure(.estiloDesconocido) }
    let cuadros = cuadrosMusica(max(duracionFinal, 0))
    let deLaReceta = ArchivoMusica(estilo: m.estilo, version: m.version, semilla: m.semilla, cuadros: cuadros)
    if completoMusica(deLaReceta, en: carpeta) != nil { return .success(deLaReceta) }
    return .success(ArchivoMusica(estilo: m.estilo, version: estilo.version, semilla: m.semilla, cuadros: cuadros))
}
