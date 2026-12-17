import AppKit
import ScreenCaptureKit
import SwiftUI

/// `--fotografiar <carpeta> [<proyecto.seer>]`: la interfaz tal como la pinta esta pantalla.
///
/// Las muestras de `--dibujar` salen de `ImageRenderer` al doble de resolución, y ahí todo se ve bien. En una pantalla de un
/// píxel por punto la misma vista puede verse distinta: un filete de un punto y medio sale como una línea negra y otra gris,
/// y un ícono achicado a la mitad sale blando. Esto abre cada pieza en una ventana propia, detrás de las demás, y guarda la
/// foto de esa ventana sola (nada más de la pantalla), con los píxeles que de verdad se ven.
///
/// Con un proyecto, además abre su editor de verdad (la vista previa, la línea de tiempo y los controles reales), también
/// detrás de las demás ventanas y sin activar la app, y lo fotografía con cada pestaña del panel de estilos. El editor
/// guarda el proyecto como siempre: conviene pasarle una copia.
///
/// Necesita el permiso de grabación de pantalla; si falta, no lo pide: avisa y termina. Hay que lanzarlo con
/// `open -n -W -a Seer.app --args --fotografiar <carpeta>` para que el permiso sea el de la app.
@MainActor
enum Fotografo {
    static func correr(_ a: [String]) -> Never {
        guard a.count == 1 || a.count == 2 else { Principal.usoYSalir() }
        let carpeta = URL(fileURLWithPath: (a[0] as NSString).expandingTildeInPath)
        let proyecto = a.count == 2 ? URL(fileURLWithPath: (a[1] as NSString).expandingTildeInPath) : nil
        guard CGPreflightScreenCaptureAccess() else {
            print("Sin permiso de grabación de pantalla: no se fotografió nada.")
            exit(2)
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        guard let pantalla = NSScreen.screens.first else { print("Sin pantalla."); exit(1) }
        let ventana = NSWindow(contentRect: NSRect(x: pantalla.frame.minX + 40, y: pantalla.frame.minY + 40, width: 200, height: 200),
                               styleMask: [.borderless], backing: .buffered, defer: false)
        ventana.isReleasedWhenClosed = false
        ventana.isOpaque = true
        ventana.hasShadow = false
        ventana.ignoresMouseEvents = true
        ventana.backgroundColor = .white
        ventana.appearance = NSAppearance(named: .aqua)

        Muestras.fotografo = { vista in
            let anfitrion = NSHostingView(rootView: vista)
            let tam = anfitrion.fittingSize
            guard tam.width >= 1, tam.height >= 1 else { return nil }
            ventana.contentView = anfitrion
            // Desde arriba a la izquierda de la pantalla, para que una pieza alta no quede con el origen fuera de ella.
            ventana.setFrame(NSRect(x: pantalla.frame.minX + 40, y: pantalla.frame.maxY - 40 - tam.height, width: tam.width, height: tam.height),
                             display: true)
            ventana.orderBack(nil)
            girar(0.45)                               // que SwiftUI termine de acomodar y pintar
            let foto = fotografiar(ventana, escala: pantalla.backingScaleFactor)
            ventana.orderOut(nil)
            ventana.contentView = nil
            return foto
        }
        do {
            var escritos = try Muestras.fotografiar(en: carpeta)
            if let proyecto { escritos += editorDeVerdad(proyecto, en: carpeta, pantalla: pantalla) }
            for u in escritos { print("Fotografié \(u.path)") }
            print("Escala de la pantalla: \(pantalla.backingScaleFactor)")
            exit(0)
        } catch {
            print("No pude fotografiar la interfaz: \(error.localizedDescription)")
            exit(1)
        }
    }

    /// El editor de verdad sobre `proyecto`, en el área visible de `pantalla`: una foto por pestaña del panel de estilos.
    private static func editorDeVerdad(_ proyecto: URL, en carpeta: URL, pantalla: NSScreen) -> [URL] {
        let app = ModeloApp(preferencias: Preferencias(), guardarEn: nil)
        let editor = VentanaEditor(carpeta: proyecto, app: app, grabacion: nil, exportar: { _, _ in }, alCerrar: { _ in })
        let ventana = editor.abrirDetras(pantalla.visibleFrame)
        editor.cargar(espejo: true)
        let limite = Date().addingTimeInterval(15)
        while editor.modelo == nil && Date() < limite { girar(0.1) }
        guard let modelo = editor.modelo else { print("El editor no terminó de cargar \(proyecto.path)."); return [] }
        girar(2.5)                                    // la vista previa y las miniaturas de la línea de tiempo
        var escritos: [URL] = []
        for (nombre, pestana) in [("fondo", PestanaEstilo.fondo), ("cursor", .cursor), ("camara", .camara), ("estilos", .estilos), ("musica", .musica)] {
            modelo.pestanaEstilo = pestana
            girar(0.6)
            guard let foto = fotografiar(ventana, escala: pantalla.backingScaleFactor) else { continue }
            let url = carpeta.appendingPathComponent("editor-real-\(nombre).png")
            guard let d = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { continue }
            CGImageDestinationAddImage(d, foto, nil)
            if CGImageDestinationFinalize(d) { escritos.append(url) }
        }
        escritos += musicaConVentanaChica(modelo, ventana: ventana, en: carpeta, pantalla: pantalla)
        escritos += teclaSobrePedazoCortado(modelo, ventana: ventana, en: carpeta, pantalla: pantalla)
        ventana.orderOut(nil)
        return escritos
    }

    /// La pestaña Música con la ventana en su tamaño mínimo: el panel tiene que poder desplazarse hasta el volumen. Achica la
    /// ventana de prueba, baja por código hasta el final lo que se desplace en la mitad derecha, imprime las medidas y deja
    /// `editor-real-musica-chica.png`. Después devuelve la ventana a su marco.
    private static func musicaConVentanaChica(_ modelo: ModeloEditor, ventana: NSWindow, en carpeta: URL, pantalla: NSScreen) -> [URL] {
        let marco = ventana.frame
        defer { ventana.setFrame(marco, display: true); girar(0.6) }
        modelo.pestanaEstilo = .musica
        let chica = ventana.frameRect(forContentRect: NSRect(origin: .zero, size: ventana.contentMinSize)).size
        ventana.setFrame(NSRect(x: marco.minX, y: marco.maxY - chica.height, width: chica.width, height: chica.height), display: true)
        girar(0.8)
        func desplazables(_ v: NSView?) -> [NSScrollView] {
            guard let v else { return [] }
            return (v as? NSScrollView).map { [$0] } ?? v.subviews.flatMap { desplazables($0) }
        }
        let ancho = ventana.frame.width
        var medidas: [String] = []
        for d in desplazables(ventana.contentView) where d.convert(d.bounds, to: nil).midX > ancho / 2 {
            guard let documento = d.documentView else { continue }
            let visible = d.contentView.bounds.height, total = documento.frame.height
            medidas.append("se ven \(Int(visible)) pt de \(Int(total))")
            guard total > visible + 1 else { continue }
            d.contentView.scroll(to: NSPoint(x: 0, y: documento.isFlipped ? total - visible : 0))
            d.reflectScrolledClipView(d.contentView)
        }
        girar(0.6)
        print("Música con la ventana mínima (\(Int(ventana.frame.width)) × \(Int(ventana.frame.height))): \(medidas.isEmpty ? "nada que se desplace a la derecha" : medidas.joined(separator: "; ")); bajado hasta el final.")
        guard let foto = fotografiar(ventana, escala: pantalla.backingScaleFactor) else { return [] }
        let url = carpeta.appendingPathComponent("editor-real-musica-chica.png")
        guard let d = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return [] }
        CGImageDestinationAddImage(d, foto, nil)
        return CGImageDestinationFinalize(d) ? [url] : []
    }

