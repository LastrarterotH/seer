import AppKit

/// Lo que cambia un arrastre sobre el recuadro: el cuerpo mueve el centro (y deja el zoom fijo), una asa cambia el nivel.
enum CambioRecuadro: Equatable { case centro(CGPoint), nivel(Double) }

/// Lo que cambia un arrastre sobre las zonas de una tapa: una zona movida o estirada (su índice y cómo queda), o una zona
/// nueva dibujada en vacío. Los rects van normalizados a la grabación.
enum CambioZona: Equatable { case zona(Int, CGRect), nueva(CGRect) }

/// Sobre la `PreviaEditor`: la edición directa sobre el video. Aquí el recuadro del zoom elegido (el velo, el filete, las
/// cuatro asas y la pastilla) y la cámara arrastrable (una silueta que sigue al puntero). Es "tonta": recibe los rects ya
/// calculados y avisa con closures lo que hace el mouse; no lee el modelo. Dibuja con capas, como la vista, para que las muestras la incluyan.
/// Solo toma el mouse sobre el recuadro y sobre la cámara (si el punto cae en los dos, gana el recuadro): fuera deja pasar todo.
final class CapaEdicionPrevia: NSView {
    /// El recuadro de un zoom elegido: su rect normalizado 0…1 en el área de contenido, su nivel y los dos rótulos de la pastilla.
    /// `base` es el recorte sin zoom (`recorteBase`): en las proporciones de redes, el recuadro tiene la forma del cuadro.
    struct Recuadro: Equatable { var rect: CGRect; var nivel: Double; var rotulo: (nivel: String, modo: String)
        var base = recorteEntero
        static func == (a: Recuadro, b: Recuadro) -> Bool {
            a.rect == b.rect && a.nivel == b.nivel && a.rotulo.nivel == b.rotulo.nivel && a.rotulo.modo == b.rotulo.modo
                && a.base == b.base
        }
    }

    /// La escena en puntos de esta vista (origen arriba-izquierda) y el lienzo y el área de contenido del `Motor`.
    var marco = CGRect.zero { didSet { if marco != oldValue { needsLayout = true } } }
    var geometria: (lienzo: CGSize, area: CGRect)? {
        didSet { if oldValue?.lienzo != geometria?.lienzo || oldValue?.area != geometria?.area { needsLayout = true } }
    }
    var recuadro: Recuadro? { didSet { if recuadro != oldValue { needsLayout = true } } }
    /// El zoom elegido, para el valor de accesibilidad del recuadro (nivel y modo).
    var valorAccesible = ""
    var alEmpezar: (() -> Void)?
    var alCambiar: ((CambioRecuadro) -> Void)?
    var alTerminar: (() -> Void)?
    /// La cámara a la vista: su disposición en píxeles del lienzo en el instante de la vista y la forma, para saber dónde se toca.
    /// nil: no hay cámara, o está oculta.
    var camara: (disposicion: Disposicion, forma: FormaCamara)? { didSet { if !igualCamara(camara, oldValue) { needsLayout = true } } }
    /// El tamaño de la silueta del arrastre (el de la cámara en una esquina), en píxeles del lienzo.
    var tamanoSilueta = CGSize.zero
    /// Se agarró la cámara (antes del primer movimiento): el modelo elige su bloque.
    var alEmpezarCamara: (() -> Void)?
    /// Se soltó la cámara con el centro de la silueta normalizado al lienzo (puede salir de 0…1).
    var alSoltarCamara: ((CGPoint) -> Void)?
    /// Las zonas de la tapa elegida, normalizadas al área de contenido (la vista va sin zoom: son las de la grabación). nil: no
    /// hay tapa elegida a la vista. Con zonas, la capa toma el mouse en toda la escena: arrastrar en vacío dibuja otra zona.
    var zonas: [CGRect]? { didSet { if zonas != oldValue { needsLayout = true } } }
    var alEmpezarZona: (() -> Void)?
    var alCambiarZona: ((CambioZona) -> Void)?
    var alTerminarZona: (() -> Void)?
    /// "Quitar esta zona" del clic derecho, con el índice de la zona.
    var alQuitarZona: ((Int) -> Void)?
    /// La escala de los textos (la de la pantalla; las muestras la fijan).
    var escalaTexto: CGFloat = 2 { didSet { textoPastilla.contentsScale = escalaTexto } }

