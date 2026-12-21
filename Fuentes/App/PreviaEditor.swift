import AppKit
import SwiftUI
import AVFoundation
import Observation
import os

/// Decisión 13: una línea de depuración cada vez que la vista previa reemplaza el ítem o la mezcla; la tarea 9 las cuenta
/// con `log stream` para medir el corte sin oír.
private let registroPrevia = Logger(subsystem: "local.grabadora-pantalla", category: "previa")

/// Lo que cruza a otro hilo sin ser `Sendable` (el motor, un generador, un aviso de listo): solo se usa allá o de vuelta
/// en el hilo principal, nunca a la vez.
private struct Envio<T>: @unchecked Sendable { let valor: T }

// MARK: Cuadro quieto

/// Decisión 6: un instante cualquiera de la grabación, armado por el `Motor` sobre los archivos originales (la pantalla
/// y la cámara), sin pasar por el reproductor. Sirve para el recorrido con el mouse, el cabezal dentro de un corte y el
/// borde durante un arrastre. Atiende un pedido a la vez y, de los que esperan, solo el último.
@MainActor final class CuadroQuieto {
    private let ubicacion: UbicacionPaquete
    private var carpeta: URL { ubicacion.url }
    private let eventos: Eventos
    /// Los orígenes de `ComposicionEditada.origenesDeVideo`, que el reproductor calcula una vez al abrir el editor.
    var origenes: [String: CMTime] = [:]
    private var generadores: (pantalla: AVAssetImageGenerator, camara: AVAssetImageGenerator?)?
    private var carpetaDeGeneradores: URL?               // si el paquete se movió, se rehacen con la ruta nueva
    private var pendiente: (t: Double, motor: Motor, listo: (CGImage) -> Void)?
    private var ocupado = false
    /// Medio cuadro del proyecto (decisión 6), según sus cps.
    private let tolerancia: CMTime

    init(ubicacion: UbicacionPaquete, eventos: Eventos, fps: Int) {
        tolerancia = CMTime(seconds: toleranciaMedioCuadro(fps: fps), preferredTimescale: 48_000)
        self.ubicacion = ubicacion
        self.eventos = eventos
    }

    /// Solo el último pedido pendiente: uno nuevo reemplaza al que esperaba (el que está en curso termina igual).
    func pedir(_ t: Double, motor: Motor, listo: @escaping (CGImage) -> Void) {
        pendiente = (t, motor, listo)
        atender()
    }

    private func atender() {
        guard !ocupado, let p = pendiente else { return }
        pendiente = nil
        let g = generadoresAbiertos()
        let maximo = CGSize(width: p.motor.lienzo.width * 2, height: p.motor.lienzo.height * 2)
        // En 9:16 y 4:5 se ve solo una franja de la grabación (un tercio del ancho, o menos con zoom): achicada al doble del
        // cuadro, esa franja se estiraba y el cuadro quieto se veía blando. Ahí la pantalla se lee entera.
        g.pantalla.maximumSize = p.motor.recorta ? .zero : maximo
        g.camara?.maximumSize = maximo
        ocupado = true
        let enPantalla = (origenes["pantalla.mov"] ?? .zero) + CMTime(seconds: p.t, preferredTimescale: 48_000)
        var enCamara: CMTime?
        if g.camara != nil, let inicio = eventos.camaraInicio {
            let u = ubicarAudio(inicio: inicio, pantallaInicio: eventos.pantallaInicio)
            if p.t >= u.enVideo {
                enCamara = (origenes["camara.mov"] ?? .zero) + CMTime(seconds: p.t - u.enVideo + u.recorte, preferredTimescale: 48_000)
            }
        }
        let trabajo = Trabajo(pantalla: g.pantalla, camara: enCamara == nil ? nil : g.camara, enPantalla: enPantalla,
                              enCamara: enCamara, t: p.t, motor: p.motor)
        let listo = Envio(valor: p.listo)
        CuadroQuieto.generar(Envio(valor: trabajo)) { imagen in
            DispatchQueue.main.async { MainActor.assumeIsolated { self.terminar(imagen.valor, listo: listo.valor) } }
        }
    }

    private func terminar(_ imagen: CGImage?, listo: (CGImage) -> Void) {
        ocupado = false
        if let imagen { listo(imagen) }
        atender()
    }

    /// Un pedido ya ubicado en los dos archivos.
    private struct Trabajo {
        let pantalla: AVAssetImageGenerator, camara: AVAssetImageGenerator?
        let enPantalla: CMTime, enCamara: CMTime?
        let t: Double, motor: Motor
    }

    /// Fuera del hilo principal: los cuadros de la pantalla (y de la cámara, si cae en ella) y el `Motor` encima.
    nonisolated private static func generar(_ w: Envio<Trabajo>, listo: @escaping @Sendable (Envio<CGImage?>) -> Void) {
        w.valor.pantalla.generateCGImageAsynchronously(for: w.valor.enPantalla) { pantalla, _, _ in
            let p = Envio(valor: pantalla)
            guard let g = w.valor.camara, let t = w.valor.enCamara else { listo(componer(w, p.valor, nil)); return }
            g.generateCGImageAsynchronously(for: t) { camara, _, _ in listo(componer(w, p.valor, camara)) }
        }
    }

    nonisolated private static func componer(_ w: Envio<Trabajo>, _ pantalla: CGImage?, _ camara: CGImage?) -> Envio<CGImage?> {
        guard let pantalla else { return Envio(valor: nil) }
        let motor = w.valor.motor
        let cuadro = motor.cuadro(en: w.valor.t, pantalla: CIImage(cgImage: pantalla), camara: camara.map { CIImage(cgImage: $0) })
        return Envio(valor: Motor.imagen(cuadro, en: CGRect(origin: .zero, size: motor.lienzo)))
    }

    private func generadoresAbiertos() -> (pantalla: AVAssetImageGenerator, camara: AVAssetImageGenerator?) {
        let carpeta = self.carpeta
        if let g = generadores, carpetaDeGeneradores == carpeta { return g }
        carpetaDeGeneradores = carpeta
        func generador(_ nombre: String) -> AVAssetImageGenerator {
            let g = AVAssetImageGenerator(asset: AVURLAsset(url: carpeta.appendingPathComponent(nombre)))
            g.appliesPreferredTrackTransform = true
            g.requestedTimeToleranceBefore = tolerancia
            g.requestedTimeToleranceAfter = tolerancia
            return g
        }
        let conCamara = eventos.camaraInicio != nil
            && FileManager.default.fileExists(atPath: carpeta.appendingPathComponent("camara.mov").path)
        let g = (pantalla: generador("pantalla.mov"), camara: conCamara ? generador("camara.mov") : nil)
        generadores = g
        return g
    }
}

