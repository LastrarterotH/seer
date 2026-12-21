import SwiftUI
import AppKit

// El selector de color propio de la maqueta (`crearSelector`): el cuadro de saturación y brillo, la barra de tono y el pie
// con la muestra y el hexadecimal. Lo usan la sección Color, los campos del degradado y el color propio del borde de la
// cámara. Aquí también van las muestras de color (`.muestra`), el globo que muestra el selector (`.pop`) con su botón de
// ícono y su cruz, y el paso de sus avisos a los gestos de estilo del modelo.

extension RGBA {
    /// El color para pintarlo en la interfaz.
    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: a) }
}

/// `.selector`: el cuadro de 96 pt, la barra de tono y el pie, con 9 pt entre ellos; compacto (la sección Color), el cuadro
/// de 46 pt, 7 pt entre las piezas y sin el pie, que va en la fila de "Personalizado". Arrastrar en el cuadro o en la barra
/// avisa `alCambiar(color, false)` en cada paso y `alCambiar(color, true)` una sola vez al final: al soltar o, con el último
/// color, si el arrastre se corta sin soltar (el globo se cierra, la vista se va; `arrastreCompleto`). El hexadecimal
/// confirmado avisa una sola vez, terminado. Lo que avisa va redondeado a 8 bits por canal: lo mismo que muestra el
/// hexadecimal.
struct SelectorColor: View {
    let color: RGBA
    var compacto = false
    /// Las muestras pintan el hexadecimal (`ImageRenderer` no dibuja un campo de AppKit).
    var dibujada = false
    let alCambiar: (RGBA, _ terminado: Bool) -> Void
    /// El HSV que se ve: conserva el tono aunque el color sea un gris o el negro, y la perilla queda donde la dejó el puntero.
    @State private var visto: HSV

    init(color: RGBA, compacto: Bool = false, dibujada: Bool = false,
         alCambiar: @escaping (RGBA, _ terminado: Bool) -> Void) {
        self.color = color
        self.compacto = compacto
        self.dibujada = dibujada
        self.alCambiar = alCambiar
        _visto = State(initialValue: hsv(color))
    }

    var body: some View {
        VStack(spacing: compacto ? 7 : 9) {
            CuadroSaturacionBrillo(visto: visto, alto: compacto ? 46 : 96) { s, v, terminado in
                visto.s = s
                visto.v = v
                alCambiar(salida, terminado)
            }
            BarraTono(tono: visto.h) { h, terminado in
                visto.h = h
                // Como la maqueta: sobre un gris o el negro, mover el tono le da color.
                if visto.s < 0.05 { visto.s = 0.7 }
                if visto.v < 0.05 { visto.v = 0.8 }
                alCambiar(salida, terminado)
            }
            if !compacto { PieColor(color: color, dibujada: dibujada) { alCambiar($0, true) } }
        }
        .onChange(of: color) { _, nuevo in seguir(nuevo) }
    }

    private var salida: RGBA { rgbaDesdeHex(hexDesdeRGBA(rgba(visto))) ?? rgba(visto) }

    /// El color cambió por fuera (el hexadecimal, una muestra, un ⌘Z): el HSV visto pasa a ser el suyo, salvo que ya lo sea.
    /// En un gris o en el negro se queda el tono de antes.
    private func seguir(_ c: RGBA) {
        guard hexDesdeRGBA(rgba(visto)) != hexDesdeRGBA(c) else { return }
        var n = hsv(c)
        if n.s == 0 || n.v == 0 { n.h = visto.h }
        visto = n
    }
}

/// `.sv`: el tono puro, aclarado hacia la izquierda y oscurecido hacia abajo, con radio 7 y filete de medio punto. La
/// perilla va en la saturación (x) y el brillo (y) y, como en la maqueta, se recorta en los bordes.
private struct CuadroSaturacionBrillo: View {
    let visto: HSV
    let alto: CGFloat
    let mover: (_ s: Double, _ v: Double, _ terminado: Bool) -> Void

