import SwiftUI
import AppKit
import AVFoundation
import ServiceManagement

enum Permiso { case pantalla, microfono, camara, notificaciones }

/// Lugares de Ajustes del Sistema que llevan a cada permiso.
enum EnlacesAjustes {
    static let pantalla = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
    static let microfono = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!
    static let camara = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!
    static let notificaciones = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!
}

/// Lo que Ajustes muestra y no vive en las preferencias: permisos, inicio de sesión, carpeta y el grabador de teclas.
@MainActor @Observable
final class EstadoAjustes {
    var pantalla = EstadoPermiso.sinPedir
    var microfono = EstadoPermiso.sinPedir
    var camara = EstadoPermiso.sinPedir
    var notificaciones = EstadoPermiso.sinPedir
    var iniciaSesion = false
    var carpeta = ""
    var carpetaExportados = ""
    /// La carpeta de videos que eligió la persona (de las preferencias); nil = la de siempre. La conecta `VentanaAjustes`.
    var elegidaExportados: @MainActor () -> String? = { nil }
    var grabandoAtajo = false
    var enfocarAtajo = false
    /// Lo que se dice bajo la fila del atajo: que otra app lo usa, o que hacen falta dos teclas. Gana el último.
    var mensajeAtajo: String? = nil
    var grabandoAtajoPausa = false
    /// Lo que se dice bajo la fila del atajo de pausa (repetido, ocupado o dos teclas).
    var mensajePausa: String? = nil
    var grabandoAtajoMarcador = false
    /// Lo que se dice bajo la fila del atajo de marcador (repetido, ocupado o dos teclas).
    var mensajeMarcador: String? = nil
    static let avisoOcupado = L("Esa combinación la usa otra app.")

    func estado(_ p: Permiso) -> EstadoPermiso {
        switch p {
        case .pantalla: return pantalla
        case .microfono: return microfono
        case .camara: return camara
        case .notificaciones: return notificaciones
        }
    }

    /// Lee el estado actual del sistema. No pide nada. Las notificaciones llegan un momento después.
    func leer() {
        pantalla = Permisos.pantalla()
        microfono = Permisos.estado(.audio)
        camara = Permisos.estado(.video)
        iniciaSesion = SMAppService.mainApp.status == .enabled
        let raiz = Grabaciones.raiz
        let fm = FileManager.default
        carpeta = textoCarpeta(nombre: fm.displayName(atPath: raiz.path),
                               madre: fm.displayName(atPath: raiz.deletingLastPathComponent().path))
        let videos = Exportados.carpeta(elegida: elegidaExportados(), raiz: raiz)
        carpetaExportados = textoCarpeta(nombre: fm.displayName(atPath: videos.path),
                                         madre: fm.displayName(atPath: videos.deletingLastPathComponent().path))
        Task { notificaciones = await Notificaciones.estado() }
    }
}

/// Lo que hacen los controles de Ajustes; las conecta `VentanaAjustes`.
struct AccionesAjustes {
    var cambiarAtajo: (Atajo) -> Bool = { _ in true }
    var cambiarAtajoPausa: (Atajo) -> Bool = { _ in true }
    var cambiarAtajoMarcador: (Atajo) -> Bool = { _ in true }
    var elegirCarpeta: () -> Void = {}
    var elegirCarpetaExportados: () -> Void = {}
    var alternarInicio: (Bool) -> Void = { _ in }
    var permiso: (Permiso) -> Void = { _ in }
}

// MARK: Ventana

/// La ventana de Ajustes. Mientras está abierta la app pasa a `.regular` (con menú principal); al cerrarla decide `PoliticaApp`.
@MainActor
final class VentanaAjustes: NSObject, NSWindowDelegate {
    private let modelo: ModeloApp
    private let cambiarAtajo: (Atajo) -> Bool
    private let cambiarAtajoPausa: (Atajo) -> Bool
    private let cambiarAtajoMarcador: (Atajo) -> Bool
    private let estado = EstadoAjustes()
    private var ventana: NSWindow?
    private var observador: NSObjectProtocol?

