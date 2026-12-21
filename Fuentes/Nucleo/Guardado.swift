import Foundation

// Guardado diferido de proyecto.json y el estado de edición del editor (diseño 3.9). Sin interfaz: lo prueba probar.sh.

/// Escribe el último valor pedido `espera` segundos después del último pedido, en `cola`. `ahora()` escribe ya lo
/// pendiente, en el hilo de quien llama, y cancela lo programado. Las escrituras nunca se cruzan: una escritura
/// programada que ya empezó termina antes de que `ahora()` escriba, así que en disco queda siempre lo último.
final class GuardadoDiferido<Valor>: @unchecked Sendable {
    private let espera: Double
    private let cola: DispatchQueue
    /// true si quedó escrito. Si falla (disco lleno, carpeta sin permiso), lo pendiente se conserva para el próximo intento.
    private let escribir: (Valor) -> Bool
    private let candado = NSLock()          // protege `valor`, `turno` y `resultado`
    private let escritura = NSLock()        // una escritura a la vez, y en orden
    private var valor: Valor?
    private var turno = 0
    private var resultado: (@Sendable (Bool) -> Void)?

    init(espera: Double = 0.5, cola: DispatchQueue, escribir: @escaping (Valor) -> Bool) {
        self.espera = espera
        self.cola = cola
        self.escribir = escribir
    }

    /// Se llama después de cada escritura, con si salió bien, desde el hilo que escribió (no el principal).
    func alResultado(_ f: (@Sendable (Bool) -> Void)?) {
        candado.lock(); resultado = f; candado.unlock()
    }

    func pedir(_ v: Valor) {
        candado.lock()
        valor = v
        turno += 1
        let mio = turno
        candado.unlock()
        cola.asyncAfter(deadline: .now() + espera) { [weak self] in self?.escribirPendiente(soloSiTurno: mio) }
    }

    /// Escribe ya lo pendiente y cancela lo programado. Devuelve false si la escritura falló (lo pendiente se conserva).
    @discardableResult
    func ahora() -> Bool { escribirPendiente(soloSiTurno: nil) }

    /// Olvida lo pendiente sin escribirlo y cancela lo programado (el editor se cierra sin guardar). Una escritura que ya
    /// empezó termina antes de volver.
    func descartar() {
        escritura.lock(); defer { escritura.unlock() }
        candado.lock(); valor = nil; turno += 1; candado.unlock()
    }

    var pendiente: Bool {
        candado.lock(); defer { candado.unlock() }
        return valor != nil
    }

    /// Toma lo pendiente (si el turno sigue siendo el suyo) y lo escribe, todo dentro del candado de escritura. Si falla,
    /// lo devuelve a pendiente salvo que entretanto haya llegado un valor más nuevo.
    @discardableResult
    private func escribirPendiente(soloSiTurno t: Int?) -> Bool {
        escritura.lock(); defer { escritura.unlock() }
        candado.lock()
        guard t == nil || t == turno, let v = valor else { candado.unlock(); return true }
        valor = nil
        candado.unlock()
        let bien = escribir(v)
        candado.lock()
        if !bien, valor == nil { valor = v }
        let aviso = resultado
        candado.unlock()
        aviso?(bien)
        return bien
    }
}

/// El corazón del modelo del editor, sin interfaz, para que se pueda probar (probar.sh no compila App).
/// ModeloEditor lo envuelve y lo usa solo desde el hilo principal.
///
/// Un paso de deshacer por gesto terminado (diseño 3.9): `cambiar` es un gesto de una vez (una tecla, un número);
/// un arrastre va entre `empezarGesto` y `terminarGesto`, y cada `enGesto` aplica su cambio sobre la copia del comienzo.
/// La salida de exportación no entra en deshacer (decisión 18).
final class EstadoEdicion {
    private(set) var proyecto: Proyecto
    private let guardado: GuardadoDiferido<Proyecto>
    private var pila = PilaDeshacer()
    private var antes: Proyecto?

    init(proyecto: Proyecto, guardado: GuardadoDiferido<Proyecto>) {
        self.proyecto = proyecto
        self.guardado = guardado
    }

