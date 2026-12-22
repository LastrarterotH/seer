import Foundation

// Tarjetas del panel: qué dicen (catálogo de la sección 6.11) y en qué orden se apilan (cola).

enum ResumenSilencio: Equatable { case todo, tramo(Double) }

struct ResumenGrabacion: Equatable {
    var grabacion: Grabacion
    var faltas: [Falta] = []
    var silencio: ResumenSilencio? = nil
    /// La pista del micrófono quedó guardada: solo entonces la tarjeta ofrece "Escuchar".
    var pistaMicrofono = true
    /// Se eligió otra carpeta o nombre al terminar y no se pudo mover: el paquete sigue en la carpeta de Seer (decisión 5).
    var noSeGuardoAhi = false
}

enum CausaInicio: Equatable { case permisoPantalla, ventanaCerrada, otra }

enum TipoTarjeta: Equatable {
    case lista(ResumenGrabacion), cortada(ResumenGrabacion), detenidaPorDisco(ResumenGrabacion), rescatada(ResumenGrabacion)
    case noGuardada(detalle: String)
    case errorAlEmpezar(CausaInicio, detalle: String, ajustesAbiertos: Bool)
    case exportando(nombre: String, progreso: Double, restante: String?, pausada: Bool)
    case videoListo(destino: URL, duracion: Double, bytes: Int64, faltas: [Falta])
    case errorAlExportar(incompleta: Bool, detalle: String)
    case exportacionVacia(detalle: String)
    /// El paquete se está moviendo a donde se eligió al terminar de grabar (en otro disco puede tardar).
    case guardando(nombre: String)
}

enum AccionTarjeta: Equatable {
    case exportar, mostrarEnFinder, abrir, cancelar, reintentar, abrirAjustesPantalla, volverAAbrir, elegirVentana, escuchar, detalles
}

struct ContenidoTarjeta: Equatable {
    var titulo: String
    var cuerpo: String? = nil
    var segunda: String? = nil
    var valor: String? = nil
    var lineas: [String] = []
    var acciones: [AccionTarjeta]
    var invertida = false
    var detalle: String? = nil
    var progreso: Double? = nil
}

func etiqueta(_ a: AccionTarjeta) -> String {
    switch a {
    case .exportar: return L("Exportar")
    case .mostrarEnFinder: return L("Mostrar en el Finder")
    case .abrir: return L("Abrir")
    case .cancelar: return L("Cancelar")
    case .reintentar: return L("Reintentar")
    case .abrirAjustesPantalla: return L("Abrir Ajustes")
    case .volverAAbrir: return L("Volver a abrir \(Marca.nombre)")
    case .elegirVentana: return L("Elegir ventana")
    case .escuchar: return L("Escuchar")
    case .detalles: return L("Detalles")
    }
}

private func textoSilencio(_ s: ResumenSilencio) -> String {
    switch s {
    case .todo: return L("El micrófono no captó sonido")
    case .tramo(let segundos): return L("El micrófono estuvo sin sonido \(formatoDuracion(segundos))")
    }
}

