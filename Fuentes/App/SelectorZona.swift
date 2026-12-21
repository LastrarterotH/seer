import Foundation
import AppKit

/// Lo que comparten las ventanas del selector (una por pantalla): la zona en coordenadas globales de macOS
/// (origen abajo a la izquierda), la proporción elegida y si la zona sigue siendo la anterior sin cambios.
final class EstadoSelector {
    var zona: CGRect?
    var proporcion = Proporcion.libre
    var esUltima = false
    var cambio: () -> Void = {}
    /// Marcos de todas las pantallas: la que contiene el centro de la zona lleva los controles.
    /// Vacío: cada vista decide por su cuenta (las muestras).
    var pantallas: [CGRect] = []

    init(previa: CGRect?, pantallas: [CGRect] = []) {
        self.pantallas = pantallas
        zona = previa
        esUltima = previa != nil
        proporcion = previa.map(Proporcion.detectada) ?? .libre
    }
}

private final class VentanaSelector: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Una pantalla del selector. Dibuja la maqueta `#zona`: pantalla oscurecida salvo la zona, 8 tiradores, la medida
/// arriba, la barra de proporciones abajo y la pastilla de ayuda. Dibuja y atiende el mouse por su cuenta.
final class VistaSelector: NSView {
    var alConfirmar: ((CGRect) -> Void)?
    var alCancelar: (() -> Void)?
    private let estado: EstadoSelector
    /// Marco de esta pantalla en coordenadas globales y su escala (para dar las medidas en píxeles).
    private let marcoPantalla: CGRect
    private let escala: Double

    private enum Gesto {
        case dibujar(inicio: CGPoint, movido: Bool)
        case mover(inicio: CGPoint, zona: CGRect)
        case tirador(Tirador, zona: CGRect)
    }
    private var gesto: Gesto?

    init(marcoPantalla: CGRect, escala: Double, estado: EstadoSelector) {
        self.marcoPantalla = marcoPantalla
        self.escala = escala
        self.estado = estado
        super.init(frame: NSRect(origin: .zero, size: marcoPantalla.size))
    }
    required init?(coder: NSCoder) { fatalError("no se usa") }

    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Medidas de la maqueta

    private static let tinta = NSColor(srgbRed: 0x11 / 255, green: 0x11 / 255, blue: 0x13 / 255, alpha: 1)
    private static let gris = NSColor(srgbRed: 0x6E / 255, green: 0x6E / 255, blue: 0x73 / 255, alpha: 1)
    private static let gris2 = NSColor(srgbRed: 0xA1 / 255, green: 0xA1 / 255, blue: 0xA6 / 255, alpha: 1)
    private static let linea = NSColor(srgbRed: 0xE5 / 255, green: 0xE5 / 255, blue: 0xEA / 255, alpha: 1)
    private static let suave = NSColor(srgbRed: 0xF5 / 255, green: 0xF5 / 255, blue: 0xF7 / 255, alpha: 1)
    private static let teclaBorde = NSColor(srgbRed: 0xDC / 255, green: 0xDC / 255, blue: 0xE1 / 255, alpha: 1)

