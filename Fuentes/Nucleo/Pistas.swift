import Foundation

/// Pista de posiciones del mouse ordenada por tiempo; consultas por búsqueda binaria.
/// Nunca interpola a través de un empalme (`Eventos.empalmes`): la grabación no tiene muestras en la pausa, y entre la última
/// de antes y la primera de después el mouse no pasó por el medio. Antes del empalme vale la última de antes; desde él, la
/// primera de después (posición y forma).
struct PistaMouse {
    let muestras: [MuestraMouse]
    /// Ordenados, en el tiempo de las muestras.
    let empalmes: [Double]

    init(muestras: [MuestraMouse], empalmes: [Double] = []) {
        self.muestras = muestras
        self.empalmes = empalmes.sorted()
    }

    /// Índice de la última muestra con t <= instante, o nil si el instante es anterior a todas.
    private func indice(en t: Double) -> Int? {
        var lo = 0, hi = muestras.count
        while lo < hi {
            let medio = (lo + hi) / 2
            if muestras[medio].t <= t { lo = medio + 1 } else { hi = medio }
        }
        return lo == 0 ? nil : lo - 1
    }

    /// El primer empalme en (a, b], si lo hay.
    private func empalme(entre a: Double, _ b: Double) -> Double? {
        var lo = 0, hi = empalmes.count   // el primero > a
        while lo < hi {
            let medio = (lo + hi) / 2
            if empalmes[medio] <= a { lo = medio + 1 } else { hi = medio }
        }
        return lo < empalmes.count && empalmes[lo] <= b ? empalmes[lo] : nil
    }

    func posicion(en t: Double) -> CGPoint {
        guard let primera = muestras.first, let ultima = muestras.last else { return .zero }
        guard let i = indice(en: t) else { return CGPoint(x: primera.x, y: primera.y) }
        if i >= muestras.count - 1 { return CGPoint(x: ultima.x, y: ultima.y) }
        let a = muestras[i], b = muestras[i + 1]
        if !empalmes.isEmpty, let e = empalme(entre: a.t, b.t) {
            let m = t < e ? a : b
            return CGPoint(x: m.x, y: m.y)
        }
        let d = b.t - a.t
        let k = d > 0 ? (t - a.t) / d : 0
        return CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)
    }

    func forma(en t: Double) -> FormaCursor {
        guard let primera = muestras.first else { return .flecha }
        guard let i = indice(en: t) else { return primera.forma }
        if !empalmes.isEmpty, i + 1 < muestras.count, let e = empalme(entre: muestras[i].t, muestras[i + 1].t), t >= e {
            return muestras[i + 1].forma
        }
        return muestras[i].forma
    }
}

/// Resorte críticamente amortiguado que persigue la pista cruda. Cada paso usa la solución
/// exacta (forma cerrada) con el objetivo fijo durante el paso, así nunca se pasa del objetivo.
/// `empalmes` (segundos de la grabación, los de `Eventos.empalmes`) son cortes secos: el objetivo y la pista que sale no
/// interpolan a través de ellos (`PistaMouse`) y en el primer paso con t >= un empalme la posición toma la primera muestra de después y la velocidad
/// vuelve a 0, en los dos ejes; así el cursor no se desliza entre los dos lados de una pausa. Los que no pasan de la primera
/// muestra no cambian nada.
func suavizar(_ muestras: [MuestraMouse], frecuencia: Double, paso: Double = 1.0 / 240, empalmes: [Double] = []) -> PistaMouse {
    guard let primera = muestras.first, let ultima = muestras.last else { return PistaMouse(muestras: []) }
    let cortes = empalmes.filter { $0 > primera.t }.sorted()
    let cruda = PistaMouse(muestras: muestras, empalmes: cortes)
    let w = 2 * Double.pi * frecuencia
    let decaimiento = exp(-w * paso)
    var x = primera.x, y = primera.y, vx = 0.0, vy = 0.0
    let pasos = max(0, Int(((ultima.t - primera.t) / paso).rounded(.down)))
    var siguienteCorte = 0
    var salida: [MuestraMouse] = []
    salida.reserveCapacity(pasos + 1)
    func avanzar(_ pos: inout Double, _ vel: inout Double, objetivo: Double) {
        let e = pos - objetivo
        let c = vel + w * e
        pos = objetivo + (e + c * paso) * decaimiento
        vel = (vel - w * c * paso) * decaimiento
    }
    for i in 0...pasos {
        let t = primera.t + Double(i) * paso
        let objetivo = cruda.posicion(en: t)
        if siguienteCorte < cortes.count, t >= cortes[siguienteCorte] {
            x = objetivo.x; y = objetivo.y; vx = 0; vy = 0
            while siguienteCorte < cortes.count, cortes[siguienteCorte] <= t { siguienteCorte += 1 }
        }
        salida.append(MuestraMouse(t: t, x: x, y: y, forma: cruda.forma(en: t)))
        avanzar(&x, &vx, objetivo: objetivo.x)
        avanzar(&y, &vy, objetivo: objetivo.y)
    }
    // La suavizada tampoco interpola a través del empalme: entre el último paso de antes y el primero de después no hay
    // un deslizamiento de un paso.
    return PistaMouse(muestras: salida, empalmes: cortes)
}

