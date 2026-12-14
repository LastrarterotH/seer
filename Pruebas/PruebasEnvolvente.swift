import Foundation

private func tramo(_ i: Double, _ f: Double, _ v: Double) -> TramoAudio { TramoAudio(inicio: i, fin: f, volumen: v) }
private func ganancia(_ i: Double, _ f: Double, _ g: Double) -> GananciaVoz { GananciaVoz(inicio: i, fin: f, ganancia: g) }

/// La ganancia de la envolvente en `tf` (segundos del video final) con su valor esperado.
private func cercaGanancia(_ e: Envolvente, _ tf: Double, _ esperado: Double, linea: Int = #line) throws {
    try cerca(e.ganancia(en: tf), esperado, 1e-9, linea: linea)
}

/// Un seno de 440 Hz de esta amplitud, 1 s a 48 kHz, por un limitador nuevo: el máximo absoluto de la salida y el
/// error más grande contra la entrada.
private func pasarSeno(amplitud: Double) -> (maximo: Float, error: Float) {
    var l = Limitador(frecuencia: 48_000)
    var maximo: Float = 0, error: Float = 0
    for k in 0..<48_000 {
        let x = Float(amplitud * sin(2 * Double.pi * 440 * Double(k) / 48_000))
        let y = l.procesar(x)
        maximo = max(maximo, abs(y))
        error = max(error, abs(y - x))
    }
    return (maximo, error)
}

