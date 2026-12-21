import AppKit
import Observation

/// Imagen del ícono de la barra para un estado. Reposo, cuenta y exportando son imagen plantilla (el sistema la tiñe);
/// grabando lleva el punto rojo, así que no es plantilla y el tiempo usa el color de texto de la barra.
/// `latido` (0 a 1) es la opacidad del punto rojo. La insignia (`.insignia:after` de la maqueta) es un punto de 7 pt
/// en la esquina de arriba a la derecha, con un halo recortado: avisa que hay una tarjeta sin ver.
@MainActor
func imagenIcono(_ e: EstadoIcono, latido: CGFloat = 1) -> NSImage {
    let alto: CGFloat = 16
    let ojo = NSSize(width: 20, height: 40.0 / 3)           // #marca-barra (24 × 16) dentro de 20 × 14, como en la maqueta
    let anillo: CGFloat = 16                                // .anillo de la maqueta: 16 × 16, radio 6, trazo 2,2
    let separacion: CGFloat = 6
    let punto: CGFloat = 8
    let barrasPausa: CGFloat = 8                            // dos barras de 2,5 pt con 3 pt entre ellas
    let insignia: CGFloat = 7, halo: CGFloat = 1.5
    let margenInsignia: CGFloat = 4                         // lo que la insignia sobresale por la derecha (`right: -4px`)

    var conOjo = false, conPunto = false, conPausa = false, conBandera = false, plantilla = true, conInsignia = false
    var avance: Double?
    var texto: String?
    var peso = NSFont.Weight.medium
    var descripcion = Marca.nombre
    switch e {
    case .reposo(let hay):
        conOjo = true; conInsignia = hay
    case .cuenta(let n):
        conOjo = true; texto = "\(n)"
        descripcion = L("\(Marca.nombre): empieza en \(n)")
    case .grabando(let t):
        conPunto = true; plantilla = false; texto = t; peso = .semibold
        descripcion = L("\(Marca.nombre): grabando, \(t)")
    case .marcando(let t):
        conBandera = true; plantilla = false; texto = t; peso = .semibold
        descripcion = L("\(Marca.nombre): grabando, \(t), marcador puesto")
    case .enPausa(let t):
        conPausa = true; plantilla = false; texto = t; peso = .semibold
        descripcion = "\(Marca.nombre): \(TextoPausa.enPausa.lowercased()), \(t)"
    case .exportando(let x, let hay):
        avance = max(0, min(1, x)); conInsignia = hay
        descripcion = L("\(Marca.nombre): exportando, \(Int((x * 100).rounded())) %")
    }
    if conInsignia { descripcion += L(", hay un aviso sin ver") }

    let letra = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: peso)
    let medidaTexto = texto.map { NSAttributedString(string: $0, attributes: [.font: letra]).size() } ?? .zero
    var ancho: CGFloat = 0
    if conOjo { ancho += ojo.width }
    if avance != nil { ancho += anillo }
    if conPunto || conBandera { ancho += punto }        // la banderita ocupa el lugar del punto: el ícono no salta
    if conPausa { ancho += barrasPausa }
    if texto != nil { ancho += (ancho > 0 ? separacion : 0) + ceil(medidaTexto.width) }
    let anchoFigura = conOjo ? ojo.width : anillo           // la insignia va en la esquina de la figura, antes del texto
    if conInsignia { ancho += margenInsignia }

    let ojoImagen = conOjo ? DibujoMarca.ojoBarra(escala: 2) : nil
    let imagen = NSImage(size: NSSize(width: ancho, height: alto), flipped: false) { _ in
        guard let ctx = NSGraphicsContext.current?.cgContext else { return true }
        var x: CGFloat = 0
        if let cg = ojoImagen {
            ctx.draw(cg, in: CGRect(x: x, y: (alto - ojo.height) / 2, width: ojo.width, height: ojo.height))
            x += ojo.width + separacion
        }
        if let a = avance {
            let centro = CGPoint(x: x + anillo / 2, y: alto / 2)
            ctx.setLineWidth(2.2)
            ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.18).cgColor)
            ctx.strokeEllipse(in: CGRect(x: centro.x - 6, y: centro.y - 6, width: 12, height: 12))
            if a > 0 {
                // Desde arriba, en el sentido del reloj.
                ctx.setStrokeColor(NSColor.black.cgColor)
                ctx.setLineCap(.round)
                ctx.addArc(center: centro, radius: 6, startAngle: .pi / 2, endAngle: .pi / 2 - 2 * .pi * a, clockwise: true)
                ctx.strokePath()
            }
            x += anillo + separacion
        }
        if conPunto {
            Diseno.rojoAppKit.withAlphaComponent(latido).setFill()
            NSBezierPath(ovalIn: NSRect(x: x, y: (alto - punto) / 2, width: punto, height: punto)).fill()
            x += punto + separacion
        }
        if conBandera {
            // Asta de 1,5 pt y banderín rojo hacia la derecha, como las banderitas de la regla del editor.
            Diseno.rojoAppKit.setFill()
            NSBezierPath(rect: NSRect(x: x + 0.5, y: 2, width: 1.5, height: 12)).fill()
            NSBezierPath(roundedRect: NSRect(x: x + 2, y: 8, width: 6, height: 6), xRadius: 0.8, yRadius: 0.8).fill()
            x += punto + separacion
        }
        if conPausa {
            // Dos barras verticales en tinta (el color del texto de la barra), sin latido.
            NSColor.textColor.setFill()
            for dx in [CGFloat(0), 5.5] {
                NSBezierPath(roundedRect: NSRect(x: x + dx, y: (alto - 10) / 2, width: 2.5, height: 10), xRadius: 0.8, yRadius: 0.8).fill()
            }
            x += barrasPausa + separacion
        }
        if let t = texto {
            let color: NSColor = plantilla ? .black : .textColor
            let s = NSAttributedString(string: t, attributes: [.font: letra, .foregroundColor: color])
            s.draw(at: NSPoint(x: x, y: (alto - s.size().height) / 2))
        }
        if conInsignia {
            // Un poco más abajo que en la maqueta (3,7 pt desde arriba): la imagen mide 16 y el punto no puede salirse.
            let c = CGPoint(x: anchoFigura + 0.5, y: alto - 3.7)
            ctx.setBlendMode(.clear)
            let r = insignia / 2 + halo
            ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            ctx.setBlendMode(.normal)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillEllipse(in: CGRect(x: c.x - insignia / 2, y: c.y - insignia / 2, width: insignia, height: insignia))
        }
        return true
    }
    imagen.isTemplate = plantilla
    imagen.accessibilityDescription = descripcion
    return imagen
}

