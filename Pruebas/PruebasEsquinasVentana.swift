import Foundation
import CoreGraphics
import CoreImage

/// Una foto de ventana: rectángulo redondeado (esquinas de `radio` píxeles) azul, sobre transparente o sobre `fondo`.
func fotoVentana(ancho: Int, alto: Int, radio: Double, fondo: CGColor? = nil) -> CGImage {
    let ctx = CGContext(data: nil, width: ancho, height: alto, bitsPerComponent: 8, bytesPerRow: ancho * 4,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    if let f = fondo { ctx.setFillColor(f); ctx.fill(CGRect(x: 0, y: 0, width: ancho, height: alto)) }
    ctx.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
    ctx.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: ancho, height: alto), cornerWidth: radio, cornerHeight: radio,
                       transform: nil))
    ctx.fillPath()
    return ctx.makeImage()!
}

private func medida(_ e: EsquinaVentana?) throws -> EsquinaVentana {
    guard let e else { throw Falla(description: "no midió la esquina") }
    return e
}

func pruebasEsquinasVentana() {
    prueba("esquina de ventana: mide el radio y la forma de una esquina redondeada") {
        let e = try medida(medirEsquinaVentana(foto: fotoVentana(ancho: 400, alto: 260, radio: 30)))
        try cerca(e.radio, 30, 1.5)
        try esperar((30...34).contains(e.lado), "lado \(e.lado)")
        try igual(e.alfa.count, e.lado * e.lado)
        try igual(e.alfa[0], 0)                                       // la punta, transparente
        try igual(e.alfa[(e.lado - 1) * e.lado + e.lado - 1], 255)    // hacia adentro, opaca
    }

    prueba("esquina de ventana: una ventana sin esquinas redondeadas no deja nada que medir") {
        try esperar(medirEsquinaVentana(foto: fotoVentana(ancho: 400, alto: 260, radio: 0)) == nil)
        try esperar(medirEsquinaVentana(ancho: 3, alto: 3) { _, _ in 0 } == nil, "muy chica")
    }

    prueba("esquina de ventana: junta las cuatro esquinas y gana la más transparente") {
        // Solo la esquina de abajo a la derecha está recortada (un triángulo).
        let e = try medida(medirEsquinaVentana(ancho: 200, alto: 100) { x, y in
            x >= 190 && y >= 90 && (x - 190) + (y - 90) > 10 ? 0 : 255
        })
        try igual(e.lado, 9)
        try igual(e.alfa[0], 0)
        try igual(e.alfa[5 * e.lado + 5], 255)
    }

    prueba("esquina de ventana: la máscara pone la forma en las cuatro esquinas y deja blanco el resto") {
        let e = try medida(medirEsquinaVentana(foto: fotoVentana(ancho: 400, alto: 260, radio: 30)))
        guard let m = e.mascara(ancho: 400, alto: 260) else { throw Falla(description: "sin máscara") }
        try cercaRect(m.extent, CGRect(x: 0, y: 0, width: 400, height: 260))
        for (x, y) in [(0, 0), (399, 0), (0, 259), (399, 259), (3, 3), (396, 256)] {
            try esperar(colorEn(m, x: x, y: y).g < 0.05, "esquina (\(x), \(y)) debería ser transparente")
        }
        for (x, y) in [(200, 130), (200, 0), (0, 130), (399, 130), (200, 259), (20, 20), (380, 240)] {
            try esperar(colorEn(m, x: x, y: y).g > 0.95, "(\(x), \(y)) debería ser opaco")
        }
    }

    prueba("esquina de ventana: el diario la guarda y armarEventos la pasa a los eventos") {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("esquina-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("eventos.diario")
        let esquina = EsquinaVentana(lado: 2, alfa: Data([0, 128, 128, 255]), radio: 3.5)
        let d = try DiarioEventos(url: url)
        d.anotar(.marcos([MarcoEnTiempo(t: 0, marco: CGRect(x: 0, y: 0, width: 1000, height: 800))]))
        d.anotar(.inicio(InicioDiario(pantallaInicio: 1000, anchoPixeles: 2000, altoPixeles: 1600, escala: 2,
                                      fuente: "ventana: Notas - Clase", esquinaVentana: esquina)))
        d.cerrar()
        let ev = try armarEventos(diario: try String(contentsOf: url, encoding: .utf8), duracion: 10)
        try igual(ev.esquinaVentana, esquina)
        // Y pasa por eventos.json: un eventos sin la clave (pantalla o zona) la deja en nil.
        let vuelta = try JSONDecoder().decode(Eventos.self, from: JSONEncoder().encode(ev))
        try igual(vuelta.esquinaVentana, esquina)
        var sin = ev; sin.esquinaVentana = nil
        let json = String(data: try JSONEncoder().encode(sin), encoding: .utf8)!
        try esperar(!json.contains("esquinaVentana"), "sin esquina no se escribe la clave")
        try igual(try JSONDecoder().decode(Eventos.self, from: Data(json.utf8)).esquinaVentana, nil)
    }
}
