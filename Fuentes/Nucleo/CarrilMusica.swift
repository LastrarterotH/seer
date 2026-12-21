import Foundation
import CoreGraphics

// La pista de Música de la línea de tiempo (Seer 1.4): dónde cae cada cosa, qué se agarra con el mouse y cómo se dibuja su
// onda. Lógica pura, con pruebas; la pinta y la mueve `BarraMusica` (App).
//
// La música suena sobre el video final: su archivo empieza en el segundo 0 del video y no se corta con el contenido. Por
// eso aquí todo va en segundos del video final, salvo los bordes de los tramos, que se guardan en segundos de la grabación
// (como los de Voz y Apps) para que sigan a lo que se ve si después se corta o se acelera algo antes.

/// Las alturas del carril, en puntos desde arriba de la barra (la maqueta: `geoMus`). El bloque va de `y0` a `y0 + h`; la
/// línea del volumen pedido está en `y100` al 100 %, sube hasta `y200` al 200 % y baja hasta `y000` en silencio.
enum GeometriaMusica {
    static let alto = 48.0
    static let y0 = 6.0, h = 36.0
    static let medio = 24.0
    static let y200 = 9.0, y100 = 18.0, y000 = 38.0

    /// La altura de la línea para un volumen pedido `g` (1 = 100 %), en un punto entero.
    static func y(_ g: Double) -> Double { yFina(g).rounded() }

    /// Lo mismo sin redondear: para los puntos intermedios de un pedazo curvo de la línea.
    static func yFina(_ g: Double) -> Double {
        guard g.isFinite else { return y100 }
        return g <= 1 ? y100 + (1 - max(g, 0)) * (y000 - y100) : y100 - (min(g, 2) - 1) * (y100 - y200)
    }
}

/// Un tramo de Música como se ve en la línea: `indice` es el suyo en `MusicaProyecto.tramos`; los bordes y los fundidos van
/// en segundos del video final.
struct TramoMusicaEnLinea: Equatable {
    var indice: Int
    var inicio, fin: Double
    var volumen: Double
    var entrada, salida: Double
    /// Lleva el aro de su Entrada y el de su Salida: el fundido se nota (`Envolvente.fundidoSeNota`). Al 100 % no hay
    /// fundido que mover, y tampoco donde lo tapa entero un vecino.
    var aroEntrada = true, aroSalida = true
}

/// Los tramos que se ven, en orden. Uno que queda entero dentro de un corte no ocupa lugar y no entra. `pedido` es
/// `pedidoMusica` de la misma receta: dice qué fundidos se notan.
func tramosMusicaEnLinea(_ tramos: [TramoAudio], vista: VistaLinea, pedido: Envolvente? = nil) -> [TramoMusicaEnLinea] {
    tramos.enumerated().compactMap { i, t in
        let a = vista.aFinal(t.inicio), b = vista.aFinal(t.fin)
        guard b - a >= 1e-6 else { return nil }
        let f = fundidos(de: t, carril: .musica)
        var en = TramoMusicaEnLinea(indice: i, inicio: a, fin: b, volumen: t.volumen, entrada: f.entrada, salida: f.salida)
        let final = TramoFinal(inicio: a, fin: b, valor: t.volumen, entrada: max(f.entrada, 1e-3), salida: max(f.salida, 1e-3))
        en.aroEntrada = pedido?.fundidoSeNota(final, entrada: true) ?? (t.volumen != 1)
        en.aroSalida = pedido?.fundidoSeNota(final, entrada: false) ?? (t.volumen != 1)
        return en
    }
}

/// Lo que pide la persona en cada instante del video final (los tramos con sus fundidos por la entrada y la salida de toda
/// la música), sin la bajada bajo la voz: es la línea de la pista.
func pedidoMusica(_ receta: MusicaProyecto, mapa: MapaTiempo) -> Envolvente {
    Envolvente(curva: [], tramosMusica: receta.tramos, entrada: receta.entrada, salida: receta.salida, mapa: mapa)
}

/// Dónde quiebra la línea, en segundos del video final, ordenados y sin repetir: las dos puntas, el fin de la entrada, el
/// comienzo de la salida y los quiebres de los tramos (`Envolvente.quiebresDeTramos`). `pedido` es `pedidoMusica`.
func quiebresMusica(_ pedido: Envolvente) -> [Double] {
    let duracion = pedido.duracionTotal
    let q = [0, duracion, pedido.entradaTotal, duracion - pedido.salidaTotal] + pedido.quiebresDeTramos()
    var vistos: [Double] = []
    for t in q.map({ min(max($0, 0), max(duracion, 0)) }).sorted() where vistos.last.map({ t - $0 > 1e-9 }) ?? true { vistos.append(t) }
    return vistos
}

