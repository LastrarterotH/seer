import AppKit
import CoreImage
import ScreenCaptureKit

/// `--medir-captura <carpeta> [ancho alto] [pagina]`: comprueba cómo entrega macOS los píxeles de una ventana.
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
///
/// Con `pagina`, la ventana muestra una página de texto de varios tamaños, una tabla y bloques de color, como lo que se graba
/// de verdad; guarda la foto exacta de la ventana (`referencia.png`) y graba cuatro segundos. Sirve para exportar esa
/// grabación y comparar el video con lo que había en pantalla.
@MainActor
enum MedirCaptura {
    static func correr(_ a: [String]) -> Never {
        guard let ruta = a.first else { Principal.usoYSalir() }
        let carpeta = URL(fileURLWithPath: ruta)
        let pagina = a.dropFirst().contains("pagina")
        let numeros = a.dropFirst().compactMap { Int($0) }
        let ancho = numeros.count >= 2 ? numeros[0] : 401, alto = numeros.count >= 2 ? numeros[1] : 301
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
        // Entera dentro de la pantalla si cabe: una ventana grande no queda con el borde de arriba fuera.
        let y = max(pantalla.frame.minY + 20, min(pantalla.frame.minY + 140, pantalla.frame.maxY - CGFloat(alto) - 30))
        let marco = NSRect(x: pantalla.frame.minX + 140, y: y, width: CGFloat(ancho), height: CGFloat(alto))
        let ventana = NSWindow(contentRect: marco, styleMask: [.borderless], backing: .buffered, defer: false)
        ventana.isReleasedWhenClosed = false
        ventana.isOpaque = true
        ventana.hasShadow = false
        ventana.ignoresMouseEvents = true
        ventana.backgroundColor = .white
        let lienzo = NSRect(x: 0, y: 0, width: CGFloat(ancho), height: CGFloat(alto))
        ventana.contentView = pagina ? VistaPagina(frame: lienzo) : VistaRayas(frame: lienzo)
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
                for (nombre, ajustar) in pagina ? [variantes[0]] : variantes {
                    let c = SCStreamConfiguration()
                    c.showsCursor = false
                    ajustar(c)
                    do {
                        let foto = try await SCScreenshotManager.captureImage(contentFilter: filtro, configuration: c)
                        guardar(foto, carpeta.appendingPathComponent(pagina ? "referencia.png" : "foto-\(nombre).png"))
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
                for (nombre, ajustar) in pagina ? [] : [variantes[1], variantes[0]] {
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
                    for i in 0..<(pagina ? 40 : 20) {
                        (ventana.contentView as? VistaRayas)?.pulso = i % 2 == 0
                        (ventana.contentView as? VistaPagina)?.pulso = i % 2 == 0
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

/// Una página como las que se graban: arriba, una franja de rayas verticales de un píxel (para medir); debajo, texto negro
/// sobre blanco de 10 a 18 píxeles, texto de ancho fijo, una tabla con líneas de un píxel y bloques de color con texto blanco.
private final class VistaPagina: NSView {
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    /// Cambia el color de un cuadrito de 8 píxeles en la esquina de abajo a la derecha, para que el sistema entregue cuadros.
    var pulso = false { didSet { setNeedsDisplay(NSRect(x: bounds.width - 12, y: bounds.height - 12, width: 8, height: 8)) } }

    override func draw(_ dirtyRect: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let w = bounds.width, h = bounds.height
        g.setFillColor(CGColor(gray: 1, alpha: 1))
        g.fill(bounds)
        g.saveGState()
        g.setShouldAntialias(false)
        g.setFillColor(CGColor(gray: 0, alpha: 1))
        for x in stride(from: 0, to: Int(w), by: 2) { g.fill(CGRect(x: x, y: 0, width: 1, height: 24)) }
        g.restoreGState()

        let tinta = NSColor(srgbRed: 0.09, green: 0.09, blue: 0.11, alpha: 1)
        func escribir(_ texto: String, _ fuente: NSFont, x: CGFloat, y: CGFloat, color: NSColor? = nil, ancho: CGFloat? = nil) -> CGFloat {
            let parrafo = NSMutableParagraphStyle()
            parrafo.lineBreakMode = .byWordWrapping
            let t = NSAttributedString(string: texto, attributes: [.font: fuente, .foregroundColor: color ?? tinta, .paragraphStyle: parrafo])
            let caja = t.boundingRect(with: NSSize(width: ancho ?? w - x - 40, height: 2000), options: [.usesLineFragmentOrigin])
            t.draw(with: NSRect(x: x, y: y, width: ancho ?? w - x - 40, height: ceil(caja.height)), options: [.usesLineFragmentOrigin])
            return y + ceil(caja.height)
        }
        let frase = "El veloz murciélago hindú comía feliz cardillo y kiwi mientras la cigüeña tocaba el saxofón detrás del palenque de paja. "
            + "Total del trimestre: 1.284.930,75 (+12,4 %). Revisar los ítems 3, 8 y 11 antes del viernes."
        var y: CGFloat = 44
        y = escribir("Informe de avance del curso", .systemFont(ofSize: 26, weight: .bold), x: 40, y: y) + 6
        y = escribir("Semana 14 · Unidad 3: funciones y gráficos", .systemFont(ofSize: 15, weight: .medium), x: 40, y: y,
                     color: NSColor(srgbRed: 0.4, green: 0.4, blue: 0.45, alpha: 1)) + 18
        let columna = min(w - 80, 720)
        for tam in [18, 16, 14, 13, 12, 11, 10] as [CGFloat] {
            y = escribir("\(Int(tam)) px. " + frase, .systemFont(ofSize: tam), x: 40, y: y, ancho: columna) + 10
        }
        y = escribir("for (i, fila) in tabla.enumerated() { suma[i] = fila.reduce(0, +) / Double(fila.count) }   // 12 px, ancho fijo",
                     .monospacedSystemFont(ofSize: 12, weight: .regular), x: 40, y: y + 4, ancho: columna) + 18

        // La tabla: líneas de un píxel y texto de 12.
        let filas = ["Estudiante", "Ana Rojas", "Benjamín Soto", "Carla Méndez", "Diego Paredes"], columnas = ["Tarea 1", "Tarea 2", "Prueba", "Promedio"]
        let altoFila: CGFloat = 26, anchoNombre: CGFloat = 200, anchoCelda: CGFloat = 110
        let tablaAncho = anchoNombre + anchoCelda * CGFloat(columnas.count)
        g.saveGState()
        g.setShouldAntialias(false)
        g.setFillColor(CGColor(srgbRed: 0.95, green: 0.95, blue: 0.97, alpha: 1))
        g.fill(CGRect(x: 40, y: y, width: tablaAncho, height: altoFila))
        g.setFillColor(CGColor(srgbRed: 0.78, green: 0.78, blue: 0.82, alpha: 1))
        for f in 0...filas.count { g.fill(CGRect(x: 40, y: y + CGFloat(f) * altoFila, width: tablaAncho + 1, height: 1)) }
        for c in 0...columnas.count + 1 {
            let x = 40 + (c == 0 ? 0 : anchoNombre + CGFloat(c - 1) * anchoCelda)
            g.fill(CGRect(x: x, y: y, width: 1, height: altoFila * CGFloat(filas.count)))
        }
        g.restoreGState()
        for (f, nombre) in filas.enumerated() {
            let peso: NSFont.Weight = f == 0 ? .semibold : .regular
            _ = escribir(nombre, .systemFont(ofSize: 12, weight: peso), x: 50, y: y + CGFloat(f) * altoFila + 6, ancho: anchoNombre - 16)
            for (c, titulo) in columnas.enumerated() {
                let valor = f == 0 ? titulo : String(format: "%.1f", 4.0 + Double((f * 7 + c * 5) % 30) / 10).replacingOccurrences(of: ".", with: ",")
                _ = escribir(valor, .systemFont(ofSize: 12, weight: peso), x: 50 + anchoNombre + CGFloat(c) * anchoCelda,
                             y: y + CGFloat(f) * altoFila + 6, ancho: anchoCelda - 16)
            }
        }
        y += altoFila * CGFloat(filas.count) + 22

        // Bloques de color con texto blanco, como botones y encabezados.
        let colores: [(CGColor, String)] = [(CGColor(srgbRed: 0.17, green: 0.35, blue: 0.9, alpha: 1), "Guardar cambios"),
                                            (CGColor(srgbRed: 0.09, green: 0.09, blue: 0.11, alpha: 1), "Exportar video"),
                                            (CGColor(srgbRed: 0.85, green: 0.2, blue: 0.2, alpha: 1), "Eliminar"),
                                            (CGColor(srgbRed: 0.1, green: 0.55, blue: 0.4, alpha: 1), "Aprobado 6,3")]
        var x: CGFloat = 40
        for (color, texto) in colores where y + 34 < h - 20 {
            g.setFillColor(color)
            g.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: 150, height: 34), cornerWidth: 7, cornerHeight: 7, transform: nil))
            g.fillPath()
            _ = escribir(texto, .systemFont(ofSize: 13, weight: .semibold), x: x + 16, y: y + 9, color: .white, ancho: 130)
            x += 166
        }
        g.setFillColor(CGColor(gray: pulso ? 0.85 : 0.6, alpha: 1))
        g.fill(CGRect(x: w - 12, y: h - 12, width: 8, height: 8))
    }
}
