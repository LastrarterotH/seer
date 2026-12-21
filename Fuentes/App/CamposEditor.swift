import SwiftUI
import AppKit

// Los campos de texto del editor, compartidos por la fila de ajustes de cada bloque: el campo de AppKit (`CampoTexto`) y la caja
// de la maqueta que lo envuelve (`CajaCampo`). Salieron de AjustesEditor.swift sin más cambio que dejar de ser privados.

// MARK: Campo de texto

extension EnvironmentValues {
    /// Encendido en un globo (el de un campo de color): un campo en edición confirma lo escrito cuando su ventana deja de
    /// ser la activa, porque el globo se cierra con un clic en el editor y ese clic cae en otra ventana, donde el monitor
    /// del campo no lo ve. Apagado (los campos del panel), nada cambia.
    var confirmaAlDejarLaVentana: Bool {
        get { self[ClaveConfirmaAlDejarLaVentana.self] }
        set { self[ClaveConfirmaAlDejarLaVentana.self] = newValue }
    }
}

private struct ClaveConfirmaAlDejarLaVentana: EnvironmentKey {
    static let defaultValue = false
}

/// El campo de AppKit: avisa en cuanto toma el foco (un clic basta, sin escribir nada), que es cuando empieza a quedarse con el teclado.
private final class CampoNS: NSTextField {
    var alEnfocar: (() -> Void)?

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { alEnfocar?() }
        return ok
    }
}

/// Un campo de texto de AppKit con el comportamiento que pide el editor: ↩ o salir del campo confirma, Esc vuelve al valor,
/// ↑ y ↓ dan un paso, y al terminar el foco vuelve a la vista raíz del editor para que los atajos (Espacio, J, K, L, C, S,
/// ⌫ y las flechas) vuelvan a editar el video. Mientras se escribe, esas teclas son del campo: el primer respondedor es su
/// editor de texto y la vista raíz no las recibe.
struct CampoTexto: NSViewRepresentable {
    let texto: String
    let ancho: CGFloat
    let etiqueta: String
    let activo: Bool
    @Binding var enfocado: Bool
    /// Lo escrito, al confirmar.
    let confirmar: (String) -> Void
    /// ↑ (+1) o ↓ (−1), con ⇧ o sin él, sobre lo escrito; el último es true dentro de un campo en edición (una ráfaga de
    /// flechas es un solo gesto). Devuelve el texto que queda.
    let paso: (Int, Bool, String, Bool) -> String
    /// Esc: abandona lo que hicieron las flechas.
    let cancelar: () -> Void
    /// 12 pt en la caja compacta del panel de estilos (`.caja.ch`).
    var tamanoLetra: CGFloat = 13
    var alto: CGFloat = 18
    /// A la izquierda en el hexadecimal del selector de color.
    var alineacion: NSTextAlignment = .right
    /// Otra letra (el nombre de un estilo no es un número).
    var fuente: NSFont? = nil
    /// El ancho lo da quien lo contiene, en vez de `ancho`.
    var anchoFlexible = false
    /// Toma el foco al aparecer, con todo el texto seleccionado (renombrar y guardar un estilo).
    var seleccionarAlAparecer = false
    /// ↩, además de confirmar: lo escrito. Salir del campo solo confirma.
    var enter: ((String) -> Void)? = nil

    func makeNSView(context: Context) -> NSTextField {
        let f = CampoNS(string: texto)
        f.alEnfocar = { [weak c = context.coordinator] in c?.empezar() }
        f.isBordered = false
        f.drawsBackground = false
        f.focusRingType = .none
        f.alignment = alineacion
        f.font = fuente ?? .monospacedDigitSystemFont(ofSize: tamanoLetra, weight: .semibold)
        f.textColor = PaletaEditor.texto.ns
        f.usesSingleLineMode = true
        f.cell?.isScrollable = true
        f.lineBreakMode = .byClipping
        f.delegate = context.coordinator
        f.setAccessibilityLabel(etiqueta)
        context.coordinator.campo = f
        context.coordinator.confirmaAlDejarLaVentana = context.environment.confirmaAlDejarLaVentana
        if seleccionarAlAparecer {
            DispatchQueue.main.async { [weak f] in
                guard let f, let ventana = f.window, ventana.makeFirstResponder(f) else { return }
                (f.currentEditor() as? NSTextView)?.selectAll(nil)
            }
        }
        return f
    }

    func updateNSView(_ f: NSTextField, context: Context) {
        context.coordinator.padre = self
        context.coordinator.confirmaAlDejarLaVentana = context.environment.confirmaAlDejarLaVentana
        f.isEditable = activo
        f.isSelectable = activo
        if f.currentEditor() == nil, f.stringValue != texto { f.stringValue = texto }     // escribiendo, el texto es del usuario
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextField, context: Context) -> CGSize? {
        CGSize(width: anchoFlexible ? (proposal.width ?? ancho) : ancho, height: alto)
    }

