import Foundation
import AppKit
import AVFoundation
import Observation

/// Lo que el panel necesita de una pantalla: nombre, marco en puntos y escala (para dar medidas en píxeles).
struct PantallaPanel: Equatable {
    var nombre: String
    var marco: CGRect          // global de macOS (origen abajo a la izquierda), puntos
    var escala: CGFloat

    var anchoPx: Int { Int((marco.width * escala).rounded()) }
    var altoPx: Int { Int((marco.height * escala).rounded()) }
}

extension PantallaPanel {
    init(_ s: NSScreen) {
        self.init(nombre: s.localizedName, marco: s.frame, escala: s.backingScaleFactor)
    }
}

/// Lo que el panel puede pedir; las conecta Principal. Todas en el hilo principal.
struct AccionesPanel {
    /// `descartar`: para la grabación en curso y la envía a la Papelera.
    var grabar: () -> Void = {}, parar: () -> Void = {}, descartar: () -> Void = {}, alternarPausa: () -> Void = {}, elegirVentana: () -> Void = {}, elegirZona: () -> Void = {}
    var verZona: () -> Void = {}, abrirAjustes: () -> Void = {}, abrirGrabaciones: () -> Void = {}, salir: () -> Void = {}
    /// Abre Ajustes con el grabador de teclas listo ("Cambiar" del atajo ocupado).
    var abrirAjustesEnAtajo: () -> Void = {}
    var exportar: (URL) -> Void = { _ in }, abrirEditor: (URL) -> Void = { _ in }, mostrarEnFinder: (URL) -> Void = { _ in }, mandarALaPapelera: (URL) -> Void = { _ in }
    // De las tarjetas.
    var abrir: (URL) -> Void = { _ in }, cancelarExportacion: () -> Void = {}
    var abrirAjustesDePantalla: () -> Void = {}, volverAAbrir: () -> Void = {}
    /// Abre el panel bajo el ícono (por ejemplo, cuando una grabación no empezó).
    var abrirPanel: () -> Void = {}
    /// Lleva a un lugar de Ajustes del Sistema (cierra el panel primero): "Abrir Ajustes" de una fila sin permiso.
    var abrirAjustesDelSistema: (URL) -> Void = { _ in }
}

/// La exportación en curso. `idTarjeta` es el de su tarjeta en la cola y también la identifica.
struct Exportacion: Equatable {
    var carpeta: URL
    var progreso: Double
    var pausada: Bool
    var idTarjeta: Int
}

/// El nivel del micrófono para el medidor, aparte del modelo para que solo el medidor se redibuje a 15 por segundo.
/// Lo alimentan la captura (grabando) o `MonitorMicrofono` (panel abierto, antes de grabar).
@MainActor @Observable
final class NivelVivo {
    var db = -160.0
    /// Los últimos 16 niveles ya suavizados (unos 15 por segundo, algo más de un segundo): la onda del recuadro del micrófono.
    var historial = HistorialNivel(capacidad: 16)
    @ObservationIgnored private var suavizado = NivelSuavizado()
    @ObservationIgnored private var ultimo: Double?

    /// Un pico en dBFS medido en `t` (reloj del sistema, segundos).
    func recibir(pico: Double, t: Double) {
        let dt = ultimo.map { min(max(t - $0, 0), 0.5) } ?? AgrupadorDePicos.intervalo
        ultimo = t
        db = suavizado.actualizar(pico: pico, dt: dt)
        historial.agregar(db)
    }

    func reiniciar() {
        suavizado = NivelSuavizado()
        ultimo = nil
        db = -160
        historial.vaciar()
    }
}

/// Único modelo de la interfaz: lo leen el panel y el ícono de la barra, lo escriben Sesion y Exportaciones.
@MainActor @Observable
final class ModeloApp {
    @ObservationIgnored private let guardarEn: UserDefaults?

    /// La app pasa `.standard`; las muestras, nil (nunca escriben preferencias).
    init(preferencias: Preferencias, guardarEn: UserDefaults?) {
        self.preferencias = preferencias
        self.guardarEn = guardarEn
        let nivel = self.nivel
        monitorMicrofono.alPico = { [weak nivel] t, pico in MainActor.assumeIsolated { nivel?.recibir(pico: pico, t: t) } }
    }

