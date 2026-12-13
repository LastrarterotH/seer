import Foundation
import CryptoKit
import Observation

/// Carpeta de soporte de Seer: `~/Library/Application Support/Seer`, creada al primer uso.
enum Soporte {
    static func carpeta() -> URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                 appropriateFor: nil, create: true))
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let carpeta = base.appendingPathComponent("Seer", isDirectory: true)
        try? FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        return carpeta
    }
}

/// Una imagen propia ya copiada a la carpeta de soporte. `nombre` es el del archivo original.
struct ImagenReciente: Codable, Equatable {
    let ruta: String
    let nombre: String
}

enum ErrorBiblioteca: Error {
    case formatoNoAdmitido
    case noSePudoCopiar
}

/// Biblioteca de fondos del usuario: imágenes propias copiadas a `<carpeta>/Fondos`, las últimas
/// usadas y los favoritos, guardados en `<carpeta>/fondos.json`. Solo se usa desde el hilo principal.
@Observable final class BibliotecaFondos {
    static let favoritosIniciales = ["aurora:indigo", "noche:seer", "ondas:oceano"]
    static let formatosAdmitidos: Set<String> = ["png", "jpg", "jpeg", "heic"]
    static let maximoRecientes = 8

    /// Creada solo cuando alguien la nombra: así nada toca la carpeta real antes de tiempo.
    static let compartida = BibliotecaFondos(carpeta: Soporte.carpeta())

    private struct Contenido: Codable {
        var favoritos: [String]
        var recientes: [ImagenReciente]
    }

    private let carpeta: URL
    /// Verdadero si fondos.json existía y no se leyó entero: la primera escritura lo aparta antes.
    @ObservationIgnored private var apartarAntes = false
    private(set) var favoritos: [String]
    private(set) var recientes: [ImagenReciente]
    /// La llaman `quitar` e `importar` después de guardar, con lo que de verdad salió de las recientes.
    @ObservationIgnored var alSalirDeLaLista: (([ImagenReciente]) -> Void)?

    init(carpeta: URL, favoritosIniciales: [String] = BibliotecaFondos.favoritosIniciales) {
        self.carpeta = carpeta
        // Cada clave se lee por separado: la que falta o no se entiende toma su valor inicial.
        favoritos = favoritosIniciales
        recientes = []
        let archivo = carpeta.appendingPathComponent("fondos.json")
        guard let datos = try? Data(contentsOf: archivo) else {
            // Existe y no se pudo abrir (permisos, E/S): se trata como ilegible, para no pisarlo.
            if FileManager.default.fileExists(atPath: archivo.path) { apartarAntes = true }
            return
        }
        guard let raiz = (try? JSONSerialization.jsonObject(with: datos)) as? [String: Any] else {
            apartarAntes = true
            return
        }
        if let f = raiz["favoritos"] {
            if let lista = f as? [String] { favoritos = lista } else { apartarAntes = true }
        }
        if let r = raiz["recientes"] {
            if let lista = r as? [Any] {
                for elemento in lista {
                    if let d = elemento as? [String: Any], let ruta = d["ruta"] as? String, let nombre = d["nombre"] as? String {
                        recientes.append(ImagenReciente(ruta: ruta, nombre: nombre))
                    } else {
                        apartarAntes = true
                    }
                }
            } else {
                apartarAntes = true
            }
        }
    }

    func esFavorito(_ id: String) -> Bool { favoritos.contains(id) }

    func alternarFavorito(_ id: String) {
        if let i = favoritos.firstIndex(of: id) { favoritos.remove(at: i) } else { favoritos.append(id) }
        guardar()
    }

    /// Copia la imagen a `Fondos/<16 hex del SHA-256>.<extensión>` (la misma imagen, la misma copia)
    /// y la deja de primera en las recientes.
    func importar(_ origen: URL) throws -> ImagenReciente {
        let extension_ = origen.pathExtension.lowercased()
        guard Self.formatosAdmitidos.contains(extension_) else { throw ErrorBiblioteca.formatoNoAdmitido }
        let destino: URL
        do {
            let datos = try Data(contentsOf: origen)
            let hash = SHA256.hash(data: datos).map { String(format: "%02x", $0) }.joined().prefix(16)
            let fondos = carpeta.appendingPathComponent("Fondos", isDirectory: true)
            try FileManager.default.createDirectory(at: fondos, withIntermediateDirectories: true)
            destino = fondos.appendingPathComponent("\(hash).\(extension_)")
            if !FileManager.default.fileExists(atPath: destino.path) {
                try datos.write(to: destino, options: .atomic)
            }
        } catch {
            throw ErrorBiblioteca.noSePudoCopiar
        }
        let imagen = ImagenReciente(ruta: destino.path, nombre: origen.lastPathComponent)
        recientes.removeAll { $0.ruta == imagen.ruta }
        recientes.insert(imagen, at: 0)
        var salieron: [ImagenReciente] = []
        if recientes.count > Self.maximoRecientes {
            salieron = Array(recientes.suffix(recientes.count - Self.maximoRecientes))
            recientes.removeLast(salieron.count)
        }
        guardar()
        if !salieron.isEmpty { alSalirDeLaLista?(salieron) }
        return imagen
    }

    /// Quita la ruta de las recientes y guarda; si no está, no hace nada ni escribe.
    func quitar(_ ruta: String) {
        let salieron = recientes.filter { $0.ruta == ruta }
        guard !salieron.isEmpty else { return }
        recientes.removeAll { $0.ruta == ruta }
        guardar()
        alSalirDeLaLista?(salieron)
    }

    /// Las recientes cuya copia sigue en disco.
    func recientesQueExisten() -> [ImagenReciente] {
        recientes.filter { FileManager.default.fileExists(atPath: $0.ruta) }
    }

    private func guardar() {
        // Si no se puede guardar, la sesión sigue con lo que tiene en memoria.
        do {
            let datos = try JSONEncoder().encode(Contenido(favoritos: favoritos, recientes: recientes))
            try ArchivoSoporte.escribir(datos, en: carpeta.appendingPathComponent("fondos.json"), apartarAntes: &apartarAntes)
        } catch {
            NSLog("\(Marca.nombre): no pude guardar fondos.json: \(error.localizedDescription)")
        }
    }
}
