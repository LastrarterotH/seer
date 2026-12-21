import Foundation

// Acortar silencios (Seer 1.5): medir las pausas de la voz, prever cuánto dura el video y acelerarlas o cortarlas.

/// Una fuente de voz con picos de centésima en centésima: `hablando` dice qué tramos (segundos) suenan.
private func vozDePrueba(_ duracion: Double, hablando: [ClosedRange<Double>], enVideo: Double = 0, recorte: Double = 0) -> FuenteOnda {
    let n = Int(duracion * 100)
    let picos = (0..<n).map { k -> UInt8 in
        let t = Double(k) / 100
        return hablando.contains { $0.contains(t) } ? 180 : 1
    }
    return FuenteOnda(picos: picos, enVideo: enVideo, recorte: recorte)
}

private func cerca(_ r: ClosedRange<Double>, _ a: Double, _ b: Double, linea: Int = #line) throws {
    try cerca(r.lowerBound, a, 0.011, linea: linea)
    try cerca(r.upperBound, b, 0.011, linea: linea)
}

/// Como un micrófono en una pieza: ruido de fondo de 3/255 (unos −39 dBFS) con golpecitos de 2 centésimas a 15/255 cada
/// medio segundo, y la voz a 180 donde se habla.
private func vozConRuido(_ duracion: Double, hablando: [ClosedRange<Double>]) -> FuenteOnda {
    let n = Int(duracion * 100)
    let picos = (0..<n).map { k -> UInt8 in
        let t = Double(k) / 100
        if hablando.contains(where: { $0.contains(t) }) { return 180 }
        return k % 50 < 2 ? 15 : 3
    }
    return FuenteOnda(picos: picos, enVideo: 0, recorte: 0)
}

