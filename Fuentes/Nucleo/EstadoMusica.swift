import Foundation

// La música de fondo en el editor (tarea 9): lo que muestra la pestaña, cómo queda la receta tras cada acción, la espera
// tras un cambio de largo y lo que el editor tiene para armar la pista. Lógica pura: la App solo la obedece.

/// Lo que dice la pestaña de la música. `preparando` lleva el avance (0…1) del archivo, o nil mientras no lo hay (también
/// mientras se carga la actividad de la voz).
enum EstadoMusica: Equatable {
    case apagada, preparando(Double?), lista, fallo, videoCorto, estiloDesconocido

    /// Por debajo de esto (s de video final) no hay música: no se pide archivo y la pestaña lo dice (Review Focus 5).
    static let duracionMinima = 10.0

    /// El interruptor responde salvo con un video corto (para apagar un estilo desconocido hay que poder tocarlo).
    var interruptorActivo: Bool { self != .videoCorto }
    /// El estilo se puede elegir salvo con un video corto; con un estilo desconocido sí, y reemplaza al desconocido.
    var estiloActivo: Bool { self != .videoCorto }
    /// "Otra versión" y el volumen cambian la receta: no con un video corto (no suena nada) ni con un estilo desconocido
    /// (la receta de un Seer más nuevo se conserva sin tocar).
    var versionYVolumenActivos: Bool { self != .videoCorto && self != .estiloDesconocido }
    /// La nota es un aviso y no la frase de siempre: una falla o un estilo que este programa no conoce.
    var notaEsAviso: Bool { self == .fallo || self == .estiloDesconocido }
}

/// El estilo con que nace una receta nueva al encender el interruptor: el recordado si el catálogo lo conoce y, si no,
/// "lofi".
func estiloMusicaInicial(recordado: String?) -> String {
    recordado.flatMap(estiloMusica)?.id ?? "lofi"
}

/// El estilo que la pestaña muestra elegido: el de la receta, solo mientras la música está encendida. Con la música
/// apagada o sin receta no hay ninguno elegido: nada suena todavía, y elegir uno la enciende.
func estiloMusicaResaltado(_ receta: MusicaProyecto?) -> String? {
    guard let receta, receta.encendida else { return nil }
    return estiloMusica(receta.estilo)?.id
}

/// Con D < 10, `.videoCorto` manda sobre todo (también sin receta o apagada). Después: sin receta o apagada, `.apagada`;
/// un estilo que el catálogo no conoce (también "", el de una receta que no lo traía), `.estiloDesconocido`, nunca
/// `.preparando`; una falla, `.fallo`; preparando, `.preparando(avance)`; si no, `.lista`.
func estadoMusica(receta: MusicaProyecto?, duracionFinal: Double, preparando: Bool, avance: Double?, fallo: Bool) -> EstadoMusica {
    guard duracionFinal >= EstadoMusica.duracionMinima else { return .videoCorto }
    guard let receta, receta.encendida else { return .apagada }
    guard estiloMusica(receta.estilo) != nil else { return .estiloDesconocido }
    if fallo { return .fallo }
    return preparando ? .preparando(avance) : .lista
}

/// La espera de 0,5 s tras el último cambio de largo (diseño 3.4); como `Cadencia`, pero reinicia en cada aviso: pide
/// recién cuando el largo se quedó quieto `espera` segundos.
struct Rebote {
    let espera: Double
    private var ultimo: Double?

    init(espera: Double) { self.espera = espera }

    /// Un cambio de largo: la espera vuelve a empezar.
    mutating func aviso(ahora: Double) -> PasoCadencia {
        ultimo = ahora
        return .esperar(espera)
    }

    /// Venció una espera programada: nada si no hay un aviso pendiente; si el último aviso es más nuevo, esperar lo que
    /// falta; si no, pedir ahora.
    mutating func alVencer(ahora: Double) -> PasoCadencia {
        guard let u = ultimo else { return .nada }
        let falta = u + espera - ahora
        if falta > 1e-9 { return .esperar(falta) }
        ultimo = nil
        return .ahora
    }
}

/// Las acciones de la pestaña de la música (decisión 10).
enum AccionMusica: Equatable { case alternar, elegir(String), otraVersion, volumen(Double) }

