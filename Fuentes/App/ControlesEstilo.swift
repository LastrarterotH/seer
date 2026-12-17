import SwiftUI
import AppKit

// Las piezas del panel de estilos, medidas sobre la maqueta (`docs/estilos/maquetas/estilos.html`): el deslizador (`.desl`),
// la caja compacta de un ajuste (`.caja.ch`), el ajuste en columna del pie de Fondo (`.ctl.aj`), el ajuste en fila
// (`.ctl.fila`), el interruptor con su nota (`.tog`), el título de sección (`.p-et`), el separador (`.p-sep`), la grilla
// de dos columnas (`.p-fijo`), la de columnas iguales de muestras, preajustes y recientes, y el anillo de lo elegido.
// También el arrastre que siempre termina (`arrastreCompleto`), que comparten el deslizador y el selector de color.

extension View {
    /// Un arrastre que siempre termina, una sola vez (decisión 15). `empezar` va con el primer punto, `mover` con cada
    /// punto (también el primero) y `terminar` al soltar o cuando el arrastre se corta sin soltar: SwiftUI cancela el gesto,
    /// o la vista se va con el botón apretado (el globo de color se cierra con Esc o ⌘Tab, cambias de pestaña). Cortado,
    /// `terminar` recibe el último punto, así que lo arrastrado se conserva. Así un gesto de estilo nunca queda abierto y
    /// el arrastre siguiente empieza de cero. Es el único lugar con esta lógica: lo usan el deslizador, el cuadro de
    /// saturación y brillo y la barra de tono, y con ellos todos los campos de color.
    func arrastreCompleto(empezar: @escaping (DragGesture.Value) -> Void = { _ in },
                          mover: @escaping (DragGesture.Value) -> Void,
                          terminar: @escaping (DragGesture.Value) -> Void) -> some View {
        modifier(ArrastreCompleto(empezar: empezar, mover: mover, terminar: terminar))
    }
}

private struct ArrastreCompleto: ViewModifier {
    let empezar: (DragGesture.Value) -> Void
    let mover: (DragGesture.Value) -> Void
    let terminar: (DragGesture.Value) -> Void
    /// El último punto del arrastre en curso; nil si no hay arrastre.
    @State private var ultimo: DragGesture.Value?
    /// Verdadero mientras SwiftUI lleva el gesto. Vuelve solo a falso al soltar y también cuando lo cancela, que no
    /// llama a `onEnded`.
    @GestureState private var enCurso = false

    func body(content: Content) -> some View {
        content
            .gesture(DragGesture(minimumDistance: 0)
                .updating($enCurso) { _, estado, _ in estado = true }
                .onChanged { v in
                    let primero = ultimo == nil
                    ultimo = v
                    if primero { empezar(v) }
                    mover(v)
                }
                .onEnded { v in
                    guard ultimo != nil else { return }
                    ultimo = nil
                    terminar(v)
                })
            .onChange(of: enCurso) { _, sigue in if !sigue { cortar() } }
            .onDisappear { cortar() }
    }

    /// Cierra con su último punto un arrastre que terminó sin `onEnded`. Después de un `onEnded` no queda nada que cerrar.
    private func cortar() {
        guard let v = ultimo else { return }
        ultimo = nil
        terminar(v)
    }
}

/// `.desl`: riel de 3 pt (la parte recorrida en tinta) y perilla blanca de 15 pt, en 18 pt de alto. Arrastrar (o hacer clic)
/// es un gesto: `empezar`, `mover` con el valor del punto (ya al paso) y `terminar` al soltar o si el arrastre se corta
/// (`arrastreCompleto`). Con `marcas`, cada una es una rayita de 1 pt que cruza el riel, y el arrastre tiene imán: cerca
/// de una marca, el valor es el de la marca, aunque no caiga en un paso.
struct Deslizador: View {
    let rango: RangoAjuste
    var marcas: [Double] = []
    /// La etiqueta de accesibilidad y el valor con su unidad que lee VoiceOver.
    let etiqueta: String
    let valorAccesible: String
    let valor: Double
    let empezar: () -> Void
    let mover: (Double) -> Void
    let terminar: () -> Void
    /// VoiceOver sube o baja un paso: un cambio suelto.
    let pasoAccesible: (Int) -> Void
    /// Al tomar la perilla, la distancia entre el puntero y su centro: así no salta (como un `input type=range`).
    @State private var agarre: CGFloat = 0

