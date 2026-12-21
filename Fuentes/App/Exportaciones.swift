import Foundation
import AppKit
import UniformTypeIdentifiers

extension ModeloApp {
    /// Por qué "Exportar" no está disponible; nil si lo está.
    func motivoSinExportar() -> NoDisponible? {
        motivoSinAccion(.exportar, en: .noGuardada(detalle: ""), grabando: grabando, exportando: exportacion != nil)
    }

    /// Por qué no se puede mandar esa grabación a la Papelera; nil si se puede.
    func motivoSinPapelera(_ carpeta: URL) -> NoDisponible? {
        Seer.motivoSinPapelera(carpeta, grabando: grabando, exportando: exportacion?.carpeta, guardandose: guardandose)
    }
}

/// Corre `trabajo` en el hilo principal desde un turno del bucle (`RunLoop`), nunca desde un bloque de la cola principal.
/// Un `runModal()` dentro de un bloque de `DispatchQueue.main` o de un `Task` del hilo principal (que va por esa misma
/// cola) la deja tomada mientras el panel está abierto: la cola es serial y no vuelve a vaciarse hasta que el bloque
/// termina. Así se congelan el avance de una exportación, el guardado diferido y los `Task` del hilo principal, y un
/// `DispatchQueue.main.async` programado desde el panel no corre hasta cerrarlo. Abierto desde el bucle, el modal sí
/// deja correr la cola: `.modalPanel` es uno de los modos comunes, donde el bucle la atiende. `modos`: `.default` para
/// abrir un panel (espera a que termine un menú o un arrastre); con `.modalPanel`, también con un panel abierto.
@MainActor
func enUnTurnoDelBucle(_ modos: [RunLoop.Mode] = [.default], _ trabajo: @escaping @MainActor () -> Void) {
    RunLoop.main.perform(inModes: modos) { MainActor.assumeIsolated { trabajo() } }
    CFRunLoopWakeUp(CFRunLoopGetMain())
}

/// Exportar y mandar a la Papelera. El avance y el resultado van a las tarjetas del panel y a
/// `modelo.exportacion`; solo la Papelera abre un cuadro. Todo en el hilo principal.
@MainActor
final class Exportaciones {
    private let modelo: ModeloApp
    private var control: ControlExportacion?
    private var estimador = EstimadorRestante(inicio: 0)
    private var nombre = ""
    private let colaExportar = DispatchQueue(label: "grabadora.exportar", qos: .userInitiated, autoreleaseFrequency: .workItem)

    /// Escribe lo pendiente del editor de esa carpeta, si está abierto. Lo pone Principal (decisión 25).
    var guardarPendiente: (URL) -> Void = { _ in }
    /// Pasa el video recién exportado al editor abierto de ese paquete, que lo guarda con su proyecto. Devuelve false si no
    /// hay editor abierto. Lo pone Principal.
    var recordarVideoEnEditor: (URL, URL) -> Bool = { _, _ in false }
    /// Cierra sin guardar el editor de esa carpeta, si está abierto: se va a la Papelera. Lo pone Principal.
    var cerrarEditorSinGuardar: (URL) -> Void = { _ in }

    init(modelo: ModeloApp) { self.modelo = modelo }

    private static func ahora() -> Double { ProcessInfo.processInfo.systemUptime }

    // MARK: Exportar

    /// La grabación de una carpeta, a partir de las tarjetas y de la lista completa de grabaciones.
    private func grabacion(de carpeta: URL) -> Grabacion? {
        for t in modelo.tarjetas.tarjetas.reversed() {
            switch t.tipo {
            case .lista(let r), .cortada(let r), .detenidaPorDisco(let r), .rescatada(let r):
                if r.grabacion.carpeta.path == carpeta.path { return r.grabacion }
            default: break
            }
        }
        return modelo.grabaciones.first { $0.carpeta.path == carpeta.path }
    }

