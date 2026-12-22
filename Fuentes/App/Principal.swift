import Foundation
import AppKit
import QuartzCore
import AVFoundation

@main
enum Principal {
    static func main() {
        let a = Array(CommandLine.arguments.dropFirst())
        // Muestras dibujadas (decisión 10): antes que todo, sin barra, atajo, migración, recuperación,
        // notificaciones ni permisos.
        if a.first == "--dibujar" { dibujar(Array(a.dropFirst())); return }
        if !(a.first?.hasPrefix("--") ?? false) { barra(); return }
        switch a.first {
        case "--parar":
            parar(Array(a.dropFirst()))
        case "--grabar":
            grabar(Array(a.dropFirst()))
        case "--preparar":
            preparar(Array(a.dropFirst()))
        case "--recuperar":
            recuperar(Array(a.dropFirst()))
        case "--dispositivos":
            dispositivos()
        case "--exportar":
            exportar(Array(a.dropFirst()))
        case "--cuadro":
            cuadro(Array(a.dropFirst()))
        case "--medir-captura":
            MainActor.assumeIsolated { MedirCaptura.correr(Array(a.dropFirst())) }
        case "--fotografiar":
            MainActor.assumeIsolated { Fotografo.correr(Array(a.dropFirst())) }
        default:
            usoYSalir()
        }
    }

    // MARK: Barra de menús

    static var modeloVivo: ModeloApp?
    static var panelVivo: VentanaPanel?
    static var iconoVivo: IconoBarra?
    static var exportacionesVivas: Exportaciones?
    static var sesionViva: Sesion?
    static var delegadoVivo: DelegadoApp?
    static var bienvenidaViva: VentanaBienvenida?
    static var ajustesVivos: VentanaAjustes?
    static var grabacionesVivas: VentanaGrabaciones?
    static var editoresVivos: Editores?
    static var papeleraDeFondosViva: PapeleraFondos?
    static var buscadorVersionesVivo: BuscadorVersiones?
    /// La cola serial donde se buscan las copias de `Fondos` en los proyectos de las grabaciones; vive lo que la app.
    static let colaDePapeleraDeFondos = DispatchQueue(label: "local.grabadora-pantalla.papelera-fondos", qos: .utility)

