// Muestreador: toca instrumentos grabados descritos por un `instrumento.json` (contrato en
// encargo-mixta.md). Las muestras se decodifican una sola vez por render, en el banco de la pieza
// (`BancoMuestras`): las cargas del mismo instrumento con el mismo `unDisparo` comparten sus zonas.
// - Lectura con sinc de ventana Kaiser y tabla polifásica precalculada: 16 puntos a velocidad ≤ 1;
//   si la lectura va más rápida, el corte baja en la misma proporción y el núcleo se ensancha.
// - Capas de velocidad con fundido cruzado de potencia constante; repeticiones alternadas con la
//   semilla de la nota; bucles sin costura; estéreo de la muestra; trémolo y autopan deterministas.
// - En el render no se reserva memoria: punteros, SIMD4 y tablas fijas.

import AVFoundation
import Foundation

// MARK: - Núcleos sinc

/// Banco de núcleos sinc con ventana de Kaiser, uno por velocidad de lectura (en cuartos de
/// semitono, hasta 4×). Cada núcleo tiene `fases` filas; cada fila alterna grupos de 4 coeficientes
/// con sus 4 diferencias respecto de la fila siguiente (interpolación lineal entre fases vecinas,
/// todo contiguo en memoria).
final class TablasSinc {
    static let compartidas = TablasSinc()
    /// Puntos del núcleo a velocidad ≤ 1.
    static let puntosBase = 16
    /// Fases por muestra de origen (2^bitsFase; la lectura usa la fracción en coma fija).
    static let bitsFase = 7
    static let fases = 1 << bitsFase
    /// Velocidad máxima con el corte correcto (24 semitonos sobre la raíz a 48 kHz).
    static let velocidadMaxima = 4.0
    static let pasosPorSemitono = 4
    /// Beta de la ventana de Kaiser.
    static let beta = 8.0
    /// Mitad del núcleo más ancho, en muestras de origen (para el relleno de los búferes).
    static let mitadMaxima = 32

    /// Filas intercaladas [fase][grupo de 4: coeficientes, diferencias], por núcleo (2·T por fila).
    let coef: [UnsafeMutablePointer<Float>]
    let puntos: [Int]
    let velocidades: [Double]

    private init() {
        let pasos = Int((log2(TablasSinc.velocidadMaxima) * 12).rounded()) * TablasSinc.pasosPorSemitono
        var c: [UnsafeMutablePointer<Float>] = []
        var p: [Int] = [], v: [Double] = []
        let P = TablasSinc.fases
        let i0b = TablasSinc.besselI0(TablasSinc.beta)
        for k in 0...pasos {
            let r = pow(2.0, Double(k) / Double(12 * TablasSinc.pasosPorSemitono))
            // media anchura = 8·r muestras de origen, redondeada para que T sea múltiplo de 4
            let T = min(2 * TablasSinc.mitadMaxima, 4 * Int((Double(TablasSinc.puntosBase) * r / 4).rounded(.up)))
            let mitad = Double(T / 2)
            var filas = [[Double]](repeating: [Double](repeating: 0, count: T), count: P + 1)
            for j in 0...P {
                let fi = Double(j) / Double(P)
                var suma = 0.0
                for q in 0..<T {
                    let x = Double(q - (T / 2 - 1)) - fi
                    let u = x / mitad
                    var h = 0.0
                    if abs(u) < 1 {
                        let y = x / r
                        let sinc = abs(y) < 1e-12 ? 1.0 : sin(Double.pi * y) / (Double.pi * y)
                        h = sinc / r * TablasSinc.besselI0(TablasSinc.beta * (1 - u * u).squareRoot()) / i0b
                    }
                    filas[j][q] = h
                    suma += h
                }
                // ganancia 1 en continua en cada fase
                for q in 0..<T { filas[j][q] /= suma }
            }
            let pc = UnsafeMutablePointer<Float>.allocate(capacity: P * 2 * T)
            for j in 0..<P {
                for q in 0..<T {
                    let g = q / 4, m = q % 4
                    pc[j * 2 * T + g * 8 + m] = Float(filas[j][q])
                    pc[j * 2 * T + g * 8 + 4 + m] = Float(filas[j + 1][q] - filas[j][q])
                }
            }
            c.append(pc); p.append(T); v.append(r)
        }
        coef = c; puntos = p; velocidades = v
    }

    /// Núcleo para una velocidad de lectura: el primero cuyo corte (1/r) no deja pasar aliasing.
    func indice(velocidad r: Double) -> Int {
        if r <= 1 { return 0 }
        let k = Int((log2(r) * Double(12 * TablasSinc.pasosPorSemitono) - 1e-9).rounded(.up))
        return min(max(0, k), puntos.count - 1)
    }

    static func besselI0(_ x: Double) -> Double {
        var suma = 1.0, termino = 1.0
        let y = x * x / 4
        var k = 1.0
        while k < 60 {
            termino *= y / (k * k)
            suma += termino
            if termino < suma * 1e-17 { break }
            k += 1
        }
        return suma
    }
}

// MARK: - Instrumento en disco (instrumento.json)

private struct MuestreadorBucleJSON: Decodable {
    var inicio: Int
    var fin: Int
}

