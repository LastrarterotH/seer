import AppKit
import SwiftUI
import Observation

/// La tarjeta del aviso en vivo (`#aviso`, 348 pt): ícono, título, cuerpo, el medidor con el nombre del micrófono si es
/// el aviso del micrófono, y los botones. Lo que toca a la persona va en `alAccion`.
struct VistaAviso: View {
    let aviso: AvisoEnVivo
    let nivel: NivelVivo
    var alAccion: (AccionAviso) -> Void = { _ in }
    var alCambiarAlto: (CGFloat) -> Void = { _ in }

    static let ancho: CGFloat = 348

    var body: some View {
        let c = contenido(aviso)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                Icono(glifo: glifo, tamano: 18, trazo: 1.6).padding(.top, 1)
                VStack(alignment: .leading, spacing: 3) {
                    Text(c.titulo)
                        .font(Diseno.letra(14, .semibold))
                        .tracking(Diseno.espaciado(-0.005, 14))
                    Text(c.cuerpo)
                        .font(Diseno.letra(12.5))
                        .lineSpacing(2.5)            // line-height 1,4 de la maqueta
                        .foregroundStyle(Diseno.gris)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            }
            if case .microfonoMudo(_, let nombre, _) = aviso {
                HStack(spacing: 10) {
                    MedidorVivo(nivel: nivel, ancho: 132)
                    Text(nombreCorto(nombre)).font(Diseno.letra(12)).lineaCSS(12).foregroundStyle(Diseno.gris).lineLimit(1)
                }
                .padding(.top, 12).padding(.leading, 28)
            }
            HStack(spacing: 8) {
                ForEach(c.acciones, id: \.self) { a in
                    BotonTarjeta(texto: etiqueta(a), estilo: a == .ignorar ? .secundario : .principal) { alAccion(a) }
                }
            }
            .padding(.top, 12).padding(.leading, 28)
        }
        .padding(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))
        .frame(width: Self.ancho, alignment: .leading)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: Diseno.radio))
        .overlay(RoundedRectangle(cornerRadius: Diseno.radio).strokeBorder(Color.black.opacity(0.2), lineWidth: Diseno.filo))
        .foregroundStyle(Diseno.tinta)
        .environment(\.colorScheme, .light)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { alCambiarAlto($0) }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// El de la maqueta para el micrófono; la cámara y el disco usan la alerta.
    private var glifo: Glifo {
        if case .microfonoMudo = aviso { return .micX }
        return .alerta
    }
}

/// Lo que cambia de un aviso a otro, para que la tarjeta se actualice en su lugar (cada segundo, el título del micrófono).
@MainActor @Observable
final class EstadoAviso {
    var aviso: AvisoEnVivo = .pocoEspacio
    @ObservationIgnored var alAccion: (AccionAviso) -> Void = { _ in }
}

/// Acepta el primer clic: el aviso nunca es la ventana activa y la app está inactiva mientras se graba.
private final class VistaAnfitriona<Raiz: View>: NSHostingView<Raiz> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct RaizAviso: View {
    let estado: EstadoAviso
    let nivel: NivelVivo
    var alCambiarAlto: (CGFloat) -> Void

    var body: some View {
        VistaAviso(aviso: estado.aviso, nivel: nivel, alAccion: { estado.alAccion($0) }, alCambiarAlto: alCambiarAlto)
    }
}

/// El aviso en vivo bajo el ícono de la barra, alineado a su borde derecho. Es un panel que no activa la app ni toma el
/// teclado; es una ventana de esta app, así que el filtro de captura lo deja fuera del video.
final class VentanaAviso: NSPanel {
    private let estado = EstadoAviso()
    private var hosting: VistaAnfitriona<RaizAviso>!
    private var icono = CGRect.zero
    private var areaVisible = CGRect.zero
    private var alto: CGFloat = 0
    private let nivel: NivelVivo
    private var generacion = 0          // anima una sola aparición o desaparición a la vez

    private static let duracion = 0.15
    private static let desliz: CGFloat = 6

