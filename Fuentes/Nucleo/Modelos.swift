import Foundation
import CoreGraphics

// Formato de datos de la grabadora: eventos del mouse y proyecto de edición.
// Todo es Codable sintetizado para que el JSON sea legible y editable a mano.

struct RGBA: Codable, Equatable { var r, g, b, a: Double }   // 0…1

enum FormaCursor: String, Codable, Equatable { case flecha, mano, texto, otra }

struct MuestraMouse: Codable, Equatable {
    var t, x, y: Double          // t en s desde el primer cuadro; x, y en puntos
    var forma: FormaCursor
}

enum Boton: String, Codable, Equatable { case izquierdo, derecho }

struct Clic: Codable, Equatable {
    var t, x, y: Double
    var boton: Boton
    var baja: Bool
}

struct Desplazamiento: Codable, Equatable { var t, x, y, dx, dy: Double }   // dx, dy en puntos

enum ErrorModelos: LocalizedError, Equatable {
    case versionNueva(Int)
    var errorDescription: String? {
        switch self {
        case .versionNueva(let n):
            return L("Esta grabación es de una versión más nueva de \(Marca.nombre) (versión \(n)). Actualiza la app para abrirla.")
        }
    }
}

struct AjustesAudio: Codable, Equatable {
    var volumenMicrofono = 1.0, volumenApps = 1.0
    var silencioMicrofono = false, silencioApps = false
}

/// Un tramo del micrófono que quedó en su propio archivo porque se cambió de micrófono a mitad de la grabación.
struct SegmentoAudio: Codable, Equatable {
    var archivo: String      // "microfono-2.mov"
    var inicio: Double       // reloj del sistema, primer buffer del segmento
}

/// Un momento que la persona marcó mientras grababa. `id` va de 1 en 1 en orden de marca; `t` son segundos desde el
/// primer cuadro (en el diario, tiempo corrido del reloj del sistema).
struct Marcador: Codable, Equatable { var id: Int; var t: Double }

struct Eventos: Codable, Equatable {
    static let versionActual = 3
    var version = Eventos.versionActual
    var anchoPixeles, altoPixeles: Int
    var escala: Double
    var duracion: Double
    var pantallaInicio: Double
    var camaraInicio: Double?
    var appsInicio: Double?          // reloj del sistema, primer buffer de audio de apps
    var microfonoInicio: Double?     // reloj del sistema, primer buffer del micrófono
    var microfonoSegmentos: [SegmentoAudio]?   // los segmentos después del primero (el primero es microfono.mov)
    var fuente: String?              // "pantalla", "ventana: <app> - <título>", "zona"
    var desplazamientos: [Desplazamiento]?
    var muestras: [MuestraMouse]
    var clics: [Clic]
    /// Dónde se pegó lo grabado tras cada pausa, en segundos desde el primer cuadro (versión 3). Nil si no hubo pausas.
    var empalmes: [Double]? = nil
    /// Los marcadores puestos al grabar, en orden. Nil si no hubo.
    var marcadores: [Marcador]? = nil
    /// La forma de las esquinas de la ventana grabada (modo Ventana). Nil en pantalla, zona o ventana sin esquinas.
    var esquinaVentana: EsquinaVentana? = nil

    /// Tamaño de la pantalla en puntos (píxeles / escala). No se guarda en el JSON.
    var tamanoPuntos: CGSize {
        CGSize(width: Double(anchoPixeles) / escala, height: Double(altoPixeles) / escala)
    }
}

enum Fondo: Codable, Equatable {
    case color(RGBA)
    case degradado(RGBA, RGBA, angulo: Double)
    case imagen(ruta: String)
    case galeria(id: String)        // un fondo propio de Seer: "aurora:amanecer", "ondas:oceano", "noche:seer"

    /// La ruta de `.imagen`; nil en los demás.
    var rutaDeImagen: String? {
        if case .imagen(let ruta) = self { return ruta }
        return nil
    }
}

