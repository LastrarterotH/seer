import Foundation
import CoreGraphics

/// Marco de la zona grabada en coordenadas globales de macOS (origen abajo a la izquierda), en puntos.
struct MarcoEnTiempo: Codable, Equatable { var t: Double; var marco: CGRect }

extension Coordenadas {
    /// Pasa un rectángulo con origen arriba a la izquierda (CoreGraphics) a coordenadas globales de macOS.
    static func cocoaDesdeCG(_ r: CGRect, altoPrincipal: Double) -> CGRect {
        CGRect(x: r.minX, y: altoPrincipal - r.minY - r.height, width: r.width, height: r.height)
    }

    private static func ordenados(_ marcos: [MarcoEnTiempo]) -> [MarcoEnTiempo] {
        marcos.enumerated().sorted { ($0.element.t, $0.offset) < ($1.element.t, $1.offset) }.map { $0.element }
    }

    /// Convierte cada elemento con el marco vigente en su `t` (el último con `t` menor o igual; antes del primero,
    /// el primero). Con elementos ordenados por tiempo usa un solo cursor hacia adelante; si no lo están, recorre
    /// los marcos para cada uno (mismo resultado).
    private static func convertir<T>(_ xs: [T], marcos: [MarcoEnTiempo], t: (T) -> Double, x: (T) -> Double, y: (T) -> Double,
                                     poner: (inout T, Double, Double) -> Void) -> [T] {
        let o = ordenados(marcos)
        guard !o.isEmpty else { return [] }
        let ordenado = zip(xs, xs.dropFirst()).allSatisfy { t($0) <= t($1) }
        var cursor = 0
        return xs.map { s in
            let ts = t(s)
            if ordenado {
                while cursor + 1 < o.count, o[cursor + 1].t <= ts { cursor += 1 }
            } else {
                cursor = 0
                for (i, m) in o.enumerated() { if m.t <= ts { cursor = i } else { break } }
            }
            let p = aArea(global: CGPoint(x: x(s), y: y(s)), marco: o[cursor].marco)
            var r = s; poner(&r, Double(p.x), Double(p.y)); return r
        }
    }

    static func aArea(_ m: [MuestraMouse], marcos: [MarcoEnTiempo]) -> [MuestraMouse] {
        convertir(m, marcos: marcos, t: { $0.t }, x: { $0.x }, y: { $0.y }) { $0.x = $1; $0.y = $2 }
    }

    static func aArea(_ c: [Clic], marcos: [MarcoEnTiempo]) -> [Clic] {
        convertir(c, marcos: marcos, t: { $0.t }, x: { $0.x }, y: { $0.y }) { $0.x = $1; $0.y = $2 }
    }

    static func aArea(_ d: [Desplazamiento], marcos: [MarcoEnTiempo]) -> [Desplazamiento] {
        convertir(d, marcos: marcos, t: { $0.t }, x: { $0.x }, y: { $0.y }) { $0.x = $1; $0.y = $2 }
    }
}

struct InicioDiario: Codable, Equatable {
    var pantallaInicio: Double
    var anchoPixeles, altoPixeles: Int
    var escala: Double
    var fuente: String
    /// La forma de las esquinas de la ventana grabada (ver `EsquinaVentana`); nil fuera del modo Ventana.
    var esquinaVentana: EsquinaVentana? = nil
}

enum LineaDiario: Codable, Equatable {
    case inicio(InicioDiario)
    case muestras([MuestraMouse])          // coordenadas globales de macOS, t en reloj del sistema
    case clics([Clic])                     // ídem
    case desplazamientos([Desplazamiento]) // ídem
    case marcos([MarcoEnTiempo])
    case pista(nombre: String, inicio: Double)   // "camara", "apps", "microfono", "microfono-2", ...
    case empalme(Double)                   // fin de una pausa: el empalme en tiempo corrido del reloj del sistema
    case marcador(Marcador)                // un momento marcado, t en tiempo corrido del reloj del sistema
}

enum ErrorDiario: LocalizedError, Equatable {
    case sinInicio, sinMarcos
    var errorDescription: String? {
        switch self {
        case .sinInicio: return L("El diario no tiene el inicio de la grabación")
        case .sinMarcos: return L("El diario no tiene el área grabada")
        }
    }
}

/// Diario de eventos de una grabación: un objeto JSON por línea, UTF-8, terminado en salto de línea.
/// Si la app se corta, todo lo anotado (salvo a lo sumo una línea) se puede recuperar.
///
/// Hilos: `anotar` y `cerrar` pueden llamarse desde cualquier hilo; un candado protege las escrituras.
/// Se hace fsync como mucho cada 2 s (y al cerrar).
final class DiarioEventos {
    private let candado = NSLock()
    private var archivo: FileHandle?
    private var ultimoFsync = Date()
    private let codificador = JSONEncoder()
    private var primerFallo: String?

    /// Motivo del primer fallo al escribir una línea (disco lleno, etc.), si lo hubo.
    var falloEscritura: String? { candado.lock(); defer { candado.unlock() }; return primerFallo }

