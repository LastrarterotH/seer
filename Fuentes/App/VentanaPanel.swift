import AppKit
import SwiftUI

/// El panel bajo el ícono de la barra. No activa la app, pero recibe teclas (Esc).
/// Se cierra con Esc, con un clic fuera (monitor global solo de mouse) o cuando una acción abre otra pieza.
final class VentanaPanel: NSPanel {
    private let modelo: ModeloApp
    private let medidas = MedidasPanel()
    private var hosting: NSHostingView<VistaPanel>!
    private var icono = CGRect.zero
    private var areaVisible = CGRect.zero
    private var alto: CGFloat = 0
    private var monitor: Any?
    private var generacion = 0          // anima una sola apertura o cierre a la vez

    private static let duracion = 0.15
    private static let desliz: CGFloat = 6

    init(modelo: ModeloApp) {
        self.modelo = modelo
        super.init(contentRect: NSRect(x: 0, y: 0, width: Diseno.ancho, height: 300),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .statusBar
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let vista = VistaPanel(modelo: modelo, medidas: medidas) { [weak self] h in
            MainActor.assumeIsolated { self?.ajustar(alto: h) }
        }
        let h = NSHostingView(rootView: vista)
        h.sizingOptions = []
        h.autoresizingMask = [.width, .height]
        h.frame = NSRect(x: 0, y: 0, width: Diseno.ancho, height: 300)
        hosting = h
        contentView = h
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { cerrar() }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { cerrar() } else { super.keyDown(with: event) }
    }

    private var sinMovimiento: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Abre el panel bajo el ícono (marco en coordenadas de pantalla).
    func mostrar(bajo icono: CGRect) {
        generacion += 1
        self.icono = icono
        let centro = CGPoint(x: icono.midX, y: icono.midY)
        let pantalla = NSScreen.screens.first { $0.frame.contains(centro) } ?? NSScreen.main ?? NSScreen.screens[0]
        areaVisible = pantalla.visibleFrame
        medidas.altoMaximo = icono.minY - 5 - (areaVisible.minY + 8)
        modelo.marcoIcono = icono
        modelo.panelAbierto = true
        modelo.tarjetas.marcarVistas()
        modelo.refrescar()

        hosting.layoutSubtreeIfNeeded()
        if alto <= 0 { alto = hosting.fittingSize.height }
        if alto <= 0 { alto = 300 }            // el alto real llega enseguida por `ajustar`
        let destino = ubicarPanel(icono: icono, visible: areaVisible, tamano: CGSize(width: Diseno.ancho, height: alto))
        if sinMovimiento {
            alphaValue = 1
            setFrame(destino, display: true)
        } else {
            alphaValue = 0
            setFrame(destino.offsetBy(dx: 0, dy: Self.desliz), display: true)
        }
        orderFrontRegardless()
        makeKey()
        invalidateShadow()
        if !sinMovimiento {
            let mia = generacion
            NSAnimationContext.runAnimationGroup({ c in
                c.duration = Self.duracion
                c.timingFunction = CAMediaTimingFunction(name: .easeOut)
                animator().alphaValue = 1
                animator().setFrame(destino, display: true)
            }, completionHandler: { [weak self] in
                // Un `ajustar` que llegó durante la animación quedó pisado por ella: se vuelve a aplicar el alto más reciente.
                MainActor.assumeIsolated {
                    guard let self, self.generacion == mia, self.modelo.panelAbierto else { return }
                    self.setFrame(ubicarPanel(icono: self.icono, visible: self.areaVisible,
                                              tamano: CGSize(width: Diseno.ancho, height: self.alto)), display: true)
                    self.invalidateShadow()
                }
            })
        }
        if monitor == nil {
            monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated { self?.cerrar() }
            }
        }
    }

    /// Cierra el panel. `alTerminar` se llama cuando ya no está en pantalla (por ejemplo, antes de abrir un cuadro modal).
    func cerrar(alTerminar: (() -> Void)? = nil) {
        guard modelo.panelAbierto else { alTerminar?(); return }
        generacion += 1
        let mia = generacion
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
        modelo.panelAbierto = false
        if sinMovimiento { orderOut(nil); alTerminar?(); return }
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = Self.duracion
            c.timingFunction = CAMediaTimingFunction(name: .easeIn)
            animator().alphaValue = 0
            animator().setFrame(frame.offsetBy(dx: 0, dy: Self.desliz), display: true)
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                if let self, self.generacion == mia {
                    self.orderOut(nil)
                    self.alphaValue = 1
                }
                alTerminar?()
            }
        })
    }

    /// El contenido cambió de alto: el panel crece o se achica manteniendo el borde de arriba bajo el ícono.
    private func ajustar(alto h: CGFloat) {
        guard h > 0, abs(h - alto) > 0.5 else { return }
        alto = h
        guard modelo.panelAbierto else { return }
        setFrame(ubicarPanel(icono: icono, visible: areaVisible, tamano: CGSize(width: Diseno.ancho, height: alto)), display: true)
        invalidateShadow()
    }
}
