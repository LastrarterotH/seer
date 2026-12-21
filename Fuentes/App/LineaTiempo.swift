import SwiftUI
import AppKit
import Observation

// La línea de tiempo del editor (diseño 3.4 y 3.5): la columna de cabeceras, la regla, el cabezal, el recorrido con el
// mouse y la lupa. Las barras (Contenido en la tarea 10, y las de 3B) entran por `BarraLinea`.
//
// Cómo se mueve sin redibujar todo: cada cosa vive en su capa y cada capa depende de lo suyo. Durante la reproducción el
// cabezal cambia unas 60 veces por segundo y solo cambia la posición de `capaCabezal` (una imagen dibujada una vez). La
// regla, las cabeceras y las barras no se tocan salvo que cambie la vista (lupa, desplazamiento, ancho), y la regla ni
// siquiera entonces si la vista quedó igual. Toda conversión entre puntos y tiempo usa `VistaLinea.x` y `VistaLinea.t`; la
// regla, que marca el tiempo del video final, `VistaLinea.xFinal`.

enum MedidasLinea {
    static let regla: CGFloat = 28
    static let cabezalAncho: CGFloat = 11
    static let punta: CGFloat = 21
}

/// Lo que una barra necesita para dibujarse y atender al mouse.
struct ContextoLinea {
    var vista: VistaLinea
    var duracion: Double
    var fps: Int
    var modelo: ModeloEditor
    /// Para la guía del imán y la punta de un arrastre (`mostrarGuia`, `mostrarPunta`).
    weak var linea: LineaTiempo?
}

/// Una marca de una barra con ayuda propia (la de cada corte en Contenido): su centro y su ancho en x del área de barras, el
/// texto del globo de ayuda y de VoiceOver, lo que hace al pulsarla con VoiceOver y sus acciones con nombre.
struct MarcaConAyuda {
    var x: CGFloat
    var ancho: CGFloat
    var texto: String
    var elegir: @MainActor () -> Void
    var acciones: [(nombre: String, hacer: @MainActor () -> Void)]
}

/// Una fila de la línea de tiempo. 3B suma las suyas.
@MainActor protocol BarraLinea: AnyObject {
    var alto: CGFloat { get }
    var titulo: String { get }
    var subtitulo: String { get }
    var tono: CGColor { get }
    /// La dibuja la barra; `LineaTiempo` le fija el marco (x de las barras, su fila) y la escala.
    var capa: CALayer { get }
    func redibujar(_ c: ContextoLinea)
    /// `x` en puntos del área de barras, `y` desde arriba de esta barra.
    func golpe(x: CGFloat, y: CGFloat, _ c: ContextoLinea) -> GolpeBarra
    func ratonAbajo(_ e: NSEvent, en p: CGPoint, _ c: ContextoLinea)
    func ratonArrastrado(_ e: NSEvent, en p: CGPoint, _ c: ContextoLinea)
    func ratonArriba(_ e: NSEvent, en p: CGPoint, _ c: ContextoLinea)
    func menu(en p: CGPoint, _ c: ContextoLinea) -> NSMenu?
    /// La cabecera con controles (la columna de 212 pt, de la altura de la barra); nil la pinta `LineaTiempo` con el título
    /// y el subtítulo. La vista pone su propio texto: `LineaTiempo` solo le pinta la raya de color y los filetes.
    var cabecera: NSView? { get }
    /// La raya de color de la cabecera llega hasta el filete con la fila de arriba o la de abajo (los dos carriles de Audio la
    /// comparten en la maqueta).
    var rayaUnida: (arriba: Bool, abajo: Bool) { get }
    /// Las marcas que se dibujan en la capa pero se explican solas: `LineaTiempo` les pone el globo de ayuda y un elemento
    /// de accesibilidad.
    func marcasConAyuda(_ c: ContextoLinea) -> [MarcaConAyuda]
    /// El puntero bajo el mouse si la barra tiene partes propias (la línea y los aros de Música); nil lo decide `cursorLinea`
    /// con el golpe.
    func cursor(x: CGFloat, y: CGFloat, _ c: ContextoLinea) -> CursorLinea?
    /// El puntero mientras dura un gesto de la barra; nil lo decide `cursorLinea` con lo que se agarró.
    func cursorDeGesto() -> CursorLinea?
    /// El mouse pasa por la barra sin botón apretado (`p`, con `y` desde arriba de la barra) o la dejó (nil).
    func punteroSobre(_ p: CGPoint?, _ c: ContextoLinea)
}

extension BarraLinea {
    var cabecera: NSView? { nil }
    var rayaUnida: (arriba: Bool, abajo: Bool) { (false, false) }
    func marcasConAyuda(_ c: ContextoLinea) -> [MarcaConAyuda] { [] }
    func cursor(x: CGFloat, y: CGFloat, _ c: ContextoLinea) -> CursorLinea? { nil }
    func cursorDeGesto() -> CursorLinea? { nil }
    func punteroSobre(_ p: CGPoint?, _ c: ContextoLinea) {}
}

// MARK: Capa dibujada

/// Una capa que se pinta con una función en puntos, con el origen arriba a la izquierda y el texto de AppKit listo.
final class CapaDibujada: CALayer {
    var dibujar: (@MainActor (CGContext, CGSize) -> Void)?

    override init() { super.init(); needsDisplayOnBoundsChange = true }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError("no se usa") }

    override func draw(in ctx: CGContext) {
        ctx.translateBy(x: 0, y: bounds.height)
        ctx.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        MainActor.assumeIsolated { dibujar?(ctx, bounds.size) }
        NSGraphicsContext.restoreGraphicsState()
    }

    override func action(forKey event: String) -> CAAction? { NSNull() }      // nada se anima solo
}

