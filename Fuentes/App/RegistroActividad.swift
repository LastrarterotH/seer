import AppKit

/// Un registro chico, solo en este Mac (`~/Library/Logs/Seer/actividad.log`), para encontrar por qué a veces el menú de Seer
/// en la barra de arriba no responde. Anota cuándo Seer pasa de app de fondo a app con menú y al revés, quién tiene la
/// barra de menús en ese momento, cuándo Seer se activa o se desactiva, cuándo se abre uno de sus menús y si el hilo
/// principal se queda ocupado más de 0,4 s (un menú no se abre hasta que se desocupa). No anota nada de lo que se graba ni
/// nombres de archivos; de otras apps, solo su identificador. Pasa de 512 KB y empieza de nuevo.
@MainActor
enum RegistroActividad {
    private static var empezado = false
    private static let url: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/\(Marca.nombre)/actividad.log")
    private static let formato: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    static func anotar(_ texto: String) {
        let linea = "\(formato.string(from: Date()))  \(texto)\n"
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let a = try? fm.attributesOfItem(atPath: url.path), let n = a[.size] as? Int, n > 512 * 1024 {
            try? fm.removeItem(at: url)
        }
        guard let datos = linea.data(using: .utf8) else { return }
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile()
            h.write(datos)
            try? h.close()
        } else {
            try? datos.write(to: url)
        }
    }

    /// Lo que Seer es ahora: su política, si está activa, qué app está al frente y cuál tiene la barra de menús.
    static func estado() -> String {
        let politica: String
        switch NSApp.activationPolicy() {
        case .regular: politica = "normal"
        case .accessory: politica = "de fondo"
        case .prohibited: politica = "prohibida"
        @unknown default: politica = "otra"
        }
        let ws = NSWorkspace.shared
        let yo = Bundle.main.bundleIdentifier
        func quien(_ a: NSRunningApplication?) -> String {
            guard let a else { return "nadie" }
            return a.bundleIdentifier == yo ? "Seer" : (a.bundleIdentifier ?? "sin identificador")
        }
        let ventanas = NSApp.windows.filter(\.isVisible).count
        return "política \(politica), activa \(NSApp.isActive ? "sí" : "no"), al frente \(quien(ws.frontmostApplication)), "
            + "barra de menús de \(quien(ws.menuBarOwningApplication)), menú propio \(NSApp.mainMenu == nil ? "no" : "sí"), "
            + "ventanas a la vista \(ventanas)"
    }

    static func empezar() {
        guard !empezado else { return }
        empezado = true
        anotar("Seer \(Marca.version) abre. \(estado())")
        let nc = NotificationCenter.default
        nc.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { anotar("Seer se activa. \(estado())") }
        }
        nc.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { anotar("Seer deja de estar activa. \(estado())") }
        }
        nc.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { n in
            MainActor.assumeIsolated {
                guard let menu = n.object as? NSMenu, let barra = NSApp.mainMenu,
                      menu === barra || menu.supermenu === barra else { return }
                anotar("Se abre un menú de la barra: \(menu === barra ? "la barra" : menu.title)")
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil,
                                                          queue: .main) { _ in
            MainActor.assumeIsolated {
                guard NSApp.activationPolicy() == .regular else { return }
                anotar("Cambia la app al frente. \(estado())")
            }
        }
        Vigia.compartido.empezar()
    }
}

/// Mira cada 0,25 s si el hilo principal contesta; si tarda más de 0,4 s, lo anota cuando se desocupa.
private final class Vigia: @unchecked Sendable {
    static let compartido = Vigia()
    private let cola = DispatchQueue(label: "local.grabadora-pantalla.vigia", qos: .utility)
    private let candado = NSLock()
    private var esperando = false
    private var temporizador: DispatchSourceTimer?

    func empezar() {
        let t = DispatchSource.makeTimerSource(queue: cola)
        t.schedule(deadline: .now() + 1, repeating: 0.25)
        t.setEventHandler { [weak self] in self?.latido() }
        t.resume()
        temporizador = t
    }

    private func latido() {
        candado.lock()
        if esperando { candado.unlock(); return }
        esperando = true
        candado.unlock()
        let enviado = DispatchTime.now().uptimeNanoseconds
        DispatchQueue.main.async { [weak self] in
            let demora = Double(DispatchTime.now().uptimeNanoseconds - enviado) / 1e9
            if demora > 0.4 {
                MainActor.assumeIsolated {
                    RegistroActividad.anotar(String(format: "El hilo principal estuvo ocupado %.2f s. ", demora) + RegistroActividad.estado())
                }
            }
            guard let self else { return }
            self.candado.lock(); self.esperando = false; self.candado.unlock()
        }
    }
}