    var body: some View {
        GeometryReader { g in
            let w = max(g.size.width, 1), h = max(g.size.height, 1)
            ZStack(alignment: .topLeading) {
                // El blanco y el negro del modelo de color, no de la paleta: dan la saturación y el brillo.
                Color(hue: visto.h / 360, saturation: 1, brightness: 1)
                LinearGradient(colors: [.white, .white.opacity(0)], startPoint: .leading, endPoint: .trailing)
                LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom)
                PerillaColor(color: rgba(visto).color)
                    .position(x: visto.s * w, y: (1 - visto.v) * h)
            }
            .contentShape(Rectangle())
            .arrastreCompleto(mover: { avisar($0.location, en: g.size, false) },
                              terminar: { avisar($0.location, en: g.size, true) })
        }
        .frame(height: alto)
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(PaletaEditor.fileteSelector.color, lineWidth: 0.5))
        .accessibilityElement()
        .accessibilityLabel(L("Saturación y brillo"))
        .accessibilityValue(L("Saturación \(Int((visto.s * 100).rounded())) %, brillo \(Int((visto.v * 100).rounded())) %"))
    }

    private func avisar(_ p: CGPoint, en t: CGSize, _ terminado: Bool) {
        mover(Double(min(max(p.x / max(t.width, 1), 0), 1)), Double(1 - min(max(p.y / max(t.height, 1), 0), 1)), terminado)
    }
}

/// `.sv i`: 14 pt del color elegido, con un anillo blanco de 2 pt, un filete oscuro de 1 pt por fuera y sombra.
private struct PerillaColor: View {
    let color: Color

    var body: some View {
        Circle().fill(color).frame(width: 14, height: 14)
            .padding(2).background(Circle().fill(PaletaEditor.perilla.color))
            .padding(1).background(Circle().fill(PaletaEditor.filetePerilla.color))
            .compositingGroup()
            .shadow(color: PaletaEditor.sombraPerillaColor.color, radius: 2, y: 1)
            .allowsHitTesting(false)
    }
}

/// `.desl.tono`: el riel de 10 pt con todos los tonos y la perilla blanca de 15 pt del deslizador, en 18 pt de alto. El tono
/// va en grados enteros; como un `input type=range`, tomar la perilla no la hace saltar.
private struct BarraTono: View {
    let tono: Double
    let mover: (_ h: Double, _ terminado: Bool) -> Void
    @State private var agarre: CGFloat = 0

    var body: some View {
        let f = min(max(tono / 360, 0), 1)
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(LinearGradient(colors: (0...6).map { Color(hue: Double($0) / 6, saturation: 1, brightness: 1) },
                                         startPoint: .leading, endPoint: .trailing))
                    .overlay(Capsule().strokeBorder(PaletaEditor.fileteSelector.color, lineWidth: 0.5))
                    .frame(height: 10)
                Circle().fill(PaletaEditor.perilla.color)
                    .overlay(Circle().stroke(PaletaEditor.filetePerilla.color, lineWidth: 0.5))
                    .frame(width: 15, height: 15)
                    .shadow(color: PaletaEditor.sombraPerillaDeslizador.color, radius: 1.5, y: 1)
                    .offset(x: f * max(w - 15, 0))
            }
            .frame(width: w, height: 18)
            .contentShape(Rectangle())
            .arrastreCompleto(empezar: { v in
                let centro = 7.5 + f * max(w - 15, 0)
                agarre = abs(v.startLocation.x - centro) <= 7.5 ? centro - v.startLocation.x : 0
            }, mover: { v in
                mover(tonoEn(v.location.x + agarre, w), false)
            }, terminar: { v in
                mover(tonoEn(v.location.x + agarre, w), true)
            })
        }
        .frame(height: 18)
        .accessibilityElement()
        .accessibilityLabel(L("Tono"))
        .accessibilityValue(L("\(Int(tono.rounded())) grados"))
        .accessibilityAdjustableAction { d in
            switch d {
            case .increment: mover(min(tono + 5, 360), true)
            case .decrement: mover(max(tono - 5, 0), true)
            @unknown default: break
            }
        }
    }

    private func tonoEn(_ x: CGFloat, _ w: CGFloat) -> Double {
        (Double(min(max((x - 7.5) / max(w - 15, 1), 0), 1)) * 360).rounded()
    }
}

