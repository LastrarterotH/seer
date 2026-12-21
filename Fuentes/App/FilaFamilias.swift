import SwiftUI

// La parte de arriba de la pestaña Cursor, medida sobre la maqueta (`docs/estilos/maquetas/estilos.html`): la fila de familias
// (`.fams`, `.fam`, `.fam-fl`, `.fam-desc`) y la grilla de formas o variantes (`.vars`, `.var`, `.var-nombre`).

/// El ícono de un dibujo de cursor para el panel: `ArteCursor.icono` dibujado a los píxeles de la pantalla (`escala` por
/// punto: 2 en Retina, 1 en un monitor sin Retina). Dibujado siempre a 2 por punto, en un monitor sin Retina se achicaba a la
/// mitad y quedaba blando. Sin Retina va además sin sombra y calzado a la grilla de píxeles.
private func iconoCursor(_ dibujo: DibujoCursor, puntos: Int, escala: Int) -> Image {
    Image(decorative: ArteCursor.icono(dibujo, ladoPixeles: puntos * escala, sombra: escala > 1, calzado: escala == 1),
          scale: CGFloat(escala)).interpolation(.high)
}

/// Una celda cuadrada de la fila o de la grilla: `suave` con filete de 1 pt en `linea`; la elegida, en `ventana` con filete
/// interior grueso en `texto` (`Filete`). Sin `accion` no es un botón (las formas de Clásico y Blanco).
private struct CeldaCursor: View {
    let dibujo: DibujoCursor
    let punto: Int
    let radio: CGFloat
    let elegida: Bool
    var apagada = false
    let nombre: String
    var accion: (() -> Void)? = nil
    @State private var encima = false
    @Environment(\.displayScale) private var escalaPantalla

    var body: some View {
        let escala = max(1, Int(escalaPantalla.rounded()))
        let celda = ZStack {
            RoundedRectangle(cornerRadius: radio)
                .fill(elegida ? PaletaEditor.ventana.color : (encima && accion != nil ? PaletaEditor.hover.color : PaletaEditor.suave.color))
            Filete(forma: RoundedRectangle(cornerRadius: radio), color: elegida ? PaletaEditor.texto.color : PaletaEditor.linea.color,
                   grueso: elegida)
            iconoCursor(dibujo, puntos: punto, escala: escala).resizable()
                .frame(width: CGFloat(punto), height: CGFloat(punto)).opacity(apagada ? 0.3 : 1)
        }
        if let accion {
            Button(action: accion) { celda.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .onHover { encima = $0 }
                .help(nombre)
                .accessibilityLabel(nombre)
                .accessibilityAddTraits(elegida ? .isSelected : [])
        } else {
            celda.accessibilityElement().accessibilityLabel(nombre).accessibilityValue(apagada ? L("Apagada") : "")
        }
    }
}

/// `.fams`: las familias en una fila de 56 pt que se desplaza en horizontal (el ícono de cada una es su flecha o su primera
/// variante), con las flechas de `.fam-fl` a los lados, que aparecen solo cuando hay más hacia ese lado, y debajo la
/// descripción de la elegida (`.fam-desc`). Con `dibujada` va sin `ScrollView`, recortada, con la flecha de la derecha.
struct FilaFamilias: View {
    let modelo: ModeloEditor
    var dibujada = false

    @Environment(\.accessibilityReduceMotion) private var sinMovimiento
    @State private var posicion = ScrollPosition(edge: .leading)
    @State private var medidas = Medidas()
    @State private var anchoDibujada: CGFloat = 0

    /// Lo que la fila sabe de su desplazamiento.
    private struct Medidas: Equatable {
        var x: CGFloat = 0, contenido: CGFloat = 0, visible: CGFloat = 0
        var hayAtras: Bool { x > 4 }
        var hayAdelante: Bool { x < contenido - visible - 4 }
    }

    private static let paso: CGFloat = 124
    /// Medidas de la fila (`.fams`): el relleno alrededor, el lado de cada celda y la separación entre celdas.
    private static let relleno: CGFloat = 3
    private static let ladoCelda: CGFloat = 56
    private static let separacion: CGFloat = 6
    /// Lo que ocupa cada celda en la fila: su lado más la separación (62 pt).
    private static let celda: CGFloat = ladoCelda + separacion
    /// El alto de la fila: la celda más el relleno de arriba y de abajo (62 pt).
    private static let altoFila: CGFloat = ladoCelda + 2 * relleno
    /// El ancho de las flechas `.fam-fl` a los lados, lo que tapan de la fila.
    private static let anchoFlecha: CGFloat = 26

