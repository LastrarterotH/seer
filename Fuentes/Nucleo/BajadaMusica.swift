import Foundation
import AVFoundation

// La actividad de la voz y la curva que baja la música cuando alguien habla (diseño 3.3, decisiones 16 a 21 del plan 6):
// los niveles del micrófono cada 10 ms (con caché en disco), los intervalos de voz, la sonoridad V de lo que se oye y la
// curva de ganancia de la música. Todo es lógica pura salvo `CacheNiveles` y `ActividadVoz.cargar`, que leen audio.

/// Todas las cifras de la bajada y del nivel (diseño 3.3), en un solo lugar para afinarlas de oído.
struct AjustesBajadaMusica: Equatable {
    var bajada = 8.0, anticipo = 0.3, espera = 0.5, subida = 1.0, pausaQueNoSube = 2.0     // dB y s
    var pisoEntrada = -55.0, bajoVcruda = 20.0, histeresis = 6.0, ventanaNivel = 0.05
    var percentilRuido = 10.0, ventanaRuido = 30.0, pasoRuido = 1.0, margenVoz = 10.0, sobreRuidoEntra = 6.0, sobreRuidoSale = 3.0   // decisión 17
    var rafagaMinima = 0.2, huecoQueSeUne = 0.25, carrilQueSeOye = 0.1
    var sobreVEnPausa = 4.0, pausaMinima = -40.0, pausaMaxima = -6.0, vSinVoz = -16.0, vozMonoEnEstereo = 3.0
    var pasoRampa = 0.05
    static let deSeer = AjustesBajadaMusica()
}

/// Un punto de la curva de la música: tiempo del video final y ganancia lineal.
struct PuntoCurva: Equatable { var t: Double; var valor: Double }
struct IntervaloVoz: Equatable { var inicio, fin: Double }
/// Los niveles de un archivo del micrófono puestos en la grabación (`ubicarAudio`): `enVideo` s después de la pantalla,
/// descartando `recorte` s de su comienzo.
struct SegmentoNiveles: Equatable { var enVideo, recorte: Double; var niveles: [UInt8] }

// MARK: Niveles de cada archivo

/// Decisión 16: los niveles (un byte por 10 ms, `nivelEnByte`) de cada archivo del micrófono, en memoria y en
/// `<carpeta>/cache/niveles/<archivo>.niveles`. El audio se lee por partes, nunca entero; los niveles pesan 100 bytes por
/// segundo. Se puede usar desde cualquier hilo.
final class CacheNiveles: @unchecked Sendable {
    static let porSegundo = 100
    private static let marca: [UInt8] = Array("SNIV".utf8)
    private static let version: UInt8 = 1

    private let carpeta: URL
    private let origen: URL
    private let directorio: URL
    private let candado = NSLock()
    private let memoria = NSCache<NSString, NSData>()
    private var contados = 0
    private var sinDisco = false

    /// Cuántos archivos se calcularon del audio (no cuenta los que salieron de memoria o de disco).
    var calculados: Int { candado.lock(); defer { candado.unlock() }; return contados }

    /// `carpeta` es la de la grabación. El audio se lee de `origen` (por defecto la misma carpeta).
    init(carpeta: URL, origen: URL? = nil) {
        self.carpeta = carpeta
        self.origen = origen ?? carpeta
        directorio = carpeta.appendingPathComponent("cache/niveles")
        memoria.countLimit = 8
    }

    /// Los niveles de `archivo`, de memoria, de disco o calculados (y guardados). Lanza `ErrorExportador.cancelada` si
    /// `cancelado()` dice que sí, y un error de lectura si el archivo no se puede leer.
    func niveles(_ archivo: String, cancelado: () -> Bool) throws -> [UInt8] {
        if cancelado() { throw ErrorExportador.cancelada }
        if let guardados = memoria.object(forKey: archivo as NSString) { return [UInt8](guardados as Data) }
        if let leidos = leerDeDisco(archivo) {
            memoria.setObject(Data(leidos) as NSData, forKey: archivo as NSString)
            return leidos
        }
        let nuevos = try calcular(archivo, cancelado: cancelado)
        memoria.setObject(Data(nuevos) as NSData, forKey: archivo as NSString)
        candado.lock(); contados += 1; candado.unlock()
        escribirEnDisco(archivo, nuevos)
        return nuevos
    }

