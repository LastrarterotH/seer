import SwiftUI
import AppKit

// La barra Audio (diseño 3.4 y 3.7): un carril por cada audio grabado (Voz y Apps) con su onda, los tramos de volumen y el
// rango. Es de `BarraLinea`, como Zoom: los golpes salen de `golpeBloques`, el imán y el arrastre de `ArrastreBloque`, las
// ondas de `ondaConVolumen` (Nucleo) y las operaciones de edición de `Proyecto` (EdicionBloques.swift).

// MARK: Origen de las ondas

/// De dónde salen los picos: la caché de la grabación, o picos pintados (las muestras).
struct OrigenOndas {
    /// Los picos del archivo, si ya están (memoria o disco). Nunca calcula.
    var picos: (_ archivo: String) -> [UInt8]?
    /// Pide los que faltan; avisa desde otro hilo (la cola de la caché).
    var pedir: (_ archivo: String, _ listo: @escaping () -> Void) -> Void

    static func cache(_ c: CacheOndas) -> OrigenOndas {
        OrigenOndas(picos: { c.picos($0) }, pedir: { archivo, listo in c.pedir(archivo) { _ in listo() } })
    }

    static func pintadas(_ f: @escaping (_ archivo: String) -> [UInt8]?) -> OrigenOndas {
        OrigenOndas(picos: f, pedir: { _, _ in })
    }
}

/// Lo que la barra pinta, copiado del modelo: el dibujo no lee nada más.
private struct PinturaAudio {
    var carril: Carril
    var tramos: [TramoAudio]
    var vista: VistaLinea
    var duracion: Double
    var elegido: Int?
    var rango: (inicio: Double, fin: Double)?
    var cortes: [(inicio: Double, fin: Double)]
    /// Las columnas de la onda, de `paso` pt, por tramo del video final (sin mapa, uno solo: la grabación entera).
    var paso: CGFloat
    var ondas: [OndaTramo]
}

/// La onda de un tramo del video final: se dibuja entre `xa` y `xb`; la primera columna en `x0`, cada una con su altura
/// (0…1) ya con el volumen.
private struct OndaTramo {
    var xa: CGFloat, xb: CGFloat
    var x0: CGFloat
    var alturas: [Double]
}

@MainActor
final class BarraAudio: BarraLinea {
    let carril: Carril
    let alto: CGFloat
    let titulo: String, subtitulo: String
    let tono = PaletaEditor.Tono.audio.cg
    let capa: CALayer = CapaDibujada()
    let cabecera: NSView?
    /// La raya de color de la cabecera sigue por el filete con la fila vecina (la maqueta: `.cab.voz:before` y `.cab.apps:before`).
    let rayaUnida: (arriba: Bool, abajo: Bool)

    private let ondas: OrigenOndas
    private var ultimoContexto: ContextoLinea?
    private var pedidos: Set<String> = []
    private var refrescoProgramado = false
    private var gesto: Gesto?

    /// Medidas de la maqueta: el carril deja 6 pt arriba y abajo.
    private let margenVertical: CGFloat = 6

    /// Voz mide 80 pt ("Audio" / "Voz") y Apps 42 ("Apps"; "Audio" / "Apps" si no hay Voz). `unidaConLaSiguiente`: hay otra
    /// fila de Audio debajo (Apps bajo Voz, o la pista de Música). La cabecera de Voz lleva Limpiar voz, que cambia `modelo`.
    init(carril: Carril, primera: Bool, ondas: OrigenOndas, modelo: ModeloEditor, unidaConLaSiguiente: Bool = false) {
        self.carril = carril
        self.ondas = ondas
        alto = carril == .voz ? 80 : 42
        titulo = carril == .voz || primera ? L("Audio") : L("Apps")
        subtitulo = carril == .voz ? L("Voz") : (primera ? L("Apps") : "")
        rayaUnida = (arriba: carril == .apps && !primera, abajo: unidaConLaSiguiente)
        cabecera = CabeceraAudio(titulo: titulo, subtitulo: subtitulo, etiqueta: etiquetaCabeceraAudio(carril, primera: primera),
                                 alto: carril == .voz ? 80 : 42, modelo: carril == .voz ? modelo : nil)
    }

    // MARK: Dibujo

