import AppKit
import CoreImage
import ScreenCaptureKit

/// `--medir-captura <carpeta> [ancho alto]`: comprueba cómo entrega macOS los píxeles de una ventana.
///
/// Abre una ventana propia, detrás de las demás, con rayas y un damero de un píxel; la captura sola (nada más de la
/// pantalla) con varias configuraciones de ScreenCaptureKit y guarda cada resultado como PNG en la carpeta, con un
/// `resultado.txt` que dice el tamaño pedido y cómo llegó cada una. Con las rayas se ve enseguida si el sistema reescaló la
/// ventana: de un píxel al otro el salto tiene que ser de negro a blanco, y si hubo reescalado queda gris.
///
/// Sirve para ventanas de medidas impares en pantallas sin Retina, donde el video (que pide medidas pares) y la ventana no
/// calzan. La variante "seer" es la que usa la grabación (`medidasDeCaptura`), y al final graba dos segundos de la misma
/// ventana con `Captura`, en `grabacion.seer`, para mirar el archivo que queda. Necesita el permiso de grabación de pantalla;
/// si falta, no lo pide: avisa y termina.
@MainActor
enum MedirCaptura {
    static func correr(_ a: [String]) -> Never {
        guard let ruta = a.first else { Principal.usoYSalir() }
        let carpeta = URL(fileURLWithPath: ruta)
        let ancho = a.count >= 3 ? Int(a[1]) ?? 401 : 401, alto = a.count >= 3 ? Int(a[2]) ?? 301 : 301
        try? FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        var lineas: [String] = []
        func anotar(_ s: String) {
            lineas.append(s)
            print(s)
            try? (lineas.joined(separator: "\n") + "\n").write(to: carpeta.appendingPathComponent("resultado.txt"), atomically: true, encoding: .utf8)
        }
        guard CGPreflightScreenCaptureAccess() else {
            anotar("Sin permiso de grabación de pantalla: no se midió nada.")
            exit(2)
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        guard let pantalla = NSScreen.screens.first else { anotar("Sin pantalla."); exit(1) }
        let marco = NSRect(x: pantalla.frame.minX + 140, y: pantalla.frame.minY + 140, width: CGFloat(ancho), height: CGFloat(alto))
        let ventana = NSWindow(contentRect: marco, styleMask: [.borderless], backing: .buffered, defer: false)
        ventana.isReleasedWhenClosed = false
        ventana.isOpaque = true
        ventana.hasShadow = false
        ventana.ignoresMouseEvents = true
        ventana.backgroundColor = .white
        ventana.contentView = VistaRayas(frame: NSRect(x: 0, y: 0, width: CGFloat(ancho), height: CGFloat(alto)))
        ventana.orderBack(nil)
        let numero = CGWindowID(ventana.windowNumber)
        anotar("Ventana de prueba: \(ancho) × \(alto) puntos, escala de la pantalla \(pantalla.backingScaleFactor)")

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 700_000_000)
            do {
                let contenido = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let w = contenido.windows.first(where: { $0.windowID == numero }) else {
                    anotar("No encontré la ventana de prueba en la lista del sistema.")
                    exit(1)
                }
                let filtro = SCContentFilter(desktopIndependentWindow: w)
                let escala = Double(filtro.pointPixelScale)
                let pw = Double(filtro.contentRect.width) * escala, ph = Double(filtro.contentRect.height) * escala
                anotar("Filtro: contenido \(filtro.contentRect.width) × \(filtro.contentRect.height) puntos, \(escala) píxeles por punto → \(pw) × \(ph) píxeles")
                func par(_ v: Double, arriba: Bool) -> Int {
                    let n = Int(v.rounded(arriba ? .up : .down))
                    return n % 2 == 0 ? n : (arriba ? n + 1 : n - 1)
                }
                let abajo = (par(pw, arriba: false), par(ph, arriba: false)), arriba = (par(pw, arriba: true), par(ph, arriba: true))
                let seer = medidasDeCaptura(puntos: filtro.contentRect.size, escala: escala)
                let variantes: [(String, (SCStreamConfiguration) -> Void)] = [
                    ("seer", { c in c.width = seer.ancho; c.height = seer.alto; if let r = seer.recorte { c.sourceRect = r } }),
                    ("abajo", { c in c.width = abajo.0; c.height = abajo.1 }),
                    ("abajo-sin-ajustar", { c in c.width = abajo.0; c.height = abajo.1; c.scalesToFit = false }),
                    ("abajo-recorte", { c in
                        c.width = abajo.0; c.height = abajo.1
                        c.sourceRect = CGRect(x: 0, y: 0, width: Double(abajo.0) / escala, height: Double(abajo.1) / escala)
                    }),
                    ("exacto", { c in c.width = Int(pw.rounded()); c.height = Int(ph.rounded()) }),
                    ("arriba", { c in c.width = arriba.0; c.height = arriba.1 }),
                    ("arriba-sin-ajustar", { c in c.width = arriba.0; c.height = arriba.1; c.scalesToFit = false }),
                    ("arriba-destino", { c in
                        c.width = arriba.0; c.height = arriba.1
                        c.destinationRect = CGRect(x: 0, y: 0, width: pw, height: ph)
                    }),
                ]
                for (nombre, ajustar) in variantes {
                    let c = SCStreamConfiguration()
                    c.showsCursor = false
                    ajustar(c)
                    do {
                        let foto = try await SCScreenshotManager.captureImage(contentFilter: filtro, configuration: c)
                        guardar(foto, carpeta.appendingPathComponent("foto-\(nombre).png"))
                        anotar("foto \(nombre): pedí \(c.width) × \(c.height), llegó \(foto.width) × \(foto.height)")
                    } catch { anotar("foto \(nombre): error \(error.localizedDescription)") }
                    // El mismo pedido como flujo de video, que es lo que usa la grabación, con lo que el sistema dice del cuadro.
                    c.pixelFormat = kCVPixelFormatType_32BGRA
                    c.minimumFrameInterval = CMTime(value: 1, timescale: 30)
                    let salida = UnCuadro()
                    let flujo = SCStream(filter: filtro, configuration: c, delegate: nil)
                    do {
                        try flujo.addStreamOutput(salida, type: .screen, sampleHandlerQueue: DispatchQueue(label: "seer.medir"))
                        try await flujo.startCapture()
                        for _ in 0..<40 where salida.cuadro == nil { try? await Task.sleep(nanoseconds: 50_000_000) }
                        try? await flujo.stopCapture()
                        if let (imagen, datos) = salida.cuadro {
                            guardar(imagen, carpeta.appendingPathComponent("flujo-\(nombre).png"))
                            anotar("flujo \(nombre): llegó \(imagen.width) × \(imagen.height); \(datos)")
                        } else { anotar("flujo \(nombre): no llegó ningún cuadro completo") }
                    } catch { anotar("flujo \(nombre): error \(error.localizedDescription)") }
                }
                // Qué pasa si la ventana cambia de tamaño mientras se graba: con el pedido de siempre (sin recorte) y con el de
                // la grabación. Se agranda, se achica y vuelve a su medida.
                let vistaRayas = ventana.contentView as? VistaRayas
                vistaRayas?.autoresizingMask = [.width, .height]
                for (nombre, ajustar) in [variantes[1], variantes[0]] {
                    let c = SCStreamConfiguration()
                    c.showsCursor = false
                    ajustar(c)
                    c.pixelFormat = kCVPixelFormatType_32BGRA
                    c.minimumFrameInterval = CMTime(value: 1, timescale: 30)
                    let salida = UnCuadro()
                    let flujo = SCStream(filter: filtro, configuration: c, delegate: nil)
                    do {
                        try flujo.addStreamOutput(salida, type: .screen, sampleHandlerQueue: DispatchQueue(label: "seer.medir.cambio"))
                        try await flujo.startCapture()
                        for (paso, dw, dh) in [("grande", 80.0, 60.0), ("chica", -81.0, -61.0), ("vuelta", 0.0, 0.0)] {
                            ventana.setFrame(NSRect(x: marco.minX, y: marco.minY, width: marco.width + dw, height: marco.height + dh), display: true)
                            try? await Task.sleep(nanoseconds: 500_000_000)
                            salida.olvidar()
                            for i in 0..<40 where salida.cuadro == nil {
                                vistaRayas?.pulso = i % 2 == 0
                                try? await Task.sleep(nanoseconds: 50_000_000)
                            }
                            if let (imagen, datos) = salida.cuadro {
                                guardar(imagen, carpeta.appendingPathComponent("cambio-\(nombre)-\(paso).png"))
                                anotar("cambio \(nombre), ventana \(Int(marco.width + dw)) × \(Int(marco.height + dh)): llegó \(imagen.width) × \(imagen.height); \(datos)")
                            } else { anotar("cambio \(nombre), \(paso): no llegó ningún cuadro") }
                        }
                        try? await flujo.stopCapture()
                    } catch { anotar("cambio \(nombre): error \(error.localizedDescription)") }
                }
                ventana.setFrame(marco, display: true)
                try? await Task.sleep(nanoseconds: 300_000_000)
                // La grabación de verdad: dos segundos de la ventana de prueba, sin cámara ni sonido. Un cuadrito de la esquina
                // cambia de color para que el sistema entregue cuadros.
                let grabacion = carpeta.appendingPathComponent("grabacion.seer")
                try? FileManager.default.createDirectory(at: grabacion, withIntermediateDirectories: true)
                let captura = Captura(carpeta: grabacion, opciones: OpcionesCaptura(fuente: .ventana(filtro), ocultarIconos: false))
                do {
                    try await captura.empezar()
                    let vista = ventana.contentView as? VistaRayas
                    for i in 0..<20 {
                        vista?.pulso = i % 2 == 0
                        try? await Task.sleep(nanoseconds: 100_000_000)
                    }
                    let r = await captura.parar(horaDeParada: CACurrentMediaTime())
                    anotar("grabación: \(r.cuadros) cuadros, \(r.eventos.map { "\($0.anchoPixeles) × \($0.altoPixeles), escala \($0.escala)" } ?? "sin eventos")")
                    for a in r.avisos { anotar("  aviso: \(a)") }
                } catch { anotar("grabación: error \(error.localizedDescription)") }
                ventana.close()
                anotar("Listo.")
                exit(0)
            } catch {
                anotar("Error: \(error.localizedDescription)")
                exit(1)
            }
        }
        app.run()
        exit(0)
    }

    private static func guardar(_ imagen: CGImage, _ url: URL) {
        guard let d = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(d, imagen, nil)
        CGImageDestinationFinalize(d)
    }
}

