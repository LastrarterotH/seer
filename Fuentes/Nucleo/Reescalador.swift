import CoreGraphics
import CoreImage
import Foundation

/// Agranda o achica una imagen sin ablandarla. Core Image, cuando solo se le pide una transformación, mezcla los cuatro
/// píxeles vecinos (bilineal): al agrandar o achicar texto se pierde cerca de un quinto del contraste de sus bordes, y eso
/// se ve como una imagen blanda. Aquí se usa Lanczos de tres lóbulos, una pasada por eje, y cada píxel de salida se calcula
/// en su posición exacta de la fuente (escala y corrimiento con decimales), sin redondeos ni pasos intermedios.
///
/// El filtro es un kernel de Core Image escrito como texto. Esa forma de escribirlos está marcada como antigua por Apple; si
/// un sistema dejara de aceptarla, `aplicar` usa el Lanczos que trae Core Image (algo más blando al agrandar y con la
/// posición redondeada al píxel).
enum Reescalador {
    /// Solo para las pruebas: usar el camino de respaldo aunque el kernel propio exista.
    nonisolated(unsafe) static var soloRespaldo = false

    /// `fuente` con su parte `recorte` llevada a `destino`, los dos en coordenadas de Core Image. El resultado cubre los
    /// píxeles enteros que tocan `destino` (en el borde sigue la imagen, o su último píxel repetido), para que una máscara
    /// con el borde suavizado no encuentre huecos. Si el tamaño no cambia, los píxeles se copian tal cual, corridos a la
    /// posición entera más cercana.
    ///
    /// Al agrandar, con `afinar` el resultado se corrige para que, reducido otra vez al tamaño de la fuente, dé la fuente
    /// (ver `afinada`): Lanczos solo deja el texto agrandado algo más blando que el original. La corrección entra de a poco:
    /// nada a tamaño real y entera desde el doble. Cerca del tamaño real Lanczos solo ya conserva los bordes, y así un zoom
    /// que arranca no da un salto de nitidez entre un cuadro y el siguiente.
    static func aplicar(_ fuente: CIImage, recorte: CGRect, destino: CGRect, afinar: Bool = true) -> CIImage {
        guard recorte.width > 0, recorte.height > 0, destino.width > 0, destino.height > 0,
              recorte.width.isFinite, recorte.height.isFinite, destino.width.isFinite, destino.height.isFinite,
              recorte.minX.isFinite, recorte.minY.isFinite, destino.minX.isFinite, destino.minY.isFinite else {
            return CIImage.empty()
        }
        let cubre = destino.integral
        let borde = fuente.samplingNearest().clampedToExtent()
        // Mismo tamaño: copia exacta.
        if abs(recorte.width - destino.width) < 0.01, abs(recorte.height - destino.height) < 0.01 {
            let dx = (destino.minX - recorte.minX).rounded(), dy = (destino.minY - recorte.minY).rounded()
            return borde.transformed(by: CGAffineTransform(translationX: dx, y: dy)).cropped(to: cubre)
        }
        guard !soloRespaldo, kernel != nil else { return respaldo(borde, recorte: recorte, destino: destino).cropped(to: cubre) }
        let sx = Double(destino.width / recorte.width), sy = Double(destino.height / recorte.height)
        let peso = min(1, max(sx, sy) - 1)
        let agranda = sx >= 1 && sy >= 1 && peso > 0.02
        if afinar, agranda, let r = afinada(borde, recorte: recorte, destino: destino, cubre: cubre, peso: peso) { return r }
        return lanczos(borde, recorte: recorte, destino: destino, cubre: cubre, acotar: true)
            ?? respaldo(borde, recorte: recorte, destino: destino).cropped(to: cubre)
    }

