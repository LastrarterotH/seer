import Foundation

func pruebasPistas() {
    func m(_ t: Double, _ x: Double, _ y: Double) -> MuestraMouse { MuestraMouse(t: t, x: x, y: y, forma: .flecha) }
    let area = CGSize(width: 1600, height: 1000)

    // Mueve hasta t=1 (600 pt/s), queda quieto hasta t=5, vuelve a moverse desde t=5.
    func caso() -> [MuestraMouse] {
        var s: [MuestraMouse] = []
        for i in 0...720 {
            let t = Double(i) / 120
            if t <= 1 { s.append(m(t, 100 + 600 * t, 200)) }
            else if t < 5 { s.append(m(t, 700, 200)) }
            else { s.append(m(t, 700 + 600 * (t - 5) + 5, 200)) }
        }
        return s
    }

    prueba("suavizar no mueve un mouse quieto") {
        let q = (0..<120).map { m(Double($0) / 120, 50, 50) }
        let p = suavizar(q, frecuencia: 5)
        try cerca(p.posicion(en: 0.5).x, 50, 0.001)
        try cerca(p.posicion(en: 0.5).y, 50, 0.001)
    }
    prueba("suavizar: resorte críticamente amortiguado") {
        var e: [MuestraMouse] = []
        for i in -120...240 { let t = Double(i) / 120; e.append(m(t, t < 0 ? 0 : 100, 0)) }
        let p = suavizar(e, frecuencia: 3)
        try cerca(p.posicion(en: 0.1).x, 56.2, 2.0)
        try esperar((0...480).allSatisfy { p.posicion(en: Double($0) / 240).x <= 100.0001 })
        try esperar(p.posicion(en: 1.0).x > 99.9)
    }
    prueba("suavizar salta en el empalme sin deslizarse") {
        // x = 0 hasta 1,996 s y x = 1000 desde 2,004 s, cada 1/120 (y de 0 a 600), sin muestra en el empalme 2
        let s = muestrasConEmpalme()
        let p = suavizar(s, frecuencia: 1.0, empalmes: [2])
        try cerca(p.posicion(en: 2.0).x, 1000, 0.5); try cerca(p.posicion(en: 2.05).x, 1000, 0.5)
        try cerca(p.posicion(en: 2.0).y, 600, 0.5); try cerca(p.posicion(en: 2.05).y, 600, 0.5)
        let sin = suavizar(s, frecuencia: 1.0)
        try esperar(sin.posicion(en: 2.05).x < 900)      // sin empalme sí se desliza
        try igual(p.posicion(en: 1.9), sin.posicion(en: 1.9))   // antes del empalme, lo mismo de siempre
    }
    prueba("suavizar: con el muestreo real, el cursor (f 10,7) y el zoom (f 1) ya están del otro lado en 2,01 y 2,2 s") {
        // La última muestra antes del empalme y la primera después, desfasadas como en una grabación a 120 Hz.
        for (antes, despues) in [(0.0001, 0.008), (0.004, 0.004), (0.008, 0.0001)] {
            let s = muestrasConEmpalme(antes: antes, despues: despues)
            for f in [frecuenciaCursor(suavizado: 0.3), 1.0] {
                let p = suavizar(s, frecuencia: f, empalmes: [2])
                for t in [2.01, 2.2] {
                    let q = p.posicion(en: t)
                    try esperar(abs(q.x - 1000) < 1e-9 && abs(q.y - 600) < 1e-9, "antes \(antes), después \(despues), f \(f): \(q) en \(t)")
                }
            }
        }
    }
    prueba("PistaMouse no interpola a través de un empalme: posición y forma") {
        let s = [m(1.996, 0, 0), MuestraMouse(t: 2.004, x: 1000, y: 600, forma: .mano)]
        let p = PistaMouse(muestras: s, empalmes: [2])
        try igual(p.posicion(en: 1.999), CGPoint(x: 0, y: 0)); try igual(p.forma(en: 1.999), .flecha)
        try igual(p.posicion(en: 2.0), CGPoint(x: 1000, y: 600)); try igual(p.forma(en: 2.0), .mano)
        try igual(p.posicion(en: 2.002), CGPoint(x: 1000, y: 600)); try igual(p.forma(en: 2.002), .mano)
        let sin = PistaMouse(muestras: s)
        try cerca(sin.posicion(en: 2.0).x, 500, 1e-6); try igual(sin.forma(en: 2.002), .flecha)   // sin empalmes, como siempre
    }
    prueba("opacidad: con un empalme, fuera del área se mira sin interpolar a través de la pausa") {
        // Antes de la pausa el mouse estaba muy fuera del área; después, dentro.
        let s = [m(1.996, -1000, 200), m(2.004, 500, 200), m(3, 500, 200)]
        let con = PistaOpacidad(muestras: s, clics: [], tamanoPuntos: area, ocultarQuieto: false, empalmes: [2])
        let sin = PistaOpacidad(muestras: s, clics: [], tamanoPuntos: area, ocultarQuieto: false)
        try cerca(con.opacidad(en: 2.001), 1, 1e-9)
        try cerca(sin.opacidad(en: 2.001), 0, 1e-9)   // interpolado, el punto aún cae fuera
        try cerca(con.opacidad(en: 1.999), 0, 1e-9)
    }
    prueba("suavizar: un empalme en 0 o antes de la primera muestra no cambia nada") {
        let s = muestrasConEmpalme()
        try igual(suavizar(s, frecuencia: 1.0, empalmes: [0]).muestras, suavizar(s, frecuencia: 1.0).muestras)
        let tarde = Array(s.dropFirst(12))   // la primera muestra pasado 0,1 s
        try igual(suavizar(tarde, frecuencia: 1.0, empalmes: [0, 0.05, 0.1]).muestras, suavizar(tarde, frecuencia: 1.0).muestras)
    }
    prueba("suavizar: el corte seco va en tiempo de grabación, aunque el empalme caiga en un pedazo cortado o acelerado") {
        let s = muestrasConEmpalme()
        let con = suavizar(s, frecuencia: 1.0, empalmes: [2]), sin = suavizar(s, frecuencia: 1.0)
        // Cortado de 1,5 a 2,5: el primer instante tras el corte (1,5 s del video final) es 2,5 s de la grabación.
        let cortado = MapaTiempo(contenido: [Pedazo(inicio: 0, fin: 1.5), Pedazo(inicio: 1.5, fin: 2.5, cortado: true),
                                             Pedazo(inicio: 2.5, fin: 4)], duracion: 4)
        let tras = cortado.aGrabacion(1.5)
        try cerca(con.posicion(en: tras).x, 1000, 0.5)
        try esperar(sin.posicion(en: tras).x < 900, "sin empalme, tras el corte el cursor viene deslizándose")
        // ×4 de 1 a 3: el empalme cae en 1,25 s del video final; un cuadro después (a 60 cps) ya está del otro lado.
        let acelerado = MapaTiempo(contenido: [Pedazo(inicio: 0, fin: 1), Pedazo(inicio: 1, fin: 3, velocidad: 4),
                                               Pedazo(inicio: 3, fin: 4)], duracion: 4)
        let t = acelerado.aGrabacion(1.25 + 1.0 / 60)
        try cerca(con.posicion(en: t).x, 1000, 0.5)
        try esperar(sin.posicion(en: t).x < 900)
    }
    prueba("sin empalmes, el suavizado del cursor y del zoom da la pista de antes, bit a bit") {
        // Un mouse que va en diagonal, se queda quieto y vuelve a moverse, cada 1/120 s durante 6 s.
        var s: [MuestraMouse] = []
        for i in 0...720 {
            let t = Double(i) / 120
            if t <= 1 { s.append(m(t, 100 + 600 * t, 200 + 300 * t)) }
            else if t < 5 { s.append(m(t, 700, 500)) }
            else { s.append(m(t, 700 + 600 * (t - 5) + 5, 500 - 200 * (t - 5))) }
        }
        func plano(_ p: PistaMouse) -> [Double] { p.muestras.flatMap { [$0.t, $0.x, $0.y] } }
        var ev = Eventos(anchoPixeles: 3200, altoPixeles: 2000, escala: 2, duracion: 6, pantallaInicio: 1000, muestras: s, clics: [])
        ev.empalmes = []
        let cursor = suavizar(s, frecuencia: 5, empalmes: []), zoom = pistaDeZoom(ev)
        // Las huellas son las que daba el código antes de los empalmes (7bbb4bd).
        try igual(cursor.muestras.count, 1441); try igual(huellaBits(plano(cursor)), 14795126944100142144)
        try igual(zoom.muestras.count, 1441); try igual(huellaBits(plano(zoom)), 13235639761196653571)
    }
    prueba("frecuencia según suavizado") {
        try cerca(frecuenciaCursor(suavizado: 0), 14, 1e-9)
        try cerca(frecuenciaCursor(suavizado: 1), 3, 1e-9)
        try cerca(frecuenciaCursor(suavizado: 0.3), 10.7, 1e-9)
    }
    prueba("posicion interpola, satura en los extremos y forma toma la anterior") {
        let s = [MuestraMouse(t: 1, x: 0, y: 0, forma: .flecha), MuestraMouse(t: 2, x: 10, y: 20, forma: .mano)]
        let p = PistaMouse(muestras: s)
        try cerca(p.posicion(en: 1.5).x, 5, 1e-9)
        try cerca(p.posicion(en: 1.5).y, 10, 1e-9)
        try cerca(p.posicion(en: 0).x, 0, 1e-9)
        try cerca(p.posicion(en: 9).y, 20, 1e-9)
        try igual(p.forma(en: 1.5), .flecha)
        try igual(p.forma(en: 2.5), .mano)
        try igual(p.forma(en: 0), .flecha)
    }
    prueba("el cursor se oculta tras 2 s quieto y vuelve al moverse") {
        let o = PistaOpacidad(muestras: caso(), clics: [], tamanoPuntos: area, ocultarQuieto: true)
        try cerca(o.opacidad(en: 2.9), 1, 1e-6)
        try cerca(o.opacidad(en: 3.15), 0.5, 0.01)
        try cerca(o.opacidad(en: 3.4), 0, 1e-6)
        try cerca(o.opacidad(en: 5.075), 0.5, 0.05)
        try cerca(o.opacidad(en: 5.2), 1, 1e-6)
    }
    prueba("sin parpadeo al llegar la primera muestra") {
        let o = PistaOpacidad(muestras: [m(0.008, 100, 100), m(1, 100, 100)], clics: [], tamanoPuntos: area, ocultarQuieto: true)
        try cerca(o.opacidad(en: 0), 1, 1e-6)
        try cerca(o.opacidad(en: 0.0167), 1, 1e-6)
    }
    prueba("con ocultarQuieto apagado siempre se ve") {
        let o = PistaOpacidad(muestras: caso(), clics: [], tamanoPuntos: area, ocultarQuieto: false)
        try cerca(o.opacidad(en: 4), 1, 1e-6)
    }
    prueba("un clic cuenta como actividad") {
        let c = [Clic(t: 3.5, x: 700, y: 200, boton: .izquierdo, baja: true)]
        let o = PistaOpacidad(muestras: caso(), clics: c, tamanoPuntos: area, ocultarQuieto: true)
        try cerca(o.opacidad(en: 4.0), 1, 1e-6)
    }
    prueba("fuera del área el cursor no se ve") {
        let o = PistaOpacidad(muestras: [m(0, -5, 10), m(1, -5, 10)], clics: [], tamanoPuntos: area, ocultarQuieto: false)
        try cerca(o.opacidad(en: 0.5), 0, 1e-9)
    }
    prueba("sin muestras el cursor no se ve") {
        let o = PistaOpacidad(muestras: [], clics: [], tamanoPuntos: area, ocultarQuieto: true)
        try cerca(o.opacidad(en: 1), 0, 1e-9)
    }
    prueba("pulso de clic") {
        let c = [Clic(t: 2, x: 50, y: 60, boton: .izquierdo, baja: true), Clic(t: 2.1, x: 50, y: 60, boton: .izquierdo, baja: false)]
        try igual(pulsos(en: 2.0, clics: c), [Pulso(centro: CGPoint(x: 50, y: 60), radio: 0, opacidad: 0.55)])
        try cerca(pulsos(en: 2.225, clics: c)[0].opacidad, 0.275, 1e-6)
        try cerca(pulsos(en: 2.0, clics: c)[0].progreso, 0, 1e-9)
        try cerca(pulsos(en: 2.225, clics: c)[0].progreso, 0.5, 1e-9)
        try cerca(pulsos(en: 2.225, clics: c)[0].radio, 26.25, 1e-6)
        try igual(pulsos(en: 2.45, clics: c), [])
        try igual(pulsos(en: 1.9, clics: c), [])
    }

    // La vuelta al punto de partida (decisión 11): el mouse va de (0, 0) a (100, 100) en el primer segundo y se queda.
    func vuelta(_ mapa: MapaTiempo, _ crudas: [MuestraMouse]? = nil) -> (muestras: [MuestraMouse], pista: PistaMouse) {
        let base = crudas ?? [m(0, 0, 0), m(1, 100, 100), m(10, 100, 100)]
        let v = conVueltaAlInicio(base, mapa: mapa)
        return (v, PistaMouse(muestras: v))
    }
    func esta(_ p: CGPoint, _ x: Double, _ y: Double) throws {
        try cerca(Double(p.x), x, 1e-6); try cerca(Double(p.y), y, 1e-6)
    }
    prueba("vuelta: termina donde empezó") {
        let r = vuelta(MapaTiempo.identidad(duracion: 10))
        try esta(r.pista.posicion(en: 8.6), 100, 100)
        try esta(r.pista.posicion(en: 9.28), 50, 50)
        try esta(r.pista.posicion(en: 9.88), 0, 0)
        try esta(r.pista.posicion(en: 10), 0, 0)
        let agregadas = r.muestras.filter { $0.t > 1 && $0.t < 10 }
        try esperar(!agregadas.isEmpty && agregadas.allSatisfy { $0.forma == .flecha })
        try esperar(zip(r.muestras, r.muestras.dropFirst()).allSatisfy { $0.t <= $1.t }, "las muestras no quedan ordenadas")
    }
    prueba("vuelta: con velocidad al final") {
        let mapa = MapaTiempo(contenido: [Pedazo(inicio: 0, fin: 5), Pedazo(inicio: 5, fin: 10, velocidad: 2)], duracion: 10)
        let r = vuelta(mapa)
        try cerca(mapa.duracionFinal, 7.5, 1e-9)
        try esta(r.pista.posicion(en: 9.76), 0, 0)
        try esta(r.pista.posicion(en: 7.3), 100, 100)
    }
    prueba("vuelta: con el final cortado") {
        let mapa = MapaTiempo(contenido: [Pedazo(inicio: 0, fin: 8), Pedazo(inicio: 8, fin: 10, cortado: true)], duracion: 10)
        let r = vuelta(mapa)
        try esta(r.pista.posicion(en: 7.88), 0, 0)
        try esta(r.pista.posicion(en: 6.6), 100, 100)
    }
    prueba("vuelta: el inicio cortado") {
        let mapa = MapaTiempo(contenido: [Pedazo(inicio: 0, fin: 1, cortado: true), Pedazo(inicio: 1, fin: 10)], duracion: 10)
        let r = vuelta(mapa)
        try esta(r.pista.posicion(en: 10), 100, 100)
    }
    prueba("vuelta: video corto") {
        let r = vuelta(MapaTiempo.identidad(duracion: 1), [m(0, 0, 0), m(0.3, 100, 0), m(1, 100, 0)])
        try esta(r.pista.posicion(en: 0.9), 0, 0)
        try esta(r.pista.posicion(en: 0.49), 100, 0)
    }
    prueba("vuelta: con suavizado alto termina exacta") {
        func suave(_ mapa: MapaTiempo, _ crudas: [MuestraMouse]? = nil) -> (sin: PistaMouse, con: PistaMouse) {
            let sin = suavizar(vuelta(mapa, crudas).muestras, frecuencia: frecuenciaCursor(suavizado: 1))
            return (sin, asentarAlFinal(sin, destino: .zero, mapa: mapa))
        }
        func termina(_ mapa: MapaTiempo, _ crudas: [MuestraMouse]? = nil) throws {
            let con = suave(mapa, crudas).con
            let d = mapa.duracionFinal
            try esta(con.posicion(en: mapa.aGrabacion(d)), 0, 0)
            try esta(con.posicion(en: mapa.aGrabacion((d * 60).rounded(.down) / 60)), 0, 0)
        }
        // El último cuadro exportado es (round(d * fps) - 1) / fps. Con d de 1,3 a 10 s en pasos de 0,01 s, a 30 y 60 fps,
        // se cubren todos los redondeos posibles de d * fps; en cada uno el cursor ya está en el destino.
        func ultimoCuadro(_ fps: Double) throws {
            var cent = 130
            while cent <= 1000 {
                let d = Double(cent) / 100
                let mapa = MapaTiempo.identidad(duracion: d)
                let con = suave(mapa).con
                let t = (((d * fps).rounded()) - 1) / fps
                let p = con.posicion(en: mapa.aGrabacion(t))
                try esperar(hypot(Double(p.x), Double(p.y)) < 1e-6, "a \(fps) fps con d = \(d) el último cuadro queda en \(p)")
                cent += 1
            }
        }
        try ultimoCuadro(30)
        try ultimoCuadro(60)
        let identidad = MapaTiempo.identidad(duracion: 10)
        let hoy = suave(identidad).sin.posicion(en: 10)
        try esperar(hypot(Double(hoy.x), Double(hoy.y)) > 0.5, "sin asentarAlFinal ya terminaba exacta (\(hoy))")
        let asentada = suave(identidad).con.posicion(en: 10)
        try esperar(hypot(Double(asentada.x), Double(asentada.y)) < 1e-6, "con asentarAlFinal queda en \(asentada)")
        try termina(identidad)
        try termina(MapaTiempo(contenido: [Pedazo(inicio: 0, fin: 5), Pedazo(inicio: 5, fin: 10, velocidad: 2)], duracion: 10))
        try termina(MapaTiempo.identidad(duracion: 1), [m(0, 0, 0), m(0.3, 100, 0), m(1, 100, 0)])
        try termina(identidad, [m(0, 0, 0), m(1, 100, 100), m(5, 100, 100)])
    }
    prueba("vuelta: con el suavizado por defecto casi no cambia") {
        var ms: [MuestraMouse] = []
        for i in 0...120 {
            let k = Double(i) / 120
            ms.append(m(k, 200 + 1200 * k, 200 + 600 * k))
        }
        ms.append(m(10, 1400, 800))
        let mapa = MapaTiempo.identidad(duracion: 10)
        let hoy = suavizar(conVueltaAlInicio(ms, mapa: mapa), frecuencia: frecuenciaCursor(suavizado: 0.3))
        let nueva = asentarAlFinal(hoy, destino: CGPoint(x: 200, y: 200), mapa: mapa)
        var peor = 0.0
        for i in 0...2400 {
            let t = Double(i) / 240
            let a = hoy.posicion(en: t), b = nueva.posicion(en: t)
            peor = max(peor, hypot(Double(a.x - b.x), Double(a.y - b.y)))
        }
        try esperar(peor < 0.5, "la pista cambia \(peor) pt")
    }
    prueba("vuelta: sin muestras") {
        try igual(conVueltaAlInicio([], mapa: MapaTiempo.identidad(duracion: 10)), [])
    }
}
