import Foundation
import AVFoundation
import ScreenCaptureKit
import CoreMedia
import CoreVideo
import AppKit
import QuartzCore

enum ErrorCaptura: LocalizedError {
    case permisoPantalla
    case sinPantalla
    case sinCuadros
    case escritura(String)
    case diario(String)
    case sinEspacio(String)
    case zonaInvalida
    case ventanaInvalida
    case sinMicrofono

    var errorDescription: String? {
        switch self {
        case .permisoPantalla:
            return L("Falta el permiso de grabación de pantalla. Permite \"\(Marca.nombre)\" en Ajustes del Sistema > Privacidad y seguridad > Grabación de pantalla y audio del sistema, y vuelve a intentar.")
        case .sinPantalla: return L("No encontré la pantalla principal.")
        case .sinCuadros: return L("No llegó ningún cuadro de la pantalla.")
        case .escritura(let m): return L("Falló la escritura del video: \(m)")
        case .diario(let m): return L("No pude crear el diario de eventos de la grabación, así que no grabo: \(m)")
        case .zonaInvalida: return L("La zona elegida es muy chica o quedó fuera de la pantalla: dibuja otra.")
        case .ventanaInvalida: return L("No pude grabar esa ventana: elígela de nuevo.")
        case .sinMicrofono: return L("No hay un micrófono en la grabación para cambiar.")
        case .sinEspacio(let gb): return L("Queda muy poco espacio en el disco (\(gb) GB): libera espacio antes de grabar.")
        }
    }
}

/// Escribe cuadros en un .mov. Recibe cuadros desde otra cola que la que llama a `terminar`,
/// así que todo el estado se protege con `candado`.
///
/// Con `reloj`, un cuadro de una pausa no se escribe y los de después van con su tiempo corrido. Con `retener`, el
/// último cuadro de la pausa se guarda en memoria y se escribe en el empalme al reanudar: ScreenCaptureKit no manda
/// cuadros si la pantalla no cambia, así que es la pantalla del momento de reanudar. Si se para en pausa, se suelta
/// sin escribirlo. `aHost` pasa un PTS del buffer al reloj del sistema (el de `reloj`).
final class EscritorDeVideo {
    private let url: URL
    private let codec: AVVideoCodecType
    private let bitrate: Int
    private let reloj: RelojPausa?
    private let retener: Bool
    private let aHost: (CMTime) -> Double
    private let candado = NSLock()
    private var escritor: AVAssetWriter?
    private var entrada: AVAssetWriterInput?
    private var terminado = false
    private var fallo: String?
    private var retenido: CMSampleBuffer?
    private(set) var cuadros = 0
    private(set) var descartados = 0
    private(set) var primerPTS: Double?
    private(set) var ultimoPTS: Double?
    private(set) var ancho = 0
    private(set) var alto = 0
    /// Se llama (con el candado tomado) al escribir el primer cuadro: PTS en segundos, ancho y alto en píxeles.
    var alPrimerCuadro: ((Double, Int, Int) -> Void)?

    init(url: URL, codec: AVVideoCodecType, bitrate: Int, reloj: RelojPausa? = nil, retener: Bool = false,
         aHost: @escaping (CMTime) -> Double = { $0.seconds }) {
        self.url = url; self.codec = codec; self.bitrate = bitrate
        self.reloj = reloj; self.retener = retener; self.aHost = aHost
    }

    /// Lee los contadores bajo el candado.
    var estado: (cuadros: Int, descartados: Int, primerPTS: Double?, ultimoPTS: Double?, ancho: Int, alto: Int, fallo: String?) {
        candado.lock(); defer { candado.unlock() }
        return (cuadros, descartados, primerPTS, ultimoPTS, ancho, alto, fallo)
    }

    func agregar(_ buffer: CMSampleBuffer) {
        candado.lock(); defer { candado.unlock() }
        guard !terminado, fallo == nil, CMSampleBufferDataIsReady(buffer), CMSampleBufferGetImageBuffer(buffer) != nil else { return }
        guard let reloj else { escribir(buffer, corrido: nil); return }
        let t = aHost(CMSampleBufferGetPresentationTimeStamp(buffer))
        guard let c = reloj.corrido(t) else {
            if retener { retenido = buffer }
            return
        }
        // Un cuadro de después de la pausa: antes va el retenido en el empalme, salvo que este caiga justo ahí.
        if let r = retenido, !reloj.enPausa, let e = reloj.empalmes.last {
            retenido = nil
            if e < c { escribir(r, corrido: e) }
        }
        escribir(buffer, corrido: c)
    }

    /// Escribe el cuadro retenido de la pausa en `empalme` (tiempo corrido del reloj del sistema), si va después del
    /// último escrito, y lo suelta.
    func reanudar(empalme: Double) {
        candado.lock(); defer { candado.unlock() }
        guard let r = retenido else { return }
        retenido = nil
        guard !terminado, fallo == nil else { return }
        escribir(r, corrido: empalme)
    }

    /// Escribe `buffer` con candado tomado. Con `corrido` (segundos del reloj del sistema) lo escribe en ese tiempo.
    /// Un PTS menor o igual al último escrito se descarta.
    private func escribir(_ original: CMSampleBuffer, corrido c: Double?) {
        guard let imagen = CMSampleBufferGetImageBuffer(original) else { return }
        var buffer = original
        if let c {
            let desfase = aHost(CMSampleBufferGetPresentationTimeStamp(original)) - c
            if desfase != 0 {
                guard let copia = conTiempoCorrido(original, desfase: desfase) else { return }
                buffer = copia
            }
        }
        let pts = CMSampleBufferGetPresentationTimeStamp(buffer)
        if let u = ultimoPTS, pts.seconds <= u { return }
        if escritor == nil {
            do {
                try? FileManager.default.removeItem(at: url)
                let e = try AVAssetWriter(outputURL: url, fileType: .mov)
                e.movieFragmentInterval = CMTime(seconds: 2, preferredTimescale: 600)
                let w = CVPixelBufferGetWidth(imagen), h = CVPixelBufferGetHeight(imagen)
                let i = AVAssetWriterInput(mediaType: .video, outputSettings: [
                    AVVideoCodecKey: codec, AVVideoWidthKey: w, AVVideoHeightKey: h,
                    AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: bitrate]])
                i.expectsMediaDataInRealTime = true
                e.add(i)
                guard e.startWriting() else { fallo = e.error?.localizedDescription ?? L("no pude empezar"); return }
                e.startSession(atSourceTime: pts)
                escritor = e; entrada = i; ancho = w; alto = h
                primerPTS = pts.seconds
                alPrimerCuadro?(pts.seconds, w, h)
            } catch { fallo = error.localizedDescription; return }
        }
        guard let e = escritor, let i = entrada else { return }
        if e.status == .failed { fallo = e.error?.localizedDescription ?? L("falló"); return }
        guard i.isReadyForMoreMediaData else { descartados += 1; return }
        if i.append(buffer) { cuadros += 1; ultimoPTS = pts.seconds }
        else { fallo = e.error?.localizedDescription ?? L("no pude agregar un cuadro") }
    }

    /// Cierra el archivo. La sesión termina en `fin` (segundos del reloj del sistema) si se da; si no,
    /// un cuadro (1/60 s) después del último.
    func terminar(fin: Double? = nil) async throws {
        let (e, i): (AVAssetWriter?, AVAssetWriterInput?) = {
            candado.lock(); defer { candado.unlock() }
            terminado = true
            retenido = nil                       // el cuadro de una pausa sin reanudar no se escribe
            return (escritor, entrada)
        }()
        guard let escritor = e, let entrada = i else { throw ErrorCaptura.sinCuadros }
        if escritor.status == .writing {
            entrada.markAsFinished()
            if let f = fin ?? ultimoPTS.map({ $0 + 1.0 / 60 }) { escritor.endSession(atSourceTime: CMTime(seconds: f, preferredTimescale: 600)) }
            await withCheckedContinuation { c in escritor.finishWriting { c.resume() } }
        }
        guard escritor.status == .completed else {
            throw ErrorCaptura.escritura(escritor.error?.localizedDescription ?? fallo ?? L("estado \(escritor.status.rawValue)"))
        }
    }
}

