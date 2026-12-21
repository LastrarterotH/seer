import Foundation

// El aviso de versión nueva (1.5): una vez al día, si la persona no lo apagó en Ajustes, Seer pregunta a GitHub cuál es la
// última versión publicada. Es la única vez que Seer usa internet: una consulta pública, sin ningún dato de quien la hace.
// Si hay una más nueva, el panel lo dice con un botón que abre su página; Seer no descarga ni instala nada sola.
// Lógica pura, con pruebas.

/// La consulta: la última versión publicada del repositorio de Seer.
let urlUltimaVersion = URL(string: "https://api.github.com/repos/LastrarterotH/seer/releases/latest")!
/// Cada cuánto se pregunta, como máximo.
let intervaloBusquedaVersiones: TimeInterval = 24 * 60 * 60

/// Una versión publicada: su número ("1.6") y su página.
struct VersionPublicada: Equatable {
    var numero: String
    var pagina: URL
}

/// Los números de una versión: "v1.6.2" o "1.6" → [1, 6, 2] / [1, 6]. nil si no es una versión.
func partesVersion(_ s: String) -> [Int]? {
    var t = s.trimmingCharacters(in: .whitespaces)
    if t.hasPrefix("v") || t.hasPrefix("V") { t.removeFirst() }
    let partes = t.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
    guard !partes.isEmpty, partes.count <= 4, partes.allSatisfy({ $0 != nil && $0! >= 0 }) else { return nil }
    return partes.map { $0! }
}

/// Si `publicada` es más nueva que `actual` (1.10 es más nueva que 1.9; 1.5 y 1.5.0 son la misma).
func esMasNueva(_ publicada: String, que actual: String) -> Bool {
    guard let a = partesVersion(publicada), let b = partesVersion(actual) else { return false }
    for k in 0..<max(a.count, b.count) {
        let x = k < a.count ? a[k] : 0, y = k < b.count ? b[k] : 0
        if x != y { return x > y }
    }
    return false
}

/// Lee la respuesta de GitHub: `tag_name` y `html_url`. La página tiene que ser de este repositorio en github.com (lo que se
/// abre en el navegador nunca sale de ahí). nil si no se entiende, si es un borrador o una versión preliminar.
func leerUltimaVersion(_ datos: Data) -> VersionPublicada? {
    guard let o = try? JSONSerialization.jsonObject(with: datos) as? [String: Any],
          let etiqueta = o["tag_name"] as? String, let pagina = o["html_url"] as? String,
          let url = URL(string: pagina), url.scheme == "https", url.host == "github.com",
          url.path.hasPrefix("/LastrarterotH/seer/releases/"),
          partesVersion(etiqueta) != nil else { return nil }
    if (o["draft"] as? Bool) == true || (o["prerelease"] as? Bool) == true { return nil }
    var numero = etiqueta
    if numero.hasPrefix("v") || numero.hasPrefix("V") { numero.removeFirst() }
    return VersionPublicada(numero: numero, pagina: url)
}

/// Si toca preguntar: encendido, sin grabar y con un día desde la última respuesta (o nunca).
func tocaBuscarVersion(encendido: Bool, grabando: Bool, ultima: Date?, ahora: Date) -> Bool {
    guard encendido, !grabando else { return false }
    guard let ultima else { return true }
    return ahora.timeIntervalSince(ultima) >= intervaloBusquedaVersiones || ahora < ultima
}

// MARK: Textos

func textoVersionNueva(_ v: VersionPublicada) -> String { L("Hay una versión nueva: \(Marca.nombre) \(v.numero)") }
let textoDescargarVersion = L("Descargar")
let textoAjusteVersiones = L("Buscar versiones nuevas")
let notaAjusteVersiones = L("Una vez al día pregunta a GitHub cuál es la última versión. No envía ningún dato tuyo.")
