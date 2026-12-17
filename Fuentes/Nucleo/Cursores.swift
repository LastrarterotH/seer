import Foundation
import CoreGraphics

struct ImagenCursor {
    var imagen: CGImage
    /// Punta (hotspot) en píxeles de `imagen`, origen arriba a la izquierda, incluido el margen.
    var punta: CGPoint
}

/// Arte de cursores: cada dibujo del catálogo se rasteriza con CoreGraphics (con su sombra) una vez por
/// tamaño, y el aro del pulso de clic.
///
/// Las cachés son `NSCache` (con tope) y los trazados interpretados van en una tabla bajo un candado:
/// la vista previa y la exportación piden cursores a la vez.
enum ArteCursor {
    /// Una unidad de la caja de 32 mide 1/1,15 pt: la flecha de 23 unidades mide 20 pt a 1×.
    static let puntosPorUnidad = 1 / 1.15
    /// Margen por lado de `imagen`, en unidades de la caja (halo, contorno y sombra).
    static let margenUnidades = 4.0
    private static let radioAnillo = 32.0

    private final class Caja<T> { let valor: T; init(_ v: T) { valor = v } }

    private static let candado = NSLock()
    /// Un dibujo interpretado: sus capas y, si no se pudo interpretar, la punta de la flecha que se dibuja en su lugar.
    private struct Interpretado { let capas: [CapaTrazo]; let punta: CGPoint? }
    private static var trazados: [String: Interpretado] = [:]
    private static let cacheImagenes = crearCache(Caja<ImagenCursor>.self)
    private static let cacheIconos = crearCache(Caja<CGImage>.self)
    private static let cacheAnillo = crearCache(Caja<CGImage>.self)
    private static let cacheDiscoOnda = crearCache(Caja<CGImage>.self)
    private static let cacheAroOnda = crearCache(Caja<CGImage>.self)
    static let radioDiscoOnda = 34.5       // 1,5 · 23: el disco a su máximo
    private static let grosorAroOnda = 1.35

    private static func crearCache<T: AnyObject>(_ tipo: T.Type) -> NSCache<NSString, T> {
        let c = NSCache<NSString, T>()
        c.countLimit = 128
        return c
    }

    /// El dibujo a `escala` px por punto, con su sombra y 4 unidades de margen. De la caché.
    static func imagen(_ dibujo: DibujoCursor, escala: Double) -> ImagenCursor {
        let clave = "\(dibujo.clave)|\(escala)" as NSString
        if let c = cacheImagenes.object(forKey: clave) { return c.valor }
        let px = puntosPorUnidad * escala          // píxeles por unidad de la caja
        let lado = max(1, Int(((CatalogoCursores.caja + 2 * margenUnidades) * px).rounded()))
        let ctx = contexto(ancho: lado, alto: lado)
        ctx.translateBy(x: CGFloat(margenUnidades * px), y: CGFloat(margenUnidades * px))
        ctx.scaleBy(x: CGFloat(px), y: CGFloat(px))
        let interpretado = interpretar(dibujo)
        pintar(interpretado, en: ctx, pxPorUnidad: px)
        let punta = interpretado.punta ?? dibujo.punta
        let r = ImagenCursor(imagen: ctx.makeImage()!,
                             punta: CGPoint(x: (Double(punta.x) + margenUnidades) * px,
                                            y: (Double(punta.y) + margenUnidades) * px))
        cacheImagenes.setObject(Caja(r), forKey: clave)
        return r
    }

