// musica-medir: la herramienta de calidad de la música (diseño 3.8). Enlaza el módulo MotorMusica y se
// compila junto con Fuentes/Nucleo/Sonoridad.swift (decisión 7), así el cruce con ffmpeg prueba el
// mismo medidor que usa Seer. Nada del render se guarda: se mide en flujo, bloque a bloque.
//
// musica-medir <estilo> <semilla> <segundos> [--comparar-con <segundos>...] [--repetir] [--muestras <carpeta>]
//   Renderiza una vez, manda el float32 crudo a ffmpeg (ebur128) y mide lo demás en Swift. Imprime una
//   línea JSON. --comparar-con renderiza esos largos hasta `inicioCadencia(T) − 50 ms` y compara el SHA de
//   ese comienzo; --repetir renderiza T otra vez y compara el SHA entero (decisión 27: solo con T ≤ 600 s).
// musica-medir --resumen <líneas.jsonl> [--modo <texto>] [--commit <texto>]
//   Escribe en Markdown el resumen de un archivo de líneas, con los umbrales de Informe.swift.
// musica-medir --catalogo
//   Una línea "<id> <versión>" por estilo.
// musica-medir --probar
//   Cuatro comprobaciones del análisis sobre señales hechas en memoria; sale con 0 si pasan todas.

import CryptoKit
import Foundation
import MotorMusica

signal(SIGPIPE, SIG_IGN)

func salir(_ codigo: Int32, _ texto: String) -> Never {
    FileHandle.standardError.write((texto + "\n").data(using: .utf8)!)
    exit(codigo)
}

func uso(_ motivo: String) -> Never {
    salir(2, "\(motivo)\nuso: musica-medir <estilo> <semilla> <segundos> [--comparar-con <segundos>...] [--repetir] "
          + "[--muestras <carpeta>]\n      musica-medir --resumen <líneas.jsonl> [--modo <texto>] [--commit <texto>]\n"
          + "      musica-medir --catalogo\n      musica-medir --probar")
}

func ahora() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }

func segundosDe(_ texto: String) -> Double {
    guard let s = Double(texto.replacingOccurrences(of: ",", with: ".")), s.isFinite, s > 0, s < 1e6 else {
        uso("segundos inválidos: \(texto)")
    }
    return s
}

func cuadrosDe(_ s: Double) -> Int { Int((s * FRECUENCIA).rounded()) }

let args = Array(CommandLine.arguments.dropFirst())

// MARK: - catálogo y resumen

if args.first == "--catalogo" {
    for e in CatalogoMusica.estilos { print("\(e.id) \(e.version)") }
    exit(0)
}

if args.first == "--resumen" {
    guard args.count >= 2 else { uso("falta el archivo de líneas") }
    var modo = "", commit = "?"
    var i = 2
    while i + 1 < args.count {
        if args[i] == "--modo" { modo = args[i + 1] } else if args[i] == "--commit" { commit = args[i + 1] }
        i += 2
    }
    guard let texto = try? String(contentsOfFile: args[1], encoding: .utf8) else { salir(1, "no pude leer \(args[1])") }
    let decodificador = JSONDecoder()
    decodificador.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "inf",
                                                                           negativeInfinity: "-inf", nan: "nan")
    var lineas: [Linea] = []
    for (k, s) in texto.split(separator: "\n").enumerated() where !s.trimmingCharacters(in: .whitespaces).isEmpty {
        do {
            lineas.append(try decodificador.decode(Linea.self, from: Data(s.utf8)))
        } catch {
            salir(1, "línea \(k + 1) ilegible: \(error)")
        }
    }
    let formato = DateFormatter()
    formato.dateFormat = "yyyy-MM-dd HH:mm"
    print(resumen(lineas, modo: modo, commit: commit, fecha: formato.string(from: Date())), terminator: "")
    exit(0)
}

