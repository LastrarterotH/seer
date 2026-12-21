// La música de fondo en disco: los nombres de sus archivos (decisión 11), el escritor AAC (decisión 12) y el preparador,
// una sola fila para toda la app que genera lo que falta sin trabar la interfaz (decisiones 13 a 15).

import Foundation
import AVFoundation

/// Un archivo de música: la receta (estilo, versión, semilla) y el largo exacto en cuadros a 48 kHz.
/// Vive en `<grabación>/musica/`, y su nombre dice todo eso (decisión 11).
struct ArchivoMusica: Hashable {
    static let carpeta = "musica"
    var estilo: String
    var version: Int
    var semilla: UInt32
    var cuadros: Int

    var segundos: Double { Double(cuadros) / 48_000 }

    private var base: String { "\(estilo)-v\(version)-s\(semilla)-\(cuadros)" }

    /// "lofi-v1-s42-480000.m4a"
    var nombre: String { base + ".m4a" }
    /// "lofi-v1-s42-480000-adelanto.m4a"
    var nombreAdelanto: String { base + "-adelanto.m4a" }
    /// "lofi-v1-s42-480000.parcial-<UUID>.m4a": la extensión va al final porque `AVAudioFile` elige el contenedor por ella.
    func nombreParcial(_ id: UUID) -> String { base + ".parcial-\(id.uuidString).m4a" }
    /// "lofi-v1-s42-480000-adelanto.parcial-<UUID>.m4a"
    func nombreParcialAdelanto(_ id: UUID) -> String { base + "-adelanto.parcial-\(id.uuidString).m4a" }

    /// Estilo, versión y semilla iguales a los de la receta (los cuadros no son de la receta).
    func mismaReceta(_ m: MusicaProyecto) -> Bool {
        estilo == m.estilo && version == m.version && semilla == m.semilla
    }
}

extension ArchivoMusica {
    /// Lee el nombre de un completo; nil con un adelanto, un parcial o cualquier otro nombre.
    init?(nombre: String) {
        guard nombre.hasSuffix(".m4a") else { return nil }
        let base = nombre.dropLast(4)
        guard !base.contains(".") else { return nil }
        let partes = base.split(separator: "-", omittingEmptySubsequences: false)
        let n = partes.count
        guard n >= 4, let cuadros = Int(partes[n - 1]),
              partes[n - 2].hasPrefix("s"), let semilla = UInt32(partes[n - 2].dropFirst()),
              partes[n - 3].hasPrefix("v"), let version = Int(partes[n - 3].dropFirst()) else { return nil }
        let estilo = partes[0..<(n - 3)].joined(separator: "-")
        guard !estilo.isEmpty else { return nil }
        self.init(estilo: estilo, version: version, semilla: semilla, cuadros: cuadros)
        // Descarta las formas raras que `Int` acepta ("+5", "007"): el nombre tiene que ser el que escribiría Seer.
        guard self.nombre == nombre else { return nil }
    }
}

/// Los cuadros a 48 kHz de un video de `duracionFinal` segundos.
func cuadrosMusica(_ duracionFinal: Double) -> Int { Int((duracionFinal * 48_000).rounded()) }

/// Hasta dónde llega el adelanto (decisión 14): `min(D, max(30, cabezal + 60))`; nil si eso es todo el video.
func segundosAdelanto(duracion d: Double, cabezal: Double) -> Double? {
    let p = min(d, max(30, cabezal + 60))
    return p >= d ? nil : p
}

/// El completo de `a` en la carpeta de la grabación, si sirve (`sirveComo`).
func completoMusica(_ a: ArchivoMusica, en carpeta: URL) -> URL? {
    let url = carpeta.appendingPathComponent(ArchivoMusica.carpeta).appendingPathComponent(a.nombre)
    return sirveComo(a, url) ? url : nil
}

