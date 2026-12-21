import Foundation
import CoreGraphics

// Cálculos del panel que se deciden sin pantalla: fechas, filas de la lista de grabaciones, disco, tiempo restante,
// estado del ícono, ubicación del panel y textos de la fuente.

/// "Hoy, 22:15", "Ayer, 09:50", "5 dic, 18:40"; de otro año: "5 dic 2025, 18:40".
func fechaCorta(_ f: Date, ahora: Date, zona: TimeZone = .current) -> String {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = zona
    let c = cal.dateComponents([.year, .month, .day, .hour, .minute], from: f)
    let hora = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    let dias = cal.dateComponents([.day], from: cal.startOfDay(for: f), to: cal.startOfDay(for: ahora)).day ?? Int.max
    if dias == 0 { return L("Hoy, \(hora)") }
    if dias == 1 { return L("Ayer, \(hora)") }
    let dia = "\(c.day ?? 1) \(mesesCortos[(c.month ?? 1) - 1])"
    let anio = cal.component(.year, from: ahora)
    return c.year == anio ? "\(dia), \(hora)" : "\(dia) \(c.year ?? anio), \(hora)"
}

func nombreTipo(_ t: TipoFuente) -> String {
    switch t {
    case .pantalla: return L("Pantalla")
    case .ventana: return L("Ventana")
    case .zona: return L("Zona")
    }
}

struct FilaReciente: Equatable { var titulo: String; var detalle: String; var duracion: String?; var rescatada: Bool }

/// Con `progreso` (la grabación se está exportando) el detalle dice el avance en lugar del peso.
func filaReciente(_ g: Grabacion, ahora: Date, zona: TimeZone = .current, progreso: Double? = nil, pausada: Bool = false) -> FilaReciente {
    let detalle = subtituloGrabacion(tipo: g.tipo.map(nombreTipo) ?? "", peso: formatoBytes(g.bytes), progreso: progreso, pausada: pausada)
    return FilaReciente(titulo: g.nombre, detalle: detalle,
                        duracion: g.duracion.map(formatoDuracion), rescatada: g.rescatada)
}

/// La segunda línea de una grabación en la ventana Grabaciones: "Zona, 48 MB"; exportándose, "Zona, exportando 45 %"
/// (el porcentaje se trunca, nunca llega a 100 antes de terminar) o "Zona, exportación en pausa". Sin tipo (versión 1), sin prefijo.
func subtituloGrabacion(tipo: String, peso: String, progreso: Double?, pausada: Bool) -> String {
    guard let progreso else { return tipo.isEmpty ? peso : "\(tipo), \(peso)" }
    let estado = pausada ? L("exportación en pausa") : L("exportando \(Int(max(0, min(1, progreso)) * 100)) %")
    return tipo.isEmpty ? estado.prefix(1).uppercased() + estado.dropFirst() : "\(tipo), \(estado)"
}

enum NivelDisco: Equatable { case normal, bajo, sinEspacio }

/// Bytes por minuto de lo que se graba: suma de tasas (bits/s) / 8 × 60.
func pesoPorMinuto(camara: Bool, microfono: Bool, apps: Bool) -> Int64 {
    var bits = Captura.tasaPantalla
    if camara { bits += Captura.tasaCamara }
    if microfono { bits += Captura.tasaMicrofono }
    if apps { bits += Captura.tasaApps }
    return Int64(bits) * 60 / 8
}

/// GB decimal (10⁹): enteros truncados desde 10 GB, un decimal truncado bajo 10 GB, coma decimal del español.
private func textoGB(_ bytes: Int64) -> String {
    if bytes >= 10_000_000_000 { return "\(bytes / 1_000_000_000) GB" }
    let decimas = max(0, bytes) / 100_000_000
    return "\(decimas / 10)\(Idioma.coma)\(decimas % 10) GB"
}

/// Espacio libre en palabras. Los minutos que alcanzan son (libres − 2 GB) / `pesoPorMinuto`.
func textoDisco(bytesLibres: Int64, pesoPorMinuto: Int64) -> (texto: String, nivel: NivelDisco) {
    let reserva: Int64 = 2_000_000_000
    if bytesLibres < reserva { return (L("Quedan \(textoGB(bytesLibres)): libera espacio para grabar."), .sinEspacio) }
    let inicio = L("Quedan \(textoGB(bytesLibres)), alcanza para ")
    let minutos = Double(bytesLibres - reserva) / Double(max(1, pesoPorMinuto))
    if minutos >= 120 { return (inicio + L("varias horas"), .normal) }
    if minutos >= 10 {
        let n = Int((minutos / 5).rounded()) * 5
        return (inicio + L("unos \(n) minutos"), .normal)
    }
    if minutos >= 1 {
        let n = Int(minutos)
        return (inicio + (n == 1 ? L("un minuto") : L("unos \(n) minutos")), .bajo)
    }
    return (inicio + L("menos de un minuto"), .bajo)
}

