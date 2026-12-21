import SwiftUI
import AppKit

/// La pestaña Estilos del panel (`.p-hoja[data-p=estilos]` de la maqueta): la ayuda, la lista de tarjetas y, al pie, guardar
/// el aspecto actual. Aplicar es un `cambiarEstilo` del modelo (un paso de ⌘Z); guardar, renombrar, marcar y borrar son de la
/// biblioteca, se escriben al momento y no son pasos de ⌘Z (decisión 17). Si la escritura falla, el aviso lo dice.
struct PestanaEstilos: View {
    let modelo: ModeloEditor
    let estilos: EstilosGuardados
    var dibujada = false
    @Environment(\.accessibilityReduceMotion) private var sinMovimiento
    @State private var renombrando: String?
    @State private var guardando: Bool
    @State private var porBorrar: EstiloGuardado?
    @State private var porActualizar: EstiloGuardado?
    /// La tarjeta sobre la que se va a soltar otra (borde de acento); las muestras la fijan con `destino`.
    @State private var destino: String?

    init(modelo: ModeloEditor, estilos: EstilosGuardados, dibujada: Bool = false, guardando: Bool = false, destino: String? = nil) {
        self.modelo = modelo
        self.estilos = estilos
        self.dibujada = dibujada
        _guardando = State(initialValue: guardando)
        _destino = State(initialValue: destino)
    }

    var body: some View {
        let actual = modelo.proyecto.estilo
        let enUso = estilos.enUso(actual)
        VStack(alignment: .leading, spacing: 0) {
            AyudaEstilo(texto: L("Aplicar un estilo cambia solo el aspecto: fondo, cursor y cámara. No toca los cortes, el zoom ni el audio."))
            VStack(spacing: 8) {
                ForEach(Array(estilos.estilos.enumerated()), id: \.element.id) { i, g in
                    TarjetaEstilo(modelo: modelo, g: g, enUso: enUso.contains(g.id), paraNuevas: g.id == estilos.paraNuevas,
                                  renombrando: renombrando == g.id, dibujada: dibujada, destino: destino == g.id,
                                  puedeSubir: i > 0, puedeBajar: i < estilos.estilos.count - 1,
                                  aplicar: { modelo.aplicarEstilo(g) },
                                  renombrar: { renombrando = g.id },
                                  terminarRenombrar: { nombre in
                                      renombrando = nil
                                      guard nombre.trimmingCharacters(in: .whitespacesAndNewlines) != g.nombre else { return }
                                      guardarCambio(nil) { try estilos.renombrar(g.id, a: nombre) }
                                  },
                                  cancelarRenombrar: { renombrando = nil },
                                  usarEnNuevas: {
                                      guardarCambio(.estiloParaNuevas(g.nombre)) { try estilos.usarEnNuevas(g.id) }
                                  },
                                  actualizar: { porActualizar = g },
                                  mover: { delta in mover(g.id, a: i + delta) },
                                  borrar: { porBorrar = g })
                    .modifier(DestinoDeSoltar(activo: !dibujada, id: g.id, indice: i, estilos: estilos, destino: $destino, mover: { mover($0, a: $1) }))
                }
            }
            .padding(.top, 12)
            if guardando {
                FormularioGuardar(dibujada: dibujada, cancelar: { guardando = false }, guardar: { nombre in
                    guardando = false
                    do {
                        modelo.avisar(.estiloGuardado(try estilos.guardar(actual, nombre: nombre).nombre))
                    } catch {
                        modelo.avisar(.estilosNoGuardados)
                    }
                })
                .padding(.top, 12)
            } else {
                BotonGuardarAspecto { guardando = true }
                    .padding(.top, 12)
                if enUso.isEmpty {
                    AyudaEstilo(texto: L("El aspecto actual todavía no está guardado en ningún estilo."))
                        .padding(.top, 8)
                }
            }
        }
        // La pestaña se crea de nuevo en cada entrada: las miniaturas que fallaron se vuelven a intentar una vez por entrada.
        .onAppear { if !dibujada { MiniaturasEstilos.compartidas.reintentarFallidas() } }
        .confirmationDialog(porBorrar.map { L("¿Borrar el estilo \"\($0.nombre)\"?") } ?? "", isPresented: Binding(
            get: { porBorrar != nil }, set: { if !$0 { porBorrar = nil } }), titleVisibility: .visible, presenting: porBorrar) { g in
            Button(L("Borrar"), role: .destructive) {
                guardarCambio(.estiloBorrado(g.nombre)) { try estilos.borrar(g.id) }
            }
            Button(L("Cancelar"), role: .cancel) {}
        } message: { _ in
            Text(L("No se puede deshacer."))
        }
        .confirmationDialog(porActualizar.map { confirmacionActualizar(nombre: $0.nombre, esDeLasNuevas: $0.id == estilos.paraNuevas).titulo } ?? "",
                            isPresented: Binding(get: { porActualizar != nil }, set: { if !$0 { porActualizar = nil } }),
                            titleVisibility: .visible, presenting: porActualizar) { g in
            Button(confirmacionActualizar(nombre: g.nombre, esDeLasNuevas: g.id == estilos.paraNuevas).boton) {
                guardarCambio(.estiloActualizado(g.nombre)) { try estilos.actualizar(g.id, con: modelo.proyecto.estilo) }
            }
            Button(L("Cancelar"), role: .cancel) {}
        } message: { g in
            Text(confirmacionActualizar(nombre: g.nombre, esDeLasNuevas: g.id == estilos.paraNuevas).mensaje)
        }
    }

