import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// PNG chico de verdad, de un solo color (el color distingue el contenido, y con él el hash).
private func escribirImagen(_ url: URL, tono: Int) throws {
    guard let ctx = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw Falla(description: "no se pudo crear el contexto") }
    ctx.setFillColor(CGColor(srgbRed: Double(tono % 16) / 16, green: Double(tono / 16 % 16) / 16, blue: 0.5, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
    guard let img = ctx.makeImage(),
          let destino = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { throw Falla(description: "no se pudo escribir el PNG") }
    CGImageDestinationAddImage(destino, img, nil)
    if !CGImageDestinationFinalize(destino) { throw Falla(description: "no se pudo cerrar el PNG") }
}

private func carpetaTemporalBiblioteca() throws -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("biblioteca-fondos-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}

func pruebasBibliotecaFondos() {
    prueba("biblioteca: importar copia una sola vez") {
        let base = try carpetaTemporalBiblioteca()
        defer { try? FileManager.default.removeItem(at: base) }
        let origenes = base.appendingPathComponent("origenes")
        try FileManager.default.createDirectory(at: origenes, withIntermediateDirectories: true)
        let png = origenes.appendingPathComponent("portada-curso.png")
        try escribirImagen(png, tono: 3)
        let carpeta = base.appendingPathComponent("soporte")
        let biblioteca = BibliotecaFondos(carpeta: carpeta)
        let a = try biblioteca.importar(png)
        let b = try biblioteca.importar(png)
        try igual(a.ruta, b.ruta)
        try esperar(a.ruta.hasSuffix(".png"), "extensión: \(a.ruta)")
        let destino = URL(fileURLWithPath: a.ruta)
        try igual(destino.deletingLastPathComponent().path, carpeta.appendingPathComponent("Fondos").path)
        try igual(try FileManager.default.contentsOfDirectory(atPath: carpeta.appendingPathComponent("Fondos").path).count, 1)
        try igual(destino.deletingPathExtension().lastPathComponent.count, 16)
        try igual(a.nombre, "portada-curso.png")
        try igual(biblioteca.recientes.count, 1)
    }

    prueba("biblioteca: formato no admitido") {
        let base = try carpetaTemporalBiblioteca()
        defer { try? FileManager.default.removeItem(at: base) }
        let txt = base.appendingPathComponent("nota.txt")
        try Data("hola".utf8).write(to: txt)
        let biblioteca = BibliotecaFondos(carpeta: base.appendingPathComponent("soporte"))
        var lanzo = false
        do { _ = try biblioteca.importar(txt) } catch ErrorBiblioteca.formatoNoAdmitido { lanzo = true }
        try esperar(lanzo, "un .txt debe lanzar formatoNoAdmitido")
        try igual(biblioteca.recientes.count, 0)
        let jpg = base.appendingPathComponent("FOTO.JPG")
        try escribirImagen(jpg, tono: 5)
        let r = try biblioteca.importar(jpg)
        try esperar(r.ruta.hasSuffix(".jpg"), "extensión en minúsculas: \(r.ruta)")
        try igual(r.nombre, "FOTO.JPG")
        try esperar(FileManager.default.fileExists(atPath: r.ruta))
    }

    prueba("biblioteca: recientes") {
        let base = try carpetaTemporalBiblioteca()
        defer { try? FileManager.default.removeItem(at: base) }
        let biblioteca = BibliotecaFondos(carpeta: base.appendingPathComponent("soporte"))
        var importadas: [ImagenReciente] = []
        for i in 0..<10 {
            let u = base.appendingPathComponent("img\(i).png")
            try escribirImagen(u, tono: i + 1)
            importadas.append(try biblioteca.importar(u))
        }
        try igual(biblioteca.recientes.count, 8)
        try igual(biblioteca.recientes.first, importadas[9])
        try igual(biblioteca.recientes.last, importadas[2])
        _ = try biblioteca.importar(base.appendingPathComponent("img2.png"))
        try igual(biblioteca.recientes.count, 8)
        try igual(biblioteca.recientes.first, importadas[2])
        try igual(biblioteca.recientes.filter { $0 == importadas[2] }.count, 1)
        try igual(biblioteca.recientes[1], importadas[9])
        // Las recientes sobreviven a una nueva instancia en la misma carpeta.
        let otra = BibliotecaFondos(carpeta: base.appendingPathComponent("soporte"))
        try igual(otra.recientes, biblioteca.recientes)
        // Borrar una copia la saca de las que existen.
        try FileManager.default.removeItem(atPath: importadas[9].ruta)
        try igual(biblioteca.recientesQueExisten().count, 7)
        try esperar(!biblioteca.recientesQueExisten().contains(importadas[9]))
    }

    prueba("biblioteca: favoritos") {
        let base = try carpetaTemporalBiblioteca()
        defer { try? FileManager.default.removeItem(at: base) }
        let carpeta = base.appendingPathComponent("soporte")
        let biblioteca = BibliotecaFondos(carpeta: carpeta)
        try igual(biblioteca.favoritos, BibliotecaFondos.favoritosIniciales)
        try esperar(!biblioteca.esFavorito("ondas:rosa"))
        biblioteca.alternarFavorito("ondas:rosa")
        try esperar(biblioteca.esFavorito("ondas:rosa"))
        let otra = BibliotecaFondos(carpeta: carpeta)
        try esperar(otra.esFavorito("ondas:rosa"), "otra instancia debe verlo")
        try igual(otra.favoritos.count, BibliotecaFondos.favoritosIniciales.count + 1)
        biblioteca.alternarFavorito("ondas:rosa")
        try esperar(!biblioteca.esFavorito("ondas:rosa"))
        try esperar(!BibliotecaFondos(carpeta: carpeta).esFavorito("ondas:rosa"))
    }

    prueba("biblioteca: archivo dañado se trata como ausente") {
        let base = try carpetaTemporalBiblioteca()
        defer { try? FileManager.default.removeItem(at: base) }
        try Data("{ no es json".utf8).write(to: base.appendingPathComponent("fondos.json"))
        let biblioteca = BibliotecaFondos(carpeta: base)
        try igual(biblioteca.favoritos, BibliotecaFondos.favoritosIniciales)
        try igual(biblioteca.recientes.count, 0)
    }

    prueba("biblioteca: fondos.json sin una clave conserva la otra") {
        let base = try carpetaTemporalBiblioteca()
        defer { try? FileManager.default.removeItem(at: base) }
        try Data("{\"favoritos\":[\"ondas:rosa\"]}".utf8).write(to: base.appendingPathComponent("fondos.json"))
        let a = BibliotecaFondos(carpeta: base)
        try igual(a.favoritos, ["ondas:rosa"])
        try igual(a.recientes.count, 0)
        try Data("{\"recientes\":[{\"ruta\":\"/tmp/x.png\",\"nombre\":\"x.png\"}]}".utf8)
            .write(to: base.appendingPathComponent("fondos.json"))
        let b = BibliotecaFondos(carpeta: base)
        try igual(b.recientes, [ImagenReciente(ruta: "/tmp/x.png", nombre: "x.png")])
        try igual(b.favoritos, BibliotecaFondos.favoritosIniciales)
    }

    prueba("biblioteca: un fondos.json ilegible no se pisa") {
        let base = try carpetaTemporalBiblioteca()
        defer { try? FileManager.default.removeItem(at: base) }
        let original = Data("{x".utf8)
        try original.write(to: base.appendingPathComponent("fondos.json"))
        let biblioteca = BibliotecaFondos(carpeta: base)
        biblioteca.alternarFavorito("ondas:rosa")
        let copias = try FileManager.default.contentsOfDirectory(atPath: base.path).filter { $0.hasPrefix("fondos-sin-leer-") }
        try igual(copias.count, 1)
        try igual(try Data(contentsOf: base.appendingPathComponent(copias[0])), original)
        try esperar(BibliotecaFondos(carpeta: base).esFavorito("ondas:rosa"))
    }

    prueba("biblioteca: un fondos.json que no se puede abrir no se pisa") {
        if corriendoComoAdministrador() { print("omitida: corriendo como administrador"); return }
        let base = try carpetaTemporalBiblioteca()
        let url = base.appendingPathComponent("fondos.json")
        let original = Data("{\"favoritos\":[\"ondas:rosa\"]}".utf8)
        try original.write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
            try? FileManager.default.removeItem(at: base)
        }
        let biblioteca = BibliotecaFondos(carpeta: base)
        biblioteca.alternarFavorito("aurora:indigo")
        try igual(try FileManager.default.contentsOfDirectory(atPath: base.path).filter { $0.hasPrefix("fondos-sin-leer-") }.count, 0)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
        try igual(try Data(contentsOf: url), original)
    }

    prueba("biblioteca: quitar") {
        let base = try carpetaTemporalBiblioteca()
        defer { try? FileManager.default.removeItem(at: base) }
        let a = base.appendingPathComponent("a.png"), b = base.appendingPathComponent("b.png")
        try escribirImagen(a, tono: 1)
        try escribirImagen(b, tono: 2)
        let carpeta = base.appendingPathComponent("soporte")
        let biblioteca = BibliotecaFondos(carpeta: carpeta)
        var avisos: [[ImagenReciente]] = []
        biblioteca.alSalirDeLaLista = { avisos.append($0) }
        let ia = try biblioteca.importar(a)
        let ib = try biblioteca.importar(b)
        try igual(avisos.count, 0)
        biblioteca.quitar(ia.ruta)
        try igual(biblioteca.recientes, [ib])
        try igual(BibliotecaFondos(carpeta: carpeta).recientes, [ib])
        try igual(avisos, [[ia]])
    }

    prueba("biblioteca: quitar lo que no está no escribe") {
        let base = try carpetaTemporalBiblioteca()
        defer { try? FileManager.default.removeItem(at: base) }
        let biblioteca = BibliotecaFondos(carpeta: base)
        var avisos = 0
        biblioteca.alSalirDeLaLista = { _ in avisos += 1 }
        biblioteca.quitar("/x.png")
        try esperar(!FileManager.default.fileExists(atPath: base.appendingPathComponent("fondos.json").path))
        try igual(avisos, 0)
    }

    prueba("biblioteca: la que empuja la novena avisa") {
        let base = try carpetaTemporalBiblioteca()
        defer { try? FileManager.default.removeItem(at: base) }
        let biblioteca = BibliotecaFondos(carpeta: base.appendingPathComponent("soporte"))
        var avisos: [[ImagenReciente]] = []
        biblioteca.alSalirDeLaLista = { avisos.append($0) }
        var primera: ImagenReciente?
        for i in 0..<9 {
            let png = base.appendingPathComponent("i\(i).png")
            try escribirImagen(png, tono: 10 + i)
            let r = try biblioteca.importar(png)
            if i == 0 { primera = r }
        }
        try igual(avisos, [[primera!]])
        try igual(biblioteca.recientes.count, BibliotecaFondos.maximoRecientes)
    }

    prueba("biblioteca: volver a importar una que está no avisa") {
        let base = try carpetaTemporalBiblioteca()
        defer { try? FileManager.default.removeItem(at: base) }
        let png = base.appendingPathComponent("a.png")
        try escribirImagen(png, tono: 5)
        let biblioteca = BibliotecaFondos(carpeta: base.appendingPathComponent("soporte"))
        var avisos = 0
        biblioteca.alSalirDeLaLista = { _ in avisos += 1 }
        _ = try biblioteca.importar(png)
        _ = try biblioteca.importar(png)
        try igual(avisos, 0)
    }

    /// Un `Fondos` con a, b, c y d, y una "Papelera" temporal que recibe lo que se manda.
    struct Escenario {
        let base: URL, fondos: URL, papelera: URL
        let copias: [URL]
        var mandadas: [URL] = []
    }
    func escenarioPapelera() throws -> Escenario {
        let base = try carpetaTemporalBiblioteca()
        let fondos = base.appendingPathComponent("Fondos")
        let papelera = base.appendingPathComponent("Papelera")
        try FileManager.default.createDirectory(at: fondos, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: papelera, withIntermediateDirectories: true)
        var copias: [URL] = []
        for (i, nombre) in ["aaaaaaaaaaaaaaaa.png", "bbbbbbbbbbbbbbbb.png", "cccccccccccccccc.png", "dddddddddddddddd.png"].enumerated() {
            let u = fondos.appendingPathComponent(nombre)
            try escribirImagen(u, tono: 20 + i)
            copias.append(u)
        }
        return Escenario(base: base, fondos: fondos, papelera: papelera, copias: copias)
    }
    func reciente(_ u: URL) -> ImagenReciente { ImagenReciente(ruta: u.path, nombre: u.lastPathComponent) }
    func moverAPapelera(_ papelera: URL, _ anotar: @escaping (URL) -> Void) -> (URL) throws -> Void {
        { url in
            try FileManager.default.moveItem(at: url, to: papelera.appendingPathComponent(url.lastPathComponent))
            anotar(url)
        }
    }

    prueba("papelera de fondos: solo lo que nadie usa") {
        let e = try escenarioPapelera()
        defer { try? FileManager.default.removeItem(at: e.base) }
        let raiz = e.base.appendingPathComponent("Grabaciones")
        let grabacion = raiz.appendingPathComponent("2026-12-11 10.00")
        try FileManager.default.createDirectory(at: grabacion, withIntermediateDirectories: true)
        var p = Proyecto.inicial(eventos: Eventos(anchoPixeles: 1, altoPixeles: 1, escala: 1, duracion: 10, pantallaInicio: 0, muestras: [], clics: []))
        p.estilo.fondo = .imagen(ruta: e.copias[0].path)
        try p.guardar(grabacion.appendingPathComponent("proyecto.json"))
        let usadas = copiasUsadasEnGrabaciones(Set(e.copias.map { $0.lastPathComponent }), raices: [raiz])
        try igual(usadas, ["aaaaaaaaaaaaaaaa.png"])
        var mandadas: [URL] = []
        let papelera = PapeleraFondos(carpetaFondos: e.fondos,
                                      usosEnMemoria: { ["bbbbbbbbbbbbbbbb.png"] },
                                      enLaLista: { ["cccccccccccccccc.png"] },
                                      mandar: moverAPapelera(e.papelera) { mandadas.append($0) })
        let candidatas = papelera.candidatas(e.copias.map(reciente))
        try igual(candidatas.count, 4)
        let mando = papelera.revisar(candidatas, usadasEnGrabaciones: usadas)
        try igual(mando.map { $0.lastPathComponent }, ["dddddddddddddddd.png"])
        try igual(mandadas.map { $0.lastPathComponent }, ["dddddddddddddddd.png"])
        let enPapelera = try FileManager.default.contentsOfDirectory(atPath: e.papelera.path)
        try igual(enPapelera, ["dddddddddddddddd.png"])
        for u in e.copias.prefix(3) { try esperar(FileManager.default.fileExists(atPath: u.path), "sigue: \(u.lastPathComponent)") }
    }

    prueba("papelera de fondos: una grabación que no se lee frena todo") {
        let e = try escenarioPapelera()
        defer { try? FileManager.default.removeItem(at: e.base) }
        let raiz = e.base.appendingPathComponent("Grabaciones")
        let grabacion = raiz.appendingPathComponent("rota")
        try FileManager.default.createDirectory(at: grabacion.appendingPathComponent("proyecto.json"), withIntermediateDirectories: true)
        let nombres = Set(e.copias.map { $0.lastPathComponent })
        let usadas = copiasUsadasEnGrabaciones(nombres, raices: [raiz])
        try esperar(usadas == nil, "debía ser nil")
        var mandadas = 0
        let papelera = PapeleraFondos(carpetaFondos: e.fondos, usosEnMemoria: { [] }, enLaLista: { [] },
                                      mandar: { _ in mandadas += 1 })
        try igual(papelera.revisar(papelera.candidatas(e.copias.map(reciente)), usadasEnGrabaciones: usadas), [])
        try igual(mandadas, 0)
    }

    prueba("papelera de fondos: un .seer fuera de la raíz protege su fondo") {
        let e = try escenarioPapelera()
        defer { try? FileManager.default.removeItem(at: e.base) }
        let raiz = e.base.appendingPathComponent("Grabaciones")
        try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)
        // El proyecto vive en otra carpeta (otro disco, el Escritorio…) y su editor está cerrado.
        let otraCarpeta = e.base.appendingPathComponent("Escritorio/Clases")
        let paquete = otraCarpeta.appendingPathComponent("Clase.seer")
        try FileManager.default.createDirectory(at: paquete, withIntermediateDirectories: true)
        var p = Proyecto.inicial(eventos: Eventos(anchoPixeles: 1, altoPixeles: 1, escala: 1, duracion: 10, pantallaInicio: 0, muestras: [], clics: []))
        p.estilo.fondo = .imagen(ruta: e.copias[0].path)
        try p.guardar(paquete.appendingPathComponent("proyecto.json"))
        let fuera = ProyectosFuera(archivo: e.base.appendingPathComponent("proyectos-fuera.json"))
        fuera.anotar(paquete, raices: [raiz])
        fuera.anotar(paquete, raices: [raiz])                               // una sola vez
        let dentro = raiz.appendingPathComponent("Dentro.seer")
        try FileManager.default.createDirectory(at: dentro, withIntermediateDirectories: true)
        fuera.anotar(dentro, raices: [raiz])                                // el escaneo de la raíz ya lo ve
        try igual(fuera.paquetes()?.count, 1)
        // Se movió a otra carpeta después de cerrarlo: el bookmark lo sigue.
        let movido = e.base.appendingPathComponent("Clase movida.seer")
        try FileManager.default.moveItem(at: paquete, to: movido)
        let nombres = Set(e.copias.map { $0.lastPathComponent })
        let usadas = copiasUsadasEnGrabaciones(nombres, raices: [raiz], fuera: fuera.paquetes())
        try igual(usadas, ["aaaaaaaaaaaaaaaa.png"])
        var mandadas: [URL] = []
        let papelera = PapeleraFondos(carpetaFondos: e.fondos, usosEnMemoria: { [] }, enLaLista: { [] },
                                      mandar: { mandadas.append($0) })
        _ = papelera.revisar(papelera.candidatas(e.copias.map(reciente)), usadasEnGrabaciones: usadas)
        try esperar(!mandadas.map(\.lastPathComponent).contains("aaaaaaaaaaaaaaaa.png"), "el fondo del proyecto de afuera no debía irse")
        try igual(mandadas.count, 3)
    }

    prueba("papelera de fondos: un bookmark que no se resuelve no manda nada") {
        let e = try escenarioPapelera()
        defer { try? FileManager.default.removeItem(at: e.base) }
        let raiz = e.base.appendingPathComponent("Grabaciones")
        try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)
        // Un bookmark que no se puede resolver ni ubicar en un disco (como uno de un disco desconectado).
        let archivo = e.base.appendingPathComponent("proyectos-fuera.json")
        try JSONEncoder().encode([Data("no es un bookmark".utf8)]).write(to: archivo)
        let fuera = ProyectosFuera(archivo: archivo)
        try esperar(fuera.paquetes() == nil, "debía ser nil")
        let nombres = Set(e.copias.map { $0.lastPathComponent })
        let usadas = copiasUsadasEnGrabaciones(nombres, raices: [raiz], fuera: fuera.paquetes())
        try esperar(usadas == nil, "debía ser nil")
        var mandadas = 0
        let papelera = PapeleraFondos(carpetaFondos: e.fondos, usosEnMemoria: { [] }, enLaLista: { [] }, mandar: { _ in mandadas += 1 })
        try igual(papelera.revisar(papelera.candidatas(e.copias.map(reciente)), usadasEnGrabaciones: usadas), [])
        try igual(mandadas, 0)
        // Un archivo de anotaciones que no se lee tampoco deja mandar nada.
        try Data("{roto".utf8).write(to: archivo)
        try esperar(ProyectosFuera(archivo: archivo).paquetes() == nil, "un archivo ilegible debía dar nil")
    }

    prueba("papelera de fondos: un proyecto de afuera que se borró se olvida") {
        let e = try escenarioPapelera()
        defer { try? FileManager.default.removeItem(at: e.base) }
        let raiz = e.base.appendingPathComponent("Grabaciones")
        let paquete = e.base.appendingPathComponent("Afuera/Viejo.seer")
        try FileManager.default.createDirectory(at: paquete, withIntermediateDirectories: true)
        let fuera = ProyectosFuera(archivo: e.base.appendingPathComponent("proyectos-fuera.json"))
        fuera.anotar(paquete, raices: [raiz])
        try igual(fuera.paquetes()?.count, 1)
        try FileManager.default.removeItem(at: paquete)
        // El disco está conectado y el paquete no: no frena la Papelera para siempre.
        try igual(fuera.paquetes(), [])
        try igual(ProyectosFuera(archivo: e.base.appendingPathComponent("proyectos-fuera.json")).paquetes(), [])
    }

    prueba("papelera de fondos: nunca fuera de Fondos") {
        let e = try escenarioPapelera()
        defer { try? FileManager.default.removeItem(at: e.base) }
        let ajena = e.base.appendingPathComponent("otra.png")
        try escribirImagen(ajena, tono: 99)
        let rodeo = e.fondos.path + "/../otra.png"
        let falsa = e.fondos.appendingPathComponent("noexiste.png")
        let papelera = PapeleraFondos(carpetaFondos: e.fondos, usosEnMemoria: { [] }, enLaLista: { [] }, mandar: { _ in })
        let salieron = [ImagenReciente(ruta: ajena.path, nombre: "otra.png"),
                        ImagenReciente(ruta: rodeo, nombre: "otra.png"),
                        ImagenReciente(ruta: falsa.path, nombre: "noexiste.png")]
        try igual(papelera.candidatas(salieron), [])
        // Una copia legítima sí lo es, venga la carpeta como /var o como /private/var.
        let privada = "/private" + e.fondos.path
        let viaPrivada = ImagenReciente(ruta: privada + "/aaaaaaaaaaaaaaaa.png", nombre: "a.png")
        let variante = FileManager.default.fileExists(atPath: privada) ? [viaPrivada] : []
        try igual(papelera.candidatas(variante + [reciente(e.copias[1])]).count, variante.count + 1)
    }

    prueba("papelera de fondos: una raíz que no existe da nil") {
        let e = try escenarioPapelera()
        defer { try? FileManager.default.removeItem(at: e.base) }
        let raiz = e.base.appendingPathComponent("Grabaciones")
        try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)
        let nombres = Set(e.copias.map { $0.lastPathComponent })
        try esperar(copiasUsadasEnGrabaciones(nombres, raices: [raiz, e.base.appendingPathComponent("NoExiste")]) == nil, "debía ser nil")
        try igual(copiasUsadasEnGrabaciones(nombres, raices: [raiz]), [])
        try igual(copiasUsadasEnGrabaciones(nombres, raices: []), [])
        var mandadas = 0
        let papelera = PapeleraFondos(carpetaFondos: e.fondos, usosEnMemoria: { [] }, enLaLista: { [] }, mandar: { _ in mandadas += 1 })
        let usadas = copiasUsadasEnGrabaciones(nombres, raices: [e.base.appendingPathComponent("NoExiste")])
        try igual(papelera.revisar(papelera.candidatas(e.copias.map(reciente)), usadasEnGrabaciones: usadas), [])
        try igual(mandadas, 0)
    }

    prueba("papelera de fondos: solo archivos regulares") {
        let e = try escenarioPapelera()
        defer { try? FileManager.default.removeItem(at: e.base) }
        let carpeta = e.fondos.appendingPathComponent("carpeta.png")
        try FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        var mandadas = 0
        let papelera = PapeleraFondos(carpetaFondos: e.fondos, usosEnMemoria: { [] }, enLaLista: { [] }, mandar: { _ in mandadas += 1 })
        let salieron = [ImagenReciente(ruta: carpeta.path, nombre: "carpeta.png"), reciente(e.copias[0])]
        let candidatas = papelera.candidatas(salieron)
        try igual(candidatas.map { $0.lastPathComponent }, ["aaaaaaaaaaaaaaaa.png"])
        try igual(papelera.revisar(candidatas, usadasEnGrabaciones: []).count, 1)
        try igual(mandadas, 1)
        try esperar(FileManager.default.fileExists(atPath: carpeta.path))
    }

    prueba("papelera de fondos: compara solo nombres") {
        let e = try escenarioPapelera()
        defer { try? FileManager.default.removeItem(at: e.base) }
        var mandadas: [String] = []
        let papelera = PapeleraFondos(carpetaFondos: e.fondos,
                                      usosEnMemoria: { [e.copias[0].path] },
                                      enLaLista: { [e.copias[1].path] },
                                      mandar: { mandadas.append($0.lastPathComponent) })
        let candidatas = papelera.candidatas(e.copias.map(reciente))
        let mando = papelera.revisar(candidatas, usadasEnGrabaciones: [e.copias[2].path])
        try igual(mando.map { $0.lastPathComponent }, ["dddddddddddddddd.png"])
        try igual(mandadas, ["dddddddddddddddd.png"])
    }

    prueba("papelera de fondos: vuelve a la lista antes de mandar") {
        let e = try escenarioPapelera()
        defer { try? FileManager.default.removeItem(at: e.base) }
        var lista: Set<String> = []
        var mandadas = 0
        let papelera = PapeleraFondos(carpetaFondos: e.fondos, usosEnMemoria: { [] }, enLaLista: { lista },
                                      mandar: { _ in mandadas += 1 })
        let candidatas = papelera.candidatas([reciente(e.copias[0])])
        try igual(candidatas.count, 1)
        lista = ["aaaaaaaaaaaaaaaa.png"]
        try igual(papelera.revisar(candidatas, usadasEnGrabaciones: []), [])
        try igual(mandadas, 0)
    }

    prueba("papelera de fondos: si mandar falla, sigue") {
        let e = try escenarioPapelera()
        defer { try? FileManager.default.removeItem(at: e.base) }
        var mandadas: [URL] = []
        let papelera = PapeleraFondos(carpetaFondos: e.fondos, usosEnMemoria: { [] }, enLaLista: { [] }, mandar: { url in
            if url.lastPathComponent == "aaaaaaaaaaaaaaaa.png" { throw Falla(description: "no se pudo") }
            try FileManager.default.moveItem(at: url, to: e.papelera.appendingPathComponent(url.lastPathComponent))
            mandadas.append(url)
        })
        let candidatas = papelera.candidatas([reciente(e.copias[0]), reciente(e.copias[1])])
        let mando = papelera.revisar(candidatas, usadasEnGrabaciones: [])
        try igual(mando.map { $0.lastPathComponent }, ["bbbbbbbbbbbbbbbb.png"])
        try esperar(FileManager.default.fileExists(atPath: e.copias[0].path))
        try esperar(!FileManager.default.fileExists(atPath: e.copias[1].path))
    }
}