/// `url` sirve como el archivo `a`: se lee con `AVAudioFile` y su largo difiere en 48 cuadros o menos de los pedidos
/// (decisión 11).
private func sirveComo(_ a: ArchivoMusica, _ url: URL) -> Bool {
    guard let f = try? AVAudioFile(forReading: url) else { return false }
    return abs(Int(f.length) - a.cuadros) <= 48
}

/// AAC, 48 kHz, estéreo, 256 kb/s con `AVAudioFile`; recibe float32 no intercalado (decisión 12).
final class EscritorMusica {
    private var archivo: AVAudioFile?
    private let bloque: AVAudioPCMBuffer

    init(url: URL) throws {
        let f = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000.0, AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 256_000], commonFormat: .pcmFormatFloat32, interleaved: false)
        guard let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 4096) else {
            throw ErrorPreparador.noSeGuardo
        }
        archivo = f
        bloque = b
    }

    func escribir(_ l: UnsafePointer<Float>, _ r: UnsafePointer<Float>, _ n: Int) throws {
        guard let archivo, let canales = bloque.floatChannelData else { throw ErrorPreparador.noSeGuardo }
        var i = 0
        while i < n {
            let k = min(n - i, Int(bloque.frameCapacity))
            canales[0].update(from: l + i, count: k)
            canales[1].update(from: r + i, count: k)
            bloque.frameLength = AVAudioFrameCount(k)
            try archivo.write(from: bloque)
            i += k
        }
    }

    /// Cierra el archivo (escribe su encabezado). Se puede llamar más de una vez.
    func cerrar() {
        archivo?.close()
        archivo = nil
    }

    deinit { archivo?.close() }
}

/// Quién espera un archivo: un editor abierto o una exportación.
enum InteresadoMusica: Hashable { case editor(UUID), exportacion(UUID) }

/// Lo que el preparador avisa a cada interesado, siempre desde una cola suya y nunca desde la principal.
enum EventoMusica: Equatable { case avance(Double), adelanto(URL, hasta: Double), completo(URL), fallo(String) }

/// `falla` lleva una frase que se puede mostrar después de "Se exportó sin música: "; el detalle va al registro.
enum ErrorPreparador: Error, Equatable { case cancelado, falla(String) }

extension ErrorPreparador {
    static let estiloNoDisponible = ErrorPreparador.falla(L("el estilo de música no está disponible"))
    static let versionNoDisponible = ErrorPreparador.falla(L("esa versión del estilo de música ya no se puede generar"))
    static let faltanMuestras = ErrorPreparador.falla(L("faltan los sonidos de los instrumentos"))
    static let fraseNoSeGenero = L("no se pudo generar la música")
    static let noSeGenero = ErrorPreparador.falla(fraseNoSeGenero)
    static let noSeGuardo = ErrorPreparador.falla(L("no se pudo guardar la música en el disco"))
    static let sinCarpeta = ErrorPreparador.falla(L("la carpeta de la grabación ya no existe"))
}

/// Genera un archivo: entrega bloques (izquierdo, derecho, cuántos) y mira `cancelado` antes de cada uno.
typealias GenerarMusica = (ArchivoMusica, (UnsafePointer<Float>, UnsafePointer<Float>, Int) throws -> Void, () -> Bool) throws -> Void

/// Una fila para toda la app (decisión 13): un render a la vez en una cola serie; los trabajos esperan en orden.
/// Un trabajo es un archivo en una carpeta, con sus interesados. Todo el estado va bajo `candado`; los avisos salen por
/// `colaAvisos`, encolados con el candado tomado para que cada interesado los reciba en el orden en que ocurrieron.
final class PreparadorMusica: @unchecked Sendable {
    static let compartido = PreparadorMusica(generar: {
        try PuenteMusica.generar($0, muestras: PuenteMusica.muestrasDeLaApp, entregar: $1, cancelado: $2)
    })