// MARK: Reproductor

/// La vista previa con sonido: un `AVPlayer` sobre la `ComposicionEditada` (cortes, velocidades y audio, con el tono
/// de `ComposicionEditada.algoritmoTono`) y el `CompositorSeer`, que arma cada cuadro con el `Motor` al tamaño de la
/// escena (decisión 24). Las reglas son las del núcleo (Reproduccion.swift): aquí solo se ejecutan. Solo el hilo principal.
@MainActor final class ReproductorEditor {
    let jugador = AVPlayer()
    let quieto: CuadroQuieto
    private weak var modelo: ModeloEditor?
    private weak var vista: PreviaEditor?
    private let ubicacion: UbicacionPaquete
    private var carpeta: URL { ubicacion.url }
    private let eventos: Eventos
    private let fps: Int
    /// Arma la composición y el `Motor` fuera del hilo principal, en orden.
    private let cola = DispatchQueue(label: "seer.editor.previa", qos: .userInitiated)
    /// Calculados una sola vez por grabación, al abrir: ninguna edición vuelve a decodificar el primer cuadro.
    private var origenes: [String: CMTime]?
    /// El tamaño de render que pide la escena (`tamanoPrevia`); nil hasta que la vista se acomoda.
    private var tamano: CGSize?
    private var esperaTamano: DispatchWorkItem?

    /// Lo que tiene el ítem del reproductor. `mapa` es el de la composición: con él se arma cada mezcla nueva.
    /// `versionVozLimpia` es la del modelo al armar (cuenta siempre, decisión 10): con otra, la composición no se reutiliza.
    /// `musica` es la pista de música en uso (decisión 24: con otra, tampoco).
    private struct Armado {
        var proyecto: Proyecto; var tamano: CGSize; var motor: Motor; var composicion: ComposicionEditada?; var elegido: Seleccion?
        var mapa: MapaTiempo; var versionVozLimpia: Int; var musica: PistaMusica?
    }
    private var armado: Armado?
    /// La mezcla compartida del ítem actual: un cambio solo de envolvente le llega a los taps que suenan, sin reemplazar
    /// `item.audioMix` (AVPlayer rearma el audio con cada mezcla nueva y un arrastre queda mudo). nil si no hay ítem.
    private var mezclaViva: MezclaCompartida?
    /// Lo último que se pidió armar (puede estar en camino); `turno` descarta lo que llega tarde.
    private var pedido: (proyecto: Proyecto, tamano: CGSize, versionVozLimpia: Int, musica: PistaMusica?)?
    /// Decisión 7: con un zoom elegido la vista se compone sin ese zoom (con una tapa, sin zooms ni esa tapa); lo pedido en
    /// `pedido` ya lo trae así.
    private var pedidoElegido: Seleccion? = nil
    private var turno = 0

    private var observadorTiempo: Any?
    private var observadorVelocidad: NSKeyValueObservation?
    /// El último tiempo del video final buscado en pausa, para no repetir la búsqueda.
    private var buscado: Double?
    /// El instante del cuadro quieto que se muestra o se espera.
    private var quietoPedido: Double?
    /// El tramo (en segundos del video final) que suena en bucle mientras se arrastra su volumen; nil si no hay bucle.
    private var bucle: ClosedRange<Double>?
    /// Un ítem nuevo reemplazó al que sonaba y la reproducción espera su búsqueda para seguir: mientras tanto el reproductor
    /// no manda sobre el cabezal ni se toma su velocidad 0 por una pausa. Guarda el tiempo y la velocidad con que sigue.
    private var reanudacion = Reanudacion()
    /// La pista de música que usa (o usará en el próximo armado) la composición; pasa por `pistaTrasEdicion` con cada cambio
    /// de contenido.
    private var musicaEnUso: PistaMusica?
    /// El último `musicaDisponible` del modelo que se miró: solo uno distinto es un archivo nuevo.
    private var musicaVista: PistaMusica?
    /// Un archivo nuevo que espera entrar (decisión 23): se vuelve a mirar en cada aviso de tiempo y al pausar.
    private var musicaEsperando: PistaMusica?

