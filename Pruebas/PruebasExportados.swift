import Foundation

private func archivo(_ u: URL, bytes: Int = 10) throws {
    try Data(count: bytes).write(to: u)
}

func pruebasExportados() {
    let fm = FileManager.default

    prueba("carpeta: Videos exportados dentro de la carpeta de Seer, o la elegida") {
        try igual(Exportados.carpeta(elegida: nil, raiz: URL(fileURLWithPath: "/r")).path, "/r/Videos exportados")
        try igual(Exportados.carpeta(elegida: "/x/y", raiz: URL(fileURLWithPath: "/r")).path, "/x/y")
        try igual(Exportados.nombreCarpeta, "Videos exportados")
    }
    prueba("destino: nombre del proyecto más .mp4; con el de otro proyecto agrega 2 y 3") {
        let d = try carpetaNueva("exp-destino")
        try igual(Exportados.destino(nombre: "Clase 1", en: d, previo: nil), d.appendingPathComponent("Clase 1.mp4"))
        try archivo(d.appendingPathComponent("Clase 1.mp4"))
        try igual(Exportados.destino(nombre: "Clase 1", en: d, previo: nil), d.appendingPathComponent("Clase 1 2.mp4"))
        try archivo(d.appendingPathComponent("Clase 1 2.mp4"))
        try igual(Exportados.destino(nombre: "Clase 1", en: d, previo: nil), d.appendingPathComponent("Clase 1 3.mp4"))
    }
    prueba("destino: el video anterior del mismo proyecto no cuenta como choque") {
        let d = try carpetaNueva("exp-previo")
        let v = d.appendingPathComponent("Clase 1.mp4")
        try archivo(v)
        try igual(Exportados.destino(nombre: "Clase 1", en: d, previo: v), v)
    }
    prueba("destino tras renombrar: el video anterior no bloquea el nombre nuevo") {
        let d = try carpetaNueva("exp-renombrar")
        let previo = d.appendingPathComponent("Clase 1.mp4")
        try archivo(previo)
        try archivo(d.appendingPathComponent("Clase 2.mp4"))
        try igual(Exportados.destino(nombre: "Clase 2", en: d, previo: previo), d.appendingPathComponent("Clase 2 2.mp4"))
        try igual(Exportados.destino(nombre: "Clase 3", en: d, previo: previo), d.appendingPathComponent("Clase 3.mp4"))
    }
    prueba("recordar escribe ultimoVideo y su huella en el proyecto.json del paquete") {
        let c = try prepararCarpeta("exp-recordar", pantalla: [(0, azul)], duracion: 1)
        let d = try carpetaNueva("exp-recordar-d")
        let v = d.appendingPathComponent("Clase 1.mp4")
        try archivo(v, bytes: 123)
        try Exportados.recordar(v, en: c)
        let eventos = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
        let p = try Proyecto.cargar(c.appendingPathComponent("proyecto.json"), eventos: eventos)
        try igual(p.ultimoVideo, v.path)
        try igual(p.ultimoVideoBytes, 123)
        try esperar(p.ultimoVideoFecha != nil, "falta la fecha del video")
        try igual(Exportados.previo(de: p, paquete: c)?.path, v.path)
    }
    prueba("previo: solo si existe y su tamaño y su fecha son los guardados") {
        let c = try prepararCarpeta("exp-huella", pantalla: [(0, azul)], duracion: 1)
        let d = try carpetaNueva("exp-huella-d")
        let v = d.appendingPathComponent("Clase 1.mp4")
        try archivo(v, bytes: 50)
        try Exportados.recordar(v, en: c)
        let eventos = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
        let p = try Proyecto.cargar(c.appendingPathComponent("proyecto.json"), eventos: eventos)
        try esperar(Exportados.previo(de: p, paquete: c) != nil, "el video propio no se reconoce")
        // Otro archivo de distinto tamaño en la misma ruta.
        try archivo(v, bytes: 99)
        try esperar(Exportados.previo(de: p, paquete: c) == nil, "un archivo de otro tamaño no es el video propio")
        // Mismo tamaño, otra fecha.
        try archivo(v, bytes: 50)
        try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000)], ofItemAtPath: v.path)
        try esperar(Exportados.previo(de: p, paquete: c) == nil, "un archivo de otra fecha no es el video propio")
        // Ya no existe.
        try fm.removeItem(at: v)
        try esperar(Exportados.previo(de: p, paquete: c) == nil, "un video que no existe no es previo")
        // Sin huella guardada, no se toca nada.
        var sin = p
        sin.ultimoVideoBytes = nil
        try esperar(Exportados.previo(de: sin, paquete: c) == nil, "sin huella no hay previo")
    }
    prueba("previo: sin la identidad guardada no hay previo") {
        let c = try prepararCarpeta("exp-sin-id", pantalla: [(0, azul)], duracion: 1)
        let d = try carpetaNueva("exp-sin-id-d")
        let v = d.appendingPathComponent("Clase 1.mp4")
        try archivo(v)
        try Exportados.recordar(v, en: c)
        let eventos = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
        var p = try Proyecto.cargar(c.appendingPathComponent("proyecto.json"), eventos: eventos)
        p.ultimoVideoPaquete = nil
        try esperar(Exportados.previo(de: p, paquete: c) == nil, "sin identidad no debía haber previo")
    }
    prueba("una copia del paquete no reclama el video del original") {
        let c = try carpetaNueva("exp-copia")
        let orig = try prepararCarpeta("exp-copia-o", pantalla: [(0, azul)], duracion: 1)
        let original = c.appendingPathComponent("Clase 1.seer")
        try fm.moveItem(at: orig, to: original)
        let d = try carpetaNueva("exp-copia-d")
        let v = d.appendingPathComponent("Clase 1.mp4")
        try archivo(v)
        try Exportados.recordar(v, en: original)
        let copia = c.appendingPathComponent("Clase 1 copia.seer")
        try fm.copyItem(at: original, to: copia)
        let eventos = try Eventos.cargar(copia.appendingPathComponent("eventos.json"))
        let pc = try Proyecto.cargar(copia.appendingPathComponent("proyecto.json"), eventos: eventos)
        try esperar(Exportados.previo(de: pc, paquete: copia) == nil, "la copia no debe tener previo")
        try igual(Exportados.destino(nombre: "Clase 1", en: d, previo: nil), d.appendingPathComponent("Clase 1 2.mp4"))
        // Exportar la copia: el video del original no va a la papelera.
        var enviados: [URL] = []
        let e = try Exportador(carpeta: copia)
        e.papelera = { enviados.append($0) }
        let r = try e.exportar(como: VideoDelProyecto(nombre: "Clase 1", carpeta: d,
                                                      previo: { Exportados.previo(de: e.proyecto, paquete: copia) }))
        try igual(enviados, [])
        try igual(try Data(contentsOf: v).count, 10)
        try igual(r.destino.lastPathComponent, "Clase 1 2.mp4")
        // El original sigue reconociendo su video.
        let po = try Proyecto.cargar(original.appendingPathComponent("proyecto.json"), eventos: eventos)
        try esperar(Exportados.previo(de: po, paquete: original) != nil, "el original perdió su previo")
    }
    prueba("un paquete renombrado conserva su previo") {
        let c = try carpetaNueva("exp-renom")
        let orig = try prepararCarpeta("exp-renom-o", pantalla: [(0, azul)], duracion: 1)
        let a = c.appendingPathComponent("A.seer")
        try fm.moveItem(at: orig, to: a)
        let d = try carpetaNueva("exp-renom-d")
        let v = d.appendingPathComponent("A.mp4")
        try archivo(v)
        try Exportados.recordar(v, en: a)
        let b = c.appendingPathComponent("B.seer")
        try fm.moveItem(at: a, to: b)
        let eventos = try Eventos.cargar(b.appendingPathComponent("eventos.json"))
        let p = try Proyecto.cargar(b.appendingPathComponent("proyecto.json"), eventos: eventos)
        try igual(Exportados.previo(de: p, paquete: b)?.path, v.path)
    }
    prueba("colocar: con el previo en otra ruta, si dejar el nuevo falla el previo sigue en su sitio") {
        let d = try carpetaNueva("exp-colocar-1")
        let previo = d.appendingPathComponent("Clase 1.mp4")
        try archivo(previo, bytes: 33)
        var enviados: [URL] = []
        let fantasma = d.appendingPathComponent(".no-existe.parcial.mp4")
        var fallo = false
        do {
            _ = try Exportados.colocar(fantasma, como: VideoDelProyecto(nombre: "Clase 2", carpeta: d, previo: { previo }),
                                       papelera: { enviados.append($0) })
        } catch { fallo = true }
        try esperar(fallo, "dejar un temporal que no existe debía fallar")
        try igual(enviados, [])
        try igual(try Data(contentsOf: previo).count, 33)
    }
    prueba("colocar: con el previo en otra ruta, primero deja el nuevo y después manda el previo a la papelera") {
        let d = try carpetaNueva("exp-colocar-2")
        let previo = d.appendingPathComponent("Clase 1.mp4")
        try archivo(previo, bytes: 33)
        let temporal = d.appendingPathComponent(".nuevo.parcial.mp4")
        try archivo(temporal, bytes: 44)
        var vistoAlMandar: Bool?
        let destino = d.appendingPathComponent("Clase 2.mp4")
        let r = try Exportados.colocar(temporal, como: VideoDelProyecto(nombre: "Clase 2", carpeta: d, previo: { previo }), papelera: {
            vistoAlMandar = fm.fileExists(atPath: destino.path)
            try fm.removeItem(at: $0)
        })
        try igual(r.destino, destino)
        try igual(vistoAlMandar, true)
        try esperar(!r.previoSinBorrar, "no debía avisar")
        try igual(try Data(contentsOf: destino).count, 44)
    }
    prueba("colocar: misma ruta y la papelera falla: el nuevo toma un nombre libre y el previo no se toca") {
        let d = try carpetaNueva("exp-colocar-3")
        let previo = d.appendingPathComponent("Clase 1.mp4")
        try archivo(previo, bytes: 33)
        let temporal = d.appendingPathComponent(".nuevo.parcial.mp4")
        try archivo(temporal, bytes: 44)
        let r = try Exportados.colocar(temporal, como: VideoDelProyecto(nombre: "Clase 1", carpeta: d, previo: { previo }),
                                       papelera: { _ in throw CocoaError(.fileWriteNoPermission) })
        try igual(r.destino.lastPathComponent, "Clase 1 2.mp4")
        try esperar(r.previoSinBorrar, "debía avisar")
        try igual(try Data(contentsOf: previo).count, 33)
        try igual(try Data(contentsOf: r.destino).count, 44)
    }
    prueba("colocar: un archivo ajeno en el destino no se pisa y el nuevo toma un nombre libre") {
        let d = try carpetaNueva("exp-colocar-4")
        let ajeno = d.appendingPathComponent("Clase 1.mp4")
        try archivo(ajeno, bytes: 7)
        let temporal = d.appendingPathComponent(".nuevo.parcial.mp4")
        try archivo(temporal, bytes: 44)
        var enviados: [URL] = []
        let r = try Exportados.colocar(temporal, como: VideoDelProyecto(nombre: "Clase 1", carpeta: d, previo: { nil }),
                                       papelera: { enviados.append($0) })
        try igual(r.destino.lastPathComponent, "Clase 1 2.mp4")
        try igual(enviados, [])
        try igual(try Data(contentsOf: ajeno).count, 7)
    }
}
