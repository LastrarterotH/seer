import SwiftUI
import AppKit

// La barra Contenido (diseño 3.4): los pedazos del video con miniaturas, cortes, velocidad, el imán y el menú. Es de
// `BarraLinea`: `LineaTiempo` le fija el marco y le pasa el mouse. Toda conversión entre puntos y tiempo usa
// `VistaLinea.x` y `VistaLinea.t`; los golpes, `golpePedazos` y `costuraBajo`; el imán, `anclas` y `pegar`. Las reglas puras
// (las celdas de miniaturas, las costuras, las operaciones de edición) viven en Nucleo. La línea muestra el video final
// (decisión 1 de 1.2): lo cortado no ocupa lugar y cada unión es una costura con su marca.

/// De dónde salen las miniaturas: la caché de la grabación, o imágenes pintadas (las muestras).
struct OrigenMiniaturas {
    /// La imagen del cuadro, si ya está (memoria o disco). Nunca genera.
    var imagen: (_ cuadro: Int, _ fps: Int) -> CGImage?
    /// Pide las que faltan; avisa cuadro a cuadro, desde otro hilo.
    var pedir: (_ cuadros: [Int], _ fps: Int, _ tolerancia: Double, _ listo: @escaping (Int) -> Void) -> Void

    static func cache(_ c: CacheMiniaturas) -> OrigenMiniaturas {
        OrigenMiniaturas(imagen: { c.imagen(cuadro: $0, fps: $1) }, pedir: { c.pedir($0, fps: $1, tolerancia: $2, listo: $3) })
    }

    static func pintadas(_ f: @escaping (_ cuadro: Int, _ fps: Int) -> CGImage?) -> OrigenMiniaturas {
        OrigenMiniaturas(imagen: f, pedir: { _, _, _, _ in })
    }
}

/// Lo que la barra pinta, copiado del modelo: el dibujo no lee nada más.
private struct PinturaContenido {
    var pedazos: [Pedazo]
    var costuras: [Costura]
    var vista: VistaLinea
    var elegido: Int?
    var rango: (inicio: Double, fin: Double)?
    var celdas: [(celda: CeldaMiniatura, imagen: CGImage?)]
}

@MainActor
final class BarraContenido: BarraLinea {
    let alto: CGFloat = 68
    let titulo = L("Contenido"), subtitulo = L("Cortes y velocidad")
    let tono = PaletaEditor.Tono.contenido.cg
    let capa: CALayer = CapaDibujada()
    /// Con el botón "Acortar silencios" (nil en las muestras, que no tienen modelo de verdad).
    let cabecera: NSView?

    private let miniaturas: OrigenMiniaturas
    private var ultimoContexto: ContextoLinea?
    private var ultimosPedidos: [Int] = []
    private var refrescoProgramado = false
    private var gesto: Gesto?

    /// Medidas de la maqueta: un pedazo deja 7 pt arriba y abajo.
    private let margenVertical: CGFloat = 7

    init(miniaturas: OrigenMiniaturas, modelo: ModeloEditor? = nil) {
        self.miniaturas = miniaturas
        cabecera = modelo.map { CabeceraContenido(modelo: $0) }
    }

    // MARK: Dibujo

    func redibujar(_ c: ContextoLinea) {
        ultimoContexto = c
        guard let capa = capa as? CapaDibujada else { return }
        let m = c.modelo
        var elegido: Int?
        if case .pedazo(let i) = m.seleccion { elegido = i }
        let celdas = celdasMiniatura(vista: c.vista, alto: Double(alto - 2 * margenVertical), duracion: c.duracion, fps: c.fps)
        let pintura = PinturaContenido(
            pedazos: m.proyecto.contenido, costuras: costurasDe(m), vista: c.vista, elegido: elegido,
            rango: m.rango.flatMap { $0.barra == .contenido ? ($0.inicio, $0.fin) : nil },
            celdas: celdas.map { ($0, miniaturas.imagen($0.cuadro, c.fps)) })
        pedirLasQueFaltan(pintura, c)
        capa.dibujar = { [alto, margenVertical] ctx, size in
            pintarContenido(ctx, size: size, alto: alto, margen: margenVertical, pintura)
        }
        capa.setNeedsDisplay()
    }

