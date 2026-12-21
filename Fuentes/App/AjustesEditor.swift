import SwiftUI
import AppKit

// La fila de ajustes del editor (diseño 3.6, `.ajustes` de la maqueta): el título de 212 pt a la izquierda y, a la
// derecha, lo que decide `contenidoFila` (Nucleo, con pruebas): los atajos, los ajustes de un pedazo, de un rango, de un zoom o de un bloque de cámara.
// Aquí solo se pinta y se conectan los campos; ninguna regla de qué mostrar vive en esta vista.

private func anchoTexto(_ s: String, _ f: NSFont) -> CGFloat {
    NSAttributedString(string: s, attributes: [.font: f]).size().width
}

// MARK: Piezas de la maqueta

/// `.atajo kbd`: una tecla en su recuadro de 20 pt.
private struct Tecla: View {
    let texto: String

    var body: some View {
        Text(texto)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(PaletaEditor.texto.color)
            .padding(.horizontal, 5)
            .frame(minWidth: 20, minHeight: 20, maxHeight: 20)
            .background(RoundedRectangle(cornerRadius: 5).fill(PaletaEditor.ventana.color))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(PaletaEditor.linea.color, lineWidth: 1))
    }

    /// El ancho que ocupará, para saber cuántos atajos caben.
    static func ancho(_ s: String) -> CGFloat {
        max(20, anchoTexto(s, .systemFont(ofSize: 11.5, weight: .medium)) + 10)
    }
}

/// Una tecla de la fila que se toca: igual que `Tecla` en reposo; con el mouse encima se le pone un fondo suave. Al tocarla,
/// el teclado vuelve a la raíz del editor para que las teclas sigan funcionando.
private struct TeclaBoton: View {
    let texto: String
    let ayuda: String
    let accion: () -> Void
    @State private var encima = false

    var body: some View {
        Button {
            accion()
            devolverTecladoAlEditor()
        } label: {
            Tecla(texto: texto)
                .background(RoundedRectangle(cornerRadius: 5).fill(PaletaEditor.texto.color.opacity(encima ? 0.1 : 0)))
                .contentShape(RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .onHover { encima = $0 }
        .help(ayuda)
        .accessibilityLabel(ayuda)
    }
}

/// El teclado vuelve a la vista raíz de la ventana en primer plano (el botón vive en SwiftUI y no tiene una NSView a mano).
@MainActor private func devolverTecladoAlEditor() {
    guard let w = NSApp.keyWindow, let raiz = w.contentView.flatMap(buscarRaiz) else { return }
    w.makeFirstResponder(raiz)
}

@MainActor private func buscarRaiz(_ v: NSView) -> VistaRaizEditor? {
    if let r = v as? VistaRaizEditor { return r }
    for h in v.subviews { if let r = buscarRaiz(h) { return r } }
    return nil
}

/// `.atajo`: sus teclas y su texto, a 6 pt unas de otras. Las que tienen acción son botones.
private struct AtajoVista: View {
    let atajo: AtajoEditor
    var alTocar: (AccionAtajo) -> Void = { _ in }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(atajo.teclas.enumerated()), id: \.offset) { i, t in
                if let a = i < atajo.acciones.count ? atajo.acciones[i] : nil {
                    TeclaBoton(texto: t, ayuda: "\(atajo.texto) (\(t))") { alTocar(a) }
                } else {
                    Tecla(texto: t)
                }
            }
            Text(atajo.texto).font(.system(size: 12)).foregroundStyle(PaletaEditor.gris.color).lineLimit(1)
        }
        .fixedSize()
    }

    /// Un punto de margen por atajo: SwiftUI y `NSAttributedString` no miden idéntico.
    static func ancho(_ a: AtajoEditor) -> Double {
        let teclas = a.teclas.reduce(0) { $0 + Tecla.ancho($1) }
        return Double(teclas + 6 * CGFloat(a.teclas.count) + anchoTexto(a.texto, .systemFont(ofSize: 12)) + 1)
    }
}

