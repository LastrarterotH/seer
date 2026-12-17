import Foundation

// El volumen de un carril a lo largo del video final (tramos de volumen y ganancias de Emparejar) y el limitador que
// lo acompaña sobre 100 %. Lógica pura, con pruebas; la aplica el procesador de audio (ProcesadorAudio.swift).

/// Un tramo en segundos del video final, con su valor (volumen o ganancia, factor lineal).
/// `entrada` y `salida`: lo que tarda en llegar a `valor` antes de `inicio` y en volver a 1 después de `fin`.
struct TramoFinal: Equatable {
    var inicio, fin, valor: Double
    var entrada = Envolvente.rampa, salida = Envolvente.rampa
}

/// La curva de volumen de un carril en el tiempo del video final: así sirve a todas las pistas de composición de un
/// archivo (hay una por velocidad), que comparten ese tiempo.
struct Envolvente: Equatable {
    /// Lo que tardan los bordes de un tramo en subir o bajar, por fuera del tramo (diseño 3.4).
    static let rampa = 0.12
    /// El paso de una ganancia de Emparejar a la siguiente, centrado en el borde.
    static let rampaGanancia = 0.5
    /// Lo que tarda el audio en bajar a 0 antes de un empalme y en volver después: una V lineal, en segundos del video final.
    static let fundidoEmpalme = 0.02

    /// Ordenados por inicio, con los bordes pasados al video final (`MapaTiempo.aFinal`). Los que quedan de largo
    /// menor que 1e-6 (dentro de un corte) no entran.
    let tramos: [TramoFinal], ganancias: [TramoFinal]
    /// Algún valor sobre 1: hace falta el limitador. Se calcula una vez aquí: el tap lo lee en cada buffer y no puede
    /// reservar memoria en el hilo de audio.
    let superaUno: Bool
    /// Una curva por puntos (la ganancia de la música, `curvaMusica`), en segundos del video final: lineal entre puntos y
    /// constante fuera de ellos. nil en las envolventes de Voz y Apps.
    let curva: [PuntoCurva]?
    /// Los empalmes de las pausas (`Eventos.empalmes`) pasados al video final, ordenados. Los que caen en un pedazo cortado
    /// no se oyen y no entran, ni los que caen en el 0 del video final: antes de ellos no suena nada con qué chocar.
    let empalmes: [Double]
    /// La entrada y la salida de toda la pista (solo la música): sube de 0 a 1 en los primeros `entradaTotal` segundos del
    /// video final y baja a 0 en los últimos `salidaTotal`, que terminan en `duracionTotal`. 0: sin fundido.
    let entradaTotal: Double, salidaTotal: Double, duracionTotal: Double
    /// El resultado no pasa de 1 (la música: un tramo sobre 100 % sube la curva, pero nunca por encima del archivo).
    let tope: Bool
    /// Los tramos son de la pista de Música: cada uno con su Entrada y su Salida, y el paso entre dos vecinos va de aro a
    /// aro (`curvaTramosMusica`). false en Voz y Apps, que siguen con su rampa fija (`curvaTramosDeAudio`).
    let tramosDeMusica: Bool

    /// Solo la curva: sin tramos ni ganancias.
    init(curva: [PuntoCurva]) {
        tramos = []
        ganancias = []
        superaUno = false
        self.curva = curva
        empalmes = []
        entradaTotal = 0; salidaTotal = 0; duracionTotal = 0
        tope = false
        tramosDeMusica = false
    }

    /// La música: su curva bajo la voz por los tramos de volumen de su pista (cada uno con su Entrada y su Salida) y por
    /// la entrada y la salida de toda la música. Nunca pasa de 1, así que no pide limitador.
    init(curva: [PuntoCurva], tramosMusica: [TramoAudio], entrada: Double, salida: Double, mapa: MapaTiempo) {
        tramos = tramosMusica.compactMap { t -> TramoFinal? in
            let a = mapa.aFinal(t.inicio), b = mapa.aFinal(t.fin)
            guard b - a >= 1e-6 else { return nil }
            let f = fundidos(de: t, carril: .musica)
            return TramoFinal(inicio: a, fin: b, valor: t.volumen, entrada: max(f.entrada, 1e-3), salida: max(f.salida, 1e-3))
        }.sorted { $0.inicio < $1.inicio }
        ganancias = []
        superaUno = false
        self.curva = curva
        empalmes = []
        entradaTotal = max(0, entrada); salidaTotal = max(0, salida); duracionTotal = mapa.duracionFinal
        tope = true
        tramosDeMusica = true
    }

