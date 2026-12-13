import Foundation
import CoreGraphics

private func punta(_ clave: String) throws -> CGPoint {
    for f in CatalogoCursores.familias {
        for d in f.dibujos where d.clave == clave { return d.punta }
    }
    throw Falla(description: "no existe el dibujo \(clave)")
}

private func verPunta(_ clave: String, _ x: Double, _ y: Double, linea: Int = #line) throws {
    let p = try punta(clave)
    try cerca(Double(p.x), x, 1e-4, linea: linea)
    try cerca(Double(p.y), y, 1e-4, linea: linea)
}

func pruebasCatalogoCursores() {
    print("Catálogo de cursores")

    prueba("catálogo: las familias de la maqueta") {
        let fam = CatalogoCursores.familias
        try igual(fam.map { $0.id }, ["clasico", "blanco", "tactil", "tecnomante", "aula", "senales", "color"])
        try igual(fam.map { $0.nombre }, ["Clásico", "Blanco", "Táctil", "Tecnomante", "Aula", "Señales", "Color"])
        try igual(CatalogoCursores.aspectos, 27)
        try igual(fam.reduce(0) { $0 + $1.dibujos.count }, 31)
        try igual(fam.map { $0.sistema }, [true, true, false, false, false, false, false])
        func ids(_ f: String) -> [String] { CatalogoCursores.familia(f).dibujos.map { $0.id } }
        try igual(ids("clasico"), ["flecha", "mano", "texto"])
        try igual(ids("blanco"), ["flecha", "mano", "texto"])
        try igual(ids("tactil"), ["gris", "claro", "oscuro"])
        try igual(ids("tecnomante"), ["espada", "varita", "baculo", "pluma", "ojo", "cristal"])
        try igual(ids("aula"), ["lapiz", "tiza", "regla", "varilla", "marcador"])
        try igual(ids("senales"), ["lupa", "linterna", "estrella", "rayo", "bandera"])
        try igual(ids("color"), ["azul", "rojo", "verde", "violeta", "ambar", "rosa"])
        try igual(CatalogoCursores.familia("tecnomante").descripcion,
                  "Blanco, tinta negra y un detalle rojo: la misma familia del ojo de Seer.")
        try igual(CatalogoCursores.familia("tecnomante").dibujos[4].nombre, "Ojo de Seer")
        try igual(CatalogoCursores.caja, 32)
    }

    prueba("catálogo: puntas") {
        try verPunta("clasico/flecha", 8.5, 5)
        try verPunta("clasico/mano", 13.288, 3.872)
        try verPunta("clasico/texto", 16, 16)
        try verPunta("tactil/gris", 16, 16)
        try verPunta("tecnomante/espada", 4.2, 4.2)
        try verPunta("tecnomante/baculo", 5.1899, 5.1899)
        try verPunta("aula/marcador", 4.9778, 3.8465)
        try verPunta("senales/lupa", 8.8669, 8.8669)
        try verPunta("senales/bandera", 3.9172, 3.9172)
    }

    prueba("catálogo: todos los dibujos se interpretan") {
        for f in CatalogoCursores.familias {
            for d in f.dibujos {
                do {
                    let capas = try TrazadosSVG.capas(d.svg)
                    try esperar(!capas.isEmpty, "\(d.clave) no tiene capas")
                } catch let e as ErrorTrazado {
                    throw Falla(description: "\(d.clave): \(e)")
                }
            }
        }
    }

    prueba("catálogo: el dibujo de cada momento") {
        func id(_ f: String, _ v: String, _ forma: FormaCursor, _ p: Bool) -> String {
            CatalogoCursores.dibujo(familia: f, variante: v, forma: forma, siemprePuntero: p).id
        }
        try igual(id("clasico", "", .mano, false), "mano")
        try igual(id("clasico", "", .mano, true), "flecha")
        try igual(id("clasico", "", .otra, false), "flecha")
        try igual(id("blanco", "", .texto, false), "texto")
        try igual(id("tecnomante", "pluma", .texto, false), "pluma")
        try igual(id("tecnomante", "pluma", .mano, true), "pluma")
    }

    prueba("catálogo: familia o variante desconocida") {
        try igual(CatalogoCursores.familia("mac").id, "clasico")
        try igual(CatalogoCursores.familia("nada").id, "clasico")
        try igual(CatalogoCursores.dibujo(familia: "aula", variante: "nada", forma: .flecha, siemprePuntero: false).id, "lapiz")
        try igual(CatalogoCursores.dibujo(familia: "aula", variante: "", forma: .flecha, siemprePuntero: false).id, "lapiz")
        try igual(CatalogoCursores.dibujo(familia: "nada", variante: "x", forma: .mano, siemprePuntero: false).id, "mano")
        try igual(CatalogoCursores.varianteInicial("senales"), "lupa")
        try igual(CatalogoCursores.varianteInicial("blanco"), "")
        try igual(CatalogoCursores.varianteInicial("nada"), "")
    }

    prueba("catálogo: el orden de las familias no importa") {
        // Las familias reales en orden inverso (el Clásico queda último), con los dibujos del Clásico también
        // invertidos (la flecha ya no es el primero) y sin su mano: la forma que falta cae a la flecha por id.
        guard let crudo = DatosCursores.json.data(using: .utf8),
              var raiz = try JSONSerialization.jsonObject(with: crudo) as? [String: Any],
              let lista = raiz["familias"] as? [[String: Any]] else { throw Falla(description: "los datos no se leen") }
        var invertida = Array(lista.reversed())
        for i in invertida.indices where invertida[i]["id"] as? String == "clasico" {
            invertida[i]["dibujos"] = (invertida[i]["dibujos"] as? [[String: Any]] ?? []).reversed().filter { $0["id"] as? String != "mano" }
        }
        raiz["familias"] = invertida
        let json = String(decoding: try JSONSerialization.data(withJSONObject: raiz), as: UTF8.self)
        guard let datos = DatosCatalogo(json: json) else { throw Falla(description: "el JSON invertido no se lee") }
        try igual(datos.familias.first?.id, "color")
        try igual(datos.familias.last?.id, "clasico")
        try igual(datos.familia("mac").id, "clasico")
        try igual(datos.familia("nada").id, "clasico")
        try igual(datos.dibujo(familia: "clasico", variante: "", forma: .mano, siemprePuntero: false).clave, "clasico/flecha")
        try igual(datos.dibujo(familia: "clasico", variante: "", forma: .texto, siemprePuntero: false).clave, "clasico/texto")
        try igual(datos.dibujo(familia: "nada", variante: "", forma: .mano, siemprePuntero: false).clave, "clasico/flecha")
    }

    prueba("catálogo: datos sin Clásico usan el respaldo") {
        try esperar(DatosCatalogo(json: "{") == nil, "un texto que no es JSON")
        try esperar(DatosCatalogo(json: "[]") == nil, "un JSON sin familias")
        try esperar(DatosCatalogo(json: "{\"familias\": []}") == nil, "sin familias")
        let sinClasico = #"{"familias":[{"id":"aula","nombre":"Aula","descripcion":"","sistema":false,"dibujos":[{"id":"lapiz","nombre":"Lápiz","punta":[1,2],"svg":"<g/>"}]}]}"#
        try esperar(DatosCatalogo(json: sinClasico) == nil, "sin la familia clasico")
        let sinFlecha = #"{"familias":[{"id":"clasico","nombre":"Clásico","descripcion":"","sistema":true,"dibujos":[{"id":"mano","nombre":"Mano","punta":[1,2],"svg":"<g/>"}]}]}"#
        try esperar(DatosCatalogo(json: sinFlecha) == nil, "un Clásico sin flecha")
        let respaldo = DatosCatalogo.respaldo
        try igual(respaldo.familias.map(\.id), ["clasico"])
        let real = try punta("clasico/flecha"), flecha = respaldo.familias[0].dibujos[0]
        try igual(flecha.punta, real)
        try igual(flecha.svg, CatalogoCursores.familia("clasico").dibujos.first { $0.id == "flecha" }?.svg ?? "")
        try igual(respaldo.dibujo(familia: "tecnomante", variante: "espada", forma: .flecha, siemprePuntero: false).clave, "clasico/flecha")
    }

    prueba("catálogo: la caja y la sombra viven en el código") {
        guard let crudo = DatosCursores.json.data(using: .utf8),
              let raiz = try JSONSerialization.jsonObject(with: crudo) as? [String: Any] else { throw Falla(description: "los datos no se leen") }
        try esperar(raiz["caja"] == nil, "el JSON trae caja")
        try esperar(raiz["sombra"] == nil, "el JSON trae sombra")
        try igual(CatalogoCursores.sombra.dy, 1)
        try cerca(CatalogoCursores.sombra.sigma, 0.85, 1e-12)
        try cerca(CatalogoCursores.sombra.opacidad, 0.32, 1e-12)
    }
}