    private let velo = CAShapeLayer()
    private let filete = CAShapeLayer()
    private let asas = (0..<4).map { _ in CALayer() }
    private let pastilla = CALayer()
    private let textoPastilla = CATextLayer()
    private let silueta = CAShapeLayer()
    private let contornoSilueta = CAShapeLayer()      // debajo: el filete oscuro de 4 pt deja ver 1 pt a cada lado del blanco
    /// El centro de la silueta en píxeles del lienzo mientras se arrastra la cámara; nil: sin silueta. Las muestras lo fijan.
    var siluetaEn: CGPoint? { didSet { if siluetaEn != oldValue { needsLayout = true } } }

    private enum Agarre: Equatable { case cuerpo, asa(Int) }       // asas: arriba-izquierda, arriba-derecha, abajo-izquierda, abajo-derecha
    private struct Arrastre { var agarre: Agarre; var inicio: CGPoint; var centro: CGPoint; var nivel: Double; var desfase: CGPoint
        var base = recorteEntero }
    private var arrastre: Arrastre?
    private var agarrandoCamara = false

    /// Las zonas: el relleno, el contorno claro (separa del fondo), el filete y las asas, que se reusan.
    private let rellenoZonas = CAShapeLayer()
    private let contornoZonas = CAShapeLayer()
    private let fileteZonas = CAShapeLayer()
    private var asasZonas: [CALayer] = []
    /// Un arrastre sobre las zonas: la zona agarrada y cómo era (cuerpo o asa), o una zona nueva desde `inicio`. `empezado`: ya
    /// se movió (una zona nueva espera 3 pt para no crear nada con un clic).
    private enum AgarreZona: Equatable { case cuerpo(Int), asa(Int, Int), nueva }
    private struct ArrastreZona { var agarre: AgarreZona; var inicio: CGPoint; var inicioVista: CGPoint; var original: CGRect; var desfase: CGPoint; var empezado: Bool }
    private var arrastreZona: ArrastreZona?

    /// Medidas de la maqueta (`.recuadro`): filete de 1,5 pt, asas de 11 pt (radio 2, aro de 1 pt al 35 % de negro),
    /// pastilla de 22 pt a 28 pt del recuadro (adentro, a 6 pt, si el recuadro está a menos de 32 pt del borde de arriba).
    private enum Medida {
        static let filete = 1.5, asa = 11.0, altoPastilla = 22.0, subida = 28.0, cerca = 32.0, adentro = 6.0
        static let agarreAsa = 18.0     // lado del cuadro donde se agarra una asa
        static let asaZona = 9.0        // las asas de una zona, más chicas: las zonas suelen ser una línea de texto
        static let agarreAsaZona = 14.0
        static let arrastreMinimo = 3.0 // lo que hay que mover el mouse para que un arrastre en vacío dibuje una zona
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        let raiz = CALayer()
        layer = raiz
        wantsLayer = true
        autoresizingMask = [.width, .height]
        velo.fillColor = PaletaEditor.veloRecuadro.cg
        velo.fillRule = .evenOdd
        filete.fillColor = nil
        filete.strokeColor = CGColor(gray: 1, alpha: 1)
        filete.lineWidth = Medida.filete
        for a in asas {
            a.backgroundColor = CGColor(gray: 0, alpha: 0.35)
            a.cornerRadius = 3
            let blanco = CALayer()
            blanco.backgroundColor = CGColor(gray: 1, alpha: 1)
            blanco.cornerRadius = 2
            blanco.frame = CGRect(x: 1, y: 1, width: Medida.asa, height: Medida.asa)
            blanco.actions = Self.sinAnimar
            a.addSublayer(blanco)
        }
        pastilla.backgroundColor = CGColor(gray: 1, alpha: 1)
        pastilla.cornerRadius = 5
        pastilla.addSublayer(textoPastilla)
        textoPastilla.contentsScale = escalaTexto
        silueta.fillColor = PaletaEditor.rellenoSilueta.cg
        silueta.strokeColor = PaletaEditor.fileteSilueta.cg
        silueta.lineWidth = 2
        contornoSilueta.fillColor = nil
        contornoSilueta.strokeColor = PaletaEditor.contornoSilueta.cg
        contornoSilueta.lineWidth = 4
        rellenoZonas.fillColor = PaletaEditor.Tapar.zona.cg
        rellenoZonas.strokeColor = nil
        contornoZonas.fillColor = nil
        contornoZonas.strokeColor = PaletaEditor.Tapar.contorno.cg
        contornoZonas.lineWidth = 4
        fileteZonas.fillColor = nil
        fileteZonas.strokeColor = PaletaEditor.Tapar.filete.cg
        fileteZonas.lineWidth = Medida.filete
        for c in [rellenoZonas, contornoZonas, fileteZonas] { c.actions = Self.sinAnimar; c.isHidden = true; raiz.addSublayer(c) }
        let capas = [velo, filete] + asas + [pastilla, contornoSilueta, silueta]
        for c in capas + [raiz, textoPastilla] as [CALayer] { c.actions = Self.sinAnimar }
        for c in capas { c.isHidden = true; raiz.addSublayer(c) }
    }