private struct MuestreadorZonaJSON: Decodable {
    var archivo: String
    var raiz: Double
    var desde: Int?
    var hasta: Int?
    var vel_desde: Double?
    var vel_hasta: Double?
    var ganancia_db: Double?
    var rr: Int?
    var bucle: MuestreadorBucleJSON?
}

private struct MuestreadorJSON: Decodable {
    var nombre: String?
    var banco: String?
    var licencia: String?
    var frecuencia: Double?
    var canales: Int?
    var liberacion_s: Double?
    var zonas: [MuestreadorZonaJSON]
}

enum ErrorMuestreador: Error, CustomStringConvertible {
    case json(String, String)
    case audio(String, String)
    case sinZonas(String)
    var description: String {
        switch self {
        case .json(let r, let m): return "instrumento.json ilegible (\(r)): \(m)"
        case .audio(let r, let m): return "muestra ilegible (\(r)): \(m)"
        case .sinZonas(let r): return "el instrumento no tiene zonas (\(r))"
        }
    }
}

/// Una muestra decodificada a Float, con relleno de ceros para leer el núcleo sin salirse.
final class ZonaMuestra {
    let archivo: String
    let raiz: Double
    let desde: Int, hasta: Int
    let velDesde: Double, velHasta: Double
    /// Ganancia lineal de la zona (ganancia_db).
    let ganancia: Float
    let rr: Int
    let estereo: Bool
    /// Frecuencia de muestreo del archivo.
    let frecuencia: Double
    /// Cuadros de la muestra.
    let largo: Int
    /// Bucle en cuadros del archivo (fin exclusivo: el cuadro `fin` equivale a `inicio`); -1 sin bucle.
    let bucleInicio: Int, bucleFin: Int
    /// l[n], r[n] válidos para n en -relleno ..< largo + relleno (r == l si es mono).
    let l: UnsafeMutablePointer<Float>
    let r: UnsafeMutablePointer<Float>
    private let base: UnsafeMutablePointer<Float>
    /// Relleno de ceros a cada lado (el núcleo más ancho, entero, más un margen).
    static let relleno = 2 * TablasSinc.mitadMaxima + 8
    /// Margen tras el fin del bucle (la lectura salta de fin + margen a inicio + margen).
    static let margenBucle = TablasSinc.mitadMaxima + 2

    var tieneBucle: Bool { bucleFin > bucleInicio }
    /// Memoria del búfer decodificado.
    let bytes: Int

    /// `usarBucle` es false en los golpes: el bucle se ignora y la cola original queda intacta.
    fileprivate init(_ z: MuestreadorZonaJSON, pcm: AVAudioPCMBuffer, usarBucle: Bool) {
        archivo = z.archivo
        raiz = z.raiz
        let rz = Int(z.raiz.rounded())
        desde = z.desde ?? rz
        hasta = z.hasta ?? rz
        velDesde = z.vel_desde ?? 0
        velHasta = z.vel_hasta ?? 1
        ganancia = Float(dbALineal(z.ganancia_db ?? 0))
        rr = z.rr ?? 1
        frecuencia = pcm.format.sampleRate
        let n = Int(pcm.frameLength)
        largo = n
        let ch = Int(pcm.format.channelCount)
        let datos = pcm.floatChannelData!
        // estéreo solo si los canales difieren (un mono guardado en dos canales se lee una vez)
        var distintos = false
        if ch >= 2 {
            let a = datos[0], b = datos[1]
            for i in 0..<n where a[i] != b[i] { distintos = true; break }
        }
        estereo = distintos
        // bucle: viene en cuadros a 48 kHz; se lleva a cuadros del archivo
        var bi = -1, bf = -1
        if let b = z.bucle, usarBucle {
            let k = frecuencia / FRECUENCIA_MUESTREO
            bi = Int((Double(b.inicio) * k).rounded())
            bf = Int((Double(b.fin) * k).rounded())
            bf = min(bf, n)
            if bi < 0 || bf - bi < 4 * ZonaMuestra.margenBucle { bi = -1; bf = -1 }
        }
        bucleInicio = bi
        bucleFin = bf
        let R = ZonaMuestra.relleno
        // con bucle, tras `fin` va la continuación periódica (inicio, inicio+1...) hasta fin + margen + R
        let util = bf > bi ? max(n, bf + ZonaMuestra.margenBucle + R) : n
        let porCanal = util + 2 * R
        let canales = distintos ? 2 : 1
        bytes = porCanal * canales * 4
        base = UnsafeMutablePointer<Float>.allocate(capacity: porCanal * canales)
        base.initialize(repeating: 0, count: porCanal * canales)
        l = base + R
        r = distintos ? base + porCanal + R : l
        for c in 0..<canales {
            let destino = c == 0 ? l : r
            let origen = datos[min(c, ch - 1)]
            destino.update(from: origen, count: n)
            if bf > bi {
                let L = bf - bi
                for k in 0..<(util - bf) { destino[bf + k] = destino[bi + k % L] }
            } else if n > 96 {
                // seguro contra un clic si la muestra no termina en silencio (fundido de 2 ms)
                var pico: Float = 0
                for k in (n - 96)..<n { pico = max(pico, abs(destino[k])) }
                if pico > 1e-4 {
                    for k in 0..<96 {
                        let g = Float(0.5 + 0.5 * cos(Double.pi * Double(k + 1) / 96))
                        destino[n - 96 + k] *= g
                    }
                }
            }
        }
    }