    /// Sin opciones "--" la app vive en la barra de menús, con su panel. Antes recupera en silencio las grabaciones cortadas.
    static func barra() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Notificaciones.instalarDelegado()
        prepararCarpeta()
        MainActor.assumeIsolated {
            RegistroActividad.empezar()
            let modelo = ModeloApp(preferencias: Preferencias.cargar(de: .standard), guardarEn: .standard)
            let panel = VentanaPanel(modelo: modelo)
            let sesion = Sesion(modelo: modelo)
            let exportaciones = Exportaciones(modelo: modelo)
            let ajustes = VentanaAjustes(modelo: modelo, cambiarAtajo: { sesion.cambiarAtajo(a: $0) },
                                   cambiarAtajoPausa: { sesion.cambiarAtajoPausa(a: $0) },
                                   cambiarAtajoMarcador: { sesion.cambiarAtajoMarcador(a: $0) })
            let grabaciones = VentanaGrabaciones(modelo: modelo, ajustes: ajustes)
            let editores = Editores(modelo: modelo, exportaciones: exportaciones, ajustes: ajustes)
            let icono = IconoBarra(modelo: modelo) { marco in
                if modelo.panelAbierto { panel.cerrar() } else { panel.mostrar(bajo: marco) }
            }
            // Lo que abre otra pieza (selector, Ajustes, la cuenta regresiva, el Finder) cierra el panel primero.
            modelo.acciones = AccionesPanel(
                grabar: { panel.cerrar(); sesion.pedirGrabar() },
                parar: { panel.cerrar(); sesion.pedirParar() },
                descartar: { panel.cerrar(); sesion.pedirDescartar() },
                alternarPausa: { sesion.alternarPausa() },
                elegirVentana: { panel.cerrar(); sesion.elegirVentanaDesdePanel() },
                elegirZona: { panel.cerrar(); sesion.elegirZonaDesdePanel() },
                verZona: { panel.cerrar(); sesion.verZona() },
                abrirAjustes: { panel.cerrar(); ajustes.mostrar() },
                abrirGrabaciones: { panel.cerrar(); grabaciones.mostrar() },
                salir: { NSApp.terminate(nil) },
                abrirAjustesEnAtajo: { panel.cerrar(); ajustes.mostrar(enAtajo: true) },
                // Primero el panel de guardar: el de la barra está en nivel .statusBar, así que se cierra del todo antes
                // para no taparlo. Si su editor está abierto, `exportar` primero escribe lo pendiente (decisión 25).
                exportar: { carpeta in panel.cerrar { exportaciones.exportarPreguntando(carpeta) } },
                abrirEditor: { panel.cerrar(); editores.abrir($0) },
                mostrarEnFinder: { panel.cerrar(); NSWorkspace.shared.activateFileViewerSelecting([$0]) },
                // El panel está en nivel .statusBar: se cierra del todo antes de abrir el cuadro, o quedaría encima.
                mandarALaPapelera: { carpeta in panel.cerrar { exportaciones.mandarALaPapelera(carpeta) } },
                abrir: { panel.cerrar(); NSWorkspace.shared.open($0) },
                cancelarExportacion: { exportaciones.cancelar() },
                abrirAjustesDePantalla: { panel.cerrar(); NSWorkspace.shared.open(EnlacesAjustes.pantalla) },
                volverAAbrir: { Permisos.volverAAbrir() },
                abrirPanel: { if !modelo.panelAbierto, let marco = icono.marco { panel.mostrar(bajo: marco) } },
                abrirAjustesDelSistema: { url in panel.cerrar(); NSWorkspace.shared.open(url) })
            exportaciones.guardarPendiente = { editores.guardarAhora($0) }
            exportaciones.recordarVideoEnEditor = { paquete, video in editores.recordarVideo(video, en: paquete) }
            exportaciones.cerrarEditorSinGuardar = { editores.cerrarSinGuardar($0) }
            // Al empezar a grabar la exportación se pausa; al terminar de parar, sigue.
            sesion.alEmpezarAGrabar = { exportaciones.pausar(); bienvenidaViva?.cerrar(alInstante: true) }
            sesion.alTerminarDeParar = { exportaciones.reanudar() }
            sesion.cerrarPanelAntes = { alTerminar in panel.cerrar(alTerminar: alTerminar) }
            sesion.marcoDelIcono = { icono.marco }
            // Al salir de la app, cada editor abierto escribe lo pendiente; al empezar a grabar, pausan la reproducción.
            sesion.guardarEditores = { for c in editores.carpetasAbiertas { editores.guardarAhora(c) } }
            modelo.alCambiarGrabando = { editores.alCambiarGrabando($0) }
            armarPapeleraDeFondos(editores: editores)
            let delegado = DelegadoApp(sesion, editores: editores, cerrarPanel: { panel.cerrar() })
            modeloVivo = modelo
            panelVivo = panel
            iconoVivo = icono
            exportacionesVivas = exportaciones
            sesionViva = sesion
            ajustesVivos = ajustes
            grabacionesVivas = grabaciones
            editoresVivos = editores
            delegadoVivo = delegado
            app.delegate = delegado
        }
        if let modelo = modeloVivo {
            recuperarPendientes(modelo)
            // El aviso de versión nueva: aquí, cuando el modelo ya existe (antes de `modeloVivo` no arrancaba nunca).
            MainActor.assumeIsolated {
                let buscador = BuscadorVersiones(modelo: modelo)
                buscador.empezar()
                buscadorVersionesVivo = buscador
            }
        }
        // La bienvenida va primero. Primer uso: el panel se abre solo hasta tocar "Entendido", cuando la bienvenida ya se cerró.
        // La barra tarda un momento en dar el lugar del ícono.
        MainActor.assumeIsolated {
            let bienvenida = VentanaBienvenida()
            bienvenidaViva = bienvenida
            // Si una grabación está en curso al cerrarse, el panel de primer uso no se abre: queda para la próxima apertura.
            bienvenida.mostrar { if modeloVivo?.grabando != true { abrirPanelDePrimerUso(intentos: 20) } }
        }
        app.run()
    }

    /// Decisión 19: cuando una imagen sale de "Últimas usadas", su copia en `Fondos` va a la Papelera si ya nadie la usa.
    /// Los cierres devuelven nombres de archivo (no rutas): así los compara `PapeleraFondos.revisar`. Ante la duda, la copia se queda.
    @MainActor static func armarPapeleraDeFondos(editores: Editores) {
        let papelera = PapeleraFondos(
            carpetaFondos: Soporte.carpeta().appendingPathComponent("Fondos", isDirectory: true),
            usosEnMemoria: {
                var nombres = Set<String>()
                for g in EstilosGuardados.compartidos.estilos {
                    if let ruta = g.estilo.fondo.rutaDeImagen { nombres.insert(URL(fileURLWithPath: ruta).lastPathComponent) }
                }
                for ruta in MainActor.assumeIsolated({ editores.rutasDeImagen }) {
                    nombres.insert(URL(fileURLWithPath: ruta).lastPathComponent)
                }
                return nombres
            },
            enLaLista: { Set(BibliotecaFondos.compartida.recientes.map { URL(fileURLWithPath: $0.ruta).lastPathComponent }) },
            mandar: { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) })
        papeleraDeFondosViva = papelera
        BibliotecaFondos.compartida.alSalirDeLaLista = { salieron in
            // La biblioteca avisa en el hilo principal.
            let candidatas = papelera.candidatas(salieron)
            guard !candidatas.isEmpty else { return }
            // La carpeta elegida va siempre (si no existe, no se manda nada); la de por defecto, solo si existe.
            var raices: [URL] = []
            if let elegida = Grabaciones.elegida { raices.append(elegida) }
            let porDefecto = Grabaciones.porDefecto
            if FileManager.default.fileExists(atPath: porDefecto.path),
               porDefecto.standardizedFileURL.path != Grabaciones.elegida?.standardizedFileURL.path {
                raices.append(porDefecto)
            }
            let nombres = Set(candidatas.map(\.lastPathComponent))
            colaDePapeleraDeFondos.async {
                // También los .seer abiertos fuera de la carpeta de Seer; si alguno no se ubica, no se manda nada.
                let usadas = copiasUsadasEnGrabaciones(nombres, raices: raices, fuera: ProyectosFuera.compartidos.paquetes())
                DispatchQueue.main.async {
                    // Sin capturar `papelera` (no es Sendable): se toma de la estática, ya en el hilo principal.
                    let mandadas = MainActor.assumeIsolated { papeleraDeFondosViva?.revisar(candidatas, usadasEnGrabaciones: usadas) } ?? []
                    for url in mandadas { NSLog("\(Marca.nombre): mandé a la Papelera la copia sin uso \(url.lastPathComponent)") }
                }
            }
        }
    }

    /// Abre el panel cuando el ícono ya tiene su lugar en la barra; reintenta cada 0,3 s hasta `intentos` veces.
    @MainActor static func abrirPanelDePrimerUso(intentos: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            MainActor.assumeIsolated {
                guard let modelo = modeloVivo, !modelo.preferencias.primerUsoVisto, !modelo.panelAbierto else { return }
                if let marco = iconoVivo?.marco, marco.minY > 0 { modelo.acciones.abrirPanel() }
                else if intentos > 0 { abrirPanelDePrimerUso(intentos: intentos - 1) }
            }
        }
    }

    /// `--dibujar <carpeta>`: escribe las muestras PNG y termina.
    static func dibujar(_ a: [String]) {
        guard a.count == 1 else { usoInvalido("--dibujar necesita exactamente una carpeta.") }
        let carpeta = URL(fileURLWithPath: (a[0] as NSString).expandingTildeInPath)
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        do {
            let escritos = try MainActor.assumeIsolated { try Muestras.dibujar(en: carpeta) }
            for u in escritos { print("Dibujé \(u.path)") }
            exit(0)
        } catch { fallar("No pude dibujar las muestras: \(error.localizedDescription)") }
    }

    /// Fija la carpeta de grabaciones. Sin carpeta elegida, trae la de la versión anterior (Películas/Grabadora).
    static func prepararCarpeta() {
        let prefs = Preferencias.cargar(de: .standard)
        Grabaciones.elegida = prefs.carpeta.map { URL(fileURLWithPath: $0) }
        guard Grabaciones.elegida == nil else { return }
        let vieja = Grabaciones.porDefecto.deletingLastPathComponent().appendingPathComponent("Grabadora")
        switch Grabaciones.migrar(desde: vieja, a: Grabaciones.porDefecto) {
        case .ambas:
            NSLog("\(Marca.nombre): existen \(vieja.path) y \(Grabaciones.porDefecto.path); no se movió nada.")
        case .fallo(let detalle):
            // Las grabaciones viejas siguen visibles; no se guarda en preferencias, así que se reintenta al próximo arranque.
            NSLog("\(Marca.nombre): no pude mover \(vieja.path) a \(Grabaciones.porDefecto.path): \(detalle). Se usa la carpeta vieja.")
            Grabaciones.elegida = vieja
        case .nada, .movida:
            break
        }
    }

    /// `recuperar` bloquea su hilo: va en una cola global. Las fallas solo van al registro.
    /// Con rescates, una sola tarjeta (la de la grabación más reciente) y, si el panel está cerrado y no se graba,
    /// la notificación (solo si están permitidas).
    static func recuperarPendientes(_ modelo: ModeloApp) {
        // El estilo se calcula antes de pasar a la cola: `EstilosGuardados` solo se usa en el hilo principal.
        let estilo = EstilosGuardados.compartidos.estiloParaGrabacionNueva(espejo: Preferencias.cargar(de: .standard).camaraEspejo)
        DispatchQueue.global(qos: .utility).async {
            var recuperadas = Set<String>()
            for carpeta in Grabaciones.pendientesDeRecuperar(en: Grabaciones.raiz) {
                do { try Grabaciones.recuperar(carpeta, estilo: estilo); recuperadas.insert(carpeta.path) }
                catch { NSLog("No pude recuperar \(carpeta.path): \(error.localizedDescription)") }
            }
            guard !recuperadas.isEmpty,
                  // Las rescatadas son de la carpeta de Seer: no hace falta mirar las de afuera.
                  let g = Grabaciones.listar(en: Grabaciones.raiz, fuera: [], maximo: .max).first(where: { recuperadas.contains($0.carpeta.path) })
            else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    modelo.tarjetas.mostrar(.rescatada(ResumenGrabacion(grabacion: g)), carpeta: g.carpeta, panelAbierto: modelo.panelAbierto)
                    if !modelo.panelAbierto && !modelo.grabando {
                        Notificaciones.notificar(.rescatada(duracion: g.duracion), mostrar: g.carpeta)
                    }
                }
            }
        }
    }

    static func usoInvalido(_ mensaje: String) -> Never {
        FileHandle.standardError.write(Data((mensaje + "\n").utf8))
        usoYSalir(codigo: 2)
    }

    static func usoYSalir(codigo: Int32 = 64) -> Never {
        print("""
        Uso: \(Marca.nombre) <opción>
          --grabar <proyecto.seer> [--segundos N | --hasta-parar] [--sin-camara] [--audio ninguno|sistema|<bundle,bundle>]
                             [--microfono ninguno|predeterminado|<id>] [--zona x,y,ancho,alto] [--fps 30|60]
                             [--cambiar-microfono-a <id> --a-los <segundos>]
                                         graba pantalla (sin cursor), mouse y cámara (N por defecto 10);
                                         --hasta-parar graba hasta que llegue --parar; no va con --segundos;
                                         la zona va en puntos globales de macOS (origen abajo a la izquierda);
                                         lánzalo con: open -n -W -a /Applications/Seer.app --args --grabar …;
                                         con --cambiar-microfono-a cambia de micrófono sin parar a los N segundos
                                         (prueba de la tarea 12; el registro anota formatos y huecos del audio)
          --parar                        detiene la grabación en curso (llámalo con /Applications/Seer.app/Contents/MacOS/Seer --parar)
          --recuperar <carpeta>          reconstruye eventos.json y proyecto.json desde eventos.diario
          --dispositivos                 lista cámaras, micrófonos y apps abiertas con su id
          --preparar <carpeta>           escribe proyecto.json inicial de una grabación
          --exportar <proyecto.seer> [--salida <mp4>] [--hevc] [--fps 30|60] [--4k | --original]
                                         exporta a video; sin --salida va a la carpeta de videos exportados;
                                         --original es la opción "Original" de la hoja de Exportar
          --cuadro <carpeta> <segundo> <png>
                                         guarda un cuadro compuesto como imagen
          --dibujar <carpeta>            dibuja muestras PNG del panel y del ícono con datos de ejemplo
          --medir-captura <carpeta> [ancho alto] [pagina]
                                         captura una ventana de prueba propia y guarda cómo llegan sus píxeles;
                                         lánzalo con: open -n -W -a /Applications/Seer.app --args --medir-captura …
          --fotografiar <carpeta> [<proyecto.seer> [--puntero]]
                                         abre la interfaz con datos de ejemplo en una ventana propia y guarda su foto,
                                         con los píxeles de esta pantalla; con un proyecto, también su editor de verdad
                                         (pásale una copia: el editor guarda lo que cambia); con --puntero solo prueba el
                                         puntero en los bordes de los bloques de zoom, y para eso toma el Mac unos
                                         segundos si lleva un rato sin uso; se lanza igual que --medir-captura
        """)
        exit(codigo)
    }

    static func fallar(_ mensaje: String) -> Never {
        FileHandle.standardError.write(Data((mensaje + "\n").utf8))
        exit(1)
    }

    static func decimal(_ x: Double, _ d: Int = 1) -> String {
        String(format: "%.\(d)f", locale: Locale(identifier: "es"), x)
    }

    static func preparar(_ a: [String]) {
        guard a.count == 1 else { usoYSalir() }
        let carpeta = URL(fileURLWithPath: a[0])
        let destino = carpeta.appendingPathComponent("proyecto.json")
        if FileManager.default.fileExists(atPath: destino.path) {
            print("Ya existe \(destino.path); no lo toqué.")
            return
        }
        do {
            let eventos = try Eventos.cargar(carpeta.appendingPathComponent("eventos.json"))
            try Proyecto.inicial(eventos: eventos).guardar(destino)
            print("Escribí \(destino.path)")
        } catch { fallar("No pude preparar el proyecto: \(error)") }
    }

    static func exportar(_ a: [String]) {
        var posicionales: [String] = []
        var salida: String?
        var hevc = false, cuatroK = false, original = false
        var fps: Int?
        var i = 0
        while i < a.count {
            switch a[i] {
            case "--hevc": hevc = true
            case "--4k": cuatroK = true
            case "--original": original = true
            case "--salida", "--fps":
                guard i + 1 < a.count else { usoYSalir() }
                if a[i] == "--salida" { salida = a[i + 1] }
                else {
                    guard let f = Int(a[i + 1]), f == 30 || f == 60 else { usoYSalir() }
                    fps = f
                }
                i += 1
            default:
                if a[i].hasPrefix("--") { usoYSalir() }
                posicionales.append(a[i])
            }
            i += 1
        }
        guard posicionales.count == 1 else { usoYSalir() }
        let carpeta = URL(fileURLWithPath: posicionales[0])
        guard Grabaciones.esProyecto(carpeta) else { fallar("No encuentro el proyecto: \(posicionales[0])") }
        do {
            let exportador = try Exportador(carpeta: carpeta)
            var ajustes = exportador.proyecto.salida
            if hevc { ajustes.codec = .hevc }
            if let f = fps { ajustes.fps = f }
            if cuatroK { ajustes.ancho = 3840; ajustes.alto = 2160 }
            // Lo mismo que "Original" en la hoja de Exportar: el tamaño de la grabación, o el doble si es de una pantalla sin Retina.
            if original { ajustes = salidaOriginal(ajustes, estilo: exportador.proyecto.estilo, eventos: exportador.eventos) }
            var ultimo = 0
            func avance(_ p: Double) {
                let pct = Int(p * 100) / 5 * 5
                if pct > ultimo { ultimo = pct; print("Exportando… \(pct) %") }
            }
            let r: ResultadoExportacion
            if let salida { r = try exportador.exportar(a: URL(fileURLWithPath: salida), ajustes: ajustes, progreso: avance) }
            else {
                // Sin --salida: la carpeta de videos exportados, con el nombre del proyecto o el primero libre. Sin panel
                // que pregunte, nunca reemplaza nada, tampoco el video anterior de este proyecto.
                let preferencias = Preferencias.cargar(de: .standard)
                let carpetaVideos = Exportados.carpeta(elegida: preferencias.carpetaExportados,
                                                       raiz: preferencias.carpeta.map { URL(fileURLWithPath: $0) } ?? Grabaciones.porDefecto)
                try FileManager.default.createDirectory(at: carpetaVideos, withIntermediateDirectories: true)
                let video = VideoDelProyecto(nombre: UbicacionPaquete(carpeta).nombre, carpeta: carpetaVideos)
                r = try exportador.exportar(como: video, ajustes: ajustes, progreso: avance)
            }
            for aviso in r.avisos { print("Aviso: \(textoRegistro(aviso))") }
            // El video ya está hecho: si no se puede recordar, es un aviso y no una falla de la exportación.
            if salida == nil {
                do { try Exportados.recordar(r.destino, en: carpeta) }
                catch { print("Aviso: no pude anotar el video en el proyecto (\(error.localizedDescription)).") }
            }
            print(r.destino.path)
            print("Listo: \(decimal(r.duracionVideo)) s de video en \(decimal(r.segundosExportando)) s (\(decimal(r.velocidad)) veces más rápido que el video)")
            print("Leí \(r.cuadrosLeidos) cuadros de la pantalla")
        } catch { fallar("No pude exportar: \(error)") }
    }

    static func cuadro(_ a: [String]) {
        guard a.count == 3, let t = Double(a[1]) else { usoYSalir() }
        do {
            try Exportador(carpeta: URL(fileURLWithPath: a[0])).guardarCuadro(en: t, a: URL(fileURLWithPath: a[2]))
            print("Guardé \(a[2])")
        } catch { fallar("No pude sacar el cuadro: \(error)") }
    }

    static func recuperar(_ a: [String]) {
        guard a.count == 1 else { usoInvalido("--recuperar necesita exactamente una carpeta.") }
        let carpeta = URL(fileURLWithPath: (a[0] as NSString).expandingTildeInPath)
        do {
            try Grabaciones.recuperar(carpeta, estilo: .porDefecto)
            print("Recuperada: \(carpeta.path)")
            exit(0)
        } catch { fallar(error.localizedDescription) }
    }

    /// No pide permisos: solo enumera dispositivos y apps.
    static func dispositivos() {
        func lista(_ titulo: String, _ ds: [AVCaptureDevice]) {
            print(titulo)
            if ds.isEmpty { print("  (ninguna)") }
            for d in ds { print("  \(d.uniqueID)  \(d.localizedName)") }
        }
        lista("Cámaras:", AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
            mediaType: .video, position: .unspecified).devices)
        lista("Micrófonos:", AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified).devices)
        print("Apps abiertas:")
        let apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app in app.bundleIdentifier.map { (app.localizedName ?? $0, $0) } }
            .sorted { $0.0.localizedCaseInsensitiveCompare($1.0) == .orderedAscending }
        for (nombre, id) in apps { print("  \(nombre)  \(id)") }
        exit(0)
    }

    // MARK: Grabación

    /// Escribe en `grabacion.log` (y en la salida estándar). Con `open -W` la salida no se ve,
    /// así que el registro es la fuente de verdad. Se llama desde el hilo principal.
    static func anotar(_ carpeta: URL, _ texto: String) {
        print(texto)
        let linea = Data((texto + "\n").utf8)
        let ruta = carpeta.appendingPathComponent("grabacion.log")
        if let f = try? FileHandle(forWritingTo: ruta) {
            f.seekToEndOfFile(); f.write(linea); try? f.close()
        } else { try? linea.write(to: ruta) }
    }

    /// Pide al canal de la grabación en curso que pare, espera a que se guarde y sale con el código de la decisión 5.
    static func parar(_ a: [String]) {
        guard a.isEmpty else { usoInvalido("--parar no lleva más opciones.") }
        let salida = pararGrabacion(nombre: CanalParar.nombre, tope: 120,
                                    ejecutable: Bundle.main.executablePath ?? CommandLine.arguments[0])
        if salida.aError { FileHandle.standardError.write(Data((salida.mensaje + "\n").utf8)) }
        else { print(salida.mensaje) }
        exit(salida.codigo)
    }

    static func grabar(_ a: [String]) {
        var posicionales: [String] = []
        var segundos = 10.0
        var segundosDados = false
        var hastaParar = false
        var conCamara = true
        var audio = AudioApps.ninguno
        var microfono = Dispositivo.ninguno
        var zona: CGRect?
        var fps = 60
        var cambiarMicrofonoA: String?
        var cambiarALos: Double?
        var i = 0
        func valor(_ bandera: String) -> String {
            guard i + 1 < a.count else { usoInvalido("Falta el valor de \(bandera).") }
            i += 1
            return a[i]
        }
        while i < a.count {
            switch a[i] {
            case "--sin-camara": conCamara = false
            case "--segundos":
                guard let n = Double(valor("--segundos")), n > 0, n.isFinite else { usoInvalido("--segundos necesita un número mayor que 0.") }
                segundos = n
                segundosDados = true
            case "--hasta-parar": hastaParar = true
            case "--audio":
                let v = valor("--audio")
                switch v {
                case "ninguno": audio = .ninguno
                case "sistema": audio = .sistema
                default:
                    let ids = v.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                    guard !ids.isEmpty else { usoInvalido("--audio necesita ninguno, sistema o bundle ids separados por coma.") }
                    audio = .apps(ids)
                }
            case "--microfono":
                let v = valor("--microfono")
                switch v {
                case "": usoInvalido("--microfono necesita ninguno, predeterminado o un id.")
                case "ninguno": microfono = .ninguno
                case "predeterminado": microfono = .predeterminado
                default: microfono = .id(v)
                }
            case "--zona":
                let n = valor("--zona").split(separator: ",", omittingEmptySubsequences: false).map { Double($0.trimmingCharacters(in: .whitespaces)) }
                guard n.count == 4, let x = n[0], let y = n[1], let w = n[2], let h = n[3],
                      [x, y, w, h].allSatisfy({ $0.isFinite }), w > 0, h > 0
                else { usoInvalido("--zona necesita x,y,ancho,alto con números (ancho y alto mayores que 0).") }
                zona = CGRect(x: x, y: y, width: w, height: h)
            case "--fps":
                guard let f = Int(valor("--fps")), f == 30 || f == 60 else { usoInvalido("--fps solo acepta 30 o 60.") }
                fps = f
            case "--cambiar-microfono-a":
                let v = valor("--cambiar-microfono-a")
                guard !v.isEmpty else { usoInvalido("--cambiar-microfono-a necesita el id de un micrófono.") }
                cambiarMicrofonoA = v
            case "--a-los":
                guard let n = Double(valor("--a-los")), n > 0, n.isFinite else { usoInvalido("--a-los necesita un número de segundos mayor que 0.") }
                cambiarALos = n
            default:
                if a[i].hasPrefix("--") { usoInvalido("Opción desconocida: \(a[i]).") }
                posicionales.append(a[i])
            }
            i += 1
        }
        guard posicionales.count == 1 else { usoInvalido("--grabar necesita exactamente un proyecto.") }
        guard (cambiarMicrofonoA == nil) == (cambiarALos == nil) else {
            usoInvalido("--cambiar-microfono-a y --a-los van juntos.")
        }
        if hastaParar && segundosDados { usoInvalido("--hasta-parar y --segundos no van juntos.") }
        if let n = cambiarALos, !hastaParar, n >= segundos { usoInvalido("--a-los debe ser menor que --segundos (\(decimal(segundos, 0)) s).") }
        var fuente = FuenteCaptura.pantalla(CGMainDisplayID())
        if let z = zona {
            let centro = CGPoint(x: z.midX, y: z.midY)
            guard let id = NSScreen.screens.first(where: { $0.frame.contains(centro) })?
                .deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            else { fallar("La zona no está en ninguna pantalla.") }
            fuente = .zona(z, pantalla: CGDirectDisplayID(id.uint32Value))
        }
        let carpeta = Grabaciones.conExtension(URL(fileURLWithPath: (posicionales[0] as NSString).expandingTildeInPath))
        do { try FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true) }
        catch { fallar("No pude crear \(carpeta.path): \(error)") }
        if FileManager.default.fileExists(atPath: carpeta.appendingPathComponent("pantalla.mov").path) {
            anotar(carpeta, "Ya hay una grabación en \(carpeta.path) (pantalla.mov); no la sobrescribo. Usa otra carpeta.")
            exit(1)
        }

        // Todo este estado se toca solo desde la cola principal.
        var empezo = false, parando = false, pedidoAntes = false, avisosMostrados = 0
        var alParar: () -> Void = {}

        // El canal de --parar se abre antes de tomar el candado y vive hasta salir. Su cola es la principal:
        // no atiende nada hasta que arranca el bucle, y para entonces `alParar` ya apunta a `detener`.
        let canal = CanalParar(nombre: CanalParar.nombre, cola: .main) {
            let fase: FaseSesion = !empezo ? .empezando : (parando ? .parando : .grabando)
            let (accion, estado) = accionParar(fase: fase)
            if accion != .nada { DispatchQueue.main.async { alParar() } }
            return RespuestaParar(estado: estado, carpeta: carpeta.path)
        }
        if canal == nil {
            if hastaParar { anotar(carpeta, "Ya hay otra grabación en curso."); exit(1) }
            anotar(carpeta, "Ya hay otra grabación en curso: --parar no podrá detener esta.")
        }

        // Los monitores globales de eventos necesitan el bucle principal de una aplicación.
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        // El bloqueo cubre toda la grabación y el guardado: nadie más puede recuperar esta carpeta mientras tanto.
        var bloqueo: BloqueoGrabacion?
        do { bloqueo = try Grabaciones.bloquear(carpeta) }
        catch { anotar(carpeta, "\(error.localizedDescription)"); exit(1) }

        let captura = Captura(carpeta: carpeta, opciones: OpcionesCaptura(
            fuente: fuente, audio: audio, microfono: microfono,
            camara: conCamara ? .predeterminado : .ninguno, fps: fps,
            ocultarIconos: Preferencias.cargar(de: .standard).ocultarIconosEscritorio))

        func detener(_ motivo: String) {
            guard !parando else { return }
            guard empezo else { pedidoAntes = true; return }
            parando = true
            let horaDeParada = CACurrentMediaTime()   // al pedir parar, antes de detener nada
            anotar(carpeta, "Parando (\(motivo))…")
            let yaMostrados = avisosMostrados
            Task {
                let r = await captura.parar(horaDeParada: horaDeParada)
                var avisos = Array(r.avisos.dropFirst(yaMostrados))
                var guardado = false
                var eventosFinales = r.eventos
                if let eventos = r.eventos {
                    do {
                        // Quita las pistas sin archivo, escribe eventos.json y proyecto.json y recién después borra el diario.
                        try Grabaciones.guardar(eventos, en: carpeta, estilo: .porDefecto)
                        eventosFinales = try? Eventos.cargar(carpeta.appendingPathComponent("eventos.json"))
                        guardado = true
                    } catch { avisos.append(.tecnico("No pude guardar eventos.json o proyecto.json (el diario se conserva): \(error.localizedDescription)")) }
                }
                DispatchQueue.main.sync { bloqueo?.soltar(); bloqueo = nil }
                DispatchQueue.main.async {
                    for aviso in avisos { anotar(carpeta, "Aviso: \(textoRegistro(aviso))") }
                    if let eventos = eventosFinales ?? r.eventos, guardado {
                        let efectivos = eventos.duracion > 0 ? Double(r.cuadros) / eventos.duracion : 0
                        let presionados = eventos.clics.filter { $0.baja }.count
                        anotar(carpeta, "Resumen: cuadros \(r.cuadros) (descartados \(r.descartados)), duración \(decimal(eventos.duracion, 2)) s, "
                            + "\(decimal(efectivos, 1)) cuadros por segundo efectivos, muestras de mouse \(eventos.muestras.count), "
                            + "clics \(presionados), cámara \(eventos.camaraInicio != nil ? "sí" : "no")")
                        anotar(carpeta, "Listo: \(carpeta.path)")
                        exit(0)
                    }
                    anotar(carpeta, "Error al terminar la grabación: no quedaron eventos guardados.")
                    exit(1)
                }
            }
        }

        alParar = { detener("--parar") }

        captura.alCaerse = { causa in
            anotar(carpeta, textoRegistro(causa))
            detener("flujo caído")
        }

        var fuentes: [DispatchSourceSignal] = []
        for senal in [SIGINT, SIGTERM] {
            signal(senal, SIG_IGN)
            let f = DispatchSource.makeSignalSource(signal: senal, queue: .main)
            f.setEventHandler { detener(senal == SIGINT ? "SIGINT" : "SIGTERM") }
            f.resume()
            fuentes.append(f)
        }

        DispatchQueue.main.async {
            let duracionTexto = hastaParar ? "hasta --parar" : "\(decimal(segundos, 0)) s"
            anotar(carpeta, "Grabando \(duracionTexto) en \(carpeta.path) (cámara: \(conCamara ? "pedida" : "no"), audio: \(audio), micrófono: \(microfono), \(fps) fps)")
            Task {
                do {
                    try await captura.empezar()
                    DispatchQueue.main.async {
                        empezo = true
                        for aviso in captura.avisos { anotar(carpeta, "Aviso: \(textoRegistro(aviso))") }
                        avisosMostrados = captura.avisos.count
                        if pedidoAntes { detener("pedido antes de empezar"); return }
                        if let id = cambiarMicrofonoA, let n = cambiarALos {
                            DispatchQueue.main.asyncAfter(deadline: .now() + n) {
                                guard !parando else { return }
                                Task {
                                    do {
                                        try await captura.cambiarMicrofono(a: id)
                                        DispatchQueue.main.async { anotar(carpeta, "Cambié el micrófono a \(id) a los \(decimal(n, 1)) s.") }
                                    } catch {
                                        DispatchQueue.main.async { anotar(carpeta, "No pude cambiar el micrófono a \(id): \(error.localizedDescription)") }
                                    }
                                }
                            }
                        }
                        if hastaParar {
                            // Como el menú: cada 10 s, fuera del hilo principal; con poco espacio una línea, con muy poco se para.
                            var avisoDisco = false
                            func vigilar() {
                                DispatchQueue.global(qos: .utility).async {
                                    let libres = Captura.bytesLibres(en: carpeta)
                                    DispatchQueue.main.async {
                                        guard !parando else { return }
                                        if let libres {
                                            switch vigilarDisco(bytesLibres: libres) {
                                            case .bien: break
                                            case .poco:
                                                if !avisoDisco { avisoDisco = true; anotar(carpeta, "Aviso: queda poco espacio en el disco.") }
                                            case .parar: detener("poco disco"); return
                                            }
                                        }
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { vigilar() }
                                    }
                                }
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { vigilar() }
                        } else {
                            DispatchQueue.main.asyncAfter(deadline: .now() + segundos) { detener("tiempo cumplido") }
                        }
                    }
                } catch {
                    DispatchQueue.main.async {
                        anotar(carpeta, "No pude empezar: \(error.localizedDescription)")
                        bloqueo?.soltar(); bloqueo = nil
                        exit(1)
                    }
                }
            }
        }
        withExtendedLifetime((fuentes, canal)) { app.run() }
    }
}