    /// Reordena (Subir, Bajar o soltar una tarjeta sobre otra); con "Reducir movimiento" el cambio va sin animación.
    private func mover(_ id: String, a indice: Int) {
        withAnimation(sinMovimiento ? nil : .easeOut(duration: 0.15)) {
            guardarCambio(nil) { try estilos.mover(id, a: indice) }
        }
    }

    /// Una acción de la biblioteca: si lanza (el cambio queda en memoria), avisa que no se pudo guardar; si no, da `aviso`
    /// (renombrar no da ninguno: el nombre nuevo ya se ve en la tarjeta).
    private func guardarCambio(_ aviso: AvisoEditor?, _ accion: () throws -> Void) {
        do {
            try accion()
            if let aviso { modelo.avisar(aviso) }
        } catch {
            modelo.avisar(.estilosNoGuardados)
        }
    }
}

/// `.esti`: la miniatura de 92 × 58, el nombre, el resumen y las marcas, con el "…" arriba a la derecha. Doble clic la aplica.
private struct TarjetaEstilo: View {
    let modelo: ModeloEditor
    let g: EstiloGuardado
    let enUso: Bool
    let paraNuevas: Bool
    let renombrando: Bool
    let dibujada: Bool
    let destino: Bool
    let puedeSubir: Bool
    let puedeBajar: Bool
    let aplicar: () -> Void
    let renombrar: () -> Void
    let terminarRenombrar: (String) -> Void
    let cancelarRenombrar: () -> Void
    let usarEnNuevas: () -> Void
    let actualizar: () -> Void
    /// Sube (-1) o baja (+1) un lugar.
    let mover: (Int) -> Void
    let borrar: () -> Void
    @State private var encima = false

