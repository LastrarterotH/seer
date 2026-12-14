import CoreGraphics

/// Dibujo de la marca (el ojo): ícono de la app e ícono de la barra de menús.
/// Solo usa CoreGraphics: lo compilan también la herramienta del ícono y las pruebas.
enum DibujoMarca {
    private static let espacio = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let tinta = CGColor(colorSpace: espacio, components: [0x11 / 255.0, 0x11 / 255.0, 0x13 / 255.0, 1])!
    private static let rojo = CGColor(colorSpace: espacio, components: [0xE5 / 255.0, 0x28 / 255.0, 0x1F / 255.0, 1])!

    /// Contexto RGBA con origen arriba a la izquierda y unidades en puntos de `ancho` × `alto`.
    private static func contexto(ancho: Int, alto: Int, escala: CGFloat = 1) -> CGContext? {
        guard let ctx = CGContext(data: nil, width: ancho, height: alto, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: espacio, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(alto))
        ctx.scaleBy(x: escala, y: -escala)
        return ctx
    }

    /// Rectángulo de esquinas continuas (como los íconos de macOS) de radio nominal `r`.
    private static func squircle(_ rect: CGRect, radio r: CGFloat) -> CGPath {
        let p = CGMutablePath()
        // Una esquina: (a, b) es la distancia a lo largo del lado que llega y hacia adentro; `t` la lleva al rectángulo.
        func esquina(_ t: (CGFloat, CGFloat) -> CGPoint) {
            p.addLine(to: t(1.52866483 * r, 0))
            p.addCurve(to: t(0.63149379 * r, 0.07491139 * r), control1: t(1.08849296 * r, 0), control2: t(0.86840694 * r, 0))
            p.addCurve(to: t(0.07491139 * r, 0.63149379 * r), control1: t(0.37282383 * r, 0.16905899 * r), control2: t(0.16905899 * r, 0.37282383 * r))
            p.addCurve(to: t(0, 1.52866483 * r), control1: t(0, 0.86840694 * r), control2: t(0, 1.08849296 * r))
        }
        p.move(to: CGPoint(x: rect.minX + 1.52866483 * r, y: rect.minY))
        esquina { CGPoint(x: rect.maxX - $0, y: rect.minY + $1) }   // arriba derecha (recorrido en sentido horario)
        esquina { CGPoint(x: rect.maxX - $1, y: rect.maxY - $0) }   // abajo derecha
        esquina { CGPoint(x: rect.minX + $0, y: rect.maxY - $1) }   // abajo izquierda
        esquina { CGPoint(x: rect.minX + $1, y: rect.minY + $0) }   // arriba izquierda
        p.closeSubpath()
        return p
    }

    /// Ícono de la app: squircle blanco de 824 dentro de 1024 (retícula de macOS) con el ojo; transparente por fuera.
    static func iconoApp(lado: Int) -> CGImage? {
        guard lado > 0, let ctx = contexto(ancho: lado, alto: lado, escala: CGFloat(lado) / 1024) else { return nil }
        // Todo ICONO_APP (1024) se escala por 824/1024 y se centra.
        ctx.translateBy(x: 100, y: 100)
        ctx.scaleBy(x: 824.0 / 1024, y: 824.0 / 1024)

        let caja = CGRect(x: 0, y: 0, width: 1024, height: 1024)
        ctx.saveGState()
        ctx.addPath(squircle(caja, radio: 230))
        ctx.clip()
        let degradado = CGGradient(colorsSpace: espacio, colors: [
            CGColor(colorSpace: espacio, components: [1, 1, 1, 1])!,
            CGColor(colorSpace: espacio, components: [0xEE / 255.0, 0xEE / 255.0, 0xF1 / 255.0, 1])!,
        ] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(degradado, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: 1024), options: [])
        ctx.restoreGState()

        // Filo: 4 de ancho al 8 % de negro, a 2 del borde.
        ctx.addPath(squircle(CGRect(x: 2, y: 2, width: 1020, height: 1020), radio: 228))
        ctx.setStrokeColor(CGColor(colorSpace: espacio, components: [0, 0, 0, 0.08])!)
        ctx.setLineWidth(4)
        ctx.strokePath()

        // Ojo (#marca).
        let ojo = CGMutablePath()
        ojo.move(to: CGPoint(x: 222, y: 512))
        ojo.addQuadCurve(to: CGPoint(x: 802, y: 512), control: CGPoint(x: 512, y: 212))
        ojo.addQuadCurve(to: CGPoint(x: 222, y: 512), control: CGPoint(x: 512, y: 812))
        ojo.closeSubpath()
        ctx.addPath(ojo)
        ctx.setStrokeColor(tinta)
        ctx.setLineWidth(44)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.setFillColor(rojo)
        ctx.fillEllipse(in: CGRect(x: 512 - 88, y: 512 - 88, width: 176, height: 176))
        return ctx.makeImage()
    }

