import Foundation
import CoreImage

/// Una carpeta de grabación de prueba con `pantalla.mov` de 4 s: azul de 0 a 2 y verde de 2 a 4.
private func carpetaConVideo() throws -> URL {
    let c = FileManager.default.temporaryDirectory.appendingPathComponent("seer-miniaturas-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: c, withIntermediateDirectories: true)
    try escribirVideoPrueba(c.appendingPathComponent("pantalla.mov"), ancho: 320, alto: 200,
                            cuadros: [(0, RGBA(r: 0, g: 0, b: 1, a: 1)), (2, RGBA(r: 0, g: 1, b: 0, a: 1))], duracion: 4)
    return c
}

private func centro(_ img: CGImage) -> RGBA {
    colorEn(CIImage(cgImage: img), x: img.width / 2, y: img.height / 2)
}

/// Pide `cuadros` y espera el aviso de cada uno (o 10 s).
private func pedirYEsperar(_ cache: CacheMiniaturas, _ cuadros: [Int], fps: Int = 60) throws {
    let semaforo = DispatchSemaphore(value: 0)
    cache.pedir(cuadros, fps: fps, tolerancia: 1.0 / 120) { _ in semaforo.signal() }
    for _ in cuadros {
        try esperar(semaforo.wait(timeout: .now() + 10) == .success, "las miniaturas no llegaron a tiempo")
    }
}

func pruebasMiniaturas() {
    prueba("cuadro de miniatura") {
        // q = la menor potencia de 2 de segundos >= 3 = 4; t = 5,3 cae en [4, 8), cuyo centro es 6 s = cuadro 360.
        try igual(cuadroMiniatura(t: 5.3, segundosPorMiniatura: 3, fps: 60, duracion: 10), 360)
        // Con 0,001 s por miniatura, q es un cuadro: el centro de [t0, t0 + 1/60) es medio cuadro más allá.
        let a = cuadroMiniatura(t: 5.305, segundosPorMiniatura: 0.001, fps: 60, duracion: 10)
        try igual(a, 318)
        try igual(cuadroMiniatura(t: 5.306, segundosPorMiniatura: 0.001, fps: 60, duracion: 10), a)
        // Dentro de la grabación: si el centro de la celda cae más allá del final, el último cuadro (duración·fps − 1).
        try igual(cuadroMiniatura(t: 9.99, segundosPorMiniatura: 16, fps: 60, duracion: 10), 480)
        try igual(cuadroMiniatura(t: 4.9, segundosPorMiniatura: 16, fps: 60, duracion: 5), 299)
        try igual(cuadroMiniatura(t: -3, segundosPorMiniatura: 1, fps: 60, duracion: 10), 30)
        // Dos tiempos de la misma celda dan el mismo cuadro; tiempos de celdas distintas, cuadros distintos.
        try igual(cuadroMiniatura(t: 4.1, segundosPorMiniatura: 3, fps: 60, duracion: 10),
                  cuadroMiniatura(t: 7.9, segundosPorMiniatura: 3, fps: 60, duracion: 10))
        try esperar(cuadroMiniatura(t: 3.9, segundosPorMiniatura: 3, fps: 60, duracion: 10)
                    != cuadroMiniatura(t: 4.1, segundosPorMiniatura: 3, fps: 60, duracion: 10))
    }

    prueba("celdas de miniaturas") {
        // Todo a la vista, 120 s en 1228 pt de área (1200 pt útiles): 10 pt por segundo, celdas de 86,4 pt.
        var v = VistaLinea(t0: 0, pps: 10, ancho: 1228)
        let todo = celdasMiniatura(vista: v, alto: 54, duracion: 120, fps: 60)
        try igual(todo.count, 14)                               // la grilla termina en la duración: 14 celdas (1209,6 pt)
        try igual(Set(todo.map(\.cuadro)).count, 14)            // ninguna repite el cuadro de su vecina
        try cercaRect(CGRect(x: todo[0].x, y: 0, width: todo[0].ancho, height: 1), CGRect(x: 14, y: 0, width: 86.4, height: 1))
        try esperar(todo.allSatisfy { $0.cuadro >= 0 && $0.cuadro < 7200 })
        // Desplazar la vista no cambia el cuadro de cada celda: la grilla es global.
        v.t0 = 20
        let movida = celdasMiniatura(vista: v, alto: 54, duracion: 120, fps: 60)
        for c in movida { try esperar(todo.first { abs($0.x - (c.x + 200)) < 1e-6 }.map { $0.cuadro == c.cuadro } ?? true) }
        // Una celda cuyo centro cae en el mismo tiempo da el mismo cuadro con otra vista que tenga la misma celda de caché.
        let otra = VistaLinea(t0: 0, pps: 9, ancho: 1228)       // celdas de 9,6 s: q = 8 s, como a 10 pt/s (8,64 s)
        let b = celdasMiniatura(vista: otra, alto: 54, duracion: 120, fps: 60)
        try esperar(b.count >= 13)
        // Fuera de la grabación o sin pps: nada.
        try igual(celdasMiniatura(vista: VistaLinea(t0: 0, pps: 10, ancho: 1228), alto: 54, duracion: 0, fps: 60), [])
        try igual(celdasMiniatura(vista: VistaLinea(t0: 0, pps: 0, ancho: 1228), alto: 54, duracion: 120, fps: 60), [])
    }

    prueba("miniaturas: genera y guarda") {
        let c = try carpetaConVideo()
        defer { try? FileManager.default.removeItem(at: c) }
        let cache = CacheMiniaturas(carpeta: c)
        try esperar(cache.imagen(cuadro: 60, fps: 60) == nil, "no debe generar sola")
        try pedirYEsperar(cache, [60, 180])
        guard let azul = cache.imagen(cuadro: 60, fps: 60), let verde = cache.imagen(cuadro: 180, fps: 60) else {
            throw Falla(description: "faltan las imágenes")
        }
        try cercaColor(centro(azul), RGBA(r: 0, g: 0, b: 1, a: 1), 0.12)
        try cercaColor(centro(verde), RGBA(r: 0, g: 1, b: 0, a: 1), 0.12)
        try igual(azul.height, 108)
        try igual(azul.width, 172)           // 320 × 200 a 108 px de alto (172,8 redondeado hacia abajo)
        let dir = c.appendingPathComponent("cache/miniaturas/108")
        for n in [60, 180] {
            try esperar(FileManager.default.fileExists(atPath: dir.appendingPathComponent("\(n).jpg").path), "falta \(n).jpg")
        }
        try igual(cache.generadas, 2)
        // Lo que ya está no se vuelve a generar.
        try pedirYEsperar(cache, [60])
        try igual(cache.generadas, 2)
    }

    prueba("miniaturas: una segunda caché lee del disco") {
        let c = try carpetaConVideo()
        defer { try? FileManager.default.removeItem(at: c) }
        try pedirYEsperar(CacheMiniaturas(carpeta: c), [60, 180])
        let otra = CacheMiniaturas(carpeta: c)
        guard let azul = otra.imagen(cuadro: 60, fps: 60), let verde = otra.imagen(cuadro: 180, fps: 60) else {
            throw Falla(description: "no leyó del disco")
        }
        try cercaColor(centro(azul), RGBA(r: 0, g: 0, b: 1, a: 1), 0.12)
        try cercaColor(centro(verde), RGBA(r: 0, g: 1, b: 0, a: 1), 0.12)
        try igual(otra.generadas, 0)
    }

    prueba("miniaturas: cerrada la caché, los pedidos no se atienden") {
        let c = try carpetaConVideo()
        defer { try? FileManager.default.removeItem(at: c) }
        let cache = CacheMiniaturas(carpeta: c)
        cache.cerrar()
        let avisos = DispatchSemaphore(value: 0)
        cache.pedir([0, 60], fps: 60, tolerancia: 1.0 / 120) { _ in avisos.signal() }
        try esperar(avisos.wait(timeout: .now() + 1) == .timedOut, "atendió un pedido tras cerrar")
        try igual(cache.generadas, 0)
        try esperar(!FileManager.default.fileExists(atPath: c.appendingPathComponent("cache").path))
    }

    prueba("miniaturas: un archivo dañado se rehace") {
        let c = try carpetaConVideo()
        defer { try? FileManager.default.removeItem(at: c) }
        try pedirYEsperar(CacheMiniaturas(carpeta: c), [60])
        let archivo = c.appendingPathComponent("cache/miniaturas/108/60.jpg")
        try Data("esto no es un jpeg".utf8).write(to: archivo)
        let cache = CacheMiniaturas(carpeta: c)
        try esperar(cache.imagen(cuadro: 60, fps: 60) == nil, "un archivo dañado no es una imagen")
        try pedirYEsperar(cache, [60])
        guard let azul = cache.imagen(cuadro: 60, fps: 60) else { throw Falla(description: "no se rehízo") }
        try cercaColor(centro(azul), RGBA(r: 0, g: 0, b: 1, a: 1), 0.12)
        try igual(cache.generadas, 1)
    }
}
