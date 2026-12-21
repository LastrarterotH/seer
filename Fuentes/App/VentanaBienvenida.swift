import AppKit
import SwiftUI
import Observation

/// Lo que mueve la tarjeta en vivo: la escala de entrada y de salida (el fundido lo da la ventana).
@MainActor @Observable
final class EstadoBienvenida {
    var entro = false
    var saliendo = false
    /// Dónde va el brillo (0 a 1). Se anima con `withAnimation`: lo interpola el motor de render, sin reevaluar la vista por fotograma.
    var avance = 0.0
}

/// La tarjeta de la bienvenida: el ícono, el logotipo, la frase, la autoría y la versión, sobre blanco nacarado con una sombra
/// dibujada en dos capas y un brillo de espejo que la cruza. La usan la ventana y las muestras.
/// En vivo el brillo sale de `estado.avance`; en las muestras, de `brillo`; sin ninguno no hay brillo.
struct VistaBienvenida: View {
    static let ancho: CGFloat = 440, alto: CGFloat = 300
    static let radio: CGFloat = 22
    /// Espacio transparente alrededor de la tarjeta para que quepa su sombra.
    static let margen: CGFloat = 40

    /// El ícono se dibuja una sola vez.
    private static let icono = DibujoMarca.iconoApp(lado: 192)

    var estado: EstadoBienvenida? = nil
    var brillo: Double? = nil
    var sinMovimiento = false

    var body: some View {
        tarjeta(brillo: sinMovimiento ? nil : (estado?.avance ?? brillo))
        .padding(Self.margen)
        .scaleEffect(escala)
    }

    private var escala: CGFloat {
        guard let estado, !sinMovimiento else { return 1 }
        if estado.saliendo { return Bienvenida.escalaSalida }
        return estado.entro ? 1 : Bienvenida.escalaEntrada
    }

    private func tarjeta(brillo: Double?) -> some View {
        let forma = RoundedRectangle(cornerRadius: Self.radio, style: .continuous)
        // El brillo pasa con fuerza por el fondo y a un tercio por el contenido, para que el negro siga oscuro y el rojo, rojo.
        return contenido
            .frame(width: Self.ancho, height: Self.alto)
            .overlay { if let brillo { banda(avance: brillo, fuerza: 0.3) } }
            .background {
                ZStack {
                    LinearGradient(colors: [Color(red: 1, green: 1, blue: 1),
                                            Color(red: 0xF4 / 255, green: 0xF4 / 255, blue: 0xF7 / 255)],
                                   startPoint: .top, endPoint: .bottom)
                    if let brillo { banda(avance: brillo, fuerza: 1) }
                }
            }
            .clipShape(forma)
            .overlay(forma.strokeBorder(Color.black.opacity(0.05), lineWidth: 0.5))
            .background(forma.fill(Color.white)
                .shadow(color: .black.opacity(0.18), radius: 26, y: 12)
                .shadow(color: .black.opacity(0.08), radius: 5, y: 2))
            .environment(\.colorScheme, .light)
    }

    private var contenido: some View {
        VStack(spacing: 0) {
            if let img = Self.icono {
                Image(decorative: img, scale: 2).resizable().frame(width: 96, height: 96)
            }
            Logotipo(tamano: 40)
            Text(Bienvenida.frase)
                .font(Diseno.letra(15))
                .foregroundStyle(Diseno.tinta)
                .padding(.top, 6)
            Rectangle().fill(Diseno.linea).frame(width: 40, height: Diseno.filo * 2).padding(.top, 18)
            VStack(spacing: 3) {
                Text(CreditosSeer.direccion)
                Text(CreditosSeer.desarrollo)
            }
            .font(Diseno.letra(12))
            .foregroundStyle(Diseno.gris)
            .padding(.top, 16)
        }
        .frame(width: Self.ancho, height: Self.alto)
        .overlay(alignment: .topTrailing) {
            Text(L("versión \(Marca.version)"))
                .font(Diseno.letra(11))
                .foregroundStyle(Diseno.gris2)
                .padding(.trailing, 16).padding(.top, 14)
        }
    }

    /// La banda del espejo: una sola franja inclinada de izquierda a derecha, con un borde frío suave a cada lado y un núcleo
    /// blanco nítido al centro, con caída continua (sin estrías). Mide cerca del 20 % del ancho de la tarjeta.
    private func banda(avance: Double, fuerza: Double) -> some View {
        let frio = Color(red: 0xE3 / 255, green: 0xE7 / 255, blue: 0xEF / 255)
        let ancho = Self.ancho * 0.2
        let recorrido = Self.ancho + ancho * 3
        // Dos campanas de coseno superpuestas: la fría, ancha, y la blanca, angosta, sin escalones.
        func campana(_ x: Double, _ semiancho: Double) -> Double {
            let d = abs(x - 0.5) / semiancho
            return d >= 1 ? 0 : 0.5 * (1 + cos(Double.pi * d))
        }
        let puntos = stride(from: 0.0, through: 1.0, by: 0.05).map { $0 }
        func gradiente(_ color: Color, _ semiancho: Double, _ pico: Double) -> LinearGradient {
            LinearGradient(stops: puntos.map { .init(color: color.opacity(pico * fuerza * campana($0, semiancho)), location: $0) },
                           startPoint: .leading, endPoint: .trailing)
        }
        return ZStack {
            Rectangle().fill(gradiente(frio, 0.5, 0.55))
            Rectangle().fill(gradiente(.white, 0.22, 1))
        }
        .frame(width: ancho, height: Self.alto * 2)
        .rotationEffect(.degrees(Bienvenida.brilloGrados))
        .offset(x: -recorrido / 2 + recorrido * avance)
        .allowsHitTesting(false)
    }
}

