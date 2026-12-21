import SwiftUI

/// La pestaña Fondo del panel de estilos (`.p-hoja[data-p=fondo]` de la maqueta). Dentro de lo que se desplaza: el aviso
/// de un fondo que falta, el tipo de fondo y la sección del tipo que se ve (la galería, o Degradado, Color e Imagen en sus
/// archivos). Al pie, fijos, los ajustes del fondo.
struct PestanaFondo: View {
    let modelo: ModeloEditor
    let biblioteca: BibliotecaFondos
    let dibujada: Bool
    /// La base de "Desde un color" (decisión 18), que guarda el panel.
    @Binding var baseDesdeUnColor: RGBA?
    /// La categoría que se ve (estado de la vista): al abrir la pestaña, la de `categoriaInicial`; después, la cápsula
    /// elegida. Elegir una miniatura no la cambia.
    @State private var categoria: CategoriaGaleria
    /// El tipo tocado cuya sección se ve con un fondo de otro tipo (Imagen sin ninguna usada); nil, el tipo del fondo.
    /// Cualquier cambio del fondo (elegir algo, un ⌘Z) lo vuelve a nil: el segmento marca el tipo que se ve.
    @State private var tipoTocado: TipoFondo? = nil
    /// El "×" de quitar a la vista en la primera reciente (las muestras).
    private let cruzEnLaPrimera: Bool

    /// `categoria` fija la que se ve al abrir (las muestras); sin ella sale de `categoriaInicial`.
    init(modelo: ModeloEditor, biblioteca: BibliotecaFondos, dibujada: Bool, baseDesdeUnColor: Binding<RGBA?>,
         categoria: CategoriaGaleria? = nil, cruzEnLaPrimera: Bool = false) {
        self.modelo = modelo
        self.cruzEnLaPrimera = cruzEnLaPrimera
        self.biblioteca = biblioteca
        self.dibujada = dibujada
        _baseDesdeUnColor = baseDesdeUnColor
        _categoria = State(initialValue: categoria
            ?? categoriaInicial(modelo.proyecto.estilo.fondo, favoritos: biblioteca.favoritos))
    }

    var body: some View {
        let fondo = modelo.proyecto.estilo.fondo
        let tipo = tipoTocado ?? tipoDeFondo(fondo)
        VStack(spacing: 0) {
            HojaEstilo(dibujada: dibujada) {
                AvisoFondo(fondo: fondo, carpeta: modelo.carpeta).equatable()
                Segmentos(opciones: TipoFondo.allCases.map { t in
                    Segmentos.Opcion(titulo: t.nombre, encendida: t == tipo) { elegir(t) }
                }, lleno: true)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(L("Tipo de fondo"))
                switch tipo {
                case .galeria:
                    if case .galeria(let id) = fondo {
                        GaleriaFondo(modelo: modelo, biblioteca: biblioteca, dibujada: dibujada, actual: id,
                                     categoria: $categoria)
                    }
                case .degradado: SeccionDegradado(modelo: modelo, base: $baseDesdeUnColor, dibujada: dibujada)
                case .color: SeccionColor(modelo: modelo, dibujada: dibujada)
                case .imagen: SeccionImagen(modelo: modelo, biblioteca: biblioteca, dibujada: dibujada, cruzEnLaPrimera: cruzEnLaPrimera)
                }
            }
            AjustesFijosFondo(modelo: modelo, dibujada: dibujada)
        }
        .onChange(of: fondo) { tipoTocado = nil }
    }

    /// Tocar un tipo muestra su sección y, si hay un valor a mano, lo pone en un paso de deshacer, como la maqueta. El tipo
    /// que ya tiene el fondo no cambia nada.
    private func elegir(_ t: TipoFondo) {
        let actual = tipoDeFondo(modelo.proyecto.estilo.fondo)
        tipoTocado = t == actual ? nil : t
        guard t != actual, let nuevo = fondoAlTocar(t) else { return }
        modelo.cambiarEstilo { $0.fondo = nuevo }
    }

