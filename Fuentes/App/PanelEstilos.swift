import SwiftUI

/// `.panel` de la maqueta de estilos: 312 pt a la derecha de la vista previa y el transporte, con el filete de la izquierda
/// dentro del ancho. Arriba, fijas, las pestañas (Fondo, Cursor, Cámara, Estilos y Música); abajo, la hoja de la pestaña elegida.
struct PanelEstilos: View {
    let modelo: ModeloEditor
    /// Los favoritos de la galería. La ventana real usa `.compartida`; las muestras, una de una carpeta temporal.
    let biblioteca: BibliotecaFondos
    /// Los estilos guardados. La ventana real usa `.compartidos`; las muestras, una de una carpeta temporal.
    let estilos: EstilosGuardados
    /// Las muestras pintan el texto de las cajas y ponen el contenido a la vista sin desplazamiento (`ImageRenderer` no
    /// dibuja un campo de AppKit ni el contenido de un `ScrollView`).
    var dibujada = false
    /// La categoría de la galería que se ve al abrir la pestaña Fondo (las muestras); sin ella sale de `categoriaInicial`.
    var categoriaGaleria: CategoriaGaleria? = nil
    /// La base de "Desde un color" (decisión 18): es del panel, no del modelo. Sobrevive al ir a Cursor y volver; al
    /// reabrir el editor el panel es otro y se ve "Dos colores".
    @State private var baseDesdeUnColor: RGBA?

    /// El formulario de guardar abierto al entrar a la pestaña Estilos (las muestras).
    private let formularioAbierto: Bool
    /// La tarjeta de estilo marcada como destino de un arrastre (las muestras).
    private let estiloDestino: String?
    /// El "×" de quitar a la vista en la primera reciente de la sección Imagen (las muestras).
    private let cruzEnLaPrimera: Bool

    /// `baseDesdeUnColor` la fijan las muestras para dibujar "Desde un color" y `formularioAbierto`, el de guardar.
    init(modelo: ModeloEditor, biblioteca: BibliotecaFondos = .compartida, estilos: EstilosGuardados = .compartidos,
         dibujada: Bool = false, categoriaGaleria: CategoriaGaleria? = nil, baseDesdeUnColor: RGBA? = nil,
         formularioAbierto: Bool = false, estiloDestino: String? = nil,
         cruzEnLaPrimera: Bool = false) {
        self.modelo = modelo
        self.biblioteca = biblioteca
        self.estilos = estilos
        self.formularioAbierto = formularioAbierto
        self.estiloDestino = estiloDestino
        self.cruzEnLaPrimera = cruzEnLaPrimera
        self.dibujada = dibujada
        self.categoriaGaleria = categoriaGaleria
        _baseDesdeUnColor = State(initialValue: baseDesdeUnColor)
    }

    var body: some View {
        VStack(spacing: 0) {
            pestanas
            switch modelo.pestanaEstilo {
            case .fondo:
                PestanaFondo(modelo: modelo, biblioteca: biblioteca, dibujada: dibujada,
                             baseDesdeUnColor: $baseDesdeUnColor, categoria: categoriaGaleria,
                             cruzEnLaPrimera: cruzEnLaPrimera)
            case .cursor:
                HojaEstilo(dibujada: dibujada) { PestanaCursor(modelo: modelo, dibujada: dibujada) }
            case .camara:
                HojaEstilo(dibujada: dibujada) { PestanaCamara(modelo: modelo, dibujada: dibujada) }
            case .estilos:
                HojaEstilo(dibujada: dibujada) {
                    PestanaEstilos(modelo: modelo, estilos: estilos, dibujada: dibujada, guardando: formularioAbierto,
                                   destino: estiloDestino)
                }
            case .musica:
                HojaEstilo(dibujada: dibujada) { PestanaMusica(modelo: modelo, dibujada: dibujada) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PaletaEditor.ventana.color)
        .padding(.leading, 1)
        .overlay(alignment: .leading) { Rectangle().fill(PaletaEditor.linea.color).frame(width: 1) }
    }

    /// `.p-tabs`: el `Segmentos` lleno con 10 pt arriba y abajo y 12 a los lados, y el filete de abajo.
    private var pestanas: some View {
        Segmentos(opciones: PestanaEstilo.allCases.map { p in
            Segmentos.Opcion(titulo: p.nombre, encendida: p == modelo.pestanaEstilo) { modelo.pestanaEstilo = p }
        }, lleno: true)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(etiquetaPestanasPanel)
        .padding(.vertical, 10).padding(.horizontal, 12)
        .filete(.bottom, PaletaEditor.linea.color)
    }
}

/// `.p-desliza`: el contenido con 12 pt arriba y a los lados y 16 abajo, desplazable en vertical. Con `dibujada` se recorta
/// en vez de desplazarse (`ImageRenderer` no dibuja el contenido de un `ScrollView`).
struct HojaEstilo<Contenido: View>: View {
    let dibujada: Bool
    @ViewBuilder let contenido: Contenido

    var body: some View {
        let hoja = VStack(alignment: .leading, spacing: 0) { contenido }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 12).padding(.horizontal, 12).padding(.bottom, 16)
        if dibujada {
            hoja.frame(minHeight: 0, maxHeight: .infinity, alignment: .top).clipped()
        } else {
            ScrollView(.vertical) { hoja }.frame(minHeight: 0, maxHeight: .infinity)
        }
    }
}
