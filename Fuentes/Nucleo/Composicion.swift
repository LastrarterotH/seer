import Foundation
import AVFoundation

/// Un archivo de audio utilizable de la grabación: dónde cae en el video (`enVideo`), cuánto se descarta de su
/// comienzo (`recorte`) y con qué volumen entra a la mezcla.
struct PistaAudio {
    let asset: AVURLAsset; let pista: AVAssetTrack; let rango: CMTimeRange
    let volumen: Float; let enVideo: Double; let recorte: Double; let pieza: Pieza
}

/// Pistas de audio utilizables de la grabación (micrófono, sus segmentos y apps); lo que no sirve queda como aviso.
/// Es el único camino que busca las pistas de audio.
func pistasDeAudio(eventos: Eventos, carpeta: URL, ajustes: AjustesAudio, avisos: inout [Aviso]) -> [PistaAudio] {
    let volumenMicrofono = ajustes.silencioMicrofono ? 0 : Float(ajustes.volumenMicrofono)
    let fuentes: [(String, Pieza, Double?, Float)] =
        [("microfono.mov", .microfono, eventos.microfonoInicio, volumenMicrofono)]
        + (eventos.microfonoSegmentos ?? []).map { ($0.archivo, .microfono, $0.inicio, volumenMicrofono) }
        + [("audio-apps.mov", .audioApps, eventos.appsInicio, ajustes.silencioApps ? 0 : Float(ajustes.volumenApps))]
    var resultado: [PistaAudio] = []
    for (archivo, pieza, inicio, volumen) in fuentes {
        let url = carpeta.appendingPathComponent(archivo)
        let existe = FileManager.default.fileExists(atPath: url.path)
        /// La falta en palabras y, aparte, el motivo técnico para el registro.
        func omitir(_ motivo: MotivoFalta, _ detalle: String) {
            avisos.append(.falta(Falta(pieza: pieza, motivo: motivo)))
            avisos.append(.tecnico(L("Se exportó sin \(archivo): \(detalle).")))
        }
        guard existe || inicio != nil else { continue }
        guard existe else { omitir(.noEstaEnLaGrabacion, L("falta el archivo")); continue }
        guard let inicio else { omitir(.noEstaEnLaGrabacion, L("no sé cuándo empezó")); continue }
        do {
            let asset = AVURLAsset(url: url)
            guard let pista = try esperarAsync({ try await asset.loadTracks(withMediaType: .audio).first }) else {
                omitir(.noEstaEnLaGrabacion, L("el archivo no tiene audio")); continue
            }
            let rango = try esperarAsync { try await pista.load(.timeRange) }
            guard rango.duration.seconds > 0 else { omitir(.noEstaEnLaGrabacion, L("el archivo está vacío")); continue }
            let u = ubicarAudio(inicio: inicio, pantallaInicio: eventos.pantallaInicio)
            resultado.append(PistaAudio(asset: asset, pista: pista, rango: rango, volumen: volumen,
                                        enVideo: u.enVideo, recorte: u.recorte, pieza: pieza))
        } catch { omitir(.noSeIncluyo, L("no pude leer el archivo (\(error.localizedDescription))")) }
    }
    return resultado
}

/// Una parte de un archivo puesta en el video final.
struct Insercion: Equatable {
    var fuente: Double       // segundos desde el comienzo útil del archivo (ya sumado el recorte)
    var duracion: Double     // en el archivo
    var enFinal: Double      // donde empieza en el video final
    var velocidad: Double
}

/// Partes de una pista que empieza `enVideo` s después de la pantalla, descarta `recorte` s de su archivo y tiene
/// `largo` s útiles: por cada tramo del mapa, su intersección con [enVideo, enVideo + largo), si no está vacía.
/// `soloQueSuenan` omite los tramos que no suenan. Van en orden ascendente de `enFinal`.
func inserciones(mapa: MapaTiempo, enVideo: Double, recorte: Double, largo: Double, soloQueSuenan: Bool) -> [Insercion] {
    let fin = enVideo + largo
    return mapa.tramos.compactMap { t in
        if soloQueSuenan && !t.suena { return nil }
        let x0 = max(t.inicio, enVideo), x1 = min(t.fin, fin)
        guard x1 > x0 else { return nil }
        return Insercion(fuente: recorte + (x0 - enVideo), duracion: x1 - x0,
                         enFinal: t.inicioFinal + (x0 - t.inicio) / t.velocidad, velocidad: t.velocidad)
    }
}

/// La pista de composición de cada inserción de un archivo de audio: una por velocidad, numeradas en el orden en que
/// aparece cada velocidad. Así ninguna pista cambia de velocidad de una parte a la siguiente: con el algoritmo de tono,
/// AVFoundation pierde a veces el audio donde una pista cambia de velocidad, sobre todo el comienzo de la parte que
/// sigue a una escalada (de unos ms a más de 700 ms, distinto en cada lectura). Las pistas se suman en la mezcla;
/// dentro de una pista, de una parte a otra solo hay cortes o silencio.
func pistaPorVelocidad(_ partes: [Insercion]) -> [Int] {
    var velocidades: [Double] = []
    return partes.map { p in
        if let k = velocidades.firstIndex(of: p.velocidad) { return k }
        velocidades.append(p.velocidad)
        return velocidades.count - 1
    }
}

