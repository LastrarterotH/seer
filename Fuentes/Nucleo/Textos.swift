import Foundation

// Catálogo de textos que lee la persona (diseño, sección 6.11). Todo lo que se muestra sale de aquí;
// lo técnico (detalles del sistema) solo va al registro y a "Detalles".

// MARK: Faltas y avisos tipados

enum Pieza: Equatable { case camara, microfono, audioApps }

enum MotivoFalta: Equatable {
    case sinPermiso, noConectada, noSeAbrio, noSeGuardo, seCayo
    case appsCerradas([String])
    case noEstaEnLaGrabacion, noSeIncluyo
}

struct Falta: Equatable { var pieza: Pieza; var motivo: MotivoFalta }

enum Aviso: Equatable { case falta(Falta), tecnico(String) }

/// Por qué se detuvo sola la captura de pantalla. El texto de `.sistema` es el detalle para el registro.
enum CausaCaida: Equatable { case sistema(String), discoLleno }

/// "Sin audio de Chrome, Mail y Spotify".
private func listaDeNombres(_ nombres: [String]) -> String {
    switch nombres.count {
    case 0: return "apps"
    case 1: return nombres[0]
    default: return nombres.dropLast().joined(separator: ", ") + " y " + nombres[nombres.count - 1]
    }
}

func textoFalta(_ f: Falta) -> String {
    let sin: String
    switch f.pieza {
    case .camara: sin = L("Sin cámara")
    case .microfono: sin = L("Sin micrófono")
    case .audioApps: sin = L("Sin audio de apps")
    }
    switch f.motivo {
    case .sinPermiso:
        return L("\(sin): falta el permiso.")
    case .noConectada:
        return f.pieza == .camara ? L("\(sin): no estaba conectada.") : L("\(sin): no estaba conectado.")
    case .noSeAbrio:
        return f.pieza == .audioApps ? L("\(sin): no se pudo grabar.") : L("\(sin): no se pudo abrir.")
    case .noSeGuardo:
        return L("\(sin): no se pudo guardar.")
    case .seCayo:
        switch f.pieza {
        case .camara: return L("La cámara se desconectó a mitad.")
        case .microfono: return L("El micrófono se cortó a mitad.")
        case .audioApps: return L("El audio de apps se cortó a mitad.")
        }
    case .appsCerradas(let nombres):
        let uno = nombres.count <= 1
        return L("Sin audio de \(listaDeNombres(nombres)): \(uno ? L("estaba cerrada") : L("estaban cerradas")).")
    case .noEstaEnLaGrabacion:
        return f.pieza == .camara ? L("\(sin): esta grabación no la tiene.") : L("\(sin): esta grabación no lo tiene.")
    case .noSeIncluyo:
        return L("\(sin): no se pudo incluir.")
    }
}

/// Lo que va a `grabacion.log` y a la línea de comandos: las faltas en palabras y lo técnico tal cual.
func textoRegistro(_ a: Aviso) -> String {
    switch a {
    case .falta(let f): return textoFalta(f)
    case .tecnico(let t): return t
    }
}

func textoRegistro(_ c: CausaCaida) -> String {
    switch c {
    case .sistema(let detalle): return L("La captura de pantalla se detuvo: \(detalle)")
    case .discoLleno: return L("El disco se llenó.")
    }
}

// MARK: Avisos en vivo

enum AvisoEnVivo: Equatable {
    case microfonoMudo(segundos: Double, nombre: String, puedeCambiar: Bool)
    case camaraDesconectada
    case pocoEspacio
    case microfonoSinGuardar
}

enum AccionAviso: Equatable { case usarMicrofonoDelMac, parar, pararAhora, ignorar }

struct ContenidoAviso: Equatable { var titulo: String; var cuerpo: String; var acciones: [AccionAviso] }

/// Bajo 60 s, "20 s"; desde 60, minutos truncados: "1 min", "2 min".
func textoHace(_ segundos: Double) -> String {
    let s = Int(max(0, segundos))
    return s < 60 ? "\(s) s" : L("\(s / 60) min")
}

func contenido(_ a: AvisoEnVivo) -> ContenidoAviso {
    switch a {
    case .microfonoMudo(let segundos, let nombre, let puedeCambiar):
        let corto = nombreCorto(nombre)
        let articulo = corto.contains("AirPods") ? L("los") : L("el")
        return ContenidoAviso(
            titulo: L("Sin sonido del micrófono hace \(textoHace(segundos))"),
            cuerpo: L("La grabación sigue. Revisa \(articulo) \(corto) o elige otro."),
            acciones: puedeCambiar ? [.usarMicrofonoDelMac, .ignorar] : [.parar, .ignorar])
    case .camaraDesconectada:
        return ContenidoAviso(titulo: L("La cámara se desconectó"), cuerpo: L("La grabación sigue sin cámara."), acciones: [.ignorar])
    case .microfonoSinGuardar:
        return ContenidoAviso(titulo: L("El micrófono no se está guardando"), cuerpo: L("La grabación sigue sin micrófono."),
                              acciones: [.parar, .ignorar])
    case .pocoEspacio:
        return ContenidoAviso(titulo: L("Queda poco espacio"),
                              cuerpo: L("Al llegar a 1 GB libre, la grabación se detiene y se guarda."),
                              acciones: [.pararAhora, .ignorar])
    }
}