    deinit { base.deallocate() }
}

// MARK: - Banco de muestras

/// Lo que un instrumento trae de disco: los datos de su `instrumento.json` y sus zonas ya preparadas.
/// No cambia después de crearse, así que varias cargas del mismo instrumento lo comparten.
final class InstrumentoEnDisco {
    let nombre: String?
    let banco: String?
    let licencia: String?
    /// `liberacion_s` del JSON, tal cual.
    let liberacion: Double?
    let zonas: [ZonaMuestra]

    /// Lee `instrumento.json` y decodifica cada archivo una sola vez, en el orden del JSON. El PCM de
    /// un archivo se suelta apenas se copió a la última zona que lo usa, y cada decodificación va en
    /// un `autoreleasepool`: además de las zonas, nunca queda en memoria más de un archivo decodificado.
    init(carpeta: String, usarBucle: Bool) throws {
        let rutaJSON = (carpeta as NSString).appendingPathComponent("instrumento.json")
        let desc: MuestreadorJSON
        do {
            let datos = try Data(contentsOf: URL(fileURLWithPath: rutaJSON))
            desc = try JSONDecoder().decode(MuestreadorJSON.self, from: datos)
        } catch {
            throw ErrorMuestreador.json(rutaJSON, "\(error)")
        }
        if desc.zonas.isEmpty { throw ErrorMuestreador.sinZonas(rutaJSON) }
        nombre = desc.nombre
        banco = desc.banco
        licencia = desc.licencia
        liberacion = desc.liberacion_s
        // la última zona que usa cada archivo: ahí se suelta su PCM
        var ultimoUso: [String: Int] = [:]
        for (i, z) in desc.zonas.enumerated() { ultimoUso[z.archivo] = i }
        var leidos: [String: AVAudioPCMBuffer] = [:]
        var zs: [ZonaMuestra] = []
        zs.reserveCapacity(desc.zonas.count)
        for (i, z) in desc.zonas.enumerated() {
            try autoreleasepool {
                let pcm = try leidos[z.archivo]
                    ?? InstrumentoEnDisco.decodificar((carpeta as NSString).appendingPathComponent(z.archivo))
                zs.append(ZonaMuestra(z, pcm: pcm, usarBucle: usarBucle))
                leidos[z.archivo] = ultimoUso[z.archivo] == i ? nil : pcm
            }
        }
        zonas = zs
    }

    /// Un archivo entero a Float no intercalado, con su frecuencia y sus canales.
    private static func decodificar(_ ruta: String) throws -> AVAudioPCMBuffer {
        do {
            let f = try AVAudioFile(forReading: URL(fileURLWithPath: ruta), commonFormat: .pcmFormatFloat32,
                                    interleaved: false)
            guard let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat,
                                           frameCapacity: AVAudioFrameCount(max(1, f.length))) else {
                throw ErrorMuestreador.audio(ruta, "sin memoria para \(f.length) cuadros")
            }
            try Muestreador.leerCompleto(f, en: b)
            return b
        } catch let e as ErrorMuestreador {
            throw e
        } catch {
            throw ErrorMuestreador.audio(ruta, "\(error)")
        }
    }
}

/// Un banco por render (decisión 6 del plan 6): guarda las zonas ya preparadas con la clave (carpeta del
/// instrumento, `unDisparo`). Las zonas dependen solo del JSON, del PCM y de `usarBucle`, que es
/// `!unDisparo`; por eso las cuatro cargas de la batería del lo-fi (bombo, caja, barrido y charles, todas
/// con `unDisparo`) decodifican una sola vez. Vive en la `Pieza` y se suelta con ella al volver `generar`.
/// Un estilo que cargue el mismo instrumento con otros ajustes de zona tendría que sumarlos a la clave.
/// Con `compartirEntreRenders` encendido (solo las herramientas de medición), los instrumentos quedan además
/// en un almacén del proceso.
final class BancoMuestras {
    private struct Clave: Hashable {
        let carpeta: String
        let unDisparo: Bool
    }

    private var instrumentos: [Clave: InstrumentoEnDisco] = [:]

    /// Solo para las herramientas de medición: con `true`, los instrumentos decodificados quedan en un
    /// almacén del proceso y los renders siguientes los reutilizan en vez de decodificar otra vez. El
    /// decodificador del sistema (AAC) no siempre entrega los mismos bits en dos decodificaciones del
    /// mismo proceso (diferencias de unos -135 dBFS), y los controles de determinismo y de comienzo
    /// comparan renders enteros. Seer y `musica-cli` lo dejan en `false` (no retienen memoria entre renders).
    nonisolated(unsafe) static var compartirEntreRenders = false
    private static let cerrojo = NSLock()
    nonisolated(unsafe) private static var delProceso: [Clave: InstrumentoEnDisco] = [:]