    /// Un pedazo cortado, por el camino de las teclas y los clics de verdad pero sin tocar el teclado ni el mouse del Mac:
    /// los eventos se le entregan a la ventana de prueba con `sendEvent`. La tecla 2 sobre el pedazo entero (la velocidad
    /// cambia); se corta; un clic en la marca del corte, con nada elegido (queda elegido); y la tecla 2 sobre el pedazo
    /// cortado (no cambia y sale el aviso). Imprime lo que pasó y deja `editor-real-pedazo-cortado.png` con el aviso a la
    /// vista. Necesita una grabación con dos pedazos o más. Ojo: el editor guarda lo que cambia (el pedazo queda cortado
    /// en `proyecto.json`), así que se le pasa una copia.
    private static func teclaSobrePedazoCortado(_ modelo: ModeloEditor, ventana: NSWindow, en carpeta: URL, pantalla: NSScreen) -> [URL] {
        guard modelo.proyecto.contenido.count >= 2 else {
            print("Pedazo cortado: la grabación tiene menos de dos pedazos, no se prueba.")
            return []
        }
        func tecla(_ caracter: String, codigo: UInt16) {
            guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: ventana.windowNumber, context: nil, characters: caracter,
                                           charactersIgnoringModifiers: caracter, isARepeat: false, keyCode: codigo) else { return }
            ventana.sendEvent(e)
            girar(0.4)
        }
        func clic(_ punto: NSPoint) {
            for tipo in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                guard let e = NSEvent.mouseEvent(with: tipo, location: punto, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: ventana.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                                                 pressure: tipo == .leftMouseDown ? 1 : 0) else { continue }
                ventana.sendEvent(e)
                girar(0.05)
            }
            girar(0.4)
        }
        func lineaDeTiempo(_ v: NSView?) -> LineaTiempo? {
            guard let v else { return nil }
            if let l = v as? LineaTiempo { return l }
            for h in v.subviews { if let l = lineaDeTiempo(h) { return l } }
            return nil
        }
        let i = modelo.proyecto.contenido.count >= 3 ? 1 : modelo.proyecto.contenido.count - 1
        modelo.pestanaEstilo = .fondo
        modelo.seleccion = .pedazo(i)
        girar(0.4)
        let inicial = modelo.proyecto.contenido[i].velocidad
        tecla("2", codigo: 19)
        print("Tecla 2 sobre un pedazo entero: velocidad \(inicial) → \(modelo.proyecto.contenido[i].velocidad)")
        modelo.cambiarVelocidad(pedazo: i, inicial)
        modelo.seleccion = .pedazo(i)
        tecla("\u{7F}", codigo: 51)                   // ⌫: lo corta
        print("⌫ sobre el pedazo: cortado \(modelo.proyecto.contenido[i].cortado); elegido después: \(String(describing: modelo.seleccion))")
        // Con nada elegido, un clic en la marca del corte (la pastilla de la tijera, arriba de la barra Contenido).
        modelo.seleccion = nil
        girar(0.4)
        if let linea = lineaDeTiempo(ventana.contentView),
           let costura = costuraDe(i, contenido: modelo.proyecto.contenido, mapa: modelo.mapa) {
            let x = CGFloat(modelo.vista.xFinal(costura.tFinal)) + MedidasEditor.cabeceras
            for (nombre, y) in [("la pastilla de la tijera", MedidasLinea.regla + 10), ("la línea del corte, a media altura", MedidasLinea.regla + 34)] {
                modelo.seleccion = nil
                girar(0.2)
                clic(linea.convert(NSPoint(x: x, y: linea.bounds.height - 1 - y), to: nil))
                print("Clic en \(nombre): elegido \(String(describing: modelo.seleccion)); cabezal \(modelo.cabezal)")
            }
            for (nombre, y) in [("en la pastilla", MedidasLinea.regla + 10), ("a media altura", MedidasLinea.regla + 34)] {
                for corrido in [-8.0, 8.0, -12.0, 12.0] as [CGFloat] {
                    modelo.seleccion = nil
                    girar(0.2)
                    clic(linea.convert(NSPoint(x: x + corrido, y: linea.bounds.height - 1 - y), to: nil))
                    print("Clic a \(Int(corrido)) pt de la unión, \(nombre): elegido \(String(describing: modelo.seleccion))")
                }
            }
            // El menú de clic derecho sobre la marca (sin abrirlo: se le pide a la línea y se leen sus títulos).
            let punto = linea.convert(NSPoint(x: x, y: linea.bounds.height - 1 - (MedidasLinea.regla + 10)), to: nil)
            if let e = NSEvent.mouseEvent(with: .rightMouseDown, location: punto, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: ventana.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                let titulos = linea.menu(for: e)?.items.map(\.title) ?? []
                print("Clic derecho en la marca del corte: menú \(titulos)")
            }
            // Los menús de clic derecho de cada barra en un instante sin zoom ni corte, de arriba a abajo, y "Agregar zoom
            // aquí" elegido de verdad.
            let libre = stride(from: 0.5, to: modelo.eventos.duracion, by: 0.5).first { t in
                !modelo.proyecto.zooms.contains { $0.inicio - 0.5 <= t && t <= $0.fin + 0.5 }
                    && !modelo.proyecto.contenido.contains { $0.cortado && $0.inicio - 0.5 <= t && t <= $0.fin + 0.5 }
            }
            if let libre {
                let xl = CGFloat(modelo.vista.x(libre)) + MedidasEditor.cabeceras
                var vistos: [[String]] = []
                var agregar: NSMenu?
                var y = MedidasLinea.regla + 4
                while y < linea.bounds.height - 2 {
                    let p = linea.convert(NSPoint(x: xl, y: linea.bounds.height - 1 - y), to: nil)
                    if let e = NSEvent.mouseEvent(with: .rightMouseDown, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: ventana.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1),
                       let menu = linea.menu(for: e) {
                        let titulos = menu.items.filter { !$0.isSeparatorItem }.map(\.title)
                        if vistos.last != titulos { vistos.append(titulos) }
                        if agregar == nil, titulos.contains("Agregar zoom aquí") { agregar = menu }
                    }
                    y += 6
                }
                print("Menús de clic derecho en el segundo \(libre), de arriba a abajo: \(vistos)")
                if let agregar, let indice = agregar.items.firstIndex(where: { $0.title == "Agregar zoom aquí" }) {
                    let antes = modelo.proyecto.zooms.count
                    agregar.performActionForItem(at: indice)
                    girar(0.4)
                    print("\"Agregar zoom aquí\": zooms \(antes) → \(modelo.proyecto.zooms.count); cabezal \(modelo.cabezal)")
                }
            }
            modelo.seleccion = nil
            girar(0.2)
            clic(linea.convert(NSPoint(x: x, y: linea.bounds.height - 1 - (MedidasLinea.regla + 10)), to: nil))
        } else {
            print("Clic en la marca del corte: no encontré la línea de tiempo o la costura.")
            modelo.seleccion = .pedazo(i)
        }
        girar(3.2)                                    // que se vaya el último aviso (dura 2,6 s)
        let antes = modelo.proyecto.contenido[i].velocidad
        tecla("2", codigo: 19)
        print("Tecla 2 con lo que dejó elegido el clic (\(String(describing: modelo.seleccion)), cortado: \(modelo.proyecto.contenido[i].cortado)): "
              + "velocidad \(antes) → \(modelo.proyecto.contenido[i].velocidad); aviso: \(modelo.aviso ?? "ninguno")")
        guard let foto = fotografiar(ventana, escala: pantalla.backingScaleFactor) else { return [] }
        let url = carpeta.appendingPathComponent("editor-real-pedazo-cortado.png")
        guard let d = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return [] }
        CGImageDestinationAddImage(d, foto, nil)
        return CGImageDestinationFinalize(d) ? [url] : []
    }

    /// Deja correr el ciclo principal `segundos`: las ventanas se pintan y las respuestas del sistema llegan.
    private static func girar(_ segundos: Double) {
        let fin = Date().addingTimeInterval(segundos)
        while Date() < fin { RunLoop.current.run(mode: .default, before: min(fin, Date().addingTimeInterval(0.02))) }
    }

    /// La foto de `ventana` sola, píxel por píxel. Espera la respuesta del sistema girando el ciclo principal.
    private static func fotografiar(_ ventana: NSWindow, escala: CGFloat) -> CGImage? {
        let numero = CGWindowID(ventana.windowNumber)
        let caja = Caja()
        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { contenido, _ in
            guard let w = contenido?.windows.first(where: { $0.windowID == numero }) else { caja.terminar(nil); return }
            let filtro = SCContentFilter(desktopIndependentWindow: w)
            let config = SCStreamConfiguration()
            config.width = Int((filtro.contentRect.width * CGFloat(filtro.pointPixelScale)).rounded())
            config.height = Int((filtro.contentRect.height * CGFloat(filtro.pointPixelScale)).rounded())
            config.showsCursor = false
            config.ignoreShadowsSingleWindow = true
            config.colorSpaceName = CGColorSpace.sRGB
            SCScreenshotManager.captureImage(contentFilter: filtro, configuration: config) { imagen, _ in caja.terminar(imagen) }
        }
        let limite = Date().addingTimeInterval(8)
        while !caja.lista && Date() < limite { girar(0.02) }
        return caja.imagen
    }

    private final class Caja: @unchecked Sendable {
        private let candado = NSLock()
        private var _imagen: CGImage?
        private var _lista = false
        var lista: Bool { candado.lock(); defer { candado.unlock() }; return _lista }
        var imagen: CGImage? { candado.lock(); defer { candado.unlock() }; return _imagen }
        func terminar(_ imagen: CGImage?) { candado.lock(); _imagen = imagen; _lista = true; candado.unlock() }
    }
}
