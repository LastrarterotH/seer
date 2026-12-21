import SwiftUI

/// `.f-sec[data-t=color]`: las 16 muestras en dos filas de ocho (la elegida con anillo) y "Personalizado", con la muestra y
/// el hexadecimal en su misma fila y el selector compacto debajo. Una muestra o el hexadecimal confirmado es un clic (un
/// paso de deshacer); arrastrar en el selector es un gesto de estilo.
struct SeccionColor: View {
    let modelo: ModeloEditor
    let dibujada: Bool
    /// Un arrastre del selector en curso (`ModeloEditor.colorDeSelector`).
    @State private var arrastrando = false

    /// El color que pone tocar Color con un fondo de otro tipo: el de la maqueta.
    static let inicial = RGBA(r: 0x1C/255.0, g: 0x1C/255.0, b: 0x22/255.0, a: 1)

    var body: some View {
        let elegido: RGBA? = if case .color(let c) = modelo.proyecto.estilo.fondo { c } else { nil }
        let actual = elegido ?? Self.inicial
        VStack(alignment: .leading, spacing: 0) {
            GrillaColumnas(columnas: 8, separacionH: 5, separacionV: 5) {
                ForEach(ColoresMaqueta.muestras, id: \.self) { m in
                    MuestraColor(hex: m, elegida: elegido.map(hexDesdeRGBA) == m, compacta: true) {
                        if let c = rgbaDesdeHex(m) { modelo.cambiarEstilo { $0.fondo = .color(c) } }
                    }
                }
            }
            .padding(.top, 12)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L("Muestras"))
            // `.p-et.pers`: el título y, a la derecha, la muestra con el hexadecimal (que se salía del panel en la maqueta
            // a 1280 × 800: aquí mide 132 pt).
            HStack(spacing: 8) {
                Text(L("Personalizado")).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                PieColor(color: actual, compacto: true, dibujada: dibujada) { c in
                    modelo.cambiarEstilo { $0.fondo = .color(c) }
                }
            }
            .padding(.top, 10).padding(.bottom, 5)
            SelectorColor(color: actual, compacto: true, dibujada: dibujada) { c, terminado in
                modelo.colorDeSelector(terminado: terminado, arrastrando: &arrastrando) { $0.fondo = .color(c) }
            }
        }
    }
}
