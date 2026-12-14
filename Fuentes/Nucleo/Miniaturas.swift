import Foundation
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

// Miniaturas de la barra Contenido (decisión 5): el cuadro que representa a cada celda de la grilla, una caché en
// memoria y en disco, y la generación fuera del hilo principal. Sin interfaz: lo prueba probar.sh.

/// El largo de la celda de una miniatura: la menor potencia de 2 de segundos (…, 0,5, 1, 2, 4, …) que no baja de
/// `segundosPorMiniatura`, y como mínimo un cuadro.
func celdaMiniatura(segundosPorMiniatura: Double, fps: Int) -> Double {
    let f = Double(max(fps, 1))
    let pedido = segundosPorMiniatura.isFinite && segundosPorMiniatura > 0 ? segundosPorMiniatura : 1 / f
    return max(pow(2, ceil(log2(pedido))), 1 / f)
}

/// El cuadro (a `fps`) de la miniatura de un tiempo. `t` se cuantiza a celdas de `celdaMiniatura` segundos: el mismo
/// cuadro sirve a todos los tiempos de la celda y, al acercar o alejar la lupa dentro de una misma potencia de 2, las
/// miniaturas ya generadas se reutilizan. El cuadro es el del centro de la celda, dentro de la grabación.
func cuadroMiniatura(t: Double, segundosPorMiniatura: Double, fps: Int, duracion: Double) -> Int {
    let f = Double(max(fps, 1))
    let total = max(Int((max(duracion, 0) * f).rounded(.down)), 1)
    let q = celdaMiniatura(segundosPorMiniatura: segundosPorMiniatura, fps: fps)
    let tt = t.isFinite ? min(max(t, 0), max(duracion, 0)) : 0
    let cuadro = Int(((tt / q).rounded(.down) * q + q / 2) * f)
    return min(max(cuadro, 0), total - 1)
}

/// Una miniatura de la grilla de Contenido: su x en puntos (borde izquierdo, en el área de barras), su ancho y el cuadro.
struct CeldaMiniatura: Equatable { var x: Double; var ancho: Double; var cuadro: Int }

/// La grilla global de miniaturas (ancho = alto × 1,6, a partir de la x del comienzo) que se ve en el área de la vista y
/// cae dentro de lo que muestra la línea. Es global, no por pedazo: al desplazar, cada celda sigue donde estaba y con su
/// cuadro. Con mapa la grilla va en el eje del video final (cortar corre las celdas de después) y cada celda toma el
/// cuadro de la grabación que se ve en su centro. Cada celda pide ese cuadro con la mitad de lo que dura, así que la celda
/// de caché (potencia de 2) nunca es más larga que la celda de pantalla: dos miniaturas vecinas no repiten el mismo cuadro.
func celdasMiniatura(vista: VistaLinea, alto: Double, duracion: Double, fps: Int) -> [CeldaMiniatura] {
    let ancho = alto * 1.6
    let largo = vista.largo(duracion)
    guard ancho > 0, vista.pps > 0, duracion > 0, largo > 0 else { return [] }
    let origen = vista.xFinal(0)
    let desde = Int(((0 - origen) / ancho).rounded(.down))
    let hasta = Int(((vista.ancho - origen) / ancho).rounded(.up))
    let segundosPorCelda = ancho / vista.pps
    var celdas: [CeldaMiniatura] = []
    for k in desde..<max(hasta, desde) {
        let x = origen + Double(k) * ancho
        let centro = (Double(k) + 0.5) * ancho / vista.pps          // en el eje
        guard k >= 0, x < vista.xFinal(largo), x + ancho > 0, x < vista.ancho else { continue }
        celdas.append(CeldaMiniatura(x: x, ancho: ancho, cuadro: cuadroMiniatura(
            t: vista.aGrabacion(min(centro, largo)), segundosPorMiniatura: segundosPorCelda / 2, fps: fps, duracion: duracion)))
    }
    return celdas
}

/// Las miniaturas de `pantalla.mov` en `<carpeta>/cache/miniaturas/<alto>/<cuadro>.jpg` (JPEG al 70 %) y, de las últimas
/// 300, en memoria. Si la carpeta no se puede escribir, solo en memoria. Se puede usar desde cualquier hilo.
final class CacheMiniaturas: @unchecked Sendable {
    static let maximoEnMemoria = 300

    private let ubicacion: UbicacionPaquete
    private var carpetaVideo: URL { ubicacion.url.appendingPathComponent("pantalla.mov") }
    private var directorio: URL { ubicacion.url.appendingPathComponent("cache/miniaturas/\(alto)") }
    private let alto: Int
    private let cola = DispatchQueue(label: "seer.miniaturas", qos: .userInitiated)
    private let candado = NSLock()                   // protege lo de abajo
    private var memoria: [Int: CGImage] = [:]
    private var orden: [Int] = []                    // del más viejo al más nuevo
    private var pendiente: (cuadros: [Int], fps: Int, tolerancia: Double, listo: (Int) -> Void)?
    private var contadas = 0
    private var cerrada = false
    // Solo en `cola`:
    private var generador: AVAssetImageGenerator?
    private var videoDelGenerador: URL?                  // si el paquete se movió, el generador se rehace con la ruta nueva
    private var origen = CMTime.zero
    private var sinVideo = false
    private var sinDisco = false

    /// Cuántas miniaturas se decodificaron del video (no cuenta las que salieron de memoria o de disco).
    var generadas: Int { candado.lock(); defer { candado.unlock() }; return contadas }

