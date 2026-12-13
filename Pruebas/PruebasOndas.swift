import Foundation

// Las ondas de la barra Audio: picos en caché, columnas por pixel y carriles con audio (3B, tarea 8).

/// Una carpeta de grabación de prueba con `microfono.mov` de 4 s: seno de 440 Hz y amplitud 0,3.
private func carpetaConMicrofono() throws -> URL {
    let c = FileManager.default.temporaryDirectory.appendingPathComponent("seer-ondas-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: c, withIntermediateDirectories: true)
    try escribirAudioPrueba(c.appendingPathComponent("microfono.mov"), frecuencia: 440, duracion: 4, inicio: 0, amplitud: 0.3)
    return c
}

/// Pide y espera el aviso (o 10 s).
private func pedirYEsperar(_ cache: CacheOndas, _ archivo: String) -> [UInt8]? {
    let semaforo = DispatchSemaphore(value: 0)
    let caja = CajaPicos()
    cache.pedir(archivo) { caja.valor = $0; semaforo.signal() }
    guard semaforo.wait(timeout: .now() + 10) == .success else { return nil }
    return caja.valor
}

private final class CajaPicos: @unchecked Sendable { var valor: [UInt8]? }

private func hayArchivo(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

func pruebasOndas() {
    prueba("ondas: picos") {
        let c = try carpetaConMicrofono()
        defer { try? FileManager.default.removeItem(at: c) }
        let cache = CacheOndas(carpeta: c)
        try esperar(cache.picos("microfono.mov") == nil)                    // nunca calcula
        guard let p = pedirYEsperar(cache, "microfono.mov") else { throw Falla(description: "no llegaron los picos") }
        try igual(p.count, 400)
        for (i, v) in p.enumerated() where i > 0 { try esperar(v >= 73 && v <= 80, "pico \(i) = \(v)") }
        try igual(cache.calculados, 1)
        try esperar(hayArchivo(c.appendingPathComponent("cache/ondas/microfono.mov.picos")))
        try igual(cache.picos("microfono.mov") ?? [], p)
    }

    prueba("ondas: otra caché lee del disco") {
        let c = try carpetaConMicrofono()
        defer { try? FileManager.default.removeItem(at: c) }
        let primera = CacheOndas(carpeta: c)
        guard let p = pedirYEsperar(primera, "microfono.mov") else { throw Falla(description: "no llegaron los picos") }
        let otra = CacheOndas(carpeta: c)
        try igual(otra.picos("microfono.mov") ?? [], p)
        try igual(otra.calculados, 0)
        try esperar(pedirYEsperar(otra, "microfono.mov") == p)
        try igual(otra.calculados, 0)
    }

    prueba("ondas: un archivo dañado se rehace") {
        let c = try carpetaConMicrofono()
        defer { try? FileManager.default.removeItem(at: c) }
        let carpetaCache = c.appendingPathComponent("cache/ondas")
        try FileManager.default.createDirectory(at: carpetaCache, withIntermediateDirectories: true)
        let archivo = carpetaCache.appendingPathComponent("microfono.mov.picos")
        try Data([1, 2, 3, 4, 5, 6, 7, 8, 9, 10]).write(to: archivo)
        let cache = CacheOndas(carpeta: c)
        try esperar(cache.picos("microfono.mov") == nil)
        guard let p = pedirYEsperar(cache, "microfono.mov") else { throw Falla(description: "no llegaron los picos") }
        try igual(p.count, 400)
        try igual(cache.calculados, 1)
        try igual(CacheOndas(carpeta: c).picos("microfono.mov") ?? [], p)    // el disco quedó sano
        // Un archivo con la marca pero truncado tampoco sirve.
        let d = try Data(contentsOf: archivo)
        try d.prefix(100).write(to: archivo)
        try esperar(CacheOndas(carpeta: c).picos("microfono.mov") == nil)
    }

    prueba("ondas: no revive una carpeta borrada") {
        let aparte = try carpetaConMicrofono()
        let borrada = FileManager.default.temporaryDirectory.appendingPathComponent("seer-ondas-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: aparte); try? FileManager.default.removeItem(at: borrada) }
        try FileManager.default.createDirectory(at: borrada, withIntermediateDirectories: true)
        let cache = CacheOndas(carpeta: borrada, origen: aparte)             // la grabación, ya en la Papelera
        try FileManager.default.removeItem(at: borrada)
        guard let p = pedirYEsperar(cache, "microfono.mov") else { throw Falla(description: "no llegaron los picos") }
        try igual(p.count, 400)
        try esperar(!hayArchivo(borrada), "la carpeta borrada revivió")
        try igual(cache.picos("microfono.mov") ?? [], p)                     // sigue en memoria
    }

    prueba("ondas: lo que no se puede leer no avisa ni se reintenta") {
        let c = FileManager.default.temporaryDirectory.appendingPathComponent("seer-ondas-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: c, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: c) }
        try Data([0, 1, 2, 3]).write(to: c.appendingPathComponent("audio-apps.mov"))
        let cache = CacheOndas(carpeta: c)
        let semaforo = DispatchSemaphore(value: 0)
        cache.pedir("audio-apps.mov") { _ in semaforo.signal() }
        cache.pedir("no-existe.mov") { _ in semaforo.signal() }
        try esperar(semaforo.wait(timeout: .now() + 1) == .timedOut)
        try igual(cache.calculados, 0)
        try esperar(!hayArchivo(c.appendingPathComponent("cache")))
    }

    prueba("ondas: cerrar corta los pedidos") {
        let c = try carpetaConMicrofono()
        defer { try? FileManager.default.removeItem(at: c) }
        let cache = CacheOndas(carpeta: c)
        cache.cerrar()
        let semaforo = DispatchSemaphore(value: 0)
        cache.pedir("microfono.mov") { _ in semaforo.signal() }
        try esperar(semaforo.wait(timeout: .now() + 0.5) == .timedOut)
        try igual(cache.calculados, 0)
    }

    prueba("columnas de la onda") {
        let cien = [UInt8](repeating: 255, count: 100)
        try igual(columnasOnda([FuenteOnda(picos: cien, enVideo: 2, recorte: 0)], desde: 0, paso: 0.5, columnas: 8),
                  [0, 0, 0, 0, 1, 1, 0, 0])
        try igual(columnasOnda([FuenteOnda(picos: cien, enVideo: 2, recorte: 0.5)], desde: 0, paso: 0.5, columnas: 8),
                  [0, 0, 0, 0, 1, 0, 0, 0])
        let a = FuenteOnda(picos: [UInt8](repeating: 51, count: 100), enVideo: 0, recorte: 0)     // 0,2 en 0 a 1 s
        let b = FuenteOnda(picos: [UInt8](repeating: 153, count: 100), enVideo: 0.5, recorte: 0)  // 0,6 en 0,5 a 1,5 s
        let m = columnasOnda([a, b], desde: 0, paso: 0.5, columnas: 4)
        try cerca(m[0], 0.2, 1e-9); try cerca(m[1], 0.6, 1e-9); try cerca(m[2], 0.6, 1e-9); try cerca(m[3], 0, 1e-9)
        try igual(columnasOnda([], desde: 0, paso: 0.5, columnas: 3), [0, 0, 0])
        try igual(columnasOnda([a], desde: 0, paso: 0.5, columnas: 0), [])
        try igual(columnasOnda([a], desde: 0, paso: 0, columnas: 2), [0, 0])
        // Con la vista alejada, una columna cubre muchos picos y se queda con el más alto.
        var picos = [UInt8](repeating: 10, count: 100)
        picos[37] = 200
        let alejada = columnasOnda([FuenteOnda(picos: picos, enVideo: 0, recorte: 0)], desde: 0, paso: 1, columnas: 2)
        try cerca(alejada[0], 200.0 / 255, 1e-9); try cerca(alejada[1], 0, 1e-9)
    }

    prueba("carriles con audio") {
        let c = FileManager.default.temporaryDirectory.appendingPathComponent("seer-carriles-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: c, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: c) }
        var e = Eventos(anchoPixeles: 1, altoPixeles: 1, escala: 1, duracion: 10, pantallaInicio: 0, muestras: [], clics: [])
        try igual(carrilesConAudio(eventos: e, carpeta: c), [])
        e.microfonoInicio = 1
        try igual(carrilesConAudio(eventos: e, carpeta: c), [])             // inicio sin archivo
        try Data([0]).write(to: c.appendingPathComponent("microfono.mov"))
        try igual(carrilesConAudio(eventos: e, carpeta: c), [.voz])
        try Data([0]).write(to: c.appendingPathComponent("audio-apps.mov"))
        try igual(carrilesConAudio(eventos: e, carpeta: c), [.voz])         // archivo sin inicio
        e.appsInicio = 1
        try igual(carrilesConAudio(eventos: e, carpeta: c), [.voz, .apps])
        e.microfonoInicio = nil
        try igual(carrilesConAudio(eventos: e, carpeta: c), [.apps])
    }

    prueba("ondas: archivos de cada carril y sus fuentes") {
        var e = Eventos(anchoPixeles: 1, altoPixeles: 1, escala: 1, duracion: 10, pantallaInicio: 100, muestras: [], clics: [])
        try igual(archivosDeCarril(.voz, eventos: e).count, 0)
        try igual(archivosDeCarril(.apps, eventos: e).count, 0)
        e.microfonoInicio = 101
        e.microfonoSegmentos = [SegmentoAudio(archivo: "microfono-2.mov", inicio: 104)]
        e.appsInicio = 99
        let voz = archivosDeCarril(.voz, eventos: e)
        try igual(voz.map(\.archivo), ["microfono.mov", "microfono-2.mov"])
        try igual(voz.map(\.inicio), [101, 104])
        try igual(archivosDeCarril(.apps, eventos: e).map(\.archivo), ["audio-apps.mov"])
        // Las fuentes: dónde cae cada archivo en el video (`ubicarAudio`); lo que no tiene picos todavía no entra.
        let picos: [String: [UInt8]] = ["microfono.mov": [1, 2], "audio-apps.mov": [3]]
        let fv = fuentesDeOnda(.voz, eventos: e) { picos[$0] }
        try igual(fv.count, 1)
        try cerca(fv[0].enVideo, 1, 1e-9); try cerca(fv[0].recorte, 0, 1e-9)
        let fa = fuentesDeOnda(.apps, eventos: e) { picos[$0] }
        try cerca(fa[0].enVideo, 0, 1e-9); try cerca(fa[0].recorte, 1, 1e-9)       // empezó 1 s antes que la pantalla
    }

    prueba("ondas: paso de las columnas") {
        try cerca(pasoColumnaOnda(pps: 10, fps: 60), 3, 1e-12)
        try cerca(pasoColumnaOnda(pps: 299, fps: 60), 3, 1e-12)                    // aún no es cuadro por cuadro (< 5 pt por cuadro)
        try cerca(pasoColumnaOnda(pps: 300, fps: 60), 2, 1e-12)                    // 5 pt por cuadro: max(2, 5/3 redondeado)
        try cerca(pasoColumnaOnda(pps: 60 * 20, fps: 60), 7, 1e-12)                // 20 pt por cuadro: 7
    }

    prueba("ondas: la onda sigue al volumen y a Emparejar") {
        let fuente = FuenteOnda(picos: [UInt8](repeating: 204, count: 400), enVideo: 0, recorte: 0)       // 0,8 durante 4 s
        let mapa = MapaTiempo.identidad(duracion: 4)
        let sin = Envolvente(tramos: [], ganancias: [], mapa: mapa)
        let a = ondaConVolumen([fuente], envolvente: sin, desde: 0, paso: 1, columnas: 4)
        for h in a { try cerca(h, 0.8, 1e-9) }
        // Un tramo al 50 % de 1 a 3 s: las columnas 1 y 2 valen la mitad; las de afuera, lo grabado (con la rampa de 0,12 s al borde).
        let medio = Envolvente(tramos: [TramoAudio(inicio: 1, fin: 3, volumen: 0.5)], ganancias: [], mapa: mapa)
        let b = ondaConVolumen([fuente], envolvente: medio, desde: 0, paso: 1, columnas: 4)
        try cerca(b[1], 0.4, 1e-9); try cerca(b[2], 0.4, 1e-9)
        try cerca(b[0], 0.8, 1e-9); try cerca(b[3], 0.8, 1e-9)
        // En silencio, nada; sobre 100 % se recorta a 1.
        let mudo = Envolvente(tramos: [TramoAudio(inicio: 0, fin: 4, volumen: 0)], ganancias: [], mapa: mapa)
        for h in ondaConVolumen([fuente], envolvente: mudo, desde: 0, paso: 1, columnas: 4) { try cerca(h, 0, 1e-9) }
        let fuerte = Envolvente(tramos: [TramoAudio(inicio: 0, fin: 4, volumen: 2)], ganancias: [], mapa: mapa)
        for h in ondaConVolumen([fuente], envolvente: fuerte, desde: 0, paso: 1, columnas: 4) { try cerca(h, 1, 1e-9) }
        // Las ganancias de Emparejar también.
        let emp = Envolvente(tramos: [], ganancias: [GananciaVoz(inicio: 0, fin: 4, ganancia: 0.5)], mapa: mapa)
        for h in ondaConVolumen([fuente], envolvente: emp, desde: 0, paso: 1, columnas: 4) { try cerca(h, 0.4, 1e-9) }
        try igual(ondaConVolumen([fuente], envolvente: sin, desde: 0, paso: 1, columnas: 0), [])
    }
}
