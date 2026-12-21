import SwiftUI
import AppKit
import AVFoundation
import Observation

// MARK: Editores abiertos

/// Las ventanas del editor, una por carpeta (diseño 3.1). Vive en Principal. Solo el hilo principal.
@MainActor
final class Editores {
    private let modelo: ModeloApp
    private let exportaciones: Exportaciones
    private let ajustes: VentanaAjustes
    private var ventanas: [VentanaEditor] = []

    init(modelo: ModeloApp, exportaciones: Exportaciones, ajustes: VentanaAjustes) {
        self.modelo = modelo
        self.exportaciones = exportaciones
        self.ajustes = ajustes
    }

    /// Abre el editor de la carpeta, o lo trae al frente si ya está abierto. Quien llama cierra el panel antes.
    func abrir(_ carpeta: URL) {
        // Un paquete que se está moviendo a otro disco se borra al terminar la copia: su editor se abre después.
        guard !estaGuardandose(carpeta, entre: modelo.guardandose) else { NSSound.beep(); return }
        // Los menús van antes del cambio de modo: macOS reparte la barra al volverse app normal.
        NSApp.mainMenu = MenuPrincipal.construir(ajustes: ajustes)
        PoliticaApp.fijar(.regular, motivo: "abrir el editor")
        if let v = ventana(de: carpeta) { v.alFrente(); return }
        let v = VentanaEditor(carpeta: carpeta, app: modelo, grabacion: grabacion(de: carpeta),
                              exportar: { [weak self] ventana, salida in self?.exportar(ventana, salida) },
                              alCerrar: { [weak self] ventana in
                                  self?.ventanas.removeAll { $0 === ventana }
                                  // "Mostrar en el Finder" dura hasta cerrar (decisión 18). Solo hay videos ya terminados: una
                                  // exportación en curso no está aquí y sigue su camino.
                                  self?.modelo.videosExportados[carpeta.path] = nil
                                  self?.modelo.videosExportados[ventana.carpeta.path] = nil
                              })
        ventanas.append(v)
        v.alFrente()
        v.cargar(espejo: modelo.preferencias.camaraEspejo)
        ModeloApp.anotarSiEstaFuera(carpeta)
    }

    /// El editor del paquete, aunque hoy esté en otra ruta o se escriba distinto.
    private func ventana(de carpeta: URL) -> VentanaEditor? {
        ventanas.first { mismoArchivo($0.carpeta, carpeta) || $0.carpeta.path == carpeta.path }
    }

    func guardarAhora(_ carpeta: URL) { ventana(de: carpeta)?.guardarAhora() }

    /// Anota el video exportado en el editor abierto de ese paquete; false si no hay (o aún no termina de cargar).
    func recordarVideo(_ video: URL, en carpeta: URL) -> Bool {
        guard let m = ventana(de: carpeta)?.modelo else { return false }
        m.fijarUltimoVideo(video)
        return true
    }

    /// La carpeta se va a la Papelera: su editor, si está abierto, se cierra sin guardar nada (si no, el guardado la
    /// revive con un proyecto.json suelto).
    func cerrarSinGuardar(_ carpeta: URL) { ventana(de: carpeta)?.cerrarSinGuardar() }

    var carpetasAbiertas: [URL] { ventanas.map(\.carpeta) }

    /// Las rutas de imagen de cada editor ya cargado: una copia de `Fondos` que aparece aquí todavía está en uso.
    var rutasDeImagen: Set<String> {
        ventanas.reduce(into: Set<String>()) { $0.formUnion($1.modelo?.rutasDeImagen ?? []) }
    }

    /// Mientras Seer graba, los editores pausan la reproducción (diseño 3.1). Editar sí se puede.
    func alCambiarGrabando(_ grabando: Bool) {
        guard grabando else { return }
        for v in ventanas { v.modelo?.reproductor?.pausar() }
    }

    /// Hay un editor a la vista (también minimizado: así no se pierde del Dock).
    var hayAlaVista: Bool { ventanas.contains { $0.aLaVista } }