    /// Las zonas del instrumento: las del banco si ya se cargaron con la misma clave; si no, de disco.
    func instrumento(carpeta: String, unDisparo: Bool) throws -> InstrumentoEnDisco {
        let clave = Clave(carpeta: carpeta, unDisparo: unDisparo)
        if let ya = instrumentos[clave] { return ya }
        if BancoMuestras.compartirEntreRenders {
            BancoMuestras.cerrojo.lock()
            defer { BancoMuestras.cerrojo.unlock() }
            if let ya = BancoMuestras.delProceso[clave] { instrumentos[clave] = ya; return ya }
            let nuevo = try InstrumentoEnDisco(carpeta: carpeta, usarBucle: !unDisparo)
            BancoMuestras.delProceso[clave] = nuevo
            instrumentos[clave] = nuevo
            return nuevo
        }
        let nuevo = try InstrumentoEnDisco(carpeta: carpeta, usarBucle: !unDisparo)
        instrumentos[clave] = nuevo
        return nuevo
    }
}

/// Una capa de velocidad para una nota: sus zonas ordenadas por repetición alternada.
struct CapaMuestra {
    var velDesde: Double
    var velHasta: Double
    var zonas: [Int]
    var centro: Double { 0.5 * (velDesde + velHasta) }
}

// MARK: - Muestreador

/// Ajustes del muestreador. Todo es opcional; los valores por defecto sirven para teclas y cuerdas.
struct AjustesMuestreador {
    /// Ganancia general en dB sobre las muestras (con -6, una nota fuerte queda cerca de -9 dBFS de pico).
    var ganancia: Double = -6
    /// dB que separan la velocidad 1 de la 0 (además del cambio de capa).
    var rangoVelocidad: Double = 12
    /// Ancho del fundido cruzado entre capas: 0 = cambio seco; 1 = de centro a centro de capa.
    var fundidoCapas: Double = 0.6
    /// Microataque en s (2 ms; más largo para cuerdas que entran suave).
    var ataque: Double = 0.002
    /// Liberación (T60 s); nil = `liberacion_s` del instrumento.
    var liberacion: Double? = nil
    /// Golpes (batería): la muestra suena entera, la duración de la nota no la corta y no hay bucles.
    var unDisparo = false
    /// Grupos de notas que se apagan entre sí, por ejemplo [[42, 46]] para el charles.
    var gruposDeCorte: [[Int]] = []
    /// Fundido al robar o cortar una voz, en s (5 a 10 ms).
    var corte: Double = 0.008
    /// Ancho estéreo de las muestras estéreo (1 = el original, 0 = mono).
    var ancho: Double = 1
    /// Paneo según la altura: graves a la izquierda y agudos a la derecha (0 = apagado; 0,3 como el piano FM).
    var panPorAltura: Double = 0
    /// Trémolo de amplitud (profundidad 0...1) y autopan (0...1), con su frecuencia en Hz.
    var tremolo: Double = 0
    var frecuenciaTremolo: Double = 4.2
    var autopan: Double = 0
    var frecuenciaAutopan: Double = 4.2
    /// Fase inicial de los dos LFO, en ciclos (la fase depende solo del cuadro absoluto).
    var faseLFO: Double = 0
}

/// Instrumento de muestras. `Muestreador(carpeta:banco:)` toma del banco las zonas del instrumento (el
/// banco lee `instrumento.json` y decodifica las muestras la primera vez).
final class Muestreador: InstrumentoPolifonico {
    let ajustes: AjustesMuestreador
    let carpeta: String
    let nombre: String, banco: String, licencia: String
    /// `liberacion_s` del instrumento.json.
    let liberacionInstrumento: Double
    let zonas: [ZonaMuestra]
    /// Capas por nota MIDI (0...127), ya ordenadas por velocidad.
    let mapa: [[CapaMuestra]]
    /// Grupo de corte de cada nota (-1 = ninguno).
    let grupoDeNota: [Int]
    /// Potencia de cada zona en sus primeros 0,4 s y correlación entre zonas de capas vecinas
    /// (matriz zonas × zonas): con ellas el fundido entre capas mantiene de verdad la potencia,
    /// también cuando las dos grabaciones están en fase.
    let potencia: [Double]
    let correlacion: [Double]
    /// Profundidades del trémolo y del autopan (automatizables).
    let profundidadTremolo: Parametro
    let profundidadAutopan: Parametro
    let tablas = TablasSinc.compartidas

