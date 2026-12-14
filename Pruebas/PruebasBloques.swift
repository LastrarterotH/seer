import Foundation
import CoreGraphics

// Operaciones puras de zoom y cámara, selección y órdenes de teclado (3B, tarea 1). Duración 125, fps 60.

private let duracion = 125.0, fps = 60

private func proyectoBloques(zooms: [BloqueZoom] = zoomsZ, camara: [BloqueCamara] = camaraK) -> Proyecto {
    var p = Proyecto.inicial(eventos: Eventos(anchoPixeles: 1, altoPixeles: 1, escala: 1, duracion: duracion,
                                              pantallaInicio: 0, muestras: [], clics: []))
    p.zooms = zooms
    p.camara = camara
    return p
}

private func z(_ i: Double, _ f: Double, nivel: Double = 2, origen: OrigenZoom = .tocado) -> BloqueZoom {
    BloqueZoom(inicio: i, fin: f, nivel: nivel, modo: .sigueMouse, origen: origen)
}

private func clicBajaB(_ t: Double) -> Clic { Clic(t: t, x: 800, y: 500, boton: .izquierdo, baja: true) }

private func esperarZooms(_ p: Proyecto, _ e: [(Double, Double)], linea: Int = #line) throws {
    try igual(p.zooms.count, e.count, linea: linea)
    for (a, b) in zip(p.zooms, e) {
        try cerca(a.inicio, b.0, 1e-9, linea: linea)
        try cerca(a.fin, b.1, 1e-9, linea: linea)
    }
}

private func esperarCamara(_ p: Proyecto, _ e: [(Double, Double, PosicionCamara)], linea: Int = #line) throws {
    try igual(p.camara.count, e.count, linea: linea)
    for (a, b) in zip(p.camara, e) {
        try cerca(a.inicio, b.0, 1e-9, linea: linea)
        try cerca(a.fin, b.1, 1e-9, linea: linea)
        try igual(a.posicion, b.2, linea: linea)
    }
}

