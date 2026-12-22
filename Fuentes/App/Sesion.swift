import Foundation
import AppKit
import AVFoundation
import ScreenCaptureKit
import QuartzCore
import CoreAudio
import UniformTypeIdentifiers

/// Dueña única del estado de la grabación:
/// inactiva → eligiendo (ventana/zona/permisos) → cuentaRegresiva → empezando → grabando → parando → inactiva.
/// El atajo y el panel pasan por aquí; lo que llega en un estado de transición se ignora
/// (salvo cancelar la cuenta regresiva con el atajo o Escape). La fase, la cuenta y el reloj se reflejan en
/// `ModeloApp` para el panel y el ícono. Solo el hilo principal.
@MainActor
final class Sesion: NSObject, SCContentSharingPickerObserver {
    private let modelo: ModeloApp
    private let atajo = AtajoGlobal(id: IdAtajo.grabar)
    /// Los atajos que solo viven mientras se graba (pausa y marcador): se registran al entrar a
    /// `.grabando` y se sueltan al salir por cualquier camino, para no quitarle la tecla a otras apps fuera de la grabación.
    private let atajoPausa = AtajoGlobal(id: IdAtajo.pausa)
    private let atajoMarcador = AtajoGlobal(id: IdAtajo.marcador)
    private let cuenta = CuentaRegresiva()
    private let selector = SelectorZona()
    private let marco = MarcoZona()
    private let aviso: VentanaAviso

    private(set) var fase = FaseSesion.inactiva {
        didSet {
            modelo.fase = fase
            if fase == .grabando, oldValue != .grabando { registrarAtajosDeGrabacion() }
            else if fase != .grabando, oldValue == .grabando { soltarAtajosDeGrabacion() }
            // El canal de --parar vive desde la cuenta regresiva (ya hay carpeta y candado) hasta volver a inactiva.
            if fase == .cuentaRegresiva { abrirCanal() }
            else if fase == .inactiva { canal?.cerrar(); canal = nil; anotadaFallaDelCanal = false }
        }
    }
    private var canal: CanalParar?
    /// Ya se anotó que el canal no abrió en esta grabación (una vez por grabación, no en cada reintento).
    private var anotadaFallaDelCanal = false
    private var proximoIntentoCanal = 0.0
    private var filtroVentana: SCContentFilter?
    private var alElegirVentanaTerminar: ((Bool) -> Void)?
    private var appPrevia: NSRunningApplication?

    // Grabación en curso.
    private var carpeta: URL?
    /// La carpeta que se graba ahora (nil si no se graba); la usa el delegado para no abrirla desde el Finder.
    var carpetaGrabando: URL? { carpeta }
    private var fechaCarpeta = Date()
    private var bloqueo: BloqueoGrabacion?
    private var captura: Captura?
    private var textoFuente = ""
    private var relojInicio = 0.0
    /// El instante del último pausar o reanudar de esta grabación.
    private var ultimoCambioPausa: Double?
    private var temporizador: Timer?
    private var caidaPendiente: CausaCaida?
    private var pararAlEmpezar = false
    private var responderAlTerminar = false
    /// La zona que se está grabando (o contando para grabar); nil si la fuente no es una zona.
    private var zonaEnCurso: CGRect?

    /// Principal los conecta a la exportación: se pausa al empezar a grabar y sigue al terminar de parar.
    var alEmpezarAGrabar: () -> Void = {}
    var alTerminarDeParar: () -> Void = {}
    /// Principal lo conecta al ícono: de ahí sale el lugar del aviso en vivo aunque el panel nunca se haya abierto.
    var marcoDelIcono: () -> CGRect? = { nil }
    /// Principal lo conecta a los editores abiertos: al salir de la app, cada uno escribe lo pendiente.
    var guardarEditores: () -> Void = {}
    /// Principal lo conecta al panel de la barra: lo cierra del todo y después llama. Está en nivel `.statusBar` y
    /// taparía el panel de guardar del final de la grabación.
    var cerrarPanelAntes: (@escaping () -> Void) -> Void = { $0() }

    // Avisos en vivo de la grabación en curso. Se muestra uno a la vez, el primero de `ClaveAviso.allCases`.
    private enum ClaveAviso: CaseIterable { case disco, microfonoSinGuardar, camara, microfono }
    private var avisosVivos: [ClaveAviso: AvisoEnVivo] = [:]
    private var ignorados: Set<ClaveAviso> = []
    private var detector: DetectorSilencio?
    private var ultimoPico = 0.0
    private var sonidoDesde: Double?
    private var proximaRevisionMicrofono = 0.0
    private var proximaRevisionDisco = 0.0
    private var revisandoDisco = false

    init(modelo: ModeloApp) {
        self.modelo = modelo
        aviso = VentanaAviso(nivel: modelo.nivel)
        super.init()
        registrarAtajo(modelo.preferencias.atajo)
        modelo.alCambiarPanel = { [weak self] in self?.mostrarAvisos() }
    }

    // MARK: Atajo y pedidos

    /// Si otra app ya usa el atajo, el panel lo dice bajo Grabar (`atajoOcupado`).
    private func registrarAtajo(_ a: Atajo) {
        let ok = atajo.registrar(a) { [weak self] in MainActor.assumeIsolated { self?.pedirAlternar() } }
        modelo.atajoOcupado = !ok
    }

    /// Ajustes: cambia el atajo. Si otra app ya lo usa, queda el anterior y devuelve false.
    /// Con uno nuevo bien registrado se guarda y se apaga `atajoOcupado`.
    func cambiarAtajo(a nuevo: Atajo) -> Bool {
        let ok = atajo.cambiar(a: nuevo, anterior: modelo.preferencias.atajo) { [weak self] in
            MainActor.assumeIsolated { self?.pedirAlternar() }
        }
        if ok {
            modelo.preferencias.atajo = nuevo
            modelo.atajoOcupado = false
        }
        return ok
    }

