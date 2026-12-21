import SwiftUI
import AppKit

// La pista de Música (Seer 1.4): el carril de la música de fondo en la barra Audio. Muestra la onda de cómo va a sonar (su
// archivo por la bajada bajo la voz y por lo que pide la persona) y, encima, la línea del volumen pedido: los tramos con su
// Entrada y su Salida, y la entrada y la salida de toda la música. Es de `BarraLinea`, como los carriles de Voz y Apps; las
// reglas puras (dónde cae cada cosa, qué se agarra, la onda) viven en Nucleo (`CarrilMusica.swift`) y las operaciones de
// edición en `Proyecto` (EdicionBloques.swift).

/// Lo que la barra pinta, copiado del modelo: el dibujo no lee nada más.
private struct PinturaMusica {
    var vista: VistaLinea
    var duracionFinal: Double
    var tramos: [TramoMusicaEnLinea]
    /// La línea del volumen pedido, de quiebre en quiebre (puntos de la barra).
    var linea: [CGPoint]
    /// Las esquinas de cada tramo: la línea en sus dos bordes.
    var esquinas: [CGPoint]
    /// Los aros de fundido, cada uno sobre la línea: los de cada tramo y los de las dos puntas de la música.
    var aros: [(centro: CGPoint, golpe: GolpeMusica)]
    var pastillas: [Int: (marco: CGRect, texto: String)]
    var elegido: Int?
    /// Está elegida la música completa.
    var entera: Bool
    var rango: (inicio: Double, fin: Double)?            // segundos de la grabación
    /// Lo resaltado: lo que hay bajo el puntero o lo que se arrastra.
    var resaltado: GolpeMusica
    var paso: CGFloat
    var x0: CGFloat
    var onda: [Double]
}

@MainActor
final class BarraMusica: BarraLinea {
    let alto = CGFloat(GeometriaMusica.alto)
    let titulo: String, subtitulo = ""
    let tono = PaletaEditor.Tono.audio.cg
    let capa: CALayer = CapaDibujada()
    let cabecera: NSView?
    /// La raya de color de la cabecera sigue desde el carril de Audio de arriba, si lo hay.
    let rayaUnida: (arriba: Bool, abajo: Bool)

    private var ultimoContexto: ContextoLinea?
    /// La bajada bajo la voz de la pista que hay ahora; recuerda la voz medida mientras solo cambie la música.
    private var memoria: (pista: PistaMusica, bajada: MemoriaBajadaMusica)?
    private var refrescoProgramado = false
    private var gesto: Gesto?
    private var sobre = GolpeMusica.nada
    /// Las pastillas de la última pintura: tocarlas es tocar la línea de su tramo.
    private var pastillas: [Int: CGRect] = [:]

    /// `primera`: no hay carriles de Voz ni de Apps encima (una grabación sin audio): la cabecera dice "Audio" y "Música".
    init(primera: Bool, modelo: ModeloEditor) {
        titulo = primera ? L("Audio") : L("Música")
        rayaUnida = (arriba: !primera, abajo: false)
        cabecera = CabeceraMusica(primera: primera, modelo: modelo)
    }

    // MARK: Dibujo

    /// Lo que se necesita de la receta para ubicar las cosas: los tramos en la línea, lo pedido y el largo del video final.
    private struct Lectura {
        var receta: MusicaProyecto
        var tramos: [TramoMusicaEnLinea]
        var pedido: Envolvente
        var duracionFinal: Double
        var mapa: MapaTiempo
    }

    private func leer(_ c: ContextoLinea) -> Lectura? {
        guard let receta = c.modelo.proyecto.audio.musica else { return nil }
        let mapa = c.vista.mapa ?? .identidad(duracion: c.duracion)
        let pedido = pedidoMusica(receta, mapa: mapa)
        return Lectura(receta: receta, tramos: tramosMusicaEnLinea(receta.tramos, vista: c.vista, pedido: pedido),
                       pedido: pedido, duracionFinal: c.vista.largo(c.duracion), mapa: mapa)
    }