enum FormaCamara: String, Codable, Equatable { case circulo, redondeado, cuadrado }

enum Esquina: String, Codable, Equatable {
    case superiorIzquierda, superiorDerecha, inferiorIzquierda, inferiorDerecha
}

enum PosicionCamara: Codable, Equatable {
    case grande
    case esquina(Esquina)
    case oculta
}

struct EstiloCursor: Codable, Equatable {
    var nombre: String                 // la familia: "clasico", "tecnomante"...; "mac" se lee como "clasico"
    var tamano, suavizado: Double
    var ocultarQuieto, pulsoClic: Bool
    var variante = ""                  // vacía o desconocida: la primera de su familia
    var siemprePuntero = false
    var volverAlInicio = false
    var oculto = false
    var onda = false                   // con pulsoClic: Onda en vez de Anillo
}

struct EstiloCamara: Codable, Equatable {
    var forma: FormaCamara
    var tamano, borde: Double
    var espejo: Bool
    var colorBorde = EstiloCamara.colorBordeDeHoy   // el aro de hoy
    var sombra = 0.0                                // 0…1
    static let colorBordeDeHoy = RGBA(r: 1, g: 1, b: 1, a: 0.9)
}

/// La forma del cuadro del video: 16:9 de siempre, la de la grabación (sin franjas de fondo a los lados), o una de redes:
/// 9:16 (vertical, para Reels, TikTok y Shorts) y 4:5 (el feed de Instagram). Las de redes recortan la grabación a la forma
/// del cuadro y el recorte sigue al mouse (Redes.swift).
enum ProporcionCuadro: String, Codable, Equatable { case dieciseisNovenos, grabacion, nueveDieciseis, cuatroQuintos }

struct Estilo: Codable, Equatable {
    var fondo: Fondo
    var margen, radioEsquinas, sombraRadio, sombraOpacidad: Double
    var cursor: EstiloCursor
    var camara: EstiloCamara
    var zoomAutomatico: Bool
    var desenfoque = 0.0                            // 0…1; el motor lo usa solo con galería e imagen
    var proporcion = ProporcionCuadro.dieciseisNovenos    // el cuadro del video: 16:9, el de la grabación o uno de redes
    /// En 9:16 con cámara: la pantalla arriba y la cámara abajo, a lo ancho (`camaraAbajoAplica`).
    var camaraAbajo = false
    /// Cómo se ven los subtítulos (Subtitulos.swift).
    var subtitulos = EstiloSubtitulos()

    /// La sombra de la pantalla en un porcentaje (0…100): opacidad v/100 y radio 12 + 0,36·v.
    var sombraPorcentaje: Double {
        get { sombraOpacidad * 100 }
        set { sombraOpacidad = newValue / 100; sombraRadio = 12 + 0.36 * newValue }
    }

    static let porDefecto = Estilo(
        fondo: .degradado(RGBA(r: 0x2B/255.0, g: 0x1E/255.0, b: 0x6B/255.0, a: 1),
                          RGBA(r: 0x0E/255.0, g: 0x7C/255.0, b: 0x86/255.0, a: 1), angulo: 135),
        margen: 0.08, radioEsquinas: 12, sombraRadio: 28, sombraOpacidad: 0.45,
        cursor: EstiloCursor(nombre: "clasico", tamano: 1.5, suavizado: 0.3, ocultarQuieto: false, pulsoClic: true),
        camara: EstiloCamara(forma: .circulo, tamano: 0.22, borde: 4, espejo: true),
        zoomAutomatico: true)
}

