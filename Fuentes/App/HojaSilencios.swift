import SwiftUI
import AppKit
import Observation

// Acortar silencios (1.5): el botón de la cabecera de Contenido y su hoja. La medición y las cuentas viven en Silencios.swift.

/// Las pausas de la voz para cada largo mínimo de `largosSilencios`; nil mientras se mide. Mide fuera del hilo principal:
/// pide los picos de cada archivo de la voz a la caché de ondas (casi siempre ya están, por la barra Audio).
@MainActor @Observable
final class MedicionSilencios {
    private(set) var porLargo: [Double: PausasVoz]?
    /// Algún archivo de la voz no se alcanzó a leer: lo que falta se tomaría por silencio, así que no se acorta nada.
    private(set) var incompleta = false

    func medir(_ m: ModeloEditor) {
        let ondas = m.ondas, eventos = m.eventos, duracion = m.eventos.duracion, carpeta = m.carpeta
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let archivos = archivosDeCarril(.voz, eventos: eventos).map(\.archivo)
            // Los que falten se piden; lo que no se pueda leer no avisa nunca, por eso la espera tiene tope.
            let grupo = DispatchGroup()
            for a in archivos where ondas.picos(a) == nil {
                grupo.enter()
                let una = UnaVez { grupo.leave() }
                ondas.pedir(a) { _ in una.correr() }
                DispatchQueue.global().asyncAfter(deadline: .now() + 60) { una.correr() }
            }
            grupo.wait()
            let faltan = archivos.contains { a in
                ondas.picos(a) == nil && FileManager.default.fileExists(atPath: carpeta.appendingPathComponent(a).path)
            }
            let fuentes = fuentesDeOnda(.voz, eventos: eventos, picosDe: ondas.picos)
            var r: [Double: PausasVoz] = [:]
            for l in largosSilencios { r[l] = pausasDeVoz(fuentes, duracion: duracion, minimo: l) }
            let listo = r
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.incompleta = faltan; self?.porLargo = listo } }
        }
    }
}

/// Un cierre que corre una sola vez aunque lo llamen dos (el aviso de la caché y el tope de espera).
private final class UnaVez: @unchecked Sendable {
    private let candado = NSLock()
    private var hecho = false
    private let bloque: () -> Void
    init(_ bloque: @escaping () -> Void) { self.bloque = bloque }
    func correr() {
        candado.lock()
        let ya = hecho
        hecho = true
        candado.unlock()
        if !ya { bloque() }
    }
}

/// La hoja: qué hacer (Acelerar ×4 o Cortar), desde qué largo, lo que va a pasar, y Cancelar o Acortar.
struct HojaSilencios: View {
    let modelo: ModeloEditor
    let medicion: MedicionSilencios
    let alCerrar: () -> Void
    @State private var accion = AccionSilencios.acelerar
    @State private var minimo = largosSilencios[1]

    private var pausas: PausasVoz? { medicion.porLargo?[minimo] }
    private var prevision: PrevisionSilencios? {
        pausas.map { previsionSilencios(modelo.proyecto, $0, accion, duracion: modelo.eventos.duracion, fps: modelo.fps) }
    }

