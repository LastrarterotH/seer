import Foundation

// Textos y formatos de tiempo del editor. Todo en español latino neutro, con coma decimal.

private let tiempoMaximo = 359_999.0     // 99:59:59: más allá no hay grabación que mostrar

/// Centésimas enteras de `t`, con los valores raros y negativos llevados a 0.
private func centesimasDe(_ t: Double) -> Int {
    guard t.isFinite else { return 0 }
    return Int((min(max(t, 0), tiempoMaximo) * 100).rounded())
}

private func dosDigitos(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }

/// "1:06" y "60" para 66,6 s; las centésimas se redondean; un negativo da "0:00" y "00".
func partesTiempo(_ t: Double) -> (minutosSegundos: String, centesimas: String) {
    let c = centesimasDe(t), s = c / 100
    return ("\(s / 60):\(dosDigitos(s % 60))", dosDigitos(c % 100))
}

/// "1:06,60".
func formatoTiempo(_ t: Double) -> String {
    let p = partesTiempo(t)
    return "\(p.minutosSegundos),\(p.centesimas)"
}

/// Un número sin signo con coma o punto decimal: "66", "66,6", "66.6", ",5". Nada de notación científica ni "nan".
private func leerDecimal(_ s: Substring) -> Double? {
    guard !s.isEmpty, s.count <= 12 else { return nil }
    var vistoSeparador = false, vistoDigito = false
    for c in s {
        if c.isASCII, c.isNumber { vistoDigito = true }
        else if (c == "," || c == "."), !vistoSeparador { vistoSeparador = true }
        else { return nil }
    }
    guard vistoDigito else { return nil }
    return Double(s.replacingOccurrences(of: ",", with: "."))
}

/// "1:06,60", "1:06", "66,6", "66.6". Nada si no se entiende o es negativo.
func leerTiempo(_ s: String) -> Double? {
    let partes = s.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
    switch partes.count {
    case 1:
        return leerDecimal(partes[0])
    case 2:
        guard !partes[0].isEmpty, partes[0].count <= 4, partes[0].allSatisfy({ $0.isASCII && $0.isNumber }),
              let m = Double(partes[0]), let seg = leerDecimal(partes[1]), seg < 60 else { return nil }
        return m * 60 + seg
    default:
        return nil
    }
}

/// "8,00 s".
func formatoSegundos(_ s: Double) -> String {
    let c = centesimasDe(s)
    return "\(c / 100),\(dosDigitos(c % 100)) s"
}

/// "×2", "×1,5", "×0,75".
func formatoVelocidad(_ v: Double) -> String {
    let c = v.isFinite ? Int((min(max(v, 0), 1000) * 100).rounded()) : 100
    let entero = c / 100, resto = c % 100
    if resto == 0 { return "×\(entero)" }
    return "×\(entero),\(resto % 10 == 0 ? "\(resto / 10)" : dosDigitos(resto))"
}

/// "2×", "1,5×": el nivel de un zoom.
func formatoNivel(_ n: Double) -> String { formatoVelocidad(n).dropFirst() + "×" }

/// "sigue al mouse" o "fijo": el único lugar de esos textos.
func nombreModo(_ m: ModoZoom) -> String {
    switch m {
    case .sigueMouse: return "sigue al mouse"
    case .fijo: return "fijo"
    }
}

/// "×1,5", "1.5", "15". Nada si no se entiende o es <= 0. No limita: eso lo hace `cambiarVelocidad`.
func leerVelocidad(_ s: String) -> Double? {
    var texto = s.trimmingCharacters(in: .whitespaces)
    if let primero = texto.first, primero == "×" || primero == "x" || primero == "X" { texto.removeFirst() }
    guard let v = leerDecimal(Substring(texto.trimmingCharacters(in: .whitespaces))), v > 0 else { return nil }
    return v
}

/// Posición dentro del segundo, 0…fps−1 (coherente con el redondeo de `formatoTiempo`).
func cuadroDe(_ t: Double, fps: Int) -> Int {
    guard t.isFinite, fps > 0 else { return 0 }
    let n = Int((min(max(t, 0), tiempoMaximo) * Double(fps)).rounded())
    return n % fps
}

