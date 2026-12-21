import Foundation

// La fila de ajustes del editor: qué muestra y cómo se leen sus campos. La vista solo lo pinta.

struct FilaPedazo: Equatable {
    var duracion: String
    var empieza: String, termina: String
    var empiezaActiva: Bool, terminaActiva: Bool
    var velocidad: Double
    var velocidadActiva: Bool
    var sonidoActivo: Bool
    var sonidoEfectivo: SonidoPedazo
    var botonCorte: String
    var ayuda: String
}
struct FilaRango: Equatable { var duracion: String; var desdeHasta: String }
struct FilaZoom: Equatable {
    var titulo: String, duracion: String          // "Zoom 3", "7,40 s"
    var nivel: Double; var sigueMouse: Bool
    var empieza: String, termina: String; var transicion: Double; var ayuda: String
    var activo = true
}
/// Una tapa: su estilo, cuántas zonas tiene y la ayuda de cómo se editan.
struct FilaTapar: Equatable {
    var duracion: String; var estilo: EstiloTapar; var zonas: Int; var ayuda: String
    var activo = true
}
/// Un subtítulo: su texto, cuánto dura y la ayuda.
struct FilaSubtitulo: Equatable { var duracion: String; var texto: String; var ayuda: String }
/// Varios zooms o varias tapas elegidos juntos (Varios.swift): "3 zooms elegidos", Activar o Desactivar, y Quitar.
struct FilaGrupo: Equatable {
    var barra: BarraEditor; var indices: [Int]; var titulo: String; var todosDesactivados: Bool; var ayuda: String
}
struct FilaCamara: Equatable {
    var duracion: String; var posicion: PosicionCamara
    var empieza: String, termina: String; var empiezaActiva: Bool, terminaActiva: Bool
    var transicion: Double; var ayuda: String
}
struct FilaTramo: Equatable {
    var titulo, duracion, empieza, termina: String      // "Volumen de voz", "0,70 s"
    var volumen: Int                                    // 0 a 200
    var botonSilencio, ayuda: String
    /// Solo en un tramo de Música: su Entrada y su Salida, en segundos.
    var entrada: Double? = nil, salida: Double? = nil
}
/// La música entera: su estilo y los fundidos del comienzo y del final del video.
struct FilaMusica: Equatable { var estilo: String; var entrada, salida: Double; var ayuda: String }
enum ContenidoFila: Equatable {
    case atajos, pedazo(FilaPedazo), rango(FilaRango), zoom(FilaZoom), camara(FilaCamara)
    case tramo(FilaTramo), rangoAudio(FilaRango, Carril), musica(FilaMusica), tapar(FilaTapar), grupo(FilaGrupo)
    case subtitulo(FilaSubtitulo)
}

