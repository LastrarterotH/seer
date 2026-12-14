import Foundation

// Guardado diferido y el estado de edición del editor (tarea 7).

/// Lista de escrituras que se llena desde la cola del guardado y se lee desde la prueba.
private final class Escrituras<V>: @unchecked Sendable {
    private let candado = NSLock()
    private var lista: [V] = []
    func agregar(_ v: V) { candado.lock(); lista.append(v); candado.unlock() }
    var todas: [V] { candado.lock(); defer { candado.unlock() }; return lista }
}

private func ped(_ i: Double, _ f: Double, cortado: Bool = false) -> Pedazo { Pedazo(inicio: i, fin: f, cortado: cortado) }

private func eventosDe(_ duracion: Double) -> Eventos {
    Eventos(anchoPixeles: 1, altoPixeles: 1, escala: 1, duracion: duracion, pantallaInicio: 0, muestras: [], clics: [])
}

private func proyectoDos() -> Proyecto {
    var p = Proyecto.inicial(eventos: eventosDe(10))
    p.contenido = [ped(0, 4), ped(4, 10)]
    return p
}

private func lista(_ p: Proyecto) -> [[Double]] { p.contenido.map { [$0.inicio, $0.fin] } }

/// Un estado de edición con un guardado que no escribe nada (las pruebas de deshacer no miran el disco).
private func estadoSinDisco(_ p: Proyecto = proyectoDos()) -> EstadoEdicion {
    EstadoEdicion(proyecto: p, guardado: GuardadoDiferido(espera: 60, cola: DispatchQueue(label: "prueba.guardado")) { _ in true })
}