    func redibujar(_ c: ContextoLinea) {
        ultimoContexto = c
        guard let capa = capa as? CapaDibujada else { return }
        let m = c.modelo
        let tramos = m.proyecto.tramos(carril)
        var elegido: Int?
        if case .tramo(let k, let i) = m.seleccion, k == carril { elegido = i }
        let rango = m.rango.flatMap { $0.barra == .audio(carril) ? ($0.inicio, $0.fin) : nil }
        let cortes = m.proyecto.contenido.filter(\.cortado).map { ($0.inicio, $0.fin) }
        let (paso, ondas) = columnas(c, tramos)
        let pintura = PinturaAudio(carril: carril, tramos: tramos, vista: c.vista, duracion: c.duracion, elegido: elegido, rango: rango,
                                   cortes: cortes, paso: paso, ondas: ondas)
        capa.dibujar = { [alto, margenVertical] ctx, size in pintarAudio(ctx, size: size, alto: alto, margen: margenVertical, pintura) }
        capa.setNeedsDisplay()
    }

    /// Las columnas de la onda sobre lo visible de la línea. Con mapa van por tramo del video final: dentro de un tramo el
    /// tiempo de la grabación corre parejo (a su velocidad), entre uno y otro salta lo cortado. Los picos que faltan se
    /// piden una vez por archivo; al llegar, la barra se vuelve a pintar.
    private func columnas(_ c: ContextoLinea, _ tramos: [TramoAudio]) -> (CGFloat, [OndaTramo]) {
        let m = c.modelo
        let v = c.vista
        let paso = pasoColumnaOnda(pps: v.pps, fps: c.fps)
        let partes = v.mapa.map { $0.tramos.map { (inicio: $0.inicio, fin: $0.fin, velocidad: $0.velocidad) } }
            ?? [(inicio: 0, fin: c.duracion, velocidad: 1)]
        let visibles = partes.filter { max(v.x($0.inicio), 0) < min(v.x($0.fin), v.ancho) }
        guard !visibles.isEmpty else { return (CGFloat(paso), []) }
        for (archivo, _) in archivosDeCarril(carril, eventos: m.eventos) where ondas.picos(archivo) == nil && !pedidos.contains(archivo) {
            pedidos.insert(archivo)
            ondas.pedir(archivo) { [weak self] in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.refrescar() } }
            }
        }
        let fuentes = fuentesDeOnda(carril, eventos: m.eventos, picosDe: ondas.picos)
        let audio = m.proyecto.audio
        let ganancias = carril == .voz && audio.emparejarVolumen ? audio.gananciasVoz : []
        let envolvente = Envolvente(tramos: tramos, ganancias: ganancias, mapa: .identidad(duracion: c.duracion))
        let ondas = visibles.map { p -> OndaTramo in
            let xa = max(v.x(p.inicio), 0), xb = min(v.x(p.fin), v.ancho)
            let x0 = xa.rounded(.down)
            let n = Int(((xb - x0) / paso).rounded(.up))
            // La grabación bajo x0, contada desde el inicio del tramo a su velocidad (sin mapa, `v.t(x0)`): x0 puede quedar
            // un poco antes del tramo y `v.t` la mandaría al tramo anterior.
            let desde = p.inicio + (v.tFinal(x0) - v.aFinal(p.inicio)) * p.velocidad
            let alturas = ondaConVolumen(fuentes, envolvente: envolvente, desde: desde, paso: paso / v.pps * p.velocidad, columnas: n)
            return OndaTramo(xa: CGFloat(xa), xb: CGFloat(xb), x0: CGFloat(x0), alturas: alturas)
        }
        return (CGFloat(paso), ondas)
    }

    /// Llegaron unos picos: se vuelve a pintar, juntando los que lleguen en 50 ms.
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

    private enum Modo { case pendiente, arrastre, volumen, rango }

    /// Un gesto del mouse: se abre en `ratonAbajo` y se cierra en `ratonArriba`. Pasados 3 pt decide qué es: un borde estira,
    /// el cuerpo mueve (si va más en horizontal) o cambia el volumen (si va más en vertical), y en vacío marca un rango.
    private struct Gesto {
        var golpe: GolpeBarra
        var x0: CGFloat, y0: CGFloat
        var modo = Modo.pendiente
        var arrastre: ArrastreBloque?
        var volumenInicial = 1.0
        var anclas: [Ancla] = []
        var t0 = 0.0
    }

    func golpe(x: CGFloat, y: CGFloat, _ c: ContextoLinea) -> GolpeBarra {
        golpeBloques(x: Double(x), bloques: c.modelo.proyecto.tramos(carril).map { ($0.inicio, $0.fin) }, vista: c.vista,
                     umbral: 6, anchoMinimo: 8)
    }

    func ratonAbajo(_ e: NSEvent, en p: CGPoint, _ c: ContextoLinea) {
        let m = c.modelo
        let g = golpe(x: p.x, y: p.y, c)
        switch g {
        case .bloque(let i), .borde(let i, _):
            m.seleccion = .tramo(carril, i)
            m.rango = nil
        default: break
        }
        gesto = Gesto(golpe: g, x0: p.x, y0: p.y)
    }

    /// Un deshacer, un rehacer, una tecla o el menú cierran el gesto por fuera en mitad de un arrastre: lo que queda del
    /// arrastre no hace nada. Limpia la guía, la punta, el cuadro quieto y el bucle de sonido.
    private func gestoCerradoPorFuera(_ c: ContextoLinea) -> Bool {
        guard let g = gesto, g.modo == .arrastre || g.modo == .volumen, !c.modelo.hayGesto else { return false }
        g.arrastre?.limpiar(c)
        if g.modo == .volumen {
            c.linea?.ocultarPunta()
            c.modelo.reproductor?.escucharEnBucle(nil)
        }
        gesto = nil
        return true
    }

    func ratonArrastrado(_ e: NSEvent, en p: CGPoint, _ c: ContextoLinea) {
        if gestoCerradoPorFuera(c) { return }
        guard var g = gesto else { return }
        let m = c.modelo
        if g.modo == .pendiente {
            let dx = p.x - g.x0, dy = p.y - g.y0
            guard max(abs(dx), abs(dy)) >= 3 else { return }          // el arrastre empieza a los 3 pt
            let tramos = m.proyecto.tramos(carril)
            switch g.golpe {
            case .borde(let i, _):
                guard tramos.indices.contains(i) else { return }
                g.modo = .arrastre
                g.arrastre = ArrastreBloque(seleccion: .tramo(carril, i), golpe: g.golpe, inicio: tramos[i].inicio, fin: tramos[i].fin,
                                            en: Double(g.x0), contexto: c)
            case .bloque(let i):
                guard tramos.indices.contains(i) else { return }
                if abs(dy) > abs(dx) {
                    g.modo = .volumen
                    g.volumenInicial = tramos[i].volumen
                    m.empezarGesto()
                    // En pausa suena el tramo en bucle mientras se arrastra, para ajustar de oído (decisión 19).
                    if !m.reproduciendo { m.reproductor?.escucharEnBucle(rangoDeEscucha(tramos[i], mapa: m.mapa)) }
                } else {
                    g.modo = .arrastre
                    g.arrastre = ArrastreBloque(seleccion: .tramo(carril, i), golpe: g.golpe, inicio: tramos[i].inicio, fin: tramos[i].fin,
                                                en: Double(g.x0), contexto: c)
                }
            case .nada:
                g.modo = .rango
                g.t0 = c.vista.t(Double(g.x0))
                g.anclas = anclas(proyecto: m.proyecto, clics: m.eventos.clics, cabezal: m.cabezal)
                m.reproductor?.pausar()
                m.seleccion = nil
                m.rango = nil
            default: return
            }
            gesto = g
        }
        switch g.modo {
        case .pendiente: break
        case .arrastre: arrastrar(g, p, e, c)
        case .volumen: cambiarVolumen(g, p, c)
        case .rango: marcarRango(g, p, e, c)
        }
    }

    private func arrastrar(_ g: Gesto, _ p: CGPoint, _ e: NSEvent, _ c: ContextoLinea) {
        guard let arrastre = g.arrastre else { return }
        let m = c.modelo, carril = carril, golpe = g.golpe
        arrastre.mover(x: Double(p.x), comando: e.modifierFlags.contains(.command), c) { inicio, fin in
            switch golpe {
            case .borde(let i, let alInicio):
                m.enGesto { $0.fijarBordeTramo(carril, i, inicio: alInicio, a: alInicio ? inicio : fin, duracion: c.duracion, fps: c.fps) }
            case .bloque(let i):
                m.enGesto { $0.moverTramo(carril, i, aInicio: inicio, duracion: c.duracion) }
            default: break
            }
        }
    }

    /// Un paso de deshacer al soltar; mientras se arrastra, la mezcla de la vista previa sigue el volumen en vivo (T7). 100 %
    /// es la altura del tramo entre sus bordes (`h - 8` de la maqueta), la misma escala con la que se dibuja.
    private func cambiarVolumen(_ g: Gesto, _ p: CGPoint, _ c: ContextoLinea) {
        guard case .bloque(let i) = g.golpe else { return }
        let m = c.modelo, carril = carril
        guard m.proyecto.tramos(carril).indices.contains(i) else { return }
        let v = volumenPorArrastre(inicial: g.volumenInicial, dy: Double(p.y - g.y0), alto: Double(alto - 2 * margenVertical - 8))
        m.enGesto { $0.cambiarVolumen(carril, i, v) }
        let t = m.proyecto.tramos(carril)[i]
        c.linea?.mostrarPunta(en: (t.inicio + t.fin) / 2, texto: formatoPorcentaje(t.volumen), detalle: "", arrastre: false)
    }

    private func marcarRango(_ g: Gesto, _ p: CGPoint, _ e: NSEvent, _ c: ContextoLinea) {
        let m = c.modelo
        let t = c.vista.t(Double(p.x))
        let activo = m.iman && !e.modifierFlags.contains(.command)       // ⌘ apaga el imán solo en este arrastre
        let umbral = 8 / c.vista.pps                                      // decisión 1: 8 pt en pantalla
        func pegado(_ t: Double) -> Pegado { pegar(t, anclas: g.anclas, umbral: umbral, fps: c.fps, activo: activo) }
        let a = pegado(min(g.t0, t)), b = pegado(max(g.t0, t))
        let ra = min(max(a.t, 0), c.duracion), rb = min(max(b.t, 0), c.duracion)
        m.rango = RangoMarcado(barra: .audio(carril), inicio: ra, fin: rb)
        let alIzquierda = t < g.t0
        let ancla = (alIzquierda ? a : b).ancla
        let borde = alIzquierda ? ra : rb
        c.linea?.mostrarGuia(en: ancla == nil ? nil : borde)
        let punta = textoDesdeHasta(ra, rb, vista: c.vista)                        // en el video final, como la regla
        c.linea?.mostrarPunta(en: borde, texto: punta.texto, detalle: punta.detalle, arrastre: ancla != nil)
        m.arrastre = borde
    }

    func ratonArriba(_ e: NSEvent, en p: CGPoint, _ c: ContextoLinea) {
        if gestoCerradoPorFuera(c) { return }
        guard let g = gesto else { return }
        gesto = nil
        let m = c.modelo
        switch g.modo {
        case .arrastre:
            g.arrastre?.terminar(c)                                  // un solo paso de deshacer; la vista previa se rearma
        case .volumen:
            m.terminarGesto()                                        // un solo paso de deshacer; la mezcla ya iba en vivo
            c.linea?.ocultarPunta()
            m.reproductor?.escucharEnBucle(nil)
        case .rango:
            m.arrastre = nil
            c.linea?.mostrarGuia(en: nil)
            c.linea?.ocultarPunta()
            if let r = m.rango, r.fin - r.inicio < 1 / Double(c.fps) - 1e-9 { m.rango = nil }   // menos de un cuadro no queda
        case .pendiente:
            // Un clic: sobre un tramo ya lo eligió `ratonAbajo`; en vacío suelta lo elegido. En los dos mueve el cabezal.
            m.reproductor?.pausar()
            if g.golpe == .nada {
                m.seleccion = nil
                m.rango = nil
            }
            let t = tiempoCabezalEn(x: min(max(Double(p.x), 0), c.vista.ancho), vista: c.vista, duracion: c.duracion, fps: c.fps)
            if m.cabezal != t { m.cabezal = t }
        }
    }

    // MARK: Menú

    func menu(en p: CGPoint, _ c: ContextoLinea) -> NSMenu? {
        let m = c.modelo
        if let r = m.rango, r.barra == .audio(carril), rangoBajo(x: Double(p.x), inicio: r.inicio, fin: r.fin, vista: c.vista) {
            return menuDelRango(r, m)
        }
        // El menú actúa sobre el tramo aunque el puntero esté pegado a un borde: sin umbral de borde.
        let bloques = m.proyecto.tramos(carril).map { ($0.inicio, $0.fin) }
        guard case .bloque(let i) = golpeBloques(x: Double(p.x), bloques: bloques, vista: c.vista, umbral: 0, anchoMinimo: 8) else { return nil }
        m.seleccion = .tramo(carril, i)                              // el menú es de un tramo: que se vea cuál
        m.rango = nil
        return menuDelTramo(i, m)
    }

    /// "Silenciar" (o "Devolver al 100 %" si ya está en silencio) y "Quitar tramo".
    private func menuDelTramo(_ i: Int, _ m: ModeloEditor) -> NSMenu {
        let carril = carril
        let enSilencio = m.proyecto.tramos(carril)[i].volumen == 0
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(ItemAccion(enSilencio ? L("Devolver al 100 %") : L("Silenciar")) { m.ejecutar(.alternarSilencio(carril, i)) })
        menu.addItem(ItemAccion(L("Quitar tramo")) { m.ejecutar(.quitarTramo(carril, i)) })
        return menu
    }

    /// "Silenciar" y "Cortar el rango (imagen y sonido)": cortar el rango de Audio corta también el video.
    private func menuDelRango(_ r: RangoMarcado, _ m: ModeloEditor) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(ItemAccion(L("Silenciar")) { m.ejecutar(.silenciarRango(r)) })
        menu.addItem(ItemAccion(L("Cortar el rango (imagen y sonido)")) { m.cortarElRango(r) })
        return menu
    }
}

