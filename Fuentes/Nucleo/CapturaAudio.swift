import Foundation
import AVFoundation
import CoreMedia

/// Separa las apps pedidas entre las que están abiertas y las que no, conservando el orden de `elegidas`.
func appsParaAudio(_ elegidas: [String], abiertas: [String]) -> (incluidas: [String], faltantes: [String]) {
    let abiertas = Set(abiertas)
    var incluidas: [String] = [], faltantes: [String] = []
    for id in elegidas {
        if abiertas.contains(id) { incluidas.append(id) } else { faltantes.append(id) }
    }
    return (incluidas, faltantes)
}

/// Lo que se ve de una pista de audio mientras llega: los formatos de sus buffers y los huecos de más de 100 ms entre
/// buffers seguidos, con el segundo (desde el primer buffer) en que empezó cada uno. Es el registro de la prueba de
/// cambio de micrófono: va al registro de la grabación como una línea técnica por pista.
struct RegistroPista {
    struct Hueco: Equatable { var segundo: Double; var duracion: Double }
    static let huecoMinimo = 0.1

    private(set) var buffers = 0
    private(set) var formatos: [String] = []
    private(set) var huecos: [Hueco] = []
    private var primerPTS: Double?
    private var fin: Double?

    /// Con `reloj`, un buffer que toca una pausa no se anota (ni su formato) y los demás van en tiempo corrido: el
    /// registro de la grabación no dice nada de lo que pasó en la pausa.
    mutating func buffer(pts: Double, duracion: Double, hz: Double, canales: Int, reloj: RelojPausa? = nil) {
        var pts = pts
        if let reloj {
            guard let c = reloj.corrido(pts, duracion: duracion) else { return }
            pts = c
        }
        let formato = L("\(Int(hz.rounded())) Hz, \(canales) \(canales == 1 ? "canal" : "canales")")
        if !formatos.contains(formato) { formatos.append(formato) }
        let primero = primerPTS ?? pts
        primerPTS = primero
        if let f = fin, pts - f > Self.huecoMinimo { huecos.append(Hueco(segundo: f - primero, duracion: pts - f)) }
        buffers += 1
        fin = pts + max(0, duracion)
    }

    /// "Pista del micrófono: 480 buffers, formatos 48000 Hz, 1 canal; huecos de más de 100 ms: 0,35 s en el segundo 12,40."
    func linea(_ pista: String) -> String {
        guard buffers > 0 else { return L("Pista \(pista): no llegó ningún buffer.") }
        func n(_ x: Double) -> String { String(format: "%.2f", locale: Locale(identifier: "es"), x) }
        let lista = huecos.prefix(20).map { L("\(n($0.duracion)) s en el segundo \(n($0.segundo))") }.joined(separator: "; ")
        let mas = huecos.count > 20 ? L(" y \(huecos.count - 20) más") : ""
        return L("Pista \(pista): \(buffers) buffers, formatos \(formatos.joined(separator: " y ")); ")
            + L("huecos de más de 100 ms: \(huecos.isEmpty ? "ninguno" : lista + mas).")
    }
}

/// Escribe audio AAC en un .mov. Recibe buffers desde la cola de audio y `terminar` se llama desde otra,
/// así que todo el estado se protege con `candado`. El archivo se crea con el primer buffer: sin buffers no hay archivo.
/// Con `reloj`, las muestras de una pausa no se guardan y las de después van con su tiempo corrido.
final class EscritorDeAudio {
    private let url: URL
    private let bitrate: Int
    private let reloj: RelojPausa?
    private let candado = NSLock()
    private var escritor: AVAssetWriter?
    private var entrada: AVAssetWriterInput?
    private var terminado = false
    private var fallo: String?
    private var _primerPTS: Double?
    private var _descartados = 0
    /// Se llama (con el candado tomado) al escribir el primer buffer: PTS en segundos.
    var alPrimerBuffer: ((Double) -> Void)?
    /// Se llama una sola vez, fuera del candado, cuando el escritor deja de poder guardar (con el motivo técnico).
    /// Asignar antes de entregar buffers.
    var alFallar: ((String) -> Void)?
    /// Los primeros buffers se guardan hasta confirmar que el escritor anda, por si hay que rehacerlo (reintento).
    private static let buffersParaConfirmar = 16
    private var primeros: [CMSampleBuffer] = []
    private var confirmado = false
    private var reintentado = false