    /// Solo la caja de 32 a `ladoPixeles` x `ladoPixeles`, para los íconos del panel. De la caché. Lleva la sombra del cursor
    /// salvo que se pida sin ella: a un píxel por unidad la sombra es un borrón gris que ensucia el dibujo.
    ///
    /// `calzado` es para las pantallas sin Retina, donde el dibujo mide lo mismo que la grilla de píxeles: prueba el dibujo
    /// corrido en cuartos de píxel (hasta medio píxel para cada lado) y se queda con la posición en que sus bordes caen
    /// mejor sobre los píxeles, la de más contraste entre vecinos (`nitidez`). El dibujo es el mismo; solo cambia dónde cae.
    static func icono(_ dibujo: DibujoCursor, ladoPixeles: Int, sombra: Bool = true, calzado: Bool = false) -> CGImage {
        let clave = "\(dibujo.clave)|i\(ladoPixeles)\(sombra ? "" : "|sin")\(calzado ? "|calzado" : "")" as NSString
        if let c = cacheIconos.object(forKey: clave) { return c.valor }
        let lado = max(1, ladoPixeles)
        let px = Double(lado) / CatalogoCursores.caja
        let interpretado = interpretar(dibujo)
        func dibujar(_ dx: Double, _ dy: Double) -> (imagen: CGImage, nitidez: Double) {
            let ctx = contexto(ancho: lado, alto: lado)
            ctx.translateBy(x: CGFloat(dx), y: CGFloat(dy))
            ctx.scaleBy(x: CGFloat(px), y: CGFloat(px))
            pintar(interpretado, en: ctx, pxPorUnidad: px, sombra: sombra)
            return (ctx.makeImage()!, calzado ? nitidez(ctx) : 0)
        }
        var mejor = dibujar(0, 0)
        if calzado {
            let corrimientos = [-0.5, -0.25, 0, 0.25]
            for dy in corrimientos {
                for dx in corrimientos where dx != 0 || dy != 0 {
                    let otro = dibujar(dx, dy)
                    // Tiene que ganar por algo (1 %): con un dibujo sin bordes rectos todas las posiciones dan casi lo mismo
                    // y se queda en su lugar.
                    if otro.nitidez > mejor.nitidez * 1.01 { mejor = otro }
                }
            }
        }
        cacheIconos.setObject(Caja(mejor.imagen), forKey: clave)
        return mejor.imagen
    }

    /// Cuánto contraste hay entre píxeles vecinos de lo dibujado en `ctx`: la suma de los cuadrados de las diferencias, en
    /// los cuatro canales. Un borde que cae justo entre dos píxeles da un salto entero; el mismo borde a medio píxel lo
    /// reparte en dos saltos a medias, que suman la mitad.
    private static func nitidez(_ ctx: CGContext) -> Double {
        guard let datos = ctx.data else { return 0 }
        let ancho = ctx.width, alto = ctx.height, fila = ctx.bytesPerRow
        let p = datos.bindMemory(to: UInt8.self, capacity: fila * alto)
        var suma = 0.0
        for y in 0..<alto {
            for x in 0..<ancho {
                let i = y * fila + x * 4
                for c in 0..<4 {
                    if x + 1 < ancho { let d = Double(p[i + c]) - Double(p[i + 4 + c]); suma += d * d }
                    if y + 1 < alto { let d = Double(p[i + c]) - Double(p[i + fila + c]); suma += d * d }
                }
            }
        }
        return suma
    }

