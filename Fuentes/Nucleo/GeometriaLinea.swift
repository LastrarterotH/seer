import Foundation

// Geometría de la línea de tiempo: qué hay bajo un punto y cómo se mueve el cabezal. Lógica pura. Toda conversión entre
// puntos y tiempo pasa por `VistaLinea` (`x`/`t` en segundos de la grabación, `xFinal`/`tFinal` en el eje): aquí no hay
// otra fórmula. Con mapa el eje es el video final, así que "fuera de la línea" se mide en ese eje: `t(_:)` acota a la
// grabación y no sirve para saber si el puntero pasó del final.

/// Qué hay bajo el puntero en una barra. `.bloque` y `.borde` son de los bloques libres (zooms, tramos) y de la cámara.
enum GolpeBarra: Equatable { case nada, pedazo(Int), limite(Int), recorteInicio, recorteFinal, bloque(Int), borde(Int, inicio: Bool) }

enum ZonaLinea: Equatable { case regla, barra(Int), nada }

/// `y` medido desde arriba del área de la línea de tiempo: [0, alturaRegla) es la regla; después, cada barra con su alto.
func zonaLinea(y: Double, altosBarras: [Double], alturaRegla: Double = 28) -> ZonaLinea {
    guard y >= 0 else { return .nada }
    if y < alturaRegla { return .regla }
    var tope = alturaRegla
    for (i, alto) in altosBarras.enumerated() {
        tope += alto
        if y < tope { return .barra(i) }
    }
    return .nada
}

/// Qué hay bajo `x` en una fila de pedazos. Primero los bordes (a menos de `umbral` pt; gana el más cercano, y en un
/// empate el primero): el de 0 da `.recorteInicio`, el de la duración `.recorteFinal`, el que separa i de i + 1
/// `.limite(i)`. Si no, `.pedazo(i)` del que contiene `vista.t(x)`; fuera de [0, largo del eje), `.nada`. Con mapa los bordes
/// de un pedazo cortado caen en la misma unión que su vecino: gana el primero (el del pedazo que se ve a la izquierda, o el
/// recorte del comienzo), y `vista.t(x)` nunca cae en un cortado.
func golpePedazos(x: Double, pedazos: [Pedazo], vista: VistaLinea, umbral: Double = 6) -> GolpeBarra {
    guard let ultimo = pedazos.last else { return .nada }
    var mejor: (golpe: GolpeBarra, distancia: Double)?
    func candidato(_ t: Double, _ g: GolpeBarra) {
        let d = abs(vista.x(t) - x)
        guard d < umbral else { return }
        if let m = mejor, m.distancia <= d { return }
        mejor = (g, d)
    }
    candidato(0, .recorteInicio)
    for i in pedazos.indices.dropLast() { candidato(pedazos[i].fin, .limite(i)) }
    candidato(ultimo.fin, .recorteFinal)
    if let m = mejor { return m.golpe }
    let tf = vista.tFinal(x)
    guard tf >= 0, tf < vista.largo(ultimo.fin) else { return .nada }
    let t = vista.aGrabacion(tf)
    guard let i = pedazos.firstIndex(where: { t >= $0.inicio && t < $0.fin }) else { return .nada }
    return .pedazo(i)
}

/// Bloques libres (zooms, tramos): primero los bordes a menos de `umbral` pt (gana el final si el bloque mide más de
/// 2·umbral o si x está en su mitad derecha, como la maqueta), después el cuerpo, que en un bloque de menos de
/// `anchoMinimo` pt se toca en `anchoMinimo` pt centrados. Fuera de todo: .nada. Un bloque entero dentro de un corte
/// (`VistaLinea.seVe`) no se toca: no se ve.
func golpeBloques(x: Double, bloques: [(inicio: Double, fin: Double)], vista: VistaLinea, umbral: Double = 6,
                  anchoMinimo: Double = 0) -> GolpeBarra {
    var mejor: (golpe: GolpeBarra, distancia: Double)?
    for (i, b) in bloques.enumerated() where vista.seVe(inicio: b.inicio, fin: b.fin) {
        let xa = vista.x(b.inicio), xb = vista.x(b.fin)
        let da = abs(x - xa), db = abs(x - xb)
        // Dentro de un bloque, el borde más cercano; si empatan, el final. Cada bloque da a lo sumo un candidato.
        let (d, alInicio) = da < db ? (da, true) : (db, false)
        guard d < umbral else { continue }
        // Un bloque de más de 2·umbral no tiene los dos bordes a la vez; uno estrecho se reparte por mitades.
        if let m = mejor, m.distancia <= d { continue }
        mejor = (.borde(i, inicio: alInicio), d)
    }
    if let m = mejor { return m.golpe }
    for (i, b) in bloques.enumerated() where vista.seVe(inicio: b.inicio, fin: b.fin) {
        let xa = vista.x(b.inicio), xb = vista.x(b.fin)
        let medio = (xa + xb) / 2, mitad = max(xb - xa, anchoMinimo) / 2
        if x >= medio - mitad, x <= medio + mitad { return .bloque(i) }
    }
    return .nada
}

