import CoreGraphics
import CoreImage
import Foundation

// El filtro que agranda y achica la grabación (`Reescalador`).

/// Una imagen gris de `ancho` × `alto` con el valor (0 a 255) que da `valor(x, y)`, con y desde arriba.
private func imagenGris(_ ancho: Int, _ alto: Int, _ valor: (Int, Int) -> Int) -> CIImage {
    var px = [UInt8](repeating: 255, count: ancho * alto * 4)
    for y in 0..<alto {
        for x in 0..<ancho {
            let v = UInt8(max(0, min(255, valor(x, y))))
            let i = (y * ancho + x) * 4
            px[i] = v; px[i + 1] = v; px[i + 2] = v
        }
    }
    return CIImage(bitmapData: Data(px), bytesPerRow: ancho * 4, size: CGSize(width: ancho, height: alto), format: .RGBA8,
                   colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
}

/// El canal rojo (0 a 255) y el alfa de `rect`, por filas desde arriba.
private func grises(_ img: CIImage, _ rect: CGRect) -> (v: [[Int]], alfa: [[Int]]) {
    let w = Int(rect.width), h = Int(rect.height)
    var px = [UInt8](repeating: 0, count: w * h * 4)
    Motor.contexto().render(img, toBitmap: &px, rowBytes: w * 4, bounds: rect, format: .RGBA8,
                            colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
    var v: [[Int]] = [], a: [[Int]] = []
    for y in 0..<h {
        v.append((0..<w).map { Int(px[(y * w + $0) * 4]) })
        a.append((0..<w).map { Int(px[(y * w + $0) * 4 + 3]) })
    }
    return (v, a)
}

func pruebasReescalador() {
    print("Reescalador")

    prueba("reescalador: al mismo tamaño copia los píxeles, corridos a la posición entera más cercana") {
        let fuente = imagenGris(40, 30) { x, y in (x + y) % 2 == 0 ? 0 : 255 }
        let destino = CGRect(x: 10.4, y: 7.6, width: 40, height: 30)
        let r = Reescalador.aplicar(fuente, recorte: fuente.extent, destino: destino)
        let obtenido = grises(r, CGRect(x: 10, y: 8, width: 40, height: 30)).v
        let esperado = grises(fuente, fuente.extent).v
        try esperar(obtenido == esperado, "el damero de un píxel no llegó igual")
    }

    prueba("reescalador: agrandado al doble y visto a la mitad vuelve a ser el original") {
        // Texto falso: rayas y puntos de un píxel con valores lejos de los extremos (para que la corrección no se recorte).
        let fuente = imagenGris(48, 32) { x, y in
            if y < 16 { return x % 2 == 0 ? 96 : 160 }
            return (x / 3 + y / 2) % 2 == 0 ? 80 : 176
        }
        let destino = CGRect(x: 0, y: 0, width: 96, height: 64)
        let doble = grises(Reescalador.aplicar(fuente, recorte: fuente.extent, destino: destino), destino).v
        let original = grises(fuente, fuente.extent).v
        var peor = 0
        for y in 0..<32 {
            for x in 0..<48 {
                let promedio = Double(doble[2 * y][2 * x] + doble[2 * y][2 * x + 1] + doble[2 * y + 1][2 * x] + doble[2 * y + 1][2 * x + 1]) / 4
                peor = max(peor, Int(abs(promedio - Double(original[y][x])).rounded()))
            }
        }
        try esperar(peor <= 2, "el promedio de cada cuadro de 2 × 2 se aleja \(peor) del píxel original")
        // Sin la corrección, Lanczos solo no lo cumple: por eso existe.
        let sinAfinar = grises(Reescalador.aplicar(fuente, recorte: fuente.extent, destino: destino, afinar: false), destino).v
        var peorSin = 0
        for y in 0..<32 {
            for x in 0..<48 {
                let promedio = Double(sinAfinar[2 * y][2 * x] + sinAfinar[2 * y][2 * x + 1] + sinAfinar[2 * y + 1][2 * x] + sinAfinar[2 * y + 1][2 * x + 1]) / 4
                peorSin = max(peorSin, Int(abs(promedio - Double(original[y][x])).rounded()))
            }
        }
        try esperar(peorSin > 8, "Lanczos solo ya daba el original (\(peorSin)): la prueba no distingue")
    }

    prueba("reescalador: un borde agrandado queda más marcado que con la mezcla de vecinos de Core Image") {
        let fuente = imagenGris(40, 20) { x, _ in x < 20 ? 40 : 215 }
        let destino = CGRect(x: 0, y: 0, width: 60, height: 30)
        func mayorSalto(_ img: CIImage) -> Int {
            let fila = grises(img, destino).v[15]
            return zip(fila, fila.dropFirst()).map { abs($1 - $0) }.max() ?? 0
        }
        let propio = mayorSalto(Reescalador.aplicar(fuente, recorte: fuente.extent, destino: destino))
        let bilineal = mayorSalto(fuente.transformed(by: CGAffineTransform(scaleX: 1.5, y: 1.5)))
        try esperar(propio > bilineal + 20, "salto propio \(propio), bilineal \(bilineal)")
    }

    prueba("reescalador: la posición es exacta, con decimales") {
        // Una columna clara en x = 10 (su centro, en 10,5). Con el recorte empezando en 0,25 y al triple, cae en (10,5 - 0,25) · 3.
        let fuente = imagenGris(40, 12) { x, _ in x == 10 ? 220 : 40 }
        let destino = CGRect(x: 0, y: 0, width: 90, height: 30)
        let r = Reescalador.aplicar(fuente, recorte: CGRect(x: 0.25, y: 1, width: 30, height: 10), destino: destino, afinar: false)
        let fila = grises(r, destino).v[15]
        var suma = 0.0, peso = 0.0
        for (x, v) in fila.enumerated() { let p = Double(max(0, v - 40)); suma += p * (Double(x) + 0.5); peso += p }
        try cerca(suma / peso, (10.5 - 0.25) * 3, 0.08)
    }

    prueba("reescalador: al reducir promedia, también a menos de la mitad") {
        let fuente = imagenGris(160, 120) { x, _ in x % 2 == 0 ? 0 : 255 }
        for factor in [0.5, 0.25, 0.8] {
            let destino = CGRect(x: 0, y: 0, width: 160 * factor, height: 120 * factor)
            let v = grises(Reescalador.aplicar(fuente, recorte: fuente.extent, destino: destino), destino).v
            let centro = v[Int(destino.height) / 2][8..<(Int(destino.width) - 8)]
            let minimo = centro.min() ?? 0, maximo = centro.max() ?? 255
            // Las rayas de un píxel no caben en la salida: tiene que quedar un gris parejo, no rayas nuevas.
            try esperar(maximo - minimo <= (factor == 0.8 ? 70 : 12), "a \(factor): de \(minimo) a \(maximo)")
            try esperar(minimo > 90 && maximo < 165 || factor == 0.8, "a \(factor): de \(minimo) a \(maximo)")
        }
    }

    prueba("reescalador: al reducir a un quinto, cada mitad promedia sus cuatro píxeles") {
        // Rayas de 3 píxeles reducidas a un quinto: no caben en la salida. Con dos mitades bien hechas (el promedio de cada
        // cuadro de 4 × 4) queda un resto de a lo más ±56; si Core Image las juntara en un solo paso que lee 2 de cada 4
        // píxeles, el resto sería el doble y la cámara chica titilaría.
        let fuente = imagenGris(600, 200) { x, _ in (x / 3) % 2 == 0 ? 0 : 255 }
        let destino = CGRect(x: 0, y: 0, width: 120, height: 40)
        let fila = grises(Reescalador.aplicar(fuente, recorte: fuente.extent, destino: destino), destino).v[20][6..<114]
        let minimo = fila.min() ?? 0, maximo = fila.max() ?? 255
        try esperar(minimo >= 60 && maximo <= 195, "de \(minimo) a \(maximo)")
    }

    prueba("reescalador: la corrección entra de a poco, sin salto al empezar un zoom") {
        // A 1,03 veces la corrección casi no cambia el resultado (antes entraba entera a partir de 1,02 y el contraste de
        // los bordes saltaba un 6 % de un cuadro al siguiente); al doble sí lo cambia.
        let fuente = imagenGris(200, 40) { x, _ in (x / 5) % 2 == 0 ? 60 : 200 }
        let destino = CGRect(x: 0, y: 0, width: 200, height: 40)
        func contraste(_ escala: Double, afinar: Bool) -> Double {
            let recorte = CGRect(x: 100 - 100 / escala, y: 20 - 20 / escala, width: 200 / escala, height: 40 / escala)
            let fila = grises(Reescalador.aplicar(fuente, recorte: recorte, destino: destino, afinar: afinar), destino).v[20]
            return Double(zip(fila, fila.dropFirst()).map { abs($1 - $0) }.reduce(0, +)) / Double(fila.count - 1)
        }
        let cerca = contraste(1.03, afinar: true) / contraste(1.03, afinar: false)
        try esperar(abs(cerca - 1) < 0.01, "a 1,03 la corrección cambia el contraste \(cerca) veces")
        let lejos = contraste(2.5, afinar: true) / contraste(2.5, afinar: false)
        try esperar(lejos > 1.03, "a 2,5 la corrección cambia el contraste solo \(lejos) veces")
    }

    prueba("reescalador: cubre los píxeles enteros del destino aunque tenga decimales") {
        let fuente = imagenGris(40, 30) { _, _ in 128 }
        let destino = CGRect(x: 3.3, y: 2.7, width: 61.4, height: 46.1)
        let r = Reescalador.aplicar(fuente, recorte: fuente.extent, destino: destino)
        try cercaRect(r.extent, destino.integral)
        let a = grises(r, destino.integral)
        try esperar(a.alfa.allSatisfy { $0.allSatisfy { $0 == 255 } }, "hay píxeles transparentes en el borde")
        try esperar(a.v.allSatisfy { $0.allSatisfy { abs($0 - 128) <= 2 } }, "un gris parejo no quedó parejo")
    }

    prueba("reescalador: el camino de respaldo da casi lo mismo") {
        let fuente = imagenGris(60, 40) { x, y in 128 + Int(60 * sin(Double(x) / 4) * cos(Double(y) / 5)) }
        let destino = CGRect(x: 0, y: 0, width: 90, height: 60)
        let propio = grises(Reescalador.aplicar(fuente, recorte: fuente.extent, destino: destino, afinar: false), destino).v
        Reescalador.soloRespaldo = true
        defer { Reescalador.soloRespaldo = false }
        let respaldo = grises(Reescalador.aplicar(fuente, recorte: fuente.extent, destino: destino), destino).v
        var suma = 0, n = 0
        for y in 6..<54 { for x in 6..<84 { suma += abs(propio[y][x] - respaldo[y][x]); n += 1 } }
        try esperar(Double(suma) / Double(n) < 3, "diferencia media \(Double(suma) / Double(n))")
    }

    prueba("reescalador: medidas vacías o sin sentido no rompen nada") {
        let fuente = imagenGris(8, 8) { _, _ in 100 }
        try esperar(Reescalador.aplicar(fuente, recorte: .zero, destino: CGRect(x: 0, y: 0, width: 8, height: 8)).extent.isEmpty)
        try esperar(Reescalador.aplicar(fuente, recorte: fuente.extent, destino: CGRect(x: 0, y: 0, width: 0, height: 8)).extent.isEmpty)
        let raro = CGRect(x: 0, y: 0, width: Double.nan, height: 8)
        try esperar(Reescalador.aplicar(fuente, recorte: fuente.extent, destino: raro).extent.isEmpty)
    }
}