    /// "Exportar" de la hoja del editor (la hoja ya se cerró): abre el panel de guardar como hoja de la ventana. Al elegir
    /// el destino fija la salida elegida (sin paso de deshacer) y exporta la copia que se ve; cancelar no cambia ni exporta
    /// nada. Guardar lo pendiente lo hace `Exportaciones.exportar`, la ruta de todos.
    private func exportar(_ ventana: VentanaEditor, _ salida: Salida) {
        guard let w = ventana.ventana, let m = ventana.modelo, m.motivoSinExportar == nil else { return }
        m.reproductor?.pausar()
        exportaciones.pedirDestino(ventana.carpeta, sobre: w) { [weak self, weak ventana] destino in
            // Lo que pasó mientras el panel estaba abierto (una grabación, otra exportación) puede impedirlo ahora.
            guard let self, let ventana, let m = ventana.modelo, m.motivoSinExportar == nil else { return }
            m.fijarSalida(salida)
            m.aplicarSubtitulosElegidos()
            self.exportaciones.exportar(ventana.carpeta, a: destino, proyecto: m.proyecto, salida: salida)
        }
    }

    /// La grabación de la carpeta, para la barra de título: de la lista de Grabaciones o de las tarjetas; si no, la
    /// fecha del nombre de la carpeta la completa al cargar.
    private func grabacion(de carpeta: URL) -> Grabacion? {
        var delasTarjetas: [Grabacion] = []
        for t in modelo.tarjetas.tarjetas.reversed() {
            switch t.tipo {
            case .lista(let r), .cortada(let r), .detenidaPorDisco(let r), .rescatada(let r): delasTarjetas.append(r.grabacion)
            default: break
            }
        }
        return grabacionConocida(carpeta, entre: modelo.grabaciones + delasTarjetas)
    }
}

/// La app pasa a `.regular` (con menú principal y Dock) mientras haya a la vista Ajustes, Grabaciones o un editor; si
/// no, vuelve a `.accessory`. Se llama al cerrar cada una de esas ventanas: revisa en la vuelta siguiente del bucle,
/// cuando la ventana que se cierra ya no está a la vista.
enum PoliticaApp {
    @MainActor static func revisar() {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                let alguna = Principal.ajustesVivos?.estaVisible == true || Principal.grabacionesVivas?.estaVisible == true
                    || Principal.editoresVivos?.hayAlaVista == true
                PoliticaApp.fijar(alguna ? .regular : .accessory, motivo: "se cerró una ventana")
            }
        }
    }

    /// Cambia la política y lo anota en `RegistroActividad`: antes, y 0,3 s después (cuando macOS ya repartió la barra de
    /// menús). Si no cambia nada, no anota.
    @MainActor static func fijar(_ p: NSApplication.ActivationPolicy, motivo: String) {
        guard NSApp.activationPolicy() != p else { return }
        RegistroActividad.anotar("Pasa a app \(p == .regular ? "normal" : "de fondo") (\(motivo)). Antes: \(RegistroActividad.estado())")
        NSApp.setActivationPolicy(p)
        if p == .regular { asegurarBarra(intento: 0) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            MainActor.assumeIsolated { RegistroActividad.anotar("0,3 s después: \(RegistroActividad.estado())") }
        }
    }

    /// Si Seer ya estaba activa al volverse app normal (se acababa de hacer clic en su panel), macOS le deja la barra de menús
    /// a la app de antes: se ven los menús de Seer, pero no responden (registro del 2026-12-21, 14:21; reproducido a las
    /// 14:37). Se le pide la barra otra vez, y si no basta, Seer pasa un instante por el Dock y vuelve. Sin foco no hace
    /// falta: la barra le llega sola al activarse.
    @MainActor private static func asegurarBarra(intento: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            MainActor.assumeIsolated {
                guard NSApp.activationPolicy() == .regular else { return }
                guard NSApp.isActive else {
                    if intento > 0 { RegistroActividad.anotar("Seer quedó sin el foco al pedir la barra. \(RegistroActividad.estado())") }
                    return
                }
                guard NSWorkspace.shared.menuBarOwningApplication?.processIdentifier != getpid() else {
                    if intento > 0 { RegistroActividad.anotar("La barra de menús ya es de Seer (intento \(intento)).") }
                    return
                }
                switch intento {
                case 0:
                    RegistroActividad.anotar("La barra de menús quedó con otra app: Seer la pide otra vez. \(RegistroActividad.estado())")
                    NSApp.activate(ignoringOtherApps: true)
                case 1:
                    // Pasar un instante por el Dock y volver: al activarse de nuevo, macOS le reparte la barra.
                    RegistroActividad.anotar("Sigue con otra app: Seer pasa un instante por el Dock y vuelve.")
                    NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.activate()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { NSApp.activate(ignoringOtherApps: true) }
                default:
                    RegistroActividad.anotar("La barra de menús sigue con otra app después de dos intentos. \(RegistroActividad.estado())")
                    return
                }
                asegurarBarra(intento: intento + 1)
            }
        }
    }
}