func frecuenciaCursor(suavizado: Double) -> Double { 14 - 11 * suavizado }

/// Opacidad del cursor: se oculta tras 2 s sin actividad (baja en 0,3 s) y reaparece en 0,15 s.
struct PistaOpacidad {
    private let pista: PistaMouse
    private let tamano: CGSize
    private let ocultarQuieto: Bool
    private var tiempos: [Double] = []   // instantes de actividad, ordenados
    private var niveles: [Double] = []   // nivel de opacidad justo antes de cada actividad

    private static let espera = 2.0, caida = 0.3, subida = 0.15, umbral = 2.0

    /// `empalmes`: la posición con que se mira si el cursor está fuera del área no interpola a través de ellos (`PistaMouse`).
    init(muestras: [MuestraMouse], clics: [Clic], tamanoPuntos: CGSize, ocultarQuieto: Bool, empalmes: [Double] = []) {
        pista = PistaMouse(muestras: muestras, empalmes: empalmes)
        tamano = tamanoPuntos
        self.ocultarQuieto = ocultarQuieto
        guard ocultarQuieto else { return }
        var actividad: [Double] = []
        if var activa = muestras.first {
            actividad.append(activa.t)
            for s in muestras.dropFirst() where hypot(s.x - activa.x, s.y - activa.y) > Self.umbral {
                actividad.append(s.t)
                activa = s
            }
        }
        actividad.append(contentsOf: clics.map { $0.t })
        actividad.sort()
        for a in actividad {
            if let p = tiempos.last, let nivelP = niveles.last {
                niveles.append(Self.nivel(desde: a - p, base: nivelP))
            } else {
                niveles.append(1)   // antes de la primera actividad el cursor ya se ve: sin parpadeo
            }
            tiempos.append(a)
        }
    }

    /// Opacidad a `desde` segundos de una actividad que arrancó con nivel `base`.
    private static func nivel(desde: Double, base: Double) -> Double {
        desde < espera ? min(1, base + desde / subida) : nivelCaida(desde)
    }

    private static func nivelCaida(_ quieto: Double) -> Double {
        quieto < espera ? 1 : max(0, 1 - (quieto - espera) / caida)
    }

    func opacidad(en t: Double) -> Double {
        guard !pista.muestras.isEmpty else { return 0 }
        let p = pista.posicion(en: t)
        if p.x < 0 || p.y < 0 || p.x > tamano.width || p.y > tamano.height { return 0 }
        guard ocultarQuieto else { return 1 }
        var lo = 0, hi = tiempos.count
        while lo < hi {
            let medio = (lo + hi) / 2
            if tiempos[medio] <= t { lo = medio + 1 } else { hi = medio }
        }
        guard lo > 0 else { return 1 }
        return Self.nivel(desde: t - tiempos[lo - 1], base: niveles[lo - 1])
    }
}

/// `progreso` es la fracción x del pulso, de 0 a 1.
struct Pulso: Equatable { var centro: CGPoint; var radio: Double; var opacidad: Double; var progreso = 0.0 }

/// Pulsos vivos en t (solo clics que bajan; 0,45 s, fin exclusivo). Requiere clics ordenados por t.
func pulsos(en t: Double, clics: [Clic]) -> [Pulso] {
    let duracion = 0.45
    var lo = 0, hi = clics.count
    while lo < hi {   // primer clic con t > instante - duración
        let medio = (lo + hi) / 2
        if clics[medio].t > t - duracion { hi = medio } else { lo = medio + 1 }
    }
    var salida: [Pulso] = []
    var i = max(0, lo - 1)
    while i < clics.count, clics[i].t <= t {
        let c = clics[i]
        i += 1
        guard c.baja, t - c.t < duracion, t >= c.t else { continue }
        let x = (t - c.t) / duracion
        salida.append(Pulso(centro: CGPoint(x: c.x, y: c.y), radio: 30 * (1 - pow(1 - x, 3)), opacidad: 0.55 * (1 - x), progreso: x))
    }
    return salida
}