/// Entrega los cuadros de ScreenCaptureKit (en su propia cola) al escritor.
private final class SalidaPantalla: NSObject, SCStreamOutput, SCStreamDelegate {
    let escritor: EscritorDeVideo
    /// Se llama en el hilo principal si el flujo se detiene solo.
    var alCaer: ((CausaCaida) -> Void)?
    /// Si se mira la escala con que llega el contenido (`reescalado`). Solo con un píxel por punto, que es donde se midió
    /// que el sistema informa 1 cuando no reescala; en Retina no se comprobó qué informa.
    var vigilarEscala = false
    init(_ e: EscritorDeVideo) { escritor = e }

    private let candado = NSLock()
    private var _reescalado: Double?
    private var mirados = 0
    /// La escala con que el sistema dice haber entregado el contenido, si no fue 1: entonces lo reescaló para calzarlo en el
    /// video y la grabación quedó menos nítida (ver `medidasDeCaptura`). Se mira en los primeros cuadros; nil si llegó bien.
    var reescalado: Double? { candado.lock(); defer { candado.unlock() }; return _reescalado }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of tipo: SCStreamOutputType) {
        guard tipo == .screen, CMSampleBufferIsValid(buffer),
              let infos = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let crudo = infos.first?[.status] as? Int, SCFrameStatus(rawValue: crudo) == .complete
        else { return }
        if vigilarEscala, mirados < 30 {   // solo esta cola toca `mirados`
            mirados += 1
            if let e = (infos.first?[.contentScale] as? NSNumber)?.doubleValue, abs(e - 1) > 0.0005 {
                candado.lock(); _reescalado = e; candado.unlock()
            }
        }
        escritor.agregar(buffer)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        let causa = CausaCaida.sistema(error.localizedDescription)
        DispatchQueue.main.async { [weak self] in self?.alCaer?(causa) }
    }
}

/// Entrega el audio del segundo flujo de ScreenCaptureKit (apps o sistema, y micrófono) a sus escritores.
/// Los cuadros de video mínimo de ese flujo se descartan en su propia cola.
private final class SalidaAudio: NSObject, SCStreamOutput, SCStreamDelegate {
    let apps: EscritorDeAudio?
    private let candado = NSLock()
    /// Escritor vigente del micrófono, con `candado`. Nil mientras se rota el escritor (los buffers se descartan).
    private var _microfono: EscritorDeAudio?
    private var _corte = CorteDeBuffers()
    private var _caida: String?
    private var registros: [String: RegistroPista] = [:]
    /// Pico del micrófono (t del reloj del sistema, dBFS) como mucho 15 veces por segundo. Se llama en la cola de audio.
    private let alPico: ((Double, Double) -> Void)?
    /// Solo la usa la cola de audio, donde llegan todos los buffers del micrófono.
    private var agrupador = AgrupadorDePicos()
    /// Lo que se anota de cada pista no cuenta la pausa y va en tiempo corrido: el registro de la grabación no la delata.
    private let reloj: RelojPausa?
    init(apps: EscritorDeAudio?, microfono: EscritorDeAudio?, reloj: RelojPausa? = nil, alPico: ((Double, Double) -> Void)? = nil) {
        self.apps = apps; self._microfono = microfono; self.reloj = reloj; self.alPico = alPico
    }

    /// Deja de entregar buffers del micrófono y devuelve el escritor que los recibía. Un buffer que ya iba hacia él
    /// lo ignora el escritor mismo al terminar (`EscritorDeAudio.agregar` mira `terminado` con su candado).
    func detenerMicrofono() -> EscritorDeAudio? {
        candado.lock(); defer { candado.unlock() }
        let anterior = _microfono
        _microfono = nil
        return anterior
    }

    /// Reanuda la entrega del micrófono, ahora al escritor nuevo. Los buffers con PTS anterior a `corte` (reloj de la
    /// máquina, el instante en que volvió `updateConfiguration`) se descartan: son del micrófono anterior.
    func reanudarMicrofono(en escritor: EscritorDeAudio, corte: Double) {
        candado.lock(); defer { candado.unlock() }
        _microfono = escritor
        _corte.corte = corte
    }

    /// Buffers del micrófono descartados por el corte.
    var descartadosPorCorte: Int { candado.lock(); defer { candado.unlock() }; return _corte.descartados }

    /// El escritor al que va este buffer, o nil si no debe escribirse (rotando o anterior al corte). Una sola lectura bajo candado.
    private func destinoMicrofono(_ b: CMSampleBuffer) -> EscritorDeAudio? {
        candado.lock(); defer { candado.unlock() }
        guard let e = _microfono else { return nil }
        let pts = CMSampleBufferGetPresentationTimeStamp(b)
        guard pts.isValid, _corte.deja(pasar: pts.seconds) else { return nil }
        return e
    }

    /// Lo visto de una pista ("apps" o "microfono"): formatos y huecos entre buffers.
    func registro(de pista: String) -> RegistroPista? {
        candado.lock(); defer { candado.unlock() }
        return registros[pista]
    }

    private func anotar(_ pista: String, _ b: CMSampleBuffer) {
        guard CMSampleBufferIsValid(b), let formato = CMSampleBufferGetFormatDescription(b),
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(formato)?.pointee else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(b), duracion = CMSampleBufferGetDuration(b)
        guard pts.isValid else { return }
        candado.lock(); defer { candado.unlock() }
        registros[pista, default: RegistroPista()].buffer(
            pts: pts.seconds, duracion: duracion.isValid ? duracion.seconds : 0,
            hz: asbd.mSampleRate, canales: Int(asbd.mChannelsPerFrame), reloj: reloj)
    }

    private func medir(_ b: CMSampleBuffer) {
        guard let alPico, CMSampleBufferIsValid(b), let pico = picoDBFS(b) else { return }
        let t = CACurrentMediaTime()
        if let (t, maximo) = agrupador.agregar(pico: pico, t: t) { alPico(t, maximo) }
    }

    /// El aviso de caída, si el flujo se detuvo solo.
    var caida: String? { candado.lock(); defer { candado.unlock() }; return _caida }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of tipo: SCStreamOutputType) {
        switch tipo {
        case .audio:
            apps?.agregar(buffer)
            anotar("apps", buffer)
        case .microphone:
            destinoMicrofono(buffer)?.agregar(buffer)
            anotar("microfono", buffer)
            medir(buffer)
        default: break    // .screen: se descarta
        }
    }

    /// Nunca detiene la grabación de pantalla: solo anota (una vez) que el audio se cortó.
    func stream(_ stream: SCStream, didStopWithError error: Error) {
        candado.lock(); defer { candado.unlock() }
        if _caida == nil { _caida = L("El audio dejó de grabarse: \(error.localizedDescription).") }
    }
}

/// Entrega los cuadros de la cámara (en su propia cola) al escritor.
private final class SalidaCamara: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let escritor: EscritorDeVideo
    init(_ e: EscritorDeVideo) { escritor = e }
    func captureOutput(_ salida: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from conexion: AVCaptureConnection) {
        escritor.agregar(buffer)
    }
}

/// Fallos de los escritores del micrófono: se anotan en la cola de audio y se avisan en el hilo principal.
private final class CajaFallos: @unchecked Sendable {
    private let candado = NSLock()
    private var _motivos: [String] = []
    var destino: (() -> Void)?                // solo se lee y se escribe en el hilo principal
    var motivos: [String] { candado.lock(); defer { candado.unlock() }; return _motivos }
    func anotar(_ motivo: String) {
        candado.lock(); _motivos.append(motivo); candado.unlock()
        DispatchQueue.main.async { [self] in destino?() }
    }
}

