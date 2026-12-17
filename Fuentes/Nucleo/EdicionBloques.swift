import Foundation

// Operaciones puras de edición sobre los bloques de Zoom y de Cámara de `Proyecto` (diseño 3.4 y 3.6).
// Mínimo de un bloque = 6 cuadros (`Proyecto.cuadrosMinimos`); las comparaciones usan 1e-9 de tolerancia.

private let tolerancia = 1e-9

private func limitar(_ x: Double, _ bajo: Double, _ alto: Double) -> Double { min(max(x, bajo), alto) }

extension Proyecto {
    static let nivelZoomMinimo = 1.1, nivelZoomMaximo = 4.0, transicionMaxima = 2.0, duracionZoomNuevo = 3.0

    private func minimoBloque(_ fps: Int) -> Double { Double(Proyecto.cuadrosMinimos) / Double(max(fps, 1)) }

    // MARK: Zoom

    /// Z: nivel `nivelZoom`, .sigueMouse, `.tocado`, transición por defecto; de t a min(t + 3, inicio del zoom
    /// siguiente, duracion). nil sin cambios si t cae en [inicio, fin) de un zoom o si no caben 6 cuadros.
    /// Devuelve el índice del nuevo; los zooms quedan ordenados por inicio.
    @discardableResult
    mutating func agregarZoom(en t: Double, duracion: Double, fps: Int) -> Int? {
        guard t.isFinite, duracion.isFinite, t >= 0 else { return nil }
        if zooms.contains(where: { t >= $0.inicio - tolerancia && t < $0.fin - tolerancia }) { return nil }
        let siguiente = zooms.filter { $0.inicio > t }.map(\.inicio).min() ?? .infinity
        let fin = min(t + Proyecto.duracionZoomNuevo, siguiente, duracion)
        guard fin - t >= minimoBloque(fps) - tolerancia else { return nil }
        let nuevo = BloqueZoom(inicio: t, fin: fin, nivel: nivelZoom, modo: .sigueMouse, origen: .tocado)
        let i = zooms.firstIndex { $0.inicio > t } ?? zooms.count
        zooms.insert(nuevo, at: i)
        return i
    }

    /// Si `agregarZoom(en:)` sumaría un bloque en t, sin cambiar nada: activa "Agregar zoom aquí" en el menú de la barra.
    func cabeZoom(en t: Double, duracion: Double, fps: Int) -> Bool {
        var copia = self
        return copia.agregarZoom(en: t, duracion: duracion, fps: fps) != nil
    }

    mutating func quitarZoom(_ i: Int) {
        guard zooms.indices.contains(i) else { return }
        zooms.remove(at: i)
    }

    /// El bloque entero, sin pisar a sus vecinos ni salir de [0, duracion]; queda `.tocado` si se movió.
    mutating func moverZoom(_ i: Int, aInicio t: Double, duracion: Double) {
        guard zooms.indices.contains(i), t.isFinite else { return }
        let largo = zooms[i].fin - zooms[i].inicio
        let bajo = i > 0 ? zooms[i - 1].fin : 0
        let alto = (i + 1 < zooms.count ? zooms[i + 1].inicio : duracion) - largo
        guard bajo <= alto + tolerancia else { return }
        let inicio = limitar(t, bajo, max(bajo, alto))
        guard inicio != zooms[i].inicio else { return }
        zooms[i].inicio = inicio
        zooms[i].fin = inicio + largo
        zooms[i].origen = .tocado
    }

    /// Un borde del zoom: queda a 6 cuadros o más del otro y sin pisar a su vecino; el bloque queda `.tocado`.
    mutating func fijarBordeZoom(_ i: Int, inicio: Bool, a t: Double, duracion: Double, fps: Int) {
        guard zooms.indices.contains(i), t.isFinite else { return }
        let m = minimoBloque(fps)
        if inicio {
            let bajo = i > 0 ? zooms[i - 1].fin : 0, alto = zooms[i].fin - m
            guard bajo <= alto + tolerancia else { return }
            zooms[i].inicio = limitar(t, bajo, max(bajo, alto))
        } else {
            let bajo = zooms[i].inicio + m, alto = i + 1 < zooms.count ? zooms[i + 1].inicio : duracion
            guard bajo <= alto + tolerancia else { return }
            zooms[i].fin = limitar(t, bajo, max(bajo, alto))
        }
        zooms[i].origen = .tocado
    }