    /// Al entrar a `.grabando`. Si la tecla la usa otra app, solo se anota: la pausa sigue en el panel.
    private func registrarAtajosDeGrabacion() {
        let a = modelo.preferencias.atajoPausa
        if !atajoPausa.registrar(a, alPulsar: { [weak self] in MainActor.assumeIsolated { self?.alternarPausa() } }) {
            NSLog("\(Marca.nombre): no pude registrar el atajo de pausa \(a.texto); la pausa sigue en el panel.")
        }
        let m = modelo.preferencias.atajoMarcador
        if !atajoMarcador.registrar(m, alPulsar: { [weak self] in MainActor.assumeIsolated { self?.marcarMomento() } }) {
            NSLog("\(Marca.nombre): no pude registrar el atajo de marcador \(m.texto); no habrá marcadores en esta grabación.")
        }
    }

    /// Al salir de `.grabando` (parar, caída o falla): la tecla vuelve a las demás apps.
    private func soltarAtajosDeGrabacion() {
        atajoPausa.desregistrar()
        atajoMarcador.desregistrar()
    }

    /// Ajustes: cambia el atajo de pausa. Falso si otra app ya usa esa combinación (queda el anterior).
    /// Con una grabación en curso la tecla nueva se registra en el acto y la vieja se suelta.
    func cambiarAtajoPausa(a nuevo: Atajo) -> Bool {
        let actual = modelo.preferencias.atajoPausa
        if !atajosChocan(nuevo, actual) {
            if fase == .grabando {
                let ok = atajoPausa.cambiar(a: nuevo, anterior: actual) { [weak self] in
                    MainActor.assumeIsolated { self?.alternarPausa() }
                }
                if !ok { return false }
            } else if !AtajoGlobal.probar(nuevo) { return false }
        }
        modelo.preferencias.atajoPausa = nuevo
        return true
    }

    /// Ajustes: cambia el atajo de marcador, igual que el de pausa.
    func cambiarAtajoMarcador(a nuevo: Atajo) -> Bool {
        let actual = modelo.preferencias.atajoMarcador
        if !atajosChocan(nuevo, actual) {
            if fase == .grabando {
                let ok = atajoMarcador.cambiar(a: nuevo, anterior: actual) { [weak self] in
                    MainActor.assumeIsolated { self?.marcarMomento() }
                }
                if !ok { return false }
            } else if !AtajoGlobal.probar(nuevo) { return false }
        }
        modelo.preferencias.atajoMarcador = nuevo
        return true
    }

    /// Atajo de marcador: deja un marcador en este instante y el ícono lo señala con una banderita. En pausa o fuera de la
    /// grabación no hace nada (tampoco la señal).
    func marcarMomento() {
        guard fase == .grabando, let c = captura else { return }
        if c.marcar(en: CACurrentMediaTime()) != nil { modelo.senalarMarcador() }
    }

    /// Pausa o reanuda la grabación (atajo o panel). Cada cambio toma `CACurrentMediaTime()` en este momento y solo vale
    /// si ese tiempo es posterior al del cambio anterior.
    func alternarPausa() {
        guard let c = captura else { return }
        let ahora = CACurrentMediaTime()
        switch accionPausa(fase: fase, enPausa: modelo.grabacionEnPausa, ahora: ahora, ultimoCambio: ultimoCambioPausa) {
        case .pausar:
            guard c.pausar(en: ahora) else { return }
            ultimoCambioPausa = ahora
            modelo.grabacionEnPausa = true
            modelo.segundos = c.reloj.limitado(ahora) - relojInicio
        case .reanudar:
            guard c.reanudar(en: ahora) != nil else { return }
            ultimoCambioPausa = ahora
            modelo.grabacionEnPausa = false
        case .ignorar:
            return
        }
        mostrarAvisos()
    }

    /// Atajo global: empieza, cancela la elección o la cuenta regresiva, o para.
    func pedirAlternar() { ejecutar(accionGrabar(fase: fase, alternar: true)) }
    func pedirGrabar() { ejecutar(accionGrabar(fase: fase, alternar: false)) }
    func pedirParar() { if fase == .grabando { parar(motivoCaida: nil) } }
    /// "Descartar" del panel, ya confirmado: para y envía la grabación a la Papelera, sin preguntar dónde guardarla.
    func pedirDescartar() { if fase == .grabando { parar(motivoCaida: nil, descartando: true) } }