    static func anillo(escala: Double) -> CGImage {
        let clave = "\(escala)" as NSString
        if let a = cacheAnillo.object(forKey: clave) { return a.valor }
        let lado = max(2, Int((2 * radioAnillo * escala).rounded()))
        let ctx = contexto(ancho: lado, alto: lado)
        ctx.scaleBy(x: escala, y: escala)
        let centro = CGPoint(x: radioAnillo, y: radioAnillo)
        let r = radioAnillo - 2.5     // el borde oscuro llega a 31,75 pt: el aro cabe entero
        let aro = CGPath(ellipseIn: CGRect(x: centro.x - r, y: centro.y - r, width: 2 * r, height: 2 * r), transform: nil)
        ctx.addPath(aro); ctx.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.35))
        ctx.setLineWidth(4.5); ctx.strokePath()
        ctx.addPath(aro); ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.setLineWidth(3); ctx.strokePath()
        let img = ctx.makeImage()!
        cacheAnillo.setObject(Caja(img), forKey: clave)
        return img
    }

    /// Los radios de la onda en pt para un progreso 0…1 (decisión 12 de 4B): con eo = 1 - (1 - x)^3, el disco mide
    /// 1,5 · (4 + 19 · eo) y el aro 1,5 · (3 + 10 · eo).
    static func radiosOnda(progreso: Double) -> (disco: Double, aro: Double) {
        let x = min(max(progreso, 0), 1)
        let eo = 1 - pow(1 - x, 3)
        return (disco: 1.5 * (4 + 19 * eo), aro: 1.5 * (3 + 10 * eo))
    }

    /// El disco de la onda a su radio máximo (34,5 pt) a `escala` px por punto. De la caché.
    static func discoOnda(escala: Double) -> CGImage {
        let clave = "\(escala)" as NSString
        if let d = cacheDiscoOnda.object(forKey: clave) { return d.valor }
        let tinta = CGColor(red: 10 / 255, green: 12 / 255, blue: 20 / 255, alpha: 1)
        let lado = max(2, Int((2 * radioDiscoOnda * escala).rounded()))
        let ctx = contexto(ancho: lado, alto: lado)
        let centro = CGPoint(x: Double(lado) / 2, y: Double(lado) / 2)
        let blanco = { (a: CGFloat) in CGColor(red: 1, green: 1, blue: 1, alpha: a) }
        let degradado = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [
            blanco(0.08), blanco(0.42), blanco(0.6), tinta.copy(alpha: 0.3)!,
        ] as CFArray, locations: [0, 0.72, 0.9, 1])!
        ctx.drawRadialGradient(degradado, startCenter: centro, startRadius: 0, endCenter: centro,
                               endRadius: CGFloat(Double(lado) / 2), options: [])
        let img = ctx.makeImage()!
        cacheDiscoOnda.setObject(Caja(img), forKey: clave)
        return img
    }

    /// El aro de la onda: trazo de 1,35 pt centrado en `radio` pt (redondeado a 0,25 pt), a `escala` px por punto, con
    /// el centro en el de la imagen (decisión 7). De la caché, por radio y escala.
    static func aroOnda(radio: Double, escala: Double) -> CGImage {
        let r = max(0.25, (radio * 4).rounded() / 4)
        let clave = "\(r)|\(escala)" as NSString
        if let a = cacheAroOnda.object(forKey: clave) { return a.valor }
        let lado = max(2, Int((2 * (r + grosorAroOnda / 2) * escala).rounded(.up)) + 2)
        let ctx = contexto(ancho: lado, alto: lado)
        ctx.scaleBy(x: escala, y: escala)
        let c = Double(lado) / escala / 2
        ctx.addEllipse(in: CGRect(x: c - r, y: c - r, width: 2 * r, height: 2 * r))
        ctx.setStrokeColor(CGColor(red: 10 / 255, green: 12 / 255, blue: 20 / 255, alpha: 0.25))
        ctx.setLineWidth(grosorAroOnda); ctx.strokePath()
        let img = ctx.makeImage()!
        cacheAroOnda.setObject(Caja(img), forKey: clave)
        return img
    }

    // MARK: Dibujo

    /// Los trazados del dibujo, interpretados una sola vez. Si no se interpretan (o no dan ninguna capa), la flecha
    /// del Clásico del respaldo con su punta, y un aviso por dibujo (decisión 6).
    private static func interpretar(_ dibujo: DibujoCursor) -> Interpretado {
        candado.lock(); defer { candado.unlock() }
        if let c = trazados[dibujo.clave] { return c }
        var r: Interpretado
        if let capas = try? TrazadosSVG.capas(dibujo.svg), !capas.isEmpty {
            r = Interpretado(capas: capas, punta: nil)
        } else {
            let flecha = DatosCatalogo.respaldo.familia("clasico").dibujos[0]
            NSLog("Seer: el cursor \(dibujo.clave) no se pudo interpretar; se dibuja la flecha del Clásico")
            r = Interpretado(capas: (try? TrazadosSVG.capas(flecha.svg)) ?? [], punta: flecha.punta)
        }
        trazados[dibujo.clave] = r
        return r
    }

    /// Contexto sRGB de 8 bits premultiplicado, con el origen arriba a la izquierda y una unidad por píxel.
    private static func contexto(ancho: Int, alto: Int) -> CGContext {
        let ctx = CGContext(data: nil, width: ancho, height: alto, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setAllowsAntialiasing(true); ctx.setShouldAntialias(true)
        ctx.interpolationQuality = .high
        ctx.translateBy(x: 0, y: CGFloat(alto)); ctx.scaleBy(x: 1, y: -1)
        return ctx
    }

    /// Dibuja el arte con la sombra del catálogo sobre el dibujo entero, en una capa de transparencia.
    /// `ctx` ya está en unidades de la caja; la sombra va en espacio de dispositivo (y hacia arriba),
    /// así que su desplazamiento hacia abajo lleva el signo contrario.
    private static func pintar(_ dibujo: Interpretado, en ctx: CGContext, pxPorUnidad px: Double, sombra: Bool = true) {
        let s = CatalogoCursores.sombra
        ctx.saveGState()
        if sombra {
            ctx.setShadow(offset: CGSize(width: 0, height: -s.dy * px), blur: 2 * s.sigma * px,
                          color: CGColor(red: 0, green: 0, blue: 0, alpha: s.opacidad))
        }
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        TrazadosSVG.dibujar(dibujo.capas, en: ctx)
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }
}