    func makeCoordinator() -> Coordinador { Coordinador(self) }

    @MainActor
    final class Coordinador: NSObject, NSTextFieldDelegate {
        var padre: CampoTexto
        weak var campo: NSTextField?
        nonisolated(unsafe) private var monitor: Any?
        /// `confirmaAlDejarLaVentana`: el aviso de que la ventana del campo dejó de ser la activa, mientras se edita.
        nonisolated(unsafe) private var observador: NSObjectProtocol?
        var confirmaAlDejarLaVentana = false
        private var terminando = false

        init(_ p: CampoTexto) { padre = p }

        deinit {
            if let m = monitor { NSEvent.removeMonitor(m) }
            if let o = observador { NotificationCenter.default.removeObserver(o) }
        }

        /// Al tomar el foco, aunque no se escriba nada: el campo ya se queda con el teclado, así que desde aquí se vigila el
        /// clic fuera. Un `Button` plano no le quita el foco, y sin el monitor Espacio, C y ⌫ seguirían escribiendo en él.
        func empezar() {
            padre.enfocado = true
            // Un clic fuera del campo (la barra de transporte, los botones de la fila) también lo termina y lo confirma.
            quitarMonitor()
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] e in
                let ventana = e.window, punto = e.locationInWindow
                MainActor.assumeIsolated {
                    guard let self, let c = self.campo, ventana === c.window else { return }
                    if !c.bounds.contains(c.convert(punto, from: nil)) { self.terminar(confirmando: true) }
                }
                return e
            }
            // En un globo, que su ventana deje de ser la activa (un clic en el editor lo cierra) confirma lo escrito antes de
            // que el campo salga de ella: `terminar` confirma y pide `makeFirstResponder(nil)`, que termina la edición; el
            // `controlTextDidEndEditing` que sigue ve `terminando` y no vuelve a confirmar.
            if confirmaAlDejarLaVentana, let ventana = campo?.window {
                observador = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification,
                                                                    object: ventana, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self, self.campo?.currentEditor() != nil else { return }
                        self.terminar(confirmando: true)
                    }
                }
            }
        }

        /// Salir del campo sin ↩ ni Esc (un clic en otro lado, Tab): confirma lo escrito.
        func controlTextDidEndEditing(_ n: Notification) {
            quitarMonitor()
            padre.enfocado = false
            guard !terminando, let c = campo else { return }
            padre.confirmar(c.stringValue)
            c.stringValue = padre.texto
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy orden: Selector) -> Bool {
            switch orden {
            case #selector(NSResponder.insertNewline(_:)):
                let escrito = textView.string
                terminar(confirmando: true)
                padre.enter?(escrito)
            case #selector(NSResponder.cancelOperation(_:)):
                terminar(confirmando: false)
            case #selector(NSResponder.moveUp(_:)), #selector(NSResponder.moveUpAndModifySelection(_:)):
                dar(+1, textView)
            case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.moveDownAndModifySelection(_:)):
                dar(-1, textView)
            default:
                return false
            }
            return true
        }

        private func dar(_ flecha: Int, _ t: NSTextView) {
            guard let c = campo else { return }
            let mayusculas = NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false
            c.stringValue = padre.paso(flecha, mayusculas, c.stringValue, true)
            t.selectAll(nil)
        }

        /// Confirma (↩) o vuelve al valor (Esc) y le devuelve el foco a la vista raíz del editor.
        private func terminar(confirmando: Bool) {
            guard let c = campo, !terminando else { return }
            terminando = true
            defer { terminando = false }
            if confirmando { padre.confirmar(c.stringValue) } else { padre.cancelar() }
            c.stringValue = padre.texto
            var v: NSView? = c.superview
            while let x = v, !(x is VistaRaizEditor) { v = x.superview }
            c.window?.makeFirstResponder(v)
            quitarObservador()
            padre.enfocado = false
        }

        /// Quita el monitor del clic fuera y, si lo hay, el aviso de la ventana: los dos viven solo mientras se edita.
        private func quitarMonitor() {
            if let m = monitor { NSEvent.removeMonitor(m) }
            monitor = nil
            quitarObservador()
        }

        private func quitarObservador() {
            if let o = observador { NotificationCenter.default.removeObserver(o) }
            observador = nil
        }
    }
}

/// `.caja`: 28 pt, filete de 1 pt (1,5 pt de acento con el foco), el número a la derecha, una unidad opcional y las dos
/// flechas. Con `activa` en false se ve al 50 %, sin flechas y sin poderse escribir.
struct CajaCampo: View {
    let etiqueta: String
    let texto: String
    let ancho: CGFloat
    var unidad: String? = nil
    var activa = true
    /// Las muestras no pueden dibujar un campo de AppKit: pintan el texto.
    var dibujada = false
    /// `.caja.ch` del panel de estilos: 24 pt de alto, número de 12 pt, unidad de 11 pt y flechas de 14 × 10. Apagada
    /// conserva las flechas (inactivas) y queda al 40 %, como `.ctl.apagado`.
    var compacta = false
    let confirmar: (String) -> Void
    let paso: (Int, Bool, String, Bool) -> String
    let cancelar: () -> Void
    @State private var enfocado = false