// MARK: Medidas

/// Medidas de la ventana del editor, de la maqueta (1 px es 1 pt).
enum MedidasEditor {
    static let minimo = NSSize(width: 1100, height: 720)
    static let barraTitulo: CGFloat = 46
    /// Con la ventana en su mínimo y todas las barras a la vista (la pista de Música incluida) quedan 187 pt para la vista.
    static let vistaMinima: CGFloat = 186
    /// El panel de estilos a la derecha de la vista previa y el transporte, con su filete dentro (decisión 14).
    static let panel: CGFloat = 312
    static let margenEscena: CGFloat = 18
    static let transporte: CGFloat = 66
    /// Regla (28) y barras (68, 80, 42, 54, 48), más el filete de arriba. Las tareas 9 a 12 la llenan. Con la música de fondo
    /// encendida la línea suma su pista (48): `LineaTiempo.altoNecesario`.
    static let lineaDeTiempo: CGFloat = 321
    static let cabeceras: CGFloat = 212
    static let ajustes: CGFloat = 52
    /// El semáforo del sistema, centrado en la barra de 46 pt: primer botón a 16 pt del borde (`.titulo` y `.semaforo`).
    static let semaforoX: CGFloat = 16
}

// MARK: La ventana

/// Lo que muestra la ventana: cargando, el editor o por qué no se pudo abrir (decisión 20).
@MainActor @Observable
final class CargaEditor {
    var titulo: (nombre: String, detalle: String) = ("", "")
    var modelo: ModeloEditor?
    var fallo: (texto: String, detalle: String?)?
    /// La ventana lo conecta: relee el nombre del paquete después de renombrarlo desde la barra de título.
    var refrescarTitulo: () -> Void = {}
}

/// Una ventana del editor: titulada, con `.fullSizeContentView` y barra transparente; la barra de título es la de la
/// maqueta, dibujada en SwiftUI, con el semáforo del sistema centrado en ella.
@MainActor
final class VentanaEditor: NSObject, NSWindowDelegate, NSMenuItemValidation {
    /// Dónde está hoy el paquete: el usuario puede renombrarlo o moverlo con el editor abierto.
    let ubicacion: UbicacionPaquete
    var carpeta: URL { ubicacion.url }
    /// La última ruta del paquete que la app conoce; `refrescarTitulo` le avisa cuando cambia.
    private var rutaConocida: URL
    private let app: ModeloApp
    private var grabacion: Grabacion?
    private let carga = CargaEditor()
    /// Exporta con la salida que eligió la hoja (la abre `abrirHojaExportar`, en HojaExportar.swift).
    private let exportarDe: (VentanaEditor, Salida) -> Void
    func exportar(_ salida: Salida) { exportarDe(self, salida) }
    private let alCerrar: (VentanaEditor) -> Void
    private(set) var ventana: NSWindow?

    var modelo: ModeloEditor? { carga.modelo }
    var aLaVista: Bool { ventana.map { $0.isVisible || $0.isMiniaturized } ?? false }

    // MARK: Menú Archivo (llega aquí porque el editor es el delegado de su ventana)