    func redibujar(_ c: ContextoLinea) {
        ultimoContexto = c
        guard let capa = capa as? CapaDibujada else { return }
        guard let l = leer(c) else { capa.dibujar = nil; capa.setNeedsDisplay(); return }
        let m = c.modelo, v = c.vista
        var elegido: Int?
        if case .tramo(.musica, let i) = m.seleccion { elegido = i }
        let rango = m.rango.flatMap { $0.barra == .audio(.musica) ? ($0.inicio, $0.fin) : nil }
        let linea = puntosLineaMusica(quiebresMusica(l.pedido), pedido: { l.pedido.pedido(en: $0) }, x: { v.xFinal($0) })
        /// Un punto sobre la línea, en el segundo `tf` del video final.
        func enLinea(_ tf: Double) -> CGPoint {
            CGPoint(x: CGFloat(v.xFinal(tf)).rounded(), y: CGFloat(GeometriaMusica.y(l.pedido.pedido(en: tf))))
        }
        var esquinas: [CGPoint] = []
        var aros: [(centro: CGPoint, golpe: GolpeMusica)] = []
        var etiquetas: [Int: (marco: CGRect, texto: String)] = [:]
        let fuente = tipografia(11, .semibold)
        for t in l.tramos {
            let yv = enLinea((t.inicio + t.fin) / 2).y
            esquinas += [enLinea(t.inicio), enLinea(t.fin)]
            // Un aro solo donde el fundido se nota: al 100 %, o tapado entero por un vecino, no hay nada que mover.
            if t.aroEntrada { aros.append((enLinea(max(0, t.inicio - t.entrada)), .fundido(t.indice, entrada: true))) }
            if t.aroSalida { aros.append((enLinea(min(l.duracionFinal, t.fin + t.salida)), .fundido(t.indice, entrada: false))) }
            // La pastilla, centrada en el tramo y a la altura de su línea, solo si cabe entera con 5 pt de aire a cada lado.
            let xa = CGFloat(v.xFinal(t.inicio)).rounded(), xb = CGFloat(v.xFinal(t.fin)).rounded()
            let texto = formatoPorcentaje(t.volumen)
            let ancho = anchoDeTexto(texto, fuente).rounded() + 12
            guard xb - xa >= ancho + 10 else { continue }
            let y = min(max(yv - 9, CGFloat(GeometriaMusica.y0) + 3), CGFloat(GeometriaMusica.y0 + GeometriaMusica.h) - 21)
            etiquetas[t.indice] = (CGRect(x: ((xa + xb) / 2 - ancho / 2).rounded(), y: y, width: ancho, height: 18), texto)
        }
        aros.append((enLinea(l.receta.entrada), .punta(entrada: true)))
        aros.append((enLinea(l.duracionFinal - l.receta.salida), .punta(entrada: false)))
        pastillas = etiquetas.mapValues { $0.marco }
        var resaltado = sobre
        if let g = gesto {
            switch g.modo {
            case .volumen: if let i = g.indice { resaltado = .linea(i) }
            case .fundido(let i, let entrada): resaltado = .fundido(i, entrada: entrada)
            case .punta(let entrada): resaltado = .punta(entrada: entrada)
            case .pendiente: resaltado = g.golpe
            case .arrastre, .rango: resaltado = .nada
            }
        }
        let (paso, x0, onda) = columnas(c, l)
        let pintura = PinturaMusica(vista: v, duracionFinal: l.duracionFinal, tramos: l.tramos,
                                    linea: linea, esquinas: esquinas, aros: aros, pastillas: etiquetas, elegido: elegido,
                                    entera: m.seleccion == .musica, rango: rango, resaltado: resaltado, paso: paso, x0: x0,
                                    onda: onda)
        capa.dibujar = { ctx, size in pintarMusica(ctx, size: size, pintura) }
        capa.setNeedsDisplay()
    }