    /// `empalmes`, en segundos de la grabación: en cada uno el audio pasa por 0 con una V de `fundidoEmpalme` a cada lado,
    /// así el pegado de una pausa no suena a chasquido.
    init(tramos: [TramoAudio], ganancias: [GananciaVoz], mapa: MapaTiempo, empalmes: [Double] = []) {
        func enFinal(_ inicio: Double, _ fin: Double, _ valor: Double) -> TramoFinal? {
            let a = mapa.aFinal(inicio), b = mapa.aFinal(fin)
            return b - a >= 1e-6 ? TramoFinal(inicio: a, fin: b, valor: valor) : nil
        }
        self.tramos = tramos.compactMap { enFinal($0.inicio, $0.fin, $0.volumen) }.sorted { $0.inicio < $1.inicio }
        self.ganancias = ganancias.compactMap { enFinal($0.inicio, $0.fin, $0.ganancia) }.sorted { $0.inicio < $1.inicio }
        superaUno = self.tramos.contains { $0.valor > 1 } || self.ganancias.contains { $0.valor > 1 }
        curva = nil
        self.empalmes = empalmes.filter { !mapa.estaCortado($0) }.map { mapa.aFinal($0) }.filter { $0 > 0 }.sorted()
        entradaTotal = 0; salidaTotal = 0; duracionTotal = 0
        tope = false
        tramosDeMusica = false
    }

    /// Sin tramos, ganancias ni empalmes: el audio pasa tal cual.
    var neutra: Bool { tramos.isEmpty && ganancias.isEmpty && curva == nil && empalmes.isEmpty }

    /// El factor en `tf` (segundos del video final): la curva de los tramos por la de las ganancias, por la V de los
    /// empalmes si los hay (y por la de puntos, si la hay).
    func ganancia(en tf: Double) -> Double {
        var base = curvaTramos(tf) * curvaGanancias(tf)
        if !empalmes.isEmpty { base *= curvaEmpalmes(tf) }
        guard let curva else { return base }
        let g = base * Self.valor(de: curva, en: tf) * puntas(tf)
        return tope ? min(1, g) : g
    }

    /// Lo que piden los tramos y las puntas en `tf`, sin la curva ni las ganancias: la línea de la pista de Música.
    func pedido(en tf: Double) -> Double { curvaTramos(tf) * puntas(tf) }

    /// La entrada y la salida de toda la pista: manda la que esté más abajo. 1 sin fundidos.
    private func puntas(_ tf: Double) -> Double {
        var g = 1.0
        if entradaTotal > 0 { g = min(g, tf / entradaTotal) }
        if salidaTotal > 0 { g = min(g, (duracionTotal - tf) / salidaTotal) }
        return max(0, g)
    }

    /// Lineal entre puntos (búsqueda binaria), constante antes del primero y después del último; 1 sin puntos.
    private static func valor(de curva: [PuntoCurva], en tf: Double) -> Double {
        guard let primero = curva.first, let ultimo = curva.last else { return 1 }
        if tf <= primero.t { return primero.valor }
        if tf >= ultimo.t { return ultimo.valor }
        var bajo = 0, alto = curva.count
        while bajo < alto {
            let medio = (bajo + alto) / 2
            if curva[medio].t <= tf { bajo = medio + 1 } else { alto = medio }
        }
        let a = curva[bajo - 1], b = curva[bajo]
        return b.t > a.t ? a.valor + (b.valor - a.valor) * (tf - a.t) / (b.t - a.t) : b.valor
    }

    /// Índice del último elemento de `lista` con `inicio <= tf`, si lo hay.
    private static func ultimo(_ lista: [TramoFinal], hasta tf: Double) -> Int? {
        var bajo = 0, alto = lista.count
        while bajo < alto {
            let medio = (bajo + alto) / 2
            if lista[medio].inicio <= tf { bajo = medio + 1 } else { alto = medio }
        }
        return bajo > 0 ? bajo - 1 : nil
    }