func tipografia(_ tam: CGFloat, _ peso: NSFont.Weight) -> NSFont {
    NSFont.monospacedDigitSystemFont(ofSize: tam, weight: peso)
}

/// Escribe `s` con su centro vertical en `centroY`. Devuelve el ancho.
@discardableResult
func escribir(_ s: String, x: CGFloat, centroY: CGFloat, _ fuente: NSFont, _ color: NSColor) -> CGFloat {
    let a = NSAttributedString(string: s, attributes: [.font: fuente, .foregroundColor: color])
    let t = a.size()
    a.draw(at: NSPoint(x: x, y: centroY - t.height / 2))
    return t.width
}

func rellenar(_ ctx: CGContext, _ color: ColorEditor, _ r: CGRect) {
    ctx.setFillColor(color.cg)
    ctx.fill(r)
}

// MARK: Dibujo de la regla y de las cabeceras

/// `dibujarRegla` de la maqueta: marcas de `marcasRegla` (con 5 pt por cuadro o más, una por cuadro) y, acercada, la barra
/// de 2 pt al pie con `porcionVisible`. Cada marca es una línea de 1 pt sobre un píxel entero del dispositivo.
private func pintarRegla(_ ctx: CGContext, ancho: CGFloat, vista v: VistaLinea, duracion: Double, fps: Int, escala s: CGFloat,
                         marcadores: [Marcador]) {
    rellenar(ctx, PaletaEditor.ventana, CGRect(x: 0, y: 0, width: ancho, height: MedidasLinea.regla))
    let enCuadros = v.pps / Double(fps) >= VistaLinea.cuadroPorCuadroDesde
    // Los rótulos empiezan pasada la cabeza del cabezal (media cabeza son 5,5 pt): parado sobre una marca, no tapa el
    // primer número (al abrir una grabación, el cabezal está en 0:00).
    // Se miden desde el borde de la marca, que cae en un píxel entero: el texto no queda a medio píxel.
    let aire = MedidasLinea.cabezalAncho / 2 + 2.5
    for m in marcasRegla(v, duracion: duracion, fps: fps) {
        let x = v.xFinal(m.t)                           // la marca ya es del video final: no pasa otra vez por el mapa
        let izq = izquierdaDeLinea(x, escala: s)
        func marca(_ color: ColorEditor, _ y: CGFloat, _ alto: CGFloat) { rellenar(ctx, color, CGRect(x: izq, y: y, width: 1, height: alto)) }
        if enCuadros {
            if m.mayor {
                marca(PaletaEditor.texto, 14, 14)
                if let t = m.texto { escribir(t, x: izq + aire, centroY: 10, tipografia(11, .semibold), PaletaEditor.texto.ns) }
            } else if let t = m.texto {
                marca(PaletaEditor.gris2, 18, 10)
                escribir(t, x: izq + aire, centroY: 11, tipografia(10.5, .regular), PaletaEditor.gris.ns)
            } else {
                marca(PaletaEditor.gris2, 22, 6)
            }
        } else {
            marca(m.mayor ? PaletaEditor.gris : PaletaEditor.gris2, m.mayor ? 16 : 22, m.mayor ? 12 : 6)
            if let t = m.texto { escribir(t, x: izq + aire, centroY: 10, tipografia(11, .medium), PaletaEditor.gris.ns) }
        }
    }
    if let p = porcionVisible(v, duracion: duracion) {
        rellenar(ctx, PaletaEditor.linea, CGRect(x: 0, y: MedidasLinea.regla - 2, width: ancho, height: 2))
        rellenar(ctx, PaletaEditor.gris, CGRect(x: p.x, y: MedidasLinea.regla - 2, width: max(6, p.ancho), height: 2))
    }
    // Las banderitas: asta de 1 pt de y = 4 al borde de la regla y banderín de 7 × 6 arriba a la derecha.
    for m in marcadores {
        let x = v.x(m.t)
        guard x >= -8, x <= Double(ancho) + 8 else { continue }
        let izq = izquierdaDeLinea(x, escala: s)
        rellenar(ctx, PaletaEditor.marcador, CGRect(x: izq, y: 4, width: 1, height: MedidasLinea.regla - 4))
        rellenar(ctx, PaletaEditor.marcador, CGRect(x: izq + 1, y: 4, width: 7, height: 6))
    }
}

/// El borde izquierdo (en puntos) de una línea de 1 pt cuyo centro es `x`, sobre un píxel entero del dispositivo.
private func izquierdaDeLinea(_ x: Double, escala s: CGFloat) -> CGFloat {
    ((CGFloat(x) * s - s / 2).rounded()) / s
}

