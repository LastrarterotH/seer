import Foundation
import CoreGraphics

enum TipoFuente: String, Codable { case pantalla, ventana, zona }
enum AudioApps: Codable, Equatable { case ninguno, sistema, apps([String]) }    // bundle ids
enum Dispositivo: Codable, Equatable { case ninguno, predeterminado, id(String) }

struct Atajo: Codable, Equatable {
    var tecla: UInt32; var modificadores: UInt32; var texto: String          // códigos Carbon (cmd 256, shift 512, option 2048, control 4096)
    static let opciones: [Atajo] = [
        Atajo(tecla: 19, modificadores: 768, texto: "⌘⇧2"),
        Atajo(tecla: 15, modificadores: 2304, texto: "⌥⌘R"),
        Atajo(tecla: 15, modificadores: 4352, texto: "⌃⌘R"),
    ]
    static let porDefecto = opciones[0]
    static let porDefectoPausa = Atajo(tecla: 35, modificadores: 2304, texto: "⌥⌘P")
    static let porDefectoMarcador = Atajo(tecla: 46, modificadores: 2304, texto: "⌥⌘M")

    /// Lo que dice Ajustes cuando se presiona un atajo con una sola modificadora.
    static let avisoDosTeclas = L("Usa dos teclas, como ⌘⇧2.")

    /// Códigos Carbon (⌘ 256, ⇧ 512, ⌥ 2048, ⌃ 4096). Vale con al menos dos de ⌘, ⌥, ⌃ y ⇧ y una tecla con carácter:
    /// así ⌘W, ⌘Q o ⌘C nunca quedan como atajo global. Con una sola modificadora (y tecla) da `.unaSola`; sin tecla
    /// o sin ninguna modificadora, `.invalido`.
    /// Texto: modificadores en el orden de macOS (⌃⌥⇧⌘) y la tecla en mayúscula.
    static func evaluar(tecla: UInt32, caracter: String, comando: Bool, opcion: Bool, control: Bool, mayusculas: Bool) -> ResultadoAtajo {
        guard !caracter.isEmpty else { return .invalido }
        let cuantas = [comando, opcion, control, mayusculas].filter { $0 }.count
        if cuantas == 0 { return .invalido }
        if cuantas == 1 { return .unaSola }
        var codigos: UInt32 = 0
        var texto = ""
        if control { codigos |= 4096; texto += "⌃" }
        if opcion { codigos |= 2048; texto += "⌥" }
        if mayusculas { codigos |= 512; texto += "⇧" }
        if comando { codigos |= 256; texto += "⌘" }
        return .valido(Atajo(tecla: tecla, modificadores: codigos, texto: texto + caracter.uppercased()))
    }

    /// El atajo si vale (`evaluar`), o nil.
    static func desde(tecla: UInt32, caracter: String, comando: Bool, opcion: Bool, control: Bool, mayusculas: Bool) -> Atajo? {
        if case .valido(let a) = evaluar(tecla: tecla, caracter: caracter, comando: comando, opcion: opcion, control: control, mayusculas: mayusculas) { return a }
        return nil
    }
}

enum ResultadoAtajo: Equatable {
    case valido(Atajo)
    case unaSola          // una sola modificadora: la interfaz avisa "Usa dos teclas, como ⌘⇧2."
    case invalido
}

struct Preferencias: Codable, Equatable {
    var fuente = TipoFuente.pantalla
    var zona: CGRect? = nil                       // global de macOS (origen abajo a la izquierda), puntos
    var audio = AudioApps.ninguno
    var microfono = Dispositivo.ninguno
    var camara = Dispositivo.ninguno
    var camaraEspejo = true
    var fps = 60                                  // 60 o 30
    var atajo = Atajo.porDefecto
    var atajoPausa = Atajo.porDefectoPausa
    var atajoMarcador = Atajo.porDefectoMarcador
    var cuentaRegresiva = 3                       // segundos: 0, 3 o 5
    var carpeta: String? = nil                    // ruta elegida en Ajustes; nil = "Seer" dentro de Películas
    var carpetaExportados: String? = nil          // ruta elegida en Ajustes para los videos; nil = "Videos exportados" en la carpeta de Seer
    var carpetaUltimaExportacion: String? = nil   // la carpeta elegida en el último panel de Exportar; ahí abre el siguiente
    var ocultarIconosEscritorio = true            // la pantalla y la zona se graban sin los íconos del escritorio
    var primerUsoVisto = false
    var estiloMusica: String? = nil               // el último estilo de música elegido (id del catálogo)
    var preguntarAlGuardar = true                 // al terminar de grabar, el panel pide nombre y carpeta del proyecto
    var carpetaUltimoProyecto: String? = nil      // la carpeta elegida en el último panel de guardar; ahí abre el siguiente
    var buscarVersiones = true                    // una vez al día pregunta a GitHub por la última versión (Versiones.swift)
    var ultimaBusquedaVersion: Date? = nil        // la última respuesta de GitHub
    var versionPublicada: String? = nil           // lo que respondió: el número y la página de la última versión
    var paginaVersionPublicada: String? = nil

    static let clave = "preferencias"

    init() {}

