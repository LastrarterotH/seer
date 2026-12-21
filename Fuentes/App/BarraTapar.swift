import SwiftUI
import AppKit

// La barra Tapar (Seer 1.5): un bloque por cada tapa, con su estilo. Como la de Zoom: el bloque se elige, se mueve y se
// estira con `ArrastreBloque`. Lo propio: donde no hay tapa, arrastrar de lado crea una sobre lo arrastrado, y el doble clic,
// la T o "Tapar aquí" la crean desde ese punto. Las operaciones viven en `Proyecto` (Tapar.swift).

/// Lo que la barra pinta, copiado del modelo: el dibujo no lee nada más.
private struct PinturaTapar {
    var tapas: [BloqueTapar]
    var vista: VistaLinea
    var elegidos: Set<Int>
    /// Varias elegidas: sus bloques van sin asas.
    var grupo: Bool
    /// Mientras se arrastra en vacío para crear una: lo arrastrado, para verlo aunque todavía no quepa una tapa.
    var trazo: (inicio: Double, fin: Double)?
    /// El recuadro que se está arrastrando con ⇧ para elegir varias (x en puntos de la barra).
    var franja: (CGFloat, CGFloat)?
}

@MainActor
final class BarraTapar: BarraLinea {
    let alto: CGFloat = 44
    let titulo = tituloBarraTapar, subtitulo = subtituloBarraTapar
    let tono = PaletaEditor.Tono.tapar.cg
    let capa: CALayer = CapaDibujada()
    let cabecera: NSView? = nil

    private var gesto: Gesto?
    private let margenVertical: CGFloat = 7

    init(modelo: ModeloEditor) {}

    // MARK: Dibujo

    func redibujar(_ c: ContextoLinea) {
        guard let capa = capa as? CapaDibujada else { return }
        let m = c.modelo
        let elegidos = elegidosEn(m.seleccion, barra: .tapar)
        var trazo: (inicio: Double, fin: Double)?
        if let g = gesto, g.creando, let t = g.t {
            trazo = (min(g.t0, t), max(g.t0, t))
        }
        var franja: (CGFloat, CGFloat)?
        if let g = gesto, g.eligiendo, let x = g.x { franja = (g.x0, x) }
        let pintura = PinturaTapar(tapas: m.proyecto.bloquesTapar, vista: c.vista, elegidos: Set(elegidos), grupo: elegidos.count > 1,
                                   trazo: trazo, franja: franja)
        capa.dibujar = { [alto, margenVertical] ctx, size in pintarTapar(ctx, size: size, alto: alto, margen: margenVertical, pintura) }
        capa.setNeedsDisplay()
    }

    // MARK: Mouse

    /// Un gesto del mouse. Sobre una tapa, como en Zoom (el arrastre empieza a los 3 pt). En vacío, `creando`: el instante donde
    /// se apretó (`t0`) y donde va el puntero (`t`).
    private struct Gesto {
        var golpe: GolpeBarra
        var x0: CGFloat
        var t0: Double
        var arrastre: ArrastreBloque?
        var creando = false
        var t: Double?
        var creada: Int?
        /// ⇧ + clic sobre una tapa: ya se sumó o se sacó de lo elegido; no se arrastra ni mueve el cabezal.
        var alternado = false
        /// ⇧ + arrastrar en vacío: el recuadro de selección (en vez de crear una tapa), lo elegido antes y dónde va el puntero.
        var conMayusculas = false
        var antes: Seleccion?
        var eligiendo = false
        var x: CGFloat?
    }

    func golpe(x: CGFloat, y: CGFloat, _ c: ContextoLinea) -> GolpeBarra {
        golpeBloques(x: Double(x), bloques: c.modelo.proyecto.bloquesTapar.map { ($0.inicio, $0.fin) }, vista: c.vista, umbral: 6, anchoMinimo: 8)
    }

    func ratonAbajo(_ e: NSEvent, en p: CGPoint, _ c: ContextoLinea) {
        let m = c.modelo
        let g = golpe(x: p.x, y: p.y, c)
        m.reproductor?.pausar()
        let mayusculas = e.modifierFlags.contains(.shift)
        let t0 = tiempoCabezalEn(x: Double(p.x), vista: c.vista, duracion: c.duracion, fps: c.fps)
        switch g {
        case .bloque(let i), .borde(let i, _):
            m.rango = nil
            if mayusculas {
                m.seleccion = alternarEnSeleccion(m.seleccion, barra: .tapar, i)
                gesto = Gesto(golpe: g, x0: p.x, t0: t0, alternado: true)
                return
            }
            m.seleccion = .tapar(i)
        default: break
        }
        gesto = Gesto(golpe: g, x0: p.x, t0: t0, conMayusculas: mayusculas, antes: m.seleccion)
    }