/// Bajo 55 s sube a la decena (mínimo 10); de 55 a 90 s, "1 min"; desde 90 s, minutos redondeados.
func textoRestante(segundos: Double) -> String {
    if segundos < 55 { return L("unos \(max(10, Int((segundos / 10).rounded(.up)) * 10)) s") }
    if segundos < 90 { return L("1 min") }
    return L("unos \(Int((segundos / 60).rounded())) min")
}

/// Tiempo que falta de una exportación, con la velocidad media desde su base (inicio o última reanudación).
struct EstimadorRestante {
    private var t0: Double
    private var p0 = 0.0
    init(inicio t: Double) { t0 = t }

    /// Tras una pausa: nueva base.
    mutating func reanudar(en t: Double, progreso p: Double) { t0 = t; p0 = p }

    /// "Faltan unos 40 s"; nil antes de 3 s desde la base o sin avance.
    func texto(progreso p: Double, en t: Double) -> String? {
        let dt = t - t0, dp = p - p0
        guard dt >= 3, dp > 0 else { return nil }
        return L("Faltan \(textoRestante(segundos: max(0, 1 - p) * dt / dp))")
    }
}

// MARK: Sesión

struct Opcion: Equatable { var id: String; var nombre: String }

enum FaseSesion { case inactiva, eligiendo, cuentaRegresiva, empezando, grabando, parando }

enum AccionGrabar: Equatable { case iniciar, cancelarEleccion, cancelarCuenta, parar, ignorar }

/// Qué hace un pedido de grabar: `alternar` es el atajo global; si no, el botón Grabar del panel.
/// Mientras se elige ventana o zona, volver a pedir grabar cancela la elección (nunca queda trabado).
func accionGrabar(fase: FaseSesion, alternar: Bool) -> AccionGrabar {
    switch fase {
    case .inactiva: return .iniciar
    case .eligiendo: return .cancelarEleccion
    case .cuentaRegresiva: return alternar ? .cancelarCuenta : .ignorar
    case .grabando: return alternar ? .parar : .ignorar
    case .empezando, .parando: return .ignorar
    }
}

/// Desde ninguno o sistema, la app elegida pasa a ser la única; dentro de `.apps` se agrega o se quita,
/// y al quitar la última queda `.ninguno`.
func alternar(app: String, en audio: AudioApps) -> AudioApps {
    guard case .apps(var ids) = audio else { return .apps([app]) }
    if let i = ids.firstIndex(of: app) { ids.remove(at: i) } else { ids.append(app) }
    return ids.isEmpty ? .ninguno : .apps(ids)
}

/// El interruptor de "Todo el sistema": encendido pasa a ninguno, apagado pasa a sistema (también desde apps sueltas).
func alternarSistema(_ audio: AudioApps) -> AudioApps { audio == .sistema ? .ninguno : .sistema }

/// Con todo el sistema encendido las filas de apps no responden: ya se graba todo.
func appsAtenuadas(_ audio: AudioApps) -> Bool { audio == .sistema }

/// Cuántos íconos de apps caben en la fila cerrada de Audio de apps: todos si caben juntos; si no, los que dejan lugar
/// para el "+N" (`contador`), y nunca menos de 1 (0 si no hay apps).
func iconosVisibles(total: Int, ancho: Double, icono: Double = 18, espacio: Double = 6, contador: Double = 28) -> Int {
    guard total > 0 else { return 0 }
    let n = Double(total)
    if n * icono + (n - 1) * espacio <= ancho { return total }
    let k = Int(((ancho - contador) / (icono + espacio)).rounded(.down))
    return min(total, max(1, k))
}

/// Qué pasa al tocar Grabar, antes de todo: primero el permiso de pantalla; con menos de 2 GB libres no se graba.
/// Sin dato del disco se sigue (no se bloquea por no poder medir).
enum InicioGrabar: Equatable { case seguir, faltaPermisoPantalla, sinEspacio }

func revisarAntesDeGrabar(permisoPantalla: Bool, bytesLibres: Int64?) -> InicioGrabar {
    if !permisoPantalla { return .faltaPermisoPantalla }
    if let libres = bytesLibres, libres < 2_000_000_000 { return .sinEspacio }
    return .seguir
}

/// Lo que una fila de micrófono o cámara dice además de su nombre, y el botón que lleva.
enum BotonNota: Equatable { case elegir, abrirAjustes }
struct NotaEntrada: Equatable { var nota: NotaFila?; var boton: BotonNota }