func contenido(_ t: TipoTarjeta, ahora: Date, zona: TimeZone = .current) -> ContenidoTarjeta {
    switch t {
    case .lista(let r):
        let g = r.grabacion
        var partes: [String] = []
        if let tipo = g.tipo { partes.append(nombreTipo(tipo)) }
        if let d = g.duracion { partes.append(formatoDuracion(d)) }
        partes.append(formatoBytes(g.bytes))
        var lineas = r.faltas.map(textoFalta)
        // Antes que la del silencio: esa va última, junto a "Escuchar".
        if r.noSeGuardoAhi { lineas.append(TextoGuardar.noSeGuardoAhi) }
        var acciones: [AccionTarjeta] = [.exportar, .mostrarEnFinder]
        if let s = r.silencio {
            lineas.append(textoSilencio(s))
            if r.pistaMicrofono { acciones.append(.escuchar) }
        }
        return ContenidoTarjeta(titulo: L("Grabación lista"), cuerpo: fechaCorta(g.fecha, ahora: ahora, zona: zona),
                                segunda: partes.joined(separator: ", "), lineas: lineas, acciones: acciones)
    case .cortada(let r):
        let titulo = r.grabacion.duracion.map { L("La grabación se cortó a los \(formatoDuracion($0))") } ?? L("La grabación se cortó")
        return ContenidoTarjeta(titulo: titulo, cuerpo: L("Lo grabado hasta ahí está a salvo."),
                                acciones: [.exportar, .mostrarEnFinder])
    case .detenidaPorDisco:
        return ContenidoTarjeta(titulo: L("La grabación se detuvo"),
                                cuerpo: L("El disco se llenó. Lo grabado hasta ahí está a salvo."),
                                acciones: [.mostrarEnFinder])
    case .rescatada(let r):
        let resto = r.grabacion.duracion.map { " (\(formatoDuracion($0)))" } ?? ""
        return ContenidoTarjeta(titulo: L("Grabación rescatada"), cuerpo: L("La app se cerró, pero lo grabado quedó a salvo\(resto)."),
                                acciones: [.exportar, .mostrarEnFinder])
    case .noGuardada(let detalle):
        return ContenidoTarjeta(titulo: L("La grabación no se guardó"),
                                cuerpo: L("No llegó ninguna imagen de la pantalla. Vuelve a intentarlo."),
                                acciones: [.detalles], invertida: true, detalle: detalle)
    case .errorAlEmpezar(let causa, let detalle, let ajustesAbiertos):
        let titulo = L("La grabación no empezó")
        switch causa {
        case .permisoPantalla:
            return ContenidoTarjeta(titulo: titulo, cuerpo: L("Falta el permiso para ver la pantalla."),
                                    segunda: L("Después de darlo, \(Marca.nombre) se tiene que volver a abrir."),
                                    acciones: [ajustesAbiertos ? .volverAAbrir : .abrirAjustesPantalla, .detalles],
                                    invertida: true, detalle: detalle)
        case .ventanaCerrada:
            return ContenidoTarjeta(titulo: titulo, cuerpo: L("La ventana elegida se cerró. Elige otra."),
                                    acciones: [.elegirVentana], invertida: true, detalle: detalle)
        case .otra:
            return ContenidoTarjeta(titulo: titulo, cuerpo: L("Algo falló al preparar la captura. Vuelve a intentarlo."),
                                    acciones: [.reintentar, .detalles], invertida: true, detalle: detalle)
        }
    case .exportando(let nombre, let progreso, let restante, let pausada):
        return ContenidoTarjeta(titulo: L("Exportando \"\(nombre)\""), cuerpo: pausada ? L("En pausa mientras grabas") : restante,
                                valor: L("\(Int((progreso * 100).rounded())) %"), acciones: [.cancelar], progreso: progreso)
    case .videoListo(_, let duracion, let bytes, let faltas):
        return ContenidoTarjeta(titulo: L("Video listo"), cuerpo: "\(formatoDuracion(duracion)), \(formatoBytes(bytes))",
                                lineas: faltas.map(textoFalta), acciones: [.mostrarEnFinder, .abrir])
    case .errorAlExportar(let incompleta, let detalle):
        return ContenidoTarjeta(titulo: L("No se pudo exportar"),
                                cuerpo: incompleta ? L("Esta grabación está incompleta.") : L("Cierra apps pesadas y vuelve a intentarlo."),
                                acciones: incompleta ? [.detalles] : [.reintentar, .detalles],
                                invertida: true, detalle: detalle)
    case .exportacionVacia(let detalle):
        return ContenidoTarjeta(titulo: L("No se pudo exportar"), cuerpo: L("Todo el contenido está cortado."),
                                acciones: [.detalles], invertida: true, detalle: detalle)
    case .guardando(let nombre):
        // Sin acciones: hasta que termine, el paquete no se exporta ni se abre. La reemplaza "Grabación lista".
        return ContenidoTarjeta(titulo: L("Guardando la grabación…"), cuerpo: nombre, acciones: [])
    }
}

/// Las faltas en palabras de una lista de avisos; lo técnico no se muestra.
func faltas(de avisos: [Aviso]) -> [Falta] {
    avisos.compactMap { if case .falta(let f) = $0 { return f } else { return nil } }
}

/// Qué tarjeta sale al parar. Sin grabación: `.noGuardada(detalle)`. `.sistema`: `.cortada`. `.discoLleno`:
/// `.detenidaPorDisco`. Si no: `.lista`, con las faltas de los avisos y el silencio del micrófono.
func tarjetaAlParar(grabacion: Grabacion?, motivo: CausaCaida?, avisos: [Aviso], silencio: ResumenSilencio?, pistaMicrofono: Bool = true,
                   noSeGuardoAhi: Bool = false, detalle: String) -> TipoTarjeta {
    guard let g = grabacion else { return .noGuardada(detalle: detalle) }
    let r = ResumenGrabacion(grabacion: g, faltas: faltas(de: avisos), silencio: silencio,
                          pistaMicrofono: pistaMicrofono, noSeGuardoAhi: noSeGuardoAhi)
    switch motivo {
    case .sistema?: return .cortada(r)
    case .discoLleno?: return .detenidaPorDisco(r)
    case nil: return .lista(r)
    }
}