/// El rango gana; después lo elegido; sin nada (o con un bloque que ya no existe), `.atajos`. Los tiempos y las duraciones
/// son del video final (`mapa`), como la regla y el reloj (decisión 1 de 1.2): los bloques guardan segundos de la
/// grabación y aquí se traducen. La excepción es el rótulo de un pedazo, que dice lo que dura en la grabación (el de uno
/// cortado no dura nada en el video final); su "En el video final dura" ya da lo otro. Un pedazo cortado muestra los dos
/// campos en su unión e inactivos: no ocupa lugar y se recupera, no se recorta.
func contenidoFila(proyecto: Proyecto, seleccion: Seleccion?, rango: RangoMarcado?, mapa: MapaTiempo) -> ContenidoFila {
    func tf(_ t: Double) -> String { formatoTiempo(mapa.aFinal(t)) }
    func dura(_ a: Double, _ b: Double) -> String { formatoSegundos(mapa.aFinal(b) - mapa.aFinal(a)) }
    if let r = rango {
        let f = FilaRango(duracion: dura(r.inicio, r.fin), desdeHasta: "\(tf(r.inicio)) a \(tf(r.fin))")
        if case .audio(let carril) = r.barra { return .rangoAudio(f, carril) }
        return .rango(f)
    }
    switch seleccion {
    case .pedazo(let i)?:
        let c = proyecto.contenido
        guard c.indices.contains(i) else { return .atajos }
        let p = c[i]
        return .pedazo(FilaPedazo(
            duracion: formatoSegundos(p.fin - p.inicio),
            empieza: tf(p.inicio), termina: tf(p.fin),
            empiezaActiva: i > 0 && !p.cortado, terminaActiva: i < c.count - 1 && !p.cortado,
            velocidad: p.velocidad, velocidadActiva: !p.cortado,
            sonidoActivo: p.velocidad != 1 && !p.cortado,
            sonidoEfectivo: p.suena ? .acelerado : .silencio,
            botonCorte: p.cortado ? L("Recuperar") : L("Cortar"),
            ayuda: p.cortado ? L("No sale en el video final")
                             : L("En el video final dura \(formatoTiempo((p.fin - p.inicio) / p.velocidad))")))
    case .zoom(let i)?:
        guard proyecto.zooms.indices.contains(i) else { return .atajos }
        let z = proyecto.zooms[i]
        var sigue = true
        if case .fijo = z.modo { sigue = false }
        return .zoom(FilaZoom(
            titulo: L("Zoom \(i + 1)"), duracion: dura(z.inicio, z.fin),
            nivel: z.nivel, sigueMouse: sigue,
            empieza: tf(z.inicio), termina: tf(z.fin), transicion: z.transicion,
            ayuda: z.activo ? L("En la vista previa: arrastra el recuadro o estira una esquina") : textoActivados(.zoom, 1, false),
            activo: z.activo))
    case .camara(let i)?:
        let c = proyecto.camara
        guard c.indices.contains(i) else { return .atajos }
        let b = c[i]
        return .camara(FilaCamara(
            duracion: dura(b.inicio, b.fin), posicion: b.posicion,
            empieza: tf(b.inicio), termina: tf(b.fin),
            empiezaActiva: i > 0, terminaActiva: i < c.count - 1,
            transicion: b.transicion,
            // Con la cámara abajo (9:16) no se arrastra: su lugar lo da el reparto (`repartoAbajo`). Hay bloques de cámara
            // solo si la grabación tiene cámara.
            ayuda: camaraAbajoAplica(proyecto.estilo, hayCamara: true) ? ayudaFilaCamaraAbajo
                                                                       : L("También puedes arrastrar la cámara en la vista previa")))
    case .tramo(let carril, let i)?:
        let tramos = proyecto.tramos(carril)
        guard tramos.indices.contains(i) else { return .atajos }
        let t = tramos[i]
        let f = carril == .musica ? fundidos(de: t, carril: carril) : nil
        return .tramo(FilaTramo(
            titulo: L("Volumen de \(nombreCarril(carril).lowercased())"), duracion: dura(t.inicio, t.fin),
            empieza: tf(t.inicio), termina: tf(t.fin),
            volumen: Int((t.volumen * 100).rounded()),
            botonSilencio: t.volumen == 0 ? L("Devolver al 100 %") : L("Silenciar"),
            ayuda: carril == .musica ? ayudaVolumenMusica : L("0 % es silencio; 100 % es el volumen grabado"),
            entrada: f?.entrada, salida: f?.salida))
    case .musica?:
        guard let m = proyecto.audio.musica, m.encendida else { return .atajos }
        return .musica(FilaMusica(estilo: estiloMusica(m.estilo)?.nombre ?? "", entrada: m.entrada, salida: m.salida,
                                  ayuda: ayudaFilaMusica))
    case .tapar(let i)?:
        let b = proyecto.bloquesTapar
        guard b.indices.contains(i) else { return .atajos }
        return .tapar(FilaTapar(duracion: dura(b[i].inicio, b[i].fin), estilo: b[i].estilo, zonas: b[i].zonas.count,
                                ayuda: b[i].activo ? ayudaFilaTapar : textoActivados(.tapar, 1, false), activo: b[i].activo))
    case .subtitulo(let i)?:
        let s = proyecto.bloquesSubtitulos
        guard s.indices.contains(i) else { return .atajos }
        return .subtitulo(FilaSubtitulo(duracion: dura(s[i].inicio, s[i].fin), texto: s[i].texto, ayuda: ayudaFilaSubtitulos))
    case .grupo(let barra, let idx)?:
        let validos = idx.filter { $0 >= 0 && $0 < cuantosBloques(barra, proyecto) }
        guard validos.count >= 2 else { return .atajos }
        return .grupo(FilaGrupo(barra: barra, indices: validos, titulo: tituloGrupo(barra, validos.count),
                                todosDesactivados: proyecto.todosDesactivados(barra, validos), ayuda: ayudaGrupo(barra)))
    case nil:
        return .atajos
    }
}

/// La ayuda del volumen en la pista de Música (un tramo o un rango).
let ayudaVolumenMusica = L("0 % es silencio; 100 % es el volumen normal de la música")

/// ± 0,1 o, con ⇧, ± 0,5; al décimo y dentro de `minimo`…`maximo` (un fundido de la música).
func pasoCampoFundido(_ s: Double, flecha: Int, mayusculas: Bool, minimo: Double, maximo: Double) -> Double {
    min(max(alDecimo(s + Double(flecha) * (mayusculas ? 0.5 : 0.1)), minimo), maximo)
}