    @objc func exportarDesdeMenu(_ sender: Any?) { MainActor.assumeIsolated { abrirHojaExportar() } }
    @objc func mostrarEnFinderDesdeMenu(_ sender: Any?) { MainActor.assumeIsolated { app.acciones.mostrarEnFinder(carpeta) } }
    /// Lo mismo que "Enviar a la Papelera…" del panel: pide confirmación, cierra este editor y envía la grabación.
    @objc func papeleraDesdeMenu(_ sender: Any?) { MainActor.assumeIsolated { app.acciones.mandarALaPapelera(carpeta) } }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        MainActor.assumeIsolated {
            guard let w = ventana, w.attachedSheet == nil else { return false }
            switch item.action {
            case #selector(exportarDesdeMenu(_:)):
                return modelo.map { $0.motivoSinExportar == nil } == true && app.motivoSinExportar() == nil
            case #selector(papeleraDesdeMenu(_:)):
                // Escribiendo en un campo, ⌘⌫ es del campo.
                return !(w.firstResponder is NSTextView) && app.motivoSinPapelera(carpeta) == nil
            default:
                return true
            }
        }
    }

    init(carpeta: URL, app: ModeloApp, grabacion: Grabacion?, exportar: @escaping (VentanaEditor, Salida) -> Void,
         alCerrar: @escaping (VentanaEditor) -> Void) {
        ubicacion = UbicacionPaquete(carpeta)
        rutaConocida = carpeta
        self.app = app
        self.grabacion = grabacion
        exportarDe = exportar
        self.alCerrar = alCerrar
        super.init()
        if let g = grabacion { carga.titulo = tituloEditor(g, ahora: Date()) }
    }

    func alFrente() {
        let w = ventana ?? crear()
        ventana = w
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
        // Al parar con el atajo, otra app está al frente y macOS puede no activar Seer (activación cooperativa):
        // la ventana quedaba detrás de todo. orderFrontRegardless la deja a la vista aunque Seer no se active.
        w.orderFrontRegardless()
        acomodarSemaforo()
    }

    /// Para `--fotografiar`: la ventana de verdad en `marco`, detrás de las demás y sin activar la app.
    func abrirDetras(_ marco: NSRect) -> NSWindow {
        let w = ventana ?? crear()
        ventana = w
        w.setFrame(marco, display: true)
        w.orderBack(nil)
        acomodarSemaforo()
        return w
    }

    private var vigiaFoco: NSKeyValueObservation?

    private func crear() -> NSWindow {
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let w = NSWindow(contentRect: visible, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.title = carga.titulo.nombre.isEmpty ? L("Editor") : "\(carga.titulo.nombre) \(carga.titulo.detalle)"
        w.isMovableByWindowBackground = false
        w.contentMinSize = MedidasEditor.minimo
        w.isReleasedWhenClosed = false
        w.collectionBehavior.insert(.fullScreenNone)        // ocupa el área visible, sin pantalla completa
        w.appearance = NSAppearance(named: .aqua)            // la versión clara de la maqueta
        carga.refrescarTitulo = { [weak self] in self?.refrescarTitulo() }
        let raiz = VistaRaizEditor(carga: carga, exportar: { [weak self] in self?.abrirHojaExportar() })
        w.contentView = raiz
        w.setFrame(visible, display: false)
        w.delegate = self
        w.makeFirstResponder(raiz)
        // AppKit comprobado: el primer respondedor de un popover se pasa a la ventana madre, y al cerrarse el globo (X o Esc)
        // el primer respondedor queda en la propia NSWindow, que responde a `undo:` y `redo:` con un undoManager vacío.
        // Así Deshacer queda apagado y `keyDown` no llega a la raíz. Se recupera la raíz en la vuelta siguiente, no
        // dentro de la notificación, porque AppKit todavía está cambiando el foco.
        vigiaFoco = w.observe(\.firstResponder, options: [.new]) { [weak raiz] ventana, _ in
            MainActor.assumeIsolated {
                guard ventana.firstResponder === ventana else { return }
                DispatchQueue.main.async { [weak ventana, weak raiz] in
                    MainActor.assumeIsolated {
                        guard let ventana, let raiz, ventana.firstResponder === ventana else { return }
                        ventana.makeFirstResponder(raiz)
                    }
                }
            }
        }
        return w
    }

    /// Lee la grabación fuera del hilo principal: recupera si hace falta, eventos.json, proyecto.json y el cuadro de la
    /// edición (decisión 4). Si algo falla, la ventana muestra `textoAperturaFallida`.
    func cargar(espejo: Bool) {
        let carpeta = self.carpeta
        let conocida = grabacion
        let estilo = EstilosGuardados.compartidos.estiloParaGrabacionNueva(espejo: espejo)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let resultado = Result { () -> (Eventos, Proyecto, Int) in
                _ = try Grabaciones.recuperarSiFalta(carpeta, estilo: estilo)
                let eventos = try Eventos.cargar(carpeta.appendingPathComponent("eventos.json"))
                let proyecto = try Proyecto.cargar(carpeta.appendingPathComponent("proyecto.json"), eventos: eventos)
                return (eventos, proyecto, VentanaEditor.cuadrosPorSegundo(carpeta.appendingPathComponent("pantalla.mov")))
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.cargado(resultado, conocida: conocida) }
            }
        }
    }

    /// `conocida` viene de la lista de Grabaciones o de la tarjeta al parar; la duración y el tipo salen de los eventos
    /// recién leídos. Sin ella, la fecha es la de creación de la carpeta.
    private func cargado(_ r: Result<(Eventos, Proyecto, Int), Error>, conocida: Grabacion?) {
        switch r {
        case .success(let (eventos, proyecto, fps)):
            let fecha = conocida?.fecha ?? (try? carpeta.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()
            var g = conocida ?? Grabacion(carpeta: carpeta, fecha: fecha, duracion: nil, bytes: 0)
            g.duracion = eventos.duracion
            g.tipo = g.tipo ?? tipoDesdeFuente(eventos.fuente)
            grabacion = g
            // Con el nombre que el paquete tiene hoy (pudo renombrarse): de él depende si el detalle lleva la fecha.
            var conNombre = g
            conNombre.carpeta = ubicacion.url
            carga.titulo = tituloEditor(conNombre, ahora: Date())
            ventana?.title = "\(carga.titulo.nombre) \(carga.titulo.detalle)"
            let m = ModeloEditor(ubicacion: ubicacion, eventos: eventos, proyecto: proyecto, grabacion: g, fps: fps, app: app,
                                 guardar: escritorDeProyecto(ubicacion))
            m.reproductor = ReproductorEditor(modelo: m)
            carga.modelo = m
            m.prepararVozLimpia()      // con Limpiar voz encendido y algún limpio pendiente, lo calcula (o lo retoma)
            // La música antes que Emparejar: su actividad entra primero en la cola de medición y la vista previa no queda
            // muda mientras se mide una grabación larga.
            m.prepararMusica()         // con la música encendida, carga la actividad de la voz y pide el archivo
            m.prepararMedicionVoz()    // con Emparejar volumen encendido y sin ganancias, mide la voz (o la retoma)
        case .failure(let e):
            NSLog("\(Marca.nombre): no pude abrir el editor de \(carpeta.path): \(detalleTecnico(e))")
            carga.fallo = textoAperturaFallida(e)
        }
    }

    /// Decisión 4: `nominalFrameRate` de pantalla.mov redondeado a 30 o 60; 60 si no se puede leer. Bloquea su hilo.
    nonisolated private static func cuadrosPorSegundo(_ video: URL) -> Int {
        final class Caja: @unchecked Sendable { var valor: Float? }
        let caja = Caja()
        let hecho = DispatchSemaphore(value: 0)
        Task.detached {
            if let pista = try? await AVURLAsset(url: video).loadTracks(withMediaType: .video).first {
                caja.valor = try? await pista.load(.nominalFrameRate)
            }
            hecho.signal()
        }
        hecho.wait()
        guard let r = caja.valor, r.isFinite, r > 0 else { return 60 }
        return r < 45 ? 30 : 60
    }

    // MARK: Semáforo

    /// El semáforo del sistema, centrado en la barra de 46 pt: agranda su contenedor al alto de la barra y centra cada
    /// botón (el mismo arreglo que usan otras apps con barra propia). Se rehace al cambiar de tamaño.
    private func acomodarSemaforo() {
        guard let w = ventana, let cerrar = w.standardWindowButton(.closeButton),
              let contenedor = cerrar.superview?.superview else { return }
        var marco = contenedor.frame
        marco.size.height = MedidasEditor.barraTitulo
        marco.origin.y = w.frame.height - MedidasEditor.barraTitulo
        contenedor.frame = marco
        let botones: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        let paso = (w.standardWindowButton(.miniaturizeButton)?.frame.minX ?? 26) - cerrar.frame.minX
        for (i, tipo) in botones.enumerated() {
            guard let b = w.standardWindowButton(tipo) else { continue }
            b.setFrameOrigin(NSPoint(x: MedidasEditor.semaforoX + CGFloat(i) * paso,
                                     y: ((b.superview?.frame.height ?? MedidasEditor.barraTitulo) - b.frame.height) / 2))
        }
    }

    func windowDidResize(_ notification: Notification) { acomodarSemaforo() }
    func windowDidBecomeKey(_ notification: Notification) {
        acomodarSemaforo()
        refrescarTitulo()
    }

    /// El nombre del título sigue al del paquete (renombrado en el Finder o desde la barra) y el de la ventana también.
    /// Si el paquete cambió de ruta, la app lo sabe: sus tarjetas, su "Mostrar en el Finder" y la lista lo siguen.
    func refrescarTitulo() {
        let ruta = ubicacion.url
        if ruta.path != rutaConocida.path {
            app.paqueteMovido(de: rutaConocida, a: ruta)
            rutaConocida = ruta
        }
        let nombre = ruta.deletingPathExtension().lastPathComponent
        guard carga.titulo.nombre != nombre else { return }
        // El detalle se rehace: al dejar (o tomar) el nombre de la fecha, la fecha vuelve (o sale) del detalle.
        if var g = grabacion {
            g.carpeta = ruta
            carga.titulo = tituloEditor(g, ahora: Date())
        } else {
            carga.titulo.nombre = nombre
        }
        ventana?.title = "\(nombre) \(carga.titulo.detalle)"
    }

    // MARK: Cerrar

    /// Termina la edición de un campo sin confirmar (un tiempo a medio escribir) para que entre en lo que se guarda, y
    /// devuelve el foco a la vista raíz.
    func confirmarCampo() {
        guard let w = ventana, let raiz = w.contentView, w.firstResponder !== raiz else { return }
        w.makeFirstResponder(nil)
        w.makeFirstResponder(raiz)
    }

    /// Confirma el campo y escribe ya lo pendiente (al salir de la app, al exportar, al cerrar).
    func guardarAhora() {
        confirmarCampo()
        carga.modelo?.guardarAhora()
    }

    private var descartando = false

    /// Cierra la ventana sin guardar (decisión del hallazgo 1: la carpeta se va a la Papelera).
    func cerrarSinGuardar() {
        descartando = true
        carga.modelo?.descartar()
        ventana?.close()
    }

    func windowWillClose(_ notification: Notification) {
        vigiaFoco = nil
        carga.modelo?.reproductor?.pausar()
        if !descartando { guardarAhora() }
        carga.modelo?.cerrarCaches()
        alCerrar(self)
        PoliticaApp.revisar()
    }
}