    /// Las columnas de la onda sobre lo visible de la línea. La música corre con el video final: no hay tramos ni cortes que
    /// saltar. Los picos del archivo se piden una vez por pista; al llegar, la barra se vuelve a pintar. Sin pista todavía
    /// (se está preparando) no hay onda.
    private func columnas(_ c: ContextoLinea, _ l: Lectura) -> (CGFloat, CGFloat, [Double]) {
        let m = c.modelo, v = c.vista
        let paso = pasoColumnaOnda(pps: v.pps, fps: c.fps)
        guard let pista = m.musicaDisponible else { memoria = nil; return (CGFloat(paso), 0, []) }
        if memoria?.pista != pista { memoria = (pista, MemoriaBajadaMusica(pista: pista)) }
        guard let bajada = memoria?.bajada else { return (CGFloat(paso), 0, []) }
        guard let picos = m.picosMusica.picos(pista.archivo, hasta: pista.validaHasta) else {
            m.picosMusica.pedir(pista.archivo, hasta: pista.validaHasta) { [weak self] in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.refrescar() } }
            }
            return (CGFloat(paso), 0, [])
        }
        let xa = max(v.xFinal(0), 0), xb = min(v.xFinal(l.duracionFinal), v.ancho)
        guard xb > xa else { return (CGFloat(paso), 0, []) }
        let x0 = xa.rounded(.down)
        let n = Int(((xb - x0) / paso).rounded(.up))
        let audio = m.proyecto.audio
        let envolvente = bajada.envolvente(audio, mapa: l.mapa)
        let normal = bajada.nivelEnPausa(audio, mapa: l.mapa)
        let onda = ondaMusica(picos: picos, desde: v.tFinal(x0), paso: paso / v.pps, columnas: n) {
            normal > 0 ? envolvente.ganancia(en: $0) / normal : 0
        }
        return (CGFloat(paso), CGFloat(x0), onda)
    }

    /// Llegaron los picos: se vuelve a pintar.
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

    // MARK: Qué hay bajo el puntero

    private func golpeFino(_ p: CGPoint, _ c: ContextoLinea) -> GolpeMusica {
        guard let l = leer(c) else { return .nada }
        let v = c.vista
        let rango = c.modelo.rango.flatMap { $0.barra == .audio(.musica) ? (inicio: v.aFinal($0.inicio), fin: v.aFinal($0.fin)) : nil }
        return golpeMusica(x: Double(p.x), y: Double(p.y), tramos: l.tramos, entrada: l.receta.entrada, salida: l.receta.salida,
                           rango: rango, pastillas: pastillas, pedido: { l.pedido.pedido(en: $0) }, vista: v, duracion: l.duracionFinal)
    }

    func golpe(x: CGFloat, y: CGFloat, _ c: ContextoLinea) -> GolpeBarra {
        switch golpeFino(CGPoint(x: x, y: y), c) {
        case .borde(let i, let alInicio): return .borde(i, inicio: alInicio)
        case .linea(let i), .cuerpo(let i), .fundido(let i, _): return .bloque(i)
        case .punta, .lineaRango, .lineaLibre, .nada: return .nada
        }
    }

    func cursor(x: CGFloat, y: CGFloat, _ c: ContextoLinea) -> CursorLinea? {
        cursorMusica(golpeFino(CGPoint(x: x, y: y), c))
    }

    /// Mientras dura el gesto el puntero es el de lo que se está haciendo, aunque el mouse se salga de la pieza.
    func cursorDeGesto() -> CursorLinea? {
        guard let g = gesto else { return nil }
        switch g.modo {
        case .pendiente: return cursorMusica(g.golpe)
        case .volumen: return .subirBajar
        case .fundido, .punta: return .estirar
        case .rango: return .flecha
        case .arrastre:
            if case .borde = g.golpe { return .estirar }
            return .manoCerrada
        }
    }

    /// El puntero pasa por la barra (`p`) o la dejó (nil): lo que queda debajo se resalta (la línea se engrosa, el aro se llena).
    func punteroSobre(_ p: CGPoint?, _ c: ContextoLinea) {
        let nuevo = p.map { golpeFino($0, c) } ?? .nada
        guard nuevo != sobre else { return }
        sobre = nuevo
        if gesto == nil { redibujar(c) }
    }

    // MARK: Mouse

    private enum Modo: Equatable { case pendiente, arrastre, volumen, rango, fundido(Int, entrada: Bool), punta(entrada: Bool) }

    /// Un gesto del mouse: se abre en `ratonAbajo` y se cierra en `ratonArriba`. Los aros responden al primer movimiento. En un
    /// tramo, los primeros 4 pt deciden: de lado lo mueve (o estira, si se tomó de un borde) y hacia arriba o hacia abajo le
    /// cambia el volumen. En vacío, de lado marca un rango; dentro de un rango ya marcado, tirar hacia arriba o hacia abajo
    /// crea el tramo y le mueve el volumen en el mismo gesto.
    private struct Gesto {
        var golpe: GolpeMusica
        var x0: CGFloat, y0: CGFloat
        var modo = Modo.pendiente
        var arrastre: ArrastreBloque?
        /// El tramo al que se le cambia el volumen, su volumen al empezar y desde qué altura se cuenta: donde se apretó o, si
        /// el tramo nace en el gesto, donde nació (así parte del 100 %).
        var indice: Int?
        var volumenInicial = 1.0
        var yVolumen: CGFloat = 0
        var anclas: [Ancla] = []
        var t0 = 0.0
        /// El gesto empezó dentro del rango marcado.
        var enRango = false
        /// El tramo nace en este gesto, sobre este rango (segundos de la grabación). Cada paso de un gesto parte del proyecto
        /// de antes (`enGesto`), así que cada paso lo vuelve a poner, con el volumen de ese paso.
        var rangoNuevo: (inicio: Double, fin: Double)?
        /// El borde que se arrastra es un corte entre este tramo y el que le sigue (pegados): se mueve el corte, y uno crece
        /// lo que el otro se achica.
        var corte: Int?
    }

    func ratonAbajo(_ e: NSEvent, en p: CGPoint, _ c: ContextoLinea) {
        let m = c.modelo
        let g = golpeFino(p, c)
        var nuevo = Gesto(golpe: g, x0: p.x, y0: p.y)
        if let r = m.rango, r.barra == .audio(.musica) {
            let t = c.vista.t(Double(p.x))
            nuevo.enRango = t >= r.inicio && t <= r.fin
        }
        switch g {
        case .fundido(let i, _), .borde(let i, _), .linea(let i), .cuerpo(let i):
            m.seleccion = .tramo(.musica, i)
            m.rango = nil
        case .punta:
            m.seleccion = .musica
            m.rango = nil
        case .nada, .lineaRango, .lineaLibre: break    // se decide al mover o al soltar
        }
        gesto = nuevo
        redibujar(c)
    }

    /// Un deshacer, un rehacer, una tecla o el menú cierran el gesto por fuera en mitad de un arrastre: lo que queda del
    /// arrastre no hace nada. Limpia la guía, la punta, el cuadro quieto y el bucle de sonido.
    private func gestoCerradoPorFuera(_ c: ContextoLinea) -> Bool {
        guard let g = gesto, g.modo != .pendiente, g.modo != .rango, !c.modelo.hayGesto else { return false }
        g.arrastre?.limpiar(c)
        c.linea?.ocultarPunta()
        c.modelo.reproductor?.escucharEnBucle(nil)
        gesto = nil
        redibujar(c)
        return true
    }

    func ratonArrastrado(_ e: NSEvent, en p: CGPoint, _ c: ContextoLinea) {
        if gestoCerradoPorFuera(c) { return }
        guard var g = gesto else { return }
        let m = c.modelo
        if g.modo == .pendiente {
            let dx = abs(p.x - g.x0), dy = abs(p.y - g.y0)
            let tramos = m.proyecto.tramos(.musica)
            switch g.golpe {
            case .fundido(let i, let entrada):
                guard tramos.indices.contains(i) else { return }
                m.empezarGesto()
                g.modo = .fundido(i, entrada: entrada)
            case .punta(let entrada):
                m.empezarGesto()
                g.modo = .punta(entrada: entrada)
            case .borde(let i, let alInicio):
                guard max(dx, dy) >= 3, tramos.indices.contains(i) else { return }
                g.modo = .arrastre
                // Pegado a su vecino, el borde es un corte entre los dos: se mueve el corte.
                if alInicio, m.proyecto.tramosPegados(.musica, i - 1) { g.corte = i - 1 }
                if !alInicio, m.proyecto.tramosPegados(.musica, i) { g.corte = i }
                g.arrastre = ArrastreBloque(seleccion: .tramo(.musica, i), golpe: .borde(i, inicio: alInicio), inicio: tramos[i].inicio,
                                            fin: tramos[i].fin, en: Double(g.x0), contexto: c, prefijos: g.corte == nil,
                                            sinAnclaEn: g.corte == nil ? nil : (alInicio ? tramos[i].inicio : tramos[i].fin))
            case .linea(let i), .cuerpo(let i):
                guard max(dx, dy) >= 4, tramos.indices.contains(i) else { return }
                if dy > dx {
                    g.modo = .volumen
                    g.indice = i
                    g.volumenInicial = tramos[i].volumen
                    g.yVolumen = g.y0                    // desde donde se apretó: volver ahí devuelve el volumen de antes
                    m.empezarGesto()
                    // En pausa suena el tramo en bucle mientras se arrastra, para ajustar de oído (como en Voz y Apps).
                    if !m.reproduciendo { m.reproductor?.escucharEnBucle(rangoDeEscucha(tramos[i], mapa: m.mapa)) }
                } else {
                    g.modo = .arrastre
                    g.arrastre = ArrastreBloque(seleccion: .tramo(.musica, i), golpe: .bloque(i), inicio: tramos[i].inicio,
                                                fin: tramos[i].fin, en: Double(g.x0), contexto: c)
                }
            case .nada, .lineaRango, .lineaLibre:
                // Tirar hacia arriba o hacia abajo donde no hay tramo: nace uno al 100 % y se le mueve el volumen, en un solo
                // paso. Dentro del rango marcado ocupa el rango; si no, todo el trecho libre (entre los tramos vecinos o
                // las puntas de la música).
                var trecho: (inicio: Double, fin: Double)?
                if dy >= 4, dy > dx {
                    if g.enRango, let r = m.rango, r.barra == .audio(.musica) {
                        trecho = (max(r.inicio, 0), min(r.fin, c.duracion))
                    } else {
                        trecho = m.proyecto.trechoLibreMusica(en: c.vista.t(Double(g.x0)), duracion: c.duracion)
                    }
                }
                if let nuevo = trecho {
                    m.reproductor?.pausar()
                    m.empezarGesto()
                    var indice: Int?
                    m.enGesto { indice = $0.ponerTramo(.musica, desde: nuevo.inicio, hasta: nuevo.fin, volumen: 1, fps: c.fps) }
                    guard let indice else {
                        m.cancelarGesto()
                        m.avisar(.tramoCorto)
                        gesto = nil
                        return
                    }
                    m.seleccion = .tramo(.musica, indice)
                    m.rango = nil
                    g.modo = .volumen
                    g.indice = indice
                    g.volumenInicial = 1
                    g.yVolumen = p.y
                    g.rangoNuevo = nuevo
                } else {
                    guard dx >= 3 else { return }
                    g.modo = .rango
                    g.t0 = c.vista.t(Double(g.x0))
                    g.anclas = anclas(proyecto: m.proyecto, clics: m.eventos.clics, cabezal: m.cabezal)
                    m.reproductor?.pausar()
                    m.seleccion = nil
                    m.rango = nil
                }
            }
            gesto = g
        }
        switch g.modo {
        case .pendiente: break
        case .arrastre: arrastrar(g, p, e, c)
        case .volumen: cambiarVolumen(g, p, c)
        case .fundido(let i, let entrada): cambiarFundido(i, entrada: entrada, p, c)
        case .punta(let entrada): cambiarPunta(entrada: entrada, p, c)
        case .rango: marcarRango(g, p, e, c)
        }
    }

    private func arrastrar(_ g: Gesto, _ p: CGPoint, _ e: NSEvent, _ c: ContextoLinea) {
        guard let arrastre = g.arrastre else { return }
        let m = c.modelo, golpe = g.golpe
        arrastre.mover(x: Double(p.x), comando: e.modifierFlags.contains(.command), c) { inicio, fin in
            switch golpe {
            case .borde(let i, let alInicio):
                if let k = g.corte {
                    m.enGesto { $0.moverCorteTramos(.musica, k, a: alInicio ? inicio : fin, fps: c.fps) }
                } else {
                    m.enGesto { $0.fijarBordeTramo(.musica, i, inicio: alInicio, a: alInicio ? inicio : fin, duracion: c.duracion, fps: c.fps) }
                }
            case .linea(let i), .cuerpo(let i):
                m.enGesto { $0.moverTramo(.musica, i, aInicio: inicio, duracion: c.duracion) }
            default: break
            }
        }
    }

    /// Un paso de deshacer al soltar; mientras se tira, la mezcla de la vista previa sigue el volumen en vivo. 2 pt de mouse
    /// son 5 % (`volumenMusicaPorArrastre`): la línea se mueve menos que el puntero, pero el número va a la vista en la punta.
    private func cambiarVolumen(_ g: Gesto, _ p: CGPoint, _ c: ContextoLinea) {
        guard let i = g.indice else { return }
        let m = c.modelo
        guard m.proyecto.tramos(.musica).indices.contains(i) else { return }
        let v = volumenMusicaPorArrastre(inicial: g.volumenInicial, dy: Double(p.y - g.yVolumen))
        if let r = g.rangoNuevo {
            m.enGesto { $0.ponerTramo(.musica, desde: r.inicio, hasta: r.fin, volumen: v, fps: c.fps) }
        } else {
            m.enGesto { $0.cambiarVolumen(.musica, i, v) }
        }
        guard m.proyecto.tramos(.musica).indices.contains(i) else { return }
        let t = m.proyecto.tramos(.musica)[i]
        let punta = puntaVolumenMusica(t.volumen)
        c.linea?.mostrarPunta(en: (t.inicio + t.fin) / 2, texto: punta.texto, detalle: punta.detalle, arrastre: false)
    }

    /// El aro de un tramo: la Entrada crece hacia la izquierda de su borde y la Salida hacia la derecha.
    private func cambiarFundido(_ i: Int, entrada: Bool, _ p: CGPoint, _ c: ContextoLinea) {
        let m = c.modelo, v = c.vista
        guard m.proyecto.tramos(.musica).indices.contains(i) else { return }
        let antes = m.proyecto.tramos(.musica)[i]
        let tf = v.tFinal(Double(p.x))
        let pedido = entrada ? v.aFinal(antes.inicio) - tf : tf - v.aFinal(antes.fin)
        m.enGesto { $0.fijarFundidoTramo(.musica, i, entrada: entrada, a: pedido) }
        guard m.proyecto.tramos(.musica).indices.contains(i) else { return }
        let t = m.proyecto.tramos(.musica)[i]
        let f = fundidos(de: t, carril: .musica)
        let punta = puntaFundidoTramo(entrada: entrada, entrada ? f.entrada : f.salida)
        let aro = entrada ? max(0, v.aFinal(t.inicio) - f.entrada) : min(v.largo(c.duracion), v.aFinal(t.fin) + f.salida)
        c.linea?.mostrarPunta(en: v.aGrabacion(aro), texto: punta.texto, detalle: punta.detalle, arrastre: false)
    }

    /// El aro de una punta de la música: la entrada se mide desde el comienzo del video y la salida desde el final.
    private func cambiarPunta(entrada: Bool, _ p: CGPoint, _ c: ContextoLinea) {
        let m = c.modelo, v = c.vista
        let largo = v.largo(c.duracion)
        let tf = v.tFinal(Double(p.x))
        m.enGesto { $0.fijarFundidoMusica(entrada: entrada, a: entrada ? tf : largo - tf, duracionFinal: largo) }
        guard let receta = m.proyecto.audio.musica else { return }
        let punta = puntaFundidoMusica(entrada: entrada, entrada ? receta.entrada : receta.salida)
        c.linea?.mostrarPunta(en: v.aGrabacion(entrada ? receta.entrada : largo - receta.salida), texto: punta.texto, detalle: punta.detalle,
                              arrastre: false)
    }

    private func marcarRango(_ g: Gesto, _ p: CGPoint, _ e: NSEvent, _ c: ContextoLinea) {
        let m = c.modelo
        let t = c.vista.t(Double(p.x))
        let activo = m.iman && !e.modifierFlags.contains(.command)       // ⌘ apaga el imán solo en este arrastre
        let umbral = 8 / c.vista.pps
        func pegado(_ t: Double) -> Pegado { pegar(t, anclas: g.anclas, umbral: umbral, fps: c.fps, activo: activo) }
        let a = pegado(min(g.t0, t)), b = pegado(max(g.t0, t))
        let ra = min(max(a.t, 0), c.duracion), rb = min(max(b.t, 0), c.duracion)
        m.rango = RangoMarcado(barra: .audio(.musica), inicio: ra, fin: rb)
        let alIzquierda = t < g.t0
        let ancla = (alIzquierda ? a : b).ancla
        let borde = alIzquierda ? ra : rb
        c.linea?.mostrarGuia(en: ancla == nil ? nil : borde)
        let punta = textoDesdeHasta(ra, rb, vista: c.vista)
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
            if g.rangoNuevo != nil, let i = g.indice, m.proyecto.tramos(.musica).indices.contains(i) {
                let v = m.proyecto.tramos(.musica)[i].volumen
                m.avisar(v == 0 ? .tramoSilenciado : .tramoAl(Int((v * 100).rounded())))
            }
        case .fundido, .punta:
            m.terminarGesto()
            c.linea?.ocultarPunta()
        case .rango:
            m.arrastre = nil
            c.linea?.mostrarGuia(en: nil)
            c.linea?.ocultarPunta()
            if let r = m.rango, r.fin - r.inicio < 1 / Double(c.fps) - 1e-9 { m.rango = nil }   // menos de un cuadro no queda
        case .pendiente:
            // Un clic: sobre un tramo o un aro ya lo eligió `ratonAbajo`; donde no hay tramo elige la música completa (así C
            // la divide a ella) y suelta el rango. Salvo en los aros, mueve el cabezal. Un doble clic divide la música ahí.
            m.reproductor?.pausar()
            switch g.golpe {
            case .nada, .lineaRango, .lineaLibre:
                m.seleccion = pistaMusicaVisible(m.proyecto) ? .musica : nil
                m.rango = nil
            case .fundido, .punta:
                sobre = golpeFino(p, c)
                redibujar(c)
                return
            case .borde, .linea, .cuerpo: break
            }
            let t = tiempoCabezalEn(x: min(max(Double(p.x), 0), c.vista.ancho), vista: c.vista, duracion: c.duracion, fps: c.fps)
            if m.cabezal != t { m.cabezal = t }
            if e.clickCount == 2 { m.dividirMusica(en: t) }
        }
        sobre = golpeFino(p, c)
        redibujar(c)
    }

    // MARK: Menú

    func menu(en p: CGPoint, _ c: ContextoLinea) -> NSMenu? {
        let m = c.modelo
        if let r = m.rango, r.barra == .audio(.musica), rangoBajo(x: Double(p.x), inicio: r.inicio, fin: r.fin, vista: c.vista) {
            let menu = NSMenu()
            menu.autoenablesItems = false
            menu.addItem(ItemAccion(L("Silenciar")) { m.ejecutar(.silenciarRango(r)) })
            return menu
        }
        // "Dividir aquí" parte la música donde está el puntero, haya o no un tramo debajo.
        let aqui = tiempoCabezalEn(x: min(max(Double(p.x), 0), c.vista.ancho), vista: c.vista, duracion: c.duracion, fps: c.fps)
        let dividir = ItemAccion(L("Dividir aquí")) {
            if m.cabezal != aqui { m.cabezal = aqui }
            m.dividirMusica(en: aqui)
        }
        // El menú actúa sobre el tramo aunque el puntero esté pegado a un borde: sin umbral de borde.
        let bloques = m.proyecto.tramos(.musica).map { ($0.inicio, $0.fin) }
        guard case .bloque(let i) = golpeBloques(x: Double(p.x), bloques: bloques, vista: c.vista, umbral: 0, anchoMinimo: 8) else {
            guard pistaMusicaVisible(m.proyecto), Double(p.x) >= c.vista.x(0), Double(p.x) <= c.vista.x(c.duracion) else { return nil }
            let menu = NSMenu()
            menu.autoenablesItems = false
            menu.addItem(dividir)
            return menu
        }
        m.seleccion = .tramo(.musica, i)
        m.rango = nil
        let enSilencio = m.proyecto.tramos(.musica)[i].volumen == 0
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(dividir)
        menu.addItem(ItemAccion(enSilencio ? L("Devolver al 100 %") : L("Silenciar")) { m.ejecutar(.alternarSilencio(.musica, i)) })
        menu.addItem(ItemAccion(L("Quitar tramo")) { m.ejecutar(.quitarTramo(.musica, i)) })
        return menu
    }
}

