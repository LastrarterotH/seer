import Foundation
import CoreGraphics

private func caja(_ d: String) throws -> CGRect { try TrazadosSVG.trazado(d).boundingBoxOfPath }

private func rgba(_ c: CGColor?) -> [Double] {
    guard let c = c?.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil),
          let k = c.components else { return [] }
    return k.map { Double($0) }
}

private func lanza(_ esperado: ErrorTrazado, linea: Int = #line, _ cuerpo: () throws -> Void) throws {
    do { try cuerpo() } catch let e as ErrorTrazado {
        if e != esperado { throw Falla(description: "línea \(linea): esperaba \(esperado), obtuve \(e)") }
        return
    }
    throw Falla(description: "línea \(linea): debía lanzar \(esperado)")
}

private func imagen(_ svg: String) throws -> CGImage {
    let capas = try TrazadosSVG.capas(svg)
    let ctx = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.translateBy(x: 0, y: 8)
    ctx.scaleBy(x: 1, y: -1)
    TrazadosSVG.dibujar(capas, en: ctx)
    return ctx.makeImage()!
}

private func rojoEn(_ img: CGImage, x: Int, y: Int) -> Double {
    guard let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return -1 }
    ctx.draw(img, in: CGRect(x: -x, y: -(img.height - 1 - y), width: img.width, height: img.height))
    return Double(ctx.data!.load(fromByteOffset: 0, as: UInt8.self)) / 255.0
}