/// `.seg`: un grupo de botones; el activo va en tinta. `activo` apaga todo el grupo (al 40 %).
struct Segmentos: View {
    struct Opcion { let titulo: String; let encendida: Bool; let accion: () -> Void }
    let opciones: [Opcion]
    var activo = true
    var compacto = false
    /// 11 pt a cada lado, como `.seg button` de la hoja de Exportar.
    var holgado = false
    /// `.seg.llena` del panel de estilos: ocupa todo el ancho y reparte los botones por igual.
    var lleno = false
    /// 4 pt a cada lado: la fila de velocidades del pedazo ya lleva ocho botones (×0,5 y ×0,75 incluidos) y en el editor chico tiene que caber.
    var estrecho = false

    var body: some View {
        (lleno ? AnyLayout(RepartoLleno()) : AnyLayout(HStackLayout(spacing: 0))) {
            ForEach(Array(opciones.enumerated()), id: \.offset) { _, o in
                Button(action: o.accion) {
                    Text(o.titulo)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(o.encendida ? PaletaEditor.ventana.color : PaletaEditor.gris.color)
                        .padding(.horizontal, estrecho ? 4 : compacto || lleno ? 6 : holgado ? 11 : 8)
                        .frame(maxWidth: lleno ? .infinity : nil)
                        .frame(height: 24)
                        .background(RoundedRectangle(cornerRadius: 6).fill(o.encendida ? PaletaEditor.texto.color : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(o.encendida ? .isSelected : [])
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8).fill(PaletaEditor.ventana.color))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(PaletaEditor.linea.color, lineWidth: 1))
        .opacity(activo ? 1 : 0.4)
        .disabled(!activo)
        .fixedSize(horizontal: !lleno, vertical: true)
    }
}

/// El reparto de `.seg.llena` (`flex: 1` con el mínimo de CSS): partes iguales, salvo que un botón no quepa con su texto
/// entero; ese se queda con su ancho justo y el resto se reparte entre los demás ("Degradado" junto a Galería, Color e
/// Imagen).
private struct RepartoLleno: Layout {
    private func anchos(_ total: CGFloat, _ hijos: Subviews) -> [CGFloat] {
        let minimos = hijos.map { $0.sizeThatFits(.unspecified).width }
        var fijos = Array(repeating: false, count: hijos.count)
        while true {
            let libre = total - zip(minimos, fijos).reduce(0) { $0 + ($1.1 ? $1.0 : 0) }
            let quedan = fijos.filter { !$0 }.count
            guard quedan > 0 else { break }
            let parte = max(libre, 0) / CGFloat(quedan)
            let nuevos = hijos.indices.filter { !fijos[$0] && minimos[$0] > parte }
            if nuevos.isEmpty { return hijos.indices.map { fijos[$0] ? minimos[$0] : parte } }
            for i in nuevos { fijos[i] = true }
        }
        return minimos
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let total = proposal.width ?? subviews.reduce(0) { $0 + $1.sizeThatFits(.unspecified).width }
        let a = anchos(total, subviews)
        let alto = zip(subviews, a).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }.max() ?? 0
        return CGSize(width: total, height: alto)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (s, w) in zip(subviews, anchos(bounds.width, subviews)) {
            s.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
                    proposal: ProposedViewSize(width: w, height: bounds.height))
            x += w
        }
    }
}

/// `.btn`: 28 pt con su tecla en gris ("Cortar ⌫"); sin tecla, solo el título.
struct BotonFila: View {
    let titulo: String
    var tecla = ""
    let accion: () -> Void
    @State private var encima = false

    var body: some View {
        Button(action: accion) {
            HStack(spacing: 6) {
                Text(titulo).font(.system(size: 12.5, weight: .medium)).foregroundStyle(PaletaEditor.texto.color)
                if !tecla.isEmpty { Text(tecla).font(.system(size: 11.5)).foregroundStyle(PaletaEditor.gris.color) }
            }
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 7).fill(encima ? PaletaEditor.hover.color : .clear))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(PaletaEditor.linea.color, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { encima = $0 }
        .fixedSize()
    }
}

