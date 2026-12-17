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
        escritos += teclaSobrePedazoCortado(modelo, ventana: ventana, en: carpeta, pantalla: pantalla)
        ventana.orderOut(nil)
        return escritos
    }

    /// La tecla de velocidad sobre un pedazo cortado, por el camino de una tecla de verdad pero sin teclear nada en el Mac:
    /// el evento se le entrega a la ventana de prueba con `sendEvent`, que lo pasa a su primer respondedor. Primero sobre el
    /// pedazo entero (la velocidad cambia) y después sobre el mismo pedazo cortado (no cambia y sale el aviso). Imprime lo
    /// que pasó y deja `editor-real-pedazo-cortado.png` con el aviso a la vista. Necesita una grabación con dos pedazos o
    /// más; lo que cambia no se guarda en el proyecto si el editor está en espejo.
    private static func teclaSobrePedazoCortado(_ modelo: ModeloEditor, ventana: NSWindow, en carpeta: URL, pantalla: NSScreen) -> [URL] {
        guard modelo.proyecto.contenido.count >= 2 else {
            print("Tecla sobre un pedazo cortado: la grabación tiene menos de dos pedazos, no se prueba.")
            return []
        }
        func tecla(_ caracter: String, codigo: UInt16) {
            guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: ventana.windowNumber, context: nil, characters: caracter,
                                           charactersIgnoringModifiers: caracter, isARepeat: false, keyCode: codigo) else { return }
            ventana.sendEvent(e)
            girar(0.4)
        }
        let i = 1
        modelo.pestanaEstilo = .fondo
        modelo.seleccion = .pedazo(i)
        girar(0.4)
        let inicial = modelo.proyecto.contenido[i].velocidad
        tecla("2", codigo: 19)
        print("Tecla 2 sobre un pedazo entero: velocidad \(inicial) → \(modelo.proyecto.contenido[i].velocidad)")
        tecla("1", codigo: 18)
        modelo.ejecutar(.alternarCorte(i))
        modelo.seleccion = .pedazo(i)
        girar(3.2)                                    // que se vaya el aviso del corte (dura 2,6 s)
        let antes = modelo.proyecto.contenido[i].velocidad
        tecla("2", codigo: 19)
        print("Tecla 2 sobre el pedazo cortado (cortado: \(modelo.proyecto.contenido[i].cortado)): velocidad \(antes) → "
              + "\(modelo.proyecto.contenido[i].velocidad); aviso: \(modelo.aviso ?? "ninguno")")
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