func pruebasEnvolvente() {
    prueba("envolvente: una ganancia corta entre dos no da saltos") {
        func salto(_ medio: [GananciaVoz]) -> Double {
            let e = Envolvente(tramos: [], ganancias: medio, mapa: .identidad(duracion: 60))
            var previo = e.ganancia(en: 29), mayor = 0.0
            for k in 1...20_000 {
                let v = e.ganancia(en: 29 + Double(k) * 0.0001)
                mayor = max(mayor, abs(v - previo))
                previo = v
            }
            return mayor
        }
        func g(_ a: Double, _ b: Double, _ v: Double) -> GananciaVoz { GananciaVoz(inicio: a, fin: b, ganancia: v) }
        let corta = [g(0, 30, 1), g(30, 30.3, 2), g(30.3, 60, 1)]
        for (nombre, caso) in [("0,3 s", corta),
                               ("0,1 s", [g(0, 30, 1), g(30, 30.1, 2), g(30.1, 60, 1)]),
                               ("0,2 s a 10", [g(0, 30, 1.25), g(30, 30.2, 10), g(30.2, 60, 1.25)])] {
            let m = salto(caso)
            try esperar(m <= 0.01, "salto de \(m) con la ventana de \(nombre)")
        }
        let e = Envolvente(tramos: [], ganancias: corta, mapa: .identidad(duracion: 60))
        let centro = e.ganancia(en: 30.15)
        try esperar(centro > 1 && centro <= 2, "centro \(centro)")   // la rampa sube hasta 2 justo en el centro
        try cerca(e.ganancia(en: 29.5), 1, 1e-9)
        try cerca(e.ganancia(en: 30.8), 1, 1e-9)
    }
    prueba("envolvente: curva por puntos") {
        let c = Envolvente(curva: [PuntoCurva(t: 1, valor: 0.5), PuntoCurva(t: 3, valor: 1), PuntoCurva(t: 4, valor: 0.25)])
        try cercaGanancia(c, 0, 0.5); try cercaGanancia(c, 1, 0.5)                  // constante antes del primero
        try cercaGanancia(c, 2, 0.75); try cercaGanancia(c, 3, 1)                    // lineal entre puntos
        try cercaGanancia(c, 3.5, 0.625); try cercaGanancia(c, 4, 0.25); try cercaGanancia(c, 9, 0.25)
        try esperar(!c.neutra, "con curva no es neutra")
        try esperar(!c.superaUno, "la curva no pide limitador")
        try esperar(!Envolvente(curva: []).neutra, "una curva vacía sigue siendo curva")
        try cercaGanancia(Envolvente(curva: []), 5, 1)
        try cercaGanancia(Envolvente(curva: [PuntoCurva(t: 2, valor: 0.3)]), 0, 0.3)
        // Las envolventes de Voz y Apps de hoy no cambian: sin curva y con los mismos valores.
        let v = Envolvente(tramos: [tramo(4, 6, 0)], ganancias: [ganancia(0, 10, 2)], mapa: .identidad(duracion: 10))
        try esperar(v.curva == nil, "sin curva")
        try esperar(!v.neutra, "tiene tramos")
        try cercaGanancia(v, 5, 0); try cercaGanancia(v, 3.94, 1); try cercaGanancia(v, 3.5, 2)
        try esperar(Envolvente(tramos: [], ganancias: [], mapa: .identidad(duracion: 10)).neutra, "sin nada es neutra")
    }
    prueba("limitador: reiniciar devuelve la ganancia a 1") {
        var l = Limitador(frecuencia: 48_000)
        _ = l.procesar(2)                                  // un pico fuerte baja la ganancia
        try esperar(abs(l.procesar(0.5)) < 0.5, "debería seguir con la ganancia baja")
        l.reiniciar()
        try cerca(Double(l.procesar(0.5)), 0.5, 1e-6)
    }
    prueba("envolvente: tramo con rampas por fuera") {
        let e = Envolvente(tramos: [tramo(4, 6, 0)], ganancias: [], mapa: .identidad(duracion: 10))
        for t in [5.0, 4, 6] { try cercaGanancia(e, t, 0) }
        try cercaGanancia(e, 3.94, 0.5)
        try cercaGanancia(e, 3.88, 1)
        try cercaGanancia(e, 6.06, 0.5)
        try cercaGanancia(e, 6.12, 1)
        try cercaGanancia(e, 2, 1)
    }
    prueba("envolvente: tramos cercanos sin rebote") {
        let e = Envolvente(tramos: [tramo(2, 3, 0), tramo(3.1, 4, 2)], ganancias: [], mapa: .identidad(duracion: 10))
        try cercaGanancia(e, 3.05, 1)
        try cercaGanancia(e, 3, 0)
        try cercaGanancia(e, 3.1, 2)
    }
    prueba("envolvente: sigue el video final") {
        // mapaC: (0,2) ×1, (2,4) cortado, (4,8) ×2, (8,10) ×1; en el final, (4,8) queda en (2,4).
        let e = Envolvente(tramos: [tramo(5, 7, 2)], ganancias: [], mapa: mapaC())
        try igual(e.tramos, [TramoFinal(inicio: 2.5, fin: 3.5, valor: 2)])
        try cercaGanancia(e, 2.44, 1.5)
        let enCorte = Envolvente(tramos: [tramo(2.5, 3.5, 0)], ganancias: [], mapa: mapaC())
        try igual(enCorte.tramos, [])
        try esperar(enCorte.neutra, "un tramo dentro del corte no entra")
        let cruza = Envolvente(tramos: [tramo(1, 5, 0)], ganancias: [], mapa: mapaC())
        try igual(cruza.tramos, [TramoFinal(inicio: 1, fin: 2.5, valor: 0)])
    }
    prueba("envolvente: ganancias de Emparejar") {
        let gs = [ganancia(0, 5, 2), ganancia(5, 10, 0.5)]
        let e = Envolvente(tramos: [], ganancias: gs, mapa: .identidad(duracion: 10))
        try cercaGanancia(e, 2, 2)
        try cercaGanancia(e, 4.75, 2)
        try cercaGanancia(e, 5, 1.25)
        try cercaGanancia(e, 5.25, 0.5)
        let conTramo = Envolvente(tramos: [tramo(4, 6, 0)], ganancias: gs, mapa: .identidad(duracion: 10))
        try cercaGanancia(conTramo, 5, 0)
    }
    prueba("Envolvente: el empalme baja a 0 y vuelve en 0,02 s") {
        let e = Envolvente(tramos: [], ganancias: [], mapa: .identidad(duracion: 4), empalmes: [2])
        try cerca(e.ganancia(en: 2.0), 0, 1e-6); try cerca(e.ganancia(en: 1.99), 0.5, 0.01); try cerca(e.ganancia(en: 2.01), 0.5, 0.01)
        try cerca(e.ganancia(en: 1.97), 1, 1e-6); try cerca(e.ganancia(en: 2.03), 1, 1e-6)
        try esperar(!e.neutra)
        try esperar(!e.superaUno)
    }
    prueba("Envolvente: un empalme dentro de un pedazo cortado no lleva fundido") {
        let mapa = MapaTiempo(contenido: [Pedazo(inicio: 0, fin: 1.5), Pedazo(inicio: 1.5, fin: 2.5, cortado: true),
                                          Pedazo(inicio: 2.5, fin: 4)], duracion: 4)
        let e = Envolvente(tramos: [], ganancias: [], mapa: mapa, empalmes: [2])
        for i in 0...Int((mapa.duracionFinal / 0.005).rounded()) {
            try igual(e.ganancia(en: Double(i) * 0.005), 1)
        }
        try esperar(e.neutra, "sin fundido que aplicar, el audio pasa tal cual")
    }
    prueba("Envolvente: en un pedazo acelerado el fundido dura 0,02 s del video final") {
        // ×4 de 1 a 3: el empalme 2 de la grabación cae en 1,25 s del video final.
        let mapa = MapaTiempo(contenido: [Pedazo(inicio: 0, fin: 1), Pedazo(inicio: 1, fin: 3, velocidad: 4),
                                          Pedazo(inicio: 3, fin: 4)], duracion: 4)
        let e = Envolvente(tramos: [], ganancias: [], mapa: mapa, empalmes: [2])
        try cerca(e.ganancia(en: 1.25), 0, 1e-6); try cerca(e.ganancia(en: 1.24), 0.5, 0.01); try cerca(e.ganancia(en: 1.26), 0.5, 0.01)
        try cerca(e.ganancia(en: 1.23), 1, 1e-6); try cerca(e.ganancia(en: 1.27), 1, 1e-6)
    }
    prueba("Envolvente: un empalme en el 0 del video final no lleva fundido") {
        let e = Envolvente(tramos: [], ganancias: [], mapa: .identidad(duracion: 4), empalmes: [0])
        try esperar(e.neutra); try igual(e.ganancia(en: 0), 1); try igual(e.ganancia(en: 0.01), 1)
        // Con el comienzo cortado, el empalme del borde cae en el 0 del video final: antes no suena nada.
        let mapa = MapaTiempo(contenido: [Pedazo(inicio: 0, fin: 1, cortado: true), Pedazo(inicio: 1, fin: 4)], duracion: 4)
        let f = Envolvente(tramos: [], ganancias: [], mapa: mapa, empalmes: [1])
        try esperar(f.neutra); try igual(f.ganancia(en: 0), 1)
    }
    prueba("Envolvente: el fundido del empalme multiplica los tramos y las ganancias") {
        let e = Envolvente(tramos: [tramo(1, 3, 0.5)], ganancias: [ganancia(0, 4, 2)], mapa: .identidad(duracion: 4),
                           empalmes: [2])
        try cerca(e.ganancia(en: 1.5), 1, 1e-9)
        try cerca(e.ganancia(en: 1.99), 0.5, 0.01)
        try cerca(e.ganancia(en: 2), 0, 1e-9)
    }
    prueba("sin empalmes, las envolventes son las de antes, bit a bit") {
        var audio = AudioProyecto()
        audio.voz = [tramo(0.5, 1.5, 0.4), tramo(3, 4.5, 1.8)]
        audio.apps = [tramo(1, 2.2, 0)]
        audio.emparejarVolumen = true
        audio.gananciasVoz = [ganancia(0, 2, 1.3), ganancia(2, 6, 0.7)]
        let mapa = MapaTiempo(contenido: [Pedazo(inicio: 0, fin: 1.2), Pedazo(inicio: 1.2, fin: 2, cortado: true),
                                          Pedazo(inicio: 2, fin: 4, velocidad: 2), Pedazo(inicio: 4, fin: 6)], duracion: 6)
        let e = ComposicionEditada.envolventes(de: audio, mapa: mapa, empalmes: [])
        let ts = (0...Int(mapa.duracionFinal * 1000)).map { Double($0) / 1000 }
        try igual(ts.count, 4201)
        // Las huellas son las que daba el código antes de los empalmes (7bbb4bd).
        try igual(huellaBits(ts.map { e.voz.ganancia(en: $0) }), 18106114297753365780)
        try igual(huellaBits(ts.map { e.apps.ganancia(en: $0) }), 1246076408246429809)
        try esperar(e.voz.empalmes.isEmpty && e.apps.empalmes.isEmpty)
    }
    prueba("envolvente: neutra y supera uno") {
        let m = MapaTiempo.identidad(duracion: 10)
        let vacia = Envolvente(tramos: [], ganancias: [], mapa: m)
        try esperar(vacia.neutra && !vacia.superaUno, "vacía")
        let mixta = Envolvente(tramos: [TramoAudio(inicio: 1, fin: 2, volumen: 0.5)],
                               ganancias: [GananciaVoz(inicio: 0, fin: 4, ganancia: 3)], mapa: .identidad(duracion: 4))
        try esperar(mixta.superaUno, "ganancia de 3 con un tramo al 50 %")
        try esperar(mixta == mixta, "Equatable")
        try cercaGanancia(vacia, 3, 1)
        let alta = Envolvente(tramos: [tramo(1, 2, 1.5)], ganancias: [], mapa: m)
        try esperar(!alta.neutra && alta.superaUno, "tramo al 150 %")
        let doble = Envolvente(tramos: [], ganancias: [ganancia(0, 10, 2)], mapa: m)
        try esperar(!doble.neutra && doble.superaUno, "ganancia de 2")
        let baja = Envolvente(tramos: [tramo(1, 2, 0.5)], ganancias: [], mapa: m)
        try esperar(!baja.neutra && !baja.superaUno, "tramo al 50 %")
    }
    prueba("limpiar voz en vivo: rampa sin saltos") {
        var rampa = RampaFactor(inicial: 1, largo: 480)
        var a = [Float](repeating: -1, count: 1024)
        a.withUnsafeMutableBufferPointer { rampa.avanzar(hacia: 0, cuadros: 1024, en: $0.baseAddress!) }
        try cerca(Double(a[0]), 1 - 1.0 / 480, 1e-6)
        try cerca(Double(a[479]), 0, 1e-6)
        var mayor: Float = 0
        for k in 1..<1024 { mayor = max(mayor, abs(a[k] - a[k - 1])) }
        try esperar(mayor <= 1.0 / 480 + 1e-6, "salto \(mayor)")
        for k in 479..<1024 { try esperar(a[k] == 0, "cuadro \(k) = \(a[k])") }
        for k in 1..<480 { try esperar(a[k] < a[k - 1], "no baja en \(k)") }
        var b = [Float](repeating: -1, count: 256)
        b.withUnsafeMutableBufferPointer { rampa.avanzar(hacia: 0, cuadros: 256, en: $0.baseAddress!) }
        try esperar(b.allSatisfy { $0 == 0 }, "el buffer siguiente no es todo 0")
        var quieta = RampaFactor(inicial: 0.4, largo: 480)
        var c = [Float](repeating: -1, count: 600)
        c.withUnsafeMutableBufferPointer { quieta.avanzar(hacia: 0.4, cuadros: 600, en: $0.baseAddress!) }
        try esperar(c.allSatisfy { $0 == 0.4 }, "sin cambio de objetivo hay rampa")
        // Una rampa partida en dos buffers da lo mismo que en uno.
        var partida = RampaFactor(inicial: 0, largo: 480)
        var d = [Float](repeating: -1, count: 700)
        d.withUnsafeMutableBufferPointer {
            partida.avanzar(hacia: 1, cuadros: 100, en: $0.baseAddress!)
            partida.avanzar(hacia: 1, cuadros: 600, en: $0.baseAddress! + 100)
        }
        try cerca(Double(d[99]), 100.0 / 480, 1e-6)
        try cerca(Double(d[479]), 1, 1e-6)
        try esperar(d[480...].allSatisfy { $0 == 1 }, "no termina en 1")
    }
    prueba("limitador") {
        let fuerte = pasarSeno(amplitud: 1.6)
        try esperar(fuerte.maximo <= Limitador.umbral + 1e-6, "máximo \(fuerte.maximo)")
        try esperar(fuerte.maximo > 0.85, "el limitador no debe apagar la señal: máximo \(fuerte.maximo)")
        let suave = pasarSeno(amplitud: 0.5)
        try esperar(suave.error < 1e-6, "error \(suave.error)")
    }
}
