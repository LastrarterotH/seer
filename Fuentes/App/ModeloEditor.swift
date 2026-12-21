import Foundation
import Observation

/// El guardado de las muestras: no escribe nada. Fuera del actor principal, porque el guardado lo llama desde su cola.
private func noEscribir(_ p: Proyecto) -> Bool { true }

/// La regla del núcleo (Reproduccion.swift), con otro nombre: dentro del modelo la tapa la propiedad del mismo nombre.
private let reglaSinReproducir = motivoSinReproducir(grabando:duracionFinal:)

/// Una medición de Emparejar volumen en curso: la cancela el modelo (hilo principal) y la lee la cola de medición.
private final class MedicionVoz: @unchecked Sendable {
    private let candado = NSLock()
    private var _cancelada = false
    var cancelada: Bool { candado.lock(); defer { candado.unlock() }; return _cancelada }
    func cancelar() { candado.lock(); _cancelada = true; candado.unlock() }
}

/// Una sola cola serial para las mediciones: una nueva (al reabrir el editor) empieza cuando termina la anterior.
private let colaDeMedicion = DispatchQueue(label: "seer.editor.medir", qos: .utility)

/// Los pedidos y las sueltas de la música van en orden por esta cola: `pedir` abre el archivo con `AVAudioFile` y no se
/// llama desde el hilo principal, y una suelta nunca se adelanta a un pedido anterior.
private let colaPedidosMusica = DispatchQueue(label: "seer.editor.musica", qos: .userInitiated)

/// Decisión 26: la versión de la receta si su completo del largo pedido ya está en disco; si no, la del catálogo (el
/// motor solo sabe tocar la de hoy). Lee el disco: fuera del hilo principal.
private func archivoParaPedir(_ clave: ArchivoMusica, en carpeta: URL) -> ArchivoMusica {
    guard let e = estiloMusica(clave.estilo), e.version != clave.version, completoMusica(clave, en: carpeta) == nil else {
        return clave
    }
    var a = clave
    a.version = e.version
    return a
}

/// El modelo de una ventana del editor. Envuelve un `EstadoEdicion` (deshacer, gestos y guardado diferido, en Nucleo y
/// con pruebas) sin repetir su lógica: solo refleja el proyecto para la observación y suma lo que es de la interfaz
/// (cabezal, selección, lupa, imán, avisos). Solo el hilo principal.
@MainActor @Observable
final class ModeloEditor {
    let ubicacion: UbicacionPaquete
    let eventos: Eventos, grabacion: Grabacion, fps: Int
    /// La carpeta del paquete donde está hoy (el usuario puede haberlo movido o renombrado con el editor abierto).
    var carpeta: URL { ubicacion.url }
    /// El de `EstadoEdicion`, reflejado para la observación.
    private(set) var proyecto: Proyecto
    private(set) var mapa: MapaTiempo
    /// Tiempo de la grabación; siempre en un cuadro salvo al reproducir.
    /// Si cambia y deja fuera al zoom elegido, el zoom se suelta (`seleccionTrasMoverCabezal`): así la vista previa vuelve a
    /// mostrar los zooms. Solo reacciona a cambios del cabezal, no a mover o estirar el zoom.
    var cabezal = 0.0 {
        didSet {
            guard cabezal != oldValue else { return }
            switch seleccion {
            case .zoom?, .tapar?: seleccion = seleccionTrasMoverCabezal(seleccion, cabezal: cabezal, proyecto: proyecto, fps: fps)
            default: return
            }
        }
    }
    /// El instante bajo el puntero cuando recorre las barras (lo fija la línea de tiempo).
    var recorrido: Double? = nil
    /// El instante que muestra un arrastre en curso (un borde, un corte), en segundos de la grabación (tareas 9 a 12).
    var arrastre: Double? = nil
    var seleccion: Seleccion? = nil
    var rango: RangoMarcado? = nil
    var iman = true
    /// La hoja "Atajos del editor" (tecla ?).
    var hojaAtajos = false
    var reproduciendo = false
    var vista = VistaLinea(t0: 0, pps: 1, ancho: 1)
    /// La pestaña visible del panel de estilos. Es de la vista: no se guarda en el proyecto.
    var pestanaEstilo: PestanaEstilo = .fondo
    private(set) var aviso: String? = nil
    private(set) var puedeDeshacer = false
    private(set) var puedeRehacer = false
    /// El avance del cálculo de la voz limpia (0…1); nil si no está calculando. Lo pone el limpiador; las muestras lo fijan
    /// para dibujar el campo con "Limpiando 40 %".
    var limpiando: Double? = nil
    /// Hay un limpiador en marcha (desde que arranca, antes del primer avance, hasta que termina o se cancela). Observado:
    /// lo lee `motivoSinExportar`, del que dependen el botón Exportar y la hoja.
    private(set) var calculandoVozLimpia = false
    /// Hay una medición de Emparejar volumen en marcha (desde que arranca hasta que termina, falla o se cancela). Observado,
    /// como `calculandoVozLimpia`: lo lee `motivoSinExportar` y el rótulo de la cabecera de Voz. Lo pone el modelo; las muestras
    /// lo fijan para dibujar "Midiendo…".
    var midiendoVoz = false
    /// Sube cada vez que un cálculo de la voz limpia termina bien: la vista previa rearma la composición con los limpios nuevos.
    private(set) var versionVozLimpia = 0
    /// Lo que dice la pestaña de la música (`estadoMusica`). No es `private(set)`: las muestras fijan "con falla" y
    /// "preparando 40 %", como con `limpiando`.
    var musica: EstadoMusica = .apagada
    /// Lo mejor para la receta de ahora, solo con archivo y actividad (decisión 28); lo lee la vista previa.
    private(set) var musicaDisponible: PistaMusica?
    /// La pista de Música está en la línea de tiempo (`pistaMusicaVisible`). Aparte de `proyecto` para que la línea se rearme
    /// solo cuando aparece o se va, no con cada cambio.
    private(set) var pistaMusicaALaVista = false

