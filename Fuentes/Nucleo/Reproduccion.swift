import Foundation
import CoreGraphics

// Las reglas de la vista previa (tarea 8). Lógica pura: la interfaz solo las obedece.

enum PasoJKL: Equatable { case reproducir(Double), pausar, retroceder(Double) }

/// Las velocidades de L (y de J hacia atrás), en orden.
private let velocidadesJKL: [Double] = [1, 2, 4, 8]

/// Decisión 16. `velocidad`: la actual del reproductor, 0 en pausa. L: si no avanza, ×1; si avanza a v, el siguiente de
/// [1, 2, 4, 8] (se queda en 8). J: con `puedeReversa`, igual con negativas; sin ella, .retroceder(1). K: .pausar (el
/// próximo L o J empieza otra vez en ×1). Otras acciones: nil.
func pasoJKL(_ a: AccionTecla, velocidad: Double, puedeReversa: Bool) -> PasoJKL? {
    func siguiente(_ v: Double) -> Double { v <= 0 ? 1 : velocidadesJKL.first { $0 > v } ?? velocidadesJKL.last! }
    switch a {
    case .adelante: return .reproducir(siguiente(velocidad))
    case .atras: return puedeReversa ? .reproducir(-siguiente(-velocidad)) : .retroceder(1)
    case .pausar: return .pausar
    default: return nil
    }
}

/// Decisión 15: grabando → .comun(.grabando); si no, duracionFinal <= 0 → .todoCortado; si no, nil.
func motivoSinReproducir(grabando: Bool, duracionFinal: Double) -> NoDisponibleEditor? {
    if grabando { return .comun(.grabando) }
    return duracionFinal > 0 ? nil : .todoCortado
}

/// Desde dónde arranca Reproducir: a menos de medio cuadro del final del video final (o pasado), desde el comienzo
/// (aGrabacion(0)); dentro de un corte, desde el inicio del tramo siguiente; si no, el cabezal.
func inicioAlReproducir(cabezal: Double, mapa: MapaTiempo, fps: Int) -> Double {
    let final = mapa.aFinal(cabezal)
    if final >= mapa.duracionFinal - 0.5 / Double(max(fps, 1)) { return mapa.aGrabacion(0) }
    // En un corte, aFinal da el comienzo del tramo siguiente y aGrabacion, en esa frontera, su inicio.
    return mapa.estaCortado(cabezal) ? mapa.aGrabacion(final) : cabezal
}

enum ModoPrevia: Equatable { case reproductor(Double), quieto(Double) }   // tiempo de la grabación

/// Reproduciendo: .reproductor(cabezal). Si no: arrastre, luego recorrido, dan .quieto(ese t); cabezal en un corte da
/// .quieto(cabezal); si no, .reproductor(cabezal). La nota "Viendo…" se ve solo con arrastre o recorrido.
func modoPrevia(cabezal: Double, recorrido: Double?, arrastre: Double?, reproduciendo: Bool, mapa: MapaTiempo) -> ModoPrevia {
    if reproduciendo { return .reproductor(cabezal) }
    if let t = arrastre ?? recorrido { return .quieto(t) }
    return mapa.estaCortado(cabezal) ? .quieto(cabezal) : .reproductor(cabezal)
}

/// La nota "Viendo…" no se muestra cuando lo que se ve coincide con el cabezal (a menos de medio cuadro).
func hayNotaViendo(viendo: Double, cabezal: Double, fps: Int) -> Bool {
    abs(viendo - cabezal) >= 0.5 / Double(max(fps, 1)) - 1e-9
}

/// Decisión 24: puntos × escala, reducido si hace falta para caber en 1920 × 1080 sin cambiar la proporción,
/// cada lado redondeado hacia abajo a par (como mínimo 2).
func tamanoPrevia(puntos: CGSize, escala: Double) -> CGSize {
    var w = Double(puntos.width) * escala, h = Double(puntos.height) * escala
    guard w.isFinite, h.isFinite, w > 0, h > 0 else { return CGSize(width: 2, height: 2) }
    if w > 1920 { h = h * 1920 / w; w = 1920 }
    if h > 1080 { w = w * 1080 / h; h = 1080 }
    func par(_ x: Double) -> Double { max(2, ((x + 1e-9) / 2).rounded(.down) * 2) }
    return CGSize(width: par(w), height: par(h))
}

/// La escena dentro de la zona de la vista previa, como la maqueta: 18 pt de margen, con la proporción de la salida,
/// cada lado redondeado hacia abajo y centrada. Origen arriba a la izquierda.
func rectEscena(zona: CGSize, aspecto: Double, margen: Double = 18) -> CGRect {
    let disponibleW = max(Double(zona.width) - 2 * margen, 0), disponibleH = max(Double(zona.height) - 2 * margen, 0)
    let a = aspecto.isFinite && aspecto > 0 ? aspecto : 16.0 / 9
    var h = disponibleH, w = h * a
    if w > disponibleW { w = disponibleW; h = w / a }
    w = w.rounded(.down); h = h.rounded(.down)
    return CGRect(x: ((Double(zona.width) - w) / 2).rounded(), y: ((Double(zona.height) - h) / 2).rounded(), width: w, height: h)
}

