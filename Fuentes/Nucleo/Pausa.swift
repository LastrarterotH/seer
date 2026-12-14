import Foundation
import CoreMedia

/// El reloj de las pausas de una grabación, compartido por los escritores y el registro del mouse. Lo que cae dentro
/// de una pausa no se guarda y lo de después se corre hacia atrás lo que duraron las pausas anteriores, así cada pista
/// sigue siendo un archivo continuo. Tiempos en segundos del reloj del sistema; una pausa es `[inicio, fin)` y, mientras
/// sigue abierta, `[inicio, ∞)`. El "empalme" de una pausa es su inicio en tiempo corrido: donde se pega lo de después.
///
/// Hilos: lo llaman la cola de cada escritor, la del mouse y el hilo principal; todo pasa por `candado`.
final class RelojPausa: @unchecked Sendable {
    private struct Tramo { var inicio: Double; var fin: Double? }
    private let candado = NSLock()
    private var pausas: [Tramo] = []

    init() {}

    var enPausa: Bool { candado.lock(); defer { candado.unlock() }; return pausas.last.map { $0.fin == nil } ?? false }

    /// Los empalmes de las pausas ya cerradas, en orden, en tiempo corrido.
    var empalmes: [Double] {
        let p = copia()
        return p.filter { $0.fin != nil }.map { Self.corridoSinPausa($0.inicio, p) }
    }

    /// Empieza una pausa en `t`. Falso (y no hace nada) si ya hay una abierta.
    func pausar(en t: Double) -> Bool {
        candado.lock(); defer { candado.unlock() }
        if let u = pausas.last, u.fin == nil { return false }
        pausas.append(Tramo(inicio: t, fin: nil))
        return true
    }

    /// Cierra la pausa abierta en `t` y devuelve su empalme. Nil (y no hace nada) si no hay pausa abierta.
    func reanudar(en t: Double) -> Double? {
        candado.lock(); defer { candado.unlock() }
        guard let u = pausas.last, u.fin == nil else { return nil }
        pausas[pausas.count - 1].fin = max(t, u.inicio)
        return Self.corridoSinPausa(u.inicio, pausas)
    }

    /// `t` menos lo pausado antes de `t`, o nil si `t` cae en una pausa o si lo que empieza en `t` y dura `duracion`
    /// (un buffer de audio) alcanza el inicio de una pausa. El microsegundo de margen deja pasar el buffer que termina
    /// justo donde empieza la pausa.
    func corrido(_ t: Double, duracion: Double = 0) -> Double? {
        Self.corrido(t, duracion: duracion, copia())
    }

    /// El valor corrido de `t` o, si `t` cae en una pausa, el del inicio de esa pausa. Para lo que no se descarta
    /// (el área grabada, la hora de parada): lo de la pausa queda en su empalme.
    func limitado(_ t: Double) -> Double {
        let p = copia()
        let dentro = p.first { $0.inicio <= t && t < ($0.fin ?? .infinity) }
        return Self.corridoSinPausa(dentro?.inicio ?? t, p)
    }

    /// Los tramos de `[t, t + duracion]` que quedan fuera de las pausas, en orden y en el reloj del sistema. Lo que la
    /// regla de `corrido` deja pasar entero es un solo tramo; un buffer que cruza un borde de pausa da sus partes de
    /// fuera (dos si la pausa es más corta que el buffer).
    func fuera(_ t: Double, duracion: Double) -> [(inicio: Double, fin: Double)] {
        let p = copia()
        let fin = t + duracion
        if Self.corrido(t, duracion: duracion, p) != nil { return [(t, fin)] }
        var tramos: [(inicio: Double, fin: Double)] = []
        var desde = t
        for x in p {
            let b = x.fin ?? .infinity
            guard b > desde, x.inicio < fin else { continue }
            if x.inicio > desde { tramos.append((desde, x.inicio)) }
            desde = b
            if desde >= fin { break }
        }
        if desde < fin { tramos.append((desde, fin)) }
        return tramos
    }