    init(url: URL) throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) { guard fm.createFile(atPath: url.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path]) } }
        let h = try FileHandle(forUpdating: url)
        let fin = try h.seekToEnd()
        if fin > 0 {   // si el archivo quedó cortado a media línea, la siguiente empieza en una línea nueva
            try h.seek(toOffset: fin - 1)
            if try h.read(upToCount: 1) != Data("\n".utf8) { try h.seekToEnd(); try h.write(contentsOf: Data("\n".utf8)) }
        }
        try h.seekToEnd()
        archivo = h
    }

    deinit { cerrar() }

    func anotar(_ l: LineaDiario) {
        guard var datos = try? codificador.encode(l) else { return }
        datos.append(0x0A)
        candado.lock(); defer { candado.unlock() }
        guard let h = archivo else { return }
        do { try h.write(contentsOf: datos) }
        catch { if primerFallo == nil { primerFallo = error.localizedDescription } }
        if Date().timeIntervalSince(ultimoFsync) >= 2 { try? h.synchronize(); ultimoFsync = Date() }
    }

    func cerrar() {
        candado.lock(); defer { candado.unlock() }
        guard let h = archivo else { return }
        try? h.synchronize()
        try? h.close()
        archivo = nil
    }
}

/// Las pistas "microfono-N" (N >= 2) como segmentos "microfono-N.mov", ordenados por N. Nil si no hay ninguna.
private func segmentosDeMicrofono(_ pistas: [String: Double]) -> [SegmentoAudio]? {
    let prefijo = "microfono-"
    let numerados: [(n: Int, inicio: Double)] = pistas.compactMap { nombre, inicio in
        guard nombre.hasPrefix(prefijo), let n = Int(nombre.dropFirst(prefijo.count)), n >= 2 else { return nil }
        return (n, inicio)
    }.sorted { $0.n < $1.n }
    return numerados.isEmpty ? nil : numerados.map { SegmentoAudio(archivo: "\(prefijo)\($0.n).mov", inicio: $0.inicio) }
}

/// Reconstruye los `Eventos` desde el texto de un diario. Salta las líneas que no se pueden leer
/// (la última puede haber quedado cortada). El orden de las líneas no importa; de una misma pista vale la primera.
func armarEventos(diario: String, duracion: Double) throws -> Eventos {
    let decodificador = JSONDecoder()
    var inicio: InicioDiario?
    var muestras: [MuestraMouse] = [], clics: [Clic] = [], desplazamientos: [Desplazamiento] = []
    var marcos: [MarcoEnTiempo] = []
    var pistas: [String: Double] = [:]
    var empalmes: [Double] = []
    var marcadores: [Marcador] = []
    for linea in diario.split(whereSeparator: { $0 == "\n" || $0 == "\r\n" }) {
        guard let l = try? decodificador.decode(LineaDiario.self, from: Data(linea.utf8)) else { continue }
        switch l {
        case .inicio(let i): if inicio == nil { inicio = i }
        case .muestras(let m): muestras += m
        case .clics(let c): clics += c
        case .desplazamientos(let d): desplazamientos += d
        case .marcos(let m): marcos += m
        case .pista(let n, let t): if pistas[n] == nil { pistas[n] = t }
        case .empalme(let e): empalmes.append(e)
        case .marcador(let m): marcadores.append(m)
        }
    }
    guard let ini = inicio else { throw ErrorDiario.sinInicio }
    guard !marcos.isEmpty else { throw ErrorDiario.sinMarcos }
    func relativo<T>(_ xs: [T], _ t: (T) -> Double, _ poner: (inout T, Double) -> Void) -> [T] {
        xs.compactMap { x in
            let r = t(x) - ini.pantallaInicio
            guard r >= 0, r <= duracion else { return nil }
            var y = x; poner(&y, r); return y
        }
    }
    // Se convierte con el marco vigente en el tiempo del reloj del sistema y luego se pasa a tiempo relativo.
    let m = relativo(Coordenadas.aArea(muestras, marcos: marcos), { $0.t }) { $0.t = $1 }
    let d = relativo(Coordenadas.aArea(desplazamientos, marcos: marcos), { $0.t }) { $0.t = $1 }
    let e = relativo(empalmes, { $0 }) { $0 = $1 }.sorted()
    let marcas = relativo(marcadores, { $0.t }) { $0.t = $1 }.sorted { ($0.t, $0.id) < ($1.t, $1.id) }
    // Un botón apretado antes de una pausa y soltado durante ella se suelta en el empalme.
    let c = cerrarClicsEnEmpalmes(relativo(Coordenadas.aArea(clics, marcos: marcos), { $0.t }) { $0.t = $1 }, empalmes: e)
    return Eventos(anchoPixeles: ini.anchoPixeles, altoPixeles: ini.altoPixeles, escala: ini.escala,
                   duracion: duracion, pantallaInicio: ini.pantallaInicio,
                   camaraInicio: pistas["camara"], appsInicio: pistas["apps"], microfonoInicio: pistas["microfono"],
                   microfonoSegmentos: segmentosDeMicrofono(pistas),
                   fuente: ini.fuente, desplazamientos: d, muestras: m, clics: c, empalmes: e.isEmpty ? nil : e,
                   marcadores: marcas.isEmpty ? nil : marcas, esquinaVentana: ini.esquinaVentana)
}