/// Lleva el pico de la cola de audio al hilo principal: `destino` solo se lee y se escribe allí.
private final class CajaPico: @unchecked Sendable {
    var destino: ((Double, Double) -> Void)?
}

enum FuenteCaptura {
    case pantalla(CGDirectDisplayID)
    case zona(CGRect, pantalla: CGDirectDisplayID)    // zona global de macOS, puntos
    case ventana(SCContentFilter)                     // el que entrega el selector del sistema
}

struct OpcionesCaptura {
    var fuente: FuenteCaptura
    var audio = AudioApps.ninguno
    var microfono = Dispositivo.ninguno
    var camara = Dispositivo.ninguno
    var fps = 60                                      // minimumFrameInterval 1/fps; la regla de duración usa 1/fps
    var ocultarIconos = true                          // solo pantalla y zona: el video sale sin los íconos del escritorio
}

struct ResultadoCaptura { var eventos: Eventos?; var avisos: [Aviso]; var cuadros: Int; var descartados: Int }

/// Zona y pantalla en coordenadas globales de macOS (origen abajo a la izquierda). Recorta la zona a la pantalla.
/// `fuente` queda en puntos locales de la pantalla con origen arriba a la izquierda (lo que pide `sourceRect`);
/// `ancho` y `alto` en píxeles, redondeados hacia abajo a pares. nil si lo recortado mide menos de 64 puntos por lado.
///
/// `fuente` empieza en un píxel entero y mide justo `ancho` × `alto` píxeles. Si midiera un píxel más (una zona de lado
/// impar en una pantalla sin Retina) o empezara entre dos píxeles, ScreenCaptureKit la reescalaría para calzarla en el
/// video y toda la grabación quedaría blanda (ver `medidasDeCaptura`).
func geometriaZona(_ zona: CGRect, pantalla: CGRect, escala: Double) -> (fuente: CGRect, ancho: Int, alto: Int)? {
    let r = zona.standardized.intersection(pantalla.standardized)
    guard !r.isNull, r.width >= 64, r.height >= 64, escala > 0 else { return nil }
    // El margen mínimo es para las restas con decimales: 449,99999999999994 son 450 píxeles.
    func par(_ v: Double) -> Int { Int((v + 1e-6).rounded(.down)) & ~1 }
    let x = (Double(r.minX - pantalla.minX) * escala).rounded() / escala
    let y = (Double(pantalla.maxY - r.maxY) * escala).rounded() / escala
    // Al llevar el origen al píxel la zona puede correrse medio píxel: no se sale de la pantalla.
    let ancho = min(par(Double(r.width) * escala), par((Double(pantalla.width) - x) * escala))
    let alto = min(par(Double(r.height) * escala), par((Double(pantalla.height) - y) * escala))
    guard ancho > 0, alto > 0 else { return nil }
    return (CGRect(x: x, y: y, width: Double(ancho) / escala, height: Double(alto) / escala), ancho, alto)
}

/// Las medidas del video para grabar un contenido de `puntos` (una ventana o una pantalla entera) a `escala` píxeles por
/// punto: pares, redondeadas hacia abajo, porque el video las necesita pares.
///
/// Si el contenido no mide justo eso, `recorte` es la parte que se graba, en puntos y desde su esquina de arriba a la
/// izquierda. Sin ese recorte ScreenCaptureKit reescala el contenido entero para calzarlo (una ventana de 1553 × 971 en un
/// video de 1552 × 970 llega al 99,9 %): cada píxel se mezcla con su vecino y todo el video queda blando. Pasa con las
/// ventanas de lado impar en pantallas sin Retina; con Retina los píxeles siempre son pares. Con el recorte se pierde, a
/// lo más, una fila y una columna de píxeles en el borde.
///
/// Si la ventana se agranda mientras se graba, con el recorte el video sigue mostrando la misma parte, píxel por píxel;
/// sin él, el sistema achica la ventana entera para que quepa (medido con `--medir-captura`).
func medidasDeCaptura(puntos: CGSize, escala: Double) -> (ancho: Int, alto: Int, recorte: CGRect?) {
    func par(_ v: Double) -> Int { Int((v + 1e-6).rounded(.down)) & ~1 }
    let pw = Double(puntos.width) * escala, ph = Double(puntos.height) * escala
    let ancho = par(pw), alto = par(ph)
    guard ancho > 0, alto > 0, escala > 0 else { return (max(ancho, 0), max(alto, 0), nil) }
    let justo = abs(Double(ancho) - pw) < 0.001 && abs(Double(alto) - ph) < 0.001
    return (ancho, alto, justo ? nil : CGRect(x: 0, y: 0, width: Double(ancho) / escala, height: Double(alto) / escala))
}

/// `.ninguno` da nil; `.predeterminado` da el predeterminado; `.id(x)` da x si está entre los disponibles.
func elegirDispositivo(_ d: Dispositivo, disponibles: [String], predeterminado: String?) -> String? {
    switch d {
    case .ninguno: return nil
    case .predeterminado: return predeterminado
    case .id(let x): return disponibles.contains(x) ? x : nil
    }
}

/// Evalúa el espacio libre (bytes): error si quedan menos de 2 GB, aviso si menos de 5 GB.
func evaluarEspacio(bytesLibres: Int64) -> (error: ErrorCaptura?, aviso: Aviso?) {
    let gb = Double(bytesLibres) / 1_000_000_000
    let texto = String(format: "%.1f", locale: Locale(identifier: Idioma.ingles ? "en" : "es"), gb)
    if gb < 2 { return (ErrorCaptura.sinEspacio(texto), nil) }
    if gb < 5 { return (nil, .tecnico(L("Queda poco espacio en el disco (\(texto) GB): la grabación podría cortarse."))) }
    return (nil, nil)
}

/// Graba la pantalla (completa, una zona o una ventana) sin cursor (`pantalla.mov`), la cámara (`camara.mov`) y el mouse.
extension Captura {
    /// Tasas de los escritores, en bits por segundo.
    static let tasaPantalla = 30_000_000, tasaCamara = 6_000_000, tasaMicrofono = 128_000, tasaApps = 192_000
}

final class Captura {
    private let carpeta: URL
    private let opciones: OpcionesCaptura
    /// Cosas que el usuario debe saber (cámara negada, poco espacio, etc.). Se llena en `empezar`/`parar`.
    private(set) var avisos: [Aviso] = []
    /// Se llama en el hilo principal si el flujo de pantalla se detiene solo.
    var alCaerse: ((CausaCaida) -> Void)?
    /// Hay un micrófono en la grabación (el flujo de audio arrancó con él) y cómo se llama. Valen desde que `empezar` termina.
    private(set) var grabaMicrofono = false
    var nombreMicrofono: String? { datosMicrofono.nombre }
    var idMicrofono: String? { datosMicrofono.id }
    private let datosMicrofono = DatosDeMicrofono()
    /// (t del reloj del sistema, pico en dBFS) del micrófono, en el hilo principal, como mucho 15 por segundo:
    /// el máximo de cada intervalo.
    var alPicoMicrofono: ((Double, Double) -> Void)? {
        get { cajaPico.destino }
        set { cajaPico.destino = newValue }
    }
    private let cajaPico = CajaPico()
    /// Se llama en el hilo principal la primera vez que la cámara se pierde a mitad de la grabación.
    /// Además deja `.falta(cámara, seCayo)` en `avisos` al parar.
    var alPerderCamara: (() -> Void)?
    /// Se llama en el hilo principal, una sola vez por escritor, cuando un archivo del micrófono (`microfono.mov` o un
    /// segmento) deja de poder guardarse. Además deja la línea técnica en `avisos` al parar.
    var alFallarMicrofono: (() -> Void)? {
        get { cajaFallos.destino }
        set { cajaFallos.destino = newValue }
    }
    private let cajaFallos = CajaFallos()
    /// El reloj de las pausas: lo comparten todos los escritores y el registro del mouse.
    let reloj = RelojPausa()
    private var contadorMarcadores = ContadorMarcadores()
    /// Cambiar de micrófono sin parar: cada micrófono nuevo se escribe en su propio archivo (`microfono-2.mov`, ...).
    static let puedeCambiarMicrofono = true

