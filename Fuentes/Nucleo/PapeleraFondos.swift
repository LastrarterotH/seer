import Foundation

/// De `nombres` (nombres de archivo de copias en `Fondos`), los que aparecen en el texto de algún `proyecto.json`
/// de las subcarpetas inmediatas de `raices` (ocultas incluidas: ante la duda, la copia se queda) o de los paquetes
/// de `fuera` (los abiertos fuera de las raíces, `ProyectosFuera.paquetes()`). Una carpeta sin `proyecto.json` se salta.
/// Devuelve nil si una raíz no existe (por ejemplo, un disco desmontado), si `fuera` es nil (algún paquete de afuera no
/// se pudo ubicar) o si algo existe y no se puede leer: esa vez no se manda nada a la Papelera.
func copiasUsadasEnGrabaciones(_ nombres: Set<String>, raices: [URL], fuera: [URL]? = []) -> Set<String>? {
    guard let fuera else { return nil }
    let gestor = FileManager.default
    var usadas = Set<String>()
    var carpetas = fuera
    for raiz in raices {
        guard gestor.fileExists(atPath: raiz.path) else { return nil }
        guard let subcarpetas = try? gestor.contentsOfDirectory(at: raiz, includingPropertiesForKeys: nil, options: []) else {
            return nil
        }
        carpetas += subcarpetas
    }
    for carpeta in carpetas {
        let proyecto = carpeta.appendingPathComponent("proyecto.json")
        guard gestor.fileExists(atPath: proyecto.path) else { continue }
        guard let datos = try? Data(contentsOf: proyecto) else { return nil }
        for nombre in nombres where !usadas.contains(nombre) {
            if datos.range(of: Data(nombre.utf8)) != nil { usadas.insert(nombre) }
        }
    }
    return usadas
}

/// Decide cuáles copias de `Fondos` van a la Papelera: solo las que ya nadie usa. Solo en el hilo principal.
/// Los cierres `usosEnMemoria` y `enLaLista` se leen en el momento de `revisar`. Se comparan por nombre de archivo.
final class PapeleraFondos {
    private let carpetaFondos: URL
    private let usosEnMemoria: () -> Set<String>
    private let enLaLista: () -> Set<String>
    private let mandar: (URL) throws -> Void

    init(carpetaFondos: URL, usosEnMemoria: @escaping () -> Set<String>, enLaLista: @escaping () -> Set<String>,
         mandar: @escaping (URL) throws -> Void) {
        self.carpetaFondos = carpetaFondos
        self.usosEnMemoria = usosEnMemoria
        self.enLaLista = enLaLista
        self.mandar = mandar
    }

    private static func normalizada(_ url: URL) -> URL { url.standardizedFileURL.resolvingSymlinksInPath() }

    /// Las de `salieron` que existen directamente dentro de `carpetaFondos` (rutas estandarizadas y con los enlaces
    /// resueltos en los dos lados, así que /var y /private/var dan lo mismo). Solo archivos regulares: una carpeta
/// o lo que sale de `Fondos` no es candidata.
    func candidatas(_ salieron: [ImagenReciente]) -> [URL] {
        let fondos = Self.normalizada(carpetaFondos)
        var vistas = Set<String>()
        var resultado: [URL] = []
        for imagen in salieron {
            let url = Self.normalizada(URL(fileURLWithPath: imagen.ruta))
            guard url.deletingLastPathComponent().path == fondos.path,
                  (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
                  vistas.insert(url.path).inserted else { continue }
            resultado.append(url)
        }
        return resultado
    }

    /// Manda las candidatas que no están en `usadasEnGrabaciones` (nil: no manda ninguna), ni en memoria, ni en la lista
    /// ahora. Los conjuntos pueden traer nombres o rutas completas: se compara por nombre. Si `mandar` lanza, la copia se queda, se anota y sigue con las demás. Devuelve las que mandó.
    @discardableResult
    func revisar(_ candidatas: [URL], usadasEnGrabaciones: Set<String>?) -> [URL] {
        guard let enGrabaciones = usadasEnGrabaciones else { return [] }
        let ocupadas = Set(enGrabaciones.union(usosEnMemoria()).union(enLaLista()).map { URL(fileURLWithPath: $0).lastPathComponent })
        var mandadas: [URL] = []
        for url in candidatas where !ocupadas.contains(url.lastPathComponent) {
            do {
                try mandar(url)
                mandadas.append(url)
            } catch {
                NSLog("\(Marca.nombre): no pude mandar a la Papelera \(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        return mandadas
    }
}