    var body: some View {
        let f = rango.fraccion(valor)
        let enMarca = marcas.contains { abs($0 - valor) < 1e-6 }
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(PaletaEditor.riel.color).frame(height: 3)
                Capsule().fill(PaletaEditor.texto.color).frame(width: max(w * f, 0), height: 3)
                ForEach(marcas, id: \.self) { m in
                    // En un píxel entero, bajo el centro de la perilla cuando está en la marca.
                    Rectangle().fill(PaletaEditor.gris.color).frame(width: 1, height: 9)
                        .offset(x: (7.5 + rango.fraccion(m) * max(w - 15, 0)).rounded(.down))
                }
                Circle().fill(PaletaEditor.perilla.color)
                    .overlay(Circle().stroke(PaletaEditor.filetePerilla.color, lineWidth: 0.5))
                    .frame(width: 15, height: 15)
                    .shadow(color: PaletaEditor.sombraPerillaDeslizador.color, radius: 1.5, y: 1)
                    // Sobre una marca, un punto de tinta en el centro: la perilla tapa la rayita y esto dice que está en ella.
                    .overlay { if enMarca { Circle().fill(PaletaEditor.texto.color).frame(width: 5, height: 5) } }
                    .offset(x: f * max(w - 15, 0))
            }
            .frame(width: w, height: 18)
            .contentShape(Rectangle())
            .arrastreCompleto(empezar: { v in
                let centro = 7.5 + f * max(w - 15, 0)
                agarre = abs(v.startLocation.x - centro) <= 7.5 ? centro - v.startLocation.x : 0
                empezar()
            }, mover: { v in
                let fraccion = min(max((v.location.x + agarre - 7.5) / max(w - 15, 1), 0), 1)
                let crudo = rango.minimo + Double(fraccion) * (rango.maximo - rango.minimo)
                // El imán toma lo que quede a 3 pt o menos de una marca.
                let cerca = 3 * (rango.maximo - rango.minimo) / Double(max(w - 15, 1))
                let conMarca = conIman(crudo, marcas: marcas, rango: rango, cerca: cerca)
                mover(marcas.contains(conMarca) ? conMarca : rango.valor(enFraccion: Double(fraccion)))
            }, terminar: { _ in
                // El último `mover` ya dejó el valor: soltar y cortar cierran igual, con un paso de deshacer.
                terminar()
            })
        }
        .frame(height: 18)
        .accessibilityElement()
        .accessibilityLabel(etiqueta)
        .accessibilityValue(valorAccesible)
        .accessibilityAdjustableAction { d in
            switch d {
            case .increment: pasoAccesible(1)
            case .decrement: pasoAccesible(-1)
            @unknown default: break
            }
        }
    }
}

/// La caja de un ajuste (`.caja.ch`): número, unidad y flechas. Una ráfaga de flechas dentro del campo es un solo gesto y
/// rearma la vista previa en vivo cada 0,12 s; un clic en una flecha es un cambio suelto; lo tipeado se aplica al confirmar.
struct CajaAjuste: View {
    let modelo: ModeloEditor
    let ajuste: AjusteEstilo
    var activa = true
    var dibujada = false

    private func aplicar(_ v: Double, _ enRafaga: Bool) {
        modelo.cambiarEstiloDeCampo(enRafaga: enRafaga) { ajuste.fijar(v, en: &$0) }
    }

