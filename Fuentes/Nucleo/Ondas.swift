import Foundation
import AVFoundation

// Las ondas de la barra Audio (decisión 14): un pico por centésima de segundo de cada archivo de audio, calculado por
// partes en una cola serial y guardado en `<carpeta>/cache/ondas/<archivo>.picos`.

/// Los picos (0 a 255, `porSegundo` por segundo) de cada archivo de audio, en memoria y en disco. Nada lee un archivo
/// entero: el audio se decodifica de buffer en buffer y la caché de disco pesa 100 bytes por segundo de audio.
/// Se puede usar desde cualquier hilo.
final class CacheOndas: @unchecked Sendable {
    static let porSegundo = 100
    private static let muestrasPorPico = 480            // 48 kHz / 100
    private static let marca: [UInt8] = Array("SOND".utf8)

    private let ubicacion: UbicacionPaquete
    private let origenAparte: URL?
    private var carpeta: URL { ubicacion.url }
    private var origen: URL { origenAparte ?? carpeta }
    private var directorio: URL { carpeta.appendingPathComponent("cache/ondas") }
    private let cola = DispatchQueue(label: "seer.ondas", qos: .utility)
    private let candado = NSLock()                      // protege lo de abajo
    private var memoria: [String: [UInt8]] = [:]
    private var imposibles: Set<String> = []            // los que no se pudieron leer: no se reintentan
    private var contados = 0
    private var cerrada = false
    private var sinDisco = false

    /// Cuántos archivos se calcularon del audio (no cuenta los que salieron de memoria o de disco).
    var calculados: Int { candado.lock(); defer { candado.unlock() }; return contados }

    /// `ubicacion` es la de la grabación y se resuelve en cada uso. El audio se lee de `origen` (por defecto la misma carpeta).
    init(ubicacion: UbicacionPaquete, origen: URL? = nil) {
        self.ubicacion = ubicacion
        origenAparte = origen
    }

    convenience init(carpeta: URL, origen: URL? = nil) { self.init(ubicacion: UbicacionPaquete(fija: carpeta), origen: origen) }

    /// Los picos de memoria o de disco; nunca calcula. Un archivo dañado da nil.
    func picos(_ archivo: String) -> [UInt8]? {
        candado.lock()
        let guardados = memoria[archivo]
        candado.unlock()
        if let guardados { return guardados }
        guard let leidos = leerDeDisco(archivo) else { return nil }
        guardarEnMemoria(archivo, leidos)
        return leidos
    }

    /// Avisa con los picos del archivo, desde la cola serial, cuando ya se pueden leer (también si ya estaban). Lo que no
    /// se puede calcular (falta el archivo, no tiene audio) no avisa.
    func pedir(_ archivo: String, listo: @escaping ([UInt8]) -> Void) {
        candado.lock()
        let cortada = cerrada
        candado.unlock()
        guard !cortada else { return }
        cola.async { [self] in
            if let p = picos(archivo) { listo(p); return }
            candado.lock()
            let rendido = imposibles.contains(archivo) || cerrada
            candado.unlock()
            guard !rendido else { return }
            guard let nuevos = calcular(archivo) else {
                candado.lock(); if !cerrada { imposibles.insert(archivo) }; candado.unlock()
                return
            }
            guardarEnMemoria(archivo, nuevos)
            candado.lock(); contados += 1; candado.unlock()
            escribirEnDisco(archivo, nuevos)
            listo(nuevos)
        }
    }

    /// Corta lo que esté calculando y ignora los pedidos nuevos (se cerró el editor).
    func cerrar() {
        candado.lock()
        cerrada = true
        candado.unlock()
    }

    private var estaCerrada: Bool { candado.lock(); defer { candado.unlock() }; return cerrada }

    // MARK: Cálculo (solo en la cola)

    /// Un pico por cada 480 muestras: `min(255, round(max|x| · 255))`. Con varios canales, el máximo de todos. El último
    /// grupo, si queda a medias, también cuenta.
    private func calcular(_ archivo: String) -> [UInt8]? {
        let asset = AVURLAsset(url: origen.appendingPathComponent(archivo))
        guard let pista = try? esperarAsync({ try await asset.loadTracks(withMediaType: .audio).first }),
              let lector = try? AVAssetReader(asset: asset) else { return nil }
        let salida = AVAssetReaderTrackOutput(track: pista, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false, AVSampleRateKey: 48_000,
        ])
        salida.alwaysCopiesSampleData = false
        guard lector.canAdd(salida) else { return nil }
        lector.add(salida)
        guard lector.startReading() else { return nil }

