import SwiftUI
import AppKit

// La barra Cámara (diseño 3.7): bloques seguidos de 0 a la duración, cada uno con su posición (Grande, una esquina u Oculta).
// Es de `BarraLinea`, como Zoom, pero los bloques no tienen huecos: los golpes salen de `golpeSeguidos`, el rótulo de
// `rotuloCamara`, el imán y el arrastre de `ArrastreBloque`; las operaciones, de `Proyecto` (EdicionBloques.swift) y las teclas,
// de las órdenes de `OrdenesEditor`.

/// Lo que la barra pinta, copiado del modelo: el dibujo no lee nada más.
private struct PinturaCamara {
    var bloques: [BloqueCamara]
    var vista: VistaLinea
    var elegido: Int?
}

@MainActor
final class BarraCamara: BarraLinea {
    let alto: CGFloat = 48
    let titulo = L("Cámara"), subtitulo = L("Posición y tamaño")
    let tono = PaletaEditor.Tono.camara.cg
    let capa: CALayer = CapaDibujada()

    private var gesto: Gesto?

    /// Medidas de la maqueta: un bloque deja 8 pt arriba y abajo.
    private let margenVertical: CGFloat = 8

    // MARK: Dibujo

    func redibujar(_ c: ContextoLinea) {
        guard let capa = capa as? CapaDibujada else { return }
        let m = c.modelo
        var elegido: Int?
        if case .camara(let i) = m.seleccion { elegido = i }
        let pintura = PinturaCamara(bloques: m.proyecto.camara, vista: c.vista, elegido: elegido)
        capa.dibujar = { [alto, margenVertical] ctx, size in pintarCamara(ctx, size: size, alto: alto, margen: margenVertical, pintura) }
        capa.setNeedsDisplay()
    }

    // MARK: Mouse

    /// Un gesto del mouse: se abre en `ratonAbajo` y se cierra en `ratonArriba`. El arrastre empieza a los 3 pt.
    private struct Gesto {
        var golpe: GolpeBarra
        var x0: CGFloat
        var arrastre: ArrastreBloque?
        /// El primero y el último no se mueven: el arrastre solo muestra la punta que lo explica.
        var explicando = false
        /// El inicio del bloque (o del siguiente al límite) al empezar: el modelo cambia en cada paso del arrastre.
        var inicio0 = 0.0
    }

    func golpe(x: CGFloat, y: CGFloat, _ c: ContextoLinea) -> GolpeBarra {
        golpeSeguidos(x: Double(x), bloques: c.modelo.proyecto.camara.map { ($0.inicio, $0.fin) }, vista: c.vista, umbral: 6)
    }

    func ratonAbajo(_ e: NSEvent, en p: CGPoint, _ c: ContextoLinea) {
        let m = c.modelo
        let g = golpe(x: p.x, y: p.y, c)
        m.reproductor?.pausar()
        if case .bloque(let i) = g {
            m.seleccion = .camara(i)
            m.rango = nil
        }
        gesto = Gesto(golpe: g, x0: p.x)
    }

    /// Un deshacer, un rehacer, una tecla o el menú cierran el gesto por fuera en mitad de un arrastre: lo que queda del
    /// arrastre no hace nada. Limpia la guía, la punta y el cuadro quieto.
    private func gestoCerradoPorFuera(_ c: ContextoLinea) -> Bool {
        guard let g = gesto, let arrastre = g.arrastre, !c.modelo.hayGesto else { return false }
        arrastre.limpiar(c)
        gesto = nil
        return true
    }