/// `.sel-pie`: la muestra del color y la caja del hexadecimal. Compacto (en la fila de "Personalizado"): 132 pt, muestra de
/// 20 y 6 entre ambas; si no (el selector del globo), todo el ancho, muestra de 24 y 8 entre ambas.
struct PieColor: View {
    let color: RGBA
    var compacto = false
    var dibujada = false
    let alConfirmar: (RGBA) -> Void

    var body: some View {
        HStack(spacing: compacto ? 6 : 8) {
            let lado: CGFloat = compacto ? 20 : 24
            RoundedRectangle(cornerRadius: 5).fill(color.color)
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(PaletaEditor.fileteMuestra.color, lineWidth: 1))
                .frame(width: lado, height: lado)
                .accessibilityHidden(true)
            CampoHex(color: color, anchoTexto: compacto ? 84 : 170, dibujada: dibujada, alConfirmar: alConfirmar)
        }
        .frame(width: compacto ? 132 : nil)
    }
}

/// `.sel-pie .caja.ch`: el "#" en gris y el hexadecimal a la izquierda, en mayúsculas, en una caja de 24 pt que llena el
/// ancho que le dejan. Se aplica al confirmar (↩, Tab o un clic fuera); uno mal escrito vuelve al color de antes, sin aviso.
private struct CampoHex: View {
    let color: RGBA
    let anchoTexto: CGFloat
    let dibujada: Bool
    let alConfirmar: (RGBA) -> Void
    @State private var enfocado = false

    var body: some View {
        let texto = String(hexDesdeRGBA(color).dropFirst())
        HStack(spacing: 0) {
            Text("#").font(.system(size: 11)).foregroundStyle(PaletaEditor.gris.color).padding(.trailing, 2)
            if dibujada {
                Text(texto).font(.system(size: 12, weight: .semibold)).monospacedDigit().tracking(0.02 * 12)
                    .frame(width: anchoTexto, height: 16, alignment: .leading)
            } else {
                CampoTexto(texto: texto, ancho: anchoTexto, etiqueta: L("Color en hexadecimal"), activo: true, enfocado: $enfocado,
                           confirmar: { s in
                               if let c = rgbaDesdeHex(s), hexDesdeRGBA(c) != hexDesdeRGBA(color) { alConfirmar(c) }
                           },
                           paso: { _, _, s, _ in s }, cancelar: {}, tamanoLetra: 12, alto: 16, alineacion: .left)
                    .frame(width: anchoTexto, height: 16)
            }
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 24)
        .background(RoundedRectangle(cornerRadius: 6).fill(PaletaEditor.ventana.color))
        .overlay(Filete(forma: RoundedRectangle(cornerRadius: 6),
                        color: enfocado ? PaletaEditor.acento.color : PaletaEditor.linea.color, grueso: enfocado))
    }
}

/// `.muestra`: un color con su filete; la elegida, con el anillo en tinta. Cuadrada y de radio 6, o de 20 pt de alto y
/// radio 5 en la grilla compacta de la sección Color (`.muestras.compactas`).
struct MuestraColor: View {
    let hex: String
    let elegida: Bool
    var compacta = false
    let accion: () -> Void

    var body: some View {
        let radio: CGFloat = compacta ? 5 : 6
        let boton = Button(action: accion) {
            RoundedRectangle(cornerRadius: radio).fill((rgbaDesdeHex(hex) ?? RGBA(r: 0, g: 0, b: 0, a: 1)).color)
                .overlay(RoundedRectangle(cornerRadius: radio).strokeBorder(PaletaEditor.fileteMuestra.color, lineWidth: 1))
                .contentShape(RoundedRectangle(cornerRadius: radio))
        }
        .buttonStyle(.plain)
        Group {
            if compacta { boton.frame(height: 20) } else { boton.aspectRatio(1, contentMode: .fit) }
        }
        .overlay { if elegida { AnilloElegido(radio: compacta ? 8 : 9, afuera: compacta ? 3.5 : 4) } }
        .help(hex)
        .accessibilityLabel(L("Color \(hex)"))
        .accessibilityAddTraits(elegida ? .isSelected : [])
    }
}