    /// Galería: el primer fondo de la categoría que se ve (o de Aurora si está vacía). Degradado: el de Seer, en "Dos
    /// colores". Color: #1C1C22. Imagen: la última usada que exista; sin ninguna, nada (se ve la zona para elegir).
    private func fondoAlTocar(_ t: TipoFondo) -> Fondo? {
        switch t {
        case .galeria:
            (idsGaleria(categoria, favoritos: biblioteca.favoritos).first ?? idsGaleria(.aurora, favoritos: []).first)
                .map { .galeria(id: $0) }
        case .degradado: Estilo.porDefecto.fondo
        case .color: .color(SeccionColor.inicial)
        case .imagen: biblioteca.recientesQueExisten().first.map { .imagen(ruta: $0.ruta) }
        }
    }
}

// MARK: Galería

/// `.f-sec[data-t=galeria]`: las cápsulas de categoría, el nombre del fondo con "Uno al azar", la grilla (o el recuadro de
/// Favoritos vacío) y la ayuda de la categoría.
private struct GaleriaFondo: View {
    let modelo: ModeloEditor
    let biblioteca: BibliotecaFondos
    let dibujada: Bool
    let actual: String
    @Binding var categoria: CategoriaGaleria

    var body: some View {
        let ids = idsGaleria(categoria, favoritos: biblioteca.favoritos)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                ForEach(CategoriaGaleria.allCases, id: \.self) { c in
                    CapsulaCategoria(categoria: c, encendida: c == categoria) { categoria = c }
                }
            }
            .padding(.top, 12)
            HStack(spacing: 8) {
                nombre
                Spacer(minLength: 0)
                BotonAzar(activo: azar(ids) != nil) {
                    if let id = azar(ids) { modelo.cambiarEstilo { $0.fondo = .galeria(id: id) } }
                }
            }
            .frame(minHeight: 24)
            .padding(.top, 10).padding(.bottom, 8)
            if ids.isEmpty {
                Text(L("Aún no tienes favoritos.\nPasa el mouse por un fondo y toca la estrella."))
                    .font(.system(size: 12)).foregroundStyle(PaletaEditor.gris.color)
                    .multilineTextAlignment(.center).lineSpacing(12 * 0.45 - 2.5)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18).padding(.horizontal, 12)
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(PaletaEditor.linea.color, lineWidth: 1))
            } else {
                GrillaMiniaturas {
                    ForEach(ids, id: \.self) { id in
                        MiniaturaGaleria(id: id, elegida: id == actual, favorita: biblioteca.esFavorito(id),
                                         dibujada: dibujada,
                                         elegir: { modelo.cambiarEstilo { $0.fondo = .galeria(id: id) } },
                                         alternarFavorito: { biblioteca.alternarFavorito(id) })
                    }
                }
            }
            AyudaEstilo(texto: categoria.ayuda).padding(.top, 8)
        }
    }

    private func azar(_ ids: [String]) -> String? {
        fondoAlAzar(entre: ids, actual: actual, aleatorio: { Double.random(in: 0..<1) })
    }

    /// `.nombre-f`: "<nombre> · <categoría>" del fondo elegido (no de la cápsula); vacío si su id no existe.
    @ViewBuilder private var nombre: some View {
        let n = nombreGaleria(actual)
        if !n.isEmpty {
            (Text(n).font(.system(size: 12, weight: .semibold)).foregroundStyle(PaletaEditor.texto.color)
             + Text(" · \(categoriaDe(actual)?.nombre ?? "")").font(.system(size: 12)).foregroundStyle(PaletaEditor.gris.color))
                .lineLimit(1).truncationMode(.tail)
        }
    }
}

/// `.chip`: 26 pt de alto, 9 a los lados y radio 7; apagada, texto gris con filete; encendida, en tinta. Favoritos va con
/// la estrella.
private struct CapsulaCategoria: View {
    let categoria: CategoriaGaleria
    let encendida: Bool
    let accion: () -> Void
    @State private var encima = false