/// Sin dispositivo elegido, solo "Elegir". Con el permiso negado, "Sin permiso" y "Abrir Ajustes". Una cámara elegida que
/// no está conectada dice "{nombre} no está conectada." con "Elegir" (sin nombre conocido, "La cámara"). El micrófono
/// que no está conectado no tiene nota. nil: no hay nada que decir.
func notaEntrada(_ d: Dispositivo, conectado: Bool, permiso: EstadoPermiso, esCamara: Bool, nombre: String? = nil) -> NotaEntrada? {
    if d == .ninguno { return NotaEntrada(nota: nil, boton: .elegir) }
    if esCamara, !conectado, case .id = d { return NotaEntrada(nota: .camaraAusente(nombre ?? L("La cámara")), boton: .elegir) }
    if permiso == .negado { return NotaEntrada(nota: .sinPermiso, boton: .abrirAjustes) }
    return nil
}

/// Permiso de notificaciones del sistema.
enum EstadoPermiso: Equatable { case permitido, negado, sinPedir }

// MARK: Ajustes

func textoPermiso(_ e: EstadoPermiso) -> String {
    switch e {
    case .permitido: return L("Permitido")
    case .negado: return L("Negado")
    case .sinPedir: return L("Sin pedir")
    }
}

/// "Seer, dentro de Películas": la carpeta de grabaciones y la que la contiene, con sus nombres de pantalla.
func textoCarpeta(nombre: String, madre: String) -> String { L("\(nombre), dentro de \(madre)") }

/// Lo que muestra un control de opciones: el valor guardado si es una de ellas; si no, la predeterminada.
/// No reescribe la preferencia: eso solo pasa cuando la persona elige.
func opcionVigente(_ guardado: Int, entre opciones: [Int], predeterminada: Int) -> Int {
    opciones.contains(guardado) ? guardado : predeterminada
}

/// La tecla de un atajo nuevo: un solo carácter imprimible. Las flechas, F1 a F20, Espacio, Retorno y demás
/// teclas sin carácter se rechazan (el atajo exige una letra, un número o un signo).
func teclaDeAtajo(_ caracter: String) -> String? {
    guard caracter.count == 1, let u = caracter.unicodeScalars.first else { return nil }
    let sirve = !CharacterSet.controlCharacters.contains(u) && !CharacterSet.whitespacesAndNewlines.contains(u)
        && !(0xE000...0xF8FF).contains(u.value)      // teclas especiales de AppKit (flechas, F1…)
    return sirve ? caracter : nil
}

// MARK: Ícono de la barra

/// La señal en el ícono de la barra al poner un marcador: una banderita en lugar del punto rojo, sin sonido.
enum SenalMarcador {
    /// Cuánto se ve la banderita (segundos).
    static let duracion = 0.6
}

/// `.marcando` es grabando con la banderita de un marcador recién puesto, un instante.
enum EstadoIcono: Equatable {
    case reposo(insignia: Bool), cuenta(Int), grabando(String), marcando(String), enPausa(String), exportando(Double, insignia: Bool)
}

/// Cuenta > grabando (empezando, grabando y parando; en pausa, `.enPausa`; con `marcaReciente`, `.marcando`) >
/// exportando sin pausa > reposo.
func estadoIcono(fase: FaseSesion, cuenta: Int?, segundos: Double, exportando: Double?, pausada: Bool, sinVer: Bool,
                 grabacionEnPausa: Bool = false, marcaReciente: Bool = false) -> EstadoIcono {
    if fase == .cuentaRegresiva, let n = cuenta { return .cuenta(n) }
    switch fase {
    case .empezando, .grabando, .parando:
        let t = textoReloj(segundos: segundos)
        if grabacionEnPausa { return .enPausa(t) }
        return marcaReciente ? .marcando(t) : .grabando(t)
    default: break
    }
    if let x = exportando, !pausada { return .exportando(x, insignia: sinVer) }
    return .reposo(insignia: sinVer)
}

/// Dos atajos chocan si son la misma tecla con las mismas modificadoras (el texto no cuenta).
func atajosChocan(_ a: Atajo, _ b: Atajo) -> Bool { a.tecla == b.tecla && a.modificadores == b.modificadores }

/// Textos de la pausa de la grabación.
enum TextoPausa {
    static let pausar = L("Pausar")
    static let reanudar = L("Reanudar")
    static let enPausa = L("En pausa")
    static let filaAjustes = L("Atajo para pausar y reanudar")
    static let atajoRepetido = L("Ese atajo ya lo usa otra acción de Seer.")
}