    func ratonArrastrado(_ e: NSEvent, en p: CGPoint, _ c: ContextoLinea) {
        if gestoCerradoPorFuera(c) { return }
        guard var g = gesto else { return }
        let m = c.modelo
        let camara = m.proyecto.camara
        if g.arrastre == nil, !g.explicando {
            guard abs(p.x - g.x0) >= 3 else { return }
            switch g.golpe {
            case .limite(let i):
                // El límite i es el inicio del bloque i + 1: el imán no cuenta ese ancla y la punta rotula solo el tiempo.
                guard camara.indices.contains(i + 1) else { return }
                g.inicio0 = camara[i + 1].inicio
                g.arrastre = ArrastreBloque(seleccion: .camara(i + 1), golpe: .borde(i + 1, inicio: true), inicio: camara[i + 1].inicio,
                                            fin: camara[i + 1].fin, en: Double(g.x0), contexto: c, prefijos: false)
            case .bloque(let i):
                guard camara.indices.contains(i) else { return }
                if i >= 1, i + 1 < camara.count {
                    g.inicio0 = camara[i].inicio
                    g.arrastre = ArrastreBloque(seleccion: .camara(i), golpe: g.golpe, inicio: camara[i].inicio, fin: camara[i].fin,
                                                en: Double(g.x0), contexto: c)
                } else {
                    g.explicando = true
                }
            default: return
            }
            gesto = g
        }
        if g.explicando {
            let t = c.vista.t(Double(g.x0))
            c.linea?.mostrarPunta(en: t, texto: texto(.primeroYUltimo), detalle: "", arrastre: false)
            return
        }
        guard let arrastre = g.arrastre else { return }
        let golpe = g.golpe, fps = c.fps, inicio0 = g.inicio0
        arrastre.mover(x: Double(p.x), comando: e.modifierFlags.contains(.command), c) { inicio, _ in
            switch golpe {
            case .limite(let i):
                m.enGesto { $0.moverLimiteCamara(i, a: inicio, fps: fps) }
            case .bloque(let i):
                m.enGesto { _ = $0.moverBloqueCamara(i, en: inicio - inicio0, fps: fps) }
            default: break
            }
        }
    }

    func ratonArriba(_ e: NSEvent, en p: CGPoint, _ c: ContextoLinea) {
        if gestoCerradoPorFuera(c) { return }
        guard let g = gesto else { return }
        gesto = nil
        let m = c.modelo
        if let arrastre = g.arrastre {
            arrastre.terminar(c)                                    // un solo paso de deshacer; la vista previa se rearma
            return
        }
        if g.explicando {
            c.linea?.ocultarPunta()
            return
        }
        // Un clic: sobre un bloque ya lo eligió `ratonAbajo`; en vacío suelta lo elegido. En todos mueve el cabezal.
        if g.golpe == .nada {
            m.seleccion = nil
            m.rango = nil
        }
        let t = tiempoCabezalEn(x: min(max(Double(p.x), 0), c.vista.ancho), vista: c.vista, duracion: c.duracion, fps: c.fps)
        if m.cabezal != t { m.cabezal = t }
    }

    // MARK: Menú

    /// El bloque bajo `x`, sin umbral de límite: el menú actúa sobre el bloque aunque el puntero esté pegado a un límite.
    private func indice(en x: CGFloat, _ c: ContextoLinea) -> Int? {
        let bloques = c.modelo.proyecto.camara.map { ($0.inicio, $0.fin) }
        if case .bloque(let i) = golpeSeguidos(x: Double(x), bloques: bloques, vista: c.vista, umbral: 0) { return i }
        return nil
    }

    func menu(en p: CGPoint, _ c: ContextoLinea) -> NSMenu? {
        let m = c.modelo
        guard let i = indice(en: p.x, c), m.proyecto.camara.indices.contains(i) else { return nil }
        m.seleccion = .camara(i)                                    // el menú es de un bloque: que se vea cuál
        m.rango = nil
        return menuDelBloque(i, tiempo: tiempoBajoPuntero(x: Double(p.x), vista: c.vista, duracion: c.duracion, fps: c.fps), m)
    }

