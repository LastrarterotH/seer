import Foundation
import AVFoundation
import MediaToolbox
import os

// El procesamiento de audio propio (decisión 10): un `MTAudioProcessingTap` por pista de composición que multiplica
// cada muestra por la envolvente de su carril y, si algún valor pasa de 1, la pasa por un limitador. Va después del
// cambio de tiempo (PostEffects), así el tiempo que entrega es el del video final, el de la envolvente. El volumen de la
// mezcla se aplica después del tap (lo mide "composición: la voz y su limpia juntas no pasan del umbral en la vista
// previa"): el limitador acota la señal antes del reparto v·(1 − p) y v·p de Limpiar voz, y la suma de las dos tampoco
// pasa del umbral. Sirve igual al reproductor de la vista previa y al lector de la exportación.
// La envolvente vive en una `FuenteEnvolvente`: la vista previa la cambia mientras el tap suena (un arrastre de volumen no
// puede reemplazar el `audioMix`, porque AVPlayer rearma el audio con cada mezcla nueva y a 10 Hz nunca vuelve a procesar).
// El tap lee la fuente una vez por buffer, tras un candado.
// Limpiar voz en la vista previa (decisión 9): cuánto suena cada pista de un par original y limpia lo lee el tap de una
// `ParFactores` y lo multiplica después del limitador, con una rampa de 10 ms (`RampaFactor`). Es lo mismo que la exportación
// pone en `setVolume` (el producto es lineal), así que las dos suenan igual.

/// La envolvente vigente de un carril, compartida entre quien la cambia (hilo principal) y los taps que la leen (hilo de
/// audio). Un candado corto protege la copia: la `Envolvente` es un valor.
final class FuenteEnvolvente: @unchecked Sendable {
    private let candado: OSAllocatedUnfairLock<Envolvente>
    /// La envolvente anterior, solo del hilo principal: conserva una referencia hasta el siguiente `fijar`, así el último
    /// `free` de sus arreglos no cae en el hilo de audio ni dentro del candado.
    private var retirada: Envolvente?
    init(_ e: Envolvente) { candado = OSAllocatedUnfairLock(initialState: e) }
    var actual: Envolvente { candado.withLock { $0 } }
    func fijar(_ e: Envolvente) {
        let vieja = candado.withLock { actual -> Envolvente in
            let anterior = actual
            actual = e
            return anterior
        }
        retirada = vieja
    }
}

/// Decisión 9: cuánto suena el original y cuánto la limpia. Encendido (1 − c, c) con c recortado a 0…1 (si no es finito, 0);
/// apagado (1, 0). Los usan las dos mezclas: la exportación en `setVolume` y la vista previa en la fuente del tap.
func factoresLimpiarVoz(encendido: Bool, cuanto: Double) -> (original: Float, limpia: Float) {
    guard encendido else { return (1, 0) }
    let c = Float(cuanto.isFinite ? min(max(cuanto, 0), 1) : 0)
    return (1 - c, c)
}

/// El par (original, limpia) de Limpiar voz, compartido entre quien lo cambia (hilo principal) y los taps de los pares (hilo de
/// audio). Se escribe de una vez, bajo un mismo candado, y cada tap lo toma por ciclo de render: así los dos taps de un par
/// usan siempre el mismo par y la suma es 1 aun si el cambio cae entre sus lecturas. El ciclo se reconoce por el inicio de su
/// buffer (el tiempo que entrega `MTAudioProcessingTapGetSourceAudio`): el primer tap que ve un inicio distinto del último pasa
/// el par pendiente a vigente, y todos los taps con ese inicio reciben ese vigente, en cualquier orden.
final class ParFactores: @unchecked Sendable {
    private struct Estado {
        var pendiente: (original: Float, limpia: Float)
        var vigente: (original: Float, limpia: Float)
        var ultimoInicio = Double.nan
    }
    private let candado: OSAllocatedUnfairLock<Estado>
    init(original: Float, limpia: Float) {
        candado = OSAllocatedUnfairLock(initialState: Estado(pendiente: (original, limpia), vigente: (original, limpia)))
    }
    /// Hilo principal: el par que sonará desde el ciclo siguiente.
    func fijar(original: Float, limpia: Float) {
        candado.withLock { $0.pendiente = (original, limpia) }
    }
    /// Hilo de audio, una vez por buffer: el par de este ciclo. Un inicio que difiere del último en más de `tolerancia`
    /// (o no numérico, o hacia atrás) es otro ciclo y toma el par pendiente.
    func paraCiclo(inicio: Double, tolerancia: Double) -> (original: Float, limpia: Float) {
        candado.withLock { e in
            if !(abs(inicio - e.ultimoInicio) <= tolerancia) {
                e.vigente = e.pendiente
                e.ultimoInicio = inicio
            }
            return e.vigente
        }
    }
}