    required init?(coder: NSCoder) { fatalError("no se usa") }

    private static let sinAnimar: [String: CAAction] = ["bounds": NSNull(), "position": NSNull(), "contents": NSNull(), "hidden": NSNull(),
                                                         "frame": NSNull(), "path": NSNull(), "opacity": NSNull(), "shadowPath": NSNull()]

    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Geometría

    private var escena: EscenaPrevia? {
        guard let g = geometria, marco.width > 0, marco.height > 0 else { return nil }
        return EscenaPrevia(marco: marco, lienzo: g.lienzo, areaContenido: g.area)
    }

    /// El recuadro en puntos de la vista, origen arriba-izquierda.
    private var rectVista: CGRect? {
        guard let e = escena, let r = recuadro else { return nil }
        return e.aVista(contenido: r.rect)
    }

    /// Un rect de arriba-izquierda al de las capas (que tienen y hacia arriba).
    private func capa(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: bounds.height - r.maxY, width: r.width, height: r.height) }
    private func capa(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: bounds.height - p.y) }

    private func esquinas(_ r: CGRect) -> [CGPoint] {
        [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY)]
    }

    /// El rect de la cámara en puntos de la vista, origen arriba-izquierda.
    private var rectCamara: CGRect? {
        guard let e = escena, let c = camara else { return nil }
        return e.aVista(lienzo: c.disposicion.rect)
    }

    private func igualCamara(_ a: (disposicion: Disposicion, forma: FormaCamara)?, _ b: (disposicion: Disposicion, forma: FormaCamara)?) -> Bool {
        a?.disposicion == b?.disposicion && a?.forma == b?.forma
    }

    /// La silueta del arrastre, centrada en `centro` (píxeles del lienzo), con la forma de la cámara.
    private func colocarSilueta() {
        guard let e = escena, let c = siluetaEn, let forma = camara?.forma, tamanoSilueta.width > 0 else { silueta.isHidden = true; contornoSilueta.isHidden = true; return }
        let r = capa(e.aVista(lienzo: CGRect(x: c.x - tamanoSilueta.width / 2, y: c.y - tamanoSilueta.height / 2,
                                             width: tamanoSilueta.width, height: tamanoSilueta.height)))
        silueta.frame = bounds
        silueta.path = forma == .circulo ? CGPath(ellipseIn: r, transform: nil)
                                          : CGPath(roundedRect: r, cornerWidth: radioCamara(forma, rect: r), cornerHeight: radioCamara(forma, rect: r), transform: nil)
        contornoSilueta.frame = bounds
        contornoSilueta.path = silueta.path
        silueta.isHidden = false
        contornoSilueta.isHidden = false
    }

    /// Las zonas en puntos de la vista, origen arriba-izquierda.
    private var zonasVista: [CGRect] {
        guard let e = escena, let z = zonas else { return [] }
        return z.map { e.aVista(contenido: $0) }
    }

    /// Una asa como las del recuadro: el aro oscuro y el cuadro blanco.
    private func asaNueva() -> CALayer {
        let a = CALayer()
        a.backgroundColor = CGColor(gray: 0, alpha: 0.35)
        a.cornerRadius = 3
        let blanco = CALayer()
        blanco.backgroundColor = CGColor(gray: 1, alpha: 1)
        blanco.cornerRadius = 2
        blanco.frame = CGRect(x: 1, y: 1, width: Medida.asaZona, height: Medida.asaZona)
        blanco.actions = Self.sinAnimar
        a.addSublayer(blanco)
        a.actions = Self.sinAnimar
        layer?.addSublayer(a)
        return a
    }

    private func colocarZonas() {
        let rects = zonasVista
        for c in [rellenoZonas, contornoZonas, fileteZonas] { c.isHidden = rects.isEmpty; c.frame = bounds }
        let relleno = CGMutablePath(), borde = CGMutablePath()
        for r in rects {
            relleno.addRect(capa(r))
            borde.addRect(capa(r).insetBy(dx: -Medida.filete / 2, dy: -Medida.filete / 2))
        }
        rellenoZonas.path = relleno
        contornoZonas.path = borde
        fileteZonas.path = borde
        let esquinasTodas = rects.flatMap(esquinas)
        while asasZonas.count < esquinasTodas.count { asasZonas.append(asaNueva()) }
        for (k, a) in asasZonas.enumerated() {
            guard k < esquinasTodas.count else { a.isHidden = true; continue }
            let c = capa(esquinasTodas[k]), lado = Medida.asaZona + 2
            a.isHidden = false
            a.frame = CGRect(x: c.x - lado / 2, y: c.y - lado / 2, width: lado, height: lado)
        }
    }

    override func layout() {
        super.layout()
        colocarSilueta()
        colocarZonas()
        guard let r = rectVista, let rec = recuadro else {
            for c in [velo, filete, pastilla] + asas { c.isHidden = true }
            window?.invalidateCursorRects(for: self)
            return
        }
        for c in [velo, filete, pastilla] + asas { c.isHidden = false }
        // El velo: toda la escena (con sus esquinas de 4 pt) menos el recuadro.
        let p = CGMutablePath()
        p.addPath(CGPath(roundedRect: capa(marco), cornerWidth: 4, cornerHeight: 4, transform: nil))
        p.addRect(capa(r))
        velo.frame = bounds
        velo.path = p
        // El filete va por fuera del borde, como el `outline` de la maqueta.
        filete.frame = bounds
        filete.path = CGPath(rect: capa(r).insetBy(dx: -Medida.filete / 2, dy: -Medida.filete / 2), transform: nil)
        for (a, e) in zip(asas, esquinas(r)) {
            let c = capa(e)
            a.frame = CGRect(x: c.x - (Medida.asa + 2) / 2, y: c.y - (Medida.asa + 2) / 2, width: Medida.asa + 2, height: Medida.asa + 2)
        }
        colocarPastilla(rec, r)
        window?.invalidateCursorRects(for: self)
    }

    /// El nivel en semibold y el modo en gris, con 9 pt a los lados.
    private func colocarPastilla(_ rec: Recuadro, _ r: CGRect) {
        let t = NSMutableAttributedString(string: rec.rotulo.nivel, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold), .foregroundColor: PaletaEditor.texto.ns])
        t.append(NSAttributedString(string: "  " + rec.rotulo.modo, attributes: [
            .font: NSFont.systemFont(ofSize: 12), .foregroundColor: PaletaEditor.gris.ns]))
        // El hueco de 6 pt entre nivel y modo: dos espacios de 12 pt miden de más; se ajusta con el kern del primero.
        t.addAttribute(.kern, value: 0, range: NSRange(location: 0, length: 0))
        let tam = t.size(), ancho = ceil(tam.width), alto = ceil(tam.height)
        let dentro = r.minY - marco.minY < Medida.cerca
        let origen = dentro ? CGPoint(x: r.minX + Medida.adentro, y: r.minY + Medida.adentro)
                            : CGPoint(x: r.minX - Medida.filete, y: r.minY - Medida.subida)
        pastilla.frame = capa(CGRect(x: origen.x, y: origen.y, width: ancho + 18, height: Medida.altoPastilla))
        textoPastilla.string = t
        textoPastilla.frame = CGRect(x: 9, y: ((Medida.altoPastilla - alto) / 2).rounded(), width: ancho + 1, height: alto)
    }

    // MARK: Accesibilidad

    /// La capa no es un elemento: sus hijos son el recuadro (rol grupo, con el nivel y el modo como valor) y las cuatro asas.
    override func isAccessibilityElement() -> Bool { false }

    /// Los elementos se guardan: los clientes de accesibilidad solo los retienen de forma débil.
    private let elementosAX = ElementosAccesibles()

    override func accessibilityChildren() -> [Any]? {
        var hijos: [NSAccessibilityElement] = []
        if let c = rectCamara {
            hijos.append(elementosAX.elemento(clave: "camara", padre: self, rol: .group, etiqueta: etiquetaCamaraPrevia,
                                              marco: capa(c), ayuda: ayudaCamaraPrevia))
        }
        guard let v = rectVista else { return hijos }
        let cuerpo = elementosAX.elemento(clave: "recuadro", padre: self, rol: .group, etiqueta: etiquetaRecuadro,
                                          marco: capa(v), valor: valorAccesible)
        let nombres: [Esquina] = [.superiorIzquierda, .superiorDerecha, .inferiorIzquierda, .inferiorDerecha]
        let m = Medida.agarreAsa
        let asas = zip(esquinas(v), nombres).map { p, n in
            elementosAX.elemento(clave: "asa-\(n)", padre: self, rol: .handle, etiqueta: etiquetaAsaRecuadro(n),
                                 marco: capa(CGRect(x: p.x - m / 2, y: p.y - m / 2, width: m, height: m)))
        }
        return hijos + [cuerpo] + asas
    }

    // MARK: Mouse

    /// Solo el recuadro con sus asas y la cámara; fuera de ellos el mouse pasa a lo de abajo.
    override func hitTest(_ punto: NSPoint) -> NSView? {
        let p = arribaIzquierda(convert(punto, from: superview))
        if let r = rectVista, agarre(en: p, r) != nil { return self }
        if zonas != nil, marco.contains(p) { return self }           // con una tapa elegida, toda la escena
        return tocaLaCamara(vista: p) ? self : nil
    }

    /// La zona bajo el punto (la de más arriba si se pisan): una asa gana al cuerpo.
    private func agarreZona(en p: CGPoint) -> AgarreZona? {
        let rects = zonasVista, m = Medida.agarreAsaZona / 2
        for k in rects.indices.reversed() {
            for (i, e) in esquinas(rects[k]).enumerated() where abs(p.x - e.x) <= m && abs(p.y - e.y) <= m { return .asa(k, i) }
        }
        for k in rects.indices.reversed() where rects[k].contains(p) { return .cuerpo(k) }
        return nil
    }

    /// Clic derecho sobre una zona: "Quitar esta zona".
    override func menu(for event: NSEvent) -> NSMenu? {
        let p = arribaIzquierda(convert(event.locationInWindow, from: nil))
        guard zonas != nil, let ag = agarreZona(en: p) else { return nil }
        let k: Int
        switch ag {
        case .cuerpo(let i), .asa(let i, _): k = i
        case .nueva: return nil
        }
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(ItemAccion(L("Quitar esta zona")) { [weak self] in self?.alQuitarZona?(k) })
        return menu
    }

    private func tocaLaCamara(vista p: CGPoint) -> Bool {
        guard let e = escena, let c = camara else { return false }
        return tocaCamara(e.aLienzo(vista: p), disposicion: c.disposicion, forma: c.forma)
    }

    private func arribaIzquierda(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: bounds.height - p.y) }

    private func agarre(en p: CGPoint, _ r: CGRect) -> Agarre? {
        let m = Medida.agarreAsa / 2
        for (i, e) in esquinas(r).enumerated() where abs(p.x - e.x) <= m && abs(p.y - e.y) <= m { return .asa(i) }
        return r.contains(p) ? .cuerpo : nil
    }

    override func mouseDown(with event: NSEvent) {
        let p = arribaIzquierda(convert(event.locationInWindow, from: nil))
        if let z = zonas, let e = escena, recuadro == nil {
            let q = e.aContenido(vista: p)
            if let ag = agarreZona(en: p) {
                var original = CGRect.zero, desfase = CGPoint.zero
                switch ag {
                case .cuerpo(let k): original = z[k]
                case .asa(let k, let i):
                    original = z[k]
                    let esq = e.aContenido(vista: esquinas(zonasVista[k])[i])
                    desfase = CGPoint(x: q.x - esq.x, y: q.y - esq.y)             // la asa no salta al agarrarla
                case .nueva: break
                }
                arrastreZona = ArrastreZona(agarre: ag, inicio: q, inicioVista: p, original: original, desfase: desfase, empezado: true)
                alEmpezarZona?()
                if case .cuerpo = ag { NSCursor.closedHand.set() }
                return
            }
            if !tocaLaCamara(vista: p) {
                arrastreZona = ArrastreZona(agarre: .nueva, inicio: q, inicioVista: p, original: .zero, desfase: .zero, empezado: false)
                return
            }
        }
        guard let e = escena, let r = recuadro, let v = rectVista, let ag = agarre(en: p, v) else {
            // No es del recuadro: si es de la cámara, se agarra (la silueta aparece con el primer movimiento).
            if tocaLaCamara(vista: p) {
                agarrandoCamara = true
                alEmpezarCamara?()
                NSCursor.closedHand.set()
            }
            return
        }
        let inicio = e.aContenido(vista: p)
        var desfase = CGPoint.zero
        if case .asa(let i) = ag {            // el desfase entre donde se agarró y la esquina: la asa no salta
            let esq = e.aContenido(vista: esquinas(v)[i])
            desfase = CGPoint(x: inicio.x - esq.x, y: inicio.y - esq.y)
        }
        arrastre = Arrastre(agarre: ag, inicio: inicio, centro: CGPoint(x: r.rect.midX, y: r.rect.midY), nivel: r.nivel, desfase: desfase,
                            base: r.base)
        alEmpezar?()
        if ag == .cuerpo { NSCursor.closedHand.set() }
    }

    override func mouseDragged(with event: NSEvent) {
        if agarrandoCamara, let e = escena {
            siluetaEn = e.aLienzo(vista: arribaIzquierda(convert(event.locationInWindow, from: nil)))
            colocarSilueta()
            return
        }
        if var a = arrastreZona, let e = escena {
            let pv = arribaIzquierda(convert(event.locationInWindow, from: nil))
            let q = e.aContenido(vista: pv)
            switch a.agarre {
            case .cuerpo(let k):
                alCambiarZona?(.zona(k, zonaMovida(a.original, delta: CGPoint(x: q.x - a.inicio.x, y: q.y - a.inicio.y))))
            case .asa(let k, let i):
                alCambiarZona?(.zona(k, zonaPorEsquina(a.original, esquina: i, a: CGPoint(x: q.x - a.desfase.x, y: q.y - a.desfase.y))))
            case .nueva:
                if !a.empezado {
                    guard hypot(pv.x - a.inicioVista.x, pv.y - a.inicioVista.y) >= Medida.arrastreMinimo else { return }
                    a.empezado = true
                    arrastreZona = a
                    alEmpezarZona?()
                }
                if let r = zonaDibujada(desde: a.inicio, hasta: q) { alCambiarZona?(.nueva(r)) }
            }
            return
        }
        guard let a = arrastre, let e = escena else { return }
        let q = e.aContenido(vista: arribaIzquierda(convert(event.locationInWindow, from: nil)))
        switch a.agarre {
        case .cuerpo:
            alCambiar?(.centro(centroArrastrado(a.centro, delta: CGPoint(x: q.x - a.inicio.x, y: q.y - a.inicio.y), nivel: a.nivel,
                                                base: a.base)))
        case .asa:
            alCambiar?(.nivel(nivelPorEsquina(centro: a.centro, esquina: CGPoint(x: q.x - a.desfase.x, y: q.y - a.desfase.y),
                                              base: a.base)))
        }
    }

    override func mouseUp(with event: NSEvent) {
        if agarrandoCamara {
            agarrandoCamara = false
            let centro = siluetaEn
            siluetaEn = nil
            silueta.isHidden = true
            contornoSilueta.isHidden = true
            if let c = centro, let l = geometria?.lienzo, l.width > 0, l.height > 0 {
                alSoltarCamara?(CGPoint(x: c.x / l.width, y: c.y / l.height))
            }
            window?.invalidateCursorRects(for: self)
            return
        }
        if let a = arrastreZona {
            arrastreZona = nil
            if a.empezado { alTerminarZona?() }
            window?.invalidateCursorRects(for: self)
            return
        }
        guard arrastre != nil else { return }
        arrastre = nil
        alTerminar?()
        window?.invalidateCursorRects(for: self)
    }

    /// Mover en el cuerpo (la mano) y las diagonales en las asas.
    override func resetCursorRects() {
        // Con una tapa elegida: la cruz en toda la escena (arrastrar dibuja una zona), la mano sobre cada zona y las diagonales
        // en sus asas. Los rects que se agregan después mandan sobre los de antes.
        if zonas != nil {
            addCursorRect(capa(marco).intersection(bounds), cursor: .crosshair)
            if let c = rectCamara { addCursorRect(capa(c).intersection(bounds), cursor: .openHand) }
            let posiciones: [NSCursor.FrameResizePosition] = [.topLeft, .topRight, .bottomLeft, .bottomRight]
            let m = Medida.agarreAsaZona
            for r in zonasVista {
                addCursorRect(capa(r).intersection(bounds), cursor: .openHand)
                for (e, pos) in zip(esquinas(r), posiciones) {
                    let c = capa(e)
                    addCursorRect(CGRect(x: c.x - m / 2, y: c.y - m / 2, width: m, height: m).intersection(bounds),
                                  cursor: NSCursor.frameResize(position: pos, directions: .all))
                }
            }
            return
        }
        if let c = rectCamara { addCursorRect(capa(c).intersection(bounds), cursor: .openHand) }
        guard let v = rectVista else { return }
        addCursorRect(capa(v).intersection(bounds), cursor: .openHand)
        let posiciones: [NSCursor.FrameResizePosition] = [.topLeft, .topRight, .bottomLeft, .bottomRight]
        let m = Medida.agarreAsa
        for (e, pos) in zip(esquinas(v), posiciones) {
            let c = capa(e)
            addCursorRect(CGRect(x: c.x - m / 2, y: c.y - m / 2, width: m, height: m).intersection(bounds),
                          cursor: NSCursor.frameResize(position: pos, directions: .all))
        }
    }
}