/// Recibe el primer cuadro completo de un flujo y lo guarda con lo que el sistema informa de él.
private final class UnCuadro: NSObject, SCStreamOutput, @unchecked Sendable {
    private let candado = NSLock()
    private var _cuadro: (CGImage, String)?
    var cuadro: (CGImage, String)? { candado.lock(); defer { candado.unlock() }; return _cuadro }
    /// Olvida el cuadro guardado: el próximo que llegue ocupa su lugar.
    func olvidar() { candado.lock(); _cuadro = nil; candado.unlock() }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of tipo: SCStreamOutputType) {
        guard tipo == .screen, cuadro == nil, CMSampleBufferIsValid(buffer),
              let infos = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let info = infos.first, let crudo = info[.status] as? Int, SCFrameStatus(rawValue: crudo) == .complete,
              let pixeles = CMSampleBufferGetImageBuffer(buffer) else { return }
        var rect = "sin dato"
        if let d = info[.contentRect] as? NSDictionary, let r = CGRect(dictionaryRepresentation: d as CFDictionary) {
            rect = "\(r.minX), \(r.minY), \(r.width) × \(r.height)"
        }
        let datos = "contenido en \(rect); escala del contenido \(info[.contentScale] ?? "sin dato"); escala de la pantalla \(info[.scaleFactor] ?? "sin dato")"
        let ci = CIImage(cvPixelBuffer: pixeles)
        guard let cg = CIContext(options: [.workingColorSpace: NSNull()]).createCGImage(ci, from: ci.extent) else { return }
        candado.lock(); _cuadro = (cg, datos); candado.unlock()
    }
}