// Decodificación tolerante en extensiones (como BloqueZoom): lo que falta toma el valor de hoy
// y los structs conservan su init por miembros. La codificación sigue sintetizada.
extension EstiloCursor {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Estilo.porDefecto.cursor
        let familia = try c.decodeIfPresent(String.self, forKey: .nombre) ?? d.nombre
        nombre = familia == "mac" ? "clasico" : familia
        tamano = try c.decodeIfPresent(Double.self, forKey: .tamano) ?? d.tamano
        suavizado = try c.decodeIfPresent(Double.self, forKey: .suavizado) ?? d.suavizado
        ocultarQuieto = try c.decodeIfPresent(Bool.self, forKey: .ocultarQuieto) ?? d.ocultarQuieto
        pulsoClic = try c.decodeIfPresent(Bool.self, forKey: .pulsoClic) ?? d.pulsoClic
        variante = try c.decodeIfPresent(String.self, forKey: .variante) ?? d.variante
        siemprePuntero = try c.decodeIfPresent(Bool.self, forKey: .siemprePuntero) ?? d.siemprePuntero
        volverAlInicio = try c.decodeIfPresent(Bool.self, forKey: .volverAlInicio) ?? d.volverAlInicio
        oculto = try c.decodeIfPresent(Bool.self, forKey: .oculto) ?? d.oculto
        onda = try c.decodeIfPresent(Bool.self, forKey: .onda) ?? d.onda
    }
}

extension EstiloCamara {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Estilo.porDefecto.camara
        forma = try c.decodeIfPresent(FormaCamara.self, forKey: .forma) ?? d.forma
        tamano = try c.decodeIfPresent(Double.self, forKey: .tamano) ?? d.tamano
        borde = try c.decodeIfPresent(Double.self, forKey: .borde) ?? d.borde
        espejo = try c.decodeIfPresent(Bool.self, forKey: .espejo) ?? d.espejo
        colorBorde = try c.decodeIfPresent(RGBA.self, forKey: .colorBorde) ?? d.colorBorde
        sombra = try c.decodeIfPresent(Double.self, forKey: .sombra) ?? d.sombra
    }
}

extension Estilo {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Estilo.porDefecto
        fondo = try c.decodeIfPresent(Fondo.self, forKey: .fondo) ?? d.fondo
        margen = try c.decodeIfPresent(Double.self, forKey: .margen) ?? d.margen
        radioEsquinas = try c.decodeIfPresent(Double.self, forKey: .radioEsquinas) ?? d.radioEsquinas
        sombraRadio = try c.decodeIfPresent(Double.self, forKey: .sombraRadio) ?? d.sombraRadio
        sombraOpacidad = try c.decodeIfPresent(Double.self, forKey: .sombraOpacidad) ?? d.sombraOpacidad
        cursor = try c.decodeIfPresent(EstiloCursor.self, forKey: .cursor) ?? d.cursor
        camara = try c.decodeIfPresent(EstiloCamara.self, forKey: .camara) ?? d.camara
        zoomAutomatico = try c.decodeIfPresent(Bool.self, forKey: .zoomAutomatico) ?? d.zoomAutomatico
        desenfoque = try c.decodeIfPresent(Double.self, forKey: .desenfoque) ?? d.desenfoque
        proporcion = (try? c.decodeIfPresent(ProporcionCuadro.self, forKey: .proporcion)) ?? d.proporcion
        camaraAbajo = (try? c.decodeIfPresent(Bool.self, forKey: .camaraAbajo)) ?? d.camaraAbajo
        subtitulos = (try? c.decodeIfPresent(EstiloSubtitulos.self, forKey: .subtitulos)) ?? d.subtitulos
    }
}

enum ModoZoom: Codable, Equatable {
    case sigueMouse
    case fijo(centro: CGPoint)   // centro normalizado 0…1
}

enum OrigenZoom: String, Codable, Equatable { case automatico, tocado }

struct BloqueZoom: Codable, Equatable {
    var inicio, fin, nivel: Double
    var modo: ModoZoom
    var origen = OrigenZoom.tocado
    var transicion = BloqueZoom.transicionPorDefecto        // s del video final
    /// Desactivado (1.5): sigue en la barra, en gris, pero no se aplica ni en la vista previa ni al exportar.
    var activo = true
    static let transicionPorDefecto = 0.8
}

