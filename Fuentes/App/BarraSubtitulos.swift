import SwiftUI
import AppKit

// La barra Subtítulos (Seer 1.5): un bloque por subtítulo con su texto. Se elige con un clic (y el cabezal va a él para
// verlo), se mueve y se estira con `ArrastreBloque`, y ⌫ lo quita. El texto se corrige en la fila de abajo. La cabecera
// tiene "Generar subtítulos", que transcribe la voz en el Mac (`TranscriptorVoz`).

private struct PinturaSubtitulos {
    var subtitulos: [Subtitulo]
    var vista: VistaLinea
    var elegido: Int?
    var dibujados: Bool
}

@MainActor
final class BarraSubtitulos: BarraLinea {
    let alto: CGFloat = 56
    let titulo = tituloBarraSubtitulos, subtitulo = subtituloBarraSubtitulos
    let tono = PaletaEditor.Tono.subtitulos.cg
    let capa: CALayer = CapaDibujada()
    let cabecera: NSView?

    private var gesto: Gesto?
    private let margenVertical: CGFloat = 8

    init(modelo: ModeloEditor) {
        cabecera = CabeceraSubtitulos(modelo: modelo)
    }

    func redibujar(_ c: ContextoLinea) {
        guard let capa = capa as? CapaDibujada else { return }
        let m = c.modelo
        var elegido: Int?
        if case .subtitulo(let i) = m.seleccion { elegido = i }
        let pintura = PinturaSubtitulos(subtitulos: m.proyecto.bloquesSubtitulos, vista: c.vista, elegido: elegido,
                                        dibujados: m.proyecto.dibujaSubtitulos)
        capa.dibujar = { [alto, margenVertical] ctx, size in pintarSubtitulos(ctx, size: size, alto: alto, margen: margenVertical, pintura) }
        capa.setNeedsDisplay()
    }

    // MARK: Mouse

    private struct Gesto {
        var golpe: GolpeBarra
        var x0: CGFloat
        var arrastre: ArrastreBloque?
    }

    func golpe(x: CGFloat, y: CGFloat, _ c: ContextoLinea) -> GolpeBarra {
        golpeBloques(x: Double(x), bloques: c.modelo.proyecto.bloquesSubtitulos.map { ($0.inicio, $0.fin) }, vista: c.vista,
                     umbral: 6, anchoMinimo: 8)
    }

    func ratonAbajo(_ e: NSEvent, en p: CGPoint, _ c: ContextoLinea) {
        let m = c.modelo
        let g = golpe(x: p.x, y: p.y, c)
        m.reproductor?.pausar()
        switch g {
        case .bloque(let i), .borde(let i, _):
            m.seleccion = .subtitulo(i)
            m.rango = nil
        default: break
        }
        gesto = Gesto(golpe: g, x0: p.x)
    }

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
        if g.arrastre == nil {
            guard abs(p.x - g.x0) >= 3 else { return }
            let i: Int
            switch g.golpe {
            case .bloque(let k), .borde(let k, _): i = k
            default: return
            }
            guard m.proyecto.bloquesSubtitulos.indices.contains(i) else { return }
            let s = m.proyecto.bloquesSubtitulos[i]
            g.arrastre = ArrastreBloque(seleccion: .subtitulo(i), golpe: g.golpe, inicio: s.inicio, fin: s.fin, en: Double(g.x0), contexto: c)
            gesto = g
        }
        guard let arrastre = g.arrastre else { return }
        let golpe = g.golpe
        arrastre.mover(x: Double(p.x), comando: e.modifierFlags.contains(.command), c) { inicio, fin in
            switch golpe {
            case .borde(let i, let alInicio):
                m.enGesto { $0.fijarBordeSubtitulo(i, inicio: alInicio, a: alInicio ? inicio : fin, duracion: c.duracion, fps: c.fps) }
            case .bloque(let i):
                m.enGesto { $0.moverSubtitulo(i, aInicio: inicio, duracion: c.duracion) }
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
            arrastre.terminar(c)
            return
        }
        // Un clic: sobre un subtítulo ya lo eligió `ratonAbajo` y el cabezal va a él (para verlo); en vacío suelta lo elegido.
        var t = tiempoCabezalEn(x: min(max(Double(p.x), 0), c.vista.ancho), vista: c.vista, duracion: c.duracion, fps: c.fps)
        switch g.golpe {
        case .bloque(let i), .borde(let i, _):
            if m.proyecto.bloquesSubtitulos.indices.contains(i) {
                let s = m.proyecto.bloquesSubtitulos[i]
                let f = Double(max(c.fps, 1))
                t = (min(max(t, s.inicio), s.fin - 1 / f) * f).rounded(.down) / f
            }
        default:
            m.seleccion = nil
            m.rango = nil
        }
        if m.cabezal != t { m.cabezal = t }
    }