/// `.campo`: la etiqueta en gris y su control.
struct Campo<Contenido: View>: View {
    let etiqueta: String?
    @ViewBuilder let contenido: Contenido

    var body: some View {
        HStack(spacing: 6) {
            if let etiqueta { Text(etiqueta).font(.system(size: 12.5)).foregroundStyle(PaletaEditor.gris.color).lineLimit(1) }
            contenido
        }
        .fixedSize()
    }
}

// MARK: Campos de tiempo y de velocidad

/// Empieza y Termina: un tiempo en m:ss,cc del video final (decisión 1 de 1.2), como la regla y el reloj. `valor` y lo
/// que recibe y devuelve `aplicar` son segundos de la grabación, lo que guardan los bloques: el campo muestra
/// `aFinal(valor)` y lo escrito se limita al video final, va a su cuadro y vuelve con `vueltaCampo`: un bloque por el mapa
/// (con `esFin`, un Termina en una unión se queda antes de lo cortado), un pedazo desde sí mismo. `aplicar` lo lleva al modelo (donde `fijarInicio` y `fijarFin` lo limitan a
/// sus vecinos) y devuelve el valor que quedó; su segundo parámetro dice si va dentro de una ráfaga de flechas (un gesto).
/// Escribir y confirmar es un solo paso de deshacer; una ráfaga de flechas también, y Esc la abandona. `duracion` es la
/// de la grabación.
struct CampoTiempoEditor: View {
    let modelo: ModeloEditor
    let etiqueta: String
    var mostrarEtiqueta = true
    let valor: Double
    let activo: Bool
    let fps: Int
    let duracion: Double
    /// Cómo vuelve a la grabación lo escrito (`vueltaCampo`).
    let vuelta: VueltaCampo
    var dibujada = false
    let aplicar: (Double, Bool) -> Double

    var body: some View {
        Campo(etiqueta: mostrarEtiqueta ? etiqueta : nil) {
            CajaCampo(etiqueta: etiqueta, texto: formatoTiempo(modelo.mapa.aFinal(valor)), ancho: 60, activa: activo, dibujada: dibujada,
                      confirmar: confirmar, paso: paso, cancelar: { modelo.cerrarCampo(cancelando: true) })
        }
    }

    /// Un tiempo del video final, al cuadro, de vuelta a la grabación. El mapa y el contenido se leen cada vez: en una
    /// ráfaga de flechas cada paso puede cambiarlos.
    private func nuevo(_ tf: Double) -> Double {
        let mapa = modelo.mapa
        let t = vueltaCampo(cuadroMasCercano(min(tf, mapa.duracionFinal), fps: fps), vuelta, contenido: modelo.proyecto.contenido, mapa: mapa)
        return min(max(t, 0), duracion)
    }

    private func confirmar(_ s: String) {
        let mapa = modelo.mapa
        let t = nuevo(confirmarCampoTiempo(s, actual: mapa.aFinal(valor), duracion: mapa.duracionFinal))
        if abs(mapa.aFinal(t) - mapa.aFinal(valor)) > 1e-9 { _ = aplicar(t, modelo.gestoDeCampoAbierto) }
        modelo.cerrarCampo(cancelando: false)
    }

    private func paso(_ flecha: Int, _ mayusculas: Bool, _ s: String, _ enRafaga: Bool) -> String {
        let mapa = modelo.mapa
        let base = confirmarCampoTiempo(s, actual: mapa.aFinal(valor), duracion: mapa.duracionFinal)
        let quedo = aplicar(nuevo(pasoCampoTiempo(base, flecha: flecha, mayusculas: mayusculas, fps: fps)), enRafaga)
        return formatoTiempo(modelo.mapa.aFinal(quedo))
    }
}

/// La caja "×" de la velocidad: de 0,5 a 20, con las mismas reglas de gesto que los tiempos.
private struct CampoVelocidad: View {
    let modelo: ModeloEditor
    let valor: Double
    var dibujada = false
    var activo = true
    let aplicar: (Double, Bool) -> Void

    private func numero(_ v: Double) -> String { String(formatoVelocidad(v).dropFirst()) }

