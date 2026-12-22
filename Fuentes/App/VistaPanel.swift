import SwiftUI
import AppKit
import AVFoundation

/// Alto máximo del panel según la pantalla del ícono; lo fija `VentanaPanel` al abrir.
@MainActor @Observable
final class MedidasPanel {
    var altoMaximo: CGFloat
    /// Solo para las muestras: abre la lista de Audio de apps al dibujar el panel.
    var audioAbiertoAlInicio = false
    /// Solo para las muestras: la pregunta de Descartar, abierta.
    var preguntaDescartar = false
    init(altoMaximo: CGFloat = 800) { self.altoMaximo = altoMaximo }
}

/// Contenido del panel (`#listo`, `#grabando` y sus tarjetas en la maqueta). Crece con el contenido y avisa su alto.
struct VistaPanel: View {
    let modelo: ModeloApp
    let medidas: MedidasPanel
    var alCambiarAlto: (CGFloat) -> Void = { _ in }

    var body: some View {
        Group {
            if modelo.grabando { PanelGrabando(modelo: modelo, preguntaDescartar: medidas.preguntaDescartar) } else { PanelListo(modelo: modelo, medidas: medidas) }
        }
        .frame(width: Diseno.ancho)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: Diseno.radio))
        .overlay(RoundedRectangle(cornerRadius: Diseno.radio).strokeBorder(Color.black.opacity(0.2), lineWidth: Diseno.filo))
        .foregroundStyle(Diseno.tinta)
        .environment(\.colorScheme, .light)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { alCambiarAlto($0) }
        .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
    }
}

// MARK: Piezas comunes

/// Compartidas con las tarjetas (VistaTarjeta.swift).
extension View {
    /// Alto de línea del CSS (`line-height`) para una sola línea: el texto queda centrado en la caja.
    func altoDeLinea(_ alto: CGFloat) -> some View { frame(height: alto) }

    /// `line-height: normal` del navegador para SF Pro en una sola línea (ver `Diseno.altoLinea`).
    func lineaCSS(_ tamano: CGFloat) -> some View { frame(height: Diseno.altoLinea(tamano)) }

    /// Filete de 1 pt arriba o abajo, como `border-top` / `border-bottom`: suma su grosor al alto, como en CSS.
    @ViewBuilder func filete(_ borde: VerticalAlignment, _ color: Color, si: Bool = true) -> some View {
        if si {
            padding(borde == .top ? .top : .bottom, 1)
                .overlay(alignment: borde == .top ? .top : .bottom) { Rectangle().fill(color).frame(height: 1) }
        } else {
            self
        }
    }
}

/// Rótulo chico gris sobre un valor (`.celda small`, `.rotulo`).
struct Rotulo: View {
    var texto: String
    var body: some View {
        Text(texto).font(Diseno.letra(11.5)).lineaCSS(11.5).foregroundStyle(Diseno.gris).padding(.bottom, 3)
    }
}

/// Valor grande de una celda (`.celda b`).
private struct Valor: View {
    var texto: String
    var apagado = false
    /// Las celdas del micrófono y la cámara achican el nombre hasta 0,85 antes de cortarlo.
    var reducible = false
    static let escalaMinima: CGFloat = 0.85

    private func linea(_ escala: CGFloat) -> some View {
        Text(texto)
            .font(Diseno.letra(15 * escala, apagado ? .medium : .semibold))
            .tracking(Diseno.espaciado(-0.01, 15 * escala))
            .foregroundStyle(apagado ? Diseno.gris : Diseno.tinta)
            .lineLimit(1)
            .lineaCSS(15)
    }

    var body: some View {
        if reducible {
            // `minimumScaleFactor` no reparte bien el ancho dentro del HStack del selector; ViewThatFits elige el primero que cabe entero.
            ViewThatFits(in: .horizontal) {
                linea(1)
                linea(Self.escalaMinima).fixedSize(horizontal: true, vertical: false)
                linea(Self.escalaMinima)
            }
        } else {
            linea(1)
        }
    }
}

/// Botón chico del panel: 12,5 pt con borde, para que se note que se puede presionar (antes era texto suelto y se
/// confundía con una etiqueta). `lleno`: negro, para la acción que confirma.
struct Enlace: View {
    var texto: String
    var lleno = false
    var accion: () -> Void
    @State private var encima = false
    var body: some View {
        Button(action: accion) {
            Text(texto).font(Diseno.letra(12.5, .medium)).lineaCSS(12.5).foregroundStyle(lleno ? Color.white : Diseno.tinta)
                .fixedSize()
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 6).fill(lleno ? Diseno.tinta : (encima ? Diseno.suave : Color.white)))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(lleno ? Color.clear : Diseno.campoBorde, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { encima = $0 }
    }
}

/// La fila Grabar / Parar entre líneas negras (`.grabar`).
private struct FilaGrabar: View {
    var parar: Bool
    var atajo: String
    var activo = true
    var accion: () -> Void

    var body: some View {
        Button(action: accion) {
            HStack(spacing: 14) {
                if parar {
                    RoundedRectangle(cornerRadius: 4).fill(Diseno.tinta).frame(width: 22, height: 22).padding(3)
                } else {
                    Circle().fill(Diseno.rojo).frame(width: 28, height: 28)
                }
                Text(parar ? L("Parar") : L("Grabar"))
                    .font(Diseno.letra(24, .bold))
                    .tracking(Diseno.espaciado(-0.02, 24))
                    .altoDeLinea(28)            // en la captura la fila mide 62 pt: manda el punto de 28
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(atajo).font(Diseno.letra(13)).monospacedDigit().lineaCSS(13).foregroundStyle(Diseno.gris)
            }
            .padding(.vertical, 16)
            .padding(.horizontal, Diseno.margen)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!activo)
        .opacity(activo ? 1 : 0.4)
        .filete(.top, Diseno.tinta)
        .filete(.bottom, Diseno.tinta)
        .accessibilityHint(atajo)
    }
}

/// La fila Pausar / Reanudar de la grabación en curso, encima de Parar.
private struct FilaPausa: View {
    var enPausa: Bool
    var atajo: String
    /// Solo mientras se graba (`pausaDisponible`): al empezar o al parar el botón no haría nada.
    var activa = true
    var accion: () -> Void

    var body: some View {
        Button(action: accion) {
            HStack(spacing: 14) {
                Group {
                    if enPausa {
                        Image(systemName: "play.fill").font(.system(size: 15, weight: .bold))
                    } else {
                        HStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 1.5).frame(width: 5, height: 16)
                            RoundedRectangle(cornerRadius: 1.5).frame(width: 5, height: 16)
                        }
                    }
                }
                .foregroundStyle(Diseno.tinta)
                .frame(width: 28, height: 22)
                Text(enPausa ? TextoPausa.reanudar : TextoPausa.pausar)
                    .font(Diseno.letra(17, .semibold))
                    .altoDeLinea(22)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(atajo).font(Diseno.letra(13)).monospacedDigit().lineaCSS(13).foregroundStyle(Diseno.gris)
            }
            .padding(.vertical, 11)
            .padding(.horizontal, Diseno.margen)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!activa)
        .opacity(activa ? 1 : 0.4)
        .accessibilityLabel(enPausa ? TextoPausa.reanudar : TextoPausa.pausar)
        .accessibilityHint(atajo)
    }
}