    init(modelo: ModeloApp, cambiarAtajo: @escaping (Atajo) -> Bool, cambiarAtajoPausa: @escaping (Atajo) -> Bool,
         cambiarAtajoMarcador: @escaping (Atajo) -> Bool) {
        self.modelo = modelo
        self.cambiarAtajo = cambiarAtajo
        self.cambiarAtajoPausa = cambiarAtajoPausa
        self.cambiarAtajoMarcador = cambiarAtajoMarcador
        super.init()
        estado.elegidaExportados = { [weak modelo] in modelo?.preferencias.carpetaExportados }
    }

    /// Abre la ventana (o la trae al frente). Con `enAtajo`, deja el grabador de teclas esperando.
    func mostrar(enAtajo: Bool = false) {
        NSApp.mainMenu = MenuPrincipal.construir(ajustes: self)       // antes del cambio de modo (ver el editor)
        PoliticaApp.fijar(.regular, motivo: "abrir Ajustes")
        estado.leer()
        estado.mensajeAtajo = nil
        estado.mensajePausa = nil
        estado.mensajeMarcador = nil
        let w = ventana ?? crear()
        ventana = w
        // Al volver de Ajustes del Sistema se relee lo que la persona haya cambiado.
        if observador == nil {
            observador = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if self?.ventana?.isVisible == true { self?.estado.leer() } }
            }
        }
        if !w.isVisible { w.center() }
        if !enAtajo {
            // La ventana se reutiliza y el primer respondedor sobrevive al cierre: nunca se abre con el campo esperando.
            w.makeFirstResponder(nil)
            estado.enfocarAtajo = false
            estado.grabandoAtajo = false
            estado.grabandoAtajoPausa = false
            estado.grabandoAtajoMarcador = false
        }
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
        if enAtajo { estado.enfocarAtajo = true }
    }

    private func crear() -> NSWindow {
        let acciones = AccionesAjustes(
            cambiarAtajo: cambiarAtajo,
            cambiarAtajoPausa: cambiarAtajoPausa,
            cambiarAtajoMarcador: cambiarAtajoMarcador,
            elegirCarpeta: { [weak self] in self?.elegirCarpeta() },
            elegirCarpetaExportados: { [weak self] in self?.elegirCarpetaExportados() },
            alternarInicio: { [weak self] on in self?.alternarInicio(on) },
            permiso: { [weak self] p in self?.atender(p) })
        let vista = VistaAjustes(modelo: modelo, estado: estado, acciones: acciones) { [weak self] h in
            MainActor.assumeIsolated { self?.ajustar(alto: h) }
        }
        let contenido = NSHostingController(rootView: vista)
        let w = NSWindow(contentViewController: contenido)
        // Con su tamaño final antes de centrarla: si no, `center()` corre con la ventana casi sin ancho y la primera apertura
        // queda con la esquina de arriba a la izquierda en el centro de la pantalla.
        contenido.view.layoutSubtreeIfNeeded()
        let ideal = contenido.view.fittingSize
        if ideal.width > 0, ideal.height > 0 { w.setContentSize(ideal) }
        w.title = L("Ajustes")
        w.styleMask = [.titled, .closable, .miniaturizable]
        w.isReleasedWhenClosed = false
        w.delegate = self
        return w
    }

    /// El contenido cambió de alto (el mensaje del atajo, una nota de permiso): la ventana crece o se achica hacia abajo, con el
    /// borde de arriba y el ancho donde están. En la primera apertura el tamaño ya es el ideal y no hace nada.
    private func ajustar(alto h: CGFloat) {
        guard let w = ventana, h > 0, abs(w.contentRect(forFrameRect: w.frame).height - h) > 0.5 else { return }
        var f = w.frameRect(forContentRect: NSRect(x: 0, y: 0, width: w.contentRect(forFrameRect: w.frame).width, height: h))
        f.origin = CGPoint(x: w.frame.minX, y: w.frame.maxY - f.height)
        w.setFrame(f, display: true)
    }

    /// El campo del atajo deja de esperar teclas al cerrar o al perder el foco la ventana.
    func windowDidResignKey(_ notification: Notification) { ventana?.makeFirstResponder(nil) }

    func windowWillClose(_ notification: Notification) {
        ventana?.makeFirstResponder(nil)
        // Si Grabaciones o un editor siguen a la vista, la app sigue con su menú.
        PoliticaApp.revisar()
    }

    var estaVisible: Bool { ventana?.isVisible == true }

    @objc func abrirDesdeMenu() { mostrar() }

    /// "Acerca de Seer" con los créditos de los instrumentos. Seer es `LSUIElement`: se activa antes de abrir el panel.
    @objc func abrirAcercaDe() {
        NSApp.activate(ignoringOtherApps: true)
        let creditos = NSAttributedString(string: CreditosSeer.autoria + "\n\n" + CreditosMusica.texto, attributes: [
            .font: NSFont.systemFont(ofSize: 11),
            .foregroundColor: NSColor.labelColor,
        ])
        NSApp.orderFrontStandardAboutPanel(options: [.credits: creditos])
    }

    // MARK: Acciones

    private func elegirCarpeta() {
        elegirUnaCarpeta(inicial: Grabaciones.raiz.deletingLastPathComponent()) { [weak self] url in self?.usarCarpeta(url) }
    }

    private func elegirCarpetaExportados() {
        let actual = Exportados.carpeta(elegida: modelo.preferencias.carpetaExportados, raiz: Grabaciones.raiz)
        elegirUnaCarpeta(inicial: actual.deletingLastPathComponent()) { [weak self] url in
            guard let self else { return }
            // La última carpeta del panel de Exportar se olvida: el próximo abre en esta.
            self.modelo.preferencias.cambiarCarpetaExportados(a: url.path)
            self.estado.leer()
        }
    }

    private func elegirUnaCarpeta(inicial: URL, alElegir usar: @escaping @MainActor (URL) -> Void) {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        p.allowsMultipleSelection = false
        p.prompt = L("Elegir")
        p.directoryURL = inicial
        let alElegir: (NSApplication.ModalResponse) -> Void = { r in
            guard r == .OK, let url = p.url else { return }
            MainActor.assumeIsolated { usar(url) }
        }
        if let w = ventana { p.beginSheetModal(for: w, completionHandler: alElegir) } else { p.begin(completionHandler: alElegir) }
    }

    /// Las grabaciones anteriores se quedan donde están; la ventana Grabaciones pasa a mostrar la carpeta nueva y el
    /// próximo panel del final de la grabación abre en ella (la última carpeta elegida ahí se olvida).
    private func usarCarpeta(_ url: URL) {
        modelo.preferencias.cambiarCarpetaGrabaciones(a: url.path)
        Grabaciones.elegida = url
        modelo.refrescar()
        modelo.refrescarGrabaciones()
        estado.leer()
    }

    private func alternarInicio(_ encender: Bool) {
        do {
            if encender { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("\(Marca.nombre): no pude cambiar \"Abrir al iniciar sesión\": \(error.localizedDescription)")
        }
        estado.iniciaSesion = SMAppService.mainApp.status == .enabled
    }

    /// Negado: lleva a su lugar en Ajustes del Sistema. Sin pedir: pide el permiso (solo desde aquí).
    private func atender(_ p: Permiso) {
        if estado.estado(p) == .negado {
            let url: URL
            switch p {
            case .pantalla: url = EnlacesAjustes.pantalla
            case .microfono: url = EnlacesAjustes.microfono
            case .camara: url = EnlacesAjustes.camara
            case .notificaciones: url = EnlacesAjustes.notificaciones
            }
            NSWorkspace.shared.open(url)
            return
        }
        let releer: @Sendable () -> Void = { [estado] in DispatchQueue.main.async { MainActor.assumeIsolated { estado.leer() } } }
        switch p {
        case .microfono: Task { _ = await Permisos.pedir(.audio); releer() }
        case .camara: Task { _ = await Permisos.pedir(.video); releer() }
        case .notificaciones: Task { _ = await Notificaciones.pedir(); releer() }
        case .pantalla: NSWorkspace.shared.open(EnlacesAjustes.pantalla)    // nunca está "sin pedir"; por si acaso
        }
    }
}

