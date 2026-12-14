import Foundation

/// Dónde quedan los videos exportados: una carpeta aparte, fuera de los paquetes `.seer`.
enum Exportados {
    static let nombreCarpeta = "Videos exportados"

    /// La carpeta elegida en Ajustes, o "Videos exportados" dentro de la carpeta de Seer.
    static func carpeta(elegida: String?, raiz: URL) -> URL {
        if let elegida { return URL(fileURLWithPath: elegida, isDirectory: true) }
        return raiz.appendingPathComponent(nombreCarpeta, isDirectory: true)
    }

    /// `nombre.mp4` en la carpeta; si lo ocupa el video de otro proyecto, `nombre 2.mp4`, `nombre 3.mp4`… El `previo`
    /// (el video anterior de este mismo proyecto) no cuenta como ocupado: se reemplaza.
    static func destino(nombre: String, en carpeta: URL, previo: URL?) -> URL {
        primerNombreLibre(nombre, ext: "mp4", en: carpeta, ocupado: { url in
            FileManager.default.fileExists(atPath: url.path) && !(previo.map { mismoArchivo($0, url) } ?? false)
        })
    }

    /// Tamaño y fecha de modificación de un archivo, o nil si no se pueden leer.
    static func huella(de video: URL) -> (bytes: Int64, fecha: Double)? {
        guard let a = try? FileManager.default.attributesOfItem(atPath: video.path),
              let bytes = (a[.size] as? NSNumber)?.int64Value,
              let fecha = (a[.modificationDate] as? Date)?.timeIntervalSince1970 else { return nil }
        return (bytes, fecha)
    }

    /// Quién es un paquete, aunque se renombre o se mueva dentro del mismo volumen: el UUID del volumen y el inodo.
    /// Una copia o un duplicado tiene otro inodo. nil si no se puede leer.
    static func identidad(de paquete: URL) -> String? {
        var s = stat()
        guard stat(paquete.path, &s) == 0 else { return nil }
        let volumen = try? URL(fileURLWithPath: paquete.path).resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString
        guard let volumen else { return nil }
        return "\(volumen):\(s.st_ino)"
    }

    /// El video anterior del proyecto, solo si sigue siendo el que este paquete exportó: existe en esa ruta, su tamaño y
    /// su fecha son los guardados y la identidad guardada es la de `paquete`. Cualquier otro archivo (de otra persona,
    /// otro programa o el video del original de una copia de este paquete) no se toca.
    static func previo(de p: Proyecto, paquete: URL) -> URL? {
        guard let ruta = p.ultimoVideo, let dueno = p.ultimoVideoPaquete, dueno == identidad(de: paquete), let bytes = p.ultimoVideoBytes, let fecha = p.ultimoVideoFecha,
              let h = huella(de: URL(fileURLWithPath: ruta)) else { return nil }
        return h.bytes == bytes && abs(h.fecha - fecha) < 0.01 ? URL(fileURLWithPath: ruta) : nil
    }

    /// Escribe en el proyecto.json del paquete cuál es su último video y con qué huella quedó.
    static func recordar(_ video: URL, en paquete: URL) throws {
        let eventos = try Eventos.cargar(paquete.appendingPathComponent("eventos.json"))
        let destino = paquete.appendingPathComponent("proyecto.json")
        var p = try Proyecto.cargar(destino, eventos: eventos)
        let h = huella(de: video)
        p.ultimoVideo = video.path
        p.ultimoVideoBytes = h?.bytes
        p.ultimoVideoFecha = h?.fecha
        p.ultimoVideoPaquete = identidad(de: paquete)
        try p.guardar(destino)
    }
}
