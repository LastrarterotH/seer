import SwiftUI

/// `.f-sec[data-t=degradado]`: cómo se arma ("Dos colores" o "Desde un color"), los colores (dos campos con ⇄ entre ellos,
/// o la base con su fila de tonos y la ayuda), el ángulo y los preajustes. "Desde un color" es del panel (decisión 18): el
/// fondo siempre es un `.degradado(a, b, angulo:)` y la base se ve mientras el fondo sea el degradado que sale de ella
/// (`baseVigente`); si un ⌘Z u otro cambio lo deja distinto, se ve "Dos colores" con los colores del fondo.
struct SeccionDegradado: View {
    let modelo: ModeloEditor
    /// La base de "Desde un color", que guarda el panel.
    @Binding var base: RGBA?
    let dibujada: Bool

    var body: some View {
        let fondo = modelo.proyecto.estilo.fondo
        let (a, b) = colores(fondo)
        let vigente = baseVigente(base, en: fondo)
        VStack(alignment: .leading, spacing: 0) {
            Segmentos(opciones: [
                Segmentos.Opcion(titulo: L("Dos colores"), encendida: vigente == nil) { base = nil },
                Segmentos.Opcion(titulo: L("Desde un color"), encendida: vigente != nil) {
                    // Al entrar, la base es el primer color y el fondo pasa a su degradado, en un paso de deshacer.
                    guard vigente == nil else { return }
                    base = a
                    ponerDesde(a)
                },
            ], lleno: true)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L("Cómo se arma el degradado"))
            .padding(.top, 12)
            if let vigente {
                TituloSeccionEstilo(texto: L("Color base"))
                HStack(spacing: 8) {
                    PozoColor(titulo: L("Color base"), color: vigente, modelo: modelo, antes: { base = $0 }) { e, c in
                        e.fondo = desde(c, angulo: angulo(e.fondo))
                    }
                    Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
                }
                GrillaColumnas(columnas: 8, separacionH: 7, separacionV: 7) {
                    ForEach(ColoresMaqueta.tonos, id: \.self) { t in
                        MuestraColor(hex: t, elegida: hexDesdeRGBA(vigente) == t) {
                            guard let c = rgbaDesdeHex(t) else { return }
                            base = c
                            ponerDesde(c)
                        }
                    }
                }
                .padding(.top, 10)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(L("Tonos"))
                AyudaEstilo(texto: L("\(Marca.nombre) arma el degradado con dos tonos vecinos del color que elijas."))
                    .padding(.top, 8)
            } else {
                TituloSeccionEstilo(texto: L("Colores"))
                HStack(spacing: 8) {
                    PozoColor(titulo: L("Primer color"), color: a, modelo: modelo) { e, c in
                        let (_, b, ang) = partes(e.fondo)
                        e.fondo = .degradado(c, b, angulo: ang)
                    }
                    BotonInvertir {
                        modelo.cambiarEstilo { e in
                            let (a, b, ang) = partes(e.fondo)
                            e.fondo = .degradado(b, a, angulo: ang)
                        }
                    }
                    PozoColor(titulo: L("Segundo color"), color: b, modelo: modelo) { e, c in
                        let (a, _, ang) = partes(e.fondo)
                        e.fondo = .degradado(a, c, angulo: ang)
                    }
                }
            }
            AjusteEnFila(modelo: modelo, ajuste: .angulo, dibujada: dibujada)
                .padding(.top, 10)
            TituloSeccionEstilo(texto: L("Preajustes"))
            GrillaColumnas(columnas: 4, separacionH: 7, separacionV: 7) {
                ForEach(Array(ColoresMaqueta.preajustes.enumerated()), id: \.offset) { _, p in
                    let pa = rgbaDesdeHex(p.a) ?? a, pb = rgbaDesdeHex(p.b) ?? b
                    Preajuste(a: pa, b: pb, nombre: p.nombre,
                              elegido: vigente == nil && hexDesdeRGBA(a) == p.a && hexDesdeRGBA(b) == p.b) {
                        // Un preajuste vuelve a "Dos colores" (su degradado no sale de la base) y conserva el ángulo.
                        modelo.cambiarEstilo { $0.fondo = .degradado(pa, pb, angulo: angulo($0.fondo)) }
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L("Preajustes"))
        }
    }

    /// El degradado que sale de la base `c`, con el ángulo de ahora, en un paso de deshacer.
    private func ponerDesde(_ c: RGBA) {
        modelo.cambiarEstilo { $0.fondo = desde(c, angulo: angulo($0.fondo)) }
    }

    private func desde(_ c: RGBA, angulo: Double) -> Fondo {
        let (x, y) = desdeColor(c)
        return .degradado(x, y, angulo: angulo)
    }

    /// Los colores y el ángulo del fondo; si no es un degradado (la sección se ve un instante con otro tipo), los de Seer.
    private func partes(_ f: Fondo) -> (RGBA, RGBA, Double) {
        if case .degradado(let a, let b, let ang) = f { return (a, b, ang) }
        if case .degradado(let a, let b, let ang) = Estilo.porDefecto.fondo { return (a, b, ang) }
        return (RGBA(r: 0, g: 0, b: 0, a: 1), RGBA(r: 0, g: 0, b: 0, a: 1), 135)
    }

    private func colores(_ f: Fondo) -> (RGBA, RGBA) { let (a, b, _) = partes(f); return (a, b) }
    private func angulo(_ f: Fondo) -> Double { partes(f).2 }
}

/// `.pozo`: la muestra de 24 pt y el hexadecimal en 32 pt de alto, radio 7 y filete (de acento mientras su globo está
/// abierto). Tocarlo abre el globo con el selector; arrastrar en él es un gesto de estilo y el hexadecimal, un clic.
/// `poner` escribe el color en el estilo y `antes` corre justo antes, dentro del mismo cambio (la base del panel): si el
/// modelo no aplica el cambio (un ⌘Z cerró el gesto a mitad del arrastre), la base tampoco cambia y no queda distinta
/// del fondo.
private struct PozoColor: View {
    let titulo: String
    let color: RGBA
    let modelo: ModeloEditor
    var antes: (RGBA) -> Void = { _ in }
    let poner: (inout Estilo, RGBA) -> Void
    @State private var abierto = false
    @State private var encima = false
    /// Un arrastre del selector en curso (`ModeloEditor.colorDeSelector`).
    @State private var arrastrando = false

