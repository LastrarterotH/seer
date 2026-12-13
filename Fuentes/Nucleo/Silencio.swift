import Foundation
import CoreMedia
import AudioToolbox

// Lo que se decide sin pantalla sobre el micrófono y el disco mientras se graba (diseño, secciones 6.3 y 6.5):
// el pico de cada buffer, el nivel suavizado del medidor, el detector de silencio y la vigilancia del disco.

/// Pico en dBFS de una tanda de muestras: 20·log10(max |x|). Silencio digital (o nada) da −160.
func picoDBFS(_ muestras: UnsafeBufferPointer<Float>) -> Double {
    var maximo: Float = 0
    for m in muestras {
        let a = abs(m)
        if a > maximo { maximo = a }      // un NaN nunca es mayor: se ignora
    }
    return dBFS(Double(maximo))
}

private func dBFS(_ amplitud: Double) -> Double {
    guard amplitud > 0, amplitud.isFinite else { return amplitud.isInfinite ? 0 : -160 }
    return max(-160, 20 * log10(amplitud))
}

/// Pico en dBFS de un buffer de audio PCM Float32 o Int16, entrelazado o no. nil si el formato no se puede leer.
func picoDBFS(_ b: CMSampleBuffer) -> Double? {
    guard let formato = CMSampleBufferGetFormatDescription(b),
          let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(formato)?.pointee,
          asbd.mFormatID == kAudioFormatLinearPCM else { return nil }
    let esFlotante = asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0
    guard (esFlotante && asbd.mBitsPerChannel == 32)
            || (!esFlotante && asbd.mFormatFlags & kAudioFormatFlagIsSignedInteger != 0 && asbd.mBitsPerChannel == 16)
    else { return nil }

    var tamano = 0
    _ = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
        b, bufferListSizeNeededOut: &tamano, bufferListOut: nil, bufferListSize: 0,
        blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, blockBufferOut: nil)
    guard tamano >= MemoryLayout<AudioBufferList>.size else { return nil }
    let crudo = UnsafeMutableRawPointer.allocate(byteCount: tamano, alignment: MemoryLayout<AudioBufferList>.alignment)
    defer { crudo.deallocate() }
    let lista = crudo.bindMemory(to: AudioBufferList.self, capacity: 1)
    var bloque: CMBlockBuffer?
    let estado = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
        b, bufferListSizeNeededOut: nil, bufferListOut: lista, bufferListSize: tamano,
        blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, blockBufferOut: &bloque)
    guard estado == noErr else { return nil }

    var maximo = -160.0
    for buffer in UnsafeMutableAudioBufferListPointer(lista) {
        guard let datos = buffer.mData else { continue }
        if esFlotante {
            let n = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
            maximo = max(maximo, picoDBFS(UnsafeBufferPointer(start: datos.assumingMemoryBound(to: Float.self), count: n)))
        } else {
            let n = Int(buffer.mDataByteSize) / MemoryLayout<Int16>.size
            let enteros = UnsafeBufferPointer(start: datos.assumingMemoryBound(to: Int16.self), count: n)
            var mayor = 0
            for e in enteros { mayor = max(mayor, abs(Int(e))) }
            maximo = max(maximo, dBFS(Double(mayor) / 32768))
        }
    }
    return maximo
}

/// El nivel del medidor: sube al instante y baja 200 dB/s (de 0 a −60 dBFS en unos 300 ms).
struct NivelSuavizado {
    static let bajada = 200.0
    var db = -160.0

    /// `dt`: segundos desde la actualización anterior. Devuelve el nivel nuevo.
    mutating func actualizar(pico: Double, dt: Double) -> Double {
        db = pico >= db ? pico : max(pico, db - Self.bajada * max(0, dt))
        return db
    }
}

/// Segmentos encendidos de los 12 del medidor, de −60 a 0 dBFS: floor((db + 60) / 5), entre 0 y 12.
func segmentosEncendidos(_ db: Double) -> Int {
    guard db.isFinite else { return db > 0 ? 12 : 0 }
    return min(12, max(0, Int(((db + 60) / 5).rounded(.down))))
}

/// El nivel como fracción de 0 a 1, lineal entre −60 dBFS (0) y 0 dBFS (1): la misma escala del medidor.
func fraccionDeNivel(_ db: Double) -> Double {
    guard db.isFinite else { return db > 0 ? 1 : 0 }
    return min(1, max(0, (db + 60) / 60))
}