/// El tramo de la vuelta en tiempo del video final: empieza en `inicio` y llega en `fin`; después queda la pausa.
/// Dura `min(1,2, 0,4·D)` s y termina `min(0,12, 0,1·D)` s antes del final.
func tramoVuelta(duracionFinal d: Double) -> (inicio: Double, fin: Double) {
    let fin = d - min(0.12, 0.1 * d)
    return (inicio: fin - min(1.2, 0.4 * d), fin: fin)
}

/// Las muestras con la vuelta al punto de partida. Se mide en el tiempo del video final: dura `min(1,2, 0,4·D)` s y
/// termina `min(0,12, 0,1·D)` s antes del final. Parte de la posición cruda al empezar la vuelta y llega a la del primer
/// instante del video final. Sin muestras o con D = 0 devuelve las mismas.
func conVueltaAlInicio(_ muestras: [MuestraMouse], mapa: MapaTiempo) -> [MuestraMouse] {
    let d = mapa.duracionFinal
    guard let ultima = muestras.last, d > 0 else { return muestras }
    let (inicio, fin) = tramoVuelta(duracionFinal: d)
    let duracion = fin - inicio
    let cruda = PistaMouse(muestras: muestras)
    let tInicio = mapa.aGrabacion(inicio)
    let desde = cruda.posicion(en: tInicio)
    let destino = cruda.posicion(en: mapa.aGrabacion(0))
    var salida = muestras.filter { $0.t < tInicio }
    var i = 0
    while true {
        let tf = inicio + Double(i) / 120
        if tf >= fin - 1e-9 { break }
        let u = (tf - inicio) / duracion
        let k = u * u * (3 - 2 * u)
        salida.append(MuestraMouse(t: mapa.aGrabacion(tf), x: desde.x + (destino.x - desde.x) * k,
                                   y: desde.y + (destino.y - desde.y) * k, forma: .flecha))
        i += 1
    }
    let tFin = mapa.aGrabacion(fin)
    salida.append(MuestraMouse(t: tFin, x: destino.x, y: destino.y, forma: .flecha))
    if ultima.t > tFin { salida.append(MuestraMouse(t: ultima.t, x: destino.x, y: destino.y, forma: .flecha)) }
    return salida
}

/// Decisión 8: la pista suavizada no se toca hasta el final de la vuelta (`fin` de `tramoVuelta`); desde ahí se mezcla con el
/// destino con un paso suave (smoothstep) que llega a la mitad de la pausa final y se queda ahí. Así el cursor termina exacto aunque el
/// suavizado sea alto. Si la pista termina antes de la llegada, suma una muestra en el destino en ese instante.
func asentarAlFinal(_ pista: PistaMouse, destino: CGPoint, mapa: MapaTiempo) -> PistaMouse {
    let d = mapa.duracionFinal
    guard let ultima = pista.muestras.last, d > 0 else { return pista }
    let fin = tramoVuelta(duracionFinal: d).fin
    let llegada = fin + (d - fin) / 2
    let tFin = mapa.aGrabacion(fin)
    var salida = pista.muestras.filter { $0.t < tFin }
    var i = 0
    while true {
        let tf = fin + Double(i) / 240
        if tf >= llegada - 1e-9 { break }
        let u = (tf - fin) / (llegada - fin)
        let k = u * u * (3 - 2 * u)
        let t = mapa.aGrabacion(tf)
        let p = pista.posicion(en: t)
        salida.append(MuestraMouse(t: t, x: p.x + (destino.x - p.x) * k, y: p.y + (destino.y - p.y) * k, forma: pista.forma(en: t)))
        i += 1
    }
    let tLlegada = mapa.aGrabacion(llegada)
    salida.append(MuestraMouse(t: tLlegada, x: destino.x, y: destino.y, forma: pista.forma(en: tLlegada)))
    if ultima.t > tLlegada { salida.append(MuestraMouse(t: ultima.t, x: destino.x, y: destino.y, forma: ultima.forma)) }
    return PistaMouse(muestras: salida, empalmes: pista.empalmes)
}