/// Bloques seguidos (cámara): un límite interno a menos de `umbral` da .limite(i); si no, .bloque(i) del que contiene
/// vista.t(x); fuera de [0, largo del eje], .nada. Un bloque entero dentro de un corte no se toca, ni sus límites.
func golpeSeguidos(x: Double, bloques: [(inicio: Double, fin: Double)], vista: VistaLinea, umbral: Double = 6) -> GolpeBarra {
    guard let ultimo = bloques.last else { return .nada }
    func seVe(_ i: Int) -> Bool { vista.seVe(inicio: bloques[i].inicio, fin: bloques[i].fin) }
    var mejor: (i: Int, distancia: Double)?
    for i in bloques.indices.dropLast() where seVe(i) && seVe(i + 1) {
        let d = abs(vista.x(bloques[i].fin) - x)
        guard d < umbral else { continue }
        if let m = mejor, m.distancia <= d { continue }
        mejor = (i, d)
    }
    if let m = mejor { return .limite(m.i) }
    let tf = vista.tFinal(x)
    guard tf >= 0, tf <= vista.largo(ultimo.fin) else { return .nada }
    let t = vista.aGrabacion(tf)
    let i = bloques.firstIndex { t >= $0.inicio && t < $0.fin } ?? (t >= ultimo.inicio ? bloques.count - 1 : nil)
    guard let i, seVe(i) else { return .nada }
    return .bloque(i)
}

enum RotuloZoom: Equatable { case completo(String), nivelConIcono(String), nivel(String), ninguno }

/// "2× · sigue al mouse" (`formatoNivel` + " · " + `nombreModo`) si cabe con 20 pt de aire; si no, el nivel con el ícono
/// del modo (34 pt de aire); si no, el nivel solo (20 pt); si no, nada.
func rotuloZoom(_ z: BloqueZoom, ancho: Double, anchoDe: (String) -> Double) -> RotuloZoom {
    let nivel = formatoNivel(z.nivel)
    let completo = nivel + " · " + nombreModo(z.modo)
    let w = anchoDe(nivel)
    if anchoDe(completo) + 20 <= ancho { return .completo(completo) }
    if w + 34 <= ancho { return .nivelConIcono(nivel) }
    if w + 20 <= ancho { return .nivel(nivel) }
    return .ninguno
}

/// El rótulo de un bloque de cámara que cabe con 20 pt de aire (12 pt semibold, el ancho lo mide `anchoDe`): "Grande",
/// "Esquina inferior der." y si no "Esquina", "Oculta". nil si ninguno cabe. `ancho` es lo que queda para el texto.
func rotuloCamara(_ p: PosicionCamara, ancho: Double, anchoDe: (String) -> Double) -> String? {
    let opciones: [String]
    switch p {
    case .grande: opciones = [L("Grande")]
    case .oculta: opciones = [L("Oculta")]
    case .esquina(let e): opciones = [L("Esquina \(nombreEsquina(e))"), L("Esquina")]
    }
    return opciones.first { anchoDe($0) + 20 <= ancho }
}

private func alCuadro(_ t: Double, fps: Int) -> Double { (t * Double(fps)).rounded() / Double(fps) }

/// El tiempo del recorrido: `vista.t(x)` redondeado al cuadro; nil fuera de [0, largo del eje] (con mapa, pasado el final
/// del video final). Siempre en segundos de la grabación, acotado a `duracion`.
func tiempoBajoPuntero(x: Double, vista: VistaLinea, duracion: Double, fps: Int) -> Double? {
    let tf = vista.tFinal(x)
    guard tf >= 0, tf <= vista.largo(duracion) else { return nil }
    return min(alCuadro(vista.aGrabacion(tf), fps: fps), duracion)
}

/// El cabezal que fija un clic o un arrastre en la regla: el mismo cuadro que `tiempoBajoPuntero`, pero fuera del área se
/// queda en 0 o en la duración (arrastrar más allá del borde no suelta el cabezal). Con mapa, en el primer o el último
/// cuadro que se ve: `vista.t(x)` ya no sale de lo que queda en el video final.
func tiempoCabezalEn(x: Double, vista: VistaLinea, duracion: Double, fps: Int) -> Double {
    min(max(alCuadro(vista.t(x), fps: fps), 0), duracion)
}

/// La barra de 2 pt al pie de la regla: dónde está lo que se ve dentro del total, con el mismo margen que las barras.
/// nil si todo está a la vista. El total es el largo del eje (el del video final con mapa), como `t0` y `visible`.
func porcionVisible(_ v: VistaLinea, duracion: Double) -> (x: Double, ancho: Double)? {
    let util = max(v.ancho - 2 * VistaLinea.margen, 1)
    let duracion = v.largo(duracion)
    guard duracion > 0, v.visible < duracion * (1 - 1e-6) else { return nil }
    return (VistaLinea.margen + v.t0 / duracion * util, v.visible / duracion * util)
}