    /// Solo las de la porción visible, y solo si el pedido es distinto del anterior. La caché reemplaza lo que no empezó.
    private func pedirLasQueFaltan(_ p: PinturaContenido, _ c: ContextoLinea) {
        var faltan: [Int] = []
        for x in p.celdas where x.imagen == nil && !faltan.contains(x.celda.cuadro) { faltan.append(x.celda.cuadro) }
        guard faltan != ultimosPedidos else { return }
        ultimosPedidos = faltan
        guard !faltan.isEmpty else { return }
        // La celda de caché dura lo mismo que media celda de pantalla: con un cuarto de ella de tolerancia (y al menos medio
        // cuadro) el generador toma el cuadro clave más cercano sin decodificar de más.
        let q = celdaMiniatura(segundosPorMiniatura: Double(alto - 2 * margenVertical) * 1.6 / c.vista.pps / 2, fps: c.fps)
        let tolerancia = max(toleranciaMedioCuadro(fps: c.fps), q / 4)
        miniaturas.pedir(faltan, c.fps, tolerancia) { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.refrescar() } }
        }
    }

    /// Llegó una miniatura: se vuelve a pintar, juntando las que lleguen en 50 ms.
    private func refrescar() {
        guard !refrescoProgramado else { return }
        refrescoProgramado = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.refrescoProgramado = false
                if let c = self.ultimoContexto { self.redibujar(c) }
            }
        }
    }

    // MARK: Mouse

    private enum Modo { case clic, limite(Int), recorte(inicio: Bool), rango }

    /// Un gesto del mouse: se abre en `ratonAbajo` (`empezarGesto`) y se cierra en `ratonArriba`. Las anclas del imán se
    /// calculan una vez, con el cabezal de ese momento. `vista` es la del comienzo: arrastrar un recorte cambia el mapa en
    /// cada paso (lo de después se corre), y medir el puntero con la vista nueva haría que el corte siguiera creciendo sin
    /// mover el mouse. `costura` es la marca bajo el clic: si no hay arrastre, el clic la elige.
    private struct Gesto {
        var golpe: GolpeBarra
        var costura: Costura?
        var vista: VistaLinea
        var x0: CGFloat
        var t0: Double
        var modo = Modo.clic
        var anclas: [Ancla]
        var elegido: Int?
        var cantidad: Int
    }

    func golpe(x: CGFloat, y: CGFloat, _ c: ContextoLinea) -> GolpeBarra {
        golpePedazos(x: Double(x), pedazos: c.modelo.proyecto.contenido, vista: c.vista)
    }

    /// Las costuras del contenido de ahora, con los índices de la selección.
    private func costurasDe(_ m: ModeloEditor) -> [Costura] { costuras(contenido: m.proyecto.contenido, mapa: m.mapa) }

    /// La costura cuya marca está bajo el puntero, si hay (`p.y` desde arriba de la barra): sobre la pastilla de la tijera
    /// se toca la pastilla entera, no solo su centro.
    private func costura(en p: CGPoint, _ c: ContextoLinea) -> Costura? {
        let todas = costurasDe(c.modelo)
        let umbral = umbralCostura(y: Double(p.y), arribaPastilla: Double(margenVertical - subePastillaCostura))
        return costuraBajo(x: Double(p.x), costuras: todas, vista: c.vista, umbral: umbral).map { todas[$0] }
    }

    func ratonAbajo(_ e: NSEvent, en p: CGPoint, _ c: ContextoLinea) {
        let m = c.modelo
        let g = golpe(x: p.x, y: p.y, c)
        let costura = costura(en: p, c)
        if e.clickCount >= 2 {                       // doble clic en la marca de un corte: lo recupera entero
            gesto = nil
            if let costura { m.recuperarCorte(costura) }
            return
        }
        m.reproductor?.pausar()
        var limite: Int?
        if case .limite(let i) = g { limite = i }
        m.empezarGesto()
        var elegido: Int?
        if case .pedazo(let i) = m.seleccion { elegido = i }
        gesto = Gesto(golpe: g, costura: costura, vista: c.vista, x0: p.x, t0: c.vista.t(Double(p.x)),
                      anclas: anclas(proyecto: m.proyecto, clics: m.eventos.clics, cabezal: m.cabezal, excluirLimite: limite),
                      elegido: elegido, cantidad: m.proyecto.contenido.count)
    }

    /// Un deshacer, un rehacer, una tecla o el menú cierran el gesto por fuera en mitad de un arrastre: lo que queda del
    /// arrastre no hace nada (cada `enGesto` sin gesto sería un paso de deshacer suelto). Limpia la guía, la punta y el cuadro quieto.
    private func gestoCerradoPorFuera(_ c: ContextoLinea) -> Bool {
        guard gesto != nil, !c.modelo.hayGesto else { return false }
        gesto = nil
        c.modelo.arrastre = nil
        c.linea?.mostrarGuia(en: nil)
        c.linea?.ocultarPunta()
        return true
    }

    func ratonArrastrado(_ e: NSEvent, en p: CGPoint, _ c: ContextoLinea) {
        if gestoCerradoPorFuera(c) { return }
        guard var g = gesto else { return }
        let m = c.modelo
        if case .clic = g.modo {
            guard abs(p.x - g.x0) >= 3 else { return }          // el arrastre empieza a los 3 pt
            switch g.golpe {
            case .limite(let i): g.modo = .limite(i)
            case .recorteInicio: g.modo = .recorte(inicio: true)
            case .recorteFinal: g.modo = .recorte(inicio: false)
            case .pedazo:                                       // decisión 27: el cuerpo marca un rango
                g.modo = .rango
                m.seleccion = nil
                m.rango = nil
            case .nada, .bloque, .borde: return
            }
            gesto = g
        }
        let t = g.vista.t(Double(p.x))
        let activo = m.iman && !e.modifierFlags.contains(.command)       // ⌘ apaga el imán solo en este arrastre
        let umbral = 8 / g.vista.pps                                      // decisión 1: 8 pt en pantalla
        func pegado(_ t: Double) -> Pegado { pegar(t, anclas: g.anclas, umbral: umbral, fps: c.fps, activo: activo) }
        switch g.modo {
        case .clic: break
        case .limite(let i):
            // El límite sigue al puntero en el video final, también sobre un corte vecino (que así se recupera de a poco).
            let s = pegado(tiempoDeLimite(i, x: Double(p.x), pedazos: m.proyecto.contenido, vista: g.vista))
            m.enGesto { $0.moverLimite(i, a: s.t, fps: c.fps) }
            guard m.proyecto.contenido.indices.contains(i) else { return }
            mostrar(en: m.proyecto.contenido[i].fin, pedido: s, c)
        case .recorte(let inicio):
            let s = pegado(t)
            m.enGesto { if inicio { $0.recortarComienzo(hasta: s.t, fps: c.fps) } else { $0.recortarFinal(desde: s.t, fps: c.fps) } }
            let pedazos = m.proyecto.contenido
            // El pedazo cortado del borde puede aparecer o desaparecer: el elegido sigue siendo el mismo.
            if let e = g.elegido { m.seleccion = seleccionTrasCambio(inicio ? e + pedazos.count - g.cantidad : e, contenido: pedazos).map(Seleccion.pedazo) }
            let borde = inicio ? (pedazos.first.flatMap { $0.cortado ? $0.fin : nil } ?? 0)
                               : (pedazos.last.flatMap { $0.cortado ? $0.inicio : nil } ?? c.duracion)
            mostrar(en: borde, pedido: s, c, prefijo: inicio ? L("Empieza") : L("Termina"))
        case .rango:
            let a = pegado(min(g.t0, t)), b = pegado(max(g.t0, t))
            let ra = min(max(a.t, 0), c.duracion), rb = min(max(b.t, 0), c.duracion)
            m.rango = RangoMarcado(barra: .contenido, inicio: ra, fin: rb)
            let alIzquierda = t < g.t0
            let ancla = (alIzquierda ? a : b).ancla
            let borde = alIzquierda ? ra : rb
            c.linea?.mostrarGuia(en: ancla == nil ? nil : borde)
            let punta = textoDesdeHasta(ra, rb, vista: c.vista)                    // en el video final, como la regla
            c.linea?.mostrarPunta(en: borde, texto: punta.texto, detalle: punta.detalle, arrastre: ancla != nil)
            m.arrastre = borde
        }
    }

    /// La guía y la punta de un límite o un recorte; decisión 7: la vista previa muestra el cuadro quieto del borde.
    private func mostrar(en t: Double, pedido s: Pegado, _ c: ContextoLinea, prefijo: String? = nil) {
        let pegado = s.ancla != nil && abs(s.t - t) < 1e-6          // un tope del pedazo mínimo desengancha el imán
        let (texto, detalle) = textoPunta(t, vista: c.vista, fps: c.fps, pegado: pegado ? s.ancla : nil, prefijo: prefijo)
        c.linea?.mostrarGuia(en: pegado ? t : nil)
        c.linea?.mostrarPunta(en: t, texto: texto, detalle: detalle, arrastre: pegado)
        c.modelo.arrastre = t
    }

    func ratonArriba(_ e: NSEvent, en p: CGPoint, _ c: ContextoLinea) {
        if gestoCerradoPorFuera(c) { return }
        guard let g = gesto else { return }
        gesto = nil
        let m = c.modelo
        m.terminarGesto()                                            // un solo paso de deshacer; la vista previa se rearma
        m.arrastre = nil
        c.linea?.mostrarGuia(en: nil)
        c.linea?.ocultarPunta()
        switch g.modo {
        case .clic:
            // Un clic en la marca de un corte lo elige (la fila muestra "Recuperar") y deja el cabezal en la unión.
            if let costura = g.costura, let primero = costura.pedazos.first, m.proyecto.contenido.indices.contains(primero) {
                m.seleccion = .pedazo(primero)
                m.rango = nil
                let t = tiempoCabezalEn(x: c.vista.xFinal(costura.tFinal), vista: c.vista, duracion: c.duracion, fps: c.fps)
                if m.cabezal != t { m.cabezal = t }
                return
            }
            let t = tiempoCabezalEn(x: min(max(Double(p.x), 0), c.vista.ancho), vista: c.vista, duracion: c.duracion, fps: c.fps)
            switch g.golpe {
            case .pedazo(let i):
                m.seleccion = .pedazo(i)
                m.rango = nil
            case .nada:
                m.seleccion = nil
                m.rango = nil
            default: break                                           // un borde sin arrastre solo mueve el cabezal
            }
            if g.golpe != .nada, m.cabezal != t { m.cabezal = t }
        case .rango:
            if let r = m.rango, r.fin - r.inicio < 1 / Double(c.fps) - 1e-9 { m.rango = nil }   // menos de un cuadro no queda
        case .limite, .recorte: break
        }
    }

    /// El pedazo bajo `x` (`pedazoBajo`, del núcleo).
    private func indice(en x: CGFloat, _ c: ContextoLinea) -> Int? {
        pedazoBajo(x: Double(x), pedazos: c.modelo.proyecto.contenido, vista: c.vista)
    }

    // MARK: Menú

    func menu(en p: CGPoint, _ c: ContextoLinea) -> NSMenu? {
        let m = c.modelo
        if let r = m.rango, r.barra == .contenido, rangoBajo(x: Double(p.x), inicio: r.inicio, fin: r.fin, vista: c.vista) {
            return menuDelRango(r, m)
        }
        if let costura = costura(en: p, c), let primero = costura.pedazos.first,
           m.proyecto.contenido.indices.contains(primero) {
            m.seleccion = .pedazo(primero)                           // el menú es de ese corte: que se vea cuál
            m.rango = nil
            let menu = NSMenu()
            menu.autoenablesItems = false
            menu.addItem(ItemAccion(L("Recuperar corte")) { m.recuperarCorte(costura) })
            return menu
        }
        guard let i = indice(en: p.x, c) else { return nil }
        m.seleccion = .pedazo(i)                                     // el menú es de un pedazo: que se vea cuál
        m.rango = nil
        return menuDelPedazo(i, tiempo: tiempoBajoPuntero(x: Double(p.x), vista: c.vista, duracion: c.duracion, fps: c.fps), m)
    }

    private func menuDelPedazo(_ i: Int, tiempo: Double?, _ m: ModeloEditor) -> NSMenu {
        let p = m.proyecto.contenido[i]
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(ItemAccion(L("Dividir aquí"), activo: tiempo != nil) { if let tiempo { m.dividirAqui(tiempo) } })
        menu.addItem(ItemAccion(p.cortado ? L("Recuperar") : L("Cortar")) { m.cortarORecuperar(i) })
        menu.addItem(.separator())
        // Un pedazo cortado no sale en el video final: su velocidad se apaga, como en la fila de ajustes.
        let velocidad = submenu(L("Velocidad"), velocidadesRapidas.map { v in
            ItemAccion(formatoVelocidad(v), marcado: abs(p.velocidad - v) < 1e-9) { m.cambiarVelocidad(pedazo: i, v) }
        })
        velocidad.isEnabled = !p.cortado
        menu.addItem(velocidad)
        // El sonido solo importa si el pedazo va más rápido o más lento que lo normal y sale en el video final.
        let sonido = submenu(L("Sonido"), [
            ItemAccion(L("Acelerado"), marcado: p.suena) { m.cambiarSonido(pedazo: i, .acelerado) },
            ItemAccion(L("En silencio"), marcado: !p.suena) { m.cambiarSonido(pedazo: i, .silencio) },
        ])
        sonido.isEnabled = p.velocidad != 1 && !p.cortado
        menu.addItem(sonido)
        return menu
    }

    private func menuDelRango(_ r: RangoMarcado, _ m: ModeloEditor) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(ItemAccion(L("Cortar el rango")) { m.cortarRangoMarcado() })
        menu.addItem(submenu(L("Velocidad"), velocidadesRapidas.map { v in
            ItemAccion(formatoVelocidad(v)) { m.cambiarVelocidadDelRango(v) }
        }))
        return menu
    }

    // MARK: Ayuda

    /// La marca de cada corte: el globo "Corte de 3,20 s" y, para VoiceOver, un botón que lo elige con la acción
    /// "Recuperar corte".
    func marcasConAyuda(_ c: ContextoLinea) -> [MarcaConAyuda] {
        let m = c.modelo
        return costurasDe(m).compactMap { costura in
            guard let primero = costura.pedazos.first else { return nil }
            return MarcaConAyuda(
                x: CGFloat(c.vista.xFinal(costura.tFinal)), ancho: 12, texto: textoCostura(costura),
                elegir: { m.seleccion = .pedazo(primero); m.rango = nil },
                acciones: [(L("Recuperar corte"), { m.recuperarCorte(costura) })])
        }
    }

    private func submenu(_ titulo: String, _ items: [ItemAccion]) -> NSMenuItem {
        let it = NSMenuItem(title: titulo, action: nil, keyEquivalent: "")
        let sub = NSMenu(title: titulo)
        sub.autoenablesItems = false
        items.forEach(sub.addItem)
        it.submenu = sub
        return it
    }
}

