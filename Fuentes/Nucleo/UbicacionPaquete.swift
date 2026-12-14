import Foundation

/// Por qué un nombre de proyecto no vale.
enum ErrorNombre: Error, Equatable { case vacio, caracterNoValido, empiezaConPunto, yaExiste }

/// El nombre ya recortado, o por qué no vale. `paquete` es el `.seer` que se renombra: un nombre que solo cambia
/// mayúsculas de ese mismo paquete no cuenta como ya existente. Si termina en ".seer" se le quita (una vez): el paquete
/// ya la lleva y no puede quedar "Clase.seer.seer".
func validarNombreDeProyecto(_ texto: String, para paquete: URL) -> Result<String, ErrorNombre> {
    var nombre = texto.trimmingCharacters(in: .whitespacesAndNewlines)
    let ext = "." + Grabaciones.extensionProyecto
    if nombre.lowercased().hasSuffix(ext) { nombre = String(nombre.dropLast(ext.count)).trimmingCharacters(in: .whitespacesAndNewlines) }
    if nombre.isEmpty { return .failure(.vacio) }
    if nombre.contains("/") || nombre.contains(":") { return .failure(.caracterNoValido) }
    if nombre.hasPrefix(".") { return .failure(.empiezaConPunto) }
    let destino = paquete.deletingLastPathComponent()
        .appendingPathComponent(nombre).appendingPathExtension(Grabaciones.extensionProyecto)
    if FileManager.default.fileExists(atPath: destino.path), !mismoArchivo(destino, paquete) { return .failure(.yaExiste) }
    return .success(nombre)
}

/// Dónde está hoy un paquete `.seer` que el usuario puede renombrar o mover mientras el editor está abierto (en el
/// Finder o desde el título). Guarda un bookmark y la identidad del archivo: `url` devuelve la ruta de ahora, o la última
/// conocida si el paquete ya no está (nunca la recrea). `init(fija:)` no sigue nada: para pruebas y muestras. Cualquier hilo.
final class UbicacionPaquete: @unchecked Sendable {
    private let candado = NSLock()
    private var ultima: URL
    private var marcador: Data?
    private var identidad: (any NSObjectProtocol)?
    private let sigue: Bool

    init(_ url: URL) {
        ultima = url
        sigue = true
        marcador = try? url.bookmarkData(options: [])
        identidad = identidadDeArchivo( url)
    }

    init(fija url: URL) {
        ultima = url
        sigue = false
    }

    /// La ruta actual del paquete; la última conocida si ya no se encuentra.
    var url: URL {
        candado.lock(); defer { candado.unlock() }
        guard sigue else { return ultima }
        if let id = identidad, let ahora = identidadDeArchivo( ultima), id.isEqual(ahora) { return ultima }
        guard let marcador else { return ultima }
        var obsoleto = false
        guard let nueva = try? URL(resolvingBookmarkData: marcador, options: [.withoutUI, .withoutMounting],
                                   relativeTo: nil, bookmarkDataIsStale: &obsoleto) else { return ultima }
        ultima = nueva
        identidad = identidadDeArchivo( nueva)
        if obsoleto, let nuevo = try? nueva.bookmarkData(options: []) { self.marcador = nuevo }
        return nueva
    }

    /// El nombre del paquete sin la extensión.
    var nombre: String { url.deletingPathExtension().lastPathComponent }

    /// Renombra el paquete en disco, junto a donde está, y devuelve su ruta nueva. Lanza `ErrorNombre` si el nombre no vale.
    @discardableResult
    func renombrar(a nombre: String) throws -> URL {
        let actual = url
        let valido: String
        switch validarNombreDeProyecto(nombre, para: actual) {
        case .failure(let e): throw e
        case .success(let n): valido = n
        }
        let destino = actual.deletingLastPathComponent()
            .appendingPathComponent(valido).appendingPathExtension(Grabaciones.extensionProyecto)
        if destino.lastPathComponent != actual.lastPathComponent {
            try FileManager.default.moveItem(at: actual, to: destino)
        }
        candado.lock(); defer { candado.unlock() }
        ultima = destino
        identidad = identidadDeArchivo( destino)
        if sigue, let nuevo = try? destino.bookmarkData(options: []) { marcador = nuevo }
        return destino
    }
}

/// Escribe proyecto.json en el paquete donde esté hoy, desde la cola del guardado. Devuelve si salió bien; no crea
/// la carpeta si ya no existe. Lo que falla se conserva y avisa en el editor.
func escritorDeProyecto(_ u: UbicacionPaquete) -> (Proyecto) -> Bool {
    { p in
        let carpeta = u.url
        let destino = carpeta.appendingPathComponent("proyecto.json")
        guard FileManager.default.fileExists(atPath: carpeta.path) else {
            NSLog("\(Marca.nombre): no guardo \(destino.path): la carpeta ya no está")
            return false
        }
        do { try p.guardar(destino); return true }
        catch {
            NSLog("\(Marca.nombre): no pude guardar \(destino.path): \(error.localizedDescription)")
            return false
        }
    }
}
