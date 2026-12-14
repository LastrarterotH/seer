import Foundation
import CoreGraphics

private func carpetaTemporal() -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("diario-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}

private func m(_ t: Double, _ x: Double = 300, _ y: Double = 700) -> MuestraMouse {
    MuestraMouse(t: t, x: x, y: y, forma: .flecha)
}

func pruebasDiario() {
    prueba("cocoaDesdeCG invierte y respecto del alto principal") {
        let r = Coordenadas.cocoaDesdeCG(CGRect(x: 100, y: 50, width: 400, height: 300), altoPrincipal: 1112)
        try cercaRect(r, CGRect(x: 100, y: 762, width: 400, height: 300))
    }

    prueba("aArea usa el marco vigente en cada instante") {
        let marcos = [MarcoEnTiempo(t: 0, marco: CGRect(x: 0, y: 0, width: 1000, height: 800)),
                      MarcoEnTiempo(t: 5, marco: CGRect(x: 200, y: 0, width: 1000, height: 800))]
        let r = Coordenadas.aArea([m(2), m(6)], marcos: marcos)
        try igual(r.map { $0.x }, [300, 100])
        try igual(r.map { $0.y }, [100, 100])
        let c = Coordenadas.aArea([Clic(t: 6, x: 300, y: 700, boton: .izquierdo, baja: true)], marcos: marcos)
        try igual(c.map { $0.x }, [100])
        // antes del primer marco se usa el primero
        let a = Coordenadas.aArea([m(-1)], marcos: marcos)
        try igual(a.map { $0.x }, [300])
    }

    prueba("armarEventos reconstruye eventos y tolera una última línea cortada") {
        let dir = carpetaTemporal()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("eventos.diario")
        let d = try DiarioEventos(url: url)
        d.anotar(.marcos([MarcoEnTiempo(t: 0, marco: CGRect(x: 0, y: 0, width: 1000, height: 800))]))
        d.anotar(.inicio(InicioDiario(pantallaInicio: 1000, anchoPixeles: 2000, altoPixeles: 1600, escala: 2, fuente: "pantalla")))
        d.anotar(.muestras([m(999.9), m(1000.5), m(1012)]))
        d.anotar(.clics([Clic(t: 1001, x: 300, y: 700, boton: .izquierdo, baja: true)]))
        d.anotar(.desplazamientos([Desplazamiento(t: 1002, x: 300, y: 700, dx: 0, dy: -4)]))
        d.anotar(.pista(nombre: "microfono", inicio: 1000.2))
        d.anotar(.pista(nombre: "microfono", inicio: 1005))
        d.anotar(.pista(nombre: "camara", inicio: 1000.1))
        d.cerrar()
        let h = try FileHandle(forWritingTo: url)
        h.seekToEndOfFile(); h.write(Data("{\"muestras\":{\"_0\":[{\"t\":10".utf8)); try h.close()
        let texto = try String(contentsOf: url, encoding: .utf8)
        let e = try armarEventos(diario: texto, duracion: 10)
        try igual(e.muestras.count, 1)
        try cerca(e.muestras[0].t, 0.5, 1e-9)
        try cerca(e.muestras[0].x, 300, 1e-9); try cerca(e.muestras[0].y, 100, 1e-9)
        try igual(e.microfonoInicio, 1000.2)
        try igual(e.camaraInicio, 1000.1)
        try igual(e.appsInicio, nil)
        try igual(e.fuente, "pantalla")
        try igual(e.anchoPixeles, 2000); try igual(e.escala, 2.0)
        try igual(e.duracion, 10.0); try igual(e.version, 3)
        try igual(e.empalmes, nil)
        try igual(e.clics.count, 1); try cerca(e.clics[0].t, 1, 1e-9); try cerca(e.clics[0].y, 100, 1e-9)
        let ds = e.desplazamientos ?? []
        try igual(ds.count, 1)
        try cerca(ds[0].t, 2, 1e-9); try cerca(ds[0].x, 300, 1e-9); try cerca(ds[0].y, 100, 1e-9)
        try igual(ds[0].dy, -4.0)
    }

    prueba("armarEventos: las pistas microfono-N pasan a segmentos ordenados por N") {
        let t0 = 1000.2
        let diario = [
            LineaDiario.marcos([MarcoEnTiempo(t: 0, marco: CGRect(x: 0, y: 0, width: 1000, height: 800))]),
            .inicio(InicioDiario(pantallaInicio: 1000, anchoPixeles: 2000, altoPixeles: 1600, escala: 2, fuente: "pantalla")),
            .pista(nombre: "microfono-3", inicio: t0 + 6),
            .pista(nombre: "microfono-2", inicio: t0 + 3),
            .pista(nombre: "microfono", inicio: t0),
            .pista(nombre: "microfono-2", inicio: t0 + 99),   // de una misma pista vale la primera
            .pista(nombre: "microfono-x", inicio: 5),         // nombre que no es un segmento: se ignora
        ]
        let codificador = JSONEncoder()
        let texto = try diario.map { String(decoding: try codificador.encode($0), as: UTF8.self) }.joined(separator: "\n")
        let e = try armarEventos(diario: texto, duracion: 10)
        try igual(e.microfonoInicio, t0)
        try igual(e.microfonoSegmentos, [SegmentoAudio(archivo: "microfono-2.mov", inicio: t0 + 3),
                                         SegmentoAudio(archivo: "microfono-3.mov", inicio: t0 + 6)])
        let solo = try armarEventos(diario: String(decoding: try codificador.encode(diario[0]), as: UTF8.self) + "\n"
            + String(decoding: try codificador.encode(diario[1]), as: UTF8.self) + "\n"
            + String(decoding: try codificador.encode(diario[4]), as: UTF8.self), duracion: 10)
        try igual(solo.microfonoSegmentos, nil)
    }

    prueba("el diario guarda los empalmes y armarEventos los pasa a tiempo relativo y cierra los clics") {
        let dir = carpetaTemporal()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("eventos.diario")
        let d = try DiarioEventos(url: url)
        d.anotar(.marcos([MarcoEnTiempo(t: 0, marco: CGRect(x: 0, y: 0, width: 1000, height: 800))]))
        d.anotar(.inicio(InicioDiario(pantallaInicio: 1000, anchoPixeles: 2000, altoPixeles: 1600, escala: 2, fuente: "pantalla")))
        d.anotar(.clics([Clic(t: 1002, x: 300, y: 700, boton: .izquierdo, baja: true)]))
        d.anotar(.empalme(1003))
        d.anotar(.empalme(2000))     // fuera de la duración: se descarta
        d.cerrar()
        let e = try armarEventos(diario: try String(contentsOf: url, encoding: .utf8), duracion: 10)
        try igual(e.empalmes, [3.0])
        try igual(e.clics.count, 2)
        try igual(e.clics.last, Clic(t: 3, x: 300, y: 100, boton: .izquierdo, baja: false))
    }

    prueba("el diario guarda marcadores y armarEventos los deja en tiempo relativo dentro de la duración") {
        let dir = carpetaTemporal()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("eventos.diario")
        let d = try DiarioEventos(url: url)
        d.anotar(.marcos([MarcoEnTiempo(t: 0, marco: CGRect(x: 0, y: 0, width: 1000, height: 800))]))
        d.anotar(.inicio(InicioDiario(pantallaInicio: 1000, anchoPixeles: 2000, altoPixeles: 1600, escala: 2, fuente: "pantalla")))
        d.anotar(.marcador(Marcador(id: 1, t: 1003)))
        d.anotar(.marcador(Marcador(id: 2, t: 2000)))     // fuera de la duración: se descarta
        d.cerrar()
        let e = try armarEventos(diario: try String(contentsOf: url, encoding: .utf8), duracion: 10)
        try igual(e.marcadores, [Marcador(id: 1, t: 3)])
        // Sin marcadores en el diario, nil.
        let d2 = try DiarioEventos(url: dir.appendingPathComponent("otro.diario"))
        d2.anotar(.marcos([MarcoEnTiempo(t: 0, marco: CGRect(x: 0, y: 0, width: 1000, height: 800))]))
        d2.anotar(.inicio(InicioDiario(pantallaInicio: 1000, anchoPixeles: 2000, altoPixeles: 1600, escala: 2, fuente: "pantalla")))
        d2.cerrar()
        try igual(try armarEventos(diario: try String(contentsOf: dir.appendingPathComponent("otro.diario"), encoding: .utf8), duracion: 10).marcadores, nil)
    }

    prueba("armarEventos no depende del orden de las líneas") {
        let dir = carpetaTemporal()
        defer { try? FileManager.default.removeItem(at: dir) }
        func armar(_ lineas: [LineaDiario]) throws -> Eventos {
            let url = dir.appendingPathComponent(UUID().uuidString)
            let d = try DiarioEventos(url: url)
            lineas.forEach { d.anotar($0) }
            d.cerrar()
            return try armarEventos(diario: try String(contentsOf: url, encoding: .utf8), duracion: 10)
        }
        let ini = LineaDiario.inicio(InicioDiario(pantallaInicio: 1000, anchoPixeles: 100, altoPixeles: 80, escala: 1, fuente: "zona"))
        let mar = LineaDiario.marcos([MarcoEnTiempo(t: 0, marco: CGRect(x: 0, y: 0, width: 100, height: 80))])
        let mu = LineaDiario.muestras([m(1001, 10, 10)])
        try igual(try armar([ini, mar, mu]), try armar([mu, mar, ini]))
    }

    prueba("armarEventos sin inicio o sin marcos lanza error; una línea corrupta en medio se salta") {
        let marco = LineaDiario.marcos([MarcoEnTiempo(t: 0, marco: CGRect(x: 0, y: 0, width: 100, height: 80))])
        let dir = carpetaTemporal()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("a")
        let d = try DiarioEventos(url: url)
        d.anotar(marco); d.anotar(.muestras([m(1)])); d.cerrar()
        let sin = try String(contentsOf: url, encoding: .utf8)
        do { _ = try armarEventos(diario: sin, duracion: 5); throw Falla(description: "debía fallar") }
        catch let e as ErrorDiario { try igual(e.errorDescription, "El diario no tiene el inicio de la grabación") }
        let ini = LineaDiario.inicio(InicioDiario(pantallaInicio: 0, anchoPixeles: 1, altoPixeles: 1, escala: 1, fuente: "pantalla"))
        let url2 = dir.appendingPathComponent("b")
        let d2 = try DiarioEventos(url: url2)
        d2.anotar(ini); d2.cerrar()
        let sinMarcos = try String(contentsOf: url2, encoding: .utf8)
        do { _ = try armarEventos(diario: sinMarcos, duracion: 5); throw Falla(description: "debía fallar") }
        catch let e as ErrorDiario { try igual(e.errorDescription, "El diario no tiene el área grabada") }
        let url3 = dir.appendingPathComponent("c")
        let d3 = try DiarioEventos(url: url3)
        d3.anotar(ini); d3.anotar(marco); d3.cerrar()
        let basura = try String(contentsOf: url3, encoding: .utf8) + "basura\n"
        let e = try armarEventos(diario: basura, duracion: 5)
        try igual(e.muestras.count, 0)
    }

    prueba("DiarioEventos continúa un archivo existente y soporta hilos") {
        let dir = carpetaTemporal()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("d")
        let d = try DiarioEventos(url: url)
        d.anotar(.pista(nombre: "apps", inicio: 1)); d.cerrar()
        let d2 = try DiarioEventos(url: url)
        DispatchQueue.concurrentPerform(iterations: 50) { i in d2.anotar(.pista(nombre: "p\(i)", inicio: Double(i))) }
        d2.cerrar()
        let lineas = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
        try igual(lineas.count, 51)
    }
}