/// `.cab` de la maqueta: raya de color de 3 pt, título de 13 y subtítulo de 11,5; la regla lleva su rótulo. Filete a la
/// derecha y entre filas (no tras la última).
private func pintarCabeceras(_ ctx: CGContext, alto: CGFloat,
                             barras: [(titulo: String, subtitulo: String, tono: CGColor, alto: CGFloat, conVista: Bool,
                                       raya: (arriba: Bool, abajo: Bool))],
                             rotulo: String) {
    let ancho = MedidasEditor.cabeceras
    rellenar(ctx, PaletaEditor.ventana, CGRect(x: 0, y: 0, width: ancho, height: alto))
    escribir(rotulo, x: 16, centroY: MedidasLinea.regla / 2, NSFont.systemFont(ofSize: 11.5), PaletaEditor.gris.ns)
    var y = MedidasLinea.regla
    rellenar(ctx, PaletaEditor.linea, CGRect(x: 0, y: y - 1, width: ancho, height: 1))
    for (i, b) in barras.enumerated() {
        let arriba = y
        y += b.alto
        if i < barras.count - 1 { rellenar(ctx, PaletaEditor.linea, CGRect(x: 0, y: y - 1, width: ancho, height: 1)) }
        // La raya (después del filete, que no la corta si sigue en la fila vecina): 10 pt de margen, o hasta el borde de la fila
        // donde se une con la otra. Un lado unido se dibuja con la esquina fuera de la fila y recortada, para que quede recto.
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 11, y: arriba, width: 3, height: b.alto))
        ctx.setFillColor(b.tono)
        let desde = arriba + (b.raya.arriba ? -2 : 10), hasta = y + (b.raya.abajo ? 2 : -10)
        ctx.addPath(CGPath(roundedRect: CGRect(x: 11, y: desde, width: 3, height: hasta - desde), cornerWidth: 2, cornerHeight: 2, transform: nil))
        ctx.fillPath()
        ctx.restoreGState()
        let centro = arriba + b.alto / 2
        if !b.conVista {
            escribir(b.titulo, x: 24, centroY: centro - 8, NSFont.systemFont(ofSize: 13, weight: .semibold), PaletaEditor.texto.ns)
            escribir(b.subtitulo, x: 24, centroY: centro + 8.5, NSFont.systemFont(ofSize: 11.5), PaletaEditor.gris.ns)
        }
    }
    rellenar(ctx, PaletaEditor.linea, CGRect(x: ancho - 1, y: 0, width: 1, height: alto))
}

// MARK: La vista

@MainActor
final class LineaTiempo: NSView {
    private let modelo: ModeloEditor
    private let barras: [BarraLinea]
    private let altoTotal: CGFloat                     // regla y barras
    /// El alto que pide a la ventana: la regla, las barras y el filete de arriba.
    var altoNecesario: CGFloat { altoTotal + 1 }
    private let filete = CALayer()
    private let capaCabeceras = CapaDibujada()
    private let pistas = CALayer()                     // recorta lo que se sale del área de barras
    private let capaRegla = CapaDibujada()
    private let capaRecorrido = CALayer()
    private let capaGuia = CapaDibujada()
    private let capaCabezal = CapaDibujada()
    private let capaPunta = CapaDibujada()

    private var reglaPintada: (VistaLinea, Int, [Marcador])?
    private var rotuloPintado = ""
    private var guiaEn: Double?
    private var puntaManual: (t: Double, texto: String, detalle: String, arrastre: Bool)?
    private var puntaPintada: (texto: String, detalle: String, arrastre: Bool)?
    private var puntaAncho: CGFloat = 0
    private var barraActiva: Int?
    /// La barra por la que pasa el mouse: al salir de ella se le avisa (`punteroSobre(nil)`).
    private var barraBajoPuntero: Int?
    /// Lo que se agarró al hacer mouseDown: durante el gesto el puntero sigue siendo el de ese golpe.
    private var golpeGesto: GolpeBarra?
    private var arrastrandoRegla = false
    /// Los elementos de accesibilidad de las banderitas y de las marcas de las barras, vivos hasta la próxima consulta (ver
    /// `accessibilityChildren`).
    private var elementosMarcadores: [NSAccessibilityElement] = []
    /// El texto de cada globo de ayuda de las marcas de las barras (`ponerAyudas`).
    private var ayudas: [NSView.ToolTipTag: String] = [:]
    private var escalaDeMuestra: CGFloat = 2

    init(modelo: ModeloEditor, barras: [BarraLinea]) {
        self.modelo = modelo
        self.barras = barras
        altoTotal = MedidasLinea.regla + barras.reduce(0) { $0 + $1.alto }
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = PaletaEditor.ventana.cg
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(L("Línea de tiempo"))

        filete.backgroundColor = PaletaEditor.linea.cg
        layer?.addSublayer(filete)
        layer?.addSublayer(capaCabeceras)
        layer?.addSublayer(pistas)
        pistas.masksToBounds = true
        pistas.addSublayer(capaRegla)
        for b in barras { pistas.addSublayer(b.capa) }
        for case let v? in barras.map(\.cabecera) { addSubview(v) }
        capaRecorrido.backgroundColor = PaletaEditor.gris.cg.copy(alpha: 0.55)
        capaRecorrido.isHidden = true
        capaGuia.isHidden = true
        capaPunta.isHidden = true
        [capaRecorrido, capaGuia, capaCabezal, capaPunta].forEach { pistas.addSublayer($0) }
        for c in [capaCabeceras, capaRegla, capaGuia, capaCabezal, capaPunta] { c.contentsScale = escala }
        capaCabezal.dibujar = { ctx, size in
            // Línea de 1 pt desde el hombro hasta el pie, la cabeza de 11 × 15 (radio 3) y la muesca clara.
            rellenar(ctx, PaletaEditor.texto, CGRect(x: 5, y: 8, width: 1, height: size.height - 8))
            ctx.setFillColor(PaletaEditor.texto.cg)
            ctx.addPath(CGPath(roundedRect: CGRect(x: 0, y: 1, width: 11, height: 15), cornerWidth: 3, cornerHeight: 3, transform: nil))
            ctx.fillPath()
            rellenar(ctx, PaletaEditor.ventana, CGRect(x: 5, y: 5, width: 1, height: 7))
        }
        capaGuia.dibujar = { ctx, size in
            rellenar(ctx, PaletaEditor.acento, CGRect(x: 5, y: 0, width: 1, height: size.height))
            ctx.setFillColor(PaletaEditor.acento.cg)
            ctx.move(to: CGPoint(x: 0.5, y: 0)); ctx.addLine(to: CGPoint(x: 10.5, y: 0)); ctx.addLine(to: CGPoint(x: 5.5, y: 6))
            ctx.fillPath()
        }
        rastrear({ [weak self] in guard let m = self?.modelo else { return }
                  _ = m.vista; _ = m.proyecto; _ = m.seleccion; _ = m.rango; _ = m.musicaDisponible },
                 { [weak self] in self?.alCambiarVista() })
        rastrear({ [weak self] in guard let m = self?.modelo else { return }
                  _ = m.cabezal; _ = m.reproduciendo },
                 { [weak self] in self?.alCambiarCabezal() })
        rastrear({ [weak self] in _ = self?.modelo.recorrido },
                 { [weak self] in self?.alCambiarRecorrido() })
    }