// En una extensión: así el struct conserva su init por miembros.
extension BloqueZoom {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        inicio = try c.decode(Double.self, forKey: .inicio)
        fin = try c.decode(Double.self, forKey: .fin)
        nivel = try c.decode(Double.self, forKey: .nivel)
        modo = try c.decode(ModoZoom.self, forKey: .modo)
        origen = try c.decodeIfPresent(OrigenZoom.self, forKey: .origen) ?? .tocado
        transicion = try c.decodeIfPresent(Double.self, forKey: .transicion) ?? BloqueZoom.transicionPorDefecto
        activo = try c.decodeIfPresent(Bool.self, forKey: .activo) ?? true
    }

    enum CodingKeys: String, CodingKey { case inicio, fin, nivel, modo, origen, transicion, activo }

    /// `activo` se escribe solo cuando es falso: un proyecto sin zooms desactivados queda igual que antes.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(inicio, forKey: .inicio)
        try c.encode(fin, forKey: .fin)
        try c.encode(nivel, forKey: .nivel)
        try c.encode(modo, forKey: .modo)
        try c.encode(origen, forKey: .origen)
        try c.encode(transicion, forKey: .transicion)
        if !activo { try c.encode(false, forKey: .activo) }
    }
}

struct BloqueCamara: Codable, Equatable {
    var inicio, fin: Double
    var posicion: PosicionCamara
    var transicion = BloqueCamara.transicionPorDefecto      // s del video final
    static let transicionPorDefecto = 0.5
}

extension BloqueCamara {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        inicio = try c.decode(Double.self, forKey: .inicio)
        fin = try c.decode(Double.self, forKey: .fin)
        posicion = try c.decode(PosicionCamara.self, forKey: .posicion)
        transicion = try c.decodeIfPresent(Double.self, forKey: .transicion) ?? BloqueCamara.transicionPorDefecto
    }
}

enum Codec: String, Codable, Equatable { case h264, hevc }

/// El tamaño del cuadro del video. 16:9 es `salida` tal cual; "Como la grabación" mantiene el alto y toma el ancho de la
/// proporción de lo grabado, al par más cercano (los códecs piden medidas pares) y de 2 como mínimo. Las de redes toman el
/// lado corto de `salida` como ancho y sacan el alto de su proporción: 1920 × 1080 da 1080 × 1920 en 9:16 y 1080 × 1350 en
/// 4:5 (y la escena de la vista previa, que ya viene con esa forma, se queda como está).
func lienzoSalida(_ s: Salida, proporcion: ProporcionCuadro, grabacion: CGSize) -> CGSize {
    switch proporcion {
    case .dieciseisNovenos:
        return CGSize(width: Double(s.ancho), height: Double(s.alto))
    case .nueveDieciseis, .cuatroQuintos:
        // Hasta 1440 de ancho, lo más que ofrece la hoja: una salida "Original" guardada de antes (por ejemplo 3228 × 1816)
        // daría un video de medidas que el codificador puede rechazar.
        let corto = max(2, (Double(min(s.ancho, s.alto, 1440)) / 2).rounded(.down) * 2)
        let alto = max(2, (corto * proporcion.altoPorAncho / 2).rounded() * 2)
        return CGSize(width: corto, height: alto)
    case .grabacion:
        guard grabacion.width.isFinite, grabacion.height.isFinite, grabacion.width > 0, grabacion.height > 0 else {
            return CGSize(width: Double(s.ancho), height: Double(s.alto))
        }
        let ancho = Double(s.alto) * Double(grabacion.width) / Double(grabacion.height)
        let par = max(2, (ancho / 2).rounded() * 2)
        return CGSize(width: par, height: Double(s.alto))
    }
}

/// `s` con las medidas reales del cuadro (el ancho y el alto de `lienzoSalida`): lo que se codifica y lo que pesa.
func salidaReal(_ s: Salida, proporcion: ProporcionCuadro, grabacion: CGSize) -> Salida {
    let l = lienzoSalida(s, proporcion: proporcion, grabacion: grabacion)
    var r = s
    r.ancho = Int(l.width)
    r.alto = Int(l.height)
    return r
}

