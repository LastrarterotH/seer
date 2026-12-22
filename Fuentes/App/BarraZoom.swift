import SwiftUI
import AppKit
import Observation

// La barra Zoom (diseño 3.6): una línea y un triángulo por cada clic que baja, y un bloque por cada zoom con su nivel y su
// modo. Es de `BarraLinea`, como Contenido. Los golpes salen de `golpeBloques`, el rótulo de `rotuloZoom`, el imán y el
// arrastre de `ArrastreBloque`; las operaciones de edición, de `Proyecto` (EdicionBloques.swift).

/// Lo que la barra pinta, copiado del modelo: el dibujo no lee nada más.
private struct PinturaZoom {
    var zooms: [BloqueZoom]
    var clics: [Double]
    var vista: VistaLinea
    var elegidos: Set<Int>
    /// Varios elegidos: sus bloques van sin asas.
    var grupo: Bool
    /// El recuadro que se está arrastrando para elegir varios (x en puntos de la barra).
    var franja: (CGFloat, CGFloat)?
}

@MainActor
final class BarraZoom: BarraLinea {
    let alto: CGFloat = 54
    let titulo = L("Zoom"), subtitulo = L("Se crean en cada clic")
    let tono = PaletaEditor.Tono.zoom.cg
    let capa: CALayer = CapaDibujada()
    let cabecera: NSView?

    private var gesto: Gesto?
    /// El recuadro de selección mientras se arrastra en vacío.
    private var franja: (CGFloat, CGFloat)?

    /// Medidas de la maqueta: un zoom deja 8 pt arriba y abajo.
    private let margenVertical: CGFloat = 8

    init(modelo: ModeloEditor) {
        cabecera = CabeceraZoom(modelo: modelo)
    }

    // MARK: Dibujo

    func redibujar(_ c: ContextoLinea) {
        guard let capa = capa as? CapaDibujada else { return }
        let m = c.modelo
        let elegidos = elegidosEn(m.seleccion, barra: .zoom)
        let pintura = PinturaZoom(zooms: m.proyecto.zooms, clics: m.eventos.clics.filter(\.baja).map(\.t), vista: c.vista,
                                  elegidos: Set(elegidos), grupo: elegidos.count > 1, franja: franja)
        capa.dibujar = { [alto, margenVertical] ctx, size in pintarZoom(ctx, size: size, alto: alto, margen: margenVertical, pintura) }
        capa.setNeedsDisplay()
    }

    // MARK: Mouse

    /// Un gesto del mouse: se abre en `ratonAbajo` y se cierra en `ratonArriba`. El arrastre empieza a los 3 pt.
    private struct Gesto {
        var golpe: GolpeBarra
        var x0: CGFloat
        var arrastre: ArrastreBloque?
        /// ⇧ + clic sobre un zoom: ya se sumó o se sacó de lo elegido; no se arrastra ni mueve el cabezal.
        var alternado = false
        /// En vacío: lo elegido antes (para sumarle, con ⇧) y si ya se está arrastrando el recuadro de selección.
        var antes: Seleccion?
        var sumar = false
        var eligiendo = false
    }

    private func bloques(_ m: ModeloEditor) -> [(inicio: Double, fin: Double)] { m.proyecto.zooms.map { ($0.inicio, $0.fin) } }

    func golpe(x: CGFloat, y: CGFloat, _ c: ContextoLinea) -> GolpeBarra {
        golpeBloques(x: Double(x), bloques: c.modelo.proyecto.zooms.map { ($0.inicio, $0.fin) }, vista: c.vista, umbral: 6, anchoMinimo: 8)
    }