/// Un ítem de menú que corre un bloque.
@MainActor
final class ItemAccion: NSMenuItem {
    private let bloque: () -> Void

    init(_ titulo: String, marcado: Bool = false, activo: Bool = true, _ bloque: @escaping () -> Void) {
        self.bloque = bloque
        super.init(title: titulo, action: #selector(ejecutar), keyEquivalent: "")
        target = self
        state = marcado ? .on : .off
        isEnabled = activo
    }

    required init(coder: NSCoder) { fatalError("no se usa") }

    @objc private func ejecutar() { bloque() }
}

// MARK: Edición que usan el menú y las teclas

extension ModeloEditor {
    /// Aplica un cambio que puede partir o unir pedazos y deja elegido el que empieza donde empezaba el elegido (decisión 13:
    /// la selección es un índice, y cambia de lugar si se parte algo antes).
    func cambiarConservandoElegido(_ cambio: (inout Proyecto) -> Void) {
        var inicio: Double?
        if case .pedazo(let i) = seleccion, proyecto.contenido.indices.contains(i) { inicio = proyecto.contenido[i].inicio }
        cambiar(cambio)
        guard let inicio else { return }
        seleccion = proyecto.contenido.firstIndex { $0.inicio - 1e-9 <= inicio && inicio < $0.fin - 1e-9 }.map(Seleccion.pedazo)
    }