/// Con "Como la grabación" y margen 0 la grabación llega al borde: sin esquinas redondeadas ni sombra, aunque el estilo guarde otros valores.
/// Solo vale cuando la grabación llega a los cuatro bordes ("Como la grabación" y margen 0): en 16:9 con margen 0 quedan
/// franjas de fondo a los lados y las esquinas y la sombra del estilo se siguen viendo, como en los proyectos viejos.
/// En las proporciones de redes la grabación siempre llena el cuadro.
func grabacionLlegaAlBorde(_ e: Estilo) -> Bool { e.proporcion.recortaLaGrabacion || (e.proporcion == .grabacion && e.margen <= 0) }
func radioEsquinasEfectivo(_ e: Estilo) -> Double { grabacionLlegaAlBorde(e) ? 0 : e.radioEsquinas }
func sombraOpacidadEfectiva(_ e: Estilo) -> Double { grabacionLlegaAlBorde(e) ? 0 : e.sombraOpacidad }

struct Salida: Codable, Equatable {
    var ancho = 1920
    var alto = 1080
    var fps = 60
    var codec = Codec.h264
}

enum SonidoPedazo: String, Codable, Equatable { case automatico, acelerado, silencio }

struct Pedazo: Codable, Equatable {
    var inicio, fin: Double                 // segundos de la grabación, [inicio, fin)
    var cortado = false
    var velocidad = 1.0
    var sonido = SonidoPedazo.automatico
    static let velocidadMinima = 0.5, velocidadMaxima = 20.0
    static let limiteSonidoAcelerado = 4.0  // automático: suena hasta ×4, en silencio por encima

    /// `.acelerado` siempre suena; `.automatico` suena hasta el límite; `.silencio` nunca.
    var suena: Bool {
        switch sonido {
        case .acelerado: return true
        case .automatico: return velocidad <= Pedazo.limiteSonidoAcelerado
        case .silencio: return false
        }
    }
}

struct TramoAudio: Codable, Equatable {
    var inicio, fin: Double; var volumen: Double   // 0 a 2 (200 %)
    /// Lo que tarda el sonido en llegar al volumen del tramo y en volver, por fuera del tramo y en segundos del video final.
    /// Solo los tramos de Música los llevan; nil es el de siempre (`fundidos(de:)`).
    var entrada: Double? = nil, salida: Double? = nil
}
struct GananciaVoz: Codable, Equatable { var inicio, fin: Double; var ganancia: Double } // factor lineal

/// La receta de la música de fondo: con ella y el catálogo se vuelve a generar la misma música. Un estilo que el
/// catálogo no conoce se conserva sin tocar (decisión 9). Lee campo por campo: lo que falta o no se entiende toma su
/// valor por defecto y no arrastra a los demás.
struct MusicaProyecto: Codable, Equatable {
    var encendida = false
    var estilo: String                   // id del catálogo; uno desconocido se conserva sin tocar
    var version = 1
    var semilla: UInt32 = 0
    var volumen = 1.0                    // 1 = 100 %, de 0 a 2
    /// Los tramos de volumen de la pista de Música, en segundos de la grabación como los de Voz y Apps: siguen al video
    /// si se corta o se acelera lo de antes. No son de la receta: cambiarlos no vuelve a generar la música.
    var tramos: [TramoAudio] = []
    /// Lo que tarda la música en aparecer al comienzo del video final y en apagarse al final, en segundos (0: sin fundido).
    var entrada = 0.0, salida = 0.0

    /// El fundido de un tramo de Música que no trae el suyo, y entre qué valores se mueve.
    static let fundidoTramo = 1.0, fundidoTramoMinimo = 0.1, fundidoTramoMaximo = 10.0
    /// Lo más que duran la entrada y la salida de toda la música.
    static let fundidoPuntaMaximo = 15.0