    var body: some View {
        Button(action: accion) {
            Group {
                if categoria == .favoritos {
                    EstrellaGaleria().fill(encendida ? PaletaEditor.ventana.color : PaletaEditor.texto.color)
                        .frame(width: 13, height: 13)
                } else {
                    Text(categoria.nombre).font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(encendida ? PaletaEditor.ventana.color
                                         : encima ? PaletaEditor.texto.color : PaletaEditor.gris.color)
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 7).fill(encendida ? PaletaEditor.texto.color : .clear))
            .overlay {
                if !encendida { RoundedRectangle(cornerRadius: 7).strokeBorder(PaletaEditor.linea.color, lineWidth: 1) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { encima = $0 }
        .help(categoria.nombre)
        .accessibilityLabel(categoria.nombre)
        .accessibilityAddTraits(encendida ? .isSelected : [])
    }
}

/// `.btn.chico` "Uno al azar": 24 pt de alto, 9 a los lados, radio 6, el ícono de 13 y 5 pt hasta el texto.
private struct BotonAzar: View {
    let activo: Bool
    let accion: () -> Void
    @State private var encima = false

    var body: some View {
        Button(action: accion) {
            HStack(spacing: 5) {
                IconoAzar().stroke(PaletaEditor.texto.color,
                                   style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                    .frame(width: 13, height: 13)
                Text(L("Uno al azar")).font(.system(size: 12, weight: .medium)).foregroundStyle(PaletaEditor.texto.color)
            }
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(RoundedRectangle(cornerRadius: 6).fill(encima && activo ? PaletaEditor.hover.color : .clear))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(PaletaEditor.linea.color, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .opacity(activo ? 1 : 0.4)
        .disabled(!activo)
        .onHover { encima = $0 }
        .help(L("Elige un fondo al azar de esta categoría"))
        .accessibilityLabel(L("Uno al azar"))
    }
}

/// `.galeria`: cuatro columnas iguales con 7 pt entre ellas y entre filas; cada celda de 16:10.
private struct GrillaMiniaturas: Layout {
    private let columnas = 4
    private let separacion: CGFloat = 7

    private func celda(_ ancho: CGFloat) -> CGSize {
        let w = max((ancho - separacion * CGFloat(columnas - 1)) / CGFloat(columnas), 0)
        return CGSize(width: w, height: w * 10 / 16)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ancho = proposal.width ?? 287
        let filas = (subviews.count + columnas - 1) / columnas
        let c = celda(ancho)
        return CGSize(width: ancho, height: CGFloat(filas) * c.height + CGFloat(max(filas - 1, 0)) * separacion)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let c = celda(bounds.width)
        for (i, s) in subviews.enumerated() {
            let x = bounds.minX + CGFloat(i % columnas) * (c.width + separacion)
            let y = bounds.minY + CGFloat(i / columnas) * (c.height + separacion)
            s.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(c))
        }
    }
}

/// `.mf`: la miniatura con radio 6 sobre `--suave` mientras se hace, su filete de medio punto y, si es el fondo actual, el
/// anillo de 2 pt en tinta a 3 pt por fuera. La estrella va arriba a la derecha: siempre en un favorito, al pasar el mouse
/// en los demás. Es un botón aparte, encima de la miniatura (no dentro): tocarla solo alterna el favorito.
private struct MiniaturaGaleria: View {
    let id: String
    let elegida: Bool
    let favorita: Bool
    let dibujada: Bool
    let elegir: () -> Void
    let alternarFavorito: () -> Void
    @State private var encima = false
    /// Sube cuando llega la miniatura que se estaba haciendo, para volver a pintar.
    @State private var llegadas = 0
    @Environment(\.accessibilityReduceMotion) private var sinMovimiento

    var body: some View {
        let _ = llegadas
        let fondo = Fondo.galeria(id: id)
        let imagen = dibujada ? MiniaturasFondo.compartidas.imagenAhora(fondo)
            : MiniaturasFondo.compartidas.imagen(fondo) { llegadas += 1 }
        let nombre = nombreGaleria(id)
        ZStack(alignment: .topTrailing) {
            Button(action: elegir) {
                ZStack {
                    PaletaEditor.suave.color
                    if let imagen { Image(decorative: imagen, scale: 2).resizable().aspectRatio(contentMode: .fill) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(PaletaEditor.fileteMiniatura.color, lineWidth: 0.5))
                .contentShape(RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .help(nombre)
            .accessibilityLabel(nombre)
            .accessibilityAddTraits(elegida ? .isSelected : [])
            .accessibilityAction(named: favorita ? L("Quitar de favoritos") : L("Agregar a favoritos"), alternarFavorito)
            if favorita || encima {
                Button(action: alternarFavorito) {
                    Circle().fill(PaletaEditor.fondoEstrella.color)
                        .frame(width: 18, height: 18)
                        .overlay {
                            if favorita {
                                EstrellaGaleria().fill(PaletaEditor.estrellaFavorito.color)
                                    .overlay(EstrellaGaleria().stroke(PaletaEditor.estrellaFavorito.color,
                                                                      style: StrokeStyle(lineWidth: 1.6, lineJoin: .round)))
                                    .frame(width: 11, height: 11)
                            } else {
                                EstrellaGaleria().stroke(PaletaEditor.contornoEstrella.color,
                                                         style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
                                    .frame(width: 11, height: 11)
                            }
                        }
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .padding(.top, 3).padding(.trailing, 3)
                .transition(.opacity)
                .accessibilityLabel(favorita ? L("Quitar \(nombre) de favoritos") : L("Agregar \(nombre) a favoritos"))
            }
        }
        .overlay {
            if elegida {
                RoundedRectangle(cornerRadius: 9).stroke(PaletaEditor.texto.color, lineWidth: 2).padding(-4)
                    .allowsHitTesting(false)
            }
        }
        .animation(sinMovimiento ? nil : .easeOut(duration: 0.12), value: encima)
        .onHover { encima = $0 }
    }
}

/// La estrella de la maqueta (`ESTRELLA`, caja de 12), al tamaño de su marco.
private struct EstrellaGaleria: Shape {
    func path(in r: CGRect) -> Path {
        let puntos: [(CGFloat, CGFloat)] = [(6, 1.2), (7.45, 4.2), (10.7, 4.62), (8.32, 6.87), (8.92, 10.1), (6, 8.55),
                                            (3.08, 10.1), (3.68, 6.87), (1.3, 4.62), (4.55, 4.2)]
        let k = min(r.width, r.height) / 12
        var p = Path()
        p.addLines(puntos.map { CGPoint(x: r.minX + $0.0 * k, y: r.minY + $0.1 * k) })
        p.closeSubpath()
        return p
    }
}

/// El ícono de "Uno al azar" (dos flechas que se cruzan, caja de 16), al tamaño de su marco.
private struct IconoAzar: Shape {
    func path(in r: CGRect) -> Path {
        let k = min(r.width, r.height) / 16
        func q(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * k, y: r.minY + y * k) }
        var p = Path()
        p.move(to: q(2, 4.5)); p.addLine(to: q(4.2, 4.5))
        p.addCurve(to: q(7.5, 6.7), control1: q(5.8, 4.5), control2: q(6.7, 5.3))
        p.addLine(to: q(8.5, 8.3))
        p.addCurve(to: q(11.8, 10.5), control1: q(9.3, 9.7), control2: q(10.2, 10.5))
        p.addLine(to: q(14, 10.5))
        p.move(to: q(2, 11.5)); p.addLine(to: q(4.2, 11.5))
        p.addCurve(to: q(6.9, 10.2), control1: q(5.4, 11.5), control2: q(6.2, 11))
        p.move(to: q(9.1, 5.8))
        p.addCurve(to: q(11.8, 4.5), control1: q(9.8, 5), control2: q(10.6, 4.5))
        p.addLine(to: q(14, 4.5))
        p.move(to: q(12.3, 2.8)); p.addLine(to: q(14, 4.5)); p.addLine(to: q(12.3, 6.2))
        p.move(to: q(12.3, 9.8)); p.addLine(to: q(14, 11.5)); p.addLine(to: q(12.3, 13.2))
        return p
    }
}

// MARK: Aviso y ajustes fijos

/// El aviso de la decisión 11, arriba de la pestaña Fondo, cuando el fondo elegido no se encuentra (una imagen borrada o
/// un fondo de galería que ya no existe). Equatable: `FondoMotor.disponible` lee el disco para una imagen, y así solo se
/// vuelve a preguntar cuando cambia el fondo, no en cada paso de un deslizador.
private struct AvisoFondo: View, Equatable {
    let fondo: Fondo
    let carpeta: URL

    var body: some View {
        if !FondoMotor.disponible(fondo, carpeta: carpeta) {
            Text(L("No encontré este fondo. Mientras tanto se usa el degradado de \(Marca.nombre)."))
                .font(.system(size: 12)).foregroundStyle(PaletaEditor.gris.color)
                .multilineTextAlignment(.center).lineSpacing(12 * 0.45 - 2.5)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18).padding(.horizontal, 12)
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(PaletaEditor.linea.color, lineWidth: 1))
                .padding(.bottom, 12)
        }
    }
}

/// `.p-fijo`: los ajustes que se quedan al pie de la pestaña Fondo, en dos columnas: Desenfoque, Margen, Esquinas y
/// Sombra. El desenfoque se apaga cuando el fondo no es de galería ni una imagen.
private struct AjustesFijosFondo: View {
    let modelo: ModeloEditor
    let dibujada: Bool

    var body: some View {
        let estilo = modelo.proyecto.estilo
        // Redes: la grabación llena el cuadro y el fondo no se ve; los cuatro ajustes no hacen nada.
        let redes = estilo.proporcion.recortaLaGrabacion
        let nota = redes ? textoLlenaElCuadro : desenfoqueAplica(estilo.fondo) ? nil : L("Solo galería e imagen")
        let notaBorde = redes ? textoLlenaElCuadro : grabacionLlegaAlBorde(estilo) ? L("Llega al borde") : nil
        VStack(alignment: .leading, spacing: 9) {
            // El título arriba y las opciones a lo ancho: con cuatro, "Como la grabación" no cabe al lado del título.
            VStack(alignment: .leading, spacing: 5) {
                Text(L("Proporción")).font(.system(size: 12)).lineLimit(1).fixedSize()
                Segmentos(opciones: [
                    Segmentos.Opcion(titulo: "16:9", encendida: estilo.proporcion == .dieciseisNovenos) { fijar(.dieciseisNovenos) },
                    Segmentos.Opcion(titulo: "9:16", encendida: estilo.proporcion == .nueveDieciseis) { fijar(.nueveDieciseis) },
                    Segmentos.Opcion(titulo: "4:5", encendida: estilo.proporcion == .cuatroQuintos) { fijar(.cuatroQuintos) },
                    Segmentos.Opcion(titulo: L("Como la grabación"), encendida: estilo.proporcion == .grabacion) { fijar(.grabacion) },
                ], lleno: true)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(L("Proporción"))
                .help(ayudaProporcion)
            }
            // La cámara abajo: solo en 9:16 y si la grabación tiene cámara.
            if estilo.proporcion == .nueveDieciseis, modelo.eventos.camaraInicio != nil {
                VStack(alignment: .leading, spacing: 5) {
                    Text(L("Cámara")).font(.system(size: 12)).lineLimit(1).fixedSize()
                    Segmentos(opciones: [
                        Segmentos.Opcion(titulo: L("Sobre el video"), encendida: !estilo.camaraAbajo) { fijarCamaraAbajo(false) },
                        Segmentos.Opcion(titulo: L("Abajo"), encendida: estilo.camaraAbajo) { fijarCamaraAbajo(true) },
                    ], lleno: true)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(L("Cámara"))
                    .help(ayudaCamaraAbajo)
                }
            }
            DosColumnas {
                AjusteEnColumna(modelo: modelo, ajuste: .desenfoque, nota: nota, dibujada: dibujada)
                AjusteEnColumna(modelo: modelo, ajuste: .margen, nota: redes ? textoLlenaElCuadro : nil, dibujada: dibujada)
                AjusteEnColumna(modelo: modelo, ajuste: .esquinas, nota: notaBorde, dibujada: dibujada)
                AjusteEnColumna(modelo: modelo, ajuste: .sombra, nota: notaBorde, dibujada: dibujada)
            }
        }
        .padding(.top, 9).padding(.bottom, 11).padding(.horizontal, 12)
        .filete(.top, PaletaEditor.linea.color)
    }

    /// Un paso de deshacer; elegir la que ya está no cambia nada.
    private func fijar(_ p: ProporcionCuadro) {
        guard modelo.proyecto.estilo.proporcion != p else { return }
        modelo.cambiarEstilo { $0.proporcion = p }
    }

    private func fijarCamaraAbajo(_ abajo: Bool) {
        guard modelo.proyecto.estilo.camaraAbajo != abajo else { return }
        modelo.cambiarEstilo { $0.camaraAbajo = abajo }
    }
}