    /// Limita nivel a 1,1…4 y transición a 0…2; ignora NaN e infinito; queda `.tocado` si algo cambió.
    mutating func cambiarZoom(_ i: Int, nivel: Double? = nil, modo: ModoZoom? = nil, transicion: Double? = nil) {
        guard zooms.indices.contains(i) else { return }
        let antes = zooms[i]
        if let n = nivel, n.isFinite { zooms[i].nivel = limitar(n, Proyecto.nivelZoomMinimo, Proyecto.nivelZoomMaximo) }
        if let m = modo { zooms[i].modo = m }
        if let t = transicion, t.isFinite { zooms[i].transicion = limitar(t, 0, Proyecto.transicionMaxima) }
        if zooms[i] != antes { zooms[i].origen = .tocado }
    }

    /// Decisión 5: copia nivel y transición del zoom i a todos y fija `nivelZoom`; el origen no cambia.
    mutating func aplicarZoomATodos(desde i: Int) {
        guard zooms.indices.contains(i) else { return }
        let nivel = zooms[i].nivel, transicion = zooms[i].transicion
        for k in zooms.indices { zooms[k].nivel = nivel; zooms[k].transicion = transicion }
        nivelZoom = nivel
    }

    /// Limita al rango; los `.automatico` toman el nivel y los tocados se quedan como están.
    mutating func cambiarNivelPorDefecto(_ n: Double) {
        guard n.isFinite else { return }
        let nivel = limitar(n, Proyecto.nivelZoomMinimo, Proyecto.nivelZoomMaximo)
        nivelZoom = nivel
        for k in zooms.indices where zooms[k].origen == .automatico { zooms[k].nivel = nivel }
    }

    /// Apagar quita los `.automatico`; encender suma `zoomsAutomaticos(clics:duracion:)` con nivel `nivelZoom` y
    /// `.automatico`, salvo los que pisan un zoom que quedó. Alterna `zoomAutomatico`.
    mutating func alternarZoomAutomatico(clics: [Clic], duracion: Double) {
        if zoomAutomatico {
            zooms.removeAll { $0.origen == .automatico }
            zoomAutomatico = false
            return
        }
        let quedan = zooms
        for var nuevo in zoomsAutomaticos(clics: clics, duracion: duracion) {
            if quedan.contains(where: { nuevo.inicio < $0.fin && $0.inicio < nuevo.fin }) { continue }
            nuevo.nivel = nivelZoom
            nuevo.origen = .automatico
            zooms.append(nuevo)
        }
        zooms.sort { $0.inicio < $1.inicio }
        zoomAutomatico = true
    }

    // MARK: Cámara (bloques seguidos de 0 a la duración)

    /// Divide el bloque que contiene t (siempre hay uno: van seguidos sin huecos). false si una mitad queda bajo el mínimo.
    @discardableResult
    mutating func dividirCamara(en t: Double, fps: Int) -> Bool {
        guard t.isFinite, let i = camara.firstIndex(where: { t > $0.inicio && t < $0.fin }) else { return false }
        let m = minimoBloque(fps)
        guard t - camara[i].inicio >= m - tolerancia, camara[i].fin - t >= m - tolerancia else { return false }
        var segundo = camara[i]
        segundo.inicio = t
        camara[i].fin = t
        camara.insert(segundo, at: i + 1)
        return true
    }

    /// Por qué `dividirCamara(en: t)` no dividió: en un borde ya hay una división; dentro de un bloque, una de las dos
    /// partes quedaría bajo el mínimo de 6 cuadros.
    func avisoSinDividirCamara(en t: Double) -> AvisoEditor {
        camara.contains { t > $0.inicio && t < $0.fin } ? .camaraMuyCerca : .yaDividido
    }