    /// El panel de guardar que abre toda exportación que pide la persona (decisión 6): propone "<proyecto>.mp4" en la
    /// carpeta de la última exportación, o en la de Ajustes ("Videos exportados" si no eligió otra). Si el nombre ya
    /// existe, el mismo panel pregunta si reemplazarlo: Seer nunca reemplaza por su cuenta. Con `ventana`, el panel es una
    /// hoja de esa ventana (el editor); sin ella, va solo y con la app al frente (el panel de la barra y Grabaciones).
    /// Cancelar no llama a `alElegir`: no se exporta nada ni aparece una tarjeta.
    func pedirDestino(_ carpeta: URL, sobre ventana: NSWindow?, alElegir: @escaping (URL) -> Void) {
        // Con otra exportación en curso, grabando o con el paquete moviéndose no se exportaría: no tiene sentido preguntar.
        guard Seer.motivoSinExportar(carpeta, grabando: modelo.grabando, exportando: modelo.exportacion != nil,
                                     guardandose: modelo.guardandose) == nil else { return }
        let porDefecto = Exportados.carpeta(elegida: modelo.preferencias.carpetaExportados, raiz: Grabaciones.raiz)
        let propuesta = Exportados.carpetaPropuesta(ultima: modelo.preferencias.carpetaUltimaExportacion, porDefecto: porDefecto) {
            var esCarpeta: ObjCBool = false
            return FileManager.default.fileExists(atPath: $0.path, isDirectory: &esCarpeta) && esCarpeta.boolValue
        }
        // En la primera exportación "Videos exportados" todavía no existe: se crea, o el panel abriría en otra carpeta.
        if propuesta == porDefecto { try? FileManager.default.createDirectory(at: porDefecto, withIntermediateDirectories: true) }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = Exportados.nombrePropuesto(proyecto: UbicacionPaquete(carpeta).nombre)
        panel.directoryURL = propuesta
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.prompt = L("Exportar")
        panel.canCreateDirectories = true
        let elegido: (NSApplication.ModalResponse) -> Void = { respuesta in
            guard respuesta == .OK, let url = panel.url else { return }
            alElegir(url)
        }
        if let ventana {
            panel.beginSheetModal(for: ventana, completionHandler: elegido)
        } else {
            // Sin ventana propia (la app puede estar en segundo plano, solo con el ícono de la barra): al frente, o el
            // panel quedaría detrás de la app que se esté usando. En su propio turno del bucle: quien llama puede venir
            // de la cola principal (el final de la animación del panel de la barra) y el modal la dejaría tomada.
            enUnTurnoDelBucle {
                NSApp.activate(ignoringOtherApps: true)
                elegido(panel.runModal())
            }
        }
    }

    /// Exportar desde el menú "···" de Grabaciones o desde una tarjeta: primero el panel de guardar, suelto.
    func exportarPreguntando(_ carpeta: URL) {
        pedirDestino(carpeta, sobre: nil) { [weak self] destino in self?.exportar(carpeta, a: destino) }
    }