    /// Un parcial ajeno o un adelanto sin tocar por más de esto se borra al empezar un trabajo (decisión 15).
    static let antiguedadMaxima: TimeInterval = 600
    /// Los completos que quedan en `musica/`, los de fecha más reciente.
    static let completosGuardados = 3
    /// Un parcial tocado hace menos de esto puede ser de un render vivo de otro proceso: la limpieza al cerrar lo deja.
    static let parcialVivo: TimeInterval = 60

    private struct Interes {
        let quien: InteresadoMusica
        let cabezal: Double?
        let aviso: (EventoMusica) -> Void
        var esEditor: Bool { if case .editor = quien { return true } else { return false } }
    }

    private final class Trabajo {
        let archivo: ArchivoMusica
        let carpeta: URL
        var interesados: [Interes]
        /// Sin interesados: salió de `trabajos` y su render, si corre, se corta en el bloque siguiente.
        var cancelado = false
        var avance: Double?
        var adelanto: (url: URL, hasta: Double)?

        init(archivo: ArchivoMusica, carpeta: URL, interes: Interes) {
            self.archivo = archivo
            self.carpeta = carpeta
            interesados = [interes]
        }
    }

    private let generar: GenerarMusica
    private let cola: DispatchQueue
    private let colaAvisos = DispatchQueue(label: "seer.musica.avisos", qos: .userInitiated)
    private let candado = NSLock()                      // protege `trabajos` y el estado de cada trabajo
    private var trabajos: [Trabajo] = []                // en la fila o en curso, sin cancelar
    private var enUso: [String: Int] = [:]              // `retener`: ruta → cuántas exportaciones la retienen

    init(generar: @escaping GenerarMusica,
         cola: DispatchQueue = DispatchQueue(label: "seer.musica", qos: .userInitiated)) {
        self.generar = generar
        self.cola = cola
    }

    /// Decisión 13. Un pedido nuevo de `para` quita su interés de su pedido anterior. Un completo que ya existe avisa
    /// `.completo` enseguida; un trabajo en curso o en la fila suma el interés (un editor que llega tarde recibe el
    /// adelanto ya escrito y el último avance). `cabezal` en tiempo final (solo editores).
    func pedir(_ a: ArchivoMusica, en carpeta: URL, para: InteresadoMusica, cabezal: Double?,
               aviso: @escaping (EventoMusica) -> Void) {
        let hecho = completoMusica(a, en: carpeta)
        let interes = Interes(quien: para, cabezal: cabezal, aviso: aviso)
        let ruta = carpeta.standardizedFileURL.path
        candado.lock()
        defer { candado.unlock() }
        // El trabajo de este mismo archivo, si está en curso o en la fila. Se busca antes de quitar el interés anterior:
        // repetir el pedido en curso no lo deja sin interesados (no se cancela ni empieza de nuevo).
        let existente = hecho == nil
            ? trabajos.first(where: { $0.archivo == a && $0.carpeta.standardizedFileURL.path == ruta }) : nil
        quitar(para, excepto: existente)
        if let hecho {
            colaAvisos.async { aviso(.completo(hecho)) }
            return
        }
        if let t = existente {
            if let i = t.interesados.firstIndex(where: { $0.quien == para }) {
                t.interesados[i] = interes
            } else {
                t.interesados.append(interes)
            }
            let adelanto = interes.esEditor ? t.adelanto : nil
            let avance = t.avance
            if adelanto != nil || avance != nil {
                colaAvisos.async {
                    if let adelanto { aviso(.adelanto(adelanto.url, hasta: adelanto.hasta)) }
                    if let avance { aviso(.avance(avance)) }
                }
            }
            return
        }
        let t = Trabajo(archivo: a, carpeta: carpeta, interes: interes)
        trabajos.append(t)
        cola.async { [self] in correr(t) }
    }

    /// Quita el interés de `i` (al cerrar el editor, al cancelar una exportación). Un trabajo que queda sin interesados
    /// sale de la fila o se cancela, y su parcial se borra.
    func soltar(_ i: InteresadoMusica) {
        candado.lock()
        quitar(i)
        candado.unlock()
    }