    required init?(coder: NSCoder) { fatalError("no se usa") }

    private var escala: CGFloat { window?.backingScaleFactor ?? escalaDeMuestra }
    private var ancho: Double { max(Double(bounds.width - MedidasEditor.cabeceras), 1) }
    private var contexto: ContextoLinea {
        ContextoLinea(vista: modelo.vista, duracion: modelo.eventos.duracion, fps: modelo.fps, modelo: modelo, linea: self)
    }

    // MARK: Observación

    /// Vuelve a mirar lo que lee `leer` cada vez que cambia, y entonces aplica `aplicar`.
    private func rastrear(_ leer: @escaping @MainActor () -> Void, _ aplicar: @escaping @MainActor () -> Void) {
        withObservationTracking({ leer() }, onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { guard let self else { return }; aplicar(); self.rastrear(leer, aplicar) } }
        })
    }

    /// La vista cambió (lupa, desplazamiento, ancho) o cambió lo que dibujan las barras. La regla se repinta solo si la
    /// vista es otra; las barras, siempre; el cabezal, la guía y el recorrido solo se mueven.
    private func alCambiarVista() {
        let v = modelo.vista
        let marcadores = modelo.marcadores
        if reglaPintada?.0 != v || reglaPintada?.1 != modelo.fps || reglaPintada?.2 != marcadores {
            reglaPintada = (v, modelo.fps, marcadores)
            capaRegla.setNeedsDisplay()
        }
        let rotulo = rotuloRegla(v, fps: modelo.fps)
        if rotulo != rotuloPintado { rotuloPintado = rotulo; capaCabeceras.setNeedsDisplay() }
        let c = contexto
        for b in barras { b.redibujar(c) }
        ponerAyudas(c)
        colocarSuperpuestas()
    }

    /// Los globos de ayuda de las marcas de las barras (la de cada corte), sobre su fila; se rehacen con la vista.
    private func ponerAyudas(_ c: ContextoLinea) {
        removeAllToolTips()
        ayudas = [:]
        for (marca, marco) in marcasEnLaVista(c) { ayudas[addToolTip(marco, owner: self, userData: nil)] = marca.texto }
    }

    /// Las marcas con ayuda que caen en el área visible, con su marco en coordenadas de esta vista (toda la fila de alto).
    private func marcasEnLaVista(_ c: ContextoLinea) -> [(MarcaConAyuda, NSRect)] {
        var resultado: [(MarcaConAyuda, NSRect)] = []
        var arriba = MedidasLinea.regla
        for b in barras {
            for m in b.marcasConAyuda(c) where m.x >= 0 && m.x <= CGFloat(ancho) {
                resultado.append((m, NSRect(x: MedidasEditor.cabeceras + m.x - m.ancho / 2, y: bounds.height - 1 - arriba - b.alto,
                                            width: m.ancho, height: b.alto)))
            }
            arriba += b.alto
        }
        return resultado
    }

    private func alCambiarCabezal() {
        if modelo.reproduciendo { cambiarVista { $0.seguir(modelo.cabezal, duracion: modelo.eventos.duracion, fps: modelo.fps) } }
        colocarCabezal()
    }

    private func alCambiarRecorrido() {
        colocarRecorrido()
        colocarPunta()
    }

    private func cambiarVista(_ cambio: (inout VistaLinea) -> Void) {
        var v = modelo.vista
        cambio(&v)
        if v != modelo.vista { modelo.vista = v }
    }

    // MARK: Disposición

    override func layout() {
        super.layout()
        let alto = bounds.height - 1
        // Un ancho nuevo: si todo estaba a la vista, sigue todo a la vista; si no, la lupa se queda y se limita.
        cambiarVista { v in
            let ajustado = v.pps <= v.ppsAjuste(duracion: modelo.eventos.duracion) * 1.001
            v.ancho = ancho
            if ajustado { v.pps = v.ppsAjuste(duracion: modelo.eventos.duracion) }
            v.limitar(duracion: modelo.eventos.duracion, fps: modelo.fps)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        filete.frame = CGRect(x: 0, y: alto, width: bounds.width, height: 1)
        capaCabeceras.frame = CGRect(x: 0, y: 0, width: MedidasEditor.cabeceras, height: alto)
        pistas.frame = CGRect(x: MedidasEditor.cabeceras, y: 0, width: CGFloat(ancho), height: alto)
        capaRegla.frame = filaEnPistas(arriba: 0, alto: MedidasLinea.regla)
        var arriba = MedidasLinea.regla
        for b in barras {
            b.capa.frame = filaEnPistas(arriba: arriba, alto: b.alto)
            b.capa.contentsScale = escala
            arriba += b.alto
        }
        var desde = MedidasLinea.regla                  // las cabeceras con controles, sobre su fila de la columna
        for b in barras {
            b.cabecera?.frame = CGRect(x: 0, y: alto - desde - b.alto, width: MedidasEditor.cabeceras - 1, height: b.alto - 1)
                .offsetBy(dx: 0, dy: 1)
            desde += b.alto
        }
        let h = altoTotal
        capaCabezal.bounds = CGRect(x: 0, y: 0, width: MedidasLinea.cabezalAncho, height: h)
        capaGuia.bounds = CGRect(x: 0, y: 0, width: MedidasLinea.cabezalAncho, height: h)
        capaCabezal.setNeedsDisplay()
        capaGuia.setNeedsDisplay()
        capaCabeceras.dibujar = { [weak self] ctx, size in
            guard let self else { return }
            pintarCabeceras(ctx, alto: size.height,
                            barras: self.barras.map { ($0.titulo, $0.subtitulo, $0.tono, $0.alto, $0.cabecera != nil, $0.rayaUnida) }, rotulo: self.rotuloPintado)
        }
        capaRegla.dibujar = { [weak self] ctx, size in
            guard let self else { return }
            pintarRegla(ctx, ancho: size.width, vista: self.modelo.vista, duracion: self.modelo.eventos.duracion,
                        fps: self.modelo.fps, escala: self.escala, marcadores: self.modelo.marcadores)
        }
        CATransaction.commit()
        reglaPintada = nil
        sincronizar()
    }

    /// Todo lo que depende del modelo, de una vez (al abrir, al cambiar de tamaño y para las muestras).
    private func sincronizar() {
        alCambiarVista()
        colocarCabezal()
        colocarRecorrido()
        colocarPunta()
        colocarGuia()
    }

    /// El marco de una fila del área de barras: `arriba` medido desde arriba del área.
    private func filaEnPistas(arriba: CGFloat, alto: CGFloat) -> CGRect {
        CGRect(x: 0, y: pistas.bounds.height - arriba - alto, width: pistas.bounds.width, height: alto)
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        for c in [capaCabeceras, capaRegla, capaGuia, capaCabezal, capaPunta] { c.contentsScale = escala }
        for b in barras { b.capa.contentsScale = escala }
        needsLayout = true
    }

    // MARK: Capas superpuestas

    private func colocarSuperpuestas() {
        colocarCabezal(); colocarRecorrido(); colocarGuia(); colocarPunta()
    }

    /// Pone una capa de línea sobre el píxel de `t`; la oculta si cae fuera del área.
    private func colocarLinea(_ capa: CALayer, en t: Double?, mitad: CGFloat) {
        let x = t.map { modelo.vista.x($0) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let x, x > -Double(mitad) - 1, x < ancho + Double(mitad) + 1 {
            capa.isHidden = false
            capa.frame.origin.x = izquierdaDeLinea(x, escala: escala) - (mitad - 0.5)
        } else {
            capa.isHidden = true
        }
        CATransaction.commit()
    }

    private func colocarCabezal() {
        capaCabezal.frame.origin.y = pistas.bounds.height - altoTotal
        colocarLinea(capaCabezal, en: modelo.cabezal, mitad: 5.5)
    }

    private func colocarGuia() {
        capaGuia.frame.origin.y = pistas.bounds.height - altoTotal
        colocarLinea(capaGuia, en: guiaEn, mitad: 5.5)
    }

    private func colocarRecorrido() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        capaRecorrido.frame = CGRect(x: capaRecorrido.frame.origin.x, y: pistas.bounds.height - altoTotal,
                                     width: 1, height: altoTotal - MedidasLinea.regla)
        CATransaction.commit()
        colocarLinea(capaRecorrido, en: modelo.recorrido, mitad: 0.5)
    }

    /// La punta de `mostrarPunta`, o la del recorrido ("0:31,50 · cuadro 30") si no hay otra.
    private func colocarPunta() {
        let contenido: (t: Double, texto: String, detalle: String, arrastre: Bool)?
        if let p = puntaManual { contenido = p }
        else if let r = modelo.recorrido {
            let (texto, detalle) = textoPunta(r, vista: modelo.vista, fps: modelo.fps, pegado: nil)
            contenido = (r, texto, detalle, false)
        } else { contenido = nil }
        guard let c = contenido else { capaPunta.isHidden = true; puntaPintada = nil; return }
        let fuente1 = tipografia(12, .semibold), fuente2 = tipografia(12, .regular)
        let w1 = NSAttributedString(string: c.texto, attributes: [.font: fuente1]).size().width
        let w2 = c.detalle.isEmpty ? 0 : NSAttributedString(string: c.detalle, attributes: [.font: fuente2]).size().width
        let w = (8 + w1 + (c.detalle.isEmpty ? 0 : 6 + w2) + 8).rounded(.up)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        capaPunta.isHidden = false
        let x = min(max(CGFloat(modelo.vista.x(c.t)) - w / 2, 2), CGFloat(ancho) - w - 2)
        capaPunta.frame = CGRect(x: x.rounded(), y: pistas.bounds.height - 3 - MedidasLinea.punta, width: w, height: MedidasLinea.punta)
        if puntaPintada?.texto != c.texto || puntaPintada?.detalle != c.detalle || puntaPintada?.arrastre != c.arrastre {
            puntaPintada = (c.texto, c.detalle, c.arrastre)
            capaPunta.dibujar = { ctx, size in
                ctx.setFillColor((c.arrastre ? PaletaEditor.acento : PaletaEditor.texto).cg)
                ctx.addPath(CGPath(roundedRect: CGRect(origin: .zero, size: size), cornerWidth: 5, cornerHeight: 5, transform: nil))
                ctx.fillPath()
                let claro = c.arrastre ? NSColor.white : PaletaEditor.ventana.ns
                escribir(c.texto, x: 8, centroY: size.height / 2, fuente1, claro)
                if !c.detalle.isEmpty { escribir(c.detalle, x: 14 + w1, centroY: size.height / 2, fuente2, claro.withAlphaComponent(0.62)) }
            }
            capaPunta.setNeedsDisplay()
        }
        CATransaction.commit()
    }

    // MARK: Para las barras de 3B

    /// La línea del imán sobre todas las filas (acento, con un triángulo arriba); nil la quita.
    func mostrarGuia(en t: Double?) {
        guiaEn = t
        colocarGuia()
    }

    /// La punta de la regla (21 pt, radio 5); en acento durante un arrastre pegado.
    func mostrarPunta(en t: Double, texto: String, detalle: String, arrastre: Bool) {
        puntaManual = (t, texto, detalle, arrastre)
        colocarPunta()
    }

    func ocultarPunta() {
        puntaManual = nil
        colocarPunta()
    }

    // MARK: Mouse

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeInKeyWindow, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    /// El punto del evento en el área de barras: `x` desde su borde izquierdo, `y` desde arriba (bajo el filete).
    private func puntoEnPistas(_ e: NSEvent) -> CGPoint {
        let p = convert(e.locationInWindow, from: nil)
        return CGPoint(x: p.x - MedidasEditor.cabeceras, y: bounds.height - 1 - p.y)
    }

    private var altos: [Double] { barras.map { Double($0.alto) } }

    /// Dónde empieza la primera barra que cumple `donde`, en puntos desde arriba de la línea (con la regla); nil si no está.
    /// Lo usan las comprobaciones de `--fotografiar`.
    func arribaDe(_ donde: (BarraLinea) -> Bool) -> CGFloat? {
        guard let i = barras.firstIndex(where: donde) else { return nil }
        return MedidasLinea.regla + barras[..<i].reduce(0) { $0 + $1.alto }
    }

    /// El punto dentro de la barra `i`: `y` desde arriba de la barra.
    private func puntoEnBarra(_ i: Int, _ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x, y: p.y - MedidasLinea.regla - barras[..<i].reduce(0) { $0 + $1.alto })
    }

    private func zona(_ p: CGPoint) -> ZonaLinea {
        guard p.x >= 0, p.x <= CGFloat(ancho) else { return .nada }
        return zonaLinea(y: Double(p.y), altosBarras: altos, alturaRegla: Double(MedidasLinea.regla))
    }

    private func ponerRecorrido(_ t: Double?) { if modelo.recorrido != t { modelo.recorrido = t } }

    private func poner(_ c: CursorLinea) {
        switch c {
        case .flecha: NSCursor.arrow.set()
        case .estirar: NSCursor.resizeLeftRight.set()
        case .mano: NSCursor.openHand.set()
        case .manoCerrada: NSCursor.closedHand.set()
        case .subirBajar: NSCursor.resizeUpDown.set()
        }
    }

    /// El puntero bajo el mouse según lo que hay en la línea en ese punto.
    private func cursorBajo(_ p: CGPoint) -> CursorLinea {
        guard case .barra(let i) = zona(p) else { return .flecha }
        let q = puntoEnBarra(i, p)
        if let propio = barras[i].cursor(x: q.x, y: q.y, contexto) { return propio }
        return cursorLinea(golpe: barras[i].golpe(x: q.x, y: q.y, contexto), arrastrando: false)
    }

    /// El puntero de un gesto en curso: el que diga la barra o, si no, el de lo que se agarró.
    private func ponerCursorDeGesto() {
        if let i = barraActiva, let propio = barras[i].cursorDeGesto() { poner(propio) }
        else if let g = golpeGesto { poner(cursorLinea(golpe: g, arrastrando: true)) }
    }

    /// Avisa a las barras por cuál pasa el mouse (ninguna con nil), para que resalten lo que queda debajo.
    private func avisarPuntero(_ p: CGPoint?) {
        var nueva: Int?
        if let p, case .barra(let i) = zona(p) { nueva = i }
        if let antes = barraBajoPuntero, antes != nueva { barras[antes].punteroSobre(nil, contexto) }
        barraBajoPuntero = nueva
        if let p, let nueva { barras[nueva].punteroSobre(puntoEnBarra(nueva, p), contexto) }
    }

    override func mouseMoved(with e: NSEvent) {
        let p = puntoEnPistas(e)
        let z = zona(p)
        guard z != .nada else { ponerRecorrido(nil); avisarPuntero(nil); NSCursor.arrow.set(); return }
        ponerRecorrido(tiempoBajoPuntero(x: Double(p.x), vista: modelo.vista, duracion: modelo.eventos.duracion, fps: modelo.fps))
        avisarPuntero(p)
        poner(cursorBajo(p))
    }

    /// AppKit lo pide al reevaluar los cursor rects (tras un redibujo o un cambio de selección); sin esto
    /// devolvía el puntero a la flecha y el de estirar se veía solo a ratos.
    override func cursorUpdate(with e: NSEvent) {
        if golpeGesto != nil { ponerCursorDeGesto() }
        else { poner(cursorBajo(puntoEnPistas(e))) }
    }

    override func mouseExited(with e: NSEvent) {
        if !arrastrandoRegla, barraActiva == nil { ponerRecorrido(nil) }
        if barraActiva == nil { avisarPuntero(nil) }
        NSCursor.arrow.set()
    }

    override func mouseDown(with e: NSEvent) {
        // Las teclas del editor las atiende la vista raíz: que siga siendo la que recibe el teclado.
        var v = superview
        while let s = v, !(s is VistaRaizEditor) { v = s.superview }
        if let raiz = v { window?.makeFirstResponder(raiz) }
        let p = puntoEnPistas(e)
        ponerRecorrido(nil)
        switch zona(p) {
        case .regla:
            modelo.reproductor?.pausar()
            // Una banderita lleva el cabezal a su cuadro, sin empezar el arrastre de la regla.
            if let m = marcadorBajo(p) {
                let x = modelo.vista.x(m.t)
                modelo.cabezal = tiempoCabezalEn(x: x, vista: modelo.vista, duracion: modelo.eventos.duracion, fps: modelo.fps)
                return
            }
            arrastrandoRegla = true
            fijarCabezal(p.x)
        case .barra(let i):
            barraActiva = i
            golpeGesto = barras[i].golpe(x: p.x, y: puntoEnBarra(i, p).y, contexto)
            barras[i].ratonAbajo(e, en: puntoEnBarra(i, p), contexto)
        case .nada: break
        }
    }

    override func mouseDragged(with e: NSEvent) {
        let p = puntoEnPistas(e)
        if arrastrandoRegla { fijarCabezal(p.x) }
        else if let i = barraActiva {
            barras[i].ratonArrastrado(e, en: puntoEnBarra(i, p), contexto)
            // Se repone en cada evento: un redibujo o un cambio de selección no lo devuelve a la flecha.
            ponerCursorDeGesto()
        }
    }

    override func mouseUp(with e: NSEvent) {
        let p = puntoEnPistas(e)
        if let i = barraActiva { barras[i].ratonArriba(e, en: puntoEnBarra(i, p), contexto) }
        if arrastrandoRegla { modelo.arrastre = nil }       // vuelve al reproductor, con una sola búsqueda
        arrastrandoRegla = false
        barraActiva = nil
        golpeGesto = nil
        mouseMoved(with: e)
    }

    override func menu(for e: NSEvent) -> NSMenu? {
        let p = puntoEnPistas(e)
        if case .regla = zona(p) {
            guard let m = marcadorBajo(p) else { return nil }
            let menu = NSMenu()
            menu.autoenablesItems = false
            menu.addItem(ItemAccion(TextoMarcador.borrar) { [weak self] in self?.modelo.borrarMarcador(m.id) })
            return menu
        }
        guard case .barra(let i) = zona(p) else { return nil }
        return barras[i].menu(en: puntoEnBarra(i, p), contexto)
    }

    /// Cada banderita es un elemento propio para VoiceOver: se lee "Marcador 2, 1:05".
    /// Se guardan en `elementosMarcadores`: sin una referencia fuerte se liberan apenas se entregan y VoiceOver
    /// recibe elementos muertos (kAXErrorInvalidUIElement).
    override func accessibilityChildren() -> [Any]? {
        let base = super.accessibilityChildren() ?? []
        elementosMarcadores = modelo.marcadores.compactMap { m in
            let x = CGFloat(modelo.vista.x(m.t))
            guard x >= 0, x <= CGFloat(ancho) else { return nil }
            let e = NSAccessibilityElement()
            e.setAccessibilityRole(.image)
            e.setAccessibilityLabel(TextoMarcador.etiqueta(m))
            e.setAccessibilityParent(self)
            let marco = convert(CGRect(x: MedidasEditor.cabeceras + x - 3, y: bounds.height - MedidasLinea.regla, width: 14, height: MedidasLinea.regla), to: nil)
            e.setAccessibilityFrame(window?.convertToScreen(marco) ?? marco)
            return e
        }
        // Las marcas de las barras (cada corte): un botón que la elige, con sus acciones ("Recuperar corte").
        elementosMarcadores += marcasEnLaVista(contexto).map { marca, marco in
            let e = ElementoMarca(pulsar: marca.elegir)
            e.setAccessibilityRole(.button)
            e.setAccessibilityLabel(marca.texto)
            e.setAccessibilityParent(self)
            e.setAccessibilityFrame(window?.convertToScreen(convert(marco, to: nil)) ?? marco)
            e.setAccessibilityCustomActions(marca.acciones.map { a in
                NSAccessibilityCustomAction(name: a.nombre) { MainActor.assumeIsolated { a.hacer() }; return true }
            })
            return e
        }
        return base + elementosMarcadores
    }

    private func marcadorBajo(_ p: CGPoint) -> Marcador? {
        golpeMarcador(x: Double(p.x), marcadores: modelo.marcadores, vista: modelo.vista)
    }

    /// Un clic o arrastre en la regla: el cuadro de `vista.t(x)`; sin salirse del área visible.
    private func fijarCabezal(_ x: CGFloat) {
        let t = tiempoCabezalEn(x: min(max(Double(x), 0), ancho), vista: modelo.vista, duracion: modelo.eventos.duracion, fps: modelo.fps)
        if modelo.cabezal != t { modelo.cabezal = t }
        if modelo.arrastre != t { modelo.arrastre = t }      // decisión 7: durante el arrastre, cuadro quieto
    }

    // MARK: Lupa y desplazamiento

    /// El pellizco del trackpad: acerca o aleja alrededor del puntero.
    override func magnify(with e: NSEvent) {
        let f = 1 + Double(e.magnification)
        let t = modelo.vista.t(Double(puntoEnPistas(e).x))
        cambiarVista { $0.lupa(f, ancla: t, duracion: modelo.eventos.duracion, fps: modelo.fps) }
    }

    /// ⌃ con la rueda acerca alrededor del puntero; sin ⌃, la rueda y el desplazamiento horizontal recorren la línea de tiempo.
    override func scrollWheel(with e: NSEvent) {
        let paso: CGFloat = e.hasPreciseScrollingDeltas ? 1 : 8
        if e.modifierFlags.contains(.control) {
            let t = modelo.vista.t(Double(puntoEnPistas(e).x))
            let f = exp(Double(e.scrollingDeltaY * paso) * 0.01)
            cambiarVista { $0.lupa(f, ancla: t, duracion: modelo.eventos.duracion, fps: modelo.fps) }
        } else {
            let d = abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) ? e.scrollingDeltaX : e.scrollingDeltaY
            cambiarVista { $0.desplazar(puntos: -Double(d * paso), duracion: modelo.eventos.duracion, fps: modelo.fps) }
        }
    }

    // MARK: Muestras

    /// La línea de tiempo dibujada a `escala`, para las muestras (`ImageRenderer` no dibuja vistas de AppKit).
    func instantanea(escala nueva: CGFloat) -> CGImage? {
        escalaDeMuestra = nueva
        viewDidChangeBackingProperties()
        layoutSubtreeIfNeeded()
        layer?.sublayers?.forEach { $0.displayIfNeededRecursivo() }
        let w = Int(bounds.width * nueva), h = Int(bounds.height * nueva)
        guard let raiz = layer, w > 0, h > 0,
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: nueva, y: nueva)
        raiz.render(in: ctx)
        // Las cabeceras con controles son vistas: sin ventana sus capas no se pintan solas, así que se dibujan aparte.
        for v in subviews {
            guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { continue }
            v.cacheDisplay(in: v.bounds, to: rep)
            if let img = rep.cgImage { ctx.draw(img, in: v.frame) }
        }
        return ctx.makeImage()
    }
}