    var puedeDeshacer: Bool { pila.puedeDeshacer }
    var puedeRehacer: Bool { pila.puedeRehacer }
    /// Las rutas de imagen del proyecto de ahora, de cada paso de deshacer y de rehacer y del de antes de un gesto:
    /// una copia en `Fondos` que aparece aquí todavía se puede volver a ver.
    var rutasDeImagen: Set<String> {
        var rutas = Set<String>()
        for p in [proyecto] + pila.atras + pila.adelante + (antes.map { [$0] } ?? []) {
            if let ruta = p.estilo.fondo.rutaDeImagen { rutas.insert(ruta) }
        }
        return rutas
    }

    /// Hay un gesto abierto: `empezarGesto` sin su `terminarGesto` (o lo que lo termina: cambiar, deshacer, rehacer, cerrar).
    var hayGesto: Bool { antes != nil }

    /// Un paso de deshacer y guardado diferido; sin cambio real, nada. Si había un gesto abierto, lo termina antes.
    func cambiar(_ cambio: (inout Proyecto) -> Void) {
        terminarGesto()
        var p = proyecto
        cambio(&p)
        guard p != proyecto else { return }
        pila.registrar(antes: proyecto, despues: p)
        proyecto = p
        guardado.pedir(p)
    }

    /// Guarda la copia `antes`. Un gesto abierto se termina primero.
    func empezarGesto() {
        terminarGesto()
        antes = proyecto
    }

    /// Aplica el cambio sobre la copia `antes`, sin paso y sin guardar. Sin gesto abierto, es un `cambiar`.
    func enGesto(_ cambio: (inout Proyecto) -> Void) {
        guard let a = antes else { cambiar(cambio); return }
        var p = a
        cambio(&p)
        proyecto = p
    }

    /// Un paso con `antes` (ninguno si no cambió) y guardado diferido.
    func terminarGesto() {
        guard let a = antes else { return }
        antes = nil
        guard a != proyecto else { return }
        pila.registrar(antes: a, despues: proyecto)
        guardado.pedir(proyecto)
    }

    /// Abandona el gesto abierto: el proyecto vuelve a `antes` (menos la salida, que no es del gesto), sin paso de deshacer
    /// y sin guardar. Sin gesto abierto, no hace nada.
    func cancelarGesto() {
        guard var a = antes else { return }
        antes = nil
        a.salida = proyecto.salida
        proyecto = a
    }

    /// false si no hay paso. Conserva la salida actual.
    func deshacer() -> Bool {
        terminarGesto()
        guard let previo = pila.deshacer(actual: proyecto) else { return false }
        aplicarConSalidaActual(previo)
        return true
    }

    /// false si no hay paso. Conserva la salida actual.
    func rehacer() -> Bool {
        terminarGesto()
        guard let siguiente = pila.rehacer(actual: proyecto) else { return false }
        aplicarConSalidaActual(siguiente)
        return true
    }

    private func aplicarConSalidaActual(_ p: Proyecto) {
        var q = p
        q.salida = proyecto.salida
        q.ultimoVideo = proyecto.ultimoVideo                    // el video exportado tampoco es de un paso
        q.ultimoVideoBytes = proyecto.ultimoVideoBytes
        q.ultimoVideoFecha = proyecto.ultimoVideoFecha
        q.ultimoVideoPaquete = proyecto.ultimoVideoPaquete
        q.audio.gananciasVoz = proyecto.audio.gananciasVoz      // lo medido no es de ningún paso (decisión 17)
        // La versión de la música tampoco es de un paso (decisión 26), pero es de un estilo: solo se conserva si el paso
        // trae la receta del mismo estilo.
        if let v = proyecto.audio.musica?.version, q.audio.musica?.estilo == proyecto.audio.musica?.estilo {
            q.audio.musica?.version = v
        }
        proyecto = q
        guardado.pedir(q)
    }

    /// Sin paso de deshacer (decisión 18); guardado diferido. Un gesto abierto también la recibe en su copia.
    func fijarSalida(_ s: Salida) {
        guard proyecto.salida != s else { return }
        proyecto.salida = s
        antes?.salida = s
        guardado.pedir(proyecto)
    }