    var preferencias: Preferencias {
        didSet {
            if let d = guardarEn, preferencias != oldValue { preferencias.guardar(en: d) }
            // Elegir un micrófono o una cámara sin permiso pedido lo pide en ese momento.
            if preferencias.microfono != oldValue.microfono || preferencias.camara != oldValue.camara { atenderPermisosDeEntradas() }
            // Elegir "Ninguna" o "Ninguno" apaga Ver o Probar; elegir después otro dispositivo no los vuelve a encender.
            if preferencias.camara != oldValue.camara, preferencias.camara == .ninguno { camaraALaVista = false }
            if preferencias.microfono != oldValue.microfono, preferencias.microfono == .ninguno { probandoMicrofono = false }
            if preferencias.microfono != oldValue.microfono { actualizarEntradas() }
        }
    }
    /// El micrófono que de verdad graba, si se cambió a mitad de la grabación (nil: el de las preferencias).
    var microfonoEnGrabacion: Dispositivo? = nil
    var fase = FaseSesion.inactiva {
        didSet {
            if fase != oldValue {
                if fase == .inactiva { microfonoEnGrabacion = nil; grabacionEnPausa = false }
                if grabando { camaraALaVista = false; probandoMicrofono = false }
                actualizarEntradas()
                if grabando != ModeloApp.esGrabando(oldValue) { alCambiarGrabando(grabando) }
            }
        }
    }
    /// Principal lo conecta a los editores: al empezar a grabar pausan la reproducción.
    @ObservationIgnored var alCambiarGrabando: (Bool) -> Void = { _ in }
    var cuenta: Int? = nil
    var segundos = 0.0
    /// La grabación en curso está en pausa: el panel dice "Reanudar" y el ícono muestra la pausa.
    var grabacionEnPausa = false
    /// Acaba de entrar un marcador: el ícono de la barra muestra una banderita un instante. Sin sonido: quedaría grabado
    /// en el audio de las apps.
    var marcaReciente = false
    @ObservationIgnored private var finDeMarca: DispatchWorkItem?
    var ventanaElegida: VentanaElegida? = nil
    // Una por línea: @Observable no acepta varias variables en una declaración.
    var microfonos: [Opcion] = []
    var camaras: [Opcion] = []
    /// Nombre del micrófono y de la cámara que el sistema usa por defecto (nil si no hay): lo que muestra la celda con "Predeterminado".
    var microfonoPredeterminado: String? = nil
    var camaraPredeterminada: String? = nil
    var apps: [Opcion] = []
    /// Todas las grabaciones de la carpeta (hasta `Grabaciones.maximoListadas`), de la más nueva a la más vieja: las lee la ventana Grabaciones.
    var grabaciones: [Grabacion] = []
    var bytesLibres: Int64? = nil
    var atajoOcupado = false
    var panelAbierto = false {
        didSet {
            if panelAbierto != oldValue {
                if panelAbierto { atenderPermisosDeEntradas() } else { camaraALaVista = false; probandoMicrofono = false }
                actualizarEntradas(); alCambiarPanel()
            }
        }
    }
    var tarjetas = ColaTarjetas()
    var acciones = AccionesPanel()
    /// Permisos de micrófono y cámara tal como los vio la última lectura (el panel no consulta el sistema al dibujarse).
    var permisoMicrofono = EstadoPermiso.sinPedir
    var permisoCamara = EstadoPermiso.sinPedir

    /// El nivel del micrófono, para el medidor del panel y del aviso.
    let nivel = NivelVivo()
    /// La miniatura de la cámara en vivo solo se enciende si la persona la pide con "Ver". Vuelve a false al cerrar el panel y al empezar a grabar.
    var camaraALaVista = false
    /// El micrófono se escucha en el panel solo si la persona lo pide con "Probar". Igual que `camaraALaVista`: vuelve a false al cerrar el panel y al empezar a grabar.
    var probandoMicrofono = false {
        didSet { if probandoMicrofono != oldValue { actualizarEntradas() } }
    }
    /// Imagen fija en el lugar de la cámara en vivo. Solo las muestras la usan: nunca abren la cámara.
    var camaraPintada: NSImage? = nil
    /// Las muestras lo apagan: no encienden el micrófono ni la cámara.
    @ObservationIgnored var entradasVivas = true
    /// Sesion lo conecta: el aviso en vivo se esconde mientras el panel está abierto y vuelve al cerrarse.
    @ObservationIgnored var alCambiarPanel: () -> Void = {}
    @ObservationIgnored private let monitorMicrofono = MonitorMicrofono()
    @ObservationIgnored private var microfonoMonitoreado: Dispositivo?
    @ObservationIgnored private var pidiendo: Set<AVMediaType> = []

    /// La exportación en curso; nil sin exportación.
    var exportacion: Exportacion? = nil
    /// Los paquetes que se están moviendo a donde se eligió al terminar de grabar (decisión 5). En otro disco la copia
    /// puede tardar minutos y al final se borra el original: mientras tanto no se listan, no se abren, no se exportan ni
    /// van a la Papelera.
    var guardandose: [URL] = []
    /// Ruta de la carpeta → último video que salió de ella en esta sesión; lo pone `termino`. La barra de título del editor
    /// ofrece "Mostrar en el Finder" con él hasta la siguiente exportación de esa carpeta.
    var videosExportados: [String: URL] = [:]
    /// Pantallas conectadas y marco del ícono de la barra (para saber en qué pantalla se abrió el panel).
    var pantallas: [PantallaPanel] = []
    var marcoIcono: CGRect? = nil
    /// Miniatura de cada grabación, por ruta de su carpeta.
    var miniaturas: [String: NSImage] = [:]
    /// Nombre e ícono de las apps de audio: las abiertas y las elegidas que están cerradas.
    var nombresApps: [String: String] = [:]
    var iconosApps: [String: NSImage] = [:]