/// Ventana sin borde que no activa la app. Si llega a ser la principal, Escape la cierra.
final class VentanaBienvenidaPanel: NSPanel {
    var alEscape: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { alEscape?() } else { super.keyDown(with: event) }
    }
    override func cancelOperation(_ sender: Any?) { alEscape?() }
}

/// La bienvenida al abrir Seer: aparece con un fundido, se queda `Bienvenida.visible` y se va sola; un clic la cierra antes.
/// No activa la app ni toma el foco, y nunca sale en una grabación.
@MainActor
final class VentanaBienvenida {
    private var ventana: VentanaBienvenidaPanel?
    private var tarea: DispatchWorkItem?
    private var alCerrar: (() -> Void)?
    private var estado: EstadoBienvenida?

    var abierta: Bool { ventana != nil }

    /// Muestra la bienvenida; `alCerrar` corre una vez, cuando termina su fundido de salida (o al cerrarse sin él).
    func mostrar(alCerrar: @escaping () -> Void) {
        guard ventana == nil else { return }
        self.alCerrar = alCerrar
        let lado = VistaBienvenida.margen * 2
        let tamano = NSSize(width: VistaBienvenida.ancho + lado, height: VistaBienvenida.alto + lado)
        let panel = VentanaBienvenidaPanel(
            contentRect: NSRect(origin: .zero, size: tamano),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false      // la sombra la dibuja la tarjeta
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .transient, .ignoresCycle, .fullScreenAuxiliary]
        panel.sharingType = .none
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.alEscape = { [weak self] in self?.cerrar() }
        let sinMovimiento = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let estado = EstadoBienvenida()
        self.estado = estado
        let vista = NSHostingView(rootView: VistaBienvenida(estado: estado, sinMovimiento: sinMovimiento)
            .contentShape(Rectangle())      // un clic en el margen o en la sombra también cierra
            .onTapGesture { [weak self] in self?.cerrar() })
        vista.frame = NSRect(origin: .zero, size: tamano)
        panel.contentView = vista
        if let pantalla = NSScreen.main ?? NSScreen.screens.first {
            let m = pantalla.visibleFrame
            panel.setFrameOrigin(NSPoint(x: m.midX - tamano.width / 2, y: m.midY - tamano.height / 2))
        }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        ventana = panel
        NSAnimationContext.runAnimationGroup { c in
            c.duration = Bienvenida.entrada
            c.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
        withAnimation(.easeOut(duration: Bienvenida.entrada)) { estado.entro = true }
        if !sinMovimiento { programarBrillos(estado) }
        let t = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.cerrar() } }
        tarea = t
        DispatchQueue.main.asyncAfter(deadline: .now() + Bienvenida.entrada + Bienvenida.visible, execute: t)
    }

    /// Cada pasada del brillo: sale de afuera por la izquierda y, con ease in-out, cruza hasta afuera por la derecha; después vuelve
    /// sin animar. Solo cambia el estado al empezar y al terminar cada pasada.
    private func programarBrillos(_ estado: EstadoBienvenida) {
        for inicio in Bienvenida.brillos {
            DispatchQueue.main.asyncAfter(deadline: .now() + inicio) { [weak self] in
                MainActor.assumeIsolated {
                    guard self?.estado === estado else { return }
                    withAnimation(.easeInOut(duration: Bienvenida.brilloDuracion)) { estado.avance = 1 }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + inicio + Bienvenida.brilloDuracion + 0.05) { [weak self] in
                MainActor.assumeIsolated {
                    guard self?.estado === estado else { return }
                    var t = Transaction(); t.disablesAnimations = true
                    withTransaction(t) { estado.avance = 0 }
                }
            }
        }
    }

    /// Cierra con el fundido de salida; con `alInstante`, sin fundido (una grabación está por empezar).
    func cerrar(alInstante: Bool = false) {
        guard let panel = ventana else { return }
        ventana = nil
        tarea?.cancel(); tarea = nil
        let terminar = { [weak self] in
            panel.orderOut(nil)
            panel.contentView = nil
            self?.estado = nil
            let f = self?.alCerrar; self?.alCerrar = nil
            f?()
        }
        if alInstante { terminar(); return }
        withAnimation(.easeIn(duration: Bienvenida.salida)) { estado?.saliendo = true }
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = Bienvenida.salida
            panel.animator().alphaValue = 0
        }, completionHandler: { MainActor.assumeIsolated { terminar() } })
    }
}