// MARK: Edición que usan la fila de ajustes y la cabecera

extension ModeloEditor {
    /// La Entrada o la Salida de un tramo de Música, desde su campo.
    func fijarFundidoTramo(_ carril: Carril, _ i: Int, entrada: Bool, _ s: Double, enRafaga: Bool) {
        cambiarDeCampo(enRafaga: enRafaga) { $0.fijarFundidoTramo(carril, i, entrada: entrada, a: s) }
    }

    /// La entrada o la salida de toda la música, desde su campo.
    func fijarFundidoMusica(entrada: Bool, _ s: Double, enRafaga: Bool) {
        let largo = mapa.duracionFinal
        cambiarDeCampo(enRafaga: enRafaga) { $0.fijarFundidoMusica(entrada: entrada, a: s, duracionFinal: largo) }
    }

    /// Elige la música completa (su entrada y su salida): desde la cabecera de su pista.
    func elegirMusica() {
        guard pistaMusicaVisible(proyecto) else { return }
        if seleccion != .musica { seleccion = .musica }
        if rango != nil { rango = nil }
    }
}

// MARK: Cabecera

/// La cabecera de la pista: "Música" en gris (o "Audio" y "Música" si no hay otros carriles de Audio) y debajo el estilo. Un
/// clic elige la música completa, con su entrada y su salida en la fila de ajustes. La raya de color y los filetes los pinta
/// `LineaTiempo`.
@MainActor
final class CabeceraMusica: NSView {
    private let primera: Bool
    private let modelo: ModeloEditor
    private var estilo = ""