    /// Ícono del documento `.seer`: hoja vertical blanca con la esquina superior derecha doblada, filete de tinta y el
    /// ojo de la marca (tinta, pupila roja). Transparente por fuera; más angosta que el ícono de la app.
    static func iconoDocumento(lado: Int) -> CGImage? {
        guard lado > 0, let ctx = contexto(ancho: lado, alto: lado, escala: CGFloat(lado) / 1024) else { return nil }
        let izq: CGFloat = 200, der: CGFloat = 824, arriba: CGFloat = 100, abajo: CGFloat = 924, doblez: CGFloat = 170

        let hoja = CGMutablePath()
        hoja.move(to: CGPoint(x: izq, y: arriba))
        hoja.addLine(to: CGPoint(x: der - doblez, y: arriba))
        hoja.addLine(to: CGPoint(x: der, y: arriba + doblez))
        hoja.addLine(to: CGPoint(x: der, y: abajo))
        hoja.addLine(to: CGPoint(x: izq, y: abajo))
        hoja.closeSubpath()

        ctx.saveGState()
        ctx.addPath(hoja)
        ctx.clip()
        let degradado = CGGradient(colorsSpace: espacio, colors: [
            CGColor(colorSpace: espacio, components: [1, 1, 1, 1])!,
            CGColor(colorSpace: espacio, components: [0xF4 / 255.0, 0xF4 / 255.0, 0xF6 / 255.0, 1])!,
        ] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(degradado, start: CGPoint(x: 0, y: arriba), end: CGPoint(x: 0, y: abajo), options: [])
        ctx.restoreGState()

        // Esquina doblada: el triángulo que cae sobre la hoja, un poco más gris.
        let cola = CGMutablePath()
        cola.move(to: CGPoint(x: der - doblez, y: arriba))
        cola.addLine(to: CGPoint(x: der - doblez, y: arriba + doblez))
        cola.addLine(to: CGPoint(x: der, y: arriba + doblez))
        cola.closeSubpath()
        ctx.addPath(cola)
        ctx.setFillColor(CGColor(colorSpace: espacio, components: [0xDD / 255.0, 0xDD / 255.0, 0xE2 / 255.0, 1])!)
        ctx.fillPath()

        ctx.setStrokeColor(tinta)
        ctx.setLineWidth(14)
        ctx.setLineJoin(.round)
        ctx.addPath(hoja)
        ctx.strokePath()
        ctx.addPath(cola)
        ctx.strokePath()

        // Ojo de la marca (el de iconoApp, a 0,7) centrado en la parte baja de la hoja.
        ctx.saveGState()
        ctx.translateBy(x: 512, y: 590)
        ctx.scaleBy(x: 0.7, y: 0.7)
        ctx.translateBy(x: -512, y: -512)
        let ojo = CGMutablePath()
        ojo.move(to: CGPoint(x: 222, y: 512))
        ojo.addQuadCurve(to: CGPoint(x: 802, y: 512), control: CGPoint(x: 512, y: 212))
        ojo.addQuadCurve(to: CGPoint(x: 222, y: 512), control: CGPoint(x: 512, y: 812))
        ojo.closeSubpath()
        ctx.addPath(ojo)
        ctx.setStrokeColor(tinta)
        ctx.setLineWidth(44)
        ctx.strokePath()
        ctx.setFillColor(rojo)
        ctx.fillEllipse(in: CGRect(x: 512 - 88, y: 512 - 88, width: 176, height: 176))
        ctx.restoreGState()
        return ctx.makeImage()
    }

    /// Ojo de la barra de menús (#marca-barra): caja de 24 × 16 pt por `escala`, negro opaco sobre transparente.
    static func ojoBarra(escala: Int) -> CGImage? {
        guard escala > 0, let ctx = contexto(ancho: 24 * escala, alto: 16 * escala, escala: CGFloat(escala)) else { return nil }
        let negro = CGColor(colorSpace: espacio, components: [0, 0, 0, 1])!
        let ojo = CGMutablePath()
        ojo.move(to: CGPoint(x: 1.6, y: 8))
        ojo.addQuadCurve(to: CGPoint(x: 22.4, y: 8), control: CGPoint(x: 12, y: -2))
        ojo.addQuadCurve(to: CGPoint(x: 1.6, y: 8), control: CGPoint(x: 12, y: 18))
        ojo.closeSubpath()
        ctx.addPath(ojo)
        ctx.setStrokeColor(negro)
        ctx.setLineWidth(1.8)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.setFillColor(negro)
        ctx.fillEllipse(in: CGRect(x: 12 - 2.9, y: 8 - 2.9, width: 5.8, height: 5.8))
        return ctx.makeImage()
    }
}