    /// El anterior se estira hasta su fin; si es el primero, el siguiente empieza en 0. false con un solo bloque.
    @discardableResult
    mutating func quitarCamara(_ i: Int) -> Bool {
        guard camara.count > 1, camara.indices.contains(i) else { return false }
        if i > 0 { camara[i - 1].fin = camara[i].fin } else { camara[1].inicio = camara[0].inicio }
        camara.remove(at: i)
        return true
    }

    /// El borde entre i e i + 1; cada vecino conserva el mínimo.
    mutating func moverLimiteCamara(_ i: Int, a t: Double, fps: Int) {
        guard t.isFinite, i >= 0, i + 1 < camara.count else { return }
        let m = minimoBloque(fps)
        let bajo = camara[i].inicio + m, alto = camara[i + 1].fin - m
        guard bajo <= alto + tolerancia else { return }
        let nuevo = limitar(t, bajo, max(bajo, alto))
        camara[i].fin = nuevo
        camara[i + 1].inicio = nuevo
    }

    /// Corre el bloque `delta` segundos; los vecinos absorben y conservan el mínimo. false en el primero y el último.
    @discardableResult
    mutating func moverBloqueCamara(_ i: Int, en delta: Double, fps: Int) -> Bool {
        guard delta.isFinite, i >= 1, i + 1 < camara.count else { return false }
        let m = minimoBloque(fps)
        let bajo = camara[i - 1].inicio + m - camara[i].inicio
        let alto = camara[i + 1].fin - m - camara[i].fin
        guard bajo <= tolerancia, alto >= -tolerancia else { return false }
        let d = limitar(delta, min(bajo, 0), max(alto, 0))
        camara[i].inicio += d
        camara[i].fin += d
        camara[i - 1].fin = camara[i].inicio
        camara[i + 1].inicio = camara[i].fin
        return true
    }

    /// Limita la transición a 0…2; ignora NaN e infinito.
    mutating func cambiarCamara(_ i: Int, posicion: PosicionCamara? = nil, transicion: Double? = nil) {
        guard camara.indices.contains(i) else { return }
        if let p = posicion { camara[i].posicion = p }
        if let t = transicion, t.isFinite { camara[i].transicion = limitar(t, 0, Proyecto.transicionMaxima) }
    }
}

// MARK: Tramos de volumen de Audio (diseño 3.7; los usa la envolvente de `Envolvente.swift`)

/// Arrastre vertical: v − dy/alto (alto = 100 %), en 0…2, al 1 %. Hacia arriba (dy negativo) sube.
func volumenPorArrastre(inicial: Double, dy: Double, alto: Double) -> Double {
    guard inicial.isFinite, dy.isFinite, alto.isFinite, alto > 0 else { return limitarVolumen(inicial) }
    return limitarVolumen(inicial - dy / alto)
}

/// 0…2 y al 1 %; NaN e infinito dan 1.
private func limitarVolumen(_ v: Double) -> Double {
    guard v.isFinite else { return 1 }
    return (limitar(v, 0, Proyecto.volumenMaximo) * 100).rounded() / 100
}

/// Decisión 19: el tramo en el video final, de `aFinal(inicio)` a `aFinal(fin)`; nil si queda entero dentro de un corte.
func rangoDeEscucha(_ t: TramoAudio, mapa: MapaTiempo) -> ClosedRange<Double>? {
    let a = mapa.aFinal(t.inicio), b = mapa.aFinal(t.fin)
    return b - a > tolerancia ? a...b : nil
}

extension Proyecto {
    static let volumenMaximo = 2.0

    func tramos(_ c: Carril) -> [TramoAudio] {
        switch c {
        case .voz: return audio.voz
        case .apps: return audio.apps
        case .musica: return audio.musica?.tramos ?? []
        }
    }

