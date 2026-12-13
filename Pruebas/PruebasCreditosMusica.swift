import Foundation

// Pruebas de los créditos de los instrumentos (`CreditosMusica.swift`): leen `Recursos/Musica` desde #filePath.

private let carpetaMusicaCreditos: URL = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Recursos/Musica")

func pruebasCreditosMusica() {
    let fm = FileManager.default

    prueba("créditos: cada banco con su CREDITOS.md") {
        let carpetas = try fm.contentsOfDirectory(atPath: carpetaMusicaCreditos.path).filter { nombre in
            var esCarpeta: ObjCBool = false
            return fm.fileExists(atPath: carpetaMusicaCreditos.appendingPathComponent(nombre).path, isDirectory: &esCarpeta) && esCarpeta.boolValue
        }
        try igual(Set(carpetas), Set(CreditosMusica.bancos.map(\.carpeta)))
        try igual(CreditosMusica.bancos.count, 6)
        for b in CreditosMusica.bancos {
            for archivo in ["CREDITOS.md", "instrumento.json"] {
                let ruta = carpetaMusicaCreditos.appendingPathComponent("\(b.carpeta)/\(archivo)").path
                guard fm.fileExists(atPath: ruta) else { throw Falla(description: "falta \(b.carpeta)/\(archivo)") }
            }
        }
        for ruta in ["CREDITOS.md", "rhodes/LICENSE"] {
            guard fm.fileExists(atPath: carpetaMusicaCreditos.appendingPathComponent(ruta).path) else {
                throw Falla(description: "falta \(ruta)")
            }
        }
    }

    prueba("créditos: licencias permitidas") {
        for b in CreditosMusica.bancos {
            guard CreditosMusica.licenciasPermitidas.contains(b.licencia) else {
                throw Falla(description: "\(b.carpeta): licencia no permitida: \(b.licencia)")
            }
            let datos = try Data(contentsOf: carpetaMusicaCreditos.appendingPathComponent("\(b.carpeta)/instrumento.json"))
            guard let json = try JSONSerialization.jsonObject(with: datos) as? [String: Any],
                  let licencia = json["licencia"] as? String else {
                throw Falla(description: "\(b.carpeta): instrumento.json sin licencia")
            }
            guard licencia.hasPrefix(b.licencia) else {
                throw Falla(description: "\(b.carpeta): el JSON dice \"\(licencia)\" y el banco \"\(b.licencia)\"")
            }
        }
    }

    prueba("créditos: cada autor CC BY en el texto") {
        let texto = CreditosMusica.texto
        let conCCBY = CreditosMusica.bancos.filter { $0.licencia == "CC BY 4.0" }
        guard !conCCBY.isEmpty else { throw Falla(description: "no hay ningún banco CC BY") }
        for b in conCCBY {
            guard texto.contains(b.autor) else { throw Falla(description: "falta el autor de \(b.nombre)") }
            guard texto.contains(b.nombre) else { throw Falla(description: "falta el nombre \(b.nombre)") }
            guard let enlace = b.enlace, texto.contains(enlace) else { throw Falla(description: "falta el enlace de \(b.nombre)") }
        }
        for frase in ["CC BY 4.0", "https://creativecommons.org/licenses/by/4.0/", "recortadas"] {
            guard texto.contains(frase) else { throw Falla(description: "falta \"\(frase)\" en el texto") }
        }
    }

    prueba("créditos: las muestras del piano eléctrico también bajo CC BY-SA 4.0") {
        let texto = CreditosMusica.texto
        for frase in ["CC BY-SA 4.0", "https://creativecommons.org/licenses/by-sa/4.0/"] {
            guard texto.contains(frase) else { throw Falla(description: "falta \"\(frase)\" en el texto") }
        }
    }

    prueba("créditos: sin raya larga ni promesas") {
        try igual(CreditosMusica.texto.contains("\u{2014}"), false)
        try igual(CreditosMusica.texto.contains("sin dar crédito"), false)
    }
}
