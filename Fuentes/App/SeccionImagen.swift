import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// `.f-sec[data-t=imagen]`: la zona punteada para elegir o soltar una imagen y "Últimas usadas" en dos columnas (solo si hay
/// alguna). Elegir o soltar copia la imagen a la carpeta de soporte (`BibliotecaFondos.importar`) y la pone de fondo en un
/// paso de deshacer; si no se puede leer o copiar, una línea gris lo dice bajo la zona, sin rutas ni errores del sistema.
struct SeccionImagen: View {
    let modelo: ModeloEditor
    let biblioteca: BibliotecaFondos
    let dibujada: Bool
    /// El "×" a la vista en la primera reciente (las muestras); en la ventana real aparece al pasar el mouse.
    var cruzEnLaPrimera = false
    @State private var fallo = false
    /// Un archivo arrastrado está encima de la zona.
    @State private var encima = false

    var body: some View {
        let recientes = biblioteca.recientesQueExisten()
        let actual: String? = if case .imagen(let ruta) = modelo.proyecto.estilo.fondo { ruta } else { nil }
        VStack(alignment: .leading, spacing: 0) {
            zona.padding(.top, 12)
            if fallo {
                AyudaEstilo(texto: L("No pude usar esa imagen. Prueba con otra en JPG, PNG o HEIC.")).padding(.top, 8)
            }
            if !recientes.isEmpty {
                TituloSeccionEstilo(texto: L("Últimas usadas"))
                GrillaColumnas(columnas: 2, separacionH: 8, separacionV: 10) {
                    ForEach(recientes, id: \.ruta) { r in
                        MiniaturaReciente(imagen: r, elegida: r.ruta == actual, dibujada: dibujada,
                                          cruzALaVista: cruzEnLaPrimera && r.ruta == recientes.first?.ruta,
                                          quitar: { biblioteca.quitar(r.ruta) }) {
                            fallo = false
                            modelo.cambiarEstilo { $0.fondo = .imagen(ruta: r.ruta) }
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(L("Últimas usadas"))
            }
        }
    }

    /// `.soltar`: borde punteado de 1,5 pt y radio 9, 18 pt arriba, 16 abajo y 12 a los lados; el ícono de 22 pt, el botón y
    /// la nota, centrados y a 8 pt uno de otro. Con un archivo encima, el borde va en acento.
    private var zona: some View {
        VStack(spacing: 8) {
            IconoImagen().stroke(PaletaEditor.gris.color,
                                 style: StrokeStyle(lineWidth: 1.4 * 22 / 16, lineCap: .round, lineJoin: .round))
                .frame(width: 22, height: 22)
                .accessibilityHidden(true)
            BotonFila(titulo: L("Elegir imagen…"), accion: elegir)
                .accessibilityLabel(L("Elegir imagen"))
            Text(L("o arrástrala aquí · JPG, PNG o HEIC")).font(.system(size: 11.5)).foregroundStyle(PaletaEditor.gris.color)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 18).padding(.bottom, 16).padding(.horizontal, 12)
        .overlay(Contorno(forma: RoundedRectangle(cornerRadius: 9),
                          color: encima ? PaletaEditor.acento.color : PaletaEditor.bordeSoltar.color, puntos: 1.5, trazos: [4, 3]))
        .contentShape(Rectangle())
        .modifier(SoltarImagen(activo: !dibujada, encima: $encima, usar: usar))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Imagen de fondo"))
    }

    /// "Elegir imagen…": el panel de abrir del sistema con JPG, PNG y HEIC, de a una.
    private func elegir() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.jpeg, .png, .heic]
        p.allowsMultipleSelection = false
        p.canChooseDirectories = false
        p.prompt = L("Elegir")
        let alElegir: (NSApplication.ModalResponse) -> Void = { r in
            guard r == .OK, let url = p.url else { return }
            MainActor.assumeIsolated { usar(url) }
        }
        if let w = NSApp.keyWindow { p.beginSheetModal(for: w, completionHandler: alElegir) } else { p.begin(completionHandler: alElegir) }
    }

    /// La copia y la pone de fondo, en un paso de deshacer. Un archivo que no se puede leer como imagen no se copia ni entra
    /// en "Últimas usadas".
    private func usar(_ url: URL) {
        guard FondoMotor.disponible(.imagen(ruta: url.path), carpeta: modelo.carpeta),
              let copia = try? biblioteca.importar(url) else {
            fallo = true
            return
        }
        fallo = false
        modelo.cambiarEstilo { $0.fondo = .imagen(ruta: copia.ruta) }
    }
}

/// Soltar un archivo en la zona usa el primero, si hay varios. Las muestras no lo ponen: `ImageRenderer` pinta un destino de
/// arrastre como una vista que no sabe dibujar.
private struct SoltarImagen: ViewModifier {
    let activo: Bool
    @Binding var encima: Bool
    let usar: (URL) -> Void

