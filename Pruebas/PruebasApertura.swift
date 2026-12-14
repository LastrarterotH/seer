import Foundation

private func crearSeer(_ en: URL, _ nombre: String, contenido: [String] = []) throws -> URL {
    let u = en.appendingPathComponent(nombre, isDirectory: true)
    try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    for c in contenido { try Data(count: 4).write(to: u.appendingPathComponent(c)) }
    return u
}

func pruebasApertura() {
    prueba("mismoArchivo reconoce el paquete con otra escritura de la ruta") {
        let c = try carpetaNueva("ap")
        let p = try crearSeer(c, "P.seer")
        let otro = try crearSeer(c, "Q.seer")
        let q = URL(fileURLWithPath: p.path + "/../P.seer/")
        try esperar(mismoArchivo(p, q), "la misma carpeta con otra ruta no se reconoció")
        try esperar(!mismoArchivo(p, otro), "dos paquetes distintos se tomaron por uno")
        try esperar(!mismoArchivo(p, c.appendingPathComponent("NoExiste.seer")), "un archivo que no existe no es el mismo")
        try esperar(!mismoArchivo(c.appendingPathComponent("NoExiste.seer"), c.appendingPathComponent("NoExiste.seer")),
                    "dos rutas que no existen no son el mismo archivo")
    }
    prueba("decidirApertura: abrir, traer al frente, grabándose y no es proyecto") {
        let c = try carpetaNueva("ap2")
        let p = try crearSeer(c, "P.seer", contenido: ["pantalla.mov"])
        let q = URL(fileURLWithPath: p.path + "/../P.seer/")
        try igual(decidirApertura(p, grabando: nil, abiertas: []), .abrir)
        try igual(decidirApertura(p, grabando: nil, abiertas: [q]), .traerAlFrente(q))
        try igual(decidirApertura(p, grabando: q, abiertas: []), .grabandose)
        let r = try crearSeer(c, "R.seer", contenido: ["pantalla.mov"])
        let bloqueo = try Grabaciones.bloquear(r)
        try igual(decidirApertura(r, grabando: nil, abiertas: []), .grabandose)
        bloqueo.soltar()
        try igual(decidirApertura(r, grabando: nil, abiertas: []), .abrir)
        let sinExtension = c.appendingPathComponent("Carpeta", isDirectory: true)
        try FileManager.default.createDirectory(at: sinExtension, withIntermediateDirectories: true)
        try Data(count: 4).write(to: sinExtension.appendingPathComponent("pantalla.mov"))
        try igual(decidirApertura(sinExtension, grabando: nil, abiertas: []), .noEsProyecto)
        let vacio = try crearSeer(c, "Vacio.seer")
        try igual(decidirApertura(vacio, grabando: nil, abiertas: []), .noEsProyecto)
        let soloDiario = try crearSeer(c, "Diario.seer", contenido: ["eventos.diario"])
        try igual(decidirApertura(soloDiario, grabando: nil, abiertas: []), .abrir)
    }
}
