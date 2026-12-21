import Foundation
import AVFoundation

// Emparejar volumen (decisión 16): mide la voz del micrófono por bloques de 0,4 s y calcula una ganancia por ventana de 30 s
// para que todas suenen cerca de la referencia (−16 dB, el nivel de una voz de podcast). Mide la voz original de cada
// segmento del micrófono, no la voz limpia. Sin interfaz: lo prueba probar.sh.

enum Emparejar {
    /// dB RMS a los que se lleva la voz; por debajo de la absoluta un bloque es silencio, y por debajo de la relativa (respecto
    /// de la media del resto) es una pausa o un ruido de fondo.
    static let referencia = -16.0, compuertaAbsoluta = -50.0, compuertaRelativa = -10.0    // dB
    static let bloque = 0.4, ventana = 30.0, ventanaMinima = 15.0, vozMinima = 3.0           // s
    static let gananciaMinima = 0.1, gananciaMaxima = 10.0
}

enum ErrorEmparejar: Error, LocalizedError {
    case cancelado
    case falla(String)

    var errorDescription: String? {
        switch self {
        case .cancelado: return L("Se canceló la medición del volumen.")
        case .falla(let motivo): return L("No se pudo medir el volumen: \(motivo).")
        }
    }
}

/// Nivel (dB RMS, todos los canales juntos) de cada bloque de 0,4 s del archivo, leído por partes (nunca entero en memoria).
/// El último bloque, si es más corto, cuenta solo con la mitad de un bloque o más. Mira `cancelado` en cada parte leída.
func nivelesDeAudio(_ url: URL, cancelado: () -> Bool = { false }) throws -> [Double] {
    let asset = AVURLAsset(url: url)
    guard let pista = try esperarAsync({ try await asset.loadTracks(withMediaType: .audio).first }) else {
        throw ErrorEmparejar.falla(L("\(url.lastPathComponent) no tiene audio"))
    }
    let formatos = try esperarAsync { try await pista.load(.formatDescriptions) }
    let nativos = formatos.first.flatMap { CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee.mChannelsPerFrame } ?? 1
    let canales = max(1, Int(nativos))
    let tasa = 48_000.0
    let lector = try AVAssetReader(asset: asset)
    let salida = AVAssetReaderTrackOutput(track: pista, outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: tasa, AVNumberOfChannelsKey: canales,
        AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false,
        AVLinearPCMIsBigEndianKey: false])
    guard lector.canAdd(salida) else { throw ErrorEmparejar.falla(L("no se puede leer el audio")) }
    lector.add(salida)
    guard lector.startReading() else {
        throw ErrorEmparejar.falla(L("no se pudo leer \(url.lastPathComponent): \(lector.error?.localizedDescription ?? L("sin detalle"))"))
    }
    defer { if lector.status == .reading { lector.cancelReading() } }

    let porBloque = Int(Emparejar.bloque * tasa) * canales      // muestras (de todos los canales) por bloque
    var niveles: [Double] = []
    var suma = 0.0
    var cuenta = 0
    func cerrarBloque() {
        niveles.append(10 * log10(max(suma / Double(max(cuenta, 1)), 1e-12)))
        suma = 0; cuenta = 0
    }
    var parte: [Float] = []
    while let m = salida.copyNextSampleBuffer() {
        if cancelado() { throw ErrorEmparejar.cancelado }
        guard let b = CMSampleBufferGetDataBuffer(m) else { continue }
        let largo = CMBlockBufferGetDataLength(b)
        let n = largo / 4
        if parte.count < n { parte = [Float](repeating: 0, count: n) }
        let estado = parte.withUnsafeMutableBytes {
            CMBlockBufferCopyDataBytes(b, atOffset: 0, dataLength: n * 4, destination: $0.baseAddress!)
        }
        guard estado == kCMBlockBufferNoErr else { throw ErrorEmparejar.falla(L("no se pudo copiar el audio")) }
        for i in 0..<n {
            let x = Double(parte[i])
            suma += x * x
            cuenta += 1
            if cuenta == porBloque { cerrarBloque() }
        }
    }
    if lector.status == .failed {
        throw ErrorEmparejar.falla(L("falló la lectura de \(url.lastPathComponent): \(lector.error?.localizedDescription ?? L("sin detalle"))"))
    }
    if cuenta * 2 >= porBloque { cerrarBloque() }
    return niveles
}

/// Los niveles de un segmento del micrófono y dónde cae en la grabación (como `PistaAudio`: empieza `enVideo` s después de la
/// pantalla y se descartan `recorte` s de su comienzo). `duracion` es la del archivo en segundos (`PistaAudio.rango`); sin
/// ella, la cuenta de bloques, que puede quedar hasta medio bloque corta o larga.
struct SegmentoVoz { var enVideo: Double; var recorte: Double; var niveles: [Double]; var duracion: Double? = nil }