/// Los puntos de la línea, en puntos de la barra: uno por quiebre, con la `x` y la `y` en un punto entero (una recta
/// horizontal de 2 pt se pinta nítida). Entre dos quiebres la línea es una recta, salvo donde la entrada o la salida de toda
/// la música pisa la rampa de un tramo: ahí es una curva y lleva un punto cada 3 pt, sin redondear, corregido para que
/// empalme con sus dos extremos.
func puntosLineaMusica(_ quiebres: [Double], pedido: (Double) -> Double, x: (Double) -> Double) -> [CGPoint] {
    var puntos: [CGPoint] = []
    var anterior: (t: Double, g: Double, x: Double, y: Double)?
    for t in quiebres {
        let g = pedido(t)
        let actual = (t: t, g: g, x: x(t).rounded(), y: GeometriaMusica.y(g))
        if let a = anterior, actual.x - a.x > 6, abs(pedido((a.t + t) / 2) - (a.g + g) / 2) > 0.004 {
            let n = Int(((actual.x - a.x) / 3).rounded(.up))
            let da = a.y - GeometriaMusica.yFina(a.g), db = actual.y - GeometriaMusica.yFina(g)
            for k in 1..<n {
                let f = Double(k) / Double(n)
                puntos.append(CGPoint(x: a.x + (actual.x - a.x) * f,
                                      y: GeometriaMusica.yFina(pedido(a.t + (t - a.t) * f)) + da + (db - da) * f))
            }
        }
        puntos.append(CGPoint(x: actual.x, y: actual.y))
        anterior = actual
    }
    return puntos
}

/// Lo que hay bajo el puntero en la pista de Música.
enum GolpeMusica: Equatable {
    case nada
    /// El aro de la Entrada o de la Salida de un tramo.
    case fundido(Int, entrada: Bool)
    /// El aro de la entrada o de la salida de toda la música.
    case punta(entrada: Bool)
    case borde(Int, inicio: Bool)
    /// La línea de un tramo o su pastilla: tirar hacia arriba o hacia abajo le cambia el volumen.
    case linea(Int)
    case cuerpo(Int)
    /// La línea dentro del rango marcado: tirar de ella crea el tramo.
    case lineaRango
    /// La línea donde no hay tramo: el trecho libre que va de `inicio` a `fin` (segundos del video final). Tirar de ella
    /// lo vuelve un tramo.
    case lineaLibre(inicio: Double, fin: Double)
}

/// El trecho sin tramo que contiene `tf`, en segundos del video final: del fin del tramo anterior (o 0) al comienzo del
/// siguiente (o `duracion`). nil dentro de un tramo o fuera de la música. `tramos` van en orden.
func trechoLibreEnLinea(_ tf: Double, tramos: [TramoMusicaEnLinea], duracion: Double) -> (inicio: Double, fin: Double)? {
    guard tf.isFinite, tf >= 0, tf <= duracion else { return nil }
    var inicio = 0.0, fin = duracion
    for t in tramos {
        if t.fin <= tf { inicio = max(inicio, t.fin) }
        else if t.inicio >= tf { fin = min(fin, t.inicio); break }
        else { return nil }
    }
    return fin > inicio ? (inicio, fin) : nil
}

/// `x` en puntos del área de barras, `y` desde arriba de la barra. Primero los aros (7 pt a la redonda; van sobre la línea),
/// después los bordes de los tramos (4 pt) y su interior: a 5 pt de la línea o sobre la pastilla es la línea; lo demás, el
/// cuerpo. Con un rango marcado, a 5 pt de la línea dentro de él es `lineaRango`; en el resto de la música, `lineaLibre`.
/// Un tramo lleva aro solo donde su fundido se nota (`aroEntrada`, `aroSalida`). `rango` y `duracion` van en segundos del
/// video final; `pedido` es `Envolvente.pedido(en:)` de la receta.
func golpeMusica(x: Double, y: Double, tramos: [TramoMusicaEnLinea], entrada: Double, salida: Double,
                 rango: (inicio: Double, fin: Double)?, pastillas: [Int: CGRect], pedido: (Double) -> Double,
                 vista: VistaLinea, duracion: Double) -> GolpeMusica {
    func cerca(_ tf: Double) -> Bool { abs(x - vista.xFinal(tf)) <= 7 && abs(y - GeometriaMusica.y(pedido(tf))) <= 7 }
    for t in tramos {
        if t.aroEntrada, cerca(max(0, t.inicio - t.entrada)) { return .fundido(t.indice, entrada: true) }
        if t.aroSalida, cerca(min(duracion, t.fin + t.salida)) { return .fundido(t.indice, entrada: false) }
    }
    if cerca(entrada) { return .punta(entrada: true) }
    if cerca(duracion - salida) { return .punta(entrada: false) }
    for t in tramos {
        let xa = vista.xFinal(t.inicio), xb = vista.xFinal(t.fin)
        if abs(x - xa) <= 4 { return .borde(t.indice, inicio: true) }
        if abs(x - xb) <= 4 { return .borde(t.indice, inicio: false) }
        guard x > xa, x < xb else { continue }
        if abs(y - GeometriaMusica.y(pedido(vista.tFinal(x)))) <= 5 { return .linea(t.indice) }
        if let p = pastillas[t.indice], p.contains(CGPoint(x: x, y: y)) { return .linea(t.indice) }
        return .cuerpo(t.indice)
    }
    if let r = rango {
        let tf = vista.tFinal(x)
        if tf >= r.inicio, tf <= r.fin, abs(y - GeometriaMusica.y(pedido(tf))) <= 5 { return .lineaRango }
    }
    let tf = vista.tFinal(x)
    if abs(y - GeometriaMusica.y(pedido(tf))) <= 5, let libre = trechoLibreEnLinea(tf, tramos: tramos, duracion: duracion) {
        return .lineaLibre(inicio: libre.inicio, fin: libre.fin)
    }
    return .nada
}