/// ← → (`.cuadros(n)`) y ⇧← ⇧→ (`.segundos(n)`): el cabezal al cuadro más cercano más n cuadros o n segundos, dentro de
/// [0, duración]. Otras acciones: nil. Con `mapa` los cuadros y los segundos son del video final, como la regla y el reloj:
/// el paso se da en ese tiempo y vuelve a la grabación con `aGrabacion`, así el cabezal cruza una unión de un paso y nunca
/// se queda quieto sobre lo cortado.
func moverCabezal(_ t: Double, _ a: AccionTecla, fps: Int, duracion: Double, mapa: MapaTiempo? = nil) -> Double? {
    let paso: Int
    switch a {
    case .cuadros(let n): paso = n
    case .segundos(let n): paso = n * fps
    default: return nil
    }
    let f = Double(fps)
    guard let mapa else { return min(max(((t * f).rounded() + Double(paso)) / f, 0), duracion) }
    let cuadro = (mapa.aFinal(t) * f).rounded() + Double(paso)
    return min(mapa.aGrabacion(min(max(cuadro / f, 0), mapa.duracionFinal)), duracion)
}

/// El pedazo que contiene el tiempo de `x`, sin umbral de borde (el doble clic y el menú actúan sobre el pedazo bajo el
/// puntero aunque esté pegado a un límite). Pasa por `golpePedazos`, como el resto de los golpes.
func pedazoBajo(x: Double, pedazos: [Pedazo], vista: VistaLinea) -> Int? {
    if case .pedazo(let i) = golpePedazos(x: x, pedazos: pedazos, vista: vista, umbral: 0) { return i }
    return nil
}

/// El tiempo que pide el arrastre del límite entre el pedazo i y el i + 1 con el puntero en `x`. Sin mapa es `vista.t(x)`.
/// Con mapa se cuenta desde el inicio del pedazo i, a su velocidad: lo de antes no cambia mientras se arrastra, así el
/// límite queda bajo el puntero aunque más allá haya un corte (que entonces se recupera) u otra velocidad. Un pedazo i
/// cortado no ocupa lugar: ahí vale `vista.t(x)`.
func tiempoDeLimite(_ i: Int, x: Double, pedazos: [Pedazo], vista: VistaLinea) -> Double {
    guard vista.mapa != nil, pedazos.indices.contains(i), !pedazos[i].cortado else { return vista.t(x) }
    let p = pedazos[i]
    return p.inicio + (vista.tFinal(x) - vista.aFinal(p.inicio)) * p.velocidad
}

/// El inicio de un bloque que se arrastra del cuerpo: a `agarre` pt a la izquierda del puntero (`agarre` = x del puntero
/// menos x del inicio al agarrarlo). Se guarda en puntos y no en segundos: con mapa un segundo no mide lo mismo en todas
/// partes, y así el bloque sigue al puntero aunque cruce un corte o un tramo a otra velocidad.
func inicioArrastrado(x: Double, agarre: Double, vista: VistaLinea) -> Double {
    vista.t(x - agarre)
}

/// `x` cae dentro del rango marcado (bordes incluidos), medido en puntos con `VistaLinea.x`.
func rangoBajo(x: Double, inicio: Double, fin: Double, vista: VistaLinea) -> Bool {
    x >= vista.x(inicio) && x <= vista.x(fin)
}

/// Los marcadores de la grabación que no se borraron, por tiempo. Guardan su tiempo de grabación y se dibujan por el mapa
/// de la línea: uno que cae en un tramo acelerado queda sobre ese pedazo, y uno que cae en un corte, en su unión.
func marcadoresVisibles(_ e: Eventos, _ p: Proyecto) -> [Marcador] {
    let borrados = Set(p.marcadoresBorrados ?? [])
    return (e.marcadores ?? []).filter { !borrados.contains($0.id) }.sorted { ($0.t, $0.id) < ($1.t, $1.id) }
}

/// El marcador cuyo golpe cubre `x`: de `antes` pt a la izquierda del asta a `despues` pt a la derecha, así entra el
/// banderín de 7 pt que va a la derecha del asta. Si caen varios, el de asta más cercana (el primero en un empate); nil
/// si no hay.
func golpeMarcador(x: Double, marcadores: [Marcador], vista: VistaLinea, antes: Double = 4, despues: Double = 9) -> Marcador? {
    var mejor: (m: Marcador, distancia: Double)?
    for m in marcadores {
        let dx = x - vista.x(m.t)
        guard dx >= -antes, dx <= despues else { continue }
        let d = abs(dx)
        if let b = mejor, b.distancia <= d { continue }
        mejor = (m, d)
    }
    return mejor?.m
}
