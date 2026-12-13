// musica-cli: genera una pieza con el módulo MotorMusica, como hacían los binarios de la prueba de
// concepto. Es lo que el módulo no hace: leer la línea de comandos, escribir archivos e imprimir.
//
// musica-cli <estilo> <semilla> <segundos> <salida.caf|-> [--plan <archivo>] [--hasta <segundos>]
//            [--nada] [--muestras <carpeta>]
//   -              escribe float32 intercalado crudo en stdout (el informe va a stderr)
//   --plan         escribe el texto del plan (el de la prueba de concepto)
//   --hasta        corta la salida a esos segundos
//   --nada         descarta el audio (para medir memoria); la salida se puede omitir
//   --muestras     carpeta de muestras; por defecto, Recursos/Musica del repositorio
//                  (<carpeta del binario>/../../Recursos/Musica)

import Foundation
import MotorMusica

/// Lo usa EscritorCAF (en el módulo es interno).
let FRECUENCIA_MUESTREO: Double = 48_000

func salir(_ codigo: Int32, _ texto: String) -> Never {
    FileHandle.standardError.write((texto + "\n").data(using: .utf8)!)
    exit(codigo)
}

func uso(_ motivo: String) -> Never {
    salir(2, "\(motivo)\nuso: musica-cli <estilo> <semilla> <segundos> <salida.caf|-> [--plan <archivo>] "
          + "[--hasta <segundos>] [--nada] [--muestras <carpeta>]")
}

/// FNV-1a de 64 bits, como `Azar.hash` de la prueba: una semilla de texto da siempre el mismo número.
func hashTexto(_ texto: String) -> UInt64 {
    var h: UInt64 = 0xcbf2_9ce4_8422_2325
    for b in texto.utf8 {
        h ^= UInt64(b)
        h = h &* 0x0000_0100_0000_01B3
    }
    return h
}

func segundosDe(_ texto: String, _ nombre: String) -> Double {
    guard let s = Double(texto.replacingOccurrences(of: ",", with: ".")), s.isFinite, abs(s) < 1e7 else {
        uso("\(nombre) inválidos: \(texto)")
    }
    return s
}

// MARK: - argumentos

let args = CommandLine.arguments
var posicionales: [String] = []
var rutaPlan: String? = nil
var hasta: Double? = nil
var nada = false
var carpetaMuestras: String? = nil
var i = 1
while i < args.count {
    switch args[i] {
    case "--plan", "--hasta", "--muestras":
        guard i + 1 < args.count else { uso("falta el valor después de \(args[i])") }
        let v = args[i + 1]
        if args[i] == "--plan" { rutaPlan = v } else if args[i] == "--hasta" { hasta = segundosDe(v, "segundos de --hasta") } else { carpetaMuestras = v }
        i += 2
    case "--nada":
        nada = true
        i += 1
    default:
        posicionales.append(args[i])
        i += 1
    }
}
guard posicionales.count == 4 || (nada && posicionales.count == 3) else { uso("se esperan 4 argumentos") }

let estilo = posicionales[0]
let semilla: UInt64
if let s = UInt64(posicionales[1]) {
    semilla = s
} else if let s = Int64(posicionales[1]) {
    semilla = UInt64(bitPattern: s)
} else {
    semilla = hashTexto(posicionales[1])
}
let segundos = segundosDe(posicionales[2], "segundos")
if segundos > 0 && (segundos < 10 || segundos > 600) {
    FileHandle.standardError.write("aviso: el motor está probado entre 10 s y 600 s (pediste \(segundos) s)\n".data(using: .utf8)!)
}
let salida = posicionales.count == 4 ? posicionales[3] : "-"
let aStdout = !nada && salida == "-"
let muestras: URL
if let c = carpetaMuestras {
    muestras = URL(fileURLWithPath: c)
} else {
    let exe = URL(fileURLWithPath: args[0]).resolvingSymlinksInPath()
    muestras = exe.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Recursos").appendingPathComponent("Musica")
}
let pedido = PedidoMusica(estilo: estilo, semilla: semilla, cuadros: Int((segundos * FRECUENCIA_MUESTREO).rounded()))
let limite = hasta.map { max(0, Int(($0 * FRECUENCIA_MUESTREO).rounded())) } ?? Int.max

// MARK: - render

/// Lanza la salida al llegar a `--hasta`.
struct Corte: Error {}

var escritor: EscritorCAF? = nil
var intercalado = [Float](repeating: 0, count: 2 * 4096)
var escritos = 0
var pico: Float = 0
var sumaCuad = 0.0
var informe: InformeMusica? = nil
let reloj = DispatchTime.now().uptimeNanoseconds

func informar(_ linea: String) {
    if aStdout {
        FileHandle.standardError.write((linea + "\n").data(using: .utf8)!)
    } else {
        print(linea)
    }
}

do {
    if let rp = rutaPlan {
        try GeneradorMusica.textoPlan(pedido, muestras: muestras).write(toFile: rp, atomically: true, encoding: .utf8)
    }
    if !nada && !aStdout { escritor = try EscritorCAF(ruta: salida) }
    do {
        informe = try GeneradorMusica.generar(pedido, muestras: muestras, entregar: { l, r, n in
            let k = min(n, limite - escritos)
            if k > 0 {
                for j in 0..<k {
                    let a = l[j], b = r[j]
                    pico = max(pico, max(abs(a), abs(b)))
                    sumaCuad += Double(a * a + b * b)
                }
                if let e = escritor {
                    try e.escribir(l, r, k)
                } else if aStdout {
                    if intercalado.count < 2 * k { intercalado = [Float](repeating: 0, count: 2 * k) }
                    for j in 0..<k {
                        intercalado[2 * j] = l[j]
                        intercalado[2 * j + 1] = r[j]
                    }
                    intercalado.withUnsafeBytes { FileHandle.standardOutput.write(Data($0.prefix(8 * k))) }
                }
                escritos += k
            }
            if escritos >= limite { throw Corte() }
        }, cancelado: { false })
    } catch is Corte {
        informe = nil
    }
    try escritor?.cerrar()
} catch {
    salir(1, "error: \(error)")
}

// MARK: - informe (el de la prueba, con el RMS calculado aquí; la latencia ya no sale del módulo)

let c = Double(max(1, escritos))
let rms = 10 * log10(max(1e-24, sumaCuad / (2 * c)))
if let inf = informe {
    let x = Double(inf.cuadros) / FRECUENCIA_MUESTREO / max(1e-9, inf.segundosRender)
    informar(String(format: "render %.2f s para %.1f s de audio (%.0fx tiempo real) · %d cuadros · pico %.2f dBFS · RMS %.1f dBFS · limitador %.2f dB · cadencia desde %.3f s",
                    inf.segundosRender, Double(inf.cuadros) / FRECUENCIA_MUESTREO, x, inf.cuadros, inf.picoDB, rms,
                    inf.reduccionLimitadorDB, inf.inicioCadencia))
} else {
    let total = Double(DispatchTime.now().uptimeNanoseconds - reloj) / 1e9
    informar(String(format: "cortado en %d cuadros (%.2f s) tras %.2f s · pico %.2f dBFS · RMS %.1f dBFS",
                    escritos, Double(escritos) / FRECUENCIA_MUESTREO, total,
                    20 * log10(max(1e-12, Double(pico))), rms))
}