    init(ubicacion: UbicacionPaquete, alto: Int = 108) {
        self.ubicacion = ubicacion
        self.alto = alto
    }

    convenience init(carpeta: URL, alto: Int = 108) { self.init(ubicacion: UbicacionPaquete(fija: carpeta), alto: alto) }

    /// La imagen de memoria o de disco; nunca genera. Un archivo que no es una imagen da nil.
    func imagen(cuadro: Int, fps: Int) -> CGImage? {
        candado.lock()
        let guardada = memoria[cuadro]
        candado.unlock()
        if let guardada { return guardada }
        guard let leida = leerDeDisco(cuadro) else { return nil }
        guardarEnMemoria(cuadro, leida)
        return leida
    }

    /// Genera en una cola serial las que falten, de a una, y avisa de cada cuadro cuando ya se puede leer (también de los
    /// que ya estaban), desde esa cola. Un pedido nuevo reemplaza a los cuadros que todavía no empezaron: la interfaz
    /// pide siempre lo que se ve ahora, así al desplazar la vista no se genera lo que ya salió de ella.
    func pedir(_ cuadros: [Int], fps: Int, tolerancia: Double, listo: @escaping (Int) -> Void) {
        candado.lock()
        guard !cerrada else { candado.unlock(); return }
        pendiente = (cuadros, fps, tolerancia, listo)
        candado.unlock()
        cola.async { [self] in atender() }
    }

    /// Corta la cola: lo que esperaba no se genera y los pedidos nuevos se ignoran (se cerró el editor).
    func cerrar() {
        candado.lock()
        cerrada = true
        pendiente = nil
        candado.unlock()
    }

    // MARK: En la cola serial

    private func siguientePedido() -> (cuadros: [Int], fps: Int, tolerancia: Double, listo: (Int) -> Void)? {
        candado.lock(); defer { candado.unlock() }
        let p = pendiente
        pendiente = nil
        return p
    }

    private var hayPedidoNuevo: Bool { candado.lock(); defer { candado.unlock() }; return pendiente != nil }

    private func atender() {
        while let p = siguientePedido() {
            for cuadro in p.cuadros {
                if hayPedidoNuevo { break }
                if imagen(cuadro: cuadro, fps: p.fps) == nil {
                    guard let nueva = generar(cuadro, fps: p.fps, tolerancia: p.tolerancia) else { continue }
                    guardarEnMemoria(cuadro, nueva)
                    candado.lock(); contadas += 1; candado.unlock()
                    escribirEnDisco(cuadro, nueva)
                }
                p.listo(cuadro)
            }
        }
    }

    private func generar(_ cuadro: Int, fps: Int, tolerancia: Double) -> CGImage? {
        guard !sinVideo else { return nil }
        let video = carpetaVideo
        if generador != nil, videoDelGenerador != video { generador = nil }
        if generador == nil {
            let asset = AVURLAsset(url: video)
            videoDelGenerador = video
            guard let pista = try? esperarAsync({ try await asset.loadTracks(withMediaType: .video).first }) else { sinVideo = true; return nil }
            var avisos: [Aviso] = []
            origen = origenDeVideo(pista, de: asset, avisos: &avisos)
            let g = AVAssetImageGenerator(asset: asset)
            g.appliesPreferredTrackTransform = true
            g.maximumSize = CGSize(width: 16_384, height: CGFloat(alto))
            generador = g
        }
        guard let g = generador else { return nil }
        let tol = CMTime(seconds: max(tolerancia, 0), preferredTimescale: 48_000)
        g.requestedTimeToleranceBefore = tol
        g.requestedTimeToleranceAfter = tol
        let t = origen + CMTime(seconds: Double(cuadro) / Double(max(fps, 1)), preferredTimescale: 48_000)
        let espera = DispatchSemaphore(value: 0)
        let caja = CajaImagen()
        g.generateCGImageAsynchronously(for: t) { imagen, _, _ in caja.valor = imagen; espera.signal() }
        espera.wait()
        return caja.valor
    }

    // MARK: Memoria y disco

    private final class CajaImagen: @unchecked Sendable { var valor: CGImage? }

    private func guardarEnMemoria(_ cuadro: Int, _ imagen: CGImage) {
        candado.lock(); defer { candado.unlock() }
        if memoria.updateValue(imagen, forKey: cuadro) == nil { orden.append(cuadro) }
        while orden.count > CacheMiniaturas.maximoEnMemoria { memoria[orden.removeFirst()] = nil }
    }

    private func archivo(_ cuadro: Int) -> URL { directorio.appendingPathComponent("\(cuadro).jpg") }

    private func leerDeDisco(_ cuadro: Int) -> CGImage? {
        guard let fuente = CGImageSourceCreateWithURL(archivo(cuadro) as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(fuente, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    /// Solo desde la cola. Un fallo (carpeta de solo lectura, disco lleno) apaga el disco: sigue en memoria.
    private func escribirEnDisco(_ cuadro: Int, _ imagen: CGImage) {
        guard !sinDisco else { return }
        let datos = NSMutableData()
        guard let destino = CGImageDestinationCreateWithData(datos, UTType.jpeg.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(destino, imagen, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary)
        guard CGImageDestinationFinalize(destino) else { return }
        do {
            // Si la grabación ya se fue a la Papelera, `createDirectory` la revivía con una carpeta fantasma.
            guard try crearDirectorioSiExiste(directorio, dentroDe: ubicacion.url) else { sinDisco = true; return }
            try (datos as Data).write(to: archivo(cuadro), options: .atomic)
        } catch {
            sinDisco = true
        }
    }
}