func etiqueta(_ a: AccionAviso) -> String {
    switch a {
    case .usarMicrofonoDelMac: return L("Usar el micrófono del Mac")
    case .parar: return L("Parar")
    case .pararAhora: return L("Parar ahora")
    case .ignorar: return L("Ignorar")
    }
}

// MARK: Primer uso

/// El bloque de bienvenida de `#primer-uso`. En el segundo paso el atajo va aparte, dibujado como tecla, después de `titulo`.
enum TextoPrimerUso {
    static let bienvenida = L("Graba tu pantalla en tres pasos.")
    static let pasos: [(titulo: String, detalle: String)] = [
        (L("Elige qué grabar"), L("Toda la pantalla, una ventana o una zona.")),
        (L("Graba con"), L("El mismo atajo la detiene.")),
        (L("Exporta desde Grabaciones"), L("Tus grabaciones quedan en la ventana Grabaciones, al pie del panel.")),
    ]
    static let pie = L("Cada permiso se pide cuando hace falta.")
    static let entendido = L("Entendido")
}

// MARK: Notas de fila, notificaciones y textos sueltos

enum NotaFila: Equatable { case zonaFuera, camaraAusente(String), sinPermiso, appCerrada, atajoOcupado(String) }

func texto(_ n: NotaFila) -> String {
    switch n {
    case .zonaFuera: return L("Esta zona ya no cabe en ninguna pantalla.")
    case .camaraAusente(let nombre): return L("\(nombre) no está conectada.")
    case .sinPermiso: return L("Sin permiso")
    case .appCerrada: return L("cerrada")      // el nombre de la app va aparte
    case .atajoOcupado(let atajo): return L("\(atajo) lo usa otra app.")
    }
}

enum Notificacion: Equatable { case videoListo(nombre: String, duracion: Double), rescatada(duracion: Double?) }

/// La acción de las notificaciones es siempre "Mostrar".
func contenido(_ n: Notificacion) -> (titulo: String, cuerpo: String) {
    switch n {
    case .videoListo(let nombre, let duracion):
        return (L("Video listo"), "\(nombre) · \(formatoDuracion(duracion))")
    case .rescatada(let duracion):
        let resto = duracion.map { " (\(formatoDuracion($0)))" } ?? ""
        return (L("Grabación rescatada"), L("Lo grabado quedó a salvo\(resto)."))
    }
}

/// "¿Enviar a la Papelera "Clase 1" (1,2 GB)?", con el nombre del proyecto (el del paquete).
func textoPapelera(_ g: Grabacion) -> String {
    L("¿Enviar a la Papelera \"\(g.nombre)\" (\(formatoBytes(g.bytes)))?")
}

/// Textos de Ajustes que se repiten o que leen las tecnologías de asistencia.
enum TextoAjustes {
    static let notaAtajo = L("Haz clic en el campo y presiona las teclas nuevas.")
    static let carpetaExportados = L("Carpeta de videos exportados")
    /// El valor que lee VoiceOver en un interruptor.
    static func interruptor(_ encendido: Bool) -> String { encendido ? L("Activado") : L("Desactivado") }
}

/// Guardar el proyecto con nombre y carpeta al terminar de grabar (decisión 5).
enum TextoGuardar {
    static let ajuste = L("Preguntar nombre y carpeta al terminar de grabar")
    /// La línea de la tarjeta "Grabación lista" cuando no se pudo mover a donde se eligió.
    static let noSeGuardoAhi = L("No pude guardarla ahí: queda en la carpeta de \(Marca.nombre).")
}

func textoCancelarCuenta(atajo: String) -> String { L("Esc o \(atajo) para cancelar") }

enum NoDisponible: Equatable { case grabando, exportandoEsta, otraExportacion, guardandose }

func texto(_ n: NoDisponible) -> String {
    switch n {
    case .grabando: return L("Disponible cuando pares de grabar")
    case .exportandoEsta: return L("Disponible cuando termine de exportarse")
    case .guardandose: return L("Disponible cuando termine de guardarse")
    case .otraExportacion: return L("Disponible cuando termine la exportación")
    }
}

/// El nombre de un micrófono o una cámara sin lo que sobra en el panel: " Microphone", " Mic" o " Camera" al final y
/// "Micrófono de ", "Cámara " y similares al comienzo. Si no queda nada, el nombre original.
func nombreCorto(_ nombre: String) -> String {
    var corto = nombre
    for final in [" Microphone", " Mic", " Camera"] where corto.count > final.count {
        if corto.range(of: final, options: [.caseInsensitive, .backwards, .anchored]) != nil {
            corto.removeLast(final.count)
            break
        }
    }
    for comienzo in ["Micrófono del ", "Micrófono de ", "Cámara del ", "Cámara de ", "Cámara "] {
        if let r = corto.range(of: comienzo, options: [.caseInsensitive, .anchored]) {
            corto.removeSubrange(r)
            break
        }
    }
    corto = corto.trimmingCharacters(in: .whitespaces)
    return corto.isEmpty ? nombre : corto
}