/// Decisión 11: el factor que suena en cada cuadro. Parte del valor inicial y, cuando el objetivo cambia, va hacia él en
/// una rampa lineal de `largo` cuadros (sigue entre buffers). Sin cambio de objetivo no hay rampa. No reserva memoria.
struct RampaFactor {
    private var valor: Float
    private var objetivo: Float
    private var paso: Float = 0
    private var restantes = 0
    private let largo: Int

    init(inicial: Float, largo: Int) {
        valor = inicial; objetivo = inicial; self.largo = max(1, largo)
    }

    /// Escribe en `destino` el factor de cada uno de los `cuadros` de este buffer y avanza.
    mutating func avanzar(hacia nuevo: Float, cuadros: Int, en destino: UnsafeMutablePointer<Float>) {
        if nuevo != objetivo {
            objetivo = nuevo
            paso = (nuevo - valor) / Float(largo)
            restantes = largo
        }
        for k in 0..<cuadros {
            if restantes > 0 {
                restantes -= 1
                valor = restantes == 0 ? objetivo : valor + paso
            }
            destino[k] = valor
        }
    }
}

/// Lo que el tap necesita entre llamadas. Solo lo toca el hilo de audio del tap (prepare y process van en orden); lo único
/// compartido es la fuente de la envolvente y el par de factores, que tienen su propio candado.
private final class EstadoProcesador {
    let fuente: FuenteEnvolvente
    let par: ParFactores?           // el par de Limpiar voz de la vista previa; nil en cualquier otro tap
    let limpia: Bool                // la pista es la voz limpia (con `par`)
    var rampa: RampaFactor?         // desde el primer buffer, que empieza en el valor de su ciclo, sin rampa
    var largoRampa = 1
    /// El factor de cada cuadro del buffer: se reserva en prepare con `maxFrames` y se libera en unprepare.
    var factores: UnsafeMutablePointer<Float>?
    var capacidad = 0
    var frecuencia = 48_000.0
    var flotante = false            // el formato de prepare es float de 32 bits: si no, el audio pasa tal cual
    var limitadores: [Limitador] = []   // uno por canal, desde prepare
    var limitaba = false            // el buffer anterior pasó por el limitador: si no, al encenderse arranca desde 1
    /// Dónde termina (segundos del video final) el último buffer procesado; NaN hasta el primero. Sirve si un buffer llega
    /// sin rango de tiempo.
    var siguiente = Double.nan

    init(_ f: FuenteEnvolvente, par: ParFactores?, limpia: Bool) { fuente = f; self.par = par; self.limpia = limpia }
    deinit { liberarFactores() }

    func liberarFactores() {
        factores?.deallocate()
        factores = nil
        capacidad = 0
    }

    static func de(_ tap: MTAudioProcessingTap) -> EstadoProcesador {
        Unmanaged<EstadoProcesador>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    }
}

/// Decisión 10, para la exportación. nil si `e.neutra`; si no, el tap de una fuente fija.
func procesadorDeAudio(_ e: Envolvente) -> MTAudioProcessingTap? {
    guard !e.neutra else { return nil }
    return procesadorDeAudio(FuenteEnvolvente(e), par: nil, limpia: false)
}