    /// Agrandar y corregir (una vuelta de retroproyección): se agranda con Lanczos, se reduce el resultado al tamaño de la
    /// fuente, y lo que falte respecto de la fuente se agranda y se suma. Así lo agrandado, visto al tamaño original, vuelve
    /// a ser el original, y a los tamaños intermedios conserva el contraste de los bordes. `peso` (0 a 1) es cuánto de lo
    /// que falta se suma.
    private static func afinada(_ borde: CIImage, recorte: CGRect, destino: CGRect, cubre: CGRect, peso: Double) -> CIImage? {
        guard let resta = resta, let suma = suma else { return nil }
        let sx = Double(destino.width / recorte.width), sy = Double(destino.height / recorte.height)
        func entero(_ v: CGFloat) -> Bool { abs(v - v.rounded()) < 1e-6 }
        // Al doble justo y con los píxeles calzados: cada píxel de la fuente son cuatro de la salida, y la corrección se
        // hace por cuadros de 2 × 2 (el promedio de cada cuadro queda igual al píxel original).
        if abs(sx - 2) < 1e-9, abs(sy - 2) < 1e-9, entero(recorte.minX), entero(recorte.minY), entero(destino.minX), entero(destino.minY),
           entero(recorte.width), entero(recorte.height) {
            guard let grande = lanczos(borde, recorte: recorte, destino: destino, cubre: cubre, acotar: false) else { return nil }
            let aFuente = CGAffineTransform(translationX: -destino.minX, y: -destino.minY)
                .concatenating(CGAffineTransform(scaleX: 0.5, y: 0.5))
                .concatenating(CGAffineTransform(translationX: recorte.minX, y: recorte.minY))
            let vuelta = grande.samplingLinear().transformed(by: aFuente)
            guard let falta = resta.apply(extent: recorte, roiCallback: { _, r in r }, arguments: [borde, vuelta]) else { return nil }
            let ajuste = falta.samplingNearest().transformed(by: aFuente.inverted())
            return suma.apply(extent: cubre, roiCallback: { _, r in r }, arguments: [grande, ajuste, peso])
        }
        // Cualquier otra escala: lo mismo con Lanczos de ida y de vuelta, con margen para que el borde salga bien.
        let margen = 8.0
        let amplio = cubre.insetBy(dx: -(margen * sx).rounded(.up), dy: -(margen * sy).rounded(.up))
        guard let grande = lanczos(borde, recorte: recorte, destino: destino, cubre: amplio, acotar: false) else { return nil }
        let zona = recorte.insetBy(dx: -4, dy: -4).integral
        let zonaEnDestino = CGRect(x: destino.minX + (zona.minX - recorte.minX) * sx, y: destino.minY + (zona.minY - recorte.minY) * sy,
                                   width: zona.width * sx, height: zona.height * sy)
        guard let vuelta = lanczos(grande.samplingNearest().clampedToExtent(), recorte: zonaEnDestino, destino: zona, cubre: zona, acotar: false),
              let falta = resta.apply(extent: zona, roiCallback: { _, r in r }, arguments: [borde, vuelta]),
              let ajuste = lanczos(falta.samplingNearest().clampedToExtent(), recorte: recorte, destino: destino, cubre: cubre, acotar: false)
        else { return nil }
        return suma.apply(extent: cubre, roiCallback: { _, r in r }, arguments: [grande, ajuste, peso])
    }

    /// Lanczos en dos pasadas sobre `imagen`, que ya viene extendida más allá de su borde. `cubre` es la zona de salida que
    /// se calcula; la relación entre fuente y salida la fijan `recorte` y `destino`.
    private static func lanczos(_ imagen: CIImage, recorte: CGRect, destino: CGRect, cubre: CGRect, acotar: Bool) -> CIImage? {
        guard let kernel = kernel else { return nil }
        var imagen = imagen, recorte = recorte
        // Para reducir a menos de la mitad, primero mitades exactas (el promedio de cada cuadro de 2 × 2): el filtro cubre
        // hasta dos píxeles de fuente por cada uno de salida.
        var mitades = 0
        while max(recorte.width / destino.width, recorte.height / destino.height) > 2, mitades < 6 {
            imagen = imagen.samplingLinear().transformed(by: CGAffineTransform(scaleX: 0.5, y: 0.5)).samplingNearest()
            recorte = CGRect(x: recorte.minX / 2, y: recorte.minY / 2, width: recorte.width / 2, height: recorte.height / 2)
            mitades += 1
        }
        // Píxeles de fuente por cada píxel de salida, y el ancho del filtro: al reducir se estira para promediar lo que
        // no cabe.
        let px = Double(recorte.width / destino.width), py = Double(recorte.height / destino.height)
        let ax = max(1, px), ay = max(1, py)
        // Pasada horizontal: las columnas de la salida y las filas de la fuente (con margen para la pasada vertical).
        let ox = Double(recorte.minX) - Double(destino.minX) * px
        let oy = Double(recorte.minY) - Double(destino.minY) * py
        let y0 = (oy + Double(cubre.minY) * py - 8 * ay).rounded(.down), y1 = (oy + Double(cubre.maxY) * py + 8 * ay).rounded(.up)
        let medio = CGRect(x: cubre.minX, y: y0, width: cubre.width, height: y1 - y0)
        guard let horizontal = kernel.apply(extent: medio, roiCallback: { _, r in
            CGRect(x: ox + Double(r.minX) * px - 7 * ax, y: Double(r.minY), width: Double(r.width) * px + 14 * ax, height: Double(r.height))
        }, arguments: [imagen, CIVector(x: 1, y: 0), ox, px, ax, 0.0]) else { return nil }
        // Pasada vertical, ya en la salida. Con `acotar` el resultado queda en 0...1: Lanczos se pasa un poco en los bordes
        // fuertes.
        return kernel.apply(extent: cubre, roiCallback: { _, r in
            CGRect(x: Double(r.minX), y: oy + Double(r.minY) * py - 7 * ay, width: Double(r.width), height: Double(r.height) * py + 14 * ay)
        }, arguments: [horizontal.samplingNearest(), CIVector(x: 0, y: 1), oy, py, ay, acotar ? 1.0 : 0.0])
    }