    init(modelo: ModeloEditor) {
        self.modelo = modelo
        ubicacion = modelo.ubicacion
        eventos = modelo.eventos
        fps = modelo.fps
        quieto = CuadroQuieto(ubicacion: modelo.ubicacion, eventos: modelo.eventos, fps: modelo.fps)
        jugador.actionAtItemEnd = .pause
        jugador.automaticallyWaitsToMinimizeStalling = false
        observadorTiempo = jugador.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 60), queue: .main) { [weak self] t in
            MainActor.assumeIsolated { self?.avanzo(t) }
        }
        // El reproductor se detiene solo al llegar al final (o al comienzo, hacia atrás): el modelo pasa a pausa.
        observadorVelocidad = jugador.observe(\.rate) { [weak self] _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.cambioVelocidad() } }
        }
        let carpeta = self.carpeta
        cola.async { [weak self] in
            var avisos: [Aviso] = []
            let o = ComposicionEditada.origenesDeVideo(carpeta: carpeta, avisos: &avisos)
            for case .tecnico(let t) in avisos { NSLog("\(Marca.nombre): vista previa: \(t)") }
            let listos = Envio(valor: o)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.origenes = listos.valor
                    self.quieto.origenes = listos.valor
                    self.rearmar()
                }
            }
        }
        observar()
        observarMusica()
        revisarMusicaNueva()
    }

    deinit {
        if let o = observadorTiempo { jugador.removeTimeObserver(o) }
    }

    /// La vista que muestra el reproductor y el cuadro quieto.
    func conectar(_ v: PreviaEditor) {
        vista = v
        v.jugador = jugador
        v.alCambiarEscena = { [weak self] puntos, escala in self?.cambioEscena(puntos, escala: escala) }
        // El recuadro del zoom (tarea 5): un arrastre es un gesto, un solo paso de deshacer al soltar. Agarrarlo pausa,
        // como los arrastres de las barras: en "sigue al mouse" el centro se movería bajo el mouse.
        v.capa.alEmpezar = { [weak self] in
            self?.pausar()
            self?.modelo?.empezarGesto()
        }
        v.capa.alCambiar = { [weak self] cambio in self?.modelo?.arrastrarRecuadro(cambio) }
        v.capa.alTerminar = { [weak self] in self?.modelo?.terminarGesto() }
        // La cámara (tarea 6): al agarrarla se elige su bloque; al soltarla, un solo cambio con su paso de deshacer.
        // Las zonas de la tapa elegida (1.5): mover, estirar o dibujar una nueva es un gesto, un paso de deshacer al soltar.
        v.capa.alEmpezarZona = { [weak self] in
            self?.pausar()
            self?.modelo?.empezarGesto()
        }
        v.capa.alCambiarZona = { [weak self] cambio in self?.modelo?.arrastrarZona(cambio) }
        v.capa.alTerminarZona = { [weak self] in self?.modelo?.terminarGesto() }
        v.capa.alQuitarZona = { [weak self] k in
            guard let m = self?.modelo, case .tapar(let i)? = m.seleccion else { return }
            m.quitarZonaTapar(i, zona: k)
        }
        v.capa.alEmpezarCamara = { [weak self] in self?.modelo?.empezarArrastreCamara() }
        v.capa.alSoltarCamara = { [weak self] centro in self?.modelo?.soltarCamara(centro: centro) }
        aplicarVista()
    }

    // MARK: Armado

    /// Composición, `Motor` e ítem nuevos con el proyecto y el tamaño de ahora; conserva el cabezal (con el mismo contenido
    /// y sonando, la reproducción sigue sin pausar: `aplicar`). Si el contenido, el audio general y la versión de la
    /// voz limpia no cambiaron (Limpiar voz cambia en vivo, `mismaComposicionPrevia`), la composición (y el ítem) se conservan: cambian el `Motor` de la composición de
    /// video y, si cambió el resto del audio, la mezcla (decisión 13).
    func rearmar() {
        guard let modelo, let origenes, var tamano else { return }
        turno += 1
        let mio = turno
        let proyecto = proyectoDeVista(modelo), mapa = modelo.mapa
        // Con otra proporción, el tamaño medido es el de la forma anterior: se arma de una vez con el que tendrá la escena,
        // para que la imagen nueva llegue ya con su forma y no haga falta otro armado al acomodarse la vista.
        if let vista, let justo = tamanoDeEscena(zona: vista.bounds.size, escala: Double(vista.window?.backingScaleFactor ?? 2),
                                                 salida: modelo.proyecto.salida, proporcion: proyecto.estilo.proporcion,
                                                 grabacion: modelo.eventos.tamanoPuntos) {
            tamano = justo
            self.tamano = justo
        }
        let elegido = elegidoDeVista(modelo)
        let version = modelo.versionVozLimpia
        // Decisión 22: con otro contenido, la música en uso sirve solo hasta antes de la cadencia que empiece primero.
        if let m = musicaEnUso, let antes = pedido?.proyecto ?? armado?.proyecto, antes.contenido != proyecto.contenido {
            musicaEnUso = musicaTrasEdicion(m, duracionFinal: mapa.duracionFinal)
        }
        let musica = musicaEnUso
        pedido = (proyecto, tamano, version, musica)
        pedidoElegido = elegido
        let reusar = armado.flatMap { a in
            mismaComposicionPrevia(a.proyecto, proyecto, musicaA: a.musica, musicaB: musica) && a.versionVozLimpia == version
                ? a.composicion : nil
        }
        let datos = Envio(valor: (eventos: eventos, carpeta: carpeta, reusar: reusar))
        cola.async { [weak self] in
            let d = datos.valor
            var p = proyecto
            p.salida.ancho = Int(tamano.width)
            p.salida.alto = Int(tamano.height)
            let resultado = Result { () -> Armado in
                let motor = try Motor(proyecto: p, eventos: d.eventos, carpeta: d.carpeta)
                var composicion = d.reusar
                if composicion == nil, mapa.duracionFinal > 0 {
                    composicion = try ComposicionEditada(proyecto: p, eventos: d.eventos, carpeta: d.carpeta, mapa: mapa,
                                                         conVideo: true, origenes: origenes, limpiaSiempre: true,
                                                         musica: musica, musicaSiempre: true)
                    // Decisión 15: cada inserción le pone la fecha de ahora (la limpieza de `musica/` borra por antigüedad).
                    if let m = composicion?.pistaMusica { PreparadorMusica.compartido.usar(m.archivo) }
                }
                return Armado(proyecto: proyecto, tamano: tamano, motor: motor, composicion: composicion, elegido: elegido,
                              mapa: mapa, versionVozLimpia: version, musica: musica)
            }
            let listo = Envio(valor: resultado)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, mio == self.turno else { return }
                    switch listo.valor {
                    case .success(let a): self.aplicar(a)
                    case .failure(let e): NSLog("\(Marca.nombre): no pude armar la vista previa: \(detalleTecnico(e))")
                    }
                }
            }
        }
    }

    /// Lo llama el modelo después de cada cambio fuera de un gesto (decisión 7) y cuando hay voz limpia nueva. Si solo
    /// cambió el audio (no el general), cambia la mezcla sin rearmar (decisión 13).
    func rearmarSiCambio() {
        guard let modelo, let p = pedido else { return }
        let ahora = proyectoDeVista(modelo)
        let version = modelo.versionVozLimpia
        guard p.proyecto != ahora || p.versionVozLimpia != version else { return }
        var conAudioNuevo = p.proyecto
        conAudioNuevo.audio = ahora.audio
        if conAudioNuevo == ahora, mismaComposicionPrevia(p.proyecto, ahora), p.versionVozLimpia == version {
            actualizarMezcla()
        } else {
            rearmar()
        }
    }

    /// Decisión 13: la mezcla con el audio de ahora reemplaza la del ítem, sin pausar ni rearmar. Lo llaman
    /// `rearmarSiCambio` y el modelo durante un gesto de audio (como mucho cada 0,1 s).
    func actualizarMezcla() {
        guard let modelo else { return }
        let audio = modelo.proyecto.audio
        pedido?.proyecto.audio = audio
        guard let a = armado, a.proyecto.audio != audio else { return }
        armado?.proyecto.audio = audio
        cambiarMezcla(a.composicion, mapa: a.mapa, de: a.proyecto.audio, a: audio)
    }

    // MARK: Música

    /// La pista en uso tras un cambio de largo (`musicaTrasCambioDeLargo`, decisión 22). Si el motor no sabe planear la
    /// cadencia, cuenta como 0: la música se calla hasta que llegue el archivo nuevo.
    private func musicaTrasEdicion(_ m: PistaMusica, duracionFinal: Double) -> PistaMusica {
        musicaTrasCambioDeLargo(m, duracionFinal: duracionFinal, inicioCadencia: { (try? PuenteMusica.inicioCadencia($0)) ?? 0 })
    }

    /// Vuelve a mirar `musicaDisponible` cada vez que cambia.
    private func observarMusica() {
        withObservationTracking { _ = modelo?.musicaDisponible } onChange: { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.revisarMusicaNueva()
                    self?.observarMusica()
                }
            }
        }
    }

    /// Un `musicaDisponible` distinto del último que se miró y de la pista en uso es un archivo nuevo: espera su turno.
    /// nil (otra receta, otro largo todavía sin archivo) no quita la pista en uso: su curva ya la calla si no es de la receta.
    private func revisarMusicaNueva() {
        guard let modelo else { return }
        let disponible = modelo.musicaDisponible
        guard disponible != musicaVista else { return }
        musicaVista = disponible
        guard let nueva = disponible, nueva != musicaEnUso else { musicaEsperando = nil; return }
        musicaEsperando = nueva
        mirarMusicaEsperando()
    }

    /// Decisión 23 (`pasoMusicaEsperando`): el archivo que espera entra (rearma la composición) en pausa, en el bucle de
    /// escucha o con menos de 3 s de música válida delante del cabezal, y solo si sigue siendo el disponible del modelo (un
    /// aviso ya encolado no mete el del largo viejo tras una edición); si no, sigue esperando o se descarta.
    private func mirarMusicaEsperando() {
        guard let nueva = musicaEsperando, let modelo else { return }
        switch pasoMusicaEsperando(nueva, disponible: modelo.musicaDisponible, enUso: musicaEnUso,
                                   receta: modelo.proyecto.audio.musica, cabezalFinal: modelo.mapa.aFinal(modelo.cabezal),
                                   reproduciendo: modelo.reproduciendo, enBucle: bucle != nil) {
        case .espera: return
        case .descarta: musicaEsperando = nil; return
        case .entra: break
        }
        musicaEsperando = nil
        musicaEnUso = nueva
        registroPrevia.debug("previa: música nueva")
        rearmar()
    }

    /// Lo elegido que cambia cómo se compone la vista: un zoom o una tapa que existen. Lo demás, nil.
    private func elegidoDeVista(_ modelo: ModeloEditor) -> Seleccion? {
        switch modelo.seleccion {
        case .zoom(let i)? where modelo.proyecto.zooms.indices.contains(i): return .zoom(i)
        case .tapar(let i)? where modelo.proyecto.bloquesTapar.indices.contains(i): return .tapar(i)
        default: return nil
        }
    }

    /// Decisión 7: con un zoom elegido, la vista se compone sin ese zoom (los demás sí se ven) y el recuadro dice dónde está,
    /// solo mientras el instante que se ve esté dentro de él. Al soltar la selección vuelve el proyecto entero.
    private func proyectoDeVista(_ modelo: ModeloEditor) -> Proyecto {
        proyectoParaVistaPrevia(modelo.proyecto, seleccion: modelo.seleccion)
    }

    /// Un cambio en vivo (envolvente, Limpiar voz, "Cuánto limpiar"): se lo da a los taps que suenan. Si no, mezcla compartida nueva en el ítem.
    private func cambiarMezcla(_ c: ComposicionEditada?, mapa: MapaTiempo, de anterior: AudioProyecto, a audio: AudioProyecto) {
        guard let c, let item = jugador.currentItem else { return }
        if let viva = mezclaViva, seCambiaEnVivo(anterior, audio) {
            viva.actualizar(audio, mapa: mapa)
        } else {
            mezclaViva = c.mezclaCompartida(para: audio, mapa: mapa)
            item.audioMix = mezclaViva?.mezcla
            registroPrevia.debug("previa: mezcla nueva")
        }
    }

    private func aplicar(_ a: Armado) {
        var a = a
        let anterior = armado?.proyecto.audio
        // El audio que cambió mientras se armaba (`actualizarMezcla` ya lo puso en `pedido`) llega con la mezcla.
        if let audio = pedido?.proyecto.audio { a.proyecto.audio = audio }
        let nuevoItem = a.composicion !== armado?.composicion
        // Mismo contenido y sonando: el ítem nuevo sigue desde el mismo tiempo y a la misma velocidad, sin pausar. Si no, pausa
        // y el cabezal queda en un cuadro.
        var seguir: (tiempo: Double, velocidad: Double)?
        if nuevoItem, a.composicion != nil, let modelo,
           sigueReproduciendoAlRearmar(contenidoAntes: armado?.proyecto.contenido, contenidoDespues: a.proyecto.contenido,
                                       reproduciendo: modelo.reproduciendo, enBucle: bucle != nil,
                                       motivoSinReproducir: modelo.motivoSinReproducir != nil) {
            if reanudacion.pendiente {
                // Otra reanudación en camino: el ítem sin listo no sabe en qué tiempo va; vale lo guardado.
                seguir = (reanudacion.tiempo, reanudacion.velocidad)
            } else if jugador.rate != 0 {
                seguir = (jugador.currentTime().seconds, Double(jugador.rate))
            }
        }
        // El bucle de escucha abierto (se arrastra el volumen de un tramo en pausa) sigue en el ítem nuevo: así la música que
        // entra no lo corta.
        let sigueBucle = nuevoItem && a.composicion != nil && bucle != nil && modelo.map {
            sigueElBucleAlRearmar(contenidoAntes: armado?.proyecto.contenido, contenidoDespues: a.proyecto.contenido,
                                  enBucle: bucle != nil, motivoSinReproducir: $0.motivoSinReproducir != nil)
        } == true
        if nuevoItem {
            if seguir == nil, !sigueBucle { pausar() }
            if let c = a.composicion {
                for case .tecnico(let t) in c.avisos { NSLog("\(Marca.nombre): vista previa: \(t)") }
                let item = AVPlayerItem(asset: c.composicion)
                mezclaViva = c.mezclaCompartida(para: a.proyecto.audio, mapa: a.mapa)
                item.audioMix = mezclaViva?.mezcla
                registroPrevia.debug("previa: mezcla nueva")
                item.audioTimePitchAlgorithm = ComposicionEditada.algoritmoTono
                item.videoComposition = composicionDeVideo(c, motor: a.motor)
                let turno = seguir.map { reanudacion.empezar(tiempo: $0.tiempo, velocidad: $0.velocidad) }
                // El bucle se detiene antes de cambiar el ítem y suena recién tras pedir la búsqueda: así el ítem nuevo no
                // suena un instante desde 0:00.
                if sigueBucle { jugador.rate = 0 }
                jugador.replaceCurrentItem(with: item)
                registroPrevia.debug("previa: ítem nuevo")
                // Quieto hasta que llegue la búsqueda: el ítem nuevo no suena desde 0:00.
                if let turno { jugador.rate = 0; reanudar(turno: turno, en: reanudacion.tiempo) }
                if sigueBucle, let b = bucle {
                    buscar(b.lowerBound)
                    jugador.rate = 1
                }
            } else {
                _ = reanudacion.cancelar()
                mezclaViva = nil
                jugador.replaceCurrentItem(with: nil)
            }
        } else if let c = a.composicion, let item = jugador.currentItem {
            item.videoComposition = composicionDeVideo(c, motor: a.motor)
            if let anterior, a.proyecto.audio != anterior { cambiarMezcla(c, mapa: a.mapa, de: anterior, a: a.proyecto.audio) }
        }
        armado = a
        buscado = seguir == nil ? nil : reanudacion.tiempo
        quietoPedido = nil
        aplicarVista()
    }

    /// Busca `t` en el ítem nuevo con tolerancia cero y, al llegar, `reanudacion` decide: seguir con la velocidad guardada
    /// (la última, si hubo L o J en el camino), pausar si la búsqueda no terminó o no hacer nada si ya no es la vigente.
    private func reanudar(turno: Int, en t: Double) {
        let tiempo = CMTime(seconds: t, preferredTimescale: ComposicionEditada.escala)
        jugador.seek(to: tiempo, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] terminado in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    switch self.reanudacion.llego(turno: turno, terminado: terminado, reproduciendo: self.modelo?.reproduciendo == true,
                                                  enBucle: self.bucle != nil) {
                    case .nada: break
                    case .seguir(let v): self.jugador.rate = Float(v)
                    case .pausar: self.pausar()
                    }
                }
            }
        }
    }

    /// Una instrucción de toda la duración, el compositor propio, el cuadro de la edición y el tamaño de la escena.
    private func composicionDeVideo(_ c: ComposicionEditada, motor: Motor) -> AVVideoComposition? {
        guard let pantalla = c.pistaPantalla else { return nil }
        let v = AVMutableVideoComposition()
        v.customVideoCompositorClass = CompositorSeer.self
        v.frameDuration = CMTime(value: 1, timescale: CMTimeScale(fps))
        v.renderSize = motor.lienzo
        v.instructions = [InstruccionSeer(motor: motor, rango: CMTimeRange(start: .zero, duration: c.composicion.duration),
                                          pantalla: pantalla, camara: c.pistaCamara)]
        return v
    }

    /// El tamaño de la escena cambió: el `Motor` se rehace al nuevo tamaño tras 0,2 s sin cambios (al abrir, enseguida).
    private func cambioEscena(_ puntos: CGSize, escala: Double) {
        let nuevo = tamanoPrevia(puntos: puntos, escala: escala)
        esperaTamano?.cancel()
        guard nuevo != tamano else { return }
        guard tamano != nil else { tamano = nuevo; rearmar(); return }
        let espera = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.tamano = nuevo
                self.rearmar()
            }
        }
        esperaTamano = espera
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: espera)
    }

    // MARK: Transporte

    /// Decisión 19: suena `r` (segundos del video final) una y otra vez sin tocar el cabezal ni `reproduciendo`, para ajustar el
    /// volumen de oído mientras se arrastra. nil lo corta y vuelve a la pausa en el cabezal. Se usa solo en pausa; con
    /// `motivoSinReproducir` (todo cortado, grabando) no suena nada.
    func escucharEnBucle(_ r: ClosedRange<Double>?) {
        guard let modelo else { return }
        guard let r else {
            guard bucle != nil else { return }
            bucle = nil
            if jugador.rate != 0 { jugador.rate = 0 }
            buscado = nil                                    // `aplicarVista` vuelve a buscar el cabezal
            aplicarVista()
            return
        }
        guard !modelo.reproduciendo, modelo.motivoSinReproducir == nil, armado != nil, jugador.currentItem != nil else { return }
        bucle = r
        buscar(r.lowerBound)
        jugador.rate = 1
    }

    /// Reproducir con la velocidad del paso (decisión 16): L 1, 2, 4, 8; J negativas. Si estaba en pausa, arranca desde
    /// `inicioAlReproducir` (hacia atrás, desde el cabezal).
    func reproducir(velocidad v: Double) {
        guard let modelo, modelo.motivoSinReproducir == nil, let a = armado, jugador.currentItem != nil else { return }
        bucle = nil
        if reanudacion.pendiente, modelo.reproduciendo {     // L o J a mitad de la búsqueda: al llegar, la última velocidad
            reanudacion.cambiarVelocidad(v)
            return
        }
        if !modelo.reproduciendo {
            _ = reanudacion.cancelar()                       // nunca queda una búsqueda vieja mandando
            let desde = v > 0 ? inicioAlReproducir(cabezal: modelo.cabezal, mapa: a.motor.mapa, fps: fps) : modelo.cabezal
            let final = a.motor.mapa.aFinal(desde)
            modelo.cabezal = a.motor.mapa.estaCortado(desde) ? a.motor.mapa.aGrabacion(final) : desde
            buscar(final)
        }
        modelo.reproduciendo = true
        jugador.rate = Float(v)
    }

    /// Pausa y deja el cabezal en un cuadro.
    func pausar() {
        let guardado = reanudacion.cancelar()                // una reanudación pendiente deja el cabezal en su tiempo
        let habiaBucle = bucle != nil
        bucle = nil
        if jugador.rate != 0 { jugador.rate = 0 }
        if habiaBucle {                                      // el cuadro vuelve al cabezal, no se queda a mitad del tramo
            buscado = nil
            aplicarVista()
        }
        guard let modelo, modelo.reproduciendo else { return }
        modelo.reproduciendo = false
        if let a = armado {
            let t = a.motor.mapa.aGrabacion(guardado ?? jugador.currentTime().seconds)
            modelo.cabezal = (t * Double(fps)).rounded() / Double(fps)
        }
        if musicaEsperando != nil { mirarMusicaEsperando() }   // en pausa entra ya
    }

    /// Espacio y el botón Reproducir.
    func alternar() {
        guard let modelo else { return }
        if modelo.reproduciendo { pausar() } else { reproducir(velocidad: 1) }
    }

    /// Espacio, J, K y L. Con `motivoSinReproducir`, Espacio, J y L no hacen nada (decisión 15). false si la tecla no es suya.
    func tecla(_ a: AccionTecla) -> Bool {
        guard let modelo else { return false }
        if a == .reproducir {
            if modelo.motivoSinReproducir == nil || modelo.reproduciendo { alternar() }
            return true
        }
        if a != .pausar && modelo.motivoSinReproducir != nil { return a == .atras || a == .adelante }
        let entrada = entradaDeTecla(reanudacion: reanudacion, reproduciendo: modelo.reproduciendo,
                                     velocidadDelJugador: Double(jugador.rate),
                                     puedeReversaDelJugador: jugador.currentItem?.canPlayReverse ?? false)
        switch pasoJKL(a, velocidad: entrada.velocidad, puedeReversa: entrada.puedeReversa) {
        case .reproducir(let v): reproducir(velocidad: v)
        case .pausar: pausar()
        case .retroceder(let s): retroceder(s)
        case nil: return false
        }
        return true
    }

    /// Sin reproducción hacia atrás, J retrocede `s` segundos del video final.
    private func retroceder(_ s: Double) {
        guard let modelo, let mapa = armado?.motor.mapa else { return }
        let final = max(0, mapa.aFinal(modelo.cabezal) - s)
        if modelo.reproduciendo { buscar(final) }
        else { modelo.cabezal = (mapa.aGrabacion(final) * Double(fps)).rounded() / Double(fps) }
    }

    /// Lleva el reproductor a `t` de la grabación, con tolerancia cero.
    func ir(a t: Double) {
        guard let mapa = armado?.motor.mapa else { return }
        buscar(mapa.aFinal(t))
    }

    private func buscar(_ final: Double) {
        buscado = final
        jugador.seek(to: CMTime(seconds: final, preferredTimescale: ComposicionEditada.escala), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    /// El cabezal sigue al reproductor (1/60 s).
    private func avanzo(_ t: CMTime) {
        if musicaEsperando != nil { mirarMusicaEsperando() }
        if let b = bucle {                                   // el bucle da la vuelta al llegar al final del tramo
            if jugador.rate != 0, t.seconds >= b.upperBound { buscar(b.lowerBound) }
            return
        }
        guard !reanudacion.pendiente, let modelo, modelo.reproduciendo, jugador.rate != 0, let mapa = armado?.motor.mapa else { return }
        modelo.cabezal = mapa.aGrabacion(t.seconds)
    }

    private func cambioVelocidad() {
        if let b = bucle {                                   // llegó al final del video: el bucle sigue desde el comienzo del tramo
            if jugador.rate == 0 { buscar(b.lowerBound); jugador.rate = 1 }
            return
        }
        if reanudacion.pendiente { return }
        if jugador.rate == 0, modelo?.reproduciendo == true { pausar() }
        if musicaEsperando != nil { mirarMusicaEsperando() }
    }

    // MARK: Lo que se ve

    /// Vuelve a mirar el modelo cada vez que cambia algo de lo que lee `aplicarVista`.
    private func observar() {
        withObservationTracking { aplicarVista() } onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.observar() } }
        }
    }

    /// Qué capa se ve (`modoPrevia`): en pausa, el reproductor busca el cabezal; en un corte, con recorrido o con un
    /// arrastre, el cuadro quieto, y la nota "Viendo…" solo con recorrido o arrastre. Si el modelo pasó a pausa por fuera
    /// (al grabar, al cerrar la ventana), el reproductor también.
    private func aplicarVista() {
        guard let modelo else { return }
        let salida = modelo.proyecto.salida
        let reproduciendo = modelo.reproduciendo
        let enBucle = bucle != nil                           // el bucle manda sobre el reproductor: no se frena ni se busca el cabezal
        if !reproduciendo && !enBucle && jugador.rate != 0 { jugador.rate = 0 }
        let modo = modoPrevia(cabezal: modelo.cabezal, recorrido: modelo.recorrido, arrastre: modelo.arrastre,
                              reproduciendo: reproduciendo, mapa: modelo.mapa)
        if pedido != nil, elegidoDeVista(modelo) != pedidoElegido { rearmar() }   // cambió qué zoom o qué tapa está elegida, o se pasó a otra cosa
        guard let vista else { return }
        // La proporción de la vista es la del motor armado, el que hizo la imagen que está en pantalla. Al cambiarla (elegir un
        // zoom o una tapa en 9:16, o cambiarla en el panel) el armado nuevo tarda un momento: hasta que llega, la vista
        // conserva la forma anterior en vez de estirar los cuadros viejos a la nueva. `rearmar` vuelve a llamar aquí. Las
        // medidas salen de la salida del proyecto, no del lienzo armado (`aspectoEscena`).
        let proporcion = armado?.motor.proporcion ?? proporcionParaVistaPrevia(modelo.proyecto, seleccion: modelo.seleccion)
        vista.aspecto = aspectoEscena(salida: salida, proporcion: proporcion, grabacion: modelo.eventos.tamanoPuntos)
        vista.proporcion = proporcion
        vista.grabacion = modelo.eventos.tamanoPuntos
        switch modo {
        case .reproductor(let t):
            quietoPedido = nil
            vista.nota = nil
            vista.mostrarQuieto(nil)
            mostrarRecuadro(modelo, t: t, en: vista)
            if !reproduciendo, !enBucle, let mapa = armado?.motor.mapa, jugador.currentItem != nil {
                let final = mapa.aFinal(t)
                if buscado != final { buscar(final) }
            }
        case .quieto(let t):
            let conNota = (modelo.recorrido != nil || modelo.arrastre != nil) && hayNotaViendo(viendo: t, cabezal: modelo.cabezal, fps: fps)
            vista.nota = conNota ? textoRecorrido(viendo: modelo.mapa.aFinal(t), cabezal: modelo.mapa.aFinal(modelo.cabezal)) : nil
            mostrarRecuadro(modelo, t: t, en: vista)
            guard let motor = armado?.motor, quietoPedido != t else { return }
            quietoPedido = t
            quieto.pedir(t, motor: motor) { [weak self] imagen in
                guard let self, self.quietoPedido == t else { return }
                self.vista?.mostrarQuieto(imagen)
            }
        }
    }
    /// Dónde está la cámara en `t` (la que dibuja el Motor), para que la capa sepa dónde se agarra; nil si no hay o está oculta.
    private func mostrarCamara(t: Double, en vista: PreviaEditor) {
        guard let a = armado, let d = a.motor.camara(en: a.motor.mapa.instante(grabacion: t)), d.opacidad > 0.001 else {
            vista.capa.camara = nil
            return
        }
        let estilo = a.proyecto.estilo.camara
        vista.capa.geometria = (a.motor.lienzo, a.motor.areaContenido)
        vista.capa.tamanoSilueta = tamanoCamaraEsquina(estilo: estilo, lienzo: a.motor.lienzo, vertical: a.motor.recorta)
        vista.capa.camara = (d, estilo.forma)
    }

    /// Las zonas de la tapa elegida, solo cuando la vista ya se armó sin ella (y sin zooms: así las zonas, que van en la
    /// grabación, calzan con el área de contenido) y `t` está dentro de la tapa (`zonasVisibles`).
    private func mostrarZonas(_ modelo: ModeloEditor, t: Double, en vista: PreviaEditor) {
        guard case .tapar(let i)? = elegidoDeVista(modelo), let a = armado, a.elegido == .tapar(i),
              zonasVisibles(seleccion: modelo.seleccion, t: t, proyecto: modelo.proyecto, fps: fps)
        else { vista.capa.zonas = nil; return }
        vista.capa.geometria = (a.motor.lienzo, a.motor.areaContenido)
        vista.capa.zonas = modelo.proyecto.bloquesTapar[i].zonas
    }

    /// El recuadro del zoom elegido en el instante `t` que muestra la vista: con el centro fijo, el suyo; en `.sigueMouse`, el
    /// de la pista del mouse en `t`. Solo cuando la vista ya se armó sin ese zoom (si no, el recuadro caería sobre el video
    /// acercado) y `t` está dentro de su rango (`recuadroVisible`). El de la capa solo se rehace si algo cambió.
    private func mostrarRecuadro(_ modelo: ModeloEditor, t: Double, en vista: PreviaEditor) {
        mostrarCamara(t: t, en: vista)
        mostrarZonas(modelo, t: t, en: vista)
        guard case .zoom(let i)? = elegidoDeVista(modelo), let a = armado, a.elegido == .zoom(i),
              recuadroVisible(seleccion: modelo.seleccion, t: t, proyecto: modelo.proyecto, fps: fps)
        else { vista.capa.recuadro = nil; return }
        let z = modelo.proyecto.zooms[i]
        let objetivo: CGPoint
        switch z.modo {
        case .fijo(let c): objetivo = c
        case .sigueMouse: objetivo = a.motor.posicionZoom(en: t)
        }
        // Redes: el recuadro tiene la forma del recorte del cuadro en `t` (la vista muestra la grabación entera).
        let base = recorteBaseDelProyecto(modelo.proyecto, eventos: modelo.eventos, en: t, mapa: modelo.mapa)
        vista.capa.geometria = (a.motor.lienzo, a.motor.areaContenido)
        vista.capa.valorAccesible = valorRecuadro(z)
        vista.capa.recuadro = CapaEdicionPrevia.Recuadro(rect: rectZoomPleno(nivel: z.nivel, objetivo: objetivo, base: base),
                                                         nivel: z.nivel, rotulo: rotuloRecuadro(z), base: base)
    }
}