/// Lo escrito ("2,5", "0.8 s") limitado a `minimo`…`maximo`, o `actual` si no se entiende.
func confirmarCampoFundido(_ s: String, actual: Double, minimo: Double, maximo: Double) -> Double {
    var texto = s.trimmingCharacters(in: .whitespaces)
    if let ultimo = texto.last, ultimo == "s" || ultimo == "S" { texto.removeLast() }
    guard let t = leerTiempo(texto) else { return actual }
    return min(max(alDecimo(t), minimo), maximo)
}

/// La de 3A: un pedazo o un rango de Contenido. Llama a la de `Seleccion`.
func contenidoFila(proyecto: Proyecto, pedazo: Int?, rango: ClosedRange<Double>?, mapa: MapaTiempo) -> ContenidoFila {
    contenidoFila(proyecto: proyecto, seleccion: pedazo.map(Seleccion.pedazo),
                  rango: rango.map { RangoMarcado(barra: .contenido, inicio: $0.lowerBound, fin: $0.upperBound) }, mapa: mapa)
}

/// Un décimo exacto: 1,3 + 0,1 da 1,4 y no 1,4000000000000001.
private func alDecimo(_ x: Double) -> Double { (x * 10).rounded() / 10 }

/// Lo escrito en Empieza o Termina (tiempo del video final) de vuelta a la grabación, que es lo que guardan los bloques.
/// En una unión el tramo que manda depende del campo: para un inicio, el que sigue (como `aGrabacion`); para un fin
/// (`esFin`), el de antes, así un Termina escrito justo en la unión no salta por encima de lo cortado.
func campoAGrabacion(_ tf: Double, mapa: MapaTiempo, esFin: Bool) -> Double {
    guard esFin else { return mapa.aGrabacion(tf) }
    let tf = min(max(tf, 0), mapa.duracionFinal)
    guard let tr = mapa.tramos.last(where: { $0.inicioFinal < tf }) ?? mapa.tramos.first else { return 0 }
    return min(tr.inicio + (tf - tr.inicioFinal) * tr.velocidad, tr.fin)
}

/// Cómo vuelve a la grabación lo escrito en Empieza o Termina. Un bloque libre (zoom, cámara, audio) pasa por el mapa
/// (`campoAGrabacion`). Un pedazo cuenta desde sí mismo: mover su borde cambia el mapa alrededor (recupera o corta lo
/// del lado), y traducir por el mapa de todo saltaría por encima de un corte vecino. Es la misma cuenta que el arrastre
/// del límite (`tiempoDeLimite`).
enum VueltaCampo: Equatable { case bloque(esFin: Bool), pedazo(Int) }

/// Lo escrito en un campo (tiempo del video final) en segundos de la grabación. En un pedazo i: su inicio más lo que va
/// desde su inicio en el video final, a su velocidad (puede caer fuera del pedazo; `fijarInicio` y `fijarFin` lo limitan a
/// los vecinos). Un pedazo que ya no existe cuenta como un bloque de inicio.
func vueltaCampo(_ tf: Double, _ v: VueltaCampo, contenido: [Pedazo], mapa: MapaTiempo) -> Double {
    switch v {
    case .bloque(let esFin):
        return campoAGrabacion(tf, mapa: mapa, esFin: esFin)
    case .pedazo(let i):
        guard contenido.indices.contains(i) else { return campoAGrabacion(tf, mapa: mapa, esFin: false) }
        let p = contenido[i]
        return p.inicio + (min(max(tf, 0), mapa.duracionFinal) - mapa.aFinal(p.inicio)) * p.velocidad
    }
}

/// El cuadro más cercano a `t`, nunca antes de 0.
func cuadroMasCercano(_ t: Double, fps: Int) -> Double {
    guard t.isFinite else { return 0 }
    let f = Double(max(fps, 1))
    return (max(t, 0) * f).rounded() / f
}

/// Al cuadro más cercano y luego ± 1 cuadro o, con ⇧, ± 1 s. Nunca antes de 0; el techo lo ponen `fijarInicio` y `fijarFin`.
func pasoCampoTiempo(_ t: Double, flecha: Int, mayusculas: Bool, fps: Int) -> Double {
    max(0, cuadroMasCercano(t, fps: fps) + Double(flecha) * (mayusculas ? 1 : 1 / Double(max(fps, 1))))
}

/// ± 0,1 o, con ⇧, ± 1; al décimo y dentro de 0,5…20.
func pasoCampoVelocidad(_ v: Double, flecha: Int, mayusculas: Bool) -> Double {
    min(max(alDecimo(v + Double(flecha) * (mayusculas ? 1 : 0.1)), Pedazo.velocidadMinima), Pedazo.velocidadMaxima)
}

