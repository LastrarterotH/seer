import Foundation
import CoreGraphics

/// El color del píxel (x, y) de una CGImage, origen arriba a la izquierda.
private func colorCG(_ img: CGImage, _ x: Int, _ y: Int) -> RGBA {
    var px = [UInt8](repeating: 0, count: 4)
    let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(img, in: CGRect(x: -x, y: -(img.height - 1 - y), width: img.width, height: img.height))
    return RGBA(r: Double(px[0]) / 255, g: Double(px[1]) / 255, b: Double(px[2]) / 255, a: Double(px[3]) / 255)
}

private func diferencia(_ a: RGBA, _ b: RGBA) -> Double { max(abs(a.r - b.r), abs(a.g - b.g), abs(a.b - b.b)) }

/// La mayor diferencia de color entre dos miniaturas en la zona dada.
private func mayorDiferencia(_ a: CGImage, _ b: CGImage, xs: ClosedRange<Int>, ys: ClosedRange<Int>) -> Double {
    var m = 0.0
    for y in ys { for x in xs { m = max(m, diferencia(colorCG(a, x, y), colorCG(b, x, y))) } }
    return m
}

private func estilo(fondo: Fondo = .color(RGBA(r: 1, g: 0, b: 0, a: 1)), cursor: String = "clasico", oculto: Bool = false) -> Estilo {
    var e = Estilo.porDefecto
    e.fondo = fondo
    e.cursor.nombre = cursor
    e.cursor.oculto = oculto
    return e
}

