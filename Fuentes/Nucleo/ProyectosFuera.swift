import Foundation

/// Los paquetes `.seer` que se abrieron fuera de la carpeta de Seer (en otra carpeta u otro disco), guardados como
/// bookmarks en `proyectos-fuera.json` de la carpeta de soporte. La Papelera de fondos también mira sus `proyecto.json`:
/// el fondo de un proyecto que vive afuera no se va a la Papelera aunque su editor esté cerrado. Cualquier hilo.
final class ProyectosFuera: @unchecked Sendable {
    static let compartidos = ProyectosFuera(archivo: Soporte.carpeta().appendingPathComponent("proyectos-fuera.json"))

    private let archivo: URL
    private let candado = NSLock()

    init(archivo: URL) { self.archivo = archivo }

    private static func normalizada(_ url: URL) -> URL { url.standardizedFileURL.resolvingSymlinksInPath() }

    /// Los bookmarks anotados; [] si aún no hay archivo, nil si existe y no se puede leer.
    private func leer() -> [Data]? {
        guard FileManager.default.fileExists(atPath: archivo.path) else { return [] }
        guard let datos = try? Data(contentsOf: archivo) else { return nil }
        return try? JSONDecoder().decode([Data].self, from: datos)
    }

    private func escribir(_ lista: [Data]) {
        var apartar = false
        do { try ArchivoSoporte.escribir(try JSONEncoder().encode(lista), en: archivo, apartarAntes: &apartar) }
        catch { NSLog("\(Marca.nombre): no pude guardar \(archivo.lastPathComponent): \(error.localizedDescription)") }
    }

    private static func resolver(_ marcador: Data) -> URL? {
        var obsoleto = false
        return try? URL(resolvingBookmarkData: marcador, options: [.withoutUI, .withoutMounting], relativeTo: nil,
                        bookmarkDataIsStale: &obsoleto)
    }

    /// Anota `paquete` si no está directamente dentro de alguna de `raices` (ahí ya lo ve el escaneo) ni anotado antes.
    /// Un archivo de anotaciones que no se lee no se pisa.
    func anotar(_ paquete: URL, raices: [URL]) {
        let madre = Self.normalizada(paquete.deletingLastPathComponent()).path
        guard !raices.contains(where: { Self.normalizada($0).path == madre }) else { return }
        candado.lock(); defer { candado.unlock() }
        guard var lista = leer(),
              !lista.contains(where: { Self.resolver($0).map { mismoArchivo($0, paquete) } ?? false }),
              let marcador = try? paquete.bookmarkData(options: []) else { return }
        lista.append(marcador)
        escribir(lista)
    }

    /// Dónde están hoy los paquetes anotados, o nil si alguno no se puede ubicar (por ejemplo, su disco no está
    /// conectado) o las anotaciones no se leen: esa vez la Papelera de fondos no manda nada, como con una grabación que
    /// no se lee. Un paquete que ya no existe en un disco conectado se olvida.
    func paquetes() -> [URL]? {
        candado.lock(); defer { candado.unlock() }
        guard let lista = leer() else { return nil }
        var urls: [URL] = [], quedan: [Data] = []
        for marcador in lista {
            if let url = Self.resolver(marcador) { urls.append(url); quedan.append(marcador); continue }
            guard let volumen = URL.resourceValues(forKeys: [.volumeURLKey], fromBookmarkData: marcador)?.volume,
                  (try? volumen.resourceValues(forKeys: [.isVolumeKey]))?.isVolume == true else { return nil }
        }
        if quedan.count != lista.count { escribir(quedan) }
        return urls
    }

    /// Los paquetes anotados que se pueden ubicar ahora, para la lista de Grabaciones: a diferencia de `paquetes()`, un
    /// disco desconectado solo esconde los suyos y no los demás. Sin anotaciones legibles, ninguno. No escribe nada.
    func alcanzables() -> [URL] {
        candado.lock(); defer { candado.unlock() }
        return (leer() ?? []).compactMap(Self.resolver)
    }
}