/// El ícono de Seer en la barra de menús. Se vuelve a dibujar cuando cambia el modelo.
@MainActor
final class IconoBarra: NSObject {
    private let modelo: ModeloApp
    private let alClic: (CGRect) -> Void
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var estado: EstadoIcono?
    private var latido: Timer?
    private var inicioLatido = Date()

    init(modelo: ModeloApp, alClic: @escaping (CGRect) -> Void) {
        self.modelo = modelo
        self.alClic = alClic
        super.init()
        if let b = item.button {
            b.target = self
            b.action = #selector(clic(_:))
            b.sendAction(on: [.leftMouseDown, .rightMouseDown])
            b.imagePosition = .imageOnly
            b.setAccessibilityLabel(Marca.nombre)
        }
        observar()
    }

    /// Marco del ícono en coordenadas de pantalla; nil si la barra aún no lo muestra.
    var marco: CGRect? {
        guard let b = item.button, let w = b.window else { return nil }
        return w.convertToScreen(b.convert(b.bounds, to: nil))
    }

    @objc private func clic(_ sender: NSStatusBarButton) {
        guard let m = marco else { return }
        alClic(m)
    }

    private func observar() {
        let (e, abierto) = withObservationTracking {
            (estadoIcono(fase: modelo.fase, cuenta: modelo.cuenta, segundos: modelo.segundos,
                         exportando: modelo.exportacion?.progreso, pausada: modelo.exportacion?.pausada ?? false,
                         sinVer: modelo.tarjetas.sinVer, grabacionEnPausa: modelo.grabacionEnPausa,
                         marcaReciente: modelo.marcaReciente),
             modelo.panelAbierto)
        } onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.observar() } }
        }
        item.button?.highlight(abierto)
        guard e != estado else { return }
        estado = e
        dibujar()
        ajustarLatido()
    }

    private func dibujar() {
        guard let e = estado else { return }
        var alfa: CGFloat = 1
        if latido != nil {
            // Ciclo de 1 s, suave: de 1 a 0,3 y de vuelta.
            let t = Date().timeIntervalSince(inicioLatido)
            alfa = 0.65 + 0.35 * cos(2 * .pi * t)
        }
        item.button?.image = imagenIcono(e, latido: alfa)
    }

    /// El punto rojo late solo mientras se graba y si "Reducir movimiento" está apagado. Con la banderita el reloj sigue,
    /// así el latido no se reinicia al volver el punto.
    private func ajustarLatido() {
        var grabando = false
        if case .grabando = estado { grabando = true }
        if case .marcando = estado { grabando = true }
        let quiere = grabando && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if quiere, latido == nil {
            inicioLatido = Date()
            let t = Timer(timeInterval: 1.0 / 12, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.dibujar() }
            }
            RunLoop.main.add(t, forMode: .common)
            latido = t
        } else if !quiere, let t = latido {
            t.invalidate()
            latido = nil
            dibujar()
        }
    }
}