    /// Al cerrar el editor: suelta su interés, como `soltar`, y si ya nadie pide nada en `carpeta` encola en la cola serie
    /// `limpiarAlCerrar`. Así lo que sobra no queda para siempre (un adelanto de 2 h pesa unos 213 MB).
    func soltar(_ i: InteresadoMusica, cerrando carpeta: URL) {
        let ruta = carpeta.standardizedFileURL.path
        candado.lock()
        quitar(i)
        let nadie = !trabajos.contains { $0.carpeta.standardizedFileURL.path == ruta }
        candado.unlock()
        guard nadie else { return }
        cola.async { [self] in limpiarAlCerrar(carpeta) }
    }

    /// Para la exportación: pide, espera y devuelve el completo; lanza `.cancelado` si `cancelado()` se vuelve true
    /// (y suelta su interés) o `.falla`. Espera en el hilo de quien llama (semáforo con límite de 50 ms por vuelta), mira
    /// `cancelado()` y entrega el último avance en ese hilo; nunca los llama desde la cola del preparador (decisión 13).
    /// No se llama desde las colas del preparador (ni desde un aviso): esperaría a sí misma.
    func esperar(_ a: ArchivoMusica, en carpeta: URL, para: InteresadoMusica, avance: (Double) -> Void,
                 cancelado: () -> Bool) throws -> URL {
        let caja = CajaEspera()
        pedir(a, en: carpeta, para: para, cabezal: nil, aviso: { caja.recibir($0) })
        var entregado: Double?
        while true {
            _ = caja.senal.wait(timeout: .now() + .milliseconds(50))
            let (ultimo, final) = caja.leer()
            if let ultimo, ultimo != entregado {
                avance(ultimo)
                entregado = ultimo
            }
            switch final {
            case .success(let url)?:
                if entregado != 1 { avance(1) }
                return url
            case .failure(let e)?:
                throw e
            case nil:
                break
            }
            if cancelado() {
                soltar(para)
                throw ErrorPreparador.cancelado
            }
        }
    }

    /// Le pone la fecha de ahora a un completo o a un adelanto (decisión 15): la limpieza borra por antigüedad.
    func usar(_ url: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
    }

    /// La exportación retiene el archivo de música que usa desde que lo recibe hasta terminar (también al cancelar o
    /// fallar): `limpiar` lo salta, aunque quede entre los más viejos. Cada `retener` lleva su `liberar`.
    func retener(_ url: URL) {
        let r = Self.ruta(url)
        candado.lock()
        enUso[r, default: 0] += 1
        candado.unlock()
    }

    func liberar(_ url: URL) {
        let r = Self.ruta(url)
        candado.lock()
        if let n = enUso[r] { enUso[r] = n > 1 ? n - 1 : nil }
        candado.unlock()
    }

    /// true si alguna exportación retiene `url`.
    func retenido(_ url: URL) -> Bool {
        let r = Self.ruta(url)
        candado.lock()
        defer { candado.unlock() }
        return enUso[r] != nil
    }

    /// La ruta con que se comparan los archivos en uso, sin enlaces (/var y /private/var son la misma).
    private static func ruta(_ url: URL) -> String { url.resolvingSymlinksInPath().standardizedFileURL.path }

    // MARK: - interno

    /// Con el candado tomado. `excepto` conserva el interés en ese trabajo.
    private func quitar(_ i: InteresadoMusica, excepto: Trabajo? = nil) {
        for t in trabajos where t !== excepto {
            t.interesados.removeAll { $0.quien == i }
            if t.interesados.isEmpty { t.cancelado = true }
        }
        trabajos.removeAll { $0.cancelado }
    }

    private func estaCancelado(_ t: Trabajo) -> Bool {
        candado.lock()
        defer { candado.unlock() }
        return t.cancelado
    }

