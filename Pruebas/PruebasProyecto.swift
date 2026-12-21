import Foundation
import CoreGraphics

private func carpetaProyecto() throws -> URL {
    let c = FileManager.default.temporaryDirectory.appendingPathComponent("grabadora-proyecto-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: c, withIntermediateDirectories: true)
    return c
}

private func eventosDe(duracion: Double, camaraInicio: Double? = nil, clics: [Clic] = []) -> Eventos {
    Eventos(anchoPixeles: 3200, altoPixeles: 2000, escala: 2, duracion: duracion,
            pantallaInicio: 0, camaraInicio: camaraInicio, muestras: [], clics: clics)
}

func pruebasProyecto() {
    prueba("Proyecto sin marcadoresBorrados se lee como nil, y con ellos ida y vuelta") {
        let dir = try carpetaProyecto()
        defer { try? FileManager.default.removeItem(at: dir) }
        let ev = eventosDe(duracion: 20)
        let p = Proyecto.inicial(eventos: ev)
        let url = dir.appendingPathComponent("proyecto.json")
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(p)) as! [String: Any]
        try esperar(json["marcadoresBorrados"] == nil)
        try JSONSerialization.data(withJSONObject: json).write(to: url)
        try igual(try Proyecto.cargar(url, eventos: ev).marcadoresBorrados, nil)
        var q = p
        q.marcadoresBorrados = [2, 5]
        try JSONEncoder().encode(q).write(to: url)
        try igual(try Proyecto.cargar(url, eventos: ev).marcadoresBorrados, [2, 5])
    }
    prueba("proyecto: el de 3B sin las claves nuevas abre igual") {
        let dir = try carpetaProyecto()
        defer { try? FileManager.default.removeItem(at: dir) }
        let ev = eventosDe(duracion: 20)
        let p = Proyecto.inicial(eventos: ev)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(p)) as! [String: Any]
        var estilo = json["estilo"] as! [String: Any]
        var camara = estilo["camara"] as! [String: Any]
        estilo["desenfoque"] = nil
        camara["colorBorde"] = nil
        camara["sombra"] = nil
        estilo["camara"] = camara
        json["estilo"] = estilo
        let url = dir.appendingPathComponent("proyecto.json")
        try JSONSerialization.data(withJSONObject: json).write(to: url)
        try igual(try Proyecto.cargar(url, eventos: ev), p)
    }
    prueba("proyecto v1 se migra sin perder nada") {
        let dir = try carpetaProyecto()
        defer { try? FileManager.default.removeItem(at: dir) }
        let ev = eventosDe(duracion: 20, camaraInicio: 0, clics: [
            Clic(t: 1.0, x: 10, y: 10, boton: .izquierdo, baja: true),
            Clic(t: 10.0, x: 20, y: 20, boton: .izquierdo, baja: true)])
        let automaticos = zoomsAutomaticos(clics: ev.clics, duracion: ev.duracion)
        try esperar(automaticos.count == 2, "dos zooms automáticos")
        let manual = BloqueZoom(inicio: 15, fin: 18, nivel: 1.5, modo: .fijo(centro: CGPoint(x: 0.3, y: 0.6)))
        let camara = Proyecto.inicial(eventos: ev).camara
        var estilo = Estilo.porDefecto
        estilo.zoomAutomatico = false
        let v1 = ProyectoV1(estilo: estilo, zooms: automaticos + [manual], camara: camara,
                            salida: Salida(ancho: 2560, alto: 1440, fps: 30, codec: .hevc),
                            audio: AjustesAudio(volumenMicrofono: 0.5, silencioApps: true))
        let url = dir.appendingPathComponent("proyecto.json")
        try JSONEncoder().encode(v1).write(to: url)

        let p = try Proyecto.cargar(url, eventos: ev)
        try igual(p.version, 2)
        try igual(p.contenido, [Pedazo(inicio: 0, fin: 20)])
        try igual(p.estilo, estilo)
        try igual(p.salida, Salida(ancho: 2560, alto: 1440, fps: 30, codec: .hevc))
        try igual(p.zooms.count, 3)
        for (i, z) in p.zooms.enumerated() {
            let original = (automaticos + [manual])[i]
            try igual(z.inicio, original.inicio); try igual(z.fin, original.fin)
            try igual(z.nivel, original.nivel); try igual(z.modo, original.modo)
            try igual(z.transicion, 0.8)
            try igual(z.origen, i < 2 ? OrigenZoom.automatico : OrigenZoom.tocado)
        }
        try igual(p.camara.count, camara.count)
        for (i, b) in p.camara.enumerated() {
            try igual(b.inicio, camara[i].inicio); try igual(b.fin, camara[i].fin)
            try igual(b.posicion, camara[i].posicion); try igual(b.transicion, 0.5)
        }
        try igual(p.audio.general, AjustesAudio(volumenMicrofono: 0.5, volumenApps: 1, silencioMicrofono: false, silencioApps: true))
        try esperar(p.audio.voz.isEmpty && p.audio.apps.isEmpty, "voz y apps vacíos")
        try igual(p.audio.limpiarVozCuanto, 0.7)
        try igual(p.audio.emparejarVolumen, false)
        try igual(p.zoomAutomatico, estilo.zoomAutomatico)
        try igual(p.estilo.zoomAutomatico, false)
        try igual(p.nivelZoom, 2)
    }

    prueba("proyecto v1 sin audio") {
        let dir = try carpetaProyecto()
        defer { try? FileManager.default.removeItem(at: dir) }
        let v1 = ProyectoV1(estilo: .porDefecto, zooms: [], camara: [], salida: Salida(), audio: nil)
        let url = dir.appendingPathComponent("proyecto.json")
        try JSONEncoder().encode(v1).write(to: url)
        let p = try Proyecto.cargar(url, eventos: eventosDe(duracion: 5))
        try igual(p.audio.general, AjustesAudio())
        try igual(p.zoomAutomatico, true)
    }

    prueba("proyecto de una versión nueva se rechaza") {
        let dir = try carpetaProyecto()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("proyecto.json")
        try Data(#"{"version":4}"#.utf8).write(to: url)
        do { _ = try Proyecto.cargar(url, eventos: eventosDe(duracion: 5)); throw Falla(description: "debía rechazar versión 4") }
        catch let err as ErrorModelos {
            try igual(err, ErrorModelos.versionNueva(4))
            try igual(err.errorDescription, "Esta grabación es de una versión más nueva de Seer (versión 4). Actualiza la app para abrirla.")
        }
    }

    prueba("se guarda como versión 3 solo lo que la 1.4 perdería, y la 1.5 lo vuelve a leer") {
        let dir = try carpetaProyecto()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("proyecto.json")
        let ev = eventosDe(duracion: 20)
        func versionEnDisco(_ p: Proyecto) throws -> Int {
            try p.guardar(url)
            struct V: Decodable { var version: Int }
            let v = try JSONDecoder().decode(V.self, from: Data(contentsOf: url)).version
            try igual(try Proyecto.cargar(url, eventos: ev).necesitaVersion3, v == 3)
            return v
        }
        let base = Proyecto.inicial(eventos: ev)
        try igual(try versionEnDisco(base), 2)
        var conTapa = base; conTapa.bloquesTapar = [BloqueTapar(inicio: 1, fin: 2, zonas: [zonaTaparNueva])]
        try igual(try versionEnDisco(conTapa), 3)
        var conSubs = base; conSubs.bloquesSubtitulos = [Subtitulo(inicio: 1, fin: 2, texto: "Hola")]
        try igual(try versionEnDisco(conSubs), 3)
        var vertical = base; vertical.estilo.proporcion = .nueveDieciseis
        try igual(try versionEnDisco(vertical), 3)
        var cuatroQuintos = base; cuatroQuintos.estilo.proporcion = .cuatroQuintos
        try igual(try versionEnDisco(cuatroQuintos), 3)
        var grabacion = base; grabacion.estilo.proporcion = .grabacion
        try igual(try versionEnDisco(grabacion), 2)
        var apagado = base; apagado.zooms = [BloqueZoom(inicio: 1, fin: 3, nivel: 2, modo: .sigueMouse, activo: false)]
        try igual(try versionEnDisco(apagado), 3)
        var prendido = base; prendido.zooms = [BloqueZoom(inicio: 1, fin: 3, nivel: 2, modo: .sigueMouse)]
        try igual(try versionEnDisco(prendido), 2)
        // Al quitar lo nuevo vuelve a 2: la 1.4 lo abre otra vez.
        conTapa.bloquesTapar = []
        try igual(try versionEnDisco(conTapa), 2)
    }

    prueba("proyecto v2 ida y vuelta") {
        let dir = try carpetaProyecto()
        defer { try? FileManager.default.removeItem(at: dir) }
        let ev = eventosDe(duracion: 20)
        var p = Proyecto.inicial(eventos: ev)
        p.contenido = [Pedazo(inicio: 0, fin: 5, cortado: true),
                       Pedazo(inicio: 5, fin: 10, velocidad: 2, sonido: .silencio),
                       Pedazo(inicio: 10, fin: 20)]
        p.audio.voz = [TramoAudio(inicio: 1, fin: 3, volumen: 1.5)]
        p.audio.apps = [TramoAudio(inicio: 4, fin: 6, volumen: 0.25)]
        p.audio.gananciasVoz = [GananciaVoz(inicio: 2, fin: 3, ganancia: 0.5)]
        p.audio.limpiarVoz = true
        let url = dir.appendingPathComponent("proyecto.json")
        try p.guardar(url)
        try igual(try Proyecto.cargar(url, eventos: ev), p)
        let texto = try String(contentsOf: url, encoding: .utf8)
        try esperar(texto.contains("\"version\" : 2"), "version 2 en el JSON")
        try esperar(texto.contains("\"contenido\""), "contenido en el JSON")
    }

    prueba("Proyecto sin ultimoVideo se lee como nil y con él ida y vuelta") {
        let dir = try carpetaProyecto()
        defer { try? FileManager.default.removeItem(at: dir) }
        let ev = eventosDe(duracion: 20)
        let url = dir.appendingPathComponent("proyecto.json")
        var p = Proyecto.inicial(eventos: ev)
        try p.guardar(url)
        let q = try Proyecto.cargar(url, eventos: ev)
        try igual(q.ultimoVideo, nil)
        try igual(q.ultimoVideoBytes, nil)
        try igual(q.ultimoVideoFecha, nil)
        p.ultimoVideo = "/v.mp4"
        try p.guardar(url)
        try igual(try Proyecto.cargar(url, eventos: ev), p)
    }

    prueba("Proyecto: la huella del último video de la 1.1 se lee, pero la 1.2 guarda sin ella") {
        let dir = try carpetaProyecto()
        defer { try? FileManager.default.removeItem(at: dir) }
        let ev = eventosDe(duracion: 20)
        let url = dir.appendingPathComponent("proyecto.json")
        // Como lo escribe la 1.1 después de exportar.
        var p = Proyecto.inicial(eventos: ev)
        p.ultimoVideo = "/v.mp4"; p.ultimoVideoBytes = 9; p.ultimoVideoFecha = 12.5; p.ultimoVideoPaquete = "vol:3"
        try JSONEncoder().encode(p).write(to: url)
        let leido = try Proyecto.cargar(url, eventos: ev)
        try igual(leido, p)                                  // abre igual, con todo lo que trae
        // Al guardar, la 1.2 conserva la ruta y deja la huella vacía: la 1.1 ya no lo reconoce como su video anterior.
        try leido.guardar(url)
        let q = try Proyecto.cargar(url, eventos: ev)
        try igual(q.ultimoVideo, "/v.mp4")
        try igual(q.ultimoVideoBytes, nil)
        try igual(q.ultimoVideoFecha, nil)
        try igual(q.ultimoVideoPaquete, nil)
        let texto = try String(contentsOf: url, encoding: .utf8)
        try esperar(!texto.contains("ultimoVideoBytes") && !texto.contains("ultimoVideoFecha") && !texto.contains("ultimoVideoPaquete"),
                    "la huella no debía escribirse")
    }

    prueba("contenido se normaliza al cargar") {
        let dir = try carpetaProyecto()
        defer { try? FileManager.default.removeItem(at: dir) }
        let ev = eventosDe(duracion: 20)
        let url = dir.appendingPathComponent("proyecto.json")
        func cargar(_ contenido: [Pedazo]) throws -> [Pedazo] {
            var p = Proyecto.inicial(eventos: ev)
            p.contenido = contenido
            try p.guardar(url)
            return try Proyecto.cargar(url, eventos: ev).contenido
        }
        try igual(try cargar([]), [Pedazo(inicio: 0, fin: 20)])
        try igual(try cargar([Pedazo(inicio: 0, fin: 5), Pedazo(inicio: 6, fin: 30)]),
                  [Pedazo(inicio: 0, fin: 6), Pedazo(inicio: 6, fin: 20)])
        try igual(try cargar([Pedazo(inicio: 0, fin: 20, velocidad: 50)]).first?.velocidad, 20)
        try igual(try cargar([Pedazo(inicio: 0, fin: 20, velocidad: 0.1)]).first?.velocidad, 0.5)
    }

    prueba("normalizarContenido: orden, descartes, huecos y solapes") {
        // desordenados, uno vacío y otro fuera de la duración
        try igual(normalizarContenido([Pedazo(inicio: 10, fin: 20), Pedazo(inicio: 3, fin: 3), Pedazo(inicio: 25, fin: 30),
                                       Pedazo(inicio: 2, fin: 8)], duracion: 20),
                  [Pedazo(inicio: 0, fin: 10), Pedazo(inicio: 10, fin: 20)])
        // el primero empieza en 0 y el último termina en la duración
        try igual(normalizarContenido([Pedazo(inicio: 2, fin: 8)], duracion: 20), [Pedazo(inicio: 0, fin: 20)])
        // solape: el segundo arranca donde termina el anterior
        try igual(normalizarContenido([Pedazo(inicio: 0, fin: 8), Pedazo(inicio: 5, fin: 20, cortado: true)], duracion: 20),
                  [Pedazo(inicio: 0, fin: 8), Pedazo(inicio: 8, fin: 20, cortado: true)])
        // todo descartado: vuelve a toda la grabación
        try igual(normalizarContenido([Pedazo(inicio: 30, fin: 40)], duracion: 20), [Pedazo(inicio: 0, fin: 20)])
    }

    prueba("bloque de zoom sin origen ni transición") {
        let json = Data(#"{"inicio":1,"fin":3,"nivel":2,"modo":{"sigueMouse":{}}}"#.utf8)
        let z = try JSONDecoder().decode(BloqueZoom.self, from: json)
        try igual(z.origen, OrigenZoom.tocado)
        try igual(z.transicion, 0.8)
        try igual(z, BloqueZoom(inicio: 1, fin: 3, nivel: 2, modo: .sigueMouse))
        let c = try JSONDecoder().decode(BloqueCamara.self, from: Data(#"{"inicio":0,"fin":1,"posicion":{"grande":{}}}"#.utf8))
        try igual(c.transicion, 0.5)
        try igual(c, BloqueCamara(inicio: 0, fin: 1, posicion: .grande))
    }

    prueba("sonido de los pedazos") {
        try esperar(Pedazo(inicio: 0, fin: 1, velocidad: 4).suena, "×4 automático suena")
        try esperar(Pedazo(inicio: 0, fin: 1, velocidad: 8, sonido: .acelerado).suena, "×8 acelerado suena")
        try esperar(!Pedazo(inicio: 0, fin: 1, velocidad: 4.5).suena, "×4,5 automático no suena")
        try esperar(!Pedazo(inicio: 0, fin: 1, velocidad: 1, sonido: .silencio).suena, "×1 en silencio no suena")
        try igual(Pedazo.limiteSonidoAcelerado, 4)
    }

    prueba("proyecto inicial v2") {
        let ev = eventosDe(duracion: 60, camaraInicio: 0, clics: [Clic(t: 10, x: 5, y: 5, boton: .izquierdo, baja: true)])
        let p = Proyecto.inicial(eventos: ev)
        try igual(p.version, 2)
        try igual(p.contenido, [Pedazo(inicio: 0, fin: 60)])
        try igual(p.zooms.count, 1)
        try igual(p.zooms.first?.origen, OrigenZoom.automatico)
        try igual(p.zooms.first?.transicion, 0.8)
        try esperar(p.camara.count == 2 && p.camara.allSatisfy { $0.transicion == 0.5 }, "cámara con transición 0,5")
        try igual(p.zoomAutomatico, true)
        try igual(p.nivelZoom, 2)
    }
}
