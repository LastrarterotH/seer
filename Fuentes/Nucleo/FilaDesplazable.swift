import Foundation

/// Cuánto hay que desplazar una fila horizontal para ver una celda que va de `inicio` a `fin` (en coordenadas del contenido).
/// `x` es el desplazamiento de ahora, `visible` el ancho que se ve, `contenido` el ancho total y `margen` lo que tapan las
/// flechas de cada lado. Nil si la celda ya cabe entre los márgenes o si no se puede mover más hacia ese lado.
func desplazamientoParaVer(inicio: Double, fin: Double, x: Double, visible: Double, contenido: Double, margen: Double) -> Double? {
    let destino: Double
    if inicio < x + margen {
        destino = inicio - margen
    } else if fin > x + visible - margen {
        destino = fin - visible + margen
    } else {
        return nil
    }
    let acotado = min(max(destino, 0), max(contenido - visible, 0))
    return abs(acotado - x) < 0.5 ? nil : acotado
}
