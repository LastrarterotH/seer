import Foundation

private func ped(_ i: Double, _ f: Double, _ v: Double = 1, cortado: Bool = false, sonido: SonidoPedazo = .automatico) -> Pedazo {
    Pedazo(inicio: i, fin: f, cortado: cortado, velocidad: v, sonido: sonido)
}

private func proyectoCon(_ c: [Pedazo]) -> Proyecto {
    var p = Proyecto.inicial(eventos: Eventos(anchoPixeles: 1, altoPixeles: 1, escala: 1, duracion: c.last?.fin ?? 10,
                                              pantallaInicio: 0, muestras: [], clics: []))
    p.contenido = c
    return p
}
private func unico() -> Proyecto { proyectoCon([ped(0, 10)]) }

private func lista(_ p: Proyecto) -> [[Double]] { p.contenido.map { [$0.inicio, $0.fin] } }

/// Compara contenido: cada pedazo como (inicio, fin, velocidad, cortado) con tolerancia en los tiempos.
private func esperarContenido(_ p: Proyecto, _ e: [Pedazo], linea: Int = #line) throws {
    try igual(p.contenido.count, e.count, linea: linea)
    for (a, b) in zip(p.contenido, e) {
        try cerca(a.inicio, b.inicio, 1e-9, linea: linea)
        try cerca(a.fin, b.fin, 1e-9, linea: linea)
        try igual(a.cortado, b.cortado, linea: linea)
        try cerca(a.velocidad, b.velocidad, 1e-12, linea: linea)
        try igual(a.sonido, b.sonido, linea: linea)
    }
}

/// Ningún pedazo dura menos de 6 cuadros a 60 cps.
private func sinPedazosCortos(_ p: Proyecto, linea: Int = #line) throws {
    for q in p.contenido { try esperar(q.fin - q.inicio >= 0.1 - 1e-9, "pedazo corto \(q)", linea: linea) }
}