    func ratonAbajo(_ e: NSEvent, en p: CGPoint, _ c: ContextoLinea) {
        let m = c.modelo
        let g = golpe(x: p.x, y: p.y, c)
        m.reproductor?.pausar()
        let mayusculas = e.modifierFlags.contains(.shift)
        switch g {
        case .bloque(let i), .borde(let i, _):
            m.rango = nil
            if mayusculas {
                m.seleccion = alternarEnSeleccion(m.seleccion, barra: .zoom, i)
                gesto = Gesto(golpe: g, x0: p.x, alternado: true)
                return
            }
            m.seleccion = .zoom(i)
        default: break
        }
        gesto = Gesto(golpe: g, x0: p.x, antes: m.seleccion, sumar: mayusculas)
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
        guard var g = gesto, !g.alternado else { return }
        let m = c.modelo
        // En vacío: el recuadro de selección elige los zooms que toca (con ⇧, además de los que ya estaban).
        if g.golpe == .nada {
            guard g.eligiendo || abs(p.x - g.x0) >= 3 else { return }
            g.eligiendo = true
            gesto = g
            franja = (g.x0, p.x)
            m.rango = nil
            m.seleccion = seleccionPorFranja(g.antes, barra: .zoom, bloques: bloquesEnFinal(bloques(m), vista: c.vista),
                                             desde: c.vista.tFinal(Double(g.x0)), hasta: c.vista.tFinal(Double(p.x)), sumar: g.sumar)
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
            guard m.proyecto.zooms.indices.contains(i) else { return }
            let z = m.proyecto.zooms[i]
            g.arrastre = ArrastreBloque(seleccion: .zoom(i), golpe: g.golpe, inicio: z.inicio, fin: z.fin, en: Double(g.x0), contexto: c)
            gesto = g
        }
        guard let arrastre = g.arrastre else { return }
        let golpe = g.golpe
        arrastre.mover(x: Double(p.x), comando: e.modifierFlags.contains(.command), c) { inicio, fin in
            switch golpe {
            case .borde(let i, let alInicio):
                m.enGesto { $0.fijarBordeZoom(i, inicio: alInicio, a: alInicio ? inicio : fin, duracion: c.duracion, fps: c.fps) }
            case .bloque(let i):
                m.enGesto { $0.moverZoom(i, aInicio: inicio, duracion: c.duracion) }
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
            franja = nil
            redibujar(c)
            return
        }
        // Un clic: sobre un zoom ya lo eligió `ratonAbajo`; en vacío suelta lo elegido. En los dos mueve el cabezal.
        if g.golpe == .nada {
            m.seleccion = nil
            m.rango = nil
        }
        var t = tiempoCabezalEn(x: min(max(Double(p.x), 0), c.vista.ancho), vista: c.vista, duracion: c.duracion, fps: c.fps)
        // El clic en el borde se acepta hasta 6 px afuera: el cabezal queda dentro del zoom, o se soltaría al elegirlo.
        switch g.golpe {
        case .bloque(let i), .borde(let i, _):
            if m.proyecto.zooms.indices.contains(i) { t = tiempoDentroDeZoom(t, zoom: m.proyecto.zooms[i], fps: c.fps) }
        default: break
        }
        if m.cabezal != t { m.cabezal = t }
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
            return menuDelVacio(en: t, m)
        }
        guard m.proyecto.zooms.indices.contains(i) else { return nil }
        m.rango = nil
        // Sobre uno de varios elegidos, el menú es de todos ellos.
        let elegidos = elegidosEn(m.seleccion, barra: .zoom)
        if elegidos.count > 1, elegidos.contains(i) { return menuDeVarios(elegidos, m) }
        m.seleccion = .zoom(i)                                      // el menú es de un zoom: que se vea cuál
        return menuDelZoom(i, m)
    }

