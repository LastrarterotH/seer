import Foundation

/// Escritura de los archivos de la carpeta de soporte (`estilos.json`, `fondos.json`) sin perder nunca uno
/// que Seer no pudo leer: antes de pisarlo se aparta una copia junto a él.
enum ArchivoSoporte {
    /// Escribe `datos` en `url` de forma atómica. Con `apartarAntes`, primero copia el archivo que hay a
    /// "<nombre sin extensión>-sin-leer-<aaaaMMdd-HHmmss>.json" junto a él (con "-2", "-3"… si ya existe).
    /// Apaga `apartarAntes` apenas la copia queda hecha (o si no hay nada que copiar), antes de escribir: si
    /// la escritura falla y se reintenta, el original no se vuelve a copiar. Si la copia falla, sigue encendida.
    static func escribir(_ datos: Data, en url: URL, apartarAntes: inout Bool, ahora: Date = Date()) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if apartarAntes {
            if fm.fileExists(atPath: url.path) {
                let formato = DateFormatter()
                formato.locale = Locale(identifier: "en_US_POSIX")
                formato.dateFormat = "yyyyMMdd-HHmmss"
                let base = "\(url.deletingPathExtension().lastPathComponent)-sin-leer-\(formato.string(from: ahora))"
                var destino = url.deletingLastPathComponent().appendingPathComponent("\(base).json")
                var n = 2
                while fm.fileExists(atPath: destino.path) {
                    destino = url.deletingLastPathComponent().appendingPathComponent("\(base)-\(n).json")
                    n += 1
                }
                try fm.copyItem(at: url, to: destino)
            }
            apartarAntes = false
        }
        try datos.write(to: url, options: .atomic)
    }
}