func pruebasEdicion() {
    let fps = 60

    prueba("edición: dividir") {
        var p = unico()
        try esperar(p.dividir(en: 4, fps: fps))
        try esperarContenido(p, [ped(0, 4), ped(4, 10)])
        for t in [4.0, 4.005, 4.05, 0.05, 9.95, 0, 10, -1, 11, .nan] {
            try esperar(!p.dividir(en: t, fps: fps), "t = \(t)")
            try esperarContenido(p, [ped(0, 4), ped(4, 10)])
        }
        try esperar(p.dividir(en: 4.2, fps: fps))
        try igual(p.contenido.count, 3)
        var c = proyectoCon([ped(0, 10, 2, cortado: true)])
        try esperar(c.dividir(en: 5, fps: fps))
        try igual(c.contenido.map(\.velocidad), [2, 2])
        try igual(c.contenido.map(\.cortado), [true, true])
        var s = proyectoCon([ped(0, 10, 2, sonido: .silencio)])
        try esperar(s.dividir(en: 5, fps: fps))
        try igual(s.contenido.map(\.sonido), [.silencio, .silencio])
    }
    prueba("edición: cortar y recuperar") {
        var p = proyectoCon([ped(0, 4), ped(4, 10)])
        p.alternarCorte(1)
        try esperarContenido(p, [ped(0, 4), ped(4, 10, cortado: true)])
        p.alternarCorte(1)
        try esperarContenido(p, [ped(0, 4), ped(4, 10)])
        p.alternarCorte(7); p.alternarCorte(-1)
        try esperarContenido(p, [ped(0, 4), ped(4, 10)])
    }
    prueba("edición: cortar un rango") {
        var p = unico()
        p.cortarRango(desde: 2, hasta: 5, fps: fps)
        try esperarContenido(p, [ped(0, 2), ped(2, 5, cortado: true), ped(5, 10)])

        var q = proyectoCon([ped(0, 4), ped(4, 10, 2)])
        q.cortarRango(desde: 3, hasta: 6, fps: fps)
        try esperarContenido(q, [ped(0, 3), ped(3, 4, cortado: true), ped(4, 6, 2, cortado: true), ped(6, 10, 2)])

        var r = proyectoCon([ped(0, 4), ped(4, 10)])
        r.cortarRango(desde: 4.05, hasta: 6, fps: fps)
        try esperarContenido(r, [ped(0, 4), ped(4, 6, cortado: true), ped(6, 10)])

        var s = proyectoCon([ped(0, 4), ped(4, 10)])
        s.cortarRango(desde: 3, hasta: 3.004, fps: fps)
        try esperarContenido(s, [ped(0, 4), ped(4, 10)])
        s.cortarRango(desde: 3.0, hasta: .nan, fps: fps)
        try esperarContenido(s, [ped(0, 4), ped(4, 10)])

        // Rango mayor que medio cuadro pero que se reduce a nada al pegarse al borde: no deja divisiones sueltas.
        var t = proyectoCon([ped(0, 4), ped(4, 10)])
        t.cortarRango(desde: 4.01, hasta: 4.08, fps: fps)
        try esperarContenido(t, [ped(0, 4), ped(4, 10)])

        // Rango invertido, y rango que cubre todo.
        var u = unico()
        u.cortarRango(desde: 5, hasta: 2, fps: fps)
        try esperarContenido(u, [ped(0, 2), ped(2, 5, cortado: true), ped(5, 10)])
        var w = unico()
        w.cortarRango(desde: -3, hasta: 99, fps: fps)
        try esperarContenido(w, [ped(0, 10, cortado: true)])
        for q in [p, q, r, u] { try sinPedazosCortos(q) }
    }
    prueba("edición: velocidad de un rango") {
        // Un pedazo cortado sigue cortado: la línea de tiempo muestra el video final y un corte oculto no debe reaparecer.
        var p = proyectoCon([ped(0, 2), ped(2, 5, cortado: true), ped(5, 10)])
        p.velocidadRango(desde: 2, hasta: 5, 4, fps: fps)
        try esperarContenido(p, [ped(0, 2), ped(2, 5, 4, cortado: true), ped(5, 10)])
        var q = unico()
        q.velocidadRango(desde: 2, hasta: 5, 4, fps: fps)
        try esperarContenido(q, [ped(0, 2), ped(2, 5, 4), ped(5, 10)])
        q.velocidadRango(desde: 2, hasta: 5, .nan, fps: fps)
        q.velocidadRango(desde: 6, hasta: 8, 100, fps: fps)
        try igual(q.contenido.map(\.velocidad), [1, 4, 1, 20, 1])
        try sinPedazosCortos(q)
    }
    prueba("edición: mover un límite") {
        var p = proyectoCon([ped(0, 4), ped(4, 10)])
        p.moverLimite(0, a: 6, fps: fps)
        try esperarContenido(p, [ped(0, 6), ped(6, 10)])
        p.moverLimite(0, a: 9.95, fps: fps)
        try esperarContenido(p, [ped(0, 9.9), ped(9.9, 10)])
        p.moverLimite(0, a: 0.01, fps: fps)
        try esperarContenido(p, [ped(0, 0.1), ped(0.1, 10)])
        p.moverLimite(0, a: .nan, fps: fps); p.moverLimite(3, a: 5, fps: fps); p.moverLimite(-1, a: 5, fps: fps)
        try esperarContenido(p, [ped(0, 0.1), ped(0.1, 10)])
        p.moverLimite(0, a: .infinity, fps: fps)
        try esperarContenido(p, [ped(0, 0.1), ped(0.1, 10)])
    }
    prueba("edición: mover un pedazo") {
        let base = proyectoCon([ped(0, 2), ped(2, 4), ped(4, 10)])
        var p = base
        try esperar(p.moverPedazo(1, en: 0.5, fps: fps))
        try esperarContenido(p, [ped(0, 2.5), ped(2.5, 4.5), ped(4.5, 10)])
        var q = base
        try esperar(!q.moverPedazo(0, en: 0.5, fps: fps))
        try esperar(!q.moverPedazo(2, en: 0.5, fps: fps))
        try esperar(!q.moverPedazo(1, en: .nan, fps: fps))
        try igual(q, base)
        var r = base
        try esperar(r.moverPedazo(1, en: 7, fps: fps))
        try esperarContenido(r, [ped(0, 7.9), ped(7.9, 9.9), ped(9.9, 10)])
        var s = base
        try esperar(s.moverPedazo(1, en: -3, fps: fps))
        try esperarContenido(s, [ped(0, 0.1), ped(0.1, 2.1), ped(2.1, 10)])
        try sinPedazosCortos(r); try sinPedazosCortos(s)
    }
    prueba("edición: recortar el comienzo") {
        var p = unico()
        p.recortarComienzo(hasta: 1.5, fps: fps)
        try esperarContenido(p, [ped(0, 1.5, cortado: true), ped(1.5, 10)])
        p.recortarComienzo(hasta: 3, fps: fps)
        try esperarContenido(p, [ped(0, 3, cortado: true), ped(3, 10)])
        p.recortarComienzo(hasta: 0.05, fps: fps)
        try esperarContenido(p, [ped(0, 10)])
        p.recortarComienzo(hasta: 0.05, fps: fps)
        try esperarContenido(p, [ped(0, 10)])
        var q = proyectoCon([ped(0, 2), ped(2, 10)])
        q.recortarComienzo(hasta: 5, fps: fps)
        try esperarContenido(q, [ped(0, 1.9, cortado: true), ped(1.9, 2), ped(2, 10)])
        try sinPedazosCortos(q)
        var r = unico()
        r.recortarComienzo(hasta: .nan, fps: fps)
        r.recortarComienzo(hasta: -4, fps: fps)
        try esperarContenido(r, [ped(0, 10)])
    }
    prueba("edición: recortar el final") {
        var p = unico()
        p.recortarFinal(desde: 8, fps: fps)
        try esperarContenido(p, [ped(0, 8), ped(8, 10, cortado: true)])
        p.recortarFinal(desde: 9.95, fps: fps)
        try esperarContenido(p, [ped(0, 10)])
        var q = proyectoCon([ped(0, 8), ped(8, 10)])
        q.recortarFinal(desde: 5, fps: fps)
        try esperarContenido(q, [ped(0, 8), ped(8, 8.1), ped(8.1, 10, cortado: true)])
        try sinPedazosCortos(q)
    }
    prueba("edición: velocidad y sonido") {
        var p = unico()
        p.cambiarVelocidad(0, 50); try igual(p.contenido[0].velocidad, 20)
        p.cambiarVelocidad(0, 0.1); try igual(p.contenido[0].velocidad, 0.5)
        p.cambiarVelocidad(0, 0); try igual(p.contenido[0].velocidad, 0.5)
        p.cambiarVelocidad(0, 100); try igual(p.contenido[0].velocidad, 20)
        p.cambiarVelocidad(0, 2)
        p.cambiarVelocidad(0, .nan); p.cambiarVelocidad(0, .infinity); p.cambiarVelocidad(5, 4)
        try igual(p.contenido[0].velocidad, 2)
        p.cambiarSonido(0, .silencio)
        try igual(p.contenido[0].sonido, .silencio)
        p.cambiarSonido(3, .acelerado)
        try igual(p.contenido[0].sonido, .silencio)
    }
    prueba("edición: fijar inicio y fin desde la fila") {
        var p = proyectoCon([ped(0, 4), ped(4, 10)])
        p.fijarInicio(0, 3, fps: fps)
        p.fijarFin(1, 3, fps: fps)
        try esperarContenido(p, [ped(0, 4), ped(4, 10)])
        p.fijarInicio(1, 6, fps: fps)
        try esperarContenido(p, [ped(0, 6), ped(6, 10)])
        p.fijarFin(0, 2, fps: fps)
        try esperarContenido(p, [ped(0, 2), ped(2, 10)])
    }
    prueba("edición: pila de deshacer") {
        let a = unico()
        var b = a; b.dividir(en: 4, fps: fps)
        var pila = PilaDeshacer()
        try esperar(!pila.puedeDeshacer && !pila.puedeRehacer)
        try esperar(pila.deshacer(actual: a) == nil && pila.rehacer(actual: a) == nil)
        pila.registrar(antes: a, despues: b)
        try esperar(pila.puedeDeshacer && !pila.puedeRehacer)
        try igual(pila.deshacer(actual: b), a)
        try esperar(pila.puedeRehacer)
        try igual(pila.rehacer(actual: a), b)
        pila.registrar(antes: b, despues: b)
        try igual(pila.atras.count, 1)
        _ = pila.deshacer(actual: b)
        var c = a; c.dividir(en: 7, fps: fps)
        pila.registrar(antes: a, despues: c)
        try esperar(!pila.puedeRehacer)
        try igual(pila.atras.count, 1)

        var cola = PilaDeshacer()
        var actual = a
        var historial = [a]
        for k in 1...1000 {
            var siguiente = actual
            siguiente.contenido[0].velocidad = 0.5 + Double(k) * 0.01
            cola.registrar(antes: actual, despues: siguiente)
            actual = siguiente
            historial.append(actual)
        }
        try igual(cola.atras.count, 1000)
        for k in stride(from: 999, through: 0, by: -1) {
            guard let previo = cola.deshacer(actual: actual) else { throw Falla(description: "faltó el paso \(k)") }
            actual = previo
            try igual(actual, historial[k])
        }
        try esperar(!cola.puedeDeshacer)
        try igual(cola.adelante.count, 1000)
    }
    prueba("edición: velocidad de un rango divide en los bordes y cambia lo de adentro") {
        var p = proyectoCon([ped(0, 30)])
        p.velocidadRango(desde: 10, hasta: 20, 0.5, fps: 60)
        try esperarContenido(p, [ped(0, 10), ped(10, 20, 0.5), ped(20, 30)])
        try igual(MapaTiempo(contenido: p.contenido, duracion: 30).duracionFinal, 40)
    }
    prueba("edición: velocidad de un rango que cruza un corte no lo recupera") {
        var p = proyectoCon([ped(0, 10), ped(10, 12, cortado: true), ped(12, 30)])
        p.velocidadRango(desde: 5, hasta: 20, 0.5, fps: 60)
        try esperarContenido(p, [ped(0, 5), ped(5, 10, 0.5), ped(10, 12, 0.5, cortado: true), ped(12, 20, 0.5), ped(20, 30)])
    }
    prueba("edición: velocidad de un rango muy corto no hace nada") {
        // El mínimo real de `sobreRango` es medio cuadro; entre medio y seis cuadros los bordes se ajustan sin partir pedazos cortos.
        var p = proyectoCon([ped(0, 30)])
        let antes = p
        p.velocidadRango(desde: 10, hasta: 10 + 0.4 / 60, 0.5, fps: 60)
        try esperar(p == antes, "medio cuadro o menos no cambia nada")
        p.velocidadRango(desde: 10, hasta: 10.05, 0.5, fps: 60)
        try sinPedazosCortos(p)
        try esperar(p.contenido.allSatisfy { $0.velocidad == 1 || $0.fin - $0.inicio >= 6.0 / 60 - 1e-9 }, "ningún pedazo lento bajo seis cuadros")
    }
    prueba("edición: velocidades rápidas") {
        try igual(velocidadesRapidas, [0.5, 0.75, 1, 1.5, 2, 4, 8, 16])
        try igual(velocidadesRapidas.map(formatoVelocidad), ["×0,5", "×0,75", "×1", "×1,5", "×2", "×4", "×8", "×16"])
        for v in velocidadesRapidas { try esperar(v >= Pedazo.velocidadMinima && v <= Pedazo.velocidadMaxima) }
    }
    prueba("edición: el resultado de cada operación ya está normalizado") {
        let base = proyectoCon([ped(0, 3), ped(3, 5, 2, cortado: true), ped(5, 7, 4, sonido: .silencio), ped(7, 12, 0.5)])
        let dur = 12.0
        let operaciones: [(String, (inout Proyecto) -> Void)] = [
            ("dividir", { $0.dividir(en: 1.234, fps: 60) }),
            ("dividir en un pedazo cortado", { $0.dividir(en: 4, fps: 60) }),
            ("dividir pegado", { $0.dividir(en: 3.05, fps: 60) }),
            ("alternarCorte", { $0.alternarCorte(2) }),
            ("cortarRango", { $0.cortarRango(desde: 2, hasta: 8, fps: 60) }),
            ("cortarRango pegado", { $0.cortarRango(desde: 3.04, hasta: 6.97, fps: 60) }),
            ("velocidadRango", { $0.velocidadRango(desde: 1, hasta: 9, 3, fps: 60) }),
            ("velocidadRango absurda", { $0.velocidadRango(desde: 1, hasta: 9, 1000, fps: 60) }),
            ("moverLimite", { $0.moverLimite(1, a: 6.5, fps: 60) }),
            ("moverLimite fuera", { $0.moverLimite(1, a: 99, fps: 60) }),
            ("moverPedazo", { $0.moverPedazo(1, en: 1.7, fps: 60) }),
            ("moverPedazo fuera", { $0.moverPedazo(2, en: -50, fps: 60) }),
            ("recortarComienzo", { $0.recortarComienzo(hasta: 1.5, fps: 60) }),
            ("recortarComienzo lejos", { $0.recortarComienzo(hasta: 11, fps: 60) }),
            ("recortarFinal", { $0.recortarFinal(desde: 10, fps: 60) }),
            ("recortarFinal lejos", { $0.recortarFinal(desde: 0.5, fps: 60) }),
            ("cambiarVelocidad", { $0.cambiarVelocidad(1, 0) }),
            ("cambiarSonido", { $0.cambiarSonido(0, .acelerado) }),
            ("fijarInicio", { $0.fijarInicio(2, 4.5, fps: 60) }),
            ("fijarFin", { $0.fijarFin(0, 2.5, fps: 60) }),
        ]
        for (nombre, op) in operaciones {
            var p = base
            op(&p)
            try igual(p.contenido, normalizarContenido(p.contenido, duracion: dur))
            try esperar(p.contenido.first?.inicio == 0 && p.contenido.last?.fin == dur, "\(nombre): bordes")
            try sinPedazosCortos(p)
            // El mapa y la selección apuntan al mismo pedazo.
            let mapa = MapaTiempo(contenido: p.contenido, duracion: dur)
            for tramo in mapa.tramos {
                try esperar(p.contenido[tramo.indice].velocidad == tramo.velocidad && !p.contenido[tramo.indice].cortado, "\(nombre): índice")
            }
        }
    }
}