    init(nivel: NivelVivo) {
        self.nivel = nivel
        super.init(contentRect: NSRect(x: 0, y: 0, width: VistaAviso.ancho, height: 120),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .statusBar
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = true
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let raiz = RaizAviso(estado: estado, nivel: nivel) { [weak self] h in
            MainActor.assumeIsolated { self?.ajustar(alto: h) }
        }
        let h = VistaAnfitriona(rootView: raiz)
        h.sizingOptions = []
        h.autoresizingMask = [.width, .height]
        h.frame = NSRect(x: 0, y: 0, width: VistaAviso.ancho, height: 120)
        hosting = h
        contentView = h
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    private var sinMovimiento: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Muestra el aviso (o lo actualiza en su lugar si ya está a la vista). `icono` está en coordenadas de pantalla.
    func mostrar(_ a: AvisoEnVivo, bajo icono: CGRect, alAccion: @escaping (AccionAviso) -> Void) {
        estado.aviso = a
        estado.alAccion = alAccion
        self.icono = icono
        let centro = CGPoint(x: icono.midX, y: icono.midY)
        let pantalla = NSScreen.screens.first { $0.frame.contains(centro) } ?? NSScreen.main ?? NSScreen.screens[0]
        areaVisible = pantalla.visibleFrame

        let visible = isVisible && alphaValue > 0
        if !visible { generacion += 1 }
        alto = altoDeTarjeta(a)        // siempre el de la tarjeta de este aviso: un cambio de aviso no espera a `ajustar`
        let destino = ubicarPanel(icono: icono, visible: areaVisible, tamano: CGSize(width: VistaAviso.ancho, height: alto))
        if visible {
            setFrame(destino, display: true)
            return
        }
        if sinMovimiento {
            alphaValue = 1
            setFrame(destino, display: true)
        } else {
            alphaValue = 0
            setFrame(destino.offsetBy(dx: 0, dy: Self.desliz), display: true)
        }
        orderFrontRegardless()
        invalidateShadow()
        if !sinMovimiento {
            NSAnimationContext.runAnimationGroup { c in
                c.duration = Self.duracion
                c.timingFunction = CAMediaTimingFunction(name: .easeOut)
                animator().alphaValue = 1
                animator().setFrame(destino, display: true)
            }
        }
    }

    func ocultar() {
        guard isVisible else { return }
        generacion += 1
        let mia = generacion
        if sinMovimiento { orderOut(nil); return }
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
            }
        })
    }

    /// Lo que mide la tarjeta de `a` al ancho de la ventana. Con `sizingOptions = []` el `fittingSize` del contenido de la
    /// ventana es 0, así que se mide en una vista aparte con el tamaño ideal de SwiftUI.
    private func altoDeTarjeta(_ a: AvisoEnVivo) -> CGFloat {
        let medida = NSHostingView(rootView: VistaAviso(aviso: a, nivel: nivel))
        medida.frame = NSRect(x: 0, y: 0, width: VistaAviso.ancho, height: 10)
        medida.layoutSubtreeIfNeeded()
        return max(medida.fittingSize.height, 1)
    }

    /// Para las muestras `--dibujar`: arma la ventana como la mostraría `mostrar` (sin ponerla en pantalla) y dibuja su
    /// contenido al tamaño exacto de la ventana, a 2x.
    func imagenDeMuestra(_ a: AvisoEnVivo) -> CGImage? {
        estado.aviso = a
        let h = altoDeTarjeta(a)
        setContentSize(NSSize(width: VistaAviso.ancho, height: h))
        hosting.frame = NSRect(x: 0, y: 0, width: VistaAviso.ancho, height: h)
        hosting.layoutSubtreeIfNeeded()
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(VistaAviso.ancho * 2), pixelsHigh: Int((h * 2).rounded()),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }
        rep.size = NSSize(width: VistaAviso.ancho, height: h)
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        return rep.cgImage
    }

    /// El contenido cambió de alto: el aviso crece o se achica manteniendo su borde de arriba bajo el ícono.
    private func ajustar(alto h: CGFloat) {
        guard h > 0, abs(h - alto) > 0.5 else { return }
        alto = h
        guard isVisible else { return }
        setFrame(ubicarPanel(icono: icono, visible: areaVisible, tamano: CGSize(width: VistaAviso.ancho, height: alto)), display: true)
        invalidateShadow()
    }
}

