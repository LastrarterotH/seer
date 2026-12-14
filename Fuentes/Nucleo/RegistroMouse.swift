import AppKit
import QuartzCore

/// Pasa tiempos del reloj del sistema a segundos desde `inicio` y descarta lo anterior al inicio.
func aTiempoRelativo(_ m: [MuestraMouse], inicio: Double) -> [MuestraMouse] {
    m.compactMap { s in
        guard s.t >= inicio else { return nil }
        var r = s; r.t = s.t - inicio; return r
    }
}

func aTiempoRelativo(_ c: [Clic], inicio: Double) -> [Clic] {
    c.compactMap { x in
        guard x.t >= inicio else { return nil }
        var r = x; r.t = x.t - inicio; return r
    }
}

/// Los marcos del área grabada con el reloj de pausa. Uno de fuera de las pausas pasa con su tiempo corrido. De los de
/// una pausa no se escribe ninguno mientras dura: se guarda en memoria solo el último y, cuando la pausa ya se cerró,
/// sale una vez en su empalme (el área sigue valiendo después). Si se para en pausa, nunca sale.
struct MarcosEnPausa {
    /// El último marco de cada pausa todavía sin escribir, por empalme.
    private var pendientes: [Double: CGRect] = [:]

    /// `marcos` en orden de tiempo. Los de las pausas recién cerradas van primero: en un empate de tiempo vale el último.
    mutating func pasar(_ marcos: [MarcoEnTiempo], reloj: RelojPausa) -> [MarcoEnTiempo] {
        var fuera: [MarcoEnTiempo] = []
        for m in marcos {
            if let c = reloj.corrido(m.t) { fuera.append(MarcoEnTiempo(t: c, marco: m.marco)) }
            else { pendientes[reloj.limitado(m.t)] = m.marco }
        }
        let cerradas = Set(reloj.empalmes)
        let listos = pendientes.filter { cerradas.contains($0.key) }.sorted { $0.key < $1.key }
        for (e, _) in listos { pendientes[e] = nil }
        return listos.map { MarcoEnTiempo(t: $0.key, marco: $0.value) } + fuera
    }
}

/// Registra posición (120 Hz), forma del cursor, clics y desplazamientos, en coordenadas globales de macOS
/// (sin convertir) y con tiempos del reloj del sistema (`CACurrentMediaTime`), el mismo de los cuadros de
/// ScreenCaptureKit y de la cámara. Cada 0,5 s vuelca lo nuevo al diario; la conversión al área grabada
/// (que puede moverse) la hace `armarEventos`.
///
/// Hilos: `init`, `empezar` y `parar` deben llamarse desde el hilo principal (NSCursor, monitores globales).
/// El sondeo de `NSCursor.currentSystem` desde la cola utility es mejor esfuerzo (se mantiene fuera del
/// principal para no perder la cadencia de 120 Hz). El temporizador corre en una cola serial `utility`; los
/// monitores globales de eventos entregan en el hilo principal. Los arreglos pendientes y `forma` solo se
/// tocan con `candado` tomado; el diario tiene su propio candado.
///
/// Con `reloj`, lo que cae en una pausa no llega al diario y lo de después va con su tiempo corrido. De los marcos
/// del área de una pausa solo se escribe el último, en su empalme y cuando ya se reanudó (ver `MarcosEnPausa`).
final class RegistroMouse {
    private let marcoInicial: CGRect
    private let seguirMarco: (() -> CGRect?)?
    private let diario: DiarioEventos?
    private let reloj: RelojPausa?
    private let candado = NSLock()
    private var muestras: [MuestraMouse] = []
    private var clics: [Clic] = []
    private var desplazamientos: [Desplazamiento] = []
    private var marcos: [MarcoEnTiempo] = []
    private var ultimoMarco: CGRect?                // solo en `cola` (y en empezar, antes del temporizador)
    private var forma = FormaCursor.flecha          // protegido por candado
    private var temporizador: DispatchSourceTimer?
    private var volcado: DispatchSourceTimer?
    private var monitores: [Any] = []
    private let cola = DispatchQueue(label: "grabadora.mouse", qos: .utility)
    private var lecturas = 0                        // solo en `cola`
    private var marcosEnPausa = MarcosEnPausa()     // solo en `cola`

    private struct Huella: Equatable { var hx, hy, ancho, alto: Double }
    private let huellaFlecha, huellaMano, huellaTexto: Huella

    private static func huella(_ c: NSCursor) -> Huella {
        Huella(hx: Double(c.hotSpot.x), hy: Double(c.hotSpot.y),
               ancho: Double(c.image.size.width), alto: Double(c.image.size.height))
    }

    /// `marcoInicial`: la zona grabada en coordenadas globales de macOS. `seguirMarco` la consulta 10 veces
    /// por segundo (ventana que se mueve); `nil` o sin valor significa que no cambió.
    init(marcoInicial: CGRect, seguirMarco: (() -> CGRect?)? = nil, diario: DiarioEventos? = nil, reloj: RelojPausa? = nil) {
        self.marcoInicial = marcoInicial
        self.seguirMarco = seguirMarco
        self.diario = diario
        self.reloj = reloj
        huellaFlecha = Self.huella(.arrow)
        huellaMano = Self.huella(.pointingHand)
        huellaTexto = Self.huella(.iBeam)
    }