    /// Cómo salen los subtítulos al exportar (dibujados, en un .srt): se eligen en la hoja de Exportar, como la salida, y
    /// tampoco son un paso de deshacer.
    func fijarSubtitulosAlExportar(enVideo: Bool, enArchivo: Bool) {
        guard proyecto.dibujaSubtitulos != enVideo || proyecto.escribeSubtitulos != enArchivo else { return }
        proyecto.subtitulosEnVideo = enVideo
        proyecto.subtitulosEnArchivo = enArchivo
        antes?.subtitulosEnVideo = enVideo
        antes?.subtitulosEnArchivo = enArchivo
        guardado.pedir(proyecto)
    }

    /// El último video exportado: sin paso de deshacer, como la salida; guardado diferido. La huella de la 1.1 se borra
    /// (ver `Proyecto.guardar`). Un gesto abierto también lo recibe en su copia.
    func fijarUltimoVideo(_ ruta: String?) {
        var p = proyecto
        p.ultimoVideo = ruta
        p.olvidarHuellaDelVideo()
        guard p != proyecto else { return }
        proyecto = p
        antes?.ultimoVideo = ruta
        antes?.olvidarHuellaDelVideo()
        guardado.pedir(proyecto)
    }

    /// Lo que midió Emparejar volumen: sin paso de deshacer (decisión 17) y con guardado diferido. Deshacer y rehacer lo
    /// conservan, porque solo el interruptor es de un paso. Un gesto abierto también lo recibe en su copia.
    func fijarGananciasVoz(_ g: [GananciaVoz]) {
        guard proyecto.audio.gananciasVoz != g else { return }
        proyecto.audio.gananciasVoz = g
        antes?.audio.gananciasVoz = g
        guardado.pedir(proyecto)
    }

    /// La versión del catálogo con la que se generó la música: sin paso de deshacer (decisión 26) y con guardado
    /// diferido, como las ganancias de Emparejar. Sin receta, nada. Deshacer y rehacer la conservan si la receta del paso es
    /// del mismo estilo; con otro estilo, el paso trae su propia versión. Un gesto abierto también la recibe en su copia.
    func fijarVersionMusica(_ v: Int) {
        guard proyecto.audio.musica != nil, proyecto.audio.musica?.version != v else { return }
        proyecto.audio.musica?.version = v
        antes?.audio.musica?.version = v
        guardado.pedir(proyecto)
    }

    /// Termina un gesto abierto y escribe ya lo pendiente (al cerrar la ventana y al salir de la app).
    func cerrar() {
        terminarGesto()
        guardado.ahora()
    }

    /// Cierra sin guardar (la carpeta se va a la Papelera): el gesto abierto y lo pendiente se olvidan.
    func descartar() {
        antes = nil
        guardado.descartar()
    }

    /// Cada escritura avisa si salió bien (desde la cola del guardado).
    func alResultadoDeGuardar(_ f: (@Sendable (Bool) -> Void)?) { guardado.alResultado(f) }
}

/// Decisión 13: la selección (índice de un pedazo) sigue si el pedazo sigue existiendo; si no, se suelta.
func seleccionTrasCambio(_ i: Int?, contenido: [Pedazo]) -> Int? {
    guard let i, contenido.indices.contains(i) else { return nil }
    return i
}

/// Crea `directorio` solo si `raiz` (la carpeta de la grabación) sigue existiendo: `createDirectory` con carpetas
/// intermedias revive una carpeta que ya se fue a la Papelera. false si no hay `raiz` y no se creó nada.
func crearDirectorioSiExiste(_ directorio: URL, dentroDe raiz: URL) throws -> Bool {
    var esCarpeta: ObjCBool = false
    guard FileManager.default.fileExists(atPath: raiz.path, isDirectory: &esCarpeta), esCarpeta.boolValue else { return false }
    try FileManager.default.createDirectory(at: directorio, withIntermediateDirectories: true)
    return true
}

/// Decisión 6: medio cuadro del proyecto, en segundos. La tolerancia del cuadro quieto y de la nota "Viendo…".
func toleranciaMedioCuadro(fps: Int) -> Double { 0.5 / Double(max(fps, 1)) }

/// Mientras la hoja de atajos está abierta, solo `?` y Esc llegan al editor: el resto no edita detrás de ella.
func teclaPasaConHoja(_ a: AccionTecla) -> Bool {
    switch a {
    case .verAtajos, .soltar: return true
    default: return false
    }
}