if args.first == "--probar" {
    /// Pasa una señal estéreo de 20 s por el mismo `Analizador` que usa un render.
    func analizar(_ f: (Double) -> Double) -> Analizador.Resultado {
        let total = 20 * Int(FRECUENCIA)
        let a = Analizador(cuadrosPedidos: total, cuadrosPrefijo: 0)
        var l = [Float](repeating: 0, count: 8192), r = l
        var inter = [Float](repeating: 0, count: 2 * 8192)
        var k = 0
        while k < total {
            let n = min(8192, total - k)
            for j in 0..<n {
                let v = Float(f(Double(k + j) / FRECUENCIA))
                l[j] = v; r[j] = v
                inter[2 * j] = v; inter[2 * j + 1] = v
            }
            inter.withUnsafeBytes { b in
                a.agregar(l, r, n, intercalado: UnsafeRawBufferPointer(rebasing: b[0..<(8 * n)]))
            }
            k += n
        }
        return a.cerrar()
    }
    func seno(_ hz: Double, _ amplitud: Double) -> (Double) -> Double { { amplitud * sin(2 * Double.pi * hz * $0) } }
    /// Seno de 400 Hz prendido y apagado a 6,93 Hz (mitad y mitad) con rampas de 2 ms.
    func entrecortado(_ t: Double) -> Double {
        let periodo = 1 / 6.93, fase = t.truncatingRemainder(dividingBy: periodo)
        let rampa = 0.002, mitad = periodo / 2
        let ganancia = fase < mitad ? min(1, fase / rampa) : max(0, 1 - (fase - mitad) / rampa)
        return 0.3 * ganancia * sin(2 * Double.pi * 400 * t)
    }
    let amplitud20 = pow(10, -20.0 / 20)
    let graves = analizar(seno(80, amplitud20)).graves40a120DB
    let agudos = analizar(seno(1000, amplitud20)).graves40a120DB
    let golpes = analizar(entrecortado).modulacionSemicorcheaDB
    let continuo = analizar(seno(400, 0.3)).modulacionSemicorcheaDB
    let comprobaciones: [(String, Double?, (Double) -> Bool)] = [
        // A 80 Hz las dos etapas de Butterworth de segundo orden restan −0,52 dB (paso alto de 40 Hz) y −1,57 dB
        // (paso bajo de 120 Hz): −2,09 dB. El rango de −12 a −6 dB del épico absorbe esa pérdida del centro de la banda.
        ("seno de 80 Hz: graves de 40 a 120 Hz entre −2,6 y −1,6 dB", graves, { $0 >= -2.6 && $0 <= -1.6 }),
        ("seno de 1 kHz: graves de 40 a 120 Hz bajo −30 dB", agudos, { $0 < -30 }),
        ("seno de 400 Hz a 6,93 Hz: ataques de +15 dB o más", golpes, { $0 >= 15 }),
        ("seno de 400 Hz constante: ataques de +3 dB o menos", continuo, { $0 <= 3 }),
    ]
    var pasaron = 0
    for (nombre, valor, cumple) in comprobaciones {
        if let v = valor, cumple(v) {
            pasaron += 1
        } else {
            salir(1, "falló: \(nombre) (medido: \(valor.map { f2($0) } ?? "nil"))")
        }
    }
    print("\(pasaron) de \(comprobaciones.count) comprobaciones del análisis pasaron")
    exit(0)
}

// MARK: - un render

var posicionales: [String] = []
var comparar: [Double] = []
var repetir = false
var carpetaMuestras: String?
var i = 0
while i < args.count {
    switch args[i] {
    case "--comparar-con":
        i += 1
        while i < args.count && !args[i].hasPrefix("--") {
            comparar.append(segundosDe(args[i]))
            i += 1
        }
    case "--repetir":
        repetir = true
        i += 1
    case "--muestras":
        guard i + 1 < args.count else { uso("falta la carpeta después de --muestras") }
        carpetaMuestras = args[i + 1]
        i += 2
    default:
        posicionales.append(args[i])
        i += 1
    }
}
guard posicionales.count == 3, let semilla = UInt64(posicionales[1]) else { uso("se esperan <estilo> <semilla> <segundos>") }
let estilo = posicionales[0]
let segundos = segundosDe(posicionales[2])
let muestras: URL
if let c = carpetaMuestras {
    muestras = URL(fileURLWithPath: c)
} else {
    let exe = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
    muestras = exe.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Recursos").appendingPathComponent("Musica")
}

// los controles comparan renders enteros del mismo proceso: cada instrumento se decodifica una sola vez
GeneradorMusica.reutilizarMuestrasEntreRenders = true
let pedido = PedidoMusica(estilo: estilo, semilla: semilla, cuadros: cuadrosDe(segundos))
var linea = Linea(tipo: "render", estilo: estilo, segundos: segundos)
linea.version = CatalogoMusica.estilos.first { $0.id == estilo }?.version
linea.semilla = semilla
linea.cuadrosPedidos = pedido.cuadros

/// Se lanza desde `entregar` para cortar un render al llegar a lo que hace falta.
struct Corte: Error {}

/// SHA-256 (16 caracteres) de los primeros `cuadros` cuadros intercalados de un pedido.
func shaDelComienzo(_ p: PedidoMusica, cuadros: Int) throws -> String {
    var sha = SHA256()
    var hechos = 0
    var intercalado = [Float](repeating: 0, count: 8192)
    do {
        _ = try GeneradorMusica.generar(p, muestras: muestras, entregar: { l, r, n in
            let k = min(n, cuadros - hechos)
            for j in 0..<k {
                intercalado[2 * j] = l[j]
                intercalado[2 * j + 1] = r[j]
            }
            intercalado.withUnsafeBytes { sha.update(bufferPointer: UnsafeRawBufferPointer(rebasing: $0[0..<(8 * k)])) }
            hechos += k
            if hechos >= cuadros { throw Corte() }
        }, cancelado: { false })
    } catch is Corte {}
    return hechos == cuadros ? hex16(sha) : "incompleto (\(hechos) cuadros)"
}