func pruebasTrazados() {
    prueba("trazados: rectas") {
        try cercaRect(try caja("M0,0L10,0L10,5Z"), CGRect(x: 0, y: 0, width: 10, height: 5), 0.01)
        try cercaRect(try caja("M1 1h4v3H1z"), CGRect(x: 1, y: 1, width: 4, height: 3), 0.01)
        try cercaRect(try caja("m2,2 l3,0 0,3"), CGRect(x: 2, y: 2, width: 3, height: 3), 0.01)
    }
    prueba("trazados: números compactos") {
        try cercaRect(try caja("M-.9,.5L.7071-1.5"), CGRect(x: -0.9, y: -1.5, width: 1.6071, height: 2), 0.01)
    }
    prueba("trazados: curvas") {
        try cercaRect(try caja("M0,0Q5,10 10,0"), CGRect(x: 0, y: 0, width: 10, height: 5), 0.01)
        try cercaRect(try caja("M0,0C0,10 10,10 10,0"), CGRect(x: 0, y: 0, width: 10, height: 7.5), 0.01)
    }
    prueba("trazados: arcos") {
        let arriba = CGRect(x: 0, y: -5, width: 10, height: 5)
        try cercaRect(try caja("M0,0A5,5 0 0 1 10,0"), arriba, 0.01)
        try cercaRect(try caja("M0,0A5,5 0 0 0 10,0"), CGRect(x: 0, y: 0, width: 10, height: 5), 0.01)
        try cercaRect(try caja("M0,0A1,1 0 0 1 10,0"), arriba, 0.01)
        try cercaRect(try caja("M7,16a9,9 0 1,0 18,0a9,9 0 1,0 -18,0Z"), CGRect(x: 7, y: 7, width: 18, height: 18), 0.01)
    }
    prueba("trazados: rectángulo redondeado de la maqueta") {
        let p = try TrazadosSVG.trazado("M2,0H8A2,2 0 0 1 10,2V4A2,2 0 0 1 8,6H2A2,2 0 0 1 0,4V2A2,2 0 0 1 2,0Z")
        try cercaRect(p.boundingBoxOfPath, CGRect(x: 0, y: 0, width: 10, height: 6), 0.01)
        try esperar(p.contains(CGPoint(x: 5, y: 3)), "debía contener el centro")
        try esperar(!p.contains(CGPoint(x: 0.2, y: 0.2)), "no debía contener la esquina")
    }
    prueba("trazados: transformaciones") {
        let a = try TrazadosSVG.transformacion("translate(4.2 4.2) rotate(-45)")
        let p = CGPoint(x: 0, y: 10).applying(a)
        try cerca(p.x, 11.2711, 1e-4); try cerca(p.y, 11.2711, 1e-4)
        let b = CGPoint(x: 12, y: 20).applying(try TrazadosSVG.transformacion("translate(8.5 5) scale(1.15)"))
        try cerca(b.x, 22.3, 1e-4); try cerca(b.y, 28, 1e-4)
        let c = CGPoint(x: 1, y: 1).applying(try TrazadosSVG.transformacion("scale(2,3)"))
        try cerca(c.x, 2, 1e-4); try cerca(c.y, 3, 1e-4)
    }
    prueba("trazados: colores") {
        try igual(rgba(try TrazadosSVG.color("#fff")), [1, 1, 1, 1])
        let r = rgba(try TrazadosSVG.color("#E5281F"))
        for (o, e) in zip(r, [0.898, 0.157, 0.122, 1]) { try cerca(o, e, 1e-3) }
        let a = rgba(try TrazadosSVG.color("rgba(255,214,90,.6)"))
        for (o, e) in zip(a, [1, 0.839, 0.353, 0.6]) { try cerca(o, e, 1e-3) }
        let ninguno = try TrazadosSVG.color("none")
        try esperar(ninguno == nil, "none debía ser nil")
        try lanza(.color("rojo")) { _ = try TrazadosSVG.color("rojo") }
    }
    prueba("trazados: capas") {
        let svg = "<g transform=\"translate(10 0)\"><path d=\"M0,0H4V4H0Z\" fill=\"#000\" stroke=\"#fff\" stroke-width=\"2\" stroke-linejoin=\"round\" opacity=\".5\"/><path d=\"M0,0H1\" fill=\"none\" stroke=\"#000\" stroke-linecap=\"round\"/></g>"
        let c = try TrazadosSVG.capas(svg)
        try igual(c.count, 2)
        try cercaRect(c[0].trazado.boundingBoxOfPath, CGRect(x: 10, y: 0, width: 4, height: 4), 0.01)
        try igual(rgba(c[0].relleno).prefix(3).map { $0 }, [0, 0, 0])
        try cerca(rgba(c[0].relleno)[3], 0.5, 1e-3)
        try igual(rgba(c[0].trazo).prefix(3).map { $0 }, [1, 1, 1])
        try cerca(rgba(c[0].trazo)[3], 0.5, 1e-3)
        try cerca(c[0].grosor, 2, 1e-9)
        try esperar(c[0].unionRedonda && !c[0].extremoRedondo, "unión redonda, extremo recto")
        try esperar(c[1].relleno == nil, "fill=none")
        try esperar(c[1].extremoRedondo && !c[1].unionRedonda, "extremo redondo")
        try cerca(c[1].grosor, 1, 1e-9)
        try esperar(c[1].trazo != nil, "debía tener trazo")
        let sin = try TrazadosSVG.capas("<path d=\"M0,0H1V1Z\"/>")
        try igual(rgba(sin[0].relleno), [0, 0, 0, 1])
        try esperar(sin[0].trazo == nil && !sin[0].parImpar, "sin trazo ni par-impar por defecto")
        let eo = try TrazadosSVG.capas("<path d=\"M0,0H1V1Z\" fill-rule=\"evenodd\"/>")
        try esperar(eo[0].parImpar, "evenodd")
    }
    prueba("trazados: lo que no está en el subconjunto") {
        try lanza(.comando("S")) { _ = try TrazadosSVG.trazado("M0,0S1,1 2,2") }
        try lanza(.etiqueta("circle")) { _ = try TrazadosSVG.capas("<circle r=\"2\"/>") }
        do { _ = try TrazadosSVG.transformacion("skewX(10)"); throw Falla(description: "debía lanzar") }
        catch ErrorTrazado.transformacion { }
    }
    prueba("trazados: dibujar") {
        let a = try imagen("<path d=\"M0,0H8V8H0Z\" fill=\"#E5281F\"/>")
        try cerca(rojoEn(a, x: 4, y: 4), 0.898, 0.01)
        try cerca(alfaEn(a, x: 4, y: 4), 1, 0.01)
        let b = try imagen("<path d=\"M0,0H8V8H0ZM2,2V6H6V2Z\" fill=\"#000\" fill-rule=\"evenodd\"/>")
        try cerca(alfaEn(b, x: 4, y: 4), 0, 0.01)
        try cerca(alfaEn(b, x: 1, y: 1), 1, 0.01)
    }
    prueba("trazados: el grosor escala con la transformación acumulada") {
        let a = try TrazadosSVG.capas("<g transform=\"scale(2)\"><path d=\"M0,0H1\" stroke=\"#000\" stroke-width=\"3\"/></g>")
        try cerca(a[0].grosor, 6, 1e-9)
        let b = try TrazadosSVG.capas("<g transform=\"scale(1.5)\"><g transform=\"scale(2)\"><path d=\"M0,0H1\" stroke=\"#000\" stroke-width=\"3\"/></g></g>")
        try cerca(b[0].grosor, 9, 1e-9)
    }
    prueba("trazados: atributos y valores fuera del subconjunto son error") {
        try lanza(.atributo("style")) { _ = try TrazadosSVG.capas("<path d=\"M0,0H1\" style=\"x\"/>") }
        try lanza(.atributo("opacity")) { _ = try TrazadosSVG.capas("<g opacity=\".5\"><path d=\"M0,0H1\"/></g>") }
        try lanza(.atributo("stroke-linecap=square")) { _ = try TrazadosSVG.capas("<path d=\"M0,0H1\" stroke-linecap=\"square\"/>") }
        try lanza(.numero("abc")) { _ = try TrazadosSVG.capas("<path d=\"M0,0H1\" stroke-width=\"abc\"/>") }
        let ok = try TrazadosSVG.capas("<path d=\"M0,0H1\" fill-rule=\"nonzero\" stroke-linecap=\"butt\" stroke-linejoin=\"miter\"/>")
        try esperar(!ok[0].parImpar && !ok[0].extremoRedondo && !ok[0].unionRedonda, "valores por defecto explícitos")
    }
    prueba("trazados: la letra de un comando que no es ASCII") {
        try lanza(.comando("ß")) { _ = try TrazadosSVG.trazado("M0,0ß1,1") }
    }
    prueba("trazados: comas que sobran") {
        try lanza(.numero(",1,2")) { _ = try TrazadosSVG.trazado("M,1,2") }
        try lanza(.numero(",")) { _ = try TrazadosSVG.trazado("M1,2,") }
        try lanza(.numero(",L3,4")) { _ = try TrazadosSVG.trazado("M1,2,L3,4") }
        try lanza(.numero(",2")) { _ = try TrazadosSVG.trazado("M1,,2") }
        try cercaRect(try caja("M1 2L3,4,5,6"), CGRect(x: 1, y: 2, width: 4, height: 4), 0.01)
        for s in ["translate(1,)", "translate(,1)", "translate(1,,2)"] {
            try lanza(.transformacion(s)) { _ = try TrazadosSVG.transformacion(s) }
        }
        for s in [",translate(1,2)", "translate(1,2),"] {
            try lanza(.transformacion(s)) { _ = try TrazadosSVG.transformacion(s) }
        }
        _ = try TrazadosSVG.transformacion("translate(1 2),rotate(3)")
        for s in ["#+12345", "#-00000"] { try lanza(.color(s)) { _ = try TrazadosSVG.color(s) } }
        for s in ["rgba(0x10,0,0,1)", "rgba(nan,0,0,1)"] { try lanza(.color(s)) { _ = try TrazadosSVG.color(s) } }
        try lanza(.numero(",3")) { _ = try TrazadosSVG.capas("<path d=\"M0,0H1\" stroke-width=\",3\"/>") }
        try lanza(.numero(",3")) { _ = try TrazadosSVG.capas("<path d=\"M0,0H1\" opacity=\",3\"/>") }
    }
    prueba("trazados: valores fuera de rango") {
        try lanza(.atributo("opacity=1.5")) { _ = try TrazadosSVG.capas("<path d=\"M0,0H1\" opacity=\"1.5\"/>") }
        try lanza(.atributo("opacity=-0.1")) { _ = try TrazadosSVG.capas("<path d=\"M0,0H1\" opacity=\"-0.1\"/>") }
        try lanza(.atributo("stroke-width=-1")) { _ = try TrazadosSVG.capas("<path d=\"M0,0H1\" stroke-width=\"-1\"/>") }
        let cero = try TrazadosSVG.capas("<path d=\"M0,0H1\" stroke=\"#000\" stroke-width=\"0\"/>")
        try cerca(cero[0].grosor, 0, 1e-9)
        try lanza(.color("rgba(300,0,0,1)")) { _ = try TrazadosSVG.color("rgba(300,0,0,1)") }
        try lanza(.color("rgba(0,0,0,1.5)")) { _ = try TrazadosSVG.color("rgba(0,0,0,1.5)") }
        do { _ = try TrazadosSVG.trazado("M1e999,0L1,1"); throw Falla(description: "debía lanzar .numero") }
        catch ErrorTrazado.numero { }
    }
    prueba("trazados: exponentes") {
        try cercaRect(try caja("M1e1,2E-1L3e+1,0"), CGRect(x: 10, y: 0, width: 20, height: 0.2), 0.01)
        try lanza(.numero("e,2")) { _ = try TrazadosSVG.trazado("M1e,2") }
    }
    prueba("trazados: extremos y uniones al dibujar") {
        let borde = "stroke=\"#000\" stroke-width=\"2\" fill=\"none\""
        let redondo = try imagen("<path d=\"M2,4H6\" \(borde) stroke-linecap=\"round\"/>")
        try esperar(alfaEn(redondo, x: 6, y: 3) > 0.6, "extremo redondo")
        let recto = try imagen("<path d=\"M2,4H6\" \(borde)/>")
        try esperar(alfaEn(recto, x: 6, y: 3) < 0.05, "extremo recto")
        let grueso = "stroke=\"#000\" stroke-width=\"4\" fill=\"none\""
        let inglete = try imagen("<path d=\"M4,8V4H8\" \(grueso)/>")
        try esperar(alfaEn(inglete, x: 2, y: 2) > 0.9, "unión de inglete")
        let union = try imagen("<path d=\"M4,8V4H8\" \(grueso) stroke-linejoin=\"round\"/>")
        try esperar(alfaEn(union, x: 2, y: 2) < 0.5, "unión redonda")
        func grande(_ svg: String) throws -> CGImage {
            let ctx = CGContext(data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.translateBy(x: 0, y: 32)
            ctx.scaleBy(x: 4, y: -4)
            TrazadosSVG.dibujar(try TrazadosSVG.capas(svg), en: ctx)
            return ctx.makeImage()!
        }
        let fino = "stroke=\"#000\" stroke-width=\"1\" fill=\"none\""
        let cortado = try grande("<path d=\"M3,0L4,4L5,0\" \(fino)/>")
        try esperar(alfaEn(cortado, x: 16, y: 18) < 0.05, "pasa del límite de inglete")
        let punta = try grande("<path d=\"M2,0L4,4L6,0\" \(fino)/>")
        try esperar(alfaEn(punta, x: 16, y: 18) > 0.8, "dentro del límite de inglete")
    }
    prueba("trazados: orientación") {
        let a = try imagen("<path d=\"M0,0H8V2H0Z\"/>")
        try esperar(alfaEn(a, x: 4, y: 0) > 0.99, "arriba opaco")
        try esperar(alfaEn(a, x: 4, y: 7) < 0.01, "abajo transparente")
        let mismo = "M0,0H8V8H0ZM2,2H6V6H2Z"
        let b = try imagen("<path d=\"\(mismo)\"/>")
        try esperar(alfaEn(b, x: 4, y: 4) > 0.99, "mismo sentido, regla por defecto")
        let c = try imagen("<path d=\"\(mismo)\" fill-rule=\"evenodd\"/>")
        try esperar(alfaEn(c, x: 4, y: 4) < 0.01, "mismo sentido, evenodd")
        let d = try imagen("<path d=\"M0,0H8V8H0ZM2,2V6H6V2Z\"/>")
        try esperar(alfaEn(d, x: 4, y: 4) < 0.01, "sentido contrario, regla por defecto")
        let p = CGPoint(x: 1, y: 0).applying(try TrazadosSVG.transformacion("rotate(90)"))
        try cerca(p.x, 0, 1e-9); try cerca(p.y, 1, 1e-9)
    }
    prueba("trazados: arco rotado") {
        try cercaRect(try caja("M0,0A10,5 90 0 1 0,20"), CGRect(x: 0, y: 0, width: 5, height: 20), 0.01)
        try cercaRect(try caja("M0,0A10,5 0 0 1 0,20"), CGRect(x: 0, y: 0, width: 20, height: 20), 0.01)
    }
    prueba("trazados: banderas sin coma") {
        let esperada = CGRect(x: 0, y: -5, width: 10, height: 5)
        try cercaRect(try caja("M0,0A5,5 0 0110,0"), esperada, 0.01)
        try cercaRect(try caja("M0,0A5,5 0 0 1 10,0"), esperada, 0.01)
    }
    prueba("trazados: errores de número y de XML") {
        try lanza(.numero("")) { _ = try TrazadosSVG.trazado("M0,0L1") }
        try lanza(.numero(".")) { _ = try TrazadosSVG.trazado("M0,0L.") }
        for s in ["<path d=\"M0,0H1\"", "<g><path d=\"M0,0H1\"/>", "<path d=\"M0,0H1\"/></g>", "<path d=\"M0,0H1\"/><"] {
            try lanza(.xml) { _ = try TrazadosSVG.capas(s) }
        }
    }
    prueba("trazados: relativo después de Z") {
        try cercaRect(try caja("M10,10L20,10L20,20Zl5,-5"), CGRect(x: 10, y: 5, width: 10, height: 15), 0.01)
    }
}