    var body: some View {
        CajaCampo(etiqueta: L("Velocidad"), texto: numero(valor), ancho: 36, unidad: "×", activa: activo, dibujada: dibujada,
                  confirmar: { s in
                      let v = confirmarCampoVelocidad(s, actual: valor)
                      if abs(v - valor) > 1e-9 { aplicar(v, modelo.gestoDeCampoAbierto) }
                      modelo.cerrarCampo(cancelando: false)
                  },
                  paso: { flecha, mayusculas, s, enRafaga in
                      let base = confirmarCampoVelocidad(s, actual: valor)
                      let v = pasoCampoVelocidad(base, flecha: flecha, mayusculas: mayusculas)
                      aplicar(v, enRafaga)
                      return numero(v)
                  },
                  cancelar: { modelo.cerrarCampo(cancelando: true) })
    }
}

// MARK: La fila

/// `.ajustes`: 52 pt con el filete de arriba dentro.
struct FilaAjustesEditor: View {
    let modelo: ModeloEditor
    /// Las muestras pintan el texto de los campos en lugar de usar un campo de AppKit.
    var dibujada = false
    @Environment(\.accessibilityReduceMotion) private var sinMovimiento
    @State private var avisoVisible: Bool
    @State private var ultimoAviso: String

    init(modelo: ModeloEditor, dibujada: Bool = false) {
        self.modelo = modelo
        self.dibujada = dibujada
        _avisoVisible = State(initialValue: modelo.aviso != nil)
        _ultimoAviso = State(initialValue: modelo.aviso ?? "")
    }