    var body: some View {
        let forma = RoundedRectangle(cornerRadius: 11)
        HStack(spacing: 11) {
            miniatura
            VStack(alignment: .leading, spacing: 2) {
                if renombrando {
                    // El mismo hueco que deja el nombre, para que el "…" no quede encima del campo.
                    CajaTexto(valor: g.nombre, etiqueta: L("Nuevo nombre"), dibujada: dibujada, confirmar: terminarRenombrar,
                              cancelar: cancelarRenombrar, enter: nil)
                        .padding(.trailing, 26)
                } else {
                    Text(g.nombre).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.tail)
                        .padding(.trailing, 26)
                }
                Text(resumenEstilo(g.estilo)).font(.system(size: 11)).foregroundStyle(PaletaEditor.gris.color)
                    .lineSpacing(11 * 1.35 - Diseno.altoLinea(11))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                marcas.padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(8)
        .background(forma.fill(encima && !renombrando ? PaletaEditor.suave.color : .clear))
        // El doble clic es de la tarjeta entera (hover, miniatura, textos y vacío); va antes del "…" para que su menú no lo
        // dispare, y los botones y el campo de renombrar se quedan con los suyos.
        .contentShape(forma)
        .onTapGesture(count: 2, perform: aplicar)
        // El borde de destino (acento) gana sobre el de "En uso".
        .overlay(Filete(forma: forma, color: destino ? PaletaEditor.acento.color : enUso ? PaletaEditor.texto.color : PaletaEditor.linea.color,
                        grueso: destino || enUso))
        .overlay(alignment: .topTrailing) { mas.padding(6) }
        .modifier(Arrastrable(id: g.id, activo: !renombrando && !dibujada))
        .onHover { encima = $0 }
        .accessibilityElement(children: renombrando ? .contain : .ignore)
        .accessibilityLabel(g.nombre)
        .accessibilityValue(accesible)
        .accessibilityAddTraits(enUso ? .isSelected : [])
        .accessibilityAction(named: "Aplicar", aplicar)
        .accessibilityAction(named: "Renombrar", renombrar)
        .accessibilityAction(named: "Actualizar con el aspecto actual") { if !enUso { actualizar() } }
        .accessibilityAction(named: "Usar en las grabaciones nuevas") { if !paraNuevas { usarEnNuevas() } }
        .accessibilityActions {
            if puedeSubir { Button(L("Subir")) { mover(-1) } }
            if puedeBajar { Button(L("Bajar")) { mover(1) } }
        }
        .accessibilityAction(named: "Borrar") { if !paraNuevas { borrar() } }
    }

    private var accesible: String {
        [resumenEstilo(g.estilo), enUso ? L("En uso") : nil, paraNuevas ? L("Grabaciones nuevas") : nil]
            .compactMap { $0 }.joined(separator: ". ")
    }

    @ViewBuilder private var miniatura: some View {
        let forma = RoundedRectangle(cornerRadius: 6)
        let carpeta = modelo.carpeta
        let imagen = dibujada
            ? MiniaturasEstilos.compartidas.imagenAhora(g.estilo, carpeta: carpeta)
            : MiniaturasEstilos.compartidas.imagen(g.estilo, carpeta: carpeta)
        ZStack {
            if let imagen {
                Image(decorative: imagen, scale: 2).resizable().aspectRatio(contentMode: .fill)
            } else {
                PaletaEditor.suave.color
            }
        }
        .frame(width: 92, height: 58)
        .clipShape(forma)
        .overlay(forma.strokeBorder(PaletaEditor.fileteEstilo.color, lineWidth: 0.5))
    }

    /// `.marcas`: "En uso" o el botón Aplicar, y la insignia "Grabaciones nuevas"; si no caben juntos, bajan.
    private var marcas: some View {
        let primera = Group {
            if enUso { Insignia(texto: L("En uso"), uso: true) } else { BotonChico(titulo: L("Aplicar"), accion: aplicar) }
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 5) {
                primera
                if paraNuevas { Insignia(texto: L("Grabaciones nuevas"), uso: false) }
            }
            VStack(alignment: .leading, spacing: 5) {
                primera
                if paraNuevas { Insignia(texto: L("Grabaciones nuevas"), uso: false) }
            }
        }
    }

    /// Los tres puntos del "…" como imagen de 24 × 24 pt (círculos de 2,6 pt, 1,3 pt entre sí), nítida a 1x y 2x.
    /// La usan el menú y la versión dibujada.
    private static let imagenPuntos: NSImage = {
        let imagen = NSImage(size: NSSize(width: 24, height: 24), flipped: false) { rect in
            PaletaEditor.gris.ns.setFill()
            let d = 2.6, hueco = 1.3
            let x0 = rect.midX - (3 * d + 2 * hueco) / 2
            for i in 0..<3 {
                NSBezierPath(ovalIn: NSRect(x: x0 + Double(i) * (d + hueco), y: rect.midY - d / 2, width: d, height: d)).fill()
            }
            return true
        }
        imagen.isTemplate = false
        return imagen
    }()