/// Textos de los marcadores de la grabación.
enum TextoMarcador {
    static let filaAjustes = L("Atajo para marcar un momento")
    static let borrar = L("Borrar marcador")
    /// Lo que lee VoiceOver en una banderita de la regla: "Marcador 2, 1:05".
    static func etiqueta(_ m: Marcador) -> String { L("Marcador \(m.id), \(partesTiempo(m.t).minutosSegundos)") }
}

enum AccionPausa: Equatable { case pausar, reanudar, ignorar }

/// La fila Pausar o Reanudar del panel solo responde mientras se graba: al empezar o al parar no haría nada.
func pausaDisponible(_ fase: FaseSesion) -> Bool { fase == .grabando }

/// Qué hace el pedido de pausar o reanudar. Solo mientras se graba (`.grabando`): en `.parando` reanudar escribiría el
/// cuadro retenido después de pedir la parada. `ahora` tiene que ser posterior al último cambio de pausa: una pausa nueva
/// no puede empezar en el mismo instante en que terminó la anterior (el registro del mouse usa el empalme como clave).
func accionPausa(fase: FaseSesion, enPausa: Bool, ahora: Double, ultimoCambio: Double?) -> AccionPausa {
    guard fase == .grabando else { return .ignorar }
    if let u = ultimoCambio, ahora <= u { return .ignorar }
    return enPausa ? .reanudar : .pausar
}

/// Reloj en marcha: trunca, a diferencia de `formatoDuracion` que redondea. "0:12", "12:05", "1:02:05".
func textoReloj(segundos: Double) -> String {
    let t = Int(max(0, segundos))
    let h = t / 3600, m = (t % 3600) / 60, seg = t % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, seg) : String(format: "%d:%02d", m, seg)
}

// MARK: Panel

/// Borde derecho alineado al del ícono y 5 pt debajo de él. Dentro de `visible` con 8 pt de margen.
/// Alto máximo: icono.minY − 5 − (visible.minY + 8). Coordenadas de macOS (origen abajo a la izquierda).
func ubicarPanel(icono: CGRect, visible: CGRect, tamano: CGSize) -> CGRect {
    let margen: CGFloat = 8, separacion: CGFloat = 5
    let arriba = icono.minY - separacion
    let alto = max(0, min(tamano.height, arriba - (visible.minY + margen)))
    let x = max(visible.minX + margen, min(icono.maxX - tamano.width, visible.maxX - margen - tamano.width))
    return CGRect(x: x, y: arriba - alto, width: tamano.width, height: alto)
}

/// Qué miniaturas ya se pidieron en esta sesión: una ruta se pide una sola vez, esté en curso, cargada o fallida (no se reintenta).
struct PedidosMiniatura {
    private var vistas: Set<String> = []
    mutating func pedir(_ ruta: String) -> Bool { vistas.insert(ruta).inserted }
    /// El resultado no cambia nada: una ruta pedida no vuelve a pedirse ni al cargar ni al fallar.
    mutating func terminar(_ ruta: String, ok: Bool) { vistas.insert(ruta) }
}

/// Alto de la lista desplegable abierta cuando el panel no cabe bajo el ícono: lo que sobra, y nunca menos de 60 pt.
func altoListaDisponible(altoMaximo: Double, resto: Double) -> Double { max(60, altoMaximo - resto) }

func cabecera(exportando: Bool) -> String { exportando ? L("Exportando") : L("Lista para grabar") }

func textoGrabando(_ t: TipoFuente) -> String {
    switch t {
    case .zona: return L("Grabando una zona")
    case .pantalla: return L("Grabando la pantalla")
    case .ventana: return L("Grabando una ventana")
    }
}

struct VentanaElegida: Equatable { var app: String; var titulo: String }

/// "1280 × 720": medidas en píxeles del video.
func textoMedidas(_ anchoPx: Int, _ altoPx: Int) -> String { "\(anchoPx) × \(altoPx)" }

/// Zona: ("Zona 2560 × 1440", pantalla). Pantalla: (pantalla, "Toda la pantalla, 2880 × 1864").
/// Ventana: (app, título), o ("Ventana", "Elige una ventana") sin elegir.
func filaFuente(_ t: TipoFuente, pantalla: String, anchoPx: Int, altoPx: Int, ventana: VentanaElegida?) -> (titulo: String, detalle: String) {
    switch t {
    case .zona: return (L("Zona \(textoMedidas(anchoPx, altoPx))"), pantalla)
    case .pantalla: return (pantalla, L("Toda la pantalla, \(textoMedidas(anchoPx, altoPx))"))
    case .ventana:
        guard let v = ventana else { return (L("Ventana"), L("Elige una ventana")) }
        return (v.app, v.titulo)
    }
}