    init(url: URL, bitrate: Int, reloj: RelojPausa? = nil) { self.url = url; self.bitrate = bitrate; self.reloj = reloj }

    /// PTS (segundos) del primer buffer escrito; nil si aún no llegó ninguno válido.
    var primerPTS: Double? { candado.lock(); defer { candado.unlock() }; return _primerPTS }
    var descartados: Int { candado.lock(); defer { candado.unlock() }; return _descartados }
    /// El próximo buffer tiene lugar (o aún no hay archivo): en tiempo real, uno que llega sin lugar se descarta.
    var listoParaMas: Bool { candado.lock(); defer { candado.unlock() }; return entrada?.isReadyForMoreMediaData ?? true }

    func agregar(_ b: CMSampleBuffer) {
        candado.lock()
        let motivo = agregarConCandado(b)
        candado.unlock()
        if let motivo { alFallar?(motivo) }     // fuera del candado, una sola vez (ver `marcarFallo`)
    }

    /// Devuelve el motivo solo la primera vez que el escritor pasa a fallado.
    private func agregarConCandado(_ original: CMSampleBuffer) -> String? {
        guard !terminado, fallo == nil, CMSampleBufferIsValid(original), CMSampleBufferDataIsReady(original),
              CMSampleBufferGetNumSamples(original) > 0, CMSampleBufferGetPresentationTimeStamp(original).isValid
        else { return nil }
        for b in corridos(original) {
            guard fallo == nil else { break }
            if let motivo = escribir(b) { return motivo }
        }
        return nil
    }

    /// Escribe un buffer ya corrido, con el candado tomado. Devuelve el motivo solo la primera vez que el escritor falla.
    private func escribir(_ b: CMSampleBuffer) -> String? {
        let pts = CMSampleBufferGetPresentationTimeStamp(b)
        if escritor == nil, let motivo = abrir(con: b, pts: pts, conTasaDeBits: true) { return marcarFallo(motivo) }
        guard let e = escritor, let i = entrada else { return nil }
        if e.status == .failed { return reintentarOFallar(b, e.error?.localizedDescription ?? L("falló")) }
        guard i.isReadyForMoreMediaData else { _descartados += 1; return nil }
        if !i.append(b) { return reintentarOFallar(b, e.error?.localizedDescription ?? L("no pude agregar audio")) }
        if !confirmado {
            primeros.append(b)
            if primeros.count >= Self.buffersParaConfirmar { confirmado = true; primeros = [] }
        }
        return nil
    }

    /// Lo que se escribe de `b`, con su tiempo corrido: el buffer entero si no toca ninguna pausa, nada si cae dentro de
    /// una y, si cruza un borde, solo sus muestras de fuera, recortadas. AVAssetWriter pega el AAC sin respetar los
    /// huecos de PTS: descartar entero el buffer del borde adelantaría todo lo de después del empalme.
    private func corridos(_ b: CMSampleBuffer) -> [CMSampleBuffer] {
        guard let reloj else { return [b] }
        let pts = CMSampleBufferGetPresentationTimeStamp(b)
        let t = pts.seconds
        let n = CMSampleBufferGetNumSamples(b)
        let hz = CMSampleBufferGetFormatDescription(b)
            .flatMap { CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee.mSampleRate } ?? 0
        // Sin duración válida sale de las muestras: con 0, un buffer que cruza el inicio de la pausa pasaría entero.
        let d = CMSampleBufferGetDuration(b)
        let duracion = d.isValid && d.seconds > 0 ? d.seconds : (hz > 0 ? Double(n) / hz : 0)
        if let c = reloj.corrido(t, duracion: duracion) {
            if c == t { return [b] }
            return conTiempoCorrido(b, desfase: t - c).map { [$0] } ?? []
        }
        guard hz > 0 else { return [] }
        let escala = pts.timescale > 0 ? pts.timescale : 1_000_000_000
        // Cada tramo de fuera pasa por la regla de `corrido`; sus muestras son las que caen enteras en él (la milésima
        // de muestra de margen absorbe el redondeo de los tiempos).
        return reloj.fuera(t, duracion: duracion).compactMap { tramo in
            guard let c = reloj.corrido(tramo.inicio, duracion: tramo.fin - tramo.inicio) else { return nil }
            let desde = max(0, Int(((tramo.inicio - t) * hz - 1e-3).rounded(.up)))
            let hasta = min(n, Int(((tramo.fin - t) * hz + 1e-3).rounded(.down)))
            guard hasta > desde else { return nil }
            let inicio = CMTimeAdd(pts, CMTime(seconds: Double(desde) / hz, preferredTimescale: escala))
            return recortarAudio(b, desde: desde, hasta: hasta,
                                 pts: CMTimeSubtract(inicio, CMTime(seconds: tramo.inicio - c, preferredTimescale: escala)))
        }
    }