// MARK: Vista raíz (teclado y menú)

/// Los títulos de Deshacer y Rehacer del menú Edición: los arma `MenuPrincipal` y los repone `VistaRaizEditor.validateMenuItem`.
enum TitulosEdicion {
    static let deshacer = L("Deshacer")
    static let rehacer = L("Rehacer")
}

/// La vista raíz: aloja el SwiftUI del editor y es la que responde a `undo:` y `redo:` del menú Edición (decisión 22) y
/// a las teclas del editor (`accionTecla`). Un campo de texto que está editando es el primer respondedor y tiene prioridad.
final class VistaRaizEditor: NSView, NSMenuItemValidation {
    private let carga: CargaEditor

    @MainActor init(carga: CargaEditor, exportar: @escaping () -> Void) {
        self.carga = carga
        super.init(frame: .zero)
        let h = NSHostingView(rootView: VistaEditor(carga: carga, exportar: exportar, biblioteca: .compartida))
        h.sizingOptions = []
        h.translatesAutoresizingMaskIntoConstraints = false
        addSubview(h)
        NSLayoutConstraint.activate([
            h.leadingAnchor.constraint(equalTo: leadingAnchor), h.trailingAnchor.constraint(equalTo: trailingAnchor),
            h.topAnchor.constraint(equalTo: topAnchor), h.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("no se usa") }

    override var acceptsFirstResponder: Bool { true }

    @objc func undo(_ sender: Any?) { MainActor.assumeIsolated { carga.modelo?.deshacer() } }
    @objc func redo(_ sender: Any?) { MainActor.assumeIsolated { carga.modelo?.rehacer() } }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        MainActor.assumeIsolated {
            // AppKit le pone al ítem el título del undoManager de otra ventana (el campo del globo: "Deshacer texto
            // tecleado") cuando esa ventana valida, y nadie lo devuelve. Aquí se repone en todos los caminos.
            switch item.action {
            case #selector(VistaRaizEditor.undo(_:)): item.title = TitulosEdicion.deshacer
            case #selector(VistaRaizEditor.redo(_:)): item.title = TitulosEdicion.rehacer
            default: break
            }
            guard let m = carga.modelo else { return false }
            switch item.action {
            case #selector(VistaRaizEditor.undo(_:)): return m.puedeDeshacer
            case #selector(VistaRaizEditor.redo(_:)): return m.puedeRehacer
            default: return true
            }
        }
    }

    override func keyDown(with e: NSEvent) {
        let f = e.modifierFlags
        let accion = accionTecla(caracteres: e.charactersIgnoringModifiers ?? "", codigo: e.keyCode, comando: f.contains(.command),
                                 opcion: f.contains(.option), control: f.contains(.control), mayusculas: f.contains(.shift))
        guard let accion, MainActor.assumeIsolated({ atender(accion) }) else { super.keyDown(with: e); return }
    }

    /// ⌘+ y ⌘− llegan como equivalentes de teclado, antes que `keyDown`.
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        // Con un globo abierto (popover), el primer respondedor de la ventana está fuera de esta vista y ⌘Z no llega a
        // `undo:`. Si no se está editando un campo, ⌘Z y ⇧⌘Z se atienden aquí.
        let f = e.modifierFlags
        if let atajo = atajoDeshacer(caracteres: e.charactersIgnoringModifiers ?? "", comando: f.contains(.command),
                                     mayusculas: f.contains(.shift), opcion: f.contains(.option), control: f.contains(.control)) {
            let r = window?.firstResponder
            let enRaiz = (r as? NSView).map { $0 === self || $0.isDescendant(of: self) } ?? false
            if atiendeDeshacerFueraDeRaiz(primerRespondedorEnRaiz: enRaiz, editandoTexto: r is NSText) {
                return MainActor.assumeIsolated {
                    guard let m = carga.modelo else { return false }
                    if atajo == .rehacer { m.rehacer() } else { m.deshacer() }
                    return true
                }
            }
        }
        guard e.modifierFlags.contains(.command), window?.firstResponder === self,
              let accion = accionTecla(caracteres: e.charactersIgnoringModifiers ?? "", codigo: e.keyCode, comando: true,
                                       opcion: false, control: false, mayusculas: false)
        else { return super.performKeyEquivalent(with: e) }
        return MainActor.assumeIsolated { atender(accion) }
    }

