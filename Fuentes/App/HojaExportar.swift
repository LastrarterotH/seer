import SwiftUI
import AppKit

// La hoja de Exportar y los controles de la barra de título (diseño 3.10, decisiones 18, 19 y 26).

/// Lo que muestra el botón Exportar de la barra de título.
enum EstadoExportarEditor: Equatable {
    case libre
    case exportando(Double)
    case listo(URL)
}

// MARK: La hoja

/// El contenido de la hoja: 430 pt, márgenes de 20 y 24. Abre con la elección de `proyecto.salida`. Exportar entrega la
/// `Salida` elegida; quien la recibe la guarda sin paso de deshacer y exporta.
struct HojaExportar: View {
    let modelo: ModeloEditor
    let alCancelar: () -> Void
    let alExportar: (Salida) -> Void
    @State private var alto: Int
    /// "Original": el alto de la grabación, o el doble si es de una pantalla sin Retina, en vez de 1080 o 1440
    /// (`salidaOriginal`).
    @State private var original: Bool
    @State private var fps: Int
    @State private var codec: Codec
    /// Con subtítulos: dibujados en el video, en un .srt junto a él, las dos cosas o ninguna.
    @State private var subtitulosEnVideo: Bool
    @State private var subtitulosEnArchivo: Bool
    /// La lista de capítulos ya se copió: el botón lo dice hasta cerrar la hoja.
    @State private var capitulosCopiados = false

    init(modelo: ModeloEditor, alCancelar: @escaping () -> Void, alExportar: @escaping (Salida) -> Void) {
        self.modelo = modelo
        self.alCancelar = alCancelar
        self.alExportar = alExportar
        let s = modelo.proyecto.salida
        _alto = State(initialValue: altoAlAbrir(modelo.proyecto, eventos: modelo.eventos))
        // Redes: no hay "Original" (el recorte ya se agranda; ver `opcionesResolucion`).
        _original = State(initialValue: !modelo.proyecto.estilo.proporcion.recortaLaGrabacion
                              && abreEnOriginal(modelo.proyecto, eventos: modelo.eventos))
        _fps = State(initialValue: s.fps == 30 ? 30 : 60)
        _codec = State(initialValue: s.codec)
        _subtitulosEnVideo = State(initialValue: modelo.proyecto.dibujaSubtitulos)
        _subtitulosEnArchivo = State(initialValue: modelo.proyecto.escribeSubtitulos)
    }

    /// 1080p es 1920 × 1080; 1440p, 2560 × 1440, y Original, el alto de la grabación (o el doble, sin Retina).
    private var salida: Salida {
        var s = salidaFija(alto)
        if original { s = salidaOriginal(s, estilo: modelo.proyecto.estilo, eventos: modelo.eventos) }
        return s
    }

    private func salidaFija(_ alto: Int) -> Salida {
        var s = modelo.proyecto.salida
        s.ancho = alto == 1440 ? 2560 : 1920
        s.alto = alto
        s.fps = fps
        s.codec = codec
        return s
    }

    /// La línea bajo las opciones con "Original" elegido (`fraseOriginal`): que sale al doble, o que así no se agranda. nil
    /// si la grabación no tiene nada que decir.
    private var fraseTamano: String? {
        modelo.proyecto.estilo.proporcion.recortaLaGrabacion ? nil : fraseOriginal(estilo: modelo.proyecto.estilo, eventos: modelo.eventos)
    }

    /// La línea con 1080p o 1440p elegido y el Tamaño en la marca de esa resolución (`fraseTamanoReal`).
    private func fraseReal(_ alto: Int) -> String? {
        fraseTamanoReal(alto: alto, estilo: modelo.proyecto.estilo, eventos: modelo.eventos)
    }

    /// Las frases que la hoja puede mostrar, con cuál va ahora. Todas ocupan su lugar aunque no se vean: la hoja se mide
    /// una sola vez al abrirse.
    private var frases: [(texto: String, visible: Bool)] {
        var r: [(String, Bool)] = []
        if let f = fraseTamano { r.append((f, original)) }
        for a in [1080, 1440] {
            if let f = fraseReal(a) { r.append((f, !original && alto == a)) }
        }
        return r
    }

    /// 1080p, 1440p y Original. En las proporciones de redes no va Original: el video saldría del tamaño del recorte (en
    /// 9:16, un tercio del ancho de la grabación), más chico que 1080p.
    private func opcionesResolucion(redes: Bool) -> [(String, Bool, () -> Void)] {
        var r: [(String, Bool, () -> Void)] = [("1080p", !original && alto == 1080, { alto = 1080; original = false }),
                                               ("1440p", !original && alto == 1440, { alto = 1440; original = false })]
        if !redes { r.append((L("Original"), original, { original = true })) }
        return r
    }