    func menu(en p: CGPoint, _ c: ContextoLinea) -> NSMenu? {
        let m = c.modelo
        switch golpe(x: p.x, y: p.y, c) {
        case .bloque(let i), .borde(let i, _):
            guard m.proyecto.bloquesSubtitulos.indices.contains(i) else { return nil }
            m.seleccion = .subtitulo(i)
            m.rango = nil
            let menu = NSMenu()
            menu.autoenablesItems = false
            menu.addItem(ItemAccion(L("Quitar subtítulo")) { m.ejecutar(.quitarSubtitulo(i)) })
            return menu
        default:
            return nil
        }
    }
}

// MARK: Edición

extension ModeloEditor {
    /// Un paso de deshacer; el mismo texto no hace nada.
    func cambiarTextoSubtitulo(_ i: Int, _ texto: String) {
        guard proyecto.bloquesSubtitulos.indices.contains(i), proyecto.bloquesSubtitulos[i].texto != texto else { return }
        cambiar { $0.cambiarTextoSubtitulo(i, texto) }
    }

    func fijarInicioSubtitulo(_ i: Int, _ t: Double, enRafaga: Bool) -> Double {
        let duracion = eventos.duracion, fps = self.fps
        cambiarDeCampo(enRafaga: enRafaga) { $0.fijarBordeSubtitulo(i, inicio: true, a: t, duracion: duracion, fps: fps) }
        return proyecto.bloquesSubtitulos.indices.contains(i) ? proyecto.bloquesSubtitulos[i].inicio : t
    }

    func fijarFinSubtitulo(_ i: Int, _ t: Double, enRafaga: Bool) -> Double {
        let duracion = eventos.duracion, fps = self.fps
        cambiarDeCampo(enRafaga: enRafaga) { $0.fijarBordeSubtitulo(i, inicio: false, a: t, duracion: duracion, fps: fps) }
        return proyecto.bloquesSubtitulos.indices.contains(i) ? proyecto.bloquesSubtitulos[i].fin : t
    }
}

// MARK: Cabecera

/// "Subtítulos" y el botón "Generar subtítulos" ("Generar de nuevo" si ya hay). Mientras transcribe, el botón dice
/// "Transcribiendo… 40 %" y no se puede apretar. Sin macOS 26 queda apagado y su ayuda lo dice.
@MainActor
final class CabeceraSubtitulos: NSView {
    private let modelo: ModeloEditor
    private let boton: BotonCabecera
    /// "Estilo": abre el globo con el tamaño, el color, el fondo y la posición (`EstiloSubtitulosVista`).
    private let botonEstilo: BotonCabecera
    private var globo: NSPopover?

    init(modelo: ModeloEditor) {
        self.modelo = modelo
        boton = BotonCabecera(titulo: textoGenerarSubtitulos)
        botonEstilo = BotonCabecera(titulo: textoEstiloSubtitulos)
        super.init(frame: .zero)
        addSubview(boton)
        addSubview(botonEstilo)
        boton.alPulsar = { [weak self] in self?.generar() }
        botonEstilo.toolTip = ayudaEstiloSubtitulos
        botonEstilo.alPulsar = { [weak self] in self?.abrirEstilo() }
        refrescar()
        rastrear()
    }

    required init?(coder: NSCoder) { fatalError("no se usa") }
    override var isFlipped: Bool { true }