    /// La vista previa con sonido (tarea 8); nil en las muestras. La crea la ventana al abrir el editor.
    @ObservationIgnored var reproductor: ReproductorEditor?
    @ObservationIgnored private let estado: EstadoEdicion
    /// Las miniaturas de la barra Contenido; se cortan al cerrar el editor.
    @ObservationIgnored let miniaturas: CacheMiniaturas
    /// Las ondas de la barra Audio; se cortan al cerrar el editor.
    @ObservationIgnored let ondas: CacheOndas
    /// Los picos del archivo de la música, para su pista; se cortan al cerrar el editor.
    @ObservationIgnored let picosMusica = PicosMusica()
    @ObservationIgnored private weak var app: ModeloApp?
    @ObservationIgnored private var turnoAviso = 0
    /// El mapa cambió y la lupa todavía no se acomodó al largo nuevo (espera al final del gesto): si todo estaba a la vista
    /// y la x del cabezal antes del cambio (`vistaTrasMapa`).
    @ObservationIgnored private var vistaAntes: (ajustada: Bool, xCabezal: Double)?
    /// El gesto abierto lo abrió un campo de la fila de ajustes (`cambiarDeCampo`); `cerrarCampo` solo cierra ese.
    @ObservationIgnored var gestoDeCampo = false
    /// La pista del mouse que sigue el zoom, la misma que arma el Motor; se calcula la primera vez que se pide.
    @ObservationIgnored private(set) lazy var pistaZoom = pistaDeZoom(eventos)
    /// Cuándo se cambió la mezcla durante el gesto de audio abierto (reloj del sistema) y si hay un cambio en espera.
    @ObservationIgnored private var ultimaMezcla = 0.0
    @ObservationIgnored private var mezclaEnEspera = false
    /// El gesto abierto es el de un deslizador del panel de estilos; su cadencia de vista previa y si hay un rearmado en espera.
    @ObservationIgnored private var gestoDeEstilo = false
    @ObservationIgnored private var cadenciaEstilo = Cadencia(intervalo: 0.12)
    @ObservationIgnored private var previaEstiloEnEspera = false
    /// El cálculo de la voz limpia en curso; se cancela al cerrar y al descartar.
    @ObservationIgnored private var limpiador: LimpiadorVoz?
    /// La medición de Emparejar volumen en curso; se cancela al cerrar y al descartar.
    @ObservationIgnored private var medicion: MedicionVoz?
    /// El editor se cerró: no se mide más.
    @ObservationIgnored private var cerrado = false
    /// El editor ya se cerró: lo que llegue tarde (una transcripción) no toca el proyecto.
    var estaCerrado: Bool { cerrado }
    /// Cuánto va la transcripción de los subtítulos (0…1); nil si no transcribe. Vive aquí y no en la cabecera: la línea de
    /// tiempo se puede rearmar a mitad de camino (al encender la música) y la cabecera nueva lo sigue mostrando.
    var transcribiendoSubtitulos: Double?
    /// Ya se revisó (y calculó lo que faltaba) o falló en esta apertura: no se vuelve a intentar hasta reabrir el editor.
    @ObservationIgnored private var vozLimpiaRevisada = false
    /// Quién es este editor para el preparador de la música.
    @ObservationIgnored let interesadoMusica = InteresadoMusica.editor(UUID())
    /// La música empezó a seguirse (`prepararMusica`, al abrir la ventana); las muestras nunca la empiezan.
    @ObservationIgnored private var musicaActiva = false
    /// La actividad de la voz (una vez por apertura, estable) y el último archivo recibido del pedido vigente.
    @ObservationIgnored private var recibida = MusicaRecibida()
    /// La carga de la actividad en curso; se cancela al cerrar.
    @ObservationIgnored private var cargaActividad: MedicionVoz?
    /// Lo que se pidió al preparador, con la versión de la receta; nil sin pedido.
    @ObservationIgnored private var pedidoMusica: ArchivoMusica?
    /// Sube con cada pedido y cada suelta: un aviso de un turno viejo no hace nada.
    @ObservationIgnored private var turnoMusica = 0
    @ObservationIgnored private var avanceMusica: Double?
    /// El pedido o la actividad fallaron: no se reintenta hasta apagar y encender, "Otra versión", otra receta o reabrir.
    @ObservationIgnored private var falloMusica = false
    /// La receta y el largo con que se miró la música por última vez.
    @ObservationIgnored private var recetaVista: MusicaProyecto?
    @ObservationIgnored private var duracionVista = 0.0
    /// Diseño 3.4: un cambio de largo pide 0,5 s después del último, nunca con un gesto abierto (queda pendiente).
    @ObservationIgnored private var reboteMusica = Rebote(espera: 0.5)
    @ObservationIgnored private var esperaRebote: DispatchWorkItem?
    @ObservationIgnored private var largoPendiente = false
    /// El aviso de la versión nueva ya se dio en esta apertura.
    @ObservationIgnored private var versionMusicaAvisada = false
    /// El gesto abierto es el arrastre del volumen de la música.
    @ObservationIgnored private var gestoDeVolumenMusica = false
    @ObservationIgnored private var musicaEncendidaAlEmpezarGesto = false
    /// Grabaciones (carpeta) cuya medición de Emparejar terminó sin voz que medir, en esta sesión de la app: no se vuelven
    /// a medir ni a avisar al reabrir el editor. No va al proyecto; al abrir la app de nuevo se mide otra vez.
    private static var sinVozQueMedir: Set<String> = []

