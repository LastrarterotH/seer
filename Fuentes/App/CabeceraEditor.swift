import SwiftUI
import AppKit

// Los controles de la cabecera de una barra (la columna de 212 pt de la línea de tiempo): el interruptor (`.sw` de la
// maqueta) y el campo chico (`.mini`). Las cabeceras con controles las arma cada barra (`BarraLinea.cabecera`).

/// Devuelve el teclado a la vista raíz del editor, que es la que atiende las teclas de edición.
@MainActor func devolverTeclado(desde v: NSView) {
    var s = v.superview
    while let x = s, !(x is VistaRaizEditor) { s = x.superview }
    v.window?.makeFirstResponder(s)
}

/// `.sw` de la maqueta: 26 × 15 pt, radio 7,5; apagado en #D6D6DB con la perilla blanca a la izquierda, encendido en tinta
/// con la perilla del color de la ventana a la derecha (11 pt de recorrido).
@MainActor
final class InterruptorCabecera: NSView {
    static let tamano = NSSize(width: 26, height: 15)
    var encendido = false { didSet { if oldValue != encendido { needsDisplay = true } } }
    /// El valor que pide el clic; quien lo recibe lo aplica y vuelve a poner `encendido`.
    var alCambiar: ((Bool) -> Void)?

    init(rotulo: String) {
        super.init(frame: NSRect(origin: .zero, size: Self.tamano))
        setAccessibilityElement(true)
        setAccessibilityRole(.checkBox)
        setAccessibilityLabel(rotulo)
    }

    required init?(coder: NSCoder) { fatalError("no se usa") }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { Self.tamano }
    override func accessibilityValue() -> Any? { encendido ? 1 : 0 }
    override func accessibilityPerformPress() -> Bool { alternar(); return true }

    override func draw(_ r: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let pista = CGRect(origin: .zero, size: Self.tamano)
        ctx.addPath(CGPath(roundedRect: pista, cornerWidth: 7.5, cornerHeight: 7.5, transform: nil))
        ctx.setFillColor(encendido ? PaletaEditor.texto.cg : PaletaEditor.interruptorApagado.cg)
        ctx.fillPath()
        let perilla = CGRect(x: encendido ? 13 : 2, y: 2, width: 11, height: 11)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 1), blur: 1, color: PaletaEditor.sombraPerilla.cg)
        ctx.setFillColor(PaletaEditor.ventana.cg)
        ctx.fillEllipse(in: perilla)
        ctx.restoreGState()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) {}
    override func mouseUp(with e: NSEvent) {
        if bounds.contains(convert(e.locationInWindow, from: nil)) { alternar() }
    }

    private func alternar() { alCambiar?(!encendido) }
}

/// `.mini` de la maqueta: 20 pt de alto, radio 5, filete interior de 1 pt, el valor en 12 pt semibold a la derecha y, si lo
/// hay, el sufijo en gris (`.mini em`, "%"). Muestra el valor dibujado; al hacer clic abre un campo de texto. ↑ ↓ cambian el
/// valor (⇧ con salto grande, `alPaso`), Enter confirma lo escrito (`alConfirmar`), Esc lo descarta; en los tres casos el
/// teclado vuelve a la vista raíz del editor.
@MainActor
final class CampoChicoCabecera: NSView, NSTextFieldDelegate {
    static let alto: CGFloat = 20
    var valor = "" { didSet { if oldValue != valor { actualizar() } } }
    var sufijo = "" { didSet { if oldValue != sufijo { needsDisplay = true } } }
    var alPaso: ((_ flecha: Int, _ mayusculas: Bool) -> Void)?
    var alConfirmar: ((String) -> Void)?
    private let campo = NSTextField()
    private var editando = false
    private var escrito = false

    init(rotulo: String, ancho: CGFloat) {
        super.init(frame: NSRect(x: 0, y: 0, width: ancho, height: Self.alto))
        campo.isBordered = false
        campo.drawsBackground = false
        campo.focusRingType = .none
        campo.alignment = .right
        campo.font = tipografia(12, .semibold)
        campo.textColor = PaletaEditor.texto.ns
        campo.delegate = self
        campo.isHidden = true
        campo.frame = NSRect(x: 6, y: 2, width: ancho - 8, height: Self.alto - 4)
        addSubview(campo)
        setAccessibilityElement(true)
        setAccessibilityRole(.textField)
        setAccessibilityLabel(rotulo)
    }

    required init?(coder: NSCoder) { fatalError("no se usa") }

    override var isFlipped: Bool { true }
    override func accessibilityValue() -> Any? { sufijo.isEmpty ? valor : "\(valor) \(sufijo)" }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func actualizar() {
        if editando { campo.stringValue = valor; campo.currentEditor()?.selectAll(nil); escrito = false }
        needsDisplay = true
    }

    override func draw(_ r: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.addPath(redondo(bounds.insetBy(dx: 0.5, dy: 0.5), 5))
        ctx.setStrokeColor(editando ? PaletaEditor.gris.cg : PaletaEditor.linea.cg)
        ctx.setLineWidth(1)
        ctx.strokePath()
        guard !editando else { return }
        let f = tipografia(12, .semibold)
        let w = NSAttributedString(string: valor, attributes: [.font: f]).size().width
        var derecha = bounds.width - 8
        if !sufijo.isEmpty {
            // `.mini em`: 11,5 pt en gris, 2 pt tras el número y 3 pt antes del borde (más los 2 del relleno).
            let fs = NSFont.systemFont(ofSize: 11.5)
            let ws = NSAttributedString(string: sufijo, attributes: [.font: fs]).size().width
            escribir(sufijo, x: bounds.width - 5 - ws, centroY: bounds.midY + 0.5, fs, PaletaEditor.gris.ns)
            derecha = bounds.width - 5 - ws - 2
        }
        escribir(valor, x: derecha - w, centroY: bounds.midY + 0.5, f, PaletaEditor.texto.ns)
    }

    override func mouseDown(with e: NSEvent) {
        guard !editando, let ventana = window else { return }
        editando = true
        escrito = false
        campo.stringValue = valor
        campo.isHidden = false
        ventana.makeFirstResponder(campo)
        campo.currentEditor()?.selectAll(nil)
        needsDisplay = true
    }

    private func cerrar(confirmar: Bool) {
        guard editando else { return }
        let texto = campo.stringValue, habiaEscrito = escrito
        editando = false
        escrito = false
        campo.isHidden = true
        needsDisplay = true
        devolverTeclado(desde: self)
        if confirmar, habiaEscrito { alConfirmar?(texto) }
    }

    func controlTextDidChange(_ n: Notification) { escrito = true }

    /// Perdió el foco por otro camino (un clic fuera): lo escrito se confirma.
    func controlTextDidEndEditing(_ n: Notification) { cerrar(confirmar: true) }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy orden: Selector) -> Bool {
        // ⇧↑ y ⇧↓ en un campo de texto llegan como "mover y modificar la selección".
        switch orden {
        case #selector(NSResponder.moveUp(_:)): alPaso?(1, false)
        case #selector(NSResponder.moveDown(_:)): alPaso?(-1, false)
        case #selector(NSResponder.moveUpAndModifySelection(_:)): alPaso?(1, true)
        case #selector(NSResponder.moveDownAndModifySelection(_:)): alPaso?(-1, true)
        case #selector(NSResponder.insertNewline(_:)): cerrar(confirmar: true)
        case #selector(NSResponder.cancelOperation(_:)): cerrar(confirmar: false)
        default: return false
        }
        return true
    }
}