    init(carpeta: String, _ ajustes: AjustesMuestreador = AjustesMuestreador(), polifonia: Int = 32,
         banco bancoMuestras: BancoMuestras) throws {
        self.ajustes = ajustes
        self.carpeta = carpeta
        // zonas del banco: decodificadas una vez por archivo y en el orden del JSON
        let disco = try bancoMuestras.instrumento(carpeta: carpeta, unDisparo: ajustes.unDisparo)
        nombre = disco.nombre ?? (carpeta as NSString).lastPathComponent
        banco = disco.banco ?? ""
        licencia = disco.licencia ?? ""
        liberacionInstrumento = max(0.02, disco.liberacion ?? 0.3)
        let zs = disco.zonas
        zonas = zs
        // mapa nota → capas → zonas (por rr)
        var m: [[CapaMuestra]] = []
        for n in 0..<128 {
            var idx = zs.indices.filter { zs[$0].desde <= n && n <= zs[$0].hasta }
            if idx.isEmpty && !ajustes.unDisparo {
                // fuera de rango: las zonas más cercanas (en golpes no: otra nota sería otro tambor)
                func distancia(_ z: ZonaMuestra) -> Int { n < z.desde ? z.desde - n : n - z.hasta }
                let mejor = zs.map(distancia).min() ?? 0
                idx = zs.indices.filter { distancia(zs[$0]) == mejor }
            }
            var capas: [CapaMuestra] = []
            for i in idx {
                if let k = capas.firstIndex(where: { $0.velDesde == zs[i].velDesde && $0.velHasta == zs[i].velHasta }) {
                    capas[k].zonas.append(i)
                } else {
                    capas.append(CapaMuestra(velDesde: zs[i].velDesde, velHasta: zs[i].velHasta, zonas: [i]))
                }
            }
            for k in capas.indices { capas[k].zonas.sort { (zs[$0].rr, $0) < (zs[$1].rr, $1) } }
            capas.sort { ($0.velDesde, $0.velHasta) < ($1.velDesde, $1.velHasta) }
            m.append(capas)
        }
        mapa = m
        // potencia y correlación de las capas vecinas (misma raíz y misma frecuencia de muestreo)
        let nz = zs.count
        let ventana = { (z: ZonaMuestra) in min(z.largo, Int(0.4 * z.frecuencia)) }
        var pot = [Double](repeating: 0, count: nz)
        for (i, z) in zs.enumerated() {
            var a = 0.0
            for k in 0..<ventana(z) { a += Double(z.l[k] * z.l[k] + z.r[k] * z.r[k]) }
            pot[i] = a * Double(z.ganancia * z.ganancia)
        }
        var cor = [Double](repeating: 0, count: nz * nz)
        for capas in m where capas.count > 1 {
            for k in 0..<(capas.count - 1) {
                for i in capas[k].zonas {
                    for j in capas[k + 1].zonas where cor[i * nz + j] == 0 {
                        let a = zs[i], b = zs[j]
                        if abs(a.raiz - b.raiz) > 0.01 || a.frecuencia != b.frecuencia { continue }
                        var x = 0.0, pa = 0.0, pb = 0.0
                        for q in 0..<min(ventana(a), ventana(b)) {
                            x += Double(a.l[q] * b.l[q] + a.r[q] * b.r[q])
                            pa += Double(a.l[q] * a.l[q] + a.r[q] * a.r[q])
                            pb += Double(b.l[q] * b.l[q] + b.r[q] * b.r[q])
                        }
                        let rho = pa > 0 && pb > 0 ? min(1, max(-0.5, x / (pa * pb).squareRoot())) : 0
                        cor[i * nz + j] = rho
                        cor[j * nz + i] = rho
                    }
                }
            }
        }
        potencia = pot
        correlacion = cor
        var g = [Int](repeating: -1, count: 128)
        for (k, grupo) in ajustes.gruposDeCorte.enumerated() {
            for n in grupo where n >= 0 && n < 128 { g[n] = k }
        }
        grupoDeNota = g
        profundidadTremolo = Parametro(ajustes.tremolo)
        profundidadAutopan = Parametro(ajustes.autopan)
        super.init(polifonia: polifonia)
    }

