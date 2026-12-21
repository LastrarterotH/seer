import Foundation

// Operaciones puras de edición sobre `Proyecto.contenido` y la pila de deshacer.
// Suponen el contenido normalizado y no hacen nada si está vacío. Todas lo devuelven normalizado
// (aplicar `normalizarContenido` no lo cambia) y ninguna deja un pedazo de menos de `minimo` (6 cuadros).

private let tolerancia = 1e-9

/// Divide el pedazo que contiene `t` si las dos mitades conservan `minimo`.
private func dividirArreglo(_ c: inout [Pedazo], en t: Double, minimo: Double) -> Bool {
    guard t.isFinite, let i = c.firstIndex(where: { t > $0.inicio && t < $0.fin }) else { return false }
    guard t - c[i].inicio >= minimo - tolerancia, c[i].fin - t >= minimo - tolerancia else { return false }
    var segunda = c[i]
    segunda.inicio = t
    c[i].fin = t
    c.insert(segunda, at: i + 1)
    return true
}

/// Lleva `t` a un borde del contenido: divide si se puede; si no, usa el borde más cercano del pedazo.
private func ajustarCorte(_ c: inout [Pedazo], _ t: Double, minimo: Double) -> Double {
    guard let ultimo = c.last else { return t }
    let t = min(max(t, 0), ultimo.fin)
    for p in c {
        if abs(t - p.inicio) <= tolerancia { return p.inicio }
        if t > p.inicio && t < p.fin {
            if dividirArreglo(&c, en: t, minimo: minimo) { return t }
            return t - p.inicio <= p.fin - t ? p.inicio : p.fin
        }
    }
    return ultimo.fin
}

extension Proyecto {
    static let cuadrosMinimos = 6

    private func minimo(_ fps: Int) -> Double { Double(Proyecto.cuadrosMinimos) / Double(max(fps, 1)) }
    private func medio(_ fps: Int) -> Double { 0.5 / Double(max(fps, 1)) }

    /// false (sin cambios) si alguna de las dos mitades quedaría con menos de `minimo` o t está fuera de (0, duración).
    /// Las dos mitades heredan todo.
    @discardableResult
    mutating func dividir(en t: Double, fps: Int) -> Bool {
        guard !contenido.isEmpty else { return false }
        return dividirArreglo(&contenido, en: t, minimo: minimo(fps))
    }

    mutating func alternarCorte(_ i: Int) {
        guard contenido.indices.contains(i) else { return }
        contenido[i].cortado.toggle()
    }

    /// Divide en a y b y aplica `cambio` a lo de adentro. Si dividir no puede porque cae a menos de `minimo`
    /// de un borde, usa ese borde. Un rango de menos de medio cuadro no cambia nada.
    private mutating func sobreRango(desde a: Double, hasta b: Double, fps: Int, _ cambio: (inout Pedazo) -> Void) {
        guard !contenido.isEmpty, a.isFinite, b.isFinite else { return }
        let (a, b) = (min(a, b), max(a, b))
        guard b - a >= medio(fps) - tolerancia else { return }
        var c = contenido
        let ia = ajustarCorte(&c, a, minimo: minimo(fps))
        let ib = ajustarCorte(&c, b, minimo: minimo(fps))
        guard ib - ia > tolerancia else { return }
        for k in c.indices where c[k].inicio >= ia - tolerancia && c[k].fin <= ib + tolerancia { cambio(&c[k]) }
        contenido = c
    }

    mutating func cortarRango(desde a: Double, hasta b: Double, fps: Int) {
        sobreRango(desde: a, hasta: b, fps: fps) { $0.cortado = true }
    }

    /// Cambia la velocidad del rango. Lo cortado sigue cortado: la línea de tiempo muestra el video final (el corte es una
    /// costura) y un corte oculto no debe reaparecer porque el rango marcado lo cruce.
    mutating func velocidadRango(desde a: Double, hasta b: Double, _ v: Double, fps: Int) {
        guard v.isFinite else { return }
        let v = min(max(v, Pedazo.velocidadMinima), Pedazo.velocidadMaxima)
        sobreRango(desde: a, hasta: b, fps: fps) { $0.velocidad = v }
    }

    /// Acortar silencios: deja el rango a `v` como mínimo. Lo cortado sigue cortado y sin tocar (si se recupera, vuelve a
    /// su velocidad), y lo que ya iba más rápido queda como estaba.
    mutating func acelerarRango(desde a: Double, hasta b: Double, aLoMenos v: Double, fps: Int) {
        guard v.isFinite else { return }
        let v = min(max(v, Pedazo.velocidadMinima), Pedazo.velocidadMaxima)
        sobreRango(desde: a, hasta: b, fps: fps) { p in
            if !p.cortado && p.velocidad < v { p.velocidad = v }
        }
    }