    /// Atiende en la cola principal: lee la fase y la carpeta del momento, responde y deja el trabajo para después.
    private func abrirCanal() {
        guard canal == nil else { return }
        canal = CanalParar(nombre: CanalParar.nombre, cola: .main) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return RespuestaParar(estado: .nadaQueParar, carpeta: nil) }
                let (accion, estado) = accionParar(fase: self.fase)
                if accion != .nada {
                    DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.hacerParar() } }
                }
                return RespuestaParar(estado: estado, carpeta: estado == .nadaQueParar ? nil : self.carpeta?.path)
            }
        }
        if canal == nil, !anotadaFallaDelCanal {
            anotadaFallaDelCanal = true
            NSLog("Seer: ya hay otra grabación en curso; --parar no podrá detener esta (se reintenta cada segundo).")
        }
    }

    /// Reintenta abrir el canal si falta, mientras la grabación siga viva. Solo en el hilo principal; el cierre sigue
    /// siendo solo el del `didSet` de `fase`.
    private func reintentarCanal() {
        guard canal == nil, fase == .cuentaRegresiva || fase == .empezando || fase == .grabando else { return }
        abrirCanal()
    }

    /// Lo que pide `--parar`, según la fase de ahora: si avanzó desde la respuesta, igual para.
    private func hacerParar() {
        switch accionParar(fase: fase).accion {
        case .parar: ejecutar(.parar)
        case .cancelarCuenta: ejecutar(.cancelarCuenta)
        case .pararAlEmpezar: pararAlEmpezar = true
        case .nada: break
        }
    }

    private func ejecutar(_ a: AccionGrabar) {
        switch a {
        case .iniciar: iniciar()
        case .cancelarEleccion: cancelarEleccion()
        case .cancelarCuenta: cuenta.cancelar()
        case .parar: parar(motivoCaida: nil)
        case .ignorar: break
        }
    }

    /// Cancela lo que se esté eligiendo; preferencias y filtro quedan como estaban y se vuelve a `.inactiva`.
    private func cancelarEleccion() {
        guard fase == .eligiendo else { return }
        if selector.activo { selector.cancelar() }   // sus finalizadores vuelven a .inactiva
        else if alElegirVentanaTerminar != nil { terminarSelectorVentana(false) }
        if fase == .eligiendo {
            restaurarAppPrevia(); fase = .inactiva
            // Salir durante la espera de un permiso dejó la respuesta pendiente: se contesta una sola vez.
            responderSalida()
        }
    }

    // MARK: App previa (Escape necesita que nuestra app esté activa)

    private func guardarAppPrevia() {
        guard appPrevia == nil else { return }
        let f = NSWorkspace.shared.frontmostApplication
        if f?.processIdentifier != ProcessInfo.processInfo.processIdentifier { appPrevia = f }
    }

    private func restaurarAppPrevia() {
        appPrevia?.activate()
        appPrevia = nil
    }

    /// La grabación no empezó: tarjeta con su causa y el panel se abre solo. El detalle técnico va a "Detalles".
    private func noEmpezo(_ causa: CausaInicio, detalle: String) {
        NSLog("\(Marca.nombre): la grabación no empezó: \(detalle)")      // no hay carpeta donde escribir grabacion.log
        modelo.tarjetas.mostrar(.errorAlEmpezar(causa, detalle: detalle, ajustesAbiertos: false),
                                carpeta: nil, panelAbierto: modelo.panelAbierto)
        modelo.acciones.abrirPanel()
    }

    // MARK: Selectores desde el panel

    func elegirVentanaDesdePanel() {
        guard fase == .inactiva else { return }
        fase = .eligiendo
        guardarAppPrevia()
        elegirVentana { [self] ok in
            if ok { modelo.preferencias.fuente = .ventana }
            restaurarAppPrevia()
            fase = .inactiva
        }
    }

    func elegirZonaDesdePanel() {
        guard fase == .inactiva else { return }
        fase = .eligiendo
        guardarAppPrevia()
        elegirZona { [self] _ in restaurarAppPrevia(); fase = .inactiva }
    }

    /// "Ver" de la fila de la zona: el marco en su lugar, en negro, con dos parpadeos en 2 s.
    func verZona() {
        guard fase == .inactiva, let z = zonaGuardadaVigente else { return }
        marco.mostrar(zona: z, modo: .parpadeo)
    }

    // MARK: Selector de ventana

    /// `true` si se eligió una ventana. Cancelar deja todo como estaba.
    private func elegirVentana(_ fin: @escaping (Bool) -> Void) {
        guard alElegirVentanaTerminar == nil else { fin(false); return }
        alElegirVentanaTerminar = fin
        let picker = SCContentSharingPicker.shared
        var config = SCContentSharingPickerConfiguration()
        config.allowedPickerModes = [.singleWindow]
        if let id = Bundle.main.bundleIdentifier { config.excludedBundleIDs = [id] }
        picker.defaultConfiguration = config
        picker.maximumStreamCount = 1
        picker.add(self)
        picker.isActive = true
        picker.present()
    }

    private func terminarSelectorVentana(_ ok: Bool) {
        let picker = SCContentSharingPicker.shared
        picker.remove(self)
        picker.isActive = false
        let fin = alElegirVentanaTerminar
        alElegirVentanaTerminar = nil
        fin?(ok)
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.alElegirVentanaTerminar != nil else { return }
                self.filtroVentana = filter
                self.modelo.ventanaElegida = Sesion.ventana(de: filter)
                self.terminarSelectorVentana(true)
            }
        }
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { if self?.alElegirVentanaTerminar != nil { self?.terminarSelectorVentana(false) } }
        }
    }

    nonisolated func contentSharingPickerStartDidFailWithError(_ error: Error) {
        let texto = error.localizedDescription
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.alElegirVentanaTerminar != nil else { return }
                self.terminarSelectorVentana(false)
                self.noEmpezo(.otra, detalle: texto)
            }
        }
    }

    /// App y título de la ventana elegida; lo que falta queda en "Ventana" o vacío.
    private static func ventana(de filtro: SCContentFilter) -> VentanaElegida {
        let w = filtro.includedWindows.first
        let app = w?.owningApplication?.applicationName ?? ""
        return VentanaElegida(app: app.isEmpty ? L("Ventana") : app, titulo: w?.title ?? "")
    }

    // MARK: Selector de zona

    /// La zona guardada solo se ofrece como previa si todavía cabe en alguna pantalla.
    private var zonaGuardadaVigente: CGRect? {
        guard let z = modelo.preferencias.zona, zonaCabe(z, pantallas: NSScreen.screens.map(\.frame)) else { return nil }
        return z
    }

    private func elegirZona(_ fin: @escaping (Bool) -> Void) {
        selector.mostrar(previa: zonaGuardadaVigente) { [self] r in
            if let r {
                modelo.preferencias.fuente = .zona
                modelo.preferencias.zona = r
                fin(true)
            } else { fin(false) }
        }
    }

    // MARK: Pantallas

    private static func idDePantalla(_ p: NSScreen) -> CGDirectDisplayID? {
        (p.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { CGDirectDisplayID($0.uint32Value) }
    }

    private static func pantallaBajoMouse() -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    }

    /// Pantalla que contiene el centro de la ventana grabada (CGWindowList usa origen arriba a la izquierda).
    private static func pantallaDeVentana(_ filtro: SCContentFilter) -> NSScreen? {
        guard let id = filtro.includedWindows.first?.windowID,
              let info = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(id)) as? [[String: Any]],
              let dic = info.first?[kCGWindowBounds as String] as? NSDictionary,
              let b = CGRect(dictionaryRepresentation: dic),
              let primaria = NSScreen.screens.first else { return NSScreen.main }
        let centro = CGPoint(x: b.midX, y: primaria.frame.height - b.midY)
        return NSScreen.screens.first { $0.frame.contains(centro) } ?? NSScreen.main
    }

    // MARK: Empezar

    private func iniciar() {
        modelo.tarjetas.quitarErroresAlEmpezar()      // el siguiente intento quita la tarjeta de "no empezó"
        // Antes de todo: el permiso de pantalla y el espacio. Ninguno de los dos deja pasar a elegir ni a la cuenta.
        let libres = ModeloApp.bytesLibres(en: Grabaciones.raiz)
        switch revisarAntesDeGrabar(permisoPantalla: Permisos.pantalla() == .permitido, bytesLibres: libres) {
        case .faltaPermisoPantalla:
            Permisos.pedirPantalla()
            noEmpezo(.permisoPantalla, detalle: L("Falta el permiso de grabación de pantalla."))
            return
        case .sinEspacio:
            modelo.bytesLibres = libres               // el panel muestra su fila del disco y deja Grabar inactivo
            modelo.acciones.abrirPanel()
            return
        case .seguir:
            break
        }
        fase = .eligiendo
        caidaPendiente = nil; pararAlEmpezar = false
        guardarAppPrevia()
        preparar()
    }

    private func abortarPreparacion() {
        restaurarAppPrevia()
        fase = .inactiva
        responderSalida()
    }

    /// Paso 1: si falta la ventana o la zona, se eligen primero y se continúa.
    private func preparar() {
        let p = modelo.preferencias
        if p.fuente == .ventana, filtroVentana == nil {
            elegirVentana { [self] ok in ok ? preparar() : abortarPreparacion() }
            return
        }
        if p.fuente == .zona, zonaGuardadaVigente == nil {      // sin zona, o una que ya no cabe en ninguna pantalla
            elegirZona { [self] ok in ok ? preparar() : abortarPreparacion() }
            return
        }
        arrancarCuenta(p)
    }

    /// Paso 2: fuente, carpeta bloqueada y cuenta regresiva.
    private func arrancarCuenta(_ p: Preferencias) {
        var fuente: FuenteCaptura
        var pantalla: NSScreen?
        switch p.fuente {
        case .pantalla:
            zonaEnCurso = nil
            pantalla = Sesion.pantallaBajoMouse()
            fuente = .pantalla(pantalla.flatMap(Sesion.idDePantalla) ?? CGMainDisplayID())
            textoFuente = L("Pantalla completa")
        case .zona:
            guard let z = p.zona,
                  let destino = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: z.midX, y: z.midY)) }),
                  let id = Sesion.idDePantalla(destino) else {
                // `preparar` ya hizo elegir otra zona si esta no cabía; esto solo cubre un cambio de pantallas en medio.
                abortarPreparacion()
                modelo.acciones.abrirPanel()
                return
            }
            zonaEnCurso = z
            pantalla = destino
            fuente = .zona(z, pantalla: id)
            textoFuente = L("Zona \(Int(z.width)) × \(Int(z.height)) en (\(Int(z.minX)), \(Int(z.minY)))")
        case .ventana:
            guard let f = filtroVentana else { abortarPreparacion(); return }
            zonaEnCurso = nil
            pantalla = Sesion.pantallaDeVentana(f)
            fuente = .ventana(f)
            textoFuente = L("Ventana: ") + (modelo.ventanaElegida.map { "\($0.app) - \($0.titulo)" } ?? L("sin nombre"))
        }
        let url: URL
        do {
            fechaCarpeta = Date()
            url = try Grabaciones.nueva(en: Grabaciones.raiz, fecha: fechaCarpeta)
            bloqueo = try Grabaciones.bloquear(url)
        } catch {
            abortarPreparacion()
            noEmpezo(.otra, detalle: error.localizedDescription)
            return
        }
        carpeta = url
        let c = Captura(carpeta: url, opciones: OpcionesCaptura(
            fuente: fuente, audio: p.audio, microfono: p.microfono, camara: p.camara, fps: p.fps,
            ocultarIconos: p.ocultarIconosEscritorio))
        c.alCaerse = { [weak self] m in MainActor.assumeIsolated { self?.cayo(m) } }
        c.alPicoMicrofono = { [weak self] t, pico in MainActor.assumeIsolated { self?.picoMicrofono(t: t, pico: pico) } }
        c.alFallarMicrofono = { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.fase == .grabando || self.fase == .empezando else { return }
                if !self.ignorados.contains(.microfonoSinGuardar) { self.avisosVivos[.microfonoSinGuardar] = .microfonoSinGuardar }
                self.mostrarAvisos()
            }
        }
        c.alPerderCamara = { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.fase == .grabando || self.fase == .empezando else { return }
                self.avisosVivos[.camara] = .camaraDesconectada
                self.mostrarAvisos()
            }
        }
        captura = c
        fase = .cuentaRegresiva
        if let z = zonaEnCurso { marco.mostrar(zona: z, modo: .cuenta) }      // aparece también con la cuenta en "No"
        let destino = pantalla ?? NSScreen.main ?? NSScreen.screens[0]
        // Lo que dice Ajustes; un valor que no es 0, 3 ni 5 cuenta como 3 s, sin reescribir la preferencia.
        let segundos = opcionVigente(p.cuentaRegresiva, entre: [0, 3, 5], predeterminada: 3)
        cuenta.mostrar(en: zonaEnCurso ?? destino.frame, pantalla: destino, segundos: segundos, atajo: p.atajo.texto,
                       alTic: { [weak self] n in
                           self?.modelo.cuenta = n
                           self?.reintentarCanal()        // un tic por segundo: si el nombre estaba ocupado, se vuelve a intentar
                       },
                       alTerminar: { [weak self] completada in
            guard let self else { return }
            modelo.cuenta = nil
            restaurarAppPrevia()
            if completada { empezar() } else { cancelarPreparada() }
        })
    }

    /// Cuenta cancelada: se suelta el bloqueo y se borra la carpeta si no tiene video.
    private func cancelarPreparada() {
        marco.ocultar(); zonaEnCurso = nil
        liberarCarpeta()
        fase = .inactiva
        responderSalida()
    }

    /// Suelta el bloqueo y borra la carpeta solo si no hay un pantalla.mov con contenido.
    private func liberarCarpeta() {
        bloqueo?.soltar(); bloqueo = nil
        if let c = carpeta {
            let ruta = c.appendingPathComponent("pantalla.mov").path
            let tam = (try? FileManager.default.attributesOfItem(atPath: ruta)[.size] as? NSNumber)?.int64Value ?? 0
            if tam <= 0 { try? FileManager.default.removeItem(at: c) }
        }
        carpeta = nil; captura = nil
    }

    private func empezar() {
        fase = .empezando
        guard let c = captura else { fase = .inactiva; return }
        Task { [self] in
            do {
                try await c.empezar()
                enMarcha()
            } catch {
                caidaPendiente = nil; pararAlEmpezar = false
                // Si la ventana elegida ya no existe, cada intento fallaría igual: la próxima vez se vuelve a elegir.
                if modelo.preferencias.fuente == .ventana { filtroVentana = nil; modelo.ventanaElegida = nil }
                marco.ocultar(); zonaEnCurso = nil
                liberarCarpeta()
                fase = .inactiva
                noEmpezo(causaInicio(error), detalle: error.localizedDescription)
                responderSalida()
            }
        }
    }

    private func enMarcha() {
        fase = .grabando
        if let z = zonaEnCurso { marco.mostrar(zona: z, modo: .grabando) }
        alEmpezarAGrabar()
        relojInicio = CACurrentMediaTime()
        ultimoCambioPausa = nil
        modelo.grabacionEnPausa = false
        modelo.segundos = 0
        // Los avisos de la grabación empiezan limpios; la cámara que se cayó durante el arranque ya dejó el suyo.
        let camaraCaida = avisosVivos[.camara]
        avisosVivos = [:]; ignorados = []; sonidoDesde = nil
        if let a = camaraCaida { avisosVivos[.camara] = a }
        detector = captura?.grabaMicrofono == true ? DetectorSilencio(inicio: relojInicio) : nil
        proximaRevisionMicrofono = relojInicio + 1
        proximaRevisionDisco = relojInicio + 10
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tic() }
        }
        RunLoop.main.add(t, forMode: .common)
        temporizador = t
        if let c = caidaPendiente { caidaPendiente = nil; parar(motivoCaida: c); return }
        if pararAlEmpezar { pararAlEmpezar = false; parar(motivoCaida: nil) }
    }

    private func tic() {
        guard fase == .grabando else { return }
        let ahora = CACurrentMediaTime()
        if canal == nil, ahora >= proximoIntentoCanal { proximoIntentoCanal = ahora + 1; reintentarCanal() }
        let t = captura?.reloj.limitado(ahora) ?? ahora          // en pausa el tiempo se queda en el empalme
        modelo.segundos = t - relojInicio
        if ahora - ultimoPico > 0.4 { modelo.nivel.recibir(pico: -160, t: ahora) }      // sin buffers el medidor baja solo
        if ahora >= proximaRevisionMicrofono { proximaRevisionMicrofono = ahora + 1; revisarMicrofono(t) }
        if ahora >= proximaRevisionDisco { proximaRevisionDisco = ahora + 10; revisarDisco() }
        mostrarAvisos()
    }

    // MARK: Avisos en vivo (diseño 6.3)

    /// Un pico del micrófono de la grabación (como mucho 15 por segundo, el máximo de cada intervalo).
    private func picoMicrofono(t: Double, pico: Double) {
        guard fase == .empezando || fase == .grabando else { return }
        ultimoPico = t
        modelo.nivel.recibir(pico: pico, t: t)
        // Un pico que cae en la pausa no cuenta: el detector mide en tiempo corrido, como el video.
        if let c = captura?.reloj.corrido(t) { detector?.muestra(t: c, pico: pico) }
    }

    /// Cada segundo: 20 s o más sin sonido (también sin buffers) muestran o actualizan el aviso; si el sonido vuelve,
    /// el aviso se va a los 2 s.
    private func revisarMicrofono(_ ahora: Double) {
        guard let d = detector, !ignorados.contains(.microfono) else { return }
        let sin = d.silencio(en: ahora)
        if sin >= DetectorSilencio.minimo {
            sonidoDesde = nil
            avisosVivos[.microfono] = .microfonoMudo(segundos: sin, nombre: captura?.nombreMicrofono ?? L("micrófono"),
                                                     puedeCambiar: puedeCambiarMicrofono())
        } else if avisosVivos[.microfono] != nil {
            let desde = sonidoDesde ?? ahora - sin          // el último sonido es cuando volvió
            sonidoDesde = desde
            if ahora - desde >= 2 { avisosVivos[.microfono] = nil; sonidoDesde = nil }
        }
    }

    /// Cada 10 s: bajo 2 GB libres avisa; con 1 GB o menos para y guarda. Leer el disco va fuera del hilo principal.
    private func revisarDisco() {
        guard let carpeta, !revisandoDisco else { return }
        revisandoDisco = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let libres = Captura.bytesLibres(en: carpeta)
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.resultadoDisco(libres) } }
        }
    }

    private func resultadoDisco(_ libres: Int64?) {
        revisandoDisco = false
        guard fase == .grabando, let libres else { return }
        switch vigilarDisco(bytesLibres: libres) {
        case .bien: avisosVivos[.disco] = nil
        case .poco: if !ignorados.contains(.disco) { avisosVivos[.disco] = .pocoEspacio }
        case .parar: parar(motivoCaida: .discoLleno)
        }
        mostrarAvisos()
    }

    /// El aviso de más prioridad, bajo el ícono. Con el panel abierto se esconde (cubriría su botón de Parar) y vuelve al cerrarlo.
    private func mostrarAvisos() {
        guard fase == .grabando, !modelo.panelAbierto,
              let clave = ClaveAviso.allCases.first(where: { avisosVivos[$0] != nil }), let a = avisosVivos[clave] else {
            aviso.ocultar()
            return
        }
        let esquina = NSScreen.screens[0].frame
        let icono = marcoDelIcono() ?? modelo.marcoIcono ?? CGRect(x: esquina.maxX - 48, y: esquina.maxY - 28, width: 32, height: 24)
        aviso.mostrar(a, bajo: icono) { [weak self] accion in self?.accionDeAviso(accion, clave) }
    }

    private func accionDeAviso(_ accion: AccionAviso, _ clave: ClaveAviso) {
        switch accion {
        case .parar, .pararAhora:
            pedirParar()
        case .ignorar:
            ignorados.insert(clave)
            avisosVivos[clave] = nil
            mostrarAvisos()
        case .usarMicrofonoDelMac:
            guard let c = captura, let mac = microfonoDelMac() else { return }
            Task { [self] in
                do {
                    // Solo para esta grabación: no toca `Preferencias.microfono`.
                    try await c.cambiarMicrofono(a: mac.id)
                    guard fase == .grabando else { return }
                    detector?.reiniciar(en: c.reloj.limitado(CACurrentMediaTime()))
                    sonidoDesde = nil
                    modelo.microfonoEnGrabacion = .id(mac.id)      // la celda del panel muestra el que graba
                    avisosVivos[.microfono] = nil
                    // Hay un escritor nuevo: el aviso de "no se guarda" se va y puede volver si el nuevo también falla.
                    avisosVivos[.microfonoSinGuardar] = nil; ignorados.remove(.microfonoSinGuardar)
                    mostrarAvisos()
                } catch { NSLog("\(Marca.nombre): no pude cambiar el micrófono: \(error.localizedDescription)") }
            }
        }
    }

    /// Cambiar de micrófono sin parar (`Captura.puedeCambiarMicrofono`). Además el actual no debe ser el del Mac y el del Mac debe existir.
    private func puedeCambiarMicrofono() -> Bool {
        guard Captura.puedeCambiarMicrofono, let actual = captura?.idMicrofono, let mac = microfonoDelMac() else { return false }
        return mac.id != actual
    }

    private func microfonoDelMac() -> (id: String, nombre: String)? {
        let integrado = Int32(bitPattern: kAudioDeviceTransportTypeBuiltIn)
        return AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone], mediaType: .audio, position: .unspecified)
            .devices.first { $0.transportType == integrado }.map { ($0.uniqueID, $0.localizedName) }
    }

    // MARK: Parar y guardar

    private func cayo(_ causa: CausaCaida) {
        switch fase {
        case .grabando: parar(motivoCaida: causa)
        case .empezando: caidaPendiente = causa
        default: break
        }
    }

    private func parar(motivoCaida: CausaCaida?, descartando: Bool = false) {
        guard fase == .grabando, let c = captura, let carpeta else { return }
        fase = .parando
        marco.ocultar(); zonaEnCurso = nil
        let horaDeParada = CACurrentMediaTime()          // al pedir parar, antes de detener nada
        temporizador?.invalidate(); temporizador = nil
        aviso.ocultar(); avisosVivos = [:]
        // Los tramos sin sonido se cierran en la hora de parada: el que sigue abierto también cuenta.
        var tramosSilencio: [ClosedRange<Double>] = []
        if var d = detector { tramosSilencio = d.cerrar(en: c.reloj.limitado(horaDeParada)) }
        let huboMicrofono = detector != nil
        detector = nil
        modelo.nivel.reiniciar()
        let fuente = textoFuente
        let fecha = fechaCarpeta
        // El estilo se calcula aquí, en el hilo principal: `EstilosGuardados` no es para otros hilos.
        let estilo = EstilosGuardados.compartidos.estiloParaGrabacionNueva(espejo: modelo.preferencias.camaraEspejo)
        Task { [self] in
            let r = await c.parar(horaDeParada: horaDeParada)
            let avisos = r.avisos
            var errorGuardar: String?
            if let eventos = r.eventos {
                do { try Grabaciones.guardar(eventos, en: carpeta, estilo: estilo) }
                catch { errorGuardar = error.localizedDescription }
            }
            let bytes = Grabaciones.bytesDe(carpeta)
            let duracion = r.eventos?.duracion ?? 0
            escribirRegistro(carpeta, fuente: fuente, duracion: duracion, r: r, bytes: bytes, avisos: avisos, error: errorGuardar, causaCaida: motivoCaida)
            // Sin eventos no hay grabación: igual que al cancelar, la carpeta se borra solo si no tiene video con contenido.
            if r.eventos == nil { liberarCarpeta() }
            else { bloqueo?.soltar(); bloqueo = nil; self.carpeta = nil; captura = nil }
            fase = .inactiva
            modelo.segundos = 0
            // Con eventos hay video y diario: aunque eventos.json no se haya podido escribir, la grabación es válida
            // (la exportación la recupera antes de exportar).
            let grabacion = r.eventos.map {
                Grabacion(carpeta: carpeta, fecha: fecha, duracion: $0.duracion, bytes: bytes, tipo: tipoDesdeFuente($0.fuente))
            }
            // Descartada: ni tarjeta, ni panel de guardar, ni editor. Si no se pudo enviar a la Papelera, sigue como una normal.
            if descartando, let grabacion, enviarALaPapelera(grabacion.carpeta) {
                modelo.refrescarGrabaciones()
                alTerminarDeParar()
                responderSalida()
                return
            }
            // La línea sale siempre que hubo micrófono (también si nunca llegó un buffer); "Escuchar" solo con la pista guardada.
            let silencio = huboMicrofono ? resumenSilencio(tramosSilencio, duracion: duracion) : nil
            let pistaMicrofono = r.eventos?.microfonoInicio != nil || r.eventos?.microfonoSegmentos != nil
            // El editor se abre solo si la grabación terminó bien y la app no está saliendo (decisión 14).
            let abreEditor = abreEditorAlParar(hayGrabacion: grabacion != nil, caida: motivoCaida != nil,
                                               errorAlGuardar: errorGuardar != nil, saliendo: responderAlTerminar)
            // La tarjeta y el editor van con la ubicación final del paquete: si se pregunta dónde guardarlo, después.
            let terminar = { [self] (final: Grabacion?, noSeGuardoAhi: Bool) in
                mostrarTarjetaAlParar(final, motivoCaida: motivoCaida, avisos: avisos, silencio: silencio,
                                      pistaMicrofono: pistaMicrofono, abreEditor: abreEditor, noSeGuardoAhi: noSeGuardoAhi)
                if abreEditor, let final { modelo.acciones.abrirEditor(final.carpeta) }
            }
            // Decisión 5: solo cuando se abre el editor (la grabación terminó bien y la app no está saliendo). El panel
            // se abre en un turno posterior del bucle (`preguntarDondeGuardar`): la exportación sigue y una salida
            // pendiente se contesta sin esperarlo.
            if abreEditor, modelo.preferencias.preguntarAlGuardar, let grabacion {
                preguntarDondeGuardar(grabacion, alTerminar: terminar)
            } else {
                terminar(grabacion, false)
            }
            alTerminarDeParar()
            responderSalida()
        }
    }

    private func escribirRegistro(_ carpeta: URL, fuente: String, duracion: Double, r: ResultadoCaptura,
                                  bytes: Int64, avisos: [Aviso], error: String?, causaCaida: CausaCaida?) {
        var lineas = [
            L("Fecha: \(Date())"),
            L("Fuente: \(fuente)"),
            L("Duración: \(String(format: "%.2f", duracion)) s"),
            L("Cuadros: \(r.cuadros)"),
            L("Descartados: \(r.descartados)"),
            L("Tamaño: \(formatoBytes(bytes))"),
        ]
        if let error { lineas.append(L("Error al guardar: \(error)")) }
        if r.eventos == nil { lineas.append(L("Sin eventos: no llegó ningún cuadro de pantalla.")) }
        if let c = causaCaida { lineas.append(L("Aviso: \(textoRegistro(c))")) }
        lineas += avisos.map { L("Aviso: \(textoRegistro($0))") }
        try? (lineas.joined(separator: "\n") + "\n").write(to: carpeta.appendingPathComponent("grabacion.log"),
                                                           atomically: true, encoding: .utf8)
    }

    /// La tarjeta del panel al parar. Lo técnico (el texto del sistema) va solo a "Detalles" y al registro.
    /// Con el editor abierto, una "Grabación lista" sin faltas, silencio ni aviso de guardado cuenta como vista (decisión 14).
    private func mostrarTarjetaAlParar(_ grabacion: Grabacion?, motivoCaida: CausaCaida?, avisos: [Aviso], silencio: ResumenSilencio?,
                                      pistaMicrofono: Bool, abreEditor: Bool, noSeGuardoAhi: Bool) {
        let detalle = [motivoCaida.map(textoRegistro), L("No llegó ningún cuadro de la pantalla.")].compactMap { $0 }.joined(separator: "\n")
        let tarjeta = tarjetaAlParar(grabacion: grabacion, motivo: motivoCaida, avisos: avisos, silencio: silencio,
                                     pistaMicrofono: pistaMicrofono, noSeGuardoAhi: noSeGuardoAhi, detalle: detalle)
        modelo.tarjetas.mostrar(tarjeta, carpeta: grabacion?.carpeta,
                                panelAbierto: cuentaComoVista(tarjeta, panelAbierto: modelo.panelAbierto, abreEditor: abreEditor))
        modelo.refrescarGrabaciones()      // que la ventana Grabaciones tenga la grabación nueva
        if modelo.panelAbierto { modelo.refrescar() }
    }

    /// Decisión 5: el panel de guardar de macOS, suelto y con la app al frente (todavía no hay ventana del editor),
    /// propone el nombre del paquete y la última carpeta elegida (si ya no existe o nunca se eligió, la de Seer). Guardar
    /// mueve el paquete; en otro disco eso copia un video quizás grande, así que va fuera del hilo principal y el editor
    /// se abre al terminar. Si no se puede, el paquete queda donde se grabó y la tarjeta lo dice. Cancelar pregunta
    /// si se descarta (va a la Papelera y no se abre nada) o se conserva donde se grabó. `alTerminar` recibe la grabación con su ubicación final y si no se pudo guardar donde se pidió.
    /// El panel se abre en un turno del bucle (`enUnTurnoDelBucle`), no dentro del `Task` que paró: mientras está abierto
    /// sigue corriendo la cola principal (el avance de la exportación, el guardado, el cierre del panel en el delegado).
    private func preguntarDondeGuardar(_ g: Grabacion, alTerminar: @escaping (Grabacion, Bool) -> Void) {
        cerrarPanelAntes { [self] in enUnTurnoDelBucle { [self] in
            let paquete = g.carpeta
            let porDefecto = Grabaciones.raiz
            let propuesta = Exportados.carpetaPropuesta(ultima: modelo.preferencias.carpetaUltimoProyecto, porDefecto: porDefecto) {
                var esCarpeta: ObjCBool = false
                return FileManager.default.fileExists(atPath: $0.path, isDirectory: &esCarpeta) && esCarpeta.boolValue
            }
            let panel = NSSavePanel()
            let delegado = DelegadoGuardarProyecto(paquete: paquete)
            panel.delegate = delegado
            panel.nameFieldStringValue = g.nombre
            panel.directoryURL = propuesta
            // El tipo de documento que declara la app (un paquete): el campo muestra el nombre con ".seer".
            panel.allowedContentTypes = [UTType(exportedAs: Grabaciones.tipoProyecto, conformingTo: .package)]
            panel.isExtensionHidden = false
            panel.prompt = L("Guardar")
            panel.canCreateDirectories = true
            NSApp.activate(ignoringOtherApps: true)
            let respuesta = panel.runModal()
            if delegado.quedaDondeEsta {
                // Confirmó el mismo nombre en la misma carpeta: ya está ahí. Vale como carpeta elegida (la de Seer queda nil).
                modelo.preferencias.anotarCarpetaProyecto(paquete.deletingLastPathComponent(), raiz: Grabaciones.raiz)
                alTerminar(g, false)
                return
            }
            guard respuesta == .OK, let url = panel.url else {
                if confirmarDescarte(), enviarALaPapelera(paquete) { modelo.refrescarGrabaciones() } else { alTerminar(g, false) }
                return
            }
            let destino = Grabaciones.conExtension(url)
            let raices = [Grabaciones.raiz, Grabaciones.porDefecto]
            // Mientras se mueve (en otro disco, minutos), el original no se lista, abre, exporta ni va a la Papelera:
            // al terminar la copia se borra. La tarjeta "Guardando…" dice qué pasa y la reemplaza "Grabación lista".
            modelo.guardandose.append(paquete)
            modelo.refrescarGrabaciones()
            let idTarjeta = modelo.tarjetas.mostrar(.guardando(nombre: destino.deletingPathExtension().lastPathComponent),
                                                    carpeta: nil, panelAbierto: true)
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let r = Grabaciones.mover(paquete, a: destino)
                // Fuera de la carpeta de Seer queda anotado antes de releer la lista, para que ya aparezca en ella.
                if case .success(let nueva) = r { ProyectosFuera.compartidos.anotar(nueva, raices: raices) }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.modelo.guardandose.removeAll { $0.path == paquete.path }
                        self.modelo.tarjetas.quitar(id: idTarjeta)
                        self.terminarDeGuardar(g, en: destino, r, alTerminar: alTerminar)
                    }
                }
            }
        } }
    }

    /// Cancelar el panel de guardar no basta para saber qué quiere la persona: se pregunta. Escape conserva.
    private func confirmarDescarte() -> Bool {
        let a = NSAlert()
        a.messageText = L("¿Descartar esta grabación?")
        a.informativeText = L("Si la descartas, se envía a la Papelera. Si la conservas, queda en Grabaciones y se abre en el editor.")
        a.addButton(withTitle: L("Descartar"))
        a.addButton(withTitle: L("Conservar")).keyEquivalent = "\u{1b}"
        return a.runModal() == .alertFirstButtonReturn
    }

    private func enviarALaPapelera(_ paquete: URL) -> Bool {
        do {
            try FileManager.default.trashItem(at: paquete, resultingItemURL: nil)
            return true
        } catch {
            Principal.anotar(paquete, L("No se pudo enviar la grabación a la Papelera: \(error.localizedDescription)"))
            return false
        }
    }

    private func terminarDeGuardar(_ g: Grabacion, en destino: URL, _ r: Result<URL, ErrorMover>,
                                   alTerminar: (Grabacion, Bool) -> Void) {
        switch r {
        case .success(let nueva):
            modelo.preferencias.anotarCarpetaProyecto(nueva.deletingLastPathComponent(), raiz: Grabaciones.raiz)
            modelo.paqueteMovido(de: g.carpeta, a: nueva)
            var final = g
            final.carpeta = nueva
            alTerminar(final, false)
        case .failure(let e):
            let detalle: String
            switch e {
            case .yaExiste: detalle = L("ya hay algo con ese nombre y no se reemplaza")
            case .fallo(let texto): detalle = texto
            }
            Principal.anotar(g.carpeta, L("No pude guardar el proyecto en \(destino.path): \(detalle)"))
            alTerminar(g, true)
        }
    }

    // MARK: Salir de la app

    /// Contesta "sí" a una salida que quedó esperando. Lo editado desde el primer `alSalir` (el último medio segundo y
    /// cualquier gesto abierto) se escribe justo antes: al terminar la app no llega `windowWillClose`.
    private func responderSalida() {
        guard responderAlTerminar else { return }
        responderAlTerminar = false
        guardarEditores()
        NSApp.reply(toApplicationShouldTerminate: true)
    }

    /// Devuelve `.terminateLater` si hay que parar y guardar antes de salir.
    func alSalir() -> NSApplication.TerminateReply {
        guardarEditores()       // lo pendiente de cada editor abierto queda en proyecto.json (foco 4)
        switch fase {
        case .inactiva: return .terminateNow
        case .eligiendo:
            selector.cancelar()
            if alElegirVentanaTerminar != nil { terminarSelectorVentana(false) }
            if fase == .eligiendo { responderAlTerminar = true; return .terminateLater }
            return .terminateNow
        case .cuentaRegresiva:
            cuenta.cancelar()           // suelta el bloqueo y borra la carpeta vacía al instante
            return .terminateNow
        case .empezando:
            pararAlEmpezar = true; responderAlTerminar = true
            return .terminateLater
        case .grabando:
            responderAlTerminar = true
            parar(motivoCaida: nil)
            return .terminateLater
        case .parando:
            responderAlTerminar = true
            return .terminateLater
        }
    }
}