    /// Cuánto hay que correr la fila para que la elegida quede a la vista, desde la izquierda y sin pasarse del final.
    private func desplazamientoInicial(_ elegida: String, visible: CGFloat) -> CGFloat {
        let indice = CGFloat(CatalogoCursores.familias.firstIndex { $0.id == elegida } ?? 0)
        let contenido = CGFloat(CatalogoCursores.familias.count) * Self.celda
        return min(indice * Self.celda, max(contenido - visible, 0))
    }

    /// Desplaza la fila lo justo para que la celda de la familia `id` quede a la vista, sin quedar bajo las flechas.
    private func verFamilia(_ id: String) {
        guard let indice = CatalogoCursores.familias.firstIndex(where: { $0.id == id }) else { return }
        let inicio = Double(Self.relleno) + Double(indice) * Double(Self.celda)
        guard let destino = desplazamientoParaVer(inicio: inicio, fin: inicio + Double(Self.ladoCelda), x: Double(medidas.x),
                                                  visible: Double(medidas.visible), contenido: Double(medidas.contenido),
                                                  margen: Double(Self.anchoFlecha)) else { return }
        withAnimation(sinMovimiento ? nil : .easeInOut(duration: 0.25)) { posicion.scrollTo(x: CGFloat(destino)) }
    }

    var body: some View {
        let cursor = modelo.proyecto.estilo.cursor
        let elegida = CatalogoCursores.familia(cursor.nombre)
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                if dibujada {
                    // La fila entera no manda sobre el ancho: el hueco mide lo que se propone y la fila se recorta en él.
                    Color.clear.frame(maxWidth: .infinity).frame(height: Self.altoFila)
                        .overlay(alignment: .leading) {
                            fila(elegida.id).fixedSize().offset(x: -desplazamientoInicial(elegida.id, visible: anchoDibujada))
                        }
                        .clipped()
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { anchoDibujada = $0 }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) { fila(elegida.id) }
                        .scrollPosition($posicion)
                        // La pestaña se recrea en cada cambio: al aparecer, la familia elegida queda a la vista, sin animar.
                        .onAppear {
                            var sinAnimar = Transaction(animation: nil)
                            sinAnimar.disablesAnimations = true
                            withTransaction(sinAnimar) { posicion.scrollTo(x: desplazamientoInicial(elegida.id, visible: 0)) }
                        }
                        // Al deshacer o rehacer, la elegida cambia sin un clic en la fila: se desplaza hasta verla entera.
                        .onChange(of: elegida.id) { _, nueva in verFamilia(nueva) }
                        .onScrollGeometryChange(for: Medidas.self) { g in
                            Medidas(x: g.contentOffset.x, contenido: g.contentSize.width, visible: g.containerSize.width)
                        } action: { _, nuevas in medidas = nuevas }
                }
                flecha(izquierda: true, visible: !dibujada && medidas.hayAtras)
                flecha(izquierda: false, visible: dibujada || medidas.hayAdelante)
            }
            .frame(height: Self.altoFila)
            (Text(elegida.nombre).fontWeight(.semibold).foregroundStyle(PaletaEditor.texto.color)
                + Text(" · \(elegida.descripcion)"))
                .font(.system(size: 11.5)).foregroundStyle(PaletaEditor.gris.color)
                .lineSpacing(11.5 * 1.4 - Diseno.altoLinea(11.5))
                .padding(.vertical, (11.5 * 1.4 - Diseno.altoLinea(11.5)) / 2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 7)
        }
    }

    private func fila(_ elegida: String) -> some View {
        HStack(spacing: Self.separacion) {
            ForEach(CatalogoCursores.familias, id: \.id) { f in
                CeldaCursor(dibujo: iconoDeFamilia(f), punto: 34, radio: 10, elegida: f.id == elegida,
                            nombre: f.nombre) { elegir(f) }
                    .frame(width: Self.ladoCelda, height: Self.ladoCelda)
            }
        }
        .padding(Self.relleno)
    }

    /// El ícono de la familia: la flecha en las de sistema y la primera variante en las demás.
    private func iconoDeFamilia(_ f: FamiliaCursor) -> DibujoCursor {
        CatalogoCursores.dibujo(familia: f.id, variante: CatalogoCursores.varianteInicial(f.id), forma: .flecha, siemprePuntero: false)
    }

    private func elegir(_ f: FamiliaCursor) {
        let inicial = CatalogoCursores.varianteInicial(f.id)
        let c = modelo.proyecto.estilo.cursor
        guard c.nombre != f.id || c.variante != inicial else { return }
        modelo.cambiarEstilo { $0.cursor.nombre = f.id; $0.cursor.variante = inicial }
    }

    /// `.fam-fl`: 26 pt de ancho, con un degradado de `ventana` que tapa lo que se corta y un disco de 20 pt con el chevrón.
    private func flecha(izquierda: Bool, visible: Bool) -> some View {
        Button {
            let tope = max(medidas.contenido - medidas.visible, 0)
            let destino = min(max(medidas.x + (izquierda ? -Self.paso : Self.paso), 0), tope)
            withAnimation(sinMovimiento ? nil : .easeInOut(duration: 0.25)) { posicion.scrollTo(x: destino) }
        } label: {
            ZStack {
                LinearGradient(stops: [.init(color: PaletaEditor.ventana.color, location: 0.45),
                                       .init(color: PaletaEditor.ventana.color.opacity(0), location: 1)],
                               startPoint: izquierda ? .leading : .trailing, endPoint: izquierda ? .trailing : .leading)
                ZStack {
                    Circle().fill(PaletaEditor.ventana.color)
                    Circle().strokeBorder(PaletaEditor.linea.color, lineWidth: 1)
                    Chevron(izquierda: izquierda).stroke(PaletaEditor.texto.color, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                        .frame(width: 10, height: 10)
                }
                .frame(width: 20, height: 20)
                .shadow(color: .black.opacity(0.12), radius: 1.5, y: 1)
            }
            .frame(width: Self.anchoFlecha)
            .padding(.vertical, Self.relleno)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: izquierda ? .leading : .trailing)
        .opacity(visible ? 1 : 0)
        .allowsHitTesting(visible && !dibujada)
        .animation(sinMovimiento ? nil : .easeOut(duration: 0.15), value: visible)
        .accessibilityLabel(izquierda ? L("Ver estilos anteriores") : L("Ver más estilos"))
        .accessibilityHidden(!visible)
    }

    /// El chevrón de 10 × 10 de la maqueta: `M6.5 2 3.5 5l3 3` a la izquierda y `m3.5 2 3 3-3 3` a la derecha.
    private struct Chevron: Shape {
        let izquierda: Bool
        func path(in r: CGRect) -> Path {
            let k = r.width / 10
            let (a, b, c) = izquierda ? (6.5, 3.5, 6.5) : (3.5, 6.5, 3.5)
            var p = Path()
            p.move(to: CGPoint(x: a * k, y: 2 * k))
            p.addLine(to: CGPoint(x: b * k, y: 5 * k))
            p.addLine(to: CGPoint(x: c * k, y: 8 * k))
            return p
        }
    }
}