/// "Todo a la vista", "24 s a la vista" (enteros desde 10 s, dos decimales bajo 10 s) o "Cuadro por cuadro".
func rotuloLupa(_ v: VistaLinea, duracion: Double, fps: Int) -> (negrita: String, resto: String) {
    if v.pps <= v.ppsAjuste(duracion: duracion) * 1.001 { return ("Todo", " a la vista") }
    if v.pps / Double(max(fps, 1)) >= VistaLinea.cuadroPorCuadroDesde { return ("Cuadro por cuadro", "") }
    let vis = v.visible
    if vis >= 10 { return ("\(Int(vis.rounded())) s", " a la vista") }
    let c = Int((vis * 100).rounded())
    return ("\(c / 100),\(dosDigitos(c % 100)) s", " a la vista")
}

func rotuloRegla(_ v: VistaLinea, fps: Int) -> String {
    v.pps / Double(max(fps, 1)) >= VistaLinea.cuadroPorCuadroDesde ? "Regla en cuadros, \(fps) por segundo" : "Regla en segundos"
}

/// La ayuda de la marca de un corte en la línea de tiempo: "Corte de 3,20 s" (lo que suma en la grabación, con la misma
/// coma y los mismos decimales que la fila de abajo).
func textoCostura(_ c: Costura) -> String { "Corte de \(formatoSegundos(c.duracion))" }

func textoRecorrido(viendo: Double, cabezal: Double) -> String {
    "Viendo \(formatoTiempo(viendo)) · el cabezal sigue en \(formatoTiempo(cabezal))"
}

/// Etiqueta de la punta: ("0:31,50", "cuadro 30") o, pegada, ("Empieza 0:31,50", "pegado a un clic").
func textoPunta(_ t: Double, fps: Int, pegado: Ancla?, prefijo: String? = nil) -> (texto: String, detalle: String) {
    let tiempo = prefijo.map { "\($0) \(formatoTiempo(t))" } ?? formatoTiempo(t)
    if let a = pegado { return (tiempo, "pegado a \(nombre(a.tipo))") }
    return (tiempo, "cuadro \(cuadroDe(t, fps: fps))")
}

/// La punta sobre la línea con `t` de la grabación: dice el tiempo del video final, como la regla y el reloj, y su cuadro.
func textoPunta(_ t: Double, vista: VistaLinea, fps: Int, pegado: Ancla?, prefijo: String? = nil) -> (texto: String, detalle: String) {
    textoPunta(vista.aFinal(t), fps: fps, pegado: pegado, prefijo: prefijo)
}

/// La punta de un rango o de un bloque que se arrastra del cuerpo: "0:11,00 a 0:17,00" y lo que dura en el video final.
func textoDesdeHasta(_ a: Double, _ b: Double, vista: VistaLinea) -> (texto: String, detalle: String) {
    let fa = vista.aFinal(a), fb = vista.aFinal(b)
    return ("\(formatoTiempo(fa)) a \(formatoTiempo(fb))", formatoSegundos(fb - fa))
}

func nombre(_ t: TipoAncla) -> String {
    switch t {
    case .cabezal: return "el cabezal"
    case .clic: return "un clic"
    case .corte: return "un corte"
    case .zoom: return "otro zoom"
    case .camara: return "la cámara"
    case .tramoAudio: return "un tramo de audio"
    case .tapar: return "una tapa"
    }
}

