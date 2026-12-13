import Foundation
import CoreGraphics
import CoreImage
import ImageIO

/// El fondo del `Motor`: lo dibuja o lo lee, le aplica el desenfoque y nunca falla. Si un fondo ya no está
/// (una imagen borrada, un id de galería que no existe) se usa el de `Estilo.porDefecto`.
/// La única pieza compartida es la caché de fondos base, un `NSCache` (seguro entre hilos).
enum FondoMotor {
    private static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    private static let cache: NSCache<NSString, CGImage> = {
        let c = NSCache<NSString, CGImage>()
        c.countLimit = 6
        return c
    }()

    /// El fondo a tamaño `lienzo`, con su desenfoque si es galería o imagen. Si no se puede dibujar, el de `Estilo.porDefecto`.
    /// Con `cache` en falso no lee ni escribe la caché de fondos (lo usan las miniaturas, para no sacar los del editor).
    static func imagen(_ fondo: Fondo, desenfoque: Double, lienzo: CGSize, carpeta: URL, cache: Bool = true) -> CIImage {
        let completo = CGRect(origin: .zero, size: lienzo)
        if let plano = plano(fondo, lienzo: lienzo) { return plano }
        guard let base = base(fondo, lienzo: lienzo, carpeta: carpeta, cache: cache) else { return respaldo(lienzo: lienzo) }
        // A lo justo para cubrir el lienzo, centrada.
        let s = max(lienzo.width / Double(base.width), lienzo.height / Double(base.height))
        let x = (lienzo.width - Double(base.width) * s) / 2
        let y = (lienzo.height - Double(base.height) * s) / 2
        var img = CIImage(cgImage: base)
            .transformed(by: CGAffineTransform(scaleX: s, y: s).concatenating(CGAffineTransform(translationX: x, y: y)))
        let sigma = min(1, max(0, desenfoque)) * 0.035 * lienzo.height
        if sigma > 0.01 {
            // Se extiende por los bordes antes de desenfocar para que no entre transparente ni oscuro.
            img = img.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: sigma])
        }
        return img.cropped(to: completo)
    }

    /// El fondo base (sin desenfoque) a lo justo para cubrir `lienzo`, de la caché; nil si no se puede dibujar.
    /// Con `cache` en falso se arma de nuevo y no se guarda.
    static func base(_ fondo: Fondo, lienzo: CGSize, carpeta: URL, cache usarCache: Bool = true) -> CGImage? {
        let ancho = Int(lienzo.width.rounded()), alto = Int(lienzo.height.rounded())
        guard let clave = clave(fondo, ancho: ancho, alto: alto, carpeta: carpeta) else { return nil }
        if usarCache, let guardado = cache.object(forKey: clave) { return guardado }
        let nuevo: CGImage?
        switch fondo {
        case .color, .degradado: nuevo = nil
        case .galeria(let id): nuevo = FondosPropios.imagen(id, ancho: ancho, alto: alto)
        case .imagen(let ruta): nuevo = leerImagen(url(ruta, carpeta), cubriendo: lienzo)
        }
        if usarCache, let nuevo { cache.setObject(nuevo, forKey: clave) }
        return nuevo
    }

    /// Solo para pruebas: si la base de `fondo` a `lienzo` está en la caché. No arma ni guarda nada.
    static func enCache(_ fondo: Fondo, lienzo: CGSize, carpeta: URL) -> Bool {
        let ancho = Int(lienzo.width.rounded()), alto = Int(lienzo.height.rounded())
        guard let clave = clave(fondo, ancho: ancho, alto: alto, carpeta: carpeta) else { return false }
        return cache.object(forKey: clave) != nil
    }

    /// La clave de la caché. Una imagen se identifica por la ruta ya resuelta con `carpeta`, la fecha de
    /// modificación y el tamaño del archivo (así un archivo que cambia en su lugar no sirve la copia vieja);
    /// si no se pueden leer sus atributos no hay clave y no se guarda nada.
    private static func clave(_ fondo: Fondo, ancho: Int, alto: Int, carpeta: URL) -> NSString? {
        guard case .imagen(let ruta) = fondo else { return "\(fondo)|\(ancho)x\(alto)" as NSString }
        let destino = url(ruta, carpeta).path
        guard let atributos = try? FileManager.default.attributesOfItem(atPath: destino),
              let fecha = atributos[.modificationDate] as? Date,
              let tamano = (atributos[.size] as? NSNumber)?.int64Value else { return nil }
        return "imagen|\(destino)|\(fecha.timeIntervalSinceReferenceDate)|\(tamano)|\(ancho)x\(alto)" as NSString
    }

    /// Color y degradado siempre; galería si el id existe; imagen si el archivo se puede leer.
    static func disponible(_ fondo: Fondo, carpeta: URL) -> Bool {
        switch fondo {
        case .color, .degradado: return true
        case .galeria(let id): return FondosPropios.buscar(id) != nil
        case .imagen(let ruta):
            guard let fuente = CGImageSourceCreateWithURL(url(ruta, carpeta) as CFURL, nil) else { return false }
            return CGImageSourceGetCount(fuente) > 0 && CGImageSourceGetStatus(fuente) != .statusInvalidData
        }
    }

    // MARK: Piezas

    private static func url(_ ruta: String, _ carpeta: URL) -> URL {
        ruta.hasPrefix("/") ? URL(fileURLWithPath: ruta) : carpeta.appendingPathComponent(ruta)
    }

    /// Lee la imagen a lo justo para cubrir `lienzo` (nunca entera si es más grande), con su orientación y la
    /// transparencia sobre negro. Nunca la agranda: si ya es menor que el lienzo se queda como está.
    private static func leerImagen(_ url: URL, cubriendo lienzo: CGSize) -> CGImage? {
        guard let fuente = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(fuente) > 0,
              let props = CGImageSourceCopyPropertiesAtIndex(fuente, 0, nil) as? [CFString: Any],
              let w0 = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let h0 = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue, w0 > 0, h0 > 0
        else { return nil }
        let giraEjes = [5, 6, 7, 8].contains((props[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1)
        let w = giraEjes ? h0 : w0, h = giraEjes ? w0 : h0
        let s = max(lienzo.width / w, lienzo.height / h)
        let lado = min((max(w, h) * s).rounded(.up), max(w, h))
        let opciones: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: lado,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCache: false]
        guard let leida = CGImageSourceCreateThumbnailAtIndex(fuente, 0, opciones as CFDictionary),
              let ctx = CGContext(data: nil, width: leida.width, height: leida.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let caja = CGRect(x: 0, y: 0, width: leida.width, height: leida.height)
        ctx.setFillColor(CGColor(colorSpace: sRGB, components: [0, 0, 0, 1])!)
        ctx.fill(caja)
        ctx.draw(leida, in: caja)
        return ctx.makeImage()
    }

    private static func color(_ c: RGBA) -> CIColor {
        CIColor(red: c.r, green: c.g, blue: c.b, alpha: c.a, colorSpace: sRGB)!
    }

    /// Color o degradado; nil para los demás. Es lo único que dibuja sin pasar por el respaldo.
    private static func plano(_ fondo: Fondo, lienzo: CGSize) -> CIImage? {
        let completo = CGRect(origin: .zero, size: lienzo)
        switch fondo {
        case .color(let c):
            return CIImage(color: color(c)).cropped(to: completo)
        case .degradado(let a, let b, let angulo):
            // Ángulo estilo CSS (0 = hacia arriba, horario); 135 va de arriba-izquierda a abajo-derecha.
            let r = angulo * .pi / 180
            let dx = sin(r), dy = -cos(r)                       // dirección con y hacia abajo
            let largo = abs(lienzo.width * dx) + abs(lienzo.height * dy)
            let centro = CGPoint(x: lienzo.width / 2, y: lienzo.height / 2)
            let p0 = CGPoint(x: centro.x - dx * largo / 2, y: lienzo.height - (centro.y - dy * largo / 2))
            let p1 = CGPoint(x: centro.x + dx * largo / 2, y: lienzo.height - (centro.y + dy * largo / 2))
            let f = CIFilter(name: "CILinearGradient")!
            f.setValue(CIVector(cgPoint: p0), forKey: "inputPoint0")
            f.setValue(CIVector(cgPoint: p1), forKey: "inputPoint1")
            f.setValue(color(a), forKey: "inputColor0")
            f.setValue(color(b), forKey: "inputColor1")
            return f.outputImage!.cropped(to: completo)
        case .imagen, .galeria:
            return nil
        }
    }

    /// El fondo de `Estilo.porDefecto`, sin volver a pasar por el respaldo: si algún día fuera una galería o una
    /// imagen se usa el degradado de Seer de siempre, así que no hay bucle posible.
    private static func respaldo(lienzo: CGSize) -> CIImage {
        if let p = plano(Estilo.porDefecto.fondo, lienzo: lienzo) { return p }
        let seer = Fondo.degradado(RGBA(r: 0x2B/255.0, g: 0x1E/255.0, b: 0x6B/255.0, a: 1),
                                   RGBA(r: 0x0E/255.0, g: 0x7C/255.0, b: 0x86/255.0, a: 1), angulo: 135)
        return plano(seer, lienzo: lienzo)!
    }
}