// MARK: Menú principal

/// El menú de la app mientras hay una ventana a la vista: Seer, Archivo, Edición, Ventana y Ayuda. Lo de Archivo que es de
/// un proyecto (Exportar, Mostrar en el Finder, Enviar a la Papelera) lo atiende el editor al frente (`VentanaEditor`); con
/// Ajustes o Grabaciones al frente queda apagado.
@MainActor
enum MenuPrincipal {
    static func construir(ajustes: VentanaAjustes) -> NSMenu {
        let barra = NSMenu()
        func tema(_ titulo: String, _ items: [NSMenuItem]) -> NSMenuItem {
            let m = NSMenu(title: titulo)
            items.forEach(m.addItem)
            let i = NSMenuItem(title: titulo, action: nil, keyEquivalent: "")
            i.submenu = m
            return i
        }
        func item(_ titulo: String, _ accion: Selector?, _ tecla: String = "", _ mods: NSEvent.ModifierFlags = .command, destino: AnyObject? = nil) -> NSMenuItem {
            let i = NSMenuItem(title: titulo, action: accion, keyEquivalent: tecla)
            i.keyEquivalentModifierMask = mods
            i.target = destino
            return i
        }
        barra.addItem(tema(Marca.nombre, [
            item(L("Acerca de \(Marca.nombre)"), #selector(VentanaAjustes.abrirAcercaDe), destino: ajustes),
            .separator(),
            item(L("Ajustes…"), #selector(VentanaAjustes.abrirDesdeMenu), ",", destino: ajustes),
            .separator(),
            item(L("Salir de \(Marca.nombre)"), #selector(NSApplication.terminate(_:)), "q", destino: NSApp),
        ]))
        barra.addItem(tema(L("Archivo"), [
            item(L("Exportar…"), #selector(VentanaEditor.exportarDesdeMenu(_:)), "e"),
            item(L("Mostrar en el Finder"), #selector(VentanaEditor.mostrarEnFinderDesdeMenu(_:))),
            .separator(),
            // ⌘⌫, como en el Finder. Escribiendo en un campo queda apagado y la tecla borra hasta el comienzo de la línea.
            item(L("Enviar a la Papelera…"), #selector(VentanaEditor.papeleraDesdeMenu(_:)), "\u{8}"),
            .separator(),
            item(L("Cerrar"), #selector(NSWindow.performClose(_:)), "w"),
        ]))
        barra.addItem(tema(L("Edición"), [
            item(TitulosEdicion.deshacer, Selector(("undo:")), "z"),
            item(TitulosEdicion.rehacer, Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            item(L("Cortar"), #selector(NSText.cut(_:)), "x"),
            item(L("Copiar"), #selector(NSText.copy(_:)), "c"),
            item(L("Pegar"), #selector(NSText.paste(_:)), "v"),
            item(L("Seleccionar todo"), #selector(NSText.selectAll(_:)), "a"),
        ]))
        barra.addItem(tema(L("Ventana"), [
            item(L("Minimizar"), #selector(NSWindow.performMiniaturize(_:)), "m"),
        ]))
        let ayuda = tema(L("Ayuda"), [])
        barra.addItem(ayuda)
        NSApp.helpMenu = ayuda.submenu
        return barra
    }
}

// MARK: Contenido (#ajustes de la maqueta)

struct VistaAjustes: View {
    var modelo: ModeloApp
    var estado: EstadoAjustes
    var acciones: AccionesAjustes
    /// Solo las muestras: la ventana real trae su barra de título.
    var conBarraDeTitulo = false
    /// Solo las muestras: `ImageRenderer` no dibuja vistas de AppKit (saldría un cartel amarillo en el campo del atajo).
    var capaNativa = true
    /// La ventana real: avisa el alto que pide el contenido para crecer o achicarse con él.
    var alCambiarAlto: (CGFloat) -> Void = { _ in }

    private static let fpsOpciones = [30, 60]
    private static let cuentaOpciones = [0, 3, 5]

    var body: some View {
        let p = modelo.preferencias
        VStack(spacing: 0) {
            if conBarraDeTitulo { BarraDeTitulo() }
            Cabecera()
            Seccion(L("Grabación")) {
                FilaAjuste(L("Cuadros por segundo"), nota: L("60 se ve más fluido; los archivos pesan más.")) {
                    Opciones(textos: ["30", "60"], valores: Self.fpsOpciones,
                             elegida: opcionVigente(p.fps, entre: Self.fpsOpciones, predeterminada: 60),
                             etiqueta: L("Cuadros por segundo")) { modelo.preferencias.fps = $0 }
                }
                FilaAjuste(L("Cuenta regresiva"), nota: L("Antes de empezar a grabar."), primera: false) {
                    Opciones(textos: ["No", "3 s", "5 s"], valores: Self.cuentaOpciones,
                             elegida: opcionVigente(p.cuentaRegresiva, entre: Self.cuentaOpciones, predeterminada: 3),
                             etiqueta: L("Cuenta regresiva")) { modelo.preferencias.cuentaRegresiva = $0 }
                } 
                FilaAjuste(L("Atajo para grabar y parar"), nota: TextoAjustes.notaAtajo, primera: false,
                           extra: estado.mensajeAtajo) {
                    GrabadorAtajo(atajo: p.atajo,
                                  grabando: Binding(get: { estado.grabandoAtajo }, set: { nuevo in
                                      estado.grabandoAtajo = nuevo
                                      // Al dejar de esperar se va el aviso de las dos teclas; el de "otra app" se queda.
                                      if !nuevo && estado.mensajeAtajo == Atajo.avisoDosTeclas { estado.mensajeAtajo = nil }
                                  }),
                                  aviso: estado.mensajeAtajo == Atajo.avisoDosTeclas ? Atajo.avisoDosTeclas : nil,
                                  alUnaSola: { estado.mensajeAtajo = Atajo.avisoDosTeclas },
                                  enfocar: Binding(get: { estado.enfocarAtajo }, set: { estado.enfocarAtajo = $0 }),
                                  capaNativa: capaNativa) { nuevo in
                        if atajosChocan(nuevo, p.atajoPausa) || atajosChocan(nuevo, p.atajoMarcador) { estado.mensajeAtajo = TextoPausa.atajoRepetido }
                        else { estado.mensajeAtajo = acciones.cambiarAtajo(nuevo) ? nil : EstadoAjustes.avisoOcupado }
                    }
                }
                FilaAjuste(TextoPausa.filaAjustes, nota: TextoAjustes.notaAtajo, primera: false,
                           extra: estado.mensajePausa) {
                    GrabadorAtajo(atajo: p.atajoPausa,
                                  grabando: Binding(get: { estado.grabandoAtajoPausa }, set: { nuevo in
                                      estado.grabandoAtajoPausa = nuevo
                                      if !nuevo && estado.mensajePausa == Atajo.avisoDosTeclas { estado.mensajePausa = nil }
                                  }),
                                  aviso: estado.mensajePausa == Atajo.avisoDosTeclas ? Atajo.avisoDosTeclas : nil,
                                  alUnaSola: { estado.mensajePausa = Atajo.avisoDosTeclas },
                                  enfocar: .constant(false),
                                  capaNativa: capaNativa, etiqueta: TextoPausa.filaAjustes) { nuevo in
                        if atajosChocan(nuevo, p.atajo) || atajosChocan(nuevo, p.atajoMarcador) { estado.mensajePausa = TextoPausa.atajoRepetido }
                        else { estado.mensajePausa = acciones.cambiarAtajoPausa(nuevo) ? nil : EstadoAjustes.avisoOcupado }
                    }
                }
                FilaAjuste(TextoMarcador.filaAjustes, nota: TextoAjustes.notaAtajo, primera: false,
                           extra: estado.mensajeMarcador) {
                    GrabadorAtajo(atajo: p.atajoMarcador,
                                  grabando: Binding(get: { estado.grabandoAtajoMarcador }, set: { nuevo in
                                      estado.grabandoAtajoMarcador = nuevo
                                      if !nuevo && estado.mensajeMarcador == Atajo.avisoDosTeclas { estado.mensajeMarcador = nil }
                                  }),
                                  aviso: estado.mensajeMarcador == Atajo.avisoDosTeclas ? Atajo.avisoDosTeclas : nil,
                                  alUnaSola: { estado.mensajeMarcador = Atajo.avisoDosTeclas },
                                  enfocar: .constant(false),
                                  capaNativa: capaNativa, etiqueta: TextoMarcador.filaAjustes) { nuevo in
                        if atajosChocan(nuevo, p.atajo) || atajosChocan(nuevo, p.atajoPausa) { estado.mensajeMarcador = TextoPausa.atajoRepetido }
                        else { estado.mensajeMarcador = acciones.cambiarAtajoMarcador(nuevo) ? nil : EstadoAjustes.avisoOcupado }
                    }
                }
                FilaAjuste(TextoEscritorio.ajuste, nota: TextoEscritorio.nota, primera: false) {
                    Button { modelo.preferencias.ocultarIconosEscritorio.toggle() } label: { Interruptor(encendido: p.ocultarIconosEscritorio) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(TextoEscritorio.ajuste)
                        .accessibilityValue(TextoAjustes.interruptor(p.ocultarIconosEscritorio))
                        .accessibilityAddTraits(.isToggle)
                }
            }
            Seccion(L("Archivos")) {
                FilaAjuste(L("Carpeta de grabaciones"), detalle: {
                    HStack(spacing: 8) {
                        Icono(glifo: .carpeta, tamano: 16)
                        Text(estado.carpeta).font(Diseno.letra(13, .medium)).lineaCSS(13)
                    }
                    .padding(.top, 4)
                    .foregroundStyle(Diseno.tinta)
                }) { BotonS(L("Cambiar…")) { acciones.elegirCarpeta() } }
                // Junto a la carpeta de grabaciones: decide si cada grabación nueva se queda ahí o pide nombre y carpeta.
                FilaAjuste(TextoGuardar.ajuste, nota: nil, primera: false) {
                    Button { modelo.preferencias.preguntarAlGuardar.toggle() } label: { Interruptor(encendido: p.preguntarAlGuardar) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(TextoGuardar.ajuste)
                        .accessibilityValue(TextoAjustes.interruptor(p.preguntarAlGuardar))
                        .accessibilityAddTraits(.isToggle)
                }
                FilaAjuste(TextoAjustes.carpetaExportados, primera: false, detalle: {
                    HStack(spacing: 8) {
                        Icono(glifo: .carpeta, tamano: 16)
                        Text(estado.carpetaExportados).font(Diseno.letra(13, .medium)).lineaCSS(13)
                    }
                    .padding(.top, 4)
                    .foregroundStyle(Diseno.tinta)
                }) { BotonS(L("Cambiar…")) { acciones.elegirCarpetaExportados() } }
            }
            Seccion(L("General")) {
                FilaAjuste(L("Abrir al iniciar sesión"), nota: L("\(Marca.nombre) queda en la barra de menús, listo para grabar.")) {
                    Button { acciones.alternarInicio(!estado.iniciaSesion) } label: { Interruptor(encendido: estado.iniciaSesion) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L("Abrir al iniciar sesión"))
                        .accessibilityValue(TextoAjustes.interruptor(estado.iniciaSesion))
                        .accessibilityAddTraits(.isToggle)
                }
                FilaAjuste(textoAjusteVersiones, nota: notaAjusteVersiones, primera: false) {
                    Button { modelo.preferencias.buscarVersiones.toggle() } label: { Interruptor(encendido: p.buscarVersiones) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(textoAjusteVersiones)
                        .accessibilityValue(TextoAjustes.interruptor(p.buscarVersiones))
                        .accessibilityAddTraits(.isToggle)
                }
            }
            Seccion(L("Permisos"), ultima: true) {
                FilaPermiso(L("Pantalla"), nota: L("macOS vuelve a pedir confirmarlo cada cierto tiempo."), permiso: .pantalla, estado: estado, acciones: acciones)
                FilaPermiso(L("Micrófono"), nota: estado.microfono == .negado ? L("Sin permiso, tu voz no se graba.") : nil,
                            permiso: .microfono, estado: estado, acciones: acciones, primera: false)
                FilaPermiso(L("Cámara"), nota: estado.camara == .negado ? L("Sin permiso, la burbuja de cámara no se graba.") : nil,
                            permiso: .camara, estado: estado, acciones: acciones, primera: false)
                FilaPermiso(L("Notificaciones"), nota: L("Para avisarte cuando termine una exportación."), permiso: .notificaciones,
                            estado: estado, acciones: acciones, primera: false)
            }
        }
        .frame(width: 700)
        .fixedSize(horizontal: false, vertical: true)     // pide su alto ideal: ninguna fila se comprime si la ventana no crece
        .background(Color.white)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { alCambiarAlto($0) }
    }
}

// MARK: Piezas

/// La barra de título de la maqueta (`.aj-titulo`), solo para las muestras.
private struct BarraDeTitulo: View {
    var body: some View {
        ZStack {
            HStack(spacing: 8) {
                Circle().fill(Color(red: 1, green: 0.373, blue: 0.341)).frame(width: 12, height: 12)
                Circle().fill(Color(red: 0.996, green: 0.737, blue: 0.18)).frame(width: 12, height: 12)
                Circle().fill(Color(red: 0.157, green: 0.784, blue: 0.251)).frame(width: 12, height: 12)
                Spacer()
            }
            Text(L("Ajustes")).font(Diseno.letra(13, .semibold)).foregroundStyle(Color(red: 0x3A / 255, green: 0x3A / 255, blue: 0x3F / 255))
        }
        .padding(.horizontal, 14)
        .frame(height: 38)
        .filete(.bottom, Diseno.linea)
    }
}

/// Ícono, logotipo y versión (`.aj-cab`).
private struct Cabecera: View {
    var body: some View {
        HStack(spacing: 16) {
            icono
            VStack(alignment: .leading, spacing: 0) {
                Logotipo(tamano: 30)
                Text(L("Versión \(Marca.version)")).font(Diseno.letra(12.5)).lineaCSS(12.5).foregroundStyle(Diseno.gris).padding(.top, 5)
            }
            Spacer()
        }
        .padding(EdgeInsets(top: 22, leading: 32, bottom: 20, trailing: 32))
        .filete(.bottom, Diseno.tinta)
    }

    /// `iconoApp` trae el cuadrado de 824 de 1024 centrado; el de 58 pt de la maqueta es ese cuadrado entero.
    private var icono: some View {
        let lado: CGFloat = 58 * 1024 / 824
        return Group {
            if let cg = DibujoMarca.iconoApp(lado: 300) {
                Image(decorative: cg, scale: 300 / lado).resizable().interpolation(.high).frame(width: lado, height: lado)
            }
        }
        .frame(width: 58, height: 58)
        .shadow(color: .black.opacity(0.12), radius: 5, y: 4)
        .shadow(color: .black.opacity(0.10), radius: 0.5, y: 1)
        .accessibilityHidden(true)
    }
}

/// Una sección: su nombre a la izquierda (150 pt) y sus filas a la derecha (`.seccion`).
private struct Seccion<Contenido: View>: View {
    var titulo: String
    var ultima = false
    @ViewBuilder var filas: () -> Contenido

    init(_ titulo: String, ultima: Bool = false, @ViewBuilder _ filas: @escaping () -> Contenido) {
        self.titulo = titulo; self.ultima = ultima; self.filas = filas
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Text(titulo).font(Diseno.letra(13, .semibold)).lineaCSS(13)
                .padding(EdgeInsets(top: 15, leading: 32, bottom: 0, trailing: 0))
                .frame(width: 150, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0, content: filas).frame(maxWidth: .infinity)
        }
        .padding(.bottom, ultima ? 8 : 0)
        .filete(.bottom, Diseno.linea, si: !ultima)
    }
}

/// Una fila: título y nota a la izquierda, el control a la derecha (`.fila`).
private struct FilaAjuste<Detalle: View, Control: View>: View {
    var titulo: String
    var primera = true
    @ViewBuilder var detalle: () -> Detalle
    @ViewBuilder var control: () -> Control

    init(_ titulo: String, primera: Bool = true, @ViewBuilder detalle: @escaping () -> Detalle, @ViewBuilder control: @escaping () -> Control) {
        self.titulo = titulo; self.primera = primera; self.detalle = detalle; self.control = control
    }

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                Text(titulo).font(Diseno.letra(13, .medium)).altoDeLinea(16)      // en la captura la fila mide 1 pt más que con la caja de 15
                detalle()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            control()
        }
        .padding(EdgeInsets(top: 11, leading: 0, bottom: 11, trailing: 32))
        .frame(minHeight: 50)
        .filete(.top, Diseno.linea, si: !primera)
    }
}

extension FilaAjuste where Detalle == AnyView {
    /// Con nota gris bajo el título y, si hace falta, una línea más (por ejemplo, el atajo rechazado).
    init(_ titulo: String, nota: String?, primera: Bool = true, extra: String? = nil, @ViewBuilder control: @escaping () -> Control) {
        self.init(titulo, primera: primera, detalle: {
            AnyView(VStack(alignment: .leading, spacing: 0) {
                if let nota {
                    Text(nota).font(Diseno.letra(11.5)).foregroundStyle(Diseno.gris).frame(height: 11.5 * 1.35).padding(.top, 2)
                }
                if let extra {
                    Text(extra).font(Diseno.letra(11.5, .medium)).foregroundStyle(Diseno.tinta).frame(height: 11.5 * 1.35).padding(.top, 2)
                }
            })
        }, control: control)
    }
}

/// Una fila de permiso: estado y, si hace falta, su botón (`.estado-p` y `.perm`).
private struct FilaPermiso: View {
    var titulo: String
    var nota: String?
    var permiso: Permiso
    var estado: EstadoAjustes
    var acciones: AccionesAjustes
    var primera = true

    init(_ titulo: String, nota: String?, permiso: Permiso, estado: EstadoAjustes, acciones: AccionesAjustes, primera: Bool = true) {
        self.titulo = titulo; self.nota = nota; self.permiso = permiso; self.estado = estado; self.acciones = acciones; self.primera = primera
    }

    var body: some View {
        let e = estado.estado(permiso)
        FilaAjuste(titulo, nota: nota, primera: primera) {
            if e == .permitido {
                HStack(spacing: 6) {
                    Icono(glifo: .marca, tamano: 14, trazo: 2)
                    Text(textoPermiso(e)).font(Diseno.letra(12.5, .medium)).lineaCSS(12.5)
                }
                .foregroundStyle(Diseno.tinta)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(titulo): \(textoPermiso(e))")
            } else {
                HStack(spacing: 14) {
                    Text(textoPermiso(e)).font(Diseno.letra(12.5, .medium)).lineaCSS(12.5).foregroundStyle(Diseno.gris)
                    BotonS(e == .negado ? L("Abrir Ajustes") : L("Activar")) { acciones.permiso(permiso) }
                        .accessibilityHint(titulo)
                }
            }
        }
    }
}

/// El botón secundario de la maqueta (`.btn-s`).
private struct BotonS: View {
    var titulo: String
    var accion: () -> Void
    init(_ titulo: String, accion: @escaping () -> Void) { self.titulo = titulo; self.accion = accion }

    var body: some View {
        Button(action: accion) {
            Text(titulo).font(Diseno.letra(12.5, .medium)).lineaCSS(12.5).foregroundStyle(Diseno.tinta)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.white))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.black.opacity(0.22), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.08), radius: 0.5, y: 0.5)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Opciones de texto con subrayado en la elegida (`.opciones`).
private struct Opciones: View {
    var textos: [String]
    var valores: [Int]
    var elegida: Int
    var etiqueta: String
    var alElegir: (Int) -> Void

    var body: some View {
        HStack(spacing: 16) {
            ForEach(Array(zip(textos, valores)), id: \.1) { texto, valor in
                let si = valor == elegida
                Button { alElegir(valor) } label: {
                    Text(texto).font(Diseno.letra(13, .medium)).monospacedDigit().lineaCSS(13)
                        .foregroundStyle(si ? Diseno.tinta : Diseno.gris)
                        .padding(.bottom, 4)
                        .overlay(alignment: .bottom) { if si { Rectangle().fill(Diseno.tinta).frame(height: 2) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(etiqueta): \(texto)")
                .accessibilityAddTraits(si ? [.isSelected] : [])
            }
        }
    }
}