    /// `.mas`: el botón de 24 × 24 con los tres puntos y el menú nativo (decisión 20).
    @ViewBuilder private var mas: some View {
        if dibujada {
            Image(nsImage: Self.imagenPuntos).frame(width: 24, height: 24)
        } else {
            Menu {
                Button(L("Renombrar"), action: renombrar)
                Button(L("Actualizar con el aspecto actual"), action: actualizar).disabled(enUso)
                Button(L("Usar en las grabaciones nuevas"), action: usarEnNuevas).disabled(paraNuevas)
                Divider()
                Button(L("Borrar"), role: .destructive, action: borrar).disabled(paraNuevas)
            } label: {
                // La etiqueta de un `Menu` en macOS solo pinta texto o imágenes: los tres puntos van como imagen.
                Image(nsImage: Self.imagenPuntos)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(L("Más acciones"))
            .accessibilityLabel(L("Más acciones"))
        }
    }
}

/// Recibe el id de otra tarjeta soltada encima: A sobre B deja A en el lugar de B; lo que no es un id de la lista se ignora.
/// Marca la tarjeta como destino mientras se arrastra encima. Sin efecto en las muestras (ver `Arrastrable`).
private struct DestinoDeSoltar: ViewModifier {
    let activo: Bool
    let id: String
    let indice: Int
    let estilos: EstilosGuardados
    @Binding var destino: String?
    let mover: (String, Int) -> Void

    @ViewBuilder func body(content: Content) -> some View {
        if activo {
            content.dropDestination(for: String.self) { ids, _ in
                guard let origen = ids.first, origen != id, estilos.estilos.contains(where: { $0.id == origen }) else { return false }
                mover(origen, indice)
                return true
            } isTargeted: { sobre in
                if sobre { destino = id } else if destino == id { destino = nil }
            }
        } else {
            content
        }
    }
}

/// Hace arrastrable la tarjeta (su id) salvo mientras se renombra, para no interferir con el campo, y en las muestras (`ImageRenderer` pinta un cartel de prohibido en lugar de lo arrastrable).
private struct Arrastrable: ViewModifier {
    let id: String
    let activo: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if activo { content.draggable(id) } else { content }
    }
}

/// `.insignia`: 18 pt de alto, radio 5, letra de 10,5 seminegrita. "En uso" va en tinta; la otra, en `suave` con su filete.
private struct Insignia: View {
    let texto: String
    let uso: Bool

    var body: some View {
        Text(texto).font(.system(size: 10.5, weight: .semibold)).lineLimit(1).fixedSize()
            .foregroundStyle(uso ? PaletaEditor.ventana.color : PaletaEditor.gris.color)
            .padding(.horizontal, 7)
            .frame(height: 18)
            .background(RoundedRectangle(cornerRadius: 5).fill(uso ? PaletaEditor.texto.color : PaletaEditor.suave.color))
            .overlay { if !uso { RoundedRectangle(cornerRadius: 5).strokeBorder(PaletaEditor.linea.color, lineWidth: 1) } }
            .help(uso ? "" : L("Las grabaciones nuevas empiezan con este estilo"))
            .accessibilityLabel(texto)
    }
}

/// `.btn.chico`: 24 pt de alto, 9 a los lados, radio 6, letra de 12 pt. Con `principal` va en tinta y seminegrita.
private struct BotonChico: View {
    let titulo: String
    var principal = false
    let accion: () -> Void
    @State private var encima = false