// MARK: Edición que usan la fila y el menú

extension ModeloEditor {
    /// Devuelven el valor que quedó, que puede ser otro si un vecino o el mínimo del tramo lo limitaron.
    func fijarInicioTramo(_ carril: Carril, _ i: Int, _ t: Double, enRafaga: Bool) -> Double {
        let duracion = eventos.duracion, fps = fps
        cambiarDeCampo(enRafaga: enRafaga) { $0.fijarBordeTramo(carril, i, inicio: true, a: t, duracion: duracion, fps: fps) }
        let tramos = proyecto.tramos(carril)
        return tramos.indices.contains(i) ? tramos[i].inicio : t
    }

    func fijarFinTramo(_ carril: Carril, _ i: Int, _ t: Double, enRafaga: Bool) -> Double {
        let duracion = eventos.duracion, fps = fps
        cambiarDeCampo(enRafaga: enRafaga) { $0.fijarBordeTramo(carril, i, inicio: false, a: t, duracion: duracion, fps: fps) }
        let tramos = proyecto.tramos(carril)
        return tramos.indices.contains(i) ? tramos[i].fin : t
    }

    /// `v` es el factor (1 = 100 %).
    func cambiarVolumenTramo(_ carril: Carril, _ i: Int, _ v: Double, enRafaga: Bool) {
        cambiarDeCampo(enRafaga: enRafaga) { $0.cambiarVolumen(carril, i, v) }
    }

