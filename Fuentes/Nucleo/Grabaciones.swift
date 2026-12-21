import Foundation
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

struct Grabacion: Equatable {
    var carpeta: URL; var fecha: Date; var duracion: Double?; var bytes: Int64
    var tipo: TipoFuente? = nil        // de `fuente` en eventos.json; nil en las de versión 1
    var rescatada = false              // la carpeta tiene `.rescatada`
    /// El nombre del paquete sin la extensión (lo que ve el usuario como título).
    var nombre: String { carpeta.deletingPathExtension().lastPathComponent }
}

/// `base.ext`, y si está ocupado `base 2.ext`, `base 3.ext`… el primero que no lo esté.
func primerNombreLibre(_ base: String, ext: String, en carpeta: URL, ocupado: (URL) -> Bool) -> URL {
    var n = 1
    while true {
        let nombre = n == 1 ? base : "\(base) \(n)"
        let url = carpeta.appendingPathComponent("\(nombre).\(ext)")
        if !ocupado(url) { return url }
        n += 1
    }
}

/// "pantalla", "zona", "ventana: <app> - <título>" a su tipo; nil si no se reconoce.
func tipoDesdeFuente(_ fuente: String?) -> TipoFuente? {
    guard let fuente else { return nil }
    if fuente.hasPrefix("ventana") { return .ventana }
    return TipoFuente(rawValue: fuente)
}

/// true si `url` está dentro de una Papelera: la de la cuenta (`~/.Trash`) o la de un disco (`.Trashes/<uid>`).
func estaEnLaPapelera(_ url: URL) -> Bool {
    let partes = url.standardizedFileURL.pathComponents
    if partes.contains(".Trash") || partes.contains(".Trashes") { return true }
    var relacion = FileManager.URLRelationship.other
    guard (try? FileManager.default.getRelationship(&relacion, of: .trashDirectory, in: .userDomainMask, toItemAt: url)) != nil
    else { return false }
    return relacion == .contains
}

/// true si `url` es uno de los paquetes que se están moviendo a donde se eligió al terminar de grabar (decisión 5),
/// aunque su ruta se escriba distinto. Mientras tanto no se lista, no se abre, no se exporta ni va a la Papelera.
func estaGuardandose(_ url: URL, entre guardandose: [URL]) -> Bool {
    guardandose.contains { $0.standardizedFileURL.path == url.standardizedFileURL.path || mismoArchivo($0, url) }
}

/// La lista sin los paquetes que se están moviendo.
func sinLasQueSeGuardan(_ lista: [Grabacion], guardandose: [URL]) -> [Grabacion] {
    guardandose.isEmpty ? lista : lista.filter { !estaGuardandose($0.carpeta, entre: guardandose) }
}

/// Meses abreviados sin punto, compartidos por `describir` y `fechaCorta`.
/// Los meses abreviados en el idioma de Seer.
var mesesCortos: [String] {
    Idioma.ingles ? ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
                  : ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"]
}

enum ErrorGrabaciones: LocalizedError {
    case sinVideo(URL)
    case yaSeGraba, grabandoAhora
    var errorDescription: String? {
        switch self {
        case .sinVideo(let c): return L("No hay video que recuperar en \(c.path).")
        case .yaSeGraba: return L("Esa carpeta ya se está grabando.")
        case .grabandoAhora: return L("Esa grabación todavía se está grabando.")
        }
    }
}

/// Bloqueo (flock) sobre `<carpeta>/.grabando`: lo tiene quien graba y guarda esa carpeta.
final class BloqueoGrabacion {
    private var fd: Int32
    private let ruta: String
    fileprivate init(fd: Int32, ruta: String) { self.fd = fd; self.ruta = ruta }
    deinit { soltar() }
    func soltar() {
        guard fd >= 0 else { return }
        unlink(ruta)
        flock(fd, LOCK_UN)
        close(fd)
        fd = -1
    }
}

enum MigracionCarpeta: Equatable { case nada, movida, ambas, fallo(String) }

/// Por qué no se pudo mover un paquete a donde pidió la persona. En los dos casos el paquete queda donde estaba.
enum ErrorMover: Error, Equatable {
    /// Ya hay algo con ese nombre ahí: Seer nunca lo reemplaza, aunque la persona lo haya confirmado en el panel.
    case yaExiste
    /// El detalle técnico, para el registro.
    case fallo(String)
}