    /// Lee el archivo entero por partes (una sola llamada a `read` puede entregar menos cuadros).
    static func leerCompleto(_ f: AVAudioFile, en b: AVAudioPCMBuffer) throws {
        let total = Int(f.length)
        let parte: AVAudioFrameCount = 65536
        guard let tramo = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: parte) else {
            throw ErrorMuestreador.audio(f.url.path, "sin memoria")
        }
        let ch = Int(f.processingFormat.channelCount)
        var hecho = 0
        f.framePosition = 0
        while hecho < total {
            try f.read(into: tramo, frameCount: min(parte, AVAudioFrameCount(total - hecho)))
            let n = Int(tramo.frameLength)
            if n == 0 { break }
            for c in 0..<ch { (b.floatChannelData![c] + hecho).update(from: tramo.floatChannelData![c], count: n) }
            hecho += n
        }
        b.frameLength = AVAudioFrameCount(hecho)
    }

    /// Como el init, pero una falla sale como `ErrorMusica.muestras` con el motivo.
    static func cargar(_ carpeta: String, _ ajustes: AjustesMuestreador = AjustesMuestreador(),
                       polifonia: Int = 32, banco: BancoMuestras) throws -> Muestreador {
        do {
            return try Muestreador(carpeta: carpeta, ajustes, polifonia: polifonia, banco: banco)
        } catch {
            throw ErrorMusica.muestras("\(error)")
        }
    }

    /// Memoria de las muestras decodificadas, en MB.
    var megabytes: Double { Double(zonas.reduce(0) { $0 + $1.bytes }) / 1_048_576 }

    /// Una línea con lo cargado.
    var resumen: String {
        let notas = Set(zonas.map { Int($0.raiz.rounded()) }).count
        let capas = mapa.map { $0.count }.max() ?? 0
        let bucles = zonas.filter { $0.tieneBucle }.count
        let est = zonas.filter { $0.estereo }.count
        return "\(nombre): \(zonas.count) zonas, \(notas) raíces, hasta \(capas) capas, \(bucles) con bucle, \(est) estéreo, " + String(format: "%.1f MB en memoria", megabytes)
    }

    override var parametros: [Parametro] { [profundidadTremolo, profundidadAutopan] }

    override func crearVoz() -> Voz { VozMuestreador(self) }

    override func recibir(_ e: EventoNota, desfase: Int) {
        // grupos de corte: la nota nueva apaga las del mismo grupo (charles abierto y cerrado)
        let n = min(127, max(0, Int(e.tono.rounded())))
        let g = grupoDeNota[n]
        if g >= 0 {
            for v in voces where v.activa && !v.cortada {
                if let vm = v as? VozMuestreador, vm.grupo == g { v.cortar(desfase: desfase) }
            }
        }
        super.recibir(e, desfase: desfase)
    }

    override func postProceso(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int, _ muestra0: Int) {
        let fs = FRECUENCIA_MUESTREO
        let t0 = Double(muestra0) / fs, t1 = Double(muestra0 + n) / fs
        let dt0 = Float(min(1, max(0, profundidadTremolo.valor(en: t0))))
        let dt1 = Float(min(1, max(0, profundidadTremolo.valor(en: t1))))
        let da0 = Float(min(1, max(0, profundidadAutopan.valor(en: t0))))
        let da1 = Float(min(1, max(0, profundidadAutopan.valor(en: t1))))
        if dt0 == 0 && dt1 == 0 && da0 == 0 && da1 == 0 { return }
        let tabla = TablaSeno.compartida.p
        let s2 = Float(2.0.squareRoot())
        let fT = ajustes.frecuenciaTremolo / fs, fA = ajustes.frecuenciaAutopan / fs
        let f0 = ajustes.faseLFO
        let inv = 1 / Float(n)
        for i in 0..<n {
            // la fase sale del cuadro absoluto: no depende de lo renderizado antes
            let m = Double(muestra0 + i)
            let u = Float(i) * inv
            let dt = dt0 + (dt1 - dt0) * u, da = da0 + (da1 - da0) * u
            var gl: Float = 1, gr: Float = 1
            if dt > 0 {
                let g = 1 - dt * (0.5 + 0.5 * senoT(tabla, f0 + m * fT))
                gl = g
                gr = g
            }
            if da > 0 {
                let th = 0.125 + 0.125 * Double(da * senoT(tabla, f0 + 0.25 + m * fA))
                gl *= senoT(tabla, th + 0.25) * s2
                gr *= senoT(tabla, th) * s2
            }
            l[i] *= gl
            r[i] *= gr
        }
    }
}

// MARK: - Voz del muestreador

/// Lectura de una zona: posición en coma fija 32.32 (cuadros del archivo), núcleo sinc y bucle.
private struct LectorMuestra {
    var activo = false
    var pos: UInt64 = 0
    var inc: UInt64 = 0
    var coef: UnsafeMutablePointer<Float>
    var puntos = 16
    var l: UnsafeMutablePointer<Float>
    var r: UnsafeMutablePointer<Float>
    var estereo = false
    /// Sin bucle: posición donde termina (largo + media anchura). Con bucle: el máximo.
    var fin: UInt64 = .max
    /// Con bucle: posición de salto (fin del bucle + margen) y largo del bucle. Sin bucle: el máximo y 0.
    var salto: UInt64 = .max
    var largoBucle: UInt64 = 0
    var g: Float = 0

    init(_ t: TablasSinc, _ z: UnsafeMutablePointer<Float>) {
        coef = t.coef[0]
        l = z
        r = z
    }
}

/// Uno en coma fija 32.32.
private let UNO_FIJO = 4_294_967_296.0

@inline(__always) private func cargar4(_ p: UnsafeMutablePointer<Float>) -> SIMD4<Float> {
    UnsafeRawPointer(p).loadUnaligned(as: SIMD4<Float>.self)
}