enum AvisoEditor: Equatable {
    case dividido(Double), yaDividido, cortado, recuperado, rangoCortado(Double, Double), rangoVelocidad(Double)
    case deshecho, rehecho, nadaQueDeshacer, nadaQueRehacer, imanActivado, imanDesactivado, eligeAlgo, primeroYUltimo, noSeGuardo
    case zoomAgregado, yaHayZoom, noCabeZoom, zoomQuitado, camaraDividida(Double), camaraQuitada, camaraUnBloque, camaraMuyCerca
    case zoomAutomatico(Bool), aplicadoATodos(Int), camaraEn(PosicionCamara)
    case taparAgregado, yaHayTapar, noCabeTapar, taparQuitado, unaZonaAlMenos, zonaAgregada
    /// Varios elegidos (1.5): cuántos se quitaron, cuántos se activaron o desactivaron, y que se mueven de a uno.
    case variosQuitados(BarraEditor, Int), activados(BarraEditor, Int, Bool), unoALaVez
    /// Acortar silencios: el texto ya armado (`avisoSilencios`).
    case silenciosAcortados(String)
    /// Subtítulos: cuántos salieron, que no se oyó voz, o que la transcripción falló.
    case subtitulosListos(Int), subtitulosSinVoz, subtitulosFallaron, subtituloQuitado
    case tramoSilenciado, tramoAlCien, tramoQuitado, eligeAudio, tramoCorto, pedazoCortado
    case tramoAl(Int), musicaNoSeCorta, musicaDividida(Double), musicaMuyCerca, tramoSeparado
    case limpiarVoz(Int), limpiarVozApagado, vozNoLimpia
    case emparejado, emparejarApagado, vozNoMedida
    case musicaDeFondo(String), otraVersion(String), musicaApagada, musicaNoPreparada, musicaVersionNueva(String)
    case cursorOculto(Bool), marcadorBorrado
    case nombreNoValido(ErrorNombre), renombrarExportando, noSeCambioNombre
    case estiloAplicado(String), estiloGuardado(String), estiloParaNuevas(String), estiloBorrado(String), estiloActualizado(String), estilosNoGuardados
}

/// La confirmación de actualizar un estilo guardado con el aspecto actual (decisión 16).
struct ConfirmacionActualizar: Equatable { var titulo: String; var mensaje: String; var boton: String }

func confirmacionActualizar(nombre: String, esDeLasNuevas: Bool) -> ConfirmacionActualizar {
    ConfirmacionActualizar(
        titulo: "¿Actualizar \"\(nombre)\" con el aspecto actual?",
        mensaje: esDeLasNuevas
            ? "Es el estilo de las grabaciones nuevas: empezarán con este aspecto. No se puede deshacer."
            : "El estilo toma el aspecto de esta grabación. No se puede deshacer.",
        boton: "Actualizar")
}

// Los nombres de esquina: estas dos funciones son el único lugar de esos textos.

/// El nombre completo, para los menús y la fila de ajustes ("Superior izquierda"); `nombreEsquina` es el corto del rótulo.
func nombreEsquinaCompleto(_ e: Esquina) -> String {
    switch e {
    case .superiorIzquierda: return "Superior izquierda"
    case .superiorDerecha: return "Superior derecha"
    case .inferiorIzquierda: return "Inferior izquierda"
    case .inferiorDerecha: return "Inferior derecha"
    }
}

/// El nombre corto, para el rótulo ("superior izq.").
func nombreEsquina(_ e: Esquina) -> String {
    switch e {
    case .superiorIzquierda: return "superior izq."
    case .superiorDerecha: return "superior der."
    case .inferiorIzquierda: return "inferior izq."
    case .inferiorDerecha: return "inferior der."
    }
}

/// El volumen de un tramo: "40 %", "200 %"; el 0 dice además que es silencio.
func formatoPorcentaje(_ v: Double) -> String {
    let p = v.isFinite ? Int((max(v, 0) * 100).rounded()) : 100
    return p == 0 ? "0 %, silencio" : "\(p) %"
}

// MARK: Pestaña Música del panel de estilos

let etiquetaPestanasPanel = "Pestañas del panel"
let etiquetaMusicaDeFondo = "Música de fondo"
let notaMusicaBajaSola = "Baja sola cuando hablas"
let etiquetaEstiloMusica = "Estilo de la música"
let textoOtraVersion = "Otra versión"
let ayudaOtraVersion = "Cambia la música por otra del mismo estilo"
let etiquetaVolumenMusica = "Volumen de la música"
let rotuloVolumenMusica = "Volumen"

/// El avance de la preparación como porcentaje entero ("40 %"); el 0 no dice "silencio" (no es un volumen).
private func porcentajeDeAvance(_ a: Double) -> String { "\(Int((min(max(a, 0), 1) * 100).rounded())) %" }