/// Rayas verticales de un píxel (primer tercio), horizontales (segundo) y damero (tercero); abajo, una banda de rayas rojas y
/// azules. Sin suavizado y en coordenadas enteras: en una pantalla sin Retina cada raya es un píxel.
private final class VistaRayas: NSView {
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    /// Cambia el color de un cuadrito de 8 píxeles en la esquina de abajo a la derecha (dentro de la banda de color).
    var pulso = false { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let w = Int(bounds.width), h = Int(bounds.height)
        g.setShouldAntialias(false)
        g.interpolationQuality = .none
        g.setFillColor(CGColor(gray: 1, alpha: 1))
        g.fill(bounds)
        let tercio = w / 3, banda = 40
        g.setFillColor(CGColor(gray: 0, alpha: 1))
        for x in stride(from: 0, to: tercio, by: 2) { g.fill(CGRect(x: x, y: 0, width: 1, height: h - banda)) }
        for y in stride(from: 0, to: h - banda, by: 2) { g.fill(CGRect(x: tercio, y: y, width: tercio, height: 1)) }
        for y in 0..<(h - banda) {
            for x in stride(from: 2 * tercio + (y % 2), to: w, by: 2) { g.fill(CGRect(x: x, y: y, width: 1, height: 1)) }
        }
        for x in 0..<w {
            g.setFillColor(x % 2 == 0 ? CGColor(red: 1, green: 0, blue: 0, alpha: 1) : CGColor(red: 0, green: 0, blue: 1, alpha: 1))
            g.fill(CGRect(x: x, y: h - banda, width: 1, height: banda))
        }
        g.setFillColor(CGColor(gray: pulso ? 1 : 0, alpha: 1))
        g.fill(CGRect(x: w - 12, y: h - 12, width: 8, height: 8))
    }
}
