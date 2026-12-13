import Foundation
import CoreGraphics
import CoreImage
import ImageIO
import UniformTypeIdentifiers

/// PNG sólido por franjas (colores en orden: verticales de izquierda a derecha o, con `horizontales`, de arriba abajo),
/// con alfa opcional.
private func escribirPNG(_ url: URL, ancho: Int, alto: Int, franjas: [RGBA], horizontales: Bool = false) throws {
    guard let ctx = CGContext(data: nil, width: ancho, height: alto, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw Falla(description: "no se pudo crear el contexto") }
    ctx.clear(CGRect(x: 0, y: 0, width: ancho, height: alto))
    let n = franjas.count
    for (i, c) in franjas.enumerated() {
        // Premultiplicado y en sRGB explícito (CGColor(red:...) no siempre es sRGB).
        ctx.setFillColor(CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [c.r * c.a, c.g * c.a, c.b * c.a, c.a])!)
        if horizontales {
            // El contexto tiene el origen abajo: la franja i, contada desde arriba, va de alto - fin a alto - inicio.
            let inicio = alto * i / n, fin = alto * (i + 1) / n
            ctx.fill(CGRect(x: 0, y: alto - fin, width: ancho, height: fin - inicio))
        } else {
            ctx.fill(CGRect(x: ancho * i / n, y: 0, width: ancho * (i + 1) / n - ancho * i / n, height: alto))
        }
    }
    guard let img = ctx.makeImage(),
          let destino = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { throw Falla(description: "no se pudo escribir el PNG") }
    CGImageDestinationAddImage(destino, img, nil)
    if !CGImageDestinationFinalize(destino) { throw Falla(description: "no se pudo cerrar el PNG") }
}

