import Foundation
import CoreGraphics

/// Dónde y con qué opacidad se dibuja la cámara. Píxeles del lienzo, origen arriba-izquierda.
struct Disposicion: Equatable {
    var rect: CGRect
    var opacidad: Double
}

/// Ancho sobre alto de la cámara: 1 en círculo y cuadrado, 16/9 en redondeado.
func aspectoCamara(_ forma: FormaCamara) -> Double {
    forma == .redondeado ? 16.0 / 9 : 1
}

/// Radio de las esquinas en `rect`: alto/2 en círculo, 0,24·alto en cuadrado, 0,12·alto en redondeado.
func radioCamara(_ forma: FormaCamara, rect: CGRect) -> Double {
    switch forma {
    case .circulo: return rect.height / 2
    case .cuadrado: return 0.24 * rect.height
    case .redondeado: return 0.12 * rect.height
    }
}

/// El lado con que se miden la cámara, su margen, las esquinas y la sombra: el alto, como en la 1.4; en los formatos para
/// redes (9:16 y 4:5, `vertical`), el ancho, para que la cámara ocupe lo mismo que en un 16:9 del mismo ancho corto. En
/// "Como la grabación" sigue siendo el alto aunque la grabación sea más alta que ancha: así se ve igual que en la 1.4.
func ladoDeReferencia(_ lienzo: CGSize, vertical: Bool) -> Double { Double(vertical ? lienzo.width : lienzo.height) }

private func rectBase(_ p: PosicionCamara, estilo: EstiloCamara, lienzo: CGSize, vertical: Bool) -> CGRect? {
    let lado = ladoDeReferencia(lienzo, vertical: vertical)
    let alto = estilo.tamano * lado
    let ancho = alto * aspectoCamara(estilo.forma)
    let margen = 32 * lado / 1080
    switch p {
    case .oculta: return nil
    case .grande:
        // El 80 % del alto, sin pasar del 80 % del ancho (en un cuadro vertical manda el ancho).
        let a = min(0.8 * lienzo.height, 0.8 * lienzo.width / aspectoCamara(estilo.forma))
        let w = a * aspectoCamara(estilo.forma)
        return CGRect(x: (lienzo.width - w) / 2, y: (lienzo.height - a) / 2, width: w, height: a)
    case .esquina(let e):
        let x = (e == .superiorIzquierda || e == .inferiorIzquierda) ? margen : lienzo.width - margen - ancho
        let y = (e == .superiorIzquierda || e == .superiorDerecha) ? margen : lienzo.height - margen - alto
        return CGRect(x: x, y: y, width: ancho, height: alto)
    }
}

/// Conveniencia con el tiempo de la grabación y el mapa identidad: `disposicionCamara(en: Instante(grabacion: t, final: t), …)`.
func disposicionCamara(en t: Double, bloques: [BloqueCamara], estilo: EstiloCamara, lienzo: CGSize,
                       vertical: Bool = false) -> Disposicion {
    disposicionCamara(en: Instante(grabacion: t, final: t), bloques: bloques, estilo: estilo, lienzo: lienzo, mapa: nil,
                      vertical: vertical)
}

/// `bloques` debe estar ordenado por `inicio` (la búsqueda es binaria, O(log n) más los `.oculta` consecutivos).
/// El bloque activo sale del tiempo de la grabación; la mezcla con el anterior dura `transicion` segundos del
/// video final (acortada si el bloque dura menos allí). `mapa` nil: identidad (aFinal(t) = t).
func disposicionCamara(en instante: Instante, bloques: [BloqueCamara], estilo: EstiloCamara, lienzo: CGSize,
                       mapa: MapaTiempo? = nil, vertical: Bool = false) -> Disposicion {
    func aFinal(_ x: Double) -> Double { mapa?.aFinal(x) ?? x }
    return disposicionCamara(en: instante, bloques: bloques, estilo: estilo, lienzo: lienzo, vertical: vertical,
                             inicioFinal: { aFinal(bloques[$0].inicio) }, finFinal: { aFinal(bloques[$0].fin) })
}