    var body: some View {
        Button(action: accion) {
            Text(titulo).font(.system(size: 12, weight: principal ? .semibold : .medium)).lineLimit(1)
                .foregroundStyle(principal ? PaletaEditor.ventana.color : PaletaEditor.texto.color)
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(RoundedRectangle(cornerRadius: 6)
                    .fill(principal ? PaletaEditor.texto.color.opacity(encima ? 0.88 : 1) : encima ? PaletaEditor.hover.color : .clear))
                .overlay { if !principal { RoundedRectangle(cornerRadius: 6).strokeBorder(PaletaEditor.linea.color, lineWidth: 1) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { encima = $0 }
        .accessibilityLabel(titulo)
    }
}

/// `.btn.ancho`: "Guardar el aspecto actual como estilo…" de 30 pt de alto con su "+" de 14.
private struct BotonGuardarAspecto: View {
    let accion: () -> Void
    @State private var encima = false

    var body: some View {
        Button(action: accion) {
            HStack(spacing: 6) {
                Mas().stroke(PaletaEditor.texto.color, style: StrokeStyle(lineWidth: 1.6, lineCap: .round)).frame(width: 14, height: 14)
                Text(L("Guardar el aspecto actual como estilo…")).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                    .foregroundStyle(PaletaEditor.texto.color)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 7).fill(encima ? PaletaEditor.hover.color : .clear))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(PaletaEditor.linea.color, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { encima = $0 }
        .accessibilityLabel(L("Guardar el aspecto actual como estilo"))
    }

    private struct Mas: Shape {
        func path(in r: CGRect) -> Path {
            var p = Path()
            let k = r.width / 16
            p.move(to: CGPoint(x: r.minX + 8 * k, y: r.minY + 3.5 * k)); p.addLine(to: CGPoint(x: r.minX + 8 * k, y: r.minY + 12.5 * k))
            p.move(to: CGPoint(x: r.minX + 3.5 * k, y: r.minY + 8 * k)); p.addLine(to: CGPoint(x: r.minX + 12.5 * k, y: r.minY + 8 * k))
            return p
        }
    }
}

/// `.guardar`: el campo con "Mi estilo" seleccionado, la ayuda, Cancelar y Guardar, sobre `suave` con radio 10 y 10 pt de
/// relleno. ↩ guarda y Esc cancela.
private struct FormularioGuardar: View {
    let dibujada: Bool
    let cancelar: () -> Void
    let guardar: (String) -> Void
    /// Lo último que confirmó el campo: el botón Guardar lo lee, porque un clic fuera del campo lo confirma antes.
    @State private var nombre = L("Mi estilo")

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CajaTexto(valor: L("Mi estilo"), etiqueta: L("Nombre del estilo"), dibujada: dibujada,
                      confirmar: { nombre = $0 }, cancelar: cancelar, enter: guardar)
            Text(L("Guarda el fondo, el cursor y la cámara que ves ahora en la vista previa."))
                .font(.system(size: 11.5)).foregroundStyle(PaletaEditor.gris.color)
                .lineSpacing(11.5 * 1.35 - Diseno.altoLinea(11.5))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Spacer(minLength: 0)
                BotonChico(titulo: L("Cancelar"), accion: cancelar)
                BotonChico(titulo: L("Guardar"), principal: true) { guardar(nombre) }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(PaletaEditor.suave.color))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Guardar el aspecto actual como estilo"))
    }
}

/// `.campo-txt`: 28 pt de alto, radio 7, filete de 1 pt (1,5 de acento con el foco), letra de 12,5 pt y 9 pt de relleno.
/// Toma el foco al aparecer con todo el texto seleccionado; ↩ o salir del campo confirma, Esc cancela.
private struct CajaTexto: View {
    let valor: String
    let etiqueta: String
    let dibujada: Bool
    let confirmar: (String) -> Void
    let cancelar: () -> Void
    let enter: ((String) -> Void)?
    @State private var enfocado = false

    var body: some View {
        Group {
            if dibujada {
                Text(valor).font(.system(size: 12.5)).frame(maxWidth: .infinity, alignment: .leading)
            } else {
                CampoTexto(texto: valor, ancho: 100, etiqueta: etiqueta, activo: true, enfocado: $enfocado, confirmar: confirmar,
                           paso: { _, _, texto, _ in texto }, cancelar: cancelar, alineacion: .left,
                           fuente: .systemFont(ofSize: 12.5), anchoFlexible: true, seleccionarAlAparecer: true,
                           enter: enter)
            }
        }
        .padding(.horizontal, 9)
        .frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 7).fill(PaletaEditor.ventana.color))
        .overlay(Filete(forma: RoundedRectangle(cornerRadius: 7),
                        color: enfocado ? PaletaEditor.acento.color : PaletaEditor.linea.color, grueso: enfocado))
    }
}