    init(primera: Bool, modelo: ModeloEditor) {
        self.primera = primera
        self.modelo = modelo
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        toolTip = ayudaCabeceraMusica
        refrescar()
        rastrear()
    }

    required init?(coder: NSCoder) { fatalError("no se usa") }

    override var isFlipped: Bool { true }

    private func rastrear() {
        withObservationTracking({ _ = modelo.proyecto.audio.musica?.estilo }, onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { guard let self else { return }; self.refrescar(); self.rastrear() } }
        })
    }

    private func refrescar() {
        let nuevo = modelo.proyecto.audio.musica.flatMap { estiloMusica($0.estilo)?.nombre } ?? ""
        setAccessibilityLabel(etiquetaCabeceraMusica(estilo: nuevo, primera: primera))
        guard nuevo != estilo else { return }
        estilo = nuevo
        needsDisplay = true
    }

    override func draw(_ r: NSRect) {
        let centro = bounds.height / 2
        let gris = NSFont.systemFont(ofSize: 12, weight: .medium)
        let arriba = estilo.isEmpty ? centro : centro - 8
        if primera {
            let w = escribir(L("Audio"), x: 24, centroY: arriba, NSFont.systemFont(ofSize: 13, weight: .semibold), PaletaEditor.texto.ns)
            escribir(L("Música"), x: 24 + w + 6, centroY: arriba + 0.5, gris, PaletaEditor.gris.ns)
        } else {
            escribir(L("Música"), x: 24, centroY: arriba + 0.5, gris, PaletaEditor.gris.ns)
        }
        guard !estilo.isEmpty else { return }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: NSRect(x: 24, y: 0, width: max(bounds.width - 24 - 11, 0), height: bounds.height)).addClip()
        escribir(estilo, x: 24, centroY: centro + 8.5, NSFont.systemFont(ofSize: 11.5), PaletaEditor.gris.ns)
        NSGraphicsContext.restoreGraphicsState()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Un clic en la cabecera no sube a `LineaTiempo` (que movería el cabezal): devuelve el teclado a la vista raíz.
    override func mouseDown(with e: NSEvent) { devolverTeclado(desde: self) }

    override func mouseUp(with e: NSEvent) {
        if bounds.contains(convert(e.locationInWindow, from: nil)) { modelo.elegirMusica() }
    }

    override func accessibilityPerformPress() -> Bool {
        MainActor.assumeIsolated { modelo.elegirMusica() }
        return true
    }
}