    func empezar() {
        let t0 = CACurrentMediaTime()
        ultimoMarco = marcoInicial
        marcos.append(MarcoEnTiempo(t: t0, marco: marcoInicial))

        let t = DispatchSource.makeTimerSource(flags: .strict, queue: cola)
        t.schedule(deadline: .now(), repeating: .nanoseconds(1_000_000_000 / 120), leeway: .microseconds(200))
        t.setEventHandler { [weak self] in self?.leer() }
        temporizador = t
        t.resume()

        let v = DispatchSource.makeTimerSource(queue: cola)
        v.schedule(deadline: .now() + 0.5, repeating: 0.5, leeway: .milliseconds(50))
        v.setEventHandler { [weak self] in self?.volcar() }
        volcado = v
        v.resume()

        let tipos: [(NSEvent.EventTypeMask, Boton, Bool)] = [
            (.leftMouseDown, .izquierdo, true), (.leftMouseUp, .izquierdo, false),
            (.rightMouseDown, .derecho, true), (.rightMouseUp, .derecho, false)]
        for (mascara, boton, baja) in tipos {
            if let m = NSEvent.addGlobalMonitorForEvents(matching: mascara, handler: { [weak self] e in
                self?.clic(boton, baja, e)
            }) { monitores.append(m) }
        }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] e in
            self?.desplazar(e)
        }) { monitores.append(m) }
    }

    /// Detiene todo y vacía al diario lo pendiente.
    func parar() {
        temporizador?.cancel(); temporizador = nil
        volcado?.cancel(); volcado = nil
        for m in monitores { NSEvent.removeMonitor(m) }
        monitores = []
        cola.sync { self.volcar() }                 // deja terminar una lectura en curso y vacía lo pendiente
    }

    /// Posición del evento en coordenadas globales: en los monitores globales `locationInWindow` ya es global.
    private func posicionGlobal(_ e: NSEvent) -> CGPoint {
        e.window == nil ? e.locationInWindow : NSEvent.mouseLocation
    }

    private func clic(_ boton: Boton, _ baja: Bool, _ e: NSEvent) {   // hilo principal
        let p = posicionGlobal(e)
        candado.lock(); defer { candado.unlock() }
        clics.append(Clic(t: e.timestamp, x: Double(p.x), y: Double(p.y), boton: boton, baja: baja))
    }

    private func desplazar(_ e: NSEvent) {          // hilo principal
        let p = posicionGlobal(e)
        candado.lock(); defer { candado.unlock() }
        desplazamientos.append(Desplazamiento(t: e.timestamp, x: Double(p.x), y: Double(p.y),
                                              dx: Double(e.scrollingDeltaX), dy: Double(e.scrollingDeltaY)))
    }

    private func leer() {                           // cola utility
        let t = CACurrentMediaTime()
        let p = NSEvent.mouseLocation
        if lecturas % 8 == 0 {
            let f = formaActual()
            candado.lock(); forma = f; candado.unlock()
        }
        if lecturas % 12 == 0, let seguir = seguirMarco, let nuevo = seguir(), nuevo != ultimoMarco {
            ultimoMarco = nuevo
            candado.lock(); marcos.append(MarcoEnTiempo(t: t, marco: nuevo)); candado.unlock()
        }
        lecturas += 1
        candado.lock(); defer { candado.unlock() }
        muestras.append(MuestraMouse(t: t, x: Double(p.x), y: Double(p.y), forma: forma))
    }

    /// Manda al diario lo acumulado desde el último volcado.
    private func volcar() {
        candado.lock()
        var (m, c, d, f) = (muestras, clics, desplazamientos, marcos)
        muestras = []; clics = []; desplazamientos = []; marcos = []
        candado.unlock()
        guard let diario else { return }
        if let reloj {
            m = reloj.correr(m, tiempo: \.t); c = reloj.correr(c, tiempo: \.t); d = reloj.correr(d, tiempo: \.t)
            f = marcosEnPausa.pasar(f, reloj: reloj)
        }
        if !f.isEmpty { diario.anotar(.marcos(f)) }
        if !m.isEmpty { diario.anotar(.muestras(m)) }
        if !c.isEmpty { diario.anotar(.clics(c)) }
        if !d.isEmpty { diario.anotar(.desplazamientos(d)) }
    }

    /// Mejor esfuerzo: compara punto activo y tamaño de imagen con los cursores estándar.
    private func formaActual() -> FormaCursor {
        guard let c = NSCursor.currentSystem else { return .flecha }
        let h = Self.huella(c)
        if h == huellaFlecha { return .flecha }
        if h == huellaMano { return .mano }
        if h == huellaTexto { return .texto }
        return .otra
    }
}