    var body: some View {
        let contenido = contenidoFila(proyecto: modelo.proyecto, seleccion: modelo.seleccion, rango: rangoDeContenido, mapa: modelo.mapa)
        HStack(spacing: 0) {
            titulo(contenido)
                .padding(.leading, 16).padding(.trailing, 12)
                .frame(width: MedidasEditor.cabeceras - 1, alignment: .leading)
                .frame(maxHeight: .infinity)
            Rectangle().fill(PaletaEditor.linea.color).frame(width: 1)
            cuerpo(contenido)
        }
        .frame(height: MedidasEditor.ajustes)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .top) { Rectangle().fill(PaletaEditor.linea.color).frame(height: 1) }
        .overlay(alignment: .trailing) { aviso }
        .onChange(of: modelo.aviso) { _, nuevo in
            if let nuevo { ultimoAviso = nuevo }
            if sinMovimiento { avisoVisible = nuevo != nil } else { withAnimation(.easeInOut(duration: 0.25)) { avisoVisible = nuevo != nil } }
        }
    }

    /// El rango marcado (de Contenido o de Audio); `contenidoFila` decide qué fila le toca según su barra.
    private var rangoDeContenido: RangoMarcado? {
        guard let r = modelo.rango, r.fin > r.inicio else { return nil }
        return r
    }

    // MARK: Título

    @ViewBuilder private func titulo(_ c: ContenidoFila) -> some View {
        let (nombre, pequeno): (String, String?) = switch c {
        case .atajos: (L("Atajos"), nil)
        case .pedazo(let f): (L("Contenido"), f.duracion)
        case .rango(let f): (L("Rango en Contenido"), f.duracion)
        case .zoom(let f): (f.titulo, f.duracion)
        case .camara(let f): (L("Cámara"), f.duracion)
        case .tramo(let f): (f.titulo, f.duracion)
        case .rangoAudio(let f, let carril): (tituloRangoAudio(carril), f.duracion)
        case .musica(let f): (L("Música"), f.estilo.isEmpty ? nil : f.estilo)
        case .tapar(let f): (L("Tapar"), f.duracion)
        case .grupo(let f): (f.titulo, nil)
        case .subtitulo(let f): (L("Subtítulo"), f.duracion)
        }
        // Si la ayuda no cabe en la fila (ventana angosta), queda como ayuda emergente del título.
        let ayuda: String = switch c {
        case .pedazo(let f): f.ayuda
        case .zoom(let f): f.ayuda
        case .camara(let f): f.ayuda
        case .tramo(let f): f.ayuda
        case .musica(let f): f.ayuda
        case .tapar(let f): f.ayuda
        case .grupo(let f): f.ayuda
        case .subtitulo(let f): f.ayuda
        case .rangoAudio(_, let carril): carril == .musica ? ayudaRangoMusica : ""
        case .atajos, .rango: ""
        }
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(nombre).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            if let pequeno {
                Text(pequeno).font(.system(size: 12)).monospacedDigit().foregroundStyle(PaletaEditor.gris.color).lineLimit(1)
            }
        }
        .help(ayuda)
    }

    // MARK: Cuerpo

    @ViewBuilder private func cuerpo(_ c: ContenidoFila) -> some View {
        switch c {
        case .atajos:
            AtajosDeLaFila(modelo: modelo)
        case .pedazo(let f):
            if case .pedazo(let i) = modelo.seleccion {
                // De más a menos: con la ventana angosta se va primero la ayuda y luego las etiquetas (como en los atajos,
                // lo que no cabe se esconde entero y no se corta a la mitad).
                ViewThatFits(in: .horizontal) {
                    filaPedazo(f, i, ayuda: true, etiquetas: true)
                    filaPedazo(f, i, ayuda: false, etiquetas: true)
                    filaPedazo(f, i, ayuda: false, etiquetas: false)
                }
                .padding(.horizontal, 18)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .clipped()
            }
        case .tramo(let f):
            if case .tramo(let carril, let i) = modelo.seleccion, modelo.proyecto.tramos(carril).indices.contains(i) {
                ViewThatFits(in: .horizontal) {
                    FilaDeTramo(modelo: modelo, f: f, carril: carril, i: i, ayuda: true, etiquetas: true, dibujada: dibujada)
                    FilaDeTramo(modelo: modelo, f: f, carril: carril, i: i, ayuda: false, etiquetas: true, dibujada: dibujada)
                    FilaDeTramo(modelo: modelo, f: f, carril: carril, i: i, ayuda: false, etiquetas: false, dibujada: dibujada)
                }
                .padding(.horizontal, 18)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .clipped()
            }
        case .rangoAudio(let f, let carril):
            FilaDeRangoAudio(modelo: modelo, f: f, carril: carril, dibujada: dibujada)
                .padding(.horizontal, 18)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .clipped()
        case .musica(let f):
            ViewThatFits(in: .horizontal) {
                FilaDeMusica(modelo: modelo, f: f, ayuda: true, dibujada: dibujada)
                FilaDeMusica(modelo: modelo, f: f, ayuda: false, dibujada: dibujada)
            }
            .padding(.horizontal, 18)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .clipped()
        case .rango(let f):
            filaRango(f)
                .padding(.horizontal, 18)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .zoom(let f):
            if case .zoom(let i) = modelo.seleccion, modelo.proyecto.zooms.indices.contains(i) {
                ViewThatFits(in: .horizontal) {
                    FilaDeZoom(modelo: modelo, f: f, i: i, ayuda: true, etiquetas: true, dibujada: dibujada)
                    FilaDeZoom(modelo: modelo, f: f, i: i, ayuda: false, etiquetas: true, dibujada: dibujada)
                    FilaDeZoom(modelo: modelo, f: f, i: i, ayuda: false, etiquetas: false, dibujada: dibujada)
                }
                .padding(.horizontal, 18)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .clipped()
            }
        case .tapar(let f):
            if case .tapar(let i) = modelo.seleccion, modelo.proyecto.bloquesTapar.indices.contains(i) {
                ViewThatFits(in: .horizontal) {
                    FilaDeTapar(modelo: modelo, f: f, i: i, ayuda: true, etiquetas: true, dibujada: dibujada)
                    FilaDeTapar(modelo: modelo, f: f, i: i, ayuda: false, etiquetas: true, dibujada: dibujada)
                    FilaDeTapar(modelo: modelo, f: f, i: i, ayuda: false, etiquetas: false, dibujada: dibujada)
                }
                .padding(.horizontal, 18)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .clipped()
            }
        case .subtitulo(let f):
            if case .subtitulo(let i) = modelo.seleccion, modelo.proyecto.bloquesSubtitulos.indices.contains(i) {
                ViewThatFits(in: .horizontal) {
                    FilaDeSubtitulo(modelo: modelo, f: f, i: i, ayuda: true, dibujada: dibujada)
                    FilaDeSubtitulo(modelo: modelo, f: f, i: i, ayuda: false, dibujada: dibujada)
                }
                .padding(.horizontal, 18)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .clipped()
                .id(i)                                   // otro subtítulo: el campo de texto empieza con su texto
            }
        case .grupo(let f):
            ViewThatFits(in: .horizontal) {
                FilaDeGrupo(modelo: modelo, f: f, ayuda: true)
                FilaDeGrupo(modelo: modelo, f: f, ayuda: false)
            }
            .padding(.horizontal, 18)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .clipped()
        case .camara(let f):
            if case .camara(let i) = modelo.seleccion, modelo.proyecto.camara.indices.contains(i) {
                ViewThatFits(in: .horizontal) {
                    FilaDeCamara(modelo: modelo, f: f, i: i, ayuda: true, etiquetas: true, dibujada: dibujada)
                    FilaDeCamara(modelo: modelo, f: f, i: i, ayuda: false, etiquetas: true, dibujada: dibujada)
                    FilaDeCamara(modelo: modelo, f: f, i: i, ayuda: false, etiquetas: false, dibujada: dibujada)
                }
                .padding(.horizontal, 18)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .clipped()
            }
        }
    }

    private func filaPedazo(_ f: FilaPedazo, _ i: Int, ayuda: Bool, etiquetas: Bool) -> some View {
        let duracion = modelo.eventos.duracion
        return HStack(spacing: etiquetas ? 12 : 8) {
            CampoTiempoEditor(modelo: modelo, etiqueta: L("Empieza"), mostrarEtiqueta: etiquetas, valor: modelo.proyecto.contenido[i].inicio,
                              activo: f.empiezaActiva, fps: modelo.fps, duracion: duracion, vuelta: .pedazo(i), dibujada: dibujada) { t, r in
                modelo.fijarInicio(pedazo: i, t, enRafaga: r)
            }
            CampoTiempoEditor(modelo: modelo, etiqueta: L("Termina"), mostrarEtiqueta: etiquetas, valor: modelo.proyecto.contenido[i].fin,
                              activo: f.terminaActiva, fps: modelo.fps, duracion: duracion, vuelta: .pedazo(i), dibujada: dibujada) { t, r in
                modelo.fijarFin(pedazo: i, t, enRafaga: r)
            }
            HStack(spacing: 6) {
                if etiquetas { Text(L("Velocidad")).font(.system(size: 12.5)).foregroundStyle(PaletaEditor.gris.color) }
                Segmentos(opciones: velocidadesRapidas.map { v in
                    .init(titulo: formatoVelocidad(v), encendida: abs(f.velocidad - v) < 1e-9) { modelo.cambiarVelocidad(pedazo: i, v) }
                }, activo: f.velocidadActiva, compacto: !etiquetas, estrecho: !etiquetas)
                CampoVelocidad(modelo: modelo, valor: f.velocidad, dibujada: dibujada, activo: f.velocidadActiva) { v, r in
                    modelo.cambiarDeCampo(enRafaga: r) { $0.cambiarVelocidad(i, v) }
                }
            }
            .fixedSize()
            HStack(spacing: 6) {
                if etiquetas { Text(L("Sonido")).font(.system(size: 12.5)).foregroundStyle(PaletaEditor.gris.color) }
                Segmentos(opciones: [
                    .init(titulo: L("Acelerado"), encendida: f.sonidoEfectivo == .acelerado) { modelo.cambiarSonido(pedazo: i, .acelerado) },
                    .init(titulo: L("En silencio"), encendida: f.sonidoEfectivo == .silencio) { modelo.cambiarSonido(pedazo: i, .silencio) },
                ], activo: f.sonidoActivo, compacto: !etiquetas)
            }
            .fixedSize()
            // Dividir a la vista junto a Cortar: en la primera prueba no se encontraba cómo separar un pedazo (solo estaba la tecla C y el clic derecho).
            BotonFila(titulo: L("Dividir"), tecla: "C") { modelo.dividirAqui(modelo.cabezal) }
            BotonFila(titulo: f.botonCorte, tecla: "⌫") { modelo.cortarORecuperar(i) }
            if ayuda {
                Text(f.ayuda).font(.system(size: 12.5)).monospacedDigit().foregroundStyle(PaletaEditor.gris.color).lineLimit(1)
            }
        }
    }

    private func filaRango(_ f: FilaRango) -> some View {
        HStack(spacing: 16) {
            let partes = f.desdeHasta.components(separatedBy: " a ")
            HStack(spacing: 4) {
                ForEach(Array(partes.enumerated()), id: \.offset) { k, p in
                    if k > 0 { Text("a").foregroundStyle(PaletaEditor.gris.color) }
                    Text(p).fontWeight(.semibold).foregroundStyle(PaletaEditor.texto.color)
                }
            }
            .font(.system(size: 12.5)).monospacedDigit().fixedSize()
            BotonFila(titulo: L("Cortar el rango"), tecla: "⌫") { modelo.cortarRangoMarcado() }
            Campo(etiqueta: L("Velocidad")) {
                Segmentos(opciones: velocidadesRapidas.map { v in
                    .init(titulo: formatoVelocidad(v), encendida: false) { modelo.cambiarVelocidadDelRango(v) }
                })
            }
            BotonFila(titulo: L("Descartar rango"), tecla: "esc") { modelo.rango = nil }
        }
    }

    // MARK: Aviso

    /// `.aviso`: a la derecha, sobre lo demás, con un degradé desde el blanco; el texto del último aviso del editor.
    private var aviso: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [PaletaEditor.ventana.color.opacity(0), PaletaEditor.ventana.color], startPoint: .leading, endPoint: .trailing)
                .frame(width: 16)
            Text(ultimoAviso)
                .font(.system(size: 12.5)).foregroundStyle(PaletaEditor.gris.color).lineLimit(1).fixedSize()
                .padding(.horizontal, 18)
                .frame(maxHeight: .infinity)
                .background(PaletaEditor.ventana.color)
        }
        .padding(.top, 1)
        .opacity(avisoVisible ? 1 : 0)
        .allowsHitTesting(false)
        .accessibilityHidden(!avisoVisible)
    }
}

