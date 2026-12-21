import SwiftUI
import AppKit

/// La ventana Grabaciones: todas las grabaciones de la carpeta, de la más nueva a la más vieja. Una sola instancia.
/// Como Ajustes: mientras está abierta la app pasa a `.regular` (con menú principal, ⌘W incluido); al cerrarla decide `PoliticaApp`.
@MainActor
final class VentanaGrabaciones: NSObject, NSWindowDelegate {
    private let modelo: ModeloApp
    private let ajustes: VentanaAjustes
    private var ventana: NSWindow?

    static let tamano = NSSize(width: 520, height: 600)
    static let tamanoMinimo = NSSize(width: 440, height: 320)

    init(modelo: ModeloApp, ajustes: VentanaAjustes) {
        self.modelo = modelo
        self.ajustes = ajustes
        super.init()
    }

    var estaVisible: Bool { ventana?.isVisible == true }

    /// Abre la ventana (o la trae al frente) y relee la carpeta. Quien llama cierra el panel antes.
    func mostrar() {
        NSApp.mainMenu = MenuPrincipal.construir(ajustes: ajustes)    // antes del cambio de modo (ver el editor)
        PoliticaApp.fijar(.regular, motivo: "abrir Grabaciones")
        modelo.refrescarGrabaciones()
        let w = ventana ?? crear()
        ventana = w
        if !w.isVisible { w.center() }
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
    }

    private func crear() -> NSWindow {
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: Self.tamano),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        let h = NSHostingView(rootView: VistaGrabaciones(modelo: modelo))
        h.sizingOptions = []
        w.contentView = h
        w.title = L("Grabaciones")
        w.contentMinSize = Self.tamanoMinimo
        w.setContentSize(Self.tamano)
        w.isReleasedWhenClosed = false
        w.delegate = self
        return w
    }

    func windowWillClose(_ notification: Notification) { PoliticaApp.revisar() }
    /// Al volver a la ventana se relee la carpeta: un paquete renombrado o movido en el Finder no deja una fila vieja.
    func windowDidBecomeKey(_ notification: Notification) { modelo.refrescarGrabaciones() }
}

/// El contenido: el rótulo, la lista que se desplaza y la barra fija de abajo.
struct VistaGrabaciones: View {
    let modelo: ModeloApp
    /// `ImageRenderer` no dibuja el contenido de un `ScrollView`: las muestras ponen las filas a la vista, sin desplazamiento.
    var sinDesplazamiento = false

    var body: some View {
        VStack(spacing: 0) {
            Rotulo(texto: L("Todas tus grabaciones"))
                .padding(EdgeInsets(top: 14, leading: Diseno.margen, bottom: 4, trailing: Diseno.margen))
                .frame(maxWidth: .infinity, alignment: .leading)
            if modelo.grabaciones.isEmpty {
                Text(L("Todavía no hay grabaciones."))
                    .font(Diseno.letra(13)).foregroundStyle(Diseno.gris)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                lista
            }
            barra
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white)
        .foregroundStyle(Diseno.tinta)
        .environment(\.colorScheme, .light)
    }

    @ViewBuilder private var lista: some View {
        let ahora = Date()
        let filas = LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(modelo.grabaciones.enumerated()), id: \.element.carpeta) { i, g in
                // La que se está exportando muestra el avance en lugar del peso.
                let exportando = modelo.exportacion.flatMap { $0.carpeta.path == g.carpeta.path ? $0 : nil }
                FilaGrabacionVista(modelo: modelo, grabacion: g,
                                   fila: filaReciente(g, ahora: ahora, progreso: exportando?.progreso, pausada: exportando?.pausada ?? false),
                                   conFilete: i > 0)
            }
        }
        .padding(.horizontal, Diseno.margen)
        if sinDesplazamiento {
            VStack(spacing: 0) { filas; Spacer(minLength: 0) }
        } else {
            ScrollView(.vertical) { filas }
        }
    }

    private var barra: some View {
        HStack {
            Spacer(minLength: 8)
            Enlace(texto: L("Mostrar la carpeta en el Finder")) { NSWorkspace.shared.open(Grabaciones.raiz) }
        }
        .padding(EdgeInsets(top: 6, leading: Diseno.margen, bottom: 7, trailing: Diseno.margen))
        .filete(.top, Diseno.linea)
    }
}
