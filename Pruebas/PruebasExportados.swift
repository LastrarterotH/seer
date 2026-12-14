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
    prueba("exportar: nombre propuesto") {
        try igual(Exportados.nombrePropuesto(proyecto: "Grabación 2026-12-14 10-41"), "Grabación 2026-12-14 10-41.mp4")
        try igual(Exportados.nombrePropuesto(proyecto: "Clase 1/2: intro"), "Clase 1-2- intro.mp4")
    }
    prueba("exportar: carpeta propuesta") {
        let porDefecto = URL(fileURLWithPath: "/r/Videos exportados", isDirectory: true)
        let ultima = "/u/Clases"
        try igual(Exportados.carpetaPropuesta(ultima: ultima, porDefecto: porDefecto, existe: { _ in true }).path, ultima)
        try igual(Exportados.carpetaPropuesta(ultima: ultima, porDefecto: porDefecto, existe: { $0.path != ultima }), porDefecto)
        try igual(Exportados.carpetaPropuesta(ultima: nil, porDefecto: porDefecto, existe: { _ in true }), porDefecto)
    }
    prueba("exportar: colocar reemplaza solo al final") {
        let d = try carpetaNueva("exp-colocar")
        let destino = d.appendingPathComponent("Clase 1.mp4")
        try Data("viejo".utf8).write(to: destino)
        let temporal = d.appendingPathComponent(".Clase 1.mp4.parcial.mp4")
        try Data("nuevo".utf8).write(to: temporal)
        try Exportados.colocar(temporal, en: destino)
        try igual(String(decoding: try Data(contentsOf: destino), as: UTF8.self), "nuevo")
        try esperar(!fm.fileExists(atPath: temporal.path), "el temporal debía irse")
        // Si el temporal no existe (la exportación no llegó a dejarlo), falla y el destino anterior queda intacto.
        try Data("viejo".utf8).write(to: destino)
        var fallo = false
        do { try Exportados.colocar(d.appendingPathComponent(".no-existe.parcial.mp4"), en: destino) } catch { fallo = true }
        try esperar(fallo, "colocar un temporal que no existe debía fallar")
        try igual(String(decoding: try Data(contentsOf: destino), as: UTF8.self), "viejo")
        // Sin nada en el destino, el temporal pasa a ser el destino.
        let otro = d.appendingPathComponent("Clase 2.mp4")
        try Data("nuevo".utf8).write(to: temporal)
        try Exportados.colocar(temporal, en: otro)
        try igual(String(decoding: try Data(contentsOf: otro), as: UTF8.self), "nuevo")
    }
    prueba("destino: nombre del proyecto más .mp4; con uno ocupado agrega 2 y 3") {
        let d = try carpetaNueva("exp-destino")
        try igual(Exportados.destino(nombre: "Clase 1", en: d), d.appendingPathComponent("Clase 1.mp4"))
        try archivo(d.appendingPathComponent("Clase 1.mp4"))
        try igual(Exportados.destino(nombre: "Clase 1", en: d), d.appendingPathComponent("Clase 1 2.mp4"))
        try archivo(d.appendingPathComponent("Clase 1 2.mp4"))
        try igual(Exportados.destino(nombre: "Clase 1", en: d), d.appendingPathComponent("Clase 1 3.mp4"))
    }
    prueba("destino: el video anterior del mismo proyecto también está ocupado y queda donde estaba") {
        let c = try prepararCarpeta("exp-previo", pantalla: [(0, azul)], duracion: 1)
        let d = try carpetaNueva("exp-previo-d")
        let v = d.appendingPathComponent("Clase 1.mp4")
        try archivo(v, bytes: 33)
        try Exportados.recordar(v, en: c)
        try igual(Exportados.destino(nombre: "Clase 1", en: d), d.appendingPathComponent("Clase 1 2.mp4"))
        try igual(try Data(contentsOf: v).count, 33)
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
        try igual(p.ultimoVideoPaquete, Exportados.identidad(de: c))
    }
    prueba("identidad: un paquete renombrado la conserva y una copia tiene otra") {
        let c = try carpetaNueva("exp-identidad")
        let orig = try prepararCarpeta("exp-identidad-o", pantalla: [(0, azul)], duracion: 1)
        let a = c.appendingPathComponent("A.seer")
        try fm.moveItem(at: orig, to: a)
        let antes = Exportados.identidad(de: a)
        try esperar(antes != nil, "sin identidad")
        let b = c.appendingPathComponent("B.seer")
        try fm.moveItem(at: a, to: b)
        try igual(Exportados.identidad(de: b), antes)
        let copia = c.appendingPathComponent("B copia.seer")
        try fm.copyItem(at: b, to: copia)
        try esperar(Exportados.identidad(de: copia) != antes, "la copia no debía tener la misma identidad")
    }
    prueba("exportar dos veces el mismo proyecto: el primer video queda donde estaba") {
        // El caso del usuario: exporta a 60 cuadros, después a 30, y el primero no se reemplaza ni va a la Papelera.
        let c = try prepararCarpeta("exp-dos-veces", pantalla: [(0, azul)], duracion: 1)
        let d = try carpetaNueva("exp-dos-veces-d")
        let e = try Exportador(carpeta: c)
        let r1 = try e.exportar(como: VideoDelProyecto(nombre: "Clase 1", carpeta: d), ajustes: Salida(ancho: 192, alto: 108, fps: 60))
        try Exportados.recordar(r1.destino, en: c)
        let primero = try Data(contentsOf: r1.destino)
        let e2 = try Exportador(carpeta: c)
        let r2 = try e2.exportar(como: VideoDelProyecto(nombre: "Clase 1", carpeta: d), ajustes: Salida(ancho: 192, alto: 108, fps: 30))
        try igual(r1.destino.lastPathComponent, "Clase 1.mp4")
        try igual(r2.destino.lastPathComponent, "Clase 1 2.mp4")
        try igual(try Data(contentsOf: r1.destino), primero)
        // Con un nombre elegido a mano distinto, los dos siguen ahí.
        let elegido = d.appendingPathComponent("Clase 1 a 30.mp4")
        _ = try e2.exportar(a: elegido, ajustes: Salida(ancho: 192, alto: 108, fps: 30))
        try igual(try Data(contentsOf: r1.destino), primero)
        try esperar(fm.fileExists(atPath: r2.destino.path) && fm.fileExists(atPath: elegido.path), "faltan videos")
    }
}
