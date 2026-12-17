import Foundation
import CoreGraphics

/// RGBA premultiplicado (0 a 1) de todos los píxeles de la imagen, por filas de arriba hacia abajo.
private func pixeles(_ img: CGImage) -> [Double] {
    let w = img.width, h = img.height
    var datos = [UInt8](repeating: 0, count: w * h * 4)
    datos.withUnsafeMutableBytes { buf in
        let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    return datos.map { Double($0) / 255 }
}

private func dibujoDe(_ clave: String) -> DibujoCursor {
    let partes = clave.split(separator: "/").map(String.init)
    return CatalogoCursores.familia(partes[0]).dibujos.first { $0.id == partes[1] }!
}

private func dibujosTodos() -> [DibujoCursor] { CatalogoCursores.familias.flatMap { $0.dibujos } }

func pruebasCursores() {
    prueba("arte: tamaño y punta") {
        let c = ArteCursor.imagen(dibujoDe("clasico/flecha"), escala: 2.3)
        try igual(c.imagen.width, 80)
        try igual(c.imagen.height, 80)
        try cerca(c.punta.x, 25, 0.01)
        try cerca(c.punta.y, 18, 0.01)
    }
    prueba("arte: la flecha mide como hoy") {
        // El suavizado en los vértices agudos y la columna parcial del borde quitan 2 o 3 px constantes a
        // cualquier escala (46 x 77 a 4x, 94 x 158 a 8x); un error de escala sería proporcional y fallaría a 8x.
        for (escala, ancho, alto) in [(4.0, 48.0, 80.0), (8.0, 96.0, 160.0)] {
            let c = ArteCursor.imagen(dibujoDe("clasico/flecha"), escala: escala)
            let p = pixeles(c.imagen), w = c.imagen.width
            var minX = Int.max, minY = Int.max, maxX = -1, maxY = -1
            for i in 0..<(p.count / 4) where p[i * 4 + 3] > 0.9 && p[i * 4] < 0.1 {
                let x = i % w, y = i / w
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
            try cerca(Double(maxX - minX + 1), ancho, 4)
            try cerca(Double(maxY - minY + 1), alto, 4)
            try cerca(Double(minX), c.punta.x, 2)
            try cerca(Double(minY), c.punta.y, 2)
        }
    }
    prueba("arte: como en la maqueta") {
        let ruta = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Datos/cursores-maqueta.json")
        guard let datos = try? Data(contentsOf: ruta),
              let raiz = (try? JSONSerialization.jsonObject(with: datos)) as? [String: Any],
              let lado = raiz["lado"] as? Int, let n = raiz["celdas"] as? Int,
              let todos = raiz["dibujos"] as? [String: [[Double]]] else { throw Falla(description: "no pude leer cursores-maqueta.json") }
        try igual(todos.count, 31)
        let ladoCelda = lado / n
        for (clave, esperadas) in todos.sorted(by: { $0.key < $1.key }) {
            let img = ArteCursor.icono(dibujoDe(clave), ladoPixeles: lado)
            let p = pixeles(img)
            var buenas = 0, peor = 0.0, peorCelda = 0, peorObtenida = [Double]()
            for celda in 0..<(n * n) {
                var suma = [0.0, 0, 0, 0]
                for dy in 0..<ladoCelda { for dx in 0..<ladoCelda {
                    let x = (celda % n) * ladoCelda + dx, y = (celda / n) * ladoCelda + dy
                    for k in 0..<4 { suma[k] += p[(y * lado + x) * 4 + k] }
                } }
                let obtenida = suma.map { $0 / Double(ladoCelda * ladoCelda) }
                let d = (0..<4).map { abs(obtenida[$0] - esperadas[celda][$0]) }.max()!
                if d <= 0.05 { buenas += 1 }
                if d > peor { peor = d; peorCelda = celda; peorObtenida = obtenida }
            }
            let fraccion = Double(buenas) / Double(n * n)
            if fraccion < 0.95 || peor > 0.12 {
                throw Falla(description: "\(clave): peor celda \(peorCelda), esperado \(esperadas[peorCelda]), obtenido \(peorObtenida), "
                            + "max \(String(format: "%.3f", peor)), celdas <= 0,05: \(String(format: "%.1f", fraccion * 100)) %")
            }
        }
    }
    prueba("arte: la punta cae sobre el dibujo") {
        for d in dibujosTodos() {
            let c = ArteCursor.imagen(d, escala: 4)
            let p = pixeles(c.imagen), w = c.imagen.width, h = c.imagen.height
            var ok = false
            let px = Int(c.punta.x.rounded()), py = Int(c.punta.y.rounded())
            for y in max(0, py - 3)...min(h - 1, py + 3) { for x in max(0, px - 3)...min(w - 1, px + 3) {
                if p[(y * w + x) * 4 + 3] > 0.5 { ok = true }
            } }
            try esperar(ok, "\(d.clave): la punta queda en el aire")
        }
    }
    prueba("arte: en caché") {
        let d = dibujoDe("clasico/mano")
        let a = ArteCursor.imagen(d, escala: 3).imagen
        try esperar(ArteCursor.imagen(d, escala: 3).imagen === a)
        try esperar(ArteCursor.imagen(d, escala: 2).imagen !== a)
        let i = ArteCursor.icono(d, ladoPixeles: 40)
        try esperar(ArteCursor.icono(d, ladoPixeles: 40) === i)
        try igual(i.width, 40)
    }
    prueba("ícono sin sombra: el mismo dibujo, sin el borrón gris alrededor") {
        // A un píxel por unidad la sombra del cursor es un halo de píxeles a medias; el panel lo pide sin ella.
        let d = dibujoDe("clasico/flecha")
        let con = ArteCursor.icono(d, ladoPixeles: 32), sin = ArteCursor.icono(d, ladoPixeles: 32, sombra: false)
        try esperar(con !== sin)
        try igual(sin.width, 32)
        func tenues(_ img: CGImage) -> Int { let p = pixeles(img); return (0..<(32 * 32)).filter { p[$0 * 4 + 3] > 0.01 && p[$0 * 4 + 3] < 0.5 }.count }
        func llenos(_ img: CGImage) -> Int { let p = pixeles(img); return (0..<(32 * 32)).filter { p[$0 * 4 + 3] > 0.9 }.count }
        try esperar(tenues(sin) < tenues(con) / 2, "píxeles a medias: \(tenues(sin)) sin sombra, \(tenues(con)) con ella")
        try esperar(abs(llenos(sin) - llenos(con)) <= llenos(con) / 20, "el dibujo cambió: \(llenos(sin)) contra \(llenos(con))")
    }
    prueba("ícono calzado: el mismo dibujo con sus bordes rectos sobre la grilla de píxeles") {
        /// El contraste entre píxeles vecinos (lo que maximiza el calce).
        func saltos(_ img: CGImage) -> Double {
            let p = pixeles(img), w = img.width, h = img.height
            var s = 0.0
            for y in 0..<h {
                for x in 0..<w {
                    for c in 0..<4 {
                        let i = (y * w + x) * 4 + c
                        if x + 1 < w { s += (p[i] - p[i + 4]) * (p[i] - p[i + 4]) }
                        if y + 1 < h { s += (p[i] - p[i + w * 4]) * (p[i] - p[i + w * 4]) }
                    }
                }
            }
            return s
        }
        func llenos(_ img: CGImage) -> Int { let p = pixeles(img); return (0..<(32 * 32)).filter { p[$0 * 4 + 3] > 0.9 }.count }
        // La flecha tiene un canto vertical: calzada gana contraste y sigue siendo la misma flecha.
        let flecha = dibujoDe("blanco/flecha")
        let suelta = ArteCursor.icono(flecha, ladoPixeles: 32, sombra: false)
        let calzada = ArteCursor.icono(flecha, ladoPixeles: 32, sombra: false, calzado: true)
        try igual(calzada.width, 32)
        try esperar(saltos(calzada) > saltos(suelta) * 1.1, "contraste: \(saltos(calzada)) calzada, \(saltos(suelta)) suelta")
        try esperar(abs(llenos(calzada) - llenos(suelta)) <= llenos(suelta) / 10, "el dibujo cambió: \(llenos(calzada)) contra \(llenos(suelta))")
        // Nunca pierde: en todo el catálogo queda igual o con más contraste.
        for f in CatalogoCursores.familias {
            for d in f.dibujos {
                let a = ArteCursor.icono(d, ladoPixeles: 32, sombra: false), b = ArteCursor.icono(d, ladoPixeles: 32, sombra: false, calzado: true)
                try esperar(saltos(b) >= saltos(a), "\(d.clave) perdió contraste al calzarlo")
            }
        }
        // De la caché, y sin mezclarse con el suelto.
        try esperar(ArteCursor.icono(flecha, ladoPixeles: 32, sombra: false, calzado: true) === calzada)
        try esperar(ArteCursor.icono(flecha, ladoPixeles: 32, sombra: false) === suelta)
    }
    prueba("anillo hueco") {
        let a = ArteCursor.anillo(escala: 2)
        try igual(alfaEn(a, x: a.width / 2, y: a.height / 2), 0)
        try esperar(alfaEn(a, x: a.width / 2, y: 2) > 0.3)
    }
    prueba("arte: un dibujo que no se interpreta usa la flecha del Clásico") {
        let roto = DibujoCursor(familia: "prueba", id: "roto", nombre: "Roto", punta: CGPoint(x: 20, y: 20),
                                svg: "<circle r=\"2\"/>")
        let flecha = DatosCatalogo.respaldo.familias[0].dibujos[0]
        let a = ArteCursor.imagen(roto, escala: 4), b = ArteCursor.imagen(flecha, escala: 4)
        try igual(pixeles(a.imagen), pixeles(b.imagen))
        try igual(a.punta, b.punta)
        try igual(pixeles(ArteCursor.icono(roto, ladoPixeles: 48)), pixeles(ArteCursor.icono(flecha, ladoPixeles: 48)))
    }
    prueba("onda: el aro tiene grosor fijo") {
        /// El grosor (px) y el centro (px desde el centro de la imagen) de la banda del lado derecho de la fila central.
        func banda(_ radio: Double) -> (grosor: Int, centro: Double) {
            let img = ArteCursor.aroOnda(radio: radio, escala: 2)
            let p = pixeles(img), w = img.width, y = img.height / 2
            let fila = (0..<w).map { p[(y * w + $0) * 4 + 3] }
            let maximo = fila.max() ?? 0
            let xs = (w / 2..<w).filter { fila[$0] >= maximo / 2 }
            return (xs.count, (xs.map { Double($0) + 0.5 }.reduce(0, +) / Double(max(xs.count, 1))) - Double(w) / 2)
        }
        let chico = banda(4.5), grande = banda(19.5)
        for b in [chico, grande] { try esperar((2...4).contains(b.grosor), "grosor \(b.grosor) px") }
        try esperar(abs(chico.grosor - grande.grosor) <= 1, "el grosor cambia con el radio")
        try cerca(chico.centro, 4.5 * 2, 1)
        try cerca(grande.centro, 19.5 * 2, 1)
        try esperar(ArteCursor.aroOnda(radio: 4.5, escala: 2) === ArteCursor.aroOnda(radio: 4.6, escala: 2), "se redondea a 0,25 pt")
    }
    prueba("onda: los radios") {
        let ini = ArteCursor.radiosOnda(progreso: 0), fin = ArteCursor.radiosOnda(progreso: 1)
        try cerca(ini.disco, 6, 1e-12); try cerca(ini.aro, 4.5, 1e-12)
        try cerca(fin.disco, 34.5, 1e-12); try cerca(fin.aro, 19.5, 1e-12)
        try cerca(ArteCursor.radiosOnda(progreso: 0.5).disco, 1.5 * (4 + 19 * 0.875), 1e-12)
    }
}