    init(estilo: String, version: Int, semilla: UInt32) {
        self.estilo = estilo
        self.version = version
        self.semilla = semilla
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        encendida = (try? c.decodeIfPresent(Bool.self, forKey: .encendida)) ?? false
        estilo = (try? c.decodeIfPresent(String.self, forKey: .estilo)) ?? ""
        version = (try? c.decodeIfPresent(Int.self, forKey: .version)) ?? 1
        semilla = (try? c.decodeIfPresent(UInt32.self, forKey: .semilla)) ?? 0
        volumen = (try? c.decodeIfPresent(Double.self, forKey: .volumen)) ?? 1.0
        tramos = (try? c.decodeIfPresent([TramoAudio].self, forKey: .tramos)) ?? []
        entrada = (try? c.decodeIfPresent(Double.self, forKey: .entrada)) ?? 0
        salida = (try? c.decodeIfPresent(Double.self, forKey: .salida)) ?? 0
    }
}

struct AudioProyecto: Codable, Equatable {
    var general = AjustesAudio()
    var voz: [TramoAudio] = [], apps: [TramoAudio] = []
    var limpiarVoz = false, limpiarVozCuanto = 0.7
    var emparejarVolumen = false
    var gananciasVoz: [GananciaVoz] = []
    var musica: MusicaProyecto? = nil
}

struct Proyecto: Codable, Equatable {
    /// La más nueva que esta app lee. Al guardar se escribe 2, o 3 si el proyecto usa algo que la 1.4 perdería sin avisar
    /// (`necesitaVersion3`): así la 1.4 se niega a abrirlo en vez de borrar las tapas o volverlo a 16:9 al guardar.
    static let versionActual = 3
    static let versionBase = 2
    var version = Proyecto.versionBase
    var estilo: Estilo
    var contenido: [Pedazo] = []            // vacío = toda la grabación a ×1 (lo normaliza quien lo usa)
    var zooms: [BloqueZoom]
    var zoomAutomatico = true
    var nivelZoom = 2.0
    var camara: [BloqueCamara]
    var salida: Salida
    var audio = AudioProyecto()
    /// El último video exportado de este proyecto: su ruta absoluta.
    var ultimoVideo: String? = nil
    /// La huella de ese video que escribía la 1.1 (tamaño, fecha de modificación e identidad del paquete): con ella, al
    /// reexportar, la 1.1 mandaba ese archivo a la Papelera. Se lee para que un proyecto.json de la 1.1 abra igual, pero la
    /// 1.2 no la usa y nunca la escribe (`guardar`): si alguien vuelve a la 1.1, un video elegido por la persona en el panel
    /// de Exportar no se toma por el anterior del proyecto.
    var ultimoVideoBytes: Int64? = nil
    var ultimoVideoFecha: Double? = nil
    var ultimoVideoPaquete: String? = nil
    /// Los `id` de los marcadores que la persona borró en el editor. Los marcadores mismos viven en `Eventos`, que no se toca.
    var marcadoresBorrados: [Int]? = nil
    /// Las tapas (Tapar.swift): zonas que no deben verse. Se leen y se escriben con `bloquesTapar`; sin tapas, la clave no va.
    var tapar: [BloqueTapar]? = nil
    /// Los subtítulos (Subtitulos.swift), en segundos de la grabación; sin subtítulos, la clave no va. Se leen con
    /// `bloquesSubtitulos`. `subtitulosEnVideo` (nil = sí) los dibuja en el video y en la vista previa; `subtitulosEnArchivo`
    /// (nil = no) escribe además un .srt junto al video al exportar.
    var subtitulos: [Subtitulo]? = nil
    var subtitulosEnVideo: Bool? = nil
    var subtitulosEnArchivo: Bool? = nil