    /// Avisa a los interesados de ahora (o solo a los editores) y recuerda el avance y el adelanto para los que lleguen.
    private func avisar(_ t: Trabajo, _ e: EventoMusica, soloEditores: Bool = false) {
        candado.lock()
        defer { candado.unlock() }
        switch e {
        case .avance(let p): t.avance = p
        case .adelanto(let u, let hasta): t.adelanto = (u, hasta)
        default: break
        }
        let avisos = t.interesados.filter { !soloEditores || $0.esEditor }.map(\.aviso)
        if !avisos.isEmpty { colaAvisos.async { for a in avisos { a(e) } } }
    }

    /// El trabajo sale de la fila y sus interesados reciben el aviso final.
    private func terminar(_ t: Trabajo, _ e: EventoMusica) {
        candado.lock()
        defer { candado.unlock() }
        trabajos.removeAll { $0 === t }
        let avisos = t.interesados.map(\.aviso)
        t.interesados = []
        if !avisos.isEmpty { colaAvisos.async { for a in avisos { a(e) } } }
    }

    /// En la cola serie.
    private func correr(_ t: Trabajo) {
        candado.lock()
        let cancelado = t.cancelado
        // El cabezal del primer editor interesado al empezar (decisión 14); sin editores no hay adelanto.
        let cabezal = t.interesados.first(where: \.esEditor).map { $0.cabezal ?? 0 }
        candado.unlock()
        if cancelado { return }
        let hasta = cabezal.flatMap { segundosAdelanto(duracion: t.archivo.segundos, cabezal: $0) }
        do {
            terminar(t, .completo(try preparar(t, adelanto: hasta)))
        } catch {
            if estaCancelado(t) { return }
            if case ErrorPreparador.falla(let frase) = error {
                terminar(t, .fallo(frase))
            } else {
                NSLog("Seer: la música \(t.archivo.nombre) falló: \(error)")
                terminar(t, .fallo(ErrorPreparador.fraseNoSeGenero))
            }
        }
    }