    /// `guardar` escribe proyecto.json y corre en la cola serial del guardado; nil no escribe nada (las muestras).
    init(ubicacion: UbicacionPaquete, eventos: Eventos, proyecto: Proyecto, grabacion: Grabacion, fps: Int, app: ModeloApp?,
         guardar: ((Proyecto) -> Bool)?) {
        self.ubicacion = ubicacion
        self.eventos = eventos
        self.grabacion = grabacion
        self.fps = fps
        self.app = app
        let cola = DispatchQueue(label: "seer.editor.guardar", qos: .utility)
        estado = EstadoEdicion(proyecto: proyecto, guardado: GuardadoDiferido(cola: cola, escribir: guardar ?? noEscribir))
        miniaturas = CacheMiniaturas(ubicacion: ubicacion)
        ondas = CacheOndas(ubicacion: ubicacion)
        self.proyecto = proyecto
        mapa = MapaTiempo(contenido: proyecto.contenido, duracion: eventos.duracion)
        vista.mapa = mapa                                            // la línea muestra el video final (decisión 1 de 1.2)
        vista.pps = vista.ppsAjuste(duracion: eventos.duracion)     // se abre con todo a la vista
        pistaMusicaALaVista = pistaMusicaVisible(proyecto)
        estado.alResultadoDeGuardar { [weak self] bien in
            guard !bien else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.avisar(.noSeGuardo) } }
        }
        actualizarMusica()
    }

    /// Lleva lo de `EstadoEdicion` a las propiedades observadas y recalcula el mapa si el contenido cambió.
    private func reflejar() {
        let nuevo = estado.proyecto
        let cambioAudio = nuevo.audio != proyecto.audio
        let enciendeLimpiar = nuevo.audio.limpiarVoz && !proyecto.audio.limpiarVoz
        let enciendeEmparejar = nuevo.audio.emparejarVolumen && !proyecto.audio.emparejarVolumen
        if nuevo.contenido != proyecto.contenido {
            // Se mide con el mapa de antes: es lo que veía la persona (todo a la vista o no, y dónde estaba el cabezal).
            if vistaAntes == nil {
                vistaAntes = (vista.pps <= vista.ppsAjuste(duracion: eventos.duracion) * 1.001, vista.x(cabezal))
            }
            mapa = MapaTiempo(contenido: nuevo.contenido, duracion: eventos.duracion)
            vista.mapa = mapa
        }
        if !estado.hayGesto, let antes = vistaAntes { ajustarVistaAlMapa(antes) }
        if nuevo != proyecto { proyecto = nuevo }
        if pistaMusicaVisible(nuevo) != pistaMusicaALaVista {
            pistaMusicaALaVista.toggle()
            if !pistaMusicaALaVista {                  // la pista se fue: lo elegido en ella y su rango se sueltan
                seleccion = seleccionValida(seleccion, proyecto: nuevo)
                if rango?.barra == .audio(.musica) { rango = nil }
            }
        }
        if puedeDeshacer != estado.puedeDeshacer { puedeDeshacer = estado.puedeDeshacer }
        if puedeRehacer != estado.puedeRehacer { puedeRehacer = estado.puedeRehacer }
        if !estado.hayGesto { gestoDeCampo = false; gestoDeEstilo = false; gestoDeVolumenMusica = false }
        if !estado.hayGesto { reproductor?.escucharEnBucle(nil) }  // sin gesto no hay bucle (deshacer, rehacer o una tecla lo cerraron)
        if !estado.hayGesto { reproductor?.rearmarSiCambio() }     // decisión 7: se rearma al terminar el gesto
        else if cambioAudio { mezclaDuranteGesto() }               // decisión 13: el audio se oye mientras se arrastra
        if enciendeLimpiar { prepararVozLimpia() }                 // encendido a mano, con el porcentaje, deshacer o rehacer
        if enciendeEmparejar { prepararMedicionVoz() }             // encendido a mano, deshacer o rehacer (si ya midió, no repite)
        revisarMusica()
    }

    /// Cada mapa nuevo (cortar, recuperar, velocidad, deshacer, rehacer) ya está en la vista: aquí se acomoda con
    /// `vistaTrasMapa` (todo a la vista sigue así; con la lupa, el cabezal se queda en su x). Durante un gesto (un límite o
    /// un recorte que se arrastra) espera al soltar: reacomodar la lupa en cada paso movería la línea bajo el puntero.
    private func ajustarVistaAlMapa(_ antes: (ajustada: Bool, xCabezal: Double)) {
        vistaAntes = nil
        let v = vistaTrasMapa(vista, mapa: mapa, ajustada: antes.ajustada, cabezal: cabezal, xCabezal: antes.xCabezal,
                              duracion: eventos.duracion, fps: fps)
        if v != vista { vista = v }
    }

    /// Durante un gesto de audio, la mezcla nueva como mucho cada 0,1 s; lo que llega antes espera a completar el
    /// intervalo. Al cerrar el gesto lo atiende `rearmarSiCambio`.
    private func mezclaDuranteGesto() {
        let falta = 0.1 - (ProcessInfo.processInfo.systemUptime - ultimaMezcla)
        guard falta > 0 else {
            ultimaMezcla = ProcessInfo.processInfo.systemUptime
            reproductor?.actualizarMezcla()
            return
        }
        guard !mezclaEnEspera else { return }
        mezclaEnEspera = true
        DispatchQueue.main.asyncAfter(deadline: .now() + falta) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.mezclaEnEspera = false
                guard self.estado.hayGesto else { return }
                self.ultimaMezcla = ProcessInfo.processInfo.systemUptime
                self.reproductor?.actualizarMezcla()
            }
        }
    }

    // MARK: Edición

    func cambiar(_ cambio: (inout Proyecto) -> Void) { estado.cambiar(cambio); reflejar() }
    /// Hay un gesto abierto. Un deshacer, un rehacer o un cambio suelto lo cierran por fuera de quien lo abrió.
    var hayGesto: Bool { estado.hayGesto }

    /// Las rutas de imagen de esta grabación que todavía se pueden ver (proyecto, deshacer, rehacer y el de antes de un gesto).
    var rutasDeImagen: Set<String> { estado.rutasDeImagen }
    /// Abre un gesto nuevo: el anterior se cierra, y con él la marca de que lo abrió un campo (`cambiarDeCampo` la pone
    /// después, si el gesto es suyo).
    func empezarGesto() {
        estado.empezarGesto(); gestoDeCampo = false; gestoDeEstilo = false; gestoDeVolumenMusica = false; reflejar()
    }
    func enGesto(_ cambio: (inout Proyecto) -> Void) { estado.enGesto(cambio); reflejar() }
    func terminarGesto() { estado.terminarGesto(); reflejar() }
    /// Abandona el gesto abierto: el proyecto vuelve a lo de antes, sin paso de deshacer.
    func cancelarGesto() { estado.cancelarGesto(); reflejar() }

    // MARK: Estilo (panel de estilos, decisión 15)

    /// Un cambio suelto del estilo (un segmento, un interruptor): un paso de deshacer.
    func cambiarEstilo(_ cambio: (inout Estilo) -> Void) { cambiar { cambio(&$0.estilo) } }

    /// Aplica un estilo guardado: solo el aspecto (decisión 17), en un solo paso de deshacer, con su aviso.
    func aplicarEstilo(_ g: EstiloGuardado) {
        cambiarEstilo { $0 = $0.conAspecto(de: g.estilo) }
        avisar(.estiloAplicado(g.nombre))
    }

    /// Abre el gesto de un deslizador del panel. Al soltar, `terminarGestoEstilo` deja un solo paso de deshacer.
    func empezarGestoEstilo() {
        empezarGesto()
        gestoDeEstilo = true
        cadenciaEstilo = Cadencia(intervalo: 0.12)
    }

    /// Un paso del arrastre: el estilo cambia en el modelo y la vista previa se rearma como mucho cada 0,12 s. Si un deshacer
    /// (o cualquier otro cambio) cerró el gesto a mitad del arrastre, el resto del arrastre no hace nada.
    func enGestoEstilo(_ cambio: (inout Estilo) -> Void) {
        guard gestoDeEstilo else { return }
        enGesto { cambio(&$0.estilo) }
        previaDuranteGestoEstilo()
    }

    func terminarGestoEstilo() {
        guard gestoDeEstilo else { return }
        gestoDeEstilo = false
        terminarGesto()
    }

    /// Una caja del panel de estilos: como `cambiarDeCampo` (una ráfaga de flechas dentro del campo es un solo gesto, que
    /// cierra `cerrarCampo`), pero la ráfaga además rearma la vista previa en vivo con la cadencia del deslizador. La fila
    /// de ajustes de abajo sigue con `cambiarDeCampo`, sin vista previa durante la ráfaga.
    func cambiarEstiloDeCampo(enRafaga: Bool, _ cambio: (inout Estilo) -> Void) {
        guard enRafaga else { cambiarEstilo(cambio); return }
        if !hayGesto {
            empezarGesto()
            gestoDeCampo = true
            gestoDeEstilo = true
            cadenciaEstilo = Cadencia(intervalo: 0.12)
        }
        enGesto { cambio(&$0.estilo) }
        previaDuranteGestoEstilo()
    }

    /// Durante un gesto de estilo (un deslizador o una ráfaga de flechas), la vista previa con el estilo nuevo como mucho
    /// cada 0,12 s: si ya pasó el intervalo desde el último rearmado, rearma ya; si no, programa una sola espera por lo que
    /// falta para completarlo y, al vencer, rearma con lo último si quedó algo sin rearmar (`Cadencia.alVencer`). Al
    /// soltar, `reflejar` rearma con el valor final, como en cualquier gesto.
    private func previaDuranteGestoEstilo() {
        guard gestoDeEstilo, estado.hayGesto else { return }
        seguirCadenciaEstilo(cadenciaEstilo.aviso(ahora: ProcessInfo.processInfo.systemUptime, hayEspera: previaEstiloEnEspera))
    }

    private func seguirCadenciaEstilo(_ paso: PasoCadencia) {
        switch paso {
        case .ahora:
            reproductor?.rearmarSiCambio()
        case .esperar(let falta):
            previaEstiloEnEspera = true
            DispatchQueue.main.asyncAfter(deadline: .now() + falta) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.previaEstiloEnEspera = false
                    guard self.gestoDeEstilo, self.estado.hayGesto else { return }
                    self.seguirCadenciaEstilo(self.cadenciaEstilo.alVencer(ahora: ProcessInfo.processInfo.systemUptime))
                }
            }
        case .nada:
            break
        }
    }

    /// Lo que hace una tecla del editor, venga del teclado (`VistaRaizEditor`) o de un botón de la fila de atajos: un solo camino,
    /// así los avisos ("Elige algo primero") son los mismos. Devuelve false si la tecla no se usa todavía.
    func atenderTecla(_ a: AccionTecla) -> Bool {
        switch a {
        case .lupa(let paso): lupa(paso); return true
        case .cuadros, .segundos: return avanzarCabezal(a)
        case .reproducir, .atras, .pausar, .adelante: return reproductor?.tecla(a) ?? false
        default: return atenderEdicion(a)
        }
    }

    func atenderAtajo(_ a: AccionAtajo) {
        switch a {
        case .tecla(let t): _ = atenderTecla(t)
        case .deshacer: deshacer()
        }
    }

    func deshacer() {
        avisar(estado.deshacer() ? .deshecho : .nadaQueDeshacer)
        reflejar()
        soltarSeleccionPerdida()
    }

    func rehacer() {
        avisar(estado.rehacer() ? .rehecho : .nadaQueRehacer)
        reflejar()
        soltarSeleccionPerdida()
    }

    /// Decisión 13: tras deshacer o rehacer, la selección sigue solo si su bloque sigue existiendo.
    private func soltarSeleccionPerdida() {
        seleccion = seleccionValida(seleccion, proyecto: proyecto)
    }

    /// La elección de la hoja de Exportar: sin paso de deshacer (decisión 18).
    func fijarSalida(_ s: Salida) { estado.fijarSalida(s); reflejar() }
    /// Lo que eligió la hoja de Exportar para los subtítulos, a la espera del panel de guardar: se fija recién al elegir el
    /// destino (`aplicarSubtitulosElegidos`); si se cancela el panel, el proyecto no cambia.
    @ObservationIgnored var subtitulosElegidos: (enVideo: Bool, enArchivo: Bool)?

    func aplicarSubtitulosElegidos() {
        guard let s = subtitulosElegidos else { return }
        subtitulosElegidos = nil
        fijarSubtitulosAlExportar(enVideo: s.enVideo, enArchivo: s.enArchivo)
    }

    func fijarSubtitulosAlExportar(enVideo: Bool, enArchivo: Bool) {
        estado.fijarSubtitulosAlExportar(enVideo: enVideo, enArchivo: enArchivo); reflejar()
    }

    /// El video que acaba de exportarse queda anotado en el proyecto (sin paso de deshacer).
    func fijarUltimoVideo(_ video: URL) {
        estado.fijarUltimoVideo(video.path)
        reflejar()
    }

    /// Escribe ya lo pendiente: al cerrar la ventana, al salir de la app y antes de exportar.
    func guardarAhora() { estado.cerrar(); reflejar() }

    /// Cierra el editor sin guardar (la carpeta se va a la Papelera): olvida lo pendiente y el gesto, y corta las miniaturas,
    /// las ondas y la voz limpia.
    func descartar() { estado.descartar(); cerrarCaches(); reflejar() }

    /// El editor se cierra: las miniaturas y las ondas dejan de generarse y el cálculo de la voz limpia se cancela (lo que
    /// quedó a medias se borra; se retoma al reabrir).
    func cerrarCaches() {
        miniaturas.cerrar()
        ondas.cerrar()
        picosMusica.cerrar()
        limpiador?.cancelar()
        limpiador = nil
        limpiando = nil
        calculandoVozLimpia = false
        vozLimpiaRevisada = true
        medicion?.cancelar()
        medicion = nil
        midiendoVoz = false
        cerrado = true
        cerrarMusica()
    }

    // MARK: Limpiar voz

    /// Al abrir el editor y al encender Limpiar voz: si está encendido y falta algún limpio, lo calcula en segundo plano
    /// (`LimpiadorVoz`). Mientras calcula, `limpiando` lleva el avance y Exportar espera (decisión 18). Al terminar bien,
    /// `versionVozLimpia` sube y la vista previa rearma la composición; si falla, avisa y se reintenta al reabrir.
    func prepararVozLimpia() {
        guard proyecto.audio.limpiarVoz, limpiador == nil, !vozLimpiaRevisada else { return }
        let l = LimpiadorVoz(carpeta: carpeta, eventos: eventos)
        limpiador = l
        calculandoVozLimpia = true
        l.empezar(progreso: { [weak self] p in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.limpiador === l else { return }
                    self.limpiando = p
                }
            }
        }, listo: { [weak self] bien in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.terminoVozLimpia(l, bien: bien) } }
        })
    }

    private func terminoVozLimpia(_ l: LimpiadorVoz, bien: Bool) {
        guard limpiador === l else { return }       // cancelado al cerrar
        let calculo = limpiando != nil
        limpiador = nil
        limpiando = nil
        calculandoVozLimpia = false
        vozLimpiaRevisada = true
        if bien {
            guard calculo else { return }            // no faltaba nada
            versionVozLimpia += 1
            // Con un gesto abierto, al cerrarlo; con Limpiar voz apagado la versión no cuenta y no rearma.
            if !estado.hayGesto { reproductor?.rearmarSiCambio() }
        } else {
            NSLog("\(Marca.nombre): no pude limpiar la voz de \(carpeta.path): \(l.detalleDelFallo ?? L("sin detalle"))")
            avisar(.vozNoLimpia)
        }
    }

    /// El interruptor de Limpiar voz: un paso de deshacer y su aviso.
    func alternarLimpiarVoz() {
        let enciende = !proyecto.audio.limpiarVoz
        cambiar { $0.audio.limpiarVoz = enciende }
        avisar(enciende ? .limpiarVoz(porcentajeLimpiarVoz) : .limpiarVozApagado)
    }

    /// El porcentaje de Limpiar voz (0 a 100): un paso de deshacer; también lo enciende, como la maqueta. Si solo cambia el
    /// porcentaje, solo cambia la mezcla.
    func cambiarLimpiarVoz(porcentaje: Int) {
        let p = min(max(porcentaje, 0), 100)
        guard p != porcentajeLimpiarVoz || !proyecto.audio.limpiarVoz else { return }
        cambiar {
            $0.audio.limpiarVozCuanto = Double(p) / 100
            $0.audio.limpiarVoz = true
        }
        avisar(.limpiarVoz(p))
    }

    /// `limpiarVozCuanto` en por ciento entero.
    var porcentajeLimpiarVoz: Int { Int((proyecto.audio.limpiarVozCuanto * 100).rounded()) }

    // MARK: Emparejar volumen

    /// Al abrir el editor y al encender Emparejar volumen: si está encendido y no hay ganancias, mide la voz en segundo plano
    /// (`medirVoz`). Mientras mide, `midiendoVoz` es true y Exportar espera. Al terminar guarda las ganancias con
    /// `fijarGananciasVoz` (sin paso de deshacer) y la mezcla cambia en vivo. Apagar el interruptor no corta la medición
    /// (la próxima vez que se encienda ya está); cerrar el editor sí. Una grabación sin voz que medir no se vuelve a medir
    /// en esta sesión de la app (`sinVozQueMedir`).
    func prepararMedicionVoz() {
        guard proyecto.audio.emparejarVolumen, proyecto.audio.gananciasVoz.isEmpty, medicion == nil, !cerrado,
              !Self.sinVozQueMedir.contains(carpeta.path) else { return }
        let m = MedicionVoz()
        medicion = m
        midiendoVoz = true
        let carpeta = carpeta, eventos = eventos
        colaDeMedicion.async { [weak self] in
            let resultado = Result { try medirVoz(eventos: eventos, carpeta: carpeta, cancelado: { m.cancelada }) }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.terminoMedicion(m, resultado) } }
        }
    }

    private func terminoMedicion(_ m: MedicionVoz, _ resultado: Result<[GananciaVoz], Error>) {
        guard medicion === m else { return }        // cancelado al cerrar
        medicion = nil
        midiendoVoz = false
        switch resultado {
        case .success(let ganancias) where !ganancias.isEmpty:
            estado.fijarGananciasVoz(ganancias)
            reflejar()                               // la vista previa y la onda leen las ganancias nuevas
        case .success:
            NSLog("\(Marca.nombre): no encontré voz que medir en \(carpeta.path)")
            Self.sinVozQueMedir.insert(carpeta.path)
            if proyecto.audio.emparejarVolumen { avisar(.vozNoMedida) }     // apagado mientras medía: nada que avisar
        case .failure(let error):
            NSLog("\(Marca.nombre): no pude medir el volumen de \(carpeta.path): \(detalleTecnico(error))")
            if proyecto.audio.emparejarVolumen { avisar(.vozNoMedida) }
        }
    }

    /// El interruptor de Emparejar volumen: un paso de deshacer y su aviso.
    func alternarEmparejarVolumen() {
        let enciende = !proyecto.audio.emparejarVolumen
        cambiar { $0.audio.emparejarVolumen = enciende }
        avisar(enciende ? .emparejado : .emparejarApagado)
    }

    // MARK: Música de fondo

    /// El interruptor de la pestaña: un paso de deshacer y su aviso (decisión 10).
    func alternarMusica() {
        let recordado = app?.preferencias.estiloMusica, semilla = semillaMusicaNueva()
        cambiar { $0.audio.musica = recetaTrasAccion($0.audio.musica, .alternar, estiloRecordado: recordado, semillaNueva: semilla) }
        if proyecto.audio.musica?.encendida == true { avisarEstiloMusica(AvisoEditor.musicaDeFondo) } else { avisar(.musicaApagada) }
    }

    /// Elegir un estilo: un paso de deshacer, semilla nueva, encendida; queda recordado para la próxima receta.
    func elegirEstiloMusica(_ id: String) {
        let semilla = semillaMusicaNueva()
        cambiar { $0.audio.musica = recetaTrasAccion($0.audio.musica, .elegir(id), estiloRecordado: nil, semillaNueva: semilla) }
        app?.preferencias.estiloMusica = id
        avisarEstiloMusica(AvisoEditor.musicaDeFondo)
    }

    /// "Otra versión": un paso de deshacer, semilla nueva, encendida. También reintenta una falla.
    func otraVersionMusica() {
        let recordado = app?.preferencias.estiloMusica, semilla = semillaMusicaNueva()
        cambiar { $0.audio.musica = recetaTrasAccion($0.audio.musica, .otraVersion, estiloRecordado: recordado, semillaNueva: semilla) }
        avisarEstiloMusica(AvisoEditor.otraVersion)
    }

    /// El arrastre del volumen es un gesto: un solo paso de deshacer al soltar. Mientras dura, `reflejar` manda la mezcla en
    /// vivo (`mezclaDuranteGesto`). Mover el volumen también enciende (decisión 10).
    func empezarGestoVolumenMusica() {
        empezarGesto()
        gestoDeVolumenMusica = true
        musicaEncendidaAlEmpezarGesto = proyecto.audio.musica?.encendida == true
    }

    /// Un paso del arrastre. Si un deshacer (o cualquier otro cambio) cerró el gesto, el resto del arrastre no hace nada.
    func enGestoVolumenMusica(_ v: Double) {
        guard gestoDeVolumenMusica else { return }
        let recordado = app?.preferencias.estiloMusica, semilla = semillaMusicaNueva()
        enGesto { $0.audio.musica = recetaTrasAccion($0.audio.musica, .volumen(v), estiloRecordado: recordado, semillaNueva: semilla) }
    }

    func terminarGestoVolumenMusica() {
        guard gestoDeVolumenMusica else { return }
        gestoDeVolumenMusica = false
        terminarGesto()
        if !musicaEncendidaAlEmpezarGesto, proyecto.audio.musica?.encendida == true { avisarEstiloMusica(AvisoEditor.musicaDeFondo) }
    }

    /// Un volumen suelto (el campo, las flechas): un paso de deshacer.
    func fijarVolumenMusica(_ v: Double) {
        let encendida = proyecto.audio.musica?.encendida == true
        let recordado = app?.preferencias.estiloMusica, semilla = semillaMusicaNueva()
        cambiar { $0.audio.musica = recetaTrasAccion($0.audio.musica, .volumen(v), estiloRecordado: recordado, semillaNueva: semilla) }
        if !encendida, proyecto.audio.musica?.encendida == true { avisarEstiloMusica(AvisoEditor.musicaDeFondo) }
    }

    /// Una caja del volumen de la música: como `cambiarDeCampo`, una ráfaga de flechas es un solo gesto (lo cierra
    /// `cerrarCampo`, y Esc lo revierte); un valor suelto es `fijarVolumenMusica`. Mover el volumen también enciende.
    func cambiarVolumenMusicaDeCampo(_ v: Double, enRafaga: Bool) {
        guard enRafaga else { fijarVolumenMusica(v); return }
        let encendida = proyecto.audio.musica?.encendida == true
        if !hayGesto { empezarGesto(); gestoDeCampo = true }
        let recordado = app?.preferencias.estiloMusica, semilla = semillaMusicaNueva()
        enGesto { $0.audio.musica = recetaTrasAccion($0.audio.musica, .volumen(v), estiloRecordado: recordado, semillaNueva: semilla) }
        if !encendida, proyecto.audio.musica?.encendida == true { avisarEstiloMusica(AvisoEditor.musicaDeFondo) }
    }

    private func semillaMusicaNueva() -> UInt32 { UInt32.random(in: 1...UInt32.max) }

    /// El aviso con el nombre del estilo de la receta; con un estilo que el catálogo no conoce no hay aviso (la pestaña lo dice).
    private func avisarEstiloMusica(_ aviso: (String) -> AvisoEditor) {
        guard let id = proyecto.audio.musica?.estilo, let e = estiloMusica(id) else { return }
        avisar(aviso(e.nombre))
    }

    /// Hay que esperar a la música para exportar (decisión 18): encendida y preparándose.
    private var preparandoMusica: Bool {
        if case .preparando = musica { return true }
        return false
    }

    /// Al abrir la ventana: desde aquí el editor pide la música encendida y sigue sus cambios. Las muestras no lo llaman.
    func prepararMusica() {
        guard !musicaActiva, !cerrado else { return }
        musicaActiva = true
        recetaVista = proyecto.audio.musica
        duracionVista = mapa.duracionFinal
        pedirOSoltarMusica(reintento: true)
        actualizarMusica()
    }

    /// Lo que se quiere pedir: la receta encendida, con un estilo del catálogo y un video de 10 s o más; nil si no.
    private func claveMusica() -> ArchivoMusica? {
        guard let r = proyecto.audio.musica, r.encendida, estiloMusica(r.estilo) != nil,
              mapa.duracionFinal >= EstadoMusica.duracionMinima else { return nil }
        return ArchivoMusica(estilo: r.estilo, version: r.version, semilla: r.semilla, cuadros: cuadrosMusica(mapa.duracionFinal))
    }

    /// Igual en lo que decide el archivo (encendida, estilo, versión y semilla); el volumen no pide nada.
    private func mismoPedido(_ a: MusicaProyecto?, _ b: MusicaProyecto?) -> Bool {
        a?.encendida == b?.encendida && a?.estilo == b?.estilo && a?.version == b?.version && a?.semilla == b?.semilla
    }

    /// Tras cada cambio (`reflejar`): un cambio de receta pide (o suelta) enseguida y reintenta una falla; un cambio de largo
    /// espera el rebote de 0,5 s, y con un gesto abierto queda pendiente hasta que se cierre.
    private func revisarMusica() {
        defer { actualizarMusica() }
        guard musicaActiva, !cerrado else { return }
        let receta = proyecto.audio.musica, d = mapa.duracionFinal
        if !mismoPedido(receta, recetaVista) {
            recetaVista = receta
            duracionVista = d
            cancelarRebote()
            pedirOSoltarMusica(reintento: true)
            return
        }
        if d != duracionVista {
            duracionVista = d
            largoPendiente = true
        }
        if largoPendiente, !estado.hayGesto {
            largoPendiente = false
            seguirRebote(reboteMusica.aviso(ahora: ProcessInfo.processInfo.systemUptime))
        }
    }

    private func seguirRebote(_ paso: PasoCadencia) {
        switch paso {
        case .ahora:
            guard !estado.hayGesto else { largoPendiente = true; return }   // al cerrar el gesto, `reflejar` vuelve a avisar
            pedirOSoltarMusica(reintento: false)
            actualizarMusica()
        case .esperar(let falta):
            esperaRebote?.cancel()
            let espera = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, !self.cerrado else { return }
                    self.esperaRebote = nil
                    self.seguirRebote(self.reboteMusica.alVencer(ahora: ProcessInfo.processInfo.systemUptime))
                }
            }
            esperaRebote = espera
            DispatchQueue.main.asyncAfter(deadline: .now() + falta, execute: espera)
        case .nada:
            break
        }
    }

    private func cancelarRebote() {
        esperaRebote?.cancel()
        esperaRebote = nil
        reboteMusica = Rebote(espera: 0.5)
        largoPendiente = false
    }

    /// Pide lo que se quiere o suelta el interés del editor. `reintento` (un cambio de receta, al abrir) borra la falla; un
    /// cambio de largo no reintenta una falla.
    private func pedirOSoltarMusica(reintento: Bool) {
        guard let clave = claveMusica() else { soltarMusica(); return }
        if reintento { falloMusica = false } else if falloMusica || clave == pedidoMusica { return }
        pedirMusica(clave)
    }

    /// El pedido va por `colaPedidosMusica`: allí se decide la versión (decisión 26) y se llama `pedir`. Los avisos llegan
    /// desde la cola del preparador y pasan a la principal; los de un turno viejo no hacen nada.
    private func pedirMusica(_ clave: ArchivoMusica) {
        turnoMusica += 1
        let turno = turnoMusica
        if clave != pedidoMusica {
            recibida.archivo = nil
            avanceMusica = nil
        }
        pedidoMusica = clave
        cargarActividadSiFalta()
        let aviso: (EventoMusica, ArchivoMusica) -> Void = { [weak self] e, archivo in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.llegoMusica(e, de: archivo, turno: turno) } }
        }
        let otraVersion: (ArchivoMusica) -> Void = { [weak self] archivo in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.musicaPasaDeVersion(archivo, turno: turno) } }
        }
        let carpeta = carpeta, interesado = interesadoMusica, cabezal = mapa.aFinal(cabezal)
        colaPedidosMusica.async {
            let archivo = archivoParaPedir(clave, en: carpeta)
            // Antes de pedir: así la versión fijada llega a la principal antes que cualquier aviso del archivo.
            if archivo.version != clave.version { otraVersion(archivo) }
            PreparadorMusica.compartido.pedir(archivo, en: carpeta, para: interesado, cabezal: cabezal) { aviso($0, archivo) }
        }
    }

    /// Suelta el interés del editor: si nadie más quiere ese trabajo, se cancela y no gasta CPU. Apagar reintenta una falla.
    private func soltarMusica() {
        guard pedidoMusica != nil else { return }
        turnoMusica += 1
        pedidoMusica = nil
        recibida.archivo = nil
        avanceMusica = nil
        falloMusica = false
        let interesado = interesadoMusica
        colaPedidosMusica.async { PreparadorMusica.compartido.soltar(interesado) }
    }

    /// Un aviso del preparador para `archivo`, en la principal. Solo cuenta si es del pedido vigente y de ese archivo.
    private func llegoMusica(_ e: EventoMusica, de archivo: ArchivoMusica, turno: Int) {
        guard turno == turnoMusica, !cerrado else { return }
        switch e {
        case .avance(let p):
            avanceMusica = p
        case .adelanto(let url, let hasta):
            guard url.lastPathComponent == archivo.nombreAdelanto else { return }
            if let r = recibida.archivo, r.identidad == archivo, r.hasta == nil { return }   // ya está el completo
            recibida.archivo = ArchivoRecibido(identidad: archivo, url: url, hasta: hasta)
        case .completo(let url):
            guard url.lastPathComponent == archivo.nombre else { return }
            recibida.archivo = ArchivoRecibido(identidad: archivo, url: url, hasta: nil)
            avanceMusica = 1
        case .fallo(let frase):
            NSLog("\(Marca.nombre): no se preparó la música \(archivo.nombre) de \(carpeta.path): \(frase)")
            fallarMusica()
        }
        actualizarMusica()
    }

    /// Decisión 26: el archivo se pide con la versión del catálogo. La receta la fija sin paso de deshacer y avisa una vez por
    /// apertura.
    private func musicaPasaDeVersion(_ archivo: ArchivoMusica, turno: Int) {
        guard turno == turnoMusica, !cerrado, let p = pedidoMusica, p.estilo == archivo.estilo, p.semilla == archivo.semilla
        else { return }
        estado.fijarVersionMusica(archivo.version)
        pedidoMusica?.version = archivo.version
        recetaVista = estado.proyecto.audio.musica       // la receta nueva ya está pedida: `revisarMusica` no repite
        reflejar()
        if !versionMusicaAvisada {
            versionMusicaAvisada = true
            avisarEstiloMusica(AvisoEditor.musicaVersionNueva)
        }
    }

    /// La actividad de la voz, una vez por apertura (decisión 28; es estable por grabación), en `colaDeMedicion`.
    private func cargarActividadSiFalta() {
        guard recibida.actividad == nil, cargaActividad == nil, !cerrado else { return }
        let m = MedicionVoz()
        cargaActividad = m
        let carpeta = carpeta, eventos = eventos
        colaDeMedicion.async { [weak self] in
            let r = Result {
                try ActividadVoz.cargar(eventos: eventos, carpeta: carpeta, ajustes: .deSeer, cancelado: { m.cancelada })
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.terminoActividad(m, r) } }
        }
    }

    private func terminoActividad(_ m: MedicionVoz, _ r: Result<ActividadVoz, Error>) {
        guard cargaActividad === m, !m.cancelada else { return }       // cancelada al cerrar
        cargaActividad = nil
        switch r {
        case .success(let a):
            recibida.fijarActividad(a)
        case .failure(let error):
            NSLog("\(Marca.nombre): no pude leer la actividad de la voz de \(carpeta.path): \(detalleTecnico(error))")
            // Apagada no es una falla de la música: el próximo pedido la vuelve a cargar.
            if claveMusica() != nil { fallarMusica() }
        }
        actualizarMusica()
    }

    private func fallarMusica() {
        guard !falloMusica else { return }
        falloMusica = true
        avisar(.musicaNoPreparada)
    }

    /// `musicaDisponible` y `musica` con lo de ahora; solo escribe lo que cambió.
    private func actualizarMusica() {
        let receta = proyecto.audio.musica, d = mapa.duracionFinal
        let pista = recibida.pista(receta: receta, duracionFinal: d)
        if pista != musicaDisponible { musicaDisponible = pista }
        let preparando = claveMusica() != nil && !recibida.lista(receta: receta, duracionFinal: d)
        // Sin actividad, o con un largo que todavía no se pidió, no hay avance que mostrar.
        let avance = recibida.actividad != nil && pedidoMusica?.cuadros == cuadrosMusica(d) ? avanceMusica : nil
        let nuevo = estadoMusica(receta: receta, duracionFinal: d, preparando: preparando, avance: avance, fallo: falloMusica)
        if nuevo != musica { musica = nuevo }
    }

    /// Al cerrar y al descartar: la espera, la actividad y el interés del editor en el preparador.
    private func cerrarMusica() {
        esperaRebote?.cancel()
        esperaRebote = nil
        cargaActividad?.cancelar()
        cargaActividad = nil
        turnoMusica += 1
        pedidoMusica = nil
        let interesado = interesadoMusica, carpeta = carpeta
        // Por la misma cola que los pedidos: un pedido en camino no queda vivo después de la suelta. Si ya nadie pide nada en
        // la grabación, el preparador borra los adelantos y parciales que sobran (`soltar(_:cerrando:)`).
        colaPedidosMusica.async { PreparadorMusica.compartido.soltar(interesado, cerrando: carpeta) }
    }

    // MARK: Transporte

    /// Un paso de la lupa (±1, decisión 3), alrededor del cabezal. La lupa con el pellizco y la rueda llega en la tarea 9.
    func lupa(_ paso: Int) {
        vista.lupa(pow(VistaLinea.factor, Double(paso)), ancla: cabezal, duracion: eventos.duracion, fps: fps)
    }

    /// ← → (un cuadro) y ⇧← ⇧→ (un segundo): pausa, mueve el cabezal con `moverCabezal` y deja la vista siguiéndolo.
    /// false si la acción no es de las flechas.
    func avanzarCabezal(_ a: AccionTecla) -> Bool {
        switch a {
        case .cuadros, .segundos: break
        default: return false
        }
        reproductor?.pausar()
        // En cuadros y segundos del video final (decisión 1 de 1.2): cruza una unión de un paso, como se ve en la regla.
        guard let t = moverCabezal(cabezal, a, fps: fps, duracion: eventos.duracion, mapa: mapa) else { return false }
        recorrido = nil
        cabezal = t
        vista.mostrar(t, duracion: eventos.duracion, fps: fps)
        return true
    }

    func alternarIman() {
        iman.toggle()
        avisar(iman ? .imanActivado : .imanDesactivado)
    }

    /// Por qué Reproducir no está disponible; nil si lo está (decisión 15).
    var motivoSinReproducir: NoDisponibleEditor? {
        reglaSinReproducir(app?.grabando == true, mapa.duracionFinal)
    }

    /// Por qué Exportar no está disponible; nil si lo está. Mientras hay un limpiador en marcha con Limpiar voz encendido, o
    /// una medición con Emparejar volumen encendido, espera (decisión 18), también antes del primer avance; apagado, la
    /// exportación no lo usa. Lo mismo mientras prepara la música encendida. Solo lee propiedades observadas
    /// (`calculandoVozLimpia`, `midiendoVoz`, `musica`).
    /// La marca de tamaño real del deslizador de Tamaño para esta grabación y la proporción elegida; nil si no tiene.
    var marcaTamanoReal: TamanoReal? { tamanoReal(estilo: proyecto.estilo, eventos: eventos) }

    /// Las marcas del deslizador de un ajuste: solo el Tamaño de la grabación tiene una, la de tamaño real.
    func marcas(de ajuste: AjusteEstilo) -> [Double] {
        ajuste == .margen ? (marcaTamanoReal.map { [$0.tamano] } ?? []) : []
    }

    var motivoSinExportar: NoDisponibleEditor? {
        motivoSinExportarEditor(grabando: app?.grabando == true, otraEnCurso: app?.exportacion != nil, duracionFinal: mapa.duracionFinal,
                                preparandoAudio: (calculandoVozLimpia && proyecto.audio.limpiarVoz)
                                    || (midiendoVoz && proyecto.audio.emparejarVolumen) || preparandoMusica)
    }

    /// Qué muestra el botón Exportar de la barra de título: el avance si exporta esta grabación, "Mostrar en el Finder"
    /// si ya terminó, o el botón de siempre.
    var estadoExportar: EstadoExportarEditor {
        if let e = app?.exportacion, e.carpeta.path == carpeta.path || mismoArchivo(e.carpeta, carpeta) { return .exportando(e.progreso) }
        if let url = app?.videosExportados[carpeta.path] { return .listo(url) }
        return .libre
    }

    func cancelarExportacion() { app?.acciones.cancelarExportacion() }

    // MARK: Marcadores

    /// Los marcadores que se ven en la regla: los de la grabación menos los borrados.
    var marcadores: [Marcador] { marcadoresVisibles(eventos, proyecto) }

    /// Un paso de deshacer: el marcador se recuerda como borrado en el proyecto; el de la grabación no se toca.
    func borrarMarcador(_ id: Int) {
        cambiar { p in
            var b = p.marcadoresBorrados ?? []
            if !b.contains(id) { b.append(id) }
            p.marcadoresBorrados = b
        }
        avisar(.marcadorBorrado)
    }

    // MARK: Avisos

    /// El aviso de la fila de ajustes; se borra a los 2,6 s (uno nuevo reemplaza al anterior).
    func avisar(_ a: AvisoEditor) {
        aviso = texto(a)
        turnoAviso += 1
        let mio = turnoAviso
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.turnoAviso == mio else { return }
                self.aviso = nil
            }
        }
    }
}