    /// Lee v1 (y la migra) o v2; rechaza una versión mayor con `ErrorModelos.versionNueva`. Normaliza el contenido.
    static func cargar(_ url: URL, eventos: Eventos) throws -> Proyecto {
        let datos = try Data(contentsOf: url)
        struct Version: Decodable { var version: Int? }
        let version = try JSONDecoder().decode(Version.self, from: datos).version ?? 1
        if version > versionActual { throw ErrorModelos.versionNueva(version) }
        var p: Proyecto
        if version < 2 {
            p = try JSONDecoder().decode(ProyectoV1.self, from: datos).migrada(eventos: eventos)
        } else {
            p = try JSONDecoder().decode(Proyecto.self, from: datos)
        }
        p.contenido = normalizarContenido(p.contenido, duracion: eventos.duracion)
        return p
    }

    /// Solo se lee con `cargar(_:eventos:)`: la versión genérica no migra.
    @available(*, unavailable, message: "Usa cargar(_:eventos:)")
    static func cargar(_ url: URL) throws -> Proyecto { fatalError() }
}

/// Ordena; descarta los de largo <= 0 o fuera de [0, duracion); rellena huecos alargando el anterior;
/// el primero empieza en 0 y el último termina en `duracion`; limita la velocidad.
/// Si se solapan, el siguiente empieza donde termina el anterior. Vacío: [0, duracion).
func normalizarContenido(_ c: [Pedazo], duracion: Double) -> [Pedazo] {
    var resultado: [Pedazo] = []
    for var p in c.sorted(by: { $0.inicio < $1.inicio }) {
        p.inicio = max(p.inicio, resultado.last?.fin ?? 0)
        p.fin = min(p.fin, duracion)
        guard p.fin - p.inicio > 0 else { continue }
        p.velocidad = min(max(p.velocidad, Pedazo.velocidadMinima), Pedazo.velocidadMaxima)
        if let ultimo = resultado.last, p.inicio > ultimo.fin { resultado[resultado.count - 1].fin = p.inicio }
        resultado.append(p)
    }
    guard !resultado.isEmpty else { return [Pedazo(inicio: 0, fin: duracion)] }
    resultado[0].inicio = 0
    resultado[resultado.count - 1].fin = duracion
    return resultado
}

// Guardado y carga en JSON legible, con claves ordenadas.
protocol GuardableEnJSON: Codable {}
extension GuardableEnJSON {
    static func cargar(_ url: URL) throws -> Self {
        try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
    }

    func guardar(_ url: URL) throws { try escribirJSON(url) }

    func escribirJSON(_ url: URL) throws {
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.prettyPrinted, .sortedKeys]
        try codificador.encode(self).write(to: url, options: .atomic)
    }
}
extension Eventos: GuardableEnJSON {
    /// Carga y rechaza archivos de una versión más nueva que la que esta app entiende.
    static func cargar(_ url: URL) throws -> Eventos {
        let e = try JSONDecoder().decode(Eventos.self, from: Data(contentsOf: url))
        if e.version > versionActual { throw ErrorModelos.versionNueva(e.version) }
        return e
    }
}
extension Proyecto: GuardableEnJSON {    // la carga es `cargar(_:eventos:)`
    /// Escribe siempre sin la huella del último video: la 1.2 nunca la deja en disco (ver `ultimoVideoBytes`).
    func guardar(_ url: URL) throws {
        var p = self
        p.olvidarHuellaDelVideo()
        p.version = p.necesitaVersion3 ? 3 : Proyecto.versionBase
        try p.escribirJSON(url)
    }

    /// Usa algo que la 1.4 no conoce y que, al abrirlo y guardarlo allá, se perdería: tapas, subtítulos, un formato vertical
    /// (la 1.4 lo leería como 16:9), la cámara abajo o un zoom desactivado (volvería a aplicarse).
    var necesitaVersion3: Bool {
        !bloquesTapar.isEmpty || !bloquesSubtitulos.isEmpty
            || estilo.proporcion == .nueveDieciseis || estilo.proporcion == .cuatroQuintos
            || estilo.camaraAbajo || zooms.contains { !$0.activo }
    }

    mutating func olvidarHuellaDelVideo() {
        ultimoVideoBytes = nil
        ultimoVideoFecha = nil
        ultimoVideoPaquete = nil
    }
}