    /// De las energías de 10 ms del medidor (la suma de los canales) al byte de nivel: la media de potencia de los canales.
    /// Un estéreo con los dos canales iguales da los mismos bytes que el mono (los +3 dB van solo en V).
    static func bytes(energias: [Double], canales: Int) -> [UInt8] {
        let n = Double(max(1, canales))
        return energias.map { nivelEnByte(10 * log10($0 / n)) }
    }

    // MARK: Cálculo

    private func calcular(_ archivo: String, cancelado: () -> Bool) throws -> [UInt8] {
        let url = origen.appendingPathComponent(archivo)
        guard FileManager.default.fileExists(atPath: url.path) else { throw ErrorExportador.falta(L("Falta el audio \(archivo).")) }
        let asset = AVURLAsset(url: url)
        guard let pista = try esperarAsync({ try await asset.loadTracks(withMediaType: .audio).first }) else {
            throw ErrorExportador.lectura(L("\(archivo) no tiene audio."))
        }
        let lector = try AVAssetReader(asset: asset)
        let salida = AVAssetReaderTrackOutput(track: pista, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false, AVSampleRateKey: 48_000,
        ])
        salida.alwaysCopiesSampleData = false
        guard lector.canAdd(salida) else { throw ErrorExportador.lectura(L("No pude leer el audio de \(archivo).")) }
        lector.add(salida)
        guard lector.startReading() else { throw ErrorExportador.lectura(L("No pude leer el audio de \(archivo).")) }

