import Foundation

/// Qué puntero corresponde a cada parte de la línea. Aparte de AppKit para poder probarlo.
/// `subirBajar`: la línea de un tramo de Música, de la que se tira hacia arriba o hacia abajo.
enum CursorLinea: Equatable { case flecha, estirar, mano, manoCerrada, subirBajar }

/// El puntero según lo que hay bajo el mouse (o lo que se agarró al empezar el gesto, si `arrastrando`).
/// Los bordes y recortes estiran siempre; el bloque es mano, cerrada mientras se arrastra.
func cursorLinea(golpe: GolpeBarra, arrastrando: Bool) -> CursorLinea {
    switch golpe {
    case .borde, .limite, .recorteInicio, .recorteFinal: return .estirar
    case .bloque: return arrastrando ? .manoCerrada : .mano
    case .nada, .pedazo: return .flecha
    }
}