/// Descartar lo que se está grabando, bajo Parar. Pregunta en la misma fila (la grabación sigue mientras tanto) y la
/// envía a la Papelera, así que un clic por error no pierde nada.
private struct FilaDescartar: View {
    var activa = true
    var accion: () -> Void
    @State private var preguntando: Bool

    init(activa: Bool, preguntando: Bool = false, accion: @escaping () -> Void) {
        self.activa = activa
        self.accion = accion
        _preguntando = State(initialValue: preguntando)
    }

    var body: some View {
        Group {
            if preguntando {
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L("¿Descartar lo grabado?")).font(Diseno.letra(13, .semibold)).lineaCSS(13).foregroundStyle(Diseno.tinta)
                        Text(L("Se envía a la Papelera.")).font(Diseno.letra(12)).lineaCSS(12).foregroundStyle(Diseno.gris)
                    }
                    Spacer(minLength: 8)
                    Enlace(texto: L("No")) { preguntando = false }
                    Enlace(texto: L("Descartar"), lleno: true, accion: accion)
                }
            } else {
                Button { preguntando = true } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "trash").font(.system(size: 14, weight: .medium)).frame(width: 28)
                        Text(L("Descartar grabación")).font(Diseno.letra(14, .medium)).lineaCSS(14)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Diseno.tinta)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(height: 50)
        .padding(.horizontal, Diseno.margen)
        .disabled(!activa)
        .opacity(activa ? 1 : 0.4)
    }
}

/// Interruptor de la maqueta (`.sw`): 24 × 14, negro encendido.
struct Interruptor: View {
    var encendido: Bool
    /// El `.sw` del editor (panel de estilos): 26 × 15 con perilla de 11 y los colores de `PaletaEditor`.
    var delEditor = false
    var body: some View {
        let perilla: CGFloat = delEditor ? 11 : 10
        let pista = delEditor ? (encendido ? PaletaEditor.texto.color : PaletaEditor.interruptorApagado.color)
                              : (encendido ? Diseno.tinta : Diseno.interruptorApagado)
        ZStack(alignment: encendido ? .trailing : .leading) {
            Capsule().fill(pista)
            Circle().fill(delEditor ? PaletaEditor.perilla.color : Color.white).frame(width: perilla, height: perilla)
                .shadow(color: delEditor ? PaletaEditor.sombraPerilla.color : .black.opacity(0.18), radius: 0.5, y: 1)
                .padding(2)
        }
        .frame(width: delEditor ? 26 : 24, height: delEditor ? 15 : 14)
    }
}

/// Silueta de la pantalla (`.silueta`), con la zona en fracciones (origen arriba a la izquierda) o entera.
private struct Silueta: View {
    var zona: CGRect?           // nil: toda la pantalla
    @Environment(\.displayScale) private var escalaPantalla
    var body: some View {
        let ancho: CGFloat = 48, alto: CGFloat = 31
        // Los bordes de la zona caen en píxeles enteros: a medio píxel se verían grises y gruesos.
        let e = max(1, escalaPantalla.rounded())
        func entero(_ v: CGFloat) -> CGFloat { (v * e).rounded() / e }
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 4).fill(Diseno.siluetaFondo)
            Contorno(forma: RoundedRectangle(cornerRadius: 4), color: Diseno.siluetaBorde, puntos: 1.5)
            if let z = zona {
                let x0 = entero(ancho * z.minX), y0 = entero(alto * z.minY)
                Rectangle().fill(Diseno.tinta.opacity(0.06))
                    .overlay(Contorno(forma: Rectangle(), color: Diseno.tinta, puntos: 1.5))
                    .frame(width: max(3, entero(ancho * z.maxX) - x0), height: max(3, entero(alto * z.maxY) - y0))
                    .offset(x: x0, y: y0)
            } else {
                RoundedRectangle(cornerRadius: 4).fill(Diseno.tinta.opacity(0.06))
                    .overlay(Contorno(forma: RoundedRectangle(cornerRadius: 4), color: Diseno.tinta, puntos: 1.5))
            }
        }
        .frame(width: ancho, height: alto)
        .overlay(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 1).fill(Diseno.siluetaBorde).frame(width: 10, height: 2).offset(y: 5)
        }
        .accessibilityHidden(true)
    }
}

/// Ícono de una app de audio (`.app .ai`). Una imagen plantilla va como glifo en su cajita; un ícono real, entero.
private struct IconoApp: View {
    var imagen: NSImage?
    var glifo: Glifo? = nil     // "Todo el sistema": un glifo propio en la misma cajita
    var cerrada: Bool
    var body: some View {
        Group {
            if let g = glifo {
                ZStack {
                    RoundedRectangle(cornerRadius: 5).fill(Diseno.cajaApp)
                    Icono(glifo: g, tamano: 12, trazo: 1.6).foregroundStyle(Diseno.glifoApp)
                }
            } else if let i = imagen, !i.isTemplate {
                Image(nsImage: i).resizable().interpolation(.high)
                    .saturation(cerrada ? 0 : 1).opacity(cerrada ? 0.5 : 1)
            } else {
                ZStack {
                    if cerrada {
                        RoundedRectangle(cornerRadius: 5).strokeBorder(Diseno.cajaAppCerrada, lineWidth: 1)
                    } else {
                        RoundedRectangle(cornerRadius: 5).fill(Diseno.cajaApp)
                    }
                    if let i = imagen {
                        Image(nsImage: i).renderingMode(.template).resizable().frame(width: 12, height: 12)
                            .foregroundStyle(cerrada ? Diseno.gris2 : Diseno.glifoApp)
                    }
                }
            }
        }
        .frame(width: 18, height: 18)
        .accessibilityHidden(true)
    }
}

/// `.mini-cam` (58 × 38): la cámara en vivo solo si la persona la pidió ("Probar") con el panel abierto, sin grabar y con el permiso ya dado
/// (nunca se pide desde aquí). Si no, un recuadro gris con "Probar" (sin el permiso, gris liso). Las muestras ponen una imagen fija en `camaraPintada`.
private struct MiniaturaCamara: View {
    let modelo: ModeloApp

