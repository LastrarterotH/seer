// ffmpeg mide lo que el diseño 3.8 le pide a ebur128: la integrada, el pico real y las líneas M y S
// (momentánea de 400 ms y corta de 3 s, cada 100 ms). Recibe el float32 crudo por un `Pipe`; su
// stderr se lee en otro hilo mientras tanto (si no, ffmpeg se bloquea al escribir y el render con él).

import Foundation

let RUTA_FFMPEG = "/opt/homebrew/bin/ffmpeg"

/// Lo que se lee de la salida de ebur128.
struct ResultadoFFmpeg {
    var integrada: Double?
    var picoReal: Double?
    var tiempos: [Float] = []
    var momentanea: [Float] = []
    var corta: [Float] = []
    var codigo: Int32 = 0
    /// Las últimas líneas que no son de cuadros, para explicar una falla.
    var ultimas: [String] = []
}

final class Sonometro: @unchecked Sendable {
    private let proceso = Process()
    private let entrada = Pipe()
    private let errores = Pipe()
    private let listo = DispatchSemaphore(value: 0)
    /// Solo lo toca el hilo lector hasta que `listo` avisa.
    private var resultado = ResultadoFFmpeg()
    private var resto = Data()
    private var seccion = ""
    private(set) var falla: String?

    init() throws {
        proceso.executableURL = URL(fileURLWithPath: RUTA_FFMPEG)
        proceso.arguments = ["-hide_banner", "-nostats", "-v", "verbose", "-f", "f32le", "-ar", "48000", "-ac", "2",
                             "-i", "-", "-af", "ebur128=peak=true:framelog=verbose", "-f", "null", "-"]
        proceso.standardInput = entrada
        proceso.standardError = errores
        proceso.standardOutput = FileHandle.nullDevice
        try proceso.run()
        let lector = errores.fileHandleForReading
        Thread.detachNewThread { [self] in
            while true {
                let d = lector.availableData
                if d.isEmpty { break }
                self.consumir(d)
            }
            if !self.resto.isEmpty { self.linea(String(decoding: self.resto, as: UTF8.self)) }
            self.listo.signal()
        }
    }

    /// Manda un bloque intercalado. Si ffmpeg ya se cerró, deja la falla anotada y no vuelve a intentar.
    func escribir(_ bytes: UnsafeRawBufferPointer) {
        if falla != nil { return }
        do {
            try entrada.fileHandleForWriting.write(contentsOf: Data(bytes))
        } catch {
            falla = "ffmpeg dejó de leer: \(error)"
        }
    }

    /// Cierra la entrada, espera a ffmpeg y devuelve lo leído.
    func terminar() -> ResultadoFFmpeg {
        try? entrada.fileHandleForWriting.close()
        listo.wait()
        proceso.waitUntilExit()
        resultado.codigo = proceso.terminationStatus
        return resultado
    }

    private func consumir(_ d: Data) {
        resto.append(d)
        while let i = resto.firstIndex(of: 0x0A) {
            linea(String(decoding: resto[resto.startIndex..<i], as: UTF8.self))
            resto.removeSubrange(resto.startIndex...i)
        }
    }

    private func linea(_ s: String) {
        if s.contains(" t:") && s.contains(" M:") {
            if let t = Sonometro.numero(tras: " t:", en: s), let m = Sonometro.numero(tras: " M:", en: s),
               let c = Sonometro.numero(tras: " S:", en: s) {
                resultado.tiempos.append(Float(t))
                resultado.momentanea.append(Float(m))
                resultado.corta.append(Float(c))
            }
            return
        }
        let limpia = s.trimmingCharacters(in: .whitespaces)
        if limpia == "Integrated loudness:" || limpia == "Loudness range:" || limpia == "True peak:" { seccion = limpia }
        if seccion == "Integrated loudness:" && limpia.hasPrefix("I:") {
            resultado.integrada = Sonometro.numero(tras: "I:", en: limpia)
        } else if seccion == "True peak:" && limpia.hasPrefix("Peak:") {
            resultado.picoReal = Sonometro.numero(tras: "Peak:", en: limpia)
        }
        if !limpia.isEmpty {
            resultado.ultimas.append(limpia)
            if resultado.ultimas.count > 12 { resultado.ultimas.removeFirst() }
        }
    }

    /// El número que sigue a `marca` (con o sin espacios entre medio); "-inf" da −∞.
    static func numero(tras marca: String, en s: String) -> Double? {
        guard let r = s.range(of: marca) else { return nil }
        var i = r.upperBound
        while i < s.endIndex && s[i] == " " { i = s.index(after: i) }
        var j = i
        while j < s.endIndex && "+-0123456789.einf".contains(s[j]) { j = s.index(after: j) }
        let texto = String(s[i..<j])
        if texto == "-inf" { return -.infinity }
        return Double(texto)
    }
}

/// Máximo sobre la mediana de una línea de sonoridad, sin los primeros 3 s ni los últimos 8 s.
/// nil si no queda ningún valor (piezas de menos de unos 11 s).
func maximoSobreMediana(_ valores: [Float], tiempos: [Float], segundos: Double) -> Double? {
    var v: [Float] = []
    for (k, t) in tiempos.enumerated() where Double(t) >= 3 && Double(t) <= segundos - 8 && valores[k].isFinite {
        v.append(valores[k])
    }
    if v.isEmpty { return nil }
    let orden = v.sorted()
    let mediana = orden.count % 2 == 1 ? Double(orden[orden.count / 2])
        : 0.5 * Double(orden[orden.count / 2 - 1] + orden[orden.count / 2])
    return Double(orden.last!) - mediana
}