    /// La V de los empalmes: 0 en cada uno y lineal hasta 1 a `fundidoEmpalme` de él; manda el más cercano, así dos empalmes
    /// juntos no se pisan. Sin reservar memoria: corre por muestra en el hilo de audio.
    private func curvaEmpalmes(_ tf: Double) -> Double {
        var bajo = 0, alto = empalmes.count   // el primero con empalme >= tf
        while bajo < alto {
            let medio = (bajo + alto) / 2
            if empalmes[medio] < tf { bajo = medio + 1 } else { alto = medio }
        }
        var distancia = Double.infinity
        if bajo < empalmes.count { distancia = empalmes[bajo] - tf }
        if bajo > 0 { distancia = min(distancia, tf - empalmes[bajo - 1]) }
        return min(1, distancia / Self.fundidoEmpalme)
    }

    private func curvaTramos(_ tf: Double) -> Double { tramosDeMusica ? curvaTramosMusica(tf) : curvaTramosDeAudio(tf) }

    /// El paso entre dos tramos de música vecinos cuando la Salida de `a` y la Entrada de `s` se pisan: una recta desde
    /// donde empieza a entrar `s` (su aro de Entrada) hasta donde termina de salir `a` (su aro de Salida), sin pasar de la
    /// mitad de cada tramo: así un tramo siempre llega a su valor y dos pasos nunca se pisan. Pegados o cerca, el volumen
    /// nunca salta. nil si no se pisan: cada uno sale y entra por su cuenta.
    private static func paso(_ a: TramoFinal, _ s: TramoFinal) -> (desde: Double, hasta: Double, de: Double, al: Double)? {
        let p = s.inicio - s.entrada, q = a.fin + a.salida
        guard p < q else { return nil }
        let desde = max(p, (a.inicio + a.fin) / 2), hasta = min(q, (s.inicio + s.fin) / 2)
        guard hasta > desde else { return nil }
        let de = desde <= a.fin ? a.valor : a.valor + (1 - a.valor) * (desde - a.fin) / a.salida
        let al = hasta >= s.inicio ? s.valor : 1 + (s.valor - 1) * (hasta - p) / s.entrada
        return (desde, hasta, de, al)
    }

    /// La música. Un tramo suelto vale su valor por dentro, llega a él durante su Entrada (antes de su borde) y vuelve a 1
    /// durante su Salida (después). Si la Salida de uno y la Entrada del siguiente se pisan, entre los dos va una sola recta
    /// (`paso`). Sin tramos, 1. Sin reservar memoria: corre por muestra en el hilo de audio.
    private func curvaTramosMusica(_ tf: Double) -> Double {
        guard !tramos.isEmpty else { return 1 }
        guard let i = Self.ultimo(tramos, hasta: tf) else {
            let s = tramos[0]                                    // antes del primero: su Entrada, o nada
            return tf > s.inicio - s.entrada ? 1 + (s.valor - 1) * (tf - (s.inicio - s.entrada)) / s.entrada : 1
        }
        let t = tramos[i]
        let siguiente = i + 1 < tramos.count ? tramos[i + 1] : nil
        let adelante = siguiente.flatMap { Self.paso(t, $0) }
        if let p = adelante, tf >= p.desde, tf <= p.hasta { return p.de + (p.al - p.de) * (tf - p.desde) / (p.hasta - p.desde) }
        if i > 0, let p = Self.paso(tramos[i - 1], t), tf >= p.desde, tf <= p.hasta {
            return p.de + (p.al - p.de) * (tf - p.desde) / (p.hasta - p.desde)
        }
        if tf <= t.fin { return t.valor }
        // Después del tramo y fuera de un paso: todavía saliendo de este, ya entrando al siguiente, o el volumen normal.
        if tf < t.fin + t.salida, adelante.map({ tf < $0.desde }) ?? true { return t.valor + (1 - t.valor) * (tf - t.fin) / t.salida }
        if let s = siguiente, tf > s.inicio - s.entrada { return 1 + (s.valor - 1) * (tf - (s.inicio - s.entrada)) / s.entrada }
        return 1
    }

    /// Dónde quiebra la curva de los tramos de música, en segundos del video final (sin ordenar): por tramo, el comienzo de
    /// su Entrada, sus dos bordes y el fin de su Salida; entre dos que se pisan, los dos extremos del paso en vez de lo que
    /// queda dentro de él. Entre dos quiebres seguidos la curva es una recta.
    func quiebresDeTramos() -> [Double] {
        var q: [Double] = []
        for (i, t) in tramos.enumerated() {
            if i > 0, let p = Self.paso(tramos[i - 1], t) {
                q.append(p.hasta)
                if p.hasta < t.inicio { q.append(t.inicio) }
            } else {
                q += [t.inicio - t.entrada, t.inicio]
            }
            if i + 1 < tramos.count, let p = Self.paso(t, tramos[i + 1]) {
                if p.desde > t.fin { q.append(t.fin) }
                q.append(p.desde)
            } else {
                q += [t.fin, t.fin + t.salida]
            }
        }
        return q
    }

