import Foundation
import CoreImage

private func crearPaquete(_ en: URL, _ nombre: String) throws -> URL {
    let u = en.appendingPathComponent(nombre, isDirectory: true)
    try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}

private func mismaRuta(_ a: URL, _ b: URL) -> Bool {
    a.resolvingSymlinksInPath().path == b.resolvingSymlinksInPath().path
}

func pruebasUbicacion() {
    let fm = FileManager.default

    prueba("UbicacionPaquete sigue al paquete renombrado y movido") {
        let c = try carpetaNueva("ubic1")
        let p = try crearPaquete(c, "P.seer")
        let u = UbicacionPaquete(p)
        try igual(u.nombre, "P")
        let q = c.appendingPathComponent("Q.seer")
        try fm.moveItem(at: p, to: q)
        try igual(u.url.lastPathComponent, "Q.seer")
        try igual(u.nombre, "Q")
        let otra = try crearPaquete(c, "otra")
        let destino = otra.appendingPathComponent("Q.seer")
        try fm.moveItem(at: q, to: destino)
        try esperar(mismaRuta(u.url, destino), "la ubicación no siguió al paquete movido: \(u.url.path)")
    }
    prueba("UbicacionPaquete borrado devuelve la última ruta conocida y no la recrea") {
        let c = try carpetaNueva("ubic2")
        let p = try crearPaquete(c, "P.seer")
        let u = UbicacionPaquete(p)
        try fm.removeItem(at: p)
        try igual(u.url, p)
        try esperar(!fm.fileExists(atPath: p.path), "la ruta se recreó")
    }
    prueba("UbicacionPaquete fija no sigue nada") {
        let c = try carpetaNueva("ubic3")
        let p = try crearPaquete(c, "P.seer")
        let u = UbicacionPaquete(fija: p)
        try fm.moveItem(at: p, to: c.appendingPathComponent("Q.seer"))
        try igual(u.url, p)
        try igual(u.nombre, "P")
    }
    prueba("renombrar cambia el nombre en disco y la ubicación") {
        let c = try carpetaNueva("ubic4")
        let p = try crearPaquete(c, "P.seer")
        let u = UbicacionPaquete(p)
        let nueva = try u.renombrar(a: " Clase 1 ")
        try igual(nueva.lastPathComponent, "Clase 1.seer")
        try igual(u.nombre, "Clase 1")
        try esperar(fm.fileExists(atPath: nueva.path) && !fm.fileExists(atPath: p.path))
        _ = try crearPaquete(c, "Otra.seer")
        do { _ = try u.renombrar(a: "Otra"); throw Falla(description: "debió lanzar yaExiste") }
        catch let e as ErrorNombre { try igual(e, .yaExiste) }
        do { _ = try u.renombrar(a: "a/b"); throw Falla(description: "debió lanzar caracterNoValido") }
        catch let e as ErrorNombre { try igual(e, .caracterNoValido) }
        try igual(u.nombre, "Clase 1")
    }
    prueba("renombrar solo cambia mayúsculas: queda exactamente así y sin copias") {
        let c = try carpetaNueva("ubic9")
        let p = try crearPaquete(c, "clase.seer")
        let u = UbicacionPaquete(p)
        let nueva = try u.renombrar(a: "Clase")
        let nombres = try fm.contentsOfDirectory(atPath: c.path)
        try igual(nombres, ["Clase.seer"])
        try igual(nueva.lastPathComponent, "Clase.seer")
        try igual(u.nombre, "Clase")
        try igual(u.url.lastPathComponent, "Clase.seer")
    }
    prueba("validarNombreDeProyecto") {
        let c = try carpetaNueva("ubic5")
        let p = try crearPaquete(c, "P.seer")
        _ = try crearPaquete(c, "Otra.seer")
        try igual(validarNombreDeProyecto("  Clase 1  ", para: p), .success("Clase 1"))
        try igual(validarNombreDeProyecto("   ", para: p), .failure(.vacio))
        try igual(validarNombreDeProyecto("a/b", para: p), .failure(.caracterNoValido))
        try igual(validarNombreDeProyecto("a:b", para: p), .failure(.caracterNoValido))
        try igual(validarNombreDeProyecto(".oculto", para: p), .failure(.empiezaConPunto))
        try igual(validarNombreDeProyecto("Otra", para: p), .failure(.yaExiste))
        try igual(validarNombreDeProyecto("p", para: p), .success("p"))        // mismo paquete, solo cambia mayúsculas
    }
    prueba("validarNombreDeProyecto: escribir la extensión no la repite") {
        let c = try carpetaNueva("ubic5b")
        let p = try crearPaquete(c, "P.seer")
        _ = try crearPaquete(c, "Otra.seer")
        try igual(validarNombreDeProyecto("Clase.seer", para: p), .success("Clase"))
        try igual(validarNombreDeProyecto(" Clase.SEER ", para: p), .success("Clase"))
        try igual(validarNombreDeProyecto("Clase 2.seer.seer", para: p), .success("Clase 2.seer"))   // solo la del final
        try igual(validarNombreDeProyecto(".seer", para: p), .failure(.vacio))
        try igual(validarNombreDeProyecto("Otra.seer", para: p), .failure(.yaExiste))
        try igual(validarNombreDeProyecto("Clase.mp4", para: p), .success("Clase.mp4"))
        let u = UbicacionPaquete(p)
        let nueva = try u.renombrar(a: "Clase.seer")
        try igual(nueva.lastPathComponent, "Clase.seer")
    }
    prueba("el guardado del editor sigue al paquete movido y no revive la ruta vieja") {
        let c = try carpetaNueva("ubic6")
        let p = try crearPaquete(c, "P.seer")
        let u = UbicacionPaquete(p)
        let guardar = escritorDeProyecto(u)
        let eventos = Eventos(anchoPixeles: 320, altoPixeles: 200, escala: 1, duracion: 2,
                              pantallaInicio: 1000, camaraInicio: nil, muestras: [], clics: [])
        let proyecto = Proyecto.inicial(eventos: eventos, estilo: .porDefecto)
        let otra = try crearPaquete(c, "otra")
        let movido = otra.appendingPathComponent("P.seer")
        try fm.moveItem(at: p, to: movido)
        try esperar(guardar(proyecto), "el guardado falló tras mover el paquete")
        try esperar(fm.fileExists(atPath: movido.appendingPathComponent("proyecto.json").path))
        try esperar(!fm.fileExists(atPath: p.path), "la ruta vieja revivió")
        try fm.removeItem(at: movido)
        try esperar(!guardar(proyecto), "guardó con el paquete borrado")
        try esperar(!fm.fileExists(atPath: movido.path) && !fm.fileExists(atPath: p.path), "se recreó una ruta")
    }
    prueba("CacheMiniaturas con ubicación lee el video desde la ruta nueva") {
        let c = try carpetaNueva("ubic7")
        let p = try crearPaquete(c, "P.seer")
        try escribirVideoPrueba(p.appendingPathComponent("pantalla.mov"), ancho: 320, alto: 200,
                                cuadros: [(0, RGBA(r: 0, g: 0, b: 1, a: 1))], duracion: 2)
        let u = UbicacionPaquete(p)
        let cache = CacheMiniaturas(ubicacion: u)
        let movido = c.appendingPathComponent("Movido.seer")
        try fm.moveItem(at: p, to: movido)
        let semaforo = DispatchSemaphore(value: 0)
        cache.pedir([30], fps: 60, tolerancia: 1.0 / 120) { _ in semaforo.signal() }
        try esperar(semaforo.wait(timeout: .now() + 10) == .success, "la miniatura no llegó")
        try esperar(cache.imagen(cuadro: 30, fps: 60) != nil)
        try igual(cache.generadas, 1)
        try esperar(fm.fileExists(atPath: movido.appendingPathComponent("cache/miniaturas/108/30.jpg").path),
                    "el archivo de caché no quedó en la ruta nueva")
        try esperar(!fm.fileExists(atPath: p.path), "la ruta vieja revivió")
    }
    prueba("grabacionConocida encuentra la grabación aunque la ruta se escriba distinto") {
        let c = try carpetaNueva("ubic8")
        let p = try crearPaquete(c, "P.seer")
        let q = try crearPaquete(c, "Q.seer")
        let gp = Grabacion(carpeta: p, fecha: Date(), duracion: nil, bytes: 5)
        let gq = Grabacion(carpeta: q, fecha: Date(), duracion: nil, bytes: 7)
        let otraEscritura = URL(fileURLWithPath: p.path + "/../P.seer/")
        try igual(grabacionConocida(otraEscritura, entre: [gq, gp])?.bytes, 5)
        try igual(grabacionConocida(q, entre: [gp, gq])?.bytes, 7)
        try esperar(grabacionConocida(c.appendingPathComponent("NoExiste.seer"), entre: [gp, gq]) == nil)
    }
    prueba("tras renombrar, la tarjeta y videosExportados apuntan a la ruta nueva") {
        let vieja = URL(fileURLWithPath: "/tmp/seer-ren/Clase.seer"), nueva = URL(fileURLWithPath: "/tmp/seer-ren/Clase 2.seer")
        let otra = URL(fileURLWithPath: "/tmp/seer-ren/Otra.seer")
        let g = Grabacion(carpeta: vieja, fecha: Date(), duracion: 3, bytes: 1)
        var cola = ColaTarjetas()
        cola.mostrar(.lista(ResumenGrabacion(grabacion: g)), carpeta: vieja, panelAbierto: true)
        cola.mostrar(.noGuardada(detalle: ""), carpeta: otra, panelAbierto: true)
        let video = URL(fileURLWithPath: "/tmp/seer-ren/Clase.mp4"), video2 = URL(fileURLWithPath: "/tmp/seer-ren/Otra.mp4")
        var videos = [vieja.path: video, otra.path: video2]
        paqueteMovido(de: vieja, a: nueva, tarjetas: &cola, videosExportados: &videos)
        try igual(cola.tarjetas.first?.carpeta, nueva)
        guard case .lista(let r)? = cola.tarjetas.first?.tipo else { throw Falla(description: "la tarjeta cambió de tipo") }
        try igual(r.grabacion.carpeta, nueva)
        try igual(cola.tarjetas.last?.carpeta, otra)
        try igual(videos[nueva.path], video)
        try esperar(videos[vieja.path] == nil, "la ruta vieja no debía quedar")
        try igual(videos[otra.path], video2)
    }
    prueba("una tarjeta sigue a su paquete renombrado en el Finder") {
        let c = try carpetaNueva("ubic-tarjeta")
        let p = try crearPaquete(c, "Clase.seer")
        var cola = ColaTarjetas()
        cola.mostrar(.lista(ResumenGrabacion(grabacion: Grabacion(carpeta: p, fecha: Date(), duracion: 3, bytes: 1))),
                     carpeta: p, panelAbierto: true)
        try esperar(cola.visible?.carpetaActual.map { mismaRuta($0, p) } == true, "sin mover debía dar su ruta")
        let q = c.appendingPathComponent("Clase renombrada.seer")
        try fm.moveItem(at: p, to: q)
        try esperar(cola.visible?.carpetaActual.map { mismaRuta($0, q) } == true, "debía seguir al paquete: \(String(describing: cola.visible?.carpetaActual))")
        // Sin paquete en disco (una tarjeta sin bookmark) queda la ruta que tenía.
        cola.mostrar(.noGuardada(detalle: ""), carpeta: URL(fileURLWithPath: "/tmp/no-existe-seer.seer"), panelAbierto: true)
        try igual(cola.visible?.carpetaActual?.path, "/tmp/no-existe-seer.seer")
    }

    prueba("la tarjeta de una grabación borrada o en la Papelera sobra; las demás no") {
        let c = try carpetaNueva("ubic-tarjeta-borrada")
        func tarjeta(_ p: URL, _ tipo: (ResumenGrabacion) -> TipoTarjeta) -> Tarjeta {
            var cola = ColaTarjetas()
            cola.mostrar(tipo(ResumenGrabacion(grabacion: Grabacion(carpeta: p, fecha: Date(), duracion: 3, bytes: 1))),
                         carpeta: p, panelAbierto: true)
            return cola.visible!
        }
        let p = try crearPaquete(c, "Clase.seer")
        let lista = tarjeta(p) { .lista($0) }
        try esperar(!lista.sinGrabacion, "la grabación está en su lugar")
        let video = tarjeta(p) { _ in .videoListo(destino: c.appendingPathComponent("Clase.mp4"), duracion: 3, bytes: 1, faltas: []) }
        // Renombrada en el Finder: sigue siendo la misma grabación.
        let q = c.appendingPathComponent("Clase renombrada.seer")
        try fm.moveItem(at: p, to: q)
        try esperar(!lista.sinGrabacion, "renombrada no sobra")
        // En una Papelera.
        let papelera = c.appendingPathComponent(".Trash")
        try fm.createDirectory(at: papelera, withIntermediateDirectories: true)
        let r = papelera.appendingPathComponent("Clase renombrada.seer")
        try fm.moveItem(at: q, to: r)
        try esperar(lista.sinGrabacion, "en la Papelera sobra")
        try esperar(!video.sinGrabacion, "la del video exportado se queda")
        // Borrada del todo, con cada tarjeta que habla de la grabación.
        try fm.removeItem(at: r)
        try esperar(lista.sinGrabacion, "borrada sobra")
        let s = try crearPaquete(c, "Otra.seer")
        let otras = [tarjeta(s) { .cortada($0) }, tarjeta(s) { .detenidaPorDisco($0) }, tarjeta(s) { .rescatada($0) }]
        try esperar(otras.allSatisfy { !$0.sinGrabacion }, "las tres están en su lugar")
        try fm.removeItem(at: s)
        try esperar(otras.allSatisfy(\.sinGrabacion), "borrada, las tres sobran")
    }
}
