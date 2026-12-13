import Foundation
import AppKit
import QuartzCore

/// Ventana sin borde que sí puede recibir teclas (para Escape).
final class VentanaCuenta: NSWindow {
    var alEscape: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { alEscape?() } else { super.keyDown(with: event) }
    }
    override func cancelOperation(_ sender: Any?) { alEscape?() }
}

/// La tarjeta de la maqueta (`.cuenta`): 240 × 220, blanca, con el número, la línea que se vacía y el texto de cancelar.
final class VistaCuenta: NSView {
    static let ancho: CGFloat = 240, alto: CGFloat = 220
    /// Espacio alrededor de la tarjeta para su sombra.
    static let margen: CGFloat = 90

    var numero = 3 { didSet { needsDisplay = true } }
    /// Cuánto queda de la línea (1 al empezar el segundo, 0 al terminar).
    var restante = 1.0 { didSet { needsDisplay = true } }
    var texto = ""

    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        let tarjeta = NSRect(x: VistaCuenta.margen, y: VistaCuenta.margen, width: VistaCuenta.ancho, height: VistaCuenta.alto)
        VistaCuenta.dibujar(en: tarjeta, numero: numero, restante: restante, texto: texto)
    }

    /// Lo usan la vista y las muestras. Medidas del CSS de la maqueta.
    static func dibujar(en c: NSRect, numero: Int, restante: Double, texto: String) {
        // Sombra y borde fino (0 24px 60px .25 y 0 0 0 .5px .18).
        NSGraphicsContext.saveGraphicsState()
        let sombra = NSShadow()
        sombra.shadowColor = NSColor.black.withAlphaComponent(0.25)
        sombra.shadowBlurRadius = 60
        sombra.shadowOffset = NSSize(width: 0, height: -24)
        sombra.set()
        NSColor.white.setFill()
        NSBezierPath(roundedRect: c, xRadius: 18, yRadius: 18).fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor.black.withAlphaComponent(0.18).setStroke()
        let borde = NSBezierPath(roundedRect: c.insetBy(dx: -0.25, dy: -0.25), xRadius: 18.25, yRadius: 18.25)
        borde.lineWidth = 0.5
        borde.stroke()
        NSColor.white.setFill()
        NSBezierPath(roundedRect: c, xRadius: 18, yRadius: 18).fill()

        // Columna centrada: número (118, alto de línea 1), 14, línea de 2, 14, texto de 12,5.
        let altoTexto = Diseno.altoLinea(12.5)
        let arriba = c.maxY - (c.height - (118 + 14 + 2 + 14 + altoTexto)) / 2

        let fuenteN = NSFont.monospacedDigitSystemFont(ofSize: 118, weight: .semibold)
        let kern = -118 * 0.05
        let n = NSAttributedString(string: "\(numero)", attributes: [
            .font: fuenteN, .foregroundColor: tinta, .kern: kern,
        ])
        // Línea base de una caja de alto 1 em: la mitad del sobrante (alto natural menos 118) se resta arriba.
        let natural = fuenteN.ascender - fuenteN.descender
        let baseN = arriba - (118 - natural) / 2 - fuenteN.ascender
        n.draw(at: NSPoint(x: c.midX - (n.size().width + kern) / 2, y: baseN + fuenteN.descender))

        let yLinea = arriba - 118 - 14 - 2
        NSColor(srgbRed: 0xE5 / 255, green: 0xE5 / 255, blue: 0xEA / 255, alpha: 1).setFill()
        NSRect(x: c.midX - 60, y: yLinea, width: 120, height: 2).fill()
        tinta.setFill()
        NSRect(x: c.midX - 60, y: yLinea, width: 120 * max(0, min(1, restante)), height: 2).fill()

        let fuenteT = NSFont.systemFont(ofSize: 12.5)
        let t = NSAttributedString(string: texto, attributes: [
            .font: fuenteT,
            .foregroundColor: NSColor(srgbRed: 0x6E / 255, green: 0x6E / 255, blue: 0x73 / 255, alpha: 1),
        ])
        let baseT = yLinea - 14 - (altoTexto - (fuenteT.ascender - fuenteT.descender)) / 2 - fuenteT.ascender
        t.draw(at: NSPoint(x: c.midX - t.size().width / 2, y: baseT + fuenteT.descender))
    }

    private static let tinta = NSColor(srgbRed: 0x11 / 255, green: 0x11 / 255, blue: 0x13 / 255, alpha: 1)
}

/// Cuenta atrás de `segundos` (un segundo cada número) con una tarjeta centrada en la zona o la pantalla.
/// Con 0 segundos termina de inmediato y no abre ventana. Todo en el hilo principal.
final class CuentaRegresiva {
    private var ventana: VentanaCuenta?
    private var vista: VistaCuenta?
    private var temporizador: Timer?
    private var inicio = 0.0
    private var total = 3
    private var ultimo = 0
    private var alTic: ((Int) -> Void)?
    private var alTerminar: ((Bool) -> Void)?

    var activa: Bool { alTerminar != nil }

    /// `alTic` recibe el número que se ve (3, 2, 1), también el primero. `alTerminar(true)` al llegar a cero y
    /// `alTerminar(false)` si se cancela; la ventana ya está cerrada al llamarlo.
    func mostrar(en zona: CGRect, pantalla: NSScreen, segundos: Int, atajo: String,
                 alTic: @escaping (Int) -> Void, alTerminar: @escaping (Bool) -> Void) {
        guard self.alTerminar == nil else { return }
        guard segundos > 0 else { alTerminar(true); return }
        self.alTic = alTic
        self.alTerminar = alTerminar
        total = segundos
        ultimo = segundos
        alTic(segundos)

        // Centrada en la zona, sin salirse de la pantalla.
        let lado = VistaCuenta.margen
        let ancho = VistaCuenta.ancho, alto = VistaCuenta.alto
        let p = pantalla.frame
        let cx = min(max(zona.midX, p.minX + ancho / 2), p.maxX - ancho / 2)
        let cy = min(max(zona.midY, p.minY + alto / 2), p.maxY - alto / 2)
        let marco = NSRect(x: cx - ancho / 2 - lado, y: cy - alto / 2 - lado, width: ancho + lado * 2, height: alto + lado * 2)

        let w = VentanaCuenta(contentRect: marco, styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.level = .screenSaver
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        w.sharingType = .none
        let v = VistaCuenta(frame: NSRect(origin: .zero, size: marco.size))
        v.numero = segundos
        v.texto = textoCancelarCuenta(atajo: atajo)
        w.contentView = v
        w.alEscape = { [weak self] in self?.cancelar() }
        ventana = w; vista = v
        NSApp.activate(ignoringOtherApps: true)      // Escape necesita que la app esté activa
        w.makeKeyAndOrderFront(nil)

        inicio = CACurrentMediaTime()
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.tic() }
        RunLoop.main.add(t, forMode: .common)
        temporizador = t
    }

    private func tic() {
        let t = CACurrentMediaTime() - inicio
        if t >= Double(total) { terminar(true); return }
        let numero = total - Int(t)
        if numero != ultimo { ultimo = numero; alTic?(numero) }
        vista?.numero = numero
        vista?.restante = 1 - (t - t.rounded(.down))
    }

    func cancelar() { terminar(false) }

    private func terminar(_ completada: Bool) {
        guard let cb = alTerminar else { return }
        alTerminar = nil; alTic = nil
        temporizador?.invalidate(); temporizador = nil
        ventana?.orderOut(nil)
        ventana?.close()
        ventana = nil; vista = nil
        cb(completada)
    }
}
