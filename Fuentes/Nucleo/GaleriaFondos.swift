import Foundation

// Lo que la galería de la pestaña Fondo sabe sin dibujar nada: sus categorías (`CATS` de la maqueta, sin "Tu Mac"), los
// fondos de cada una, el nombre de un fondo, la categoría de un id, la que se ve al abrir la pestaña y "Uno al azar".

/// Las cápsulas de la galería, en el orden de la maqueta.
enum CategoriaGaleria: String, CaseIterable {
    case favoritos, aurora, ondas, noche

    var nombre: String {
        switch self {
        case .favoritos: L("Favoritos")
        case .aurora: L("Aurora")
        case .ondas: L("Ondas")
        case .noche: L("Noche")
        }
    }

    var ayuda: String {
        switch self {
        case .favoritos: L("Pasa el mouse por un fondo y toca la estrella para guardarlo aquí.")
        case .aurora: L("Degradados de malla luminosos. \(Marca.nombre) los dibuja al tamaño del video, sin fotos.")
        case .ondas: L("Capas de ondas con profundidad. \(Marca.nombre) las dibuja al tamaño del video, sin fotos.")
        case .noche: L("Fondos oscuros con cintas de luz, para que la pantalla resalte.")
        }
    }

    /// La categoría propia que le corresponde; Favoritos no tiene.
    fileprivate var propia: CategoriaPropia? {
        switch self {
        case .favoritos: nil
        case .aurora: .aurora
        case .ondas: .ondas
        case .noche: .noche
        }
    }
}

/// La categoría de un id por su prefijo ("aurora:", "ondas:", "noche:"); nil para cualquier otro.
func categoriaDe(_ id: String) -> CategoriaGaleria? {
    guard let dos = id.firstIndex(of: ":") else { return nil }
    switch id[..<dos] {
    case "aurora": return .aurora
    case "ondas": return .ondas
    case "noche": return .noche
    default: return nil
    }
}

/// Los fondos de una categoría en el orden de la maqueta; los favoritos, en el orden guardado y sin los que no existen.
func idsGaleria(_ c: CategoriaGaleria, favoritos: [String]) -> [String] {
    guard let propia = c.propia else { return favoritos.filter { FondosPropios.buscar($0) != nil } }
    return FondosPropios.todos.filter { $0.categoria == propia }.map(\.id)
}

/// El nombre de un fondo de la galería; vacío si el id no existe (nunca se muestra el id crudo).
func nombreGaleria(_ id: String) -> String { FondosPropios.buscar(id)?.nombre ?? "" }

/// La categoría que se ve al abrir la pestaña: la del fondo actual si es de la galería; si no (o si su id no existe),
/// Favoritos, o Aurora si no hay favoritos.
func categoriaInicial(_ fondo: Fondo, favoritos: [String]) -> CategoriaGaleria {
    if case .galeria(let id) = fondo, FondosPropios.buscar(id) != nil, let c = categoriaDe(id) { return c }
    return idsGaleria(.favoritos, favoritos: favoritos).isEmpty ? .aurora : .favoritos
}

/// Uno de `ids` que no sea el actual, elegido con `aleatorio` (de 0 a 1); nil si no queda ninguno.
func fondoAlAzar(entre ids: [String], actual: String?, aleatorio: () -> Double) -> String? {
    let otros = ids.filter { $0 != actual }
    guard !otros.isEmpty else { return nil }
    let i = Int(min(max(aleatorio(), 0), 1) * Double(otros.count))
    return otros[min(i, otros.count - 1)]
}