/// La escena de `rectEscena` calzada con el cuadro que el motor va a dibujar para ella. El motor dibuja con medidas pares
/// (`tamanoPrevia`) y, con "Como la grabación", saca el ancho del alto (`lienzoSalida`): el cuadro puede medir uno o dos
/// píxeles menos que la escena. Si la capa lo estirara para llenarla, cada píxel se mezclaría con su vecino y toda la vista
/// previa se vería blanda en una pantalla sin Retina. Aquí la escena toma justo la medida del cuadro, centrada y en píxeles
/// enteros: se muestra píxel por píxel.
///
/// Con el tope de `tamanoPrevia` (una escena de más de 1920 × 1080 píxeles) el cuadro es bastante más chico y sí se estira:
/// ahí la escena queda como la da `rectEscena`.
func escenaCalzada(zona: CGSize, aspecto: Double, escala: Double, proporcion: ProporcionCuadro, grabacion: CGSize,
                   margen: Double = 18) -> CGRect {
    let r = rectEscena(zona: zona, aspecto: aspecto, margen: margen)
    guard r.width > 0, r.height > 0, escala > 0, escala.isFinite else { return r }
    let t = tamanoPrevia(puntos: r.size, escala: escala)
    let l = lienzoSalida(Salida(ancho: Int(t.width), alto: Int(t.height)), proporcion: proporcion, grabacion: grabacion)
    let w = Double(l.width) / escala, h = Double(l.height) / escala
    if w == Double(r.width), h == Double(r.height) { return r }
    guard abs(w - Double(r.width)) * escala <= 4, abs(h - Double(r.height)) * escala <= 4,
          w <= Double(zona.width), h <= Double(zona.height), w > 0, h > 0 else { return r }
    return CGRect(x: ((Double(zona.width) - w) / 2).rounded(), y: ((Double(zona.height) - h) / 2).rounded(), width: w, height: h)
}

/// Ancho / alto de la escena de la vista previa. Sale de la salida del proyecto y nunca del tamaño con que se armó el motor:
/// ese tamaño se mide en la vista, así que tomar la forma de ahí la dejaba pegada (de 9:16 a 16:9 seguía vertical).
func aspectoEscena(salida: Salida, proporcion: ProporcionCuadro, grabacion: CGSize) -> Double {
    let l = lienzoSalida(salida, proporcion: proporcion, grabacion: grabacion)
    return Double(l.width) / Double(max(l.height, 1))
}

/// El tamaño en píxeles con que se arma el motor para una vista de `zona` puntos: el mismo que la vista pedirá al acomodarse
/// con esa proporción. nil si la vista todavía no tiene tamaño.
func tamanoDeEscena(zona: CGSize, escala: Double, salida: Salida, proporcion: ProporcionCuadro, grabacion: CGSize) -> CGSize? {
    let aspecto = aspectoEscena(salida: salida, proporcion: proporcion, grabacion: grabacion)
    let r = escenaCalzada(zona: zona, aspecto: aspecto, escala: escala, proporcion: proporcion, grabacion: grabacion)
    guard r.width > 0, r.height > 0 else { return nil }
    return tamanoPrevia(puntos: r.size, escala: escala)
}

/// Al armar una composición nueva (por ejemplo, al cambiar Limpiar voz), la vista previa sigue sonando solo si el contenido es
/// el mismo (así el tiempo del video final es el mismo), se estaba reproduciendo (no el bucle de escucha) y nada lo impide.
func sigueReproduciendoAlRearmar(contenidoAntes: [Pedazo]?, contenidoDespues: [Pedazo], reproduciendo: Bool, enBucle: Bool,
                                 motivoSinReproducir: Bool) -> Bool {
    contenidoAntes == contenidoDespues && reproduciendo && !enBucle && !motivoSinReproducir
}

/// Al armar una composición nueva (por ejemplo, cuando entra un archivo de música) con el bucle de escucha abierto (se
/// arrastra el volumen de un tramo en pausa): el bucle sigue en el ítem nuevo si el contenido es el mismo (su tramo, en
/// tiempo final, es el mismo) y nada impide reproducir.
func sigueElBucleAlRearmar(contenidoAntes: [Pedazo]?, contenidoDespues: [Pedazo], enBucle: Bool,
                           motivoSinReproducir: Bool) -> Bool {
    contenidoAntes == contenidoDespues && enBucle && !motivoSinReproducir
}

/// Lo que hace la capa App cuando termina (o no) la búsqueda de una reanudación.
enum AccionReanudar: Equatable { case nada, seguir(Double), pausar }