    private func rastrear() {
        withObservationTracking({ _ = modelo.proyecto.subtitulos; _ = modelo.transcribiendoSubtitulos }, onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { guard let self else { return }; self.refrescar(); self.rastrear() } }
        })
    }

    private func refrescar() {
        if let p = modelo.transcribiendoSubtitulos {
            boton.titulo = textoTranscribiendo(p)
            boton.activo = false
        } else if #available(macOS 26.0, *) {
            boton.titulo = modelo.proyecto.bloquesSubtitulos.isEmpty ? textoGenerarSubtitulos : textoRegenerarSubtitulos
            boton.activo = true
            boton.toolTip = ayudaGenerarSubtitulos
        } else {
            boton.titulo = textoGenerarSubtitulos
            boton.activo = false
            boton.toolTip = ayudaSubtitulosSinMacOS26
        }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        boton.frame = NSRect(x: 24, y: 28, width: boton.anchoJusto, height: BotonCabecera.alto)
        botonEstilo.frame = NSRect(x: boton.frame.maxX + 6, y: 28, width: botonEstilo.anchoJusto, height: BotonCabecera.alto)
    }

    /// El globo a la derecha del botón, sobre la línea de tiempo. Se cierra al hacer clic afuera.
    private func abrirEstilo() {
        if let g = globo, g.isShown { g.close(); return }
        let g = NSPopover()
        g.behavior = .transient
        g.contentViewController = NSHostingController(rootView: EstiloSubtitulosVista(modelo: modelo))
        g.show(relativeTo: botonEstilo.bounds, of: botonEstilo, preferredEdge: .maxX)
        globo = g
    }

    override func draw(_ r: NSRect) {
        escribir(tituloBarraSubtitulos, x: 24, centroY: 15, NSFont.systemFont(ofSize: 13, weight: .semibold), PaletaEditor.texto.ns)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) { devolverTeclado(desde: self) }

    private func generar() {
        guard #available(macOS 26.0, *), modelo.transcribiendoSubtitulos == nil else { return }
        let m = modelo
        let carpeta = m.carpeta, eventos = m.eventos
        m.transcribiendoSubtitulos = 0
        Task { [weak m] in
            do {
                let palabras = try await TranscriptorVoz.palabras(carpeta: carpeta, eventos: eventos) { p in
                    DispatchQueue.main.async { MainActor.assumeIsolated {
                        guard let m, m.transcribiendoSubtitulos != nil else { return }
                        m.transcribiendoSubtitulos = p
                    } }
                }
                guard let m else { return }
                let subs = armarSubtitulos(palabras)
                m.transcribiendoSubtitulos = nil
                // Si el editor se cerró mientras transcribía, no se toca el proyecto: se guardaría sobre lo editado después.
                guard !m.estaCerrado else { return }
                if subs.isEmpty { m.avisar(.subtitulosSinVoz); return }
                // Un paso de deshacer: si había, los reemplaza.
                m.cambiar { $0.bloquesSubtitulos = subs }
                if case .subtitulo = m.seleccion { m.seleccion = nil }
                m.avisar(.subtitulosListos(subs.count))
            } catch {
                guard let m else { return }
                m.transcribiendoSubtitulos = nil
                guard !m.estaCerrado else { return }
                m.avisar(.subtitulosFallaron)
                NSLog("\(Marca.nombre): no pude transcribir la voz: \(error)")
            }
        }
    }
}

// MARK: Dibujo