/// Los últimos `capacidad` niveles en dBFS, del más viejo al más nuevo, para la onda del recuadro del micrófono.
struct HistorialNivel {
    static let silencio = -160.0
    let capacidad: Int
    private var niveles: [Double] = []

    init(capacidad: Int) { self.capacidad = max(1, capacidad) }

    mutating func agregar(_ db: Double) {
        niveles.append(db)
        if niveles.count > capacidad { niveles.removeFirst(niveles.count - capacidad) }
    }

    mutating func vaciar() { niveles.removeAll() }

    /// Siempre `capacidad` valores: mientras no esté lleno, el principio va relleno con silencio.
    var valores: [Double] { Array(repeating: Self.silencio, count: capacidad - niveles.count) + niveles }

    var fracciones: [Double] { valores.map(fraccionDeNivel) }
}

/// Deja pasar a lo más 15 picos por segundo y entrega el máximo de cada intervalo: así el panel no se redibuja
/// por cada buffer y un golpe de sonido entre dos entregas no se pierde.
struct AgrupadorDePicos {
    static let intervalo = 1.0 / 15
    private var maximo = -160.0
    private var ultimaEntrega: Double?

    /// Anota el pico de un buffer en `t` (segundos). Si ya pasó el intervalo, devuelve `(t, máximo)` para publicar.
    mutating func agregar(pico: Double, t: Double) -> (t: Double, pico: Double)? {
        maximo = max(maximo, pico)
        guard let ultima = ultimaEntrega else { ultimaEntrega = t; return entregar(t) }
        guard t - ultima >= Self.intervalo else { return nil }
        ultimaEntrega = t
        return entregar(t)
    }

    private mutating func entregar(_ t: Double) -> (t: Double, pico: Double) {
        defer { maximo = -160 }
        return (t, maximo)
    }
}

/// Cuánto lleva el micrófono sin sonido. Sonido es un pico de −60 dBFS o más; sin buffers también cuenta como silencio
/// (AirPods dormidos o desconectados), así que se mide contra el reloj y no contra el último buffer.
struct DetectorSilencio {
    static let umbral = -60.0, minimo = 20.0

    private var desde: Double                      // dónde empieza el silencio de ahora
    private var tramos: [ClosedRange<Double>] = []

    init(inicio: Double) { desde = inicio }

    mutating func muestra(t: Double, pico: Double) {
        guard pico >= Self.umbral, t > desde else { return }
        if t - desde >= Self.minimo { tramos.append(desde...t) }
        desde = t
    }

    /// Segundos seguidos sin sonido hasta `t`, también si no llegan buffers.
    func silencio(en t: Double) -> Double { max(0, t - desde) }

    /// Cierra el tramo abierto si dura 20 s o más (como `cerrar`), conserva los tramos y empieza a contar desde `t`.
    /// Para cuando algo cambia el origen del sonido (otro micrófono): el aviso no vuelve enseguida, pero el silencio anterior cuenta.
    mutating func reiniciar(en t: Double) {
        if t - desde >= Self.minimo { tramos.append(desde...t) }
        desde = t
    }

    /// Los tramos de 20 s o más sin sonido, incluido el que sigue abierto en `t`.
    mutating func cerrar(en t: Double) -> [ClosedRange<Double>] {
        if t - desde >= Self.minimo { tramos.append(desde...t); desde = t }
        return tramos
    }
}

/// La línea de la tarjeta al guardar: toda la grabación sin sonido (90 % o más), un tramo, o nada.
func resumenSilencio(_ tramos: [ClosedRange<Double>], duracion: Double) -> ResumenSilencio? {
    let suma = tramos.reduce(0) { $0 + ($1.upperBound - $1.lowerBound) }
    guard suma > 0 else { return nil }
    return suma >= 0.9 * duracion ? .todo : .tramo(suma)
}

/// Qué hace la vigilancia del disco mientras se graba: bajo 2 GB avisa; con 1 GB o menos, para y guarda.
enum EstadoDiscoEnVivo: Equatable { case bien, poco, parar }

func vigilarDisco(bytesLibres: Int64) -> EstadoDiscoEnVivo {
    if bytesLibres <= 1_000_000_000 { return .parar }
    return bytesLibres < 2_000_000_000 ? .poco : .bien
}