/// Por qué no empezó a grabar. Solo el permiso de pantalla y la ventana que ya no existe tienen texto propio.
func causaInicio(_ e: Error) -> CausaInicio {
    switch e as? ErrorCaptura {
    case .permisoPantalla?: return .permisoPantalla
    case .ventanaInvalida?: return .ventanaCerrada
    default: return .otra
    }
}

/// El texto técnico de un error, para el registro y para "Detalles": el de la exportación tal cual, sin el envoltorio del sistema.
func detalleTecnico(_ e: Error) -> String {
    (e as? ErrorExportador)?.description ?? e.localizedDescription
}

/// La tarjeta de una exportación que falló. Cancelar no es una falla: nil. `.falta` es una grabación incompleta.
/// `.sinContenido` (todo cortado) no se arregla reintentando: su tarjeta no ofrece Reintentar.
func tarjetaDeExportacion(_ e: Error) -> TipoTarjeta? {
    switch e as? ErrorExportador {
    case .cancelada?: return nil
    case .falta?: return .errorAlExportar(incompleta: true, detalle: detalleTecnico(e))
    case .sinContenido?: return .exportacionVacia(detalle: detalleTecnico(e))
    default: return .errorAlExportar(incompleta: false, detalle: detalleTecnico(e))
    }
}

/// Por qué una acción de la tarjeta no está disponible; nil si lo está. Exportar (y Reintentar una exportación que
/// falló) necesita que no se grabe ni haya otra exportación en curso: el mismo criterio que las acciones de la ventana Grabaciones.
func motivoSinAccion(_ a: AccionTarjeta, en tipo: TipoTarjeta, grabando: Bool, exportando: Bool) -> NoDisponible? {
    switch (a, tipo) {
    case (.exportar, _), (.reintentar, .errorAlExportar):
        if grabando { return .grabando }
        return exportando ? .otraExportacion : nil
    default:
        return nil
    }
}

/// Por qué no se puede mandar ese paquete a la Papelera; nil si se puede.
func motivoSinPapelera(_ carpeta: URL, grabando: Bool, exportando: URL?, guardandose: [URL]) -> NoDisponible? {
    if grabando { return .grabando }
    if estaGuardandose(carpeta, entre: guardandose) { return .guardandose }
    return exportando?.path == carpeta.path ? .exportandoEsta : nil
}

/// Por qué no se puede exportar ese paquete; nil si se puede.
func motivoSinExportar(_ carpeta: URL, grabando: Bool, exportando: Bool, guardandose: [URL]) -> NoDisponible? {
    if grabando { return .grabando }
    if estaGuardandose(carpeta, entre: guardandose) { return .guardandose }
    return exportando ? .otraExportacion : nil
}

struct Tarjeta: Equatable, Identifiable {
    let id: Int
    var carpeta: URL?
    var tipo: TipoTarjeta
    var sinVer = false
    /// Bookmark de la carpeta al mostrarse: el paquete se puede renombrar o mover en el Finder con la tarjeta a la vista.
    var marcador: Data? = nil

    /// Dónde está hoy la carpeta de la tarjeta (sigue al paquete renombrado o movido); la ruta que tenía si no se
    /// encuentra. nil sin carpeta. Lee disco.
    var carpetaActual: URL? {
        guard let carpeta, let marcador else { return carpeta }
        var obsoleto = false
        guard let ahora = try? URL(resolvingBookmarkData: marcador, options: [.withoutUI, .withoutMounting],
                                   relativeTo: nil, bookmarkDataIsStale: &obsoleto) else { return carpeta }
        return mismoArchivo(ahora, carpeta) ? carpeta : ahora
    }

    /// La tarjeta es de una grabación que se borró o está en la Papelera: ya no hay nada que exportar ni mostrar.
    /// Solo las que hablan de la grabación misma; las de un video o una exportación siguen. Lee disco.
    var sinGrabacion: Bool {
        switch tipo {
        case .lista, .cortada, .detenidaPorDisco, .rescatada: break
        default: return false
        }
        guard let actual = carpetaActual else { return false }
        return !FileManager.default.fileExists(atPath: actual.path) || estaEnLaPapelera(actual)
    }
}

/// Las tarjetas pendientes del panel; la última es la visible.
struct ColaTarjetas: Equatable {
    private(set) var tarjetas: [Tarjeta] = []
    private var siguienteId = 1

    /// Queda alguna tarjeta que llegó con el panel cerrado y aún no se vio (la marca del ícono).
    var sinVer: Bool { tarjetas.contains { $0.sinVer } }

    var visible: Tarjeta? { tarjetas.last }

    private static func esErrorAlEmpezar(_ t: TipoTarjeta) -> Bool {
        if case .errorAlEmpezar = t { return true }
        return false
    }