private func carpetaTemporal() throws -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("fondo-motor-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}

private let negro = RGBA(r: 0, g: 0, b: 0, a: 1)
private let blanco = RGBA(r: 1, g: 1, b: 1, a: 1)
private let verdePuro = RGBA(r: 0, g: 1, b: 0, a: 1)
private let rojoPuro = RGBA(r: 1, g: 0, b: 0, a: 1)
private let azulPuro = RGBA(r: 0, g: 0, b: 1, a: 1)

func pruebasFondoMotor() {
    let lienzo = CGSize(width: 384, height: 216)

    prueba("desenfoque: cambia una imagen y no un color") {
        let dir = try carpetaTemporal()
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = dir.appendingPathComponent("mitad.png")
        try escribirPNG(png, ancho: 384, alto: 216, franjas: [negro, blanco])
        let f = Fondo.imagen(ruta: png.path)
        let nitido = colorEn(FondoMotor.imagen(f, desenfoque: 0, lienzo: lienzo, carpeta: dir), x: 192, y: 108)
        try esperar(nitido.r < 0.05 || nitido.r > 0.95, "sin desenfoque debía ser negro o blanco: \(nitido)")
        let suave = colorEn(FondoMotor.imagen(f, desenfoque: 1, lienzo: lienzo, carpeta: dir), x: 192, y: 108)
        try esperar(suave.r > 0.2 && suave.r < 0.8, "con desenfoque debía ser gris: \(suave)")
        let rojo = RGBA(r: 1, g: 0, b: 0, a: 1)
        let c = colorEn(FondoMotor.imagen(.color(rojo), desenfoque: 1, lienzo: lienzo, carpeta: dir), x: 192, y: 108)
        try cercaColor(c, rojo)
    }
    prueba("desenfoque: se ignora en color y degradado") {
        let dir = try carpetaTemporal()
        defer { try? FileManager.default.removeItem(at: dir) }
        let f = Estilo.porDefecto.fondo
        let a = FondoMotor.imagen(f, desenfoque: 0, lienzo: lienzo, carpeta: dir)
        let b = FondoMotor.imagen(f, desenfoque: 1, lienzo: lienzo, carpeta: dir)
        for (x, y) in [(2, 2), (192, 108), (381, 213)] {
            try cercaColor(colorEn(a, x: x, y: y), colorEn(b, x: x, y: y), 1e-3)
        }
    }
    prueba("desenfoque: sin bordes oscuros") {
        let dir = try carpetaTemporal()
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = dir.appendingPathComponent("blanco.png")
        try escribirPNG(png, ancho: 384, alto: 216, franjas: [blanco])
        let img = FondoMotor.imagen(.imagen(ruta: png.path), desenfoque: 1, lienzo: lienzo, carpeta: dir)
        for (x, y) in [(0, 0), (383, 0), (0, 215), (383, 215)] {
            let c = colorEn(img, x: x, y: y)
            try esperar(c.r >= 0.98 && c.g >= 0.98 && c.b >= 0.98, "esquina (\(x), \(y)): \(c)")
        }
    }
    prueba("fondo que falta: se usa el de Seer") {
        let dir = try carpetaTemporal()
        defer { try? FileManager.default.removeItem(at: dir) }
        let esperado = colorEn(FondoMotor.imagen(Estilo.porDefecto.fondo, desenfoque: 0, lienzo: lienzo, carpeta: dir), x: 2, y: 2)
        for f in [Fondo.imagen(ruta: "/no/existe.png"), .galeria(id: "aurora:nada")] {
            let c = colorEn(FondoMotor.imagen(f, desenfoque: 0.5, lienzo: lienzo, carpeta: dir), x: 2, y: 2)
            try cercaColor(c, esperado, 0.03)
        }
        var estilo = Estilo.porDefecto
        estilo.fondo = .imagen(ruta: "/no/existe.png")
        let p = Proyecto(estilo: estilo, zooms: [], camara: [],
                         salida: Salida(ancho: 384, alto: 216, fps: 60, codec: .h264))
        let e = Eventos(anchoPixeles: 1600, altoPixeles: 1000, escala: 1, duracion: 20, pantallaInicio: 0,
                        camaraInicio: nil, muestras: [], clics: [])
        let m = try Motor(proyecto: p, eventos: e, carpeta: dir)
        let pantalla = CIImage(color: CIColor(red: 0, green: 0, blue: 1)).cropped(to: CGRect(x: 0, y: 0, width: 1600, height: 1000))
        try cercaColor(colorEn(m.cuadro(en: 1, pantalla: pantalla, camara: nil), x: 2, y: 2), esperado, 0.03)
    }
    prueba("fondo disponible") {
        let dir = try carpetaTemporal()
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = dir.appendingPathComponent("hay.png")
        try escribirPNG(png, ancho: 8, alto: 8, franjas: [blanco])
        try esperar(FondoMotor.disponible(.color(blanco), carpeta: dir))
        try esperar(FondoMotor.disponible(Estilo.porDefecto.fondo, carpeta: dir))
        try esperar(FondoMotor.disponible(.galeria(id: "noche:seer"), carpeta: dir))
        try esperar(FondoMotor.disponible(.imagen(ruta: png.path), carpeta: dir))
        try esperar(FondoMotor.disponible(.imagen(ruta: "hay.png"), carpeta: dir))
        try esperar(!FondoMotor.disponible(.galeria(id: "x:y"), carpeta: dir))
        try esperar(!FondoMotor.disponible(.imagen(ruta: png.path + ".no"), carpeta: dir))
        try esperar(!FondoMotor.disponible(.imagen(ruta: "no-esta.png"), carpeta: dir))
    }
    prueba("imagen grande: cubre sin deformar") {
        let dir = try carpetaTemporal()
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = dir.appendingPathComponent("tercios.png")
        let l = CGSize(width: 960, height: 540)
        try escribirPNG(png, ancho: 1500, alto: 500, franjas: [rojoPuro, verdePuro, azulPuro])
        let img = FondoMotor.imagen(.imagen(ruta: png.path), desenfoque: 0, lienzo: l, carpeta: dir)
        // Llena el lienzo entero: encajar la deja de 960 × 320, con franjas vacías arriba y abajo. Además `colorEn`
        // cuenta desde la esquina de la imagen, así que sin esto los puntos no se medirían desde la del lienzo.
        try cercaRect(img.extent, CGRect(origin: .zero, size: l))
        // Cubrir la deja de 1620 × 540, centrada: rojo hasta x = 210, verde hasta 750 y azul después.
        try cercaColor(colorEn(img, x: 480, y: 270), verdePuro)
        try cercaColor(colorEn(img, x: 50, y: 270), rojoPuro)
        try cercaColor(colorEn(img, x: 900, y: 270), azulPuro)
        // Estirar deja rojo en (300, 270); arriba, en (480, 5), sigue el verde de cubrir.
        try cercaColor(colorEn(img, x: 300, y: 270), verdePuro)
        try cercaColor(colorEn(img, x: 480, y: 5), verdePuro)
    }
    prueba("imagen alta: cubre sin deformar") {
        let dir = try carpetaTemporal()
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = dir.appendingPathComponent("tercios-alta.png")
        let l = CGSize(width: 960, height: 540)
        try escribirPNG(png, ancho: 500, alto: 1500, franjas: [rojoPuro, verdePuro, azulPuro], horizontales: true)
        let img = FondoMotor.imagen(.imagen(ruta: png.path), desenfoque: 0, lienzo: l, carpeta: dir)
        // Encajar la deja de 180 × 540, con los lados vacíos (y `colorEn` mediría desde x = 390).
        try cercaRect(img.extent, CGRect(origin: .zero, size: l))
        // Cubrir la deja de 960 × 2880, centrada: solo se ve el tercio del medio, verde. Estirar deja rojo arriba.
        try cercaColor(colorEn(img, x: 480, y: 5), verdePuro)
        try cercaColor(colorEn(img, x: 100, y: 270), verdePuro)
    }
    prueba("imagen con transparencia: sobre negro") {
        let dir = try carpetaTemporal()
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = dir.appendingPathComponent("vacia.png")
        try escribirPNG(png, ancho: 64, alto: 64, franjas: [RGBA(r: 0, g: 0, b: 0, a: 0)])
        let img = FondoMotor.imagen(.imagen(ruta: png.path), desenfoque: 0, lienzo: lienzo, carpeta: dir)
        for (x, y) in [(2, 2), (192, 108), (381, 213)] {
            let c = colorEn(img, x: x, y: y)
            try cercaColor(c, negro, 0.01)
            try cerca(c.a, 1, 0.01)
        }
    }
    prueba("imagen: se lee a lo justo") {
        let dir = try carpetaTemporal()
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = dir.appendingPathComponent("grande.png")
        try escribirPNG(png, ancho: 4000, alto: 3000, franjas: [blanco])
        guard let base = FondoMotor.base(.imagen(ruta: png.path), lienzo: CGSize(width: 960, height: 540), carpeta: dir) else {
            throw Falla(description: "no se leyó la imagen")
        }
        try esperar(max(base.width, base.height) <= 962, "mide \(base.width) x \(base.height)")
        try esperar(base.width >= 960 && base.height >= 540, "no cubre: \(base.width) x \(base.height)")
    }
    prueba("fondo base: en caché") {
        let dir = try carpetaTemporal()
        defer { try? FileManager.default.removeItem(at: dir) }
        let l = CGSize(width: 320, height: 180)
        let f = Fondo.galeria(id: "ondas:oceano")
        guard let a = FondoMotor.base(f, lienzo: l, carpeta: dir), let b = FondoMotor.base(f, lienzo: l, carpeta: dir) else {
            throw Falla(description: "no se dibujó")
        }
        try esperar(a === b, "no es el mismo objeto")
    }
    prueba("fondo base: la misma ruta relativa en dos carpetas") {
        let a = try carpetaTemporal(), b = try carpetaTemporal()
        defer { try? FileManager.default.removeItem(at: a); try? FileManager.default.removeItem(at: b) }
        try escribirPNG(a.appendingPathComponent("fondo.png"), ancho: 64, alto: 36, franjas: [rojoPuro])
        try escribirPNG(b.appendingPathComponent("fondo.png"), ancho: 64, alto: 36, franjas: [azulPuro])
        let l = CGSize(width: 64, height: 36)
        guard let ba = FondoMotor.base(.imagen(ruta: "fondo.png"), lienzo: l, carpeta: a),
              let bb = FondoMotor.base(.imagen(ruta: "fondo.png"), lienzo: l, carpeta: b) else {
            throw Falla(description: "no se leyó")
        }
        try esperar(ba !== bb, "las dos carpetas comparten entrada")
        try cercaColor(colorEn(CIImage(cgImage: ba), x: 10, y: 10), rojoPuro)
        try cercaColor(colorEn(CIImage(cgImage: bb), x: 10, y: 10), azulPuro)
    }
    prueba("fondo base: el archivo cambió en su lugar") {
        let dir = try carpetaTemporal()
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = dir.appendingPathComponent("cambia.png")
        let l = CGSize(width: 64, height: 36)
        try escribirPNG(png, ancho: 64, alto: 36, franjas: [rojoPuro])
        guard let antes = FondoMotor.base(.imagen(ruta: png.path), lienzo: l, carpeta: dir) else {
            throw Falla(description: "no se leyó")
        }
        try cercaColor(colorEn(CIImage(cgImage: antes), x: 10, y: 10), rojoPuro)
        try escribirPNG(png, ancho: 64, alto: 36, franjas: [azulPuro])
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 3600)], ofItemAtPath: png.path)
        guard let despues = FondoMotor.base(.imagen(ruta: png.path), lienzo: l, carpeta: dir) else {
            throw Falla(description: "no se leyó la segunda vez")
        }
        try cercaColor(colorEn(CIImage(cgImage: despues), x: 10, y: 10), azulPuro)
    }
}