    /// Un tramo con ese volumen sobre el rango de Audio marcado (recortado a la grabación): un paso de deshacer, lo deja
    /// elegido y suelta el rango. Un rango de menos de 6 cuadros no hace nada y lo dice.
    func ponerTramoEnRango(volumen: Double) {
        guard let r = rango, case .audio(let carril) = r.barra else { return }
        let a = max(r.inicio, 0), b = min(r.fin, eventos.duracion), fps = fps
        var indice: Int?
        cambiar { indice = $0.ponerTramo(carril, desde: a, hasta: b, volumen: volumen, fps: fps) }
        guard let indice else { avisar(.tramoCorto); return }
        seleccion = .tramo(carril, indice)
        rango = nil
        let volumenPuesto = proyecto.tramos(carril)[indice].volumen
        if volumenPuesto == 0 { avisar(.tramoSilenciado) }
        else if carril == .musica { avisar(.tramoAl(Int((volumenPuesto * 100).rounded()))) }
    }

    /// El rango de Audio marcado pisa algún tramo del carril (poner uno al 100 % sobre él los reemplaza).
    var rangoDeAudioPisaTramos: Bool {
        guard let r = rango, case .audio(let carril) = r.barra else { return false }
        return proyecto.tramos(carril).contains { $0.inicio < r.fin - 1e-9 && $0.fin > r.inicio + 1e-9 }
    }
}

