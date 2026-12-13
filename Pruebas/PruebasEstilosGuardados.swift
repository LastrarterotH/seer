import Foundation
import CoreImage

// Estilos guardados, archivos de soporte que no se pierden y aplicar un estilo (tarea 7 del plan 4B).

private func carpetaTemporalEstilos() throws -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("estilos-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}

private let rojoEstilos = RGBA(r: 1, g: 0, b: 0, a: 1)

private func archivosSinLeer(_ carpeta: URL, _ prefijo: String = "estilos") throws -> [URL] {
    try FileManager.default.contentsOfDirectory(at: carpeta, includingPropertiesForKeys: nil)
        .filter { $0.lastPathComponent.hasPrefix("\(prefijo)-sin-leer-") }
}

private func estadoSinDisco(_ p: Proyecto) -> EstadoEdicion {
    EstadoEdicion(proyecto: p, guardado: GuardadoDiferido(espera: 60, cola: DispatchQueue(label: "prueba.estilos")) { _ in true })
}

func pruebasEstilosGuardados() {
    prueba("estilos: al empezar") {
        let dir = try carpetaTemporalEstilos(); defer { try? FileManager.default.removeItem(at: dir) }
        let e = EstilosGuardados(carpeta: dir)
        try igual(e.estilos.count, 1)
        try igual(e.estilos[0].nombre, "Predeterminado")
        try igual(e.estilos[0].id, "predeterminado")
        try igual(e.estilos[0].estilo, Estilo.porDefecto)
        try igual(e.paraNuevas, "predeterminado")
        try esperar(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("estilos.json").path))
    }

    prueba("estilos: guardar y volver a leer") {
        let dir = try carpetaTemporalEstilos(); defer { try? FileManager.default.removeItem(at: dir) }
        let e = EstilosGuardados(carpeta: dir)
        var estilo = Estilo.porDefecto
        estilo.fondo = .galeria(id: "ondas:oceano")
        let g = try e.guardar(estilo, nombre: "  LinkedIn  ")
        try igual(e.estilos.count, 2)
        try igual(e.estilos.last, g)
        try igual(g.nombre, "LinkedIn")
        try igual(g.id, g.id.lowercased())
        let otra = EstilosGuardados(carpeta: dir)
        try igual(otra.estilos, e.estilos)
        try igual(otra.paraNuevas, "predeterminado")
        let texto = String(decoding: try Data(contentsOf: dir.appendingPathComponent("estilos.json")), as: UTF8.self)
        try esperar(texto.contains("\"formato\" : 1"), texto)
        try esperar(texto.contains("\"paraNuevas\""))
        try esperar(texto.contains("\"estilos\""))
        try igual(try archivosSinLeer(dir).count, 0)
    }

    prueba("estilos: no guarda el zoom automático ni el espejo") {
        let dir = try carpetaTemporalEstilos(); defer { try? FileManager.default.removeItem(at: dir) }
        let e = EstilosGuardados(carpeta: dir)
        var estilo = Estilo.porDefecto
        estilo.zoomAutomatico = false
        estilo.camara.espejo = false
        let g = try e.guardar(estilo, nombre: "Sin viajes")
        try igual(g.estilo.zoomAutomatico, Estilo.porDefecto.zoomAutomatico)
        try igual(g.estilo.camara.espejo, Estilo.porDefecto.camara.espejo)
        try igual(EstilosGuardados(carpeta: dir).estilos.last?.estilo.camara.espejo, Estilo.porDefecto.camara.espejo)
    }

    prueba("estilos: nombres") {
        let dir = try carpetaTemporalEstilos(); defer { try? FileManager.default.removeItem(at: dir) }
        let e = EstilosGuardados(carpeta: dir)
        let vacio = try e.guardar(.porDefecto, nombre: "")
        try igual(vacio.nombre, "Mi estilo")
        try e.renombrar(vacio.id, a: "   ")
        try igual(e.estilos.last?.nombre, "Mi estilo")
        let largo = try e.guardar(.porDefecto, nombre: String(repeating: "a", count: 60))
        try igual(largo.nombre.count, 40)
        let a = try e.guardar(.porDefecto, nombre: "Igual")
        let b = try e.guardar(.porDefecto, nombre: "Igual")
        try igual(a.nombre, b.nombre)
        try esperar(a.id != b.id)
        try e.renombrar(a.id, a: " Otro ")
        try igual(e.estilos.first { $0.id == a.id }?.nombre, "Otro")
    }

    prueba("estilos: el marcado no se borra") {
        let dir = try carpetaTemporalEstilos(); defer { try? FileManager.default.removeItem(at: dir) }
        let e = EstilosGuardados(carpeta: dir)
        do { try e.borrar("predeterminado"); throw Falla(description: "no falló") }
        catch ErrorEstilos.esElDeLasNuevas {}
        let otro = try e.guardar(.porDefecto, nombre: "Otro")
        try e.usarEnNuevas(otro.id)
        try igual(e.paraNuevas, otro.id)
        try igual(EstilosGuardados(carpeta: dir).paraNuevas, otro.id)
        try e.borrar("predeterminado")
        try igual(e.estilos.map(\.id), [otro.id])
        do { try e.borrar("no-existe"); throw Falla(description: "no falló") }
        catch ErrorEstilos.noExiste {}
        do { try e.usarEnNuevas("no-existe"); throw Falla(description: "no falló") }
        catch ErrorEstilos.noExiste {}
    }

    prueba("estilos: el de las grabaciones nuevas") {
        let dir = try carpetaTemporalEstilos(); defer { try? FileManager.default.removeItem(at: dir) }
        let e = EstilosGuardados(carpeta: dir)
        var estilo = Estilo.porDefecto
        estilo.fondo = .color(rojoEstilos)
        estilo.cursor.nombre = "aula"
        estilo.camara.forma = .cuadrado
        let g = try e.guardar(estilo, nombre: "Aula")
        try e.usarEnNuevas(g.id)
        let nuevo = e.estiloParaGrabacionNueva(espejo: false)
        try igual(nuevo.fondo, .color(rojoEstilos))
        try igual(nuevo.cursor.nombre, "aula")
        try igual(nuevo.camara.forma, .cuadrado)
        try igual(nuevo.camara.espejo, false)
        try igual(nuevo.zoomAutomatico, Estilo.porDefecto.zoomAutomatico)
        try igual(e.estiloParaGrabacionNueva(espejo: true).camara.espejo, true)
    }

    prueba("aplicar estilo: un paso y solo el aspecto") {
        let dir = try carpetaTemporalEstilos(); defer { try? FileManager.default.removeItem(at: dir) }
        let eventos = Eventos(anchoPixeles: 1, altoPixeles: 1, escala: 1, duracion: 10, pantallaInicio: 0, muestras: [], clics: [])
        var p = Proyecto.inicial(eventos: eventos)
        p.contenido = [Pedazo(inicio: 0, fin: 4, cortado: true), Pedazo(inicio: 4, fin: 10)]
        p.zooms = [BloqueZoom(inicio: 1, fin: 2, nivel: 2, modo: .sigueMouse)]
        p.audio.voz = [TramoAudio(inicio: 0, fin: 3, volumen: 0.5)]
        p.camara = [BloqueCamara(inicio: 0, fin: 5, posicion: .oculta)]
        p.zoomAutomatico = false
        p.estilo.zoomAutomatico = false
        p.estilo.camara.espejo = false
        let guardados = EstilosGuardados(carpeta: dir)
        var otro = Estilo.porDefecto
        otro.fondo = .color(rojoEstilos)
        otro.cursor.nombre = "aula"
        otro.camara.forma = .cuadrado
        let g = try guardados.guardar(otro, nombre: "Aula")
        let estado = estadoSinDisco(p)
        estado.cambiar { $0.estilo = $0.estilo.conAspecto(de: g.estilo) }
        let q = estado.proyecto
        try igual(q.contenido, p.contenido)
        try igual(q.zooms, p.zooms)
        try igual(q.audio, p.audio)
        try igual(q.camara, p.camara)
        try igual(q.zoomAutomatico, false)
        try igual(q.estilo.zoomAutomatico, false)
        try igual(q.estilo.camara.espejo, false)
        try igual(q.estilo.fondo, .color(rojoEstilos))
        try igual(q.estilo.cursor.nombre, "aula")
        try igual(q.estilo.camara.forma, .cuadrado)
        try esperar(estado.deshacer())
        try igual(estado.proyecto, p)
        try esperar(!estado.deshacer())
    }

    prueba("aplicar estilo: con un fondo que falta, el motor no falla") {
        let dir = try carpetaTemporalEstilos(); defer { try? FileManager.default.removeItem(at: dir) }
        let guardados = EstilosGuardados(carpeta: dir)
        var roto = Estilo.porDefecto
        roto.fondo = .imagen(ruta: "/no/existe.png")
        roto.cursor.nombre = "nada"
        let g = try guardados.guardar(roto, nombre: "Roto")
        var estilo = Estilo.porDefecto
        estilo = estilo.conAspecto(de: g.estilo)
        let p = Proyecto(estilo: estilo, zooms: [], camara: [], salida: Salida(ancho: 384, alto: 216, fps: 60, codec: .h264))
        let e = Eventos(anchoPixeles: 1600, altoPixeles: 1000, escala: 1, duracion: 20, pantallaInicio: 0,
                        camaraInicio: nil, muestras: [], clics: [])
        let m = try Motor(proyecto: p, eventos: e, carpeta: dir)
        let pantalla = CIImage(color: CIColor(red: 0, green: 0, blue: 1)).cropped(to: CGRect(x: 0, y: 0, width: 1600, height: 1000))
        let esperado = colorEn(FondoMotor.imagen(Estilo.porDefecto.fondo, desenfoque: 0, lienzo: CGSize(width: 384, height: 216), carpeta: dir), x: 2, y: 2)
        try cercaColor(colorEn(m.cuadro(en: 1, pantalla: pantalla, camara: nil), x: 2, y: 2), esperado, 0.03)
    }

    prueba("estilos: en uso") {
        let dir = try carpetaTemporalEstilos(); defer { try? FileManager.default.removeItem(at: dir) }
        let e = EstilosGuardados(carpeta: dir)
        try igual(e.enUso(.porDefecto), ["predeterminado"])
        var grande = Estilo.porDefecto
        grande.cursor.tamano = 3
        try igual(e.enUso(grande), [])
        var otro = Estilo.porDefecto
        otro.zoomAutomatico = false
        otro.camara.espejo = false
        try igual(e.enUso(otro), ["predeterminado"])
        var aula = Estilo.porDefecto
        aula.cursor.nombre = "aula"
        aula.cursor.variante = "lapiz"
        let g = try e.guardar(aula, nombre: "Aula")
        var sinVariante = aula
        sinVariante.cursor.variante = ""
        try igual(e.enUso(sinVariante), [g.id])
        try esperar(sinVariante.mismoAspecto(que: aula))
        var tiza = aula
        tiza.cursor.variante = "tiza"
        try esperar(!tiza.mismoAspecto(que: aula))
    }

    prueba("estilos: lo que se entiende se conserva") {
        let dir = try carpetaTemporalEstilos(); defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("estilos.json")
        let texto = """
        {"formato": 1, "paraNuevas": "nada", "estilos": [
          {"nombre": "Uno", "estilo": {"margen": 0.2}},
          {"id": "dos", "estilo": {}},
          {"id": "tres", "nombre": "Tres", "estilo": {"margen": 0.12}},
          42
        ]}
        """
        let original = Data(texto.utf8)
        try original.write(to: url)
        let e = EstilosGuardados(carpeta: dir)
        try igual(e.estilos.count, 3)
        try igual(e.estilos[0].nombre, "Uno")
        try igual(e.estilos[1].nombre, "Sin nombre")
        try igual(e.estilos[2].estilo.margen, 0.12)
        var resto = e.estilos[2].estilo
        resto.margen = Estilo.porDefecto.margen
        try igual(resto, Estilo.porDefecto)
        try igual(Set(e.estilos.map(\.id)).count, 3)
        try esperar(!e.estilos[0].id.isEmpty)
        try igual(e.paraNuevas, e.estilos[0].id)
        try igual(try archivosSinLeer(dir).count, 0)   // leer no escribe nada
        try e.renombrar(e.estilos[1].id, a: "Dos")
        let copias = try archivosSinLeer(dir)
        try igual(copias.count, 1)
        try igual(try Data(contentsOf: copias[0]), original)
        try igual(EstilosGuardados(carpeta: dir).estilos.map(\.nombre), ["Uno", "Dos", "Tres"])
    }

    prueba("estilos: archivo ilegible se aparta") {
        let dir = try carpetaTemporalEstilos(); defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("estilos.json")
        let original = Data("{no es json".utf8)
        try original.write(to: url)
        let e = EstilosGuardados(carpeta: dir)
        try igual(e.estilos.map(\.nombre), ["Predeterminado"])
        try e.guardar(.porDefecto, nombre: "Nuevo")
        let copias = try archivosSinLeer(dir)
        try igual(copias.count, 1)
        try igual(try Data(contentsOf: copias[0]), original)
        try igual(EstilosGuardados(carpeta: dir).estilos.map(\.nombre), ["Predeterminado", "Nuevo"])
        try e.guardar(.porDefecto, nombre: "Otro")
        try igual(try archivosSinLeer(dir).count, 1)
    }

    prueba("estilos: formato más nuevo") {
        let dir = try carpetaTemporalEstilos(); defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("estilos.json")
        let original = Data("""
        {"formato": 2, "paraNuevas": "predeterminado", "estilos": [{"id": "predeterminado", "nombre": "Predeterminado", "estilo": {}}]}
        """.utf8)
        try original.write(to: url)
        let e = EstilosGuardados(carpeta: dir)
        try igual(e.estilos.map(\.id), ["predeterminado"])
        try e.renombrar("predeterminado", a: "Base")
        let copias = try archivosSinLeer(dir)
        try igual(copias.count, 1)
        try igual(try Data(contentsOf: copias[0]), original)
    }

    prueba("archivo de soporte: apartar sin pisar") {
        let dir = try carpetaTemporalEstilos(); defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("algo.json")
        try Data("viejo".utf8).write(to: url)
        let ahora = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 9, minute: 0, second: 0))!
        var apartar = true
        try ArchivoSoporte.escribir(Data("uno".utf8), en: url, apartarAntes: &apartar, ahora: ahora)
        apartar = true
        try ArchivoSoporte.escribir(Data("dos".utf8), en: url, apartarAntes: &apartar, ahora: ahora)
        let nombres = try archivosSinLeer(dir, "algo").map(\.lastPathComponent).sorted()
        try igual(nombres, ["algo-sin-leer-20261211-090000-2.json", "algo-sin-leer-20261211-090000.json"])
        try igual(try Data(contentsOf: dir.appendingPathComponent("algo-sin-leer-20261211-090000.json")), Data("viejo".utf8))
        try igual(try Data(contentsOf: dir.appendingPathComponent("algo-sin-leer-20261211-090000-2.json")), Data("uno".utf8))
        try igual(try Data(contentsOf: url), Data("dos".utf8))
    }

    prueba("estilos: un archivo que no se puede abrir no se pisa") {
        if corriendoComoAdministrador() { print("omitida: corriendo como administrador"); return }
        let dir = try carpetaTemporalEstilos()
        let url = dir.appendingPathComponent("estilos.json")
        let original = Data("{\"formato\": 1, \"estilos\": []}".utf8)
        try original.write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
            try? FileManager.default.removeItem(at: dir)
        }
        let e = EstilosGuardados(carpeta: dir)
        try igual(e.estilos.map(\.nombre), ["Predeterminado"])
        var lanzo = false
        do { try e.guardar(.porDefecto, nombre: "Nuevo") } catch { lanzo = true }
        try esperar(lanzo, "guardar debía lanzar")
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
        try igual(try Data(contentsOf: url), original)
        try igual(try archivosSinLeer(dir).count, 0)
        // La copia quedó pendiente: la siguiente escritura aparta el original, una sola vez.
        try e.guardar(.porDefecto, nombre: "Otro")
        let copias = try archivosSinLeer(dir)
        try igual(copias.count, 1)
        try igual(try Data(contentsOf: copias[0]), original)
        try e.guardar(.porDefecto, nombre: "Otro más")
        try igual(try archivosSinLeer(dir).count, 1)
    }

    prueba("estilos: renombrar sin cambio no escribe") {
        let dir = try carpetaTemporalEstilos(); defer { try? FileManager.default.removeItem(at: dir) }
        let e = EstilosGuardados(carpeta: dir)
        try e.renombrar("predeterminado", a: "   ")
        try e.renombrar("predeterminado", a: "Predeterminado")
        try esperar(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("estilos.json").path))
    }

    prueba("estilos: formato que no es el entero 1 se aparta") {
        for formato in ["\"2\"", "2.5", "0"] {
            let dir = try carpetaTemporalEstilos(); defer { try? FileManager.default.removeItem(at: dir) }
            try Data("""
            {"formato": \(formato), "paraNuevas": "predeterminado", "estilos": [{"id": "predeterminado", "nombre": "Predeterminado", "estilo": {}}]}
            """.utf8).write(to: dir.appendingPathComponent("estilos.json"))
            let e = EstilosGuardados(carpeta: dir)
            try e.renombrar("predeterminado", a: "Otro")
            try igual(try archivosSinLeer(dir).count, 1, linea: #line)
        }
        let dir = try carpetaTemporalEstilos(); defer { try? FileManager.default.removeItem(at: dir) }
        try Data("""
        {"formato": 1, "paraNuevas": "predeterminado", "estilos": [{"id": "predeterminado", "nombre": "Predeterminado", "estilo": {}}]}
        """.utf8).write(to: dir.appendingPathComponent("estilos.json"))
        try EstilosGuardados(carpeta: dir).renombrar("predeterminado", a: "Otro")
        try igual(try archivosSinLeer(dir).count, 0)
    }

    prueba("estilos: archivo de 0 bytes") {
        let dir = try carpetaTemporalEstilos(); defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("estilos.json")
        try Data().write(to: url)
        let e = EstilosGuardados(carpeta: dir)
        try igual(e.estilos.map(\.nombre), ["Predeterminado"])
        try e.guardar(.porDefecto, nombre: "Nuevo")
        let copias = try archivosSinLeer(dir)
        try igual(copias.count, 1)
        try igual(try Data(contentsOf: copias[0]).count, 0)
    }

    prueba("estilos: un JSON que es una lista") {
        let dir = try carpetaTemporalEstilos(); defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("estilos.json")
        let original = Data("[1, 2, 3]".utf8)
        try original.write(to: url)
        let e = EstilosGuardados(carpeta: dir)
        try igual(e.estilos.map(\.nombre), ["Predeterminado"])
        try e.guardar(.porDefecto, nombre: "Nuevo")
        let copias = try archivosSinLeer(dir)
        try igual(copias.count, 1)
        try igual(try Data(contentsOf: copias[0]), original)
    }

    prueba("archivo de soporte: una escritura que falla aparta una sola vez") {
        let dir = try carpetaTemporalEstilos(); defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("algo.json")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var apartar = true
        for _ in 0..<2 {
            var lanzo = false
            do { try ArchivoSoporte.escribir(Data("x".utf8), en: url, apartarAntes: &apartar) } catch { lanzo = true }
            try esperar(lanzo, "escribir debía lanzar")
        }
        try igual(apartar, false)
        try igual(try archivosSinLeer(dir, "algo").count, 1)
    }

    prueba("estilos: una escritura que falla no pierde lo de memoria") {
        let dir = try carpetaTemporalEstilos(); defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("estilos.json")
        try Data("{no es json".utf8).write(to: url)
        let e = EstilosGuardados(carpeta: dir)
        // Con el archivo reemplazado por una carpeta, la escritura falla.
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        for _ in 0..<2 {
            var lanzo = false
            do { try e.guardar(.porDefecto, nombre: "Nuevo") } catch { lanzo = true }
            try esperar(lanzo, "guardar debía lanzar")
        }
        try esperar(e.estilos.contains { $0.nombre == "Nuevo" })
        try igual(try archivosSinLeer(dir).count, 1)
    }

    prueba("estilos: mover y volver a leer") {
        let dir = try carpetaTemporalEstilos(); defer { try? FileManager.default.removeItem(at: dir) }
        let e = EstilosGuardados(carpeta: dir)
        let a = try e.guardar(.porDefecto, nombre: "A")
        let b = try e.guardar(.porDefecto, nombre: "B")
        try e.usarEnNuevas(a.id)
        try e.mover(b.id, a: 0)
        try igual(e.estilos.map(\.id), [b.id, EstilosGuardados.idPredeterminado, a.id])
        let otro = EstilosGuardados(carpeta: dir)
        try igual(otro.estilos.map(\.id), [b.id, EstilosGuardados.idPredeterminado, a.id])
        try igual(otro.paraNuevas, a.id)
    }

    prueba("estilos: mover deja el estilo en el lugar de destino") {
        let dir = try carpetaTemporalEstilos(); defer { try? FileManager.default.removeItem(at: dir) }
        let e = EstilosGuardados(carpeta: dir)
        let a = try e.guardar(.porDefecto, nombre: "A")
        let b = try e.guardar(.porDefecto, nombre: "B")
        let c = try e.guardar(.porDefecto, nombre: "C")
        let p = EstilosGuardados.idPredeterminado
        try e.mover(a.id, a: 3)
        try igual(e.estilos.map(\.id), [p, b.id, c.id, a.id])
        try e.mover(c.id, a: 1)
        try igual(e.estilos.map(\.id), [p, c.id, b.id, a.id])
    }

    prueba("estilos: mover fuera de rango se recorta") {
        let dir = try carpetaTemporalEstilos(); defer { try? FileManager.default.removeItem(at: dir) }
        let e = EstilosGuardados(carpeta: dir)
        let a = try e.guardar(.porDefecto, nombre: "A")
        let b = try e.guardar(.porDefecto, nombre: "B")
        try e.mover(a.id, a: 99)
        try igual(e.estilos.last?.id, a.id)
        try e.mover(b.id, a: -3)
        try igual(e.estilos.first?.id, b.id)
        try igual(e.estilos.count, 3)
    }

    prueba("estilos: mover al mismo lugar no escribe") {
        let dir = try carpetaTemporalEstilos(); defer { try? FileManager.default.removeItem(at: dir) }
        let e = EstilosGuardados(carpeta: dir)
        try e.mover(EstilosGuardados.idPredeterminado, a: 0)
        try esperar(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("estilos.json").path))
    }

    prueba("estilos: actualizar conserva nombre, lugar y marca") {
        let dir = try carpetaTemporalEstilos(); defer { try? FileManager.default.removeItem(at: dir) }
        let e = EstilosGuardados(carpeta: dir)
        let a = try e.guardar(.porDefecto, nombre: "A")
        _ = try e.guardar(.porDefecto, nombre: "B")
        try e.mover(a.id, a: 1)
        try e.usarEnNuevas(a.id)
        var nuevo = Estilo.porDefecto
        nuevo.fondo = .color(rojoEstilos)
        nuevo.zoomAutomatico = !Estilo.porDefecto.zoomAutomatico
        nuevo.camara.espejo = !Estilo.porDefecto.camara.espejo
        try e.actualizar(a.id, con: nuevo)
        func revisar(_ x: EstilosGuardados) throws {
            try igual(x.estilos.firstIndex { $0.id == a.id }, 1)
            let g = x.estilos[1]
            try igual(g.nombre, "A")
            try igual(g.estilo.fondo, .color(rojoEstilos))
            try igual(g.estilo.zoomAutomatico, Estilo.porDefecto.zoomAutomatico)
            try igual(g.estilo.camara.espejo, Estilo.porDefecto.camara.espejo)
            try igual(x.paraNuevas, a.id)
        }
        try revisar(e)
        try revisar(EstilosGuardados(carpeta: dir))
    }

    prueba("estilos: actualizar con el mismo aspecto no escribe") {
        let dir = try carpetaTemporalEstilos(); defer { try? FileManager.default.removeItem(at: dir) }
        let e = EstilosGuardados(carpeta: dir)
        try e.actualizar(EstilosGuardados.idPredeterminado, con: .porDefecto)
        try esperar(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("estilos.json").path))
    }

    prueba("estilos: mover o actualizar un id que no existe") {
        let dir = try carpetaTemporalEstilos(); defer { try? FileManager.default.removeItem(at: dir) }
        let e = EstilosGuardados(carpeta: dir)
        var movio = false, actualizo = false
        do { try e.mover("no-existe", a: 0) } catch ErrorEstilos.noExiste { movio = true } catch {}
        do { try e.actualizar("no-existe", con: .porDefecto) } catch ErrorEstilos.noExiste { actualizo = true } catch {}
        try esperar(movio, "mover debía lanzar noExiste")
        try esperar(actualizo, "actualizar debía lanzar noExiste")
    }

    prueba("estilos: actualizar cuando la escritura falla") {
        let dir = try carpetaTemporalEstilos(); defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("estilos.json")
        try Data("{no es json".utf8).write(to: url)
        let e = EstilosGuardados(carpeta: dir)
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        // Cada actualización cambia el aspecto, así que cada una intenta escribir y falla.
        for fondo in [Fondo.color(rojoEstilos), .color(RGBA(r: 0, g: 1, b: 0, a: 1))] {
            var nuevo = Estilo.porDefecto
            nuevo.fondo = fondo
            var lanzo = false
            do { try e.actualizar(EstilosGuardados.idPredeterminado, con: nuevo) } catch { lanzo = true }
            try esperar(lanzo, "actualizar debía lanzar")
            try igual(e.estilos[0].estilo.fondo, fondo)
        }
        try igual(try archivosSinLeer(dir).count, 1)
    }
}