    /// Un deshacer, un rehacer, una tecla o el menú cierran el gesto por fuera en mitad de un arrastre: lo que queda no hace nada.
    private func gestoCerradoPorFuera(_ c: ContextoLinea) -> Bool {
        guard let g = gesto, g.arrastre != nil || g.creando, !c.modelo.hayGesto else { return false }
        g.arrastre?.limpiar(c)
        c.linea?.ocultarPunta()
        gesto = nil
        redibujar(c)
        return true
    }

    func ratonArrastrado(_ e: NSEvent, en p: CGPoint, _ c: ContextoLinea) {
        if gestoCerradoPorFuera(c) { return }
        guard var g = gesto, !g.alternado else { return }
        let m = c.modelo
        // ⇧ + arrastrar en vacío: el recuadro de selección elige las tapas que toca, además de las que ya estaban.
        if g.golpe == .nada, g.conMayusculas {
            guard g.eligiendo || abs(p.x - g.x0) >= 3 else { return }
            g.eligiendo = true
            g.x = p.x
            gesto = g
            m.rango = nil
            let bloques = bloquesEnFinal(m.proyecto.bloquesTapar.map { ($0.inicio, $0.fin) }, vista: c.vista)
            m.seleccion = seleccionPorFranja(g.antes, barra: .tapar, bloques: bloques, desde: c.vista.tFinal(Double(g.x0)),
                                             hasta: c.vista.tFinal(Double(p.x)), sumar: true)
            redibujar(c)
            return
        }
        if g.golpe == .nada {
            guard g.creando || abs(p.x - g.x0) >= 3 else { return }
            if !g.creando {
                g.creando = true
                m.seleccion = nil
                m.rango = nil
                m.empezarGesto()
            }
            let t = tiempoCabezalEn(x: Double(p.x), vista: c.vista, duracion: c.duracion, fps: c.fps)
            g.t = t
            var indice: Int?
            let t0 = g.t0
            m.enGesto { indice = $0.agregarTapar(desde: t0, hasta: t, duracion: c.duracion, fps: c.fps) }
            g.creada = indice
            m.seleccion = indice.map(Seleccion.tapar)
            gesto = g
            let (a, b) = (min(t0, t), max(t0, t))
            let punta = textoDesdeHasta(a, b, vista: c.vista)
            c.linea?.mostrarPunta(en: (a + b) / 2, texto: punta.texto, detalle: indice == nil ? texto(.noCabeTapar) : punta.detalle,
                                  arrastre: false)
            redibujar(c)
            return
        }
        if g.arrastre == nil {
            guard abs(p.x - g.x0) >= 3 else { return }
            let i: Int
            switch g.golpe {
            case .bloque(let k), .borde(let k, _): i = k
            default: return
            }
            guard m.proyecto.bloquesTapar.indices.contains(i) else { return }
            let b = m.proyecto.bloquesTapar[i]
            g.arrastre = ArrastreBloque(seleccion: .tapar(i), golpe: g.golpe, inicio: b.inicio, fin: b.fin, en: Double(g.x0), contexto: c)
            gesto = g
        }
        guard let arrastre = g.arrastre else { return }
        let golpe = g.golpe
        arrastre.mover(x: Double(p.x), comando: e.modifierFlags.contains(.command), c) { inicio, fin in
            switch golpe {
            case .borde(let i, let alInicio):
                m.enGesto { $0.fijarBordeTapar(i, inicio: alInicio, a: alInicio ? inicio : fin, duracion: c.duracion, fps: c.fps) }
            case .bloque(let i):
                m.enGesto { $0.moverTapar(i, aInicio: inicio, duracion: c.duracion) }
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
        if g.alternado { return }
        if g.eligiendo {
            redibujar(c)
            return
        }
        if g.creando {
            c.linea?.ocultarPunta()
            m.terminarGesto()
            if let i = g.creada, m.proyecto.bloquesTapar.indices.contains(i) {
                // El cabezal va al comienzo de la tapa: ahí se ve qué hay que tapar, y con él dentro se ven sus zonas.
                m.seleccion = .tapar(i)
                m.cabezal = tiempoDentroDeTapar(m.proyecto.bloquesTapar[i].inicio, tapa: m.proyecto.bloquesTapar[i], fps: c.fps)
                m.avisar(.taparAgregado)
            } else {
                m.avisar(.noCabeTapar)
            }
            redibujar(c)
            return
        }
        // Un clic: sobre una tapa ya la eligió `ratonAbajo`; en vacío suelta lo elegido. En los dos mueve el cabezal. El doble
        // clic en vacío crea una tapa ahí, como la T.
        var t = tiempoCabezalEn(x: min(max(Double(p.x), 0), c.vista.ancho), vista: c.vista, duracion: c.duracion, fps: c.fps)
        switch g.golpe {
        case .bloque(let i), .borde(let i, _):
            if m.proyecto.bloquesTapar.indices.contains(i) { t = tiempoDentroDeTapar(t, tapa: m.proyecto.bloquesTapar[i], fps: c.fps) }
        default:
            m.seleccion = nil
            m.rango = nil
        }
        if m.cabezal != t { m.cabezal = t }
        if g.golpe == .nada, e.clickCount == 2 { m.ejecutar(.agregarTapar) }
    }

    // MARK: Menú

    func menu(en p: CGPoint, _ c: ContextoLinea) -> NSMenu? {
        let m = c.modelo
        let i: Int
        switch golpe(x: p.x, y: p.y, c) {
        case .bloque(let k), .borde(let k, _): i = k
        default:
            guard let t = tiempoBajoPuntero(x: Double(p.x), vista: c.vista, duracion: c.duracion, fps: c.fps) else { return nil }
            m.seleccion = nil
            m.rango = nil
            let menu = NSMenu()
            menu.autoenablesItems = false
            menu.addItem(ItemAccion(L("Tapar aquí"), activo: m.proyecto.cabeTapar(en: t, duracion: m.eventos.duracion, fps: m.fps)) {
                m.cabezal = t
                m.ejecutar(.agregarTapar)
            })
            return menu
        }
        guard m.proyecto.bloquesTapar.indices.contains(i) else { return nil }
        m.rango = nil
        // Sobre una de varias elegidas, el menú es de todas ellas.
        let elegidas = elegidosEn(m.seleccion, barra: .tapar)
        if elegidas.count > 1, elegidas.contains(i) {
            let todas = m.proyecto.todosDesactivados(.tapar, elegidas)
            let menu = NSMenu()
            menu.autoenablesItems = false
            menu.addItem(ItemAccion(itemActivar(.tapar, elegidas.count, todosDesactivados: todas)) {
                m.ejecutar(.activarVarios(.tapar, elegidas, todas))
            })
            menu.addItem(ItemAccion(itemQuitarVarios(.tapar, elegidas.count)) { m.ejecutar(.quitarVarios(.tapar, elegidas)) })
            return menu
        }
        m.seleccion = .tapar(i)                                     // el menú es de una tapa: que se vea cuál
        let b = m.proyecto.bloquesTapar[i]
        let menu = NSMenu()
        menu.autoenablesItems = false
        for estilo in EstiloTapar.allCases {
            menu.addItem(ItemAccion(nombreEstiloTapar(estilo), marcado: b.estilo == estilo) { m.cambiarEstiloTapar(i, estilo) })
        }
        menu.addItem(.separator())
        menu.addItem(ItemAccion(L("Agregar zona")) { m.agregarZonaTapar(i) })
        menu.addItem(ItemAccion(itemActivar(.tapar, 1, todosDesactivados: !b.activo)) { m.ejecutar(.activarVarios(.tapar, [i], !b.activo)) })
        menu.addItem(ItemAccion(L("Quitar tapa")) { m.ejecutar(.quitarTapar(i)) })
        return menu
    }
}

// MARK: Edición que usan la barra, el menú y la fila

extension ModeloEditor {
    /// Un paso de deshacer; el mismo estilo no hace nada.
    func cambiarEstiloTapar(_ i: Int, _ e: EstiloTapar) {
        guard proyecto.bloquesTapar.indices.contains(i), proyecto.bloquesTapar[i].estilo != e else { return }
        cambiar { $0.cambiarEstiloTapar(i, e) }
    }

    /// Suma una zona a la tapa (en el centro, corrida si ya hay una ahí) y lleva el cabezal dentro de ella para que se vea.
    func agregarZonaTapar(_ i: Int) {
        guard proyecto.bloquesTapar.indices.contains(i) else { return }
        let zona = proyecto.zonaParaAgregar(i)
        cambiar { $0.agregarZonaTapar(i, zona) }
        seleccion = .tapar(i)
        let b = proyecto.bloquesTapar[i]
        if !taparContiene(b, t: cabezal, fps: fps) { cabezal = tiempoDentroDeTapar(cabezal, tapa: b, fps: fps) }
        avisar(.zonaAgregada)
    }

    /// Quita una zona de la tapa elegida; la última no (lo dice el aviso).
    func quitarZonaTapar(_ i: Int, zona k: Int) {
        var quitada = false
        cambiar { quitada = $0.quitarZonaTapar(i, zona: k) }
        if !quitada { avisar(.unaZonaAlMenos) }
    }

    func fijarInicioTapar(_ i: Int, _ t: Double, enRafaga: Bool) -> Double {
        let duracion = eventos.duracion, fps = self.fps
        cambiarDeCampo(enRafaga: enRafaga) { $0.fijarBordeTapar(i, inicio: true, a: t, duracion: duracion, fps: fps) }
        return proyecto.bloquesTapar.indices.contains(i) ? proyecto.bloquesTapar[i].inicio : t
    }

    func fijarFinTapar(_ i: Int, _ t: Double, enRafaga: Bool) -> Double {
        let duracion = eventos.duracion, fps = self.fps
        cambiarDeCampo(enRafaga: enRafaga) { $0.fijarBordeTapar(i, inicio: false, a: t, duracion: duracion, fps: fps) }
        return proyecto.bloquesTapar.indices.contains(i) ? proyecto.bloquesTapar[i].fin : t
    }
}

// MARK: Dibujo

private func pintarTapar(_ ctx: CGContext, size: CGSize, alto: CGFloat, margen: CGFloat, _ p: PinturaTapar) {
    rellenar(ctx, PaletaEditor.carril, CGRect(origin: .zero, size: size))
    rellenar(ctx, PaletaEditor.linea, CGRect(x: 0, y: 0, width: size.width, height: 1))
    let y0 = margen, h = alto - 2 * margen
    // Lo que se está arrastrando para crear una tapa, detrás: un filete punteado.
    if let tr = p.trazo, p.elegidos.isEmpty {
        let xa = CGFloat(p.vista.x(tr.inicio)), xb = CGFloat(p.vista.x(tr.fin))
        if xb - xa >= 1 {
            ctx.saveGState()
            ctx.addPath(redondo(CGRect(x: xa + 0.5, y: y0 + 0.5, width: xb - xa - 1, height: h - 1), 7))
            ctx.setStrokeColor(PaletaEditor.Tapar.l.cg)
            ctx.setLineWidth(1)
            ctx.setLineDash(phase: 0, lengths: [3, 3])
            ctx.strokePath()
            ctx.restoreGState()
        }
    }
    let fuente = tipografia(12, .semibold)
    for (i, b) in p.tapas.enumerated() where p.vista.seVe(inicio: b.inicio, fin: b.fin) {
        let xa = CGFloat(p.vista.x(b.inicio)), xb = CGFloat(p.vista.x(b.fin))
        guard xb > 0, xa < size.width, xb - xa >= 1 else { continue }
        let w = xb - xa
        let marco = CGRect(x: xa, y: y0, width: w, height: h)
        if b.activo {
            ctx.addPath(redondo(CGRect(x: xa + 0.5, y: y0 + 0.5, width: w - 1, height: h - 1), 7))
            ctx.setFillColor(PaletaEditor.Tapar.f.cg)
            ctx.setStrokeColor(PaletaEditor.Tapar.l.cg)
            ctx.setLineWidth(1)
            ctx.drawPath(using: .fillStroke)
        } else {
            bloqueDesactivado(ctx, marco, radio: 7)
        }
        let tinta = b.activo ? PaletaEditor.Tapar.t.ns : PaletaEditor.gris.ns
        // El rótulo, recortado al bloque y a lo que se ve; si no cabe entero, nada (un rótulo cortado no se lee).
        let elegido = p.elegidos.contains(i)
        let vx = max(xa, 0), vw = min(xb, size.width) - vx
        let ix = vx + (elegido ? 6 : 2) + 10
        let texto = rotuloTapar(b)
        if anchoDeTexto(texto, fuente) <= vw - (ix - vx) - 8 {
            ctx.saveGState()
            ctx.clip(to: marco)
            escribir(texto, x: ix, centroY: y0 + h / 2 + 0.5, fuente, tinta)
            ctx.restoreGState()
        } else if anchoDeTexto(nombreEstiloTapar(b.estilo), fuente) <= vw - (ix - vx) - 8 {
            ctx.saveGState()
            ctx.clip(to: marco)
            escribir(nombreEstiloTapar(b.estilo), x: ix, centroY: y0 + h / 2 + 0.5, fuente, tinta)
            ctx.restoreGState()
        }
        if elegido { marcoDeBloque(ctx, marco, radio: 7, asas: !p.grupo) }
    }
    if let f = p.franja { franjaDeSeleccion(ctx, xa: f.0, xb: f.1, alto: alto) }
}