    /// Clic derecho donde no hay zoom: "Agregar zoom aquí" lleva el cabezal a ese cuadro y suma el bloque, igual que la Z.
    /// Apagado si ahí no cabe (seis cuadros antes del zoom siguiente o del final).
    private func menuDelVacio(en t: Double, _ m: ModeloEditor) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let cabe = m.proyecto.cabeZoom(en: t, duracion: m.eventos.duracion, fps: m.fps)
        menu.addItem(ItemAccion(L("Agregar zoom aquí"), activo: cabe) {
            m.cabezal = t
            m.ejecutar(.agregarZoom)
        })
        return menu
    }

    /// "Sigue al mouse" y "Fijo" (con marca en el actual), separador y "Quitar zoom". Fijo deja el zoom donde estaba el mouse
    /// a mitad del bloque (`centroAlFijar`).
    private func menuDelZoom(_ i: Int, _ m: ModeloEditor) -> NSMenu {
        let z = m.proyecto.zooms[i]
        var fijo = false
        if case .fijo = z.modo { fijo = true }
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(ItemAccion(L("Sigue al mouse"), marcado: !fijo) { m.cambiarModoZoom(i, .sigueMouse) })
        menu.addItem(ItemAccion(L("Fijo"), marcado: fijo) { m.fijarZoom(i) })
        menu.addItem(.separator())
        menu.addItem(ItemAccion(itemActivar(.zoom, 1, todosDesactivados: !z.activo)) { m.ejecutar(.activarVarios(.zoom, [i], !z.activo)) })
        menu.addItem(ItemAccion(L("Quitar zoom")) { m.ejecutar(.quitarZoom(i)) })
        return menu
    }

    /// Varios elegidos: "Desactivar 3 zooms" (o Activar, si todos están desactivados) y "Quitar 3 zooms".
    private func menuDeVarios(_ idx: [Int], _ m: ModeloEditor) -> NSMenu {
        let todos = m.proyecto.todosDesactivados(.zoom, idx)
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(ItemAccion(itemActivar(.zoom, idx.count, todosDesactivados: todos)) { m.ejecutar(.activarVarios(.zoom, idx, todos)) })
        menu.addItem(ItemAccion(itemQuitarVarios(.zoom, idx.count)) { m.ejecutar(.quitarVarios(.zoom, idx)) })
        return menu
    }
}

// MARK: Edición que usan la cabecera y el menú

extension ModeloEditor {
    /// Un paso de deshacer. Los zooms que se quitan o se suman pueden mover los índices: lo elegido se suelta.
    func alternarZoomAutomatico() {
        let clics = clicsParaZoom(eventos), duracion = eventos.duracion
        cambiar { $0.alternarZoomAutomatico(clics: clics, duracion: duracion) }
        if case .zoom = seleccion { seleccion = nil }
        avisar(.zoomAutomatico(proyecto.zoomAutomatico))
    }

    /// Un paso de deshacer; el mismo nivel (ya limitado) no hace nada.
    func cambiarNivelPorDefecto(_ n: Double) {
        guard n.isFinite else { return }
        let nivel = min(max(n, Proyecto.nivelZoomMinimo), Proyecto.nivelZoomMaximo)
        guard abs(nivel - proyecto.nivelZoom) > 1e-9 else { return }
        cambiar { $0.cambiarNivelPorDefecto(nivel) }
    }

    func cambiarModoZoom(_ i: Int, _ modo: ModoZoom) {
        guard proyecto.zooms.indices.contains(i), proyecto.zooms[i].modo != modo else { return }
        cambiar { $0.cambiarZoom(i, modo: modo) }
    }
}

// MARK: Cabecera

/// La cabecera de la barra Zoom: "Zoom" arriba con el campo chico del nivel por defecto a la derecha, y debajo el interruptor
/// "Automático". Ni la maqueta ni 3A tienen estos controles; los estilos son los de sus `.sw` y `.mini`. Las rayas de color y
/// los filetes los pinta `LineaTiempo`.
@MainActor
final class CabeceraZoom: NSView {
    private let modelo: ModeloEditor
    private let interruptor = InterruptorCabecera(rotulo: L("Zoom automático"))
    private let campo = CampoChicoCabecera(rotulo: L("Nivel por defecto"), ancho: 37)

    init(modelo: ModeloEditor) {
        self.modelo = modelo
        super.init(frame: .zero)
        addSubview(interruptor)
        addSubview(campo)
        interruptor.alCambiar = { [weak self] _ in self?.modelo.alternarZoomAutomatico() }
        campo.alPaso = { [weak self] flecha, mayusculas in
            guard let m = self?.modelo else { return }
            m.cambiarNivelPorDefecto(pasoCampoNivel(m.proyecto.nivelZoom, flecha: flecha, mayusculas: mayusculas))
        }
        campo.alConfirmar = { [weak self] texto in
            guard let m = self?.modelo else { return }
            m.cambiarNivelPorDefecto(confirmarCampoNivel(texto, actual: m.proyecto.nivelZoom))
        }
        refrescar()
        rastrear()
    }

    required init?(coder: NSCoder) { fatalError("no se usa") }

    override var isFlipped: Bool { true }