/// Decisión 10. Por canal: muestra · envolvente.ganancia(en: t) y, si la envolvente supera 1, el limitador. Crea el tap
/// aunque la envolvente sea neutra: la vista previa lo necesita para poder cambiarla después.
/// Con `par` (decisión 9), multiplica después del limitador por el factor de su rol (original o `limpia`) del par de cada ciclo, con rampa; y si el formato no es float32
/// (decisión 12), pone en cero el buffer de una pista `limpia` y deja pasar el del original.
func procesadorDeAudio(_ fuente: FuenteEnvolvente, par: ParFactores? = nil, limpia: Bool = false) -> MTAudioProcessingTap? {
    let estado = EstadoProcesador(fuente, par: par, limpia: limpia)
    var llamadas = MTAudioProcessingTapCallbacks(
        version: kMTAudioProcessingTapCallbacksVersion_0,
        clientInfo: Unmanaged.passUnretained(estado).toOpaque(),
        init: iniciarProcesador, finalize: terminarProcesador, prepare: prepararProcesador,
        unprepare: desprepararProcesador, process: procesarAudio)
    var tap: MTAudioProcessingTap?
    // init corre antes de que MTAudioProcessingTapCreate vuelva: ahí la caja queda retenida por el tap.
    let resultado = withExtendedLifetime(estado) {
        MTAudioProcessingTapCreate(kCFAllocatorDefault, &llamadas, kMTAudioProcessingTapCreationFlag_PostEffects, &tap)
    }
    return resultado == noErr ? tap : nil
}

/// La caja pasa a ser del tap: se retiene aquí y se suelta en `terminarProcesador`.
private let iniciarProcesador: MTAudioProcessingTapInitCallback = { _, info, almacen in
    guard let info else { return }
    almacen.pointee = Unmanaged<EstadoProcesador>.fromOpaque(info).retain().toOpaque()
}

private let terminarProcesador: MTAudioProcessingTapFinalizeCallback = { tap in
    Unmanaged<EstadoProcesador>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
}

private let desprepararProcesador: MTAudioProcessingTapUnprepareCallback = { tap in
    EstadoProcesador.de(tap).liberarFactores()
}

private let prepararProcesador: MTAudioProcessingTapPrepareCallback = { tap, maxFrames, formato in
    let e = EstadoProcesador.de(tap)
    let f = formato.pointee
    e.frecuencia = f.mSampleRate
    e.flotante = f.mFormatID == kAudioFormatLinearPCM && f.mFormatFlags & kAudioFormatFlagIsFloat != 0
        && f.mBitsPerChannel == 32 && f.mSampleRate > 0
    e.limitadores = (0..<Int(f.mChannelsPerFrame)).map { _ in Limitador(frecuencia: f.mSampleRate) }
    e.siguiente = .nan
    e.limitaba = false
    e.liberarFactores()
    e.rampa = nil
    if e.par != nil {
        if e.flotante {
            e.capacidad = max(1, Int(maxFrames))
            e.factores = .allocate(capacity: e.capacidad)
            e.largoRampa = max(1, Int((f.mSampleRate * 0.01).rounded()))
        } else if e.limpia {
            NSLog("Seer: el audio de la vista previa no es float32: la voz limpia no suena (suena como con Limpiar voz apagado).")
        }
    }
}

/// Multiplica `n` cuadros de la lista, desde el cuadro `desde`, por el factor de cada uno.
private func multiplicarPorFactores(_ buffers: UnsafeMutableAudioBufferListPointer, desde: Int, n: Int,
                                    factores: UnsafePointer<Float>) {
    for b in buffers {
        let nc = Int(b.mNumberChannels)
        guard nc > 0, let datos = b.mData?.assumingMemoryBound(to: Float.self) else { continue }
        let disponibles = min(n, Int(b.mDataByteSize) / (nc * 4) - desde)
        guard disponibles > 0 else { continue }
        for k in 0..<disponibles {
            for c in 0..<nc { datos[(desde + k) * nc + c] *= factores[k] }
        }
    }
}