private func pintarSubtitulos(_ ctx: CGContext, size: CGSize, alto: CGFloat, margen: CGFloat, _ p: PinturaSubtitulos) {
    rellenar(ctx, PaletaEditor.carril, CGRect(origin: .zero, size: size))
    rellenar(ctx, PaletaEditor.linea, CGRect(x: 0, y: 0, width: size.width, height: 1))
    let y0 = margen, h = alto - 2 * margen
    let fuente = tipografia(11.5, .medium)
    for (i, s) in p.subtitulos.enumerated() where p.vista.seVe(inicio: s.inicio, fin: s.fin) {
        let xa = CGFloat(p.vista.x(s.inicio)), xb = CGFloat(p.vista.x(s.fin))
        guard xb > 0, xa < size.width, xb - xa >= 1 else { continue }
        let marco = CGRect(x: xa, y: y0, width: xb - xa, height: h)
        if p.dibujados {
            ctx.addPath(redondo(CGRect(x: xa + 0.5, y: y0 + 0.5, width: xb - xa - 1, height: h - 1), 6))
            ctx.setFillColor(PaletaEditor.Subtitulos.f.cg)
            ctx.setStrokeColor(PaletaEditor.Subtitulos.l.cg)
            ctx.setLineWidth(1)
            ctx.drawPath(using: .fillStroke)
        } else {
            bloqueDesactivado(ctx, marco, radio: 6)
        }
        let elegido = p.elegido == i
        // El texto que cabe, recortado al bloque: se lee lo del comienzo.
        let vx = max(xa, 0), vw = min(xb, size.width) - vx
        if vw > 24 {
            ctx.saveGState()
            ctx.clip(to: CGRect(x: vx + 6, y: y0, width: vw - 12, height: h))
            escribir(s.texto, x: vx + (elegido ? 12 : 8), centroY: y0 + h / 2 + 0.5, fuente,
                     p.dibujados ? PaletaEditor.Subtitulos.t.ns : PaletaEditor.gris.ns)
            ctx.restoreGState()
        }
        if elegido { marcoDeBloque(ctx, marco, radio: 6) }
    }
}

// MARK: El estilo

/// El globo de "Estilo": tamaño (con su deslizador y su caja, como los del panel), color del texto, fondo y posición. Cada
/// cambio es un paso de deshacer; el deslizador, un gesto. Lo que se elige va en el estilo del proyecto.
struct EstiloSubtitulosVista: View {
    let modelo: ModeloEditor

    var body: some View {
        let e = modelo.proyecto.estilo.subtitulos
        VStack(alignment: .leading, spacing: 0) {
            Text(L("Estilo de los subtítulos")).font(.system(size: 13, weight: .semibold))
            AjusteEnFila(modelo: modelo, ajuste: .subtitulosTamano)
                .padding(.top, 8)
            Text(L("Color")).font(.system(size: 12.5)).padding(.top, 10)
            HStack(spacing: 10) {
                ForEach(Array(EstiloSubtitulos.colores.enumerated()), id: \.offset) { _, c in
                    let elegido = e.color == c.color
                    Button { if !elegido { modelo.cambiarEstilo { $0.subtitulos.color = c.color } } } label: {
                        Circle().fill(Color(.sRGB, red: c.color.r, green: c.color.g, blue: c.color.b))
                            .frame(width: 24, height: 24)
                            .overlay(Circle().strokeBorder(PaletaEditor.linea.color, lineWidth: 1))
                            .padding(3)
                            .overlay(Circle().strokeBorder(elegido ? PaletaEditor.texto.color : .clear, lineWidth: 1.5))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(c.nombre)
                    .accessibilityLabel(c.nombre)
                    .accessibilityAddTraits(elegido ? .isSelected : [])
                }
            }
            .padding(.top, 6)
            Text(L("Fondo")).font(.system(size: 12.5)).padding(.top, 12)
            Segmentos(opciones: FondoSubtitulo.allCases.map { f in
                .init(titulo: nombreFondoSubtitulo(f), encendida: e.fondo == f) {
                    if e.fondo != f { modelo.cambiarEstilo { $0.subtitulos.fondo = f } }
                }
            }, lleno: true)
            .padding(.top, 5)
            Text(L("Posición")).font(.system(size: 12.5)).padding(.top, 12)
            Segmentos(opciones: PosicionSubtitulo.allCases.map { q in
                .init(titulo: nombrePosicionSubtitulo(q), encendida: e.posicion == q) {
                    if e.posicion != q { modelo.cambiarEstilo { $0.subtitulos.posicion = q } }
                }
            }, lleno: true)
            .padding(.top, 5)
        }
        .padding(16)
        .frame(width: 300, alignment: .leading)
    }
}