    private func texto(_ s: String, _ tamano: CGFloat, _ peso: NSFont.Weight, _ color: NSColor) -> NSAttributedString {
        NSAttributedString(string: s, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: tamano, weight: peso), .foregroundColor: color,
        ])
    }

    /// Dibuja `s` con su caja centrada en vertical sobre `medio`, empezando en `x`.
    private func poner(_ s: NSAttributedString, x: CGFloat, medio: CGFloat) {
        s.draw(at: NSPoint(x: x, y: medio - s.size().height / 2))
    }

    /// Medida, tiradores y barra de proporciones se dibujan y atienden solo en la pantalla de la zona.
    private var llevaControles: Bool {
        guard let z = estado.zona else { return false }
        if estado.pantallas.isEmpty { return marcoPantalla.contains(CGPoint(x: z.midX, y: z.midY)) }
        guard let i = pantallaConControles(zona: z, pantallas: estado.pantallas) else { return false }
        return estado.pantallas[i] == marcoPantalla
    }

    private var zonaLocal: CGRect? {
        estado.zona?.offsetBy(dx: -marcoPantalla.minX, dy: -marcoPantalla.minY)
    }

    private var medidasEnPixeles: String {
        guard let z = estado.zona else { return "" }
        if let g = geometriaZona(z, pantalla: marcoPantalla, escala: escala) { return textoMedidas(g.ancho, g.alto) }
        // Menos de 64 pt (o fuera de esta pantalla): se muestra lo que mide, par y en píxeles.
        func par(_ v: Double) -> Int { Int((v * escala).rounded(.down)) & ~1 }
        return textoMedidas(par(z.width), par(z.height))
    }

    private struct Disposicion {
        var medida: CGRect
        var textoMedida: NSAttributedString
        var textoExtra: NSAttributedString?
        var barra: CGRect
        var botones: [(Proporcion, CGRect)]
        var usar: CGRect
        var separador: CGRect
    }

    private func disposicion(_ z: CGRect) -> Disposicion {
        let muyChica = esMuyChica(estado.zona ?? .zero)
        let t = texto(medidasEnPixeles, 12.5, muyChica ? .bold : .semibold, Self.tinta)
        var extra: NSAttributedString?
        if muyChica { extra = texto(L("Muy chica"), 12.5, .semibold, Self.tinta) }
        else if estado.esUltima { extra = texto(L("Última zona"), 12.5, .regular, Self.gris) }
        let anchoMedida = 10 + t.size().width + (extra.map { 10 + $0.size().width } ?? 0) + 10
        var medida = CGRect(x: z.minX - 1, y: z.maxY + 6, width: anchoMedida.rounded(.up), height: 24)
        if medida.maxY > bounds.maxY { medida.origin = CGPoint(x: z.minX + 8, y: z.maxY - 6 - 24) }

        // Barra: relleno 3, botones de 26 de alto, 2 de separación.
        var x: CGFloat = 3
        var botones: [(Proporcion, CGRect)] = []
        var relativos: [(Proporcion, CGRect)] = []
        for p in Proporcion.allCases {
            let ancho = (texto(p.texto, 12.5, .medium, Self.gris).size().width + 22).rounded(.up)
            relativos.append((p, CGRect(x: x, y: 3, width: ancho, height: 26)))
            x += ancho + 2
        }
        let separador = CGRect(x: x + 6, y: 3 + 5, width: 1, height: 16)
        x += 13 + 2
        let anchoUsar = (texto(L("Usar esta zona"), 12.5, .semibold, Self.tinta).size().width + 22).rounded(.up)
        let usarRel = CGRect(x: x, y: 3, width: anchoUsar, height: 26)
        x += anchoUsar + 3
        var barra = CGRect(x: z.minX - 1, y: z.minY - 12 - 32, width: x, height: 32)
        if barra.minY < bounds.minY + 8 { barra.origin.y = z.minY + 12 }
        barra.origin.x = max(bounds.minX + 8, min(barra.minX, bounds.maxX - barra.width - 8))
        for (p, r) in relativos { botones.append((p, r.offsetBy(dx: barra.minX, dy: barra.minY))) }
        return Disposicion(medida: medida, textoMedida: t, textoExtra: extra, barra: barra, botones: botones,
                           usar: usarRel.offsetBy(dx: barra.minX, dy: barra.minY),
                           separador: separador.offsetBy(dx: barra.minX, dy: barra.minY))
    }

    // MARK: Dibujo

    override func draw(_ dirtyRect: NSRect) {
        // Un velo casi invisible: un fondo con alfa 0 dejaría pasar los clics por el hueco de la zona.
        NSColor(white: 0, alpha: 0.01).setFill()
        bounds.fill()

        let velo = NSBezierPath(rect: bounds)
        if let z = zonaLocal { velo.append(NSBezierPath(rect: z)); velo.windingRule = .evenOdd }
        NSColor(srgbRed: 12 / 255, green: 12 / 255, blue: 16 / 255, alpha: 0.56).setFill()
        velo.fill()

        if let z = zonaLocal {
            NSColor.white.setStroke()
            let borde = NSBezierPath(rect: z.insetBy(dx: -0.5, dy: -0.5))
            borde.lineWidth = 1
            borde.stroke()
            if llevaControles {
                let d = disposicion(z)
                dibujarTiradores(z)
                dibujarMedida(d)
                dibujarBarra(d)
            }
        }
        dibujarPastilla()
    }

    private func dibujarTiradores(_ z: CGRect) {
        for t in Tirador.allCases {
            let c = t.punto(en: z)
            let r = CGRect(x: c.x - 4.5, y: c.y - 4.5, width: 9, height: 9)
            NSColor.black.withAlphaComponent(0.55).setStroke()
            let anillo = NSBezierPath(rect: r.insetBy(dx: -0.5, dy: -0.5))
            anillo.lineWidth = 1
            anillo.stroke()
            NSColor.white.setFill()
            r.fill()
        }
    }

    private func dibujarMedida(_ d: Disposicion) {
        NSColor.white.setFill()
        NSBezierPath(roundedRect: d.medida, xRadius: 6, yRadius: 6).fill()
        var x = d.medida.minX + 10
        poner(d.textoMedida, x: x, medio: d.medida.midY)
        x += d.textoMedida.size().width + 10
        if let e = d.textoExtra { poner(e, x: x, medio: d.medida.midY) }
    }

    private func dibujarBarra(_ d: Disposicion) {
        NSGraphicsContext.saveGraphicsState()
        let sombra = NSShadow()
        sombra.shadowColor = NSColor.black.withAlphaComponent(0.25)
        sombra.shadowBlurRadius = 24
        sombra.shadowOffset = NSSize(width: 0, height: -8)
        sombra.set()
        NSColor.white.setFill()
        NSBezierPath(roundedRect: d.barra, xRadius: 8, yRadius: 8).fill()
        NSGraphicsContext.restoreGraphicsState()

        for (p, r) in d.botones {
            let si = p == estado.proporcion
            if si {
                Self.tinta.setFill()
                NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6).fill()
            }
            let t = texto(p.texto, 12.5, .medium, si ? .white : Self.gris)
            poner(t, x: r.midX - t.size().width / 2, medio: r.midY)
        }
        Self.linea.setFill()
        d.separador.fill()
        let muyChica = esMuyChica(estado.zona ?? .zero)
        let t = texto(L("Usar esta zona"), 12.5, .semibold, muyChica ? Self.gris2 : Self.tinta)
        poner(t, x: d.usar.midX - t.size().width / 2, medio: d.usar.midY)
    }

    private func dibujarPastilla() {
        let grupos = [(L("Arrastra"), L(" para marcar")), (L("Enter"), L(" para usar")), (L("Esc"), L(" para salir"))]
        struct Pieza { var tecla: NSAttributedString; var ancho: CGFloat; var resto: NSAttributedString }
        let piezas = grupos.map { g -> Pieza in
            let t = texto(g.0, 11.5, .semibold, Self.tinta)
            return Pieza(tecla: t, ancho: max(20, (t.size().width + 10).rounded(.up)), resto: texto(g.1, 13, .regular, Self.tinta))
        }
        var contenido: CGFloat = 0
        for p in piezas { contenido += p.ancho + 2 + p.resto.size().width }
        contenido += 2 * (10 + 3 + 10)           // dos puntos con 10 de separación a cada lado
        let ancho = (contenido + 32).rounded(.up)
        let caja = CGRect(x: (bounds.midX - ancho / 2).rounded(), y: bounds.maxY - 44 - 34, width: ancho, height: 34)

        NSGraphicsContext.saveGraphicsState()
        let sombra = NSShadow()
        sombra.shadowColor = NSColor.black.withAlphaComponent(0.3)
        sombra.shadowBlurRadius = 30
        sombra.shadowOffset = NSSize(width: 0, height: -10)
        sombra.set()
        NSColor.white.withAlphaComponent(0.96).setFill()
        NSBezierPath(roundedRect: caja, xRadius: 17, yRadius: 17).fill()
        NSGraphicsContext.restoreGraphicsState()

        var x = caja.minX + 16
        for (i, p) in piezas.enumerated() {
            let tecla = CGRect(x: x, y: caja.midY - 10, width: p.ancho, height: 20)
            Self.suave.setFill()
            NSBezierPath(roundedRect: tecla, xRadius: 5, yRadius: 5).fill()
            Self.teclaBorde.setStroke()
            let borde = NSBezierPath(roundedRect: tecla.insetBy(dx: 0.5, dy: 0.5), xRadius: 4.5, yRadius: 4.5)
            borde.lineWidth = 1
            borde.stroke()
            poner(p.tecla, x: tecla.midX - p.tecla.size().width / 2, medio: tecla.midY)
            x += p.ancho + 2
            poner(p.resto, x: x, medio: caja.midY)
            x += p.resto.size().width
            if i < piezas.count - 1 {
                x += 10
                Self.gris2.setFill()
                NSBezierPath(ovalIn: CGRect(x: x, y: caja.midY - 1.5, width: 3, height: 3)).fill()
                x += 3 + 10
            }
        }
    }

    // MARK: Mouse

    private func global(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x + marcoPantalla.minX, y: p.y + marcoPantalla.minY) }

    private enum Destino { case proporcion(Proporcion), usar, tirador(Tirador), dentro, afuera }

    private func destino(en p: CGPoint) -> Destino {
        guard let z = zonaLocal, llevaControles else { return .afuera }
        let d = disposicion(z)
        for (prop, r) in d.botones where r.contains(p) { return .proporcion(prop) }
        if d.usar.contains(p) { return .usar }
        if d.barra.contains(p) { return .afuera }
        for t in Tirador.allCases {
            let c = t.punto(en: z)
            if abs(c.x - p.x) <= 8 && abs(c.y - p.y) <= 8 { return .tirador(t) }
        }
        return z.contains(p) ? .dentro : .afuera
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let g = global(p)
        switch destino(en: p) {
        case .proporcion(let prop): elegir(prop)
        case .usar: confirmar()
        case .tirador(let t): if let z = estado.zona { gesto = .tirador(t, zona: z) }
        case .dentro: if let z = estado.zona { gesto = .mover(inicio: g, zona: z) }
        case .afuera: gesto = .dibujar(inicio: g, movido: false)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let g = global(convert(event.locationInWindow, from: nil))
        switch gesto {
        case .dibujar(let inicio, let movido)?:
            // Un clic suelto no borra la zona anterior: hace falta arrastrar un poco.
            guard movido || hypot(g.x - inicio.x, g.y - inicio.y) > 3 else { return }
            gesto = .dibujar(inicio: inicio, movido: true)
            let punta = CGPoint(x: min(max(inicio.x, marcoPantalla.minX), marcoPantalla.maxX),
                                y: min(max(inicio.y, marcoPantalla.minY), marcoPantalla.maxY))
            let t: Tirador = g.x >= punta.x ? (g.y >= punta.y ? .arribaDer : .abajoDer) : (g.y >= punta.y ? .arribaIzq : .abajoIzq)
            cambiar(redimensionar(CGRect(origin: punta, size: .zero), tirador: t, a: g, proporcion: estado.proporcion, dentro: marcoPantalla))
        case .mover(let inicio, let zona)?:
            cambiar(mover(zona, por: CGVector(dx: g.x - inicio.x, dy: g.y - inicio.y), dentro: marcoPantalla))
        case .tirador(let t, let zona)?:
            cambiar(redimensionar(zona, tirador: t, a: g, proporcion: estado.proporcion, dentro: marcoPantalla))
        case nil: break
        }
    }

    /// Soltar no confirma: quedan los tiradores.
    override func mouseUp(with event: NSEvent) { gesto = nil }

    private func cambiar(_ nueva: CGRect) {
        guard nueva != estado.zona else { return }
        estado.zona = nueva
        estado.esUltima = false
        estado.cambio()
    }

    private func elegir(_ prop: Proporcion) {
        estado.proporcion = prop
        if let z = estado.zona, prop != .libre {
            let marco = NSScreen.screens.first { $0.frame.contains(CGPoint(x: z.midX, y: z.midY)) }?.frame ?? marcoPantalla
            let nueva = aplicarProporcion(z, prop, dentro: marco)
            if nueva != z { estado.zona = nueva; estado.esUltima = false }
        }
        estado.cambio()
    }

    /// Con una zona de menos de 64 pt no se puede confirmar: la medida ya dice "Muy chica".
    private func confirmar() {
        guard let z = estado.zona, !esMuyChica(z) else { return }
        alConfirmar?(CGRect(x: z.minX.rounded(), y: z.minY.rounded(), width: z.width.rounded(), height: z.height.rounded()))
    }

    // MARK: Teclado y cursor

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: alCancelar?()
        case 36, 76: confirmar()
        default: super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) { alCancelar?() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for a in trackingAreas { removeTrackingArea(a) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
    }

    override func cursorUpdate(with event: NSEvent) { actualizarCursor(event) }
    override func mouseMoved(with event: NSEvent) { actualizarCursor(event) }

    private func actualizarCursor(_ event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        switch destino(en: p) {
        case .proporcion, .usar: NSCursor.pointingHand.set()
        case .dentro: NSCursor.openHand.set()
        case .afuera: NSCursor.crosshair.set()
        case .tirador(let t):
            let posicion: NSCursor.FrameResizePosition
            switch t {
            case .arribaIzq: posicion = .topLeft
            case .arriba: posicion = .top
            case .arribaDer: posicion = .topRight
            case .derecha: posicion = .right
            case .abajoDer: posicion = .bottomRight
            case .abajo: posicion = .bottom
            case .abajoIzq: posicion = .bottomLeft
            case .izquierda: posicion = .left
            }
            NSCursor.frameResize(position: posicion, directions: .all).set()
        }
    }
}