    /// Reemplaza a la de la misma carpeta (queda arriba) o se apila. Solo hay una de error al empezar.
    /// Con el panel cerrado, la tarjeta nueva queda sin ver. Devuelve el id de la tarjeta.
    @discardableResult
    mutating func mostrar(_ t: TipoTarjeta, carpeta: URL?, panelAbierto: Bool) -> Int {
        if Self.esErrorAlEmpezar(t) { quitarErroresAlEmpezar() }
        if let c = carpeta { tarjetas.removeAll { $0.carpeta?.path == c.path } }
        let id = siguienteId
        siguienteId += 1
        tarjetas.append(Tarjeta(id: id, carpeta: carpeta, tipo: t, sinVer: !panelAbierto,
                                marcador: carpeta.flatMap { try? $0.bookmarkData(options: []) }))
        return id
    }

    /// Las de la carpeta `vieja` pasan a `nueva`, también la grabación que llevan dentro (el paquete se renombró o se movió).
    mutating func moverCarpeta(de vieja: URL, a nueva: URL) {
        for i in tarjetas.indices where tarjetas[i].carpeta?.path == vieja.path {
            tarjetas[i].carpeta = nueva
            switch tarjetas[i].tipo {
            case .lista(var r): r.grabacion.carpeta = nueva; tarjetas[i].tipo = .lista(r)
            case .cortada(var r): r.grabacion.carpeta = nueva; tarjetas[i].tipo = .cortada(r)
            case .detenidaPorDisco(var r): r.grabacion.carpeta = nueva; tarjetas[i].tipo = .detenidaPorDisco(r)
            case .rescatada(var r): r.grabacion.carpeta = nueva; tarjetas[i].tipo = .rescatada(r)
            default: break
            }
        }
    }

    /// Cambia el contenido sin tocar el orden ni si se vio (por ejemplo, el avance de una exportación).
    mutating func actualizar(id: Int, _ t: TipoTarjeta) {
        guard let i = tarjetas.firstIndex(where: { $0.id == id }) else { return }
        tarjetas[i].tipo = t
    }

    mutating func quitar(id: Int) {
        tarjetas.removeAll { $0.id == id }
    }

    /// Las de una grabación que ya no está (por ejemplo, mandada a la Papelera).
    mutating func quitar(carpeta: URL) {
        tarjetas.removeAll { $0.carpeta?.path == carpeta.path }
    }

    mutating func quitarErroresAlEmpezar() {
        tarjetas.removeAll { Self.esErrorAlEmpezar($0.tipo) }
    }

    mutating func marcarVistas() {
        for i in tarjetas.indices { tarjetas[i].sinVer = false }
    }
}

/// Un paquete cambió de ruta (renombrado desde el editor o en el Finder): sus tarjetas y su "Mostrar en el Finder"
/// pasan de la ruta vieja a la nueva. Sin esto, "Exportar" de la tarjeta buscaría la grabación donde ya no está.
func paqueteMovido(de vieja: URL, a nueva: URL, tarjetas: inout ColaTarjetas, videosExportados: inout [String: URL]) {
    guard vieja.path != nueva.path else { return }
    tarjetas.moverCarpeta(de: vieja, a: nueva)
    if let video = videosExportados.removeValue(forKey: vieja.path) { videosExportados[nueva.path] = video }
}

// MARK: Al parar, con el editor (tarea 7)

/// El editor se abre solo al parar si hay grabación, no se cortó por un error, se guardó bien y la app no está saliendo
/// (diseño 3.1 y decisión 14).
func abreEditorAlParar(hayGrabacion: Bool, caida: Bool, errorAlGuardar: Bool, saliendo: Bool) -> Bool {
    hayGrabacion && !caida && !errorAlGuardar && !saliendo
}

/// Decisión 14: con el editor abierto, una "Grabación lista" sin faltas, silencio ni aviso de guardado ya se vio; las
/// demás quedan sin ver.
func quedaSinVer(_ t: TipoTarjeta, abreEditor: Bool) -> Bool {
    guard abreEditor, case .lista(let r) = t else { return true }
    return !r.faltas.isEmpty || r.silencio != nil || r.noSeGuardoAhi
}

/// Lo que Sesion.parar pasa como `panelAbierto`: panelAbierto || !quedaSinVer(t, abreEditor:). Con el panel a la
/// vista la tarjeta sigue contando como vista, como hoy.
func cuentaComoVista(_ t: TipoTarjeta, panelAbierto: Bool, abreEditor: Bool) -> Bool {
    panelAbierto || !quedaSinVer(t, abreEditor: abreEditor)
}

