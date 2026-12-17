import Foundation

// Las uniones que deja lo cortado en la línea de tiempo (decisión 1 de Seer 1.2). La línea muestra el video final: lo
// cortado no ocupa lugar y en su lugar queda una marca chica, la costura, que se elige con un clic y se recupera con el
// menú. Lógica pura: la barra Contenido la dibuja y la toca tal cual.

/// Una unión: dónde queda en el video final, los pedazos cortados seguidos que la forman (índices de `contenido`, los
/// mismos que usa la selección `.pedazo(i)`) y cuánto suman en la grabación.
struct Costura: Equatable {
    var tFinal: Double
    var pedazos: [Int]
    var duracion: Double
}

/// Una costura por cada tanda de pedazos cortados seguidos: al comienzo (en 0), entre tramos o al final (en
/// `mapa.duracionFinal`). Recorre `contenido` tal cual (el proyecto lo guarda normalizado), así sus índices son los de la
/// selección.
func costuras(contenido: [Pedazo], mapa: MapaTiempo) -> [Costura] {
    var resultado: [Costura] = []
    var actual: Costura?
    for (i, p) in contenido.enumerated() {
        if p.cortado {
            if actual == nil { actual = Costura(tFinal: mapa.aFinal(p.inicio), pedazos: [], duracion: 0) }
            actual?.pedazos.append(i)
            actual?.duracion += p.fin - p.inicio
        } else if let c = actual {
            resultado.append(c)
            actual = nil
        }
    }
    if let c = actual { resultado.append(c) }
    return resultado
}

/// false si el bloque (segundos de la grabación) queda entero dentro de un corte: sus dos bordes caen en la misma unión.
func bloqueVisible(inicio: Double, fin: Double, mapa: MapaTiempo) -> Bool {
    mapa.aFinal(inicio) != mapa.aFinal(fin)
}

/// La costura cuya marca cubre `x`: a menos de `umbral` pt de la unión (el mismo umbral que los límites de los pedazos),
/// la más cercana y, en un empate, la primera. nil si no hay.
func costuraBajo(x: Double, costuras: [Costura], vista: VistaLinea, umbral: Double = 6) -> Int? {
    var mejor: (i: Int, distancia: Double)?
    for (i, c) in costuras.enumerated() {
        let d = abs(vista.xFinal(c.tFinal) - x)
        guard d < umbral else { continue }
        if let m = mejor, m.distancia <= d { continue }
        mejor = (i, d)
    }
    return mejor?.i
}

/// La pastilla de la tijera que marca un corte en la barra Contenido, en pt.
let pastillaCostura = (ancho: 18.0, alto: 14.0)

/// A qué distancia de la unión se toca la marca de un corte, según la altura del puntero en la barra: sobre la pastilla de
/// la tijera (que empieza en `arribaPastilla`, desde arriba de la barra) se toca la pastilla entera, y un punto más por
/// lado porque se dibuja en el píxel entero más cercano a la unión; más abajo, sobre la línea, vale el umbral de los
/// límites de los pedazos.
func umbralCostura(y: Double, arribaPastilla: Double, umbral: Double = 6) -> Double {
    y >= arribaPastilla && y < arribaPastilla + pastillaCostura.alto ? max(umbral, pastillaCostura.ancho / 2 + 1) : umbral
}

/// La costura de la que es parte el pedazo cortado `i` (con toda su tanda de cortados seguidos); nil si `i` no existe o
/// no está cortado. "Recuperar" de la fila y ⌫ recuperan esa costura entera, como el menú de la marca.
func costuraDe(_ i: Int, contenido: [Pedazo], mapa: MapaTiempo) -> Costura? {
    guard contenido.indices.contains(i), contenido[i].cortado else { return nil }
    return costuras(contenido: contenido, mapa: mapa).first { $0.pedazos.contains(i) }
}

extension Proyecto {
    /// Recupera todos los pedazos de la costura en un solo cambio (un paso de deshacer). No une pedazos: los índices de
    /// la selección siguen valiendo.
    mutating func recuperar(_ c: Costura) {
        for i in c.pedazos where contenido.indices.contains(i) { contenido[i].cortado = false }
    }
}
