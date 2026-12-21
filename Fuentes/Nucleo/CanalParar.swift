import Foundation
import CoreFoundation

// MARK: Qué hace parar según la fase

/// Decisión 4. `carpeta` es la ruta de la grabación (nil con `nadaQueParar`).
struct RespuestaParar: Codable, Equatable {
    enum Estado: String, Codable { case parando, yaParando, cuentaCancelada, nadaQueParar }
    var estado: Estado
    var carpeta: String?
}

enum AccionParar: Equatable { case parar, pararAlEmpezar, cancelarCuenta, nada }

/// Una sola tabla para el menú y el comando: qué se hace y qué se responde en cada fase.
func accionParar(fase: FaseSesion) -> (accion: AccionParar, estado: RespuestaParar.Estado) {
    switch fase {
    case .inactiva, .eligiendo: return (.nada, .nadaQueParar)
    case .cuentaRegresiva: return (.cancelarCuenta, .cuentaCancelada)
    case .empezando: return (.pararAlEmpezar, .parando)
    case .grabando: return (.parar, .parando)
    case .parando: return (.nada, .yaParando)
    }
}

// MARK: El canal

enum PedidoParar: Equatable { case respuesta(RespuestaParar), nadie, sinRespuesta }

/// Puerto local por el que `Seer --parar` pide detener la grabación en curso (decisión 1).
/// Sin nombre por defecto: la app pasa `CanalParar.nombre` y las pruebas uno propio.
final class CanalParar {
    static let nombre = "local.grabadora-pantalla.parar"

    /// El contexto del puerto vive lo que vive el canal: el callback recibe su puntero sin retenerlo.
    private final class Contexto {
        let cola: DispatchQueue
        let atender: () -> RespuestaParar
        init(cola: DispatchQueue, atender: @escaping () -> RespuestaParar) { self.cola = cola; self.atender = atender }
    }

    /// Core Foundation no rechaza de forma fiable un nombre repetido dentro del mismo proceso:
    /// los nombres abiertos aquí se llevan aparte, con candado.
    private static let candadoRegistro = NSLock()
    private static var abiertos = Set<String>()

    private let nombre: String
    private let contexto: Contexto
    private var puerto: CFMessagePort?
    private let candado = NSLock()

    /// nil si el nombre ya está abierto en este proceso (registro propio) o en otro (Core Foundation da nil).
    /// `atender` corre en `cola` y devuelve la respuesta; no hace el trabajo de parar.
    init?(nombre: String, cola: DispatchQueue, atender: @escaping () -> RespuestaParar) {
        self.nombre = nombre
        self.contexto = Contexto(cola: cola, atender: atender)
        Self.candadoRegistro.lock()
        defer { Self.candadoRegistro.unlock() }
        guard !Self.abiertos.contains(nombre) else { return nil }
        var ctx = CFMessagePortContext(version: 0, info: Unmanaged.passUnretained(contexto).toOpaque(),
                                       retain: nil, release: nil, copyDescription: nil)
        let devolucion: CFMessagePortCallBack = { _, _, _, info in
            guard let info else { return nil }
            let contexto = Unmanaged<Contexto>.fromOpaque(info).takeUnretainedValue()
            let datos = (try? JSONEncoder().encode(contexto.atender())) ?? Data()
            return Unmanaged.passRetained(datos as CFData)
        }
        var liberar: DarwinBoolean = false
        guard let p = CFMessagePortCreateLocal(nil, nombre as CFString, devolucion, &ctx, &liberar) else { return nil }
        CFMessagePortSetDispatchQueue(p, cola)
        puerto = p
        Self.abiertos.insert(nombre)
    }

    deinit { cerrar() }

    /// Invalida el puerto y libera el nombre. Se puede llamar más de una vez.
    func cerrar() {
        candado.lock()
        let p = puerto
        puerto = nil
        candado.unlock()
        guard let p else { return }
        CFMessagePortInvalidate(p)
        Self.candadoRegistro.lock()
        Self.abiertos.remove(nombre)
        Self.candadoRegistro.unlock()
    }

