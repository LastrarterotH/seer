import Foundation

func pruebasCursorLinea() {
    prueba("puntero: borde, límite y recortes estiran") {
        let golpes: [GolpeBarra] = [.borde(0, inicio: true), .limite(1), .recorteInicio, .recorteFinal]
        for g in golpes {
            try igual(cursorLinea(golpe: g, arrastrando: false), .estirar)
            try igual(cursorLinea(golpe: g, arrastrando: true), .estirar)
        }
    }
    prueba("puntero: bloque es mano, cerrada al arrastrar") {
        try igual(cursorLinea(golpe: .bloque(0), arrastrando: false), .mano)
        try igual(cursorLinea(golpe: .bloque(0), arrastrando: true), .manoCerrada)
    }
    prueba("puntero: nada y pedazo son flecha") {
        try igual(cursorLinea(golpe: .nada, arrastrando: false), .flecha)
        try igual(cursorLinea(golpe: .pedazo(2), arrastrando: true), .flecha)
    }
}
