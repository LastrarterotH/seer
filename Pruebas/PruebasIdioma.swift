import Foundation

// El idioma (Seer 1.5): el del Mac. Las plantillas, los valores y las traducciones.

func pruebasIdioma() {
    prueba("el idioma sale del primero de los preferidos del Mac") {
        try igual(Idioma.detectar(["es-CL", "en-US"]), .es)
        try igual(Idioma.detectar(["es"]), .es)
        try igual(Idioma.detectar(["en-US", "es-CL"]), .en)
        try igual(Idioma.detectar(["fr-FR"]), .en)
        try igual(Idioma.detectar(["fr-FR", "es-CL"]), .es)                // como elige macOS la carpeta del paquete
        try igual(Idioma.detectar(["de-DE", "en-GB", "es-ES"]), .en)
        try igual(Idioma.detectar([]), .es)
    }

    prueba("los valores van en su lugar, en orden o por número") {
        try igual(rellenar("{} de {}", ["1", "2"]), "1 de 2")
        try igual(rellenar("{2} before {1}", ["a", "b"]), "b before a")
        try igual(rellenar("sin valores", []), "sin valores")
        try igual(rellenar("{} y {}", ["{}", "x"]), "{} y x")            // un valor con "{}" no se vuelve a rellenar
        let n = 17
        let t: TextoES = "\(n) pausas"
        try igual(t.plantilla, "{} pausas")
        try igual(t.valores, ["17"])
    }

    prueba("en español todo queda igual; en inglés, traducido, con la coma decimal como punto") {
        let antes = Idioma.actual
        defer { Idioma.actual = antes }
        Idioma.actual = .es
        try igual(L("Grabar"), "Grabar")
        try igual(L("\(3) zooms elegidos"), "3 zooms elegidos")
        try igual(formatoSegundos(2.5), "2,50 s")
        Idioma.actual = .en
        try igual(L("Grabar"), "Record")
        try igual(L("\(3) zooms elegidos"), "3 zooms selected")
        try igual(L("Algo que no está traducido"), "Algo que no está traducido")
        try igual(formatoSegundos(2.5), "2.50 s")
        try igual(formatoVelocidad(1.5), "×1.5")
        try igual(textoActivados(.tapar, 1, false), "Cover turned off: it hides nothing")
    }

    prueba("cada traducción lleva los mismos valores que su plantilla") {
        for (es, en) in traduccionesIngles {
            let a = es.components(separatedBy: "{}").count, b = en.components(separatedBy: "{}").count
            if en.contains("{1}") { continue }
            try esperar(a == b, "«\(es)» → «\(en)»")
        }
    }
}