/// La nota bajo el interruptor de la música: la de siempre, o lo que pasa con la música ahora.
func notaMusica(_ e: EstadoMusica) -> String {
    switch e {
    case .apagada, .lista: notaMusicaBajaSola
    case .preparando(let a): a.map { "Preparando la música \(porcentajeDeAvance($0))" } ?? "Preparando la música"
    case .fallo: "No se pudo preparar la música. El video sigue sin música."
    case .videoCorto: "La música necesita un video de \(Int(EstadoMusica.duracionMinima)) s o más."
    case .estiloDesconocido: "Esta música es de una versión más nueva de \(Marca.nombre). El video sigue sin música."
    }
}

/// La etiqueta de accesibilidad del interruptor: preparando, dice cuánto va.
func etiquetaInterruptorMusica(_ e: EstadoMusica) -> String {
    if case .preparando(let a?) = e { return "\(etiquetaMusicaDeFondo), preparando \(porcentajeDeAvance(a))" }
    return etiquetaMusicaDeFondo
}

/// El volumen de la música en la caja y para VoiceOver: 1 es "100 %".
func valorVolumenMusica(_ v: Double) -> String { formatoPorcentaje(v) }

func texto(_ e: ErrorNombre) -> String {
    switch e {
    case .vacio: return "El nombre no puede quedar vacío."
    case .caracterNoValido: return "El nombre no puede llevar \"/\" ni \":\"."
    case .empiezaConPunto: return "El nombre no puede empezar con un punto."
    case .yaExiste: return "Ya hay un proyecto con ese nombre en esta carpeta."
    }
}

