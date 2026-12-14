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
        try igual(Exportados.previo(de: p)?.path, v.path)
    }
    prueba("previo: solo si existe y su tamaño y su fecha son los guardados") {
        let c = try prepararCarpeta("exp-huella", pantalla: [(0, azul)], duracion: 1)
        let d = try carpetaNueva("exp-huella-d")
        let v = d.appendingPathComponent("Clase 1.mp4")
        try archivo(v, bytes: 50)
        try Exportados.recordar(v, en: c)
        let eventos = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
        let p = try Proyecto.cargar(c.appendingPathComponent("proyecto.json"), eventos: eventos)
        try esperar(Exportados.previo(de: p) != nil, "el video propio no se reconoce")
        // Otro archivo de distinto tamaño en la misma ruta.
        try archivo(v, bytes: 99)
        try esperar(Exportados.previo(de: p) == nil, "un archivo de otro tamaño no es el video propio")
        // Mismo tamaño, otra fecha.
        try archivo(v, bytes: 50)
        try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000)], ofItemAtPath: v.path)
        try esperar(Exportados.previo(de: p) == nil, "un archivo de otra fecha no es el video propio")
        // Ya no existe.
        try fm.removeItem(at: v)
        try esperar(Exportados.previo(de: p) == nil, "un video que no existe no es previo")
        // Sin huella guardada, no se toca nada.
        var sin = p
        sin.ultimoVideoBytes = nil
        try esperar(Exportados.previo(de: sin) == nil, "sin huella no hay previo")
    }
}
