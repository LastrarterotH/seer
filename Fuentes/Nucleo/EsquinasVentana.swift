import Foundation
import CoreGraphics
import CoreImage

/// La esquina redondeada de la ventana grabada en modo Ventana. macOS dibuja las ventanas con esquinas redondeadas
/// (una curva continua, no un arco de círculo) y lo que queda fuera de la curva llega transparente; el video no tiene
/// canal alfa, así que esa parte se guarda negra. Con esta forma el motor deja ver el fondo en su lugar.
struct EsquinaVentana: Codable, Equatable {
    /// Lado del cuadrado medido, en píxeles de la grabación.
    var lado: Int
    /// Alfa de la esquina de arriba a la izquierda (0 transparente, 255 opaco): `lado` × `lado` bytes, fila por fila
    /// desde arriba. Las otras tres esquinas son su reflejo.
    var alfa: Data
    /// Radio del círculo que tiene la misma hondura en la diagonal, en píxeles de la grabación: con él se redondean el
    /// área de la grabación y su sombra.
    var radio: Double

    /// Hasta dónde se mira en cada esquina, en píxeles: la curva de una ventana con barra de herramientas llega a unos
    /// 80 a 2x.
    static let ladoMaximo = 160
}

/// Mide la esquina de una ventana desde el alfa de una foto suya (`alfa(x, y)` de 0 a 255, con y desde arriba).
/// Junta las cuatro esquinas: en cada píxel queda la más transparente. nil si las esquinas son opacas.
func medirEsquinaVentana(ancho: Int, alto: Int, alfa: (Int, Int) -> UInt8) -> EsquinaVentana? {
    let maximo = min(EsquinaVentana.ladoMaximo, ancho / 2, alto / 2)
    guard maximo >= 2 else { return nil }
    func esquina(_ x: Int, _ y: Int) -> UInt8 {
        min(alfa(x, y), alfa(ancho - 1 - x, y), alfa(x, alto - 1 - y), alfa(ancho - 1 - x, alto - 1 - y))
    }
    guard esquina(0, 0) < 255 else { return nil }
    // La curva termina donde el borde de arriba y el de la izquierda ya son opacos; se guarda un píxel más.
    func primeroOpaco(_ valor: (Int) -> UInt8) -> Int { (0..<maximo).first { valor($0) == 255 } ?? maximo }
    let lado = min(maximo, max(primeroOpaco { esquina($0, 0) }, primeroOpaco { esquina(0, $0) }) + 1)
    var bytes = [UInt8](repeating: 255, count: lado * lado)
    for y in 0..<lado { for x in 0..<lado { bytes[y * lado + x] = esquina(x, y) } }
    // Hondura en la diagonal (lo transparente, contando a medias los píxeles del borde). Un círculo de radio R deja
    // R·(1 − 1/√2) de hondura.
    let hondura = (0..<lado).reduce(0.0) { $0 + (1 - Double(bytes[$1 * lado + $1]) / 255) }
    return EsquinaVentana(lado: lado, alfa: Data(bytes), radio: hondura / (1 - 1 / 2.0.squareRoot()))
}

/// Mide la esquina desde una foto de la ventana con canal alfa (la que entrega ScreenCaptureKit).
func medirEsquinaVentana(foto: CGImage) -> EsquinaVentana? {
    let ancho = foto.width, alto = foto.height
    guard ancho > 0, alto > 0,
          let ctx = CGContext(data: nil, width: ancho, height: alto, bitsPerComponent: 8, bytesPerRow: ancho * 4,
                              space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    ctx.draw(foto, in: CGRect(x: 0, y: 0, width: ancho, height: alto))
    guard let datos = ctx.data else { return nil }
    let px = datos.bindMemory(to: UInt8.self, capacity: ancho * alto * 4)
    // La fila 0 del bitmap de un CGContext es la de arriba.
    return medirEsquinaVentana(ancho: ancho, alto: alto) { x, y in px[(y * ancho + x) * 4 + 3] }
}

extension EsquinaVentana {
    /// Máscara gris del tamaño de la grabación (`ancho` × `alto` píxeles, origen abajo a la izquierda como Core Image):
    /// blanca, con la forma de las cuatro esquinas (gris = alfa). nil si los datos no alcanzan.
    func mascara(ancho: Int, alto: Int) -> CIImage? {
        let l = min(lado, ancho / 2, alto / 2)
        guard l > 0, alfa.count >= lado * lado else { return nil }
        var rgba = [UInt8](repeating: 255, count: l * l * 4)
        for y in 0..<l {
            for x in 0..<l {
                let a = alfa[y * lado + x], i = (y * l + x) * 4
                rgba[i] = a; rgba[i + 1] = a; rgba[i + 2] = a
            }
        }
        guard let proveedor = CGDataProvider(data: Data(rgba) as CFData),
              let cg = CGImage(width: l, height: l, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: l * 4,
                               space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                               provider: proveedor, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return nil }
        // Sin manejo de color: el gris tiene que llegar tal cual a la mezcla.
        let base = CIImage(cgImage: cg, options: [.colorSpace: NSNull()])   // fila 0 arriba, borde en x = 0
        let w = CGFloat(ancho), h = CGFloat(alto), lc = CGFloat(l)
        let esquinas = [
            CGAffineTransform(translationX: 0, y: h - lc),                                              // arriba izq.
            CGAffineTransform(scaleX: -1, y: 1).concatenating(CGAffineTransform(translationX: w, y: h - lc)),  // arriba der.
            CGAffineTransform(scaleX: 1, y: -1).concatenating(CGAffineTransform(translationX: 0, y: lc)),      // abajo izq.
            CGAffineTransform(scaleX: -1, y: -1).concatenating(CGAffineTransform(translationX: w, y: lc)),     // abajo der.
        ].map { base.transformed(by: $0) }
        let blanco = CIImage(color: CIColor(red: 1, green: 1, blue: 1)).cropped(to: CGRect(x: 0, y: 0, width: w, height: h))
        return esquinas.reduce(blanco) { $1.composited(over: $0) }
    }
}