    private mutating func conTramos<R>(_ c: Carril, _ cambio: (inout [TramoAudio]) -> R) -> R {
        switch c {
        case .voz: return cambio(&audio.voz)
        case .apps: return cambio(&audio.apps)
        case .musica:
            // Sin receta no hay pista de Música: el cambio corre sobre una lista vacía y no queda nada.
            guard audio.musica != nil else { var ninguno: [TramoAudio] = []; return cambio(&ninguno) }
            return cambio(&audio.musica!.tramos)
        }
    }

    /// Un tramo de a a b con ese volumen; recorta o parte los que pisa (decisión 3) y descarta los restos de menos de 6
    /// cuadros. nil (sin cambios) si el nuevo mide menos de 6 cuadros (decisión 2). Devuelve su índice; quedan ordenados.
    @discardableResult
    mutating func ponerTramo(_ c: Carril, desde a: Double, hasta b: Double, volumen: Double, fps: Int) -> Int? {
        guard a.isFinite, b.isFinite, volumen.isFinite else { return nil }
        let (a, b) = (min(a, b), max(a, b))
        let m = minimoBloque(fps)
        guard a >= 0, b - a >= m - tolerancia else { return nil }
        if c == .musica, audio.musica == nil { return nil }          // sin música no hay pista donde ponerlo
        return conTramos(c) { tramos in
            var resultado: [TramoAudio] = []
            for t in tramos {
                guard t.inicio < b - tolerancia, t.fin > a + tolerancia else { resultado.append(t); continue }
                if a - t.inicio >= m - tolerancia { var izq = t; izq.fin = a; resultado.append(izq) }
                if t.fin - b >= m - tolerancia { var der = t; der.inicio = b; resultado.append(der) }
            }
            let nuevo = TramoAudio(inicio: a, fin: b, volumen: limitarVolumen(volumen))
            let i = resultado.firstIndex { $0.inicio > a } ?? resultado.count
            resultado.insert(nuevo, at: i)
            tramos = resultado
            return i
        }
    }

    mutating func quitarTramo(_ c: Carril, _ i: Int) {
        conTramos(c) { if $0.indices.contains(i) { $0.remove(at: i) } }
    }

    /// El tramo entero, sin pisar a sus vecinos ni salir de [0, duracion].
    mutating func moverTramo(_ c: Carril, _ i: Int, aInicio t: Double, duracion: Double) {
        guard t.isFinite else { return }
        conTramos(c) { z in
            guard z.indices.contains(i) else { return }
            let largo = z[i].fin - z[i].inicio
            let bajo = i > 0 ? z[i - 1].fin : 0
            let alto = (i + 1 < z.count ? z[i + 1].inicio : duracion) - largo
            guard bajo <= alto + tolerancia else { return }
            let inicio = limitar(t, bajo, max(bajo, alto))
            z[i].inicio = inicio
            z[i].fin = inicio + largo
        }
    }

    /// Un borde del tramo: queda a 6 cuadros o más del otro y sin pisar a su vecino.
    mutating func fijarBordeTramo(_ c: Carril, _ i: Int, inicio: Bool, a t: Double, duracion: Double, fps: Int) {
        guard t.isFinite else { return }
        let m = minimoBloque(fps)
        conTramos(c) { z in
            guard z.indices.contains(i) else { return }
            if inicio {
                let bajo = i > 0 ? z[i - 1].fin : 0, alto = z[i].fin - m
                guard bajo <= alto + tolerancia else { return }
                z[i].inicio = limitar(t, bajo, max(bajo, alto))
            } else {
                let bajo = z[i].inicio + m, alto = i + 1 < z.count ? z[i + 1].inicio : duracion
                guard bajo <= alto + tolerancia else { return }
                z[i].fin = limitar(t, bajo, max(bajo, alto))
            }
        }
    }

    /// 0…2, al 1 %; ignora NaN e infinito.
    mutating func cambiarVolumen(_ c: Carril, _ i: Int, _ v: Double) {
        guard v.isFinite else { return }
        conTramos(c) { if $0.indices.contains(i) { $0[i].volumen = limitarVolumen(v) } }
    }