        var picos: [UInt8] = []
        var maximo: Float = 0, enGrupo = 0
        var trozo = [Float](repeating: 0, count: 8192)
        while !estaCerrada, let buffer = salida.copyNextSampleBuffer() {
            guard let bloque = CMSampleBufferGetDataBuffer(buffer),
                  let formato = CMSampleBufferGetFormatDescription(buffer),
                  let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(formato)?.pointee else { continue }
            let canales = max(Int(asbd.mChannelsPerFrame), 1)
            let total = CMBlockBufferGetDataLength(bloque) / (4 * canales) * canales      // muestras, sin cuadros a medias
            var hecho = 0
            while hecho < total {
                let n = min(trozo.count / canales * canales, total - hecho)
                let estado = trozo.withUnsafeMutableBytes {
                    CMBlockBufferCopyDataBytes(bloque, atOffset: hecho * 4, dataLength: n * 4, destination: $0.baseAddress!)
                }
                guard estado == kCMBlockBufferNoErr else { return nil }
                for k in stride(from: 0, to: n, by: canales) {
                    for c in 0..<canales { maximo = max(maximo, abs(trozo[k + c])) }
                    enGrupo += 1
                    if enGrupo == Self.muestrasPorPico {
                        picos.append(Self.pico(maximo))
                        maximo = 0; enGrupo = 0
                    }
                }
                hecho += n
            }
        }
        guard !estaCerrada, lector.status == .completed else { return nil }
        if enGrupo > 0 { picos.append(Self.pico(maximo)) }
        return picos
    }

    private static func pico(_ x: Float) -> UInt8 { UInt8(min(255, (min(x, 1) * 255).rounded())) }

    // MARK: Memoria y disco

    private func guardarEnMemoria(_ archivo: String, _ picos: [UInt8]) {
        candado.lock(); defer { candado.unlock() }
        memoria[archivo] = picos
    }

    private func ruta(_ archivo: String) -> URL { directorio.appendingPathComponent(archivo + ".picos") }

    /// La marca "SOND", la cantidad de picos (UInt32, little endian) y los picos; un archivo que no cuadra con eso es nil.
    private func leerDeDisco(_ archivo: String) -> [UInt8]? {
        guard let datos = try? Data(contentsOf: ruta(archivo), options: .mappedIfSafe), datos.count >= 8,
              Array(datos.prefix(4)) == Self.marca else { return nil }
        let n = datos.dropFirst(4).prefix(4).enumerated().reduce(0) { $0 | Int($1.element) << (8 * $1.offset) }
        guard datos.count == 8 + n else { return nil }
        return Array(datos.dropFirst(8))
    }

    private func escribirEnDisco(_ archivo: String, _ picos: [UInt8]) {
        candado.lock(); let apagado = sinDisco; candado.unlock()
        guard !apagado else { return }
        var datos = Data(Self.marca)
        withUnsafeBytes(of: UInt32(picos.count).littleEndian) { datos.append(contentsOf: $0) }
        datos.append(contentsOf: picos)
        do {
            // Si la grabación ya se fue a la Papelera, `createDirectory` la revivía con una carpeta fantasma.
            guard try crearDirectorioSiExiste(directorio, dentroDe: carpeta) else { marcarSinDisco(); return }
            try datos.write(to: ruta(archivo), options: .atomic)
        } catch {
            marcarSinDisco()
        }
    }

    private func marcarSinDisco() { candado.lock(); sinDisco = true; candado.unlock() }
}

/// Los picos de un archivo y dónde cae en la grabación: `enVideo` s después de la pantalla, descartando `recorte` s de su comienzo.
struct FuenteOnda { var picos: [UInt8]; var enVideo: Double; var recorte: Double }

