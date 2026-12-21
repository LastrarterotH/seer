import AppKit
import QuartzCore

enum ModoMarco { case cuenta, grabando, parpadeo }

extension ModoMarco {
    fileprivate var geometria: ModoMarcoGeometria {
        switch self {
        case .cuenta: return .cuenta
        case .grabando: return .grabando
        case .parpadeo: return .parpadeo
        }
    }
}

/// El marco de una pantalla: lados finos y esquinas a 4 pt por fuera de la zona, y la etiqueta "● Zona …".
/// Dibuja en coordenadas de la vista (origen abajo a la izquierda); `zona` ya está en esas coordenadas.
final class VistaMarco: NSView {
    var zona: CGRect = .zero
    var modo = ModoMarco.cuenta
    var medidas = ""
    var inicio = CACurrentMediaTime()
    var sinMovimiento = false

    override var isOpaque: Bool { false }
    override func hitTest(_ punto: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        let t = CACurrentMediaTime() - inicio
        VistaMarco.dibujar(zona: zona, pantalla: bounds, modo: modo, medidas: medidas, t: t, sinMovimiento: sinMovimiento)
    }

    /// Lo usan la vista y las muestras. Lados de 1,5 y esquinas de 24 pt de largo exterior (con su grosor de 3), como la maqueta.
    static func dibujar(zona: CGRect, pantalla: CGRect, modo: ModoMarco, medidas: String, t: Double, sinMovimiento: Bool) {
        let anim = animacionMarco(modo: modo.geometria, t: t, sinMovimiento: sinMovimiento)
        guard anim.visible, let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setAlpha(anim.alfa)
        // El pulso crece desde el centro de la zona.
        ctx.translateBy(x: zona.midX, y: zona.midY)
        ctx.scaleBy(x: anim.escala, y: anim.escala)
        ctx.translateBy(x: -zona.midX, y: -zona.midY)

        let color = modo == .grabando ? Diseno.rojoAppKit : NSColor(srgbRed: 0x11 / 255, green: 0x11 / 255, blue: 0x13 / 255, alpha: 1)
        let grosor = 1.5
        let trazos = trazosMarco(zona: zona, pantalla: pantalla, grosor: grosor, largoEsquina: 24)

        ctx.saveGState()
        if modo != .grabando {
            // Esquinas negras con halo blanco: se ven sobre cualquier fondo.
            let halo = NSShadow()
            halo.shadowColor = NSColor.white.withAlphaComponent(0.9)
            halo.shadowBlurRadius = 2
            halo.shadowOffset = .zero
            halo.set()
        }
        for r in trazos {
            // Los lados son más finos que las esquinas y van más tenues (55 %).
            let esLado = min(r.width, r.height) <= grosor * 1.01
            color.withAlphaComponent(esLado ? 0.55 : 1).setFill()
            r.fill()
        }
        ctx.restoreGState()

        etiqueta(zona: zona, pantalla: pantalla, medidas: medidas, punto: modo == .grabando ? Diseno.rojoAppKit : .white)
    }

    private static func etiqueta(zona: CGRect, pantalla: CGRect, medidas: String, punto: NSColor) {
        let texto = NSAttributedString(string: L("Zona \(medidas)"), attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium),
            .foregroundColor: NSColor.white,
        ])
        let t = texto.size()
        let caja = ubicacionEtiqueta(zona: zona, pantalla: pantalla, tamano: CGSize(width: 9 + 7 + 7 + t.width.rounded(.up) + 9, height: 22))
        NSColor(srgbRed: 17 / 255, green: 17 / 255, blue: 19 / 255, alpha: 0.82).setFill()
        NSBezierPath(roundedRect: caja, xRadius: 5, yRadius: 5).fill()
        punto.setFill()
        NSBezierPath(ovalIn: CGRect(x: caja.minX + 9, y: caja.midY - 3.5, width: 7, height: 7)).fill()
        texto.draw(at: NSPoint(x: caja.minX + 9 + 7 + 7, y: caja.midY - t.height / 2))
    }
}

/// El marco de la zona sobre la pantalla: una ventana sin borde por pantalla afectada, que deja pasar los clics,
/// está en todos los escritorios y queda encima de las ventanas normales. Es una ventana de esta app, así que la
/// captura la excluye; además se dibuja por fuera de la zona. Hilo principal.
final class MarcoZona {
    private var ventanas: [(ventana: NSWindow, vista: VistaMarco)] = []
    private var zona: CGRect?
    private var temporizador: Timer?
    private var modo = ModoMarco.cuenta

    var visible: Bool { !ventanas.isEmpty }

    /// Muestra el marco, o cambia su modo si ya está en esa zona (de la cuenta a grabando, por ejemplo).
    func mostrar(zona nueva: CGRect, modo nuevo: ModoMarco) {
        if zona != nueva || ventanas.isEmpty { construir(nueva) }
        modo = nuevo
        let sinMovimiento = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let ahora = CACurrentMediaTime()
        for (_, v) in ventanas { v.modo = nuevo; v.inicio = ahora; v.sinMovimiento = sinMovimiento; v.needsDisplay = true }
        temporizador?.invalidate(); temporizador = nil
        // Solo se mueve lo que se anima: el pulso al grabar y el parpadeo.
        guard nuevo != .cuenta, !(nuevo == .grabando && sinMovimiento) else { return }
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tic() }
        RunLoop.main.add(t, forMode: .common)
        temporizador = t
    }

    func ocultar() {
        temporizador?.invalidate(); temporizador = nil
        for (w, _) in ventanas { w.orderOut(nil); w.close() }
        ventanas = []
        zona = nil
    }

    private func tic() {
        guard let primera = ventanas.first?.vista else { return }
        let t = CACurrentMediaTime() - primera.inicio
        if modo == .parpadeo, t >= duracionParpadeoMarco { ocultar(); return }
        for (_, v) in ventanas { v.needsDisplay = true }
        if modo == .grabando, t >= duracionPulsoMarco { temporizador?.invalidate(); temporizador = nil }
    }

    private func construir(_ z: CGRect) {
        ocultar()
        zona = z
        for pantalla in NSScreen.screens where pantalla.frame.intersects(z) {
            let w = NSWindow(contentRect: pantalla.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = false
            w.ignoresMouseEvents = true
            w.level = .statusBar
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            w.sharingType = .none
            let v = VistaMarco(frame: NSRect(origin: .zero, size: pantalla.frame.size))
            v.zona = z.offsetBy(dx: -pantalla.frame.minX, dy: -pantalla.frame.minY)
            if let g = geometriaZona(z, pantalla: pantalla.frame, escala: Double(pantalla.backingScaleFactor)) {
                v.medidas = textoMedidas(g.ancho, g.alto)
            } else {
                v.medidas = textoMedidas(Int(z.width * pantalla.backingScaleFactor), Int(z.height * pantalla.backingScaleFactor))
            }
            w.contentView = v
            w.setFrame(pantalla.frame, display: false)
            w.orderFrontRegardless()
            ventanas.append((w, v))
        }
    }
}