// MARK: Cabecera

/// La cabecera de un carril de Audio: "Audio" (13 pt, seminegrita) con el carril al lado en gris, o solo "Apps" en gris. La de
/// Voz (con `modelo`) suma las filas de la maqueta (`.cab.voz`). "Limpiar voz": el interruptor, el rótulo y el campo chico del
/// porcentaje ("70 %", apagado al 45 % si Limpiar voz está apagado). Mientras calcula la voz limpia con Limpiar voz encendido,
/// el rótulo dice el avance en gris ("Limpiando 40 %") y el campo sigue igual y editable (el porcentaje solo cambia la
/// mezcla). "Emparejar volumen": el interruptor y el rótulo, que mientras mide con Emparejar encendido dice "Midiendo…" en
/// gris. Las rayas de color y los filetes los pinta `LineaTiempo`.
@MainActor
final class CabeceraAudio: NSView {
    private let titulo: String, subtitulo: String
    private let altoBarra: CGFloat
    private let modelo: ModeloEditor?
    private let interruptor = InterruptorCabecera(rotulo: etiquetaLimpiarVoz)
    private let interruptorEmparejar = InterruptorCabecera(rotulo: etiquetaEmparejarVolumen)
    private let campo = CampoChicoCabecera(rotulo: etiquetaCuantoLimpiar, ancho: CabeceraAudio.anchoCampo)
    /// `.mini` con "70" y "%": 6 de relleno, 26 del número, el "%" con sus márgenes y 2 de relleno.
    private static let anchoCampo: CGFloat = 50
    /// Centros de las filas sobre los 80 pt de Voz: el título, la de Limpiar voz y la de Emparejar volumen (la maqueta: 17, 40
    /// y 62: 15 pt del interruptor y 7 de separación bajo la anterior).
    private static let filaTitulo: CGFloat = 17, filaLimpiar: CGFloat = 40, filaEmparejar: CGFloat = 62
    private static let xRotulo = 24 + InterruptorCabecera.tamano.width + 7