    /// Descarta los elementos cuyo tiempo cae en una pausa y corre el tiempo de los demás.
    func correr<T>(_ items: [T], tiempo: WritableKeyPath<T, Double>) -> [T] {
        let p = copia()
        guard !p.isEmpty else { return items }
        return items.compactMap { x in
            guard let c = Self.corrido(x[keyPath: tiempo], duracion: 0, p) else { return nil }
            var y = x; y[keyPath: tiempo] = c; return y
        }
    }

    private func copia() -> [Tramo] { candado.lock(); defer { candado.unlock() }; return pausas }

    private static func corrido(_ t: Double, duracion: Double, _ p: [Tramo]) -> Double? {
        for x in p {
            let fin = x.fin ?? .infinity
            if x.inicio <= t && t < fin { return nil }
            if t < x.inicio && t + duracion > x.inicio + 1e-6 { return nil }
        }
        return corridoSinPausa(t, p)
    }

    /// `t` menos la duración de las pausas cerradas que terminan antes de `t` o en `t`.
    private static func corridoSinPausa(_ t: Double, _ p: [Tramo]) -> Double {
        p.reduce(t) { r, x in
            guard let fin = x.fin, fin <= t else { return r }
            return r - (fin - x.inicio)
        }
    }
}

/// Numera los marcadores de una grabación (desde 1). Uno puesto durante una pausa no se guarda y no gasta número.
struct ContadorMarcadores {
    private var ultimo = 0

    /// El marcador de `t` (reloj del sistema) en tiempo corrido, o nil si `t` cae en una pausa.
    mutating func marcar(en t: Double, reloj: RelojPausa) -> Marcador? {
        guard let c = reloj.corrido(t) else { return nil }
        ultimo += 1
        return Marcador(id: ultimo, t: c)
    }
}

/// Suelta en cada empalme los botones que quedaron apretados antes de él: la subida pudo caer en la pausa y el cursor
/// no puede quedar apretado el resto del video. La subida va en el empalme, en la posición de la bajada. `clics` y
/// `empalmes` en el mismo tiempo (relativo o corrido).
func cerrarClicsEnEmpalmes(_ clics: [Clic], empalmes: [Double]) -> [Clic] {
    guard !empalmes.isEmpty else { return clics }
    let ordenados = clics.enumerated().sorted { ($0.element.t, $0.offset) < ($1.element.t, $1.offset) }.map(\.element)
    let pendientes = empalmes.sorted()
    var abiertas: [Boton: Clic] = [:]
    var resultado: [Clic] = []
    var i = 0
    func soltar(en e: Double) {
        for boton in [Boton.izquierdo, .derecho] {
            guard let b = abiertas.removeValue(forKey: boton) else { continue }
            resultado.append(Clic(t: e, x: b.x, y: b.y, boton: boton, baja: false))
        }
    }
    for c in ordenados {
        while i < pendientes.count, pendientes[i] <= c.t { soltar(en: pendientes[i]); i += 1 }
        abiertas[c.boton] = c.baja ? c : nil
        resultado.append(c)
    }
    while i < pendientes.count { soltar(en: pendientes[i]); i += 1 }
    return resultado
}

