import Foundation

/// Un mismo momento en los dos tiempos: el de la grabación y el del video final.
struct Instante: Equatable { var grabacion: Double; var final: Double }

/// Un pedazo no cortado, ya puesto en el video final.
struct TramoMapa: Equatable {
    var inicio, fin: Double         // grabación
    var inicioFinal: Double         // video final
    var velocidad: Double
    var suena: Bool
    var indice: Int                 // en el contenido normalizado
}

/// Traduce entre el tiempo de la grabación y el del video final según los cortes y las velocidades.
/// Los tramos van ordenados y su `inicioFinal` es acumulado. Una duración <= 0 es contenido vacío
/// (igual que "todo cortado"): sin tramos y de largo final cero. Es `Equatable` porque viaja dentro de `VistaLinea`.
struct MapaTiempo: Equatable {
    let duracion: Double
    let duracionFinal: Double
    let tramos: [TramoMapa]

    init(contenido: [Pedazo], duracion: Double) {
        let d = max(0, duracion)
        var tramos: [TramoMapa] = []
        var acumulado = 0.0
        if d > 0 {
            for (i, p) in normalizarContenido(contenido, duracion: d).enumerated() where !p.cortado && p.fin > p.inicio {
                tramos.append(TramoMapa(inicio: p.inicio, fin: p.fin, inicioFinal: acumulado,
                                        velocidad: p.velocidad, suena: p.suena, indice: i))
                acumulado += (p.fin - p.inicio) / p.velocidad
            }
        }
        self.duracion = d
        self.duracionFinal = acumulado
        self.tramos = tramos
    }

    static func identidad(duracion: Double) -> MapaTiempo { MapaTiempo(contenido: [], duracion: duracion) }

    /// Último tramo con `inicio <= t`, si lo hay.
    private func tramo(grabacion t: Double) -> Int? {
        var bajo = 0, alto = tramos.count
        while bajo < alto {
            let medio = (bajo + alto) / 2
            if tramos[medio].inicio <= t { bajo = medio + 1 } else { alto = medio }
        }
        return bajo > 0 ? bajo - 1 : nil
    }

    /// Dentro de un corte: el inicio final del tramo siguiente (o el final del video si no hay).
    func aFinal(_ t: Double) -> Double {
        let t = min(max(t, 0), duracion)
        guard let i = tramo(grabacion: t) else { return tramos.first?.inicioFinal ?? duracionFinal }
        let tr = tramos[i]
        if t < tr.fin { return tr.inicioFinal + (t - tr.inicio) / tr.velocidad }
        return i + 1 < tramos.count ? tramos[i + 1].inicioFinal : duracionFinal
    }

    /// En una frontera manda el tramo siguiente.
    func aGrabacion(_ tf: Double) -> Double {
        let tf = min(max(tf, 0), duracionFinal)
        guard !tramos.isEmpty else { return 0 }
        var bajo = 0, alto = tramos.count
        while bajo < alto {
            let medio = (bajo + alto) / 2
            if tramos[medio].inicioFinal <= tf { bajo = medio + 1 } else { alto = medio }
        }
        let tr = tramos[max(0, bajo - 1)]
        return min(tr.inicio + (tf - tr.inicioFinal) * tr.velocidad, tr.fin)
    }

    func instante(grabacion t: Double) -> Instante { Instante(grabacion: t, final: aFinal(t)) }

    func instante(final tf: Double) -> Instante {
        Instante(grabacion: aGrabacion(tf), final: min(max(tf, 0), duracionFinal))
    }

    /// Verdadero si `t`, dentro de la grabación, cae en un pedazo cortado.
    func estaCortado(_ t: Double) -> Bool {
        guard t >= 0, t < duracion else { return false }
        guard let i = tramo(grabacion: t) else { return true }
        return t >= tramos[i].fin
    }
}

/// Los clics que no caen en un pedazo cortado, con `t` pasado al video final y en orden.
func clicsEnFinal(_ clics: [Clic], mapa: MapaTiempo) -> [Clic] {
    clics.sorted { $0.t < $1.t }
        .filter { !mapa.estaCortado($0.t) }
        .map { var c = $0; c.t = mapa.aFinal($0.t); return c }
}