    func dividirAqui(_ t: Double) {
        var dividido = false
        cambiarConservandoElegido { dividido = $0.dividir(en: t, fps: fps) }
        avisar(dividido ? .dividido(t) : .yaDividido)
    }

    func alternarCorte(_ i: Int) {
        guard proyecto.contenido.indices.contains(i) else { return }
        cambiar { $0.alternarCorte(i) }
        avisar(proyecto.contenido.indices.contains(i) && proyecto.contenido[i].cortado ? .cortado : .recuperado)
    }

    /// Cortar o Recuperar el pedazo i (la fila, ⌫ y el menú): uno cortado se recupera con toda su costura, en un paso de
    /// deshacer, igual que desde la marca; si no, `alternarCorte`.
    func cortarORecuperar(_ i: Int) {
        if let c = costuraDe(i, contenido: proyecto.contenido, mapa: mapa) { recuperarCorte(c) } else { alternarCorte(i) }
    }

    /// "Recuperar corte" de una costura: con un pedazo es Recuperar ese pedazo (`alternarCorte`); con varios, todos en un
    /// solo paso de deshacer. Una costura que ya no está (el contenido cambió después de armar el menú o el elemento de
    /// VoiceOver) no hace nada: sus índices podrían ser de otros pedazos.
    func recuperarCorte(_ c: Costura) {
        guard costuras(contenido: proyecto.contenido, mapa: mapa).contains(c), let primero = c.pedazos.first else { return }
        if c.pedazos.count == 1 { alternarCorte(primero); return }
        cambiar { $0.recuperar(c) }
        avisar(.recuperado)
    }