    init(titulo: String, subtitulo: String, etiqueta: String, alto: CGFloat, modelo: ModeloEditor? = nil) {
        self.titulo = titulo
        self.subtitulo = subtitulo
        altoBarra = alto
        self.modelo = modelo
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityLabel(etiqueta)
        guard modelo != nil else { setAccessibilityRole(.staticText); return }
        // Con controles es un grupo: así VoiceOver entra al interruptor y al campo.
        setAccessibilityRole(.group)
        addSubview(interruptor)
        addSubview(interruptorEmparejar)
        addSubview(campo)
        campo.sufijo = "%"
        campo.toolTip = ayudaCuantoLimpiar
        interruptor.alCambiar = { [weak self] _ in self?.modelo?.alternarLimpiarVoz() }
        interruptorEmparejar.alCambiar = { [weak self] _ in self?.modelo?.alternarEmparejarVolumen() }
        campo.alPaso = { [weak self] flecha, mayusculas in
            guard let m = self?.modelo else { return }
            m.cambiarLimpiarVoz(porcentaje: pasoCampoPorcentaje(m.porcentajeLimpiarVoz, flecha: flecha, mayusculas: mayusculas,
                                                                maximo: 100, pasoMayusculas: 10))
        }
        campo.alConfirmar = { [weak self] texto in
            guard let m = self?.modelo else { return }
            m.cambiarLimpiarVoz(porcentaje: confirmarCampoPorcentaje(texto, actual: m.porcentajeLimpiarVoz, maximo: 100))
        }
        refrescar()
        rastrear()
    }

    required init?(coder: NSCoder) { fatalError("no se usa") }

    override var isFlipped: Bool { true }