/// Cómo queda la receta tras cada acción de la pestaña (decisión 10); la semilla nueva se inyecta. ModeloEditor solo llama
/// a esto.
/// - Encender sin receta: el estilo recordado (o "lofi" si no hay o no está en el catálogo), la versión del catálogo y
///   `semillaNueva`. Encender una apagada la conserva (vuelve la misma música); apagar conserva todo menos `encendida`.
/// - Elegir: ese estilo con su versión del catálogo, `semillaNueva` y encendida; reemplaza un estilo desconocido.
/// - "Otra versión": `semillaNueva` y encendida.
/// - Volumen: lo fija entre 0 y 2 (uno que no es un número no cambia nada) y enciende.
/// Elegir, "Otra versión" y el volumen sin receta la crean como al encender.
func recetaTrasAccion(_ r: MusicaProyecto?, _ a: AccionMusica, estiloRecordado: String?, semillaNueva: UInt32) -> MusicaProyecto? {
    func nueva() -> MusicaProyecto {
        let id = estiloMusicaInicial(recordado: estiloRecordado)
        return MusicaProyecto(estilo: id, version: estiloMusica(id)?.version ?? 1, semilla: semillaNueva)
    }
    switch a {
    case .alternar:
        guard var m = r else {
            var m = nueva()
            m.encendida = true
            return m
        }
        m.encendida.toggle()
        return m
    case .elegir(let id):
        var m = r ?? nueva()
        m.estilo = id
        m.version = estiloMusica(id)?.version ?? 1
        m.semilla = semillaNueva
        m.encendida = true
        return m
    case .otraVersion:
        var m = r ?? nueva()
        m.semilla = semillaNueva
        m.encendida = true
        return m
    case .volumen(let v):
        var m = r ?? nueva()
        if v.isFinite { m.volumen = min(max(v, 0), 2) }
        m.encendida = true
        return m
    }
}

/// Un archivo de música que llegó del preparador: su receta y largo, dónde está y, si es un adelanto, hasta qué segundo
/// del video final sirve (nil: el completo).
struct ArchivoRecibido: Equatable {
    var identidad: ArchivoMusica
    var url: URL
    var hasta: Double?
}

/// Lo que el editor tiene para armar la pista de la música (decisión 28): la actividad de la voz y el último archivo
/// recibido. La actividad es estable por grabación: la primera que se fija se queda, así la pista armada nunca cambia de
/// actividad (cambiarla rearmaría la composición fuera de `ReglaMusicaPrevia` y cortaría el audio).
struct MusicaRecibida {
    private(set) var actividad: ActividadVoz?
    var archivo: ArchivoRecibido?

    /// Solo la primera vez: después no cambia.
    mutating func fijarActividad(_ a: ActividadVoz) {
        if actividad == nil { actividad = a }
    }

    /// La pista para la receta y el largo de ahora: solo con archivo y actividad, de la misma receta (estilo, versión y
    /// semilla) y del mismo largo en cuadros; nil si falta algo.
    func pista(receta: MusicaProyecto?, duracionFinal: Double) -> PistaMusica? {
        guard let actividad, let archivo, let receta, archivo.identidad.mismaReceta(receta),
              archivo.identidad.cuadros == cuadrosMusica(duracionFinal) else { return nil }
        return PistaMusica(archivo: archivo.url, identidad: archivo.identidad,
                           validaHasta: max(0, archivo.hasta ?? archivo.identidad.segundos), actividad: actividad)
    }

    /// Hay pista y es la del completo: la música ya no se está preparando.
    func lista(receta: MusicaProyecto?, duracionFinal: Double) -> Bool {
        pista(receta: receta, duracionFinal: duracionFinal) != nil && archivo?.hasta == nil
    }
}

/// La pista en uso de la vista previa tras un cambio de largo (decisión 22). Bajo `EstadoMusica.duracionMinima` no hay
/// música: queda muda (`validaHasta` 0), como la pestaña y la exportación. Si el archivo ya es del largo de ahora, queda
/// como está (su cadencia es la del video). Si no, `pistaTrasEdicion` con el comienzo de la cadencia del largo del archivo
/// y el del largo nuevo, con la misma receta (`inicioCadencia` se inyecta: la App pasa el del motor).
func musicaTrasCambioDeLargo(_ m: PistaMusica, duracionFinal: Double,
                             inicioCadencia: (ArchivoMusica) -> Double) -> PistaMusica {
    guard duracionFinal >= EstadoMusica.duracionMinima else {
        var muda = m
        muda.validaHasta = 0
        return muda
    }
    var nuevo = m.identidad
    nuevo.cuadros = cuadrosMusica(duracionFinal)
    guard nuevo.cuadros != m.identidad.cuadros else { return m }
    return pistaTrasEdicion(m, inicioCadenciaViejo: inicioCadencia(m.identidad), inicioCadenciaNuevo: inicioCadencia(nuevo))
}

/// Qué hace la vista previa con un archivo que espera entrar.
enum PasoMusicaEsperando: Equatable { case entra, espera, descarta }

/// Decisión 23 con una condición más: el archivo que espera tiene que seguir siendo el disponible del modelo (un aviso ya
/// encolado no mete el del largo viejo tras una edición); si no, se descarta. Si lo es, entra según
/// `ReglaMusicaPrevia.entraYa` con la música válida delante de la pista en uso; si no, espera.
func pasoMusicaEsperando(_ nueva: PistaMusica, disponible: PistaMusica?, enUso: PistaMusica?, receta: MusicaProyecto?,
                         cabezalFinal: Double, reproduciendo: Bool, enBucle: Bool) -> PasoMusicaEsperando {
    guard nueva == disponible else { return .descarta }
    let delante = musicaValidaDelante(enUso, receta: receta, cabezalFinal: cabezalFinal)
    return ReglaMusicaPrevia.entraYa(reproduciendo: reproduciendo, enBucle: enBucle, validaDelante: delante) ? .entra : .espera
}
