import Foundation
import CoreGraphics

// La pista de Música de la línea de tiempo (Seer 1.4): tramos de volumen con su Entrada y su Salida, la entrada y la salida
// de toda la música, lo que se agarra con el mouse y su onda.

private func tramo(_ i: Double, _ f: Double, _ v: Double, entrada: Double? = nil, salida: Double? = nil) -> TramoAudio {
    TramoAudio(inicio: i, fin: f, volumen: v, entrada: entrada, salida: salida)
}

private func recetaMusica(tramos: [TramoAudio] = [], entrada: Double = 0, salida: Double = 0, volumen: Double = 1) -> MusicaProyecto {
    var m = MusicaProyecto(estilo: "lofi", version: 1, semilla: 42)
    m.encendida = true
    m.tramos = tramos
    m.entrada = entrada
    m.salida = salida
    m.volumen = volumen
    return m
}

private func eventosDe(_ duracion: Double) -> Eventos {
    Eventos(anchoPixeles: 1, altoPixeles: 1, escala: 1, duracion: duracion, pantallaInicio: 0, muestras: [], clics: [])
}

private func proyectoConMusica(_ m: MusicaProyecto? = recetaMusica(), duracion: Double = 60) -> Proyecto {
    var p = Proyecto.inicial(eventos: eventosDe(duracion))
    p.audio.musica = m
    return p
}

/// Una vista de 60 s a 10 pt por segundo: el segundo `tf` del video final cae en x = 14 + 10·tf.
private func vista60() -> VistaLinea { VistaLinea(t0: 0, pps: 10, ancho: 628) }

private func golpe(_ x: Double, _ y: Double, _ receta: MusicaProyecto, rango: (inicio: Double, fin: Double)? = nil,
                   pastillas: [Int: CGRect] = [:]) -> GolpeMusica {
    let v = vista60(), mapa = MapaTiempo.identidad(duracion: 60)
    let pedido = pedidoMusica(receta, mapa: mapa)
    return golpeMusica(x: x, y: y, tramos: tramosMusicaEnLinea(receta.tramos, vista: v, pedido: pedido), entrada: receta.entrada, salida: receta.salida,
                       rango: rango, pastillas: pastillas, pedido: { pedido.pedido(en: $0) }, vista: v, duracion: 60)
}

/// Dos listas de instantes iguales, al millonésimo.
private func mismosInstantes(_ a: [Double], _ b: [Double]) throws {
    try esperar(a.count == b.count && zip(a, b).allSatisfy { abs($0 - $1) < 1e-6 }, "\(a) no es \(b)")
}