/// Paquetes `.seer` de grabaciones: uno por grabación, con pantalla.mov, eventos y proyecto.
enum Grabaciones {
    /// Carpeta de siempre: Películas/Seer.
    static var porDefecto: URL {
        FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0].appendingPathComponent("Seer")
    }

    /// Carpeta elegida en Ajustes; la pone la app desde `Preferencias.carpeta` al arrancar.
    nonisolated(unsafe) static var elegida: URL?

    static var raiz: URL { elegida ?? porDefecto }

    /// La vieja existe y la nueva no: la renombra (.movida). Existen las dos: no toca nada (.ambas). Si el renombre falla: .fallo con el detalle y nada cambia. Si no: .nada.
    static func migrar(desde vieja: URL, a nueva: URL) -> MigracionCarpeta {
        let fm = FileManager.default
        guard fm.fileExists(atPath: vieja.path) else { return .nada }
        if fm.fileExists(atPath: nueva.path) { return .ambas }
        do { try fm.moveItem(at: vieja, to: nueva); return .movida } catch { return .fallo(String(describing: error)) }
    }

    /// Extensión de los paquetes de proyecto.
    static let extensionProyecto = "seer"
    /// El tipo de documento de los paquetes, el que declara el Info.plist de la app (build.sh).
    static let tipoProyecto = "local.grabadora-pantalla.proyecto"

    private static func formato(_ zona: TimeZone) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = zona
        f.dateFormat = "'Grabación' yyyy-MM-dd HH-mm"
        return f
    }

    static func nombreProyecto(_ fecha: Date, zona: TimeZone = .current) -> String {
        formato(zona).string(from: fecha)
    }

    /// true si `nombre` es el que Seer le pone a una grabación nueva ("Grabación 2026-12-14 22-41", o con " 2", " 3"…
    /// si ya estaba ocupado): la persona no lo cambió y la fecha ya está en él. Acepta la "ó" compuesta o descompuesta.
    static func esNombreDeFecha(_ nombre: String) -> Bool {
        nombre.precomposedStringWithCanonicalMapping
            .range(of: #"^Grabación \d{4}-\d{2}-\d{2} \d{2}-\d{2}( \d+)?$"#, options: .regularExpression) != nil
    }

    /// true si `url` es un directorio con extensión `seer` (sin distinguir mayúsculas).
    static func esProyecto(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == extensionProyecto
            && (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    /// `url` con `.seer` al final si no lo tiene.
    static func conExtension(_ url: URL) -> URL {
        url.pathExtension.lowercased() == extensionProyecto ? url : url.appendingPathExtension(extensionProyecto)
    }

    /// Crea el paquete `.seer` de una grabación nueva; si el nombre ya existe agrega " 2", " 3"…
    static func nueva(en raiz: URL, fecha: Date) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: raiz, withIntermediateDirectories: true)
        let url = primerNombreLibre(nombreProyecto(fecha), ext: extensionProyecto, en: raiz,
                                    ocupado: { fm.fileExists(atPath: $0.path) })
        try fm.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }

    static func bloquear(_ carpeta: URL) throws -> BloqueoGrabacion {
        let ruta = carpeta.appendingPathComponent(".grabando").path
        let fd = open(ruta, O_RDWR | O_CREAT, 0o644)
        guard fd >= 0 else { throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: ruta]) }
        if flock(fd, LOCK_EX | LOCK_NB) != 0 {
            let e = errno
            close(fd)
            if e == EWOULDBLOCK { throw ErrorGrabaciones.yaSeGraba }
            throw POSIXError(POSIXErrorCode(rawValue: e) ?? .EIO)
        }
        return BloqueoGrabacion(fd: fd, ruta: ruta)
    }

    /// true si alguien tiene el bloqueo de la carpeta ahora (un `.grabando` sobrante sin bloqueo no cuenta).
    static func enUso(_ carpeta: URL) -> Bool {
        let fd = open(carpeta.appendingPathComponent(".grabando").path, O_RDONLY)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        if flock(fd, LOCK_EX | LOCK_NB) == 0 { flock(fd, LOCK_UN); return false }
        return errno == EWOULDBLOCK
    }

    private static func subcarpetas(_ raiz: URL) -> [URL] {
        let claves: [URLResourceKey] = [.isDirectoryKey, .creationDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: raiz, includingPropertiesForKeys: claves,
                                                                options: [.skipsHiddenFiles])) ?? []
        return urls.filter(esProyecto)
    }

    private static func existe(_ carpeta: URL, _ nombre: String) -> Bool {
        FileManager.default.fileExists(atPath: carpeta.appendingPathComponent(nombre).path)
    }

    private static func fechaDe(_ carpeta: URL) -> Date {
        (try? carpeta.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
    }

    static func bytesDe(_ carpeta: URL) -> Int64 {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: carpeta, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey])) ?? []
        return urls.reduce(Int64(0)) { suma, u in
            let v = try? u.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            return v?.isRegularFile == true ? suma + Int64(v?.fileSize ?? 0) : suma
        }
    }

    /// Solo `version`, `duracion` y `fuente` de eventos.json: no decodifica las muestras del mouse.
    private struct EventosMinimos: Decodable { var version: Int; var duracion: Double; var fuente: String? }
    private struct DatosEventos { var duracion: Double?; var tipo: TipoFuente? }
    private static let candado = NSLock()
    private static var cacheEventos: [String: DatosEventos] = [:]
    /// Cuántas veces se decodificó un eventos.json para medir su duración (las pruebas lo leen).
    private(set) static var mediciones = 0

    /// Duración y tipo de eventos.json; nil en ambos si no existe, está dañado o es de una versión más nueva.
    /// Se recuerda en memoria por ruta + fecha de modificación + tamaño.
    private static func datosDe(_ carpeta: URL) -> DatosEventos {
        let url = carpeta.appendingPathComponent("eventos.json")
        guard let a = try? FileManager.default.attributesOfItem(atPath: url.path) else { return DatosEventos() }
        let tam = (a[.size] as? NSNumber)?.int64Value ?? -1
        let mod = (a[.modificationDate] as? Date)?.timeIntervalSinceReferenceDate ?? 0
        let clave = "\(url.path)|\(mod)|\(tam)"
        candado.lock(); defer { candado.unlock() }
        if let guardada = cacheEventos[clave] { return guardada }
        mediciones += 1
        var d = DatosEventos()
        if let datos = try? Data(contentsOf: url), let m = try? JSONDecoder().decode(EventosMinimos.self, from: datos),
           m.version <= Eventos.versionActual {
            d = DatosEventos(duracion: m.duracion, tipo: tipoDesdeFuente(m.fuente))
        }
        cacheEventos[clave] = d
        return d
    }

    /// Tope de la lista completa de la ventana Grabaciones.
    static let maximoListadas = 500

    /// Los paquetes de `raiz` y los guardados fuera de ella (`fuera`, de `ProyectosFuera.alcanzables`), los más nuevos
    /// primero. Los de afuera que ya no existen o no son un proyecto con video se saltan, y un paquete que llega por los
    /// dos lados (por ejemplo, uno que volvió a la carpeta de Seer) aparece una sola vez.
    static func listar(en raiz: URL, fuera: [URL], maximo: Int = 10) -> [Grabacion] {
        // Lo barato primero (fecha); bytes y duración solo de las que se muestran.
        // Un bookmark sigue al paquete a la Papelera: ahí ya no es un proyecto de la lista.
        let candidatas = sinRepetir(subcarpetas(raiz) + fuera.filter { esProyecto($0) && !estaEnLaPapelera($0) })
            .filter { existe($0, "pantalla.mov") && !enUso($0) }
            .map { ($0, fechaDe($0)) }
            .sorted { $0.1 > $1.1 }
            .prefix(max(0, maximo))
        return candidatas.map {
            let datos = datosDe($0.0)
            return Grabacion(carpeta: $0.0, fecha: $0.1, duracion: datos.duracion, bytes: bytesDe($0.0),
                             tipo: datos.tipo, rescatada: existe($0.0, ".rescatada"))
        }
    }

    /// Sin el mismo paquete dos veces, aunque su ruta se escriba distinto: se comparan por identidad en disco.
    private static func sinRepetir(_ urls: [URL]) -> [URL] {
        var vistas = Set<NSObject>()
        return urls.filter { url in
            guard let id = identidadDeArchivo(url) as? NSObject else { return true }
            return vistas.insert(id).inserted
        }
    }

    /// Mueve el paquete a `destino` (se le agrega `.seer` si falta) y devuelve dónde quedó. Nunca pisa lo que ya está
    /// ahí: devuelve `.yaExiste` aunque la persona haya confirmado "Reemplazar" en el panel. Si `destino` es el mismo
    /// paquete (el panel propone su nombre en la carpeta de Seer), no hace nada. En el mismo disco es un renombre (el
    /// paquete conserva su identidad); en otro, se copia entero a un temporal oculto junto al destino, se le da el nombre
    /// y solo entonces se borra el original. Si algo falla, el temporal se borra y el original queda donde estaba.
    /// En otro disco puede tardar: llamar fuera del hilo principal.
    static func mover(_ paquete: URL, a destino: URL) -> Result<URL, ErrorMover> {
        mover(paquete, a: destino, renombrar: renombrarSinPisar, copiar: { try FileManager.default.copyItem(at: $0, to: $1) })
    }

    /// `mover` con el renombre y la copia a mano: las pruebas simulan otro disco (EXDEV) y una copia que falla a medias.
    static func mover(_ paquete: URL, a destino: URL, renombrar: (URL, URL) -> Int32,
                      copiar: (URL, URL) throws -> Void) -> Result<URL, ErrorMover> {
        let fm = FileManager.default
        let final = conExtension(destino)
        if final.standardizedFileURL.path == paquete.standardizedFileURL.path || mismoArchivo(final, paquete) {
            return .success(paquete)
        }
        guard fm.fileExists(atPath: paquete.path) else { return .failure(.fallo(L("No existe \(paquete.path)."))) }
        switch renombrar(paquete, final) {
        case 0: return .success(final)
        case EEXIST, ENOTEMPTY: return .failure(.yaExiste)
        case EXDEV: break                                   // otro disco: se copia
        case let e: return .failure(.fallo(L("No pude mover \(paquete.path) a \(final.path): \(String(cString: strerror(e))).")))
        }
        if fm.fileExists(atPath: final.path) { return .failure(.yaExiste) }
        // El temporal va en la carpeta de destino (el mismo disco: después se renombra sin copiar) y oculto: si la app se
        // cierra a mitad, no aparece como un proyecto a medias.
        let temporal = final.deletingLastPathComponent()
            .appendingPathComponent(".\(final.lastPathComponent).copiando-\(UUID().uuidString)")
        do { try copiar(paquete, temporal) } catch {
            try? fm.removeItem(at: temporal)
            return .failure(.fallo(L("No pude copiar \(paquete.path) a \(final.path): \(error.localizedDescription)")))
        }
        switch renombrar(temporal, final) {
        case 0: break
        case let e:
            try? fm.removeItem(at: temporal)
            if e == EEXIST || e == ENOTEMPTY { return .failure(.yaExiste) }
            return .failure(.fallo(L("No pude dejar la copia en \(final.path): \(String(cString: strerror(e))).")))
        }
        // La copia está completa en su lugar: recién ahora se borra el original. Si no se puede, quedan los dos; vale la copia.
        do { try fm.removeItem(at: paquete) }
        catch { NSLog("\(Marca.nombre): copié \(paquete.path) a \(final.path) pero no pude borrar el original: \(error.localizedDescription)") }
        return .success(final)
    }

    /// `rename` que falla con EEXIST si el destino ya existe (en lugar de reemplazarlo). Devuelve 0 o el errno.
    static func renombrarSinPisar(_ origen: URL, _ destino: URL) -> Int32 {
        if renamex_np(origen.path, destino.path, UInt32(RENAME_EXCL)) == 0 { return 0 }
        let e = errno
        guard e == ENOTSUP || e == EINVAL else { return e }
        // Hay discos sin RENAME_EXCL (el exFAT de un pendrive, algunos de red): se mira antes, con lstat para no
        // tomar un enlace roto por un lugar libre, y se renombra.
        var datos = stat()
        if lstat(destino.path, &datos) == 0 { return EEXIST }
        return rename(origen.path, destino.path) == 0 ? 0 : errno
    }

    static func pendientesDeRecuperar(en raiz: URL) -> [URL] {
        subcarpetas(raiz).filter {
            existe($0, "pantalla.mov") && existe($0, "eventos.diario") && !existe($0, "eventos.json") && !enUso($0)
        }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// El archivo que abre "Escuchar": `microfono.mov` o, si no está, el primer segmento (`microfono-2.mov`, ...). Nil si no hay ninguno.
    static func primerArchivoDeMicrofono(en carpeta: URL) -> URL? {
        let existe = { (n: String) in FileManager.default.fileExists(atPath: carpeta.appendingPathComponent(n).path) }
        if existe("microfono.mov") { return carpeta.appendingPathComponent("microfono.mov") }
        let nombres = (try? FileManager.default.contentsOfDirectory(atPath: carpeta.path)) ?? []
        let segmentos = nombres.compactMap { n -> (Int, String)? in
            guard n.hasPrefix("microfono-"), n.hasSuffix(".mov"),
                  let numero = Int(n.dropFirst("microfono-".count).dropLast(".mov".count)), numero >= 2 else { return nil }
            return (numero, n)
        }.sorted { $0.0 < $1.0 }
        return segmentos.first.map { carpeta.appendingPathComponent($0.1) }
    }

    private static func tieneContenido(_ carpeta: URL, _ nombre: String) -> Bool {
        let ruta = carpeta.appendingPathComponent(nombre).path
        guard let t = (try? FileManager.default.attributesOfItem(atPath: ruta))?[.size] as? NSNumber else { return false }
        return t.int64Value > 0
    }

    /// Escribe eventos.json y proyecto.json y, solo si ambos salieron bien, borra el diario.
    /// Las pistas que no quedaron en disco (o quedaron vacías) se quitan de los eventos.
    static func guardar(_ eventos: Eventos, en carpeta: URL, estilo: Estilo) throws {
        var e = eventos
        if !tieneContenido(carpeta, "camara.mov") { e.camaraInicio = nil }
        if !tieneContenido(carpeta, "audio-apps.mov") { e.appsInicio = nil }
        if !tieneContenido(carpeta, "microfono.mov") { e.microfonoInicio = nil }
        let segmentos = e.microfonoSegmentos?.filter { tieneContenido(carpeta, $0.archivo) }
        e.microfonoSegmentos = (segmentos?.isEmpty ?? true) ? nil : segmentos
        try e.guardar(carpeta.appendingPathComponent("eventos.json"))
        try Proyecto.inicial(eventos: e, estilo: estilo).guardar(carpeta.appendingPathComponent("proyecto.json"))
        Captura.borrarDiario(en: carpeta)
    }

    static func recuperar(_ carpeta: URL, estilo: Estilo) throws {
        guard !enUso(carpeta) else { throw ErrorGrabaciones.grabandoAhora }
        let video = carpeta.appendingPathComponent("pantalla.mov")
        guard FileManager.default.fileExists(atPath: video.path) else { throw ErrorGrabaciones.sinVideo(carpeta) }
        let duracion = duracionDeVideo(video)
        guard let duracion, duracion.isFinite, duracion > 0 else { throw ErrorGrabaciones.sinVideo(carpeta) }
        let texto = try String(contentsOf: carpeta.appendingPathComponent("eventos.diario"), encoding: .utf8)
        let eventos = try armarEventos(diario: texto, duracion: duracion)
        try guardar(eventos, en: carpeta, estilo: estilo)
        marcarRescatada(carpeta)
        try? FileManager.default.removeItem(at: carpeta.appendingPathComponent(".grabando"))
    }

    /// Deja el archivo vacío `.rescatada` en la carpeta.
    static func marcarRescatada(_ carpeta: URL) {
        FileManager.default.createFile(atPath: carpeta.appendingPathComponent(".rescatada").path, contents: Data())
    }

    /// `miniatura.jpg`: cuadro de pantalla.mov en min(1 s, duración/2), 320 px de ancho como máximo, JPEG 0,7.
    /// Si ya existe no la rehace. nil si falla. Bloquea: llamar fuera del hilo principal.
    static func miniatura(de carpeta: URL) -> URL? {
        let destino = carpeta.appendingPathComponent("miniatura.jpg")
        if FileManager.default.fileExists(atPath: destino.path) { return destino }
        let video = carpeta.appendingPathComponent("pantalla.mov")
        guard FileManager.default.fileExists(atPath: video.path) else { return nil }
        do {
            let asset = AVURLAsset(url: video)
            guard let pista = try esperarMiniatura({ try await asset.loadTracks(withMediaType: .video).first }) else { return nil }
            let rango = try esperarMiniatura { try await pista.load(.timeRange) }
            let t = min(1, rango.duration.seconds / 2)
            let generador = AVAssetImageGenerator(asset: asset)
            generador.appliesPreferredTrackTransform = true
            generador.maximumSize = CGSize(width: 320, height: 100_000)
            let momento = CMTime(seconds: rango.start.seconds + t, preferredTimescale: 6000)
            let imagen = try esperarMiniatura { try await generador.image(at: momento).image }
            let datos = NSMutableData()
            guard let salida = CGImageDestinationCreateWithData(datos, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(salida, imagen, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary)
            guard CGImageDestinationFinalize(salida) else { return nil }
            try (datos as Data).write(to: destino, options: .atomic)
            return destino
        } catch {
            return nil
        }
    }

    private static func duracionDeVideo(_ url: URL) -> Double? {
        let caja = CajaDuracion()
        let hecho = DispatchSemaphore(value: 0)
        Task.detached {
            if let d = try? await AVURLAsset(url: url).load(.duration) { caja.valor = d.seconds }
            hecho.signal()
        }
        hecho.wait()
        return caja.valor
    }
}

private final class CajaDuracion: @unchecked Sendable { var valor: Double? }

private final class CajaResultado<V>: @unchecked Sendable { var valor: Result<V, Error>? }
/// Espera un trabajo async (las APIs modernas de AVFoundation lo son); el mismo patrón que `esperarAsync` del Exportador.
private func esperarMiniatura<T>(_ trabajo: @escaping () async throws -> T) throws -> T {
    let caja = CajaResultado<T>()
    let semaforo = DispatchSemaphore(value: 0)
    Task {
        do { caja.valor = .success(try await trabajo()) } catch { caja.valor = .failure(error) }
        semaforo.signal()
    }
    semaforo.wait()
    return try caja.valor!.get()
}

func formatoBytes(_ b: Int64) -> String {
    if b < 1_000_000 { return L("menos de 1 MB") }
    if b < 1_000_000_000 { return L("\(Int((Double(b) / 1_000_000).rounded())) MB") }
    return String(format: "%.1f", locale: Locale(identifier: Idioma.ingles ? "en" : "es"), Double(b) / 1_000_000_000) + " GB"
}

func formatoDuracion(_ s: Double) -> String {
    let t = Int(max(0, s).rounded())
    let h = t / 3600, m = (t % 3600) / 60, seg = t % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, seg) : String(format: "%d:%02d", m, seg)
}