    /// El teclado y los botones de la fila de abajo comparten un solo camino: `ModeloEditor.atenderTecla`.
    @MainActor private func atender(_ a: AccionTecla) -> Bool { carga.modelo?.atenderTecla(a) ?? false }
}

// MARK: Contenido (SwiftUI)

/// La ventana de arriba abajo, como la maqueta: barra de título, vista previa, transporte, línea de tiempo y fila de
/// ajustes. Las tareas 8 a 12 llenan las zonas que aquí quedan con su fondo y sus filetes.
struct VistaEditor: View {
    let carga: CargaEditor
    let exportar: () -> Void
    /// Los favoritos de la galería del panel de estilos: la ventana real pasa `.compartida`; las muestras, una de una carpeta
    /// temporal (nunca tocan la carpeta de soporte real).
    let biblioteca: BibliotecaFondos
    /// Los estilos guardados: la ventana real pasa `.compartidos`; las muestras, una de una carpeta temporal.
    var estilos: EstilosGuardados = .compartidos
    /// Las muestras dibujan el semáforo a mano (en la ventana real es el del sistema) y pasan la vista previa dibujada.
    var semaforoDibujado = false
    var previaDibujada: CGImage? = nil
    var lineaDibujada: CGImage? = nil
    /// Las muestras dibujan aquí la hoja de Exportar (en la ventana real es una hoja del sistema).
    var sobrepuesta: AnyView? = nil