/// Origen del tiempo de un video de la grabación: el PTS del primer cuadro decodificado, en el tiempo de la pista,
/// tal como lo entrega `AVAssetReader`. La exportación (`LectorPista`) y la composición lo toman de aquí, así las dos
/// miden desde el mismo cuadro. `asset` es el de la pista (la pista no lo retiene). Si la lectura falla, cae al
/// comienzo de la pista y lo anota en `avisos` para el registro.
/// Los PTS de `AVSampleCursor` están en el tiempo del medio (sin la lista de ediciones): no se usan crudos como origen.
func origenDeVideo(_ pista: AVAssetTrack, de asset: AVAsset, avisos: inout [Aviso]) -> CMTime {
    if let lector = try? AVAssetReader(asset: asset) {
        let salida = AVAssetReaderTrackOutput(track: pista, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
        salida.alwaysCopiesSampleData = false
        if lector.canAdd(salida) {
            lector.add(salida)
            if lector.startReading() {
                defer { lector.cancelReading() }
                while let muestra = salida.copyNextSampleBuffer() {
                    let pts = CMSampleBufferGetPresentationTimeStamp(muestra)
                    if CMSampleBufferGetImageBuffer(muestra) != nil, pts.isNumeric { return pts }
                }
            }
        }
    }
    let nombre = ((pista.asset ?? asset) as? AVURLAsset)?.url.lastPathComponent ?? L("el video")
    avisos.append(.tecnico(L("No pude leer el primer cuadro de \(nombre): el tiempo se mide desde el comienzo de la pista.")))
    return (try? esperarAsync { try await pista.load(.timeRange) })?.start ?? .zero
}

/// Una pista de composición de audio y lo que la mezcla necesita saber de ella.
struct PistaDeMezcla {
    let id: CMPersistentTrackID; let carril: Carril
    let archivo: String      // el original ("microfono.mov"); en una pista limpia, el original del que sale
    let limpia: Bool; let volumen: Float   // volumen: el de `audio.general` para su carril
    /// La pista de la música de fondo. Su carril (.apps) es solo de relleno: la mezcla mira esto antes que el carril, y su
    /// volumen es 1 (el de la música va en su curva, `MemoriaBajadaMusica`).
    var esMusica = false
}

/// El archivo de música que entra en una composición (decisiones 20 a 22): dónde está, su receta y largo (`identidad`),
/// hasta qué segundo del video final sirve y la actividad de la voz con que se arma su curva.
struct PistaMusica: Equatable {
    var archivo: URL
    var identidad: ArchivoMusica
    var validaHasta: Double            // tiempo final; el largo del archivo si sirve entero
    var actividad: ActividadVoz
}

/// La curva de la música de una pista: `curvaMusica` con la voz que se oye (`vozQueSeOye`) y su sonoridad (`sonoridadVoz`),
/// por el fundido de `validaHasta` si es menor que el largo del archivo; muda si la receta está apagada o no es la del
/// archivo (`mismaReceta`). Guarda una sola entrada: la voz y V de la última clave (`Clave`: solo lo que leen
/// `vozQueSeOye` y `sonoridadVoz`), así encender, apagar o mover el volumen de la música, o arrastrar un tramo de Apps,
/// no las recalcula. La comparten una `ComposicionEditada` y su
/// `MezclaCompartida`; se puede usar desde cualquier hilo (la composición de la vista previa se arma fuera del principal).
final class MemoriaBajadaMusica: @unchecked Sendable {
    /// Lo que tarda la música en apagarse antes de `validaHasta`: baja lineal y llega a 0 justo ahí.
    static let fundido = 0.1
    /// Silencio en todo el video.
    static let muda = Envolvente(curva: [PuntoCurva(t: 0, valor: 0)])

    let pista: PistaMusica
    let ajustes: AjustesBajadaMusica
    /// Lo único que leen `vozQueSeOye` y `sonoridadVoz`: los tramos de Voz, Emparejar (sus ganancias y el interruptor), el
    /// volumen y el silencio del micrófono, y los tramos del mapa. Apps, Limpiar voz y la música no entran.
    private struct Clave: Equatable {
        var voz: [TramoAudio], gananciasVoz: [GananciaVoz], emparejarVolumen: Bool
        var volumenMicrofono: Double, silencioMicrofono: Bool
        var tramos: [TramoMapa]

        init(_ a: AudioProyecto, mapa: MapaTiempo) {
            voz = a.voz; gananciasVoz = a.gananciasVoz; emparejarVolumen = a.emparejarVolumen
            volumenMicrofono = a.general.volumenMicrofono; silencioMicrofono = a.general.silencioMicrofono
            tramos = mapa.tramos
        }

        /// Un audio con solo lo de la clave: lo que se calcula con él depende solo de la clave.
        var audio: AudioProyecto {
            var a = AudioProyecto()
            a.voz = voz; a.gananciasVoz = gananciasVoz; a.emparejarVolumen = emparejarVolumen
            a.general.volumenMicrofono = volumenMicrofono; a.general.silencioMicrofono = silencioMicrofono
            return a
        }
    }
    private let candado = NSLock()
    private var ultima: (clave: Clave, voz: [IntervaloVoz], v: Double)?
    /// Los niveles del micrófono en una línea (`ActividadVoz.linea`), armada una vez: no dependen de la clave.
    private var linea: [UInt8]?
    private var _calculos = 0
    /// Cuántas veces se calcularon la voz y V (las pruebas lo leen).
    var calculos: Int { candado.lock(); defer { candado.unlock() }; return _calculos }

    init(pista: PistaMusica, ajustes: AjustesBajadaMusica = .deSeer) {
        self.pista = pista
        self.ajustes = ajustes
    }

    func envolvente(_ audio: AudioProyecto, mapa: MapaTiempo) -> Envolvente {
        guard let receta = audio.musica, receta.encendida, pista.identidad.mismaReceta(receta) else { return Self.muda }
        let (voz, v) = vozYSonoridad(audio, mapa: mapa)
        var puntos = curvaMusica(voz: voz, v: v, volumen: receta.volumen, duracion: mapa.duracionFinal, ajustes: ajustes)
        guard !puntos.isEmpty else { return Self.muda }   // sin puntos la curva valdría 1
        if pista.validaHasta < pista.identidad.segundos { puntos = Self.conFundido(puntos, hasta: pista.validaHasta) }
        return Envolvente(curva: puntos, tramosMusica: receta.tramos, entrada: receta.entrada, salida: receta.salida, mapa: mapa)
    }

    /// El nivel de la música en las pausas con su volumen al 100 % (lineal): contra él se dibuja la onda de su pista, así
    /// una voz más fuerte o más suave no la achica.
    func nivelEnPausa(_ audio: AudioProyecto, mapa: MapaTiempo) -> Double {
        nivelPausaMusica(v: vozYSonoridad(audio, mapa: mapa).v, ajustes: ajustes)
    }

    /// La voz que se oye y V para `audio` y `mapa`, de la memoria si la clave es la última.
    private func vozYSonoridad(_ audio: AudioProyecto, mapa: MapaTiempo) -> (voz: [IntervaloVoz], v: Double) {
        let clave = Clave(audio, mapa: mapa)
        candado.lock()
        defer { candado.unlock() }
        if let u = ultima, u.clave == clave { return (u.voz, u.v) }
        let soloVoz = clave.audio
        let voz = vozQueSeOye(pista.actividad, audio: soloVoz, mapa: mapa, ajustes: ajustes)
        if linea == nil { linea = ActividadVoz.linea(de: pista.actividad.segmentos) }
        let v = sonoridadVoz(pista.actividad, audio: soloVoz, mapa: mapa, ajustes: ajustes, linea: linea)
        _calculos += 1
        ultima = (clave, voz, v)
        return (voz, v)
    }

    /// `puntos` por el fundido: 1 hasta `hasta − fundido`, lineal hasta 0 en `hasta` y 0 después (los dos bordes, acotados
    /// en 0). Lo que cae dentro del fundido se multiplica punto a punto; después de `hasta` no queda ningún punto.
    private static func conFundido(_ puntos: [PuntoCurva], hasta: Double) -> [PuntoCurva] {
        let fin = max(0, hasta), inicio = max(0, fin - fundido)
        let curva = Envolvente(curva: puntos)
        var salida = puntos.filter { $0.t < inicio }
        if fin > inicio {
            salida.append(PuntoCurva(t: inicio, valor: curva.ganancia(en: inicio)))
            for p in puntos where p.t > inicio && p.t < fin {
                salida.append(PuntoCurva(t: p.t, valor: p.valor * (fin - p.t) / (fin - inicio)))
            }
        }
        salida.append(PuntoCurva(t: fin, valor: 0))
        return salida
    }
}

/// Una mezcla cuyos taps leen la envolvente de dos fuentes (una por carril) y, en los pares original y limpia, su factor de
/// Limpiar voz: `actualizar` las cambia y el audio que ya suena lo toma en el siguiente buffer, sin reemplazar `mezcla`.
struct MezclaCompartida {
    let mezcla: AVMutableAudioMix
    let voz: FuenteEnvolvente
    let apps: FuenteEnvolvente
    /// Los factores de los pares original y limpia, escritos de una vez; las pistas sin par no llevan factor.
    let par: ParFactores
    /// La pista de música con que se armó y la memoria de su curva, las mismas de la composición; nil sin música.
    let pistaMusica: PistaMusica?
    let memoriaMusica: MemoriaBajadaMusica?
    /// La curva de la música (decisión 24: encenderla, apagarla, su volumen y su receta cambian en vivo); nil sin música.
    let musica: FuenteEnvolvente?
    /// Los empalmes de la grabación, los de su composición: cada envolvente nueva los lleva.
    let empalmes: [Double]

    func actualizar(_ audio: AudioProyecto, mapa: MapaTiempo) {
        let e = ComposicionEditada.envolventes(de: audio, mapa: mapa, empalmes: empalmes)
        voz.fijar(e.voz)
        apps.fijar(e.apps)
        let f = factoresLimpiarVoz(encendido: audio.limpiarVoz, cuanto: audio.limpiarVozCuanto)
        par.fijar(original: f.original, limpia: f.limpia)
        if let musica, let memoriaMusica { musica.fijar(memoriaMusica.envolvente(audio, mapa: mapa)) }
    }
}

/// true si `a` y `b` son iguales salvo en lo que se puede entregar a los taps que suenan sin reemplazar la mezcla: la
/// envolvente (tramos de Voz y de Apps, ganancias de Emparejar y su interruptor), Limpiar voz, "Cuánto limpiar" y la receta
/// de la música (decisión 24: va en la curva de la música; una receta que no es la del archivo la deja muda).
func seCambiaEnVivo(_ a: AudioProyecto, _ b: AudioProyecto) -> Bool {
    var c = a
    c.voz = b.voz; c.apps = b.apps; c.gananciasVoz = b.gananciasVoz; c.emparejarVolumen = b.emparejarVolumen
    c.limpiarVoz = b.limpiarVoz; c.limpiarVozCuanto = b.limpiarVozCuanto
    c.musica = b.musica
    return c == b
}

/// true si la composición de la vista previa armada para `a` con la música `musicaA` sirve para `b` con `musicaB`: el mismo
/// contenido, el mismo audio general y la misma pista de música (archivo, identidad, `validaHasta` y actividad).
func mismaComposicionPrevia(_ a: Proyecto, _ b: Proyecto, musicaA: PistaMusica? = nil, musicaB: PistaMusica? = nil) -> Bool {
    a.contenido == b.contenido && a.audio.general == b.audio.general && musicaA == musicaB
}

/// La grabación ya editada como una sola composición: pantalla, cámara y audio con sus tiempos mapeados según los
/// cortes y las velocidades. La comparten la exportación y la vista previa, así lo que se ve es lo que sale.
final class ComposicionEditada {
    static let escala: CMTimeScale = 48_000
    static let algoritmoTono = AVAudioTimePitchAlgorithm.spectral
    let composicion: AVMutableComposition
    /// `mezcla(para: proyecto.audio, mapa:)` con el proyecto y el mapa del init; nil si no hay audio utilizable.
    let mezclaAudio: AVMutableAudioMix?
    /// Una por pista de composición de audio, en el orden de la mezcla.
    let pistasDeMezcla: [PistaDeMezcla]
    /// Los empalmes de la grabación (`eventos.empalmes`, [] sin pausas): las envolventes de Voz y Apps los llevan.
    let empalmes: [Double]
    let pistaPantalla: CMPersistentTrackID?    // solo con video
    let pistaCamara: CMPersistentTrackID?
    let piezasDeAudio: [Pieza]                  // las que suenan en el video final (con alguna parte en la mezcla)
    let avisos: [Aviso]                         // los de pistasDeAudio(eventos:carpeta:ajustes:avisos:) y origenDeVideo
    let duracionFinal: Double
    /// La pista de música que entró en la composición (nil si no se pidió, si la receta está apagada en la exportación o si
    /// falló) y la memoria de su curva, que comparte con su `MezclaCompartida`.
    let pistaMusica: PistaMusica?
    let memoriaMusica: MemoriaBajadaMusica?
    /// Crea el tap de la curva de la música; nil si no se pudo. Las pruebas lo reemplazan para simular esa falla.
    typealias CrearTapMusica = (FuenteEnvolvente) -> MTAudioProcessingTap?
    let crearTapMusica: CrearTapMusica

    /// Por cada archivo de audio (micrófono, sus segmentos y apps), una pista de composición por velocidad
    /// (`pistaPorVelocidad`), todas con el volumen de `audio.general` y la envolvente de su carril (`mezcla(para:mapa:)`).
    /// Cada inserción se agrega con insertTimeRange en `enFinal` y, si la velocidad no es 1, se escala con scaleTimeRange.
    /// Con `audio.limpiarVoz` (o `limpiaSiempre`), cada segmento del micrófono con su limpio completo (`VozLimpia.disponibles`) suma las pistas
    /// de su voz limpia, con las mismas inserciones (`PistaDeMezcla.limpia`, `archivo` = su original).
    /// Con video: la pantalla y la cámara con las mismas inserciones, sin omitir las que no suenan.
    /// `origenes`, por nombre de archivo ("pantalla.mov", "camara.mov"), son los de `origenesDeVideo` ya calculados: la
    /// vista previa los lee una vez al abrir el editor y no vuelve a decodificar el primer cuadro en cada edición. El
    /// archivo que no esté ahí se mide con `origenDeVideo`, como siempre.
    /// Decisión 10: con `limpiaSiempre` (la vista previa) las pistas limpias entran aunque Limpiar voz esté apagado; la
    /// exportación no lo pide y con Limpiar voz apagado no las lleva.
    /// `musica` (decisiones 20 a 22) entra después del audio de la grabación, a ×1 desde 0, en [0, min(validaHasta,
    /// duracionFinal)], con volumen 1 y su curva (`MemoriaBajadaMusica`). Entra con la receta encendida o, en la vista previa,
    /// siempre (`musicaSiempre`: así encenderla no rearma); la exportación pasa false. Si no se puede leer, el video sigue
    /// sin música y queda un aviso técnico.
    init(proyecto: Proyecto, eventos: Eventos, carpeta: URL, mapa: MapaTiempo, conVideo: Bool,
         origenes: [String: CMTime] = [:], limpiaSiempre: Bool = false, musica: PistaMusica? = nil,
         musicaSiempre: Bool = false, crearTapMusica: @escaping CrearTapMusica = { procesadorDeAudio($0) }) throws {
        self.crearTapMusica = crearTapMusica
        let composicion = AVMutableComposition()
        var pistaPantalla: CMPersistentTrackID?, pistaCamara: CMPersistentTrackID?
        var avisos: [Aviso] = []
        if conVideo {
            guard let pantalla = try Self.pistaVideo(carpeta.appendingPathComponent("pantalla.mov")) else {
                throw ErrorExportador.lectura("No hay pista de video en pantalla.mov.")
            }
            let origen = origenes["pantalla.mov"] ?? origenDeVideo(pantalla.pista, de: pantalla.asset, avisos: &avisos)
            pistaPantalla = try Self.agregar(pantalla.pista, de: pantalla.asset, origen: origen, fin: pantalla.rango.end,
                                             a: composicion, tipo: .video,
                                             partes: inserciones(mapa: mapa, enVideo: 0, recorte: 0,
                                                                 largo: (pantalla.rango.end - origen).seconds, soloQueSuenan: false)).first
            let urlCamara = carpeta.appendingPathComponent("camara.mov")
            if let inicio = eventos.camaraInicio, FileManager.default.fileExists(atPath: urlCamara.path),
               let camara = try Self.pistaVideo(urlCamara) {
                let u = ubicarAudio(inicio: inicio, pantallaInicio: eventos.pantallaInicio)
                let origenCamara = origenes["camara.mov"] ?? origenDeVideo(camara.pista, de: camara.asset, avisos: &avisos)
                pistaCamara = try Self.agregar(camara.pista, de: camara.asset, origen: origenCamara, fin: camara.rango.end,
                                               a: composicion, tipo: .video,
                                               partes: inserciones(mapa: mapa, enVideo: u.enVideo, recorte: u.recorte,
                                                                   largo: (camara.rango.end - origenCamara).seconds - u.recorte,
                                                                   soloQueSuenan: false)).first
            }
        }
        let pistas = pistasDeAudio(eventos: eventos, carpeta: carpeta, ajustes: proyecto.audio.general, avisos: &avisos)
        let limpios = proyecto.audio.limpiarVoz || limpiaSiempre ? VozLimpia.disponibles(eventos: eventos, carpeta: carpeta) : [:]
        var deMezcla: [PistaDeMezcla] = []
        var queSuenan: [Pieza] = []
        for p in pistas {
            let partes = inserciones(mapa: mapa, enVideo: p.enVideo, recorte: p.recorte,
                                     largo: p.rango.duration.seconds - p.recorte, soloQueSuenan: true)
            let ids = try Self.agregar(p.pista, de: p.asset, origen: p.rango.start, fin: p.rango.end,
                                       a: composicion, tipo: .audio, partes: partes, pistas: pistaPorVelocidad(partes))
            let archivo = p.asset.url.lastPathComponent
            deMezcla += ids.map {
                PistaDeMezcla(id: $0, carril: p.pieza == .audioApps ? .apps : .voz, archivo: archivo,
                              limpia: false, volumen: p.volumen)
            }
            if !ids.isEmpty { queSuenan.append(p.pieza) }
            if p.pieza == .microfono, !ids.isEmpty, let limpio = limpios[archivo] {
                deMezcla += Self.agregarLimpia(limpio, de: archivo, partes: partes, volumen: p.volumen, a: composicion,
                                               avisos: &avisos)
            }
        }
        var entro: PistaMusica?
        if let musica, musicaSiempre || proyecto.audio.musica?.encendida == true,
           let p = Self.agregarMusica(musica, hasta: min(musica.validaHasta, mapa.duracionFinal), a: composicion,
                                      avisos: &avisos) {
            deMezcla.append(p)
            entro = musica
        }
        let memoria = entro.map { MemoriaBajadaMusica(pista: $0) }
        let empalmes = eventos.empalmes ?? []
        self.composicion = composicion
        self.pistasDeMezcla = deMezcla
        self.empalmes = empalmes
        var sinTapMusica = false
        self.mezclaAudio = Self.mezcla(de: composicion, pistas: deMezcla, audio: proyecto.audio, mapa: mapa,
                                       empalmes: empalmes, memoria: memoria,
                                       crearTapMusica: crearTapMusica, sinTapMusica: &sinTapMusica)
        if sinTapMusica { avisos.append(.tecnico(textoExportadoSinMusica(L("no se pudo mezclar la música")))) }
        self.pistaMusica = entro
        self.memoriaMusica = memoria
        self.pistaPantalla = pistaPantalla
        self.pistaCamara = pistaCamara
        self.piezasDeAudio = queSuenan
        self.avisos = avisos
        self.duracionFinal = mapa.duracionFinal
    }

    /// La mezcla para estos ajustes, sobre la misma composición: volumen de cada pista y un procesador por pista con la
    /// envolvente de su carril (voz: `audio.voz` y, si `emparejarVolumen`, `gananciasVoz`; apps: `audio.apps`).
    /// Es la mezcla de siempre, con la envolvente fija en sus taps. Hoy no la llama la app: la vista previa usa
    /// `mezclaCompartida` (decisión 13) y la exportación `mezclaAudio`, que sale de la misma función privada. Quedan las
    /// pruebas, que la usan como ayuda para armar mezclas con otros ajustes.
    func mezcla(para audio: AudioProyecto, mapa: MapaTiempo) -> AVMutableAudioMix? {
        var sinTapMusica = false
        return Self.mezcla(de: composicion, pistas: pistasDeMezcla, audio: audio, mapa: mapa, empalmes: empalmes,
                           memoria: memoriaMusica, crearTapMusica: crearTapMusica, sinTapMusica: &sinTapMusica)
    }

    /// Como `mezcla(para:mapa:)`, pero los taps leen su envolvente de una fuente por carril que `MezclaCompartida.actualizar`
    /// cambia sin reemplazar la mezcla. La vista previa la usa para que un arrastre de volumen suene (AVPlayer rearma el
    /// audio con cada `audioMix` nuevo). nil sin pistas.
    func mezclaCompartida(para audio: AudioProyecto, mapa: MapaTiempo) -> MezclaCompartida? {
        let e = Self.envolventes(de: audio, mapa: mapa, empalmes: empalmes)
        let voz = FuenteEnvolvente(e.voz), apps = FuenteEnvolvente(e.apps)
        let f = factoresLimpiarVoz(encendido: audio.limpiarVoz, cuanto: audio.limpiarVozCuanto)
        let par = ParFactores(original: f.original, limpia: f.limpia)
        let musica = memoriaMusica.map { FuenteEnvolvente($0.envolvente(audio, mapa: mapa)) }
        var sinTapMusica = false
        guard let mezcla = Self.mezcla(de: composicion, pistas: pistasDeMezcla, audio: audio, mapa: mapa, empalmes: empalmes,
                                       memoria: memoriaMusica, crearTapMusica: crearTapMusica, sinTapMusica: &sinTapMusica,
                                       fuentes: (voz, apps, par, musica)) else { return nil }
        return MezclaCompartida(mezcla: mezcla, voz: voz, apps: apps, par: par, pistaMusica: pistaMusica,
                                memoriaMusica: memoriaMusica, musica: musica, empalmes: empalmes)
    }

    /// Las envolventes de los dos carriles (voz: `audio.voz` y, si `emparejarVolumen`, `gananciasVoz`; apps: `audio.apps`),
    /// las dos con el fundido de los `empalmes` (segundos de la grabación): la pausa cortó el micrófono y el audio de las apps.
    static func envolventes(de audio: AudioProyecto, mapa: MapaTiempo,
                            empalmes: [Double] = []) -> (voz: Envolvente, apps: Envolvente) {
        (Envolvente(tramos: audio.voz, ganancias: audio.emparejarVolumen ? audio.gananciasVoz : [], mapa: mapa,
                    empalmes: empalmes),
         Envolvente(tramos: audio.apps, ganancias: [], mapa: mapa, empalmes: empalmes))
    }

    /// Las pistas de la voz limpia de `archivo` (el original): las mismas inserciones y `pistaPorVelocidad` que el original,
    /// medidas desde el comienzo del limpio (su muestra 0 es la primera del original, `limpiarVoz`). Si no se puede leer o
    /// insertar, no agrega nada (quita lo que alcanzó a crear) y lo anota: el original suena entero.
    private static func agregarLimpia(_ limpio: URL, de archivo: String, partes: [Insercion], volumen: Float,
                                      a composicion: AVMutableComposition, avisos: inout [Aviso]) -> [PistaDeMezcla] {
        let antes = Set(composicion.tracks(withMediaType: .audio).map(\.trackID))
        do {
            let asset = AVURLAsset(url: limpio)
            guard let pista = try esperarAsync({ try await asset.loadTracks(withMediaType: .audio).first }) else {
                throw ErrorExportador.lectura(L("el archivo no tiene audio"))
            }
            let rango = try esperarAsync { try await pista.load(.timeRange) }
            let ids = try agregar(pista, de: asset, origen: rango.start, fin: rango.end, a: composicion, tipo: .audio,
                                  partes: partes, pistas: pistaPorVelocidad(partes))
            return ids.map { PistaDeMezcla(id: $0, carril: .voz, archivo: archivo, limpia: true, volumen: volumen) }
        } catch {
            for p in composicion.tracks(withMediaType: .audio) where !antes.contains(p.trackID) { composicion.removeTrack(p) }
            avisos.append(.tecnico(L("No pude leer la voz limpia de \(archivo): suena la original (\(detalleTecnico(error))).")))
            return []
        }
    }

    /// La pista de la música: el archivo a ×1 desde su comienzo, en [0, hasta) del video final (`hasta` acotado en 0), con
    /// volumen 1. Si no se puede leer o insertar, no agrega nada (quita lo que alcanzó a crear) y lo anota: el video sale
    /// sin música. nil también si no queda nada que insertar.
    private static func agregarMusica(_ m: PistaMusica, hasta: Double, a composicion: AVMutableComposition,
                                      avisos: inout [Aviso]) -> PistaDeMezcla? {
        let antes = Set(composicion.tracks(withMediaType: .audio).map(\.trackID))
        do {
            let asset = AVURLAsset(url: m.archivo)
            guard let pista = try esperarAsync({ try await asset.loadTracks(withMediaType: .audio).first }) else {
                throw ErrorExportador.lectura(L("el archivo no tiene audio"))
            }
            let rango = try esperarAsync { try await pista.load(.timeRange) }
            guard rango.duration.seconds > 0 else { throw ErrorExportador.lectura(L("el archivo está vacío")) }
            let largo = max(0, hasta)
            let partes = largo > 0 ? [Insercion(fuente: 0, duracion: largo, enFinal: 0, velocidad: 1)] : []
            let ids = try agregar(pista, de: asset, origen: rango.start, fin: rango.end, a: composicion, tipo: .audio,
                                  partes: partes)
            guard let id = ids.first else { return nil }
            return PistaDeMezcla(id: id, carril: .apps, archivo: m.archivo.lastPathComponent, limpia: false, volumen: 1,
                                 esMusica: true)
        } catch {
            for p in composicion.tracks(withMediaType: .audio) where !antes.contains(p.trackID) { composicion.removeTrack(p) }
            NSLog("Seer: no pude leer la música \(m.archivo.lastPathComponent): \(detalleTecnico(error))")
            avisos.append(.tecnico(textoExportadoSinMusica(L("no se pudo leer la música"))))
            return nil
        }
    }

    /// Las envolventes se arman una vez por carril; cada pista recibe su propio procesador (un tap por parámetro).
    /// Decisión 9: un original que tiene su pista limpia en esta composición y su limpia llevan los factores de
    /// `factoresLimpiarVoz`; en cualquier otro caso el original lleva 1. Sin `fuentes` (la exportación) el factor va en
    /// `setVolume`: v·factor; con ellas (la vista previa) lo lee el tap de la fuente y `setVolume` lleva solo v.
    /// nil sin pistas de audio.
    /// Con `fuentes`, cada tap lee de ellas (mezcla compartida); sin ellas, de la envolvente de ahora (nil si es neutra).
    /// La pista de la música se reconoce por `esMusica` antes que por su carril: lleva `setVolume` 1 y el tap de su curva
    /// (la fuente `musica` o, sin fuentes, la de `memoria`; muda si falta), sin factor de Limpiar voz. Si ese tap no se crea
    /// (`crearTapMusica` da nil), la pista va con `setVolume` 0 y `sinTapMusica` queda en true: sin su curva, la música
    /// sonaría a volumen pleno encima de la voz, aun apagada.
    private static func mezcla(de composicion: AVMutableComposition, pistas: [PistaDeMezcla], audio: AudioProyecto,
                               mapa: MapaTiempo, empalmes: [Double], memoria: MemoriaBajadaMusica?,
                               crearTapMusica: CrearTapMusica, sinTapMusica: inout Bool,
                               fuentes: (voz: FuenteEnvolvente, apps: FuenteEnvolvente, par: ParFactores,
                                         musica: FuenteEnvolvente?)? = nil) -> AVMutableAudioMix? {
        guard !pistas.isEmpty else { return nil }
        let (voz, apps) = envolventes(de: audio, mapa: mapa, empalmes: empalmes)
        let curvaMusica = fuentes == nil && pistas.contains(where: \.esMusica)
            ? memoria?.envolvente(audio, mapa: mapa) ?? MemoriaBajadaMusica.muda : nil
        let conLimpia = Set(pistas.filter(\.limpia).map(\.archivo))
        let factores = factoresLimpiarVoz(encendido: audio.limpiarVoz, cuanto: audio.limpiarVozCuanto)
        let mezcla = AVMutableAudioMix()
        var musicaSinTap = false
        mezcla.inputParameters = pistas.compactMap { p in
            guard let destino = composicion.track(withTrackID: p.id) else { return nil }
            let par = AVMutableAudioMixInputParameters(track: destino)
            par.audioTimePitchAlgorithm = algoritmoTono
            if p.esMusica {
                let fuente = fuentes.map { $0.musica ?? FuenteEnvolvente(MemoriaBajadaMusica.muda) }
                    ?? FuenteEnvolvente(curvaMusica ?? MemoriaBajadaMusica.muda)
                if let tap = crearTapMusica(fuente) {
                    par.setVolume(p.volumen, at: .zero)
                    par.audioTapProcessor = tap
                } else {
                    NSLog("Seer: no se pudo crear el tap de la música: su pista queda en silencio")
                    par.setVolume(0, at: .zero)
                    musicaSinTap = true
                }
                return par
            }
            let enPar = conLimpia.contains(p.archivo)
            let factor: Float = enPar ? (p.limpia ? factores.limpia : factores.original) : 1
            if let fuentes {
                par.setVolume(p.volumen, at: .zero)
                par.audioTapProcessor = procesadorDeAudio(p.carril == .voz ? fuentes.voz : fuentes.apps,
                                                          par: enPar ? fuentes.par : nil,
                                                          limpia: p.limpia)
            } else {
                par.setVolume(p.volumen * factor, at: .zero)
                par.audioTapProcessor = procesadorDeAudio(p.carril == .voz ? voz : apps)
            }
            return par
        }
        sinTapMusica = musicaSinTap
        return mezcla
    }

    /// El origen (`origenDeVideo`) de cada video de la grabación que exista, por nombre de archivo. Decodifica el primer
    /// cuadro de cada uno: se llama una vez por grabación y el resultado se pasa a `init(…origenes:)`.
    static func origenesDeVideo(carpeta: URL, avisos: inout [Aviso]) -> [String: CMTime] {
        var resultado: [String: CMTime] = [:]
        for nombre in ["pantalla.mov", "camara.mov"] {
            let url = carpeta.appendingPathComponent(nombre)
            guard FileManager.default.fileExists(atPath: url.path), let v = try? pistaVideo(url) else { continue }
            resultado[nombre] = withExtendedLifetime(v.asset) { origenDeVideo(v.pista, de: v.asset, avisos: &avisos) }
        }
        return resultado
    }

    /// La pista de video de un archivo, con su asset: la pista no lo retiene.
    private static func pistaVideo(_ url: URL) throws -> (asset: AVURLAsset, pista: AVAssetTrack, rango: CMTimeRange)? {
        let asset = AVURLAsset(url: url)
        guard let pista = try esperarAsync({ try await asset.loadTracks(withMediaType: .video).first }) else { return nil }
        return (asset, pista, try esperarAsync { try await pista.load(.timeRange) })
    }

    /// Agrega las partes de `pista`, medidas desde `origen` y hasta `fin` del archivo (en el tiempo de la pista), en
    /// orden ascendente, cada una escalada justo después de insertarla. `pistas` dice en qué pista de composición va
    /// cada parte (sin `pistas`, todas en una). Los tiempos van en muestras de 48 kHz; una parte acelerada termina en
    /// su final exacto redondeado, y ninguna empieza antes del final de la anterior, esté o no en la misma pista (un
    /// redondeo no corre lo ya insertado). Devuelve las pistas con algo, en el orden en que se crearon; sin partes no
    /// agrega nada. El asset sigue vivo mientras se inserta: la pista no lo retiene, y si se libera antes,
    /// insertTimeRange falla con -12780.
    private static func agregar(_ pista: AVAssetTrack, de asset: AVAsset, origen: CMTime, fin: CMTime,
                                a composicion: AVMutableComposition, tipo: AVMediaType,
                                partes: [Insercion], pistas: [Int]? = nil) throws -> [CMPersistentTrackID] {
        guard !partes.isEmpty else { return [] }
        return try withExtendedLifetime(asset) {
            try insertar(pista, origen: origen, fin: fin, a: composicion, tipo: tipo, partes: partes,
                         pistas: pistas ?? Array(repeating: 0, count: partes.count))
        }
    }

    private static func insertar(_ pista: AVAssetTrack, origen: CMTime, fin finArchivo: CMTime,
                                 a composicion: AVMutableComposition, tipo: AVMediaType,
                                 partes: [Insercion], pistas: [Int]) throws -> [CMPersistentTrackID] {
        var destinos: [(k: Int, pista: AVMutableCompositionTrack)] = []
        func destino(_ k: Int) throws -> AVMutableCompositionTrack {
            if let d = destinos.first(where: { $0.k == k }) { return d.pista }
            guard let d = composicion.addMutableTrack(withMediaType: tipo, preferredTrackID: kCMPersistentTrackID_Invalid) else {
                throw ErrorExportador.lectura(L("no pude armar la composición"))
            }
            destinos.append((k, d))
            return d
        }
        func muestras(_ s: Double) -> Int64 { Int64((s * Double(escala)).rounded()) }
        func tiempo(_ m: Int64) -> CMTime { CMTime(value: m, timescale: escala) }
        let total = muestras((finArchivo - origen).seconds)
        var cursor: Int64 = 0   // final de lo ya insertado, en muestras del video final
        for (p, k) in zip(partes, pistas) {
            let desde = muestras(p.fuente)
            let largo = min(muestras(p.duracion), total - desde)
            let inicio = max(muestras(p.enFinal), cursor)
            guard largo > 0 else { continue }
            let d = try destino(k)
            try d.insertTimeRange(CMTimeRange(start: origen + tiempo(desde), duration: tiempo(largo)),
                                  of: pista, at: tiempo(inicio))
            var fin = inicio + largo
            if p.velocidad != 1 {
                fin = max(muestras(p.enFinal + p.duracion / p.velocidad), inicio + 1)
                d.scaleTimeRange(CMTimeRange(start: tiempo(inicio), duration: tiempo(largo)), toDuration: tiempo(fin - inicio))
            }
            cursor = fin
        }
        var ids: [CMPersistentTrackID] = []
        for d in destinos {
            if d.pista.segments.allSatisfy(\.isEmpty) { composicion.removeTrack(d.pista) } else { ids.append(d.pista.trackID) }
        }
        return ids
    }
}
