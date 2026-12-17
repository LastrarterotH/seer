import Foundation

// La línea de tiempo en tiempo final (Seer 1.2, decisión 1): el eje es el video final, lo cortado no ocupa lugar y cada
// unión deja una costura que se puede elegir y recuperar.

/// 30 s de grabación: [0,10) normal, [10,14) cortado, [14,20) a ×2 y [20,30) normal. El video final dura 23 s.
private let contenidoFinal = [Pedazo(inicio: 0, fin: 10), Pedazo(inicio: 10, fin: 14, cortado: true),
                              Pedazo(inicio: 14, fin: 20, velocidad: 2), Pedazo(inicio: 20, fin: 30)]
private let mapaFinal = MapaTiempo(contenido: contenidoFinal, duracion: 30)

private func vistaFinal(t0: Double = 0, pps: Double = 10, ancho: Double = 300, mapa: MapaTiempo = mapaFinal) -> VistaLinea {
    VistaLinea(t0: t0, pps: pps, ancho: ancho, mapa: mapa)
}

func pruebasLineaFinal() {
    let m = VistaLinea.margen

    prueba("línea final: x salta el corte") {
        let v = vistaFinal()
        try cerca(v.x(9.9), m + 99, 1e-9)
        try igual(v.x(10), m + 100)
        try igual(v.x(14), m + 100)
        try igual(v.x(16), m + 110)                 // ×2: dos segundos de grabación son uno del video final
        try igual(v.x(30), m + 230)
    }

    prueba("línea final: t de x devuelve tiempo de grabación") {
        let v = vistaFinal()
        try igual(v.t(m + 100), 14)                 // en la unión manda el tramo siguiente
        try igual(v.t(m + 110), 16)
        try igual(v.t(m + 230), 30)
        try cerca(v.t(m + 50), 5, 1e-9)
    }

    prueba("línea final: limitar usa el largo final") {
        var v = vistaFinal(pps: 0.001)
        v.limitar(duracion: 30, fps: 60)
        try cerca(v.pps, (300 - 2 * m) / 23, 1e-9)
        try cerca(v.ppsAjuste(duracion: 30), (300 - 2 * m) / 23, 1e-9)
        var w = vistaFinal(t0: 100, pps: 40)
        w.limitar(duracion: 30, fps: 60)
        try cerca(w.t0, max(23 - w.visible, 0), 1e-9)
        try esperar(w.t0 > 0, "con 40 pt/s se ven 6,8 s: t0 queda en 16,2")
    }

    prueba("línea final: costuras") {
        try igual(costuras(contenido: contenidoFinal, mapa: mapaFinal), [Costura(tFinal: 10, pedazos: [1], duracion: 4)])
        let alComienzo = [Pedazo(inicio: 0, fin: 5, cortado: true), Pedazo(inicio: 5, fin: 30)]
        try igual(costuras(contenido: alComienzo, mapa: MapaTiempo(contenido: alComienzo, duracion: 30)),
                  [Costura(tFinal: 0, pedazos: [0], duracion: 5)])
        let alFinal = [Pedazo(inicio: 0, fin: 20, velocidad: 2), Pedazo(inicio: 20, fin: 26, cortado: true),
                       Pedazo(inicio: 26, fin: 30, cortado: true)]
        let mapaAlFinal = MapaTiempo(contenido: alFinal, duracion: 30)
        let c = costuras(contenido: alFinal, mapa: mapaAlFinal)
        try igual(c, [Costura(tFinal: mapaAlFinal.duracionFinal, pedazos: [1, 2], duracion: 10)])
        try igual(c.first?.tFinal, 10)
        // Dos cortes separados por un pedazo que se ve: dos costuras.
        let dos = [Pedazo(inicio: 0, fin: 5), Pedazo(inicio: 5, fin: 7, cortado: true), Pedazo(inicio: 7, fin: 9),
                   Pedazo(inicio: 9, fin: 12, cortado: true), Pedazo(inicio: 12, fin: 30)]
        try igual(costuras(contenido: dos, mapa: MapaTiempo(contenido: dos, duracion: 30)),
                  [Costura(tFinal: 5, pedazos: [1], duracion: 2), Costura(tFinal: 7, pedazos: [3], duracion: 3)])
        // Todo cortado: una costura en 0 con todos, y la línea no divide por cero.
        let todo = contenidoFinal.map { p -> Pedazo in var q = p; q.cortado = true; return q }
        let mapaVacio = MapaTiempo(contenido: todo, duracion: 30)
        try igual(costuras(contenido: todo, mapa: mapaVacio), [Costura(tFinal: 0, pedazos: [0, 1, 2, 3], duracion: 30)])
        var v = vistaFinal(mapa: mapaVacio)
        try esperar(v.ppsAjuste(duracion: 30).isFinite)
        v.limitar(duracion: 30, fps: 60)
        try esperar(v.pps.isFinite && v.t0.isFinite, "pps \(v.pps), t0 \(v.t0)")
        try esperar(v.x(12).isFinite && v.t(m + 40).isFinite)
        try igual(costuras(contenido: [Pedazo(inicio: 0, fin: 30)], mapa: MapaTiempo(contenido: [], duracion: 30)), [])
    }

    prueba("línea final: un bloque dentro de un corte no se ve") {
        try esperar(!bloqueVisible(inicio: 11, fin: 13, mapa: mapaFinal))
        try esperar(!bloqueVisible(inicio: 10, fin: 14, mapa: mapaFinal), "justo el corte")
        try esperar(bloqueVisible(inicio: 9, fin: 12, mapa: mapaFinal))
        try esperar(bloqueVisible(inicio: 13, fin: 15, mapa: mapaFinal))
        let v = vistaFinal()
        try igual(golpeBloques(x: m + 100, bloques: [(inicio: 11, fin: 13)], vista: v, umbral: 6, anchoMinimo: 8), .nada)
        try igual(golpeBloques(x: m + 100, bloques: [(inicio: 11, fin: 13), (inicio: 14, fin: 18)], vista: v), .borde(1, inicio: true))
        try esperar(!v.seVe(inicio: 11, fin: 13))
        try esperar(VistaLinea(t0: 0, pps: 10, ancho: 300).seVe(inicio: 11, fin: 13), "sin mapa todo se ve")
    }

    prueba("línea final: sin mapa todo igual que antes") {
        let v = VistaLinea(t0: 3, pps: 12.5, ancho: 900)
        for t in [-2.0, 0, 3, 9.99, 14, 61.25] {
            try igual(v.x(t), m + (t - 3) * 12.5)
            try igual(v.xFinal(t), v.x(t))
        }
        for x in [-10.0, 0, m, 200, 900] {
            try igual(v.t(x), 3 + (x - m) / 12.5)
            try igual(v.tFinal(x), v.t(x))
        }
        try igual(v.largo(125), 125)
        try igual(v.ppsAjuste(duracion: 125), (900 - 2 * m) / 125)
    }

    prueba("línea final: lupa, mostrar y seguir reciben tiempo de grabación") {
        var v = vistaFinal(pps: 40)                 // se ven 6,8 s
        v.mostrar(25, duracion: 30, fps: 60)        // 25 de grabación es 18 del video final
        try cerca(v.t0, 18 - v.visible * 0.3, 1e-9)
        try cerca(v.x(25), m + v.visible * 0.3 * 40, 1e-9)
        var l = vistaFinal(pps: 20)
        let antes = l.x(16)
        l.lupa(2, ancla: 16, duracion: 30, fps: 60) // el ancla (11 del video final) no se mueve
        try cerca(l.x(16), antes, 1e-9)
        try cerca(l.pps, 40, 1e-9)
        var s = vistaFinal(pps: 40)
        s.seguir(19, duracion: 30, fps: 60)         // 19 de grabación es 12,5 del final: x = 14 + 500, más allá del borde
        try cerca(s.t0, 12.5 - s.visible * 0.15, 1e-9)
    }

    prueba("línea final: la regla marca el video final") {
        let v = vistaFinal()
        let marcas = marcasRegla(v, duracion: 30, fps: 60)
        try esperar(!marcas.isEmpty)
        try esperar(marcas.allSatisfy { $0.t >= 0 && $0.t <= 23 + 1e-9 }, "solo entre 0 y el largo final")
        try igual(marcas.last(where: { $0.mayor })?.texto, "0:20")
        try cerca(porcionVisible(vistaFinal(pps: 40), duracion: 30)?.ancho ?? -1, 6.8 / 23 * (300 - 2 * m), 1e-9)
        try esperar(porcionVisible(vistaFinal(), duracion: 30) == nil, "27,2 s a la vista y el video final dura 23")
        try esperar(porcionVisible(VistaLinea(t0: 0, pps: 10, ancho: 300), duracion: 30) != nil, "sin mapa dura 30")
        try esperar(porcionVisible(vistaFinal(pps: (300 - 2 * m) / 23), duracion: 30) == nil, "23 s a la vista: todo")
    }

    prueba("línea final: tiempo bajo el puntero y cabezal") {
        let v = vistaFinal()
        try igual(tiempoBajoPuntero(x: m + 110, vista: v, duracion: 30, fps: 60), 16)
        try igual(tiempoBajoPuntero(x: m + 231, vista: v, duracion: 30, fps: 60), nil)      // pasado el final del video
        try igual(tiempoBajoPuntero(x: m - 1, vista: v, duracion: 30, fps: 60), nil)
        try igual(tiempoCabezalEn(x: m + 400, vista: v, duracion: 30, fps: 60), 30)
        try igual(tiempoCabezalEn(x: 0, vista: v, duracion: 30, fps: 60), 0)
        let alComienzo = [Pedazo(inicio: 0, fin: 5, cortado: true), Pedazo(inicio: 5, fin: 30)]
        let w = vistaFinal(mapa: MapaTiempo(contenido: alComienzo, duracion: 30))
        try igual(tiempoCabezalEn(x: 0, vista: w, duracion: 30, fps: 60), 5)                 // el primer cuadro que se ve
    }

    prueba("línea final: golpes de pedazos y costuras") {
        let v = vistaFinal()
        try igual(golpePedazos(x: m + 100, pedazos: contenidoFinal, vista: v), .limite(0))  // la unión: el primero
        try igual(golpePedazos(x: m + 112, pedazos: contenidoFinal, vista: v), .pedazo(2))
        try igual(golpePedazos(x: m - 8, pedazos: contenidoFinal, vista: v), .nada)
        try igual(golpePedazos(x: m + 240, pedazos: contenidoFinal, vista: v), .nada)
        try igual(pedazoBajo(x: m + 100, pedazos: contenidoFinal, vista: v), 2)              // nunca el cortado
        let c = costuras(contenido: contenidoFinal, mapa: mapaFinal)
        try igual(costuraBajo(x: m + 104, costuras: c, vista: v), 0)
        try igual(costuraBajo(x: m + 96, costuras: c, vista: v), 0)
        try igual(costuraBajo(x: m + 106, costuras: c, vista: v), nil)
        try igual(costuraBajo(x: m + 100, costuras: [], vista: v), nil)
        // Sobre la pastilla de la tijera (aquí de y = 3 a y = 17) se toca la pastilla entera: 18 pt, y un punto más por
        // lado. Más abajo, sobre la línea, vale el umbral de siempre.
        try igual(umbralCostura(y: 2.9, arribaPastilla: 3), 6)
        try igual(umbralCostura(y: 3, arribaPastilla: 3), 10)
        try igual(umbralCostura(y: 16.9, arribaPastilla: 3), 10)
        try igual(umbralCostura(y: 17, arribaPastilla: 3), 6)
        let enPastilla = umbralCostura(y: 10, arribaPastilla: 3), enLinea = umbralCostura(y: 40, arribaPastilla: 3)
        try igual(costuraBajo(x: m + 108.5, costuras: c, vista: v, umbral: enPastilla), 0)
        try igual(costuraBajo(x: m + 91, costuras: c, vista: v, umbral: enPastilla), 0)
        try igual(costuraBajo(x: m + 111, costuras: c, vista: v, umbral: enPastilla), nil)
        try igual(costuraBajo(x: m + 108.5, costuras: c, vista: v, umbral: enLinea), nil)
    }

    prueba("línea final: el límite sigue al puntero") {
        let v = vistaFinal()
        // El límite entre el pedazo 0 (normal) y el cortado: a la derecha de la unión recupera, a la izquierda corta más.
        try igual(tiempoDeLimite(0, x: m + 102, pedazos: contenidoFinal, vista: v), 10.2)
        try igual(tiempoDeLimite(0, x: m + 95, pedazos: contenidoFinal, vista: v), 9.5)
        // El del ×2 con el siguiente: cuenta a ×2 desde su inicio, aunque el puntero pase al tramo siguiente.
        try igual(tiempoDeLimite(2, x: m + 140, pedazos: contenidoFinal, vista: v), 22)
        // Sin mapa es `vista.t(x)`, como siempre.
        let lineal = VistaLinea(t0: 0, pps: 10, ancho: 300)
        try igual(tiempoDeLimite(2, x: m + 140, pedazos: contenidoFinal, vista: lineal), lineal.t(m + 140))
        // El cuerpo de un bloque agarrado 5 pt después de su inicio (en 9 s) sigue al puntero en puntos: pasa el corte sin saltar.
        try igual(inicioArrastrado(x: m + 115, agarre: 5, vista: v), 16)
        try igual(inicioArrastrado(x: m + 115, agarre: 5, vista: lineal), 11)
    }

    prueba("línea final: miniaturas en el video final") {
        let v = vistaFinal(ancho: 1000)
        let celdas = celdasMiniatura(vista: v, alto: 10, duracion: 30, fps: 60)          // celdas de 16 pt (1,6 s finales)
        try esperar(!celdas.isEmpty)
        try esperar(celdas.allSatisfy { $0.x < v.x(30) }, "ninguna pasa del final del video")
        try igual(celdas.count, Int((230.0 / 16).rounded(.up)))
        // La celda 7 (11,2 a 12,8 s finales, centro 12) cae en el ×2: su cuadro sale de 18 s de grabación, no de 12.
        let centro = Double(celdas[7].cuadro) / 60
        try esperar(centro > 17 && centro < 19, "cuadro \(celdas[7].cuadro)")
        try igual(celdasMiniatura(vista: VistaLinea(t0: 0, pps: 10, ancho: 1000), alto: 10, duracion: 30, fps: 60).count,
                  Int((300.0 / 16).rounded(.up)))
    }

    prueba("línea final: cámara dentro de un corte no se toca") {
        let v = vistaFinal()
        let bloques: [(inicio: Double, fin: Double)] = [(0, 11), (11, 13), (13, 30)]
        try igual(golpeSeguidos(x: m + 100, bloques: bloques, vista: v), .bloque(2))     // ni el límite ni el oculto
        try igual(golpeSeguidos(x: m + 50, bloques: bloques, vista: v), .bloque(0))
        let visibles: [(inicio: Double, fin: Double)] = [(0, 16), (16, 30)]
        try igual(golpeSeguidos(x: m + 111, bloques: visibles, vista: v), .limite(0))
    }

    prueba("línea final: recuperar una costura entera") {
        var p = Proyecto.inicial(eventos: Eventos(anchoPixeles: 1, altoPixeles: 1, escala: 1, duracion: 30,
                                                  pantallaInicio: 0, muestras: [], clics: []))
        p.contenido = [Pedazo(inicio: 0, fin: 10), Pedazo(inicio: 10, fin: 12, cortado: true),
                       Pedazo(inicio: 12, fin: 14, cortado: true), Pedazo(inicio: 14, fin: 30)]
        let c = costuras(contenido: p.contenido, mapa: MapaTiempo(contenido: p.contenido, duracion: 30))
        try igual(c.count, 1)
        try igual(textoCostura(c[0]), "Corte de 4,00 s")
        p.recuperar(c[0])
        try esperar(p.contenido.allSatisfy { !$0.cortado })
        try igual(p.contenido.count, 4)                                                     // no une: los índices siguen
    }

    // Arreglos de la revisión: todo tiempo junto a la línea es del video final.

    prueba("línea final: las flechas avanzan cuadros del video final y cruzan la unión") {
        let mapa = mapaFinal
        func paso(_ t: Double, _ a: AccionTecla) -> Double? { moverCabezal(t, a, fps: 30, duracion: 30, mapa: mapa) }
        // Desde la unión (10 de la grabación es 10 del video final) un cuadro adelante cae en el ×2: dos cuadros de grabación.
        try cerca(paso(10, .cuadros(1)) ?? -1, 14 + 2.0 / 30, 1e-9)
        try cerca(paso(14, .cuadros(1)) ?? -1, 14 + 2.0 / 30, 1e-9)
        // Un cuadro antes de la unión y uno atrás desde ella: nunca se queda quieto.
        try cerca(paso(10, .cuadros(-1)) ?? -1, 10 - 1.0 / 30, 1e-9)
        try cerca(paso(14, .cuadros(-1)) ?? -1, 10 - 1.0 / 30, 1e-9)
        try cerca(paso(10 - 1.0 / 30, .cuadros(1)) ?? -1, 14, 1e-9)                      // en la unión manda lo que sigue
        // Un segundo del video final: de 9,5 a 10,5 final, que en el ×2 es 15 de la grabación.
        try cerca(paso(9.5, .segundos(1)) ?? -1, 15, 1e-9)
        try cerca(paso(29, .segundos(5)) ?? -1, 30, 1e-9)                               // tope: el final
        try cerca(paso(0.5, .segundos(-5)) ?? -1, 0, 1e-9)
        try igual(paso(5, .reproducir), nil)
        // Sin mapa, como antes.
        try cerca(moverCabezal(10, .cuadros(1), fps: 30, duracion: 30) ?? -1, 10 + 1.0 / 30, 1e-9)
    }

    prueba("línea final: la costura de un pedazo cortado") {
        try igual(costuraDe(1, contenido: contenidoFinal, mapa: mapaFinal), Costura(tFinal: 10, pedazos: [1], duracion: 4))
        try igual(costuraDe(0, contenido: contenidoFinal, mapa: mapaFinal), nil)                // no está cortado
        try igual(costuraDe(9, contenido: contenidoFinal, mapa: mapaFinal), nil)
        let dos = [Pedazo(inicio: 0, fin: 10), Pedazo(inicio: 10, fin: 12, cortado: true),
                   Pedazo(inicio: 12, fin: 14, cortado: true), Pedazo(inicio: 14, fin: 30)]
        let c = costuraDe(2, contenido: dos, mapa: MapaTiempo(contenido: dos, duracion: 30))
        try igual(c?.pedazos, [1, 2])                                                       // el segundo trae la tanda entera
        try igual(c?.duracion, 4)
    }

    prueba("línea final: un campo de tiempo vuelve a la grabación") {
        try cerca(campoAGrabacion(10, mapa: mapaFinal, esFin: false), 14, 1e-9)              // Empieza en la unión: lo que sigue
        try cerca(campoAGrabacion(10, mapa: mapaFinal, esFin: true), 10, 1e-9)               // Termina en la unión: lo de antes
        try cerca(campoAGrabacion(12, mapa: mapaFinal, esFin: false), 18, 1e-9)              // ×2
        try cerca(campoAGrabacion(12, mapa: mapaFinal, esFin: true), 18, 1e-9)
        try cerca(campoAGrabacion(0, mapa: mapaFinal, esFin: true), 0, 1e-9)
        try cerca(campoAGrabacion(99, mapa: mapaFinal, esFin: true), 30, 1e-9)
    }

    prueba("línea final: la fila muestra tiempos del video final") {
        var p = Proyecto.inicial(eventos: Eventos(anchoPixeles: 1, altoPixeles: 1, escala: 1, duracion: 30,
                                                  pantallaInicio: 0, muestras: [], clics: []))
        p.contenido = contenidoFinal
        p.zooms = [BloqueZoom(inicio: 14, fin: 20, nivel: 2, modo: .sigueMouse)]
        guard case .pedazo(let cortado) = contenidoFila(proyecto: p, seleccion: .pedazo(1), rango: nil, mapa: mapaFinal),
              case .pedazo(let rapido) = contenidoFila(proyecto: p, seleccion: .pedazo(2), rango: nil, mapa: mapaFinal),
              case .rango(let rango) = contenidoFila(proyecto: p, seleccion: nil,
                                                     rango: RangoMarcado(barra: .contenido, inicio: 16, fin: 24), mapa: mapaFinal),
              case .zoom(let zoom) = contenidoFila(proyecto: p, seleccion: .zoom(0), rango: nil, mapa: mapaFinal)
        else { throw Falla(description: "fila inesperada") }
        // Un pedazo cortado: los dos campos en su unión e inactivos; el rótulo sigue con lo que dura en la grabación.
        try igual(cortado.empieza, "0:10,00")
        try igual(cortado.termina, "0:10,00")
        try esperar(!cortado.empiezaActiva && !cortado.terminaActiva)
        try igual(cortado.duracion, "4,00 s")
        try igual(cortado.botonCorte, "Recuperar")
        try igual(rapido.empieza, "0:10,00")
        try igual(rapido.termina, "0:13,00")
        try igual(rango.desdeHasta, "0:11,00 a 0:17,00")
        try igual(rango.duracion, "6,00 s")
        try igual(zoom.empieza, "0:10,00")
        try igual(zoom.termina, "0:13,00")
        try igual(zoom.duracion, "3,00 s")
    }

    prueba("línea final: las puntas dicen el tiempo del video final") {
        let v = vistaFinal()
        try igual(textoPunta(16, vista: v, fps: 30, pegado: nil).texto, "0:11,00")          // 16 de la grabación, en el ×2
        try igual(textoPunta(16.2, vista: v, fps: 30, pegado: nil).detalle, "cuadro 3")     // 11,1 final: el cuadro 3 de su segundo
        try igual(textoPunta(24, vista: v, fps: 30, pegado: nil, prefijo: "Termina").texto, "Termina 0:17,00")
        let r = textoDesdeHasta(16, 24, vista: v)
        try igual(r.texto, "0:11,00 a 0:17,00")
        try igual(r.detalle, "6,00 s")
        try igual(textoDesdeHasta(16, 24, vista: vistaFinal(mapa: .identidad(duracion: 30))).detalle, "8,00 s")
    }

    // Ronda de arreglos 1.

    prueba("línea final: cortar, recuperar y deshacer con la lupa dejan el cabezal en su x") {
        let abc = [Pedazo(inicio: 0, fin: 10), Pedazo(inicio: 10, fin: 20), Pedazo(inicio: 20, fin: 30)]
        var cortado = abc; cortado[1].cortado = true
        let antes = MapaTiempo(contenido: abc, duracion: 30), despues = MapaTiempo(contenido: cortado, duracion: 30)
        // Con la lupa (6,8 s a la vista) el cabezal en 15 está a 134 pt.
        let v = VistaLinea(t0: 12, pps: 40, ancho: 300, mapa: antes)
        let x = v.x(15)
        try cerca(x, m + 120, 1e-9)
        // Cortar el pedazo del cabezal: el cabezal pasa a la unión (10 final) y queda en la misma x.
        let c = vistaTrasMapa(v, mapa: despues, ajustada: false, cabezal: 15, xCabezal: x, duracion: 30, fps: 30)
        try cerca(c.x(15), x, 1e-9)
        try cerca(c.t0, 7, 1e-9)
        try igual(c.pps, 40)
        // Recuperar o deshacer: vuelve adonde estaba.
        let r = vistaTrasMapa(c, mapa: antes, ajustada: false, cabezal: 15, xCabezal: c.x(15), duracion: 30, fps: 30)
        try cerca(r.x(15), x, 1e-9)
        try cerca(r.t0, 12, 1e-9)
        // Si no se puede (cortar el último pedazo con el cabezal en él) la vista se limita y el cabezal sigue a la vista.
        var sinFinal = abc; sinFinal[2].cortado = true
        let fin = VistaLinea(t0: 22, pps: 40, ancho: 300, mapa: antes)
        let f = vistaTrasMapa(fin, mapa: MapaTiempo(contenido: sinFinal, duracion: 30), ajustada: false, cabezal: 23,
                              xCabezal: fin.x(23), duracion: 30, fps: 30)
        try cerca(f.t0, 20 - f.visible, 1e-9)
        try esperar(f.x(23) >= 0 && f.x(23) <= f.ancho)
        // Con el cabezal fuera de la vista no hay x que guardar: `t0` se queda y se limita.
        let lejos = vistaTrasMapa(v, mapa: despues, ajustada: false, cabezal: 2, xCabezal: v.x(2), duracion: 30, fps: 30)
        try cerca(lejos.t0, 12, 1e-9)
        // Todo a la vista sigue todo a la vista con el largo nuevo.
        let todo = VistaLinea(t0: 0, pps: (300 - 2 * m) / 30, ancho: 300, mapa: antes)
        let t = vistaTrasMapa(todo, mapa: despues, ajustada: true, cabezal: 15, xCabezal: todo.x(15), duracion: 30, fps: 30)
        try cerca(t.pps, (300 - 2 * m) / 20, 1e-9)
        try igual(t.t0, 0)
        try igual(t.mapa, despues)
    }

    prueba("línea final: una flecha en el campo de un pedazo mueve un cuadro junto a un corte") {
        // A = [0,10), B cortado [10,14), C = [14,30): Termina de A y Empieza de C muestran 0:10,00.
        let abc = [Pedazo(inicio: 0, fin: 10), Pedazo(inicio: 10, fin: 14, cortado: true), Pedazo(inicio: 14, fin: 30)]
        let mapa = MapaTiempo(contenido: abc, duracion: 30)
        func vuelta(_ tf: Double, _ v: VueltaCampo) -> Double { vueltaCampo(tf, v, contenido: abc, mapa: mapa) }
        try cerca(vuelta(10 + 1.0 / 30, .pedazo(0)), 10 + 1.0 / 30, 1e-9)     // ↑ en Termina de A: un cuadro de B, no 14,03
        try cerca(vuelta(10 - 1.0 / 30, .pedazo(2)), 14 - 1.0 / 30, 1e-9)     // ↓ en Empieza de C: un cuadro de B, no 9,97
        try cerca(vuelta(9, .pedazo(0)), 9, 1e-9)
        // En un pedazo a ×2 el campo cuenta a su velocidad.
        let rapido = [Pedazo(inicio: 0, fin: 10), Pedazo(inicio: 10, fin: 14, cortado: true), Pedazo(inicio: 14, fin: 30, velocidad: 2)]
        try cerca(vueltaCampo(10.5, .pedazo(2), contenido: rapido, mapa: MapaTiempo(contenido: rapido, duracion: 30)), 15, 1e-9)
        // Los bloques (zoom, cámara, audio) siguen con `campoAGrabacion`.
        try cerca(vuelta(10, .bloque(esFin: true)), 10, 1e-9)
        try cerca(vuelta(10, .bloque(esFin: false)), 14, 1e-9)
        try cerca(vuelta(10, .pedazo(9)), 14, 1e-9)                               // un índice que ya no existe: como un bloque
    }

    prueba("línea final: el reloj dice el largo final y lo grabado") {
        try igual(textoDuracionFinal(104), "de 1:44,00")
        try igual(textoGrabacion(125), "Grabación 2:05,00")
    }
}