extension LineaTiempo: NSViewToolTipOwner {
    /// El globo de una marca (`ponerAyudas`).
    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        ayudas[tag] ?? ""
    }
}

/// Un elemento de accesibilidad que hace algo al pulsarlo (la marca de un corte: lo elige).
private final class ElementoMarca: NSAccessibilityElement {
    private let pulsar: @MainActor () -> Void

    init(pulsar: @escaping @MainActor () -> Void) {
        self.pulsar = pulsar
        super.init()
    }

    override func accessibilityPerformPress() -> Bool {
        MainActor.assumeIsolated { pulsar() }
        return true
    }
}

private extension CALayer {
    func displayIfNeededRecursivo() {
        displayIfNeeded()
        sublayers?.forEach { $0.displayIfNeededRecursivo() }
    }
}

// MARK: La zona en la ventana

/// `.linea-t` en la ventana del editor. Las muestras pasan la línea ya dibujada (`dibujada`, a 2x).
struct ZonaLineaDeTiempo: View {
    let modelo: ModeloEditor
    var dibujada: CGImage? = nil

    var body: some View {
        Group {
            if let dibujada { Image(decorative: dibujada, scale: 2).resizable() }
            // La pista de Música aparece y se va con la música de fondo: la línea se arma de nuevo con sus barras de ahora.
            else { LineaEnVentana(modelo: modelo).id(modelo.pistaMusicaALaVista) }
        }
        .frame(height: dibujada == nil ? nil : MedidasEditor.lineaDeTiempo)
        .frame(maxWidth: .infinity)
    }
}

