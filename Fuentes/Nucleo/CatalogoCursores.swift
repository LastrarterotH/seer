import Foundation
import CoreGraphics

/// Un dibujo de cursor: su arte en SVG (caja de 32) y el punto de la caja que cae sobre el puntero.
struct DibujoCursor: Equatable {
    let familia: String, id: String, nombre: String
    let punta: CGPoint
    let svg: String
    var clave: String { "\(familia)/\(id)" }
}

struct FamiliaCursor: Equatable {
    let id: String, nombre: String, descripcion: String
    /// Verdadero: los dibujos son las formas flecha, mano y texto. Falso: son variantes.
    let sistema: Bool
    let dibujos: [DibujoCursor]
}

/// Las familias leídas de un JSON de cursores, o el respaldo (decisión 4 de menores-4b).
struct DatosCatalogo {
    let familias: [FamiliaCursor]

    /// nil si el texto no es JSON, no trae familias o no trae un "clasico" de sistema con "flecha".
    init?(json: String) {
        guard let crudo = json.data(using: .utf8),
              let raiz = try? JSONSerialization.jsonObject(with: crudo) as? [String: Any],
              let lista = raiz["familias"] as? [[String: Any]] else { return nil }
        var familias: [FamiliaCursor] = []
        for f in lista {
            guard let id = f["id"] as? String, let nombre = f["nombre"] as? String,
                  let descripcion = f["descripcion"] as? String, let sistema = f["sistema"] as? Bool,
                  let dibujos = f["dibujos"] as? [[String: Any]] else { return nil }
            var lista: [DibujoCursor] = []
            for d in dibujos {
                guard let did = d["id"] as? String, let dn = d["nombre"] as? String,
                      let p = d["punta"] as? [Double], p.count == 2, let svg = d["svg"] as? String else { return nil }
                lista.append(DibujoCursor(familia: id, id: did, nombre: dn, punta: CGPoint(x: p[0], y: p[1]), svg: svg))
            }
            if lista.isEmpty { return nil }
            familias.append(FamiliaCursor(id: id, nombre: nombre, descripcion: descripcion, sistema: sistema, dibujos: lista))
        }
        // Sin un Clásico de sistema con su flecha no hay a qué caer: el catálogo entero no sirve.
        guard let clasico = familias.first(where: { $0.id == "clasico" }), clasico.sistema,
              clasico.dibujos.contains(where: { $0.id == "flecha" }) else { return nil }
        self.familias = familias
    }

    private init(familias: [FamiliaCursor]) { self.familias = familias }

    /// Si los datos no se pudieran leer, el motor igual tiene un cursor: la flecha de siempre.
    static let respaldo: DatosCatalogo = {
        let flecha = DibujoCursor(
            familia: "clasico", id: "flecha", nombre: L("Flecha"), punta: CGPoint(x: 8.5, y: 5),
            svg: ##"<g transform="translate(8.5 5) scale(1.15)"><path d="M0,0L0,17L4,13.5L7,20L9.5,19L6.5,12.5L12,12.5Z" fill="none" stroke="#fff" stroke-width="3" stroke-linejoin="round"/><path d="M0,0L0,17L4,13.5L7,20L9.5,19L6.5,12.5L12,12.5Z" fill="#000"/></g>"##)
        return DatosCatalogo(familias: [FamiliaCursor(id: "clasico", nombre: L("Clásico"), descripcion: "", sistema: true, dibujos: [flecha])])
    }()

    /// La familia con ese id; la que falta (también "mac") da el Clásico, por id y no por posición.
    func familia(_ id: String) -> FamiliaCursor {
        familias.first { $0.id == id } ?? familias.first { $0.id == "clasico" }!
    }

    /// El dibujo de este momento: en las familias de sistema, el de la forma (la flecha con `.otra` o con
    /// `siemprePuntero`, y también si la familia no trae esa forma); en las demás, la variante (la primera si
    /// `variante` está vacía o no existe).
    func dibujo(familia id: String, variante: String, forma: FormaCursor, siemprePuntero: Bool) -> DibujoCursor {
        let f = familia(id)
        if f.sistema {
            let nombre = siemprePuntero ? "flecha" : (forma == .otra ? "flecha" : forma.rawValue)
            return f.dibujos.first { $0.id == nombre } ?? f.dibujos.first { $0.id == "flecha" } ?? f.dibujos[0]
        }
        return f.dibujos.first { $0.id == variante } ?? f.dibujos[0]
    }
}

/// Las familias de cursor, leídas una sola vez de `DatosCursores.json`.
enum CatalogoCursores {
    /// La caja de los dibujos, en unidades. Vive aquí y no en los datos (decisión 5).
    static let caja = 32.0
    /// La sombra de los dibujos: desplazamiento hacia abajo, sigma y opacidad. Fija en código (decisión 5);
    /// la página de la huella de `herramientas/cursores/extraer.mjs` copia estos valores.
    static let sombra: (dy: Double, sigma: Double, opacidad: Double) = (dy: 1, sigma: 0.85, opacidad: 0.32)
    static let datos: DatosCatalogo = {
        if let d = DatosCatalogo(json: DatosCursores.json) { return d }
        NSLog("Seer: los datos de cursores no se pudieron leer; se usa solo la flecha del Clásico")
        return .respaldo
    }()
    static var familias: [FamiliaCursor] { datos.familias }

    static func familia(_ id: String) -> FamiliaCursor { datos.familia(id) }

    static func dibujo(familia id: String, variante: String, forma: FormaCursor, siemprePuntero: Bool) -> DibujoCursor {
        datos.dibujo(familia: id, variante: variante, forma: forma, siemprePuntero: siemprePuntero)
    }

    /// El primer dibujo de la familia (el ícono de la fila y la variante al elegirla); `""` en las de sistema.
    static func varianteInicial(_ id: String) -> String {
        let f = familia(id)
        return f.sistema ? "" : f.dibujos[0].id
    }

    /// Una por familia de sistema más cada variante.
    static var aspectos: Int {
        familias.reduce(0) { $0 + ($1.sistema ? 1 : $1.dibujos.count) }
    }
}
