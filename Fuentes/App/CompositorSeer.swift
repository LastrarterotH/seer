import Foundation
import AVFoundation
import CoreImage

/// La única instrucción de la vista previa: toda la duración final, con el `Motor` que arma cada cuadro y las pistas de
/// la composición que necesita (la pantalla y, si la grabación la tiene, la cámara).
final class InstruccionSeer: NSObject, AVVideoCompositionInstructionProtocol {
    let motor: Motor
    let pantalla: CMPersistentTrackID
    let camara: CMPersistentTrackID?
    let timeRange: CMTimeRange
    let enablePostProcessing = false
    let containsTweening = true
    var requiredSourceTrackIDs: [NSValue]? { ([pantalla] + (camara.map { [$0] } ?? [])).map { NSNumber(value: $0) } }
    let passthroughTrackID = kCMPersistentTrackID_Invalid

    init(motor: Motor, rango: CMTimeRange, pantalla: CMPersistentTrackID, camara: CMPersistentTrackID?) {
        self.motor = motor
        self.pantalla = pantalla
        self.camara = camara
        timeRange = rango
        super.init()
    }
}

/// El compositor de la vista previa: cada cuadro lo arma el mismo `Motor` que exporta, en el instante del video final
/// que pide el reproductor, sobre un buffer BGRA del contexto de render etiquetado sRGB (`Motor.etiquetarSRGB`), para que se
/// vea igual que el cuadro quieto. Trabaja en una cola serial propia.
final class CompositorSeer: NSObject, AVVideoCompositing {
    private let cola = DispatchQueue(label: "seer.editor.compositor", qos: .userInteractive)
    private let candado = NSLock()
    private var cancelando = false                          // con el candado
    private var contexto: AVVideoCompositionRenderContext?  // solo en la cola
    /// El último cuadro de la pantalla recibido: si en algún instante falta, se repite (solo en la cola).
    private var ultimaPantalla: CIImage?
    private static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    /// 420v como lee la exportación (`LectorPista`), para que la vista previa tenga sus mismos colores.
    var sourcePixelBufferAttributes: [String: any Sendable]? {
        [kCVPixelBufferPixelFormatTypeKey as String: [kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange],
         kCVPixelBufferMetalCompatibilityKey as String: true]
    }

    var requiredPixelBufferAttributesForRenderContext: [String: any Sendable] {
        [kCVPixelBufferPixelFormatTypeKey as String: [kCVPixelFormatType_32BGRA],
         kCVPixelBufferMetalCompatibilityKey as String: true]
    }

    func renderContextChanged(_ nuevo: AVVideoCompositionRenderContext) {
        cola.async { self.contexto = nuevo }
    }

    func startRequest(_ pedido: AVAsynchronousVideoCompositionRequest) {
        cola.async {
            self.candado.lock()
            let cancelado = self.cancelando
            self.candado.unlock()
            if cancelado { pedido.finishCancelledRequest(); return }
            autoreleasepool { self.componer(pedido) }
        }
    }

    /// Los pedidos ya encolados salen cancelados; los que llegan después de esta vuelta de la cola, no.
    func cancelAllPendingVideoCompositionRequests() {
        candado.lock()
        cancelando = true
        candado.unlock()
        cola.async {
            self.candado.lock()
            self.cancelando = false
            self.candado.unlock()
        }
    }

    private func componer(_ pedido: AVAsynchronousVideoCompositionRequest) {
        guard let instruccion = pedido.videoCompositionInstruction as? InstruccionSeer else {
            pedido.finish(with: NSError(domain: "Seer", code: 1, userInfo: [NSLocalizedDescriptionKey: L("instrucción desconocida")]))
            return
        }
        if let b = pedido.sourceFrame(byTrackID: instruccion.pantalla) { ultimaPantalla = CIImage(cvPixelBuffer: b) }
        let camara = instruccion.camara.flatMap { pedido.sourceFrame(byTrackID: $0) }.map { CIImage(cvPixelBuffer: $0) }
        guard let pantalla = ultimaPantalla,
              let salida = (contexto ?? pedido.renderContext).newPixelBuffer() else {
            pedido.finish(with: NSError(domain: "Seer", code: 2, userInfo: [NSLocalizedDescriptionKey: L("sin cuadro de la pantalla")]))
            return
        }
        let motor = instruccion.motor
        let instante = motor.mapa.instante(final: pedido.compositionTime.seconds)
        let cuadro = motor.cuadro(en: instante, pantalla: pantalla, camara: camara)
        Motor.contexto().render(cuadro, to: salida, bounds: CGRect(origin: .zero, size: motor.lienzo), colorSpace: Self.sRGB)
        Motor.etiquetarSRGB(salida)
        pedido.finish(withComposedVideoFrame: salida)
    }
}