/// Una ventana casi transparente por pantalla que oscurece todo menos la zona. Arrastrar fuera dibuja otra zona,
/// adentro la mueve y los tiradores le cambian el tamaño; soltar no confirma. Enter o "Usar esta zona" confirma y
/// Escape sale. Entrega la zona en puntos globales de macOS (origen abajo a la izquierda). Hilo principal.
final class SelectorZona {
    private var ventanas: [NSWindow] = []
    private var vistas: [VistaSelector] = []
    private var alTerminar: ((CGRect?) -> Void)?

    var activo: Bool { alTerminar != nil }

    /// `previa` es la zona guardada: aparece dibujada con sus tiradores y la etiqueta "Última zona".
    /// Escape entrega nil y la zona anterior sigue.
    func mostrar(previa: CGRect?, alTerminar: @escaping (CGRect?) -> Void) {
        guard self.alTerminar == nil else { return }
        self.alTerminar = alTerminar
        let estado = EstadoSelector(previa: previa, pantallas: NSScreen.screens.map(\.frame))
        let bajoMouse = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        NSApp.activate(ignoringOtherApps: true)
        var clave: NSWindow?
        for pantalla in NSScreen.screens {
            let w = VentanaSelector(contentRect: pantalla.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = false
            w.level = .screenSaver
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            w.acceptsMouseMovedEvents = true
            let v = VistaSelector(marcoPantalla: pantalla.frame, escala: Double(pantalla.backingScaleFactor), estado: estado)
            v.alConfirmar = { [weak self] r in self?.terminar(r) }
            v.alCancelar = { [weak self] in self?.terminar(nil) }
            w.contentView = v
            w.makeFirstResponder(v)
            w.setFrame(pantalla.frame, display: false)
            w.orderFrontRegardless()
            ventanas.append(w)
            vistas.append(v)
            if pantalla == bajoMouse { clave = w }
        }
        estado.cambio = { [weak self] in self?.vistas.forEach { $0.needsDisplay = true } }
        (clave ?? ventanas.first)?.makeKeyAndOrderFront(nil)
    }

    func cancelar() { terminar(nil) }

    private func terminar(_ r: CGRect?) {
        guard let cb = alTerminar else { return }
        alTerminar = nil
        for w in ventanas { w.orderOut(nil); w.close() }
        ventanas = []; vistas = []
        cb(r)
    }
}