    /// Mueve el borde entre i e i+1; cada vecino conserva `minimo`.
    mutating func moverLimite(_ i: Int, a t: Double, fps: Int) {
        guard t.isFinite, i >= 0, i + 1 < contenido.count else { return }
        let bajo = contenido[i].inicio + minimo(fps), alto = contenido[i + 1].fin - minimo(fps)
        guard bajo <= alto else { return }
        let nuevo = min(max(t, bajo), alto)
        contenido[i].fin = nuevo
        contenido[i + 1].inicio = nuevo
    }

    /// Corre el pedazo `delta` segundos; los vecinos absorben y conservan `minimo`. false en el primero y el último.
    @discardableResult
    mutating func moverPedazo(_ i: Int, en delta: Double, fps: Int) -> Bool {
        guard delta.isFinite, i >= 1, i + 1 < contenido.count else { return false }
        let bajo = contenido[i - 1].inicio + minimo(fps) - contenido[i].inicio
        let alto = contenido[i + 1].fin - minimo(fps) - contenido[i].fin
        guard bajo <= 0, alto >= 0 else { return false }
        let d = min(max(delta, bajo), alto)
        contenido[i].inicio += d
        contenido[i].fin += d
        contenido[i - 1].fin = contenido[i].inicio
        contenido[i + 1].inicio = contenido[i].fin
        return true
    }

    /// Corta lo anterior a `t` (el final es simétrico). La interfaz lo aplica sobre la copia del comienzo del arrastre.
    mutating func recortarComienzo(hasta t: Double, fps: Int) {
        guard t.isFinite, let primero = contenido.first else { return }
        let m = minimo(fps)
        if !primero.cortado {
            let tt = min(t, primero.fin - m)
            guard tt >= m - tolerancia else { return }
            guard dividirArreglo(&contenido, en: tt, minimo: m) else { return }
            contenido[0].cortado = true
            contenido[1].cortado = false
        } else {
            guard contenido.count > 1 else { return }
            let tt = min(t, contenido[1].fin - m)
            if tt < m - tolerancia {
                contenido.removeFirst()
                contenido[0].inicio = 0
            } else {
                contenido[0].fin = tt
                contenido[1].inicio = tt
            }
        }
    }

    mutating func recortarFinal(desde t: Double, fps: Int) {
        guard t.isFinite, let ultimo = contenido.last else { return }
        let m = minimo(fps), dur = ultimo.fin
        if !ultimo.cortado {
            let tt = max(t, ultimo.inicio + m)
            guard dur - tt >= m - tolerancia else { return }
            guard dividirArreglo(&contenido, en: tt, minimo: m) else { return }
            contenido[contenido.count - 1].cortado = true
            contenido[contenido.count - 2].cortado = false
        } else {
            let n = contenido.count
            guard n > 1 else { return }
            let tt = max(t, contenido[n - 2].inicio + m)
            if dur - tt < m - tolerancia {
                contenido.removeLast()
                contenido[contenido.count - 1].fin = dur
            } else {
                contenido[n - 2].fin = tt
                contenido[n - 1].inicio = tt
            }
        }
    }

    /// Limita a `Pedazo.velocidadMinima…velocidadMaxima`; ignora NaN e infinito.
    mutating func cambiarVelocidad(_ i: Int, _ v: Double) {
        guard v.isFinite, contenido.indices.contains(i) else { return }
        contenido[i].velocidad = min(max(v, Pedazo.velocidadMinima), Pedazo.velocidadMaxima)
    }

    mutating func cambiarSonido(_ i: Int, _ s: SonidoPedazo) {
        guard contenido.indices.contains(i) else { return }
        contenido[i].sonido = s
    }

    /// Como `moverLimite(i - 1, …)`; ignora i == 0.
    mutating func fijarInicio(_ i: Int, _ t: Double, fps: Int) {
        guard i >= 1 else { return }
        moverLimite(i - 1, a: t, fps: fps)
    }

    /// Como `moverLimite(i, …)`; ignora el último.
    mutating func fijarFin(_ i: Int, _ t: Double, fps: Int) {
        moverLimite(i, a: t, fps: fps)
    }
}

/// Las velocidades de un toque: el menú del pedazo (T10) y los botones de la fila (T11) usan esta lista y no otra.
let velocidadesRapidas: [Double] = [0.5, 0.75, 1, 1.5, 2, 4, 8, 16]

struct PilaDeshacer {
    private(set) var atras: [Proyecto] = [], adelante: [Proyecto] = []
    var puedeDeshacer: Bool { !atras.isEmpty }
    var puedeRehacer: Bool { !adelante.isEmpty }

    /// Si son iguales no hace nada; un registro nuevo vacía `adelante`.
    mutating func registrar(antes: Proyecto, despues: Proyecto) {
        guard antes != despues else { return }
        atras.append(antes)
        adelante.removeAll()
    }

    mutating func deshacer(actual: Proyecto) -> Proyecto? {
        guard let previo = atras.popLast() else { return nil }
        adelante.append(actual)
        return previo
    }

    mutating func rehacer(actual: Proyecto) -> Proyecto? {
        guard let siguiente = adelante.popLast() else { return nil }
        atras.append(actual)
        return siguiente
    }
}