/// `.pop`: el globo de un campo de color, de 250 pt con 12 de margen: el título con el botón para cerrar y, 9 pt más abajo,
/// el selector completo.
struct GloboColor: View {
    let titulo: String
    let color: RGBA
    let cerrar: () -> Void
    let alCambiar: (RGBA, _ terminado: Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text(titulo).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                BotonIcono(lado: 22, ayuda: L("Cerrar"), accion: cerrar) {
                    IconoCerrar().stroke(style: StrokeStyle(lineWidth: 1.6, lineCap: .round)).frame(width: 12, height: 12)
                }
            }
            SelectorColor(color: color, alCambiar: alCambiar)
        }
        .padding(12)
        .frame(width: 250)
        .foregroundStyle(PaletaEditor.texto.color)
        .environment(\.colorScheme, .light)
        // Cerrar el globo con un clic fuera o con la X aplica el hexadecimal escrito, como ↩.
        .environment(\.confirmaAlDejarLaVentana, true)
    }
}

/// `.btn-ic`: un ícono gris en un cuadrado de radio 7; al pasar el mouse, en tinta sobre `--hover`.
struct BotonIcono<Icono: View>: View {
    let lado: CGFloat
    let ayuda: String
    let accion: () -> Void
    @ViewBuilder let icono: Icono
    @State private var encima = false

    var body: some View {
        Button(action: accion) {
            icono
                .foregroundStyle(encima ? PaletaEditor.texto.color : PaletaEditor.gris.color)
                .frame(width: lado, height: lado)
                .background(RoundedRectangle(cornerRadius: 7).fill(encima ? PaletaEditor.hover.color : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { encima = $0 }
        .help(ayuda)
        .accessibilityLabel(ayuda)
    }
}

/// La cruz para cerrar el globo (caja de 16), al tamaño de su marco.
struct IconoCerrar: Shape {
    func path(in r: CGRect) -> Path {
        let k = min(r.width, r.height) / 16
        func q(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * k, y: r.minY + y * k) }
        var p = Path()
        p.move(to: q(4, 4)); p.addLine(to: q(12, 12))
        p.move(to: q(12, 4)); p.addLine(to: q(4, 12))
        return p
    }
}

extension ModeloEditor {
    /// Un aviso de un `SelectorColor` (decisión 15). Sin terminar es un paso de un arrastre: el primero abre el gesto de
    /// estilo y cada uno rearma la vista previa con la cadencia de 0,12 s. Terminado, cierra ese gesto con un solo paso de
    /// deshacer; si no había arrastre (el hexadecimal, VoiceOver) es un cambio suelto. `arrastrando` es de la vista que
    /// muestra el selector. Si un ⌘Z cierra el gesto a mitad del arrastre, el resto no hace nada, como en los deslizadores.
    /// Cada arrastre llega terminado una sola vez, también si se corta sin soltar (`arrastreCompleto`), así que
    /// `arrastrando` siempre vuelve a falso y el arrastre o el hexadecimal siguiente empieza de cero. Por eso aquí no se
    /// reabre un gesto cuando `arrastrando` sigue en verdadero sin gesto abierto: después de un ⌘Z, el resto del arrastre
    /// volvería a poner el color.
    func colorDeSelector(terminado: Bool, arrastrando: inout Bool, _ cambio: (inout Estilo) -> Void) {
        if terminado && !arrastrando {
            cambiarEstilo(cambio)
            return
        }
        if !arrastrando {
            arrastrando = true
            empezarGestoEstilo()
        }
        enGestoEstilo(cambio)
        if terminado {
            arrastrando = false
            terminarGestoEstilo()
        }
    }
}