    func cambiarVelocidad(pedazo i: Int, _ v: Double) { cambiar { $0.cambiarVelocidad(i, v) } }

    func cambiarSonido(pedazo i: Int, _ s: SonidoPedazo) { cambiar { $0.cambiarSonido(i, s) } }

    func cortarRangoMarcado() {
        guard let r = rango else { return }
        cortarElRango(r)
    }

    func cambiarVelocidadDelRango(_ v: Double) {
        guard let r = rango, r.barra == .contenido else { return }
        cambiarConservandoElegido { $0.velocidadRango(desde: r.inicio, hasta: r.fin, v, fps: fps) }
        avisar(.rangoVelocidad(v))
    }
}

// MARK: Dibujo de la maqueta (`dibujarContenido` y el rango de `dibujarLinea`)

func redondo(_ r: CGRect, _ radio: CGFloat) -> CGPath {
    let k = max(0, min(radio, r.width / 2, r.height / 2))
    return CGPath(roundedRect: r, cornerWidth: k, cornerHeight: k, transform: nil)
}

func anchoDeTexto(_ s: String, _ f: NSFont) -> CGFloat {
    NSAttributedString(string: s, attributes: [.font: f]).size().width
}

private func pintarContenido(_ ctx: CGContext, size: CGSize, alto: CGFloat, margen: CGFloat, _ p: PinturaContenido) {
    rellenar(ctx, PaletaEditor.carril, CGRect(origin: .zero, size: size))
    rellenar(ctx, PaletaEditor.linea, CGRect(x: 0, y: 0, width: size.width, height: 1))
    let y0 = margen, h = alto - 2 * margen
    for (i, pz) in p.pedazos.enumerated() {
        let xa = CGFloat(p.vista.x(pz.inicio)) + 1, xb = CGFloat(p.vista.x(pz.fin)) - 1
        guard xb > 0, xa < size.width, xb - xa >= 1 else { continue }
        let w = xb - xa
        let marco = CGRect(x: xa, y: y0, width: w, height: h)
        ctx.saveGState()
        ctx.addPath(redondo(marco, 6))
        ctx.clip()
        rellenar(ctx, PaletaEditor.Contenido.f, marco)
        for x in p.celdas {
            let tx = CGFloat(x.celda.x), tw = CGFloat(x.celda.ancho)
            guard tx + tw > xa, tx < xb else { continue }
            if let img = x.imagen { pintarMiniatura(ctx, img, CGRect(x: tx, y: y0, width: tw, height: h)) }
            ctx.setFillColor(CGColor(gray: 0, alpha: 0.08))
            ctx.fill(CGRect(x: tx + tw - 1, y: y0, width: 1, height: h))
        }
        if pz.cortado {
            rellenar(ctx, PaletaEditor.velo, marco)
            ctx.setStrokeColor(PaletaEditor.rayado.cg)
            ctx.setLineWidth(1)
            var x = xa - h
            while x < xb { ctx.move(to: CGPoint(x: x, y: y0 + h)); ctx.addLine(to: CGPoint(x: x + h, y: y0)); x += 7 }
            ctx.strokePath()
        }
        if pz.velocidad != 1 { rellenar(ctx, PaletaEditor.Contenido.pill, CGRect(x: xa, y: y0 + h - 3, width: w, height: 3)) }
        ctx.restoreGState()
        // El filete (punteado si está cortado).
        ctx.addPath(redondo(marco.insetBy(dx: 0.5, dy: 0.5), 6))
        ctx.setStrokeColor(PaletaEditor.Contenido.l.cg)
        ctx.setLineWidth(1)
        if pz.cortado { ctx.setLineDash(phase: 0, lengths: [3, 3]) }
        ctx.strokePath()
        ctx.setLineDash(phase: 0, lengths: [])
        etiquetas(ctx, pz, marco: marco, anchoVisible: min(xb, size.width) - max(xa, 0), izquierda: max(xa, 0), y0: y0)
        if p.elegido == i { marcoDeBloque(ctx, marco, radio: 6) }
    }
    for c in p.costuras {
        let x = CGFloat(p.vista.xFinal(c.tFinal))
        guard x > -10, x < size.width + 10 else { continue }
        pintarCostura(ctx, x: x, y0: y0, h: h, elegida: p.elegido.map { c.pedazos.contains($0) } ?? false)
    }
    if let r = p.rango { pintarRango(ctx, r, p.vista, size: size) }
}

/// Cuánto sube la pastilla de la tijera por encima de los pedazos.
private let subePastillaCostura: CGFloat = 4

/// La marca de un corte: una línea de 2 pt a todo el alto de los pedazos y, arriba, una pastilla de 18 × 14 con una tijera
/// (`pastillaCostura`; las mismas medidas deciden dónde se la toca).
/// En el tono de las pastillas de Contenido (en acento si el corte está elegido) y del mismo tamaño con cualquier lupa,
/// así se encuentra aunque todo esté a la vista.
private func pintarCostura(_ ctx: CGContext, x: CGFloat, y0: CGFloat, h: CGFloat, elegida: Bool) {
    let color = elegida ? PaletaEditor.acento : PaletaEditor.Contenido.pill
    let xc = x.rounded()
    rellenar(ctx, color, CGRect(x: xc - 1, y: y0, width: 2, height: h))
    let pastilla = CGRect(x: xc - CGFloat(pastillaCostura.ancho) / 2, y: y0 - subePastillaCostura,
                          width: CGFloat(pastillaCostura.ancho), height: CGFloat(pastillaCostura.alto))
    ctx.addPath(redondo(pastilla, 4))
    ctx.setFillColor(color.cg)
    ctx.fillPath()
    // La tijera, abierta hacia arriba: dos ojos abajo y dos hojas que se cruzan (el contexto va con y hacia abajo).
    let cx = pastilla.midX, cy = pastilla.midY
    ctx.saveGState()
    ctx.setStrokeColor(PaletaEditor.Contenido.pillT.cg)
    ctx.setLineWidth(1.1)
    ctx.setLineCap(.round)
    for lado in [-1.0, 1.0] as [CGFloat] {                 // un solo trazo: `strokeEllipse` borraría el camino armado
        ctx.addEllipse(in: CGRect(x: cx + lado * 2.6 - 1.7, y: cy + 3 - 1.7, width: 3.4, height: 3.4))
        ctx.move(to: CGPoint(x: cx + lado * 1.5, y: cy + 1.5))
        ctx.addLine(to: CGPoint(x: cx - lado * 2.8, y: cy - 4.6))
    }
    ctx.strokePath()
    ctx.restoreGState()
}

/// La miniatura cubre su celda recortada al centro, sin deformarse (la grabación puede no ser 16:10).
private func pintarMiniatura(_ ctx: CGContext, _ img: CGImage, _ celda: CGRect) {
    let escala = max(celda.width / CGFloat(img.width), celda.height / CGFloat(img.height))
    let w = CGFloat(img.width) * escala, h = CGFloat(img.height) * escala
    ctx.saveGState()
    ctx.clip(to: celda)
    ctx.interpolationQuality = .high
    ctx.translateBy(x: celda.midX - w / 2, y: celda.midY + h / 2)       // el contexto va con y hacia abajo
    ctx.scaleBy(x: 1, y: -1)
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    ctx.restoreGState()
}

/// "Cortado" y su duración, o la pastilla de velocidad. Se recortan al pedazo.
private func etiquetas(_ ctx: CGContext, _ pz: Pedazo, marco: CGRect, anchoVisible vw: CGFloat, izquierda vx: CGFloat, y0: CGFloat) {
    ctx.saveGState()
    ctx.clip(to: marco)
    if pz.cortado, vw > 58 {
        escribir(L("Cortado"), x: vx + 10, centroY: y0 + 17, tipografia(12, .semibold), PaletaEditor.texto.ns)
        let sub = formatoSegundos(pz.fin - pz.inicio) + (vw > 200 ? L(" · doble clic para recuperar") : "")
        escribir(sub, x: vx + 10, centroY: y0 + 35, tipografia(11.5, .regular), PaletaEditor.gris.ns)
    }
    if pz.velocidad != 1, vw > 34 {
        let dura = pz.fin - pz.inicio
        let texto = vw > 230 ? L("\(formatoVelocidad(pz.velocidad)) · \(formatoSegundos(dura)) quedan en \(formatoSegundos(dura / pz.velocidad))")
                             : formatoVelocidad(pz.velocidad)
        let f = tipografia(11.5, .semibold)
        let pastilla = CGRect(x: vx + 6, y: y0 + 6, width: min(anchoDeTexto(texto, f) + 14, vw - 12), height: 20)
        ctx.addPath(redondo(pastilla, 5))
        ctx.setFillColor(PaletaEditor.Contenido.pill.cg)
        ctx.fillPath()
        ctx.saveGState()
        ctx.clip(to: pastilla)
        escribir(texto, x: vx + 13, centroY: y0 + 16.5, f, PaletaEditor.Contenido.pillT.ns)
        ctx.restoreGState()
    }
    ctx.restoreGState()
}

/// El rango sobre la barra: relleno de acento suave, bordes de acento de 1 pt y la pastilla con su duración.
func pintarRango(_ ctx: CGContext, _ r: (inicio: Double, fin: Double), _ v: VistaLinea, size: CGSize) {
    let a = CGFloat(v.x(r.inicio)), b = CGFloat(v.x(r.fin))
    guard b > a else { return }
    rellenar(ctx, PaletaEditor.acentoSuave, CGRect(x: a, y: 1, width: b - a, height: size.height - 1))
    rellenar(ctx, PaletaEditor.acento, CGRect(x: a.rounded(), y: 1, width: 1, height: size.height - 1))
    rellenar(ctx, PaletaEditor.acento, CGRect(x: b.rounded() - 1, y: 1, width: 1, height: size.height - 1))
    let texto = formatoSegundos(v.aFinal(r.fin) - v.aFinal(r.inicio))      // lo que dura en el video final, como la regla
    let f = tipografia(11, .semibold)
    let ancho = anchoDeTexto(texto, f)
    guard b - a > ancho + 16 else { return }
    let pastilla = CGRect(x: a + 4, y: size.height - 22, width: ancho + 12, height: 18)
    ctx.addPath(redondo(pastilla, 5))
    ctx.setFillColor(PaletaEditor.acento.cg)
    ctx.fillPath()
    escribir(texto, x: pastilla.minX + 6, centroY: pastilla.midY + 0.5, f, .white)
}