    /// Decisión 20: un tramo con sonido pasa a 0 %; uno en silencio vuelve al 100 %.
    mutating func alternarSilencio(_ c: Carril, _ i: Int) {
        conTramos(c) { if $0.indices.contains(i) { $0[i].volumen = $0[i].volumen == 0 ? 1 : 0 } }
    }

    /// La Entrada o la Salida de un tramo de Música: 0,1 a 10 s, al décimo; ignora NaN e infinito.
    mutating func fijarFundidoTramo(_ c: Carril, _ i: Int, entrada: Bool, a s: Double) {
        guard s.isFinite else { return }
        let v = alDecimoDeSegundo(limitar(s, MusicaProyecto.fundidoTramoMinimo, MusicaProyecto.fundidoTramoMaximo))
        conTramos(c) { z in
            guard z.indices.contains(i) else { return }
            if entrada { z[i].entrada = v } else { z[i].salida = v }
        }
    }

    // MARK: Dividir la música

    /// El trecho de la pista de Música sin tramo que contiene `t`: del fin del tramo anterior (o 0) al comienzo del
    /// siguiente (o `duracion`). Suena al 100 % y se comporta como una parte más: tirar de su línea lo vuelve un tramo.
    /// nil si `t` cae dentro de un tramo, fuera de la grabación o no hay música.
    func trechoLibreMusica(en t: Double, duracion: Double) -> (inicio: Double, fin: Double)? {
        guard let receta = audio.musica, t.isFinite, t >= 0, t <= duracion else { return nil }
        var inicio = 0.0, fin = duracion
        for z in receta.tramos {
            if z.fin <= t + tolerancia { inicio = max(inicio, z.fin) }
            else if z.inicio >= t - tolerancia { fin = min(fin, z.inicio); break }
            else { return nil }
        }
        return fin - inicio > tolerancia ? (inicio, fin) : nil
    }

    /// Divide la música en `t`. Dentro de un tramo lo parte en dos con el mismo volumen y los mismos fundidos; en un trecho
    /// libre deja dos tramos al 100 %, uno a cada lado (un tramo al 100 % no cambia cómo suena: solo marca la parte). Cada
    /// parte necesita al menos 6 cuadros. Devuelve el índice del tramo que empieza en `t`.
    mutating func dividirMusica(en t: Double, duracion: Double, fps: Int) -> DivisionMusica {
        guard audio.musica != nil else { return .sinMusica }
        guard t.isFinite, t >= 0, t <= duracion else { return .muyCerca }
        let m = minimoBloque(fps)
        let libre = trechoLibreMusica(en: t, duracion: duracion)
        return conTramos(.musica) { z -> DivisionMusica in
            if let i = z.firstIndex(where: { $0.inicio < t - tolerancia && $0.fin > t + tolerancia }) {
                guard t - z[i].inicio >= m - tolerancia, z[i].fin - t >= m - tolerancia else { return .muyCerca }
                var derecha = z[i]
                derecha.inicio = t
                z[i].fin = t
                z.insert(derecha, at: i + 1)
                return .dividida(i + 1)
            }
            guard let libre, t - libre.inicio >= m - tolerancia, libre.fin - t >= m - tolerancia else { return .muyCerca }
            let i = z.firstIndex { $0.inicio >= libre.fin - tolerancia } ?? z.count
            z.insert(TramoAudio(inicio: t, fin: libre.fin, volumen: 1), at: i)
            z.insert(TramoAudio(inicio: libre.inicio, fin: t, volumen: 1), at: i)
            return .dividida(i + 1)
        }
    }

