import CoreGraphics

enum Coordenadas {
    /// Pasa un punto global de macOS (origen abajo a la izquierda) al área de la pantalla
    /// grabada (origen arriba a la izquierda, en puntos). `marco` es la pantalla en coordenadas globales.
    static func aArea(global: CGPoint, marco: CGRect) -> CGPoint {
        CGPoint(x: global.x - marco.minX, y: marco.maxY - global.y)
    }
}
