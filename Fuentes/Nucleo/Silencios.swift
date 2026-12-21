import Foundation

// Acortar silencios (1.5): las pausas de la voz se aceleran ×4 o se cortan, de una vez y con un solo deshacer. Cada pausa
// queda como un pedazo propio en Contenido, que se recupera o se cambia con lo de siempre. Lógica pura, con pruebas.

/// Qué se hace con las pausas.
enum AccionSilencios: String, Equatable, CaseIterable { case acelerar, cortar }

/// La velocidad de una pausa acelerada.
let velocidadSilencios = 4.0
/// El silencio que se deja a cada lado de una pausa: así no se come el final ni el comienzo de una palabra.
let margenSilencios = 0.2
/// El piso del umbral de silencio: 2 de 255, unos −42 dBFS. Cada grabación usa el suyo (`umbralDeSilencio`), que nunca
/// baja de este.
let umbralSilencios = 2.0 / 255
/// Un ruido suelto dentro de una pausa (un golpe, una respiración) de hasta tantas centésimas no la corta: una palabra
/// dura más de 10.
let rafagaSueltaSilencios = 5

/// El umbral de silencio de una grabación. Un micrófono de verdad en una pieza capta ruido: en la prueba del 2026-12-21
/// (AirPods en una oficina) las pausas quedaban entre −41 y −37 dBFS y la voz cerca de −15, así que el umbral fijo de −42
/// no encontraba ninguna. Va 10 dB sobre el ruido de fondo (el percentil 10 de los picos donde hay audio), sin pasar de
/// 20 dB bajo la voz fuerte (el percentil 95) ni bajar de `umbralSilencios`.
func umbralDeSilencio(_ alturas: [Double]) -> Double {
    let conAudio = alturas.filter { $0 > 0 }.sorted()
    guard conAudio.count >= 100 else { return umbralSilencios }
    let piso = conAudio[conAudio.count / 10], fuerte = conAudio[conAudio.count * 95 / 100]
    return max(umbralSilencios, min(piso * 3.162, fuerte * 0.1))
}
/// Las opciones de largo mínimo de una pausa, en segundos; la del medio es la de entrada.
let largosSilencios = [1.0, 1.5, 3.0]
/// Si la voz suena menos que esto (segundos) en toda la grabación, no se acorta nada: sin voz, todo sería una pausa.
let vozMinimaSilencios = 3.0

/// Lo que encontró la medición: las pausas (segundos de la grabación, ya sin los márgenes) y cuánto suena la voz.
struct PausasVoz: Equatable {
    var pausas: [ClosedRange<Double>]
    var segundosConVoz: Double
    /// La voz casi no se oye: no hay pausas que acortar.
    var sinVoz: Bool { segundosConVoz < vozMinimaSilencios }
}

/// Las pausas de la voz: los tramos donde ningún archivo del carril pasa del umbral de la grabación (`umbralDeSilencio`)
/// durante `minimo` segundos o más (donde no hay audio también es silencio; un ruido de hasta `rafagaSueltaSilencios`
/// centésimas no corta la pausa), achicados en `margen` por cada lado. Va de a centésima de segundo, que es como vienen los
/// picos (`CacheOndas`).
func pausasDeVoz(_ fuentes: [FuenteOnda], duracion: Double, minimo: Double, margen: Double = margenSilencios) -> PausasVoz {
    let paso = 1.0 / Double(CacheOndas.porSegundo)
    guard duracion.isFinite, duracion > 0, !fuentes.isEmpty else { return PausasVoz(pausas: [], segundosConVoz: 0) }
    let n = Int((duracion / paso).rounded(.up))
    let alturas = columnasOnda(fuentes, desde: 0, paso: paso, columnas: n)
    let umbral = umbralDeSilencio(alturas)
    var calla = alturas.map { $0 <= umbral }
    // Una ráfaga corta con silencio a los dos lados es ruido, no voz.
    var i = 0
    while i < n {
        guard !calla[i] else { i += 1; continue }
        var j = i
        while j < n && !calla[j] { j += 1 }
        if j - i <= rafagaSueltaSilencios, i > 0, j < n { for x in i..<j { calla[x] = true } }
        i = j
    }
    var pausas: [ClosedRange<Double>] = []
    var conVoz = 0
    var k = 0
    while k < n {
        guard calla[k] else { conVoz += 1; k += 1; continue }
        var j = k
        while j < n && calla[j] { j += 1 }
        let a = Double(k) * paso, b = min(Double(j) * paso, duracion)
        if b - a >= minimo - 1e-9, b - a > 2 * margen { pausas.append((a + margen)...(b - margen)) }
        k = j
    }
    return PausasVoz(pausas: pausas, segundosConVoz: Double(conVoz) * paso)
}