/// El nivel de un conjunto de bloques (dB) y cuántos pasaron las compuertas; nil si ninguno pasó la absoluta. Los bloques
/// sobre `compuertaAbsoluta`; de ellos, los que quedan sobre (media de potencia en dB + `compuertaRelativa`); el nivel es la
/// media de potencia de los que quedan.
private func nivelConCompuertas(_ niveles: [Double]) -> (nivel: Double, bloques: Int)? {
    func mediaEnDb(_ l: [Double]) -> Double { 10 * log10(l.reduce(0) { $0 + pow(10, $1 / 10) } / Double(l.count)) }
    let audibles = niveles.filter { $0 > Emparejar.compuertaAbsoluta }
    guard !audibles.isEmpty else { return nil }
    let umbral = mediaEnDb(audibles) + Emparejar.compuertaRelativa
    let voz = audibles.filter { $0 > umbral }
    guard !voz.isEmpty else { return nil }
    return (mediaEnDb(voz), voz.count)
}

/// `10^((referencia − nivel)/20)` limitada a [0,1, 10]; sin nivel, 1.
private func gananciaPara(_ nivel: Double?) -> Double {
    guard let nivel else { return 1 }
    return min(max(pow(10, (Emparejar.referencia - nivel) / 20), Emparejar.gananciaMinima), Emparejar.gananciaMaxima)
}

/// Una ganancia por ventana de 30 s de cada segmento, en el tiempo de la grabación: el bloque k va de enVideo + k·bloque −
/// recorte a + bloque, desde enVideo (lo anterior se descartó). Si lo que sobra tras las ventanas enteras es menos de 15 s,
/// se suma a la última, que termina con la duración del segmento (`SegmentoVoz.duracion`). Una ventana con menos de 3 s
/// de voz toma la ganancia de todo el segmento; sin nada que medir, 1.
func gananciasEmparejar(_ segmentos: [SegmentoVoz]) -> [GananciaVoz] {
    let eps = 1e-9
    var resultado: [GananciaVoz] = []
    for s in segmentos {
        // Los bloques que suenan: (comienzo relativo a enVideo, nivel); el primero puede quedar recortado.
        var utiles: [(t: Double, nivel: Double)] = []
        for (k, nivel) in s.niveles.enumerated() {
            let comienzo = Double(k) * Emparejar.bloque - s.recorte           // relativo a enVideo
            guard comienzo + Emparejar.bloque > eps else { continue }
            utiles.append((max(comienzo, 0), nivel))
        }
        guard !utiles.isEmpty else { continue }
        let real = s.duracion.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        let duracion = (real ?? Double(s.niveles.count) * Emparejar.bloque) - s.recorte
        let enteras = Int((duracion + eps) / Emparejar.ventana)
        let resto = duracion - Double(enteras) * Emparejar.ventana
        let cuantas = max(1, enteras + (resto >= Emparejar.ventanaMinima - eps ? 1 : 0))
        var porVentana = [[Double]](repeating: [], count: cuantas)
        for u in utiles { porVentana[min(cuantas - 1, Int((u.t + eps) / Emparejar.ventana))].append(u.nivel) }
        let delSegmento = nivelConCompuertas(utiles.map(\.nivel))?.nivel
        for i in 0..<cuantas {
            let inicio = s.enVideo + Double(i) * Emparejar.ventana
            let fin = i == cuantas - 1 ? s.enVideo + duracion : inicio + Emparejar.ventana
            let propia = nivelConCompuertas(porVentana[i])
            let hayVoz = propia.map { Double($0.bloques) * Emparejar.bloque >= Emparejar.vozMinima - eps } ?? false
            resultado.append(GananciaVoz(inicio: inicio, fin: fin, ganancia: gananciaPara(hayVoz ? propia?.nivel : delSegmento)))
        }
    }
    return resultado
}

/// Los segmentos del micrófono (`pistasDeAudio`) con sus niveles, y sus ganancias. Lanza `ErrorEmparejar.cancelado` si
/// `cancelado()` se vuelve true. Sin micrófono, vacío.
func medirVoz(eventos: Eventos, carpeta: URL, cancelado: () -> Bool) throws -> [GananciaVoz] {
    var avisos: [Aviso] = []
    let pistas = pistasDeAudio(eventos: eventos, carpeta: carpeta, ajustes: AjustesAudio(), avisos: &avisos)
        .filter { $0.pieza == .microfono }
    var segmentos: [SegmentoVoz] = []
    for p in pistas {
        if cancelado() { throw ErrorEmparejar.cancelado }
        let niveles = try nivelesDeAudio(p.asset.url, cancelado: cancelado)
        segmentos.append(SegmentoVoz(enVideo: p.enVideo, recorte: p.recorte, niveles: niveles,
                                     duracion: p.rango.duration.seconds))
    }
    return gananciasEmparejar(segmentos)
}