func describir(_ g: Grabacion, zona: TimeZone = .current) -> String {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = zona
    let c = cal.dateComponents([.month, .day, .hour, .minute], from: g.fecha)
    let cuando = String(format: "%d %@ %02d:%02d", c.day ?? 1, mesesCortos[(c.month ?? 1) - 1], c.hour ?? 0, c.minute ?? 0)
    var partes = [cuando]
    if let d = g.duracion { partes.append(formatoDuracion(d)) }
    partes.append(formatoBytes(g.bytes))
    return partes.joined(separator: " · ")
}

/// Rectángulo entre dos puntos de un arrastre, normalizado y recortado al límite (vacío si queda fuera).
func rectDesdeArrastre(_ a: CGPoint, _ b: CGPoint, dentro limite: CGRect) -> CGRect {
    let r = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    let c = r.intersection(limite.standardized)
    return c.isNull ? .zero : c
}

extension Grabaciones {
    /// El único bloque de "recuperar si hace falta" (lo usan el editor y la exportación). Si falta eventos.json y está
    /// eventos.diario, recupera con `estilo` y da true; si no, no toca nada y da false.
    static func recuperarSiFalta(_ carpeta: URL, estilo: Estilo) throws -> Bool {
        guard !existe(carpeta, "eventos.json"), existe(carpeta, "eventos.diario") else { return false }
        try recuperar(carpeta, estilo: estilo)
        return true
    }
}