    private func rastrear() {
        guard let modelo else { return }
        withObservationTracking({
            _ = modelo.proyecto.audio.limpiarVoz; _ = modelo.proyecto.audio.limpiarVozCuanto; _ = modelo.limpiando
            _ = modelo.proyecto.audio.emparejarVolumen; _ = modelo.midiendoVoz
        }, onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { guard let self else { return }; self.refrescar(); self.rastrear() } }
        })
    }

    private func refrescar() {
        guard let modelo else { return }
        interruptor.encendido = modelo.proyecto.audio.limpiarVoz
        interruptor.setAccessibilityLabel(etiquetaInterruptorLimpiar(limpiando: avance))
        interruptorEmparejar.encendido = modelo.proyecto.audio.emparejarVolumen
        interruptorEmparejar.setAccessibilityLabel(etiquetaInterruptorEmparejar(midiendo: midiendo))
        campo.valor = "\(modelo.porcentajeLimpiarVoz)"
        campo.alphaValue = modelo.proyecto.audio.limpiarVoz ? 1 : 0.45     // `.mini.apagado`
        needsDisplay = true
    }

    /// El avance que se muestra: solo mientras calcula y con Limpiar voz encendido (apagado, el rótulo dice "Limpiar voz").
    private var avance: Double? {
        guard let modelo, modelo.proyecto.audio.limpiarVoz else { return nil }
        return modelo.limpiando
    }

    /// Está midiendo para Emparejar volumen y el interruptor está encendido (apagado, el rótulo dice "Emparejar volumen").
    private var midiendo: Bool {
        guard let modelo else { return false }
        return modelo.proyecto.audio.emparejarVolumen && modelo.midiendoVoz
    }

    /// El campo, a la derecha de la fila de Limpiar voz, siempre igual: el rótulo cambia de texto, la fila no salta.
    override func layout() {
        super.layout()
        guard modelo != nil else { return }
        campo.frame = NSRect(x: bounds.width - 11 - Self.anchoCampo, y: Self.filaLimpiar - CampoChicoCabecera.alto / 2,
                             width: Self.anchoCampo, height: CampoChicoCabecera.alto)
        interruptor.frame.origin = CGPoint(x: 24, y: Self.filaLimpiar - InterruptorCabecera.tamano.height / 2)
        interruptorEmparejar.frame.origin = CGPoint(x: 24, y: Self.filaEmparejar - InterruptorCabecera.tamano.height / 2)
    }

    /// La fuente del rótulo con el avance: 12 pt si "Limpiando 100 %" cabe antes del campo; si no, lo justo más chica (hasta
    /// 10 pt; más allá, el texto se recorta). Se mide con 100 % para que no cambie con cada cifra.
    private func fuenteAvance(cabe ancho: CGFloat) -> NSFont {
        var tamano: CGFloat = 12
        while tamano > 10,
              NSAttributedString(string: textoLimpiando(1), attributes: [.font: NSFont.systemFont(ofSize: tamano)]).size().width > ancho {
            tamano -= 0.5
        }
        return NSFont.systemFont(ofSize: tamano)
    }

    override func draw(_ r: NSRect) {
        // Voz deja la fila de arriba para el título (centro en 17, como Zoom) y el resto para sus controles; Apps, en el centro.
        let centro: CGFloat = altoBarra > 60 ? Self.filaTitulo : altoBarra / 2
        let gris = NSFont.systemFont(ofSize: 12, weight: .medium)
        if titulo == "Audio" {
            let w = escribir(titulo, x: 24, centroY: centro, NSFont.systemFont(ofSize: 13, weight: .semibold), PaletaEditor.texto.ns)
            escribir(subtitulo, x: 24 + w + 6, centroY: centro + 0.5, gris, PaletaEditor.gris.ns)
        } else {
            escribir(titulo, x: 24, centroY: centro + 0.5, gris, PaletaEditor.gris.ns)
        }
        guard modelo != nil else { return }
        if let p = avance {
            let cabe = campo.frame.minX - 6 - Self.xRotulo
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: NSRect(x: Self.xRotulo, y: 0, width: max(cabe, 0), height: bounds.height)).addClip()
            escribir(textoLimpiando(p), x: Self.xRotulo, centroY: Self.filaLimpiar, fuenteAvance(cabe: cabe), PaletaEditor.gris.ns)
            NSGraphicsContext.restoreGraphicsState()
        } else {
            escribir(etiquetaLimpiarVoz, x: Self.xRotulo, centroY: Self.filaLimpiar, NSFont.systemFont(ofSize: 12), PaletaEditor.texto.ns)
        }
        if midiendo {
            escribir(textoMidiendo, x: Self.xRotulo, centroY: Self.filaEmparejar, NSFont.systemFont(ofSize: 12), PaletaEditor.gris.ns)
        } else {
            escribir(etiquetaEmparejarVolumen, x: Self.xRotulo, centroY: Self.filaEmparejar, NSFont.systemFont(ofSize: 12), PaletaEditor.texto.ns)
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Un clic en la cabecera no sube a `LineaTiempo` (que movería el foco y el recorrido): se queda aquí, no elige nada ni
    /// mueve el cabezal. Solo devuelve el teclado a la vista raíz (cierra un campo que estuviera escribiendo).
    override func mouseDown(with e: NSEvent) { devolverTeclado(desde: self) }

    /// Un clic sobre el rótulo "Limpiar voz" o "Emparejar volumen" también lo alterna (como el `<span>` junto al `.sw` de la maqueta).
    override func mouseUp(with e: NSEvent) {
        guard let modelo else { return }
        let p = convert(e.locationInWindow, from: nil)
        if abs(p.y - Self.filaLimpiar) <= 9, p.x >= Self.xRotulo, p.x <= campo.frame.minX - 6 { modelo.alternarLimpiarVoz() }
        if abs(p.y - Self.filaEmparejar) <= 9, p.x >= Self.xRotulo, p.x <= bounds.width - 11 { modelo.alternarEmparejarVolumen() }
    }
}

// MARK: Dibujo de la maqueta (`dibujarAudio`)

private func pintarAudio(_ ctx: CGContext, size: CGSize, alto: CGFloat, margen: CGFloat, _ p: PinturaAudio) {
    rellenar(ctx, PaletaEditor.carril, CGRect(origin: .zero, size: size))
    rellenar(ctx, PaletaEditor.linea, CGRect(x: 0, y: 0, width: size.width, height: 1))
    let y0 = margen, h = alto - 2 * margen, mid = y0 + h / 2, amplitud = h / 2 - 3
    let v = p.vista
    // El fondo de la grabación y las barras de la onda.
    let xa0 = CGFloat(v.x(0)), xb0 = CGFloat(v.x(p.duracion))
    ctx.addPath(redondo(CGRect(x: xa0, y: y0, width: xb0 - xa0, height: h), 6))
    ctx.setFillColor(PaletaEditor.Audio.f.cg)
    ctx.fillPath()
    ctx.setFillColor(PaletaEditor.Audio.w.cg)
    for onda in p.ondas {
        ctx.saveGState()
        ctx.clip(to: CGRect(x: onda.xa, y: y0, width: onda.xb - onda.xa, height: h))    // la última columna no pisa el tramo vecino
        for (k, altura) in onda.alturas.enumerated() {
            let a = max(0.6, CGFloat(altura) * amplitud)
            ctx.fill(CGRect(x: onda.x0 + CGFloat(k) * p.paso, y: mid - a, width: p.paso - 1, height: a * 2))
        }
        ctx.restoreGState()
    }
    // El velo de los cortes, como en Contenido.
    for c in p.cortes {
        let xa = CGFloat(v.x(c.inicio)), xb = CGFloat(v.x(c.fin))
        guard xb > 0, xa < size.width else { continue }
        ctx.saveGState()
        ctx.clip(to: CGRect(x: xa, y: y0, width: xb - xa, height: h))
        rellenar(ctx, PaletaEditor.velo, CGRect(x: xa, y: y0, width: xb - xa, height: h))
        ctx.setStrokeColor(PaletaEditor.rayado.cg)
        ctx.setLineWidth(1)
        var x = xa - h
        while x < xb { ctx.move(to: CGPoint(x: x, y: y0 + h)); ctx.addLine(to: CGPoint(x: x + h, y: y0)); x += 7 }
        ctx.strokePath()
        ctx.restoreGState()
    }
    for (i, t) in p.tramos.enumerated() where v.seVe(inicio: t.inicio, fin: t.fin) {   // uno entero en un corte no se ve
        pintarTramo(ctx, t, elegido: p.elegido == i, p, y0: y0, h: h, mid: mid)
    }
    if let r = p.rango { pintarRango(ctx, r, v, size: size) }
}