/// La altura (0…1) de cada columna: el máximo de las fuentes entre t0 + k·paso y t0 + (k+1)·paso (tiempo de la grabación).
func columnasOnda(_ fuentes: [FuenteOnda], desde t0: Double, paso: Double, columnas: Int) -> [Double] {
    guard columnas > 0 else { return [] }
    var alturas = [Double](repeating: 0, count: columnas)
    guard t0.isFinite, paso.isFinite, paso > 0 else { return alturas }
    let porSegundo = Double(CacheOndas.porSegundo), eps = 1e-9
    for f in fuentes where !f.picos.isEmpty {
        let base = f.recorte - f.enVideo                       // tiempo del archivo = tiempo de la grabación + base
        for k in 0..<columnas {
            let a = (t0 + Double(k) * paso + base) * porSegundo, b = (t0 + Double(k + 1) * paso + base) * porSegundo
            let desde = max(Int((a + eps).rounded(.down)), Int((f.recorte * porSegundo + eps).rounded(.down)), 0)
            let hasta = min(Int((b - eps).rounded(.up)), f.picos.count)
            guard desde < hasta else { continue }
            var m: UInt8 = 0
            for i in desde..<hasta { m = max(m, f.picos[i]) }
            alturas[k] = max(alturas[k], Double(m) / 255)
        }
    }
    return alturas
}

/// Los carriles con audio grabado, en orden (voz, apps): el archivo existe y `eventos` trae su inicio.
func carrilesConAudio(eventos: Eventos, carpeta: URL) -> [Carril] {
    func hay(_ archivo: String, _ inicio: Double?) -> Bool {
        inicio != nil && FileManager.default.fileExists(atPath: carpeta.appendingPathComponent(archivo).path)
    }
    return (hay("microfono.mov", eventos.microfonoInicio) ? [.voz] : [])
        + (hay("audio-apps.mov", eventos.appsInicio) ? [.apps] : [])
}

// MARK: Lo que pinta la barra Audio

/// Los archivos de audio de un carril y cuándo empezó cada uno (reloj del sistema): el micrófono con sus segmentos, o las
/// apps. Los que `eventos` no menciona no están; que el archivo exista lo ve quien pide los picos.
func archivosDeCarril(_ c: Carril, eventos: Eventos) -> [(archivo: String, inicio: Double)] {
    switch c {
    case .voz:
        let primero = eventos.microfonoInicio.map { [("microfono.mov", $0)] } ?? []
        return primero + (eventos.microfonoSegmentos ?? []).map { ($0.archivo, $0.inicio) }
    case .apps:
        return eventos.appsInicio.map { [("audio-apps.mov", $0)] } ?? []
    }
}

/// Las fuentes de onda de un carril: cada archivo con picos disponibles (`picosDe`), puesto donde cae en la grabación
/// (`ubicarAudio`, el mismo cálculo que la exportación y la vista previa).
func fuentesDeOnda(_ c: Carril, eventos: Eventos, picosDe: (String) -> [UInt8]?) -> [FuenteOnda] {
    archivosDeCarril(c, eventos: eventos).compactMap { archivo, inicio in
        guard let picos = picosDe(archivo) else { return nil }
        let u = ubicarAudio(inicio: inicio, pantallaInicio: eventos.pantallaInicio)
        return FuenteOnda(picos: picos, enVideo: u.enVideo, recorte: u.recorte)
    }
}

/// El ancho de una columna de la onda, en puntos: 3, o con 5 pt por cuadro o más (cuadro por cuadro) un tercio de cuadro,
/// de 2 pt como mínimo.
func pasoColumnaOnda(pps: Double, fps: Int) -> Double {
    let porCuadro = pps / Double(max(fps, 1))
    return porCuadro >= VistaLinea.cuadroPorCuadroDesde ? max(2, (porCuadro / 3).rounded()) : 3
}

/// La altura (0…1) de cada columna con el volumen aplicado: `columnasOnda` por la ganancia de `envolvente` en el centro de la
/// columna, sin pasar de 1. La envolvente va en el tiempo de la grabación (`MapaTiempo.identidad`): la onda se queda donde
/// está el sonido y no se mueve con los cortes ni las velocidades.
func ondaConVolumen(_ fuentes: [FuenteOnda], envolvente: Envolvente, desde t0: Double, paso: Double, columnas: Int) -> [Double] {
    let alturas = columnasOnda(fuentes, desde: t0, paso: paso, columnas: columnas)
    return alturas.enumerated().map { k, h in
        min(1, h * envolvente.ganancia(en: t0 + (Double(k) + 0.5) * paso))
    }
}