    var body: some View {
        let valor = ajuste.valor(en: modelo.proyecto.estilo)
        let marcas = modelo.marcas(de: ajuste)
        CajaCampo(etiqueta: ajuste.etiquetaAccesible, texto: ajuste.texto(valor), ancho: 30, unidad: ajuste.rango.unidad, activa: activa,
                  dibujada: dibujada, compacta: true,
                  confirmar: { s in
                      // Lo escrito con el mismo texto que la marca es la marca; el mismo texto que ya había no cambia nada.
                      if let leido = ajuste.leer(s), ajuste.texto(leido) != ajuste.texto(valor) {
                          aplicar(conIman(leido, marcas: marcas, rango: ajuste.rango), modelo.gestoDeCampoAbierto)
                      }
                      modelo.cerrarCampo(cancelando: false)
                  },
                  paso: { flecha, mayusculas, s, enRafaga in
                      let v = conIman(ajuste.paso(desde: ajuste.leer(s) ?? valor, flecha: flecha, mayusculas: mayusculas),
                                      marcas: marcas, rango: ajuste.rango)
                      aplicar(v, enRafaga)
                      return ajuste.texto(v)
                  },
                  cancelar: { modelo.cerrarCampo(cancelando: true) })
    }
}

/// El deslizador de un ajuste conectado a los gestos de estilo del modelo (decisión 15).
struct DeslizadorAjuste: View {
    let modelo: ModeloEditor
    let ajuste: AjusteEstilo

    var body: some View {
        let valor = ajuste.valor(en: modelo.proyecto.estilo)
        let real = ajuste == .margen ? modelo.marcaTamanoReal : nil
        Deslizador(rango: ajuste.rango, marcas: modelo.marcas(de: ajuste), etiqueta: ajuste.etiquetaAccesible,
                   valorAccesible: "\(ajuste.texto(valor)) \(ajuste.rango.unidad)",
                   valor: valor,
                   empezar: { modelo.empezarGestoEstilo() },
                   mover: { v in modelo.enGestoEstilo { ajuste.fijar(v, en: &$0) } },
                   terminar: { modelo.terminarGestoEstilo() },
                   pasoAccesible: { d in
                       let v = ajuste.paso(desde: valor, flecha: d, mayusculas: false)
                       modelo.cambiarEstilo { ajuste.fijar(v, en: &$0) }
                   })
            .help(real.map { ayudaTamanoReal($0) } ?? "")
    }
}

/// `.ctl.aj`: etiqueta de 12 pt y caja arriba (24 pt), deslizador abajo (18 pt), 1 pt entre ambos. Apagado: etiqueta y
/// caja al 40 % y, en lugar del deslizador, la nota de 11 pt en gris.
struct AjusteEnColumna: View {
    let modelo: ModeloEditor
    let ajuste: AjusteEstilo
    var nota: String? = nil
    var dibujada = false

    var body: some View {
        let apagado = nota != nil
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 0) {
                Text(ajuste.etiqueta).font(.system(size: 12)).lineLimit(1).fixedSize()
                    .opacity(apagado ? 0.4 : 1)
                Spacer(minLength: 6)
                CajaAjuste(modelo: modelo, ajuste: ajuste, activa: !apagado, dibujada: dibujada)
            }
            .frame(height: 24)
            if let nota {
                Text(nota).font(.system(size: 11)).foregroundStyle(PaletaEditor.gris.color).lineLimit(1).minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading).frame(height: 18)
            } else {
                DeslizadorAjuste(modelo: modelo, ajuste: ajuste)
            }
        }
    }
}

/// `.ctl.fila`: etiqueta de 12,5 pt en 76 pt, el deslizador y la caja, con 10 pt entre ellos y 32 pt de alto.
struct AjusteEnFila: View {
    let modelo: ModeloEditor
    let ajuste: AjusteEstilo
    var dibujada = false

    var body: some View {
        HStack(spacing: 10) {
            Text(ajuste.etiqueta).font(.system(size: 12.5)).lineLimit(1).frame(width: 76, alignment: .leading)
            DeslizadorAjuste(modelo: modelo, ajuste: ajuste)
            CajaAjuste(modelo: modelo, ajuste: ajuste, dibujada: dibujada)
        }
        .frame(minHeight: 32)
    }
}