    /// Una pasada: el generador entrega, se escribe el parcial del completo y, hasta `hasta`, el del adelanto; los
    /// parciales se renombran al cerrarse. Los propios se borran al cancelar o fallar (`defer`, como `limpiarVoz`).
    private func preparar(_ t: Trabajo, adelanto hasta: Double?) throws -> URL {
        let a = t.archivo
        let fm = FileManager.default
        if let hecho = completoMusica(a, en: t.carpeta) { return hecho }   // lo dejó otro proceso o un trabajo anterior
        let dir = t.carpeta.appendingPathComponent(ArchivoMusica.carpeta)
        guard try enDisco(t, { try crearDirectorioSiExiste(dir, dentroDe: t.carpeta) }) else {
            NSLog("Seer: la carpeta de la grabación ya no existe; no se genera \(a.nombre)")
            throw ErrorPreparador.sinCarpeta
        }
        limpiar(dir, nuevo: nil)
        let id = UUID()
        let parcial = dir.appendingPathComponent(a.nombreParcial(id))
        let parcialAdelanto = dir.appendingPathComponent(a.nombreParcialAdelanto(id))
        var escritor: EscritorMusica?
        var escritorAdelanto: EscritorMusica?
        defer {
            escritor?.cerrar()
            escritorAdelanto?.cerrar()
            try? fm.removeItem(at: parcial)
            try? fm.removeItem(at: parcialAdelanto)
        }
        let completo = try enDisco(t) { try EscritorMusica(url: parcial) }
        escritor = completo
        let cuadrosAdelanto = hasta.map { cuadrosMusica($0) }
        if cuadrosAdelanto != nil { escritorAdelanto = try enDisco(t) { try EscritorMusica(url: parcialAdelanto) } }
        var escritos = 0
        var centesimos = -1
        try generar(a, { l, r, n in
            try self.enDisco(t) { try completo.escribir(l, r, n) }
            if let ad = escritorAdelanto, let limite = cuadrosAdelanto, let hasta {
                let k = min(n, limite - escritos)
                if k > 0 { try self.enDisco(t) { try ad.escribir(l, r, k) } }
                if escritos + n >= limite {
                    ad.cerrar()
                    escritorAdelanto = nil
                    let destino = dir.appendingPathComponent(a.nombreAdelanto)
                    // Uno viejo con el mismo nombre puede tener otro largo: el nuevo lo reemplaza.
                    try self.enDisco(t) {
                        if fm.fileExists(atPath: destino.path) { try fm.removeItem(at: destino) }
                        try fm.moveItem(at: parcialAdelanto, to: destino)
                    }
                    self.avisar(t, .adelanto(destino, hasta: hasta), soloEditores: true)
                }
            }
            escritos += n
            let c = a.cuadros > 0 ? min(100, escritos * 100 / a.cuadros) : 100
            if c > centesimos {
                centesimos = c
                // Si la grabación se borró, el parcial se fue con ella: no tiene sentido seguir.
                guard fm.fileExists(atPath: parcial.path) else {
                    NSLog("Seer: el parcial de \(a.nombre) desapareció a mitad del render")
                    throw fm.fileExists(atPath: t.carpeta.path) ? ErrorPreparador.noSeGuardo : ErrorPreparador.sinCarpeta
                }
                self.avisar(t, .avance(Double(c) / 100))
            }
        }, { [self] in estaCancelado(t) })
        completo.cerrar()
        escritor = nil
        // Antes del nombre final: un parcial que no sirve (el disco se llenó al cerrar, el generador entregó de menos) se
        // borra, y nunca pasa a completo ni cuenta entre los 3 que quedan.
        guard sirveComo(a, parcial) else {
            NSLog("Seer: el parcial de \(a.nombre) no sirve (se entregaron \(escritos) cuadros); no se guarda")
            try? fm.removeItem(at: parcial)
            throw fm.fileExists(atPath: t.carpeta.path) ? ErrorPreparador.noSeGuardo : ErrorPreparador.sinCarpeta
        }
        let destino = dir.appendingPathComponent(a.nombre)
        try enDisco(t) {
            do {
                try fm.moveItem(at: parcial, to: destino)
            } catch {
                // Si otro proceso ya dejó un completo que sirve, se usa ese y el parcial propio se borra en el `defer`.
                guard fm.fileExists(atPath: destino.path) else { throw error }
                if completoMusica(a, en: t.carpeta) == nil {
                    try fm.removeItem(at: destino)
                    try fm.moveItem(at: parcial, to: destino)
                }
            }
        }
        guard let url = completoMusica(a, en: t.carpeta) else {
            NSLog("Seer: \(a.nombre) quedó con otro largo (se entregaron \(escritos) cuadros)")
            throw ErrorPreparador.noSeGenero
        }
        limpiar(dir, nuevo: url)
        return url
    }

    /// Los errores del disco pasan a una frase; el detalle va al registro.
    private func enDisco<T>(_ t: Trabajo, _ f: () throws -> T) throws -> T {
        do {
            return try f()
        } catch let e as ErrorPreparador {
            throw e
        } catch {
            NSLog("Seer: la música \(t.archivo.nombre) no se pudo guardar: \(error)")
            throw FileManager.default.fileExists(atPath: t.carpeta.path) ? ErrorPreparador.noSeGuardo : ErrorPreparador.sinCarpeta
        }
    }

    /// Decisión 15: borra los parciales y adelantos sin tocar por más de 10 min, y deja los 3 completos de fecha más
    /// reciente (`nuevo`, si se da, siempre queda). Lo que retiene una exportación (`retener`) se salta: no se borra ni
    /// cuenta entre los 3. Es caché: `removeItem`, nunca a la Papelera.
    private func limpiar(_ dir: URL, nuevo: URL?) {
        guard let urls = Self.contenido(dir) else { return }
        let fecha = Self.fecha, borrar = Self.borrar
        candado.lock()
        let retenidos = Set(enUso.keys)
        candado.unlock()
        let ahora = Date()
        var completos: [(url: URL, fecha: Date)] = []
        for u in urls {
            let n = u.lastPathComponent
            guard n.hasSuffix(".m4a"), retenidos.isEmpty || !retenidos.contains(Self.ruta(u)) else { continue }
            if n.contains(".parcial-") || n.hasSuffix("-adelanto.m4a") {
                if ahora.timeIntervalSince(fecha(u)) > Self.antiguedadMaxima { borrar(u) }
            } else if ArchivoMusica(nombre: n) != nil {
                completos.append((u, n == nuevo?.lastPathComponent ? .distantFuture : fecha(u)))
            }
        }
        Self.recortarCompletos(completos)
    }