    /// Crea el archivo con el formato del buffer. Devuelve el motivo si no se pudo. `primerPTS` y `alPrimerBuffer` solo la primera vez.
    private func abrir(con b: CMSampleBuffer, pts: CMTime, conTasaDeBits: Bool) -> String? {
        guard let formato = CMSampleBufferGetFormatDescription(b),
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(formato)?.pointee else { return nil }
        let canales = max(1, min(Int(asbd.mChannelsPerFrame), 2))
        var ajustes: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: Self.tasaSalida,
            AVNumberOfChannelsKey: canales,
            AVChannelLayoutKey: Self.disposicion(canales)]
        if conTasaDeBits { ajustes[AVEncoderBitRateKey] = bitrate }
        do {
            try? FileManager.default.removeItem(at: url)
            let e = try AVAssetWriter(outputURL: url, fileType: .mov)
            e.movieFragmentInterval = CMTime(seconds: 2, preferredTimescale: 600)
            if !e.canApply(outputSettings: ajustes, forMediaType: .audio) {
                ajustes[AVEncoderBitRateKey] = nil
                if !e.canApply(outputSettings: ajustes, forMediaType: .audio) {
                    return L("el audio no se puede codificar en AAC con este formato")
                }
            }
            let i = AVAssetWriterInput(mediaType: .audio, outputSettings: ajustes)
            i.expectsMediaDataInRealTime = true
            guard e.canAdd(i) else { return L("no pude configurar el archivo de audio") }
            e.add(i)
            guard e.startWriting() else { return e.error?.localizedDescription ?? L("no pude empezar") }
            e.startSession(atSourceTime: pts)
            escritor = e; entrada = i
            if _primerPTS == nil { _primerPTS = pts.seconds; alPrimerBuffer?(pts.seconds) }
            return nil
        } catch { return error.localizedDescription }
    }

    /// El primer fallo, antes de confirmar el escritor, se reintenta una vez: se rehace el archivo sin tasa de bits
    /// (AAC la rechaza con algunos formatos aunque `canApply` diga que sí) y se repiten los primeros buffers.
    private func reintentarOFallar(_ b: CMSampleBuffer, _ motivo: String) -> String? {
        guard !confirmado, !reintentado, case let primero = primeros.first ?? b else { return marcarFallo(motivo) }
        reintentado = true
        escritor?.cancelWriting()
        escritor = nil; entrada = nil
        let repetir = primeros + [b]
        primeros = []; confirmado = true
        let pts = CMSampleBufferGetPresentationTimeStamp(primero)
        if let m = abrir(con: primero, pts: pts, conTasaDeBits: false) { return marcarFallo(L("\(motivo); sin tasa de bits: \(m)")) }
        guard let e = escritor, let i = entrada else { return marcarFallo(motivo) }
        for buffer in repetir {
            guard i.isReadyForMoreMediaData else { _descartados += 1; continue }
            if !i.append(buffer) { return marcarFallo(L("\(motivo); sin tasa de bits: \(e.error?.localizedDescription ?? "no pude agregar audio")")) }
        }
        return nil
    }

    private func marcarFallo(_ motivo: String) -> String? {
        guard fallo == nil else { return nil }
        fallo = motivo
        return motivo
    }

    /// Cierra el archivo. Sin buffers no deja archivo (y no lanza, salvo que el AAC no pudiera aplicarse).
    func terminar() async throws {
        let (e, i, f): (AVAssetWriter?, AVAssetWriterInput?, String?) = {
            candado.lock(); defer { candado.unlock() }
            terminado = true
            return (escritor, entrada, fallo)
        }()
        guard let escritor = e, let entrada = i else {
            if let f { throw ErrorCaptura.escritura(f) }
            return
        }
        if escritor.status == .writing {
            entrada.markAsFinished()
            await withCheckedContinuation { c in escritor.finishWriting { c.resume() } }
        }
        guard escritor.status == .completed else {
            throw ErrorCaptura.escritura(escritor.error?.localizedDescription ?? f ?? L("estado \(escritor.status.rawValue)"))
        }
    }

    /// El AAC sale siempre a 48 kHz y el escritor convierte la tasa de entrada. Con la tasa del micrófono (los AirPods
    /// llegan a 24 kHz) y 128 kbps, el AAC no se puede codificar: `canApply` responde que sí, `startWriting` también y el
    /// primer `append` falla dejando el archivo vacío.
    static let tasaSalida = 48_000.0

    private static func disposicion(_ canales: Int) -> Data {
        var d = AudioChannelLayout()
        d.mChannelLayoutTag = canales == 1 ? kAudioChannelLayoutTag_Mono : kAudioChannelLayoutTag_Stereo
        return Data(bytes: &d, count: MemoryLayout<AudioChannelLayout>.size)
    }
}