    /// La única ruta para exportar: el menú "···" de Grabaciones, la tarjeta y la hoja del editor terminan aquí, con el
    /// `destino` que la persona eligió en el panel de guardar (`pedirDestino`). Antes de leer nada, el editor abierto de
    /// esa carpeta escribe lo pendiente. Sin `proyecto` exporta lo guardado; con `proyecto`, la copia del momento (el
    /// editor la pasa tal como el usuario la ve), y `salida`, si viene, manda sobre la suya.
    func exportar(_ carpeta: URL, a destino: URL, proyecto: Proyecto? = nil, salida: Salida? = nil) {
        guard Seer.motivoSinExportar(carpeta, grabando: modelo.grabando, exportando: modelo.exportacion != nil,
                                     guardandose: modelo.guardandose) == nil else { return }
        guardarPendiente(carpeta)
        modelo.videosExportados[carpeta.path] = nil      // el "Mostrar en el Finder" es del video anterior
        // El próximo panel de Exportar abre donde la persona eligió ahora; si es la carpeta por defecto, sigue a Ajustes.
        modelo.preferencias.anotarCarpetaExportacion(destino.deletingLastPathComponent(),
                                                     porDefecto: Exportados.carpeta(elegida: modelo.preferencias.carpetaExportados,
                                                                                    raiz: Grabaciones.raiz))
        let ubicacion = UbicacionPaquete(carpeta)
        let nombre = ubicacion.nombre
        let control = ControlExportacion()
        self.control = control
        self.nombre = nombre
        estimador = EstimadorRestante(inicio: Self.ahora())
        // Reemplaza a la tarjeta de la misma grabación. Es un pedido de la persona: no queda "sin ver".
        let id = modelo.tarjetas.mostrar(.exportando(nombre: nombre, progreso: 0, restante: nil, pausada: false),
                                         carpeta: carpeta, panelAbierto: true)
        modelo.exportacion = Exportacion(carpeta: carpeta, progreso: 0, pausada: false, idTarjeta: id)
        let estiloNuevas = EstilosGuardados.compartidos.estiloParaGrabacionNueva(espejo: modelo.preferencias.camaraEspejo)
        colaExportar.async { [weak self] in
            var ultimo = -1
            do {
                let fm = FileManager.default
                _ = try Grabaciones.recuperarSiFalta(carpeta, estilo: estiloNuevas)
                let exportador = try Exportador(carpeta: carpeta, proyecto: proyecto)
                // Se escribe en un temporal junto al destino y solo al terminar bien ocupa su lugar: si la persona aceptó
                // reemplazar un archivo, ese archivo sigue intacto hasta entonces (y para siempre si la exportación falla).
                let r = try exportador.exportar(a: destino, ajustes: salida, control: control) { p in
                    // Como mucho una actualización por punto porcentual.
                    let pct = Int(max(0, min(1, p)) * 100)
                    guard pct != ultimo else { return }
                    ultimo = pct
                    DispatchQueue.main.async { MainActor.assumeIsolated { self?.avance(id, Double(pct) / 100) } }
                }
                let bytes = (try? fm.attributesOfItem(atPath: r.destino.path)[.size] as? NSNumber)?.int64Value ?? 0
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self?.termino(id, carpeta: carpeta, ubicacion: ubicacion, nombre: ubicacion.nombre, destino: r.destino,
                                      duracion: r.duracionVideo, bytes: bytes, faltas: faltas(de: r.avisos))
                    }
                }
            } catch {
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.fallo(id, carpeta: carpeta, control: control, error) } }
            }
        }
    }

    /// Detiene la exportación y quita su tarjeta; el exportador borra el archivo a medias.
    func cancelar() {
        guard let e = modelo.exportacion else { return }
        control?.cancelar()
        control = nil
        modelo.tarjetas.quitar(id: e.idTarjeta)
        modelo.exportacion = nil
    }

    /// Pausa mientras se graba: así la exportación no le quita cuadros a la grabación.
    func pausar() {
        guard var e = modelo.exportacion, !e.pausada else { return }
        control?.pausar()
        e.pausada = true
        modelo.exportacion = e
        mostrarAvance(e)
    }

    /// Sigue donde iba; el tiempo restante toma una base nueva.
    func reanudar() {
        guard var e = modelo.exportacion, e.pausada else { return }
        control?.reanudar()
        estimador.reanudar(en: Self.ahora(), progreso: e.progreso)
        e.pausada = false
        modelo.exportacion = e
        mostrarAvance(e)
    }

    private func mostrarAvance(_ e: Exportacion) {
        let restante = e.pausada ? nil : estimador.texto(progreso: e.progreso, en: Self.ahora())
        modelo.tarjetas.actualizar(id: e.idTarjeta, .exportando(nombre: nombre, progreso: e.progreso, restante: restante, pausada: e.pausada))
    }

    private func avance(_ id: Int, _ progreso: Double) {
        guard var e = modelo.exportacion, e.idTarjeta == id else { return }
        e.progreso = progreso
        modelo.exportacion = e
        mostrarAvance(e)
    }

    /// El archivo ya está en su lugar: eso es el punto sin retorno. Si el cancelar llegó justo entonces, igual hay video.
    private func termino(_ id: Int, carpeta: URL, ubicacion: UbicacionPaquete, nombre: String, destino: URL, duracion: Double,
                         bytes: Int64, faltas: [Falta]) {
        if modelo.exportacion?.idTarjeta == id { modelo.exportacion = nil; control = nil }
        // El paquete pudo moverse mientras exportaba: se busca donde está hoy.
        let paquete = ubicacion.url
        if !recordarVideoEnEditor(paquete, destino) {
            do { try Exportados.recordar(destino, en: paquete) }
            catch { Principal.anotar(paquete, L("No pude recordar el video exportado: \(detalleTecnico(error))")) }
        }
        modelo.videosExportados[carpeta.path] = destino
        modelo.videosExportados[paquete.path] = destino
        modelo.tarjetas.mostrar(.videoListo(destino: destino, duracion: duracion, bytes: bytes, faltas: faltas),
                                carpeta: carpeta, panelAbierto: modelo.panelAbierto)
        modelo.refrescarGrabaciones()
        // Con una grabación por empezar o en curso, el Finder no salta al frente: taparía lo que se graba. Tampoco con
        // un panel de guardar abierto: Seer no tiene ícono en el Dock y el panel quedaría escondido detrás del Finder.
        if modelo.fase == .inactiva && NSApp.modalWindow == nil { NSWorkspace.shared.activateFileViewerSelecting([destino]) }
        if !modelo.panelAbierto && !modelo.grabando {
            Notificaciones.notificar(.videoListo(nombre: nombre, duracion: duracion), mostrar: destino)
        }
    }

    private func fallo(_ id: Int, carpeta: URL, control: ControlExportacion, _ error: Error) {
        if modelo.exportacion?.idTarjeta == id { modelo.exportacion = nil; self.control = nil }
        // Cancelar no es una falla; la tarjeta ya se quitó.
        guard !control.cancelada, let tarjeta = tarjetaDeExportacion(error) else { return }
        Principal.anotar(carpeta, L("No se pudo exportar: \(detalleTecnico(error))"))
        modelo.tarjetas.mostrar(tarjeta, carpeta: carpeta, panelAbierto: modelo.panelAbierto)
    }

    // MARK: Papelera

    /// Pide confirmación y manda la carpeta a la Papelera. Quien llama cierra el panel antes: está en nivel
    /// `.statusBar` y taparía el cuadro.
    func mandarALaPapelera(_ carpeta: URL) {
        guard modelo.motivoSinPapelera(carpeta) == nil, !Grabaciones.enUso(carpeta),
              // Un proyecto guardado fuera de la carpeta de Seer también está en la lista y se puede mandar a la Papelera.
              let g = Grabaciones.listar(en: Grabaciones.raiz, fuera: ProyectosFuera.compartidos.alcanzables(), maximo: .max)
                .first(where: { $0.carpeta.path == carpeta.path || mismoArchivo($0.carpeta, carpeta) })
        else { modelo.refrescarGrabaciones(); return }
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = textoPapelera(g)
        a.addButton(withTitle: L("Mandar a la Papelera"))
        a.addButton(withTitle: L("Cancelar"))
        guard a.runModal() == .alertFirstButtonReturn else { return }
        // La persona pudo tardar en confirmar: se vuelve a comprobar.
        guard modelo.motivoSinPapelera(carpeta) == nil, !Grabaciones.enUso(carpeta) else { return }
        cerrarEditorSinGuardar(carpeta)
        do {
            try FileManager.default.trashItem(at: carpeta, resultingItemURL: nil)
            modelo.tarjetas.quitar(carpeta: carpeta)
        } catch {
            Principal.anotar(carpeta, L("No se pudo mandar la grabación a la Papelera: \(error.localizedDescription)"))
        }
        modelo.refrescarGrabaciones()
    }
}