func texto(_ a: AvisoEditor) -> String {
    switch a {
    case .nombreNoValido(let e): return texto(e)
    case .noSeCambioNombre: return "No se pudo cambiar el nombre."
    case .renombrarExportando: return "Espera a que termine la exportación para cambiar el nombre."
    case .dividido(let t): return "Contenido dividido en \(formatoTiempo(t))"
    case .yaDividido: return "Ya hay una división en el cabezal"
    case .cortado: return "Pedazo cortado. ⌫ otra vez lo recupera"
    case .recuperado: return "Recuperado"
    case .rangoCortado(let a, let b): return "Cortado de \(formatoTiempo(a)) a \(formatoTiempo(b))"
    case .rangoVelocidad(let v): return "Rango a \(formatoVelocidad(v))"
    case .deshecho: return "Deshecho"
    case .rehecho: return "Rehecho"
    case .nadaQueDeshacer: return "No hay nada que deshacer"
    case .nadaQueRehacer: return "No hay nada que rehacer"
    case .imanActivado: return "Imán activado"
    case .imanDesactivado: return "Imán desactivado: los bordes se mueven cuadro a cuadro sin pegarse"
    case .eligeAlgo: return "Elige un bloque o marca un rango"
    case .primeroYUltimo: return "El primer y el último bloque se ajustan desde su borde"
    case .noSeGuardo: return "No se pudo guardar. Tus cambios siguen aquí."
    case .zoomAgregado: return "Zoom agregado en el cabezal"
    case .yaHayZoom: return "Ya hay un zoom en el cabezal"
    case .noCabeZoom: return "No cabe un zoom aquí"
    case .zoomQuitado: return "Zoom quitado"
    case .taparAgregado: return "Tapa agregada: pon su recuadro sobre lo que no debe verse"
    case .yaHayTapar: return "Ya hay una tapa en el cabezal"
    case .noCabeTapar: return "No cabe una tapa aquí"
    case .taparQuitado: return "Tapa quitada"
    case .variosQuitados(let b, let n): return textoVariosQuitados(b, n)
    case .activados(let b, let n, let activo): return textoActivados(b, n, activo)
    case .unoALaVez: return "Con varios elegidos, ⌫ los quita; para moverlos, elige uno"
    case .silenciosAcortados(let s): return s
    case .subtitulosListos(let n): return n == 1 ? "1 subtítulo listo: revísalo en su barra" : "\(n) subtítulos listos: revísalos en su barra"
    case .subtitulosSinVoz: return "No se oye voz para transcribir"
    case .subtitulosFallaron: return "No se pudo transcribir la voz"
    case .subtituloQuitado: return "Subtítulo quitado"
    case .unaZonaAlMenos: return "Una tapa necesita al menos una zona: para quitarla entera, usa ⌫"
    case .zonaAgregada: return "Zona agregada: muévela sobre lo que no debe verse"
    case .camaraDividida(let t): return "Cámara dividida en \(formatoTiempo(t))"
    case .camaraQuitada: return "Bloque de cámara quitado"
    case .camaraUnBloque: return "La cámara necesita al menos un bloque"
    case .camaraMuyCerca: return "Muy cerca del borde del bloque: cada parte necesita al menos 6 cuadros"
    case .zoomAutomatico(let encendido):
        return encendido ? "Zoom automático encendido" : "Zoom automático apagado: se quitaron los zooms que nadie tocó"
    case .aplicadoATodos(let n): return "Nivel y transición aplicados a \(n) zooms"
    case .tramoSilenciado: return "Tramo silenciado"
    case .tramoAlCien: return "Tramo al 100 %"
    case .tramoAl(let p): return "Tramo al \(p) %"
    case .musicaNoSeCorta: return "La música no se corta: silencia el rango con S"
    case .musicaDividida(let t): return "Música dividida en \(formatoTiempo(t)): tira de la línea de cada parte"
    case .musicaMuyCerca: return "Muy cerca de otro corte: cada parte necesita al menos 6 cuadros"
    case .tramoSeparado: return "Tramo separado: tira de su línea para cambiarle el volumen"
    case .tramoQuitado: return "Tramo de volumen quitado: vuelve al 100 %"
    case .eligeAudio: return "Elige un tramo de audio o arrastra sobre Audio para marcar un rango"
    case .tramoCorto: return "Un tramo necesita al menos 6 cuadros"
    case .pedazoCortado: return "Ese pedazo no sale en el video final: recupéralo para cambiar su velocidad."
    case .limpiarVoz(let p): return "Limpiar voz al \(p) %: baja el ruido de fondo entre palabras"
    case .limpiarVozApagado: return "Limpiar voz apagado"
    case .vozNoLimpia: return "No se pudo limpiar la voz. Se oye la voz original"
    case .emparejado: return "Volumen emparejado: las partes bajas suben y las altas bajan"
    case .emparejarApagado: return "Emparejar volumen apagado"
    case .vozNoMedida: return "No se pudo medir el volumen de la voz. Se oye como se grabó"
    case .musicaDeFondo(let n): return "Música de fondo: \(n)"
    case .otraVersion(let n): return "Otra versión de \(n)"
    case .musicaApagada: return "Música de fondo apagada"
    case .musicaNoPreparada: return "No se pudo preparar la música. El video sigue sin música."
    case .musicaVersionNueva(let n): return "La música pasa a la versión nueva de \(n)"
    case .marcadorBorrado: return "Marcador borrado."
    case .cursorOculto(let oculto): return oculto ? "Cursor oculto en todo el video" : "Cursor visible"
    case .estiloAplicado(let n): return "Estilo \"\(n)\" aplicado"
    case .estiloGuardado(let n): return "Estilo \"\(n)\" guardado"
    case .estiloParaNuevas(let n): return "Las grabaciones nuevas empezarán con \"\(n)\""
    case .estiloBorrado(let n): return "Estilo \"\(n)\" borrado"
    case .estiloActualizado(let n): return "Estilo \"\(n)\" actualizado"
    case .estilosNoGuardados: return "No pude guardar tus estilos. Siguen aquí mientras Seer esté abierto."
    case .camaraEn(let p):
        switch p {
        case .grande: return "Cámara grande"
        case .oculta: return "Cámara oculta"
        case .esquina(let e): return "Cámara en la esquina \(nombreEsquina(e))"
        }
    }
}

// MARK: Ventana y transporte (tarea 7)