extension Proyecto {
    /// Acelera ×4 o corta cada pausa. Lo que ya estaba cortado sigue cortado, y lo que iba más rápido que ×4 no se frena
    /// (`acelerarRango`).
    mutating func acortarSilencios(_ pausas: [ClosedRange<Double>], _ accion: AccionSilencios, fps: Int) {
        for p in pausas {
            switch accion {
            case .acelerar: acelerarRango(desde: p.lowerBound, hasta: p.upperBound, aLoMenos: velocidadSilencios, fps: fps)
            case .cortar: cortarRango(desde: p.lowerBound, hasta: p.upperBound, fps: fps)
            }
        }
    }
}

/// Cuántas pausas se tocan (las que caen, aunque sea en parte, en lo que sale en el video), cuánto suman en el video tal
/// como está, y cuánto dura el video antes y después.
struct PrevisionSilencios: Equatable {
    var pausas: Int
    var enPausas: Double
    var antes: Double
    var despues: Double
}

/// La previsión de acortar: se prueba sobre una copia del proyecto y se mide con `MapaTiempo`.
func previsionSilencios(_ p: Proyecto, _ v: PausasVoz, _ accion: AccionSilencios, duracion: Double, fps: Int) -> PrevisionSilencios {
    let contenido = p.contenido.isEmpty ? [Pedazo(inicio: 0, fin: duracion)] : p.contenido
    let mapa = MapaTiempo(contenido: contenido, duracion: duracion)
    // Lo que de cada pausa sale hoy en el video: su largo en el video final.
    var cuantas = 0, suma = 0.0
    for pausa in v.pausas {
        let largo = mapa.aFinal(pausa.upperBound) - mapa.aFinal(pausa.lowerBound)
        if largo > 1e-6 { cuantas += 1; suma += largo }
    }
    var q = p
    q.contenido = contenido
    q.acortarSilencios(v.pausas, accion, fps: fps)
    return PrevisionSilencios(pausas: cuantas, enPausas: suma, antes: mapa.duracionFinal,
                              despues: MapaTiempo(contenido: q.contenido, duracion: duracion).duracionFinal)
}

// MARK: Textos

let tituloSilencios = L("Acortar silencios")
let subtituloSilencios = L("Las pausas de tu voz se aceleran o se cortan")
let ayudaBotonSilencios = L("Acelera o corta las pausas de tu voz")
let ayudaSinVozSilencios = L("Sin voz grabada no hay pausas que acortar")
let notaSilencios = L("Cada pausa queda como un pedazo en Contenido: la puedes recuperar o cambiarle la velocidad. ⌘Z lo deshace todo.")

func nombreAccionSilencios(_ a: AccionSilencios) -> String { a == .acelerar ? L("Acelerar \(formatoVelocidad(velocidadSilencios))") : L("Cortar") }

/// "1 s", "1,5 s", "3 s".
func nombreLargoSilencios(_ s: Double) -> String { "\(formatoNumero(s)) s" }

/// Cortar dejaría el video sin nada (toda la voz quedó en lo ya cortado): no se ofrece.
func silenciosVaciarian(_ p: PrevisionSilencios) -> Bool { p.despues < 0.5 }

/// La línea de la hoja con lo que va a pasar.
func lineaPrevisionSilencios(_ v: PausasVoz?, _ p: PrevisionSilencios?, minimo: Double, incompleta: Bool = false) -> String {
    if incompleta { return L("No pude medir toda tu voz todavía. Cierra esta hoja y vuelve a abrirla en un momento.") }
    guard let v, let p else { return L("Midiendo tu voz…") }
    if v.sinVoz { return L("Tu voz casi no se oye en esta grabación: no hay pausas que acortar.") }
    if p.pausas == 0 { return L("No hay pausas de más de \(nombreLargoSilencios(minimo)) en lo que sale en el video.") }
    if silenciosVaciarian(p) { return L("Cortar las pausas dejaría el video vacío: mejor acelerarlas.") }
    let pausas = p.pausas == 1 ? L("1 pausa") : L("\(p.pausas) pausas")
    return L("\(pausas), \(formatoDuracion(p.enPausas)) en total. El video pasa de \(formatoDuracion(p.antes)) a \(formatoDuracion(p.despues)).")
}

/// El aviso al acortar: "17 pausas aceleradas: el video pasa de 6:03 a 4:32".
func avisoSilencios(_ p: PrevisionSilencios, _ a: AccionSilencios) -> String {
    let hecho = a == .acelerar ? (p.pausas == 1 ? L("acelerada") : L("aceleradas")) : (p.pausas == 1 ? L("cortada") : L("cortadas"))
    let pausas = p.pausas == 1 ? L("1 pausa") : L("\(p.pausas) pausas")
    return L("\(pausas) \(hecho): el video pasa de \(formatoDuracion(p.antes)) a \(formatoDuracion(p.despues))")
}
