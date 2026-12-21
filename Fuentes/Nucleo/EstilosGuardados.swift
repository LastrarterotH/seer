import Foundation
import Observation

extension Estilo {
    /// Este estilo con el aspecto de `otro`: todo menos `zoomAutomatico` y `camara.espejo` (decisión 17).
    func conAspecto(de otro: Estilo) -> Estilo {
        var r = otro
        r.zoomAutomatico = zoomAutomatico
        r.camara.espejo = camara.espejo
        return r
    }

    /// El mismo aspecto, con el cursor normalizado (decisión 18): familia efectiva y variante efectiva
    /// (`""` en las familias de sistema).
    func mismoAspecto(que otro: Estilo) -> Bool {
        func normalizado(_ e: Estilo) -> Estilo {
            var r = e
            let familia = CatalogoCursores.familia(e.cursor.nombre)
            r.cursor.nombre = familia.id
            r.cursor.variante = familia.sistema
                ? ""
                : (familia.dibujos.contains { $0.id == e.cursor.variante }
                    ? e.cursor.variante : CatalogoCursores.varianteInicial(familia.id))
            r.zoomAutomatico = Estilo.porDefecto.zoomAutomatico
            r.camara.espejo = Estilo.porDefecto.camara.espejo
            return r
        }
        return normalizado(self) == normalizado(otro)
    }
}

struct EstiloGuardado: Codable, Equatable, Identifiable {
    var id: String
    var nombre: String
    var estilo: Estilo
}

enum ErrorEstilos: Error { case esElDeLasNuevas, noExiste }

/// La biblioteca de estilos guardados: `<carpeta>/estilos.json`. Solo se usa desde el hilo principal.
@Observable final class EstilosGuardados {
    static let idPredeterminado = "predeterminado"
    static let nombreMaximo = 40

    /// Creada solo cuando alguien la nombra: así nada toca la carpeta real antes de tiempo.
    static let compartidos = EstilosGuardados(carpeta: Soporte.carpeta())

    private struct Archivo: Codable {
        var formato: Int
        var paraNuevas: String
        var estilos: [EstiloGuardado]
    }

    @ObservationIgnored private let url: URL
    /// Verdadero si lo que había en el archivo no se leyó entero: la primera escritura lo aparta antes.
    @ObservationIgnored private var apartarAntes = false
    private(set) var estilos: [EstiloGuardado]
    private(set) var paraNuevas: String

    init(carpeta: URL) {
        let archivo = carpeta.appendingPathComponent("estilos.json")
        var apartar = false
        var leidos: [EstiloGuardado] = []
        var marcado: String?
        let datos = try? Data(contentsOf: archivo)
        // Existe y no se pudo abrir (permisos, E/S): se trata como ilegible, para no pisarlo.
        if datos == nil, FileManager.default.fileExists(atPath: archivo.path) { apartar = true }
        if let datos {
            if let raiz = (try? JSONSerialization.jsonObject(with: datos)) as? [String: Any] {
                // Vale si falta o si es exactamente el entero 1; cualquier otra cosa es un formato desconocido.
                if let formato = raiz["formato"], !Self.esElEntero1(formato) { apartar = true }
                var vistos = Set<String>()
                for elemento in (raiz["estilos"] as? [Any]) ?? [] {
                    guard let d = elemento as? [String: Any],
                          let objeto = (d["estilo"] ?? [String: Any]()) as? [String: Any],
                          let bytes = try? JSONSerialization.data(withJSONObject: objeto),
                          let estilo = try? JSONDecoder().decode(Estilo.self, from: bytes)
                    else { apartar = true; continue }
                    var id = (d["id"] as? String) ?? ""
                    if id.isEmpty || vistos.contains(id) { id = Self.idNuevo(); apartar = true }
                    vistos.insert(id)
                    var nombre = (d["nombre"] as? String) ?? ""
                    if nombre.isEmpty { nombre = L("Sin nombre"); apartar = true }
                    leidos.append(EstiloGuardado(id: id, nombre: nombre, estilo: estilo))
                }
                marcado = raiz["paraNuevas"] as? String
            } else {
                apartar = true
            }
        }
        if leidos.isEmpty {
            leidos = [EstiloGuardado(id: Self.idPredeterminado, nombre: L("Predeterminado"), estilo: .porDefecto)]
            if datos != nil { apartar = true }
        }
        if let m = marcado, leidos.contains(where: { $0.id == m }) {
            paraNuevas = m
        } else {
            paraNuevas = leidos[0].id
            if datos != nil { apartar = true }
        }
        url = archivo
        apartarAntes = apartar
        estilos = leidos
    }