    var body: some View {
        let duracion = modelo.mapa.duracionFinal
        let proporcion = modelo.proyecto.estilo.proporcion
        let real = salidaReal(salida, proporcion: proporcion, grabacion: modelo.eventos.tamanoPuntos)
        let peso = pesoEstimado(duracionFinal: duracion, salida: real, conAudio: true)
        let motivo = modelo.motivoSinExportar
        VStack(alignment: .leading, spacing: 0) {
            Text(L("Exportar video")).font(.system(size: 17, weight: .semibold)).tracking(-0.015 * 17)
            Text(subtituloHoja(duracionFinal: duracion, bytes: peso))
                .font(.system(size: 12.5).monospacedDigit())
                .foregroundStyle(PaletaEditor.gris.color)
                .padding(.top, 2)
            VStack(spacing: 0) {
                fila(L("Resolución"), opciones: opcionesResolucion(redes: proporcion.recortaLaGrabacion))
                fila(L("Cuadros por segundo"), opciones: [("60", fps == 60, { fps = 60 }), ("30", fps == 30, { fps = 30 })])
                fila(L("Formato"), opciones: [("H.264", codec == .h264, { codec = .h264 }), ("HEVC", codec == .hevc, { codec = .hevc })])
                // Cada opción se prende y se apaga sola: se pueden las dos, una o ninguna.
                if !modelo.proyecto.bloquesSubtitulos.isEmpty {
                    fila(L("Subtítulos"), opciones: [(L("En el video"), subtitulosEnVideo, { subtitulosEnVideo.toggle() }),
                                                  ("Archivo .srt", subtitulosEnArchivo, { subtitulosEnArchivo.toggle() })])
                }
                if !modelo.marcadores.isEmpty { filaCapitulos }
            }
            .overlay(alignment: .top) { Rectangle().fill(PaletaEditor.linea.color).frame(height: 1) }
            .padding(.top, 12)
            if proporcion == .grabacion || proporcion.recortaLaGrabacion {
                Text(L("Medidas del video: \(medidasEnPixeles(real.ancho, real.alto))"))
                    .font(.system(size: 11.5).monospacedDigit())
                    .foregroundStyle(PaletaEditor.gris.color)
                    .padding(.top, 8)
            }
            let frases = frases
            if !frases.isEmpty {
                ZStack(alignment: .topLeading) {
                    ForEach(Array(frases.enumerated()), id: \.offset) { _, f in
                        Text(f.texto)
                            .font(.system(size: 11.5))
                            .foregroundStyle(PaletaEditor.gris.color)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .opacity(f.visible ? 1 : 0)
                            .accessibilityHidden(!f.visible)
                    }
                }
                .padding(.top, 8)
            }
            HStack(spacing: 8) {
                if let motivo {
                    Text(texto(motivo)).font(.system(size: 12)).foregroundStyle(PaletaEditor.gris.color).lineLimit(1)
                }
                Spacer(minLength: 0)
                Button(action: alCancelar) {
                    Text(L("Cancelar"))
                        .font(.system(size: 12.5, weight: .medium))
                        .padding(.horizontal, 12).frame(height: 28)
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(PaletaEditor.linea.color, lineWidth: 1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                Button {
                    modelo.subtitulosElegidos = modelo.proyecto.bloquesSubtitulos.isEmpty
                        ? nil : (subtitulosEnVideo, subtitulosEnArchivo)
                    alExportar(salida)
                } label: {
                    Text(L("Exportar"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(PaletaEditor.ventana.color)
                        .frame(minWidth: 96).frame(height: 28)
                        .background(RoundedRectangle(cornerRadius: 7).fill(PaletaEditor.texto.color))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
                .disabled(motivo != nil)
                .opacity(motivo == nil ? 1 : 0.4)
                .help(motivo.map { texto($0) } ?? "")
            }
            .padding(.top, 18)
        }
        .padding(.horizontal, 24).padding(.vertical, 20)
        .frame(width: 430)
        .foregroundStyle(PaletaEditor.texto.color)
        .environment(\.colorScheme, .light)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Exportar video"))
    }

    /// Con marcadores en la grabación: copia la lista de capítulos para la descripción de YouTube. No cambia lo que se exporta.
    private var filaCapitulos: some View {
        let inicios = iniciosCapitulos(modelo.marcadores, mapa: modelo.mapa)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(TextoCapitulos.fila).font(.system(size: 13))
                Spacer(minLength: 0)
                Button {
                    copiarCapitulos(inicios)
                    capitulosCopiados = true
                } label: {
                    // Los dos textos ocupan su lugar: el botón no cambia de ancho al copiar.
                    ZStack {
                        Text(TextoCapitulos.copiar).opacity(capitulosCopiados ? 0 : 1)
                        Text(TextoCapitulos.copiado).opacity(capitulosCopiados ? 1 : 0)
                    }
                    .font(.system(size: 12.5, weight: .medium))
                    .padding(.horizontal, 12).frame(height: 28)
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(PaletaEditor.linea.color, lineWidth: 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(inicios.isEmpty)
                .opacity(inicios.isEmpty ? 0.4 : 1)
                .accessibilityLabel(capitulosCopiados ? TextoCapitulos.copiado : "\(TextoCapitulos.copiar), \(TextoCapitulos.fila)")
            }
            Text(TextoCapitulos.nota(inicios.count))
                .font(.system(size: 11.5))
                .foregroundStyle(PaletaEditor.gris.color)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Rectangle().fill(PaletaEditor.linea.color).frame(height: 1) }
    }

    private func fila(_ rotulo: String, opciones: [(String, Bool, () -> Void)]) -> some View {
        HStack {
            Text(rotulo).font(.system(size: 13))
            Spacer(minLength: 0)
            Segmentos(opciones: opciones.map { Segmentos.Opcion(titulo: $0.0, encendida: $0.1, accion: $0.2) }, holgado: true)
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Rectangle().fill(PaletaEditor.linea.color).frame(height: 1) }
    }
}

// MARK: Presentarla

extension VentanaEditor {
    /// Abre la hoja de Exportar sobre la ventana y pausa la reproducción. Esc o Cancelar la cierran; Exportar la cierra y
    /// entrega la salida elegida a `exportar`, que abre el panel de guardar para el nombre y la carpeta.
    func abrirHojaExportar() {
        guard let w = ventana, let m = modelo, m.motivoSinExportar == nil, w.attachedSheet == nil else { return }
        m.reproductor?.pausar()
        let hoja = NSWindow(contentRect: .zero, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        let cerrar = { [weak w, weak hoja] in
            guard let w, let hoja else { return }
            w.endSheet(hoja)
        }
        let vista = HojaExportar(modelo: m, alCancelar: cerrar, alExportar: { [weak self] salida in
            cerrar()
            self?.exportar(salida)
        })
        let contenido = NSHostingView(rootView: vista.ignoresSafeArea())
        let tamano = contenido.fittingSize                           // medir antes: con sizingOptions = [] fittingSize da 0 × 0
        contenido.sizingOptions = []
        hoja.titlebarAppearsTransparent = true
        hoja.titleVisibility = .hidden
        hoja.appearance = NSAppearance(named: .aqua)
        hoja.backgroundColor = PaletaEditor.ventana.ns
        hoja.isReleasedWhenClosed = false
        hoja.contentView = contenido
        hoja.setContentSize(tamano)
        w.beginSheet(hoja)
    }
}

// MARK: Barra de título

/// El botón de la barra de título (decisión 18): "Exportar"; mientras exporta esta grabación, "Exportando 45 %" con el
/// relleno del avance y "Cancelar"; al terminar, "Mostrar en el Finder" junto al Exportar de siempre. Si no se puede
/// (grabando, otra exportación en curso, todo cortado), queda inactivo y su ayuda dice por qué.
struct ControlesExportar: View {
    let modelo: ModeloEditor?
    let abrirHoja: () -> Void

    var body: some View {
        let estado = modelo?.estadoExportar ?? .libre
        HStack(spacing: 8) {
            switch estado {
            case .exportando(let p):
                BotonBarra(titulo: L("Cancelar"), principal: false) { modelo?.cancelarExportacion() }
                BotonBarra(titulo: textoExportandoBarra(p), principal: true, avance: p, ancho: 128) {}
                    .allowsHitTesting(false)
                    .accessibilityValue(textoExportandoBarra(p))
            case .listo(let url):
                BotonBarra(titulo: L("Mostrar en el Finder"), principal: false) {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
                botonExportar
            case .libre:
                botonExportar
            }
        }
    }

    @ViewBuilder private var botonExportar: some View {
        let motivo = modelo?.motivoSinExportar
        let activo = modelo != nil && motivo == nil
        BotonBarra(titulo: L("Exportar"), principal: true, action: abrirHoja)
            .disabled(!activo)
            .opacity(activo ? 1 : 0.4)
            .help(motivo.map { texto($0) } ?? "")
    }
}

/// `.btn` de la maqueta: 28 pt, en tinta si es el principal; `avance` lo rellena de izquierda a derecha.
private struct BotonBarra: View {
    let titulo: String
    let principal: Bool
    var avance: Double? = nil
    var ancho: CGFloat? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(titulo)
                .font(.system(size: 12.5, weight: principal ? .semibold : .medium).monospacedDigit())
                .foregroundStyle(principal ? PaletaEditor.ventana.color : PaletaEditor.texto.color)
                .padding(.horizontal, principal ? 16 : 12)
                .frame(minWidth: ancho)
                .frame(height: 28)
                .background {
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 7).fill(principal ? PaletaEditor.texto.color : .clear)
                        if let avance {
                            GeometryReader { g in
                                Rectangle().fill(Color(white: 0.5, opacity: 0.45))
                                    .frame(width: g.size.width * max(0, min(1, avance)))
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                        }
                    }
                }
                .overlay { if !principal { RoundedRectangle(cornerRadius: 7).strokeBorder(PaletaEditor.linea.color, lineWidth: 1) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
    }
}
