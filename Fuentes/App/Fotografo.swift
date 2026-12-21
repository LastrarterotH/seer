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
/// Con `--puntero` al final no fotografía nada: prueba el puntero de verdad sobre los bordes de los bloques de zoom
/// (`punteroEnBordesDeZoom`). Es lo único que toma el Mac, unos segundos, y solo si lleva un rato sin uso.
///
/// Necesita el permiso de grabación de pantalla; si falta, no lo pide: avisa y termina. Hay que lanzarlo con
/// `open -n -W -a Seer.app --args --fotografiar <carpeta>` para que el permiso sea el de la app.
@MainActor
enum Fotografo {
    /// SEER_FOTOS=barra: la falla de la barra de menús del 2026-12-21 (registro de actividad, 14:21). Seer, de fondo, está
    /// activa (se hizo clic en su panel) y abre una ventana que la vuelve app normal: macOS dejaba la barra con la app de
    /// antes, que se veía con los menús de Seer pero no respondía. Toma el frente unos 3 s y se lo devuelve a quien lo tenía.
    private static func probarBarra() -> Never {
        let antes = NSWorkspace.shared.frontmostApplication
        let yo = NSRunningApplication.current.processIdentifier
        func duena() -> String {
            let a = NSWorkspace.shared.menuBarOwningApplication
            return a?.processIdentifier == yo ? "esta Seer" : (a?.bundleIdentifier ?? "nadie")
        }
        // macOS no deja que una app se active sola: la activa un clic de verdad, como el que se hace en el panel.
        let señal = NSWindow(contentRect: NSRect(x: 200, y: 400, width: 320, height: 120), styleMask: [.titled], backing: .buffered, defer: false)
        señal.isReleasedWhenClosed = false
        señal.title = "Prueba de la barra: haz clic aquí"
        señal.level = .floating
        señal.orderFrontRegardless()
        // Aquí sí se reparten los eventos: `girar` solo hace girar el ciclo, y la ventana no recibiría el clic.
        func atender(_ segundos: Double) {
            let fin = Date().addingTimeInterval(segundos)
            while Date() < fin {
                if let e = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.02), inMode: .default, dequeue: true) {
                    NSApp.sendEvent(e)
                }
            }
        }
        let tope = Date().addingTimeInterval(600)
        while !NSApp.isActive && Date() < tope { atender(0.1) }
        guard NSApp.isActive else { print("Nadie hizo clic: no se probó."); exit(4) }
        atender(0.5)
        print("De fondo y activa: activa \(NSApp.isActive), barra de \(duena())")
        let w = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 320, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.makeKeyAndOrderFront(nil)
        señal.orderOut(nil)
        let menu = NSMenu(), app = NSMenuItem()
        app.submenu = NSMenu(title: "Seer")
        menu.addItem(app)
        NSApp.mainMenu = menu                          // como el editor: el menú antes del cambio de modo
        PoliticaApp.fijar(.regular, motivo: "prueba de la barra")
        atender(1.5)
        print("Ya normal: activa \(NSApp.isActive), barra de \(duena())")
        w.orderOut(nil)
        NSApp.setActivationPolicy(.accessory)
        antes?.activate()
        girar(0.5)
        exit(0)
    }

    static func correr(_ a: [String]) -> Never {
        setlinebuf(stdout)                            // si algo se cae a mitad de camino, lo impreso hasta ahí queda
        var a = a
        let conPuntero = a.last == "--puntero"
        if conPuntero { a.removeLast() }
        guard a.count == 1 || a.count == 2, !conPuntero || a.count == 2 else { Principal.usoYSalir() }
        let carpeta = URL(fileURLWithPath: (a[0] as NSString).expandingTildeInPath)
        let proyecto = a.count == 2 ? URL(fileURLWithPath: (a[1] as NSString).expandingTildeInPath) : nil
        guard CGPreflightScreenCaptureAccess() else {
            print("Sin permiso de grabación de pantalla: no se fotografió nada.")
            exit(2)
        }
        if conPuntero {
            let quieto = segundosSinUso()
            guard quieto >= 45 else { print("Puntero: el Mac está en uso (última entrada hace \(Int(quieto)) s). No se probó."); exit(3) }
            alFrenteAntes = NSWorkspace.shared.frontmostApplication       // antes de pedir el frente: a esa se le devuelve
        }
        let app = NSApplication.shared
        app.setActivationPolicy(conPuntero ? .regular : .accessory)
        app.finishLaunching()
        if ProcessInfo.processInfo.environment["SEER_FOTOS"] == "barra" { probarBarra() }
        // macOS solo le da el frente a una app recién lanzada (o a la que el usuario eligió): se pide desde el arranque.
        if conPuntero { app.activate(ignoringOtherApps: true) }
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
            var escritos = conPuntero ? [] : try Muestras.fotografiar(en: carpeta)
            if let proyecto { escritos += editorDeVerdad(proyecto, en: carpeta, pantalla: pantalla, soloPuntero: conPuntero) }
            for u in escritos { print("Fotografié \(u.path)") }
            print("Escala de la pantalla: \(pantalla.backingScaleFactor)")
            exit(0)
        } catch {
            print("No pude fotografiar la interfaz: \(error.localizedDescription)")
            exit(1)
        }
    }

    /// El editor de verdad sobre `proyecto`, en el área visible de `pantalla`: una foto por pestaña del panel de estilos.
    private static func editorDeVerdad(_ proyecto: URL, en carpeta: URL, pantalla: NSScreen, soloPuntero: Bool = false) -> [URL] {
        let app = ModeloApp(preferencias: Preferencias(), guardarEn: nil)
        let editor = VentanaEditor(carpeta: proyecto, app: app, grabacion: nil, exportar: { _, _ in }, alCerrar: { _ in })
        let ventana = editor.abrirDetras(pantalla.visibleFrame)
        editor.cargar(espejo: true)
        let limite = Date().addingTimeInterval(15)
        while editor.modelo == nil && Date() < limite { girar(0.1) }
        guard let modelo = editor.modelo else { print("El editor no terminó de cargar \(proyecto.path)."); return [] }
        girar(2.5)                                    // la vista previa y las miniaturas de la línea de tiempo
        if soloPuntero {
            punteroEnBordesDeZoom(modelo, ventana: ventana)
            ventana.orderOut(nil)
            return []
        }
        var escritos: [URL] = []
        // SEER_FOTOS=tapar: solo el recorrido de Tapar (para probarlo sin esperar los demás); =redes, solo el de los formatos
        // para redes.
        if ProcessInfo.processInfo.environment["SEER_FOTOS"] == "tapar" {
            escritos += tapar(modelo, ventana: ventana, en: carpeta, pantalla: pantalla)
            ventana.orderOut(nil)
            return escritos
        }
        if ProcessInfo.processInfo.environment["SEER_FOTOS"] == "subtitulos" {
            escritos += subtitulos(modelo, ventana: ventana, en: carpeta, pantalla: pantalla)
            ventana.orderOut(nil)
            return escritos
        }
        if ProcessInfo.processInfo.environment["SEER_FOTOS"] == "silencios" {
            escritos += silencios(modelo, ventana: ventana, en: carpeta, pantalla: pantalla)
            ventana.orderOut(nil)
            return escritos
        }
        if ProcessInfo.processInfo.environment["SEER_FOTOS"] == "varios" {
            escritos += varios(modelo, ventana: ventana, en: carpeta, pantalla: pantalla)
            ventana.orderOut(nil)
            return escritos
        }
        if ProcessInfo.processInfo.environment["SEER_FOTOS"] == "redes" {
            escritos += redes(modelo, ventana: ventana, en: carpeta, pantalla: pantalla)
            ventana.orderOut(nil)
            return escritos
        }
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
        escritos += pistaDeMusica(modelo, ventana: ventana, en: carpeta, pantalla: pantalla)
        escritos += teclaSobrePedazoCortado(modelo, ventana: ventana, en: carpeta, pantalla: pantalla)
        escritos += tapar(modelo, ventana: ventana, en: carpeta, pantalla: pantalla)
        escritos += redes(modelo, ventana: ventana, en: carpeta, pantalla: pantalla)
        escritos += varios(modelo, ventana: ventana, en: carpeta, pantalla: pantalla)
        ventana.orderOut(nil)
        return escritos
    }

    /// Subtítulos (1.5): el botón de la cabecera transcribe la voz (espera hasta 4 min), un clic elige un subtítulo y la vista
    /// previa lo muestra, y la hoja de Exportar trae su fila. Deja fotos `editor-real-subtitulos-…`. Necesita una copia con voz.
    private static func subtitulos(_ modelo: ModeloEditor, ventana: NSWindow, en carpeta: URL, pantalla: NSScreen) -> [URL] {
        func buscar<T: NSView>(_ v: NSView?, _ tipo: T.Type) -> T? {
            guard let v else { return nil }
            if let x = v as? T { return x }
            for h in v.subviews { if let x = buscar(h, tipo) { return x } }
            return nil
        }
        var escritos: [URL] = []
        func guardar(_ img: CGImage?, _ nombre: String) {
            guard let img else { return }
            let url = carpeta.appendingPathComponent("editor-real-subtitulos-\(nombre).png")
            guard let d = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return }
            CGImageDestinationAddImage(d, img, nil)
            if CGImageDestinationFinalize(d) { escritos.append(url) }
        }
        func foto(_ nombre: String) { girar(0.8); guardar(fotografiar(ventana, escala: pantalla.backingScaleFactor), nombre) }
        func clic(_ p: NSPoint) {
            for tipo in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let e = NSEvent.mouseEvent(with: tipo, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: ventana.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                                              pressure: tipo == .leftMouseUp ? 0 : 1) { ventana.sendEvent(e) }
                girar(0.1)
            }
            girar(0.4)
        }
        modelo.seleccion = nil
        modelo.cambiar { $0.bloquesSubtitulos = [] }
        girar(1)
        guard let cab = buscar(ventana.contentView, CabeceraSubtitulos.self), let boton = buscar(cab, BotonCabecera.self),
              let linea = buscar(ventana.contentView, LineaTiempo.self), let arriba = linea.arribaDe({ $0 is BarraSubtitulos }) else {
            print("Subtítulos: no encontré la barra, su cabecera o su botón.")
            return []
        }
        print("Botón: «\(boton.titulo)», activo \(boton.activo), ayuda \(boton.toolTip ?? "-")")
        let inicio = Date()
        clic(boton.convert(NSPoint(x: boton.bounds.midX, y: boton.bounds.midY), to: nil))
        girar(2)
        print("Al empezar: «\(boton.titulo)»")
        foto("1-transcribiendo")
        let tope = Date().addingTimeInterval(240)
        while modelo.proyecto.bloquesSubtitulos.isEmpty && Date() < tope && !(modelo.aviso ?? "").contains(L("No se pudo transcribir la voz")) && !(modelo.aviso ?? "").contains(L("No se oye voz para transcribir")) { girar(1) }
        let s = modelo.proyecto.bloquesSubtitulos
        print(String(format: "Transcripción: %d subtítulos en %.0f s; aviso %@; botón «%@»", s.count, Date().timeIntervalSince(inicio),
                     modelo.aviso ?? "ninguno", boton.titulo))
        for x in s.prefix(6) { print(String(format: "  [%.2f–%.2f] %@", x.inicio, x.fin, x.texto)) }
        guard s.count > 2 else { return escritos }
        // Un clic sobre el tercer subtítulo: queda elegido y el cabezal va a él.
        let k = 2
        let xf = modelo.vista.xFinal(modelo.mapa.aFinal((s[k].inicio + s[k].fin) / 2))
        clic(linea.convert(NSPoint(x: CGFloat(xf) + MedidasEditor.cabeceras, y: linea.bounds.height - 1 - (arriba + 28)), to: nil))
        print(String(format: "Clic en el tercero: elegido %@, cabezal %.2f s", String(describing: modelo.seleccion), modelo.cabezal))
        girar(2)
        foto("2-elegido")
        guardar(Muestras.fotografo?(AnyView(HojaExportar(modelo: modelo, alCancelar: {}, alExportar: { _ in })
            .frame(width: 430).background(PaletaEditor.ventana.color))), "3-hoja-exportar")
        // El estilo: el globo solo, y la vista previa con tres combinaciones.
        guardar(Muestras.fotografo?(AnyView(EstiloSubtitulosVista(modelo: modelo).background(PaletaEditor.ventana.color))), "4-globo-estilo")
        let combinaciones: [(String, (inout EstiloSubtitulos) -> Void)] = [
            ("5-contorno-amarillo-arriba", { $0.fondo = .contorno; $0.color = EstiloSubtitulos.colores[1].color; $0.posicion = .arriba }),
            ("6-clara-negro-medio-grande", { $0.fondo = .claro; $0.color = EstiloSubtitulos.colores[3].color; $0.posicion = .medio; $0.tamano = 1.4 }),
            ("7-oscura-celeste-chica", { $0 = EstiloSubtitulos(); $0.color = EstiloSubtitulos.colores[2].color; $0.tamano = 0.7 }),
        ]
        for (nombre, cambio) in combinaciones {
            modelo.cambiarEstilo { cambio(&$0.subtitulos) }
            girar(2.5)
            foto(nombre)
        }
        return escritos
    }

    /// Acortar silencios (1.5) con el mouse y el teclado simulados: el botón de la cabecera de Contenido abre la hoja, Return
    /// acorta (acelerar ×4 y pausas de 1,5 s, lo de entrada), y un deshacer lo devuelve todo. Imprime cada paso y deja fotos
    /// `editor-real-silencios-…` (la hoja, sola). Necesita una grabación con voz; el editor guarda: se le pasa una copia.
    private static func silencios(_ modelo: ModeloEditor, ventana: NSWindow, en carpeta: URL, pantalla: NSScreen) -> [URL] {
        func buscar<T: NSView>(_ v: NSView?, _ tipo: T.Type) -> T? {
            guard let v else { return nil }
            if let x = v as? T { return x }
            for h in v.subviews { if let x = buscar(h, tipo) { return x } }
            return nil
        }
        var escritos: [URL] = []
        func foto(_ w: NSWindow, _ nombre: String) {
            girar(0.6)
            guard let foto = fotografiar(w, escala: pantalla.backingScaleFactor) else { return }
            let url = carpeta.appendingPathComponent("editor-real-silencios-\(nombre).png")
            guard let d = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return }
            CGImageDestinationAddImage(d, foto, nil)
            if CGImageDestinationFinalize(d) { escritos.append(url) }
        }
        func estado() -> String {
            let c = modelo.proyecto.contenido
            let rapidos = c.filter { $0.velocidad == velocidadSilencios }.count, cortados = c.filter(\.cortado).count
            return "\(c.count) pedazos (\(rapidos) a ×4, \(cortados) cortados); el video dura \(formatoDuracion(modelo.mapa.duracionFinal)); "
                + "aviso \(modelo.aviso ?? "ninguno")"
        }
        modelo.seleccion = nil
        modelo.rango = nil
        girar(1)
        guard let cab = buscar(ventana.contentView, CabeceraContenido.self), let boton = buscar(cab, BotonCabecera.self) else {
            print("Silencios: no encontré la cabecera de Contenido o su botón.")
            return []
        }
        print("Antes: \(estado()); botón activo \(boton.activo), ayuda \(boton.toolTip ?? "-")")
        foto(ventana, "1-cabecera")
        let centro = boton.convert(NSPoint(x: boton.bounds.midX, y: boton.bounds.midY), to: nil)
        for tipo in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let e = NSEvent.mouseEvent(with: tipo, location: centro, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: ventana.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                                          pressure: tipo == .leftMouseUp ? 0 : 1) { ventana.sendEvent(e) }
            girar(0.1)
        }
        girar(1.5)
        guard let hoja = ventana.attachedSheet else { print("Silencios: el botón no abrió la hoja."); return escritos }
        let limite = Date().addingTimeInterval(30)
        girar(4)
        while Date() < limite, hoja.isVisible, !(hoja.contentView.map { _ in true } ?? false) { girar(0.5) }
        print("Hoja abierta: \(Int(hoja.frame.width)) × \(Int(hoja.frame.height)) pt")
        // La hoja sola, armada aparte con la misma medición (la foto de una hoja pegada a su ventana no sale).
        let medicion = MedicionSilencios()
        medicion.medir(modelo)
        let tope = Date().addingTimeInterval(30)
        while medicion.porLargo == nil && Date() < tope { girar(0.2) }
        if let img = Muestras.fotografo?(AnyView(HojaSilencios(modelo: modelo, medicion: medicion, alCerrar: {})
            .background(PaletaEditor.ventana.color))) {
            let url = carpeta.appendingPathComponent("editor-real-silencios-2-hoja.png")
            if let d = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) {
                CGImageDestinationAddImage(d, img, nil)
                if CGImageDestinationFinalize(d) { escritos.append(url) }
            }
        }
        if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                    windowNumber: hoja.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
                                    isARepeat: false, keyCode: 36) { hoja.sendEvent(e) }
        girar(1.5)
        print("Return en la hoja: \(estado()); hoja abierta \(ventana.attachedSheet != nil)")
        foto(ventana, "3-acortado")
        modelo.deshacer(); girar(0.5)
        print("Un deshacer: \(estado())")
        return escritos
    }

    /// Varios elegidos (1.5) con el mouse simulado: el recuadro arrastrado en la barra Zoom, ⇧ + clic, el menú de varios,
    /// desactivar, ⌫ y deshacer; en Tapar, que arrastrar en vacío siga creando una tapa y que con ⇧ elija varias. Imprime cada
    /// paso y deja fotos `editor-real-varios-…`. El editor guarda lo que cambia: se le pasa una copia.
    private static func varios(_ modelo: ModeloEditor, ventana: NSWindow, en carpeta: URL, pantalla: NSScreen) -> [URL] {
        func buscar<T: NSView>(_ v: NSView?, _ tipo: T.Type) -> T? {
            guard let v else { return nil }
            if let x = v as? T { return x }
            for h in v.subviews { if let x = buscar(h, tipo) { return x } }
            return nil
        }
        var escritos: [URL] = []
        func foto(_ nombre: String) {
            girar(0.6)
            guard let foto = fotografiar(ventana, escala: pantalla.backingScaleFactor) else { return }
            let url = carpeta.appendingPathComponent("editor-real-varios-\(nombre).png")
            guard let d = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return }
            CGImageDestinationAddImage(d, foto, nil)
            if CGImageDestinationFinalize(d) { escritos.append(url) }
        }
        modelo.pestanaEstilo = .fondo
        modelo.seleccion = nil
        modelo.rango = nil
        modelo.cambiarEstilo { $0.proporcion = .dieciseisNovenos }
        let largo = modelo.mapa.duracionFinal
        func tg(_ f: Double) -> Double { modelo.mapa.aGrabacion(largo * f) }
        modelo.cambiar {
            $0.zooms = [(0.10, 0.16), (0.25, 0.31), (0.40, 0.46), (0.60, 0.66)].map {
                BloqueZoom(inicio: tg($0.0), fin: tg($0.1), nivel: 2, modo: .sigueMouse)
            }
            $0.bloquesTapar = [(0.12, 0.18), (0.50, 0.56), (0.80, 0.86)].map {
                BloqueTapar(inicio: tg($0.0), fin: tg($0.1), zonas: [zonaTaparNueva])
            }
        }
        girar(1)
        guard let linea = buscar(ventana.contentView, LineaTiempo.self),
              let arribaZoom = linea.arribaDe({ $0 is BarraZoom }), let arribaTapar = linea.arribaDe({ $0 is BarraTapar }) else {
            print("Varios: no encontré la línea de tiempo o sus barras.")
            return []
        }
        func punto(_ f: Double, _ arriba: CGFloat, _ y: CGFloat = 22) -> NSPoint {
            linea.convert(NSPoint(x: CGFloat(modelo.vista.xFinal(largo * f)) + MedidasEditor.cabeceras, y: linea.bounds.height - 1 - (arriba + y)),
                          to: nil)
        }
        func evento(_ tipo: NSEvent.EventType, _ p: NSPoint, _ mods: NSEvent.ModifierFlags = []) -> NSEvent? {
            NSEvent.mouseEvent(with: tipo, location: p, modifierFlags: mods, timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: ventana.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                               pressure: tipo == .leftMouseUp ? 0 : 1)
        }
        func clic(_ p: NSPoint, _ mods: NSEvent.ModifierFlags = []) {
            if let e = evento(.leftMouseDown, p, mods) { ventana.sendEvent(e) }
            girar(0.05)
            if let e = evento(.leftMouseUp, p, mods) { ventana.sendEvent(e) }
            girar(0.3)
        }
        func arrastrar(de a: NSPoint, a b: NSPoint, _ mods: NSEvent.ModifierFlags = [], antesDeSoltar: (() -> Void)? = nil) {
            if let e = evento(.leftMouseDown, a, mods) { ventana.sendEvent(e) }
            girar(0.05)
            for k in 1...12 {
                let f = CGFloat(k) / 12
                if let e = evento(.leftMouseDragged, NSPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f), mods) { ventana.sendEvent(e) }
                girar(0.02)
            }
            antesDeSoltar?()
            if let e = evento(.leftMouseUp, b, mods) { ventana.sendEvent(e) }
            girar(0.4)
        }
        func tecla(_ c: String, _ codigo: UInt16, _ mods: NSEvent.ModifierFlags = []) {
            guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: ventana.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c,
                                           isARepeat: false, keyCode: codigo) else { return }
            ventana.sendEvent(e)
            girar(0.4)
        }
        func menu(_ p: NSPoint) -> NSMenu? {
            guard let e = NSEvent.mouseEvent(with: .rightMouseDown, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: ventana.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return nil }
            return linea.menu(for: e)
        }
        func estado() -> String {
            let z = modelo.proyecto.zooms.enumerated().map { "\($0.offset)\($0.element.activo ? "" : " (desactivado)")" }.joined(separator: ", ")
            let t = modelo.proyecto.bloquesTapar.enumerated().map { "\($0.offset)\($0.element.activo ? "" : " (desactivada)")" }.joined(separator: ", ")
            return "zooms [\(z)]; tapas [\(t)]; elegido \(String(describing: modelo.seleccion)); "
                + String(format: "cabezal %.2f s; ", modelo.cabezal) + "aviso \(modelo.aviso ?? "ninguno")"
        }
        foto("1-inicio")
        // 1. Zoom: arrastrar en vacío de antes del primero hasta dentro del tercero.
        arrastrar(de: punto(0.05, arribaZoom), a: punto(0.43, arribaZoom), antesDeSoltar: { foto("2-recuadro") })
        print("Recuadro en Zoom del 5 al 43 %: \(estado())")
        foto("3-tres-elegidos")
        // 2. ⇧ + clic en el cuarto lo suma; en el segundo lo saca.
        clic(punto(0.63, arribaZoom), .shift)
        print("⇧ + clic en el cuarto: \(estado())")
        clic(punto(0.28, arribaZoom), .shift)
        print("⇧ + clic en el segundo: \(estado())")
        // 3. El clic derecho sobre uno de los elegidos, y Desactivar desde ahí.
        let m1 = menu(punto(0.13, arribaZoom))
        print("Clic derecho sobre un elegido: \(m1?.items.map(\.title) ?? [])")
        if let m1, !m1.items.isEmpty { m1.performActionForItem(at: 0); girar(0.4) }
        print("Desactivar desde el menú: \(estado())")
        foto("4-desactivados")
        let m2 = menu(punto(0.13, arribaZoom))
        print("Clic derecho otra vez: \(m2?.items.map(\.title) ?? [])")
        // 4. ⌫ quita los elegidos; ⌘Z los devuelve.
        tecla("\u{7F}", 51)
        print("⌫ con varios: \(estado())")
        modelo.deshacer(); girar(0.4)
        print("Un deshacer: \(estado())")
        // 5. Un clic normal sobre uno deja solo ese; su menú tiene Activar.
        clic(punto(0.13, arribaZoom))
        print("Clic sobre el primero: \(estado())")
        let m3 = menu(punto(0.13, arribaZoom))
        print("Su menú: \(m3?.items.map { $0.isSeparatorItem ? "—" : $0.title } ?? [])")
        foto("5-uno-desactivado")
        // 6. Un clic en vacío suelta todo.
        clic(punto(0.52, arribaZoom))
        print("Clic en vacío: \(estado())")
        // 7. Tapar: arrastrar en vacío sigue creando una tapa (y se deshace).
        arrastrar(de: punto(0.30, arribaTapar), a: punto(0.36, arribaTapar))
        print("Arrastrar en vacío en Tapar: \(estado())")
        modelo.deshacer(); girar(0.4)
        print("Un deshacer: \(estado())")
        // 8. ⇧ + arrastrar en vacío elige las tapas que toca.
        modelo.seleccion = nil
        arrastrar(de: punto(0.08, arribaTapar), a: punto(0.53, arribaTapar), .shift, antesDeSoltar: { foto("6-recuadro-tapar") })
        print("⇧ + recuadro en Tapar del 8 al 53 %: \(estado())")
        clic(punto(0.83, arribaTapar), .shift)
        print("⇧ + clic en la tercera: \(estado())")
        foto("7-tapas-elegidas")
        let m4 = menu(punto(0.15, arribaTapar))
        print("Clic derecho sobre una elegida: \(m4?.items.map(\.title) ?? [])")
        // 9. Las flechas con varios elegidos.
        tecla(String(UnicodeScalar(NSRightArrowFunctionKey)!), 124)
        print("Flecha derecha con varias: \(estado())")
        return escritos
    }

    /// Los formatos para redes (1.5): 9:16 con la cámara en su esquina y abajo, la fila de un bloque de cámara, un zoom elegido
    /// (la vista previa pasa a la grabación entera y el recuadro tiene la forma del cuadro) que se arrastra y se estira con el
    /// mouse simulado, 4:5 y la hoja de Exportar. Imprime cada paso y deja una foto por estado (`editor-real-redes-…`). El
    /// editor guarda lo que cambia: se le pasa una copia.
    private static func redes(_ modelo: ModeloEditor, ventana: NSWindow, en carpeta: URL, pantalla: NSScreen) -> [URL] {
        func buscar<T: NSView>(_ v: NSView?, _ tipo: T.Type) -> T? {
            guard let v else { return nil }
            if let x = v as? T { return x }
            for h in v.subviews { if let x = buscar(h, tipo) { return x } }
            return nil
        }
        var escritos: [URL] = []
        func guardar(_ foto: CGImage?, _ nombre: String) {
            guard let foto else { return }
            let url = carpeta.appendingPathComponent("editor-real-redes-\(nombre).png")
            guard let d = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return }
            CGImageDestinationAddImage(d, foto, nil)
            if CGImageDestinationFinalize(d) { escritos.append(url) }
        }
        func foto(_ nombre: String) {
            girar(0.6)
            guardar(fotografiar(ventana, escala: pantalla.backingScaleFactor), nombre)
        }
        guard let previa = buscar(ventana.contentView, PreviaEditor.self) else { print("Redes: no encontré la vista previa."); return [] }
        let capa = previa.capa
        func evento(_ tipo: NSEvent.EventType, _ p: NSPoint) -> NSEvent? {
            NSEvent.mouseEvent(with: tipo, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: ventana.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                               pressure: tipo == .leftMouseUp ? 0 : 1)
        }
        func arrastrar(de a: NSPoint, a b: NSPoint) {
            if let e = evento(.leftMouseDown, a) { ventana.sendEvent(e) }
            girar(0.05)
            for k in 1...10 {
                let f = CGFloat(k) / 10
                if let e = evento(.leftMouseDragged, NSPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)) { ventana.sendEvent(e) }
                girar(0.02)
            }
            if let e = evento(.leftMouseUp, b) { ventana.sendEvent(e) }
            girar(0.4)
        }
        /// Un punto normalizado del área de contenido sobre la vista previa, en coordenadas de la ventana.
        func enVideo(_ x: Double, _ y: Double) -> NSPoint {
            guard let g = capa.geometria else { return .zero }
            let r = EscenaPrevia(marco: capa.marco, lienzo: g.lienzo, areaContenido: g.area).aVista(contenido: CGRect(x: x, y: y, width: 0, height: 0))
            return capa.convert(NSPoint(x: r.minX, y: capa.bounds.height - r.minY), to: nil)
        }
        func estado() -> String {
            let e = modelo.proyecto.estilo
            let g = capa.geometria.map { "lienzo de la vista \(Int($0.lienzo.width)) × \(Int($0.lienzo.height))" } ?? "sin geometría"
            let r = capa.recuadro.map { String(format: "recuadro (%.3f, %.3f, %.3f × %.3f) base %.3f × %.3f", $0.rect.minX, $0.rect.minY,
                                               $0.rect.width, $0.rect.height, $0.base.width, $0.base.height) } ?? "sin recuadro"
            let z = modelo.proyecto.zooms.map { z -> String in
                if case .fijo(let c) = z.modo { return String(format: "[×%.1f fijo en (%.3f, %.3f)]", z.nivel, c.x, c.y) }
                return String(format: "[×%.1f sigue al mouse]", z.nivel)
            }.joined(separator: " ")
            return "proporción \(e.proporcion.rawValue), cámara abajo \(e.camaraAbajo); vista \(String(format: "%.4f", previa.aspecto)) "
                + "(\(previa.proporcion.rawValue)); \(g); \(r); zooms \(z.isEmpty ? "ninguno" : z); elegido \(String(describing: modelo.seleccion))"
        }

        modelo.pestanaEstilo = .fondo
        modelo.seleccion = nil
        modelo.rango = nil
        modelo.cambiar { $0.zooms = []; $0.bloquesTapar = [] }
        let medio = modelo.mapa.duracionFinal / 2
        modelo.cabezal = modelo.mapa.aGrabacion(medio)
        girar(1)
        // 1. 9:16 con la cámara en su esquina.
        modelo.cambiarEstilo { $0.proporcion = .nueveDieciseis }
        girar(1.5)
        print("9:16: \(estado())")
        foto("1-vertical")
        // 2. La cámara abajo, y la fila de su bloque.
        modelo.cambiarEstilo { $0.camaraAbajo = true }
        girar(1.5)
        print("Cámara abajo: \(estado()); cámara arrastrable \(capa.camara == nil ? "no" : "sí")")
        foto("2-camara-abajo")
        if let k = modelo.proyecto.camara.firstIndex(where: { $0.inicio <= modelo.cabezal && modelo.cabezal < $0.fin }) {
            modelo.seleccion = .camara(k)
            girar(0.8)
            foto("3-fila-camara")
            modelo.seleccion = nil
        }
        // 3. Un zoom elegido: la vista previa pasa a la grabación entera y el recuadro tiene la forma del recorte.
        let t = modelo.cabezal
        modelo.cambiar { $0.zooms = [BloqueZoom(inicio: t - 2, fin: t + 2, nivel: 2, modo: .sigueMouse)] }
        print("Antes de elegir el zoom: recorrido \(String(describing: modelo.recorrido)), cabezal \(modelo.cabezal)")
        // El mouse simulado de los recorridos anteriores puede haber quedado "sobre" la línea de tiempo: la vista mostraría ese
        // instante y no el del cabezal. Con el mouse de verdad, al ir a la vista previa sale de la línea y esto se suelta.
        modelo.recorrido = nil
        modelo.seleccion = .zoom(0)
        // Cada 20 ms durante el cambio: la forma de la vista no debe cambiar antes de que llegue la imagen nueva.
        for k in 0..<8 { girar(0.02); print("  a los \((k + 1) * 20) ms: \(estado().prefix(110))") }
        let desde = Date()
        while capa.recuadro == nil && Date().timeIntervalSince(desde) < 8 { girar(0.1) }
        print(String(format: "El recuadro tardó %.1f s en aparecer", Date().timeIntervalSince(desde)))
        girar(0.5)
        print("Zoom elegido: \(estado())")
        foto("4-zoom-elegido")
        // 4. Arrastrar el recuadro de lado (queda fijo en otro centro) y estirar su esquina de abajo a la derecha.
        if let r = capa.recuadro?.rect {
            arrastrar(de: enVideo(r.midX, r.midY), a: enVideo(r.midX + 0.3, r.midY + 0.1))
            print("Arrastrar el recuadro: \(estado())")
            if let r2 = capa.recuadro?.rect {
                arrastrar(de: enVideo(r2.maxX, r2.maxY), a: enVideo(r2.maxX + 0.05, r2.maxY + 0.2))
                print("Estirar su esquina: \(estado())")
            }
            foto("5-zoom-movido")
        }
        // 5. Sin nada elegido vuelve el cuadro de redes.
        modelo.seleccion = nil
        girar(1.5)
        print("Sin elegir: \(estado())")
        foto("6-vuelta")
        // 6. 4:5 (la fila Cámara no va).
        modelo.cambiarEstilo { $0.proporcion = .cuatroQuintos }
        girar(1.5)
        print("4:5: \(estado())")
        foto("7-cuatro-quintos")
        // 7. La hoja de Exportar en 9:16.
        modelo.cambiarEstilo { $0.proporcion = .nueveDieciseis }
        girar(0.5)
        guardar(Muestras.fotografo?(AnyView(HojaExportar(modelo: modelo, alCancelar: {}, alExportar: { _ in })
            .frame(width: 430).background(PaletaEditor.ventana.color))), "8-hoja-exportar")
        // 8. Ida y vuelta entre todas las proporciones: la vista toma la forma elegida, también al volver a 16:9 (en la 1.5 se
        // quedaba con la anterior), y la imagen se arma con esa misma forma.
        let todas: [ProporcionCuadro] = [.dieciseisNovenos, .nueveDieciseis, .cuatroQuintos, .grabacion]
        var malas = 0
        // Con la cámara abajo no hay cámara que arrastrar y la capa no recibe el lienzo: se mide con ella en su esquina.
        modelo.cambiarEstilo { $0.camaraAbajo = false }
        for antes in todas {
            for despues in todas where despues != antes {
                for p in [antes, despues] { modelo.cambiarEstilo { $0.proporcion = p }; girar(1.2) }
                let real = lienzoSalida(modelo.proyecto.salida, proporcion: despues, grabacion: modelo.eventos.tamanoPuntos)
                let debe = Double(real.width / real.height)
                let g = capa.geometria.map { Double($0.lienzo.width / $0.lienzo.height) } ?? 0
                let bien = abs(previa.aspecto - debe) < 0.02 && abs(g - debe) < 0.02
                if !bien { malas += 1 }
                print("  \(antes.rawValue) → \(despues.rawValue): vista \(String(format: "%.3f", previa.aspecto)), imagen "
                      + "\(String(format: "%.3f", g)), debe \(String(format: "%.3f", debe)) \(bien ? "OK" : "MAL")")
            }
        }
        print("Ida y vuelta de proporciones: \(malas == 0 ? "OK" : "\(malas) MAL")")
        modelo.cambiarEstilo { $0.proporcion = .cuatroQuintos }
        girar(1)
        modelo.cambiarEstilo { $0.proporcion = .dieciseisNovenos }
        foto("9-vuelta-a-16-9")
        return escritos
    }

    /// Tapar (1.5) con el mouse simulado, primero lo que intentaría alguien que no conoce el diseño: doble clic en la barra,
    /// arrastrar la zona en la vista previa, estirar una esquina, dibujar otra zona arrastrando sobre el video, el clic derecho,
    /// los tres estilos, arrastrar de lado en la barra vacía, la T, ⌫, mover y estirar el bloque, y los menús. Imprime cada paso
    /// y deja una foto por estado (`editor-real-tapar-…`). El editor guarda lo que cambia: se le pasa una copia.
    private static func tapar(_ modelo: ModeloEditor, ventana: NSWindow, en carpeta: URL, pantalla: NSScreen) -> [URL] {
        func buscar<T: NSView>(_ v: NSView?, _ tipo: T.Type) -> T? {
            guard let v else { return nil }
            if let x = v as? T { return x }
            for h in v.subviews { if let x = buscar(h, tipo) { return x } }
            return nil
        }
        var escritos: [URL] = []
        func foto(_ nombre: String) {
            girar(0.6)
            guard let foto = fotografiar(ventana, escala: pantalla.backingScaleFactor) else { return }
            let url = carpeta.appendingPathComponent("editor-real-tapar-\(nombre).png")
            guard let d = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return }
            CGImageDestinationAddImage(d, foto, nil)
            if CGImageDestinationFinalize(d) { escritos.append(url) }
        }
        modelo.pestanaEstilo = .fondo
        modelo.seleccion = nil
        modelo.rango = nil
        if !modelo.proyecto.bloquesTapar.isEmpty { modelo.cambiar { $0.bloquesTapar = [] } }
        girar(1)
        guard let linea = buscar(ventana.contentView, LineaTiempo.self), let arriba = linea.arribaDe({ $0 is BarraTapar }),
              let previa = buscar(ventana.contentView, PreviaEditor.self) else {
            print("Tapar: no encontré la línea de tiempo, su barra o la vista previa.")
            return []
        }
        let capa = previa.capa
        print("Tapar: la barra empieza a los \(Int(arriba)) pt de la línea (que mide \(Int(linea.bounds.height))); ventana "
              + "\(Int(ventana.frame.width)) × \(Int(ventana.frame.height))")
        foto("1-sin-tapas")
        let largo = modelo.mapa.duracionFinal
        /// Un punto de la barra Tapar en coordenadas de la ventana: `tf` en segundos del video final, `y` desde arriba de la barra.
        func punto(_ tf: Double, _ y: Double = 22) -> NSPoint {
            linea.convert(NSPoint(x: CGFloat(modelo.vista.xFinal(tf)) + MedidasEditor.cabeceras, y: linea.bounds.height - 1 - (arriba + CGFloat(y))),
                          to: nil)
        }
        /// Un punto de la grabación (normalizado, origen arriba-izquierda) sobre la vista previa, en coordenadas de la ventana.
        func enVideo(_ x: Double, _ y: Double) -> NSPoint {
            guard let g = capa.geometria else { return .zero }
            let r = EscenaPrevia(marco: capa.marco, lienzo: g.lienzo, areaContenido: g.area).aVista(contenido: CGRect(x: x, y: y, width: 0, height: 0))
            return capa.convert(NSPoint(x: r.minX, y: capa.bounds.height - r.minY), to: nil)
        }
        func evento(_ tipo: NSEvent.EventType, _ p: NSPoint, clics: Int = 1) -> NSEvent? {
            NSEvent.mouseEvent(with: tipo, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: ventana.windowNumber, context: nil, eventNumber: 0, clickCount: clics,
                               pressure: tipo == .leftMouseUp || tipo == .mouseMoved ? 0 : 1)
        }
        func clic(_ p: NSPoint, clics: Int = 1) {
            if let e = evento(.leftMouseDown, p, clics: clics) { ventana.sendEvent(e) }
            girar(0.05)
            if let e = evento(.leftMouseUp, p, clics: clics) { ventana.sendEvent(e) }
            girar(0.3)
        }
        func tecla(_ c: String, _ codigo: UInt16) {
            guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: ventana.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c,
                                           isARepeat: false, keyCode: codigo) else { return }
            ventana.sendEvent(e)
            girar(0.4)
        }
        func bajar(_ p: NSPoint) { if let e = evento(.leftMouseDown, p) { ventana.sendEvent(e) }; girar(0.05) }
        func llevar(de a: NSPoint, a b: NSPoint, pasos: Int = 10) {
            for k in 1...pasos {
                let f = CGFloat(k) / CGFloat(pasos)
                if let e = evento(.leftMouseDragged, NSPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)) { ventana.sendEvent(e) }
                girar(0.02)
            }
        }
        func soltar(_ p: NSPoint) { if let e = evento(.leftMouseUp, p) { ventana.sendEvent(e) }; girar(0.4) }
        func arrastrar(de a: NSPoint, a b: NSPoint) { bajar(a); llevar(de: a, a: b); soltar(b) }
        func menuBarra(_ p: NSPoint) -> NSMenu? {
            guard let e = NSEvent.mouseEvent(with: .rightMouseDown, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: ventana.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return nil }
            return linea.menu(for: e)
        }
        func menuVideo(_ p: NSPoint) -> NSMenu? {
            guard let e = NSEvent.mouseEvent(with: .rightMouseDown, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: ventana.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return nil }
            return capa.menu(for: e)
        }
        func zonas(_ b: BloqueTapar) -> String {
            b.zonas.map { String(format: "(%.3f, %.3f, %.3f × %.3f)", $0.minX, $0.minY, $0.width, $0.height) }.joined(separator: " ")
        }
        func estado() -> String {
            let b = modelo.proyecto.bloquesTapar.map { String(format: "[%.2f a %.2f s, %@, zonas %@]", $0.inicio, $0.fin, nombreEstiloTapar($0.estilo), zonas($0)) }
            return "tapas \(b.isEmpty ? "ninguna" : b.joined(separator: " ")); elegido \(String(describing: modelo.seleccion)); "
                + String(format: "cabezal %.2f s; ", modelo.cabezal) + "zonas a la vista \(capa.zonas?.count ?? 0)"
        }

        // 1. Doble clic en la barra vacía: una tapa de 3 s ahí, elegida, con su zona a la vista.
        clic(punto(largo * 0.2))
        clic(punto(largo * 0.2), clics: 2)
        girar(1.2)                                    // la vista previa se rearma sin zoom
        print("Doble clic en la barra Tapar: \(estado()); aviso: \(modelo.aviso ?? "ninguno")")
        foto("2-doble-clic")
        guard case .tapar(let i)? = modelo.seleccion, modelo.proyecto.bloquesTapar.indices.contains(i) else {
            print("Tapar: el doble clic no creó ni eligió una tapa; no sigo.")
            return escritos
        }
        // 2. Arrastrar la zona en la vista previa: se mueve (y es un solo paso de deshacer).
        let z0 = modelo.proyecto.bloquesTapar[i].zonas[0]
        arrastrar(de: enVideo(z0.midX, z0.midY), a: enVideo(z0.midX - 0.15, z0.midY - 0.25))
        print("Arrastrar la zona en el video: \(estado())")
        modelo.deshacer(); girar(0.3)
        print("Un deshacer: \(estado())")
        arrastrar(de: enVideo(z0.midX, z0.midY), a: enVideo(z0.midX - 0.15, z0.midY - 0.25))
        // 3. Estirar la esquina de abajo a la derecha.
        let z1 = modelo.proyecto.bloquesTapar[i].zonas[0]
        arrastrar(de: enVideo(z1.maxX, z1.maxY), a: enVideo(z1.maxX + 0.1, z1.maxY + 0.05))
        print("Estirar la esquina de abajo a la derecha: \(estado())")
        // 4. Arrastrar sobre el video donde no hay zona: otra zona.
        arrastrar(de: enVideo(0.55, 0.65), a: enVideo(0.85, 0.75))
        print("Arrastrar en vacío sobre el video: \(estado())")
        foto("3-dos-zonas")
        // Un clic en vacío sobre el video no crea nada.
        clic(enVideo(0.1, 0.9))
        print("Un clic en vacío sobre el video: \(estado())")
        // 5. El clic derecho sobre la segunda zona: "Quitar esta zona".
        let z2 = modelo.proyecto.bloquesTapar[i].zonas.last!
        let m1 = menuVideo(enVideo(z2.midX, z2.midY))
        print("Clic derecho sobre una zona: \(m1?.items.map(\.title) ?? [])")
        if let m1, !m1.items.isEmpty { m1.performActionForItem(at: 0); girar(0.3) }
        print("Quitar esta zona: \(estado())")
        let m2 = menuVideo(enVideo(modelo.proyecto.bloquesTapar[i].zonas[0].midX, modelo.proyecto.bloquesTapar[i].zonas[0].midY))
        if let m2, !m2.items.isEmpty { m2.performActionForItem(at: 0); girar(0.3) }
        print("Quitar la única zona: \(estado()); aviso: \(modelo.aviso ?? "ninguno")")
        // 6. Los tres estilos, con la tapa suelta (así se ve el efecto en la vista previa). Sin zooms, y la zona sobre el panel de
        // la derecha de la grabación (con texto), para que el efecto quede a la vista.
        modelo.cambiar { $0.zooms = []; $0.cambiarZonaTapar(i, zona: 0, a: CGRect(x: 0.62, y: 0.1, width: 0.3, height: 0.28)) }
        for (k, e) in EstiloTapar.allCases.enumerated() {
            modelo.cambiarEstiloTapar(i, e)
            modelo.seleccion = nil
            girar(1.2)
            foto("4\(["a", "b", "c"][k])-\(e.rawValue)")
            modelo.seleccion = .tapar(i)
        }
        modelo.cambiarEstiloTapar(i, .desenfocar)
        // 7. Arrastrar de lado en la barra vacía: una tapa sobre lo arrastrado.
        modelo.seleccion = nil
        arrastrar(de: punto(largo * 0.6), a: punto(largo * 0.75))
        print("Arrastrar de lado en la barra vacía: \(estado()); aviso: \(modelo.aviso ?? "ninguno")")
        foto("5-tapa-arrastrada")
        modelo.deshacer(); girar(0.3)
        print("Un deshacer: \(estado())")
        // 8. La T en el cabezal, en vacío; otra T encima de esa tapa no crea nada.
        clic(punto(largo * 0.45))
        tecla("t", 17)
        print("T en el cabezal: \(estado()); aviso: \(modelo.aviso ?? "ninguno")")
        tecla("t", 17)
        print("T otra vez: \(estado()); aviso: \(modelo.aviso ?? "ninguno")")
        // 9. ⌫ con la tapa elegida la quita.
        tecla("\u{7F}", 51)
        print("⌫ con la tapa elegida: \(estado()); aviso: \(modelo.aviso ?? "ninguno")")
        // 10. Mover el bloque y estirar su borde en la barra.
        let b0 = modelo.proyecto.bloquesTapar[0]
        let medio = modelo.mapa.aFinal((b0.inicio + b0.fin) / 2)
        arrastrar(de: punto(medio), a: punto(medio + largo * 0.05))
        print("Mover el bloque en la barra: \(estado())")
        let fin = modelo.mapa.aFinal(modelo.proyecto.bloquesTapar[0].fin)
        arrastrar(de: punto(fin - 0.02), a: punto(fin + largo * 0.05))
        print("Estirar su final: \(estado())")
        // 11. Los menús de la barra.
        let mb = menuBarra(punto(modelo.mapa.aFinal((modelo.proyecto.bloquesTapar[0].inicio + modelo.proyecto.bloquesTapar[0].fin) / 2)))
        print("Clic derecho en una tapa: \(mb?.items.map { $0.isSeparatorItem ? "—" : $0.title } ?? [])")
        let mv = menuBarra(punto(largo * 0.9))
        print("Clic derecho en vacío: \(mv?.items.map(\.title) ?? [])")
        foto("6-final")
        return escritos
    }

    /// Como `girar`, pero además atiende los eventos de la app (activarse, el mouse de verdad, los pedidos de puntero de
    /// AppKit): `girar` solo deja correr el ciclo y esos eventos se quedarían en la cola.
    private static func bombear(_ segundos: Double) {
        let fin = Date().addingTimeInterval(segundos)
        repeat {
            while let e = NSApp.nextEvent(matching: .any, until: min(fin, Date().addingTimeInterval(0.01)), inMode: .default, dequeue: true) {
                NSApp.sendEvent(e)
            }
        } while Date() < fin
    }

    /// La app que estaba al frente cuando se lanzó `--puntero`.
    private static var alFrenteAntes: NSRunningApplication?

    /// Segundos desde la última entrada de teclado o mouse del equipo (no cuenta los eventos que arma un programa).
    private static func segundosSinUso() -> Double {
        let tipos: [CGEventType] = [.mouseMoved, .leftMouseDown, .rightMouseDown, .leftMouseDragged, .keyDown, .flagsChanged, .scrollWheel]
        return tipos.map { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) }.min() ?? 0
    }

    /// `--puntero`: el puntero de verdad sobre los bordes de los bloques de zoom. Es la única comprobación que toma el Mac:
    /// pasa el editor al frente y mueve el puntero del mouse unos segundos. Por eso solo corre si el Mac lleva 45 s sin uso
    /// y la sesión no está bloqueada, se detiene si alguien mueve el mouse o teclea, y al terminar devuelve el puntero a
    /// su lugar y la app que estaba al frente. En cada borde deja el puntero quieto y provoca lo que antes lo devolvía a la
    /// flecha (redibujos por el cabezal, cambios de selección, pasos de un punto), anotando en cada vuelta qué puntero
    /// tiene la app y cuál muestra el sistema. Al final repite un borde sin `cursorUpdate` en el área de seguimiento (como
    /// era antes del arreglo), para saber si la prueba habría visto el defecto.
    private static func punteroEnBordesDeZoom(_ modelo: ModeloEditor, ventana: NSWindow) {
        func lineaDeTiempo(_ v: NSView?) -> LineaTiempo? {
            guard let v else { return nil }
            if let l = v as? LineaTiempo { return l }
            for h in v.subviews { if let l = lineaDeTiempo(h) { return l } }
            return nil
        }
        let quieto = segundosSinUso()
        guard quieto >= 45 else { print("Puntero: el Mac está en uso (última entrada hace \(Int(quieto)) s). No se probó."); return }
        if let sesion = CGSessionCopyCurrentDictionary() as? [String: Any], (sesion["CGSSessionScreenIsLocked"] as? Bool) == true {
            print("Puntero: la sesión está bloqueada. No se probó."); return
        }
        guard let linea = lineaDeTiempo(ventana.contentView), let principal = NSScreen.screens.first else {
            print("Puntero: no encontré la línea de tiempo."); return
        }
        let ancho = Double(linea.bounds.width - MedidasEditor.cabeceras)
        guard let (indice, zoom) = (modelo.proyecto.zooms.enumerated().first { _, z in
            let xa = modelo.vista.x(z.inicio), xb = modelo.vista.x(z.fin)
            return xa > 20 && xb < ancho - 20 && xb - xa > 60
        }) else { print("Puntero: no hay un bloque de zoom entero a la vista."); return }
        let xa = CGFloat(modelo.vista.x(zoom.inicio)), xb = CGFloat(modelo.vista.x(zoom.fin))

        // La fila de la barra Zoom: donde el menú de clic derecho, fuera de un bloque, ofrece "Agregar zoom aquí".
        func evento(_ tipo: NSEvent.EventType, _ p: NSPoint) -> NSEvent? {
            NSEvent.mouseEvent(with: tipo, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: ventana.windowNumber, context: nil, eventNumber: 0, clickCount: tipo == .mouseMoved ? 0 : 1, pressure: 0)
        }
        func enVentana(x: CGFloat, y: CGFloat) -> NSPoint {
            linea.convert(NSPoint(x: x + MedidasEditor.cabeceras, y: linea.bounds.height - 1 - y), to: nil)
        }
        let xLibre = xa > 80 ? xa - 40 : xb + 40
        var filas: [CGFloat] = []
        var y = MedidasLinea.regla + 3
        while y < linea.bounds.height - 2 {
            if let e = evento(.rightMouseDown, enVentana(x: xLibre, y: y)), let menu = linea.menu(for: e),
               menu.items.contains(where: { $0.title == L("Agregar zoom aquí") }) { filas.append(y) }
            y += 3
        }
        modelo.seleccion = nil
        guard let arriba = filas.first, let abajo = filas.last else { print("Puntero: no encontré la barra Zoom."); return }
        let yZoom = ((arriba + abajo) / 2).rounded()

        // Tomar el Mac.
        let anterior = alFrenteAntes
        let dondeEstaba = CGEvent(source: nil)?.location
        let conEventos = CGPreflightPostEventAccess()
        var destino = dondeEstaba ?? .zero
        var interrumpido = false
        let inicio = Date()
        defer {
            if let dondeEstaba { CGWarpMouseCursorPosition(dondeEstaba) }
            CGAssociateMouseAndMouseCursorPosition(1)
            ventana.orderOut(nil)
            anterior?.activate()
            bombear(0.3)
        }
        ventana.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        NSRunningApplication.current.activate(options: [.activateAllWindows])
        let limite = Date().addingTimeInterval(2)
        while !(NSApp.isActive && ventana.isKeyWindow) && Date() < limite { bombear(0.1) }
        guard NSApp.isActive, ventana.isKeyWindow else {
            print("Puntero: el editor de prueba no quedó al frente (app activa: \(NSApp.isActive); ventana con el teclado: \(ventana.isKeyWindow); "
                  + "al frente: \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"), "
                  + "\(NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid() ? "esta prueba" : "otra app")). No se probó.")
            return
        }

        func nombre(_ c: NSCursor?) -> String {
            guard let c else { return "ninguno" }
            let conocidos: [(String, NSCursor)] = [("estirar", .resizeLeftRight), ("flecha", .arrow), ("mano", .openHand), ("mano cerrada", .closedHand)]
            if let (n, _) = conocidos.first(where: { $0.1 == c }) { return n }
            if let (n, _) = conocidos.first(where: { $0.1.hotSpot == c.hotSpot && $0.1.image.size == c.image.size }) { return n }
            return "otro"
        }
        /// Si alguien usó el mouse o el teclado desde que empezó la prueba: se deja todo.
        func alguienToco() -> Bool {
            if interrumpido { return true }
            let ahora = CGEvent(source: nil)?.location ?? destino
            let teclas = min(CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown),
                             CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .leftMouseDown))
            if abs(ahora.x - destino.x) > 3 || abs(ahora.y - destino.y) > 3 || teclas < Date().timeIntervalSince(inicio) { interrumpido = true }
            return interrumpido
        }
        func mover(x: CGFloat) {
            guard !alguienToco() else { return }
            let p = enVentana(x: x, y: yZoom)
            let enPantalla = ventana.convertPoint(toScreen: p)
            destino = CGPoint(x: enPantalla.x, y: principal.frame.maxY - enPantalla.y)
            CGWarpMouseCursorPosition(destino)
            CGAssociateMouseAndMouseCursorPosition(1)
            if conEventos {
                CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: destino, mouseButton: .left)?.post(tap: .cghidEventTap)
                bombear(0.05)
            } else {
                bombear(0.05)
                if let e = evento(.mouseMoved, p) { linea.mouseMoved(with: e) }
            }
        }
        func muestrear(_ segundos: Double, en cuenta: inout [String: Int]) {
            let fin = Date().addingTimeInterval(segundos)
            repeat {
                bombear(0.016)
                cuenta["\(nombre(NSCursor.current)) (sistema: \(nombre(NSCursor.currentSystem)))", default: 0] += 1
            } while Date() < fin && !alguienToco()
        }
        func resumen(_ c: [String: Int]) -> String {
            c.sorted { $0.value > $1.value }.map { "\($0.key) × \($0.value)" }.joined(separator: ", ")
        }
        func borde(_ nombreBorde: String, x: CGFloat) {
            var quieto: [String: Int] = [:], redibujos: [String: Int] = [:], seleccion: [String: Int] = [:], pasos: [String: Int] = [:]
            mover(x: x)
            muestrear(0.4, en: &quieto)
            let base = modelo.cabezal
            for k in 1...12 { modelo.cabezal = base + Double(k) / Double(modelo.fps); muestrear(0.05, en: &redibujos) }
            modelo.cabezal = base
            for _ in 0..<2 {
                modelo.seleccion = .zoom(indice); muestrear(0.25, en: &seleccion)
                modelo.seleccion = nil; muestrear(0.25, en: &seleccion)
            }
            for dx in [-3, -2, -1, 0, 1, 2, 3] as [CGFloat] { mover(x: x + dx); muestrear(0.1, en: &pasos) }
            print("Puntero en el borde \(nombreBorde): quieto [\(resumen(quieto))]; con redibujos [\(resumen(redibujos))]; "
                  + "con cambios de selección [\(resumen(seleccion))]; en pasos de un punto [\(resumen(pasos))]")
        }
        print("Puntero: tomo el Mac (sin uso hace \(Int(quieto)) s); muevo el puntero \(conEventos ? "con eventos del sistema" : "con saltos y avisando a la línea").")
        var dentro: [String: Int] = [:], fuera: [String: Int] = [:]
        mover(x: (xa + xb) / 2); muestrear(0.3, en: &dentro)
        mover(x: xLibre); muestrear(0.3, en: &fuera)
        print("Puntero dentro del bloque [\(resumen(dentro))]; fuera del bloque [\(resumen(fuera))]; la línea \(modelo.recorrido == nil ? "no " : "")recibió el movimiento")
        borde("izquierdo", x: xa)
        borde("derecho", x: xb)
        // Control: como era antes del arreglo, sin `cursorUpdate` en el área de seguimiento.
        linea.trackingAreas.forEach(linea.removeTrackingArea)
        linea.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                             owner: linea, userInfo: nil))
        var control: [String: Int] = [:]
        mover(x: xb)
        muestrear(0.3, en: &control)
        let base = modelo.cabezal
        for k in 1...12 { modelo.cabezal = base + Double(k) / Double(modelo.fps); muestrear(0.05, en: &control) }
        modelo.cabezal = base
        for _ in 0..<2 {
            modelo.seleccion = .zoom(indice); muestrear(0.25, en: &control)
            modelo.seleccion = nil; muestrear(0.25, en: &control)
        }
        let siguioSinArreglo = !(linea.trackingAreas.contains { $0.options.contains(.cursorUpdate) })
        linea.updateTrackingAreas()
        print("Control sin el arreglo, borde derecho (\(siguioSinArreglo ? "el área siguió sin cursorUpdate" : "AppKit repuso el área: no vale")): [\(resumen(control))]")
        print(interrumpido ? "Puntero: alguien usó el Mac durante la prueba. Se detuvo: los números de arriba quedaron incompletos."
                           : "Puntero: prueba completa en \(String(format: "%.1f", Date().timeIntervalSince(inicio))) s.")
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

    /// La pista de Música, por el camino del mouse de verdad pero sin tocar el del Mac (los eventos se le entregan a la
    /// ventana de prueba con `sendEvent`). Primero lo que se intenta sin saber nada: tirar de la línea sin marcar un rango,
    /// un clic y C para dividir, tirar de una sola parte, doble clic, mover un corte. Después: marcar un rango, tirar de la
    /// línea dentro del rango (nace el tramo), tirar de la línea del tramo, los aros de fundido, los bordes, el cuerpo, las
    /// dos puntas de la música, la cabecera, los menús y ⌫ sobre un rango. Imprime lo que pasó en cada paso y deja una foto por estado (`editor-real-pista-musica-…`). Necesita
    /// una grabación con la música de fondo encendida; el editor guarda lo que cambia, así que se le pasa una copia.
    private static func pistaDeMusica(_ modelo: ModeloEditor, ventana: NSWindow, en carpeta: URL, pantalla: NSScreen) -> [URL] {
        guard pistaMusicaVisible(modelo.proyecto) else {
            print("Pista de música: la grabación no tiene la música encendida, no se prueba.")
            return []
        }
        func lineaDeTiempo(_ v: NSView?) -> LineaTiempo? {
            guard let v else { return nil }
            if let l = v as? LineaTiempo { return l }
            for h in v.subviews { if let l = lineaDeTiempo(h) { return l } }
            return nil
        }
        func cabeceraMusica(_ v: NSView?) -> CabeceraMusica? {
            guard let v else { return nil }
            if let c = v as? CabeceraMusica { return c }
            for h in v.subviews { if let c = cabeceraMusica(h) { return c } }
            return nil
        }
        var escritos: [URL] = []
        func foto(_ nombre: String) {
            girar(0.5)
            guard let foto = fotografiar(ventana, escala: pantalla.backingScaleFactor) else { return }
            let url = carpeta.appendingPathComponent("editor-real-pista-musica-\(nombre).png")
            guard let d = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return }
            CGImageDestinationAddImage(d, foto, nil)
            if CGImageDestinationFinalize(d) { escritos.append(url) }
        }
        let limite = Date().addingTimeInterval(40)
        while modelo.musicaDisponible == nil && Date() < limite { girar(0.2) }
        modelo.pestanaEstilo = .fondo
        modelo.seleccion = nil
        modelo.rango = nil
        girar(1.5)                                    // los picos de la onda
        guard let linea = lineaDeTiempo(ventana.contentView), let arriba = linea.arribaDe({ $0 is BarraMusica }) else {
            print("Pista de música: no encontré la línea de tiempo o su carril.")
            return []
        }
        print("Pista de música: archivo \(modelo.musicaDisponible == nil ? "sin llegar" : "listo"); la línea mide \(Int(linea.bounds.height)) pt "
              + "de alto y el carril empieza a los \(Int(arriba)); ventana \(Int(ventana.frame.width)) × \(Int(ventana.frame.height))")
        foto("1-sin-tramos")

        let largo = modelo.mapa.duracionFinal
        /// Un punto del carril en coordenadas de la ventana: `tf` en segundos del video final, `y` desde arriba del carril.
        func punto(_ tf: Double, _ y: Double) -> NSPoint {
            linea.convert(NSPoint(x: CGFloat(modelo.vista.xFinal(tf)) + MedidasEditor.cabeceras, y: linea.bounds.height - 1 - (arriba + CGFloat(y))),
                          to: nil)
        }
        func evento(_ tipo: NSEvent.EventType, _ p: NSPoint, clics: Int = 1) -> NSEvent? {
            NSEvent.mouseEvent(with: tipo, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: ventana.windowNumber, context: nil, eventNumber: 0, clickCount: clics,
                               pressure: tipo == .leftMouseUp || tipo == .mouseMoved ? 0 : 1)
        }
        /// Un clic (o el segundo de un doble clic) sin moverse.
        func clic(_ p: NSPoint, clics: Int = 1) {
            if let e = evento(.leftMouseDown, p, clics: clics) { ventana.sendEvent(e) }
            girar(0.05)
            if let e = evento(.leftMouseUp, p, clics: clics) { ventana.sendEvent(e) }
            girar(0.3)
        }
        func teclaC() {
            guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: ventana.windowNumber, context: nil, characters: "c", charactersIgnoringModifiers: "c",
                                           isARepeat: false, keyCode: 8) else { return }
            ventana.sendEvent(e)
            girar(0.4)
        }
        func bajar(_ p: NSPoint) { if let e = evento(.leftMouseDown, p) { ventana.sendEvent(e) }; girar(0.05) }
        func llevar(de a: NSPoint, a b: NSPoint, pasos: Int = 10) {
            for k in 1...pasos {
                let f = CGFloat(k) / CGFloat(pasos)
                if let e = evento(.leftMouseDragged, NSPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)) { ventana.sendEvent(e) }
                girar(0.02)
            }
        }
        func soltar(_ p: NSPoint) { if let e = evento(.leftMouseUp, p) { ventana.sendEvent(e) }; girar(0.3) }
        func arrastrar(de a: NSPoint, a b: NSPoint) { bajar(a); llevar(de: a, a: b); soltar(b) }
        func pasar(_ p: NSPoint) { if let e = evento(.mouseMoved, p) { linea.mouseMoved(with: e) }; girar(0.2) }
        func tramos() -> String {
            modelo.proyecto.tramos(.musica).map { t in
                let f = fundidos(de: t, carril: .musica)
                return String(format: "[%.2f a %.2f s, %d %%, entrada %.1f, salida %.1f]", t.inicio, t.fin, Int((t.volumen * 100).rounded()),
                              f.entrada, f.salida)
            }.joined(separator: " ")
        }
        func estado() -> String { "tramos \(tramos().isEmpty ? "ninguno" : tramos()); elegido \(String(describing: modelo.seleccion)); "
            + "rango \(modelo.rango.map { String(format: "%.2f a %.2f", $0.inicio, $0.fin) } ?? "ninguno")" }
        func y(_ g: Double) -> Double { GeometriaMusica.y(g) }
        /// La altura de la línea en el segundo `tf` del video final: ahí van los aros.
        func enLinea(_ tf: Double) -> Double {
            guard let receta = modelo.proyecto.audio.musica else { return GeometriaMusica.y100 }
            return GeometriaMusica.y(pedidoMusica(receta, mapa: modelo.mapa).pedido(en: tf))
        }

        // 0. Lo primero que se intenta, sin marcar nada antes. El mouse sobre la línea: se engrosa entera.
        func menuEn(_ p: NSPoint) -> [String] {
            guard let e = NSEvent.mouseEvent(with: .rightMouseDown, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: ventana.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return [] }
            return linea.menu(for: e)?.items.map(\.title) ?? []
        }
        pasar(punto(largo * 0.5, y(1)))
        foto("0a-mouse-en-la-linea-sin-tramos")
        // Tirar de la línea 16 pt hacia abajo, sin rango: baja la música entera (un tramo de punta a punta, al 60 %).
        bajar(punto(largo * 0.5, y(1)))
        llevar(de: punto(largo * 0.5, y(1)), a: punto(largo * 0.5, y(1) + 16))
        foto("0b-tirando-de-la-linea-sin-rango")
        soltar(punto(largo * 0.5, y(1) + 16))
        print("Tirar 16 pt hacia abajo de la línea, sin rango: \(estado()); aviso: \(modelo.aviso ?? "ninguno")")
        modelo.deshacer()
        girar(0.3)
        print("Un deshacer después: \(estado())")
        // Tirar desde la onda (lejos de la línea) también vale.
        arrastrar(de: punto(largo * 0.3, 34), a: punto(largo * 0.3, 34 - 10))
        print("Tirar 10 pt hacia arriba desde la onda: \(estado())")
        modelo.deshacer()
        girar(0.3)
        // Un clic en la pista elige la música y lleva el cabezal; C la divide ahí.
        clic(punto(largo * 0.3, 30))
        print("Clic en la pista: \(estado()); cabezal en \(String(format: "%.2f", modelo.cabezal)) s")
        foto("0c-musica-elegida-con-un-clic")
        teclaC()
        print("C con la música elegida: \(estado()); aviso: \(modelo.aviso ?? "ninguno")")
        // Otro clic más allá (cae en la parte de la derecha) y otra C: tres partes.
        clic(punto(largo * 0.55, 30))
        teclaC()
        print("Clic y C más adelante: \(estado()); aviso: \(modelo.aviso ?? "ninguno")")
        foto("0d-tres-partes-al-100")
        // Tirar de la línea de la parte del medio, 24 pt hacia abajo: solo ella baja.
        arrastrar(de: punto(largo * 0.42, y(1)), a: punto(largo * 0.42, y(1) + 24))
        print("Tirar 24 pt hacia abajo de la parte del medio: \(estado())")
        foto("0e-la-parte-del-medio-baja")
        // Doble clic en la tercera parte: otro corte ahí.
        clic(punto(largo * 0.8, 30))
        clic(punto(largo * 0.8, 30), clics: 2)
        print("Doble clic en la tercera parte: \(estado()); aviso: \(modelo.aviso ?? "ninguno")")
        // C sobre un corte que ya existe: no divide y lo dice.
        teclaC()
        print("C otra vez en el mismo lugar: \(estado()); aviso: \(modelo.aviso ?? "ninguno")")
        // El corte entre la primera parte y la del medio, 1,5 s a la derecha: se mueve el corte, sin abrir un hueco.
        if modelo.proyecto.tramos(.musica).count >= 2 {
            let corte = modelo.vista.aFinal(modelo.proyecto.tramos(.musica)[1].inicio)
            arrastrar(de: punto(corte, 32), a: punto(corte + 1.5, 32))
            print("El corte 1,5 s a la derecha: \(estado())")
        }
        pasar(punto(largo * 0.15, y(1)))
        foto("0f-cuatro-partes-con-el-mouse-en-la-primera")
        print("Clic derecho en una parte: \(menuEn(punto(largo * 0.15, 30)))")
        // Quitar la parte del medio con su tecla: vuelve al 100 % y sus vecinas quedan.
        modelo.seleccion = .tramo(.musica, 1)
        if let orden = ordenTecla(.quitar, seleccion: modelo.seleccion, rango: nil) { modelo.ejecutar(orden) }
        girar(0.3)
        print("⌫ sobre la parte del medio: \(estado()); aviso: \(modelo.aviso ?? "ninguno")")
        print("Clic derecho en el trecho que quedó libre: \(menuEn(punto(largo * 0.42, 30)))")
        // C sobre un rango marcado en la pista: lo separa como parte, sin cambiar cómo suena.
        modelo.seleccion = nil
        modelo.rango = RangoMarcado(barra: .audio(.musica), inicio: modelo.vista.aGrabacion(largo * 0.36), fin: modelo.vista.aGrabacion(largo * 0.5))
        girar(0.2)
        teclaC()
        print("C sobre un rango en Música: \(estado()); aviso: \(modelo.aviso ?? "ninguno")")
        // La pista vuelve a quedar sin tramos para lo que sigue.
        modelo.cambiar { $0.audio.musica?.tramos = [] }
        modelo.seleccion = nil
        modelo.rango = nil
        girar(0.4)

        // 1. Arrastrar de lado en vacío marca un rango.
        let ra = largo * 0.22, rb = largo * 0.40
        arrastrar(de: punto(ra, 30), a: punto(rb, 30))
        print("Arrastre de lado en vacío (\(String(format: "%.2f a %.2f", ra, rb)) s del video): \(estado())")
        pasar(punto((ra + rb) / 2, y(1)))
        foto("2-rango-con-el-mouse-en-la-linea")

        // 2. Tirar de la línea dentro del rango, 24 pt hacia abajo: nace el tramo y queda al 40 %. La foto, con el botón apretado.
        let medio = (ra + rb) / 2
        let pasosAntes = modelo.puedeDeshacer
        bajar(punto(medio, y(1)))
        llevar(de: punto(medio, y(1)), a: punto(medio, y(1) + 24))
        foto("3-tirando-de-la-linea")
        soltar(punto(medio, y(1) + 24))
        print("Tirar 24 pt hacia abajo de la línea dentro del rango: \(estado()); aviso: \(modelo.aviso ?? "ninguno"); "
              + "se podía deshacer antes: \(pasosAntes)")
        modelo.deshacer()
        girar(0.3)
        print("Un deshacer después: \(estado())")
        modelo.rehacer()
        girar(0.3)
        print("Un rehacer después: \(estado())")
        if modelo.proyecto.tramos(.musica).isEmpty { print("Pista de música: no nació el tramo; no sigo."); return escritos }
        modelo.seleccion = .tramo(.musica, 0)

        // 3. Tirar de la línea del tramo 44 pt hacia arriba: de 40 % a 150 %.
        func tramo(_ i: Int) -> (inicio: Double, fin: Double, volumen: Double, entrada: Double, salida: Double) {
            let t = modelo.proyecto.tramos(.musica)[i]
            let f = fundidos(de: t, carril: .musica)
            return (modelo.vista.aFinal(t.inicio), modelo.vista.aFinal(t.fin), t.volumen, f.entrada, f.salida)
        }
        var t = tramo(0)
        var mitad = (t.inicio + t.fin) / 2
        arrastrar(de: punto(mitad - 1.2, y(t.volumen)), a: punto(mitad - 1.2, y(t.volumen) - 44))
        print("Tirar 44 pt hacia arriba de la línea del tramo: \(estado())")

        // 4. El aro de la Entrada, 1,5 s más a la izquierda; el de la Salida, 2 s más a la derecha.
        t = tramo(0)
        arrastrar(de: punto(t.inicio - t.entrada, enLinea(t.inicio - t.entrada)), a: punto(t.inicio - t.entrada - 1.5, y(1) + 6))
        print("Aro de la Entrada 1,5 s a la izquierda: \(estado())")
        t = tramo(0)
        arrastrar(de: punto(t.fin + t.salida, enLinea(t.fin + t.salida)), a: punto(t.fin + t.salida + 2, y(1) - 5))
        print("Aro de la Salida 2 s a la derecha: \(estado())")

        // 5. El borde derecho, 2 s más allá; el cuerpo, 3 s a la izquierda.
        t = tramo(0)
        arrastrar(de: punto(t.fin, 32), a: punto(t.fin + 2, 32))
        print("Borde derecho 2 s a la derecha: \(estado())")
        t = tramo(0)
        mitad = (t.inicio + t.fin) / 2
        arrastrar(de: punto(mitad, 33), a: punto(mitad - 3, 33))
        print("Cuerpo 3 s a la izquierda: \(estado())")

        // 6. Las puntas de la música: la entrada a 2 s y la salida a 3 s.
        arrastrar(de: punto(0, enLinea(0)), a: punto(2, y(1) + 8))
        arrastrar(de: punto(largo, enLinea(largo)), a: punto(largo - 3, y(1) + 8))
        print("Puntas: entrada \(modelo.proyecto.audio.musica?.entrada ?? -1) s, salida \(modelo.proyecto.audio.musica?.salida ?? -1) s; "
              + "elegido \(String(describing: modelo.seleccion))")
        foto("4-musica-completa-elegida")

        // 7. Otros dos tramos, pegados entre sí (un silencio y uno al 60 %), con las órdenes de la app.
        let sa = modelo.vista.aGrabacion(largo * 0.62), sb = modelo.vista.aGrabacion(largo * 0.74), sc = modelo.vista.aGrabacion(largo * 0.86)
        modelo.rango = RangoMarcado(barra: .audio(.musica), inicio: sa, fin: sb)
        girar(0.3)
        foto("5-rango-en-musica")
        if let r = modelo.rango { modelo.ejecutar(.silenciarRango(r)) }
        girar(0.3)
        print("Silenciar el rango: \(estado()); aviso: \(modelo.aviso ?? "ninguno")")
        modelo.rango = RangoMarcado(barra: .audio(.musica), inicio: sb, fin: sc)
        modelo.ponerTramoEnRango(volumen: 0.6)
        girar(0.3)
        print("Volumen 60 % sobre un rango, desde la fila: \(estado()); aviso: \(modelo.aviso ?? "ninguno")")
        foto("6-tres-tramos-uno-elegido")

        // 8. El mouse sobre la línea del primer tramo y sobre su aro de Entrada.
        modelo.seleccion = nil
        t = tramo(0)
        pasar(punto((t.inicio + t.fin) / 2 + 1.5, y(t.volumen)))
        foto("7-mouse-en-la-linea-del-tramo")
        pasar(punto(t.inicio - t.entrada, enLinea(t.inicio - t.entrada)))
        foto("8-mouse-en-el-aro")
        pasar(punto(largo * 0.5, 60))

        // 9. Los menús de clic derecho, sin abrirlos.
        func menu(_ p: NSPoint) -> [String] {
            guard let e = NSEvent.mouseEvent(with: .rightMouseDown, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: ventana.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return [] }
            return linea.menu(for: e)?.items.map(\.title) ?? []
        }
        t = tramo(0)
        print("Clic derecho en el primer tramo: \(menu(punto((t.inicio + t.fin) / 2, 30))); en el silencio: "
              + "\(menu(punto((tramo(1).inicio + tramo(1).fin) / 2, 30))); en vacío: \(menu(punto(largo * 0.5, 30)))")

        // 10. ⌫ sobre un rango en Música no corta el video.
        let pedazos = modelo.proyecto.contenido.count
        let cortados = modelo.proyecto.contenido.filter(\.cortado).count
        modelo.seleccion = nil
        modelo.rango = RangoMarcado(barra: .audio(.musica), inicio: modelo.vista.aGrabacion(largo * 0.45), fin: modelo.vista.aGrabacion(largo * 0.52))
        girar(0.3)
        print("Clic derecho dentro del rango: \(menu(punto(largo * 0.48, 30)))")
        if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                    windowNumber: ventana.windowNumber, context: nil, characters: "\u{7F}", charactersIgnoringModifiers: "\u{7F}",
                                    isARepeat: false, keyCode: 51) {
            ventana.sendEvent(e)
            girar(0.4)
        }
        print("⌫ sobre un rango en Música: pedazos \(pedazos) → \(modelo.proyecto.contenido.count), cortados \(cortados) → "
              + "\(modelo.proyecto.contenido.filter(\.cortado).count); aviso: \(modelo.aviso ?? "ninguno")")
        foto("9-aviso-no-se-corta")
        modelo.rango = nil

        // 11. La cabecera elige la música completa.
        modelo.seleccion = nil
        let cabecera = cabeceraMusica(ventana.contentView)
        _ = cabecera?.accessibilityPerformPress()
        girar(0.3)
        print("Cabecera de Música (\(cabecera?.accessibilityLabel() ?? "no la encontré")): elegido \(String(describing: modelo.seleccion))")

        // Cuánto tarda cada paso de un arrastre de la línea (el modelo, la mezcla en vivo y el redibujo de la pista).
        t = tramo(0)
        mitad = (t.inicio + t.fin) / 2
        let desde = punto(mitad + 2, y(t.volumen))
        bajar(desde)
        var tiempos: [Double] = []
        for k in 1...60 {
            let dy = CGFloat(k <= 30 ? k : 60 - k)                    // 30 pt hacia abajo y de vuelta
            guard let e = evento(.leftMouseDragged, NSPoint(x: desde.x, y: desde.y - dy)) else { continue }
            let t0 = ProcessInfo.processInfo.systemUptime
            ventana.sendEvent(e)
            CATransaction.flush()
            tiempos.append((ProcessInfo.processInfo.systemUptime - t0) * 1000)
            girar(0.01)
        }
        soltar(desde)
        tiempos.sort()
        print(String(format: "Arrastre de la línea, 60 pasos: mediana %.2f ms, el peor %.2f ms por paso; ", tiempos[tiempos.count / 2], tiempos.last ?? 0)
              + estado())

        // 12. Con la lupa: cuatro veces más cerca, sobre el primer tramo.
        let ppsAntes = modelo.vista.pps, origenAntes = modelo.vista.t0
        modelo.seleccion = .tramo(.musica, 0)
        modelo.vista.pps = ppsAntes * 4
        modelo.vista.t0 = max(0, tramo(0).inicio - 4)
        girar(0.8)
        foto("10-con-lupa")
        modelo.vista.pps = ppsAntes
        modelo.vista.t0 = origenAntes

        // 13. La ventana en su mínimo, con un tramo elegido: la fila con todos sus campos.
        let marco = ventana.frame
        let chica = ventana.frameRect(forContentRect: NSRect(origin: .zero, size: ventana.contentMinSize)).size
        ventana.setFrame(NSRect(x: marco.minX, y: marco.maxY - chica.height, width: chica.width, height: chica.height), display: true)
        girar(0.8)
        foto("11-ventana-minima")
        ventana.setFrame(marco, display: true)
        girar(0.6)

        // 14. Apagar la música quita la pista; encenderla la trae de vuelta con sus tramos.
        let receta = modelo.proyecto.audio.musica
        modelo.cambiar { $0.audio.musica?.encendida = false }
        girar(0.8)
        let sinPista = lineaDeTiempo(ventana.contentView)
        print("Música apagada: la línea mide \(Int(sinPista?.bounds.height ?? -1)) pt; carril de Música \(sinPista?.arribaDe { $0 is BarraMusica } == nil ? "fuera" : "sigue"); "
              + "elegido \(String(describing: modelo.seleccion))")
        foto("12-musica-apagada")
        modelo.cambiar { $0.audio.musica = receta }
        girar(0.8)
        let conPista = lineaDeTiempo(ventana.contentView)
        print("Música encendida otra vez: la línea mide \(Int(conPista?.bounds.height ?? -1)) pt; \(estado())")
        return escritos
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
                        if agregar == nil, titulos.contains(L("Agregar zoom aquí")) { agregar = menu }
                    }
                    y += 6
                }
                print("Menús de clic derecho en el segundo \(libre), de arriba a abajo: \(vistos)")
                if let agregar, let indice = agregar.items.firstIndex(where: { $0.title == L("Agregar zoom aquí") }) {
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