/// Sin nada elegido: los atajos que caben, enteros, y el botón "?" que abre la lista completa.
private struct AtajosDeLaFila: View {
    let modelo: ModeloEditor

    var body: some View {
        HStack(spacing: 0) {
            GeometryReader { g in
                let caben = atajosQueCaben(atajosFila, ancho: Double(g.size.width), anchoDe: AtajoVista.ancho)
                HStack(spacing: 16) { ForEach(Array(caben.enumerated()), id: \.offset) { _, a in AtajoVista(atajo: a, alTocar: modelo.atenderAtajo) } }
                    .frame(width: g.size.width, height: g.size.height, alignment: .leading)
            }
            Button { modelo.hojaAtajos.toggle() } label: {
                Text("?").font(.system(size: 11.5, weight: .medium)).foregroundStyle(PaletaEditor.gris.color)
                    .frame(width: 20, height: 20)
                    .overlay(Circle().strokeBorder(PaletaEditor.linea.color, lineWidth: 1))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(.leading, 12)
            .help(L("Ver todos los atajos (?)"))
            .accessibilityLabel(L("Ver todos los atajos"))
        }
        .padding(.horizontal, 18)
    }
}

// MARK: Hoja de atajos

/// "Atajos del editor": `atajosCompletos` en dos columnas sobre el velo de la hoja de la maqueta. Esc o ? la cierran (el
/// teclado lo atiende la vista raíz), y también un clic fuera o el botón.
struct HojaAtajos: View {
    let modelo: ModeloEditor