private func temporal() -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("guardado-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}

func pruebasGuardado() {
    prueba("borrar un marcador se deshace y se rehace") {
        var e = eventosDe(10)
        e.marcadores = [Marcador(id: 1, t: 2), Marcador(id: 2, t: 6)]
        let est = estadoSinDisco(Proyecto.inicial(eventos: e))
        try igual(marcadoresVisibles(e, est.proyecto).map(\.id), [1, 2])
        est.cambiar { $0.marcadoresBorrados = ($0.marcadoresBorrados ?? []) + [1] }
        try igual(marcadoresVisibles(e, est.proyecto).map(\.id), [2])
        try esperar(est.deshacer())
        try igual(marcadoresVisibles(e, est.proyecto).map(\.id), [1, 2])
        try esperar(est.rehacer())
        try igual(marcadoresVisibles(e, est.proyecto).map(\.id), [2])
    }
    prueba("guardado diferido escribe solo el último") {
        let escritas = Escrituras<Int>()
        let g = GuardadoDiferido<Int>(espera: 0.2, cola: DispatchQueue(label: "prueba.guardado.1")) { escritas.agregar($0); return true }
        g.pedir(1)
        g.pedir(2)
        Thread.sleep(forTimeInterval: 0.1)
        try igual(escritas.todas, [])
        try esperar(g.pendiente)
        Thread.sleep(forTimeInterval: 0.3)
        try igual(escritas.todas, [2])
        try esperar(!g.pendiente)
    }

    prueba("guardar ahora no espera") {
        let escritas = Escrituras<Int>()
        let g = GuardadoDiferido<Int>(espera: 0.2, cola: DispatchQueue(label: "prueba.guardado.2")) { escritas.agregar($0); return true }
        g.pedir(3)
        g.ahora()
        try igual(escritas.todas, [3])
        try esperar(!g.pendiente)
        Thread.sleep(forTimeInterval: 0.4)
        try igual(escritas.todas, [3])
    }

    prueba("guardar ahora sin pendiente no escribe") {
        let escritas = Escrituras<Int>()
        let g = GuardadoDiferido<Int>(espera: 0.2, cola: DispatchQueue(label: "prueba.guardado.3")) { escritas.agregar($0); return true }
        g.ahora()
        try igual(escritas.todas, [])
        g.pedir(4)
        g.ahora()
        g.ahora()
        try igual(escritas.todas, [4])
    }

    prueba("guardado: si el escritor falla, lo pendiente se conserva y el siguiente intento lo escribe") {
        let escritas = Escrituras<Int>()
        let resultados = Escrituras<Bool>()
        let falla = Escrituras<Bool>()           // una lista con un valor: true mientras el disco "está lleno"
        falla.agregar(true)
        let g = GuardadoDiferido<Int>(espera: 60, cola: DispatchQueue(label: "prueba.guardado.5")) { v in
            if falla.todas.last == true { return false }
            escritas.agregar(v); return true
        }
        g.alResultado { resultados.agregar($0) }
        g.pedir(7)
        try esperar(!g.ahora())
        try igual(escritas.todas, [])
        try esperar(g.pendiente)                  // sigue pendiente: no se perdió
        falla.agregar(false)                      // vuelve el espacio
        try esperar(g.ahora())
        try igual(escritas.todas, [7])
        try esperar(!g.pendiente)
        try igual(resultados.todas, [false, true])
    }

    prueba("guardado: un valor más nuevo gana sobre el que falló") {
        let escritas = Escrituras<Int>()
        let falla = Escrituras<Bool>()
        falla.agregar(true)
        let g = GuardadoDiferido<Int>(espera: 60, cola: DispatchQueue(label: "prueba.guardado.6")) { v in
            if falla.todas.last == true { return false }
            escritas.agregar(v); return true
        }
        g.pedir(1)
        _ = g.ahora()                             // falla con 1
        g.pedir(2)                                // llega uno más nuevo
        falla.agregar(false)
        _ = g.ahora()
        try igual(escritas.todas, [2])
    }

    prueba("guardado: descartar olvida lo pendiente y lo programado") {
        let escritas = Escrituras<Int>()
        let g = GuardadoDiferido<Int>(espera: 0.1, cola: DispatchQueue(label: "prueba.guardado.7")) { escritas.agregar($0); return true }
        g.pedir(5)
        g.descartar()
        try esperar(!g.pendiente)
        Thread.sleep(forTimeInterval: 0.3)
        try igual(escritas.todas, [])
        try esperar(g.ahora())
        try igual(escritas.todas, [])
    }

    prueba("edición: descartar cierra el gesto y no escribe nada") {
        let escritas = Escrituras<Int>()
        let g = GuardadoDiferido<Proyecto>(espera: 0.1, cola: DispatchQueue(label: "prueba.guardado.8")) { _ in escritas.agregar(1); return true }
        let e = EstadoEdicion(proyecto: proyectoDos(), guardado: g)
        e.cambiar { $0.alternarCorte(0) }
        e.empezarGesto()
        e.enGesto { $0.moverLimite(0, a: 6, fps: 60) }
        e.descartar()
        try esperar(!e.hayGesto)
        e.cerrar()
        Thread.sleep(forTimeInterval: 0.3)
        try igual(escritas.todas, [])
    }

    prueba("crear directorio: no revive una carpeta que ya no existe") {
        let dir = temporal(); defer { try? FileManager.default.removeItem(at: dir) }
        let raiz = dir.appendingPathComponent("grabacion")
        let destino = raiz.appendingPathComponent("cache/miniaturas/108")
        // Sin la carpeta de la grabación (ya en la Papelera): nada se crea.
        let creoSinRaiz = try crearDirectorioSiExiste(destino, dentroDe: raiz)
        try esperar(!creoSinRaiz)
        try esperar(!FileManager.default.fileExists(atPath: raiz.path))
        // Con ella, se crea.
        try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)
        let creoConRaiz = try crearDirectorioSiExiste(destino, dentroDe: raiz)
        try esperar(creoConRaiz)
        try esperar(FileManager.default.fileExists(atPath: destino.path))
    }

    prueba("tolerancia del cuadro quieto: medio cuadro del proyecto") {
        try igual(toleranciaMedioCuadro(fps: 30), 1.0 / 60)
        try igual(toleranciaMedioCuadro(fps: 60), 1.0 / 120)
        try igual(toleranciaMedioCuadro(fps: 0), 0.5)
    }

    prueba("hoja de atajos: solo ? y Esc pasan") {
        try esperar(teclaPasaConHoja(.verAtajos))
        try esperar(teclaPasaConHoja(.soltar))
        for a: AccionTecla in [.dividir, .quitar, .velocidad(2), .moverElegido(1), .reproducir, .cuadros(1), .lupa(1)] {
            try esperar(!teclaPasaConHoja(a), "\(a)")
        }
    }

    prueba("edición: cerrar justo después de un cambio deja el cambio en disco") {
        let dir = temporal(); defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("proyecto.json")
        let eventos = eventosDe(10)
        func nuevoEstado() throws -> EstadoEdicion {
            try proyectoDos().guardar(url)
            let g = GuardadoDiferido<Proyecto>(espera: 0.5, cola: DispatchQueue(label: "prueba.guardado.4")) { (try? $0.guardar(url)) != nil }
            return EstadoEdicion(proyecto: try Proyecto.cargar(url, eventos: eventos), guardado: g)
        }
        // Un cambio y cerrar al instante.
        let e = try nuevoEstado()
        e.cambiar { $0.alternarCorte(0) }
        e.cerrar()
        let leido = try Proyecto.cargar(url, eventos: eventos)
        try igual(leido.contenido.first?.cortado, true)
        // Un gesto abierto: cerrar lo termina y lo guarda.
        let f = try nuevoEstado()
        f.empezarGesto()
        f.enGesto { $0.moverLimite(0, a: 6, fps: 60) }
        f.cerrar()
        try igual(lista(try Proyecto.cargar(url, eventos: eventos)), [[0, 6], [6, 10]])
        try esperar(f.puedeDeshacer)
    }

    prueba("edición: un gesto es un solo paso") {
        let e = estadoSinDisco()
        e.empezarGesto()
        e.enGesto { $0.moverLimite(0, a: 5, fps: 60) }
        e.enGesto { $0.moverLimite(0, a: 6, fps: 60) }
        e.enGesto { $0.moverLimite(0, a: 7, fps: 60) }
        e.terminarGesto()
        try igual(lista(e.proyecto), [[0, 7], [7, 10]])
        try esperar(e.deshacer())
        try igual(lista(e.proyecto), [[0, 4], [4, 10]])
        try esperar(!e.puedeDeshacer)
        try esperar(e.puedeRehacer)
        // Un gesto que vuelve a donde empezó no deja paso.
        let f = estadoSinDisco()
        f.empezarGesto()
        f.enGesto { $0.moverLimite(0, a: 5, fps: 60) }
        f.enGesto { $0.moverLimite(0, a: 4, fps: 60) }
        f.terminarGesto()
        try esperar(!f.puedeDeshacer)
        try esperar(!f.deshacer())
        // Un cambio sin efecto tampoco.
        f.cambiar { _ in }
        try esperar(!f.puedeDeshacer)
    }

    prueba("fijarUltimoVideo no se deshace, sobrevive a deshacer y rehacer y borra la huella de la 1.1") {
        // Un proyecto que exportó la 1.1: trae la huella de su video (tamaño, fecha y paquete).
        var p = proyectoDos()
        p.ultimoVideo = "/viejo.mp4"; p.ultimoVideoBytes = 7; p.ultimoVideoFecha = 5; p.ultimoVideoPaquete = "vol:1"
        let e = estadoSinDisco(p)
        e.cambiar { $0.alternarCorte(0) }
        e.fijarUltimoVideo("/v.mp4")
        func sinHuella() throws {
            try igual(e.proyecto.ultimoVideo, "/v.mp4")
            try igual(e.proyecto.ultimoVideoBytes, nil)
            try igual(e.proyecto.ultimoVideoFecha, nil)
            try igual(e.proyecto.ultimoVideoPaquete, nil)
        }
        try sinHuella()
        try esperar(e.deshacer(), "debía deshacer el corte")
        try sinHuella()
        try esperar(e.rehacer(), "debía rehacer el corte")
        try sinHuella()
    }

    prueba("edición: hay gesto entre empezar y terminar; cambiar, deshacer, rehacer y cerrar lo terminan") {
        let e = estadoSinDisco()
        try esperar(!e.hayGesto, "sin gesto al empezar")
        e.empezarGesto()
        try esperar(e.hayGesto, "empezarGesto abre")
        e.enGesto { $0.moverLimite(0, a: 5, fps: 60) }
        try esperar(e.hayGesto, "enGesto no cierra")
        e.fijarSalida(Salida(ancho: 2560, alto: 1440, fps: 30, codec: .hevc))
        try esperar(e.hayGesto, "fijarSalida no cierra")
        e.terminarGesto()
        try esperar(!e.hayGesto, "terminarGesto cierra")
        e.empezarGesto(); e.cambiar { $0.alternarCorte(0) }
        try esperar(!e.hayGesto, "cambiar cierra")
        e.empezarGesto(); _ = e.deshacer()
        try esperar(!e.hayGesto, "deshacer cierra")
        e.empezarGesto(); _ = e.rehacer()
        try esperar(!e.hayGesto, "rehacer cierra")
        e.empezarGesto(); e.cerrar()
        try esperar(!e.hayGesto, "cerrar cierra")
    }

    prueba("edición: cancelarGesto vuelve a lo de antes, sin paso, sin guardar y conserva la salida") {
        let e = estadoSinDisco()
        let antes = e.proyecto
        e.empezarGesto()
        e.enGesto { $0.moverLimite(0, a: 5, fps: 60) }
        e.enGesto { $0.moverLimite(0, a: 6, fps: 60) }
        let salida = Salida(ancho: 2560, alto: 1440, fps: 30, codec: .hevc)
        e.fijarSalida(salida)
        e.cancelarGesto()
        try esperar(!e.hayGesto, "cancelarGesto cierra")
        try igual(lista(e.proyecto), lista(antes))
        try igual(e.proyecto.salida, salida)
        try esperar(!e.puedeDeshacer, "no deja paso")
        e.cancelarGesto()                                   // sin gesto abierto no hace nada
        try igual(lista(e.proyecto), lista(antes))
        e.cambiar { $0.alternarCorte(0) }                   // y el siguiente cambio es un paso normal
        try esperar(e.puedeDeshacer)
    }

    prueba("edición: la salida no entra en deshacer") {
        let e = estadoSinDisco()
        let s = Salida(ancho: 2560, alto: 1440, fps: 30, codec: .hevc)
        e.cambiar { $0.alternarCorte(0) }
        e.fijarSalida(s)
        try esperar(e.deshacer())
        try igual(e.proyecto.contenido.first?.cortado, false)
        try igual(e.proyecto.salida, s)
        try esperar(e.rehacer())
        try igual(e.proyecto.contenido.first?.cortado, true)
        try igual(e.proyecto.salida, s)
        try esperar(!e.rehacer())
        let f = estadoSinDisco()
        f.fijarSalida(s)
        try esperar(!f.puedeDeshacer)
        try igual(f.proyecto.salida, s)
    }

    prueba("emparejar: lo medido no entra en deshacer") {
        let g = GananciaVoz(inicio: 0, fin: 4, ganancia: 2.5)
        let e = estadoSinDisco()
        e.cambiar { $0.audio.emparejarVolumen = true }
        e.fijarGananciasVoz([g])
        try esperar(e.deshacer())
        try igual(e.proyecto.audio.emparejarVolumen, false)
        try igual(e.proyecto.audio.gananciasVoz, [g])
        try esperar(e.rehacer())
        try igual(e.proyecto.audio.emparejarVolumen, true)
        try igual(e.proyecto.audio.gananciasVoz, [g])
        let f = estadoSinDisco()
        f.fijarGananciasVoz([g])
        try esperar(!f.puedeDeshacer)
        try igual(f.proyecto.audio.gananciasVoz, [g])
        // Con un gesto abierto, la medición llega a su copia: cancelarlo no la pierde.
        let h = estadoSinDisco()
        h.empezarGesto()
        h.enGesto { $0.audio.emparejarVolumen = true }
        h.fijarGananciasVoz([g])
        h.cancelarGesto()
        try igual(h.proyecto.audio.emparejarVolumen, false)
        try igual(h.proyecto.audio.gananciasVoz, [g])
    }

    prueba("receta: proyecto viejo abre, se edita y se guarda sin música") {
        let dir = temporal(); defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("proyecto.json")
        let eventos = eventosDe(10)
        try proyectoDos().guardar(url)
        let g = GuardadoDiferido<Proyecto>(espera: 0.5, cola: DispatchQueue(label: "prueba.guardado.receta")) { (try? $0.guardar(url)) != nil }
        let abierto = try Proyecto.cargar(url, eventos: eventos)
        try igual(abierto.audio.musica, nil)
        let e = EstadoEdicion(proyecto: abierto, guardado: g)
        e.cambiar { $0.audio.voz = [TramoAudio(inicio: 1, fin: 3, volumen: 0.5)] }
        e.cerrar()
        let texto = String(decoding: try Data(contentsOf: url), as: UTF8.self)
        try esperar(!texto.contains("\"musica\""), "el JSON guardado no debe traer musica")
        let leido = try Proyecto.cargar(url, eventos: eventos)
        try igual(leido.audio.voz, [TramoAudio(inicio: 1, fin: 3, volumen: 0.5)])
        try igual(leido.audio.musica, nil)
    }

    prueba("receta: ida y vuelta") {
        let dir = temporal(); defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("proyecto.json")
        var p = proyectoDos()
        var m = MusicaProyecto(estilo: "ambient", version: 1, semilla: 4_000_000_000)
        m.encendida = true
        m.volumen = 1.5
        p.audio.musica = m
        try p.guardar(url)
        let leido = try Proyecto.cargar(url, eventos: eventosDe(10))
        try igual(leido.audio.musica, m)
        try igual(leido.audio.musica?.semilla, 4_000_000_000)
    }

    prueba("receta: estilo desconocido se conserva") {
        let dir = temporal(); defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("proyecto.json")
        var p = proyectoDos()
        p.audio.musica = MusicaProyecto(estilo: "jazz", version: 7, semilla: 123)
        try p.guardar(url)
        let leido = try Proyecto.cargar(url, eventos: eventosDe(10))
        try leido.guardar(url)
        func musicaDe(_ u: URL) throws -> NSDictionary {
            let raiz = try JSONSerialization.jsonObject(with: Data(contentsOf: u)) as? NSDictionary
            let audio = raiz?["audio"] as? NSDictionary
            guard let m = audio?["musica"] as? NSDictionary else { throw Falla(description: "sin musica") }
            return m
        }
        let m = try musicaDe(url)
        try igual(m["estilo"] as? String, "jazz")
        try igual(m["version"] as? Int, 7)
        try igual(m["semilla"] as? Int, 123)
        try igual(m["encendida"] as? Bool, false)
        try igual(m["volumen"] as? Double, 1.0)
        try igual(leido.audio.musica, p.audio.musica)
    }

    prueba("receta: campos que faltan") {
        func leer(_ json: String) throws -> MusicaProyecto {
            struct Envoltorio: Decodable { var musica: MusicaProyecto }
            return try JSONDecoder().decode(Envoltorio.self, from: Data(json.utf8)).musica
        }
        let a = try leer(#"{"musica": {"estilo": "lofi"}}"#)
        try igual(a.encendida, false)
        try igual(a.estilo, "lofi")
        try igual(a.version, 1)
        try igual(a.semilla, 0)
        try igual(a.volumen, 1.0)
        let b = try leer(#"{"musica": {"estilo": "lofi", "encendida": true, "version": 3, "semilla": "x", "volumen": 0.5}}"#)
        try igual(b.semilla, 0)
        try igual(b.encendida, true)
        try igual(b.version, 3)
        try igual(b.volumen, 0.5)
        let c = try leer(#"{"musica": {}}"#)
        try igual(c.estilo, "")
    }

    prueba("estado de edición: la versión de la música no es un paso") {
        let g = estadoSinDisco()
        g.fijarVersionMusica(2)             // sin receta, nada
        try igual(g.proyecto.audio.musica, nil)
        var p = proyectoDos()
        p.audio.musica = MusicaProyecto(estilo: "lofi", version: 1, semilla: 9)
        let e = estadoSinDisco(p)
        e.cambiar { $0.audio.emparejarVolumen = true }
        let pasos = e.puedeDeshacer
        e.fijarVersionMusica(2)
        try igual(e.proyecto.audio.musica?.version, 2)
        try igual(e.puedeDeshacer, pasos)
        // Con un gesto abierto, la versión llega a su copia: cancelarlo no la pierde.
        let f = estadoSinDisco(p)
        f.empezarGesto()
        f.enGesto { $0.audio.emparejarVolumen = true }
        f.fijarVersionMusica(2)
        f.cancelarGesto()
        try igual(f.proyecto.audio.musica?.version, 2)
        try igual(f.proyecto.audio.emparejarVolumen, false)
        try esperar(!f.puedeDeshacer)
        // Pide guardar: con el guardado en disco, cerrar deja la versión escrita.
        let dir = temporal(); defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("proyecto.json")
        try p.guardar(url)
        let gd = GuardadoDiferido<Proyecto>(espera: 0.5, cola: DispatchQueue(label: "prueba.guardado.version")) { (try? $0.guardar(url)) != nil }
        let h = EstadoEdicion(proyecto: p, guardado: gd)
        h.fijarVersionMusica(2)
        h.cerrar()
        try igual(try Proyecto.cargar(url, eventos: eventosDe(10)).audio.musica?.version, 2)
    }

    prueba("estado de edición: deshacer conserva la versión de la música") {
        var p = proyectoDos()
        p.audio.musica = MusicaProyecto(estilo: "lofi", version: 1, semilla: 9)
        let e = estadoSinDisco(p)
        e.cambiar { $0.audio.voz = [TramoAudio(inicio: 1, fin: 3, volumen: 0.5)] }
        e.fijarVersionMusica(2)
        try esperar(e.deshacer())
        try igual(e.proyecto.audio.voz, [])
        try igual(e.proyecto.audio.musica?.version, 2)
        try igual(e.proyecto.audio.musica?.estilo, "lofi")
        try esperar(e.rehacer())
        try igual(e.proyecto.audio.voz, [TramoAudio(inicio: 1, fin: 3, volumen: 0.5)])
        try igual(e.proyecto.audio.musica?.version, 2)
    }

    prueba("estado de edición: con otro estilo, deshacer trae su versión") {
        var p = proyectoDos()
        p.audio.musica = MusicaProyecto(estilo: "lofi", version: 1, semilla: 9)
        let e = estadoSinDisco(p)
        e.cambiar { $0.audio.musica = MusicaProyecto(estilo: "ambient", version: 1, semilla: 5) }
        e.fijarVersionMusica(2)
        try esperar(e.deshacer())
        try igual(e.proyecto.audio.musica, MusicaProyecto(estilo: "lofi", version: 1, semilla: 9))
    }

    prueba("estado de edición: rutas de imagen con deshacer y rehacer") {
        let e = estadoSinDisco()
        try igual(e.rutasDeImagen, [])
        e.cambiar { $0.estilo.fondo = .imagen(ruta: "/f/a.png") }
        e.cambiar { $0.estilo.fondo = .imagen(ruta: "/f/b.png") }
        try igual(e.rutasDeImagen, ["/f/a.png", "/f/b.png"])
        try esperar(e.deshacer())
        try igual(e.rutasDeImagen, ["/f/a.png", "/f/b.png"])   // la de rehacer sigue contando
        let f = estadoSinDisco()
        f.cambiar { $0.estilo.fondo = .color(RGBA(r: 0, g: 0, b: 0, a: 1)) }
        try igual(f.rutasDeImagen, [])
        // Un gesto abierto cuenta con el proyecto de antes.
        let g = estadoSinDisco()
        g.cambiar { $0.estilo.fondo = .imagen(ruta: "/f/a.png") }
        g.empezarGesto()
        g.enGesto { $0.estilo.fondo = .imagen(ruta: "/f/c.png") }
        try igual(g.rutasDeImagen, ["/f/a.png", "/f/c.png"])
    }

    prueba("selección tras deshacer") {
        let tres = [ped(0, 2), ped(2, 4), ped(4, 10)]
        try igual(seleccionTrasCambio(3, contenido: tres), nil)
        try igual(seleccionTrasCambio(1, contenido: tres), 1)
        try igual(seleccionTrasCambio(nil, contenido: tres), nil)
        try igual(seleccionTrasCambio(-1, contenido: tres), nil)
    }
}