/// `.tog`: el título (12,5 pt) con su nota gris debajo, y el interruptor a la derecha; 8 pt arriba y abajo. El texto se
/// lleva todo el ancho menos el interruptor y 14 pt (un `Spacer` en medio sumaría otros 14 y la nota cortaría antes).
/// Sin nota va solo el título; con `icono` (`.tog.ojo`), 6 pt entre el ícono y el título.
struct InterruptorConNota: View {
    let titulo: String
    var nota: String? = nil
    var icono: AnyView? = nil
    /// Lo que lee VoiceOver si no es el título (la música dice cuánto va preparando).
    var etiquetaAccesible: String? = nil
    /// La nota es un aviso (una falla): lleva la alerta de la app antes del texto, del mismo tamaño y color.
    var notaEsAviso = false
    /// Inactivo: el título y el interruptor al 40 % y sin responder; la nota queda en su gris para poder leerla.
    var inactivo = false
    let encendido: Bool
    let alternar: () -> Void

    init(titulo: String, nota: String? = nil, icono: AnyView? = nil, etiquetaAccesible: String? = nil, notaEsAviso: Bool = false,
         inactivo: Bool = false, encendido: Bool, alternar: @escaping () -> Void) {
        self.notaEsAviso = notaEsAviso
        self.inactivo = inactivo
        self.titulo = titulo
        self.nota = nota
        self.icono = icono
        self.etiquetaAccesible = etiquetaAccesible
        self.encendido = encendido
        self.alternar = alternar
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if let icono { icono }
                    Text(titulo).font(.system(size: 12.5, weight: .medium))
                }
                .lineaCSS(12.5)
                .opacity(inactivo ? 0.4 : 1)
                if let nota {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        if notaEsAviso { Icono(glifo: .alerta, tamano: 11.5, trazo: 1.4).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 } }
                        Text(nota).lineSpacing(11.5 * 0.35 - 2).fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.system(size: 11.5)).foregroundStyle(PaletaEditor.gris.color)
                    .frame(minHeight: 11.5 * 1.35, alignment: .topLeading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: alternar) { Interruptor(encendido: encendido, delEditor: true) }
                .buttonStyle(.plain)
                .padding(.top, 1)
                .opacity(inactivo ? 0.4 : 1)
                .disabled(inactivo)
                .accessibilityLabel(etiquetaAccesible ?? titulo)
                .accessibilityValue(TextoAjustes.interruptor(encendido))
                .accessibilityAddTraits(.isToggle)
        }
        .padding(.vertical, 8)
    }
}