/// Una copia de `buffer` con todos sus tiempos `desfase` segundos antes. `desfase` se lleva a la escala del PTS del
/// buffer para no perder precisión. Nil si CoreMedia no pudo copiarlo.
func conTiempoCorrido(_ buffer: CMSampleBuffer, desfase: Double) -> CMSampleBuffer? {
    let pts = CMSampleBufferGetPresentationTimeStamp(buffer)
    let menos = CMTime(seconds: desfase, preferredTimescale: pts.isValid && pts.timescale > 0 ? pts.timescale : 1_000_000_000)
    var cuenta: CMItemCount = 0
    guard CMSampleBufferGetSampleTimingInfoArray(buffer, entryCount: 0, arrayToFill: nil, entriesNeededOut: &cuenta) == noErr,
          cuenta > 0 else { return nil }
    var tiempos = [CMSampleTimingInfo](repeating: CMSampleTimingInfo(), count: cuenta)
    guard CMSampleBufferGetSampleTimingInfoArray(buffer, entryCount: cuenta, arrayToFill: &tiempos, entriesNeededOut: &cuenta) == noErr
    else { return nil }
    for k in tiempos.indices {
        if tiempos[k].presentationTimeStamp.isValid {
            tiempos[k].presentationTimeStamp = CMTimeSubtract(tiempos[k].presentationTimeStamp, menos)
        }
        if tiempos[k].decodeTimeStamp.isValid { tiempos[k].decodeTimeStamp = CMTimeSubtract(tiempos[k].decodeTimeStamp, menos) }
    }
    var copia: CMSampleBuffer?
    guard CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: buffer, sampleTimingEntryCount: cuenta,
                                                sampleTimingArray: &tiempos, sampleBufferOut: &copia) == noErr else { return nil }
    return copia
}

/// Un buffer de audio PCM con solo las muestras `desde..<hasta` (copiadas) y PTS `pts`. Sirve para audio entrelazado
/// y no entrelazado (un AudioBuffer por canal, como lo entrega ScreenCaptureKit). Nil si no es PCM o el rango no cabe.
func recortarAudio(_ b: CMSampleBuffer, desde: Int, hasta: Int, pts: CMTime) -> CMSampleBuffer? {
    guard let formato = CMSampleBufferGetFormatDescription(b),
          let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(formato)?.pointee,
          asbd.mFormatID == kAudioFormatLinearPCM, asbd.mFramesPerPacket == 1, asbd.mBytesPerFrame > 0,
          0 <= desde, desde < hasta, hasta <= CMSampleBufferGetNumSamples(b) else { return nil }
    var tamano = 0
    guard CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
        b, bufferListSizeNeededOut: &tamano, bufferListOut: nil, bufferListSize: 0, blockBufferAllocator: nil,
        blockBufferMemoryAllocator: nil, flags: 0, blockBufferOut: nil) == noErr, tamano > 0 else { return nil }
    let memoria = UnsafeMutableRawPointer.allocate(byteCount: tamano, alignment: 16)
    defer { memoria.deallocate() }
    let lista = memoria.bindMemory(to: AudioBufferList.self, capacity: 1)
    var bloque: CMBlockBuffer?
    guard CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
        b, bufferListSizeNeededOut: nil, bufferListOut: lista, bufferListSize: tamano, blockBufferAllocator: nil,
        blockBufferMemoryAllocator: nil, flags: 0, blockBufferOut: &bloque) == noErr else { return nil }
    return withExtendedLifetime(bloque) { () -> CMSampleBuffer? in
        let porCuadro = Int(asbd.mBytesPerFrame)       // por AudioBuffer: todos los canales si es entrelazado, uno si no
        let entrada = UnsafeMutableAudioBufferListPointer(lista)
        let salida = AudioBufferList.allocate(maximumBuffers: entrada.count)
        defer { free(salida.unsafeMutablePointer) }
        for k in 0..<entrada.count {
            let a = entrada[k]
            guard let datos = a.mData, Int(a.mDataByteSize) >= hasta * porCuadro else { return nil }
            salida[k] = AudioBuffer(mNumberChannels: a.mNumberChannels, mDataByteSize: UInt32((hasta - desde) * porCuadro),
                                    mData: datos.advanced(by: desde * porCuadro))
        }
        var nuevo: CMSampleBuffer?
        guard CMAudioSampleBufferCreateWithPacketDescriptions(
                allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil,
                formatDescription: formato, sampleCount: hasta - desde, presentationTimeStamp: pts, packetDescriptions: nil,
                sampleBufferOut: &nuevo) == noErr, let nuevo,
              // Copia los datos en un bloque propio del buffer nuevo.
              CMSampleBufferSetDataBufferFromAudioBufferList(nuevo, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil,
                                                             flags: 0, bufferList: salida.unsafePointer) == noErr
        else { return nil }
        return nuevo
    }
}