/// Delegado mínimo: cierra la grabación en curso antes de salir.
final class DelegadoApp: NSObject, NSApplicationDelegate {
    let sesion: Sesion
    let editores: Editores
    /// `Editores.abrir` pide el panel cerrado: está en nivel `.statusBar` y quedaría encima del editor.
    let cerrarPanel: () -> Void
    init(_ s: Sesion, editores: Editores, cerrarPanel: @escaping () -> Void) {
        sesion = s; self.editores = editores; self.cerrarPanel = cerrarPanel
    }

    /// Doble clic en un `.seer` o arrastrarlo al ícono de Seer.
    func application(_ app: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated {
            for url in urls {
                switch decidirApertura(url, grabando: sesion.carpetaGrabando, abiertas: editores.carpetasAbiertas) {
                case .abrir:
                    cerrarPanel()
                    editores.abrir(url)
                case .traerAlFrente(let abierta):
                    cerrarPanel()
                    editores.abrir(abierta)     // su ventana ya existe: viene al frente y activa la app
                case .grabandose, .noEsProyecto:
                    NSSound.beep()
                }
            }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated { sesion.alSalir() }
    }
}

/// El delegado del panel de guardar del final de la grabación. La primera vez el panel propone el nombre del paquete en
/// la carpeta de Seer, donde ya está: con Guardar, macOS preguntaría si reemplazar ese mismo paquete. Antes de esa
/// pregunta (`userEnteredFilename`) se reconoce el caso, se anula el guardado y se cierra el panel: queda donde está.
@MainActor
private final class DelegadoGuardarProyecto: NSObject, NSOpenSavePanelDelegate {
    let paquete: URL
    private(set) var quedaDondeEsta = false
    init(paquete: URL) { self.paquete = paquete }

    func panel(_ sender: Any, userEnteredFilename filename: String, confirmed okFlag: Bool) -> String? {
        guard okFlag, let panel = sender as? NSSavePanel, let carpeta = panel.directoryURL else { return filename }
        guard mismoArchivo(Grabaciones.conExtension(carpeta.appendingPathComponent(filename)), paquete) else { return filename }
        quedaDondeEsta = true
        // Sin nombre el panel no guarda y sigue abierto; se cierra en el turno siguiente del bucle, ya fuera de este aviso.
        // Con `.modalPanel`: el panel todavía está en su bucle modal.
        enUnTurnoDelBucle([.modalPanel, .default]) { [weak panel] in if let panel, panel.isVisible { panel.cancel(nil) } }
        return nil
    }
}