/// La barra de título: (nombre del proyecto, "· Hoy, 22:41 · Zona · 2:05"); sin tipo, "· Hoy, 22:41 · 2:05".
/// Con el nombre de la fecha que Seer pone a cada grabación ("Grabación 2026-12-14 22-41"), la fecha ya está en el nombre
/// y el detalle no la repite: "· Zona · 2:05".
func tituloEditor(_ g: Grabacion, ahora: Date, zona: TimeZone = .current) -> (nombre: String, detalle: String) {
    let fecha = Grabaciones.esNombreDeFecha(g.nombre) ? nil : fechaCorta(g.fecha, ahora: ahora, zona: zona)
    let partes = [fecha, g.tipo.map(nombreTipo), g.duracion.map(formatoDuracion)].compactMap { $0 }
    return (g.nombre, partes.isEmpty ? "" : "· " + partes.joined(separator: " · "))
}

/// El nombre del título es un botón que lo vuelve campo: lo que dice VoiceOver de él, además del nombre.
enum TextoTitulo {
    static let ayudaNombre = "Cambiar el nombre del proyecto"
}

/// La primera línea junto al reloj: "de 1:44,00", el largo del video final (el reloj marca ese tiempo).
func textoDuracionFinal(_ d: Double) -> String { "de \(formatoTiempo(d))" }

/// La segunda línea: "Grabación 2:05,00", lo que dura la grabación entera.
func textoGrabacion(_ duracion: Double) -> String { "Grabación \(formatoTiempo(duracion))" }

/// Decisión 20. Una versión más nueva: su mensaje, sin detalle. Otro error: "No se pudo abrir esta grabación." y el
/// texto técnico, que solo se ve detrás de "Detalles".
func textoAperturaFallida(_ e: Error) -> (texto: String, detalle: String?) {
    if let m = e as? ErrorModelos, let texto = m.errorDescription { return (texto, nil) }
    return ("No se pudo abrir esta grabación.", detalleTecnico(e))
}

/// Los motivos del editor para tener un botón inactivo: los de siempre (`NoDisponible`, Textos.swift) más los propios
/// (decisiones 18 y 26).
enum NoDisponibleEditor: Equatable { case comun(NoDisponible), todoCortado, preparandoAudio }

func texto(_ m: NoDisponibleEditor) -> String {
    switch m {
    case .comun(let n): return texto(n)
    case .todoCortado: return "Todo el contenido está cortado"
    case .preparandoAudio: return "Disponible cuando termine de preparar el audio"
    }
}

// MARK: Hoja de Exportar (decisiones 18, 19 y 26)

/// Techo del peso del archivo: la tasa nominal de video (`Exportador.tasaDeBits`) más 192 kb/s de audio, por la duración
/// del video final. La pantalla suele comprimir más, así que el real queda por debajo (decisión 19).
func pesoEstimado(duracionFinal: Double, salida: Salida, conAudio: Bool) -> Int64 {
    guard duracionFinal.isFinite, duracionFinal > 0 else { return 0 }
    let bits = Double(Exportador.tasaDeBits(salida) + (conAudio ? 192_000 : 0))
    return Int64((bits * duracionFinal / 8).rounded())
}

/// "MP4 de 1:44 · hasta 210 MB". Dice "hasta" porque `bytes` es un techo (`pesoEstimado`): una pantalla con texto quieto
/// pesó cerca de la décima parte en las pruebas.
func subtituloHoja(duracionFinal: Double, bytes: Int64) -> String {
    "MP4 de \(formatoDuracion(duracionFinal)) · hasta \(formatoBytes(bytes))"
}

/// En ese orden: grabando, otra exportación en curso, todo cortado, preparando el audio (la voz limpia, la medición de
/// Emparejar o la música encendida);
/// si no, nil. Los textos son los de `texto(NoDisponibleEditor)`.
func motivoSinExportarEditor(grabando: Bool, otraEnCurso: Bool, duracionFinal: Double,
                             preparandoAudio: Bool = false) -> NoDisponibleEditor? {
    if grabando { return .comun(.grabando) }
    if otraEnCurso { return .comun(.otraExportacion) }
    if duracionFinal <= 0 { return .todoCortado }
    return preparandoAudio ? .preparandoAudio : nil
}