    var grabando: Bool { ModeloApp.esGrabando(fase) }
    private static func esGrabando(_ f: FaseSesion) -> Bool { f == .empezando || f == .grabando || f == .parando }

    /// La tarjeta de la exportación en curso, si sigue en la cola.
    var tarjetaExportando: Tarjeta? {
        guard let id = exportacion?.idTarjeta else { return nil }
        return tarjetas.tarjetas.first { $0.id == id }
    }

    @ObservationIgnored private var pedidosMiniatura = PedidosMiniatura()
    /// Una sola cola para las miniaturas (generarlas es pesado) y otra para la lista: un refresco viejo nunca pisa a uno nuevo.
    @ObservationIgnored private let colaMiniaturas = DispatchQueue(label: "seer.miniaturas", qos: .utility)
    @ObservationIgnored private let colaLista = DispatchQueue(label: "seer.lista-grabaciones", qos: .userInitiated)

    /// Carga `miniatura.jpg` de una grabación fuera del hilo principal (`Grabaciones.miniatura` bloquea).
    /// Una sola vez por ruta y por sesión: ni mientras llega, ni si ya está, ni si falló.
    func pedirMiniatura(de carpeta: URL) {
        let ruta = carpeta.path
        guard miniaturas[ruta] == nil, pedidosMiniatura.pedir(ruta) else { return }
        colaMiniaturas.async { [weak self] in
            let imagen = Grabaciones.miniatura(de: carpeta).flatMap { NSImage(contentsOf: $0) }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.pedidosMiniatura.terminar(ruta, ok: imagen != nil)
                    if let imagen { self?.miniaturas[ruta] = imagen }
                }
            }
        }
    }

    /// Lee los permisos de micrófono y cámara. Con uno elegido y "sin pedir", lo pide ahora (al abrir el panel o al elegirlo);
    /// al concederse, enciende el medidor o la miniatura sin reabrir el panel. Las muestras no tocan el sistema.
    func atenderPermisosDeEntradas() {
        guard entradasVivas else { return }
        permisoMicrofono = Permisos.estado(.audio)
        permisoCamara = Permisos.estado(.video)
        if preferencias.microfono != .ninguno, permisoMicrofono == .sinPedir { pedir(.audio) }
        if preferencias.camara != .ninguno, permisoCamara == .sinPedir { pedir(.video) }
    }

    private func pedir(_ medio: AVMediaType) {
        guard pidiendo.insert(medio).inserted else { return }
        Task { [weak self] in
            _ = await Permisos.pedir(medio)
            guard let self else { return }
            pidiendo.remove(medio)
            permisoMicrofono = Permisos.estado(.audio)
            permisoCamara = Permisos.estado(.video)
            actualizarEntradas()
        }
    }

    /// Enciende el micrófono elegido para el medidor solo con el panel abierto, sin grabar, con "Probar" activo y con el permiso ya dado
    /// (nunca lo pide); en cualquier otro caso lo apaga. Se llama sola al abrir o cerrar el panel, al empezar o parar de
    /// grabar y al cambiar de micrófono; la tarea de permisos puede llamarla cuando el permiso se concede.
    func actualizarEntradas() {
        guard entradasVivas else { return }
        let quiere = panelAbierto && !grabando && probandoMicrofono && preferencias.microfono != .ninguno
            && Permisos.estado(.audio) == .permitido
        if quiere {
            guard microfonoMonitoreado != preferencias.microfono else { return }
            microfonoMonitoreado = preferencias.microfono
            if case .id(let id) = preferencias.microfono { monitorMicrofono.encender(id: id) } else { monitorMicrofono.encender(id: nil) }
        } else if microfonoMonitoreado != nil {
            microfonoMonitoreado = nil
            monitorMicrofono.apagar()
            nivel.reiniciar()
        }
    }

    /// Dispositivos, apps abiertas, pantallas y espacio libre. Lo que lee disco va fuera del hilo principal.
    /// La lista de grabaciones es aparte (`refrescarGrabaciones`): el panel no la usa.
    /// Enumerar dispositivos no pide permisos.
    func refrescar() {
        camaras = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
            mediaType: .video, position: .unspecified).devices.map { Opcion(id: $0.uniqueID, nombre: $0.localizedName) }
        microfonos = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified)
            .devices.map { Opcion(id: $0.uniqueID, nombre: $0.localizedName) }
        microfonoPredeterminado = AVCaptureDevice.default(for: .audio)?.localizedName
        camaraPredeterminada = AVCaptureDevice.default(for: .video)?.localizedName
        let propio = Bundle.main.bundleIdentifier
        let abiertas = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != propio && $0.bundleIdentifier != nil }
        apps = abiertas
            .map { Opcion(id: $0.bundleIdentifier!, nombre: $0.localizedName ?? $0.bundleIdentifier!) }
            .sorted { $0.nombre.localizedCaseInsensitiveCompare($1.nombre) == .orderedAscending }
        for a in abiertas {
            guard let id = a.bundleIdentifier else { continue }
            nombresApps[id] = a.localizedName ?? id
            if let i = a.icon { iconosApps[id] = i }
        }
        if case .apps(let ids) = preferencias.audio {
            for id in ids where nombresApps[id] == nil {
                guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { continue }
                nombresApps[id] = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
                iconosApps[id] = NSWorkspace.shared.icon(forFile: url.path)
            }
        }
        pantallas = NSScreen.screens.map(PantallaPanel.init)

        let raiz = Grabaciones.raiz
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let libres = ModeloApp.bytesLibres(en: raiz)
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.bytesLibres = libres } }
        }
        quitarTarjetasSinGrabacion()
    }

    /// Una grabación borrada o enviada a la Papelera en el Finder se lleva su tarjeta. Mirar el disco va fuera del hilo
    /// principal; si mientras tanto la tarjeta cambió, se queda.
    private func quitarTarjetasSinGrabacion() {
        let pendientes = tarjetas.tarjetas
        guard !pendientes.isEmpty else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let sobran = pendientes.filter(\.sinGrabacion)
            guard !sobran.isEmpty else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard let self else { return }
                for t in sobran where self.tarjetas.tarjetas.contains(where: { $0.id == t.id && $0.tipo == t.tipo && $0.carpeta == t.carpeta }) {
                    self.tarjetas.quitar(id: t.id)
                }
            } }
        }
    }

    /// Relee la lista completa de grabaciones en una cola serial (el resultado más nuevo siempre llega último).
    /// Las miniaturas no se generan aquí: cada fila visible pide la suya. También van los proyectos guardados fuera de
    /// la carpeta de Seer que se pueden ubicar ahora (decisión 5): un disco desconectado solo esconde los suyos.
    func refrescarGrabaciones() {
        let raiz = Grabaciones.raiz
        let guardandose = self.guardandose
        colaLista.async { [weak self] in
            let fuera = ProyectosFuera.compartidos.alcanzables()
            let lista = sinLasQueSeGuardan(Grabaciones.listar(en: raiz, fuera: fuera, maximo: Grabaciones.maximoListadas),
                                           guardandose: guardandose)
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.grabaciones = lista } }
        }
    }

    /// Enciende la banderita del ícono por `SenalMarcador.duracion`; otra marca antes de que se apague la alarga.
    func senalarMarcador() {
        marcaReciente = true
        finDeMarca?.cancel()
        let fin = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.marcaReciente = false } }
        finDeMarca = fin
        DispatchQueue.main.asyncAfter(deadline: .now() + SenalMarcador.duracion, execute: fin)
    }

    /// Un paquete cambió de ruta (renombrado desde el editor o en el Finder): lo siguen sus tarjetas, su "Mostrar en el
    /// Finder", la exportación en curso y la lista de Grabaciones.
    func paqueteMovido(de vieja: URL, a nueva: URL) {
        guard vieja.path != nueva.path else { return }
        Seer.paqueteMovido(de: vieja, a: nueva, tarjetas: &tarjetas, videosExportados: &videosExportados)
        if exportacion?.carpeta.path == vieja.path { exportacion?.carpeta = nueva }
        refrescarGrabaciones()
        ModeloApp.anotarSiEstaFuera(nueva)
    }

    /// Un paquete abierto o movido fuera de la carpeta de Seer queda anotado (en segundo plano) para que la Papelera de
    /// fondos no se lleve su imagen de fondo con el editor cerrado.
    nonisolated static func anotarSiEstaFuera(_ paquete: URL) {
        let raices = [Grabaciones.raiz, Grabaciones.porDefecto]
        DispatchQueue.global(qos: .utility).async { ProyectosFuera.compartidos.anotar(paquete, raices: raices) }
    }

    /// Espacio libre del volumen de la carpeta (o de la carpeta personal si aún no existe). Lee disco.
    nonisolated static func bytesLibres(en raiz: URL) -> Int64? {
        let fm = FileManager.default
        let donde = fm.fileExists(atPath: raiz.path) ? raiz : URL(fileURLWithPath: NSHomeDirectory())
        return (try? donde.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage
    }
}
