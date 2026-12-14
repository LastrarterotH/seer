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

    /// Deja el video recién escrito (`temporal`, ya en `video.carpeta`) como el video del proyecto y devuelve dónde quedó
    /// y si el anterior se quedó sin ir a la Papelera. El previo y el destino se calculan aquí de nuevo, y nunca se pisa
    /// un archivo ajeno (mover no reemplaza).
    /// - Con el anterior en otra ruta, primero se deja el nuevo y después el anterior va a la Papelera: si dejar el nuevo
    ///   falla, el anterior sigue en su sitio.
    /// - Con el anterior en la misma ruta, va antes a la Papelera; si la Papelera falla, el nuevo toma un nombre libre.
    static func colocar(_ temporal: URL, como video: VideoDelProyecto, papelera: (URL) throws -> Void) throws -> (destino: URL, previoSinBorrar: Bool) {
        let previo = video.previo()
        var destino = destino(nombre: video.nombre, en: video.carpeta, previo: previo)
        var previoSinBorrar = false
        let mismaRuta = previo.map { mismoArchivo($0, destino) } ?? false
        if mismaRuta, let previo {
            do { try papelera(previo) } catch {
                previoSinBorrar = true
                destino = Exportados.destino(nombre: video.nombre, en: video.carpeta, previo: nil)
            }
        }
        try FileManager.default.moveItem(at: temporal, to: destino)
        if !mismaRuta, let previo, FileManager.default.fileExists(atPath: previo.path) {
            do { try papelera(previo) } catch { previoSinBorrar = true }
        }
        return (destino, previoSinBorrar)
    }
}

/// Un video que Seer nombra solo en la carpeta de videos exportados: `nombre.mp4` o el primer nombre libre, y reemplaza
/// al video anterior del mismo proyecto. `previo` repite `Exportados.previo`: se consulta al empezar y otra vez justo
/// antes de dejar el video, porque en los minutos que tarda la exportación otro archivo pudo ocupar esas rutas.
struct VideoDelProyecto {
    var nombre: String
    var carpeta: URL
    var previo: () -> URL?
}

extension VideoDelProyecto {
    /// El de un paquete: con el nombre que tiene al empezar y su video anterior según `proyecto`.
    init(paquete: UbicacionPaquete, proyecto: Proyecto, carpeta: URL) {
        self.init(nombre: paquete.nombre, carpeta: carpeta, previo: { Exportados.previo(de: proyecto, paquete: paquete.url) })
    }
}