    private func rastrear() {
        withObservationTracking({ _ = modelo.proyecto.zoomAutomatico; _ = modelo.proyecto.nivelZoom }, onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { guard let self else { return }; self.refrescar(); self.rastrear() } }
        })
    }

    private func refrescar() {
        interruptor.encendido = modelo.proyecto.zoomAutomatico
        campo.valor = formatoNivel(modelo.proyecto.nivelZoom)
    }

    /// Dos filas sobre los 54 pt de la barra: el título y el campo (centro en 17), el interruptor (centro en 37).
    override func layout() {
        super.layout()
        campo.frame.origin = CGPoint(x: bounds.width - 11 - campo.frame.width, y: 17 - CampoChicoCabecera.alto / 2)
        interruptor.frame.origin = CGPoint(x: 24, y: 37.5 - InterruptorCabecera.tamano.height / 2)
    }

    override func draw(_ r: NSRect) {
        escribir(L("Zoom"), x: 24, centroY: 17, NSFont.systemFont(ofSize: 13, weight: .semibold), PaletaEditor.texto.ns)
        let f = NSFont.systemFont(ofSize: 11.5), chica = NSFont.systemFont(ofSize: 10.5)
        let rotulo = L("Nivel por defecto")
        let w = NSAttributedString(string: rotulo, attributes: [.font: chica]).size().width
        escribir(rotulo, x: campo.frame.minX - 8 - w, centroY: 17.5, chica, PaletaEditor.gris.ns)
        escribir(L("Automático"), x: 24 + InterruptorCabecera.tamano.width + 7, centroY: 37.5, f, PaletaEditor.texto.ns)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Un clic en una zona vacía de la cabecera no sube a `LineaTiempo` (que movería el foco y el recorrido): se queda aquí,
    /// no elige nada, no mueve el cabezal y no empieza un arrastre. Solo devuelve el teclado a la vista raíz (cierra el
    /// campo del nivel si estaba escribiendo).
    override func mouseDown(with e: NSEvent) { devolverTeclado(desde: self) }

    /// Un clic sobre el rótulo "Automático" también lo alterna.
    override func mouseUp(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        if p.y > 28, p.x > 24, p.x < 24 + InterruptorCabecera.tamano.width + 7 + 62 { modelo.alternarZoomAutomatico() }
    }
}

// MARK: Dibujo de la maqueta (`dibujarZoom` e `iconoModo`)

