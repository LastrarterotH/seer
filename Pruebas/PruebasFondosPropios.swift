import Foundation
import CoreGraphics

/// Los bytes RGBA (sRGB, 8 bits, sin premultiplicar porque los fondos son opacos) de una imagen, fila por fila desde arriba.
private func bytesRGBA(_ img: CGImage) -> [UInt8] {
    let ancho = img.width, alto = img.height
    var px = [UInt8](repeating: 0, count: ancho * alto * 4)
    px.withUnsafeMutableBytes { b in
        let ctx = CGContext(data: b.baseAddress, width: ancho, height: alto, bitsPerComponent: 8, bytesPerRow: ancho * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: ancho, height: alto))
    }
    return px
}

/// La media de color (0 a 1) de cada celda de `lado` × `lado` px, por filas de arriba hacia abajo.
private func mediasPorCelda(_ img: CGImage, lado: Int) -> [[Double]] {
    let px = bytesRGBA(img)
    let ancho = img.width
    var medias: [[Double]] = []
    for cy in 0..<(img.height / lado) {
        for cx in 0..<(ancho / lado) {
            var suma = [0.0, 0.0, 0.0]
            for y in (cy * lado)..<((cy + 1) * lado) {
                for x in (cx * lado)..<((cx + 1) * lado) {
                    let i = (y * ancho + x) * 4
                    for k in 0..<3 { suma[k] += Double(px[i + k]) }
                }
            }
            medias.append(suma.map { $0 / Double(lado * lado) / 255 })
        }
    }
    return medias
}

private struct HuellaMaqueta: Decodable {
    let ancho, alto, celdasX, celdasY: Int
    let fondos: [String: [[Double]]]
}

private func huellaMaqueta() throws -> HuellaMaqueta {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Datos/fondos-maqueta.json")
    return try JSONDecoder().decode(HuellaMaqueta.self, from: Data(contentsOf: url))
}

func pruebasFondosPropios() {
    prueba("fondos propios: los 24 de la maqueta") {
        try igual(FondosPropios.todos.count, 24)
        for c in CategoriaPropia.allCases { try igual(FondosPropios.todos.filter { $0.categoria == c }.count, 8) }
        try igual(FondosPropios.buscar("aurora:citrico")?.nombre, "Cítrico")
        try igual(FondosPropios.buscar("aurora:indigo")?.nombre, "Índigo")
        try igual(FondosPropios.buscar("ondas:oceano")?.nombre, "Océano")
        try igual(FondosPropios.buscar("noche:ambar")?.nombre, "Ámbar")
        try esperar(FondosPropios.buscar("noche:nada") == nil)
    }
    prueba("fondos propios: el aleatorio de la maqueta") {
        var r = AleatorioMaqueta(semilla: 3)
        try cerca(r.siguiente(), 0.237230630126, 1e-12)
        try cerca(r.siguiente(), 0.550678204047, 1e-12)
        try cerca(r.siguiente(), 0.873658576980, 1e-12)
    }
    prueba("fondos propios: siempre iguales") {
        for id in ["noche:seer", "aurora:amanecer"] {
            guard let a = FondosPropios.imagen(id, ancho: 640, alto: 360),
                  let b = FondosPropios.imagen(id, ancho: 640, alto: 360)
            else { throw Falla(description: "\(id) no se dibujó") }
            try esperar(bytesRGBA(a) == bytesRGBA(b), "\(id) cambió entre dos llamadas")
        }
    }
    prueba("fondos propios: como en la maqueta") {
        let huella = try huellaMaqueta()
        try igual(huella.fondos.count, 24)
        var problemas: [String] = []
        for id in huella.fondos.keys.sorted() {
            guard let img = FondosPropios.imagen(id, ancho: huella.ancho, alto: huella.alto, grano: false) else {
                problemas.append("\(id): no se dibujó"); continue
            }
            let esperadas = huella.fondos[id]!
            let obtenidas = mediasPorCelda(img, lado: huella.ancho / huella.celdasX)
            try igual(obtenidas.count, esperadas.count)
            // Todas las celdas deben cumplir. Noche tolera más por el suavizado de sus curvas finas, que Skia y
            // Core Graphics no hacen idéntico; Aurora y Ondas salen casi exactas.
            let tope = id.hasPrefix("noche:") ? 0.06 : 0.015
            var fuera: [(celda: Int, diferencia: Double)] = []
            for k in 0..<esperadas.count {
                let d = (0..<3).map { abs(obtenidas[k][$0] - esperadas[k][$0]) }.max()!
                if d > tope { fuera.append((k, d)) }
            }
            if let peor = fuera.max(by: { $0.diferencia < $1.diferencia }) {
                let fmt = { (v: [Double]) in v.map { String(format: "%.3f", $0) }.joined(separator: ", ") }
                problemas.append("\(id): \(fuera.count) celdas pasan el tope \(tope); la peor es la celda \(peor.celda) "
                                 + "con diferencia \(String(format: "%.3f", peor.diferencia)) "
                                 + "(esperaba [\(fmt(esperadas[peor.celda]))], obtuve [\(fmt(obtenidas[peor.celda]))])")
            }
        }
        if !problemas.isEmpty { throw Falla(description: "\n        " + problemas.joined(separator: "\n        ")) }
    }
    prueba("fondos propios: el grano no cambia el tono") {
        guard let con = FondosPropios.imagen("aurora:glaciar", ancho: 640, alto: 360),
              let sin = FondosPropios.imagen("aurora:glaciar", ancho: 640, alto: 360, grano: false)
        else { throw Falla(description: "aurora:glaciar no se dibujó") }
        let a = mediasPorCelda(con, lado: 40), b = mediasPorCelda(sin, lado: 40)
        try esperar(bytesRGBA(con) != bytesRGBA(sin), "el grano no se pintó")
        for k in 0..<3 {
            let ma = a.map { $0[k] }.reduce(0, +) / Double(a.count)
            let mb = b.map { $0[k] }.reduce(0, +) / Double(b.count)
            try cerca(ma, mb, 0.01)
        }
    }
}