/// Lee `n` cuadros de una zona (sinc polifásico con interpolación lineal entre fases) y los suma
/// en (bl, br). Si la muestra termina, el lector queda inactivo y el resto del bloque no suma nada.
@inline(__always) private func leerBloque(_ a: inout LectorMuestra, _ bl: UnsafeMutablePointer<Float>,
                                          _ br: UnsafeMutablePointer<Float>, _ n: Int) {
    var pos = a.pos
    let inc = a.inc, salto = a.salto, largoBucle = a.largoBucle, fin = a.fin
    let T = a.puntos, fila = 2 &* T, mitad = T / 2 &- 1
    let coef = a.coef, l = a.l, r = a.r
    let g = SIMD4<Float>(repeating: a.g)
    // fase: los bits altos de la fracción eligen la fila; los demás, la mezcla entre filas vecinas
    let bitsFase = UInt64(32 - TablasSinc.bitsFase)
    let escala = Float(1.0 / Double(UInt64(1) << bitsFase))
    let mascara: UInt64 = (1 << bitsFase) - 1
    var i = 0
    if a.estereo {
        while i < n {
            let fr = pos & 0xFFFF_FFFF
            let t = SIMD4<Float>(repeating: Float(fr & mascara) * escala)
            let c = coef + Int(truncatingIfNeeded: fr >> bitsFase) &* fila
            let o = Int(truncatingIfNeeded: pos >> 32) &- mitad
            let xl = l + o, xr = r + o
            // dos acumuladores por canal para no encadenar todas las sumas
            var sl = SIMD4<Float>(), sr = SIMD4<Float>(), ul = SIMD4<Float>(), ur = SIMD4<Float>()
            var k = 0
            while k &+ 8 <= T {
                let w0 = cargar4(c + 2 &* k).addingProduct(cargar4(c + (2 &* k &+ 4)), t)
                let w1 = cargar4(c + (2 &* k &+ 8)).addingProduct(cargar4(c + (2 &* k &+ 12)), t)
                sl = sl.addingProduct(w0, cargar4(xl + k))
                sr = sr.addingProduct(w0, cargar4(xr + k))
                ul = ul.addingProduct(w1, cargar4(xl + (k &+ 4)))
                ur = ur.addingProduct(w1, cargar4(xr + (k &+ 4)))
                k &+= 8
            }
            if k < T {
                let w = cargar4(c + 2 &* k).addingProduct(cargar4(c + (2 &* k &+ 4)), t)
                sl = sl.addingProduct(w, cargar4(xl + k))
                sr = sr.addingProduct(w, cargar4(xr + k))
            }
            bl[i] += ((sl + ul) * g).sum()
            br[i] += ((sr + ur) * g).sum()
            pos &+= inc
            if pos >= salto { pos &-= largoBucle }
            i &+= 1
            if pos >= fin { a.activo = false; break }
        }
    } else {
        while i < n {
            let fr = pos & 0xFFFF_FFFF
            let t = SIMD4<Float>(repeating: Float(fr & mascara) * escala)
            let c = coef + Int(truncatingIfNeeded: fr >> bitsFase) &* fila
            let xl = l + (Int(truncatingIfNeeded: pos >> 32) &- mitad)
            var sl = SIMD4<Float>(), ul = SIMD4<Float>()
            var k = 0
            while k &+ 8 <= T {
                let w0 = cargar4(c + 2 &* k).addingProduct(cargar4(c + (2 &* k &+ 4)), t)
                let w1 = cargar4(c + (2 &* k &+ 8)).addingProduct(cargar4(c + (2 &* k &+ 12)), t)
                sl = sl.addingProduct(w0, cargar4(xl + k))
                ul = ul.addingProduct(w1, cargar4(xl + (k &+ 4)))
                k &+= 8
            }
            if k < T {
                let w = cargar4(c + 2 &* k).addingProduct(cargar4(c + (2 &* k &+ 4)), t)
                sl = sl.addingProduct(w, cargar4(xl + k))
            }
            let x = ((sl + ul) * g).sum()
            bl[i] += x
            br[i] += x
            pos &+= inc
            if pos >= salto { pos &-= largoBucle }
            i &+= 1
            if pos >= fin { a.activo = false; break }
        }
    }
    a.pos = pos
}

final class VozMuestreador: Voz {
    unowned let inst: Muestreador
    /// Nota (redondeada) y grupo de corte de lo que suena.
    private(set) var nota = 0
    private(set) var grupo = -1
    private var la: LectorMuestra
    private var lb: LectorMuestra
    private var gl: Float = 1, gr: Float = 1
    private var anchoM: Float = 1
    private var cortando = false
    private var pasoCorte = 0
    private var largoCorte = 384
    private let bl = UnsafeMutablePointer<Float>.allocate(capacity: Pieza.bloque)
    private let br = UnsafeMutablePointer<Float>.allocate(capacity: Pieza.bloque)

    deinit {
        bl.deallocate()
        br.deallocate()
    }

    init(_ inst: Muestreador) {
        self.inst = inst
        let z = inst.zonas[0].l
        la = LectorMuestra(inst.tablas, z)
        lb = LectorMuestra(inst.tablas, z)
    }

    override var unDisparo: Bool { inst.ajustes.unDisparo }

    private func configurar(_ a: inout LectorMuestra, _ zi: Int, _ tono: Double, _ ganancia: Double) {
        let z = inst.zonas[zi]
        let t = inst.tablas
        // velocidad de lectura = 2^((tono - raíz)/12) · (frecuencia de la muestra / 48000)
        let vel = pow(2.0, (tono - z.raiz) / 12) * z.frecuencia / FRECUENCIA_MUESTREO
        let k = t.indice(velocidad: vel)
        a.coef = t.coef[k]
        a.puntos = t.puntos[k]
        a.pos = 0
        a.inc = UInt64((vel * UNO_FIJO).rounded())
        a.l = z.l
        a.r = z.r
        a.estereo = z.estereo
        a.g = Float(ganancia) * z.ganancia
        if z.tieneBucle && !inst.ajustes.unDisparo {
            a.fin = .max
            a.salto = UInt64(z.bucleFin + ZonaMuestra.margenBucle) << 32
            a.largoBucle = UInt64(z.bucleFin - z.bucleInicio) << 32
        } else {
            a.fin = UInt64(z.largo + a.puntos / 2) << 32
            a.salto = .max
            a.largoBucle = 0
        }
        a.activo = true
    }