private func pintarZoom(_ ctx: CGContext, size: CGSize, alto: CGFloat, margen: CGFloat, _ p: PinturaZoom) {
    rellenar(ctx, PaletaEditor.carril, CGRect(origin: .zero, size: size))
    rellenar(ctx, PaletaEditor.linea, CGRect(x: 0, y: 0, width: size.width, height: 1))
    let y0 = margen, h = alto - 2 * margen
    // Las líneas de los clics, detrás de los bloques. Un clic que cae en un corte no está en el video final: no se dibuja.
    let clics = p.clics.filter { !(p.vista.mapa?.estaCortado($0) ?? false) }
    for t in clics {
        let x = CGFloat(p.vista.x(t)).rounded()
        guard x >= -2, x <= size.width + 2 else { continue }
        rellenar(ctx, PaletaEditor.marca, CGRect(x: x, y: 4, width: 1, height: alto - 8))
    }
    let fuente = tipografia(12, .semibold)
    for (i, z) in p.zooms.enumerated() where p.vista.seVe(inicio: z.inicio, fin: z.fin) {
        let xa = CGFloat(p.vista.x(z.inicio)), xb = CGFloat(p.vista.x(z.fin))
        guard xb > 0, xa < size.width, xb - xa >= 1 else { continue }
        let w = xb - xa
        let marco = CGRect(x: xa, y: y0, width: w, height: h)
        if z.activo {
            ctx.addPath(redondo(CGRect(x: xa + 0.5, y: y0 + 0.5, width: w - 1, height: h - 1), 7))
            ctx.setFillColor(PaletaEditor.Zoom.f.cg)
            ctx.setStrokeColor(PaletaEditor.Zoom.l.cg)
            ctx.setLineWidth(1)
            ctx.drawPath(using: .fillStroke)
        } else {
            bloqueDesactivado(ctx, marco, radio: 7)
        }
        // La rampa de entrada y de salida: dos diagonales al 55 % si miden más de 5 pt. La transición dura lo mismo en el
        // video final a cualquier velocidad (`Encuadre`), y el eje de la línea es ese: mide `transicion · pps` puntos, sin
        // pasar de la mitad del bloque tal como se ve.
        let rampa = min(CGFloat(z.transicion * p.vista.pps), w / 2)
        if rampa > 5, z.activo {
            ctx.saveGState()
            ctx.addPath(redondo(marco, 7))
            ctx.clip()
            ctx.setStrokeColor(PaletaEditor.Zoom.l.cg.copy(alpha: 0.55) ?? PaletaEditor.Zoom.l.cg)
            ctx.setLineWidth(1)
            ctx.move(to: CGPoint(x: xa, y: y0 + h)); ctx.addLine(to: CGPoint(x: xa + rampa, y: y0))
            ctx.move(to: CGPoint(x: xb, y: y0 + h)); ctx.addLine(to: CGPoint(x: xb - rampa, y: y0))
            ctx.strokePath()
            ctx.restoreGState()
        }
        // El rótulo, recortado al bloque y a lo que se ve.
        let elegido = p.elegidos.contains(i)
        let tinta = z.activo ? PaletaEditor.Zoom.t.ns : PaletaEditor.gris.ns
        let vx = max(xa, 0), vw = min(xb, size.width) - vx
        let ix = vx + (elegido ? 6 : 2)
        let yc = y0 + h / 2 + 0.5
        ctx.saveGState()
        ctx.clip(to: marco)
        let ancho: (String) -> Double = { Double(anchoDeTexto($0, fuente)) }
        switch rotuloZoom(z, ancho: Double(vw - (ix - vx)), anchoDe: ancho) {
        case .completo(let s):
            escribir(s, x: ix + 10, centroY: yc, fuente, tinta)
        case .nivelConIcono(let s):
            let tw = escribir(s, x: ix + 10, centroY: yc, fuente, tinta)
            iconoModo(ctx, x: ix + 14 + tw, y: yc, z.modo, color: z.activo ? PaletaEditor.Zoom.t.cg : PaletaEditor.gris.cg)
        case .nivel(let s):
            escribir(s, x: ix + 10, centroY: yc, fuente, tinta)
        case .ninguno: break
        }
        ctx.restoreGState()
        if elegido { marcoDeBloque(ctx, marco, radio: 7, asas: !p.grupo) }
    }
    if let f = p.franja { franjaDeSeleccion(ctx, xa: f.0, xb: f.1, alto: alto) }
    // Los triángulos de los clics, encima.
    ctx.setFillColor(PaletaEditor.gris.cg)
    for t in clics {
        let x = CGFloat(p.vista.x(t))
        guard x >= -4, x <= size.width + 4 else { continue }
        ctx.move(to: CGPoint(x: x - 3.5, y: 2)); ctx.addLine(to: CGPoint(x: x + 3.5, y: 2)); ctx.addLine(to: CGPoint(x: x, y: 6.5))
        ctx.fillPath()
    }
}

/// `iconoModo`: el puntero del mouse (sigue) o una mira de círculo con punto (fijo), con el color del texto del zoom.
private func iconoModo(_ ctx: CGContext, x: CGFloat, y: CGFloat, _ modo: ModoZoom, color: CGColor = PaletaEditor.Zoom.t.cg) {
    ctx.saveGState()
    ctx.setStrokeColor(color)
    ctx.setFillColor(color)
    ctx.setLineWidth(1.3)
    switch modo {
    case .fijo:
        ctx.strokeEllipse(in: CGRect(x: x + 5 - 4.5, y: y - 4.5, width: 9, height: 9))
        ctx.fillEllipse(in: CGRect(x: x + 5 - 1.6, y: y - 1.6, width: 3.2, height: 3.2))
    case .sigueMouse:
        let puntos = [(1.0, -5.5), (1, 3.5), (3.4, 1.4), (5.2, 5.2), (6.6, 4.6), (4.9, 0.9), (8, 0.9)]
        ctx.move(to: CGPoint(x: x + puntos[0].0, y: y + puntos[0].1))
        for q in puntos.dropFirst() { ctx.addLine(to: CGPoint(x: x + q.0, y: y + q.1)) }
        ctx.closePath()
        ctx.fillPath()
    }
    ctx.restoreGState()
}