    /// Separa como parte propia lo que va de `a` a `b`: divide la música en los dos puntos, sin cambiar cómo suena. Donde
    /// ya hay un corte (o queda a menos de 6 cuadros de uno) no agrega otro. Devuelve el índice del tramo que quedó en medio
    /// del rango; nil si el rango mide menos de 6 cuadros o no hay música.
    mutating func separarMusica(desde a: Double, hasta b: Double, duracion: Double, fps: Int) -> Int? {
        guard audio.musica != nil, a.isFinite, b.isFinite else { return nil }
        let (a, b) = (max(0, min(a, b)), min(duracion, max(a, b)))
        guard b - a >= minimoBloque(fps) - tolerancia else { return nil }
        _ = dividirMusica(en: a, duracion: duracion, fps: fps)
        _ = dividirMusica(en: b, duracion: duracion, fps: fps)
        let medio = (a + b) / 2
        return tramos(.musica).firstIndex { $0.inicio <= medio && $0.fin >= medio }
    }

    /// El tramo `i` y el que le sigue se tocan: entre los dos hay un corte, no un trecho libre.
    func tramosPegados(_ c: Carril, _ i: Int) -> Bool {
        let z = tramos(c)
        return i >= 0 && i + 1 < z.count && abs(z[i].fin - z[i + 1].inicio) < 1e-6
    }

    /// Mueve el corte entre el tramo `i` y el que le sigue (pegados): uno crece lo que el otro se achica, y cada uno queda
    /// de 6 cuadros o más.
    mutating func moverCorteTramos(_ c: Carril, _ i: Int, a t: Double, fps: Int) {
        guard t.isFinite, tramosPegados(c, i) else { return }
        let m = minimoBloque(fps)
        conTramos(c) { z in
            let bajo = z[i].inicio + m, alto = z[i + 1].fin - m
            guard bajo <= alto + tolerancia else { return }
            let v = limitar(t, bajo, max(bajo, alto))
            z[i].fin = v
            z[i + 1].inicio = v
        }
    }

    /// La entrada o la salida de toda la música: 0 a 15 s, al décimo, sin pasar del largo del video final. Sin receta no
    /// hace nada; ignora NaN e infinito.
    mutating func fijarFundidoMusica(entrada: Bool, a s: Double, duracionFinal: Double) {
        guard s.isFinite, audio.musica != nil else { return }
        let tope = max(0, min(MusicaProyecto.fundidoPuntaMaximo, duracionFinal.isFinite ? duracionFinal : 0))
        let v = alDecimoDeSegundo(limitar(s, 0, tope))
        if entrada { audio.musica!.entrada = v } else { audio.musica!.salida = v }
    }
}

/// Lo que pasó al dividir la música (`Proyecto.dividirMusica`).
enum DivisionMusica: Equatable {
    /// Quedó dividida: el índice del tramo que empieza en el punto.
    case dividida(Int)
    /// A menos de 6 cuadros de otro corte, de un borde o de una punta.
    case muyCerca
    case sinMusica
}

/// Un décimo exacto de segundo: 1,3 + 0,1 da 1,4.
private func alDecimoDeSegundo(_ s: Double) -> Double { (s * 10).rounded() / 10 }

/// La Entrada y la Salida con que suena un tramo: las suyas o, si no las trae, las de su carril (Música 1 s; Voz y Apps la
/// rampa corta de siempre).
func fundidos(de t: TramoAudio, carril: Carril) -> (entrada: Double, salida: Double) {
    let porDefecto = carril == .musica ? MusicaProyecto.fundidoTramo : Envolvente.rampa
    return (t.entrada ?? porDefecto, t.salida ?? porDefecto)
}

/// Al tirar de la línea de un tramo de Música: 2 pt de mouse son 5 % (40 pt, 100 %), en pasos de 5 % y dentro de 0…2.
/// Hacia arriba (dy negativo) sube.
func volumenMusicaPorArrastre(inicial: Double, dy: Double) -> Double {
    guard inicial.isFinite, dy.isFinite else { return inicial.isFinite ? limitar(inicial, 0, Proyecto.volumenMaximo) : 1 }
    let pasos = ((inicial * 100 - dy * 2.5) / 5).rounded()
    return limitar(pasos * 5 / 100, 0, Proyecto.volumenMaximo)
}