    var body: some View {
        VStack(spacing: 0) {
            BarraTituloEditor(titulo: carga.titulo, modelo: carga.modelo, exportar: exportar, semaforoDibujado: semaforoDibujado,
                              alRenombrar: carga.refrescarTitulo)
            if let m = carga.modelo {
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        ZonaVistaPrevia(modelo: m, dibujada: previaDibujada)
                        TransporteEditor(modelo: m)
                    }
                    PanelEstilos(modelo: m, biblioteca: biblioteca, estilos: estilos, dibujada: semaforoDibujado)
                        .frame(width: MedidasEditor.panel)
                }
                ZonaLineaDeTiempo(modelo: m, dibujada: lineaDibujada)
                FilaAjustesEditor(modelo: m, dibujada: semaforoDibujado)
            } else {
                ZStack {
                    PaletaEditor.mesa.color
                    if let f = carga.fallo { AperturaFallida(texto: f.texto, detalle: f.detalle) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PaletaEditor.ventana.color)
        .foregroundStyle(PaletaEditor.texto.color)
        .overlay { if let m = carga.modelo, m.hojaAtajos { HojaAtajos(modelo: m) } }
        .overlay { sobrepuesta }
        .environment(\.colorScheme, .light)
        .ignoresSafeArea()
    }
}

/// Filete de 1 pt dentro del alto de la zona (`border-top` y `border-bottom` con `box-sizing: border-box`).
private extension View {
    func fileteEditor(_ borde: Alignment) -> some View {
        overlay(alignment: borde) { Rectangle().fill(PaletaEditor.linea.color).frame(height: 1) }
    }
}

/// `.titulo` de la maqueta: semáforo, nombre al centro y Exportar a la derecha (sin el selector Claro/Oscuro).
private struct BarraTituloEditor: View {
    let titulo: (nombre: String, detalle: String)
    let modelo: ModeloEditor?
    let exportar: () -> Void
    let semaforoDibujado: Bool
    let alRenombrar: () -> Void
    @State private var editando = false
    @State private var borrador = ""
    @FocusState private var enfocado: Bool

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                if semaforoDibujado { semaforo }
                Spacer(minLength: 0)
                ControlesExportar(modelo: modelo, abrirHoja: exportar)
            }
            .padding(.leading, 16).padding(.trailing, 14)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if editando {
                    TextField("", text: $borrador)
                        .textFieldStyle(.plain)
                        .fontWeight(.semibold)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 320)
                        .focused($enfocado)
                        .onSubmit { confirmar() }
                        .onExitCommand { editando = false }
                        .onChange(of: enfocado) { _, ahora in if !ahora { editando = false } }
                } else {
                    Text(titulo.nombre).fontWeight(.semibold)
                        .contentShape(Rectangle())
                        .onTapGesture { empezar() }
                        .accessibilityLabel(titulo.nombre)
                        .accessibilityHint(TextoTitulo.ayudaNombre)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { empezar() }
                }
                if !titulo.detalle.isEmpty { Text(titulo.detalle).fontWeight(.medium).foregroundStyle(PaletaEditor.gris.color) }
            }
            .font(.system(size: 13))
            .tracking(-0.005 * 13)
            .lineLimit(1)
            .padding(.horizontal, 120)
        }
        .frame(height: MedidasEditor.barraTitulo)
        .frame(maxWidth: .infinity)
        .fileteEditor(.bottom)
    }

    /// Un clic en el nombre lo vuelve campo; mientras este proyecto se exporta no se puede renombrar.
    private func empezar() {
        guard let m = modelo else { return }
        if case .exportando = m.estadoExportar { m.avisar(.renombrarExportando); return }
        borrador = titulo.nombre
        editando = true
        enfocado = true
    }

    /// Enter: renombra el paquete en disco. Si falla (nombre que no vale u otro error), avisa y deja el campo abierto con lo escrito.
    private func confirmar() {
        guard let m = modelo else { editando = false; return }
        do {
            try m.ubicacion.renombrar(a: borrador)
            editando = false
            alRenombrar()
        } catch let e as ErrorNombre {
            m.avisar(.nombreNoValido(e))
        } catch {
            NSLog("\(Marca.nombre): no pude renombrar \(m.ubicacion.url.path): \(detalleTecnico(error))")
            m.avisar(.noSeCambioNombre)
        }
    }

    private var semaforo: some View {
        HStack(spacing: 8) {
            ForEach([0xFF5F57, 0xFEBC2E, 0x28C840] as [UInt32], id: \.self) { hex in
                Circle().fill(ColorEditor(hex).color)
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.12), lineWidth: 0.5))
                    .frame(width: 12, height: 12)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Decisión 20: el texto centrado y, si hay detalle técnico, "Detalles" que lo despliega. Nunca el error del sistema a la vista.
private struct AperturaFallida: View {
    let texto: String
    let detalle: String?
    @State private var abierto = false

    var body: some View {
        VStack(spacing: 10) {
            Text(texto).font(.system(size: 13, weight: .semibold)).multilineTextAlignment(.center)
            if let detalle {
                Button(abierto ? L("Ocultar detalles") : L("Detalles")) { abierto.toggle() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(PaletaEditor.gris.color)
                if abierto {
                    Text(detalle).font(.system(size: 11.5)).foregroundStyle(PaletaEditor.gris.color)
                        .textSelection(.enabled).multilineTextAlignment(.center).frame(maxWidth: 480)
                }
            }
        }
        .padding(24)
    }
}