    /// Deja los `completosGuardados` de fecha más reciente y borra el resto (`removeItem`).
    private static func recortarCompletos(_ completos: [(url: URL, fecha: Date)]) {
        for c in completos.sorted(by: { $0.fecha > $1.fecha }).dropFirst(completosGuardados) { borrar(c.url) }
    }

    /// En la cola serie, al cerrar el editor: borra de `musica/` los adelantos cuyo completo (misma receta y largo) ya sirve
    /// y los parciales que no son de un trabajo vivo, y deja los 3 completos de fecha más reciente (decisión 15; lo que
    /// una exportación retiene se salta, como en `limpiar`, y así lo que `limpiar` dejó de más por un retenido no
    /// sobrevive al cierre). En la cola serie no escribe ningún trabajo de este preparador; un parcial tocado hace menos
    /// de `parcialVivo` puede ser de otro proceso y queda. Es caché: `removeItem`.
    private func limpiarAlCerrar(_ carpeta: URL) {
        guard let urls = Self.contenido(carpeta.appendingPathComponent(ArchivoMusica.carpeta)) else { return }
        candado.lock()
        let retenidos = Set(enUso.keys)
        candado.unlock()
        let ahora = Date()
        let sufijo = "-adelanto.m4a"
        var completos: [(url: URL, fecha: Date)] = []
        for u in urls {
            let n = u.lastPathComponent
            guard n.hasSuffix(".m4a") else { continue }
            if !n.contains(".parcial-"), !n.hasSuffix(sufijo), ArchivoMusica(nombre: n) != nil {
                if !retenidos.contains(Self.ruta(u)) { completos.append((u, Self.fecha(u))) }
            } else if n.contains(".parcial-") {
                if ahora.timeIntervalSince(Self.fecha(u)) > Self.parcialVivo { Self.borrar(u) }
            } else if n.hasSuffix(sufijo), let a = ArchivoMusica(nombre: String(n.dropLast(sufijo.count)) + ".m4a"),
                      completoMusica(a, en: carpeta) != nil {
                Self.borrar(u)
            }
        }
        Self.recortarCompletos(completos)
    }

    /// Los archivos de `dir`, con su fecha de cambio a mano; nil si no se puede leer.
    private static func contenido(_ dir: URL) -> [URL]? {
        try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])
    }

    private static func fecha(_ u: URL) -> Date {
        (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }

    private static func borrar(_ u: URL) {
        do {
            try FileManager.default.removeItem(at: u)
        } catch {
            NSLog("Seer: no se pudo borrar \(u.lastPathComponent) de la música: \(error)")
        }
    }
}

/// Lo que `esperar` recibe desde la cola de avisos y lee en el hilo de quien llama.
private final class CajaEspera: @unchecked Sendable {
    let senal = DispatchSemaphore(value: 0)
    private let candado = NSLock()
    private var avance: Double?
    private var final: Result<URL, ErrorPreparador>?

    func recibir(_ e: EventoMusica) {
        candado.lock()
        switch e {
        case .avance(let p): avance = p
        case .completo(let u): final = .success(u)
        case .fallo(let m): final = .failure(.falla(m))
        case .adelanto: break
        }
        candado.unlock()
        senal.signal()
    }

    func leer() -> (Double?, Result<URL, ErrorPreparador>?) {
        candado.lock()
        defer { candado.unlock() }
        return (avance, final)
    }
}