/// El puntero de cada parte: los aros y los bordes estiran de lado, la línea sube y baja, el cuerpo es mano.
func cursorMusica(_ g: GolpeMusica) -> CursorLinea {
    switch g {
    case .fundido, .punta, .borde: return .estirar
    case .linea, .lineaRango, .lineaLibre: return .subirBajar
    case .cuerpo: return .mano
    case .nada: return .flecha
    }
}

/// La altura (0…1) de cada columna de la onda de la música: el pico del archivo por lo que va a sonar ahí respecto de su
/// volumen normal en una pausa (`relativa`, 1 en una pausa al 100 %), con la curva de la maqueta (potencia 0,75 y 1,25 de
/// holgura), que deja ver también lo que suena bajo. `tf0` y `paso` van en segundos del video final, que son los del archivo.
func ondaMusica(picos: [UInt8], desde tf0: Double, paso: Double, columnas: Int, relativa: (Double) -> Double) -> [Double] {
    let crudas = columnasOnda([FuenteOnda(picos: picos, enVideo: 0, recorte: 0)], desde: tf0, paso: paso, columnas: columnas)
    return crudas.enumerated().map { k, pico in
        let g = relativa(tf0 + (Double(k) + 0.5) * paso)
        guard g.isFinite, g > 0 else { return 0 }
        return min(1, pow(pico * g, 0.75) * 1.25)
    }
}

// MARK: Textos

/// La punta mientras se tira de la línea: "Volumen" y "70 %" (o "0 %, silencio").
func puntaVolumenMusica(_ v: Double) -> (texto: String, detalle: String) { (L("Volumen"), formatoPorcentaje(v)) }

/// "1,0 s": un fundido, siempre con un decimal.
func formatoFundido(_ s: Double) -> String {
    let d = s.isFinite ? Int((max(s, 0) * 10).rounded()) : 0
    return "\(d / 10)\(Idioma.coma)\(d % 10) s"
}

/// La punta mientras se arrastra el aro de un tramo: "Entrada" o "Salida" y sus segundos.
func puntaFundidoTramo(entrada: Bool, _ s: Double) -> (texto: String, detalle: String) {
    (entrada ? L("Entrada") : L("Salida"), formatoFundido(s))
}

/// La punta mientras se arrastra el aro de una punta de la música.
func puntaFundidoMusica(entrada: Bool, _ s: Double) -> (texto: String, detalle: String) {
    (entrada ? L("La música entra en") : L("La música sale en"), formatoFundido(s))
}

let ayudaEntradaTramo = L("Cuánto tarda la música en llegar a este volumen")
let ayudaSalidaTramo = L("Cuánto tarda la música en volver a su volumen normal")
let ayudaEntradaMusica = L("Cuánto tarda la música en aparecer al comienzo del video")
let ayudaSalidaMusica = L("Cuánto tarda la música en apagarse al final del video")
let ayudaRangoMusica = L("Tira de la línea hacia arriba o hacia abajo, o escribe un volumen. 0 % es silencio; 100 %, el volumen normal")
let ayudaCabeceraMusica = L("Elegir la música completa: su entrada y su salida")
/// La fila de la música completa: qué se hace en la pista.
let ayudaFilaMusica = L("Tira de la línea para subir o bajar el volumen. Para cambiar solo una parte, divide con C o con doble clic")
/// El botón Dividir de esa fila.
let ayudaDividirMusica = L("Parte la música en el cabezal: después tira de la línea de cada parte para subirle o bajarle el volumen")
/// La etiqueta de la cabecera de la pista para VoiceOver: "Música, Jazz de café".
func etiquetaCabeceraMusica(estilo: String, primera: Bool) -> String {
    let base = primera ? L("Audio, Música") : L("Música")
    return estilo.isEmpty ? base : "\(base), \(estilo)"
}