func pruebasCarrilMusica() {
    // MARK: Lo que se guarda

    prueba("pista de música: un proyecto de la 1.3 abre sin tramos ni fundidos") {
        let viejo = #"{"encendida":true,"estilo":"lofi","version":1,"semilla":7,"volumen":0.8}"#
        let m = try JSONDecoder().decode(MusicaProyecto.self, from: Data(viejo.utf8))
        try igual(m.tramos, [])
        try cerca(m.entrada, 0, 0); try cerca(m.salida, 0, 0)
        try cerca(m.volumen, 0.8, 1e-12)
        let nueva = recetaMusica(tramos: [tramo(25.5, 29.5, 1.5, entrada: 2, salida: 0.5)], entrada: 2, salida: 4)
        let vuelta = try JSONDecoder().decode(MusicaProyecto.self, from: JSONEncoder().encode(nueva))
        try igual(vuelta, nueva)
    }

    prueba("pista de música: los tramos de Voz se guardan como antes") {
        let texto = String(decoding: try JSONEncoder().encode(tramo(1, 2, 0.5)), as: UTF8.self)
        try esperar(!texto.contains("entrada") && !texto.contains("salida"), texto)
        let viejo = try JSONDecoder().decode(TramoAudio.self, from: Data(#"{"inicio":1,"fin":2,"volumen":0.5}"#.utf8))
        try igual(viejo, tramo(1, 2, 0.5))
    }

    prueba("pista de música: cambiar tramos o fundidos no pide otra música") {
        let archivo = ArchivoMusica(estilo: "lofi", version: 1, semilla: 42, cuadros: cuadrosMusica(60))
        try esperar(archivo.mismaReceta(recetaMusica()))
        try esperar(archivo.mismaReceta(recetaMusica(tramos: [tramo(5, 9, 0)], entrada: 3, salida: 6)))
        // Y llega en vivo a lo que suena, sin rearmar la mezcla.
        var a = AudioProyecto(), b = AudioProyecto()
        a.musica = recetaMusica()
        b.musica = recetaMusica(tramos: [tramo(5, 9, 0)], entrada: 3)
        try esperar(seCambiaEnVivo(a, b))
    }

    // MARK: Edición

    prueba("pista de música: poner, mover, estirar, silenciar y quitar un tramo") {
        var p = proyectoConMusica()
        try igual(p.ponerTramo(.musica, desde: 10, hasta: 14, volumen: 1.5, fps: 60), 0)
        try igual(p.tramos(.musica), [tramo(10, 14, 1.5)])
        try igual(p.audio.voz, []); try igual(p.audio.apps, [])
        try igual(p.ponerTramo(.musica, desde: 2, hasta: 4, volumen: 0, fps: 60), 0)
        try igual(p.tramos(.musica).map(\.inicio), [2, 10])
        p.moverTramo(.musica, 1, aInicio: 20, duracion: 60)
        try igual(p.tramos(.musica)[1], tramo(20, 24, 1.5))
        p.moverTramo(.musica, 1, aInicio: 0, duracion: 60)               // no pisa al vecino
        try cerca(p.tramos(.musica)[1].inicio, 4, 1e-9)
        p.fijarBordeTramo(.musica, 1, inicio: false, a: 30, duracion: 60, fps: 60)
        try cerca(p.tramos(.musica)[1].fin, 30, 1e-9)
        p.cambiarVolumen(.musica, 1, 0.7)
        try cerca(p.tramos(.musica)[1].volumen, 0.7, 1e-12)
        p.alternarSilencio(.musica, 1)
        try cerca(p.tramos(.musica)[1].volumen, 0, 0)
        p.alternarSilencio(.musica, 1)
        try cerca(p.tramos(.musica)[1].volumen, 1, 0)
        p.quitarTramo(.musica, 0)
        try igual(p.tramos(.musica).count, 1)
    }

    prueba("pista de música: sin música no hay dónde poner tramos") {
        var p = proyectoConMusica(nil)
        try igual(p.ponerTramo(.musica, desde: 10, hasta: 14, volumen: 0, fps: 60), nil)
        try igual(p.tramos(.musica), [])
        p.fijarFundidoMusica(entrada: true, a: 3, duracionFinal: 60)
        try esperar(p.audio.musica == nil)
    }

    prueba("pista de música: partir un tramo conserva sus fundidos") {
        var p = proyectoConMusica(recetaMusica(tramos: [tramo(10, 30, 0.5, entrada: 2, salida: 3)]))
        try igual(p.ponerTramo(.musica, desde: 18, hasta: 22, volumen: 0, fps: 60), 1)
        try igual(p.tramos(.musica), [tramo(10, 18, 0.5, entrada: 2, salida: 3), tramo(18, 22, 0), tramo(22, 30, 0.5, entrada: 2, salida: 3)])
    }

    prueba("pista de música: Entrada y Salida de un tramo, de 0,1 a 10 s y al décimo") {
        var p = proyectoConMusica(recetaMusica(tramos: [tramo(10, 14, 0.5)]))
        try cerca(fundidos(de: p.tramos(.musica)[0], carril: .musica).entrada, 1, 0)      // sin tocar, 1 s
        try cerca(fundidos(de: p.tramos(.musica)[0], carril: .musica).salida, 1, 0)
        try cerca(fundidos(de: tramo(1, 2, 0), carril: .voz).entrada, Envolvente.rampa, 0)
        p.fijarFundidoTramo(.musica, 0, entrada: true, a: 2.34)
        p.fijarFundidoTramo(.musica, 0, entrada: false, a: 99)
        try igual(p.tramos(.musica)[0].entrada, 2.3)
        try igual(p.tramos(.musica)[0].salida, 10)
        p.fijarFundidoTramo(.musica, 0, entrada: true, a: 0)
        try igual(p.tramos(.musica)[0].entrada, 0.1)
        p.fijarFundidoTramo(.musica, 0, entrada: true, a: .nan)
        try igual(p.tramos(.musica)[0].entrada, 0.1)
        p.fijarFundidoTramo(.musica, 7, entrada: true, a: 3)                 // un índice que no existe no hace nada
        try igual(p.tramos(.musica).count, 1)
    }

    prueba("pista de música: entrada y salida de toda la música, de 0 a 15 s") {
        var p = proyectoConMusica()
        p.fijarFundidoMusica(entrada: true, a: 2.04, duracionFinal: 60)
        p.fijarFundidoMusica(entrada: false, a: 40, duracionFinal: 60)
        try igual(p.audio.musica?.entrada, 2.0)
        try igual(p.audio.musica?.salida, 15)
        p.fijarFundidoMusica(entrada: true, a: -3, duracionFinal: 60)
        try igual(p.audio.musica?.entrada, 0)
        p.fijarFundidoMusica(entrada: false, a: 14, duracionFinal: 12)       // no pasa del largo del video
        try igual(p.audio.musica?.salida, 12)
        p.fijarFundidoMusica(entrada: false, a: .infinity, duracionFinal: 12)
        try igual(p.audio.musica?.salida, 12)
    }

    prueba("pista de música: tirar de la línea, 2 pt son 5 %") {
        try cerca(volumenMusicaPorArrastre(inicial: 1.5, dy: 20), 1.0, 1e-12)      // 20 pt hacia abajo: de 150 % a 100 %
        try cerca(volumenMusicaPorArrastre(inicial: 1, dy: -40), 2.0, 1e-12)       // hacia arriba sube
        try cerca(volumenMusicaPorArrastre(inicial: 1, dy: 2), 0.95, 1e-12)
        try cerca(volumenMusicaPorArrastre(inicial: 1, dy: 0.6), 1.0, 1e-12)       // pasos de 5 %
        try cerca(volumenMusicaPorArrastre(inicial: 1, dy: 500), 0, 0)             // topes
        try cerca(volumenMusicaPorArrastre(inicial: 1, dy: -500), 2, 0)
        try cerca(volumenMusicaPorArrastre(inicial: 0.72, dy: 0), 0.7, 1e-12)      // un valor suelto cae en su paso
        try cerca(volumenMusicaPorArrastre(inicial: 1, dy: .nan), 1, 0)
    }

    // MARK: Cómo suena

    prueba("pista de música: un tramo con su Entrada y su Salida") {
        let mapa = MapaTiempo.identidad(duracion: 60)
        let e = Envolvente(curva: [PuntoCurva(t: 0, valor: 0.25)], tramosMusica: [tramo(10, 20, 0.5, entrada: 2, salida: 4)],
                           entrada: 0, salida: 0, mapa: mapa)
        try cerca(e.ganancia(en: 5), 0.25, 1e-12)               // lejos del tramo, la curva sola
        try cerca(e.ganancia(en: 8), 0.25, 1e-12)               // la Entrada empieza 2 s antes
        try cerca(e.ganancia(en: 9), 0.25 * 0.75, 1e-12)        // a medio camino
        try cerca(e.ganancia(en: 10), 0.125, 1e-12)
        try cerca(e.ganancia(en: 15), 0.125, 1e-12)
        try cerca(e.ganancia(en: 22), 0.25 * 0.75, 1e-12)       // la Salida dura 4 s
        try cerca(e.ganancia(en: 24), 0.25, 1e-12)
        try cerca(e.pedido(en: 15), 0.5, 1e-12)                 // la línea: lo pedido, sin la curva
        try cerca(e.pedido(en: 40), 1, 1e-12)
        try esperar(!e.superaUno, "la música nunca pide limitador")
    }

    prueba("pista de música: un tramo sin fundidos propios usa 1 s") {
        let e = pedidoMusica(recetaMusica(tramos: [tramo(10, 20, 0)]), mapa: .identidad(duracion: 60))
        try cerca(e.pedido(en: 9), 1, 1e-12)
        try cerca(e.pedido(en: 9.5), 0.5, 1e-12)
        try cerca(e.pedido(en: 10), 0, 1e-12)
        try cerca(e.pedido(en: 20.25), 0.25, 1e-12)
        try cerca(e.pedido(en: 21), 1, 1e-12)
    }

    prueba("pista de música: uno que baja y otro que sube cerca se suman") {
        // 3 s de hueco contra 2 s de Salida y 2 de Entrada: se pisan de 21 a 22, y ahí lo que le falta a uno se suma con lo
        // que le sobra al otro: una recta, sin volver al 100 %.
        let e = pedidoMusica(recetaMusica(tramos: [tramo(10, 20, 0.5, entrada: 1, salida: 2), tramo(23, 30, 1.5, entrada: 2, salida: 1)]),
                             mapa: .identidad(duracion: 60))
        try cerca(e.pedido(en: 20), 0.5, 1e-12)
        try cerca(e.pedido(en: 20.5), 0.625, 1e-12)
        try cerca(e.pedido(en: 21), 0.75, 1e-12)
        try cerca(e.pedido(en: 21.5), 1.0, 1e-12)
        try cerca(e.pedido(en: 22), 1.25, 1e-12)
        try cerca(e.pedido(en: 22.5), 1.375, 1e-12)
        try cerca(e.pedido(en: 23), 1.5, 1e-12)
        try mismosInstantes(quiebresMusica(e), [0, 9, 10, 20, 21, 22, 23, 30, 31, 60])
        let lejos = pedidoMusica(recetaMusica(tramos: [tramo(10, 20, 0.5, entrada: 1, salida: 1), tramo(25, 30, 1.5, entrada: 1, salida: 1)]),
                                 mapa: .identidad(duracion: 60))
        try cerca(lejos.pedido(en: 22.5), 1, 1e-12)             // con hueco de sobra vuelve al volumen normal
        try mismosInstantes(quiebresMusica(lejos), [0, 9, 10, 20, 21, 24, 25, 30, 31, 60])
        // Pegados, uno corto al 50 % y otro al 150 % con 1 s de Entrada: la Entrada del segundo empieza antes que el primero
        // y se le suma; en el corte la línea pasa justo por el 100 %.
        let pegados = pedidoMusica(recetaMusica(tramos: [tramo(10, 10.4, 0.5), tramo(10.4, 20, 1.5)]), mapa: .identidad(duracion: 60))
        try cerca(pegados.pedido(en: 9.5), 0.8, 1e-12)
        try cerca(pegados.pedido(en: 10), 0.8, 1e-12)
        try cerca(pegados.pedido(en: 10.2), 0.9, 1e-12)
        try cerca(pegados.pedido(en: 10.4), 1.0, 1e-12)
        try cerca(pegados.pedido(en: 10.8), 1.2, 1e-12)
        try cerca(pegados.pedido(en: 11.4), 1.5, 1e-12)
    }

    prueba("pista de música: entre dos que bajan manda el que más baja") {
        // Un silencio y, pegado, uno al 60 %: el silencio dura su tramo entero y recién en el corte empieza a subir, con la
        // Salida del silencio, hasta llegar al 60 %. Sin escalón.
        let e = pedidoMusica(recetaMusica(tramos: [tramo(10, 20, 0), tramo(20, 30, 0.6)]), mapa: .identidad(duracion: 60))
        try cerca(e.pedido(en: 15), 0, 1e-12)
        try cerca(e.pedido(en: 19), 0, 1e-12)
        try cerca(e.pedido(en: 19.5), 0, 1e-12)                 // la Entrada del segundo queda tapada por el silencio
        try cerca(e.pedido(en: 20), 0, 1e-12)
        try cerca(e.pedido(en: 20.3), 0.3, 1e-12)
        try cerca(e.pedido(en: 20.6), 0.6, 1e-12)
        try cerca(e.pedido(en: 21), 0.6, 1e-12)
        try cerca(e.pedido(en: 25), 0.6, 1e-12)
        // La línea quiebra en el corte y donde alcanza al 60 %; lo tapado (19 y 21) no la quiebra.
        try mismosInstantes(quiebresMusica(e), [0, 9, 10, 20, 20.6, 30, 31, 60])
        // Dos al mismo volumen, pegados: una recta, sin hundirse en el corte.
        let iguales = pedidoMusica(recetaMusica(tramos: [tramo(10, 20, 0.5), tramo(20, 30, 0.5)]), mapa: .identidad(duracion: 60))
        for s in [19.0, 19.5, 20, 20.5, 21] { try cerca(iguales.pedido(en: s), 0.5, 1e-12) }
        try mismosInstantes(quiebresMusica(iguales), [0, 9, 10, 30, 31, 60])
        // Entre dos que suben manda el que más sube.
        let suben = pedidoMusica(recetaMusica(tramos: [tramo(10, 20, 2), tramo(20, 30, 1.5)]), mapa: .identidad(duracion: 60))
        try cerca(suben.pedido(en: 19.5), 2, 1e-12)
        try cerca(suben.pedido(en: 20.25), 1.75, 1e-12)
        try cerca(suben.pedido(en: 20.5), 1.5, 1e-12)
        try cerca(suben.pedido(en: 21), 1.5, 1e-12)
        // 0,5 s al 100 % entre dos silencios con fundidos de 1 s: no alcanza a volver; en su mitad llega al 25 %.
        let tres = pedidoMusica(recetaMusica(tramos: [tramo(10, 12, 0), tramo(12, 12.5, 1), tramo(12.5, 15, 0)]), mapa: .identidad(duracion: 60))
        try cerca(tres.pedido(en: 11), 0, 1e-12)
        try cerca(tres.pedido(en: 12), 0, 1e-12)
        try cerca(tres.pedido(en: 12.25), 0.25, 1e-12)
        try cerca(tres.pedido(en: 12.5), 0, 1e-12)
        try cerca(tres.pedido(en: 13.5), 0, 1e-12)
        try mismosInstantes(quiebresMusica(tres), [0, 9, 10, 12, 12.25, 12.5, 15, 16, 60])
    }

    prueba("pista de música: el volumen nunca salta") {
        // De muestra en muestra (a 48 kHz) el volumen nunca cambia más de lo que dan dos rampas de las más cortas: sin
        // chasquidos, con tramos pegados, cortos, que suben y que bajan.
        let varios = pedidoMusica(recetaMusica(tramos: [tramo(5, 5.3, 2, entrada: 0.1, salida: 0.1), tramo(5.3, 5.6, 0, entrada: 0.1, salida: 0.1),
                                                        tramo(5.6, 9, 1.5, entrada: 3, salida: 0.1), tramo(9.05, 12, 0.2, entrada: 0.1, salida: 5)],
                                                entrada: 1, salida: 1), mapa: .identidad(duracion: 14))
        var mayor = 0.0, anterior = varios.pedido(en: 0)
        for k in 1...(14 * 48_000) {
            let g = varios.pedido(en: Double(k) / 48_000)
            mayor = max(mayor, abs(g - anterior))
            anterior = g
        }
        try esperar(mayor < 2.0 / (0.05 * 48_000), "el volumen salta \(mayor) de una muestra a la siguiente")
    }

    prueba("pista de música: un tramo al 100 % no cambia cómo suena") {
        // Dividir deja tramos al 100 %: marcan una parte, pero la música suena igual que sin ellos, también junto a un vecino.
        let mapa = MapaTiempo.identidad(duracion: 60)
        let solo = pedidoMusica(recetaMusica(tramos: [tramo(20, 30, 0.4, entrada: 2, salida: 3)], entrada: 1, salida: 1), mapa: mapa)
        let conPartes = pedidoMusica(recetaMusica(tramos: [tramo(0, 20, 1), tramo(20, 30, 0.4, entrada: 2, salida: 3), tramo(30, 60, 1)],
                                                  entrada: 1, salida: 1), mapa: mapa)
        for k in 0...600 { try cerca(conPartes.pedido(en: Double(k) / 10), solo.pedido(en: Double(k) / 10), 1e-12) }
        try mismosInstantes(quiebresMusica(conPartes), quiebresMusica(solo))
        let nada = pedidoMusica(recetaMusica(tramos: [tramo(0, 20, 1), tramo(20, 60, 1)]), mapa: mapa)
        try cerca(nada.pedido(en: 19.5), 1, 1e-12); try cerca(nada.pedido(en: 20), 1, 1e-12)
        try mismosInstantes(quiebresMusica(nada), [0, 60])
    }

    prueba("pista de música: un aro solo donde el fundido se nota") {
        let v = vista60(), mapa = MapaTiempo.identidad(duracion: 60)
        func aros(_ receta: MusicaProyecto) -> [[Bool]] {
            tramosMusicaEnLinea(receta.tramos, vista: v, pedido: pedidoMusica(receta, mapa: mapa)).map { [$0.aroEntrada, $0.aroSalida] }
        }
        try igual(aros(recetaMusica(tramos: [tramo(10, 20, 0.5)])), [[true, true]])
        try igual(aros(recetaMusica(tramos: [tramo(10, 20, 1)])), [[false, false]])               // al 100 % no hay fundido
        // Silencio pegado a un 60 %: la Entrada del 60 % queda tapada por el silencio; la Salida del silencio sí se nota.
        try igual(aros(recetaMusica(tramos: [tramo(10, 20, 0), tramo(20, 30, 0.6)])), [[true, true], [false, true]])
        // Uno que baja pegado a uno que sube: se suman, los dos fundidos se notan.
        try igual(aros(recetaMusica(tramos: [tramo(10, 20, 0.5), tramo(20, 30, 1.5)])), [[true, true], [true, true]])
        // 50 % pegado a 20 %: la Entrada del 20 % baja más que el 50 % en su último trecho; la Salida del 50 % queda tapada.
        try igual(aros(recetaMusica(tramos: [tramo(10, 20, 0.5), tramo(20, 30, 0.2)])), [[true, false], [true, true]])
    }

    prueba("pista de música: entrada y salida de toda la música") {
        let e = Envolvente(curva: [PuntoCurva(t: 0, valor: 0.5)], tramosMusica: [], entrada: 2, salida: 4, mapa: .identidad(duracion: 60))
        try cerca(e.ganancia(en: 0), 0, 1e-12)
        try cerca(e.ganancia(en: 1), 0.25, 1e-12)
        try cerca(e.ganancia(en: 2), 0.5, 1e-12)
        try cerca(e.ganancia(en: 30), 0.5, 1e-12)
        try cerca(e.ganancia(en: 58), 0.25, 1e-12)
        try cerca(e.ganancia(en: 60), 0, 1e-12)
        try cerca(e.ganancia(en: 61), 0, 1e-12)                 // pasado el final no vuelve a subir
        let sin = Envolvente(curva: [PuntoCurva(t: 0, valor: 0.5)], tramosMusica: [], entrada: 0, salida: 0, mapa: .identidad(duracion: 60))
        try cerca(sin.ganancia(en: 0), 0.5, 1e-12); try cerca(sin.ganancia(en: 60), 0.5, 1e-12)
        // Las dos a la vez en un video corto: manda la que esté más abajo.
        let corto = pedidoMusica(recetaMusica(entrada: 10, salida: 10), mapa: .identidad(duracion: 12))
        try cerca(corto.pedido(en: 6), 0.6, 1e-12)
    }

    prueba("pista de música: un tramo sobre 100 % sube, pero nunca pasa del archivo") {
        let mapa = MapaTiempo.identidad(duracion: 60)
        let baja = Envolvente(curva: [PuntoCurva(t: 0, valor: 0.25)], tramosMusica: [tramo(10, 20, 2)], entrada: 0, salida: 0, mapa: mapa)
        try cerca(baja.ganancia(en: 15), 0.5, 1e-12)
        let alta = Envolvente(curva: [PuntoCurva(t: 0, valor: 0.8)], tramosMusica: [tramo(10, 20, 2)], entrada: 0, salida: 0, mapa: mapa)
        try cerca(alta.ganancia(en: 15), 1, 1e-12)
    }

    prueba("pista de música: los tramos siguen al video cuando se corta antes") {
        // Se corta de 5 a 15 s: el tramo de 20 a 30 de la grabación suena de 10 a 20 del video final.
        let mapa = MapaTiempo(contenido: [Pedazo(inicio: 0, fin: 5), Pedazo(inicio: 5, fin: 15, cortado: true), Pedazo(inicio: 15, fin: 60)],
                              duracion: 60)
        let receta = recetaMusica(tramos: [tramo(20, 30, 0), tramo(6, 9, 0.5)], salida: 5)
        let e = pedidoMusica(receta, mapa: mapa)
        try cerca(e.pedido(en: 15), 0, 1e-12)
        try cerca(e.pedido(en: 25), 1, 1e-12)
        try igual(e.tramos.count, 1)                              // el que quedó entero dentro del corte no suena
        try cerca(e.pedido(en: 47.5), 0.5, 1e-12)                 // la salida termina en el final del video: 50 s
        let v = VistaLinea(t0: 0, pps: 10, ancho: 628, mapa: mapa)
        try igual(tramosMusicaEnLinea(receta.tramos, vista: v),
                  [TramoMusicaEnLinea(indice: 0, inicio: 10, fin: 20, volumen: 0, entrada: 1, salida: 1)])
    }

    prueba("pista de música: la curva bajo la voz lleva los tramos y las puntas") {
        let archivo = ArchivoMusica(estilo: "lofi", version: 1, semilla: 42, cuadros: cuadrosMusica(60))
        let pista = PistaMusica(archivo: URL(fileURLWithPath: "/no-existe/\(archivo.nombre)"), identidad: archivo,
                                validaHasta: archivo.segundos, actividad: ActividadVoz(segmentos: [], intervalos: [], vCruda: nil))
        let memoria = MemoriaBajadaMusica(pista: pista)
        let mapa = MapaTiempo.identidad(duracion: 60)
        var audio = AudioProyecto()
        audio.musica = recetaMusica()
        let pausa = memoria.envolvente(audio, mapa: mapa).ganancia(en: 30)
        try esperar(pausa > 0 && pausa < 1, "pausa \(pausa)")
        try cerca(memoria.nivelEnPausa(audio, mapa: mapa), pausa, 1e-12)
        audio.musica = recetaMusica(tramos: [tramo(28, 32, 0.5), tramo(40, 44, 0)], entrada: 4)
        let e = memoria.envolvente(audio, mapa: mapa)
        try cerca(e.ganancia(en: 30), pausa * 0.5, 1e-12)
        try cerca(e.ganancia(en: 42), 0, 1e-12)
        try cerca(e.ganancia(en: 2), pausa * 0.5, 1e-12)
        try cerca(e.ganancia(en: 20), pausa, 1e-12)
        try igual(memoria.calculos, 1)                            // mover los tramos no vuelve a medir la voz
        audio.musica?.volumen = 0.5
        try cerca(memoria.nivelEnPausa(audio, mapa: mapa), pausa, 1e-12)    // el nivel de referencia no depende del volumen general
    }

    // MARK: Selección, teclas e imán

    prueba("pista de música: su carril aparece con la música encendida") {
        var p = proyectoConMusica(nil)
        let e = eventosDe(60)
        try igual(barrasDelEditor(eventos: e, proyecto: p, carriles: [.voz]), [.contenido, .audio(.voz), .zoom, .tapar, .subtitulos])
        p.audio.musica = recetaMusica()
        try igual(barrasDelEditor(eventos: e, proyecto: p, carriles: [.voz, .apps]),
                  [.contenido, .audio(.voz), .audio(.apps), .audio(.musica), .zoom, .tapar, .subtitulos])
        try igual(barrasDelEditor(eventos: e, proyecto: p, carriles: []), [.contenido, .audio(.musica), .zoom, .tapar])
        p.audio.musica?.encendida = false
        try igual(barrasDelEditor(eventos: e, proyecto: p, carriles: []), [.contenido, .zoom, .tapar])
        try esperar(!pistaMusicaVisible(p))
    }

    prueba("pista de música: lo elegido vale mientras exista") {
        var p = proyectoConMusica(recetaMusica(tramos: [tramo(10, 14, 0)]))
        try igual(seleccionValida(.tramo(.musica, 0), proyecto: p), .tramo(.musica, 0))
        try igual(seleccionValida(.tramo(.musica, 1), proyecto: p), nil)
        try igual(seleccionValida(.musica, proyecto: p), .musica)
        p.audio.musica?.encendida = false
        try igual(seleccionValida(.musica, proyecto: p), nil)
        try igual(seleccionValida(.tramo(.musica, 0), proyecto: p), nil)   // con la música apagada su pista no se ve
        p.audio.musica = nil
        try igual(seleccionValida(.tramo(.musica, 0), proyecto: p), nil)
    }

    prueba("pista de música: teclas") {
        let r = RangoMarcado(barra: .audio(.musica), inicio: 10, fin: 14)
        try igual(ordenTecla(.silenciar, seleccion: .tramo(.musica, 2), rango: nil), .alternarSilencio(.musica, 2))
        try igual(ordenTecla(.silenciar, seleccion: nil, rango: r), .silenciarRango(r))
        try igual(ordenTecla(.quitar, seleccion: .tramo(.musica, 2), rango: nil), .quitarTramo(.musica, 2))
        try igual(ordenTecla(.quitar, seleccion: nil, rango: r), .aviso(.musicaNoSeCorta))        // la música no corta el video
        try igual(ordenTecla(.quitar, seleccion: .musica, rango: nil), .aviso(.eligeAlgo))
        try igual(ordenTecla(.moverElegido(1), seleccion: .tramo(.musica, 0), rango: nil), .moverTramo(.musica, 0, 1))
        try igual(ordenTecla(.silenciar, seleccion: .musica, rango: nil), .aviso(.eligeAudio))
        let voz = RangoMarcado(barra: .audio(.voz), inicio: 10, fin: 14)
        try igual(ordenTecla(.quitar, seleccion: nil, rango: voz), .cortarRango(voz))               // Voz y Apps, como siempre
        // C divide la música cuando lo elegido es de ella; sobre un rango de su pista, lo separa como parte.
        try igual(ordenTecla(.dividir, seleccion: .musica, rango: nil), .dividirMusica)
        try igual(ordenTecla(.dividir, seleccion: .tramo(.musica, 1), rango: nil), .dividirMusica)
        try igual(ordenTecla(.dividir, seleccion: nil, rango: r), .tramoEnRango(r))
        try igual(ordenTecla(.dividir, seleccion: nil, rango: nil), .dividirContenido)
        try igual(ordenTecla(.dividir, seleccion: nil, rango: voz), .dividirContenido)
        try igual(ordenTecla(.dividir, seleccion: .tramo(.voz, 0), rango: nil), .dividirContenido)
        try igual(ordenTecla(.dividir, seleccion: .camara(0), rango: nil), .dividirCamara)
    }

    prueba("pista de música: dividir") {
        // Sin tramos: quedan dos partes al 100 %, una a cada lado del corte, y la que empieza ahí es la que se devuelve.
        var p = proyectoConMusica()
        try igual(p.dividirMusica(en: 20, duracion: 60, fps: 60), .dividida(1))
        try igual(p.tramos(.musica), [tramo(0, 20, 1), tramo(20, 60, 1)])
        try igual(p.dividirMusica(en: 40, duracion: 60, fps: 60), .dividida(2))
        try igual(p.tramos(.musica), [tramo(0, 20, 1), tramo(20, 40, 1), tramo(40, 60, 1)])
        // Un tramo se parte en dos con su volumen y sus fundidos.
        p.cambiarVolumen(.musica, 1, 0.4)
        p.fijarFundidoTramo(.musica, 1, entrada: true, a: 2)
        try igual(p.dividirMusica(en: 30, duracion: 60, fps: 60), .dividida(2))
        try igual(p.tramos(.musica), [tramo(0, 20, 1), tramo(20, 30, 0.4, entrada: 2), tramo(30, 40, 0.4, entrada: 2), tramo(40, 60, 1)])
        // Cada parte necesita 6 cuadros: sobre un corte, muy cerca de uno o en una punta no divide.
        let antes = p
        try igual(p.dividirMusica(en: 30, duracion: 60, fps: 60), .muyCerca)
        try igual(p.dividirMusica(en: 30.05, duracion: 60, fps: 60), .muyCerca)
        try igual(p.dividirMusica(en: 0, duracion: 60, fps: 60), .muyCerca)
        try igual(p.dividirMusica(en: 60, duracion: 60, fps: 60), .muyCerca)
        try igual(p.dividirMusica(en: .nan, duracion: 60, fps: 60), .muyCerca)
        try igual(p, antes)
        try igual(p.dividirMusica(en: 30.1, duracion: 60, fps: 60), .dividida(3))
        // En un trecho libre entre tramos, las dos partes ocupan ese trecho.
        var q = proyectoConMusica(recetaMusica(tramos: [tramo(10, 20, 0.5), tramo(50, 55, 0)]))
        try igual(q.dividirMusica(en: 40, duracion: 60, fps: 60), .dividida(2))
        try igual(q.tramos(.musica), [tramo(10, 20, 0.5), tramo(20, 40, 1), tramo(40, 50, 1), tramo(50, 55, 0)])
        var sin = proyectoConMusica(nil)
        try igual(sin.dividirMusica(en: 20, duracion: 60, fps: 60), .sinMusica)
    }

    prueba("pista de música: el trecho libre") {
        let p = proyectoConMusica(recetaMusica(tramos: [tramo(10, 20, 0.5), tramo(30, 40, 0), tramo(40, 45, 1.5)]))
        func libre(_ t: Double) -> [Double]? { p.trechoLibreMusica(en: t, duracion: 60).map { [$0.inicio, $0.fin] } }
        try igual(libre(5), [0, 10])
        try igual(libre(25), [20, 30])
        try igual(libre(50), [45, 60])
        try igual(libre(15), nil)                                // dentro de un tramo
        try igual(libre(40), nil)                                // en el corte entre dos pegados
        try igual(libre(20), [20, 30])                           // en el borde, el trecho que empieza ahí
        try igual(libre(61), nil); try igual(libre(-1), nil); try igual(libre(.nan), nil)
        let vacio = proyectoConMusica()
        try igual(vacio.trechoLibreMusica(en: 30, duracion: 60).map { [$0.inicio, $0.fin] }, [0, 60])
        try esperar(proyectoConMusica(nil).trechoLibreMusica(en: 30, duracion: 60) == nil, "sin música no hay trecho")
        // En la línea, con los tramos ya en segundos del video final.
        let enLinea = tramosMusicaEnLinea(p.tramos(.musica), vista: vista60())
        try igual(trechoLibreEnLinea(25, tramos: enLinea, duracion: 60).map { [$0.inicio, $0.fin] }, [20, 30])
        try igual(trechoLibreEnLinea(35, tramos: enLinea, duracion: 60).map { [$0.inicio, $0.fin] }, nil)
    }

    prueba("pista de música: mover un corte") {
        var p = proyectoConMusica(recetaMusica(tramos: [tramo(10, 20, 0), tramo(20, 30, 0.6), tramo(35, 40, 0.5)]))
        try esperar(p.tramosPegados(.musica, 0), "los dos primeros se tocan")
        try esperar(!p.tramosPegados(.musica, 1), "entre el segundo y el tercero hay un trecho libre")
        try esperar(!p.tramosPegados(.musica, 2) && !p.tramosPegados(.musica, -1), "fuera de la lista no hay corte")
        p.moverCorteTramos(.musica, 0, a: 25, fps: 60)
        try igual(p.tramos(.musica)[0], tramo(10, 25, 0)); try igual(p.tramos(.musica)[1], tramo(25, 30, 0.6))
        p.moverCorteTramos(.musica, 0, a: 100, fps: 60)           // cada parte conserva 6 cuadros
        try cerca(p.tramos(.musica)[0].fin, 29.9, 1e-9); try cerca(p.tramos(.musica)[1].inicio, 29.9, 1e-9)
        p.moverCorteTramos(.musica, 0, a: -5, fps: 60)
        try cerca(p.tramos(.musica)[0].fin, 10.1, 1e-9); try cerca(p.tramos(.musica)[1].inicio, 10.1, 1e-9)
        let antes = p
        p.moverCorteTramos(.musica, 1, a: 33, fps: 60)            // no están pegados: no hay corte que mover
        p.moverCorteTramos(.musica, 0, a: .nan, fps: 60)
        try igual(p, antes)
    }

    prueba("pista de música: separar un rango como parte") {
        // Sin tramos: dos cortes y la parte del medio, todo al 100 %.
        var p = proyectoConMusica()
        try igual(p.separarMusica(desde: 20, hasta: 30, duracion: 60, fps: 60), 1)
        try igual(p.tramos(.musica), [tramo(0, 20, 1), tramo(20, 30, 1), tramo(30, 60, 1)])
        // Sobre un tramo: lo parte sin cambiarle el volumen.
        var q = proyectoConMusica(recetaMusica(tramos: [tramo(10, 40, 0.5)]))
        try igual(q.separarMusica(desde: 30, hasta: 20, duracion: 60, fps: 60), 1)
        try igual(q.tramos(.musica), [tramo(10, 20, 0.5), tramo(20, 30, 0.5), tramo(30, 40, 0.5)])
        // Un extremo sobre un corte que ya estaba: no agrega otro.
        try igual(q.separarMusica(desde: 30, hasta: 35, duracion: 60, fps: 60), 2)
        try igual(q.tramos(.musica).count, 4)
        var corto = proyectoConMusica()
        try igual(corto.separarMusica(desde: 20, hasta: 20.05, duracion: 60, fps: 60), nil)
        try igual(corto.tramos(.musica), [])
    }

    prueba("pista de música: el imán se pega a los bordes de sus tramos") {
        let p = proyectoConMusica(recetaMusica(tramos: [tramo(10, 14, 0), tramo(20, 24, 0.5)]))
        let todas = anclas(proyecto: p, clics: [], cabezal: 0).filter { $0.tipo == .tramoAudio }.map(\.t)
        try igual(todas, [10, 14, 20, 24])
        let sinElSuyo = anclas(proyecto: p, clics: [], cabezal: 0, excluir: .tramo(.musica, 0)).filter { $0.tipo == .tramoAudio }.map(\.t)
        try igual(sinElSuyo, [20, 24])
    }

    // MARK: La pista en la línea

    prueba("pista de música: la altura de la línea") {
        try cerca(GeometriaMusica.y(1), 18, 0)
        try cerca(GeometriaMusica.y(0), 38, 0)
        try cerca(GeometriaMusica.y(2), 9, 0)
        try cerca(GeometriaMusica.y(0.7), 24, 0)
        try cerca(GeometriaMusica.y(1.5), 14, 0)                 // 13,5 al punto entero
        try cerca(GeometriaMusica.y(3), 9, 0); try cerca(GeometriaMusica.y(-1), 38, 0)
        try cerca(GeometriaMusica.y(.nan), 18, 0)
    }

    prueba("pista de música: dónde quiebra la línea") {
        let receta = recetaMusica(tramos: [tramo(0.5, 4, 0.5), tramo(57, 59.5, 0)], entrada: 2, salida: 0)
        try igual(quiebresMusica(pedidoMusica(receta, mapa: .identidad(duracion: 60))), [0, 0.5, 2, 4, 5, 56, 57, 59.5, 60])
    }

    prueba("pista de música: los puntos de la línea") {
        let v = vista60()
        // Todo rectas: un punto por quiebre, en puntos enteros.
        let recto = pedidoMusica(recetaMusica(tramos: [tramo(25.5, 29.5, 1.5)]), mapa: .identidad(duracion: 60))
        let puntos = puntosLineaMusica(quiebresMusica(recto), pedido: { recto.pedido(en: $0) }, x: { v.xFinal($0) })
        try igual(puntos, [CGPoint(x: 14, y: 18), CGPoint(x: 259, y: 18), CGPoint(x: 269, y: 14), CGPoint(x: 309, y: 14), CGPoint(x: 319, y: 18),
                           CGPoint(x: 614, y: 18)])
        // La entrada de la música (4 s) pisa la Entrada de un silencio (de 1 a 3 s): ahí la línea es curva y lleva más puntos.
        let curvo = pedidoMusica(recetaMusica(tramos: [tramo(3, 10, 0, entrada: 2)], entrada: 4), mapa: .identidad(duracion: 60))
        try igual(quiebresMusica(curvo), [0, 1, 3, 4, 10, 11, 60])
        let c = puntosLineaMusica(quiebresMusica(curvo), pedido: { curvo.pedido(en: $0) }, x: { v.xFinal($0) })
        try igual(c.count, 7 + 6)                                    // 20 pt de curva: un punto cada 3
        try igual(c[1], CGPoint(x: 24, y: 33)); try igual(c[8], CGPoint(x: 44, y: 38))
        try esperar(zip(c, c.dropFirst()).allSatisfy { $0.x < $1.x }, "los puntos van de izquierda a derecha")
        let t = 1 + 2 * 3.0 / 7
        try cerca(Double(c[4].y), GeometriaMusica.yFina(t / 4 * (1 - (t - 1) / 2)), 1e-9)
        try esperar(Double(c[4].y) < 33, "la curva sube sobre la recta entre sus extremos")
    }

    prueba("pista de música: qué se agarra") {
        // Un tramo de 25,5 a 29,5 al 150 % (x de 269 a 309, línea en y = 14) y la entrada de la música en 2 s (x = 34).
        let receta = recetaMusica(tramos: [tramo(25.5, 29.5, 1.5)], entrada: 2)
        try igual(golpe(259, 18, receta), .fundido(0, entrada: true))        // el aro de la Entrada, 1 s antes del tramo
        try igual(golpe(319, 20, receta), .fundido(0, entrada: false))
        try igual(golpe(34, 18, receta), .punta(entrada: true))
        try igual(golpe(614, 18, receta), .punta(entrada: false))            // sin salida, el aro va en el final
        try igual(golpe(270, 30, receta), .borde(0, inicio: true))
        try igual(golpe(307, 30, receta), .borde(0, inicio: false))
        try igual(golpe(289, 14, receta), .linea(0))
        try igual(golpe(289, 19, receta), .linea(0))                         // a 5 pt de la línea
        try igual(golpe(289, 30, receta), .cuerpo(0))
        try igual(golpe(289, 30, receta, pastillas: [0: CGRect(x: 275, y: 22, width: 28, height: 18)]), .linea(0))
        try igual(golpe(400, 18, receta), .lineaLibre(inicio: 29.5, fin: 60))   // la línea donde no hay tramo: el trecho libre
        try igual(golpe(100, 22, receta), .lineaLibre(inicio: 0, fin: 25.5))
        try igual(golpe(400, 30, receta), .nada)                             // lejos de la línea
        try igual(golpe(34, 30, receta), .nada)                              // el aro tiene 7 pt a la redonda
        // Un tramo al 100 % (lo que deja dividir) no tiene aros: donde irían se agarra la línea.
        let partes = recetaMusica(tramos: [tramo(0, 20, 1), tramo(20, 60, 1)])
        try igual(golpe(204, 18, partes), .linea(0))
        try igual(golpe(224, 18, partes), .linea(1))
        try igual(golpe(214, 30, partes), .borde(0, inicio: false))          // el corte, por el borde del primero
    }

    prueba("pista de música: los aros van sobre la línea") {
        // Un silencio de 10 a 20 (x de 114 a 214) y, pegado, uno al 60 %: el aro de la Salida del silencio cae 1 s después
        // del corte, sobre el 60 % (y = 26). La Entrada del 60 % queda tapada por el silencio y no lleva aro.
        let receta = recetaMusica(tramos: [tramo(10, 20, 0), tramo(20, 30, 0.6)])
        try igual(golpe(224, 26, receta), .fundido(0, entrada: false))
        try igual(golpe(228, 30, receta), .fundido(0, entrada: false))       // a 7 pt a la redonda manda el aro
        try igual(golpe(204, 38, receta), .linea(0))                         // donde iría el aro tapado, la línea del silencio
        try igual(golpe(204, 18, receta), .cuerpo(0))
        try igual(golpe(190, 38, receta), .linea(0))
        try igual(golpe(190, 24, receta), .cuerpo(0))
        // Bajo la entrada de la música (4 s) el aro de un tramo baja con la línea: en el segundo 1 pide el 25 % (y = 33).
        let conEntrada = recetaMusica(tramos: [tramo(2, 10, 1.5)], entrada: 4)
        try igual(golpe(24, 33, conEntrada), .fundido(0, entrada: true))
        try igual(golpe(24, 18, conEntrada), .nada)
    }

    prueba("pista de música: la línea dentro del rango marcado") {
        let receta = recetaMusica()
        let rango = (inicio: 36.0, fin: 41.5)
        try igual(golpe(400, 18, receta, rango: rango), .lineaRango)
        try igual(golpe(400, 30, receta, rango: rango), .nada)
        try igual(golpe(500, 18, receta, rango: rango), .lineaLibre(inicio: 0, fin: 60))   // fuera del rango, la línea libre
        try igual(golpe(400, 18, receta), .lineaLibre(inicio: 0, fin: 60))
    }

    prueba("pista de música: el puntero de cada parte") {
        try igual(cursorMusica(.linea(0)), .subirBajar)
        try igual(cursorMusica(.lineaRango), .subirBajar)
        try igual(cursorMusica(.lineaLibre(inicio: 0, fin: 60)), .subirBajar)
        try igual(cursorMusica(.fundido(0, entrada: true)), .estirar)
        try igual(cursorMusica(.punta(entrada: false)), .estirar)
        try igual(cursorMusica(.borde(0, inicio: true)), .estirar)
        try igual(cursorMusica(.cuerpo(0)), .mano)
        try igual(cursorMusica(.nada), .flecha)
    }

    prueba("pista de música: la onda muestra cómo va a sonar") {
        let picos = [UInt8](repeating: 128, count: 1000)                     // 10 s a media altura
        let llena = ondaMusica(picos: picos, desde: 0, paso: 0.5, columnas: 4) { _ in 1 }
        let esperada = min(1, pow(128.0 / 255, 0.75) * 1.25)
        for a in llena { try cerca(a, esperada, 1e-9) }
        let mitad = ondaMusica(picos: picos, desde: 0, paso: 0.5, columnas: 4) { $0 < 1 ? 1 : 0.4 }
        try cerca(mitad[0], esperada, 1e-9)
        try esperar(mitad[3] < mitad[0] && mitad[3] > 0, "bajo la voz se ve más chica: \(mitad)")
        let muda = ondaMusica(picos: picos, desde: 0, paso: 0.5, columnas: 2) { _ in 0 }
        try igual(muda, [0, 0])
        let fuera = ondaMusica(picos: picos, desde: 20, paso: 0.5, columnas: 2) { _ in 1 }   // pasado el archivo no hay onda
        try igual(fuera, [0, 0])
        try igual(ondaMusica(picos: [255], desde: 0, paso: 0.01, columnas: 1) { _ in 2 }, [1])   // nunca pasa del carril
    }

    prueba("pista de música: los picos del archivo, solo hasta donde vale") {
        let c = FileManager.default.temporaryDirectory.appendingPathComponent("seer-picos-musica-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: c, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: c) }
        let url = c.appendingPathComponent("musica.mov")
        try escribirAudioPrueba(url, frecuencia: 440, duracion: 4, inicio: 0, amplitud: 0.3)
        let picos = PicosMusica()
        try esperar(picos.picos(url, hasta: 4) == nil)                       // nunca calcula al leer
        let listo = DispatchSemaphore(value: 0)
        picos.pedir(url, hasta: 2.5) { listo.signal() }
        try esperar(listo.wait(timeout: .now() + 10) == .success, "no llegaron los picos")
        guard let p = picos.picos(url, hasta: 2.5) else { throw Falla(description: "no quedaron guardados") }
        try igual(p.count, 250)
        for (i, v) in p.enumerated() where i > 0 { try esperar(v >= 73 && v <= 80, "pico \(i) = \(v)") }
        try esperar(picos.picos(url, hasta: 4) == nil)                       // otro largo es otro pedido
        try igual((try FileManager.default.contentsOfDirectory(atPath: c.path)), ["musica.mov"])   // no escribe nada en disco
    }

    // MARK: Fila de ajustes y textos

    prueba("pista de música: la fila de un tramo trae Entrada y Salida") {
        let p = proyectoConMusica(recetaMusica(tramos: [tramo(25.5, 29.5, 1.5, entrada: 2)]))
        let mapa = MapaTiempo(contenido: p.contenido, duracion: 60)
        guard case .tramo(let f) = contenidoFila(proyecto: p, seleccion: .tramo(.musica, 0), rango: nil, mapa: mapa) else {
            throw Falla(description: "no es la fila de un tramo")
        }
        try igual(f.titulo, "Volumen de música")
        try igual(f.volumen, 150)
        try igual(f.entrada, 2); try igual(f.salida, 1)
        try igual(f.botonSilencio, "Silenciar")
        try igual(f.ayuda, "0 % es silencio; 100 % es el volumen normal de la música")
        var q = p
        q.audio.voz = [tramo(1, 2, 0)]
        guard case .tramo(let voz) = contenidoFila(proyecto: q, seleccion: .tramo(.voz, 0), rango: nil, mapa: mapa) else {
            throw Falla(description: "no es la fila de un tramo")
        }
        try igual(voz.titulo, "Volumen de voz")
        try igual(voz.entrada, nil); try igual(voz.salida, nil)
        try igual(voz.botonSilencio, "Devolver al 100 %")
        try igual(voz.ayuda, "0 % es silencio; 100 % es el volumen grabado")
    }

    prueba("pista de música: la fila de la música completa") {
        var p = proyectoConMusica(recetaMusica(entrada: 2, salida: 4))
        let mapa = MapaTiempo(contenido: p.contenido, duracion: 60)
        guard case .musica(let f) = contenidoFila(proyecto: p, seleccion: .musica, rango: nil, mapa: mapa) else {
            throw Falla(description: "no es la fila de la música")
        }
        try igual(f.entrada, 2); try igual(f.salida, 4)
        try igual(f.estilo, estiloMusica("lofi")?.nombre ?? "")
        try igual(f.ayuda, "Tira de la línea para subir o bajar el volumen. Para cambiar solo una parte, divide con C o con doble clic")
        let r = RangoMarcado(barra: .audio(.musica), inicio: 36, fin: 41.5)
        guard case .rangoAudio(let rango, let carril) = contenidoFila(proyecto: p, seleccion: nil, rango: r, mapa: mapa) else {
            throw Falla(description: "no es la fila de un rango de audio")
        }
        try igual(carril, .musica)
        try igual(rango.duracion, "5,50 s")
        try igual(tituloRangoAudio(.musica), "Rango en Música")
        p.audio.musica?.encendida = false
        try igual(contenidoFila(proyecto: p, seleccion: .musica, rango: nil, mapa: mapa), .atajos)
    }

    prueba("pista de música: los campos de los fundidos") {
        try cerca(pasoCampoFundido(1, flecha: 1, mayusculas: false, minimo: 0.1, maximo: 10), 1.1, 1e-12)
        try cerca(pasoCampoFundido(1, flecha: -1, mayusculas: true, minimo: 0.1, maximo: 10), 0.5, 1e-12)
        try cerca(pasoCampoFundido(0.1, flecha: -1, mayusculas: false, minimo: 0.1, maximo: 10), 0.1, 1e-12)
        try cerca(pasoCampoFundido(14.8, flecha: 1, mayusculas: true, minimo: 0, maximo: 15), 15, 1e-12)
        try cerca(confirmarCampoFundido("2,5", actual: 1, minimo: 0.1, maximo: 10), 2.5, 1e-12)
        try cerca(confirmarCampoFundido("0.8 s", actual: 1, minimo: 0.1, maximo: 10), 0.8, 1e-12)
        try cerca(confirmarCampoFundido("40", actual: 1, minimo: 0, maximo: 15), 15, 1e-12)
        try cerca(confirmarCampoFundido("hola", actual: 1.2, minimo: 0, maximo: 15), 1.2, 1e-12)
    }

    prueba("pista de música: con la música apagada no hay ningún estilo elegido") {
        try igual(estiloMusicaResaltado(nil), nil)                           // sin receta: nada sonaría todavía
        var receta = recetaMusica()
        try igual(estiloMusicaResaltado(receta), "lofi")
        receta.encendida = false
        try igual(estiloMusicaResaltado(receta), nil)
        receta.encendida = true
        receta.estilo = "de-otra-version"
        try igual(estiloMusicaResaltado(receta), nil)                        // un estilo que este programa no conoce
    }

    prueba("pista de música: textos") {
        try igual(nombreCarril(.musica), "Música")
        try igual(puntaVolumenMusica(0.7).texto, "Volumen"); try igual(puntaVolumenMusica(0.7).detalle, "70 %")
        try igual(puntaVolumenMusica(0).detalle, "0 %, silencio")
        try igual(formatoFundido(1), "1,0 s"); try igual(formatoFundido(2.5), "2,5 s"); try igual(formatoFundido(12), "12,0 s")
        try igual(puntaFundidoTramo(entrada: true, 1).texto, "Entrada"); try igual(puntaFundidoTramo(entrada: false, 0.4).detalle, "0,4 s")
        try igual(puntaFundidoMusica(entrada: true, 2).texto, "La música entra en")
        try igual(puntaFundidoMusica(entrada: false, 4).texto, "La música sale en")
        try igual(texto(.tramoAl(70)), "Tramo al 70 %")
        try igual(texto(.musicaNoSeCorta), "La música no se corta: silencia el rango con S")
        try igual(texto(.musicaDividida(12.5)), "Música dividida en \(formatoTiempo(12.5)): tira de la línea de cada parte")
        try igual(texto(.musicaMuyCerca), "Muy cerca de otro corte: cada parte necesita al menos 6 cuadros")
        try igual(texto(.tramoSeparado), "Tramo separado: tira de su línea para cambiarle el volumen")
        try igual(etiquetaCabeceraMusica(estilo: "Jazz de café", primera: false), "Música, Jazz de café")
        try igual(etiquetaCabeceraMusica(estilo: "", primera: true), "Audio, Música")
    }
}