    private var registro: RegistroMouse?
    /// `eventos.diario` en la carpeta de la grabación. Lo borra quien escribe `eventos.json` (ver `borrarDiario(en:)`).
    private var diario: DiarioEventos?
    private var flujo: SCStream?
    /// Mientras se graba con los íconos ocultos, vigila las ventanas del Finder (ver `vigilarFinder`).
    private var vigilante: Task<Void, Never>?
    private var salidaPantalla: SalidaPantalla?
    private var escritorPantalla: EscritorDeVideo?
    private var sesionCamara: AVCaptureSession?
    private var salidaCamara: SalidaCamara?
    private var escritorCamara: EscritorDeVideo?
    private var flujoAudio: SCStream?
    private var salidaAudio: SalidaAudio?
    private var configAudio: SCStreamConfiguration?
    private var observadoresCamara: [NSObjectProtocol] = []
    private var camaraPerdida = false          // con `candadoCaida`
    private var escritorApps: EscritorDeAudio?
    private var escritorMicrofono: EscritorDeAudio?
    /// Quién rota el micrófono y si ya se pidió parar (con candado propio).
    private let turnoRotacion = TurnoDeRotacion()
    /// Segmentos del micrófono después del primero, en orden: (archivo, escritor). La rotación (la única que
    /// existe a la vez, por `turnoRotacion`) los escribe antes de `terminar()`; `parar` los lee solo después de
    /// `pedirCierre()` y de ver `rotando == false`. Nunca se tocan desde la cola de audio.
    private var segmentosMicrofono: [(archivo: String, escritor: EscritorDeAudio)] = []
    private let colaAudio = DispatchQueue(label: "grabadora.audio", qos: .userInteractive)
    private let colaDescarte = DispatchQueue(label: "grabadora.audio.descarte", qos: .background)
    private let colaPantalla = DispatchQueue(label: "grabadora.pantalla", qos: .userInteractive)
    private let colaCamara = DispatchQueue(label: "grabadora.camara", qos: .userInteractive)
    private let candadoCaida = NSLock()
    private var seCayo = false

    init(carpeta: URL, opciones: OpcionesCaptura) { self.carpeta = carpeta; self.opciones = opciones }

    /// Cuadros escritos de la pantalla (para el resumen).
    var cuadrosPantalla: Int { escritorPantalla?.estado.cuadros ?? 0 }
    var cuadrosDescartados: Int { escritorPantalla?.estado.descartados ?? 0 }

    /// Lo que hace falta para armar el flujo según la fuente.
    private struct Plan {
        var filtro: SCContentFilter
        var ancho: Int, alto: Int
        var escala: Double
        var recorte: CGRect?
        var marcoInicial: CGRect
        var seguirMarco: (() -> CGRect?)?
        var fuente: String
        /// La pantalla grabada, si los íconos del escritorio van ocultos (pantalla o zona).
        var pantallaSinIconos: CGDirectDisplayID?
        var ventanasFinder: [UInt32] = []
        /// Modo Ventana: la forma de sus esquinas redondeadas, medida en una foto al empezar.
        var esquinaVentana: EsquinaVentana? = nil
    }

    func empezar() async throws {
        if let libres = Self.bytesLibres(en: carpeta) {
            let v = evaluarEspacio(bytesLibres: libres)
            if let e = v.error { throw e }
            if let a = v.aviso { avisos.append(a) }
        }
        let plan = try await armarPlan()

        let config = SCStreamConfiguration()
        config.width = plan.ancho
        config.height = plan.alto
        if let r = plan.recorte { config.sourceRect = r }
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(opciones.fps))
        config.showsCursor = false
        config.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        config.queueDepth = 8

        let diario: DiarioEventos
        do { diario = try DiarioEventos(url: carpeta.appendingPathComponent(Self.nombreDiario)) }
        catch { throw ErrorCaptura.diario(error.localizedDescription) }
        self.diario = diario

        let escritor = EscritorDeVideo(url: carpeta.appendingPathComponent("pantalla.mov"), codec: .hevc, bitrate: Captura.tasaPantalla,
                                       reloj: reloj, retener: true)
        let salida = SalidaPantalla(escritor)
        salida.vigilarEscala = plan.escala < 1.5
        salida.alCaer = { [weak self] causa in
            guard let self else { return }
            self.candadoCaida.lock(); self.seCayo = true; self.candadoCaida.unlock()
            self.alCaerse?(causa)
        }
        let flujo = SCStream(filter: plan.filtro, configuration: config, delegate: salida)
        do { try flujo.addStreamOutput(salida, type: .screen, sampleHandlerQueue: colaPantalla) }
        catch { diario.cerrar(); throw Self.traducir(error) }
        escritorPantalla = escritor; salidaPantalla = salida; self.flujo = flujo
        let ancho0 = plan.ancho, alto0 = plan.alto, escala0 = plan.escala, fuente0 = plan.fuente
        let esquina0 = plan.esquinaVentana
        escritor.alPrimerCuadro = { pts, w, h in
            diario.anotar(.inicio(InicioDiario(pantallaInicio: pts, anchoPixeles: w > 0 ? w : ancho0,
                                               altoPixeles: h > 0 ? h : alto0, escala: escala0, fuente: fuente0,
                                               esquinaVentana: esquina0)))
        }

        if opciones.camara != .ninguno { await prepararCamara() }

