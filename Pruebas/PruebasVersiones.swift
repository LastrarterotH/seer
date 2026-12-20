import Foundation

// El aviso de versión nueva (Seer 1.5): comparar números, leer la respuesta de GitHub, cuándo preguntar y qué guarda.

private func respuesta(_ etiqueta: String, pagina: String = "https://github.com/LastrarterotH/seer/releases/tag/v1.6",
                       borrador: Bool = false, preliminar: Bool = false) -> Data {
    let o: [String: Any] = ["tag_name": etiqueta, "html_url": pagina, "draft": borrador, "prerelease": preliminar,
                            "name": "Seer 1.6", "assets": []]
    return try! JSONSerialization.data(withJSONObject: o)
}

func pruebasVersiones() {
    prueba("los números de una versión y cuál es más nueva") {
        try igual(partesVersion("v1.6.2"), [1, 6, 2])
        try igual(partesVersion("1.5"), [1, 5])
        try igual(partesVersion("1.x"), nil)
        try igual(partesVersion(""), nil)
        try igual(esMasNueva("v1.6", que: "1.5"), true)
        try igual(esMasNueva("1.10", que: "1.9"), true)
        try igual(esMasNueva("1.5.0", que: "1.5"), false)
        try igual(esMasNueva("1.5", que: "1.5"), false)
        try igual(esMasNueva("1.4", que: "1.5"), false)
        try igual(esMasNueva("2", que: "1.9.9"), true)
        try igual(esMasNueva("nueva", que: "1.5"), false)
    }

    prueba("la respuesta de GitHub: solo de este repositorio, sin borradores ni preliminares") {
        try igual(leerUltimaVersion(respuesta("v1.6")),
                  VersionPublicada(numero: "1.6", pagina: URL(string: "https://github.com/LastrarterotH/seer/releases/tag/v1.6")!))
        try igual(leerUltimaVersion(respuesta("v1.6", pagina: "https://ejemplo.com/LastrarterotH/seer/releases/tag/v1.6")), nil)
        try igual(leerUltimaVersion(respuesta("v1.6", pagina: "https://github.com/otra/cosa/releases/tag/v1.6")), nil)
        try igual(leerUltimaVersion(respuesta("v1.6", pagina: "http://github.com/LastrarterotH/seer/releases/tag/v1.6")), nil)
        try igual(leerUltimaVersion(respuesta("v1.6", borrador: true)), nil)
        try igual(leerUltimaVersion(respuesta("v1.6", preliminar: true)), nil)
        try igual(leerUltimaVersion(respuesta("lo-que-sea")), nil)
        try igual(leerUltimaVersion(Data("no es json".utf8)), nil)
    }

    prueba("cuándo se pregunta: encendido, sin grabar y una vez al día") {
        let ahora = Date(timeIntervalSince1970: 2_000_000_000)
        try igual(tocaBuscarVersion(encendido: true, grabando: false, ultima: nil, ahora: ahora), true)
        try igual(tocaBuscarVersion(encendido: false, grabando: false, ultima: nil, ahora: ahora), false)
        try igual(tocaBuscarVersion(encendido: true, grabando: true, ultima: nil, ahora: ahora), false)
        try igual(tocaBuscarVersion(encendido: true, grabando: false, ultima: ahora.addingTimeInterval(-3600), ahora: ahora), false)
        try igual(tocaBuscarVersion(encendido: true, grabando: false, ultima: ahora.addingTimeInterval(-25 * 3600), ahora: ahora), true)
        // Un reloj que se fue para atrás no deja de preguntar para siempre.
        try igual(tocaBuscarVersion(encendido: true, grabando: false, ultima: ahora.addingTimeInterval(3600), ahora: ahora), true)
    }

    prueba("las preferencias: encendido de entrada, y el aviso solo si la publicada es más nueva") {
        try igual(Preferencias().buscarVersiones, true)
        let vieja = try JSONDecoder().decode(Preferencias.self, from: Data(#"{"fps":30}"#.utf8))
        try igual(vieja.buscarVersiones, true)
        var p = Preferencias()
        p.versionPublicada = "1.6"
        p.paginaVersionPublicada = "https://github.com/LastrarterotH/seer/releases/tag/v1.6"
        try igual(p.versionNueva(actual: "1.5")?.numero, "1.6")
        try igual(p.versionNueva(actual: "1.6"), nil)
        p.buscarVersiones = false
        try igual(p.versionNueva(actual: "1.5"), nil)
        p.buscarVersiones = true
        let ida = try JSONDecoder().decode(Preferencias.self, from: JSONEncoder().encode(p))
        try igual(ida.versionNueva(actual: "1.5")?.numero, "1.6")
        try igual(textoVersionNueva(VersionPublicada(numero: "1.6", pagina: urlUltimaVersion)), "Hay una versión nueva: Seer 1.6")
    }
}