// MARK: La vista

/// `.vista` de la maqueta: la mesa y, centrada con 18 pt de margen, la escena con la proporción de la salida (esquinas de
/// 4 pt, filete de 0,5 pt y sombra). Dentro, la capa del reproductor, la del cuadro quieto encima y la nota "Viendo…"
/// arriba a la izquierda. Todo con capas (también las muestras la dibujan así, con `instantanea`).
final class PreviaEditor: NSView {
    private let sombra = CALayer()
    private let escena = CALayer()
    private let capaJugador = AVPlayerLayer()
    private let capaQuieto = CALayer()
    private let fondoNota = CALayer()
    private let textoNota = CATextLayer()
    /// La edición sobre el video (el recuadro del zoom y la cámara arrastrable), encima de todo.
    let capa = CapaEdicionPrevia(frame: .zero)

    var jugador: AVPlayer? {
        get { capaJugador.player }
        set { capaJugador.player = newValue }
    }
    /// Ancho / alto de la salida.
    var aspecto: Double = 16.0 / 9 { didSet { if aspecto != oldValue { needsLayout = true } } }
    /// La proporción del cuadro y las medidas de la grabación en puntos: con ellas la escena calza con el cuadro que dibuja
    /// el motor (`escenaCalzada`).
    var proporcion = ProporcionCuadro.dieciseisNovenos { didSet { if proporcion != oldValue { needsLayout = true } } }
    var grabacion = CGSize.zero { didSet { if grabacion != oldValue { needsLayout = true } } }
    /// El tamaño de la escena en puntos y la escala de la pantalla, cada vez que cambian.
    var alCambiarEscena: ((CGSize, Double) -> Void)?
    /// El texto de la nota "Viendo…"; nil la oculta.
    var nota: String? { didSet { if nota != oldValue { needsLayout = true } } }
    private var ultimaEscena: (CGSize, Double)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        let raiz = CALayer()
        raiz.backgroundColor = PaletaEditor.mesa.cg
        layer = raiz
        wantsLayer = true
        // .escena: box-shadow 0 0 0 .5px rgba(0,0,0,.18), 0 10px 30px rgba(0,0,0,.12).
        sombra.backgroundColor = CGColor(gray: 0, alpha: 0.18)
        sombra.cornerRadius = 4.5
        sombra.shadowColor = CGColor(gray: 0, alpha: 1)
        sombra.shadowOpacity = 0.12
        sombra.shadowRadius = 15
        sombra.shadowOffset = CGSize(width: 0, height: -10)
        escena.cornerRadius = 4
        escena.masksToBounds = true
        escena.backgroundColor = PaletaEditor.linea.cg
        capaJugador.videoGravity = .resize
        capaQuieto.contentsGravity = .resize
        capaQuieto.isHidden = true
        // .nota-vista: 24 pt de alto, radio 6, tinta al 72 %, texto blanco de 12 pt.
        fondoNota.backgroundColor = PaletaEditor.texto.alfa(0.72).cg
        fondoNota.cornerRadius = 6
        fondoNota.isHidden = true
        fondoNota.addSublayer(textoNota)
        for c in [sombra, escena, capaJugador, capaQuieto, fondoNota, textoNota] as [CALayer] { c.actions = Self.sinAnimar }
        raiz.actions = Self.sinAnimar
        escena.addSublayer(capaJugador)
        escena.addSublayer(capaQuieto)
        escena.addSublayer(fondoNota)
        raiz.addSublayer(sombra)
        raiz.addSublayer(escena)
        addSubview(capa)
    }

    required init?(coder: NSCoder) { fatalError("no se usa") }

    /// Nada se anima: los cambios de capa son de golpe (también con "Reducir movimiento").
    private static let sinAnimar: [String: CAAction] = ["bounds": NSNull(), "position": NSNull(), "contents": NSNull(),
                                                         "hidden": NSNull(), "frame": NSNull(), "shadowPath": NSNull()]

    /// El cuadro quieto encima del reproductor; nil lo quita y deja ver el reproductor.
    func mostrarQuieto(_ imagen: CGImage?) {
        capaQuieto.contents = imagen
        capaQuieto.isHidden = imagen == nil
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let escala = Double(window?.backingScaleFactor ?? 2)
        textoNota.contentsScale = escala
        let r = escenaCalzada(zona: bounds.size, aspecto: aspecto, escala: escala, proporcion: proporcion, grabacion: grabacion)
        let marco = CGRect(x: r.minX, y: bounds.height - r.maxY, width: r.width, height: r.height)   // capas: y hacia arriba
        sombra.frame = marco.insetBy(dx: -0.5, dy: -0.5)
        sombra.shadowPath = CGPath(roundedRect: sombra.bounds, cornerWidth: 4.5, cornerHeight: 4.5, transform: nil)
        escena.frame = marco
        capaJugador.frame = escena.bounds
        capaQuieto.frame = escena.bounds
        colocarNota()
        capa.frame = bounds
        capa.marco = r
        capa.escalaTexto = CGFloat(escala)
        if r.width > 0, r.height > 0, ultimaEscena.map({ $0.0 != r.size || $0.1 != escala }) ?? true {
            ultimaEscena = (r.size, escala)
            alCambiarEscena?(r.size, escala)
        }
    }

    /// A 12 pt de la esquina de arriba a la izquierda: "Viendo 0:31,50" en blanco y lo que sigue al 62 %.
    private func colocarNota() {
        guard let nota else { fondoNota.isHidden = true; return }
        let atribuido = NSMutableAttributedString()
        let partes = nota.components(separatedBy: " · ")
        atribuido.append(NSAttributedString(string: partes[0], attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white]))
        if partes.count > 1 {
            atribuido.append(NSAttributedString(string: " · " + partes.dropFirst().joined(separator: " · "), attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular),
                .foregroundColor: NSColor.white.withAlphaComponent(0.62)]))
        }
        let tam = atribuido.size()
        let ancho = ceil(tam.width), alto = ceil(tam.height)
        fondoNota.frame = CGRect(x: 12, y: escena.bounds.height - 12 - 24, width: ancho + 20, height: 24)
        textoNota.string = atribuido
        textoNota.frame = CGRect(x: 10, y: ((24 - alto) / 2).rounded(), width: ancho + 1, height: alto)
        fondoNota.isHidden = false
    }

    /// La vista dibujada a `escala` (las muestras: la capa del reproductor no se dibuja así, el cuadro quieto sí).
    func instantanea(escala: CGFloat) -> CGImage? {
        textoNota.contentsScale = escala
        capa.escalaTexto = escala
        layoutSubtreeIfNeeded()
        let w = Int(bounds.width * escala), h = Int(bounds.height * escala)
        guard let raiz = layer, w > 0, h > 0,
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: escala, y: escala)
        raiz.render(in: ctx)
        // Sin ventana, la capa de la subvista no cuelga de la raíz: se dibuja aparte (y solo entonces, para no pintarla dos veces).
        if let c = capa.layer, c.superlayer == nil { c.render(in: ctx) }
        return ctx.makeImage()
    }
}

// MARK: La zona en la ventana

/// `.vista` en la ventana del editor: la `PreviaEditor` conectada al reproductor del modelo. Las muestras pasan la
/// vista ya dibujada (`dibujada`, a 2x), porque `ImageRenderer` no dibuja vistas de AppKit.
struct ZonaVistaPrevia: View {
    let modelo: ModeloEditor
    var dibujada: CGImage? = nil

    var body: some View {
        Group {
            if let dibujada { Image(decorative: dibujada, scale: 2).resizable() }
            else { PreviaEnVentana(modelo: modelo) }
        }
        .frame(maxWidth: .infinity, minHeight: MedidasEditor.vistaMinima, maxHeight: .infinity)
        .background(PaletaEditor.mesa.color)
    }
}

private struct PreviaEnVentana: NSViewRepresentable {
    let modelo: ModeloEditor

    func makeNSView(context: Context) -> PreviaEditor {
        let v = PreviaEditor(frame: .zero)
        modelo.reproductor?.conectar(v)
        return v
    }

    func updateNSView(_ v: PreviaEditor, context: Context) {}
}
