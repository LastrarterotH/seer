import Foundation
import CoreGraphics
import ImageIO

/// Las miniaturas de la galería y de las imágenes propias (decisión 19): 128 × 80 px, hechas fuera del hilo principal y
/// guardadas en memoria (`NSCache`, tope 64). No pasan por la caché de `FondoMotor`, para no sacarle sus fondos. Las de la
/// galería salen de `FondosPropios.imagen` sin grano; las de imágenes se leen con ImageIO a lo justo y se recortan al
/// centro para cubrir. Pedidos y avisos van en el hilo principal.
@MainActor
final class MiniaturasFondo {
    static let compartidas = MiniaturasFondo()

    nonisolated static let ancho = 128, alto = 80

    private let cache: NSCache<NSString, CGImage> = {
        let c = NSCache<NSString, CGImage>()
        c.countLimit = 64
        return c
    }()

    /// Las que se están haciendo, con quienes esperan su aviso: una miniatura nunca se pide dos veces a la vez.
    private var enCurso: [String: [() -> Void]] = [:]
    /// Las que no se pudieron hacer (una copia borrada o ilegible): no se vuelven a intentar mientras la app esté abierta,
    /// así un repintado (por ejemplo, en cada paso de un deslizador) no relanza el trabajo. La celda queda con su fondo.
    private var fallidas: Set<String> = []

    /// 128 × 80 px de un fondo de galería o de imagen; nil mientras se hace (`alTerminar` avisa en el hilo principal), si
    /// ya falló una vez y para un color o un degradado.
    func imagen(_ fondo: Fondo, alTerminar: @escaping () -> Void) -> CGImage? {
        guard let clave = Self.clave(fondo), !fallidas.contains(clave) else { return nil }
        if let lista = cache.object(forKey: clave as NSString) { return lista }
        if enCurso[clave] != nil {
            enCurso[clave]?.append(alTerminar)
            return nil
        }
        enCurso[clave] = [alTerminar]
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let hecha = Self.hacer(fondo)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if let hecha { self.cache.setObject(hecha, forKey: clave as NSString) } else { self.fallidas.insert(clave) }
                    let avisos = self.enCurso.removeValue(forKey: clave) ?? []
                    for aviso in avisos { aviso() }
                }
            }
        }
        return nil
    }

    /// La misma miniatura, hecha en el momento (para `--dibujar`, que no espera avisos).
    func imagenAhora(_ fondo: Fondo) -> CGImage? {
        guard let clave = Self.clave(fondo), !fallidas.contains(clave) else { return nil }
        if let lista = cache.object(forKey: clave as NSString) { return lista }
        let hecha = Self.hacer(fondo)
        if let hecha { cache.setObject(hecha, forKey: clave as NSString) } else { fallidas.insert(clave) }
        return hecha
    }

    private nonisolated static func clave(_ fondo: Fondo) -> String? {
        switch fondo {
        case .galeria(let id): return "galeria|\(id)"
        case .imagen(let ruta): return "imagen|\(ruta)"
        case .color, .degradado: return nil
        }
    }

    private nonisolated static func hacer(_ fondo: Fondo) -> CGImage? {
        switch fondo {
        case .galeria(let id): return FondosPropios.imagen(id, ancho: ancho, alto: alto, grano: false)
        case .imagen(let ruta): return leer(URL(fileURLWithPath: ruta))
        case .color, .degradado: return nil
        }
    }

    /// Lee la imagen a lo justo para cubrir 128 × 80 (nunca entera), con su orientación, y la recorta al centro sobre negro.
    private nonisolated static func leer(_ url: URL) -> CGImage? {
        guard let fuente = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(fuente) > 0,
              let props = CGImageSourceCopyPropertiesAtIndex(fuente, 0, nil) as? [CFString: Any],
              let w0 = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let h0 = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue, w0 > 0, h0 > 0
        else { return nil }
        let giraEjes = [5, 6, 7, 8].contains((props[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1)
        let w = giraEjes ? h0 : w0, h = giraEjes ? w0 : h0
        let s = max(Double(ancho) / w, Double(alto) / h)
        let lado = min((max(w, h) * s).rounded(.up), max(w, h))
        let opciones: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: lado,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCache: false]
        guard let leida = CGImageSourceCreateThumbnailAtIndex(fuente, 0, opciones as CFDictionary),
              let sRGB = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: ancho, height: alto, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: ancho, height: alto))
        let k = max(Double(ancho) / Double(leida.width), Double(alto) / Double(leida.height))
        let dw = Double(leida.width) * k, dh = Double(leida.height) * k
        ctx.interpolationQuality = .high
        ctx.draw(leida, in: CGRect(x: (Double(ancho) - dw) / 2, y: (Double(alto) - dh) / 2, width: dw, height: dh))
        return ctx.makeImage()
    }
}