    override func iniciar(_ e: EventoNota) {
        let aj = inst.ajustes
        let n = min(127, max(0, Int(e.tono.rounded())))
        nota = n
        grupo = inst.grupoDeNota[n]
        la.activo = false
        lb.activo = false
        cortando = false
        pasoCorte = 0
        largoCorte = max(240, min(480, Int(aj.corte * FRECUENCIA_MUESTREO)))
        env.configurar(ataque: max(0.001, aj.ataque), caida: 1, sostenido: 1,
                       liberacion: aj.liberacion ?? inst.liberacionInstrumento)
        env.disparar()
        let capas = inst.mapa[n]
        if capas.isEmpty {
            activa = false
            return
        }
        let v = min(1, max(0, e.velocidad))
        // capa que contiene la velocidad (o la de centro más cercano)
        var k = 0
        var mejor = Double.infinity
        for (i, c) in capas.enumerated() {
            if v >= c.velDesde && v <= c.velHasta { k = i; break }
            let d = abs(v - c.centro)
            if d < mejor { mejor = d; k = i }
        }
        // fundido cruzado de potencia constante con la capa vecina, cerca del borde
        var bajo = k, alto = -1, u = 0.0
        let f = min(1, max(0, aj.fundidoCapas))
        if f > 0 {
            if k + 1 < capas.count {
                let b = 0.5 * (capas[k].velHasta + capas[k + 1].velDesde)
                let w = f * min(b - capas[k].centro, capas[k + 1].centro - b)
                if w > 0 && v > b - w { bajo = k; alto = k + 1; u = (v - (b - w)) / (2 * w) }
            }
            if alto < 0 && k > 0 {
                let b = 0.5 * (capas[k - 1].velHasta + capas[k].velDesde)
                let w = f * min(b - capas[k - 1].centro, capas[k].centro - b)
                if w > 0 && v < b + w { bajo = k - 1; alto = k; u = (v - (b - w)) / (2 * w) }
            }
        }
        u = min(1, max(0, u))
        // repetición alternada: sale solo de la semilla de la nota
        var az = Azar(semilla: Azar.combinar(e.semilla, 0x7272_7272))
        let x = az.unidad()
        func zona(_ c: CapaMuestra) -> Int { c.zonas[min(c.zonas.count - 1, Int(x * Double(c.zonas.count)))] }
        let gv = dbALineal(aj.ganancia - aj.rangoVelocidad * (1 - v))
        if alto < 0 {
            configurar(&la, zona(capas[k]), e.tono, gv)
        } else {
            var g0 = cos(0.5 * Double.pi * u), g1 = sin(0.5 * Double.pi * u)
            let z0 = zona(capas[bajo]), z1 = zona(capas[alto])
            // seno y coseno mantienen la potencia si las capas no se parecen; si están en fase, la
            // suma crece: se corrige con la correlación medida al cargar
            let p0 = inst.potencia[z0], p1 = inst.potencia[z1]
            let rho = inst.correlacion[z0 * inst.zonas.count + z1]
            let objetivo = g0 * g0 * p0 + g1 * g1 * p1
            let mezcla = objetivo + 2 * g0 * g1 * rho * (p0 * p1).squareRoot()
            if mezcla > 0 && objetivo > 0 {
                let k = min(1.5, (objetivo / mezcla).squareRoot())
                g0 *= k
                g1 *= k
            }
            if g0 > 1e-4 { configurar(&la, z0, e.tono, gv * g0) }
            if g1 > 1e-4 { configurar(&lb, z1, e.tono, gv * g1) }
        }
        let p = e.pan + (e.tono - 64) / 30 * aj.panPorAltura
        (gl, gr) = panPotencia(min(1, max(-1, p)))
        anchoM = Float(min(2, max(0, aj.ancho)))
    }

    override func alCortar() {
        // fundido de coseno de 5 a 10 ms (robo de voz o grupo de corte)
        if !cortando {
            cortando = true
            pasoCorte = 0
        }
    }

    override func generar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ desde: Int, _ hasta: Int) {
        let n = hasta - desde
        // primero las muestras (bloque entero por zona), después envolvente, ancho y paneo
        bl.update(repeating: 0, count: n)
        br.update(repeating: 0, count: n)
        if la.activo { leerBloque(&la, bl, br, n) }
        if lb.activo { leerBloque(&lb, bl, br, n) }
        var e = env
        let gL = gl, gR = gr
        let w = anchoM
        let usarAncho = w != 1
        var i = 0
        while i < n {
            let nv = e.paso()
            if !e.activa {
                activa = false
                break
            }
            var g = Float(nv)
            if cortando {
                if pasoCorte >= largoCorte {
                    activa = false
                    break
                }
                g *= Float(0.5 + 0.5 * cos(Double.pi * Double(pasoCorte) / Double(largoCorte)))
                pasoCorte += 1
            }
            var sl = bl[i], sr = br[i]
            if usarAncho {
                let m = 0.5 * (sl + sr), s = 0.5 * (sl - sr) * w
                sl = m + s
                sr = m - s
            }
            l[desde + i] += sl * g * gL
            r[desde + i] += sr * g * gR
            i += 1
        }
        env = e
        // la muestra terminó (sin bucle): lo que queda es silencio
        if !la.activo && !lb.activo { activa = false }
    }
}