    /// Voz y Apps. Dentro de un tramo, su valor. Entre dos tramos más cerca que la salida de uno más la entrada del otro, una
    /// recta de uno al otro (sin volver a 1); si no, cada uno sale y entra con su rampa por fuera y en el resto vale 1. Sin
    /// tramos, 1.
    private func curvaTramosDeAudio(_ tf: Double) -> Double {
        guard !tramos.isEmpty else { return 1 }
        let i = Self.ultimo(tramos, hasta: tf)
        if let i, tf <= tramos[i].fin { return tramos[i].valor }
        let anterior = i.map { tramos[$0] }
        let siguiente = (i ?? -1) + 1 < tramos.count ? tramos[(i ?? -1) + 1] : nil
        if let a = anterior, let s = siguiente {
            let h = s.inicio - a.fin
            if h < a.salida + s.entrada { return a.valor + (s.valor - a.valor) * (tf - a.fin) / h }
        }
        if let a = anterior, tf < a.fin + a.salida {
            return a.valor + (1 - a.valor) * (tf - a.fin) / a.salida
        }
        if let s = siguiente, tf > s.inicio - s.entrada {
            return 1 + (s.valor - 1) * (tf - (s.inicio - s.entrada)) / s.entrada
        }
        return 1
    }

    /// El valor de la ganancia que contiene `tf`; entre dos que se tocan, una recta de ±h alrededor del borde, con
    /// h = min(rampaGanancia / 2, largo de cada una / 2): así las rampas de dos bordes vecinos nunca se pisan (una ventana
    /// corta no da saltos) y con ventanas de 0,5 s o más h es rampaGanancia / 2. Fuera de todas, 1. Sin reservar memoria:
    /// corre por muestra en el hilo de audio.
    private func curvaGanancias(_ tf: Double) -> Double {
        guard let i = Self.ultimo(ganancias, hasta: tf) else { return 1 }
        let actual = ganancias[i]
        // Borde izquierdo: con la anterior, si se tocan.
        if i > 0, abs(actual.inicio - ganancias[i - 1].fin) < 1e-6 {
            let a = ganancias[i - 1]
            let h = Self.mediaRampa(a, actual)
            if tf < actual.inicio + h {
                return a.valor + (actual.valor - a.valor) * (tf - (actual.inicio - h)) / (2 * h)
            }
        }
        // Borde derecho: con la siguiente, si se tocan.
        if i + 1 < ganancias.count, abs(ganancias[i + 1].inicio - actual.fin) < 1e-6 {
            let s = ganancias[i + 1]
            let h = Self.mediaRampa(actual, s)
            if tf > actual.fin - h {
                return actual.valor + (s.valor - actual.valor) * (tf - (actual.fin - h)) / (2 * h)
            }
        }
        return tf <= actual.fin ? actual.valor : 1
    }

    /// La media rampa del borde entre `a` y `s`: no pasa de la mitad de ninguna de las dos.
    private static func mediaRampa(_ a: TramoFinal, _ s: TramoFinal) -> Double {
        min(rampaGanancia / 2, (a.fin - a.inicio) / 2, (s.fin - s.inicio) / 2)
    }
}

/// Limitador de pico con ataque instantáneo: ninguna muestra sale por encima de `umbral`, y la ganancia vuelve hacia 1
/// con una constante de `liberacion`. Uno por canal; su estado es de quien lo usa (el hilo de audio, sin candados).
struct Limitador {
    static let umbral: Float = 0.891   // −1 dBFS
    static let liberacion = 0.08        // s
    private let coeficiente: Float
    private var g: Float = 1

    /// Vuelve a ganancia 1 (cuando el limitador estuvo apagado y se enciende de nuevo).
    mutating func reiniciar() { g = 1 }

    init(frecuencia: Double) { coeficiente = Float(exp(-1 / (Self.liberacion * frecuencia))) }

    /// `g = min(gRel, umbral/|x|)`, con `gRel` la ganancia anterior vuelta hacia 1 una muestra; devuelve `x·g`.
    mutating func procesar(_ x: Float) -> Float {
        let gRel = 1 - (1 - g) * coeficiente
        let a = abs(x)
        g = a * gRel > Self.umbral ? Self.umbral / a : gRel
        return x * g
    }
}