    /// Lee campo por campo: lo que falta o no se entiende toma su valor por defecto y no arrastra a los demás.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        fuente = (try? c.decodeIfPresent(TipoFuente.self, forKey: .fuente)) ?? fuente
        zona = (try? c.decodeIfPresent(CGRect.self, forKey: .zona)) ?? zona
        audio = (try? c.decodeIfPresent(AudioApps.self, forKey: .audio)) ?? audio
        microfono = (try? c.decodeIfPresent(Dispositivo.self, forKey: .microfono)) ?? microfono
        camara = (try? c.decodeIfPresent(Dispositivo.self, forKey: .camara)) ?? camara
        camaraEspejo = (try? c.decodeIfPresent(Bool.self, forKey: .camaraEspejo)) ?? camaraEspejo
        fps = (try? c.decodeIfPresent(Int.self, forKey: .fps)) ?? fps
        atajo = (try? c.decodeIfPresent(Atajo.self, forKey: .atajo)) ?? atajo
        atajoPausa = (try? c.decodeIfPresent(Atajo.self, forKey: .atajoPausa)) ?? atajoPausa
        atajoMarcador = (try? c.decodeIfPresent(Atajo.self, forKey: .atajoMarcador)) ?? atajoMarcador
        cuentaRegresiva = (try? c.decodeIfPresent(Int.self, forKey: .cuentaRegresiva)) ?? cuentaRegresiva
        carpeta = (try? c.decodeIfPresent(String.self, forKey: .carpeta)) ?? carpeta
        carpetaExportados = (try? c.decodeIfPresent(String.self, forKey: .carpetaExportados)) ?? carpetaExportados
        carpetaUltimaExportacion = (try? c.decodeIfPresent(String.self, forKey: .carpetaUltimaExportacion)) ?? carpetaUltimaExportacion
        ocultarIconosEscritorio = (try? c.decodeIfPresent(Bool.self, forKey: .ocultarIconosEscritorio)) ?? ocultarIconosEscritorio
        primerUsoVisto = (try? c.decodeIfPresent(Bool.self, forKey: .primerUsoVisto)) ?? primerUsoVisto
        estiloMusica = (try? c.decodeIfPresent(String.self, forKey: .estiloMusica)) ?? estiloMusica
        preguntarAlGuardar = (try? c.decodeIfPresent(Bool.self, forKey: .preguntarAlGuardar)) ?? preguntarAlGuardar
        carpetaUltimoProyecto = (try? c.decodeIfPresent(String.self, forKey: .carpetaUltimoProyecto)) ?? carpetaUltimoProyecto
        buscarVersiones = (try? c.decodeIfPresent(Bool.self, forKey: .buscarVersiones)) ?? buscarVersiones
        ultimaBusquedaVersion = (try? c.decodeIfPresent(Date.self, forKey: .ultimaBusquedaVersion)) ?? ultimaBusquedaVersion
        versionPublicada = (try? c.decodeIfPresent(String.self, forKey: .versionPublicada)) ?? versionPublicada
        paginaVersionPublicada = (try? c.decodeIfPresent(String.self, forKey: .paginaVersionPublicada)) ?? paginaVersionPublicada
    }

    /// La versión más nueva que la que corre, si la búsqueda está encendida y GitHub la informó.
    func versionNueva(actual: String) -> VersionPublicada? {
        guard buscarVersiones, let n = versionPublicada, let p = paginaVersionPublicada, let url = URL(string: p),
              esMasNueva(n, que: actual) else { return nil }
        return VersionPublicada(numero: n, pagina: url)
    }

    static func cargar(de d: UserDefaults) -> Preferencias {
        guard let datos = d.data(forKey: clave),
              let p = try? JSONDecoder().decode(Preferencias.self, from: datos) else { return Preferencias() }
        return p
    }

    func guardar(en d: UserDefaults) {
        if let datos = try? JSONEncoder().encode(self) { d.set(datos, forKey: Preferencias.clave) }
    }
}

// Las carpetas de Ajustes mandan sobre la última elegida en un panel: si no, después de la primera vez el panel abriría
// siempre en la última y cambiar la carpeta en Ajustes no se notaría.
extension Preferencias {
    /// Ajustes cambia la carpeta de grabaciones: el próximo panel del final de la grabación abre en ella.
    mutating func cambiarCarpetaGrabaciones(a ruta: String) {
        carpeta = ruta
        carpetaUltimoProyecto = nil
    }

    /// Ajustes cambia la carpeta de los videos exportados: el próximo panel de Exportar abre en ella.
    mutating func cambiarCarpetaExportados(a ruta: String) {
        carpetaExportados = ruta
        carpetaUltimaExportacion = nil
    }

    /// La carpeta elegida en el panel del final de la grabación. Si es la de Seer (`raiz`) queda nil: así el panel sigue
    /// a la carpeta de grabaciones aunque después cambie.
    mutating func anotarCarpetaProyecto(_ elegida: URL, raiz: URL) {
        carpetaUltimoProyecto = mismaCarpeta(elegida, raiz) ? nil : elegida.path
    }

    /// La carpeta elegida en el panel de Exportar. Si es la de Ajustes o "Videos exportados" (`porDefecto`) queda nil,
    /// por la misma razón.
    mutating func anotarCarpetaExportacion(_ elegida: URL, porDefecto: URL) {
        carpetaUltimaExportacion = mismaCarpeta(elegida, porDefecto) ? nil : elegida.path
    }
}

/// Dos carpetas son la misma si su ruta normalizada coincide (sin "/" final, "." ni ".."), si coincide con los enlaces
/// resueltos o si son el mismo archivo en disco (otra forma de escribirla).
func mismaCarpeta(_ a: URL, _ b: URL) -> Bool {
    func resuelta(_ u: URL) -> String { u.standardizedFileURL.resolvingSymlinksInPath().path }
    return a.standardizedFileURL.path == b.standardizedFileURL.path || resuelta(a) == resuelta(b) || mismoArchivo(a, b)
}
