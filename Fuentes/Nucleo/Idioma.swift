import Foundation

// El idioma de Seer (1.5): el del Mac. Con el Mac en español (cualquier variante) todo va en español, que es como está
// escrito el código; con cualquier otro idioma, en inglés (`Ingles.swift`). Cada texto que se ve pasa por `L(...)`, que
// busca su traducción. Los textos con valores adentro se escriben igual, con interpolación: `L("\(n) pausas")` busca
// la plantilla "{} pausas" y pone los valores en su lugar.

enum Idioma: Equatable {
    case es, en

    /// El idioma de Seer en este proceso: el primero de los preferidos del Mac. Las pruebas lo fijan en español, y
    /// `SEER_IDIOMA=en` (o `es`) lo fuerza para fotografiar la interfaz sin cambiar el idioma del Mac.
    nonisolated(unsafe) static var actual: Idioma = {
        switch ProcessInfo.processInfo.environment["SEER_IDIOMA"] {
        case "en": return .en
        case "es": return .es
        default: return detectar()
        }
    }()

    /// Como macOS elige la carpeta de idioma del paquete: el primero de los preferidos que Seer tiene (español o inglés). Así la
    /// app y los paneles del sistema van en el mismo idioma (con francés y después español, los dos en español). Si no hay
    /// ninguno de los dos, inglés.
    static func detectar(_ preferidos: [String] = Locale.preferredLanguages) -> Idioma {
        guard !preferidos.isEmpty else { return .es }
        let elegido = Bundle.preferredLocalizations(from: ["es", "en"], forPreferences: preferidos).first ?? "en"
        return elegido.hasPrefix("es") ? .es : .en
    }

    static var ingles: Bool { actual == .en }
    /// La coma decimal en español, el punto en inglés: "1,5 s" y "1.5 s".
    static var coma: String { ingles ? "." : "," }
    /// Con qué se escriben los miles ("1.630" o "1,630"): en español, como la región del Mac (lo mismo que hacía la 1.4);
    /// en inglés, a la inglesa, para que no se lea "1.630" como un decimal.
    static var formatoNumeros: Locale { ingles ? Locale(identifier: "en") : .current }
}

/// Un texto en español con sus valores: la plantilla lleva "{}" donde iba cada valor.
struct TextoES: ExpressibleByStringInterpolation {
    var plantilla = ""
    var valores: [String] = []

    init(stringLiteral value: String) { plantilla = value }
    init(stringInterpolation i: Interpolacion) { plantilla = i.plantilla; valores = i.valores }

    struct Interpolacion: StringInterpolationProtocol {
        var plantilla = ""
        var valores: [String] = []
        init(literalCapacity: Int, interpolationCount: Int) {}
        mutating func appendLiteral(_ s: String) { plantilla += s }
        mutating func appendInterpolation<T>(_ v: T) {
            plantilla += "{}"
            valores.append(String(describing: v))
        }
    }
}

/// El texto en el idioma de Seer. En español, tal cual; en inglés, su traducción con los valores en su lugar (en orden, o
/// donde diga "{1}", "{2}"… si el inglés los necesita en otro orden). Sin traducción, queda en español.
func L(_ t: TextoES) -> String {
    let plantilla = Idioma.ingles ? (traduccionesIngles[t.plantilla] ?? t.plantilla) : t.plantilla
    return rellenar(plantilla, t.valores)
}

/// Pone los valores en la plantilla: "{1}", "{2}"… por número; si no hay números, cada "{}" en orden.
func rellenar(_ plantilla: String, _ valores: [String]) -> String {
    guard !valores.isEmpty else { return plantilla }
    if plantilla.contains("{1}") {
        var r = plantilla
        for (k, v) in valores.enumerated() { r = r.replacingOccurrences(of: "{\(k + 1)}", with: v) }
        return r
    }
    // Se arma de izquierda a derecha: un valor que traiga "{}" no se vuelve a rellenar.
    let partes = plantilla.components(separatedBy: "{}")
    var r = partes[0]
    for k in 1..<partes.count { r += (k - 1 < valores.count ? valores[k - 1] : "{}") + partes[k] }
    return r
}