    var body: some View {
        let mitad = (atajosCompletos.count + 1) / 2
        ZStack(alignment: .top) {
            Color(red: 10 / 255, green: 10 / 255, blue: 14 / 255).opacity(0.22)
                .contentShape(Rectangle())
                .onTapGesture { modelo.hojaAtajos = false }
            VStack(alignment: .leading, spacing: 0) {
                Text(L("Atajos del editor")).font(.system(size: 17, weight: .semibold)).tracking(-0.015 * 17)
                HStack(alignment: .top, spacing: 32) {
                    columna(Array(atajosCompletos.prefix(mitad)))
                    columna(Array(atajosCompletos.dropFirst(mitad)))
                }
                .padding(.top, 12)
                HStack {
                    Spacer(minLength: 0)
                    BotonFila(titulo: L("Cerrar"), tecla: "esc") { modelo.hojaAtajos = false }
                }
                .padding(.top, 18)
            }
            .padding(.horizontal, 24).padding(.vertical, 20)
            .frame(width: 720)
            .background {
                // La sombra va solo en el fondo: sobre todo el conjunto emborronaría el texto.
                UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12)
                    .fill(PaletaEditor.ventana.color)
                    .shadow(color: .black.opacity(0.28), radius: 30, y: 24)
            }
            .overlay(UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12)
                .strokeBorder(Color.black.opacity(0.2), lineWidth: 0.5))
        }
        .padding(.top, MedidasEditor.barraTitulo)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Atajos del editor"))
    }

    private func columna(_ items: [AtajoEditor]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { k, a in
                HStack(alignment: .center, spacing: 12) {
                    Text(a.texto).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    HStack(spacing: 4) { ForEach(Array(a.teclas.enumerated()), id: \.offset) { _, t in Tecla(texto: t) } }.fixedSize()
                }
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .bottom) { Rectangle().fill(PaletaEditor.linea.color).frame(height: 1) }
                .overlay(alignment: .top) { if k == 0 { Rectangle().fill(PaletaEditor.linea.color).frame(height: 1) } }
            }
        }
        .frame(width: 316)
    }
}