extension ModeloEditor {
    /// Un paso de un arrastre sobre las zonas de la tapa elegida, dentro del gesto que abrió `mouseDown`. Cada paso parte del
    /// proyecto de antes del gesto: una zona nueva se suma una sola vez.
    func arrastrarZona(_ cambio: CambioZona) {
        guard hayGesto, case .tapar(let i)? = seleccion, proyecto.bloquesTapar.indices.contains(i) else { return }
        switch cambio {
        case .zona(let k, let r): enGesto { $0.cambiarZonaTapar(i, zona: k, a: r) }
        case .nueva(let r): enGesto { $0.agregarZonaTapar(i, r) }
        }
    }
}

extension ModeloEditor {
    /// Un paso de un arrastre del recuadro, dentro del gesto que abrió `mouseDown`. El cuerpo deja el zoom fijo en el centro
    /// nuevo; una asa cambia solo el nivel. El zoom queda `.tocado`.
    func arrastrarRecuadro(_ cambio: CambioRecuadro) {
        guard hayGesto, case .zoom(let i)? = seleccion, proyecto.zooms.indices.contains(i) else { return }
        switch cambio {
        case .centro(let c): enGesto { $0.cambiarZoom(i, modo: .fijo(centro: c)) }
        case .nivel(let n): enGesto { $0.cambiarZoom(i, nivel: n) }
        }
    }
}

extension ModeloEditor {
    /// Se agarró la cámara: queda elegido el bloque que va a cambiar (el elegido, o el que está bajo el cabezal), y la barra
    /// Cámara lo resalta. La selección no es un paso de deshacer.
    func empezarArrastreCamara() {
        if let i = bloqueCamaraParaArrastre(seleccion: seleccion, cabezal: cabezal, camara: proyecto.camara) { seleccion = .camara(i) }
    }

    /// Se soltó la cámara con el centro de la silueta (normalizado al lienzo): el bloque va a la posición que dice la decisión 8,
    /// en un solo paso de deshacer, con su aviso.
    func soltarCamara(centro: CGPoint) {
        guard let i = bloqueCamaraParaArrastre(seleccion: seleccion, cabezal: cabezal, camara: proyecto.camara) else { return }
        seleccion = .camara(i)
        cambiarPosicionCamara(i, posicionAlSoltar(centro))
    }
}