    /// Los ids de los estilos con el mismo aspecto que `e`.
    func enUso(_ e: Estilo) -> [String] {
        estilos.filter { $0.estilo.mismoAspecto(que: e) }.map(\.id)
    }

    /// Guarda `e` al final de la lista, sin el zoom automático ni el espejo (decisión 17).
    @discardableResult func guardar(_ e: Estilo, nombre: String) throws -> EstiloGuardado {
        var estilo = e
        estilo.zoomAutomatico = Estilo.porDefecto.zoomAutomatico
        estilo.camara.espejo = Estilo.porDefecto.camara.espejo
        let nuevo = EstiloGuardado(id: Self.idNuevo(), nombre: Self.limpio(nombre) ?? L("Mi estilo"), estilo: estilo)
        estilos.append(nuevo)
        try escribir()
        return nuevo
    }

    func renombrar(_ id: String, a nombre: String) throws {
        guard let i = estilos.firstIndex(where: { $0.id == id }) else { throw ErrorEstilos.noExiste }
        // Sin nombre nuevo o con el mismo de hoy no hay nada que guardar.
        guard let limpio = Self.limpio(nombre), limpio != estilos[i].nombre else { return }
        estilos[i].nombre = limpio
        try escribir()
    }

    /// Decisión 14: deja el estilo en el índice pedido de la lista sin él (recortado a la lista).
    /// Al mismo lugar no escribe.
    func mover(_ id: String, a destino: Int) throws {
        guard let i = estilos.firstIndex(where: { $0.id == id }) else { throw ErrorEstilos.noExiste }
        let j = min(max(destino, 0), estilos.count - 1)
        guard j != i else { return }
        let estilo = estilos.remove(at: i)
        estilos.insert(estilo, at: j)
        try escribir()
    }

    /// Decisión 15: pone en el estilo el aspecto `e`, sin el zoom automático ni el espejo (como `guardar`).
    /// Conserva id, nombre, lugar y marca; con el mismo aspecto de hoy no escribe.
    func actualizar(_ id: String, con e: Estilo) throws {
        guard let i = estilos.firstIndex(where: { $0.id == id }) else { throw ErrorEstilos.noExiste }
        var nuevo = e
        nuevo.zoomAutomatico = Estilo.porDefecto.zoomAutomatico
        nuevo.camara.espejo = Estilo.porDefecto.camara.espejo
        guard !estilos[i].estilo.mismoAspecto(que: nuevo) else { return }
        estilos[i].estilo = nuevo
        try escribir()
    }

    func usarEnNuevas(_ id: String) throws {
        guard estilos.contains(where: { $0.id == id }) else { throw ErrorEstilos.noExiste }
        paraNuevas = id
        try escribir()
    }

    func borrar(_ id: String) throws {
        guard let i = estilos.firstIndex(where: { $0.id == id }) else { throw ErrorEstilos.noExiste }
        guard id != paraNuevas else { throw ErrorEstilos.esElDeLasNuevas }
        estilos.remove(at: i)
        try escribir()
    }

    /// El aspecto del marcado sobre `Estilo.porDefecto`, con el espejo de las preferencias (decisión 21).
    func estiloParaGrabacionNueva(espejo: Bool) -> Estilo {
        let marcado = estilos.first { $0.id == paraNuevas }?.estilo ?? Estilo.porDefecto
        var e = Estilo.porDefecto.conAspecto(de: marcado)
        e.camara.espejo = espejo
        return e
    }

    private static func esElEntero1(_ valor: Any) -> Bool {
        guard let n = valor as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return false }
        return n.doubleValue == 1 && !CFNumberIsFloatType(n)
    }

    private static func idNuevo() -> String { UUID().uuidString.lowercased() }

    /// El nombre sin espacios en los bordes y de hasta 40 caracteres; `nil` si queda vacío.
    private static func limpio(_ nombre: String) -> String? {
        let n = String(nombre.trimmingCharacters(in: .whitespacesAndNewlines).prefix(nombreMaximo))
        return n.isEmpty ? nil : n
    }

    /// Si no se puede escribir, los cambios siguen en memoria mientras Seer esté abierto.
    private func escribir() throws {
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.prettyPrinted, .sortedKeys]
        let datos = try codificador.encode(Archivo(formato: 1, paraNuevas: paraNuevas, estilos: estilos))
        try ArchivoSoporte.escribir(datos, en: url, apartarAntes: &apartarAntes)
    }
}