// MARK: Cambios que hacen los campos

extension ModeloEditor {
    /// Un cambio de un campo. Una confirmación suelta es un solo paso de deshacer (`cambiar`); las flechas dentro de un campo
    /// en edición van en un gesto que se abre con la primera y se cierra con `cerrarCampo`: la vista se actualiza en vivo y
    /// al final queda un solo paso.
    func cambiarDeCampo(enRafaga: Bool, _ cambio: (inout Proyecto) -> Void) {
        if enRafaga {
            if !hayGesto { empezarGesto(); gestoDeCampo = true }
            enGesto(cambio)
        } else {
            cambiar(cambio)
        }
    }

    /// Hay una ráfaga de flechas abierta por un campo (no un arrastre ni otro gesto).
    var gestoDeCampoAbierto: Bool { hayGesto && gestoDeCampo }

    /// Cierra la ráfaga de un campo: ↩, salir del campo o un clic fuera dejan el paso; Esc lo abandona sin paso. Solo toca
    /// el gesto que abrió un campo: el arrastre de una barra que siga abierto no se cierra ni se cancela desde aquí.
    func cerrarCampo(cancelando: Bool) {
        guard gestoDeCampoAbierto else { return }
        gestoDeCampo = false
        if cancelando { cancelarGesto() } else { terminarGesto() }
    }

    /// Devuelven el valor que quedó, que puede ser otro si un vecino lo limitó.
    func fijarInicio(pedazo i: Int, _ t: Double, enRafaga: Bool) -> Double {
        cambiarDeCampo(enRafaga: enRafaga) { $0.fijarInicio(i, t, fps: fps) }
        return proyecto.contenido.indices.contains(i) ? proyecto.contenido[i].inicio : t
    }

    func fijarFin(pedazo i: Int, _ t: Double, enRafaga: Bool) -> Double {
        cambiarDeCampo(enRafaga: enRafaga) { $0.fijarFin(i, t, fps: fps) }
        return proyecto.contenido.indices.contains(i) ? proyecto.contenido[i].fin : t
    }
}
