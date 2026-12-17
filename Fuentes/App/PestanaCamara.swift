import SwiftUI

/// La pestaña Cámara del panel de estilos (`.p-hoja[data-p=camara]` de la maqueta): la forma, el tamaño y el borde, el
/// color del borde, la sombra, el espejo de esta grabación (decisión 16) y, al pie, dónde se cambian la posición y el
/// tamaño grande o en esquina. Elegir una forma, una muestra o el espejo es un clic con su paso de deshacer; los
/// deslizadores y las cajas son los de Cursor, y arrastrar en el globo del color propio es un gesto de estilo
/// (decisión 15). Una grabación sin cámara solo lo dice (decisión 20).
struct PestanaCamara: View {
    let modelo: ModeloEditor
    var dibujada = false

    var body: some View {
        if modelo.eventos.camaraInicio == nil {
            AyudaEstilo(texto: "Esta grabación no tiene cámara.")
        } else {
            let camara = modelo.proyecto.estilo.camara
            VStack(alignment: .leading, spacing: 0) {
                TituloSeccionEstilo(texto: "Forma", arriba: 2)
                GrillaColumnas(columnas: 3, separacionH: 6, separacionV: 6) {
                    ForEach(formasCamaraPanel, id: \.forma) { f in
                        BotonForma(forma: f.forma, nombre: f.nombre, elegida: f.forma == camara.forma) {
                            modelo.cambiarEstilo { $0.camara.forma = f.forma }
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Forma")
                // `.ctl.fila` lleva 5 pt arriba (la regla `.fila`); el Tamaño y la Sombra, 10 (la maqueta los fija así).
                AjusteEnFila(modelo: modelo, ajuste: .camaraTamano, dibujada: dibujada)
                    .padding(.top, 10)
                AjusteEnFila(modelo: modelo, ajuste: .camaraBorde, dibujada: dibujada)
                    .padding(.top, 5)
                TituloSeccionEstilo(texto: "Color del borde")
                ColoresBorde(modelo: modelo, color: camara.colorBorde)
                AjusteEnFila(modelo: modelo, ajuste: .camaraSombra, dibujada: dibujada)
                    .padding(.top, 10)
                InterruptorConNota(titulo: "Espejo", nota: "Te ves como en un espejo, igual que en una videollamada",
                                   encendido: camara.espejo) {
                    modelo.cambiarEstilo { $0.camara.espejo.toggle() }
                }
                .padding(.top, 4)
                AyudaEstilo(texto: "La posición y el tamaño grande o en esquina se cambian en la barra Cámara, abajo.")
                    .padding(.top, 8)
            }
        }
    }
}

/// `.forma`: 66 pt de alto y radio 10, en `suave` con su filete; el dibujito de la forma y el nombre de 12 pt en gris, con
/// 7 pt entre ellos. La elegida va en `ventana` con un filete de 1,5 pt en tinta; al pasar el mouse, en `hover` y en tinta.
private struct BotonForma: View {
    let forma: FormaCamara
    let nombre: String
    let elegida: Bool
    let accion: () -> Void
    @State private var encima = false

    var body: some View {
        let fondo = elegida ? PaletaEditor.ventana : encima ? PaletaEditor.hover : PaletaEditor.suave
        Button(action: accion) {
            VStack(spacing: 7) {
                DibujoForma(forma: forma)
                Text(nombre).font(.system(size: 12, weight: .medium)).lineLimit(1)
            }
            .foregroundStyle(elegida || encima ? PaletaEditor.texto.color : PaletaEditor.gris.color)
            .frame(maxWidth: .infinity)
            .frame(height: 66)
            .background(RoundedRectangle(cornerRadius: 10).fill(fondo.color))
            .overlay(Filete(forma: RoundedRectangle(cornerRadius: 10),
                            color: elegida ? PaletaEditor.texto.color : PaletaEditor.linea.color, grueso: elegida))
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .onHover { encima = $0 }
        .accessibilityLabel(nombre)
        .accessibilityAddTraits(elegida ? .isSelected : [])
    }
}

/// `.forma i`: el dibujito con un filete de 1,6 pt del color del texto, en 26 pt de alto: un círculo de 22, un cuadrado de
/// 22 con radio 6 o un rectángulo de 34 × 20 con radio 5.
private struct DibujoForma: View {
    let forma: FormaCamara

    var body: some View {
        Group {
            switch forma {
            case .circulo: Circle().strokeBorder(.foreground, lineWidth: 1.6).frame(width: 22, height: 22)
            case .cuadrado:
                RoundedRectangle(cornerRadius: 6).strokeBorder(.foreground, lineWidth: 1.6).frame(width: 22, height: 22)
            case .redondeado:
                RoundedRectangle(cornerRadius: 5).strokeBorder(.foreground, lineWidth: 1.6).frame(width: 34, height: 20)
            }
        }
        .frame(height: 26)
        .accessibilityHidden(true)
    }
}

/// `.muestras.borde`: Blanco, Negro y Rojo Seer, la muestra de "Color propio" y, a la derecha, el nombre del elegido o el
/// hexadecimal de un color propio, con 10 pt entre las piezas.
private struct ColoresBorde: View {
    let modelo: ModeloEditor
    let color: RGBA

    var body: some View {
        let elegido = bordeCamaraElegido(color)
        HStack(spacing: 10) {
            ForEach(Array(bordesCamara.enumerated()), id: \.offset) { i, b in
                MuestraRedonda(relleno: b.color.color, nombre: b.nombre, elegida: i == elegido) {
                    modelo.cambiarEstilo { $0.camara.colorBorde = b.color }
                }
            }
            MuestraPropia(modelo: modelo, color: color, elegida: elegido == nil)
            Text(elegido.map { bordesCamara[$0].nombre } ?? hexDesdeRGBA(color))
                .font(.system(size: 11.5)).foregroundStyle(PaletaEditor.gris.color).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Color del borde")
    }
}

/// `.muestra.redonda`: 24 pt en círculo con el filete de las muestras; la elegida, con el anillo en tinta. El nombre va
/// como ayuda.
private struct MuestraRedonda<Relleno: ShapeStyle>: View {
    let relleno: Relleno
    let nombre: String
    let elegida: Bool
    let accion: () -> Void

    var body: some View {
        Button(action: accion) {
            Circle().fill(relleno)
                .overlay(Circle().strokeBorder(PaletaEditor.fileteMuestra.color, lineWidth: 1))
                .frame(width: 24, height: 24)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .overlay { if elegida { AnilloElegido(radio: 16, afuera: 4) } }
        .help(nombre)
        .accessibilityLabel(nombre)
        .accessibilityAddTraits(elegida ? .isSelected : [])
    }
}

/// `.muestra.propia`: la rueda de colores de la maqueta (`conic-gradient` desde arriba, en sentido horario). Tocarla abre
/// el globo "Color del borde" con el selector, como un campo del degradado: arrastrar en él es un gesto de estilo y el
/// hexadecimal, un clic (`ModeloEditor.colorDeSelector`).
private struct MuestraPropia: View {
    let modelo: ModeloEditor
    let color: RGBA
    let elegida: Bool
    @State private var abierto = false
    /// Un arrastre del selector en curso (`ModeloEditor.colorDeSelector`).
    @State private var arrastrando = false

    private static let rueda = AngularGradient(
        colors: ["#E5281F", "#F5C542", "#34C77B", "#14B8A6", "#2F6BFF", "#A855F7", "#EC4899", "#E5281F"]
            .compactMap { rgbaDesdeHex($0)?.color },
        center: .center, startAngle: .degrees(-90), endAngle: .degrees(270))

    var body: some View {
        MuestraRedonda(relleno: Self.rueda, nombre: "Color propio", elegida: elegida) { abierto.toggle() }
            .popover(isPresented: $abierto, arrowEdge: .bottom) {
                GloboColor(titulo: "Color del borde", color: color, cerrar: { abierto = false }) { c, terminado in
                    modelo.colorDeSelector(terminado: terminado, arrastrando: &arrastrando) { $0.camara.colorBorde = c }
                }
            }
    }
}
