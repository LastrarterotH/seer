import Foundation
import AppKit

extension ModeloApp {
    /// Por qué "Exportar" no está disponible; nil si lo está.
    func motivoSinExportar() -> NoDisponible? {
        motivoSinAccion(.exportar, en: .noGuardada(detalle: ""), grabando: grabando, exportando: exportacion != nil)
    }

    /// Por qué no se puede mandar esa grabación a la Papelera; nil si se puede.
    func motivoSinPapelera(_ carpeta: URL) -> NoDisponible? {
        if grabando { return .grabando }
        return exportacion?.carpeta.path == carpeta.path ? .exportandoEsta : nil
    }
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

    /// La única ruta para exportar: el menú "···" de Grabaciones, la tarjeta y la hoja del editor terminan aquí. Antes
    /// de leer nada, el editor abierto de esa carpeta escribe lo pendiente. Sin `proyecto` exporta lo guardado; con
    /// `proyecto`, la copia del momento (el editor la pasa tal como el usuario la ve), y `salida`, si viene, manda sobre la suya.
    func exportar(_ carpeta: URL, proyecto: Proyecto? = nil, salida: Salida? = nil) {
        guard modelo.exportacion == nil, !modelo.grabando else { return }
        guardarPendiente(carpeta)
        modelo.videosExportados[carpeta.path] = nil      // el "Mostrar en el Finder" es del video anterior
        let ahora = Date()
        let nombre = fechaCorta(grabacion(de: carpeta)?.fecha ?? ahora, ahora: ahora)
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
                let destino = carpeta.appendingPathComponent("Grabación \(Exportaciones.sello(Date())).mp4")
                let r = try exportador.exportar(a: destino, ajustes: salida, control: control) { p in
                    // Como mucho una actualización por punto porcentual.
                    let pct = Int(max(0, min(1, p)) * 100)
                    guard pct != ultimo else { return }
                    ultimo = pct
                    DispatchQueue.main.async { MainActor.assumeIsolated { self?.avance(id, Double(pct) / 100) } }
                }
                let bytes = (try? fm.attributesOfItem(atPath: destino.path)[.size] as? NSNumber)?.int64Value ?? 0
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self?.termino(id, carpeta: carpeta, nombre: nombre, destino: destino,
                                      duracion: r.duracionVideo, bytes: bytes, faltas: faltas(de: r.avisos))
                    }
                }
            } catch {
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.fallo(id, carpeta: carpeta, control: control, error) } }
            }
        }
    }

    nonisolated private static func sello(_ fecha: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH-mm"
        return f.string(from: fecha)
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
    private func termino(_ id: Int, carpeta: URL, nombre: String, destino: URL, duracion: Double, bytes: Int64, faltas: [Falta]) {
        if modelo.exportacion?.idTarjeta == id { modelo.exportacion = nil; control = nil }
        modelo.videosExportados[carpeta.path] = destino
        modelo.tarjetas.mostrar(.videoListo(destino: destino, duracion: duracion, bytes: bytes, faltas: faltas),
                                carpeta: carpeta, panelAbierto: modelo.panelAbierto)
        modelo.refrescarGrabaciones()      // la fila de la ventana Grabaciones vuelve a su peso, ya con el video
        if !modelo.panelAbierto && !modelo.grabando {
            Notificaciones.notificar(.videoListo(nombre: nombre, duracion: duracion), mostrar: destino)
        }
    }

    private func fallo(_ id: Int, carpeta: URL, control: ControlExportacion, _ error: Error) {
        if modelo.exportacion?.idTarjeta == id { modelo.exportacion = nil; self.control = nil }
        // Cancelar no es una falla; la tarjeta ya se quitó.
        guard !control.cancelada, let tarjeta = tarjetaDeExportacion(error) else { return }
        Principal.anotar(carpeta, "No se pudo exportar: \(detalleTecnico(error))")
        modelo.tarjetas.mostrar(tarjeta, carpeta: carpeta, panelAbierto: modelo.panelAbierto)
    }

    // MARK: Papelera

    /// Pide confirmación y manda la carpeta a la Papelera; es el único cuadro modal de la app. Quien llama cierra
    /// el panel antes: está en nivel `.statusBar` y taparía el cuadro.
    func mandarALaPapelera(_ carpeta: URL) {
        guard modelo.motivoSinPapelera(carpeta) == nil, !Grabaciones.enUso(carpeta),
              let g = Grabaciones.listar(en: Grabaciones.raiz, maximo: .max).first(where: { $0.carpeta.path == carpeta.path })
        else { modelo.refrescarGrabaciones(); return }
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = textoPapelera(g, ahora: Date())
        a.addButton(withTitle: "Mandar a la Papelera")
        a.addButton(withTitle: "Cancelar")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        // La persona pudo tardar en confirmar: se vuelve a comprobar.
        guard modelo.motivoSinPapelera(carpeta) == nil, !Grabaciones.enUso(carpeta) else { return }
        cerrarEditorSinGuardar(carpeta)
        do {
            try FileManager.default.trashItem(at: carpeta, resultingItemURL: nil)
            modelo.tarjetas.quitar(carpeta: carpeta)
        } catch {
            Principal.anotar(carpeta, "No se pudo mandar la grabación a la Papelera: \(error.localizedDescription)")
        }
        modelo.refrescarGrabaciones()
    }
}