/// Pide el audio de origen con su rango de tiempo y aplica la envolvente en `inicio + k/frecuencia` a cada cuadro `k`.
/// Sirve para buffers intercalados y no intercalados: los canales se cuentan a lo largo de la lista.
/// Si no llega el audio de origen, entrega 0 cuadros: el contenido de la lista queda indefinido y no se toca ni se deja
/// pasar (una salida corta es un caso que la API ya contempla, como el final del origen). Si llega sin rango de tiempo,
/// sigue desde donde terminó el buffer anterior; si no hay anterior, silencio: nunca sale audio sin su envolvente (un
/// tramo al 0 % no deja escapar un golpe).
private let procesarAudio: MTAudioProcessingTapProcessCallback = { tap, cuadros, _, lista, cuadrosSalida, banderasSalida in
    var rango = CMTimeRange.invalid
    guard MTAudioProcessingTapGetSourceAudio(tap, cuadros, lista, banderasSalida, &rango, cuadrosSalida) == noErr else {
        cuadrosSalida.pointee = 0
        return
    }
    let e = EstadoProcesador.de(tap)
    let buffers = UnsafeMutableAudioBufferListPointer(lista)
    guard e.flotante else {
        // Decisión 12: sin float32 no se puede mezclar; la limpia calla y el original pasa (como Limpiar voz apagado).
        if e.par != nil, e.limpia {
            for b in buffers { if let datos = b.mData { memset(datos, 0, Int(b.mDataByteSize)) } }
        }
        return
    }
    let envolvente = e.fuente.actual          // una lectura por buffer
    let n = Int(cuadrosSalida.pointee)
    let inicio = rango.start.isNumeric ? rango.start.seconds : e.siguiente
    // El par de este ciclo se toma una vez por buffer y su factor se aplica al final, después del limitador (decisión 9).
    defer {
        if let par = e.par, let factores = e.factores {
            let ciclo = par.paraCiclo(inicio: inicio, tolerancia: 0.5 / e.frecuencia)
            let objetivo = e.limpia ? ciclo.limpia : ciclo.original
            var rampa = e.rampa ?? RampaFactor(inicial: objetivo, largo: e.largoRampa)   // el primer buffer, sin rampa
            var hecho = 0
            while hecho < n {
                let trozo = min(n - hecho, e.capacidad)
                rampa.avanzar(hacia: objetivo, cuadros: trozo, en: factores)
                multiplicarPorFactores(buffers, desde: hecho, n: trozo, factores: factores)
                hecho += trozo
            }
            e.rampa = rampa
        }
    }
    if envolvente.neutra {
        // El audio pasa tal cual, pero el rango se sigue anotando: si la envolvente deja de ser neutra a mitad, el primer
        // buffer sin rango sigue desde aquí.
        if inicio.isFinite { e.siguiente = inicio + Double(n) / e.frecuencia }
        e.limitaba = false
        return
    }
    guard inicio.isFinite else {
        for b in buffers { if let datos = b.mData { memset(datos, 0, Int(b.mDataByteSize)) } }
        return
    }
    e.siguiente = inicio + Double(n) / e.frecuencia
    let limitar = envolvente.superaUno
    if limitar, !e.limitaba {
        for i in e.limitadores.indices { e.limitadores[i].reiniciar() }
    }
    e.limitaba = limitar
    for k in 0..<n {
        let g = Float(envolvente.ganancia(en: inicio + Double(k) / e.frecuencia))
        var canal = 0
        for b in buffers {
            let nc = Int(b.mNumberChannels)
            defer { canal += nc }
            guard let datos = b.mData?.assumingMemoryBound(to: Float.self), (k + 1) * nc * 4 <= Int(b.mDataByteSize) else { continue }
            for c in 0..<nc {
                var x = datos[k * nc + c] * g
                if limitar, canal + c < e.limitadores.count { x = e.limitadores[canal + c].procesar(x) }
                datos[k * nc + c] = x
            }
        }
    }
}