    var body: some View {
        let p = modelo.preferencias
        let puedeVer = modelo.permisoCamara == .permitido && !modelo.grabando
        let pedida = puedeVer && modelo.camaraALaVista
        let recuadro = Group {
            if pedida, let fija = modelo.camaraPintada {
                Image(nsImage: fija).resizable().aspectRatio(contentMode: .fill)
            } else if pedida, modelo.panelAbierto {
                VistaCamara(camara: p.camara, espejo: p.camaraEspejo).id(String(describing: p.camara))
            } else {
                (puedeVer ? Color.white : Diseno.suave).overlay {
                    if puedeVer { Text(L("Probar")).font(Diseno.letra(12, .medium)).foregroundStyle(Diseno.tinta) }
                }
            }
        }
        .frame(width: 58, height: 38)
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.black.opacity(0.2), lineWidth: Diseno.filo))
        if puedeVer {
            Button { modelo.camaraALaVista.toggle() } label: { recuadro.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityLabel(modelo.camaraALaVista ? L("Dejar de ver la cámara") : L("Ver la cámara"))
        } else {
            recuadro.accessibilityHidden(true)
        }
    }
}

/// El recuadro del micrófono, del tamaño de `MiniaturaCamara` (58 × 38): apagado dice "Probar"; encendido (`probandoMicrofono`)
/// dibuja la onda de entrada, 16 barras de 2 pt separadas 1 pt que corren hacia la izquierda. Todo el recuadro es el botón.
private struct RecuadroMicrofono: View {
    let modelo: ModeloApp

    var body: some View {
        let probando = modelo.probandoMicrofono
        Button { modelo.probandoMicrofono.toggle() } label: {
            Group {
                if probando {
                    HStack(spacing: 1) {
                        ForEach(Array(modelo.nivel.historial.fracciones.enumerated()), id: \.offset) { _, f in
                            Diseno.tinta.frame(width: 2, height: 2 + 26 * f)
                        }
                    }
                } else {
                    Text(L("Probar")).font(Diseno.letra(12, .medium)).foregroundStyle(Diseno.tinta)
                }
            }
            .frame(width: 58, height: 38)
            .background(probando ? Diseno.suave : Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.black.opacity(0.2), lineWidth: Diseno.filo))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(probando ? L("Dejar de probar el micrófono") : L("Probar el micrófono"))
    }
}

/// La lista de Audio de apps: "Todo el sistema" y una fila por app, cada una con su ícono y un interruptor.
/// Con todo el sistema encendido las apps se atenúan y no responden. Tocar un interruptor no cierra la lista.
private struct ListaAudio: View {
    struct Fila: Identifiable {
        var id: String
        var nombre: String
        var imagen: NSImage?
        var glifo: Glifo? = nil
        var encendida: Bool
        var cerrada = false
        var atenuada = false
        var accion: () -> Void
    }
    var sistema: Fila
    var apps: [Fila]

    var body: some View {
        VStack(spacing: 0) {
            fila(sistema)
            if !apps.isEmpty {
                Rectangle().fill(Diseno.linea).frame(height: 1).padding(.horizontal, Diseno.margen)
            }
            ForEach(apps) { fila($0) }
        }
        .padding(.vertical, 6)
        .background(Diseno.suave)
        .filete(.bottom, Diseno.linea)
    }

    private func fila(_ f: Fila) -> some View {
        Button(action: f.accion) {
            HStack(spacing: 8) {
                IconoApp(imagen: f.imagen, glifo: f.glifo, cerrada: f.cerrada)
                Text(f.nombre).font(Diseno.letra(13, .medium)).lineaCSS(13).lineLimit(1)
                if f.cerrada {
                    Text(texto(.appCerrada)).font(Diseno.letra(12)).lineaCSS(12).foregroundStyle(Diseno.gris)
                }
                Spacer(minLength: 0)
                Interruptor(encendido: f.encendida)
            }
            .foregroundStyle(f.cerrada ? Diseno.gris2 : Diseno.tinta)
            .padding(.horizontal, Diseno.margen)
            .frame(height: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(f.atenuada)
        .opacity(f.atenuada ? 0.4 : 1)
        .accessibilityLabel(f.nombre)
        .accessibilityValue(f.encendida ? L("encendido") : L("apagado"))
        .accessibilityAddTraits(.isToggle)
    }
}

/// Lista que se abre dentro del panel (micrófono, cámara o audio de apps).
private struct ListaDesplegada: View {
    struct Fila: Identifiable {
        var id: String
        var nombre: String
        var marcada: Bool
        var cerrada = false
        var accion: () -> Void
    }
    var filas: [Fila]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(filas) { f in
                Button(action: f.accion) {
                    HStack(spacing: 8) {
                        Icono(glifo: .marca, tamano: 14, trazo: 1.8).opacity(f.marcada ? 1 : 0)
                        Text(f.nombre).font(Diseno.letra(13, .medium)).lineaCSS(13).lineLimit(1)
                        if f.cerrada {
                            Text(texto(.appCerrada)).font(Diseno.letra(12)).lineaCSS(12).foregroundStyle(Diseno.gris)
                        }
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(f.cerrada ? Diseno.gris2 : Diseno.tinta)
                    .padding(.horizontal, Diseno.margen)
                    .frame(height: 30)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(f.marcada ? .isSelected : [])
            }
        }
        .padding(.vertical, 6)
        .background(Diseno.suave)
        .filete(.bottom, Diseno.linea)
    }
}

// MARK: Datos de la fuente

/// Qué muestra la fila de la fuente: título, detalle, la zona en fracciones y las medidas en píxeles.
@MainActor
private struct DatosFuente {
    var titulo: String
    var detalle: String
    var zona: CGRect?
    var anchoPx: Int
    var altoPx: Int
    /// Solo la fuente zona: la zona guardada ya no cabe en ninguna pantalla.
    var zonaFuera = false

    init(_ m: ModeloApp) {
        let p = m.preferencias
        let delPanel = m.marcoIcono.flatMap { i in m.pantallas.first { $0.marco.contains(CGPoint(x: i.midX, y: i.midY)) } }
            ?? m.pantallas.first
        zona = nil
        switch p.fuente {
        case .zona:
            let z = p.zona ?? .zero
            let suya = m.pantallas.first { $0.marco.contains(CGPoint(x: z.midX, y: z.midY)) }
            let escala = suya?.escala ?? delPanel?.escala ?? 1
            anchoPx = Int((z.width * escala).rounded())
            altoPx = Int((z.height * escala).rounded())
            if let s = suya {
                let f = s.marco
                zona = CGRect(x: (z.minX - f.minX) / f.width, y: (f.maxY - z.maxY) / f.height,
                              width: z.width / f.width, height: z.height / f.height)
            }
            zonaFuera = !zonaCabe(z, pantallas: m.pantallas.map(\.marco))
            (titulo, detalle) = filaFuente(.zona, pantalla: zonaFuera ? texto(NotaFila.zonaFuera) : (suya?.nombre ?? ""),
                                           anchoPx: anchoPx, altoPx: altoPx, ventana: nil)
        case .pantalla:
            anchoPx = delPanel?.anchoPx ?? 0
            altoPx = delPanel?.altoPx ?? 0
            (titulo, detalle) = filaFuente(.pantalla, pantalla: delPanel?.nombre ?? L("Pantalla"),
                                           anchoPx: anchoPx, altoPx: altoPx, ventana: nil)
        case .ventana:
            anchoPx = 0; altoPx = 0
            (titulo, detalle) = filaFuente(.ventana, pantalla: "", anchoPx: 0, altoPx: 0, ventana: m.ventanaElegida)
        }
    }
}

private func nombreDispositivo(_ d: Dispositivo, en lista: [Opcion], femenino: Bool) -> String {
    switch d {
    case .ninguno: return femenino ? L("Ninguna") : L("Ninguno")
    case .predeterminado: return femenino ? L("Predeterminada") : L("Predeterminado")
    case .id(let id): return lista.first { $0.id == id }?.nombre ?? (femenino ? L("No conectada") : L("No conectado"))
    }
}

/// El nombre para las celdas del panel: corto, y con "Predeterminado" el del dispositivo que el sistema usa por defecto (si se conoce).
private func nombreEnCelda(_ d: Dispositivo, en lista: [Opcion], femenino: Bool, predeterminado: String?) -> String {
    switch d {
    case .predeterminado: return predeterminado.map(nombreCorto) ?? nombreDispositivo(d, en: lista, femenino: femenino)
    case .id(let id): return lista.first { $0.id == id }.map { nombreCorto($0.nombre) } ?? nombreDispositivo(d, en: lista, femenino: femenino)
    case .ninguno: return nombreDispositivo(d, en: lista, femenino: femenino)
    }
}

// MARK: Primer uso

/// `#primer-uso`: la bienvenida con tres pasos y "Entendido", entre la cabecera y la fuente.
private struct BloquePrimerUso: View {
    var atajo: String
    var entendido: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(TextoPrimerUso.bienvenida)
                .font(Diseno.letra(15)).tracking(Diseno.espaciado(-0.005, 15)).lineaCSS(15)
                .foregroundStyle(Diseno.gris)
                .padding(EdgeInsets(top: 0, leading: Diseno.margen, bottom: 14, trailing: Diseno.margen))
            VStack(spacing: 0) {
                ForEach(Array(TextoPrimerUso.pasos.enumerated()), id: \.offset) { i, paso in
                    HStack(alignment: .top, spacing: 4) {
                        Text("\(i + 1)")
                            .font(Diseno.letra(22, .semibold)).tracking(Diseno.espaciado(-0.02, 22)).monospacedDigit()
                            .foregroundStyle(Diseno.gris2)
                            .padding(.top, 1)
                            .frame(width: 34, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 8) {
                                Text(paso.titulo).font(Diseno.letra(15, .semibold)).tracking(Diseno.espaciado(-0.01, 15)).lineaCSS(15)
                                if i == 1 {
                                    Text(atajo).font(Diseno.letra(13, .medium)).foregroundStyle(Diseno.gris).lineaCSS(13)
                                }
                            }
                            Text(paso.detalle).font(Diseno.letra(12.5)).foregroundStyle(Diseno.gris)
                                .frame(minHeight: Diseno.altoLinea(12.5), alignment: .topLeading)
                                .fixedSize(horizontal: false, vertical: true)   // el paso 3 es largo: pasa a dos líneas
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 12)
                    .padding(.horizontal, Diseno.margen)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .filete(.bottom, Diseno.linea)
                }
            }
            .filete(.top, Diseno.tinta)
            HStack {
                Text(TextoPrimerUso.pie).font(Diseno.letra(12)).lineaCSS(12).foregroundStyle(Diseno.gris)
                Spacer(minLength: 8)
                BotonTarjeta(texto: TextoPrimerUso.entendido, estilo: .secundario, accion: entendido)
            }
            .padding(EdgeInsets(top: 10, leading: Diseno.margen, bottom: 12, trailing: Diseno.margen))
            .filete(.bottom, Diseno.tinta)
        }
    }
}