    var body: some View {
        let prevision = prevision
        let vaciaria = accion == .cortar && prevision.map(silenciosVaciarian) == true
        let sePuede = !medicion.incompleta && (pausas.map { !$0.sinVoz } ?? false) && (prevision?.pausas ?? 0) > 0 && !vaciaria
        VStack(alignment: .leading, spacing: 0) {
            Text(tituloSilencios).font(.system(size: 17, weight: .semibold)).tracking(-0.015 * 17)
            Text(subtituloSilencios).font(.system(size: 12.5)).foregroundStyle(PaletaEditor.gris.color).padding(.top, 2)
            VStack(spacing: 0) {
                fila(L("Qué hacer"), AccionSilencios.allCases.map { a in
                    Segmentos.Opcion(titulo: nombreAccionSilencios(a), encendida: accion == a) { accion = a }
                })
                fila(L("Pausas de más de"), largosSilencios.map { l in
                    Segmentos.Opcion(titulo: nombreLargoSilencios(l), encendida: minimo == l) { minimo = l }
                })
            }
            .overlay(alignment: .top) { Rectangle().fill(PaletaEditor.linea.color).frame(height: 1) }
            .padding(.top, 12)
            // Lugar para dos líneas desde el comienzo: la hoja se mide una vez, con "Midiendo tu voz…".
            Text(lineaPrevisionSilencios(pausas, prevision, minimo: minimo, incompleta: medicion.incompleta))
                .font(.system(size: 12.5).monospacedDigit())
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 36, alignment: .topLeading)
                .padding(.top, 12)
            Text(notaSilencios)
                .font(.system(size: 11.5)).foregroundStyle(PaletaEditor.gris.color)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button(action: alCerrar) {
                    Text(L("Cancelar"))
                        .font(.system(size: 12.5, weight: .medium))
                        .padding(.horizontal, 12).frame(height: 28)
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(PaletaEditor.linea.color, lineWidth: 1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                Button { acortar() } label: {
                    Text(L("Acortar"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(PaletaEditor.ventana.color)
                        .frame(minWidth: 96).frame(height: 28)
                        .background(RoundedRectangle(cornerRadius: 7).fill(PaletaEditor.texto.color))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
                .disabled(!sePuede)
                .opacity(sePuede ? 1 : 0.4)
            }
            .padding(.top, 18)
        }
        .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 20)
        .frame(width: 430, alignment: .leading)
    }

    private func fila(_ rotulo: String, _ opciones: [Segmentos.Opcion]) -> some View {
        HStack {
            Text(rotulo).font(.system(size: 13))
            Spacer(minLength: 0)
            Segmentos(opciones: opciones, holgado: true)
        }
        .frame(height: 44)
        .overlay(alignment: .bottom) { Rectangle().fill(PaletaEditor.linea.color).frame(height: 1) }
    }

    /// Un solo paso de deshacer. Lo elegido se suelta: los pedazos cambian de número.
    private func acortar() {
        guard let pausas, let prevision, !pausas.sinVoz, prevision.pausas > 0, !medicion.incompleta,
              !(accion == .cortar && silenciosVaciarian(prevision)) else { return }
        let fps = modelo.fps, accion = accion
        modelo.cambiar { $0.acortarSilencios(pausas.pausas, accion, fps: fps) }
        modelo.seleccion = nil
        modelo.rango = nil
        modelo.avisar(.silenciosAcortados(avisoSilencios(prevision, accion)))
        alCerrar()
    }
}

/// Abre la hoja sobre la ventana del editor y pausa la reproducción. Esc o Cancelar la cierran.
@MainActor
func abrirHojaSilencios(en w: NSWindow, modelo m: ModeloEditor) {
    guard w.attachedSheet == nil else { return }
    m.reproductor?.pausar()
    let medicion = MedicionSilencios()
    medicion.medir(m)
    let hoja = NSWindow(contentRect: .zero, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
    let cerrar = { [weak w, weak hoja] in
        guard let w, let hoja else { return }
        w.endSheet(hoja)
    }
    let contenido = NSHostingView(rootView: HojaSilencios(modelo: m, medicion: medicion, alCerrar: cerrar).ignoresSafeArea())
    let tamano = contenido.fittingSize
    contenido.sizingOptions = []
    hoja.titlebarAppearsTransparent = true
    hoja.titleVisibility = .hidden
    hoja.appearance = NSAppearance(named: .aqua)
    hoja.backgroundColor = PaletaEditor.ventana.ns
    hoja.isReleasedWhenClosed = false
    hoja.contentView = contenido
    hoja.setContentSize(tamano)
    w.beginSheet(hoja)
}

// MARK: La cabecera de Contenido

/// La cabecera de la barra Contenido: "Contenido", "Cortes y velocidad" y, debajo, el botón chico "Acortar silencios". Sin
/// voz grabada, el botón queda apagado y su ayuda dice por qué.
@MainActor
final class CabeceraContenido: NSView {
    private let modelo: ModeloEditor
    private let boton: BotonCabecera

    init(modelo: ModeloEditor) {
        self.modelo = modelo
        boton = BotonCabecera(titulo: tituloSilencios)
        super.init(frame: .zero)
        addSubview(boton)
        let hayVoz = !archivosDeCarril(.voz, eventos: modelo.eventos).isEmpty
        boton.activo = hayVoz
        boton.toolTip = hayVoz ? ayudaBotonSilencios : ayudaSinVozSilencios
        boton.alPulsar = { [weak self] in
            guard let self, let w = self.window else { return }
            abrirHojaSilencios(en: w, modelo: self.modelo)
        }
    }

    required init?(coder: NSCoder) { fatalError("no se usa") }

    override var isFlipped: Bool { true }

    /// Tres filas en los 68 pt de la barra: el título (centro en 15), el subtítulo (en 31) y el botón (de 39 a 59).
    override func layout() {
        super.layout()
        boton.frame = NSRect(x: 24, y: 39, width: boton.anchoJusto, height: BotonCabecera.alto)
    }

    override func draw(_ r: NSRect) {
        escribir(L("Contenido"), x: 24, centroY: 15, NSFont.systemFont(ofSize: 13, weight: .semibold), PaletaEditor.texto.ns)
        escribir(L("Cortes y velocidad"), x: 24, centroY: 31, NSFont.systemFont(ofSize: 11.5), PaletaEditor.gris.ns)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// Un clic fuera del botón no sube a la línea de tiempo: solo devuelve el teclado a la vista raíz.
    override func mouseDown(with e: NSEvent) { devolverTeclado(desde: self) }
}

/// Un botón chico de cabecera: filete de 1 pt, esquinas de 6 pt y texto de 11,5. Apagado se ve al 40 %.
@MainActor
final class BotonCabecera: NSView {
    static let alto: CGFloat = 20
    var titulo: String { didSet { if titulo != oldValue { setAccessibilityLabel(titulo); needsDisplay = true } } }
    var activo = true { didSet { needsDisplay = true } }
    var alPulsar: (() -> Void)?
    private var apretado = false { didSet { needsDisplay = true } }

    init(titulo: String) {
        self.titulo = titulo
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(titulo)
    }

    required init?(coder: NSCoder) { fatalError("no se usa") }

    override var isFlipped: Bool { true }
    var anchoJusto: CGFloat { (anchoDeTexto(titulo, NSFont.systemFont(ofSize: 11.5, weight: .medium)) + 20).rounded(.up) }
    override func accessibilityPerformPress() -> Bool { pulsar(); return true }
    override func isAccessibilityEnabled() -> Bool { activo }

    override func draw(_ r: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.setAlpha(activo ? 1 : 0.4)
        let marco = bounds.insetBy(dx: 0.5, dy: 0.5)
        ctx.addPath(CGPath(roundedRect: marco, cornerWidth: 6, cornerHeight: 6, transform: nil))
        ctx.setFillColor(apretado ? PaletaEditor.hover.cg : PaletaEditor.ventana.cg)
        ctx.setStrokeColor(PaletaEditor.linea.cg)
        ctx.setLineWidth(1)
        ctx.drawPath(using: .fillStroke)
        escribir(titulo, x: 10, centroY: bounds.midY, NSFont.systemFont(ofSize: 11.5, weight: .medium), PaletaEditor.texto.ns)
        ctx.restoreGState()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) { if activo { apretado = true } }
    override func mouseUp(with e: NSEvent) {
        guard apretado else { return }
        apretado = false
        if bounds.contains(convert(e.locationInWindow, from: nil)) { pulsar() }
    }
    private func pulsar() { if activo { alPulsar?() } }
}