    /// Busca el puerto, manda el pedido y espera la respuesta hasta `espera`. Nunca invalida el remoto.
    static func pedir(nombre: String, espera: TimeInterval) -> PedidoParar {
        guard let remoto = CFMessagePortCreateRemote(nil, nombre as CFString) else { return .nadie }
        var respuesta: Unmanaged<CFData>?
        let resultado = CFMessagePortSendRequest(remoto, 1, Data() as CFData, espera, espera,
                                                 CFRunLoopMode.defaultMode.rawValue, &respuesta)
        if resultado == kCFMessagePortIsInvalid { return .nadie }
        guard resultado == kCFMessagePortSuccess, let datos = respuesta?.takeRetainedValue() as Data?,
              let r = try? JSONDecoder().decode(RespuestaParar.self, from: datos) else { return .sinRespuesta }
        switch r.estado {
        case .parando, .yaParando: return r.carpeta == nil ? .sinRespuesta : .respuesta(r)
        case .cuentaCancelada, .nadaQueParar: return .respuesta(r)
        }
    }
}

// MARK: Después de la respuesta

enum EstadoParada: Equatable { case guardada, sinTerminar, sinGrabacion }

/// guardada: eventos.json y proyecto.json sin eventos.diario; sinTerminar: hay eventos.diario; si no, sinGrabacion.
func estadoTrasParar(_ carpeta: URL) -> EstadoParada {
    let fm = FileManager.default
    func hay(_ nombre: String) -> Bool { fm.fileExists(atPath: carpeta.appendingPathComponent(nombre).path) }
    if hay("eventos.diario") { return .sinTerminar }
    return hay("eventos.json") && hay("proyecto.json") ? .guardada : .sinGrabacion
}

/// true si `Grabaciones.enUso(carpeta)` pasó a false antes de `tope`.
func esperarQueSuelte(_ carpeta: URL, cada: TimeInterval, tope: TimeInterval) -> Bool {
    let limite = Date().addingTimeInterval(tope)
    while Grabaciones.enUso(carpeta) {
        if Date() >= limite { return false }
        Thread.sleep(forTimeInterval: cada)
    }
    return true
}

struct SalidaParar: Equatable { var codigo: Int32; var mensaje: String; var aError: Bool }

/// La ruta como un solo argumento de la terminal: entre comillas simples, con cada `'` escrita como `'\''`.
private func entreComillasSimples(_ ruta: String) -> String {
    "'" + ruta.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

/// La tabla de la decisión 5. `solto` y `estado` solo cuentan con `parando` o `yaParando`.
/// `ejecutable` es la ruta absoluta de Seer, para que el mensaje de recuperar se pueda pegar tal cual.
func salidaDeParar(_ pedido: PedidoParar, solto: Bool, estado: EstadoParada?, ejecutable: String) -> SalidaParar {
    func salida(_ codigo: Int32, _ mensaje: String) -> SalidaParar {
        SalidaParar(codigo: codigo, mensaje: mensaje, aError: codigo != 0)
    }
    let ninguna = L("No hay ninguna grabación en curso.")
    switch pedido {
    case .nadie: return salida(3, ninguna)
    case .sinRespuesta: return salida(1, L("Seer no respondió al pedido de parar."))
    case .respuesta(let r):
        switch r.estado {
        case .nadaQueParar: return salida(3, ninguna)
        case .cuentaCancelada: return salida(4, L("Cancelé la cuenta regresiva: no se grabó nada."))
        case .parando, .yaParando:
            let carpeta = r.carpeta ?? ""
            guard solto else { return salida(1, L("La grabación sigue guardándose en \(carpeta); revisa en un momento.")) }
            switch estado {
            case .guardada?: return salida(0, L("Listo: \(carpeta)"))
            case .sinTerminar?:
                return salida(1, L("La grabación paró, pero no terminó de guardarse. Se puede recuperar con: \(ejecutable) --recuperar \(entreComillasSimples(carpeta))"))
            case .sinGrabacion?, nil: return salida(1, L("La grabación no llegó a empezar: no se grabó nada."))
            }
        }
    }
}

/// Todo el comando: pedir (2 s), esperar (`tope`) y mirar la carpeta.
func pararGrabacion(nombre: String, tope: TimeInterval, ejecutable: String) -> SalidaParar {
    let pedido = CanalParar.pedir(nombre: nombre, espera: 2)
    guard case .respuesta(let r) = pedido, r.estado == .parando || r.estado == .yaParando, let ruta = r.carpeta else {
        return salidaDeParar(pedido, solto: false, estado: nil, ejecutable: ejecutable)
    }
    let carpeta = URL(fileURLWithPath: ruta, isDirectory: true)
    let solto = esperarQueSuelte(carpeta, cada: 0.1, tope: tope)
    return salidaDeParar(pedido, solto: solto, estado: solto ? estadoTrasParar(carpeta) : nil,
                         ejecutable: ejecutable)
}
