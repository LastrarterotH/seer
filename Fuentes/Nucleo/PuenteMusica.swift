// El único archivo de Fuentes/ que importa el motor de música (diseño 8): traduce entre los tipos del módulo y los de
// Seer. Los errores del motor salen como `ErrorPreparador` con una frase que se puede mostrar; el detalle va al registro.

import Foundation
import MotorMusica

/// Un estilo del catálogo, como lo ve Seer.
struct EstiloMusica: Equatable {
    let id: String, nombre: String, version: Int, duracionMinima: Double, descripcion: String
}

/// Los estilos que sabe tocar el motor, en el orden en que se muestran.
let catalogoMusica: [EstiloMusica] = CatalogoMusica.estilos.map {
    EstiloMusica(id: $0.id, nombre: $0.nombre, version: $0.version, duracionMinima: $0.duracionMinima,
                 descripcion: $0.descripcion)
}

/// El estilo del catálogo con ese id; nil si no existe (también con "", el de una receta que no lo traía).
func estiloMusica(_ id: String) -> EstiloMusica? { catalogoMusica.first { $0.id == id } }

enum PuenteMusica {
    /// Las muestras que `build.sh` copia dentro de la app.
    static var muestrasDeLaApp: URL {
        (Bundle.main.resourceURL ?? Bundle.main.bundleURL).appendingPathComponent("Musica")
    }

    /// Solo planea, sin renderizar ni leer muestras: el segundo en que empieza la cadencia final.
    static func inicioCadencia(_ a: ArchivoMusica) throws -> Double {
        do { return try GeneradorMusica.inicioCadencia(pedido(a)) } catch { throw traducir(error, a) }
    }

    /// Genera `a` en bloques de 4096 cuadros. Falla con `ErrorPreparador.falla` si `a.version` no es la del catálogo:
    /// el motor solo sabe tocar la versión de hoy (decisión 26). Un error que lance `entregar` sale tal cual.
    static func generar(_ a: ArchivoMusica, muestras: URL,
                        entregar: (UnsafePointer<Float>, UnsafePointer<Float>, Int) throws -> Void,
                        cancelado: () -> Bool) throws {
        guard let e = estiloMusica(a.estilo) else {
            NSLog("Seer: no hay estilo de música '\(a.estilo)' en el catálogo")
            throw ErrorPreparador.estiloNoDisponible
        }
        guard e.version == a.version else {
            NSLog("Seer: se pidió \(a.estilo) v\(a.version) y el catálogo tiene la v\(e.version)")
            throw ErrorPreparador.versionNoDisponible
        }
        do {
            _ = try GeneradorMusica.generar(pedido(a), muestras: muestras, entregar: entregar, cancelado: cancelado)
        } catch {
            throw traducir(error, a)
        }
    }

    private static func pedido(_ a: ArchivoMusica) -> PedidoMusica {
        PedidoMusica(estilo: a.estilo, semilla: UInt64(a.semilla), cuadros: a.cuadros)
    }

    /// Los errores del motor pasan a `ErrorPreparador`; los demás (los de `entregar`) salen tal cual.
    private static func traducir(_ error: Error, _ a: ArchivoMusica) -> Error {
        guard let e = error as? ErrorMusica else { return error }
        if e == .cancelado { return ErrorPreparador.cancelado }
        NSLog("Seer: el motor de música falló con \(a.nombre): \(e)")
        switch e {
        case .estiloDesconocido: return ErrorPreparador.estiloNoDisponible
        case .muestras: return ErrorPreparador.faltanMuestras
        case .estiloMalArmado, .largoInvalido, .cancelado: return ErrorPreparador.noSeGenero
        }
    }
}
