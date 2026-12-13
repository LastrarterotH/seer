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

private func rectBase(_ p: PosicionCamara, estilo: EstiloCamara, lienzo: CGSize) -> CGRect? {
    let alto = estilo.tamano * lienzo.height
    let ancho = alto * aspectoCamara(estilo.forma)
    let margen = 32 * lienzo.height / 1080
    switch p {
    case .oculta: return nil
    case .grande:
        let a = 0.8 * lienzo.height
        let w = a * aspectoCamara(estilo.forma)
        return CGRect(x: (lienzo.width - w) / 2, y: (lienzo.height - a) / 2, width: w, height: a)
    case .esquina(let e):
        let x = (e == .superiorIzquierda || e == .inferiorIzquierda) ? margen : lienzo.width - margen - ancho
        let y = (e == .superiorIzquierda || e == .superiorDerecha) ? margen : lienzo.height - margen - alto
        return CGRect(x: x, y: y, width: ancho, height: alto)
    }
}

/// Conveniencia con el tiempo de la grabación y el mapa identidad: `disposicionCamara(en: Instante(grabacion: t, final: t), …)`.
func disposicionCamara(en t: Double, bloques: [BloqueCamara], estilo: EstiloCamara, lienzo: CGSize) -> Disposicion {
    disposicionCamara(en: Instante(grabacion: t, final: t), bloques: bloques, estilo: estilo, lienzo: lienzo, mapa: nil)
}

/// `bloques` debe estar ordenado por `inicio` (la búsqueda es binaria, O(log n) más los `.oculta` consecutivos).
/// El bloque activo sale del tiempo de la grabación; la mezcla con el anterior dura `transicion` segundos del
/// video final (acortada si el bloque dura menos allí). `mapa` nil: identidad (aFinal(t) = t).
func disposicionCamara(en instante: Instante, bloques: [BloqueCamara], estilo: EstiloCamara, lienzo: CGSize,
                       mapa: MapaTiempo? = nil) -> Disposicion {
    func aFinal(_ x: Double) -> Double { mapa?.aFinal(x) ?? x }
    return disposicionCamara(en: instante, bloques: bloques, estilo: estilo, lienzo: lienzo,
                             inicioFinal: { aFinal(bloques[$0].inicio) }, finFinal: { aFinal(bloques[$0].fin) })
}

/// Lo mismo con el inicio y el fin de cada bloque ya pasados al video final (`iniciosFinal[k]` y `finesFinal[k]` son
/// `mapa.aFinal` de `bloques[k].inicio` y `.fin`): el Motor los calcula una vez y no por cuadro. La transición sigue
/// acortada como siempre, a lo que dura el bloque en el video final.
func disposicionCamara(en instante: Instante, bloques: [BloqueCamara], estilo: EstiloCamara, lienzo: CGSize,
                       iniciosFinal: [Double], finesFinal: [Double]) -> Disposicion {
    disposicionCamara(en: instante, bloques: bloques, estilo: estilo, lienzo: lienzo,
                      inicioFinal: { iniciosFinal[$0] }, finFinal: { finesFinal[$0] })
}

private func disposicionCamara(en instante: Instante, bloques: [BloqueCamara], estilo: EstiloCamara, lienzo: CGSize,
                               inicioFinal: (Int) -> Double, finFinal: (Int) -> Double) -> Disposicion {
    let t = instante.grabacion
    let porDefecto = rectBase(.esquina(.inferiorDerecha), estilo: estilo, lienzo: lienzo)!

    // Disposición del bloque k: `.oculta` conserva el rect del anterior con opacidad 0.
    func disposicion(_ k: Int) -> Disposicion {
        var j = k
        while j >= 0 {
            if let r = rectBase(bloques[j].posicion, estilo: estilo, lienzo: lienzo) {
                return Disposicion(rect: r, opacidad: bloques[k].posicion == .oculta ? 0 : 1)
            }
            j -= 1
        }
        return Disposicion(rect: porDefecto, opacidad: bloques[k].posicion == .oculta ? 0 : 1)
    }

    guard !bloques.isEmpty else { return Disposicion(rect: porDefecto, opacidad: 1) }
    var bajo = 0, alto = bloques.count            // primer índice con inicio > t
    while bajo < alto {
        let medio = (bajo + alto) / 2
        if bloques[medio].inicio <= t { bajo = medio + 1 } else { alto = medio }
    }
    let i = bajo - 1
    if i < 0 { return disposicion(0) }
    let actual = disposicion(i)
    let pasado = instante.final - inicioFinal(i)
    let trans = min(bloques[i].transicion, finFinal(i) - inicioFinal(i))
    guard i > 0, trans > 0, pasado < trans else { return actual }
    let e = suave(pasado / trans)
    let ant = disposicion(i - 1)
    func mezcla(_ a: Double, _ b: Double) -> Double { a + (b - a) * e }
    return Disposicion(
        rect: CGRect(x: mezcla(ant.rect.minX, actual.rect.minX), y: mezcla(ant.rect.minY, actual.rect.minY),
                     width: mezcla(ant.rect.width, actual.rect.width), height: mezcla(ant.rect.height, actual.rect.height)),
        opacidad: mezcla(ant.opacidad, actual.opacidad))
}