/// "Formas" (las tres de Clásico y Blanco, fijas) o "Variante" (la grilla de la familia), con su nota o el nombre del dibujo
/// elegido debajo. Seis columnas de 6 pt de separación, celdas cuadradas.
struct GrillaVariantes: View {
    let modelo: ModeloEditor

    var body: some View {
        let cursor = modelo.proyecto.estilo.cursor
        let familia = CatalogoCursores.familia(cursor.nombre)
        VStack(alignment: .leading, spacing: 0) {
            TituloSeccionEstilo(texto: familia.sistema ? L("Formas") : L("Variante"))
            let elegido = CatalogoCursores.dibujo(familia: familia.id, variante: cursor.variante, forma: .flecha, siemprePuntero: false)
            GrillaColumnas(columnas: 6, separacionH: 6, separacionV: 6) {
                ForEach(familia.dibujos, id: \.id) { d in
                    // De sistema: nunca hay una elegida ni una acción, y con el puntero fijo solo la flecha queda encendida.
                    CeldaCursor(dibujo: d, punto: 32, radio: 9,
                                elegida: !familia.sistema && d.id == elegido.id,
                                apagada: familia.sistema && cursor.siemprePuntero && d.id != "flecha", nombre: d.nombre,
                                accion: familia.sistema ? nil : {
                                    guard modelo.proyecto.estilo.cursor.variante != d.id else { return }
                                    modelo.cambiarEstilo { $0.cursor.variante = d.id }
                                })
                        .aspectRatio(1, contentMode: .fit)
                }
            }
            if familia.sistema {
                nota(Text(cursor.siemprePuntero ? L("Siempre la flecha: \"Usar siempre el puntero\" está activado.")
                                                : L("Cambia sola según lo que señalas.")))
            } else {
                nota(Text(elegido.nombre).fontWeight(.semibold).foregroundStyle(PaletaEditor.texto.color))
            }
        }
    }

    /// `.var-nombre`: 11,5 pt en gris, 7 pt bajo la grilla.
    private func nota(_ texto: Text) -> some View {
        texto.font(.system(size: 11.5)).foregroundStyle(PaletaEditor.gris.color)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 7)
    }
}