func pruebasSilencios() {
    prueba("con el ruido de una pieza las pausas se encuentran igual, y un golpecito no las corta") {
        let f = vozConRuido(30, hablando: [0...5, 7...10, 10.8...20])
        let v = pausasDeVoz([f], duracion: 30, minimo: 1.5)
        try igual(v.pausas.count, 2)
        try cerca(v.pausas[0], 5.21, 6.79)
        try cerca(v.pausas[1], 20.21, 29.8)
        try igual(v.sinVoz, false)
        // El umbral queda entre el ruido y la voz.
        let u = umbralDeSilencio(columnasOnda([f], desde: 0, paso: 0.01, columnas: 3000))
        try esperar(u > 15.0 / 255 * 0.5 && u < 180.0 / 255 * 0.2, "umbral \(u * 255)")
        // Sin el umbral de cada grabación (el fijo de −42 dBFS) no había ninguna pausa: el ruido de 3/255 ya lo pasaba.
        try esperar(3.0 / 255 > umbralSilencios)
    }

    prueba("las pausas de la voz, con su margen, desde el largo pedido") {
        // Habla de 0 a 5, de 7 a 10 y de 10,8 a 20; calla de 5 a 7 (2 s), de 10 a 10,8 (0,8 s) y de 20 a 30 (10 s).
        let f = vozDePrueba(30, hablando: [0...5, 7...10, 10.8...20])
        let v = pausasDeVoz([f], duracion: 30, minimo: 1.5)
        try igual(v.pausas.count, 2)
        try cerca(v.pausas[0], 5.21, 6.79)
        try cerca(v.pausas[1], 20.21, 29.8)
        try cerca(v.segundosConVoz, 17.2, 0.05)
        try igual(v.sinVoz, false)
        try igual(pausasDeVoz([f], duracion: 30, minimo: 3).pausas.count, 1)
        try igual(pausasDeVoz([f], duracion: 30, minimo: 0.5).pausas.count, 3)
    }

    prueba("sin voz (o con la voz muy baja) no hay pausas que acortar") {
        let callado = vozDePrueba(60, hablando: [])
        let v = pausasDeVoz([callado], duracion: 60, minimo: 1.5)
        try igual(v.sinVoz, true)
        try igual(pausasDeVoz([], duracion: 60, minimo: 1.5), PausasVoz(pausas: [], segundosConVoz: 0))
        try igual(lineaPrevisionSilencios(v, PrevisionSilencios(pausas: 1, enPausas: 60, antes: 60, despues: 15), minimo: 1.5),
                  "Tu voz casi no se oye en esta grabación: no hay pausas que acortar.")
    }

    prueba("la voz que empieza tarde: antes de su archivo también es silencio") {
        // El micrófono empieza 4 s después de la pantalla y habla todo el rato desde ahí.
        let f = vozDePrueba(16, hablando: [0...16], enVideo: 4)
        let v = pausasDeVoz([f], duracion: 20, minimo: 1.5)
        try igual(v.pausas.count, 1)
        try cerca(v.pausas[0], 0.2, 3.8)
    }

    prueba("acelerar las pausas las deja a ×4 y lo demás igual; cortar las saca") {
        let ev = Eventos(anchoPixeles: 100, altoPixeles: 100, escala: 1, duracion: 30, pantallaInicio: 0, muestras: [], clics: [])
        var p = Proyecto.inicial(eventos: ev)
        let v = pausasDeVoz([vozDePrueba(30, hablando: [0...5, 7...10, 10.8...20])], duracion: 30, minimo: 1.5)
        let pr = previsionSilencios(p, v, .acelerar, duracion: 30, fps: 30)
        try igual(pr.pausas, 2)
        try cerca(pr.antes, 30, 1e-9)
        let largo = (6.79 - 5.21) + (29.8 - 20.21)
        try cerca(pr.enPausas, largo, 0.03)
        try cerca(pr.despues, 30 - largo * 0.75, 0.05)
        let corte = previsionSilencios(p, v, .cortar, duracion: 30, fps: 30)
        try cerca(corte.despues, 30 - largo, 0.05)
        p.acortarSilencios(v.pausas, .acelerar, fps: 30)
        try igual(p.contenido.map(\.velocidad), [1, 4, 1, 4, 1])
        try igual(p.contenido.allSatisfy { !$0.cortado }, true)
        var q = Proyecto.inicial(eventos: ev)
        q.acortarSilencios(v.pausas, .cortar, fps: 30)
        try igual(q.contenido.map(\.cortado), [false, true, false, true, false])
    }

    prueba("lo que ya estaba cortado sigue cortado y no cuenta en la previsión") {
        let ev = Eventos(anchoPixeles: 100, altoPixeles: 100, escala: 1, duracion: 30, pantallaInicio: 0, muestras: [], clics: [])
        var p = Proyecto.inicial(eventos: ev)
        p.cortarRango(desde: 18, hasta: 30, fps: 30)                 // ya cortó el final a mano
        let v = pausasDeVoz([vozDePrueba(30, hablando: [0...5, 7...10, 10.8...20])], duracion: 30, minimo: 1.5)
        let pr = previsionSilencios(p, v, .acelerar, duracion: 30, fps: 30)
        try igual(pr.pausas, 1)
        try cerca(pr.antes, 18, 1e-6)
        p.acortarSilencios(v.pausas, .acelerar, fps: 30)
        try esperar(p.contenido.contains { $0.cortado && $0.inicio <= 20.5 && $0.fin >= 29.7 }, "el corte a mano reapareció")
    }

    prueba("los textos de acortar silencios") {
        try igual(nombreAccionSilencios(.acelerar), "Acelerar ×4")
        try igual(nombreAccionSilencios(.cortar), "Cortar")
        try igual(largosSilencios.map(nombreLargoSilencios), ["1 s", "1,5 s", "3 s"])
        let v = PausasVoz(pausas: [1...2], segundosConVoz: 100)
        let pr = PrevisionSilencios(pausas: 17, enPausas: 127, antes: 363, despues: 272)
        try igual(lineaPrevisionSilencios(v, pr, minimo: 1.5), "17 pausas, 2:07 en total. El video pasa de 6:03 a 4:32.")
        try igual(lineaPrevisionSilencios(v, PrevisionSilencios(pausas: 0, enPausas: 0, antes: 60, despues: 60), minimo: 3),
                  "No hay pausas de más de 3 s en lo que sale en el video.")
        try igual(lineaPrevisionSilencios(nil, nil, minimo: 1.5), "Midiendo tu voz…")
        try igual(avisoSilencios(pr, .acelerar), "17 pausas aceleradas: el video pasa de 6:03 a 4:32")
        try igual(avisoSilencios(PrevisionSilencios(pausas: 1, enPausas: 3, antes: 60, despues: 57), .cortar),
                  "1 pausa cortada: el video pasa de 1:00 a 0:57")
    }

    prueba("acelerar no frena lo que ya iba más rápido ni toca lo cortado; cortar no puede dejar el video vacío") {
        let ev = Eventos(anchoPixeles: 100, altoPixeles: 100, escala: 1, duracion: 30, pantallaInicio: 0, muestras: [], clics: [])
        var p = Proyecto.inicial(eventos: ev)
        p.velocidadRango(desde: 10, hasta: 20, 8, fps: 30)            // un tramo a ×8
        p.cortarRango(desde: 22, hasta: 26, fps: 30)                   // y uno cortado
        p.acortarSilencios([5...28], .acelerar, fps: 30)
        try esperar(p.contenido.contains { $0.inicio <= 10.01 && $0.fin >= 19.99 && $0.velocidad == 8 }, "el ×8 se frenó")
        try esperar(p.contenido.contains { $0.cortado && $0.velocidad == 1 && $0.inicio <= 22.01 }, "lo cortado cambió de velocidad")
        try esperar(p.contenido.contains { $0.inicio <= 5.01 && $0.fin >= 9.99 && $0.velocidad == 4 })
        // Si toda la voz quedó en lo cortado, cortar las pausas dejaría el video vacío: no se ofrece.
        var q = Proyecto.inicial(eventos: ev)
        q.cortarRango(desde: 0, hasta: 10, fps: 30)
        let v = PausasVoz(pausas: [10...30], segundosConVoz: 10)
        let pr = previsionSilencios(q, v, .cortar, duracion: 30, fps: 30)
        try igual(silenciosVaciarian(pr), true)
        try igual(lineaPrevisionSilencios(v, pr, minimo: 1.5), "Cortar las pausas dejaría el video vacío: mejor acelerarlas.")
        try igual(silenciosVaciarian(previsionSilencios(q, v, .acelerar, duracion: 30, fps: 30)), false)
        try igual(lineaPrevisionSilencios(nil, nil, minimo: 1.5, incompleta: true),
                  "No pude medir toda tu voz todavía. Cierra esta hoja y vuelve a abrirla en un momento.")
    }
}