        // AppKit (NSCursor, monitores globales de eventos) va en el hilo principal.
        let reloj = self.reloj
        let reg = await MainActor.run { () -> RegistroMouse in
            let r = RegistroMouse(marcoInicial: plan.marcoInicial, seguirMarco: plan.seguirMarco, diario: diario, reloj: reloj)
            r.empezar()
            return r
        }
        registro = reg
        sesionCamara.map { s in colaCamara.async { s.startRunning() } }
        // El audio arranca antes que la pantalla y se detiene después; si falla, la pantalla se graba igual.
        await iniciarAudio(plan: plan, diario: diario)
        do { try await flujo.startCapture() }
        catch {
            // Si falla el flujo no queda nada corriendo: ni el mouse, ni la cámara, ni el audio.
            await MainActor.run { reg.parar() }
            await detenerCamara()
            _ = await detenerAudio()
            await cerrarAudio(borrar: true)
            diario.cerrar()
            registro = nil
            throw Self.traducir(error)
        }
        if let id = plan.pantallaSinIconos { vigilarFinder(flujo: flujo, pantalla: id, propias: Self.appsPropias, conocidas: plan.ventanasFinder) }
    }

    /// Pausa la grabación en `t` (reloj del sistema): desde ahí nada se guarda. Falso si ya estaba en pausa.
    func pausar(en t: Double) -> Bool { reloj.pausar(en: t) }

    /// Reanuda en `t` y devuelve el empalme (tiempo corrido), o nil si no estaba en pausa. La pantalla escribe en el
    /// empalme el último cuadro de la pausa (si la pantalla sigue quieta no llega otro) y el diario anota el empalme.
    func reanudar(en t: Double) -> Double? {
        guard let e = reloj.reanudar(en: t) else { return nil }
        escritorPantalla?.reanudar(empalme: e)
        diario?.anotar(.empalme(e))
        return e
    }

    /// Marca un momento en `t` (reloj del sistema). Nil si se pulsó en una pausa: ahí no queda nada. El marcador va al
    /// diario en tiempo corrido; uno puesto justo al reanudar queda en el empalme.
    func marcar(en t: Double) -> Marcador? {
        guard let m = contadorMarcadores.marcar(en: t, reloj: reloj) else { return nil }
        diario?.anotar(.marcador(m))
        return m
    }

    /// `horaDeParada`: `CACurrentMediaTime()` en el instante en que se pidió parar (antes de detener nada). Si se para
    /// en pausa, la grabación termina donde empezó la pausa.
    /// No lanza: cada pieza se termina por separado y lo que falle queda en `avisos`.
    func parar(horaDeParada: Double) async -> ResultadoCaptura {
        let parada = reloj.limitado(horaDeParada)       // en tiempo corrido, como los cuadros
        vigilante?.cancel(); vigilante = nil
        turnoRotacion.pedirCierre()                              // desde aquí no nace ningún segmento nuevo
        while turnoRotacion.rotando { try? await Task.sleep(nanoseconds: 20_000_000) }   // una rotación en curso termina antes de cerrar
        if let flujo {
            do { try await flujo.stopCapture() }
            catch {
                let caido = estaCaido()
                if !caido { avisos.append(.tecnico(L("Al parar la pantalla: \(error.localizedDescription)"))) }
            }
        }
        // El audio se detiene después de la pantalla (así cubre hasta el final del video).
        if let e = await detenerAudio() { avisos.append(.tecnico(L("Al parar el audio: \(e)"))) }
        if let e = salidaPantalla?.reescalado {
            let texto = String(format: "%.4f", locale: Locale(identifier: Idioma.ingles ? "en" : "es"), e)
            avisos.append(.tecnico(L("El sistema entregó la imagen de la pantalla reescalada (\(texto)): el video puede verse menos nítido.")))
        }
        // El mouse se detiene DESPUÉS de la pantalla para que sus muestras cubran hasta `horaDeParada`.
        await MainActor.run { registro?.parar() }
        await detenerCamara()
        if camaraPerdidaEnCurso() { avisos.append(.falta(Falta(pieza: .camara, motivo: .seCayo))) }

        var eventos: Eventos?
        if let escritorPantalla, let primero = escritorPantalla.estado.primerPTS, let ultimo = escritorPantalla.estado.ultimoPTS {
            // Regla del controlador: ScreenCaptureKit no envía cuadros si la pantalla está quieta y el exportador
            // mantiene el último, así que la duración llega hasta la hora de parada y no se trunca al último cuadro.
            var duracion = max(ultimo + 1.0 / Double(opciones.fps), parada) - primero
            var videoCerrado = true
            do { try await escritorPantalla.terminar(fin: primero + duracion) }
            catch {
                videoCerrado = false
                avisos.append(.tecnico(L("La pantalla no quedó bien guardada: \(error.localizedDescription)")))
                // El video puede quedar más corto que la regla: se usa lo que de verdad tiene el archivo.
                let enDisco = await Self.duracionDeVideo(carpeta.appendingPathComponent("pantalla.mov"))
                if let d = Self.duracionTrasFalloDePantalla(regla: duracion, archivo: enDisco) { duracion = d; videoCerrado = true }
                else { avisos.append(.tecnico(L("No se pudo cerrar el video de la pantalla: \(error.localizedDescription)."))) }
            }
            var camaraOk = true
            if let c = escritorCamara {
                do { try await c.terminar() }
                catch {
                    camaraOk = false
                    if !camaraPerdidaEnCurso() { avisos.append(.falta(Falta(pieza: .camara, motivo: .noSeGuardo))) }
                    avisos.append(.tecnico(L("La cámara no quedó grabada: \(error.localizedDescription)")))
                    try? FileManager.default.removeItem(at: carpeta.appendingPathComponent("camara.mov"))
                }
            }
            let audioOk = await cerrarAudio(borrar: false)
            diario?.cerrar()
            if let f = diario?.falloEscritura {
                avisos.append(.tecnico(L("No pude guardar parte de los datos del mouse: \(f)")))
            }
            if videoCerrado { do {
                let texto = try String(contentsOf: carpeta.appendingPathComponent(Self.nombreDiario), encoding: .utf8)
                var e = try armarEventos(diario: texto, duracion: duracion)
                if !camaraOk { e.camaraInicio = nil }   // solo si la cámara quedó bien grabada
                if !audioOk.apps { e.appsInicio = nil }
                if !audioOk.microfono { e.microfonoInicio = nil }
                eventos = e
            } catch {
                avisos.append(.tecnico(L("No pude armar los eventos (el diario se conserva): \(error.localizedDescription)")))
            } }
        } else {
            // Sin cuadros no hay video; igual se cierra todo lo demás.
            if let c = escritorCamara {
                do { try await c.terminar() } catch { }
                try? FileManager.default.removeItem(at: carpeta.appendingPathComponent("camara.mov"))
            }
            await cerrarAudio(borrar: true)
            diario?.cerrar()
            avisos.append(.tecnico(ErrorCaptura.sinCuadros.errorDescription ?? L("No llegó ningún cuadro de la pantalla.")))
        }
        let e = escritorPantalla?.estado
        return ResultadoCaptura(eventos: eventos, avisos: avisos, cuadros: e?.cuadros ?? 0, descartados: e?.descartados ?? 0)
    }

    static let nombreDiario = "eventos.diario"

    /// Duración a usar cuando el escritor de la pantalla falló al cerrar: la menor entre la regla y la del archivo.
    /// nil si el archivo no se pudo leer o no dura nada (la grabación no se guarda y el diario se conserva).
    static func duracionTrasFalloDePantalla(regla: Double, archivo: Double?) -> Double? {
        guard let archivo, archivo.isFinite, archivo > 0 else { return nil }
        return min(regla, archivo)
    }

    private static func duracionDeVideo(_ url: URL) async -> Double? {
        guard let d = try? await AVURLAsset(url: url).load(.duration).seconds else { return nil }
        return d
    }

    /// Borra el diario. Lo llama quien escribe `eventos.json` (Principal) cuando esa escritura salió bien;
    /// si algo falla, el diario queda para poder recuperar los eventos.
    static func borrarDiario(en carpeta: URL) {
        try? FileManager.default.removeItem(at: carpeta.appendingPathComponent(nombreDiario))
    }

    // MARK: Fuentes

    /// El filtro de una pantalla entera: sin las apps propias y, si se pide, sin los íconos del escritorio.
    private static func filtroPantalla(_ contenido: SCShareableContent, pantalla: SCDisplay, propias: Set<String>,
                                       ocultarIconos: Bool) -> SCContentFilter {
        let plan = planFiltro(ocultarIconos ? ventanasVistas(contenido) : [], propias: Array(propias), ocultarIconos: ocultarIconos)
        let apps = contenido.applications.filter { plan.excluirApps.contains($0.bundleIdentifier) }
        let ventanas = contenido.windows.filter { plan.exceptoVentanas.contains($0.windowID) }
        return SCContentFilter(display: pantalla, excludingApplications: apps, exceptingWindows: ventanas)
    }

    private static func ventanasVistas(_ contenido: SCShareableContent) -> [VentanaVista] {
        contenido.windows.map { VentanaVista(id: $0.windowID, bundle: $0.owningApplication?.bundleIdentifier, capa: $0.windowLayer) }
    }

    /// Las ventanas que hay ahora en pantalla (sin pedir permisos), con la app dueña de cada una.
    private static func ventanasEnPantalla() -> [VentanaVista] {
        guard let lista = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return [] }
        var bundles: [pid_t: String?] = [:]
        return lista.compactMap { w in
            guard let id = w[kCGWindowNumber as String] as? UInt32, let capa = w[kCGWindowLayer as String] as? Int,
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t else { return nil }
            if bundles[pid] == nil { bundles[pid] = .some(NSRunningApplication(processIdentifier: pid)?.bundleIdentifier) }
            return VentanaVista(id: id, bundle: bundles[pid] ?? nil, capa: capa)
        }
    }

    /// Cada `Escritorio.intervaloVigia` mira las ventanas normales del Finder. Si cambian (se abrió o cerró una), arma el
    /// filtro de nuevo y se lo da al flujo: una ventana del Finder abierta durante la grabación sale en el video.
    private func vigilarFinder(flujo: SCStream, pantalla id: CGDirectDisplayID, propias: Set<String>, conocidas: [UInt32]) {
        vigilante = Task.detached {
            var vistas = conocidas
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(Escritorio.intervaloVigia * 1_000_000_000))
                let ahora = ventanasNormalesDelFinder(Self.ventanasEnPantalla())
                guard ahora != vistas, !Task.isCancelled else { continue }
                guard let contenido = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false),
                      let pantalla = contenido.displays.first(where: { $0.displayID == id }) else { continue }
                let filtro = Self.filtroPantalla(contenido, pantalla: pantalla, propias: propias, ocultarIconos: true)
                if (try? await flujo.updateContentFilter(filtro)) != nil { vistas = ahora }
            }
        }
    }

    private static var appsPropias: Set<String> {
        ["com.apple.notificationcenterui", Bundle.main.bundleIdentifier].compactMap { $0 }.reduce(into: []) { $0.insert($1) }
    }

    private func armarPlan() async throws -> Plan {
        let propias = Self.appsPropias
        switch opciones.fuente {
        case .pantalla(let id), .zona(_, let id):
            let contenido: SCShareableContent
            // Con onScreenWindowsOnly: false la lista de apps incluye al Centro de notificaciones aunque no muestre nada ahora.
            do { contenido = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) }
            catch { throw Self.traducir(error) }
            guard let pantalla = contenido.displays.first(where: { $0.displayID == id }) else { throw ErrorCaptura.sinPantalla }
            let ocultar = opciones.ocultarIconos
            let filtro = Self.filtroPantalla(contenido, pantalla: pantalla, propias: propias, ocultarIconos: ocultar)
            let vistas = ocultar ? Self.ventanasVistas(contenido) : []
            let info = SCShareableContent.info(for: filtro)
            let escala = Double(info.pointPixelScale)
            let marcoPantalla = await MainActor.run { Self.marcoGlobal(de: id) }
            if case .zona(let zona, _) = opciones.fuente {
                guard let mp = marcoPantalla,
                      let g = geometriaZona(zona, pantalla: mp, escala: escala) else {
                    throw ErrorCaptura.zonaInvalida
                }
                // El marco del mouse es la zona recortada, en coordenadas globales de macOS.
                let marco = CGRect(x: mp.minX + g.fuente.minX, y: mp.maxY - g.fuente.maxY,
                                   width: g.fuente.width, height: g.fuente.height)
                return Plan(filtro: filtro, ancho: g.ancho, alto: g.alto, escala: escala, recorte: g.fuente,
                            marcoInicial: marco, seguirMarco: nil, fuente: "zona",
                            pantallaSinIconos: ocultar ? id : nil, ventanasFinder: ventanasNormalesDelFinder(vistas))
            }
            let m = medidasDeCaptura(puntos: info.contentRect.size, escala: escala)
            return Plan(filtro: filtro, ancho: m.ancho, alto: m.alto, escala: escala, recorte: m.recorte,
                        marcoInicial: marcoPantalla ?? CGRect(origin: .zero, size: info.contentRect.size),
                        seguirMarco: nil, fuente: "pantalla",
                        pantallaSinIconos: ocultar ? id : nil, ventanasFinder: ventanasNormalesDelFinder(vistas))
        case .ventana(let filtro):
            let escala = Double(filtro.pointPixelScale)
            let tam = filtro.contentRect.size
            let m = medidasDeCaptura(puntos: tam, escala: escala)
            let ancho = m.ancho, alto = m.alto
            guard ancho > 0, alto > 0 else { throw ErrorCaptura.ventanaInvalida }
            let ventana = filtro.includedWindows.first
            var texto = "ventana"
            if let v = ventana {
                let app = v.owningApplication?.applicationName ?? ""
                let titulo = v.title ?? ""
                if !app.isEmpty || !titulo.isEmpty { texto = "ventana: \(app) - \(titulo)" }
            }
            let id = ventana?.windowID
            let seguir: (() -> CGRect?)? = id.map { id in { Self.marcoVentana(id) } }
            let marco = id.flatMap { Self.marcoVentana($0) } ?? CGRect(origin: .zero, size: tam)
            let esquina = await Self.medirEsquina(filtro: filtro, ancho: ancho, alto: alto, recorte: m.recorte)
            return Plan(filtro: filtro, ancho: ancho, alto: alto, escala: escala, recorte: m.recorte,
                        marcoInicial: marco, seguirMarco: seguir, fuente: texto, esquinaVentana: esquina)
        }
    }

    private func estaCaido() -> Bool { candadoCaida.lock(); defer { candadoCaida.unlock() }; return seCayo }

    /// Una foto de la ventana con canal alfa, del mismo tamaño que los cuadros, para medir sus esquinas redondeadas
    /// (ver `EsquinaVentana`). nil si no se pudo: la grabación sigue igual, con las esquinas como lleguen.
    private static func medirEsquina(filtro: SCContentFilter, ancho: Int, alto: Int, recorte: CGRect?) async -> EsquinaVentana? {
        let config = SCStreamConfiguration()
        config.width = ancho
        config.height = alto
        if let r = recorte { config.sourceRect = r }
        config.showsCursor = false
        guard let foto = try? await SCScreenshotManager.captureImage(contentFilter: filtro, configuration: config)
        else { return nil }
        return medirEsquinaVentana(foto: foto)
    }

    /// Marco de una ventana en coordenadas globales de macOS, o nil si ya no existe. Se llama desde la cola del
    /// registro del mouse: solo usa CoreGraphics (seguro fuera del hilo principal). Las coordenadas de CG son
    /// relativas a la pantalla principal (`CGMainDisplayID`, la misma que `NSScreen.screens[0]`).
    private static func marcoVentana(_ id: CGWindowID) -> CGRect? {
        guard let lista = CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]],
              let info = lista.first(where: { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == id }),
              let d = info[kCGWindowBounds as String] as? NSDictionary,
              let r = CGRect(dictionaryRepresentation: d as CFDictionary) else { return nil }
        return Coordenadas.cocoaDesdeCG(r, altoPrincipal: Double(CGDisplayBounds(CGMainDisplayID()).height))
    }

    /// Espacio libre del volumen de `url`. Lee disco: no va en el hilo principal.
    static func bytesLibres(en url: URL) -> Int64? {
        let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return v?.volumeAvailableCapacityForImportantUsage
    }

    // MARK: Cámara (opcional: si falla, se sigue sin ella y queda anotado)

    private func detenerCamara() async {
        guard let s = sesionCamara else { return }
        await withCheckedContinuation { c in colaCamara.async { s.stopRunning(); c.resume() } }
        observadoresCamara.forEach { NotificationCenter.default.removeObserver($0) }
        observadoresCamara = []
    }

    private func camaraPerdidaEnCurso() -> Bool { candadoCaida.lock(); defer { candadoCaida.unlock() }; return camaraPerdida }

    /// La cámara se perdió si el sistema avisa que se desconectó o si la sesión falla en marcha.
    private func observarCamara(_ dispositivo: AVCaptureDevice, _ sesion: AVCaptureSession) {
        let centro = NotificationCenter.default
        let perdio: (Notification) -> Void = { [weak self] _ in self?.perdioCamara() }
        observadoresCamara = [
            centro.addObserver(forName: AVCaptureDevice.wasDisconnectedNotification, object: dispositivo, queue: nil, using: perdio),
            centro.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: sesion, queue: nil, using: perdio)]
    }

    private func perdioCamara() {
        candadoCaida.lock()
        let primera = !camaraPerdida
        camaraPerdida = true
        candadoCaida.unlock()
        guard primera else { return }
        DispatchQueue.main.async { [weak self] in self?.alPerderCamara?() }
    }

    private func prepararCamara() async {
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            avisos.append(.falta(Falta(pieza: .camara, motivo: .sinPermiso)))
            return
        }
        let descubiertos = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
            mediaType: .video, position: .unspecified).devices
        let predeterminado = AVCaptureDevice.default(for: .video)?.uniqueID
        guard let idElegido = elegirDispositivo(opciones.camara, disponibles: descubiertos.map { $0.uniqueID },
                                                predeterminado: predeterminado) else {
            avisos.append(.falta(Falta(pieza: .camara, motivo: .noConectada)))
            return
        }
        guard let dispositivo = descubiertos.first(where: { $0.uniqueID == idElegido }) ?? AVCaptureDevice(uniqueID: idElegido),
              let entrada = try? AVCaptureDeviceInput(device: dispositivo) else {
            avisos.append(.falta(Falta(pieza: .camara, motivo: .noSeAbrio)))
            return
        }
        let sesion = AVCaptureSession()
        sesion.beginConfiguration()
        if sesion.canSetSessionPreset(.hd1280x720) { sesion.sessionPreset = .hd1280x720 }
        else { avisos.append(.tecnico(L("La cámara no admite 1280x720; se usa el preset \"\(sesion.sessionPreset.rawValue)\"."))) }
        let datos = AVCaptureVideoDataOutput()
        datos.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
        datos.alwaysDiscardsLateVideoFrames = false
        guard sesion.canAddInput(entrada), sesion.canAddOutput(datos) else {
            sesion.commitConfiguration()
            avisos.append(.falta(Falta(pieza: .camara, motivo: .noSeAbrio)))
            return
        }
        sesion.addInput(entrada); sesion.addOutput(datos)
        sesion.commitConfiguration()
        // Los tiempos de la cámara van al reloj del sistema (el de la pantalla, el mouse y las pausas) si la sesión
        // tiene reloj propio.
        let aHost: (CMTime) -> Double = { pts in
            guard let reloj = sesion.synchronizationClock else { return pts.seconds }
            let t = CMSyncConvertTime(pts, from: reloj, to: CMClockGetHostTimeClock())
            return t.isValid ? t.seconds : pts.seconds
        }
        let escritor = EscritorDeVideo(url: carpeta.appendingPathComponent("camara.mov"), codec: .h264, bitrate: Captura.tasaCamara,
                                       reloj: reloj, aHost: aHost)
        let salida = SalidaCamara(escritor)
        datos.setSampleBufferDelegate(salida, queue: colaCamara)
        let diario = self.diario
        escritor.alPrimerCuadro = { pts, _, _ in
            diario?.anotar(.pista(nombre: "camara", inicio: aHost(CMTime(seconds: pts, preferredTimescale: 1_000_000_000))))
        }
        sesionCamara = sesion; salidaCamara = salida; escritorCamara = escritor
        observarCamara(dispositivo, sesion)
    }

    // MARK: Audio (opcional: si falla, se sigue sin él y queda anotado)

    private static func nombreDeApp(_ id: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return id }
        var nombre = FileManager.default.displayName(atPath: url.path)
        if nombre.hasSuffix(".app") { nombre.removeLast(4) }
        return nombre.isEmpty ? id : nombre
    }

    /// Prepara y arranca el segundo flujo (audio de apps o del sistema, y micrófono). Nunca lanza.
    private func iniciarAudio(plan: Plan, diario: DiarioEventos) async {
        var ids: [String] = []
        var sistema = false
        switch opciones.audio {
        case .ninguno: break
        case .sistema: sistema = true
        case .apps(let lista): ids = lista
        }
        let quiereApps = sistema || !ids.isEmpty
        let quiereMic = opciones.microfono != .ninguno
        guard quiereApps || quiereMic else { return }
        // Las piezas que de verdad se intentan grabar: si el flujo no arranca, todas dejan de grabarse.
        var piezas: [Pieza] = (quiereApps ? [.audioApps] : []) + (quiereMic ? [.microfono] : [])

        do {
            let contenido = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            let idPantalla: CGDirectDisplayID
            switch opciones.fuente {
            case .pantalla(let id), .zona(_, let id): idPantalla = id
            case .ventana: idPantalla = CGMainDisplayID()
            }
            guard let pantalla = contenido.displays.first(where: { $0.displayID == idPantalla }) ?? contenido.displays.first else {
                avisos += piezas.map { .falta(Falta(pieza: $0, motivo: .noSeAbrio)) }
                avisos.append(.tecnico(L("No pude grabar el audio: no encontré la pantalla. La pantalla se graba igual.")))
                return
            }

            // Audio de apps o del sistema.
            var filtroApps: [SCRunningApplication] = []
            if !ids.isEmpty {
                let r = appsParaAudio(ids, abiertas: contenido.applications.map { $0.bundleIdentifier })
                filtroApps = r.incluidas.compactMap { id in contenido.applications.first { $0.bundleIdentifier == id } }
                if !r.faltantes.isEmpty {
                    avisos.append(.falta(Falta(pieza: .audioApps, motivo: .appsCerradas(r.faltantes.map(Self.nombreDeApp)))))
                }
            }
            let conAudioApps = sistema || !filtroApps.isEmpty
            if !conAudioApps { piezas.removeAll { $0 == .audioApps } }

            // Micrófono.
            var idMic: String?
            if quiereMic {
                var estado = AVCaptureDevice.authorizationStatus(for: .audio)
                if estado == .notDetermined {
                    _ = await AVCaptureDevice.requestAccess(for: .audio)
                    estado = AVCaptureDevice.authorizationStatus(for: .audio)
                }
                if estado == .denied || estado == .restricted {
                    avisos.append(.falta(Falta(pieza: .microfono, motivo: .sinPermiso)))
                    piezas.removeAll { $0 == .microfono }
                } else {
                    let disponibles = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external],
                                                                       mediaType: .audio, position: .unspecified).devices.map { $0.uniqueID }
                    idMic = elegirDispositivo(opciones.microfono, disponibles: disponibles,
                                              predeterminado: AVCaptureDevice.default(for: .audio)?.uniqueID)
                    if idMic == nil {
                        avisos.append(.falta(Falta(pieza: .microfono, motivo: .noConectada)))
                        piezas.removeAll { $0 == .microfono }
                    }
                }
            }
            guard conAudioApps || idMic != nil else { return }

            let propias = contenido.applications.filter { $0.bundleIdentifier == Bundle.main.bundleIdentifier }
            let filtro = filtroApps.isEmpty
                ? SCContentFilter(display: pantalla, excludingApplications: propias, exceptingWindows: [])
                : SCContentFilter(display: pantalla, including: filtroApps, exceptingWindows: [])
            let config = SCStreamConfiguration()
            config.width = 64; config.height = 64
            config.minimumFrameInterval = CMTime(value: 1, timescale: 1)
            config.showsCursor = false
            config.capturesAudio = conAudioApps
            config.sampleRate = 48000
            config.channelCount = 2
            config.excludesCurrentProcessAudio = true
            if let idMic { config.captureMicrophone = true; config.microphoneCaptureDeviceID = idMic }

            let eApps = conAudioApps ? EscritorDeAudio(url: carpeta.appendingPathComponent("audio-apps.mov"), bitrate: Captura.tasaApps, reloj: reloj) : nil
            let eMic = idMic != nil ? EscritorDeAudio(url: carpeta.appendingPathComponent("microfono.mov"), bitrate: Captura.tasaMicrofono, reloj: reloj) : nil
            eApps?.alPrimerBuffer = { pts in diario.anotar(.pista(nombre: "apps", inicio: pts)) }
            eMic?.alPrimerBuffer = { pts in diario.anotar(.pista(nombre: "microfono", inicio: pts)) }
            let fallos = cajaFallos
            eMic?.alFallar = { motivo in fallos.anotar("microfono.mov: \(motivo)") }
            let caja = cajaPico
            let salida = SalidaAudio(apps: eApps, microfono: eMic, reloj: reloj) { t, pico in
                DispatchQueue.main.async { caja.destino?(t, pico) }
            }
            let flujo = SCStream(filter: filtro, configuration: config, delegate: salida)
            try flujo.addStreamOutput(salida, type: .screen, sampleHandlerQueue: colaDescarte)
            if conAudioApps { try flujo.addStreamOutput(salida, type: .audio, sampleHandlerQueue: colaAudio) }
            if idMic != nil { try flujo.addStreamOutput(salida, type: .microphone, sampleHandlerQueue: colaAudio) }
            try await flujo.startCapture()
            flujoAudio = flujo; salidaAudio = salida; escritorApps = eApps; escritorMicrofono = eMic
            configAudio = config
            if let idMic {
                grabaMicrofono = true
                datosMicrofono.poner(id: idMic, nombre: AVCaptureDevice(uniqueID: idMic)?.localizedName)
            }
        } catch {
            avisos += piezas.map { .falta(Falta(pieza: $0, motivo: .noSeAbrio)) }
            avisos.append(.tecnico(L("No pude grabar el audio: \(error.localizedDescription). La pantalla se graba igual.")))
        }
    }

    /// Cambia el micrófono de la grabación sin parar. El micrófono nuevo se escribe en un archivo nuevo
    /// (`microfono-N.mov`) porque su formato puede ser otro (los AirPods dan 24 kHz y el Mac 48 kHz).
    /// Orden: 1) se dejan de entregar buffers, 2) se termina el escritor actual, 3) se crea el del segmento nuevo,
    /// 4) `updateConfiguration`, 5) se reanuda la entrega al escritor nuevo. Los buffers que llegan entre 1 y 5 se descartan.
    /// Si `updateConfiguration` falla, la entrega se reanuda igual (el micrófono anterior sigue entrando, ahora en el
    /// segmento nuevo) y el error se anota como línea técnica y se lanza. El micrófono nunca queda sin escritor.
    func cambiarMicrofono(a id: String) async throws {
        guard let flujo = flujoAudio, let config = configAudio, let salida = salidaAudio, idMicrofono != nil,
              let diario else { throw ErrorCaptura.sinMicrofono }
        // Sin rotaciones encimadas, sin rotar al mismo micrófono y sin crear segmentos una vez que se pidió parar.
        guard turnoRotacion.empezar(a: id, actual: idMicrofono) else { return }
        defer { turnoRotacion.terminar() }
        let numero = segmentosMicrofono.count + 2
        let archivo = "microfono-\(numero).mov"
        let nuevo = EscritorDeAudio(url: carpeta.appendingPathComponent(archivo), bitrate: Captura.tasaMicrofono, reloj: reloj)
        let nombre = "microfono-\(numero)"
        nuevo.alPrimerBuffer = { pts in diario.anotar(.pista(nombre: nombre, inicio: pts)) }
        let fallos = cajaFallos
        nuevo.alFallar = { motivo in fallos.anotar("\(archivo): \(motivo)") }
        let actual = segmentosMicrofono.last?.escritor ?? escritorMicrofono
        _ = salida.detenerMicrofono()
        segmentosMicrofono.append((archivo, nuevo))
        // Se reanuda siempre, salga bien o mal el cambio: el micrófono no puede quedar sin escritor.
        defer { salida.reanudarMicrofono(en: nuevo, corte: Self.horaDeLaMaquina()) }
        if let actual {
            do { try await actual.terminar() }
            catch { avisos.append(.tecnico(L("No pude cerrar el tramo anterior del micrófono: \(error.localizedDescription)"))) }
        }
        let anterior = datosMicrofono.actual
        config.microphoneCaptureDeviceID = id
        do { try await flujo.updateConfiguration(config) }
        catch {
            config.microphoneCaptureDeviceID = anterior.id
            avisos.append(.tecnico(L("No pude cambiar el micrófono a \(id) (sigue el anterior, en \(archivo)): \(error.localizedDescription)")))
            throw error
        }
        datosMicrofono.poner(id: id, nombre: AVCaptureDevice(uniqueID: id)?.localizedName ?? anterior.nombre)
    }

    /// Hora actual del reloj de la máquina (el de los PTS de ScreenCaptureKit), en segundos.
    private static func horaDeLaMaquina() -> Double { CMClockGetTime(CMClockGetHostTimeClock()).seconds }

    /// Detiene el flujo de audio. Devuelve el motivo si falló al parar.
    private func detenerAudio() async -> String? {
        guard let f = flujoAudio else { return nil }
        flujoAudio = nil
        do { try await f.stopCapture(); return nil }
        catch { return error.localizedDescription }
    }

    /// Termina los escritores de audio (cada uno por separado). `borrar`: quita los archivos (no hay video).
    /// Devuelve si el audio de las apps y el micrófono quedaron bien guardados (con archivo).
    @discardableResult
    private func cerrarAudio(borrar: Bool) async -> (apps: Bool, microfono: Bool) {
        let vistoApps = salidaAudio?.registro(de: "apps") ?? RegistroPista()
        let vistoMicrofono = salidaAudio?.registro(de: "microfono") ?? RegistroPista()
        let cortados = salidaAudio?.descartadosPorCorte ?? 0      // antes de que `salidaAudio` pase a nil
        if let c = salidaAudio?.caida {
            if escritorApps != nil { avisos.append(.falta(Falta(pieza: .audioApps, motivo: .seCayo))) }
            if escritorMicrofono != nil { avisos.append(.falta(Falta(pieza: .microfono, motivo: .seCayo))) }
            avisos.append(.tecnico(c))
            salidaAudio = nil
        }
        func cerrar(_ e: EscritorDeAudio?, _ archivo: String, _ pieza: Pieza, _ nombre: String) async -> Bool {
            guard let e else { return false }
            let url = carpeta.appendingPathComponent(archivo)
            var ok = false
            do {
                try await e.terminar()
                ok = e.primerPTS != nil && FileManager.default.fileExists(atPath: url.path)
            } catch {
                avisos.append(.falta(Falta(pieza: pieza, motivo: .noSeGuardo)))
                avisos.append(.tecnico(L("No pude guardar \(nombre): \(error.localizedDescription)")))
            }
            if borrar { try? FileManager.default.removeItem(at: url); return false }
            return ok
        }
        // Lo visto de cada pista, para la prueba de cambio de micrófono: formatos y huecos entre buffers.
        if !borrar {
            if escritorApps != nil { avisos.append(.tecnico(vistoApps.linea(L("de apps")))) }
            if escritorMicrofono != nil {
                let nota = segmentosMicrofono.isEmpty ? "" : L(" Buffers descartados por el corte del cambio de micrófono: \(cortados).")
                avisos.append(.tecnico(vistoMicrofono.linea(L("del micrófono")) + nota))
            }
        }
        if !borrar { for m in cajaFallos.motivos { avisos.append(.tecnico(L("El micrófono dejó de guardarse (\(m))."))) } }
        let apps = await cerrar(escritorApps, "audio-apps.mov", .audioApps, L("el audio de las apps"))
        let mic = await cerrar(escritorMicrofono, "microfono.mov", .microfono, L("el micrófono"))
        // Los segmentos después del primero: uno que no se pudo guardar se borra; `Grabaciones.guardar` quita los vacíos.
        for segmento in segmentosMicrofono {
            let ok = await cerrar(segmento.escritor, segmento.archivo, .microfono, L("un tramo del micrófono"))
            if !ok { try? FileManager.default.removeItem(at: carpeta.appendingPathComponent(segmento.archivo)) }
        }
        escritorApps = nil; escritorMicrofono = nil; segmentosMicrofono = []
        return (apps, mic)
    }

    // MARK: Utilidades

    /// Marco de una pantalla en coordenadas globales de macOS (origen abajo a la izquierda). Hilo principal.
    private static func marcoGlobal(de id: CGDirectDisplayID) -> CGRect? {
        NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
        }?.frame
    }

    private static func traducir(_ error: Error) -> Error {
        let ns = error as NSError
        // -3801: el usuario no permitió la grabación de pantalla (SCStreamError.userDeclined).
        if ns.domain == SCStreamErrorDomain, ns.code == SCStreamError.userDeclined.rawValue { return ErrorCaptura.permisoPantalla }
        return error
    }
}