    var body: some View {
        let letra: CGFloat = compacta ? 12 : 13, altoTexto: CGFloat = compacta ? 16 : 18, radio: CGFloat = compacta ? 6 : 7
        HStack(spacing: 0) {
            if dibujada {
                Text(texto).font(.system(size: letra, weight: .semibold)).monospacedDigit()
                    .frame(width: ancho, height: altoTexto, alignment: .trailing)
            } else {
                CampoTexto(texto: texto, ancho: ancho, etiqueta: etiqueta, activo: activa, enfocado: $enfocado,
                           confirmar: confirmar, paso: paso, cancelar: cancelar, tamanoLetra: letra, alto: altoTexto)
                    .frame(width: ancho, height: altoTexto)
            }
            if let unidad {
                Text(unidad).font(.system(size: compacta ? 11 : 12)).foregroundStyle(PaletaEditor.gris.color)
                    .padding(.leading, compacta ? 2 : 3).padding(.trailing, compacta ? 2 : 4)
            }
            if activa || compacta {
                VStack(spacing: 0) {
                    Flecha(arriba: true, compacta: compacta) { _ = paso(+1, NSEvent.modifierFlags.contains(.shift), texto, false) }
                    Flecha(arriba: false, compacta: compacta) { _ = paso(-1, NSEvent.modifierFlags.contains(.shift), texto, false) }
                }
                .padding(.leading, 1)
                .disabled(!activa)
            }
        }
        .padding(.leading, compacta ? 6 : 9).padding(.trailing, compacta ? 1 : 2)
        .frame(height: compacta ? 24 : 28)
        .background(RoundedRectangle(cornerRadius: radio).fill(PaletaEditor.ventana.color))
        .overlay(Filete(forma: RoundedRectangle(cornerRadius: radio),
                        color: enfocado ? PaletaEditor.acento.color : PaletaEditor.linea.color, grueso: enfocado))
        .opacity(activa ? 1 : compacta ? 0.4 : 0.5)
        .fixedSize()
    }
}

/// Una flecha de la caja: 16 × 12 pt (14 × 10 en la compacta) con el triángulo de 8 × 5.
private struct Flecha: View {
    let arriba: Bool
    var compacta = false
    let accion: () -> Void
    @State private var encima = false

    var body: some View {
        Button(action: accion) {
            Triangulo(arriba: arriba)
                .fill(encima ? PaletaEditor.texto.color : PaletaEditor.gris.color)
                .frame(width: 8, height: 5)
                .frame(width: compacta ? 14 : 16, height: compacta ? 10 : 12)
                .background(RoundedRectangle(cornerRadius: 3).fill(encima ? PaletaEditor.hover.color : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { encima = $0 }
        .accessibilityLabel(arriba ? L("Subir") : L("Bajar"))
    }
}

private struct Triangulo: Shape {
    let arriba: Bool
    func path(in r: CGRect) -> Path {
        var p = Path()
        if arriba {
            p.move(to: CGPoint(x: r.midX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        } else {
            p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        }
        p.closeSubpath()
        return p
    }
}

// MARK: Filete

/// Un grosor en puntos llevado a píxeles enteros de la pantalla. Un punto y medio son 3 píxeles en Retina y 2 en una pantalla
/// de un píxel por punto: allí 1,5 serían un píxel entero y otro a medias, y la línea se ve dispareja y sucia.
func grosorEntero(_ puntos: CGFloat, escala: CGFloat) -> CGFloat {
    let e = max(1, escala.rounded())
    return max(1, (puntos * e).rounded()) / e
}

/// El borde interior de un control del editor: 1 pt, o el grueso (1,5 pt, en píxeles enteros) cuando está elegido o enfocado.
struct Filete<Forma: InsettableShape>: View {
    let forma: Forma
    let color: Color
    var grueso = false
    @Environment(\.displayScale) private var escalaPantalla

    var body: some View {
        forma.strokeBorder(color, lineWidth: grueso ? grosorEntero(1.5, escala: escalaPantalla) : 1)
    }
}

/// El contorno de un dibujito de la interfaz (las formas de la cámara, la silueta de la pantalla): `puntos` de grosor, en
/// píxeles enteros de la pantalla. Con `estilo`, del color del texto que lo rodea.
struct Contorno<Forma: InsettableShape>: View {
    let forma: Forma
    var color: Color? = nil
    let puntos: CGFloat
    var trazos: [CGFloat] = []
    @Environment(\.displayScale) private var escalaPantalla

    var body: some View {
        let estilo = StrokeStyle(lineWidth: grosorEntero(puntos, escala: escalaPantalla), dash: trazos)
        if let color { forma.strokeBorder(color, style: estilo) } else { forma.strokeBorder(.foreground, style: estilo) }
    }
}