/// El estado de una reanudación: un ítem nuevo reemplazó al que sonaba y la reproducción espera su búsqueda para seguir
/// (`sigueReproduciendoAlRearmar`). Guarda el tiempo (segundos del video final) y la velocidad con que se sigue, y un turno:
/// el aviso de una búsqueda que ya no es la vigente no hace nada. Lógica pura; la capa App solo llama a AVPlayer según lo
/// que decide.
struct Reanudacion: Equatable {
    private(set) var turno = 0
    private(set) var tiempo = 0.0
    private(set) var velocidad = 0.0
    private(set) var pendiente = false

    /// Empieza una reanudación y da su turno. Con una pendiente, conserva su tiempo y su velocidad (el ítem sin listo no
    /// sabe en qué tiempo va).
    mutating func empezar(tiempo t: Double, velocidad v: Double) -> Int {
        if !pendiente { tiempo = t; velocidad = v }
        pendiente = true
        turno += 1
        return turno
    }

    /// L o J a mitad de la búsqueda: al llegar, sigue con la última velocidad.
    mutating func cambiarVelocidad(_ v: Double) { if pendiente { velocidad = v } }

    /// El aviso de la búsqueda `turno`. Un turno viejo no hace nada. Si la búsqueda no terminó y sigue reproduciendo, pausa
    /// (la pendiente se mantiene hasta `cancelar`, que entrega el tiempo guardado). Nunca queda reproduciendo con el
    /// jugador detenido.
    mutating func llego(turno t: Int, terminado: Bool, reproduciendo: Bool, enBucle: Bool) -> AccionReanudar {
        guard pendiente, t == turno else { return .nada }
        guard reproduciendo, !enBucle else { pendiente = false; return .nada }
        guard terminado else { return .pausar }
        pendiente = false
        return .seguir(velocidad)
    }

    /// Cancela lo pendiente y devuelve el tiempo guardado, si lo había.
    mutating func cancelar() -> Double? {
        guard pendiente else { return nil }
        pendiente = false
        turno += 1
        return tiempo
    }
}

/// Con qué velocidad y reversa calcula `pasoJKL` el paso de J, K y L. Con una reanudación pendiente el jugador está quieto
/// (rate 0) y su ítem nuevo aún no dice si puede ir hacia atrás: valen la velocidad guardada y la reversa del ítem
/// anterior, que ya iba así. Sin ella, la del jugador (0 si no se reproduce).
func entradaDeTecla(reanudacion: Reanudacion, reproduciendo: Bool, velocidadDelJugador: Double,
                    puedeReversaDelJugador: Bool) -> (velocidad: Double, puedeReversa: Bool) {
    if reproduciendo, reanudacion.pendiente { return (reanudacion.velocidad, true) }
    return (reproduciendo ? velocidadDelJugador : 0, puedeReversaDelJugador)
}

/// Decisión 23: cuándo entra en la vista previa un archivo de música nuevo (un adelanto, un completo, el de otra receta).
/// Que entre es rearmar la composición, y sonando eso corta el audio: mientras quede música válida delante, espera.
struct ReglaMusicaPrevia {
    /// Con menos de esto (s) de música válida delante del cabezal, un archivo nuevo entra aunque se esté reproduciendo.
    static let margen = 3.0
    /// Lo que `pistaTrasEdicion` deja antes de la cadencia final que empiece primero.
    static let antesDeLaCadencia = 0.1

    /// Decisión 23. `validaDelante`: segundos de música que suena delante del cabezal (0 sin música o con la curva en 0).
    /// En pausa y en el bucle de escucha entra ya; reproduciendo, solo con menos de `margen` s delante.
    static func entraYa(reproduciendo: Bool, enBucle: Bool, validaDelante: Double) -> Bool {
        !reproduciendo || enBucle || validaDelante < margen
    }
}

/// Decisión 22: el archivo en uso tras una edición que cambia el largo. Sirve hasta `antesDeLaCadencia` antes de la cadencia
/// final que empiece primero (la del largo viejo o la del nuevo), nunca más allá de lo que ya servía ni por debajo de 0.
func pistaTrasEdicion(_ enUso: PistaMusica, inicioCadenciaViejo: Double, inicioCadenciaNuevo: Double) -> PistaMusica {
    var p = enUso
    let hasta = min(inicioCadenciaViejo, inicioCadenciaNuevo) - ReglaMusicaPrevia.antesDeLaCadencia
    p.validaHasta = max(0, min(enUso.validaHasta, hasta))
    return p
}

/// Los segundos de música que suenan delante de `cabezalFinal` (tiempo final): lo que queda hasta `validaHasta`, nunca
/// menos de 0. Sin pista, o con la curva en 0 (sin receta, apagada, al 0 % o de otra receta que la del archivo), 0.
func musicaValidaDelante(_ p: PistaMusica?, receta: MusicaProyecto?, cabezalFinal: Double) -> Double {
    guard let p, let receta, receta.encendida, receta.volumen > 0, p.identidad.mismaReceta(receta) else { return 0 }
    return max(0, p.validaHasta - cabezalFinal)
}
