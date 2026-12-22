import Foundation
import CoreGraphics

/// RGBA (0 a 255, sin premultiplicar) del píxel (x, y) con origen arriba a la izquierda.
private func pixel(_ img: CGImage, _ x: Int, _ y: Int) -> (r: Double, g: Double, b: Double, a: Double) {
    var px = [UInt8](repeating: 0, count: 4)
    guard let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return (0, 0, 0, 0) }
    ctx.draw(img, in: CGRect(x: -x, y: -(img.height - 1 - y), width: img.width, height: img.height))
    let a = Double(px[3])
    guard a > 0 else { return (0, 0, 0, 0) }
    return (Double(px[0]) * 255 / a, Double(px[1]) * 255 / a, Double(px[2]) * 255 / a, a)
}

func pruebasMarca() {
    prueba("la marca tiene nombre, versión y bundle id estable") {
        try igual(Marca.nombre, "Seer")
        try igual(Marca.version, "1.5.1")
        try igual(Marca.bundleID, "local.grabadora-pantalla")
    }

    prueba("el ícono de la app tiene pupila roja, borde transparente, fondo blanco y contorno de tinta") {
        guard let img = DibujoMarca.iconoApp(lado: 1024) else { throw Falla(description: "sin imagen") }
        try igual(img.width, 1024); try igual(img.height, 1024)
        let p = pixel(img, 512, 512)
        try cerca(p.r, 0xE5, 8); try cerca(p.g, 0x28, 8); try cerca(p.b, 0x1F, 8); try cerca(p.a, 255, 1)
        try cerca(pixel(img, 40, 40).a, 0, 1)
        for (x, y) in [(512, 160), (400, 512)] {
            let c = pixel(img, x, y)
            try esperar(c.r > 225 && c.g > 225 && c.b > 225 && c.a > 250, "(\(x), \(y)) no es casi blanco: \(c)")
        }
        let t = pixel(img, 290, 512)
        try esperar(t.r < 60 && t.g < 60 && t.b < 60 && t.a > 250, "(290, 512) no es tinta: \(t)")
    }

    prueba("el ícono se dibuja en cualquier lado del iconset") {
        for lado in [16, 32, 64, 128, 256, 512] {
            guard let img = DibujoMarca.iconoApp(lado: lado) else { throw Falla(description: "sin imagen de \(lado)") }
            try igual(img.width, lado)
            try esperar(pixel(img, lado / 2, lado / 2).a > 250, "centro transparente en \(lado)")
        }
    }

    prueba("el ojo de la barra mide 24 × 16 por la escala, centro opaco y esquina transparente") {
        guard let img = DibujoMarca.ojoBarra(escala: 2) else { throw Falla(description: "sin imagen") }
        try igual(img.width, 48); try igual(img.height, 32)
        let c = pixel(img, 24, 16)
        try esperar(c.a > 250 && c.r < 5 && c.g < 5 && c.b < 5, "centro no es negro opaco: \(c)")
        try cerca(pixel(img, 2, 2).a, 0, 1)
    }

    prueba("iconoDocumento: hoja vertical blanca, dibujo negro y detalle rojo") {
        guard let img = DibujoMarca.iconoDocumento(lado: 256) else { throw Falla(description: "sin imagen") }
        try igual(img.width, 256); try igual(img.height, 256)
        try cerca(pixel(img, 2, 2).a, 0, 1)
        try cerca(pixel(img, 20, 128).a, 0, 1)
        var blancos = 0, tinta = 0, rojos = 0
        for y in 0..<256 {
            for x in 0..<256 {
                let c = pixel(img, x, y)
                guard c.a > 250 else { continue }
                if c.r > 225 && c.g > 225 && c.b > 225 { blancos += 1 }
                else if c.r < 70 && c.g < 70 && c.b < 70 { tinta += 1 }
                else if c.r > 190 && c.g < 90 && c.b < 90 { rojos += 1 }
            }
        }
        try esperar(blancos > 256 * 256 * 3 / 10, "poco blanco: \(blancos)")
        try esperar(tinta > 256 * 256 * 2 / 100, "poca tinta: \(tinta)")
        try esperar(rojos > 256 * 256 / 200, "poco rojo: \(rojos)")
    }
}
