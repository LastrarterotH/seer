import Foundation
import CoreGraphics
import ImageIO

private func temporal() -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("grab-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}

private func escribir(_ url: URL, _ n: Int) { try? Data(count: n).write(to: url) }

/// La fecha de un proyecto sale de su fecha de creación: las pruebas de orden la fijan.
private func creadaEl(_ url: URL, _ fecha: Date) {
    try? FileManager.default.setAttributes([.creationDate: fecha], ofItemAtPath: url.path)
}

private func eventosPrueba(duracion: Double = 5) -> Eventos {
    Eventos(anchoPixeles: 200, altoPixeles: 100, escala: 2, duracion: duracion, pantallaInicio: 1000,
            camaraInicio: 1000.1, appsInicio: 1000.2, microfonoInicio: 1000.3, fuente: "pantalla",
            desplazamientos: nil, muestras: [], clics: [])
}

func pruebasGrabaciones() {
    let zonaPrueba = TimeZone(secondsFromGMT: -3 * 3600)!
    // 2026-12-06 22:15:03 en UTC-3
    let fecha = Date(timeIntervalSince1970: 1_796_606_103)

    prueba("nombreProyecto usa la hora y el minuto de la zona dada") {
        try igual(Grabaciones.nombreProyecto(fecha, zona: zonaPrueba), "Grabación 2026-12-06 22-15")
    }

    prueba("nueva crea un .seer y agrega 2 y 3 si el nombre existe") {
        let raiz = temporal(); defer { try? FileManager.default.removeItem(at: raiz) }
        let n = Grabaciones.nombreProyecto(fecha)
        let a = try Grabaciones.nueva(en: raiz, fecha: fecha)
        let b = try Grabaciones.nueva(en: raiz, fecha: fecha)
        let c = try Grabaciones.nueva(en: raiz, fecha: fecha)
        try igual([a, b, c].map(\.lastPathComponent), ["\(n).seer", "\(n) 2.seer", "\(n) 3.seer"])
        try esperar([a, b, c].allSatisfy(Grabaciones.esProyecto))
    }

    prueba("listar solo ve los .seer y saca nombre y fecha del paquete") {
        let raiz = temporal(); defer { try? FileManager.default.removeItem(at: raiz) }
        let p = try Grabaciones.nueva(en: raiz, fecha: fecha)
        escribir(p.appendingPathComponent("pantalla.mov"), 1000)
        let vieja = raiz.appendingPathComponent("2026-12-06 22-15-03")          // carpeta de la 1.0
        try FileManager.default.createDirectory(at: vieja, withIntermediateDirectories: true)
        escribir(vieja.appendingPathComponent("pantalla.mov"), 1000)
        escribir(raiz.appendingPathComponent("suelto.seer"), 10)                 // archivo, no paquete
        let clase = raiz.appendingPathComponent("Clase 1.seer")
        try FileManager.default.moveItem(at: p, to: clase)
        let creada = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes([.creationDate: creada], ofItemAtPath: clase.path)
        let l = Grabaciones.listar(en: raiz, fuera: [])
        try igual(l.count, 1)
        try igual(l[0].nombre, "Clase 1")
        try cerca(l[0].fecha.timeIntervalSince1970, creada.timeIntervalSince1970, 1)
    }

    prueba("pendientesDeRecuperar ignora las carpetas de la 1.0") {
        let raiz = temporal(); defer { try? FileManager.default.removeItem(at: raiz) }
        let proyecto = try Grabaciones.nueva(en: raiz, fecha: fecha)
        let vieja = raiz.appendingPathComponent("2026-12-06 22-15-03")
        try FileManager.default.createDirectory(at: vieja, withIntermediateDirectories: true)
        for d in [proyecto, vieja] {
            escribir(d.appendingPathComponent("pantalla.mov"), 10)
            escribir(d.appendingPathComponent("eventos.diario"), 10)
        }
        try igual(Grabaciones.pendientesDeRecuperar(en: raiz).map(\.lastPathComponent), [proyecto.lastPathComponent])
    }

    prueba("esProyecto pide directorio con extensión seer, sin distinguir mayúsculas") {
        let raiz = temporal(); defer { try? FileManager.default.removeItem(at: raiz) }
        let fm = FileManager.default
        let a = raiz.appendingPathComponent("A.seer"), b = raiz.appendingPathComponent("B.SEER")
        let c = raiz.appendingPathComponent("C"), d = raiz.appendingPathComponent("D.seer")
        for u in [a, b, c] { try fm.createDirectory(at: u, withIntermediateDirectories: true) }
        escribir(d, 10)
        try igual([a, b, c, d].map(Grabaciones.esProyecto), [true, true, false, false])
    }

    prueba("conExtension agrega .seer solo si falta") {
        try igual(Grabaciones.conExtension(URL(fileURLWithPath: "/a/Clase")).path, "/a/Clase.seer")
        try igual(Grabaciones.conExtension(URL(fileURLWithPath: "/a/Clase.seer")).path, "/a/Clase.seer")
        try igual(Grabaciones.conExtension(URL(fileURLWithPath: "/a/Clase.SEER")).path, "/a/Clase.SEER")
    }

    prueba("primerNombreLibre: base, base 2, base 3") {
        let d = URL(fileURLWithPath: "/d")
        let ocupados: Set<String> = ["/d/Clase 1.mp4", "/d/Clase 1 2.mp4"]
        try igual(primerNombreLibre("Clase 1", ext: "mp4", en: d, ocupado: { ocupados.contains($0.path) }).lastPathComponent, "Clase 1 3.mp4")
        try igual(primerNombreLibre("Otra", ext: "mp4", en: d, ocupado: { ocupados.contains($0.path) }).lastPathComponent, "Otra.mp4")
    }

    prueba("listar da las más nuevas primero, omite sin video y suma bytes") {
        let raiz = temporal(); defer { try? FileManager.default.removeItem(at: raiz) }
        let vieja = try Grabaciones.nueva(en: raiz, fecha: fecha)
        let nueva = try Grabaciones.nueva(en: raiz, fecha: fecha.addingTimeInterval(3600))
        let sinVideo = try Grabaciones.nueva(en: raiz, fecha: fecha.addingTimeInterval(7200))
        creadaEl(vieja, fecha); creadaEl(nueva, fecha.addingTimeInterval(3600)); creadaEl(sinVideo, fecha.addingTimeInterval(7200))
        escribir(vieja.appendingPathComponent("pantalla.mov"), 1000)
        escribir(nueva.appendingPathComponent("pantalla.mov"), 2000)
        escribir(nueva.appendingPathComponent("camara.mov"), 500)
        escribir(sinVideo.appendingPathComponent("camara.mov"), 10)
        try eventosPrueba(duracion: 7).guardar(nueva.appendingPathComponent("eventos.json"))
        let eventosBytes = (try FileManager.default.attributesOfItem(atPath: nueva.appendingPathComponent("eventos.json").path)[.size] as! NSNumber).int64Value
        let l = Grabaciones.listar(en: raiz, fuera: [])
        try igual(l.count, 2)
        try igual(l[0].carpeta.lastPathComponent, nueva.lastPathComponent)
        try igual(l[1].carpeta.lastPathComponent, vieja.lastPathComponent)
        try igual(l[0].bytes, 2500 + eventosBytes)
        try igual(l[1].bytes, 1000)
        try igual(l[0].duracion, 7.0)
        try igual(l[1].duracion, nil)
        try igual(Grabaciones.listar(en: raiz, fuera: [], maximo: 1).count, 1)
    }

    prueba("listar solo mide las carpetas que muestra y recuerda las duraciones") {
        let raiz = temporal(); defer { try? FileManager.default.removeItem(at: raiz) }
        let vieja = try Grabaciones.nueva(en: raiz, fecha: fecha)
        let media = try Grabaciones.nueva(en: raiz, fecha: fecha.addingTimeInterval(3600))
        let nueva = try Grabaciones.nueva(en: raiz, fecha: fecha.addingTimeInterval(7200))
        creadaEl(vieja, fecha); creadaEl(media, fecha.addingTimeInterval(3600)); creadaEl(nueva, fecha.addingTimeInterval(7200))
        for c in [vieja, media, nueva] { escribir(c.appendingPathComponent("pantalla.mov"), 10) }
        try eventosPrueba(duracion: 3).guardar(vieja.appendingPathComponent("eventos.json"))
        try eventosPrueba(duracion: 4).guardar(media.appendingPathComponent("eventos.json"))
        try eventosPrueba(duracion: 5).guardar(nueva.appendingPathComponent("eventos.json"))
        let antes = Grabaciones.mediciones
        let l = Grabaciones.listar(en: raiz, fuera: [], maximo: 2)
        try igual(l.map { $0.duracion }, [5.0, 4.0])
        try igual(Grabaciones.mediciones - antes, 2)   // la tercera (vieja) no se midió
        _ = Grabaciones.listar(en: raiz, fuera: [], maximo: 2)
        try igual(Grabaciones.mediciones - antes, 2)   // la segunda vez sale de la memoria
        // Un eventos.json cambiado se vuelve a medir.
        try eventosPrueba(duracion: 9).guardar(nueva.appendingPathComponent("eventos.json"))
        try igual(Grabaciones.listar(en: raiz, fuera: [], maximo: 1)[0].duracion, 9.0)
    }

    prueba("pendientesDeRecuperar encuentra solo video con diario y sin eventos.json") {
        let raiz = temporal(); defer { try? FileManager.default.removeItem(at: raiz) }
        let a = try Grabaciones.nueva(en: raiz, fecha: fecha)
        let b = try Grabaciones.nueva(en: raiz, fecha: fecha.addingTimeInterval(10))
        let c = try Grabaciones.nueva(en: raiz, fecha: fecha.addingTimeInterval(20))
        for d in [a, b, c] { escribir(d.appendingPathComponent("pantalla.mov"), 10) }
        escribir(a.appendingPathComponent("eventos.diario"), 10)
        escribir(b.appendingPathComponent("eventos.diario"), 10)
        escribir(b.appendingPathComponent("eventos.json"), 10)
        try igual(Grabaciones.pendientesDeRecuperar(en: raiz).map { $0.lastPathComponent }, [a.lastPathComponent])
    }

    func diarioDePrueba(_ url: URL, conInicio: Bool = true) throws {
        let d = try DiarioEventos(url: url)
        d.anotar(.marcos([MarcoEnTiempo(t: 0, marco: CGRect(x: 0, y: 0, width: 100, height: 50))]))
        if conInicio {
            d.anotar(.inicio(InicioDiario(pantallaInicio: 1000, anchoPixeles: 200, altoPixeles: 100, escala: 2, fuente: "pantalla")))
        }
        d.anotar(.pista(nombre: "camara", inicio: 1000.1))
        d.cerrar()
    }

    prueba("recuperar escribe eventos y proyecto, borra el diario y quita pistas sin archivo") {
        let dir = temporal(); defer { try? FileManager.default.removeItem(at: dir) }
        try escribirVideoPrueba(dir.appendingPathComponent("pantalla.mov"), ancho: 64, alto: 64,
                                cuadros: [(0, RGBA(r: 1, g: 0, b: 0, a: 1))], duracion: 3)
        try diarioDePrueba(dir.appendingPathComponent("eventos.diario"))
        try Grabaciones.recuperar(dir, estilo: .porDefecto)
        let e = try Eventos.cargar(dir.appendingPathComponent("eventos.json"))
        try cerca(e.duracion, 3, 0.05)
        try igual(e.camaraInicio, nil)   // no hay camara.mov
        try esperar(FileManager.default.fileExists(atPath: dir.appendingPathComponent("proyecto.json").path))
        try esperar(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("eventos.diario").path))
    }

    prueba("recuperar si falta") {
        let dir = temporal(); defer { try? FileManager.default.removeItem(at: dir) }
        // Sin eventos.json ni diario: nada que hacer.
        try igual(try Grabaciones.recuperarSiFalta(dir, estilo: .porDefecto), false)
        // Solo el diario: recupera y deja eventos.json.
        try escribirVideoPrueba(dir.appendingPathComponent("pantalla.mov"), ancho: 64, alto: 64,
                                cuadros: [(0, RGBA(r: 1, g: 0, b: 0, a: 1))], duracion: 3)
        try diarioDePrueba(dir.appendingPathComponent("eventos.diario"))
        var sinEspejo = Estilo.porDefecto
        sinEspejo.camara.espejo = false
        try igual(try Grabaciones.recuperarSiFalta(dir, estilo: sinEspejo), true)
        let eventos = dir.appendingPathComponent("eventos.json")
        try esperar(FileManager.default.fileExists(atPath: eventos.path))
        let p = try Proyecto.cargar(dir.appendingPathComponent("proyecto.json"), eventos: try Eventos.cargar(eventos))
        try igual(p.estilo.camara.espejo, false)
        // Con eventos.json presente: false y no toca nada, aunque vuelva a haber un diario.
        try diarioDePrueba(dir.appendingPathComponent("eventos.diario"))
        let antes = try Data(contentsOf: eventos)
        try igual(try Grabaciones.recuperarSiFalta(dir, estilo: .porDefecto), false)
        try igual(try Data(contentsOf: eventos), antes)
        try esperar(FileManager.default.fileExists(atPath: dir.appendingPathComponent("eventos.diario").path))
    }

    prueba("recuperar si falta: con el estilo dado") {
        let dir = temporal(); defer { try? FileManager.default.removeItem(at: dir) }
        try escribirVideoPrueba(dir.appendingPathComponent("pantalla.mov"), ancho: 64, alto: 64,
                                cuadros: [(0, RGBA(r: 1, g: 0, b: 0, a: 1))], duracion: 3)
        try diarioDePrueba(dir.appendingPathComponent("eventos.diario"))
        var estilo = Estilo.porDefecto
        estilo.fondo = .color(RGBA(r: 1, g: 0, b: 0, a: 1))
        try igual(try Grabaciones.recuperarSiFalta(dir, estilo: estilo), true)
        let eventos = try Eventos.cargar(dir.appendingPathComponent("eventos.json"))
        let p = try Proyecto.cargar(dir.appendingPathComponent("proyecto.json"), eventos: eventos)
        try igual(p.estilo.fondo, .color(RGBA(r: 1, g: 0, b: 0, a: 1)))
    }

    prueba("recuperar sin video legible falla con el mensaje en español") {
        let dir = temporal(); defer { try? FileManager.default.removeItem(at: dir) }
        escribir(dir.appendingPathComponent("pantalla.mov"), 0)
        try diarioDePrueba(dir.appendingPathComponent("eventos.diario"))
        do { try Grabaciones.recuperar(dir, estilo: .porDefecto); throw Falla(description: "no falló") }
        catch let e as ErrorGrabaciones { try igual(e.localizedDescription, "No hay video que recuperar en \(dir.path).") }
        try esperar(FileManager.default.fileExists(atPath: dir.appendingPathComponent("eventos.diario").path))
    }

    prueba("recuperar con un diario sin inicio propaga el error del diario") {
        let dir = temporal(); defer { try? FileManager.default.removeItem(at: dir) }
        try escribirVideoPrueba(dir.appendingPathComponent("pantalla.mov"), ancho: 64, alto: 64,
                                cuadros: [(0, RGBA(r: 0, g: 1, b: 0, a: 1))], duracion: 2)
        try diarioDePrueba(dir.appendingPathComponent("eventos.diario"), conInicio: false)
        do { try Grabaciones.recuperar(dir, estilo: .porDefecto); throw Falla(description: "no falló") }
        catch let e as ErrorDiario { try igual(e, .sinInicio) }
    }

    prueba("guardar deja camaraInicio en nil si falta camara.mov y lo conserva si existe") {
        let dir = temporal(); defer { try? FileManager.default.removeItem(at: dir) }
        escribir(dir.appendingPathComponent("eventos.diario"), 5)
        try Grabaciones.guardar(eventosPrueba(), en: dir, estilo: .porDefecto)
        let e = try Eventos.cargar(dir.appendingPathComponent("eventos.json"))
        try igual(e.camaraInicio, nil); try igual(e.appsInicio, nil); try igual(e.microfonoInicio, nil)
        try esperar(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("eventos.diario").path))
        escribir(dir.appendingPathComponent("camara.mov"), 0)
        escribir(dir.appendingPathComponent("microfono.mov"), 100)
        try Grabaciones.guardar(eventosPrueba(), en: dir, estilo: .porDefecto)
        let f = try Eventos.cargar(dir.appendingPathComponent("eventos.json"))
        try igual(f.camaraInicio, nil)          // vacío
        try igual(f.microfonoInicio, 1000.3)    // con contenido
    }

    prueba("guardar quita los segmentos de micrófono sin contenido y deja nil si no queda ninguno") {
        let dir = temporal(); defer { try? FileManager.default.removeItem(at: dir) }
        var ev = eventosPrueba()
        ev.microfonoSegmentos = [SegmentoAudio(archivo: "microfono-2.mov", inicio: 1003),
                                 SegmentoAudio(archivo: "microfono-3.mov", inicio: 1006)]
        escribir(dir.appendingPathComponent("microfono.mov"), 100)
        escribir(dir.appendingPathComponent("microfono-2.mov"), 0)      // vacío
        escribir(dir.appendingPathComponent("microfono-3.mov"), 100)    // con contenido
        try Grabaciones.guardar(ev, en: dir, estilo: .porDefecto)
        let e = try Eventos.cargar(dir.appendingPathComponent("eventos.json"))
        try igual(e.microfonoSegmentos, [SegmentoAudio(archivo: "microfono-3.mov", inicio: 1006)])
        let dir2 = temporal(); defer { try? FileManager.default.removeItem(at: dir2) }
        escribir(dir2.appendingPathComponent("microfono-2.mov"), 0)
        try Grabaciones.guardar(ev, en: dir2, estilo: .porDefecto)
        try igual(try Eventos.cargar(dir2.appendingPathComponent("eventos.json")).microfonoSegmentos, nil)
    }

    prueba("Escuchar abre el primer archivo de micrófono que exista, microfono.mov o el primer segmento") {
        let dir = temporal(); defer { try? FileManager.default.removeItem(at: dir) }
        try igual(Grabaciones.primerArchivoDeMicrofono(en: dir), nil)
        escribir(dir.appendingPathComponent("microfono-3.mov"), 10)
        escribir(dir.appendingPathComponent("microfono-2.mov"), 10)
        escribir(dir.appendingPathComponent("microfono-x.mov"), 10)
        try igual(Grabaciones.primerArchivoDeMicrofono(en: dir)?.lastPathComponent, "microfono-2.mov")
        escribir(dir.appendingPathComponent("microfono.mov"), 10)
        try igual(Grabaciones.primerArchivoDeMicrofono(en: dir)?.lastPathComponent, "microfono.mov")
    }

    prueba("formatos de bytes, duración y descripción") {
        try igual(formatoBytes(850_000_000), "850 MB")
        try igual(formatoBytes(1_234_000_000), "1,2 GB")
        try igual(formatoBytes(500_000), "menos de 1 MB")
        try igual(formatoDuracion(190), "3:10")
        try igual(formatoDuracion(9), "0:09")
        try igual(formatoDuracion(3725), "1:02:05")
        try igual(formatoDuracion(189.6), "3:10")
        let g = Grabacion(carpeta: URL(fileURLWithPath: "/x"), fecha: fecha, duracion: 190, bytes: 1_234_000_000)
        try igual(describir(g, zona: zonaPrueba), "6 dic 22:15 · 3:10 · 1,2 GB")
        var h = g; h.duracion = nil
        try igual(describir(h, zona: zonaPrueba), "6 dic 22:15 · 1,2 GB")
    }

    prueba("una carpeta bloqueada no se lista, no es pendiente y no se recupera; al soltar sí") {
        let raiz = temporal(); defer { try? FileManager.default.removeItem(at: raiz) }
        let c = try Grabaciones.nueva(en: raiz, fecha: fecha)
        try escribirVideoPrueba(c.appendingPathComponent("pantalla.mov"), ancho: 64, alto: 64,
                                cuadros: [(0, RGBA(r: 1, g: 0, b: 0, a: 1))], duracion: 2)
        try diarioDePrueba(c.appendingPathComponent("eventos.diario"))
        let b = try Grabaciones.bloquear(c)
        try esperar(Grabaciones.enUso(c))
        try igual(Grabaciones.pendientesDeRecuperar(en: raiz).count, 0)
        try igual(Grabaciones.listar(en: raiz, fuera: []).count, 0)
        do { try Grabaciones.recuperar(c, estilo: .porDefecto); throw Falla(description: "no falló") }
        catch let e as ErrorGrabaciones { try igual(e.localizedDescription, "Esa grabación todavía se está grabando.") }
        try esperar(FileManager.default.fileExists(atPath: c.appendingPathComponent("eventos.diario").path))
        b.soltar(); b.soltar()
        try esperar(!FileManager.default.fileExists(atPath: c.appendingPathComponent(".grabando").path))
        try esperar(!Grabaciones.enUso(c))
        try igual(Grabaciones.pendientesDeRecuperar(en: raiz).count, 1)
        try igual(Grabaciones.listar(en: raiz, fuera: []).count, 1)
    }

    prueba("bloquear dos veces la misma carpeta falla la segunda") {
        let c = temporal(); defer { try? FileManager.default.removeItem(at: c) }
        let b = try Grabaciones.bloquear(c)
        do { _ = try Grabaciones.bloquear(c); throw Falla(description: "no falló") }
        catch let e as ErrorGrabaciones { try igual(e.localizedDescription, "Esa carpeta ya se está grabando.") }
        b.soltar()
        let otra = try Grabaciones.bloquear(c); otra.soltar()
    }

    prueba("un .grabando sobrante sin bloqueo no cuenta como en uso y recuperar lo borra") {
        let c = temporal(); defer { try? FileManager.default.removeItem(at: c) }
        escribir(c.appendingPathComponent(".grabando"), 0)
        try esperar(!Grabaciones.enUso(c))
        try escribirVideoPrueba(c.appendingPathComponent("pantalla.mov"), ancho: 64, alto: 64,
                                cuadros: [(0, RGBA(r: 1, g: 0, b: 0, a: 1))], duracion: 2)
        try diarioDePrueba(c.appendingPathComponent("eventos.diario"))
        try Grabaciones.recuperar(c, estilo: .porDefecto)
        try esperar(!FileManager.default.fileExists(atPath: c.appendingPathComponent(".grabando").path))
    }

    prueba("rectDesdeArrastre normaliza y recorta al límite") {
        let limite = CGRect(x: 0, y: 0, width: 1710, height: 1112)
        try cercaRect(rectDesdeArrastre(CGPoint(x: 500, y: 400), CGPoint(x: 100, y: 100), dentro: limite),
                      CGRect(x: 100, y: 100, width: 400, height: 300))
        try cercaRect(rectDesdeArrastre(CGPoint(x: 100, y: 100), CGPoint(x: 500, y: 400), dentro: limite),
                      CGRect(x: 100, y: 100, width: 400, height: 300))
        try cercaRect(rectDesdeArrastre(CGPoint(x: 1600, y: 1000), CGPoint(x: 2000, y: 1300), dentro: limite),
                      CGRect(x: 1600, y: 1000, width: 110, height: 112))
        try cercaRect(rectDesdeArrastre(CGPoint(x: -50, y: -20), CGPoint(x: 80, y: 60), dentro: limite),
                      CGRect(x: 0, y: 0, width: 80, height: 60))
        try esperar(rectDesdeArrastre(CGPoint(x: 2000, y: 2000), CGPoint(x: 2100, y: 2100), dentro: limite).isEmpty)
    }

    prueba("migrar mueve Grabadora a Seer si solo existe la vieja") {
        let base = temporal(); defer { try? FileManager.default.removeItem(at: base) }
        let vieja = base.appendingPathComponent("Grabadora"), nueva = base.appendingPathComponent("Seer")
        try FileManager.default.createDirectory(at: vieja, withIntermediateDirectories: true)
        escribir(vieja.appendingPathComponent("a.txt"), 3)
        try igual(Grabaciones.migrar(desde: vieja, a: nueva), .movida)
        try esperar(FileManager.default.fileExists(atPath: nueva.appendingPathComponent("a.txt").path))
        try esperar(!FileManager.default.fileExists(atPath: vieja.path))
    }

    prueba("migrar no toca nada si existen las dos carpetas") {
        let base = temporal(); defer { try? FileManager.default.removeItem(at: base) }
        let vieja = base.appendingPathComponent("Grabadora"), nueva = base.appendingPathComponent("Seer")
        for c in [vieja, nueva] { try FileManager.default.createDirectory(at: c, withIntermediateDirectories: true) }
        escribir(vieja.appendingPathComponent("v.txt"), 1)
        escribir(nueva.appendingPathComponent("n.txt"), 1)
        try igual(Grabaciones.migrar(desde: vieja, a: nueva), .ambas)
        try esperar(FileManager.default.fileExists(atPath: vieja.appendingPathComponent("v.txt").path))
        try esperar(FileManager.default.fileExists(atPath: nueva.appendingPathComponent("n.txt").path))
        try esperar(!FileManager.default.fileExists(atPath: nueva.appendingPathComponent("v.txt").path))
    }

    prueba("migrar sin ninguna carpeta no hace nada") {
        let base = temporal(); defer { try? FileManager.default.removeItem(at: base) }
        let vieja = base.appendingPathComponent("Grabadora"), nueva = base.appendingPathComponent("Seer")
        try igual(Grabaciones.migrar(desde: vieja, a: nueva), .nada)
        try esperar(!FileManager.default.fileExists(atPath: nueva.path))
    }

    prueba("raiz es la elegida y, sin ella, Películas/Seer") {
        defer { Grabaciones.elegida = nil }
        try igual(Grabaciones.raiz, Grabaciones.porDefecto)
        try igual(Grabaciones.porDefecto.lastPathComponent, "Seer")
        let otra = URL(fileURLWithPath: "/tmp/otra-carpeta")
        Grabaciones.elegida = otra
        try igual(Grabaciones.raiz, otra)
    }

    prueba("migrar devuelve fallo y deja la vieja intacta si el renombre no se puede") {
        let base = temporal(); defer { try? FileManager.default.removeItem(at: base) }
        let vieja = base.appendingPathComponent("Grabadora")
        let nueva = base.appendingPathComponent("no-existe").appendingPathComponent("Seer")
        try FileManager.default.createDirectory(at: vieja, withIntermediateDirectories: true)
        escribir(vieja.appendingPathComponent("a.txt"), 3)
        let r = Grabaciones.migrar(desde: vieja, a: nueva)
        guard case .fallo(let detalle) = r else { throw Falla(description: "esperaba .fallo, obtuve \(r)") }
        try esperar(!detalle.isEmpty)
        try esperar(FileManager.default.fileExists(atPath: vieja.appendingPathComponent("a.txt").path))
        try esperar(!FileManager.default.fileExists(atPath: nueva.path))
    }

    prueba("listar trae el tipo de eventos.json y la marca .rescatada") {
        let raiz = temporal(); defer { try? FileManager.default.removeItem(at: raiz) }
        let a = try Grabaciones.nueva(en: raiz, fecha: fecha)
        let b = try Grabaciones.nueva(en: raiz, fecha: fecha.addingTimeInterval(3600))
        escribir(a.appendingPathComponent("pantalla.mov"), 100)
        escribir(b.appendingPathComponent("pantalla.mov"), 100)
        var ev = eventosPrueba(); ev.fuente = "zona"
        try ev.guardar(a.appendingPathComponent("eventos.json"))
        escribir(a.appendingPathComponent(".rescatada"), 0)
        var v1 = eventosPrueba(); v1.version = 1; v1.fuente = nil
        try v1.guardar(b.appendingPathComponent("eventos.json"))
        let l = Grabaciones.listar(en: raiz, fuera: [])
        try igual(l.count, 2)
        try igual(l[1].tipo, .zona)
        try igual(l[1].rescatada, true)
        try igual(l[0].tipo, nil)
        try igual(l[0].rescatada, false)
    }

    prueba("recuperar deja el archivo .rescatada") {
        let dir = temporal(); defer { try? FileManager.default.removeItem(at: dir) }
        try escribirVideoPrueba(dir.appendingPathComponent("pantalla.mov"), ancho: 64, alto: 64,
                                cuadros: [(0, RGBA(r: 1, g: 0, b: 0, a: 1))], duracion: 3)
        try diarioDePrueba(dir.appendingPathComponent("eventos.diario"))
        try Grabaciones.recuperar(dir, estilo: .porDefecto)
        try esperar(FileManager.default.fileExists(atPath: dir.appendingPathComponent(".rescatada").path))
    }

    prueba("miniatura crea miniatura.jpg de 320 px y no la rehace") {
        let dir = temporal(); defer { try? FileManager.default.removeItem(at: dir) }
        try escribirVideoPrueba(dir.appendingPathComponent("pantalla.mov"), ancho: 640, alto: 360,
                                cuadros: [(0, RGBA(r: 0, g: 0.5, b: 1, a: 1))], duracion: 3)
        guard let url = Grabaciones.miniatura(de: dir) else { throw Falla(description: "devolvió nil") }
        try igual(url.lastPathComponent, "miniatura.jpg")
        guard let fuente = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(fuente, 0, nil) as? [CFString: Any] else {
            throw Falla(description: "no se puede leer la miniatura")
        }
        try igual(props[kCGImagePropertyPixelWidth] as? Int, 320)
        let antes = try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        Thread.sleep(forTimeInterval: 0.05)
        _ = Grabaciones.miniatura(de: dir)
        let despues = try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        try igual(antes, despues)
    }

    prueba("miniatura sin video devuelve nil") {
        let dir = temporal(); defer { try? FileManager.default.removeItem(at: dir) }
        try igual(Grabaciones.miniatura(de: dir), nil)
    }

    // MARK: Guardar el proyecto con nombre y carpeta (decisión 5)

    /// Un paquete `.seer` con video y eventos, como el que deja una grabación.
    func paquete(_ url: URL, bytes: Int = 1000) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        escribir(url.appendingPathComponent("pantalla.mov"), bytes)
        escribir(url.appendingPathComponent("eventos.json"), 10)
    }
    func archivos(_ url: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []).sorted()
    }

    prueba("guardar: mover el paquete con su nombre") {
        let base = temporal(); defer { try? FileManager.default.removeItem(at: base) }
        let a = base.appendingPathComponent("A.seer")
        try paquete(a)
        let otra = base.appendingPathComponent("otra")
        try FileManager.default.createDirectory(at: otra, withIntermediateDirectories: true)
        let antes = identidadDeArchivo(a)
        let r = Grabaciones.mover(a, a: otra.appendingPathComponent("Clase.seer"))
        let clase = otra.appendingPathComponent("Clase.seer")
        try igual(try r.get().path, clase.path)
        try igual(archivos(clase), ["eventos.json", "pantalla.mov"])
        try esperar(!FileManager.default.fileExists(atPath: a.path), "el origen debía quedar vacío")
        // En el mismo disco es un renombre: el paquete conserva su identidad (UbicacionPaquete lo sigue).
        try esperar(antes != nil && identidadDeArchivo(clase)?.isEqual(antes) == true, "debía ser el mismo archivo")
        // Sin extensión se le agrega .seer.
        let b = base.appendingPathComponent("B.seer")
        try paquete(b)
        try igual(try Grabaciones.mover(b, a: otra.appendingPathComponent("Clase 2")).get().path,
                  otra.appendingPathComponent("Clase 2.seer").path)
        try igual(archivos(otra.appendingPathComponent("Clase 2.seer")), ["eventos.json", "pantalla.mov"])
        try esperar(!FileManager.default.fileExists(atPath: b.path))
    }

    prueba("guardar: si el destino existe no se pierde nada") {
        let base = temporal(); defer { try? FileManager.default.removeItem(at: base) }
        let a = base.appendingPathComponent("A.seer")
        try paquete(a)
        let otra = base.appendingPathComponent("otra")
        let ocupado = otra.appendingPathComponent("Clase.seer")
        try FileManager.default.createDirectory(at: ocupado, withIntermediateDirectories: true)
        escribir(ocupado.appendingPathComponent("de-antes.txt"), 3)
        // Aunque la persona haya confirmado "Reemplazar" en el panel, Seer no pisa nada.
        try igual(Grabaciones.mover(a, a: ocupado), .failure(.yaExiste))
        try igual(Grabaciones.mover(a, a: otra.appendingPathComponent("Clase")), .failure(.yaExiste))
        try igual(archivos(a), ["eventos.json", "pantalla.mov"])
        try igual(archivos(ocupado), ["de-antes.txt"])
        // A una carpeta que no existe: falla y el paquete sigue donde estaba.
        guard case .failure(.fallo) = Grabaciones.mover(a, a: base.appendingPathComponent("no-existe/Clase.seer")) else {
            throw Falla(description: "debía fallar")
        }
        try igual(archivos(a), ["eventos.json", "pantalla.mov"])
    }

    prueba("guardar: al mismo paquete no hace nada") {
        let base = temporal(); defer { try? FileManager.default.removeItem(at: base) }
        let a = base.appendingPathComponent("Grabación 2026-12-14 10-30.seer")
        try paquete(a)
        // Lo que propone el panel la primera vez: el mismo nombre en la carpeta de Seer.
        try igual(try Grabaciones.mover(a, a: base.appendingPathComponent("Grabación 2026-12-14 10-30")).get().path, a.path)
        try igual(try Grabaciones.mover(a, a: a).get().path, a.path)
        try igual(archivos(a), ["eventos.json", "pantalla.mov"])
    }

    prueba("guardar: en otro disco copia entero y solo después borra el original") {
        let base = temporal(); defer { try? FileManager.default.removeItem(at: base) }
        let a = base.appendingPathComponent("A.seer")
        try paquete(a, bytes: 5000)
        let otra = base.appendingPathComponent("otro disco")
        try FileManager.default.createDirectory(at: otra, withIntermediateDirectories: true)
        // Otro disco: renombrar el paquete da EXDEV; el temporal ya está en el disco de destino y sí se renombra.
        let renombrar: (URL, URL) -> Int32 = { o, d in o.path == a.path ? EXDEV : Grabaciones.renombrarSinPisar(o, d) }
        let r = Grabaciones.mover(a, a: otra.appendingPathComponent("Clase"), renombrar: renombrar,
                                  copiar: { try FileManager.default.copyItem(at: $0, to: $1) })
        let clase = otra.appendingPathComponent("Clase.seer")
        try igual(try r.get().path, clase.path)
        try igual(archivos(clase), ["eventos.json", "pantalla.mov"])
        try igual(Grabaciones.bytesDe(clase), 5010)
        try esperar(!FileManager.default.fileExists(atPath: a.path), "el original debía borrarse al terminar la copia")
        try igual(archivos(otra), ["Clase.seer"])
    }

    prueba("guardar: una copia que falla a medias no deja nada en el destino") {
        let base = temporal(); defer { try? FileManager.default.removeItem(at: base) }
        let a = base.appendingPathComponent("A.seer")
        try paquete(a)
        let otra = base.appendingPathComponent("otro disco")
        try FileManager.default.createDirectory(at: otra, withIntermediateDirectories: true)
        let renombrar: (URL, URL) -> Int32 = { o, d in o.path == a.path ? EXDEV : Grabaciones.renombrarSinPisar(o, d) }
        // El disco se llena a mitad: un archivo copiado y después el error.
        let aMedias: (URL, URL) throws -> Void = { _, d in
            try FileManager.default.createDirectory(at: d, withIntermediateDirectories: false)
            escribir(d.appendingPathComponent("pantalla.mov"), 10)
            throw CocoaError(.fileWriteOutOfSpace)
        }
        guard case .failure(.fallo) = Grabaciones.mover(a, a: otra.appendingPathComponent("Clase.seer"),
                                                        renombrar: renombrar, copiar: aMedias) else {
            throw Falla(description: "debía fallar")
        }
        try igual(archivos(a), ["eventos.json", "pantalla.mov"])
        try igual(archivos(otra), [])                       // ni el paquete ni el temporal (tampoco oculto)
        // Si el destino aparece mientras se copiaba, no se pisa: se borra la copia y el original queda.
        let intruso: (URL, URL) throws -> Void = { o, d in
            try FileManager.default.copyItem(at: o, to: d)
            try FileManager.default.createDirectory(at: otra.appendingPathComponent("Clase.seer"), withIntermediateDirectories: false)
        }
        try igual(Grabaciones.mover(a, a: otra.appendingPathComponent("Clase.seer"), renombrar: renombrar, copiar: intruso),
                  .failure(.yaExiste))
        try igual(archivos(a), ["eventos.json", "pantalla.mov"])
        try igual(archivos(otra), ["Clase.seer"])
        try igual(archivos(otra.appendingPathComponent("Clase.seer")), [])
    }

    prueba("lista: incluye los proyectos guardados fuera") {
        let base = temporal(); defer { try? FileManager.default.removeItem(at: base) }
        let raiz = base.appendingPathComponent("Seer")
        let r = raiz.appendingPathComponent("En la raíz.seer")
        try paquete(r)
        creadaEl(r, Date(timeIntervalSince1970: 1_700_000_000))
        let f = base.appendingPathComponent("Clases/Afuera.seer")
        try paquete(f)
        creadaEl(f, Date(timeIntervalSince1970: 1_800_000_000))
        let viejo = base.appendingPathComponent("Clases/Viejo.seer")
        try paquete(viejo)
        creadaEl(viejo, Date(timeIntervalSince1970: 1_600_000_000))
        let borrado = base.appendingPathComponent("Clases/Borrado.seer")
        let sinVideo = base.appendingPathComponent("Clases/Sin video.seer")
        try FileManager.default.createDirectory(at: sinVideo, withIntermediateDirectories: true)
        // El de la raíz también puede venir en `fuera` (se movió de vuelta) y con otra escritura de la ruta: una sola vez.
        let rOtraVez = URL(fileURLWithPath: raiz.path + "/./En la raíz.seer")
        let l = Grabaciones.listar(en: raiz, fuera: [f, borrado, sinVideo, rOtraVez, f, viejo])
        try igual(l.map(\.nombre), ["Afuera", "En la raíz", "Viejo"])
        try igual(l[0].carpeta.path, f.path)
        try igual(Grabaciones.listar(en: raiz, fuera: [f, viejo], maximo: 2).map(\.nombre), ["Afuera", "En la raíz"])
        // Uno de afuera que se está grabando no aparece, igual que en la raíz.
        let bloqueo = try Grabaciones.bloquear(f)
        try igual(Grabaciones.listar(en: raiz, fuera: [f]).map(\.nombre), ["En la raíz"])
        bloqueo.soltar()
    }

    prueba("lista: un disco desconectado no esconde los demás proyectos de afuera") {
        let base = temporal(); defer { try? FileManager.default.removeItem(at: base) }
        let raiz = base.appendingPathComponent("Seer")
        let f = base.appendingPathComponent("Clases/Afuera.seer")
        try paquete(f)
        let archivo = base.appendingPathComponent("proyectos-fuera.json")
        let anotados = ProyectosFuera(archivo: archivo)
        anotados.anotar(f, raices: [raiz])
        // Un bookmark que no se resuelve (como el de un disco desconectado) junto al que sí.
        var lista = try JSONDecoder().decode([Data].self, from: Data(contentsOf: archivo))
        lista.append(Data("no es un bookmark".utf8))
        try JSONEncoder().encode(lista).write(to: archivo)
        let fuera = ProyectosFuera(archivo: archivo)
        try esperar(fuera.paquetes() == nil, "la Papelera de fondos sigue sin mandar nada")
        try igual(fuera.alcanzables().map { $0.resolvingSymlinksInPath().path }, [f.resolvingSymlinksInPath().path])
        try igual(Grabaciones.listar(en: raiz, fuera: fuera.alcanzables()).map(\.nombre), ["Afuera"])
        // Sin archivo de anotaciones o con uno ilegible: ninguno, sin fallar.
        try igual(ProyectosFuera(archivo: base.appendingPathComponent("no-existe.json")).alcanzables(), [])
        try Data("{roto".utf8).write(to: archivo)
        try igual(ProyectosFuera(archivo: archivo).alcanzables(), [])
    }

    prueba("lista: un proyecto de afuera que está en la Papelera no aparece") {
        let base = temporal(); defer { try? FileManager.default.removeItem(at: base) }
        let raiz = base.appendingPathComponent("Seer")
        try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)
        // El bookmark sigue al paquete a la Papelera: la del usuario (.Trash) y la de cada disco (.Trashes/<uid>).
        let enTrash = base.appendingPathComponent(".Trash/Clase.seer")
        let enTrashes = base.appendingPathComponent("Disco/.Trashes/501/Otra.seer")
        let afuera = base.appendingPathComponent("Clases/Viva.seer")
        for p in [enTrash, enTrashes, afuera] { try paquete(p) }
        try igual(Grabaciones.listar(en: raiz, fuera: [enTrash, enTrashes, afuera]).map(\.nombre), ["Viva"])
        try esperar(estaEnLaPapelera(enTrash) && estaEnLaPapelera(enTrashes))
        try esperar(!estaEnLaPapelera(afuera))
        // La Papelera de la cuenta, sin crear nada en ella.
        let papelera = FileManager.default.urls(for: .trashDirectory, in: .userDomainMask)[0]
        try esperar(estaEnLaPapelera(papelera.appendingPathComponent("Grabación.seer")))
    }

    prueba("guardar: mientras se mueve, el paquete no se lista, no se exporta ni va a la Papelera") {
        let base = temporal(); defer { try? FileManager.default.removeItem(at: base) }
        let raiz = base.appendingPathComponent("Seer")
        let a = raiz.appendingPathComponent("A.seer")
        let b = raiz.appendingPathComponent("B.seer")
        try paquete(a); try paquete(b)
        // Se reconoce aunque la ruta se escriba distinto.
        let otraEscritura = URL(fileURLWithPath: raiz.path + "/./A.seer")
        try esperar(estaGuardandose(otraEscritura, entre: [a]))
        try esperar(!estaGuardandose(b, entre: [a]))
        let lista = Grabaciones.listar(en: raiz, fuera: [])
        try igual(sinLasQueSeGuardan(lista, guardandose: [otraEscritura]).map(\.nombre), ["B"])
        try igual(sinLasQueSeGuardan(lista, guardandose: []).count, 2)
        try igual(motivoSinPapelera(a, grabando: false, exportando: nil, guardandose: [a]), .guardandose)
        try igual(motivoSinPapelera(b, grabando: false, exportando: nil, guardandose: [a]), nil)
        try igual(motivoSinPapelera(b, grabando: false, exportando: b, guardandose: []), .exportandoEsta)
        try igual(motivoSinPapelera(b, grabando: true, exportando: nil, guardandose: []), .grabando)
        try igual(motivoSinExportar(a, grabando: false, exportando: false, guardandose: [a]), .guardandose)
        try igual(motivoSinExportar(b, grabando: false, exportando: false, guardandose: [a]), nil)
        try igual(motivoSinExportar(b, grabando: false, exportando: true, guardandose: []), .otraExportacion)
        try igual(texto(NoDisponible.guardandose), "Disponible cuando termine de guardarse")
        // La tarjeta de mientras tanto: sin acciones (no se puede cerrar ni exportar) y en tú.
        let c = contenido(.guardando(nombre: "Clase 1"), ahora: Date())
        try igual(c.titulo, "Guardando la grabación…")
        try igual(c.cuerpo, "Clase 1")
        try igual(c.acciones, [])
    }
}