// MARK: Dibujo de la maqueta (`dibujarMusica`)

/// Un aro de fundido: lleno de 6 pt de radio si está resaltado; si no, de 5 con el centro del color de la ventana.
private func aro(_ ctx: CGContext, x: CGFloat, y: CGFloat, lleno: Bool) {
    let r: CGFloat = lleno ? 6 : 5
    ctx.setFillColor(PaletaEditor.Musica.l.cg)
    ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
    guard !lleno else { return }
    ctx.setFillColor(PaletaEditor.ventana.cg)
    ctx.fillEllipse(in: CGRect(x: x - 3, y: y - 3, width: 6, height: 6))
}

private func pintarMusica(_ ctx: CGContext, size: CGSize, _ p: PinturaMusica) {
    rellenar(ctx, PaletaEditor.carril, CGRect(origin: .zero, size: size))
    rellenar(ctx, PaletaEditor.linea, CGRect(x: 0, y: 0, width: size.width, height: 1))
    let v = p.vista
    let y0 = CGFloat(GeometriaMusica.y0), h = CGFloat(GeometriaMusica.h), mid = CGFloat(GeometriaMusica.medio)
    let y100 = CGFloat(GeometriaMusica.y100)
    func x(_ tf: Double) -> CGFloat { CGFloat(v.xFinal(tf)).rounded() }
    let xIni = x(0), xFin = x(p.duracionFinal)
    guard xFin > xIni else { return }
    let bloque = CGRect(x: xIni, y: y0, width: xFin - xIni, height: h)

    /// La línea como camino, para trazarla y para engrosarla por pedazos.
    func trazarLinea() {
        guard let primero = p.linea.first else { return }
        ctx.move(to: primero)
        for q in p.linea.dropFirst() { ctx.addLine(to: q) }
    }
    /// La línea más gruesa entre `a` y `b`: lo que se está por tomar o se está moviendo.
    func engrosar(_ a: CGFloat, _ b: CGFloat) {
        guard b > a else { return }
        ctx.saveGState()
        ctx.clip(to: CGRect(x: a, y: y0, width: b - a, height: h))
        trazarLinea()
        ctx.setLineWidth(4)
        ctx.setLineJoin(.round)
        ctx.setStrokeColor(PaletaEditor.Musica.l.cg)
        ctx.strokePath()
        ctx.restoreGState()
    }

    ctx.saveGState()
    ctx.addPath(redondo(bloque, 6))
    ctx.clip()
    rellenar(ctx, PaletaEditor.Musica.f, bloque)
    // Lo que se aparta del volumen normal, teñido: lo que queda entre la línea y el 100 % (los tramos con sus fundidos y
    // las dos puntas).
    if let primero = p.linea.first, let ultimo = p.linea.last {
        ctx.move(to: CGPoint(x: primero.x, y: y100))
        for q in p.linea { ctx.addLine(to: q) }
        ctx.addLine(to: CGPoint(x: ultimo.x, y: y100))
        ctx.closePath()
        ctx.setFillColor(PaletaEditor.Musica.zona.cg)
        ctx.fillPath()
    }
    // La onda: cómo va a sonar. Donde no suena (o todavía no hay archivo) queda una raya de 1 pt.
    ctx.setFillColor(PaletaEditor.Musica.w.cg)
    let amplitud = h / 2 - 3
    for (k, altura) in p.onda.enumerated() {
        let a = (CGFloat(altura) * amplitud).rounded()
        let cx = p.x0 + CGFloat(k) * p.paso
        if a > 0 { ctx.fill(CGRect(x: cx, y: mid - a, width: p.paso - 1, height: a * 2)) }
        else { ctx.fill(CGRect(x: cx, y: mid, width: p.paso - 1, height: 1)) }
    }
    ctx.restoreGState()

    if let r = p.rango { pintarRango(ctx, r, v, size: size) }

    // La línea: el volumen que pide la persona.
    ctx.saveGState()
    ctx.clip(to: bloque)
    trazarLinea()
    ctx.setLineWidth(2)
    ctx.setLineJoin(.round)
    ctx.setLineCap(.butt)
    ctx.setStrokeColor(PaletaEditor.Musica.l.cg)
    ctx.strokePath()
    ctx.restoreGState()

    // La línea engrosada donde se la está por tomar: en un tramo o dentro del rango marcado.
    if case .linea(let i) = p.resaltado, let t = p.tramos.first(where: { $0.indice == i }) { engrosar(x(t.inicio), x(t.fin)) }
    if case .lineaLibre(let a, let b) = p.resaltado { engrosar(x(a), x(b)) }
    if p.resaltado == .lineaRango, let r = p.rango { engrosar(CGFloat(v.x(r.inicio)).rounded(), CGFloat(v.x(r.fin)).rounded()) }
    // Las esquinas de los tramos, sobre la línea.
    ctx.setFillColor(PaletaEditor.Musica.l.cg)
    for e in p.esquinas { ctx.fillEllipse(in: CGRect(x: e.x - 3, y: e.y - 3, width: 6, height: 6)) }
    // La pastilla de cada tramo y el marco del elegido.
    for t in p.tramos {
        let xa = x(t.inicio), xb = x(t.fin)
        guard xb >= -40, xa <= size.width + 40 else { continue }
        if let pastilla = p.pastillas[t.indice] {
            ctx.addPath(redondo(pastilla.marco, 5))
            ctx.setFillColor(PaletaEditor.Musica.pill.cg)
            ctx.fillPath()
            escribir(pastilla.texto, x: pastilla.marco.minX + 6, centroY: pastilla.marco.minY + 9.5, tipografia(11, .semibold),
                     PaletaEditor.Musica.pillT.ns)
        }
        if p.elegido == t.indice { marcoDeBloque(ctx, CGRect(x: xa - 1, y: y0, width: max(4, xb - xa + 2), height: h), radio: 4) }
    }
    // La música completa elegida: su marco, sin asas (no tiene bordes que arrastrar).
    if p.entera {
        ctx.addPath(redondo(bloque.insetBy(dx: 0.75, dy: 0.75), 6))
        ctx.setStrokeColor(PaletaEditor.texto.cg)
        ctx.setLineWidth(1.5)
        ctx.strokePath()
    }
    // Los aros de fundido, sobre la línea y encima de todo: se agarran antes que lo demás.
    for a in p.aros { aro(ctx, x: a.centro.x, y: a.centro.y, lleno: p.resaltado == a.golpe) }
}