/// Las barras de `barrasDelEditor`, en ese orden: un carril de Audio por cada audio grabado (`carrilesConAudio`) y la pista de
/// Música si la música de fondo está encendida. Las muestras pasan los carriles y las ondas pintadas.
@MainActor
func barrasDeLaVentana(_ m: ModeloEditor, miniaturas: OrigenMiniaturas? = nil, carriles: [Carril]? = nil,
                       ondas: OrigenOndas? = nil) -> [BarraLinea] {
    let carriles = carriles ?? carrilesConAudio(eventos: m.eventos, carpeta: m.carpeta)
    let lista = barrasDelEditor(eventos: m.eventos, proyecto: m.proyecto, carriles: carriles)
    let conMusica = lista.contains(.audio(.musica))
    return lista.compactMap { b -> BarraLinea? in
        switch b {
        case .contenido: return BarraContenido(miniaturas: miniaturas ?? .cache(m.miniaturas), modelo: m)
        case .zoom: return BarraZoom(modelo: m)
        case .tapar: return BarraTapar(modelo: m)
        case .subtitulos: return BarraSubtitulos(modelo: m)
        case .camara: return BarraCamara()
        case .audio(.musica):
            return BarraMusica(primera: carriles.isEmpty, modelo: m)
        case .audio(let carril):
            // La raya de color sigue hacia abajo si hay otro carril de Audio después: Apps bajo Voz, o la pista de Música.
            return BarraAudio(carril: carril, primera: carril == carriles.first, ondas: ondas ?? .cache(m.ondas), modelo: m,
                              unidaConLaSiguiente: carril != carriles.last || conMusica)
        }
    }
}

private struct LineaEnVentana: NSViewRepresentable {
    let modelo: ModeloEditor

    func makeNSView(context: Context) -> LineaTiempo {
        LineaTiempo(modelo: modelo, barras: barrasDeLaVentana(modelo))
    }
    func updateNSView(_ v: LineaTiempo, context: Context) {}
    /// Mide lo que ocupan sus barras: una grabación sin cámara ni audio no deja una franja vacía bajo el Zoom, y ese
    /// alto se lo llevan la vista previa y el panel de estilos. Con todas las barras son los 321 pt de siempre.
    func sizeThatFits(_ propuesta: ProposedViewSize, nsView: LineaTiempo, context: Context) -> CGSize? {
        CGSize(width: propuesta.replacingUnspecifiedDimensions().width, height: nsView.altoNecesario)
    }
}