/// Lo mismo con el inicio y el fin de cada bloque ya pasados al video final (`iniciosFinal[k]` y `finesFinal[k]` son
/// `mapa.aFinal` de `bloques[k].inicio` y `.fin`): el Motor los calcula una vez y no por cuadro. La transición sigue
/// acortada como siempre, a lo que dura el bloque en el video final.
func disposicionCamara(en instante: Instante, bloques: [BloqueCamara], estilo: EstiloCamara, lienzo: CGSize,
                       iniciosFinal: [Double], finesFinal: [Double], vertical: Bool = false) -> Disposicion {
    disposicionCamara(en: instante, bloques: bloques, estilo: estilo, lienzo: lienzo, vertical: vertical,
                      inicioFinal: { iniciosFinal[$0] }, finFinal: { finesFinal[$0] })
}

/// El bloque de cámara que manda en `instante` y, si está entrando, el anterior y cuánto va de la mezcla (0…1, ya suavizada).
/// Antes del primer bloque manda el primero. nil sin bloques. `bloques` ordenado por `inicio`; el bloque activo sale del
/// tiempo de la grabación y la transición dura `transicion` segundos del video final, acortada a lo que dura el bloque ahí.
func tramoCamara(en instante: Instante, bloques: [BloqueCamara], inicioFinal: (Int) -> Double,
                 finFinal: (Int) -> Double) -> (actual: Int, anterior: Int?, mezcla: Double)? {
    guard !bloques.isEmpty else { return nil }
    let t = instante.grabacion
    var bajo = 0, alto = bloques.count            // primer índice con inicio > t
    while bajo < alto {
        let medio = (bajo + alto) / 2
        if bloques[medio].inicio <= t { bajo = medio + 1 } else { alto = medio }
    }
    let i = bajo - 1
    if i < 0 { return (0, nil, 1) }
    let pasado = instante.final - inicioFinal(i)
    let trans = min(bloques[i].transicion, finFinal(i) - inicioFinal(i))
    guard i > 0, trans > 0, pasado < trans else { return (i, nil, 1) }
    return (i, i - 1, suave(pasado / trans))
}

/// El rect de `a` a `b` en la fracción `e`.
func mezclaRect(_ a: CGRect, _ b: CGRect, _ e: Double) -> CGRect {
    func m(_ x: Double, _ y: Double) -> Double { x + (y - x) * e }
    return CGRect(x: m(a.minX, b.minX), y: m(a.minY, b.minY), width: m(a.width, b.width), height: m(a.height, b.height))
}

private func disposicionCamara(en instante: Instante, bloques: [BloqueCamara], estilo: EstiloCamara, lienzo: CGSize,
                               vertical: Bool, inicioFinal: (Int) -> Double, finFinal: (Int) -> Double) -> Disposicion {
    let porDefecto = rectBase(.esquina(.inferiorDerecha), estilo: estilo, lienzo: lienzo, vertical: vertical)!

    // Disposición del bloque k: `.oculta` conserva el rect del anterior con opacidad 0.
    func disposicion(_ k: Int) -> Disposicion {
        var j = k
        while j >= 0 {
            if let r = rectBase(bloques[j].posicion, estilo: estilo, lienzo: lienzo, vertical: vertical) {
                return Disposicion(rect: r, opacidad: bloques[k].posicion == .oculta ? 0 : 1)
            }
            j -= 1
        }
        return Disposicion(rect: porDefecto, opacidad: bloques[k].posicion == .oculta ? 0 : 1)
    }

    guard let tramo = tramoCamara(en: instante, bloques: bloques, inicioFinal: inicioFinal, finFinal: finFinal) else {
        return Disposicion(rect: porDefecto, opacidad: 1)
    }
    let actual = disposicion(tramo.actual)
    guard let a = tramo.anterior else { return actual }
    let e = tramo.mezcla
    let ant = disposicion(a)
    return Disposicion(rect: mezclaRect(ant.rect, actual.rect, e), opacidad: ant.opacidad + (actual.opacidad - ant.opacidad) * e)
}