    /// El camino sin kernel propio: recorte en píxeles enteros, el Lanczos de Core Image y el resto del corrimiento con una
    /// transformación normal. `imagen` ya viene extendida más allá de su borde; quien llama recorta el resultado.
    private static func respaldo(_ imagen: CIImage, recorte: CGRect, destino: CGRect) -> CIImage {
        let sx = Double(destino.width / recorte.width), sy = Double(destino.height / recorte.height)
        let x0 = recorte.minX.rounded(.down), y0 = recorte.minY.rounded(.down)
        let restoX = Double(recorte.minX - x0) * sx, restoY = Double(recorte.minY - y0) * sy
        return imagen.transformed(by: CGAffineTransform(translationX: -x0, y: -y0))
            .applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: sy, kCIInputAspectRatioKey: sx / sy])
            .samplingLinear()
            .transformed(by: CGAffineTransform(translationX: destino.minX - restoX, y: destino.minY - restoY))
    }

    /// Una pasada del filtro sobre un eje. `eje` es (1, 0) para la horizontal y (0, 1) para la vertical; la coordenada de la
    /// fuente en ese eje es `origen + destino * paso` (el centro del píxel n está en n + 0,5). `ancho` estira el filtro al
    /// reducir. Con `acotar` en 1 el resultado se limita a lo que vale un color con su transparencia ya multiplicada: la
    /// transparencia entre 0 y 1 y cada color entre 0 y la transparencia.
    private static let texto = """
    float pesoLanczos(float x, float ancho) {
        x = abs(x) / ancho;
        if (x < 0.0001) { return 1.0; }
        if (x >= 3.0) { return 0.0; }
        float px = 3.14159265358979 * x;
        return 3.0 * sin(px) * sin(px / 3.0) / (px * px);
    }
    kernel vec4 lanczosEje(sampler fuente, vec2 eje, float origen, float paso, float ancho, float acotar) {
        vec2 d = destCoord();
        float s = origen + dot(d, eje) * paso;
        float base = floor(s - 0.5) + 0.5;
        vec2 fijo = d * (vec2(1.0) - eje);
        vec4 suma = vec4(0.0);
        float total = 0.0;
        for (int i = -5; i <= 6; i++) {
            float c = base + float(i);
            float w = pesoLanczos(c - s, ancho);
            suma += w * sample(fuente, samplerTransform(fuente, fijo + eje * c));
            total += w;
        }
        vec4 r = suma / total;
        float alfa = clamp(r.a, 0.0, 1.0);
        return mix(r, vec4(clamp(r.rgb, 0.0, alfa), alfa), acotar);
    }
    """

    private static let kernel: CIKernel? = (FabricaKernel.self as HaceKernel.Type).hacer(texto)

    /// La diferencia entre dos imágenes, con signo, y la suma (la segunda por `peso`) acotada como en `lanczosEje`: los dos
    /// pasos de la corrección de `afinada`.
    private static let resta: CIKernel? = (FabricaKernel.self as HaceKernel.Type).hacer("""
    kernel vec4 restaImagenes(sampler a, sampler b) {
        vec2 d = destCoord();
        return sample(a, samplerTransform(a, d)) - sample(b, samplerTransform(b, d));
    }
    """)
    private static let suma: CIKernel? = (FabricaKernel.self as HaceKernel.Type).hacer("""
    kernel vec4 sumaAcotada(sampler a, sampler b, float peso) {
        vec2 d = destCoord();
        vec4 r = sample(a, samplerTransform(a, d)) + peso * sample(b, samplerTransform(b, d));
        float alfa = clamp(r.a, 0.0, 1.0);
        return vec4(clamp(r.rgb, 0.0, alfa), alfa);
    }
    """)
}

// El inicializador de kernels desde texto está marcado como antiguo; se llama a través de un protocolo para que el aviso del
// compilador quede en un solo lugar, donde se explica.
private protocol HaceKernel {
    static func hacer(_ texto: String) -> CIKernel?
}

private enum FabricaKernel: HaceKernel {
    @available(macOS, deprecated: 10.14, message: "Kernel escrito como texto: sirve sin el compilador de Metal. Ver Reescalador.")
    static func hacer(_ texto: String) -> CIKernel? { CIKernel(source: texto) }
}