/// Un tramo: la zona de la onda al 10 %, la línea con sus rampas de 0,12 s y dos puntos, la pastilla con el volumen y, si está
/// elegido, el marco con asas.
private func pintarTramo(_ ctx: CGContext, _ t: TramoAudio, elegido: Bool, _ p: PinturaAudio, y0: CGFloat, h: CGFloat, mid: CGFloat) {
    let v = p.vista
    let x1 = CGFloat(v.x(t.inicio - Envolvente.rampa)), x2 = CGFloat(v.x(t.inicio))
    let x3 = CGFloat(v.x(t.fin)), x4 = CGFloat(v.x(t.fin + Envolvente.rampa))
    guard x4 >= -40, x1 <= CGFloat(v.ancho) + 40 else { return }
    let arriba = y0 + 4, vol = CGFloat(t.volumen)
    let yv = vol >= 1 ? max(y0 + 1, arriba - (vol - 1) * (h - 8)) : arriba + (1 - vol) * (h - 8)
    ctx.move(to: CGPoint(x: x1, y: arriba)); ctx.addLine(to: CGPoint(x: x2, y: yv)); ctx.addLine(to: CGPoint(x: x3, y: yv))
    ctx.addLine(to: CGPoint(x: x4, y: arriba)); ctx.addLine(to: CGPoint(x: x4, y: y0 + h)); ctx.addLine(to: CGPoint(x: x1, y: y0 + h))
    ctx.closePath()
    ctx.setFillColor(PaletaEditor.Audio.zona.cg)
    ctx.fillPath()
    ctx.move(to: CGPoint(x: x1 - 6, y: arriba)); ctx.addLine(to: CGPoint(x: x1, y: arriba)); ctx.addLine(to: CGPoint(x: x2, y: yv))
    ctx.addLine(to: CGPoint(x: x3, y: yv)); ctx.addLine(to: CGPoint(x: x4, y: arriba)); ctx.addLine(to: CGPoint(x: x4 + 6, y: arriba))
    ctx.setLineWidth(1.25)
    ctx.setStrokeColor(PaletaEditor.Audio.l.cg)
    ctx.strokePath()
    ctx.setFillColor(PaletaEditor.Audio.l.cg)
    for x in [x2, x3] { ctx.fillEllipse(in: CGRect(x: x - 2.5, y: yv - 2.5, width: 5, height: 5)) }
    // La pastilla: centrada en el tramo sin salirse de sus rampas; Voz arriba, Apps al medio del carril.
    let texto = formatoPorcentaje(t.volumen)
    let fuente = tipografia(11, .semibold)
    let lw = anchoDeTexto(texto, fuente) + 12
    let lx = min(max((x2 + x3) / 2 - lw / 2, x1 - lw + 10), x4 - 10)
    let ly = p.carril == .voz ? y0 + 2 : y0 - 4 + h / 2 - 5
    let pastilla = CGRect(x: lx, y: ly, width: lw, height: 18)
    ctx.addPath(redondo(pastilla, 5))
    ctx.setFillColor(PaletaEditor.Audio.pill.cg)
    ctx.fillPath()
    escribir(texto, x: lx + 6, centroY: ly + 9.5, fuente, PaletaEditor.Audio.pillT.ns)
    if elegido { marcoDeBloque(ctx, CGRect(x: x2 - 1, y: y0, width: max(4, x3 - x2 + 2), height: h), radio: 4) }
}