    func body(content: Content) -> some View {
        if activo {
            content.dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first else { return false }
                usar(url)
                return true
            } isTargeted: { encima = $0 }
        } else {
            content
        }
    }
}

/// `.reciente`: la miniatura 16:10 (radio 6, filete de medio punto y, si es el fondo, el anillo) y, 5 pt más abajo, el
/// nombre del archivo original en 11,5 pt: gris, o en tinta y seminegrita si es la elegida. Quitarla de la lista (decisión 20)
/// se puede con el "×" que aparece al pasar el mouse, con "Quitar" en el menú contextual y con la acción "Quitar" de VoiceOver;
/// ninguna pide confirmación.
private struct MiniaturaReciente: View {
    let imagen: ImagenReciente
    let elegida: Bool
    let dibujada: Bool
    /// El "×" a la vista sin el mouse encima (las muestras).
    var cruzALaVista = false
    let quitar: () -> Void
    let elegir: () -> Void
    @State private var encima = false
    /// La × tiene el foco del teclado (Tab con "Acceso total por teclado"): entonces también se ve.
    @FocusState private var cruzEnfocada: Bool
    @Environment(\.accessibilityReduceMotion) private var reducirMovimiento
    /// Sube cuando llega la miniatura que se estaba haciendo, para volver a pintar.
    @State private var llegadas = 0

    var body: some View {
        let _ = llegadas
        let fondo = Fondo.imagen(ruta: imagen.ruta)
        let mini = dibujada ? MiniaturasFondo.compartidas.imagenAhora(fondo)
            : MiniaturasFondo.compartidas.imagen(fondo) { llegadas += 1 }
        Button(action: elegir) {
            VStack(alignment: .leading, spacing: 5) {
                PaletaEditor.suave.color
                    .aspectRatio(16 / 10, contentMode: .fit)
                    .overlay { if let mini { Image(decorative: mini, scale: 2).resizable().aspectRatio(contentMode: .fill) } }
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(PaletaEditor.fileteMiniatura.color, lineWidth: 0.5))
                    .overlay { if elegida { AnilloElegido(radio: 9, afuera: 4) } }
                Text(imagen.nombre).font(.system(size: 11.5, weight: elegida ? .semibold : .regular))
                    .foregroundStyle(elegida ? PaletaEditor.texto.color : PaletaEditor.gris.color)
                    .lineLimit(1).truncationMode(.tail)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(imagen.nombre)
        .accessibilityLabel(imagen.nombre)
        .accessibilityAddTraits(elegida ? .isSelected : [])
        .accessibilityAction(named: "Quitar", quitar)
        .overlay(alignment: .topTrailing) { cruz }
        .onHover { encima = $0 }
        .contextMenu { Button(L("Quitar"), action: quitar) }
    }

    /// El "×": un círculo blanco de 16 pt con sombra suave, a 5 pt de la esquina de la miniatura y con 22 pt de zona de
    /// clic. Un botón aparte del de la miniatura; para VoiceOver lo cubre la acción "Quitar". Aparece con el mouse encima o con
    /// su propio foco del teclado, así que Espacio nunca la activa sin verse.
    private var cruz: some View {
        let visible = encima || cruzALaVista || cruzEnfocada
        return Button(action: quitar) {
            ZStack {
                Circle().fill(PaletaEditor.ventana.color)
                    .shadow(color: PaletaEditor.sombraPerilla.color, radius: 1.5, y: 0.5)
                CruzQuitar().stroke(PaletaEditor.texto.color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .frame(width: 6, height: 6)
            }
            .frame(width: 16, height: 16)
            .frame(width: 22, height: 22)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focused($cruzEnfocada)
        .padding(.top, 2).padding(.trailing, 2)
        .opacity(visible ? 1 : 0)
        .allowsHitTesting(visible)
        .animation(reducirMovimiento ? nil : .easeOut(duration: 0.12), value: visible)
        .help(L("Quitar de las últimas usadas"))
        .accessibilityHidden(true)
    }
}

/// La × del botón de quitar: dos diagonales que llenan su marco.
private struct CruzQuitar: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.move(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        return p
    }
}

/// El ícono de una imagen (caja de 16): el marco, el sol y las montañas, al tamaño de su marco.
private struct IconoImagen: Shape {
    func path(in r: CGRect) -> Path {
        let k = min(r.width, r.height) / 16
        func q(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * k, y: r.minY + y * k) }
        var p = Path()
        p.addRoundedRect(in: CGRect(origin: q(2, 3), size: CGSize(width: 12 * k, height: 10 * k)),
                         cornerSize: CGSize(width: 2 * k, height: 2 * k))
        p.addEllipse(in: CGRect(x: r.minX + 4.8 * k, y: r.minY + 5.3 * k, width: 2.4 * k, height: 2.4 * k))
        p.move(to: q(2.5, 11.5)); p.addLine(to: q(5.7, 8.3)); p.addLine(to: q(8, 10.6)); p.addLine(to: q(9.8, 8.8))
        p.addLine(to: q(13.5, 12.5))
        return p
    }
}
