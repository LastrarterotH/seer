import Foundation

/// Dónde quedan los videos exportados: una carpeta aparte, fuera de los paquetes `.seer`.
enum Exportados {
    /// El nombre en el disco: fijo, en cualquier idioma (si cambiara, los videos nuevos irían a otra carpeta).
    static let nombreCarpeta = "Videos exportados"

    /// La carpeta elegida en Ajustes, o "Videos exportados" dentro de la carpeta de Seer.
    static func carpeta(elegida: String?, raiz: URL) -> URL {
        if let elegida { return URL(fileURLWithPath: elegida, isDirectory: true) }
        return raiz.appendingPathComponent(nombreCarpeta, isDirectory: true)
    }

    /// El nombre que propone el panel de guardar: el del proyecto con `.mp4`. `/` y `:` pasan a `-` porque macOS no los
    /// acepta en un nombre de archivo (el Finder muestra `/` donde el disco guarda `:`).
    static func nombrePropuesto(proyecto nombre: String) -> String {
        nombre.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-") + ".mp4"
    }

    /// La carpeta donde abre el panel de guardar: la de la última exportación, si todavía existe; si no (o si nunca se
    /// exportó), `porDefecto` (la de Ajustes o "Videos exportados").
    static func carpetaPropuesta(ultima: String?, porDefecto: URL, existe: (URL) -> Bool) -> URL {
        if let ultima {
            let u = URL(fileURLWithPath: ultima, isDirectory: true)
            if existe(u) { return u }
        }
        return porDefecto
    }

    /// `nombre.mp4` en la carpeta; si ya hay un archivo con ese nombre (de otro proyecto o un video anterior de este
    /// mismo), `nombre 2.mp4`, `nombre 3.mp4`… Es el nombre de la exportación que no pasa por el panel de guardar (la
    /// línea de comandos sin --salida): nunca reemplaza nada.
    static func destino(nombre: String, en carpeta: URL) -> URL {
        primerNombreLibre(nombre, ext: "mp4", en: carpeta, ocupado: { FileManager.default.fileExists(atPath: $0.path) })
    }

    /// Deja el video recién escrito (`temporal`, en la misma carpeta) en `destino`, la ruta que la persona eligió en el
    /// panel de guardar. Si ya hay un archivo ahí es porque el panel le preguntó y dijo que sí: se reemplaza recién ahora,
    /// con el video terminado, y con `replaceItemAt`, que cambia uno por otro de una vez: si algo falla, el anterior
    /// queda intacto.
    static func colocar(_ temporal: URL, en destino: URL) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: destino.path) {
            _ = try fm.replaceItemAt(destino, withItemAt: temporal)
        } else {
            try fm.moveItem(at: temporal, to: destino)
        }
    }

    /// Escribe en el proyecto.json del paquete cuál es su último video. Sin huella (ver `Proyecto.guardar`): con ella, la
    /// 1.1 trataría un video elegido por la persona como el anterior del proyecto y lo mandaría a la Papelera.
    static func recordar(_ video: URL, en paquete: URL) throws {
        let eventos = try Eventos.cargar(paquete.appendingPathComponent("eventos.json"))
        let destino = paquete.appendingPathComponent("proyecto.json")
        var p = try Proyecto.cargar(destino, eventos: eventos)
        p.ultimoVideo = video.path
        p.olvidarHuellaDelVideo()
        try p.guardar(destino)
    }
}

/// Un video que Seer nombra solo, sin panel de guardar (la línea de comandos sin --salida): `nombre.mp4` o el primer
/// nombre libre en `carpeta` (`Exportados.destino`). Nunca reemplaza ni manda a la Papelera un video anterior, tampoco
/// el del mismo proyecto: exportar dos veces deja los dos.
struct VideoDelProyecto {
    var nombre: String
    var carpeta: URL
}