/// `.p-ayuda`: texto de ayuda de 11,5 pt en gris, con `line-height: 1.4`.
struct AyudaEstilo: View {
    let texto: String
    var body: some View {
        Text(texto).font(.system(size: 11.5)).foregroundStyle(PaletaEditor.gris.color)
            .lineSpacing(11.5 * 1.4 - Diseno.altoLinea(11.5))
            .padding(.vertical, (11.5 * 1.4 - Diseno.altoLinea(11.5)) / 2)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// `.p-et`: título de sección de 12 pt seminegrita, 16 pt arriba y 8 abajo; el primero de una hoja, 2 arriba
/// (`.p-desliza>.p-et:first-child`).
struct TituloSeccionEstilo: View {
    let texto: String
    var arriba: CGFloat = 16
    var body: some View {
        Text(texto).font(.system(size: 12, weight: .semibold)).lineaCSS(12)
            .padding(.top, arriba).padding(.bottom, 8)
            .accessibilityAddTraits(.isHeader)
    }
}

/// `.p-sep`: filete de 1 pt con 14 arriba y 6 abajo.
struct SeparadorEstilo: View {
    var body: some View {
        Rectangle().fill(PaletaEditor.linea.color).frame(height: 1)
            .padding(.top, 14).padding(.bottom, 6)
    }
}

/// La grilla `1fr 1fr` de `.p-fijo`: dos columnas iguales salvo que el contenido mínimo de una no quepa en la mitad (como
/// en CSS, donde "Desenfoque" con su caja deja 140 y 131 pt). Los hijos van por filas, de izquierda a derecha.
struct DosColumnas: Layout {
    var separacionH: CGFloat = 16
    var separacionV: CGFloat = 6

    private func anchos(_ total: CGFloat, _ hijos: Subviews) -> (CGFloat, CGFloat) {
        func minimo(_ c: Int) -> CGFloat {
            stride(from: c, to: hijos.count, by: 2).map { hijos[$0].sizeThatFits(.unspecified).width }.max() ?? 0
        }
        let libre = max(total - separacionH, 0), mitad = libre / 2
        let m0 = minimo(0), m1 = minimo(1)
        if m0 > mitad { return (m0, max(libre - m0, 0)) }
        if m1 > mitad { return (max(libre - m1, 0), m1) }
        return (mitad, mitad)
    }

    private func altos(_ a: (CGFloat, CGFloat), _ hijos: Subviews) -> [CGFloat] {
        stride(from: 0, to: hijos.count, by: 2).map { i in
            let izq = hijos[i].sizeThatFits(ProposedViewSize(width: a.0, height: nil)).height
            let der = i + 1 < hijos.count ? hijos[i + 1].sizeThatFits(ProposedViewSize(width: a.1, height: nil)).height : 0
            return max(izq, der)
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let total = proposal.width ?? (subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0) * 2 + separacionH
        let filas = altos(anchos(total, subviews), subviews)
        return CGSize(width: total, height: filas.reduce(0, +) + separacionV * CGFloat(max(filas.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let a = anchos(bounds.width, subviews)
        var y = bounds.minY
        for (fila, alto) in altos(a, subviews).enumerated() {
            for c in 0..<2 where fila * 2 + c < subviews.count {
                let x = c == 0 ? bounds.minX : bounds.minX + a.0 + separacionH
                subviews[fila * 2 + c].place(at: CGPoint(x: x, y: y), anchor: .topLeading,
                                             proposal: ProposedViewSize(width: c == 0 ? a.0 : a.1, height: alto))
            }
            y += alto + separacionV
        }
    }
}

/// `grid-template-columns: repeat(n, 1fr)` con su `gap`: cada hijo recibe el ancho de su columna y la fila mide lo que el
/// más alto de ella (las muestras, los tonos, los preajustes y las últimas usadas). Una `Layout` y no `LazyVGrid`, para que
/// `ImageRenderer` la dibuje.
struct GrillaColumnas: Layout {
    let columnas: Int
    let separacionH: CGFloat
    let separacionV: CGFloat

    private func anchoColumna(_ total: CGFloat) -> CGFloat {
        max((total - separacionH * CGFloat(columnas - 1)) / CGFloat(columnas), 0)
    }

    private func altos(_ ancho: CGFloat, _ hijos: Subviews) -> [CGFloat] {
        stride(from: 0, to: hijos.count, by: columnas).map { i in
            hijos[i..<min(i + columnas, hijos.count)]
                .map { $0.sizeThatFits(ProposedViewSize(width: ancho, height: nil)).height }.max() ?? 0
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        // Sin ancho propuesto, el que piden los hijos.
        let total = proposal.width ?? (subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0) * CGFloat(columnas)
            + separacionH * CGFloat(columnas - 1)
        let filas = altos(anchoColumna(total), subviews)
        return CGSize(width: total, height: filas.reduce(0, +) + separacionV * CGFloat(max(filas.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let ancho = anchoColumna(bounds.width)
        var y = bounds.minY
        for (fila, alto) in altos(ancho, subviews).enumerated() {
            for c in 0..<columnas where fila * columnas + c < subviews.count {
                subviews[fila * columnas + c].place(at: CGPoint(x: bounds.minX + CGFloat(c) * (ancho + separacionH), y: y),
                                                    anchor: .topLeading, proposal: ProposedViewSize(width: ancho, height: alto))
            }
            y += alto + separacionV
        }
    }
}

/// El anillo de lo elegido (`.on:after` de la maqueta: `inset` negativo y `box-shadow` de 2 pt en tinta): su línea media
/// queda a `afuera` del borde, con `radio`.
struct AnilloElegido: View {
    let radio: CGFloat
    let afuera: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: radio).stroke(PaletaEditor.texto.color, lineWidth: 2).padding(-afuera)
            .allowsHitTesting(false)
    }
}
