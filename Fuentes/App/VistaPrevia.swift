import SwiftUI
import AppKit
import AVFoundation
import QuartzCore

// El micrófono y la cámara con el panel abierto, antes de grabar (diseño, sección 6.5). Solo se encienden si el permiso
// ya está dado: aquí nunca se pide. Mientras están encendidos macOS muestra sus indicadores: es lo esperado.

/// El medidor de 12 segmentos de −60 a 0 dBFS (`.medidor`: 4 pt de alto, segmentos con 2 pt de aire).
struct MedidorVivo: View {
    let nivel: NivelVivo
    var ancho: CGFloat = 120

    var body: some View {
        let encendidos = segmentosEncendidos(nivel.db)
        let segmento = (ancho - 11 * 2) / 12
        HStack(spacing: 2) {
            ForEach(0..<12, id: \.self) { i in
                Rectangle().fill(i < encendidos ? Diseno.tinta : Diseno.linea).frame(width: segmento, height: 4)
            }
        }
        .frame(width: ancho, height: 4, alignment: .leading)
        .accessibilityHidden(true)
    }
}

/// Escucha el micrófono elegido solo para el medidor y lo suelta al apagarse. Se enciende y se apaga desde el hilo
/// principal; el audio llega en su propia cola, con el pico agrupado a 15 por segundo.
final class MonitorMicrofono: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    /// (t del reloj del sistema, pico en dBFS), en el hilo principal.
    var alPico: ((Double, Double) -> Void)?
    private let cola = DispatchQueue(label: "seer.monitor-microfono", qos: .utility)
    private var sesion: AVCaptureSession?              // solo en `cola`
    private var agrupador = AgrupadorDePicos()         // solo en `cola`

    /// `id` nil: el micrófono predeterminado. Sin permiso ya dado no hace nada (nunca lo pide).
    func encender(id: String?) {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { return }
        cola.async { [self] in
            detener()
            let buscado: AVCaptureDevice?
            if let id { buscado = AVCaptureDevice(uniqueID: id) } else { buscado = AVCaptureDevice.default(for: .audio) }
            guard let dispositivo = buscado, let entrada = try? AVCaptureDeviceInput(device: dispositivo) else { return }
            let nueva = AVCaptureSession()
            let salida = AVCaptureAudioDataOutput()
            guard nueva.canAddInput(entrada), nueva.canAddOutput(salida) else { return }
            nueva.addInput(entrada)
            nueva.addOutput(salida)
            salida.setSampleBufferDelegate(self, queue: cola)
            agrupador = AgrupadorDePicos()
            sesion = nueva
            nueva.startRunning()
        }
    }

    func apagar() { cola.async { [self] in detener() } }

    private func detener() {
        sesion?.stopRunning()
        sesion = nil
    }

    func captureOutput(_ salida: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from conexion: AVCaptureConnection) {
        guard sesion != nil, let pico = picoDBFS(buffer),
              let (t, maximo) = agrupador.agregar(pico: pico, t: CACurrentMediaTime()) else { return }
        DispatchQueue.main.async { [weak self] in self?.alPico?(t, maximo) }
    }
}

/// La miniatura de la cámara en vivo (58 × 38 pt), espejada según Espejo. Existe mientras el panel está abierto:
/// al salir de pantalla la vista se desmonta y la cámara se suelta.
struct VistaCamara: NSViewRepresentable {
    var camara: Dispositivo
    var espejo: Bool

    func makeNSView(context: Context) -> VistaPreviaCamara {
        let v = VistaPreviaCamara()
        v.espejo = espejo
        v.encender(camara)
        return v
    }

    func updateNSView(_ v: VistaPreviaCamara, context: Context) { v.espejo = espejo }

    static func dismantleNSView(_ v: VistaPreviaCamara, coordinator: ()) { v.apagar() }
}

final class VistaPreviaCamara: NSView {
    private let sesion = AVCaptureSession()
    private let capa: AVCaptureVideoPreviewLayer
    private let cola = DispatchQueue(label: "seer.vista-camara", qos: .userInitiated)

    var espejo = false { didSet { aplicarEspejo() } }

    init() {
        capa = AVCaptureVideoPreviewLayer(session: sesion)
        super.init(frame: .zero)
        capa.videoGravity = .resizeAspectFill
        layer = capa
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("no se usa") }

    /// Sin permiso ya dado, o con una cámara que no está, queda vacía (el panel pone su fondo gris).
    func encender(_ camara: Dispositivo) {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else { return }
        let dispositivo: AVCaptureDevice?
        switch camara {
        case .ninguno: dispositivo = nil
        case .predeterminado: dispositivo = AVCaptureDevice.default(for: .video)
        case .id(let id): dispositivo = AVCaptureDevice(uniqueID: id)
        }
        cola.async { [sesion] in
            guard let d = dispositivo, let entrada = try? AVCaptureDeviceInput(device: d) else { return }
            sesion.beginConfiguration()
            if sesion.canSetSessionPreset(.low) { sesion.sessionPreset = .low }
            if sesion.canAddInput(entrada) { sesion.addInput(entrada) }
            sesion.commitConfiguration()
            sesion.startRunning()
            DispatchQueue.main.async { [weak self] in self?.aplicarEspejo() }
        }
    }

    func apagar() { cola.async { [sesion] in sesion.stopRunning() } }

    private func aplicarEspejo() {
        guard let c = capa.connection, c.isVideoMirroringSupported else { return }
        c.automaticallyAdjustsVideoMirroring = false
        c.isVideoMirrored = espejo
    }
}