func pruebasMiniaturaEstilo() {
    let carpeta = URL(fileURLWithPath: NSTemporaryDirectory())
    let rojo = RGBA(r: 1, g: 0, b: 0, a: 1)

    prueba("miniatura: tamaño y fondo") {
        guard let img = MiniaturaEstilo.imagen(estilo(), carpeta: carpeta) else { throw Falla(description: "sin imagen") }
        try igual(img.width, 184)
        try igual(img.height, 116)
        try cercaColor(colorCG(img, 2, 2), rojo)
    }
    prueba("miniatura: la pantalla") {
        guard let img = MiniaturaEstilo.imagen(estilo(), carpeta: carpeta) else { throw Falla(description: "sin imagen") }
        try cercaColor(colorCG(img, 60, 80), RGBA(r: 0xF6 / 255.0, g: 0xF7 / 255.0, b: 0xFA / 255.0, a: 1))
    }
    prueba("miniatura: se ve el cursor") {
        guard let con = MiniaturaEstilo.imagen(estilo(cursor: "clasico"), carpeta: carpeta),
              let sin = MiniaturaEstilo.imagen(estilo(cursor: "clasico", oculto: true), carpeta: carpeta)
        else { throw Falla(description: "sin imagen") }
        let cerca = mayorDiferencia(con, sin, xs: 84...106, ys: 46...70)
        try esperar(cerca > 0.2, "el cursor no se ve: diferencia \(cerca)")
        // Lejos del cursor y de la cámara (la barra superior de la pantalla y su esquina izquierda) son iguales.
        try esperar(mayorDiferencia(con, sin, xs: 20...70, ys: 30...100) < 0.01, "difieren lejos del cursor")
    }
    prueba("miniatura: la cámara con su borde") {
        func rojoDominante(_ c: RGBA) -> Bool { c.r > 0.6 && c.g < 0.3 && c.b < 0.3 }
        func hayRojo(_ color: RGBA) throws -> Bool {
            var e = estilo(fondo: .color(RGBA(r: 0.2, g: 0.2, b: 0.2, a: 1)))
            e.camara.forma = .cuadrado
            e.camara.borde = 16
            e.camara.colorBorde = color
            guard let img = MiniaturaEstilo.imagen(e, carpeta: carpeta) else { throw Falla(description: "sin imagen") }
            for y in (img.height - 30)..<img.height { for x in (img.width - 30)..<img.width where rojoDominante(colorCG(img, x, y)) { return true } }
            return false
        }
        let conRojo = try hayRojo(RGBA(r: 1, g: 0, b: 0, a: 1))
        let conBlanco = try hayRojo(RGBA(r: 1, g: 1, b: 1, a: 1))
        try esperar(conRojo, "no se ve el borde rojo de la cámara")
        try esperar(!conBlanco, "con borde blanco no debía haber rojo")
    }
    prueba("fondo base: sin caché") {
        let lienzo = CGSize(width: 184, height: 116)
        let f = Fondo.galeria(id: "noche:seer")
        guard let a = FondoMotor.base(f, lienzo: lienzo, carpeta: carpeta, cache: false),
              let b = FondoMotor.base(f, lienzo: lienzo, carpeta: carpeta, cache: false),
              let c = FondoMotor.base(f, lienzo: lienzo, carpeta: carpeta, cache: true),
              let d = FondoMotor.base(f, lienzo: lienzo, carpeta: carpeta, cache: true)
        else { throw Falla(description: "sin fondo") }
        try esperar(a !== b, "sin caché devolvió el mismo objeto")
        try esperar(c === d, "con caché devolvió objetos distintos")
    }
    prueba("resumen de un estilo") {
        try igual(resumenEstilo(Estilo.porDefecto), "Degradado · Clásico · cámara círculo")
        var e = Estilo.porDefecto
        e.fondo = .galeria(id: "aurora:lavanda")
        e.cursor.nombre = "aula"; e.cursor.variante = "lapiz"
        e.camara.forma = .cuadrado
        try igual(resumenEstilo(e), "Lavanda · Aula lápiz · cámara cuadrado")
        e.fondo = .color(RGBA(r: 0x1C / 255.0, g: 0x1C / 255.0, b: 0x22 / 255.0, a: 1))
        e.cursor.nombre = "color"; e.cursor.variante = "rojo"
        e.camara.forma = .redondeado
        try igual(resumenEstilo(e), "Color #1C1C22 · Color · cámara rectángulo")
        e.fondo = .imagen(ruta: "fondo.png")
        try esperar(resumenEstilo(e).hasPrefix("Imagen · "), resumenEstilo(e))
    }
    prueba("resumen de un estilo: la marca en el nombre de la variante conserva su mayúscula") {
        var e = Estilo.porDefecto
        e.fondo = .galeria(id: "aurora:lavanda")
        e.cursor.nombre = "tecnomante"; e.cursor.variante = "ojo"
        try igual(resumenEstilo(e), "Lavanda · Tecnomante ojo de Seer · cámara círculo")
    }
    prueba("resumen de un estilo: galería sin nombre y variantes") {
        var e = Estilo.porDefecto
        e.fondo = .galeria(id: "nada:nada")
        try igual(resumenEstilo(e), "Galería · Clásico · cámara círculo")
        e.fondo = .galeria(id: "aurora:lavanda")
        e.cursor.nombre = "senales"; e.cursor.variante = "lupa"
        try igual(resumenEstilo(e), "Lavanda · Señales lupa · cámara círculo")
        e.cursor.variante = "no-existe"
        try igual(resumenEstilo(e), "Lavanda · Señales lupa · cámara círculo")
        e.cursor.nombre = "tecnomante"; e.cursor.variante = "espada"
        try igual(resumenEstilo(e), "Lavanda · Tecnomante espada · cámara círculo")
    }
    prueba("miniatura de estilo: sin caché del fondo") {
        // "ondas:rosa" a 184 × 116 no lo pide ninguna otra prueba (la de "fondo base: sin caché" usa "noche:seer").
        let f = Fondo.galeria(id: "ondas:rosa")
        let lienzo = CGSize(width: MiniaturaEstilo.ancho, height: MiniaturaEstilo.alto)
        try esperar(!FondoMotor.enCache(f, lienzo: lienzo, carpeta: carpeta), "ya estaba en la caché antes de la prueba")
        var e = Estilo.porDefecto
        e.fondo = f
        guard MiniaturaEstilo.imagen(e, carpeta: carpeta) != nil else { throw Falla(description: "sin imagen") }
        try esperar(!FondoMotor.enCache(f, lienzo: lienzo, carpeta: carpeta), "la miniatura dejó su fondo en la caché")
        guard FondoMotor.base(f, lienzo: lienzo, carpeta: carpeta, cache: true) != nil else { throw Falla(description: "sin fondo") }
        try esperar(FondoMotor.enCache(f, lienzo: lienzo, carpeta: carpeta), "el control no quedó en la caché")
    }
}
