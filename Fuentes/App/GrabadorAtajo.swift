import SwiftUI
import AppKit

/// Campo que recibe el atajo nuevo: al hacerle clic (o al abrirlo desde "Cambiar") queda esperando las teclas.
/// Exige ⌘, ⌥ o ⌃ y una tecla con carácter imprimible (`Atajo.desde`, `teclaDeAtajo`). Esc lo cancela.
/// Solo lee las teclas de esta app: mientras espera, un monitor LOCAL de teclado (`addLocalMonitorForEvents`, nunca global, sin
/// permisos) le entrega toda tecla antes que al menú y a la ventana, también cuando Ajustes acaba de abrirse y aún no es la
/// ventana activa de AppKit. El monitor es el único camino de las teclas mientras espera.
final class CampoGrabador: NSView {
    var alCambiarEstado: (Bool) -> Void = { _ in }
    var alElegir: (Atajo) -> Void = { _ in }
    var alUnaSola: () -> Void = {}

    /// Solo acepta ser primer respondedor cuando se le pide (clic, "Cambiar" o la acción de accesibilidad). Si lo aceptara
    /// siempre, AppKit lo elegiría como primer respondedor inicial al abrir Ajustes y grabaría el primer atajo que llegara.
    private var pedido = false
    override var acceptsFirstResponder: Bool { pedido }

    /// Deja el campo esperando teclas.
    func esperarTeclas() {
        pedido = true
        if window?.makeFirstResponder(self) != true { pedido = false }
    }

    override func mouseDown(with event: NSEvent) { esperarTeclas() }

    override func becomeFirstResponder() -> Bool {
        alCambiarEstado(true)
        encenderMonitor()
        return true
    }

    override func resignFirstResponder() -> Bool {
        pedido = false
        apagarMonitor()
        alCambiarEstado(false)
        return true
    }

    private var monitor: Any?

    /// Existe solo mientras el campo espera. Toma la tecla (devuelve nil) cuando el campo sigue siendo el primer respondedor de su
    /// ventana, que está a la vista y es la ventana de la tecla, la activa o la principal.
    private func encenderMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            MainActor.assumeIsolated {
                guard let self, let w = self.window, self.pedido, w.firstResponder === self, w.isVisible,
                      e.window === w || w.isKeyWindow || w.isMainWindow else { return e }
                self.tomar(e)
                return nil
            }
        }
    }

    private func apagarMonitor() {
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { apagarMonitor() }
    }

    deinit { if let m = monitor { NSEvent.removeMonitor(m) } }

    /// Los atajos con ⌘ llegan aquí antes que al menú: mientras graba, el campo se los queda.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else { return false }
        tomar(event)
        return true
    }

    override func keyDown(with event: NSEvent) { tomar(event) }

    private func tomar(_ e: NSEvent) {
        let mods = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if e.keyCode == 53, mods.intersection([.command, .option, .control, .shift]).isEmpty {     // Esc
            window?.makeFirstResponder(nil)
            return
        }
        // La tecla sin modificadores: con ⇧ pulsado `charactersIgnoringModifiers` daría "@" en lugar de "2".
        let crudo = e.characters(byApplyingModifiers: []) ?? e.charactersIgnoringModifiers ?? ""
        guard let tecla = teclaDeAtajo(crudo) else { NSSound.beep(); return }
        switch Atajo.evaluar(tecla: UInt32(e.keyCode), caracter: tecla,
                             comando: mods.contains(.command), opcion: mods.contains(.option),
                             control: mods.contains(.control), mayusculas: mods.contains(.shift)) {
        case .valido(let atajo):
            window?.makeFirstResponder(nil)
            alElegir(atajo)
        case .unaSola:          // suena, avisa y sigue esperando
            NSSound.beep()
            alUnaSola()
        case .invalido:
            NSSound.beep()
        }
    }
}

/// El campo de la maqueta (`.grabador .campo`): las teclas del atajo en casillas, o la invitación mientras espera.
struct GrabadorAtajo: View {
    var atajo: Atajo
    @Binding var grabando: Bool
    /// Pide que el campo quede esperando teclas (al abrir Ajustes desde "Cambiar").
    /// El aviso de las dos teclas, si se está viendo: es también el valor de accesibilidad del campo.
    var aviso: String? = nil
    var alUnaSola: () -> Void = {}
    @Binding var enfocar: Bool
    var capaNativa = true
    var etiqueta = L("Atajo para grabar y parar")
    var alElegir: (Atajo) -> Void

    var body: some View {
        HStack(spacing: 3) {
            if grabando {
                Text(L("Presiona las teclas")).font(Diseno.letra(12)).foregroundStyle(Diseno.gris).lineaCSS(12)
                    .padding(.horizontal, 4)
            } else {
                ForEach(Array(atajo.texto.enumerated()), id: \.offset) { _, c in TeclaVista(texto: String(c)) }
            }
        }
        .padding(.horizontal, 6)
        .frame(minWidth: 96, minHeight: 28, maxHeight: 28)
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(grabando ? Diseno.tinta : Diseno.campoBorde, lineWidth: 1))
        .overlay { if capaNativa { CapaGrabador(grabando: $grabando, enfocar: $enfocar, alElegir: alElegir, alUnaSola: alUnaSola) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(etiqueta)
        .accessibilityValue(aviso ?? (grabando ? L("Esperando las teclas nuevas") : atajo.texto))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { enfocar = true }          // pulsar con VoiceOver = el clic
    }
}

/// Una casilla de tecla (`.tecla`): 20 pt de alto, fondo suave y filo interior.
private struct TeclaVista: View {
    var texto: String
    var body: some View {
        Text(texto).font(Diseno.letra(12, .semibold)).lineaCSS(12)
            .padding(.horizontal, 5)
            .frame(minWidth: 20, minHeight: 20, maxHeight: 20)
            .background(RoundedRectangle(cornerRadius: 5).fill(Diseno.suave))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Diseno.teclaBorde, lineWidth: 1))
    }
}

/// El `NSView` que recibe el clic y las teclas, encima del dibujo.
private struct CapaGrabador: NSViewRepresentable {
    @Binding var grabando: Bool
    @Binding var enfocar: Bool
    var alElegir: (Atajo) -> Void
    var alUnaSola: () -> Void

    func makeNSView(context: Context) -> CampoGrabador { CampoGrabador() }

    func updateNSView(_ v: CampoGrabador, context: Context) {
        v.alCambiarEstado = { [binding = $grabando] estado in
            DispatchQueue.main.async { binding.wrappedValue = estado }
        }
        v.alElegir = alElegir
        v.alUnaSola = alUnaSola
        if enfocar {
            // Espera a que la vista esté en su ventana (recién abierta) y entonces queda lista.
            DispatchQueue.main.async {
                if v.window != nil { v.esperarTeclas(); enfocar = false }
            }
        }
    }
}
