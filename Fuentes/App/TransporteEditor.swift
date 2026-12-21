import SwiftUI

/// `.transporte` de la maqueta (diseño 3.3): reproducir, el reloj, las duraciones, deshacer y rehacer, la lupa y el imán.
/// Desde 1.2 el reloj marca el tiempo del video final, como la regla de la línea (decisión 1). 66 pt de alto con el filete de arriba dentro.
struct TransporteEditor: View {
    let modelo: ModeloEditor
    @Environment(\.accessibilityReduceMotion) private var sinMovimiento
    @State private var destello = false

    var body: some View {
        // Con el panel de estilos al lado, a 1100 pt de ventana quedan 788 para el transporte: si no cabe con 18 pt entre
        // las piezas, van 10 (la maqueta no tiene ese ancho; así nada se recorta ni empuja el panel).
        ViewThatFits(in: .horizontal) {
            fila(espacio: 18)
            fila(espacio: 10)
        }
        .padding(.leading, 18).padding(.trailing, 16)
        .frame(height: MedidasEditor.transporte)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .top) { Rectangle().fill(PaletaEditor.linea.color).frame(height: 1) }
        .onChange(of: modelo.mapa.duracionFinal) { destellar() }
    }

    private func fila(espacio: CGFloat) -> some View {
        HStack(spacing: espacio) {
            botonReproducir
            reloj
            duraciones
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                BotonIconoEditor(glifo: .deshacer, activo: modelo.puedeDeshacer, ayuda: L("Deshacer (⌘Z)"), nombre: L("Deshacer")) { modelo.deshacer() }
                BotonIconoEditor(glifo: .rehacer, activo: modelo.puedeRehacer, ayuda: L("Rehacer (⇧⌘Z)"), nombre: L("Rehacer")) { modelo.rehacer() }
            }
            separador
            HStack(spacing: 4) {
                BotonIconoEditor(glifo: .alejar, ayuda: L("Lupa de la línea de tiempo: ⌘−"), nombre: L("Alejar línea de tiempo")) { modelo.lupa(-1) }
                rotuloLupaVista
                BotonIconoEditor(glifo: .acercar, ayuda: L("Lupa de la línea de tiempo: ⌘+"), nombre: L("Acercar línea de tiempo")) { modelo.lupa(1) }
            }
            separador
            botonIman
        }
    }

    // MARK: Piezas

    @ViewBuilder private var botonReproducir: some View {
        let motivo = modelo.motivoSinReproducir
        Button { modelo.reproductor?.alternar() } label: {
            ZStack {
                Circle().fill(PaletaEditor.texto.color)
                GlifoEditorVista(glifo: modelo.reproduciendo ? .pausa : .reproducir, relleno: true)
                    .foregroundStyle(PaletaEditor.ventana.color)
                    .frame(width: 14, height: 14)
            }
            .frame(width: 38, height: 38)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(motivo != nil)
        .opacity(motivo == nil ? 1 : 0.4)
        .help(motivo.map { texto($0) } ?? "")
        .accessibilityLabel(modelo.reproduciendo ? L("Pausar") : L("Reproducir"))
    }

    /// `.reloj`: 42 pt semibold, centésimas en gris2, ancho mínimo 178. El cabezal en el video final: sobre una unión
    /// marca lo mismo que la regla bajo él.
    private var reloj: some View {
        let final = modelo.mapa.aFinal(modelo.cabezal)
        let p = partesTiempo(final)
        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(p.minutosSegundos)
            Text("\(Idioma.coma)\(p.centesimas)").foregroundStyle(PaletaEditor.gris2.color)
        }
        .font(.system(size: 42, weight: .semibold))
        .tracking(-0.045 * 42)
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize()
        .frame(minWidth: 178, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(formatoTiempo(final))
    }

    /// `.duracion`: "de 1:44,00", el largo del video final que mide el reloj (con destello de acento al cambiar), y abajo
    /// "Grabación 2:05,00".
    private var duraciones: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(textoDuracionFinal(modelo.mapa.duracionFinal))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(destello ? PaletaEditor.acento.color : PaletaEditor.texto.color)
                .frame(height: 12 * 1.45)
            Text(textoGrabacion(modelo.eventos.duracion))
                .frame(height: 12 * 1.45)
        }
        .font(.system(size: 12))
        .monospacedDigit()
        .foregroundStyle(PaletaEditor.gris.color)
        .lineLimit(1)
        .fixedSize()
    }

    /// El acento aparece de golpe y se apaga en 0,9 s; con "Reducir movimiento", nada.
    private func destellar() {
        guard !sinMovimiento else { return }
        var sinAnimar = Transaction()
        sinAnimar.disablesAnimations = true
        withTransaction(sinAnimar) { destello = true }
        DispatchQueue.main.async { withAnimation(.easeOut(duration: 0.9)) { destello = false } }
    }

    /// `.lupa-et`: "Todo a la vista", "24 s a la vista" o "Cuadro por cuadro", en un rótulo de 118 pt.
    private var rotuloLupaVista: some View {
        let r = rotuloLupa(modelo.vista, duracion: modelo.eventos.duracion, fps: modelo.fps)
        return HStack(spacing: 0) {
            Text(r.negrita).fontWeight(.semibold).foregroundStyle(PaletaEditor.texto.color)
            Text(r.resto).foregroundStyle(PaletaEditor.gris.color)
        }
        .font(.system(size: 12))
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize()
        .frame(minWidth: 118)
    }

    private var separador: some View {
        Rectangle().fill(PaletaEditor.linea.color).frame(width: 1, height: 22)
    }

    /// `.iman`: encendido, fondo tinta y texto blanco; apagado, borde y texto gris.
    private var botonIman: some View {
        Button { modelo.alternarIman() } label: {
            HStack(spacing: 6) {
                GlifoEditorVista(glifo: .iman).frame(width: 16, height: 16)
                Text(L("Imán")).font(.system(size: 12.5, weight: .medium))
            }
            .padding(.leading, 9).padding(.trailing, 11)
            .frame(height: 30)
            .foregroundStyle(modelo.iman ? PaletaEditor.ventana.color : PaletaEditor.gris.color)
            .background(RoundedRectangle(cornerRadius: 7).fill(modelo.iman ? PaletaEditor.texto.color : Color.clear))
            .overlay {
                if !modelo.iman { RoundedRectangle(cornerRadius: 7).strokeBorder(PaletaEditor.linea.color, lineWidth: 1) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L("Los bordes se pegan al cabezal, a los clics, a los cortes y a otros bloques"))
        .accessibilityAddTraits(modelo.iman ? .isSelected : [])
    }
}

/// `.icb`: botón de ícono de 30 pt, con fondo al pasar el puntero; inactivo, en gris2.
struct BotonIconoEditor: View {
    let glifo: GlifoEditor
    var activo = true
    let ayuda: String
    let nombre: String
    let accion: () -> Void
    @State private var encima = false

    var body: some View {
        Button(action: accion) {
            GlifoEditorVista(glifo: glifo)
                .frame(width: 16, height: 16)
                .frame(width: 30, height: 30)
                .foregroundStyle(activo ? PaletaEditor.texto.color : PaletaEditor.gris2.color)
                .background(RoundedRectangle(cornerRadius: 7).fill(encima && activo ? PaletaEditor.hover.color : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!activo)
        .onHover { encima = $0 }
        .help(ayuda)
        .accessibilityLabel(nombre)
    }
}

/// Íconos del editor (los SVG de la maqueta, en una caja de 16; reproducir y pausa en una de 14, rellenos).
enum GlifoEditor {
    case deshacer, rehacer, alejar, acercar, iman, reproducir, pausa

    /// Trazos en unidades de su caja. Los arcos van como dos cuartos de círculo (k = 0,5523 r).
    func camino() -> Path {
        var p = Path()
        switch self {
        case .deshacer:
            p.move(to: CGPoint(x: 5.5, y: 3.5)); p.addLine(to: CGPoint(x: 2.5, y: 6.5)); p.addLine(to: CGPoint(x: 5.5, y: 9.5))
            p.move(to: CGPoint(x: 2.8, y: 6.5)); p.addLine(to: CGPoint(x: 9.5, y: 6.5))
            p.addCurve(to: CGPoint(x: 13, y: 10), control1: CGPoint(x: 11.433, y: 6.5), control2: CGPoint(x: 13, y: 8.067))
            p.addCurve(to: CGPoint(x: 9.5, y: 13.5), control1: CGPoint(x: 13, y: 11.933), control2: CGPoint(x: 11.433, y: 13.5))
            p.addLine(to: CGPoint(x: 7, y: 13.5))
        case .rehacer:
            p.move(to: CGPoint(x: 10.5, y: 3.5)); p.addLine(to: CGPoint(x: 13.5, y: 6.5)); p.addLine(to: CGPoint(x: 10.5, y: 9.5))
            p.move(to: CGPoint(x: 13.2, y: 6.5)); p.addLine(to: CGPoint(x: 6.5, y: 6.5))
            p.addCurve(to: CGPoint(x: 3, y: 10), control1: CGPoint(x: 4.567, y: 6.5), control2: CGPoint(x: 3, y: 8.067))
            p.addCurve(to: CGPoint(x: 6.5, y: 13.5), control1: CGPoint(x: 3, y: 11.933), control2: CGPoint(x: 4.567, y: 13.5))
            p.addLine(to: CGPoint(x: 9, y: 13.5))
        case .alejar, .acercar:
            p.addEllipse(in: CGRect(x: 7 - 4.5, y: 7 - 4.5, width: 9, height: 9))
            p.move(to: CGPoint(x: 10.4, y: 10.4)); p.addLine(to: CGPoint(x: 14, y: 14))
            p.move(to: CGPoint(x: 5, y: 7)); p.addLine(to: CGPoint(x: 9, y: 7))
            if self == .acercar { p.move(to: CGPoint(x: 7, y: 5)); p.addLine(to: CGPoint(x: 7, y: 9)) }
        case .iman:
            p.move(to: CGPoint(x: 4, y: 2.5)); p.addLine(to: CGPoint(x: 4, y: 7.5))
            p.addCurve(to: CGPoint(x: 8, y: 11.5), control1: CGPoint(x: 4, y: 9.709), control2: CGPoint(x: 5.791, y: 11.5))
            p.addCurve(to: CGPoint(x: 12, y: 7.5), control1: CGPoint(x: 10.209, y: 11.5), control2: CGPoint(x: 12, y: 9.709))
            p.addLine(to: CGPoint(x: 12, y: 2.5))
            p.move(to: CGPoint(x: 4, y: 5)); p.addLine(to: CGPoint(x: 6.5, y: 5))
            p.move(to: CGPoint(x: 9.5, y: 5)); p.addLine(to: CGPoint(x: 12, y: 5))
            p.move(to: CGPoint(x: 6.5, y: 2.5)); p.addLine(to: CGPoint(x: 6.5, y: 7.5))
            p.addCurve(to: CGPoint(x: 8, y: 9), control1: CGPoint(x: 6.5, y: 8.328), control2: CGPoint(x: 7.172, y: 9))
            p.addCurve(to: CGPoint(x: 9.5, y: 7.5), control1: CGPoint(x: 8.828, y: 9), control2: CGPoint(x: 9.5, y: 8.328))
            p.addLine(to: CGPoint(x: 9.5, y: 2.5))
        case .reproducir:
            p.move(to: CGPoint(x: 3, y: 1.6)); p.addLine(to: CGPoint(x: 3, y: 12.4)); p.addLine(to: CGPoint(x: 12, y: 7))
            p.closeSubpath()
        case .pausa:
            p.addRoundedRect(in: CGRect(x: 3, y: 2, width: 3, height: 10), cornerSize: CGSize(width: 0.8, height: 0.8))
            p.addRoundedRect(in: CGRect(x: 8, y: 2, width: 3, height: 10), cornerSize: CGSize(width: 0.8, height: 0.8))
        }
        return p
    }

    var caja: CGFloat { self == .reproducir || self == .pausa ? 14 : 16 }
}

/// Un `GlifoEditor` al tamaño de su marco, con trazo de 1,6 (`.ic` de la maqueta) o relleno.
struct GlifoEditorVista: View {
    let glifo: GlifoEditor
    var relleno = false

    var body: some View {
        Canvas { ctx, size in
            let k = size.width / glifo.caja
            ctx.scaleBy(x: k, y: k)
            if relleno { ctx.fill(glifo.camino(), with: .foreground) }
            else { ctx.stroke(glifo.camino(), with: .foreground, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)) }
        }
        .accessibilityHidden(true)
    }
}