func pruebasBloques() {
    prueba("zoom: agregar en el cabezal") {
        var p = proyectoBloques()
        try igual(p.agregarZoom(en: 20, duracion: duracion, fps: fps), 1)
        try esperarZooms(p, [(5.8, 12), (20, 23), (30, 36.5), (66.6, 74)])
        let n = p.zooms[1]
        try igual(n.nivel, 2.0); try igual(n.modo, .sigueMouse); try igual(n.origen, .tocado)
        try igual(n.transicion, BloqueZoom.transicionPorDefecto)
        var q = proyectoBloques()
        try igual(q.agregarZoom(en: 28.5, duracion: duracion, fps: fps), 1)
        try esperarZooms(q, [(5.8, 12), (28.5, 30), (30, 36.5), (66.6, 74)])
        var r = proyectoBloques()
        try igual(r.agregarZoom(en: 12, duracion: duracion, fps: fps), 1)
        try esperarZooms(r, [(5.8, 12), (12, 15), (30, 36.5), (66.6, 74)])
        var s = proyectoBloques()
        try igual(s.agregarZoom(en: 124, duracion: duracion, fps: fps), 3)
        try esperarZooms(s, [(5.8, 12), (30, 36.5), (66.6, 74), (124, 125)])
        for t in [6.0, 29.95] {
            var u = proyectoBloques()
            try esperar(u.agregarZoom(en: t, duracion: duracion, fps: fps) == nil, "t \(t)")
            try igual(u, proyectoBloques())
        }
        var w = proyectoBloques()
        w.nivelZoom = 3
        _ = w.agregarZoom(en: 20, duracion: duracion, fps: fps)
        try igual(w.zooms[1].nivel, 3.0)
    }

    prueba("zoom: el menú sabe si cabe uno sin agregarlo") {
        let p = proyectoBloques()
        for t in [20.0, 28.5, 12, 124] { try esperar(p.cabeZoom(en: t, duracion: duracion, fps: fps), "t \(t)") }
        for t in [6.0, 29.95] { try esperar(!p.cabeZoom(en: t, duracion: duracion, fps: fps), "t \(t)") }
        try igual(p, proyectoBloques())
    }

    prueba("zoom: mover y estirar sin pisar") {
        var p = proyectoBloques()
        p.moverZoom(1, aInicio: 10, duracion: duracion)
        try esperarZooms(p, [(5.8, 12), (12, 18.5), (66.6, 74)])
        try igual(p.zooms[1].origen, .tocado)
        var q = proyectoBloques()
        q.moverZoom(1, aInicio: 62, duracion: duracion)
        try cerca(q.zooms[1].inicio, 60.1, 1e-9); try cerca(q.zooms[1].fin, 66.6, 1e-9)
        var r = proyectoBloques()
        r.moverZoom(0, aInicio: -5, duracion: duracion)
        try cerca(r.zooms[0].inicio, 0, 1e-9); try cerca(r.zooms[0].fin, 6.2, 1e-9)
        var s = proyectoBloques()
        s.fijarBordeZoom(1, inicio: false, a: 40, duracion: duracion, fps: fps)
        try cerca(s.zooms[1].inicio, 30, 1e-9); try cerca(s.zooms[1].fin, 40, 1e-9)
        try igual(s.zooms[1].origen, .tocado)
        s.fijarBordeZoom(1, inicio: false, a: 70, duracion: duracion, fps: fps)
        try cerca(s.zooms[1].fin, 66.6, 1e-9)
        var t = proyectoBloques()
        t.fijarBordeZoom(1, inicio: true, a: 36.45, duracion: duracion, fps: fps)
        try cerca(t.zooms[1].inicio, 36.4, 1e-9); try cerca(t.zooms[1].fin, 36.5, 1e-9)
        try igual(t.zooms[1].origen, .tocado)
        t.fijarBordeZoom(1, inicio: true, a: 3, duracion: duracion, fps: fps)
        try cerca(t.zooms[1].inicio, 12, 1e-9)
        var u = proyectoBloques(zooms: [z(5.8, 12, origen: .automatico), z(30, 36.5, origen: .automatico)])
        u.moverZoom(0, aInicio: 1, duracion: duracion)
        u.fijarBordeZoom(1, inicio: false, a: 40, duracion: duracion, fps: fps)
        try igual(u.zooms.map(\.origen), [.tocado, .tocado])
    }

    prueba("zoom: cambiar limita") {
        var p = proyectoBloques()
        p.cambiarZoom(1, nivel: 9); try igual(p.zooms[1].nivel, 4.0)
        p.cambiarZoom(1, nivel: 0.5); try igual(p.zooms[1].nivel, 1.1)
        p.cambiarZoom(1, nivel: 3); p.cambiarZoom(1, nivel: .nan); try igual(p.zooms[1].nivel, 3.0)
        p.cambiarZoom(1, nivel: .infinity); try igual(p.zooms[1].nivel, 3.0)
        p.cambiarZoom(1, transicion: 5); try igual(p.zooms[1].transicion, 2.0)
        p.cambiarZoom(1, transicion: -1); try igual(p.zooms[1].transicion, 0.0)
        p.cambiarZoom(1, transicion: .nan); try igual(p.zooms[1].transicion, 0.0)
        p.cambiarZoom(1, modo: .fijo(centro: CGPoint(x: 0.3, y: 0.4)))
        try igual(p.zooms[1].modo, .fijo(centro: CGPoint(x: 0.3, y: 0.4)))
        var q = proyectoBloques(zooms: [z(1, 3, origen: .automatico)])
        q.cambiarZoom(0, nivel: 2.5)
        try igual(q.zooms[0].origen, .tocado)
    }

    prueba("zoom: un no-cambio no lo marca tocado") {
        // Mover contra el vecino o al mismo lugar y cambiar a lo mismo (también tras el límite) no cambia el proyecto:
        // el zoom sigue automático y no queda un paso de deshacer vacío.
        let base = proyectoBloques(zooms: [z(5.8, 12, origen: .automatico), z(12, 18, nivel: 4, origen: .automatico)])
        var p = base
        p.moverZoom(1, aInicio: 10, duracion: duracion)
        p.moverZoom(1, aInicio: 12, duracion: duracion)
        p.moverZoom(0, aInicio: 5.8, duracion: duracion)
        p.cambiarZoom(1, nivel: 4)
        p.cambiarZoom(1, nivel: 9)
        p.cambiarZoom(0, modo: .sigueMouse)
        p.cambiarZoom(0, transicion: BloqueZoom.transicionPorDefecto)
        try igual(p, base)
        // Un cambio de verdad sí lo marca.
        p.cambiarZoom(1, nivel: 3)
        try igual(p.zooms.map(\.origen), [.automatico, .tocado])
        p.moverZoom(0, aInicio: 5, duracion: duracion)
        try igual(p.zooms.map(\.origen), [.tocado, .tocado])
    }

    prueba("zoom: nivel por defecto y aplicar a todos") {
        var p = proyectoBloques(zooms: [z(1, 3, nivel: 2, origen: .automatico), z(10, 12, nivel: 1.5, origen: .tocado)])
        p.cambiarNivelPorDefecto(3)
        try igual(p.nivelZoom, 3.0)
        try igual(p.zooms[0].nivel, 3.0); try igual(p.zooms[1].nivel, 1.5)
        p.cambiarNivelPorDefecto(9); try igual(p.nivelZoom, 4.0); try igual(p.zooms[0].nivel, 4.0)
        p.cambiarNivelPorDefecto(.nan); try igual(p.nivelZoom, 4.0)
        var q = proyectoBloques(zooms: [z(1, 3, nivel: 2, origen: .automatico), z(10, 12, nivel: 1.5, origen: .tocado), z(20, 22)])
        q.cambiarZoom(1, transicion: 0.3)
        q.aplicarZoomATodos(desde: 1)
        for b in q.zooms { try igual(b.nivel, 1.5); try igual(b.transicion, 0.3) }
        try igual(q.nivelZoom, 1.5)
        try igual(q.zooms.map(\.origen), [.automatico, .tocado, .tocado])
    }

    prueba("zoom automático: apagar y encender respeta lo tocado") {
        let clics = [clicBajaB(1.0), clicBajaB(10.0)]
        let zs = [z(0.4, 3.0, origen: .automatico), z(9.4, 12.0, origen: .automatico), z(15, 18)]
        var p = proyectoBloques(zooms: zs)
        p.nivelZoom = 2.5
        p.alternarZoomAutomatico(clics: clics, duracion: 20)
        try esperarZooms(p, [(15, 18)]); try igual(p.zoomAutomatico, false)
        p.alternarZoomAutomatico(clics: clics, duracion: 20)
        try esperarZooms(p, [(0.4, 3.0), (9.4, 12.0), (15, 18)]); try igual(p.zoomAutomatico, true)
        try igual(p.zooms[0].nivel, 2.5); try igual(p.zooms[0].origen, .automatico)
        try igual(p.zooms[2].nivel, 2.0); try igual(p.zooms[2].origen, .tocado)
        var q = proyectoBloques(zooms: [z(9, 11)])
        q.zoomAutomatico = false
        q.alternarZoomAutomatico(clics: clics, duracion: 20)
        try esperarZooms(q, [(0.4, 3.0), (9, 11)])
    }

    prueba("cámara: dividir y quitar") {
        var p = proyectoBloques()
        try esperar(p.dividirCamara(en: 50, fps: fps))
        try esperarCamara(p, [(0, 12, .grande), (12, 50, .esquina(.inferiorDerecha)), (50, 100, .esquina(.inferiorDerecha)), (100, 125, .oculta)])
        try esperar(!p.dividirCamara(en: 50, fps: fps))
        try esperar(!p.dividirCamara(en: 12.05, fps: fps))
        try igual(p.camara.count, 4)
        // Por qué no dividió: en un borde ya hay una división; cerca de uno, una parte quedaría bajo el mínimo.
        try igual(p.avisoSinDividirCamara(en: 50), .yaDividido)
        try igual(p.avisoSinDividirCamara(en: 12.05), .camaraMuyCerca)
        var q = proyectoBloques()
        try esperar(q.dividirCamara(en: 6, fps: fps))
        try esperarCamara(q, [(0, 6, .grande), (6, 12, .grande), (12, 100, .esquina(.inferiorDerecha)), (100, 125, .oculta)])
        var a = proyectoBloques(); try esperar(a.quitarCamara(1))
        try esperarCamara(a, [(0, 100, .grande), (100, 125, .oculta)])
        var b = proyectoBloques(); try esperar(b.quitarCamara(0))
        try esperarCamara(b, [(0, 100, .esquina(.inferiorDerecha)), (100, 125, .oculta)])
        var c = proyectoBloques(); try esperar(c.quitarCamara(2))
        try esperarCamara(c, [(0, 12, .grande), (12, 125, .esquina(.inferiorDerecha))])
        var d = proyectoBloques(camara: [BloqueCamara(inicio: 0, fin: 125, posicion: .grande)])
        try esperar(!d.quitarCamara(0)); try igual(d.camara.count, 1)
    }

    prueba("cámara: mover") {
        var p = proyectoBloques()
        p.moverLimiteCamara(0, a: 0.05, fps: fps)
        try cerca(p.camara[0].fin, 0.1, 1e-9); try cerca(p.camara[1].inicio, 0.1, 1e-9)
        var q = proyectoBloques()
        try esperar(q.moverBloqueCamara(1, en: 1, fps: fps))
        try esperarCamara(q, [(0, 13, .grande), (13, 101, .esquina(.inferiorDerecha)), (101, 125, .oculta)])
        var r = proyectoBloques()
        try esperar(r.moverBloqueCamara(1, en: 30, fps: fps))
        try esperarCamara(r, [(0, 36.9, .grande), (36.9, 124.9, .esquina(.inferiorDerecha)), (124.9, 125, .oculta)])
        var s = proyectoBloques()
        try esperar(!s.moverBloqueCamara(0, en: 1, fps: fps)); try esperar(!s.moverBloqueCamara(2, en: 1, fps: fps))
        try igual(s, proyectoBloques())
        var t = proyectoBloques()
        t.cambiarCamara(1, transicion: 3); try igual(t.camara[1].transicion, 2.0)
        t.cambiarCamara(1, transicion: -1); try igual(t.camara[1].transicion, 0.0)
        t.cambiarCamara(1, posicion: .grande); try igual(t.camara[1].posicion, .grande)
    }

    prueba("cámara: el bloque del medio contra su tope sigue moviéndose (residuos de punto flotante)") {
        // Caso fijo: a 30 cuadros, [(0, 1,7), (1,7, 3), (3, 5)] empujado a fondo hacia atrás deja un residuo de +5e-17.
        var fijo = proyectoBloques(camara: [BloqueCamara(inicio: 0, fin: 1.7, posicion: .grande),
                                            BloqueCamara(inicio: 1.7, fin: 1.7 + 1.3, posicion: .oculta),
                                            BloqueCamara(inicio: 1.7 + 1.3, fin: 5, posicion: .grande)])
        try esperar(fijo.moverBloqueCamara(1, en: -1000, fps: 30))
        try esperar(fijo.moverBloqueCamara(1, en: 1.0 / 30, fps: 30), "un cuadro tras el tope")
        // Barrido: tras empujar a un tope con un delta enorme, un cuadro hacia cualquier lado no falla ni avisa.
        for fps in [24, 30, 60] {
            for a in [0.3, 1.7, 3.1, 12.0, 12.35, 33.3] {
                for w in [0.55, 1.3, 2.2, 10.7] {
                    for cola in [0.8, 2.0, 3.3, 100.1] {
                        for primero in [-1000.0, 1000.0] {
                            var p = proyectoBloques(camara: [BloqueCamara(inicio: 0, fin: a, posicion: .grande),
                                                             BloqueCamara(inicio: a, fin: a + w, posicion: .oculta),
                                                             BloqueCamara(inicio: a + w, fin: a + w + cola, posicion: .grande)])
                            try esperar(p.moverBloqueCamara(1, en: primero, fps: fps))
                            for signo in [1.0, -1.0] {
                                var q = p
                                try esperar(q.moverBloqueCamara(1, en: signo / Double(fps), fps: fps),
                                            "fps \(fps) a \(a) w \(w) cola \(cola) primero \(primero) signo \(signo)")
                                for c in q.camara { try esperar(c.fin - c.inicio >= 6.0 / Double(fps) - 1e-9) }
                            }
                        }
                    }
                }
            }
        }
    }

    prueba("selección válida") {
        let p = proyectoBloques(zooms: [z(1, 3), z(10, 12)], camara: [])
        try esperar(seleccionValida(.zoom(5), proyecto: p) == nil)
        try igual(seleccionValida(.zoom(1), proyecto: p), .zoom(1))
        try esperar(seleccionValida(.camara(0), proyecto: p) == nil)
        try esperar(seleccionValida(.tramo(.voz, 0), proyecto: p) == nil)
        try esperar(seleccionValida(nil, proyecto: p) == nil)
        var q = p
        q.contenido = [Pedazo(inicio: 0, fin: 5), Pedazo(inicio: 5, fin: 10)]
        try igual(seleccionValida(.pedazo(1), proyecto: q), .pedazo(1))
        try esperar(seleccionValida(.pedazo(2), proyecto: q) == nil)
        q.audio.voz = [TramoAudio(inicio: 1, fin: 2, volumen: 1)]
        try igual(seleccionValida(.tramo(.voz, 0), proyecto: q), .tramo(.voz, 0))
        try esperar(seleccionValida(.tramo(.apps, 0), proyecto: q) == nil)
    }

    prueba("el zoom elegido se suelta al salir el cabezal") {
        let p = proyectoBloques(zooms: [z(2, 4)], camara: [])
        func tras(_ s: Seleccion?, _ t: Double) -> Seleccion? { seleccionTrasMoverCabezal(s, cabezal: t, proyecto: p, fps: 30) }
        try igual(tras(.zoom(0), 3.0), .zoom(0))
        try igual(tras(.zoom(0), 2.0), .zoom(0))
        try igual(tras(.zoom(0), 4.0), .zoom(0))
        try esperar(tras(.zoom(0), 1.9) == nil)
        try esperar(tras(.zoom(0), 4.1) == nil)
        try igual(tras(.zoom(0), 4.0 + 1.0 / 60), .zoom(0))
        try igual(tras(.zoom(0), 2.0 - 1.0 / 60), .zoom(0))
        try esperar(tras(.zoom(0), 4.0 + 1.0 / 30) == nil)
        for t in [0.0, 3.0, 100.0] {
            try igual(tras(.pedazo(0), t), .pedazo(0))
            try igual(tras(.camara(0), t), .camara(0))
            try igual(tras(.tramo(.voz, 0), t), .tramo(.voz, 0))
        }
        try esperar(tras(nil, 3.0) == nil)
        try esperar(tras(.zoom(5), 3.0) == nil)
    }

    prueba("el recuadro del zoom elegido solo dentro de su rango") {
        let p = proyectoBloques(zooms: [z(2, 4), z(6, 8)], camara: [])
        for (t, e) in [(3.0, true), (2.0, true), (4.0, true), (4.0 + 1.0 / 60, true), (4.0 + 1.0 / 30, false), (1.9, false)] {
            try esperar(zoomContiene(p.zooms[0], t: t, fps: 30) == e, "zoomContiene \(t)")
        }
        try igual(proyectoParaVistaPrevia(p, seleccion: .zoom(0)).zooms, [z(6, 8)])
        try igual(proyectoParaVistaPrevia(p, seleccion: .zoom(1)).zooms, [z(2, 4)])
        for s in [Seleccion.pedazo(0), .camara(0), .zoom(5)] {
            try igual(proyectoParaVistaPrevia(p, seleccion: s).zooms, p.zooms)
        }
        try igual(proyectoParaVistaPrevia(p, seleccion: nil).zooms, p.zooms)
        func ve(_ s: Seleccion?, _ t: Double) -> Bool { recuadroVisible(seleccion: s, t: t, proyecto: p, fps: 30) }
        try esperar(ve(.zoom(0), 3.0))
        try esperar(!ve(.zoom(0), 7.0))
        try esperar(!ve(.zoom(0), 5.0))
        try esperar(!ve(nil, 3.0))
        try esperar(!ve(.pedazo(0), 3.0))
        try esperar(!ve(.zoom(5), 3.0))
    }

    prueba("tiempo dentro de un zoom") {
        let p = proyectoBloques(zooms: [z(2, 4)], camara: [])
        let zz = p.zooms[0]
        for (t, e) in [(1.0, 2.0), (5.0, 4.0), (3.0, 3.0), (2.51, 2.5)] {
            let r = tiempoDentroDeZoom(t, zoom: zz, fps: 30)
            try esperar(abs(r - e) < 1e-9, "\(t) -> \(r), esperaba \(e)")
            try igual(seleccionTrasMoverCabezal(.zoom(0), cabezal: r, proyecto: p, fps: 30), .zoom(0))
        }
    }

    prueba("teclas: orden según lo elegido") {
        let rc = RangoMarcado(barra: .contenido, inicio: 1, fin: 2)
        let ra = RangoMarcado(barra: .audio(.voz), inicio: 1, fin: 2)
        try igual(ordenTecla(.dividir, seleccion: .camara(1), rango: nil), .dividirCamara)
        try igual(ordenTecla(.dividir, seleccion: nil, rango: nil), .dividirContenido)
        try igual(ordenTecla(.dividir, seleccion: .zoom(0), rango: nil), .dividirContenido)
        try igual(ordenTecla(.quitar, seleccion: .zoom(0), rango: nil), .quitarZoom(0))
        try igual(ordenTecla(.quitar, seleccion: .camara(1), rango: nil), .quitarCamara(1))
        try igual(ordenTecla(.quitar, seleccion: .pedazo(2), rango: nil), .alternarCorte(2))
        try igual(ordenTecla(.quitar, seleccion: nil, rango: rc), .cortarRango(rc))
        try igual(ordenTecla(.quitar, seleccion: nil, rango: ra), .cortarRango(ra))
        try igual(ordenTecla(.quitar, seleccion: nil, rango: nil), .aviso(.eligeAlgo))
        try igual(ordenTecla(.zoom, seleccion: .pedazo(2), rango: nil), .agregarZoom)
        try igual(ordenTecla(.zoom, seleccion: nil, rango: nil), .agregarZoom)
        try igual(ordenTecla(.velocidad(2), seleccion: .pedazo(1), rango: nil), .velocidad(1, 2))
        try igual(ordenTecla(.velocidad(2), seleccion: .zoom(0), rango: nil), .aviso(.eligeAlgo))
        try igual(ordenTecla(.moverElegido(-1), seleccion: .camara(2), rango: nil), .moverCamara(2, -1))
        try igual(ordenTecla(.moverElegido(1), seleccion: .zoom(0), rango: nil), .moverZoom(0, 1))
        try igual(ordenTecla(.moverElegido(1), seleccion: .pedazo(3), rango: nil), .moverPedazo(3, 1))
        try igual(ordenTecla(.moverElegido(1), seleccion: nil, rango: nil), .aviso(.eligeAlgo))
        try esperar(ordenTecla(.reproducir, seleccion: nil, rango: nil) == nil)
        try esperar(ordenTecla(.cuadros(1), seleccion: .zoom(0), rango: nil) == nil)
        try igual(ordenTecla(.quitar, seleccion: .tramo(.voz, 0), rango: nil), .quitarTramo(.voz, 0))
        try igual(ordenTecla(.moverElegido(1), seleccion: .tramo(.voz, 0), rango: nil), .moverTramo(.voz, 0, 1))
    }

    // MARK: Tramos de volumen de Audio (tarea 8)

    func proyectoAudio(voz: [TramoAudio] = [], apps: [TramoAudio] = []) -> Proyecto {
        var p = proyectoBloques()
        p.audio.voz = voz
        p.audio.apps = apps
        return p
    }
    func tr(_ a: Double, _ b: Double, _ v: Double) -> TramoAudio { TramoAudio(inicio: a, fin: b, volumen: v) }
    func esperarTramos(_ p: Proyecto, _ c: Carril, _ e: [TramoAudio], linea: Int = #line) throws {
        let t = p.tramos(c)
        try igual(t.count, e.count, linea: linea)
        for (a, b) in zip(t, e) {
            try cerca(a.inicio, b.inicio, 1e-9, linea: linea)
            try cerca(a.fin, b.fin, 1e-9, linea: linea)
            try cerca(a.volumen, b.volumen, 1e-9, linea: linea)
        }
    }

    prueba("tramos: poner recorta lo que pisa") {
        var p = proyectoAudio(voz: [tr(2, 4, 0.5)])
        try igual(p.ponerTramo(.voz, desde: 3, hasta: 5, volumen: 0, fps: fps), 1)
        try esperarTramos(p, .voz, [tr(2, 3, 0.5), tr(3, 5, 0)])
        var q = proyectoAudio(voz: [tr(2, 4, 0.5)])
        try igual(q.ponerTramo(.voz, desde: 2.5, hasta: 3.5, volumen: 0, fps: fps), 1)
        try esperarTramos(q, .voz, [tr(2, 2.5, 0.5), tr(2.5, 3.5, 0), tr(3.5, 4, 0.5)])
        var r = proyectoAudio(voz: [tr(2, 4, 0.5)])
        try esperar(r.ponerTramo(.voz, desde: 3, hasta: 3.05, volumen: 0, fps: fps) == nil)
        try igual(r.ponerTramo(.voz, desde: 3, hasta: 3.1, volumen: 0, fps: fps), 1)
        var s = proyectoAudio(voz: [tr(2, 4, 0.5)])
        try esperar(s.ponerTramo(.voz, desde: 3, hasta: 3.05, volumen: 0, fps: fps) == nil)
        try esperarTramos(s, .voz, [tr(2, 4, 0.5)])
        try esperarTramos(s, .apps, [])
        try igual(p.ponerTramo(.apps, desde: 1, hasta: 2, volumen: 1.5, fps: fps), 0)
        try esperarTramos(p, .voz, [tr(2, 3, 0.5), tr(3, 5, 0)])      // apps no cambia voz
        try esperarTramos(p, .apps, [tr(1, 2, 1.5)])
        // Cubre varios: los de adentro desaparecen y los de las puntas se recortan; el volumen se limita a 0…2.
        var t = proyectoAudio(voz: [tr(1, 3, 1), tr(4, 5, 0.2), tr(6, 9, 1)])
        try igual(t.ponerTramo(.voz, desde: 2, hasta: 7, volumen: 9, fps: fps), 1)
        try esperarTramos(t, .voz, [tr(1, 2, 1), tr(2, 7, 2), tr(7, 9, 1)])
        // No sale de 0 ni acepta NaN.
        var u = proyectoAudio()
        try esperar(u.ponerTramo(.voz, desde: -1, hasta: 2, volumen: 1, fps: fps) == nil)
        try esperar(u.ponerTramo(.voz, desde: 1, hasta: .nan, volumen: 1, fps: fps) == nil)
        try esperar(u.ponerTramo(.voz, desde: 1, hasta: 2, volumen: .infinity, fps: fps) == nil)
        try esperarTramos(u, .voz, [])
    }

    prueba("tramos: los restos cortos se descartan") {
        var p = proyectoAudio(voz: [tr(2, 4, 0.5)])
        try igual(p.ponerTramo(.voz, desde: 2.05, hasta: 4, volumen: 0, fps: fps), 0)
        try esperarTramos(p, .voz, [tr(2.05, 4, 0)])
        var q = proyectoAudio(voz: [tr(2, 4, 0.5)])
        try igual(q.ponerTramo(.voz, desde: 2.1, hasta: 4, volumen: 0, fps: fps), 1)
        try esperarTramos(q, .voz, [tr(2, 2.1, 0.5), tr(2.1, 4, 0)])
        var r = proyectoAudio(voz: [tr(2, 4, 0.5)])
        try igual(r.ponerTramo(.voz, desde: 2.5, hasta: 3.95, volumen: 0, fps: fps), 1)      // el resto de la derecha mide 3 cuadros
        try esperarTramos(r, .voz, [tr(2, 2.5, 0.5), tr(2.5, 3.95, 0)])
    }

    prueba("tramos: mover, estirar y volumen") {
        var p = proyectoAudio(voz: [tr(2, 4, 1), tr(6, 8, 1)])
        p.moverTramo(.voz, 0, aInicio: 5, duracion: duracion)
        try esperarTramos(p, .voz, [tr(4, 6, 1), tr(6, 8, 1)])
        p.fijarBordeTramo(.voz, 1, inicio: true, a: 3, duracion: duracion, fps: fps)
        try cerca(p.audio.voz[1].inicio, 6, 1e-9)                      // tras mover, el vecino llega hasta 6
        var q = proyectoAudio(voz: [tr(2, 4, 1), tr(6, 8, 1)])
        q.fijarBordeTramo(.voz, 1, inicio: true, a: 3, duracion: duracion, fps: fps)
        try cerca(q.audio.voz[1].inicio, 4, 1e-9)
        q.fijarBordeTramo(.voz, 1, inicio: false, a: 4.05, duracion: duracion, fps: fps)           // mínimo de 6 cuadros
        try cerca(q.audio.voz[1].fin, 4.1, 1e-9)
        q.fijarBordeTramo(.voz, 1, inicio: false, a: 999, duracion: duracion, fps: fps)
        try cerca(q.audio.voz[1].fin, duracion, 1e-9)
        q.moverTramo(.voz, 1, aInicio: -5, duracion: duracion)
        try cerca(q.audio.voz[1].inicio, 4, 1e-9)
        q.cambiarVolumen(.voz, 0, 3); try igual(q.audio.voz[0].volumen, 2)
        q.cambiarVolumen(.voz, 0, -1); try igual(q.audio.voz[0].volumen, 0)
        q.cambiarVolumen(.voz, 0, 1.234); try igual(q.audio.voz[0].volumen, 1.23)
        q.cambiarVolumen(.voz, 0, .nan); try igual(q.audio.voz[0].volumen, 1.23)
        q.cambiarVolumen(.voz, 0, .infinity); try igual(q.audio.voz[0].volumen, 1.23)
        q.cambiarVolumen(.voz, 7, 1)                                    // índice fuera: nada
        var s = proyectoAudio(apps: [tr(1, 2, 0.4)])
        s.alternarSilencio(.apps, 0); try igual(s.audio.apps[0].volumen, 0)
        s.alternarSilencio(.apps, 0); try igual(s.audio.apps[0].volumen, 1)
        s.alternarSilencio(.apps, 3)
        s.quitarTramo(.apps, 3); try igual(s.audio.apps.count, 1)
        s.quitarTramo(.apps, 0); try igual(s.audio.apps.count, 0)
        try esperar(s.audio.voz.isEmpty)
    }

    prueba("volumen por arrastre") {
        try cerca(volumenPorArrastre(inicial: 1, dy: -34, alto: 68), 1.5, 1e-12)
        try cerca(volumenPorArrastre(inicial: 1.9, dy: -68, alto: 68), 2, 1e-12)
        try cerca(volumenPorArrastre(inicial: 0.1, dy: 68, alto: 68), 0, 1e-12)
        try cerca(volumenPorArrastre(inicial: 1, dy: 1, alto: 68), 0.99, 1e-12)       // al 1 %
        try cerca(volumenPorArrastre(inicial: 1, dy: 10, alto: 0), 1, 1e-12)
        try cerca(volumenPorArrastre(inicial: 1, dy: .nan, alto: 68), 1, 1e-12)
    }

    prueba("rango de escucha") {
        let r = rangoDeEscucha(tr(5, 7, 1), mapa: mapaC())
        try cerca(r?.lowerBound ?? -1, 2.5, 1e-9); try cerca(r?.upperBound ?? -1, 3.5, 1e-9)
        try esperar(rangoDeEscucha(tr(2.5, 3.5, 1), mapa: mapaC()) == nil)
        let a = rangoDeEscucha(tr(1, 5, 1), mapa: mapaC())             // cruza un corte
        try cerca(a?.lowerBound ?? -1, 1, 1e-9); try cerca(a?.upperBound ?? -1, 2.5, 1e-9)
    }

    prueba("teclas: S y ⌫ en Audio") {
        let ra = RangoMarcado(barra: .audio(.voz), inicio: 1, fin: 2)
        try igual(ordenTecla(.silenciar, seleccion: nil, rango: ra), .silenciarRango(ra))
        try igual(ordenTecla(.silenciar, seleccion: .tramo(.apps, 0), rango: nil), .alternarSilencio(.apps, 0))
        try igual(ordenTecla(.silenciar, seleccion: .pedazo(1), rango: nil), .aviso(.eligeAudio))
        try igual(ordenTecla(.silenciar, seleccion: nil, rango: nil), .aviso(.eligeAudio))
        try igual(ordenTecla(.silenciar, seleccion: nil, rango: RangoMarcado(barra: .contenido, inicio: 1, fin: 2)), .aviso(.eligeAudio))
        try igual(ordenTecla(.quitar, seleccion: .tramo(.voz, 0), rango: nil), .quitarTramo(.voz, 0))
        try igual(ordenTecla(.quitar, seleccion: nil, rango: ra), .cortarRango(ra))
        try igual(ordenTecla(.moverElegido(-1), seleccion: .tramo(.voz, 2), rango: nil), .moverTramo(.voz, 2, -1))
    }
}