/// Lo escrito, o `actual` si no se entiende. Con `duracion`, nunca fuera de 0…duración (un "9:59" en un video de 2:05
/// da 2:05); `leerTiempo` no limita a propósito y ya rechaza los negativos.
func confirmarCampoTiempo(_ s: String, actual: Double, duracion: Double = .infinity) -> Double {
    guard let t = leerTiempo(s) else { return actual }
    return min(max(t, 0), duracion)
}

/// Lo escrito limitado a 0,5…20, o `actual` si no se entiende.
func confirmarCampoVelocidad(_ s: String, actual: Double) -> Double {
    guard let v = leerVelocidad(s) else { return actual }
    return min(max(v, Pedazo.velocidadMinima), Pedazo.velocidadMaxima)
}

/// ± 0,1 o, con ⇧, ± 0,5; al décimo y dentro de 1,1…4 (el nivel de un zoom).
func pasoCampoNivel(_ n: Double, flecha: Int, mayusculas: Bool) -> Double {
    min(max(alDecimo(n + Double(flecha) * (mayusculas ? 0.5 : 0.1)), Proyecto.nivelZoomMinimo), Proyecto.nivelZoomMaximo)
}

/// ± 0,1 o, con ⇧, ± 0,5; al décimo y dentro de 0…2 (la transición de un zoom o de una cámara).
func pasoCampoTransicion(_ s: Double, flecha: Int, mayusculas: Bool) -> Double {
    min(max(alDecimo(s + Double(flecha) * (mayusculas ? 0.5 : 0.1)), 0), Proyecto.transicionMaxima)
}

/// Lo escrito ("0,35", "0.8 s") limitado a 0…2, o `actual` si no se entiende.
func confirmarCampoTransicion(_ s: String, actual: Double) -> Double {
    var texto = s.trimmingCharacters(in: .whitespaces)
    if let ultimo = texto.last, ultimo == "s" || ultimo == "S" { texto.removeLast() }
    guard let t = leerTiempo(texto) else { return actual }
    return min(max(t, 0), Proyecto.transicionMaxima)
}

/// Hasta dos decimales y sin ceros de más: "0,8", "2", "0,35".
func formatoNumero(_ x: Double) -> String {
    let c = x.isFinite ? Int((min(max(x, 0), 1000) * 100).rounded()) : 0
    let entero = c / 100, resto = c % 100
    if resto == 0 { return "\(entero)" }
    return L("\(entero)\(Idioma.coma)\(resto % 10 == 0 ? "\(resto / 10)" : (resto < 10 ? "0\(resto)" : "\(resto)"))")
}

/// Lo escrito ("2,5", "×1,5", "2×", "1.5") limitado a 1,1…4, o `actual` si no se entiende.
func confirmarCampoNivel(_ s: String, actual: Double) -> Double {
    var texto = s.trimmingCharacters(in: .whitespaces)
    if let ultimo = texto.last, ultimo == "×" || ultimo == "x" || ultimo == "X" { texto.removeLast() }
    guard let n = leerVelocidad(texto) else { return actual }
    return min(max(n, Proyecto.nivelZoomMinimo), Proyecto.nivelZoomMaximo)
}

/// El prefijo más largo de atajos enteros que cabe en `ancho`, con `separacion` entre uno y otro.
func atajosQueCaben(_ a: [AtajoEditor], ancho: Double, separacion: Double = 16, anchoDe: (AtajoEditor) -> Double) -> [AtajoEditor] {
    var usado = 0.0, n = 0
    for x in a {
        let w = anchoDe(x) + (n > 0 ? separacion : 0)
        if usado + w > ancho + 1e-9 { break }
        usado += w
        n += 1
    }
    return Array(a.prefix(n))
}

/// Decisión 21: ± 5, o ± `pasoMayusculas` con ⇧ (25 en el volumen, 10 en Limpiar voz); dentro de 0…maximo.
func pasoCampoPorcentaje(_ p: Int, flecha: Int, mayusculas: Bool, maximo: Int, pasoMayusculas: Int) -> Int {
    min(max(p + flecha * (mayusculas ? pasoMayusculas : 5), 0), maximo)
}

/// Lo escrito ("150", "150 %") limitado a 0…maximo, o `actual` si no se entiende (o es negativo).
func confirmarCampoPorcentaje(_ s: String, actual: Int, maximo: Int) -> Int {
    var texto = s.trimmingCharacters(in: .whitespaces)
    if texto.last == "%" { texto.removeLast() }
    texto = texto.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
    guard let v = Double(texto), v.isFinite, v >= 0 else { return actual }
    return Int(min(v.rounded(), Double(maximo)))
}