    /// "Dividir aquí", separador, "Grande", "Esquina" (con las cuatro esquinas) y "Oculta" (con marca en la actual),
    /// separador y "Quitar bloque".
    private func menuDelBloque(_ i: Int, tiempo: Double?, _ m: ModeloEditor) -> NSMenu {
        let actual = m.proyecto.camara[i].posicion
        var esquinaActual: Esquina?
        if case .esquina(let e) = actual { esquinaActual = e }
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(ItemAccion(L("Dividir aquí"), activo: tiempo != nil) { if let tiempo { m.dividirCamara(en: tiempo) } })
        menu.addItem(.separator())
        menu.addItem(ItemAccion(L("Grande"), marcado: actual == .grande) { m.cambiarPosicionCamara(i, .grande) })
        let esquina = NSMenuItem(title: L("Esquina"), action: nil, keyEquivalent: "")
        esquina.state = esquinaActual != nil ? .on : .off
        let sub = NSMenu(title: L("Esquina"))
        sub.autoenablesItems = false
        for e in [Esquina.superiorIzquierda, .superiorDerecha, .inferiorIzquierda, .inferiorDerecha] {
            sub.addItem(ItemAccion(nombreEsquinaCompleto(e), marcado: esquinaActual == e) {
                m.cambiarPosicionCamara(i, .esquina(e))
            })
        }
        esquina.submenu = sub
        menu.addItem(esquina)
        menu.addItem(ItemAccion(L("Oculta"), marcado: actual == .oculta) { m.cambiarPosicionCamara(i, .oculta) })
        menu.addItem(.separator())
        menu.addItem(ItemAccion(L("Quitar bloque")) { m.ejecutar(.quitarCamara(i)) })
        return menu
    }
}

// MARK: Edición que usa el menú

extension ModeloEditor {
    /// Un paso de deshacer; la misma posición no hace nada.
    func cambiarPosicionCamara(_ i: Int, _ p: PosicionCamara) {
        guard proyecto.camara.indices.contains(i), proyecto.camara[i].posicion != p else { return }
        cambiar { $0.cambiarCamara(i, posicion: p) }
        avisar(.camaraEn(p))
    }
}

// MARK: Dibujo de la maqueta (`dibujarCam`)

private func pintarCamara(_ ctx: CGContext, size: CGSize, alto: CGFloat, margen: CGFloat, _ p: PinturaCamara) {
    rellenar(ctx, PaletaEditor.carril, CGRect(origin: .zero, size: size))
    rellenar(ctx, PaletaEditor.linea, CGRect(x: 0, y: 0, width: size.width, height: 1))
    let y0 = margen, h = alto - 2 * margen
    let fuente = tipografia(12, .semibold)
    for (i, b) in p.bloques.enumerated() where p.vista.seVe(inicio: b.inicio, fin: b.fin) {
        // Un punto hacia cada vecino, para que se vea dónde termina uno y empieza el otro.
        let xa = CGFloat(p.vista.x(b.inicio)) + 1, xb = CGFloat(p.vista.x(b.fin)) - 1
        guard xb >= 0, xa <= size.width, xb - xa >= 1 else { continue }
        let w = xb - xa
        let marco = CGRect(x: xa, y: y0, width: w, height: h)
        let oculta = b.posicion == .oculta
        ctx.addPath(redondo(CGRect(x: xa + 0.5, y: y0 + 0.5, width: w - 1, height: h - 1), 7))
        ctx.setStrokeColor(PaletaEditor.Camara.l.cg)
        ctx.setLineWidth(1)
        if oculta {
            ctx.setLineDash(phase: 0, lengths: [3, 3])
            ctx.strokePath()
            ctx.setLineDash(phase: 0, lengths: [])
        } else {
            ctx.setFillColor(PaletaEditor.Camara.f.cg)
            ctx.drawPath(using: .fillStroke)
        }
        let color = oculta ? PaletaEditor.gris : PaletaEditor.Camara.t
        // El punto (Grande, grande; Esquina, chico) solo si el bloque mide más de 60 pt a la vista; el rótulo va detrás.
        let vx = max(xa, 0), vw = min(xb, size.width) - vx
        let yc = y0 + h / 2
        var ix = vx
        ctx.saveGState()
        ctx.clip(to: marco)
        if !oculta, vw > 60 {
            let r: CGFloat = b.posicion == .grande ? 6 : 3.5
            ctx.setFillColor(color.cg)
            ctx.fillEllipse(in: CGRect(x: vx + 16 - r, y: yc - r, width: 2 * r, height: 2 * r))
            ix = vx + 18
        }
        let ancho: (String) -> Double = { Double(anchoDeTexto($0, fuente)) }
        if let rotulo = rotuloCamara(b.posicion, ancho: Double(vw - (ix - vx)), anchoDe: ancho) {
            escribir(rotulo, x: ix + 10, centroY: yc + 0.5, fuente, color.ns)
        }
        ctx.restoreGState()
        if p.elegido == i { marcoDeBloque(ctx, marco, radio: 7) }
    }
}