// MARK: Panel en reposo

private enum Desplegada { case microfono, camara, audio }

private struct PanelListo: View {
    let modelo: ModeloApp
    let medidas: MedidasPanel
    @State private var desplegada: Desplegada?
    @State private var altoTotal: CGFloat = 0
    /// Alto con el que se ve la lista abierta (la de dispositivos o la de audio); 0 con todas cerradas.
    @State private var altoVisible: CGFloat = 0
    @State private var altoLista: CGFloat = 0
    @State private var anchoValoresAudio: CGFloat = 0

    init(modelo: ModeloApp, medidas: MedidasPanel) {
        self.modelo = modelo
        self.medidas = medidas
        _desplegada = State(initialValue: medidas.audioAbiertoAlInicio ? .audio : nil)
    }

    private var p: Preferencias { modelo.preferencias }
    /// La bienvenida se muestra hasta que se toca "Entendido".
    private var primerUso: Bool { !p.primerUsoVisto }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                cabeza
                if let t = modelo.tarjetas.visible { VistaTarjeta(modelo: modelo, tarjeta: t).id(t.id) }
                if primerUso { BloquePrimerUso(atajo: p.atajo.texto) { modelo.preferencias.primerUsoVisto = true } }
                pestanas
                filaFuente
                entradas
                if desplegada == .microfono || desplegada == .camara { conDesplazamiento(listaDispositivos) }
                // `#primer-uso` no trae la fila del audio ni la del disco (si todo está bien): aparecen al tocar "Entendido".
                if !primerUso { filaAudio }
                if desplegada == .audio { conDesplazamiento(listaAudio) }
                disco
                FilaGrabar(parar: false, atajo: p.atajo.texto, activo: nivelDisco != .sinEspacio) { modelo.acciones.grabar() }
                if modelo.atajoOcupado { atajoOcupado }
            }
            if let v = p.versionNueva(actual: Marca.version) { versionNueva(v) }
            pie
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { altoTotal = $0 }
        .onChange(of: modelo.panelAbierto) { _, abierto in if !abierto { desplegada = nil } }
        .onChange(of: desplegada) { _, _ in altoVisible = 0 }
    }

    // 1. Cabecera
    private var cabeza: some View {
        HStack(alignment: .bottom) {
            Logotipo(tamano: 40).altoDeLinea(36)
            Spacer(minLength: 8)
            if !primerUso {
                Text(cabecera(exportando: modelo.exportacion != nil))
                    .font(Diseno.letra(12.5)).foregroundStyle(Diseno.gris)
                    .altoDeLinea(12.5 * 1.45)
                    .padding(.bottom, 2)
            }
        }
        .padding(EdgeInsets(top: 20, leading: Diseno.margen, bottom: 14, trailing: Diseno.margen))
    }

    // 2. Qué grabar: tres botones del mismo ancho, la elegida en negro
    private var pestanas: some View {
        HStack(spacing: 8) {
            ForEach([TipoFuente.pantalla, .ventana, .zona], id: \.self) { t in
                let si = p.fuente == t
                Button { elegir(t) } label: {
                    HStack(spacing: 7) {
                        Image(systemName: simbolo(t)).font(.system(size: 13, weight: .medium))
                        Text(nombreTipo(t)).font(Diseno.letra(14, .semibold)).lineaCSS(14).lineLimit(1)
                    }
                    .foregroundStyle(si ? Color.white : Diseno.tinta)
                    .frame(maxWidth: .infinity)
                    .frame(height: 38)
                    .background(RoundedRectangle(cornerRadius: 8).fill(si ? Diseno.tinta : Diseno.suave))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(si ? .isSelected : [])
            }
        }
        .padding(.top, modelo.tarjetas.visible == nil && !primerUso ? 2 : 14)
        .padding(.bottom, 2)
        .padding(.horizontal, Diseno.margen)
    }

    private func simbolo(_ t: TipoFuente) -> String {
        switch t {
        case .pantalla: return "display"
        case .ventana: return "macwindow"
        case .zona: return "rectangle.dashed"
        }
    }

    private func elegir(_ t: TipoFuente) {
        desplegada = nil
        switch t {
        case .pantalla: modelo.preferencias.fuente = .pantalla
        case .ventana:
            if modelo.ventanaElegida != nil { modelo.preferencias.fuente = .ventana } else { modelo.acciones.elegirVentana() }
        case .zona:
            if p.zona != nil { modelo.preferencias.fuente = .zona } else { modelo.acciones.elegirZona() }
        }
    }

    private func volverAElegir() {
        desplegada = nil
        if p.fuente == .ventana { modelo.acciones.elegirVentana() } else { modelo.acciones.elegirZona() }
    }

    // 3. Fila de la fuente
    private var filaFuente: some View {
        let d = DatosFuente(modelo)
        return HStack(spacing: 14) {
            if p.fuente == .ventana, let icono = iconoVentana {
                Image(nsImage: icono).resizable().interpolation(.high).frame(width: 31, height: 31)
                    .frame(width: 48, height: 31)
                    .accessibilityHidden(true)
            } else {
                Silueta(zona: p.fuente == .zona ? (d.zona ?? CGRect(x: 0.2, y: 0.31, width: 0.445, height: 0.4)) : nil)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(d.titulo).font(Diseno.letra(15, .semibold)).tracking(Diseno.espaciado(-0.01, 15)).monospacedDigit().lineaCSS(15)
                    .lineLimit(1)
                Text(d.detalle).font(Diseno.letra(12)).lineaCSS(12).foregroundStyle(Diseno.gris).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Junto a lo que cambian. "Ver" muestra el marco en su lugar (si la zona ya no cabe, solo queda elegir otra).
            if p.fuente != .pantalla {
                HStack(spacing: 6) {
                    if p.fuente == .zona, !d.zonaFuera { Enlace(texto: L("Ver")) { modelo.acciones.verZona() } }
                    Enlace(texto: L("Elegir otra")) { volverAElegir() }
                }
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, Diseno.margen)
        .filete(.bottom, Diseno.linea)
    }

    private var iconoVentana: NSImage? {
        guard let app = modelo.ventanaElegida?.app,
              let id = modelo.nombresApps.first(where: { $0.value == app })?.key else { return nil }
        return modelo.iconosApps[id]
    }

    // 4. Entradas
    private var entradas: some View {
        HStack(alignment: .top, spacing: 0) {
            celdaMicrofono.frame(width: 198, alignment: .leading)
            Rectangle().fill(Diseno.linea).frame(width: 1).frame(maxHeight: .infinity)
            celdaCamara.frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .filete(.bottom, Diseno.linea)
    }

    private func selector(_ nombre: String, apagado: Bool, lista: Desplegada, etiqueta: String) -> some View {
        Button { desplegada = desplegada == lista ? nil : lista } label: {
            HStack(spacing: 5) {
                Valor(texto: nombre, apagado: apagado, reducible: true)
                Icono(glifo: .chev, tamano: 12, trazo: 2).foregroundStyle(Diseno.gris2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(etiqueta): \(nombre)")
    }

    /// La nota de la fila (sin permiso, cámara ausente) y su botón, o "Elegir" si no hay dispositivo.
    private func notaMicrofono() -> NotaEntrada? {
        notaEntrada(p.microfono, conectado: true, permiso: modelo.permisoMicrofono, esCamara: false)
    }

    private func notaCamara() -> NotaEntrada? {
        var conectada = true
        if case .id(let id) = p.camara { conectada = modelo.camaras.contains { $0.id == id } }
        return notaEntrada(p.camara, conectado: conectada, permiso: modelo.permisoCamara, esCamara: true)
    }

    /// El botón de una fila (`.celda .link`): "Elegir" abre la lista; "Abrir Ajustes" lleva al permiso.
    private func botonNota(_ n: NotaEntrada, lista: Desplegada, medio: AVMediaType) -> some View {
        Enlace(texto: n.boton == .elegir ? L("Elegir") : L("Abrir Ajustes")) {
            if n.boton == .elegir { desplegada = desplegada == lista ? nil : lista }
            else { modelo.acciones.abrirAjustesDelSistema(Permisos.enlace(medio)) }
        }
        .padding(.top, 4)
    }

    private func textoNota(_ n: NotaFila) -> some View {
        Text(texto(n)).font(Diseno.letra(12)).foregroundStyle(Diseno.gris).fixedSize(horizontal: false, vertical: true)
    }

    /// Como `celdaCamara`: el rótulo, el nombre y las notas a la izquierda, el recuadro con la onda a la derecha.
    private var celdaMicrofono: some View {
        let nota = notaMicrofono()
        let conRecuadro = p.microfono != .ninguno && nota == nil
        return HStack(alignment: .top, spacing: 0) {     // los 8 pt van en el recuadro: con spacing 8 serían 16 (a cada lado del Spacer)
            VStack(alignment: .leading, spacing: 0) {
                Rotulo(texto: L("Micrófono"))
                if p.microfono == .ninguno {
                    Valor(texto: nombreDispositivo(.ninguno, en: [], femenino: false), apagado: true)
                } else {
                    selector(nombreEnCelda(p.microfono, en: modelo.microfonos, femenino: false, predeterminado: modelo.microfonoPredeterminado), apagado: false,
                             lista: .microfono, etiqueta: L("Micrófono"))
                }
                if let nota {
                    if let n = nota.nota { textoNota(n).padding(.top, 3) }
                    botonNota(nota, lista: .microfono, medio: .audio)
                }
            }
            .layoutPriority(1)      // sin esto el HStack le da solo la mitad de lo que sobra y el nombre se corta de más
            Spacer(minLength: 0)
            if conRecuadro { RecuadroMicrofono(modelo: modelo).padding(.top, 2).padding(.leading, 8) }
        }
        .padding(EdgeInsets(top: 12, leading: Diseno.margen, bottom: 13, trailing: 16))
    }

    /// `.celda.cam`: el selector y Espejo a la izquierda, la miniatura en vivo a la derecha.
    private var celdaCamara: some View {
        let nota = notaCamara()
        let ausente = nota?.nota.map { if case .camaraAusente = $0 { return true } else { return false } } ?? false
        let conVida = p.camara != .ninguno && nota == nil
        return HStack(alignment: .top, spacing: 0) {     // los 8 pt van en el recuadro: con spacing 8 serían 16 (a cada lado del Spacer)
            VStack(alignment: .leading, spacing: 0) {
                Rotulo(texto: L("Cámara"))
                if p.camara == .ninguno {
                    Valor(texto: nombreDispositivo(.ninguno, en: [], femenino: true), apagado: true)
                } else if ausente {
                    // La nota del catálogo ya dice qué falta: no se repite el nombre.
                    if let n = nota?.nota { textoNota(n) }
                } else {
                    selector(nombreEnCelda(p.camara, en: modelo.camaras, femenino: true, predeterminado: modelo.camaraPredeterminada), apagado: false,
                             lista: .camara, etiqueta: L("Cámara"))
                }
                if let nota {
                    if !ausente, let n = nota.nota { textoNota(n).padding(.top, 3) }
                    botonNota(nota, lista: .camara, medio: .video)
                } else if conVida {
                    Button { modelo.preferencias.camaraEspejo.toggle() } label: {
                        HStack(spacing: 6) {
                            Interruptor(encendido: p.camaraEspejo)
                            Text(L("Espejo")).font(Diseno.letra(12)).lineaCSS(12)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 7)
                    .accessibilityAddTraits(p.camaraEspejo ? .isSelected : [])
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 0)
            if conVida { MiniaturaCamara(modelo: modelo).padding(.top, 2).padding(.leading, 8) }
        }
        .padding(EdgeInsets(top: 12, leading: Diseno.margen, bottom: 13, trailing: 16))
    }

    private var listaDispositivos: some View {
        let camara = desplegada == .camara
        let actual = camara ? p.camara : p.microfono
        let opciones = camara ? modelo.camaras : modelo.microfonos
        func poner(_ d: Dispositivo) {
            if camara { modelo.preferencias.camara = d } else { modelo.preferencias.microfono = d }
            desplegada = nil
        }
        var filas = [
            ListaDesplegada.Fila(id: "ninguno", nombre: camara ? L("Ninguna") : L("Ninguno"), marcada: actual == .ninguno) { poner(.ninguno) },
            ListaDesplegada.Fila(id: "predeterminado", nombre: camara ? L("Predeterminada") : L("Predeterminado"),
                                 marcada: actual == .predeterminado) { poner(.predeterminado) },
        ]
        filas += opciones.map { o in
            ListaDesplegada.Fila(id: "id:" + o.id, nombre: o.nombre, marcada: actual == .id(o.id)) { poner(.id(o.id)) }
        }
        return ListaDesplegada(filas: filas)
    }

    // 5. Audio de apps
    private var elegidas: [String] {
        if case .apps(let ids) = p.audio { return ids }
        return []
    }

    private func estaAbierta(_ id: String) -> Bool { modelo.apps.contains { $0.id == id } }

    /// Una app elegida en la fila cerrada: ícono y nombre (la cerrada, en gris y con "cerrada").
    private func appConNombre(_ id: String) -> some View {
        let cerrada = !estaAbierta(id)
        return HStack(spacing: 7) {
            IconoApp(imagen: modelo.iconosApps[id], cerrada: cerrada)
            Text(modelo.nombresApps[id] ?? id)
                .font(Diseno.letra(15, cerrada ? .medium : .semibold))
                .tracking(Diseno.espaciado(-0.01, 15))
                .foregroundStyle(cerrada ? Diseno.gris2 : Diseno.tinta)
                .lineLimit(1)
                .lineaCSS(15)
            if cerrada {
                Text(texto(.appCerrada)).font(Diseno.letra(12)).lineaCSS(12).foregroundStyle(Diseno.gris).padding(.leading, 2)
            }
        }
        .fixedSize()
    }

    private func iconoSolo(_ id: String) -> some View { IconoApp(imagen: modelo.iconosApps[id], cerrada: !estaAbierta(id)) }

    /// Los valores se acomodan al ancho que hay: ícono y nombre si caben; si no, solo íconos a 6 pt; si ni así, los primeros y "+N".
    @ViewBuilder private func valoresAudio(_ ids: [String]) -> some View {
        let k = iconosVisibles(total: ids.count, ancho: Double(anchoValoresAudio))
        let iconos = HStack(spacing: 6) { ForEach(ids, id: \.self) { iconoSolo($0) } }
        if k >= ids.count {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { ForEach(ids, id: \.self) { appConNombre($0) } }
                iconos
            }
        } else {
            HStack(spacing: 6) {
                ForEach(Array(ids.prefix(k)), id: \.self) { iconoSolo($0) }
                Text("+\(ids.count - k)").font(Diseno.letra(12)).lineaCSS(12).foregroundStyle(Diseno.gris).fixedSize()
            }
        }
    }

    private var filaAudio: some View {
        HStack(alignment: .bottom, spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Rotulo(texto: L("Audio de apps")).fixedSize()
                Group {
                    switch p.audio {
                    case .ninguno: Valor(texto: L("Sin audio"), apagado: true)
                    case .sistema: Valor(texto: L("Todo el sistema"))
                    case .apps(let ids): valoresAudio(ids)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .clipped()
                // El ancho se mide en una pieza que no depende del contenido (si no, mediría el contenido desbordado).
                .background(alignment: .leading) {
                    Color.clear.frame(maxWidth: .infinity).frame(height: 1)
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { anchoValoresAudio = $0 }
                }
            }
            Enlace(texto: L("Cambiar")) { desplegada = desplegada == .audio ? nil : .audio }
                .fixedSize()
                .accessibilityLabel(L("Cambiar el audio de apps"))
        }
        .padding(EdgeInsets(top: 11, leading: Diseno.margen, bottom: 12, trailing: Diseno.margen))
        .filete(.bottom, Diseno.linea)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(textoAccesibleAudio)
    }

    private var textoAccesibleAudio: String {
        switch p.audio {
        case .ninguno: return L("Audio de apps: sin audio")
        case .sistema: return L("Audio de apps: todo el sistema")
        case .apps(let ids): return L("Audio de apps: ") + ids.map { modelo.nombresApps[$0] ?? $0 }.joined(separator: ", ")
        }
    }

    private var listaAudio: some View {
        let ids = elegidas
        let atenuadas = appsAtenuadas(p.audio)
        let alternarApp = { (id: String) in modelo.preferencias.audio = alternar(app: id, en: modelo.preferencias.audio) }
        let sistema = ListaAudio.Fila(id: "sistema", nombre: L("Todo el sistema"), glifo: .altavoz, encendida: p.audio == .sistema) {
            modelo.preferencias.audio = alternarSistema(modelo.preferencias.audio)
        }
        var apps = modelo.apps.map { o in
            ListaAudio.Fila(id: "app:" + o.id, nombre: o.nombre, imagen: modelo.iconosApps[o.id], encendida: ids.contains(o.id),
                            atenuada: atenuadas) { alternarApp(o.id) }
        }
        apps += ids.filter { !estaAbierta($0) }.map { id in
            ListaAudio.Fila(id: "app:" + id, nombre: modelo.nombresApps[id] ?? id, imagen: modelo.iconosApps[id], encendida: true,
                            cerrada: true, atenuada: atenuadas) { alternarApp(id) }
        }
        return ListaAudio(sistema: sistema, apps: apps)
    }

    // 6. Disco
    private var datosDisco: (texto: String, nivel: NivelDisco)? {
        guard let libres = modelo.bytesLibres else { return nil }
        let peso = pesoPorMinuto(camara: p.camara != .ninguno, microfono: p.microfono != .ninguno, apps: p.audio != .ninguno)
        return textoDisco(bytesLibres: libres, pesoPorMinuto: peso)
    }

    private var nivelDisco: NivelDisco { datosDisco?.nivel ?? .normal }

    @ViewBuilder private var disco: some View {
        if let d = datosDisco, !(primerUso && d.nivel == .normal) {
            let alerta = d.nivel != .normal
            HStack(spacing: 8) {
                Icono(glifo: alerta ? .alerta : .disco, tamano: 15)
                Text(d.texto).font(Diseno.letra(12.5, alerta ? .semibold : .regular)).lineaCSS(12.5)
            }
            .foregroundStyle(alerta ? Diseno.tinta : Diseno.gris)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(EdgeInsets(top: 10, leading: Diseno.margen, bottom: 11, trailing: Diseno.margen))
        }
    }

    // 7. Atajo ocupado, bajo Grabar
    private var atajoOcupado: some View {
        HStack {
            Text(texto(.atajoOcupado(p.atajo.texto))).font(Diseno.letra(12.5)).lineaCSS(12.5).foregroundStyle(Diseno.gris)
            Spacer(minLength: 8)
            Enlace(texto: L("Cambiar")) { modelo.acciones.abrirAjustesEnAtajo() }
                .accessibilityLabel(L("Cambiar el atajo"))
        }
        .padding(EdgeInsets(top: 6, leading: Diseno.margen, bottom: 7, trailing: Diseno.margen))
        .filete(.bottom, Diseno.linea)
    }

    // 8. Si el panel no cabe bajo el ícono, solo la lista abierta se desplaza.
    @ViewBuilder private func conDesplazamiento(_ lista: some View) -> some View {
        let disponible = CGFloat(altoListaDisponible(altoMaximo: Double(medidas.altoMaximo), resto: Double(altoTotal - altoVisible)))
        let contenido = lista.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { altoLista = $0 }
        Group {
            if altoLista <= disponible { contenido } else { ScrollView(.vertical) { contenido }.frame(height: disponible) }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { altoVisible = $0 }
    }

    /// Una versión más nueva publicada (`BuscadorVersiones`): una línea sobre el pie y "Descargar", que abre su página.
    private func versionNueva(_ v: VersionPublicada) -> some View {
        HStack(spacing: 8) {
            Text(textoVersionNueva(v)).font(Diseno.letra(12.5, .medium)).lineaCSS(12.5).foregroundStyle(Diseno.tinta)
            Spacer(minLength: 8)
            Button { NSWorkspace.shared.open(v.pagina) } label: {
                Text(textoDescargarVersion).font(Diseno.letra(12.5, .semibold)).foregroundStyle(Diseno.tinta)
                    .padding(.horizontal, 10).frame(height: 24)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Diseno.campoBorde, lineWidth: 1))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(v.pagina.absoluteString)
        }
        .padding(EdgeInsets(top: 10, leading: Diseno.margen, bottom: 0, trailing: Diseno.margen))
    }

    // 9. Pie: Ajustes, Grabaciones (a 18 pt) y Salir
    private var pie: some View {
        HStack(spacing: 0) {
            Button { modelo.acciones.abrirAjustes() } label: {
                HStack(spacing: 6) {
                    Icono(glifo: .engranaje, tamano: 14)
                    Text(L("Ajustes")).lineaCSS(12.5)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { modelo.acciones.abrirGrabaciones() } label: {
                HStack(spacing: 6) {
                    Icono(glifo: .grilla, tamano: 14)
                    Text(L("Grabaciones")).lineaCSS(12.5)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.leading, 18)
            .accessibilityLabel(L("Abrir la ventana de grabaciones"))
            Spacer(minLength: 8)
            Button { modelo.acciones.salir() } label: { Text(L("Salir")).lineaCSS(12.5).contentShape(Rectangle()) }
                .buttonStyle(.plain)
        }
        .font(Diseno.letra(12.5, .medium))
        .foregroundStyle(Diseno.tinta)
        // Sin línea ni franja propias: arriba ya hay una, la negra de Grabar o la gris del aviso de atajo ocupado.
        .padding(EdgeInsets(top: 10, leading: Diseno.margen, bottom: 12, trailing: Diseno.margen))
    }
}

/// Una fila de la lista de grabaciones (`.lr`): miniatura, fecha, tipo y peso, duración, "Editar" y "···". La usa la ventana
/// Grabaciones. Doble clic en la fila abre el editor (decisión 17); el Finder sigue en "···".
struct FilaGrabacionVista: View {
    let modelo: ModeloApp
    let grabacion: Grabacion
    let fila: FilaReciente
    var conFilete = false        // `.lr + .lr`: el filete va dentro de los 46 pt (box-sizing: border-box)

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 12) {
                miniatura
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 7) {
                        Text(fila.titulo).font(Diseno.letra(13, .semibold)).lineaCSS(13)
                        if fila.rescatada { etiquetaRescatada }
                    }
                    Text(fila.detalle).font(Diseno.letra(11.5)).lineaCSS(11.5).foregroundStyle(Diseno.gris)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let d = fila.duracion {
                    Text(d).font(Diseno.letra(13)).monospacedDigit().lineaCSS(13)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { modelo.acciones.abrirEditor(grabacion.carpeta) }
            .accessibilityElement(children: .combine)
            .accessibilityAction(named: "Editar") { modelo.acciones.abrirEditor(grabacion.carpeta) }
            Button { modelo.acciones.abrirEditor(grabacion.carpeta) } label: {
                Text(L("Editar"))
                    .font(Diseno.letra(12.5, .medium))
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Diseno.linea, lineWidth: 1))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { MenuGrabacion.mostrar(grabacion.carpeta, modelo: modelo) } label: {
                Icono(glifo: .mas, tamano: 16)
                    .foregroundStyle(Diseno.gris2)
                    .frame(width: 22, height: 30, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("Más acciones"))
        }
        .task(id: grabacion.carpeta) { modelo.pedirMiniatura(de: grabacion.carpeta) }
        .frame(height: conFilete ? 45 : 46)
        .filete(.top, Diseno.linea, si: conFilete)
    }

    private var miniatura: some View {
        ZStack {
            Color.white
            if let img = modelo.miniaturas[grabacion.carpeta.path] {
                Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
            }
        }
        .frame(width: 48, height: 30)
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.black.opacity(0.22), lineWidth: 0.5))
        .accessibilityHidden(true)
    }

    private var etiquetaRescatada: some View {
        Text(L("Rescatada"))
            .font(Diseno.letra(10.5, .semibold))
            .tracking(Diseno.espaciado(0.01, 10.5))
            .padding(.horizontal, 6)
            .frame(height: 10.5 + 6)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Diseno.tinta, lineWidth: 1))
    }
}

/// Menú emergente del botón "···" de cada grabación.
@MainActor
enum MenuGrabacion {
    final class Item: NSMenuItem {
        private let alElegir: () -> Void
        init(_ titulo: String, activo: Bool = true, motivo: String? = nil, _ alElegir: @escaping () -> Void) {
            self.alElegir = alElegir
            super.init(title: titulo, action: #selector(elegido), keyEquivalent: "")
            target = self
            isEnabled = activo
            if !activo { toolTip = motivo }
        }
        required init(coder: NSCoder) { fatalError("no se usa") }
        @objc private func elegido() { alElegir() }
    }

    static func mostrar(_ carpeta: URL, modelo: ModeloApp) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let acciones = modelo.acciones
        let sinExportar = modelo.motivoSinExportar().map { texto($0) }
        let sinPapelera = modelo.motivoSinPapelera(carpeta).map { texto($0) }
        // Con "…": abre el panel de guardar (el botón de la tarjeta, que hace lo mismo, va sin él para caber).
        menu.addItem(Item(etiqueta(.exportar) + "…", activo: sinExportar == nil, motivo: sinExportar) { acciones.exportar(carpeta) })
        menu.addItem(Item(L("Mostrar en el Finder")) { acciones.mostrarEnFinder(carpeta) })
        menu.addItem(Item(L("Enviar a la Papelera…"), activo: sinPapelera == nil, motivo: sinPapelera) { acciones.mandarALaPapelera(carpeta) })
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
}

// MARK: Grabando

private struct PanelGrabando: View {
    let modelo: ModeloApp
    /// Solo para las muestras: dibuja la pregunta de Descartar ya abierta.
    var preguntaDescartar = false

    var body: some View {
        let p = modelo.preferencias
        let d = DatosFuente(modelo)
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                Logotipo(tamano: 17, espaciado: -0.03).altoDeLinea(17 * 0.9)
                Spacer(minLength: 8)
                Text(textoGrabando(p.fuente)).font(Diseno.letra(12.5)).foregroundStyle(Diseno.gris)
                    .altoDeLinea(12.5 * 1.45).padding(.bottom, 2)
            }
            .padding(EdgeInsets(top: 16, leading: Diseno.margen, bottom: 0, trailing: Diseno.margen))

            // La exportación en pausa dice "En pausa mientras grabas" y se puede cancelar; las demás tarjetas esperan a que pares.
            if let t = modelo.tarjetaExportando {
                VistaTarjeta(modelo: modelo, tarjeta: t).id(t.id).padding(.top, 14).padding(.bottom, 10)
            }

            let enPausa = modelo.grabacionEnPausa
            if enPausa {
                Text(TextoPausa.enPausa).font(Diseno.letra(12.5, .medium)).foregroundStyle(Diseno.gris).lineaCSS(12.5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(EdgeInsets(top: 10, leading: Diseno.margen, bottom: 0, trailing: Diseno.margen))
            }
            Text(textoReloj(segundos: modelo.segundos))
                .font(Diseno.letra(80, .semibold))
                .tracking(Diseno.espaciado(-0.05, 80))
                .monospacedDigit()
                .foregroundStyle(enPausa ? Diseno.gris : Diseno.rojo)
                .altoDeLinea(80)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(EdgeInsets(top: 2, leading: Diseno.margen, bottom: 14, trailing: Diseno.margen))
                .accessibilityLabel(L("\(enPausa ? TextoPausa.enPausa + ": " : "")Tiempo grabado: \(textoReloj(segundos: modelo.segundos))"))

            HStack(alignment: .top, spacing: 0) {
                celda(nombreTipo(p.fuente), valorFuente(d, p), izquierda: Diseno.margen, derecha: Diseno.margen)
                    .frame(width: 128, alignment: .leading)
                separador
                celda(L("Micrófono"), nombreEnCelda(modelo.microfonoEnGrabacion ?? p.microfono, en: modelo.microfonos, femenino: false, predeterminado: modelo.microfonoPredeterminado),
                      apagado: p.microfono == .ninguno, reducible: true, izquierda: 16, derecha: 12, medidor: p.microfono != .ninguno)
                    .frame(maxWidth: .infinity, alignment: .leading)
                separador
                celda(L("Cámara"), nombreEnCelda(p.camara, en: modelo.camaras, femenino: true, predeterminado: modelo.camaraPredeterminada),
                      apagado: p.camara == .ninguno, reducible: true, izquierda: 16, derecha: 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .fixedSize(horizontal: false, vertical: true)
            .filete(.top, Diseno.linea)
            .filete(.bottom, Diseno.linea)

            FilaPausa(enPausa: modelo.grabacionEnPausa, atajo: p.atajoPausa.texto, activa: pausaDisponible(modelo.fase)) {
                modelo.acciones.alternarPausa()
            }
            FilaGrabar(parar: true, atajo: p.atajo.texto) { modelo.acciones.parar() }
            // `id`: al volver a abrir el panel, la pregunta empieza de cero.
            FilaDescartar(activa: modelo.fase == .grabando, preguntando: preguntaDescartar) { modelo.acciones.descartar() }
                .id(modelo.panelAbierto)
        }
    }

    private func valorFuente(_ d: DatosFuente, _ p: Preferencias) -> String {
        switch p.fuente {
        case .zona, .pantalla: return textoMedidas(d.anchoPx, d.altoPx)
        case .ventana: return modelo.ventanaElegida?.app ?? L("Ventana")
        }
    }

    private var separador: some View {
        Rectangle().fill(Diseno.linea).frame(width: 1).frame(maxHeight: .infinity)
    }

    private func celda(_ rotulo: String, _ valor: String, apagado: Bool = false, reducible: Bool = false, izquierda: CGFloat, derecha: CGFloat,
                       medidor: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Rotulo(texto: rotulo)
            Valor(texto: valor, apagado: apagado, reducible: reducible).monospacedDigit()
            if medidor { MedidorVivo(nivel: modelo.nivel, ancho: 98).padding(.top, 9) }     // `.grilla.tres .medidor`
        }
        .padding(EdgeInsets(top: 12, leading: izquierda, bottom: 13, trailing: derecha))
    }
}