func emitir(_ l: Linea) {
    let codificador = JSONEncoder()
    codificador.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf",
                                                                      negativeInfinity: "-inf", nan: "nan")
    let datos = (try? codificador.encode(l)) ?? Data("{\"tipo\":\"error\",\"estilo\":\"\(estilo)\",\"segundos\":\(segundos),\"error\":\"no pude escribir el JSON\"}".utf8)
    print(String(decoding: datos, as: UTF8.self))
}

do {
    let cadencia = try GeneradorMusica.inicioCadencia(pedido)
    linea.inicioCadencia = cadencia
    // el comienzo que se compara: hasta inicioCadencia(T) − 50 ms
    let prefijo = comparar.isEmpty ? 0 : max(0, Int(((cadencia - 0.05) * FRECUENCIA).rounded(.down)))
    let analizador = Analizador(cuadrosPedidos: pedido.cuadros, cuadrosPrefijo: prefijo)
    let sonometro = try Sonometro()
    var intercalado = [Float](repeating: 0, count: 8192)
    var tiempoMedir = 0.0
    var cargas = [Double](repeating: 0, count: 3)
    if getloadavg(&cargas, 3) >= 1 { linea.cargaAntes = cargas[0] }
    let inicio = ahora()
    let informe = try GeneradorMusica.generar(pedido, muestras: muestras, entregar: { l, r, n in
        let a = ahora()
        for j in 0..<n {
            intercalado[2 * j] = l[j]
            intercalado[2 * j + 1] = r[j]
        }
        intercalado.withUnsafeBytes { b in
            let parte = UnsafeRawBufferPointer(rebasing: b[0..<(8 * n)])
            sonometro.escribir(parte)
            analizador.agregar(l, r, n, intercalado: parte)
        }
        tiempoMedir += ahora() - a
    }, cancelado: { false })
    let total = ahora() - inicio
    let ff = sonometro.terminar()
    let r = analizador.cerrar()

    linea.cuadros = analizador.cuadros
    linea.sha = r.sha
    linea.noFinitos = r.noFinitos
    linea.continuaL = r.continuaL
    linea.continuaR = r.continuaR
    linea.picoDB = informe.picoDB
    linea.limitadorDB = informe.reduccionLimitadorDB
    linea.banda1a4kDB = r.banda1a4kDB
    linea.octava31DB = r.octava31DB
    linea.graves40a120DB = r.graves40a120DB
    linea.modulacionSemicorcheaDB = r.modulacionSemicorcheaDB
    linea.saltos = r.saltos
    linea.saltosEjemplos = r.saltosEjemplos
    linea.ventanasAgudos = r.ventanasAgudos
    linea.agudosMedianaDB = r.agudosMedianaDB
    linea.agudosEjemplos = r.agudosEjemplos
    linea.inicio10msDB = r.inicio10msDB
    linea.final50msDB = r.final50msDB
    linea.ventanasEstereo = analizador.ventanasEstereo
    linea.balanceMaxDB = analizador.balanceMax
    linea.balanceMaxEn = analizador.balanceMaxEn
    linea.correlacionMin = analizador.correlacionMin
    linea.correlacionMinEn = analizador.correlacionMinEn
    linea.segundosRender = informe.segundosRender
    linea.segundosMedir = tiempoMedir
    linea.segundosCarga = total - informe.segundosRender
    linea.velocidad = segundos / max(1e-9, informe.segundosRender - tiempoMedir)
    linea.integradaMedidor = analizador.medidor.integrada
    linea.integradaFFmpeg = ff.integrada
    linea.picoRealDB = ff.picoReal
    linea.momentaneaSobreMediana = maximoSobreMediana(ff.momentanea, tiempos: ff.tiempos, segundos: segundos)
    linea.cortaSobreMediana = maximoSobreMediana(ff.corta, tiempos: ff.tiempos, segundos: segundos)
    if let f = sonometro.falla {
        linea.error = f
    } else if ff.codigo != 0 || ff.integrada == nil || ff.picoReal == nil {
        linea.error = "ffmpeg salió con \(ff.codigo): " + ff.ultimas.suffix(3).joined(separator: " / ")
    }

    // comienzo idéntico contra otros largos y determinismo (decisión 27)
    if !comparar.isEmpty {
        var comparaciones: [Comparacion] = []
        for otro in comparar {
            if prefijo == 0 {
                comparaciones.append(Comparacion(contra: otro, cuadros: 0, igual: nil))
                continue
            }
            let s = try shaDelComienzo(PedidoMusica(estilo: estilo, semilla: semilla, cuadros: cuadrosDe(otro)),
                                       cuadros: prefijo)
            comparaciones.append(Comparacion(contra: otro, cuadros: prefijo, igual: s == r.shaPrefijo))
        }
        linea.comienzo = comparaciones
    }
    if repetir {
        linea.determinismo = try shaDelComienzo(pedido, cuadros: pedido.cuadros) == r.sha
    }
} catch {
    linea.error = "\(error)"
}
emitir(linea)