/// Lo que muestra el campo de Limpiar voz mientras calcula la voz limpia: "Limpiando 40 %".
func textoLimpiando(_ p: Double) -> String {
    "Limpiando \(Int((p.isFinite ? max(0, min(1, p)) : 0) * 100)) %"
}

/// Emparejar volumen en la cabecera de Voz: el rótulo (y etiqueta) del interruptor y lo que dice el rótulo mientras mide.
let etiquetaEmparejarVolumen = "Emparejar volumen"
let textoMidiendo = "Midiendo…"
/// La etiqueta de accesibilidad del interruptor: "Emparejar volumen" y, mientras mide, "Emparejar volumen, midiendo".
func etiquetaInterruptorEmparejar(midiendo: Bool) -> String {
    midiendo ? "\(etiquetaEmparejarVolumen), midiendo" : etiquetaEmparejarVolumen
}

/// El aviso técnico (registro de la exportación) cuando Emparejar está encendido, el proyecto no trae ganancias y la
/// medición falla: el video sale sin emparejar.
func textoExportadoSinEmparejar(_ detalle: String) -> String {
    "Se exportó sin emparejar el volumen: no se pudo medir la voz (\(detalle))."
}

/// El aviso técnico (registro) cuando el archivo de la música no entra en la composición: el video sale sin música.
func textoExportadoSinMusica(_ detalle: String) -> String {
    "Se exportó sin música: \(detalle)."
}

/// Lo que dice el botón de la barra de título mientras exporta: "Exportando 45 %".
func textoExportandoBarra(_ progreso: Double) -> String {
    "Exportando \(Int((progreso.isFinite ? max(0, min(1, progreso)) : 0) * 100)) %"
}

/// Audio: el nombre del carril, la etiqueta de la cabecera de cada carril ("Audio, Voz"; Apps abre el bloque si no hay Voz),
/// la de los campos de volumen de la fila y el título de la fila de un rango.
func nombreCarril(_ c: Carril) -> String {
    switch c {
    case .voz: return "Voz"
    case .apps: return "Apps"
    case .musica: return "Música"
    }
}
func etiquetaCabeceraAudio(_ c: Carril, primera: Bool) -> String {
    primera ? "Audio, \(nombreCarril(c))" : nombreCarril(c)
}
let etiquetaCampoVolumen = "Volumen"
let etiquetaCampoVolumenRango = "Volumen del rango"
func tituloRangoAudio(_ c: Carril) -> String { "Rango en \(nombreCarril(c))" }
/// Limpiar voz en la cabecera de Voz: el rótulo (y etiqueta) del interruptor, la etiqueta del campo y su ayuda (la maqueta).
let etiquetaLimpiarVoz = "Limpiar voz"
let etiquetaCuantoLimpiar = "Cuánto limpiar"
let ayudaCuantoLimpiar = "Cuánto limpiar el ruido de fondo"
/// La etiqueta de accesibilidad del interruptor: "Limpiar voz" y, mientras calcula, el avance ("Limpiar voz, limpiando 40 %").
func etiquetaInterruptorLimpiar(limpiando p: Double?) -> String {
    guard let p else { return etiquetaLimpiarVoz }
    return "\(etiquetaLimpiarVoz), \(textoLimpiando(p).lowercased())"
}

/// Accesibilidad del recuadro del zoom en la vista previa: su etiqueta, su valor ("1,5×, fijo", con `rotuloRecuadro`) y la de cada asa.
let etiquetaRecuadro = "Recuadro del zoom"
func valorRecuadro(_ z: BloqueZoom) -> String {
    let r = rotuloRecuadro(z)
    return "\(r.nivel), \(r.modo)"
}
/// Accesibilidad de la cámara en la vista previa: su etiqueta y cómo se mueve (la barra Cámara tiene la misma orden con menú).
let etiquetaCamaraPrevia = "Cámara en la vista previa"
let ayudaCamaraPrevia = "Arrástrala a una esquina, o al centro para dejarla grande"
func etiquetaAsaRecuadro(_ e: Esquina) -> String { "Esquina \(nombreEsquinaCompleto(e).lowercased()) del recuadro" }