/// El turno para rotar el micrófono. `Captura` no es un actor, así que `parar` y `cambiarMicrofono` pueden correr en
/// hilos distintos: el chequeo y la marca ocurren juntos bajo el candado.
final class TurnoDeRotacion: @unchecked Sendable {
    private let candado = NSLock()
    private var _rotando = false
    private var _cerrando = false

    /// Falso si ya hay una rotación, si ya se pidió cerrar o si `id` es el micrófono actual. Si no, marca la rotación.
    func empezar(a id: String, actual: String?) -> Bool {
        candado.lock(); defer { candado.unlock() }
        guard !_rotando, !_cerrando, id != actual else { return false }
        _rotando = true
        return true
    }

    /// Baja la rotación (la rotación ya dejó de escribir `segmentosMicrofono`).
    func terminar() { candado.lock(); defer { candado.unlock() }; _rotando = false }

    /// Desde aquí `empezar` siempre devuelve falso.
    func pedirCierre() { candado.lock(); defer { candado.unlock() }; _cerrando = true }

    var rotando: Bool { candado.lock(); defer { candado.unlock() }; return _rotando }
}

/// Hora de corte (reloj de la máquina) para el micrófono recién rotado: un buffer con PTS anterior viene del micrófono
/// anterior (rezagado) y, si fuera el primero del segmento nuevo, lo dejaría a la tasa equivocada. Sin corte pasa todo.
struct CorteDeBuffers {
    var corte: Double?
    private(set) var descartados = 0

    /// Falso (y lo cuenta) si el buffer es anterior al corte.
    mutating func deja(pasar pts: Double) -> Bool {
        if let corte, pts < corte { descartados += 1; return false }
        return true
    }
}

/// Id y nombre del micrófono de la grabación, con candado: los escribe `cambiarMicrofono` (en cualquier hilo) y los lee la interfaz.
final class DatosDeMicrofono: @unchecked Sendable {
    private let candado = NSLock()
    private var _id: String?
    private var _nombre: String?

    func poner(id: String?, nombre: String?) {
        candado.lock(); defer { candado.unlock() }
        _id = id; _nombre = nombre
    }
    var actual: (id: String?, nombre: String?) { candado.lock(); defer { candado.unlock() }; return (_id, _nombre) }
    var id: String? { actual.id }
    var nombre: String? { actual.nombre }
}