        var medidor: MedidorSonoridad?
        var canales = 0
        var trozo = [Float](repeating: 0, count: 8192)
        var separados: [UnsafeMutablePointer<Float>] = []
        defer { separados.forEach { $0.deallocate() } }
        while let buffer = salida.copyNextSampleBuffer() {
            if cancelado() { lector.cancelReading(); throw ErrorExportador.cancelada }
            guard let bloque = CMSampleBufferGetDataBuffer(buffer),
                  let formato = CMSampleBufferGetFormatDescription(buffer),
                  let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(formato)?.pointee else { continue }
            let c = max(Int(asbd.mChannelsPerFrame), 1)
            if medidor == nil || c != canales {
                guard medidor == nil else { throw ErrorExportador.lectura(L("\(archivo) cambia de canales a mitad del audio.")) }
                canales = c
                medidor = MedidorSonoridad(canales: c)
                separados = (0..<c).map { _ in UnsafeMutablePointer<Float>.allocate(capacity: 8192 / c + 1) }
            }
            let total = CMBlockBufferGetDataLength(bloque) / (4 * c) * c          // muestras, sin cuadros a medias
            var hecho = 0
            while hecho < total {
                let n = min(trozo.count / c * c, total - hecho)
                let estado = trozo.withUnsafeMutableBytes {
                    CMBlockBufferCopyDataBytes(bloque, atOffset: hecho * 4, dataLength: n * 4, destination: $0.baseAddress!)
                }
                guard estado == kCMBlockBufferNoErr else { throw ErrorExportador.lectura(L("No pude leer el audio de \(archivo).")) }
                let cuadros = n / c
                for k in 0..<cuadros { for ch in 0..<c { separados[ch][k] = trozo[k * c + ch] } }
                medidor?.agregar(separados.map { UnsafePointer($0) }, cuadros: cuadros)
                hecho += n
            }
        }
        guard lector.status == .completed, let medido = medidor else { throw ErrorExportador.lectura(L("No pude leer el audio de \(archivo).")) }
        return Self.bytes(energias: medido.energias10ms, canales: canales)
    }

    // MARK: Disco

    private func ruta(_ archivo: String) -> URL { directorio.appendingPathComponent(archivo + ".niveles") }

    /// "SNIV", la versión (1), la cantidad (UInt32, little endian) y los niveles; lo que no cuadra con eso es nil.
    private func leerDeDisco(_ archivo: String) -> [UInt8]? {
        guard let datos = try? Data(contentsOf: ruta(archivo), options: .mappedIfSafe), datos.count >= 9,
              Array(datos.prefix(4)) == Self.marca, datos[datos.startIndex + 4] == Self.version else { return nil }
        let n = datos.dropFirst(5).prefix(4).enumerated().reduce(0) { $0 | Int($1.element) << (8 * $1.offset) }
        guard datos.count == 9 + n else { return nil }
        return Array(datos.dropFirst(9))
    }

    private func escribirEnDisco(_ archivo: String, _ niveles: [UInt8]) {
        candado.lock(); let apagado = sinDisco; candado.unlock()
        guard !apagado else { return }
        var datos = Data(Self.marca)
        datos.append(Self.version)
        withUnsafeBytes(of: UInt32(niveles.count).littleEndian) { datos.append(contentsOf: $0) }
        datos.append(contentsOf: niveles)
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

// MARK: Actividad de la voz

/// Los niveles de cada segmento del micrófono puestos en la grabación, los intervalos de voz (tiempo de la grabación) y
/// `Vcruda`, la sonoridad integrada de todo el micrófono sin ganancias ni los +3 dB (decisión 17).
struct ActividadVoz: Equatable {
    var segmentos: [SegmentoNiveles]
    var intervalos: [IntervaloVoz]
    var vCruda: Double?

    private static let porSegundo = Double(CacheNiveles.porSegundo)

    /// La potencia que representa cada byte de nivel.
    private static let potencias: [Double] = (0...255).map { pow(10, dbDeByte(UInt8($0)) / 10) }
    static func potencia(_ b: UInt8) -> Double { potencias[Int(b)] }

    /// Lee los niveles de cada archivo del micrófono de `eventos` (`archivosDeCarril(.voz, …)`, los que existen) y calcula la
    /// actividad. Un archivo que existe y no se lee es un error.
    static func cargar(eventos: Eventos, carpeta: URL, ajustes: AjustesBajadaMusica, cancelado: () -> Bool) throws -> ActividadVoz {
        let cache = CacheNiveles(carpeta: carpeta)
        var segmentos: [SegmentoNiveles] = []
        for (archivo, inicio) in archivosDeCarril(.voz, eventos: eventos) {
            guard FileManager.default.fileExists(atPath: carpeta.appendingPathComponent(archivo).path) else { continue }
            let niveles = try cache.niveles(archivo, cancelado: cancelado)
            let u = ubicarAudio(inicio: inicio, pantallaInicio: eventos.pantallaInicio)
            segmentos.append(SegmentoNiveles(enVideo: u.enVideo, recorte: u.recorte, niveles: niveles))
        }
        return calcular(segmentos: segmentos, ajustes: ajustes)
    }

    /// Los niveles de todos los segmentos en una sola línea de 10 ms desde el comienzo de la grabación (donde dos
    /// segmentos se pisan manda el más alto; lo que ninguno cubre queda en 0).
    static func linea(de segmentos: [SegmentoNiveles]) -> [UInt8] {
        var linea: [UInt8] = []
        for s in segmentos {
            let desplazamiento = Int(((s.enVideo - s.recorte) * porSegundo).rounded())
            let primero = max(0, Int((s.recorte * porSegundo).rounded()))
            guard primero < s.niveles.count else { continue }
            let fin = desplazamiento + s.niveles.count
            if fin > linea.count { linea += [UInt8](repeating: 0, count: fin - linea.count) }
            for i in primero..<s.niveles.count {
                let k = desplazamiento + i
                if k >= 0 { linea[k] = max(linea[k], s.niveles[i]) }
            }
        }
        return linea
    }

    /// El percentil de un histograma de casillas de 0,5 dB sobre `total` ventanas: `c/2 − 120` con `c` la menor casilla cuya
    /// cuenta acumulada llega a `ceil(percentil/100 · total)`.
    private static func percentil(_ h: [Int], total: Int, _ p: Double) -> Double {
        let meta = Int((p / 100 * Double(total)).rounded(.up))
        var suma = 0
        for c in 0..<256 {
            suma += h[c]
            if suma >= meta { return Double(c) / 2 - 120 }
        }
        return 127.5 - 120
    }

    /// Puro (lo usan las pruebas): `Vcruda` y los intervalos de voz de los niveles de `segmentos` (decisión 17).
    /// - `w[k]`: el nivel de la ventana de `ventanaNivel` s que termina en `k`, en LUFS; su casilla es de 0,5 dB y todas las
    ///   ventanas cuentan (las de byte 0 valen −120).
    /// - `Ng`: el percentil `percentilRuido` de todas las ventanas. `Vcruda`: la sonoridad de todos los niveles con la
    ///   compuerta absoluta en `max(−70, Ng + margenVoz)`; si da nil no hay intervalos.
    /// - `N`: el mismo percentil en `ventanaRuido` s centrados, cada `pasoRuido` s (histograma deslizante).
    /// - `entra = max(piso, min(max(Vcruda − bajoVcruda, N + sobreRuidoEntra), Vcruda − margenVoz))` y
    ///   `sale = min(entra, max(entra − histeresis, N + sobreRuidoSale))`.
    /// - Un intervalo empieza con `w[k] >= entra` y termina con `w[k] < sale`, corrido media ventana; después se unen los
    ///   huecos de menos de `huecoQueSeUne` s y se descartan las ráfagas de menos de `rafagaMinima` s.
    static func calcular(segmentos: [SegmentoNiveles], ajustes a: AjustesBajadaMusica) -> ActividadVoz {
        let niveles = linea(de: segmentos)
        let largo = niveles.count
        let sinVoz = ActividadVoz(segmentos: segmentos, intervalos: [], vCruda: nil)
        guard largo > 0 else { return sinVoz }
        let energias = niveles.map { potencia($0) }
        let n = max(1, Int((a.ventanaNivel * porSegundo).rounded()))
        var acumulada = [Double](repeating: 0, count: largo + 1)
        for i in 0..<largo { acumulada[i + 1] = acumulada[i] + energias[i] }
        var w = [Double](repeating: 0, count: largo)
        var casillas = [UInt8](repeating: 0, count: largo)
        var global = [Int](repeating: 0, count: 256)
        for k in 0..<largo {
            let suma = acumulada[k + 1] - acumulada[max(0, k + 1 - n)]
            w[k] = -0.691 + 10 * log10(max(suma / Double(n), 1e-30))
            casillas[k] = nivelEnByte(w[k])
            global[Int(casillas[k])] += 1
        }
        let ng = percentil(global, total: largo, a.percentilRuido)
        guard let v = sonoridadIntegrada(energias10ms: energias, compuertaAbsoluta: max(-70, ng + a.margenVoz)) else {
            return sinVoz
        }
        // El ruido local de cada paso, con un histograma deslizante sobre las casillas.
        let paso = max(1, Int((a.pasoRuido * porSegundo).rounded()))
        let medio = Int((a.ventanaRuido * porSegundo / 2).rounded())
        let pasos = (largo + paso - 1) / paso
        var entra = [Double](repeating: 0, count: pasos), sale = [Double](repeating: 0, count: pasos)
        var h = [Int](repeating: 0, count: 256)
        var bajo = 0, alto = 0
        for j in 0..<pasos {
            let desde = max(0, j * paso - medio), hasta = min(largo, j * paso + medio)
            while alto < hasta { h[Int(casillas[alto])] += 1; alto += 1 }
            while bajo < desde { h[Int(casillas[bajo])] -= 1; bajo += 1 }
            let m = hasta - desde
            let ruido = m > 0 ? percentil(h, total: m, a.percentilRuido) : ng
            let e = max(a.pisoEntrada, min(max(v - a.bajoVcruda, ruido + a.sobreRuidoEntra), v - a.margenVoz))
            entra[j] = e
            sale[j] = min(e, max(e - a.histeresis, ruido + a.sobreRuidoSale))
        }
        // La ventana que termina en k representa el instante k − (n − 1) / 2: el intervalo se corre por eso.
        let corrimiento = Double(n - 1) / 2 / porSegundo
        var crudos: [IntervaloVoz] = []
        var inicio: Double?
        for k in 0..<largo {
            let t = Double(k) / porSegundo - corrimiento
            if let i = inicio {
                if w[k] < sale[k / paso] { crudos.append(IntervaloVoz(inicio: i, fin: max(i, t))); inicio = nil }
            } else if w[k] >= entra[k / paso] {
                inicio = max(0, t)
            }
        }
        if let i = inicio { crudos.append(IntervaloVoz(inicio: i, fin: Double(largo) / porSegundo)) }
        var unidos: [IntervaloVoz] = []
        for iv in crudos {
            if let ultimo = unidos.last, iv.inicio - ultimo.fin < a.huecoQueSeUne {
                unidos[unidos.count - 1].fin = max(ultimo.fin, iv.fin)
            } else {
                unidos.append(iv)
            }
        }
        return ActividadVoz(segmentos: segmentos, intervalos: unidos.filter { $0.fin - $0.inicio >= a.rafagaMinima - 1e-9 },
                            vCruda: v)
    }
}

// MARK: Lo que se oye

/// Los instantes de `[desde, hasta]` (tiempo final) en que `volumen × envolvente` llega al umbral. La envolvente de los
/// tramos es lineal por trozos y continua: se parte en sus esquinas y en cada trozo se resuelve el cruce.
private func rangosQueSeOyen(_ desde: Double, _ hasta: Double, envolvente: Envolvente, volumen: Double, umbral: Double) -> [IntervaloVoz] {
    guard hasta > desde else { return [] }
    var cortes = [desde, hasta]
    for t in envolvente.tramos {
        for c in [t.inicio - Envolvente.rampa, t.inicio, t.fin, t.fin + Envolvente.rampa] where c > desde && c < hasta { cortes.append(c) }
    }
    cortes.sort()
    var salida: [IntervaloVoz] = []
    func agregar(_ a: Double, _ b: Double) {
        guard b > a else { return }
        if let ultimo = salida.last, a <= ultimo.fin + 1e-9 { salida[salida.count - 1].fin = b } else { salida.append(IntervaloVoz(inicio: a, fin: b)) }
    }
    for i in 0..<(cortes.count - 1) {
        let x0 = cortes[i], x1 = cortes[i + 1]
        let h0 = volumen * envolvente.ganancia(en: x0), h1 = volumen * envolvente.ganancia(en: x1)
        if h0 >= umbral && h1 >= umbral {
            agregar(x0, x1)
        } else if h0 >= umbral || h1 >= umbral {
            let cruce = x0 + (umbral - h0) / (h1 - h0) * (x1 - x0)
            if h0 >= umbral { agregar(x0, cruce) } else { agregar(cruce, x1) }
        }
    }
    return salida
}

/// Decisión 18: los intervalos de voz que el espectador oye, en tiempo final. Un instante cuenta si no está cortado, su
/// pedazo suena, el micrófono no está en silencio y `volumenMicrofono × (tramos de voz)` llega a `carrilQueSeOye`.
func vozQueSeOye(_ a: ActividadVoz, audio: AudioProyecto, mapa: MapaTiempo, ajustes: AjustesBajadaMusica) -> [IntervaloVoz] {
    let volumen = audio.general.volumenMicrofono
    guard !audio.general.silencioMicrofono, volumen > 0 else { return [] }
    let envolvente = Envolvente(tramos: audio.voz, ganancias: [], mapa: mapa)
    var salida: [IntervaloVoz] = []
    let tramos = mapa.tramos
    for iv in a.intervalos {
        // El primer tramo cuyo fin pasa del inicio del intervalo.
        var bajo = 0, alto = tramos.count
        while bajo < alto {
            let medio = (bajo + alto) / 2
            if tramos[medio].fin > iv.inicio { alto = medio } else { bajo = medio + 1 }
        }
        var i = bajo
        while i < tramos.count, tramos[i].inicio < iv.fin {
            let tr = tramos[i]
            i += 1
            guard tr.suena else { continue }
            let desde = max(iv.inicio, tr.inicio), hasta = min(iv.fin, tr.fin)
            guard hasta > desde else { continue }
            let fa = tr.inicioFinal + (desde - tr.inicio) / tr.velocidad
            let fb = tr.inicioFinal + (hasta - tr.inicio) / tr.velocidad
            for r in rangosQueSeOyen(fa, fb, envolvente: envolvente, volumen: volumen, umbral: ajustes.carrilQueSeOye) {
                if let ultimo = salida.last, r.inicio <= ultimo.fin + 1e-9 {
                    salida[salida.count - 1].fin = max(ultimo.fin, r.fin)
                } else {
                    salida.append(r)
                }
            }
        }
    }
    return salida
}

/// Decisión 19: V, la sonoridad de la voz tal como suena. Cada nivel que cae dentro de un intervalo de voz de la actividad y
/// cuenta según la decisión 18 entra con su potencia por `g²`, con `g = volumenMicrofono × (tramos y Emparejar)`; los demás no entran. V es la integrada de eso más
/// `vozMonoEnEstereo`; sin ningún bloque sobre la compuerta absoluta, `vSinVoz`. `linea`, si se da, es
/// `ActividadVoz.linea(de: a.segmentos)` ya armada (`MemoriaBajadaMusica` la guarda); sin ella se arma aquí.
func sonoridadVoz(_ a: ActividadVoz, audio: AudioProyecto, mapa: MapaTiempo, ajustes: AjustesBajadaMusica,
                  linea dada: [UInt8]? = nil) -> Double {
    let volumen = audio.general.volumenMicrofono
    guard !audio.general.silencioMicrofono, volumen > 0, !a.intervalos.isEmpty else { return ajustes.vSinVoz }
    let linea = dada ?? ActividadVoz.linea(de: a.segmentos)
    let soloTramos = Envolvente(tramos: audio.voz, ganancias: [], mapa: mapa)
    let completa = ComposicionEditada.envolventes(de: audio, mapa: mapa).voz
    let tramos = mapa.tramos
    var energias: [Double] = []
    energias.reserveCapacity(linea.count)
    var j = 0, d = 0
    let intervalos = a.intervalos.sorted { $0.inicio < $1.inicio }
    for k in 0..<linea.count {
        let t = (Double(k) + 0.5) / Double(CacheNiveles.porSegundo)
        // Solo los niveles dentro de un intervalo de voz (el ruido de las pausas no cuenta).
        while d < intervalos.count, intervalos[d].fin <= t { d += 1 }
        guard d < intervalos.count else { break }
        guard intervalos[d].inicio <= t else { continue }
        while j < tramos.count, tramos[j].fin <= t { j += 1 }
        guard j < tramos.count, tramos[j].inicio <= t, tramos[j].suena else { continue }
        let tf = tramos[j].inicioFinal + (t - tramos[j].inicio) / tramos[j].velocidad
        guard volumen * soloTramos.ganancia(en: tf) >= ajustes.carrilQueSeOye else { continue }
        let g = volumen * completa.ganancia(en: tf)
        energias.append(ActividadVoz.potencia(linea[k]) * g * g)
    }
    guard let integrada = sonoridadIntegrada(energias10ms: energias) else { return ajustes.vSinVoz }
    return integrada + ajustes.vozMonoEnEstereo
}

// MARK: La curva

/// El nivel de la música en las pausas, en dB: `clamp(V + sobreVEnPausa, pausaMinima, pausaMaxima)`.
func pausaMusicaDB(v: Double, ajustes a: AjustesBajadaMusica) -> Double {
    min(max(v + a.sobreVEnPausa, a.pausaMinima), a.pausaMaxima)
}

/// Lo mismo como factor lineal.
func nivelPausaMusica(v: Double, ajustes a: AjustesBajadaMusica) -> Double { pow(10, pausaMusicaDB(v: v, ajustes: a) / 20) }

/// Decisión 20: la ganancia de la música a lo largo del video final. En las pausas vale `clamp(V + sobreVEnPausa, pausaMinima,
/// pausaMaxima)` dB y bajo la voz `bajada` dB menos; dos intervalos se unen si el hueco entre ellos es menor que
/// `pausaQueNoSube` o si la bajada del segundo (`s − anticipo`) empezaría antes de que termine la subida del primero
/// (`e + espera + subida`) o en ese mismo instante; cada uno baja en `[s − anticipo, s]`, se queda abajo hasta
/// `e + espera` y sube en `[e + espera, e + espera + subida]`, lineal en dB (con un punto cada `pasoRampa`). Todo se recorta a `[0, duracion]`; el volumen multiplica y el resultado no pasa de 1.
/// Los tramos planos no llevan puntos intermedios.
func curvaMusica(voz: [IntervaloVoz], v: Double, volumen: Double, duracion: Double, ajustes a: AjustesBajadaMusica) -> [PuntoCurva] {
    guard duracion > 0 else { return [] }
    let pausa = pausaMusicaDB(v: v, ajustes: a)
    let abajo = pausa - a.bajada
    // Se unen con un hueco menor que la pausa que no sube, o si las rampas se pisarían o repetirían un instante.
    var unidos: [IntervaloVoz] = []
    for iv in voz.sorted(by: { $0.inicio < $1.inicio }) where iv.fin >= iv.inicio {
        if let ultimo = unidos.last,
           iv.inicio - ultimo.fin < a.pausaQueNoSube || iv.inicio - a.anticipo <= ultimo.fin + a.espera + a.subida {
            unidos[unidos.count - 1].fin = max(ultimo.fin, iv.fin)
        } else {
            unidos.append(iv)
        }
    }
    var puntos: [(t: Double, db: Double)] = []
    func rampa(_ t0: Double, _ t1: Double, _ db0: Double, _ db1: Double) {
        let pasos = max(1, Int(((t1 - t0) / a.pasoRampa - 1e-9).rounded(.up)))
        for i in 0...pasos {
            let f = Double(i) / Double(pasos)
            puntos.append((t0 + (t1 - t0) * f, db0 + (db1 - db0) * f))
        }
    }
    for iv in unidos {
        rampa(iv.inicio - a.anticipo, iv.inicio, pausa, abajo)
        rampa(iv.fin + a.espera, iv.fin + a.espera + a.subida, abajo, pausa)
    }
    if puntos.first.map({ $0.t > 0 }) ?? true { puntos.insert((0, pausa), at: 0) }
    if let ultimo = puntos.last, ultimo.t < duracion { puntos.append((duracion, pausa)) }
    // Recorte a [0, duracion]: donde un tramo cruza el borde, un punto interpolado en dB.
    var recortados: [(t: Double, db: Double)] = []
    func interpolado(_ p: (t: Double, db: Double), _ q: (t: Double, db: Double), en t: Double) -> (t: Double, db: Double) {
        (t, p.db + (q.db - p.db) * (t - p.t) / (q.t - p.t))
    }
    for i in 0..<puntos.count {
        let p = puntos[i]
        if p.t < 0 {
            if i + 1 < puntos.count, puntos[i + 1].t > 0 { recortados.append(interpolado(p, puntos[i + 1], en: 0)) }
            continue
        }
        if p.t > duracion {
            if i > 0, puntos[i - 1].t < duracion { recortados.append(interpolado(puntos[i - 1], p, en: duracion)) }
            break
        }
        recortados.append(p)
    }
    let v = max(0, volumen)
    return recortados.map { PuntoCurva(t: $0.t, valor: min(1, v * pow(10, $0.db / 20))) }
}