    var body: some View {
        Button { abierto.toggle() } label: {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 5).fill(color.color)
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(PaletaEditor.fileteMuestra.color, lineWidth: 1))
                    .frame(width: 24, height: 24)
                Text(hexDesdeRGBA(color)).font(.system(size: 12.5, weight: .semibold)).monospacedDigit()
                    .tracking(0.01 * 12.5).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.leading, 4).padding(.trailing, 8)
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 7).fill(encima ? PaletaEditor.hover.color : .clear))
            .overlay(Filete(forma: RoundedRectangle(cornerRadius: 7),
                            color: abierto ? PaletaEditor.acento.color : PaletaEditor.linea.color, grueso: abierto))
            .contentShape(RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .onHover { encima = $0 }
        .popover(isPresented: $abierto, arrowEdge: .bottom) {
            GloboColor(titulo: titulo, color: color, cerrar: { abierto = false }) { c, terminado in
                modelo.colorDeSelector(terminado: terminado, arrastrando: &arrastrando) { antes(c); poner(&$0, c) }
            }
        }
        .help(titulo)
        .accessibilityLabel(titulo)
        .accessibilityValue(hexDesdeRGBA(color))
    }
}

/// `.btn-ic` con "Invertir los colores": las dos flechas opuestas de la maqueta.
private struct BotonInvertir: View {
    let accion: () -> Void

    var body: some View {
        BotonIcono(lado: 28, ayuda: L("Invertir los colores"), accion: accion) {
            IconoInvertir().stroke(style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                .frame(width: 16, height: 16)
        }
    }
}

/// `.preajustes button`: el degradado a 135° en 30 pt de alto, radio 6 y filete de medio punto; el elegido, con anillo.
/// El nombre va como ayuda.
private struct Preajuste: View {
    let a: RGBA
    let b: RGBA
    let nombre: String
    let elegido: Bool
    let accion: () -> Void

    var body: some View {
        Button(action: accion) {
            DegradadoCSS(a: a, b: b, angulo: 135)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(PaletaEditor.fileteMiniatura.color, lineWidth: 0.5))
                .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .frame(height: 30)
        .overlay { if elegido { AnilloElegido(radio: 9, afuera: 4) } }
        .help(nombre)
        .accessibilityLabel(nombre)
        .accessibilityAddTraits(elegido ? .isSelected : [])
    }
}

/// Un degradado lineal con el ángulo de CSS (0 hacia arriba, en sentido horario), como lo dibuja el `Motor`: sus extremos
/// pasan por las esquinas.
private struct DegradadoCSS: View {
    let a: RGBA
    let b: RGBA
    let angulo: Double

    var body: some View {
        GeometryReader { g in
            let w = max(g.size.width, 1), h = max(g.size.height, 1)
            let r = angulo * .pi / 180, dx = sin(r), dy = -cos(r)
            let medio = (abs(w * dx) + abs(h * dy)) / 2
            LinearGradient(colors: [a.color, b.color],
                           startPoint: UnitPoint(x: 0.5 - dx * medio / w, y: 0.5 - dy * medio / h),
                           endPoint: UnitPoint(x: 0.5 + dx * medio / w, y: 0.5 + dy * medio / h))
        }
    }
}

/// Las dos flechas opuestas de "Invertir los colores" (caja de 16), al tamaño de su marco.
private struct IconoInvertir: Shape {
    func path(in r: CGRect) -> Path {
        let k = min(r.width, r.height) / 16
        func q(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * k, y: r.minY + y * k) }
        var p = Path()
        p.move(to: q(3, 5.5)); p.addLine(to: q(12.5, 5.5))
        p.move(to: q(10, 3)); p.addLine(to: q(12.5, 5.5)); p.addLine(to: q(10, 8))
        p.move(to: q(13, 10.5)); p.addLine(to: q(3.5, 10.5))
        p.move(to: q(6, 8)); p.addLine(to: q(3.5, 10.5)); p.addLine(to: q(6, 13))
        return p
    }
}
