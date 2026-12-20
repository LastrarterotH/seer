import AppKit

/// Pregunta a GitHub por la última versión de Seer (`urlUltimaVersion`) cuando toca (`tocaBuscarVersion`): al abrir y después
/// cada hora revisa si ya pasó un día. Sin cookies, sin caché y con un tiempo máximo de 20 s. Si no hay internet no insiste:
/// vuelve a intentar en la revisión siguiente. Lo que responde queda en las preferencias, y el panel lo muestra.
@MainActor
final class BuscadorVersiones {
    private let modelo: ModeloApp
    private var temporizador: Timer?
    private var preguntando = false
    private var ultimoIntento: Date?
    private lazy var sesion: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20
        c.timeoutIntervalForResource = 20
        c.httpAdditionalHeaders = ["User-Agent": "\(Marca.nombre)/\(Marca.version)", "Accept": "application/vnd.github+json"]
        return URLSession(configuration: c)
    }()

    init(modelo: ModeloApp) { self.modelo = modelo }

    func empezar() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in MainActor.assumeIsolated { self?.revisar() } }
        temporizador = Timer.scheduledTimer(withTimeInterval: 60 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.revisar() }
        }
    }

    func revisar() {
        let ahora = Date()
        let p = modelo.preferencias
        guard !preguntando,
              tocaBuscarVersion(encendido: p.buscarVersiones, grabando: modelo.grabando, ultima: p.ultimaBusquedaVersion, ahora: ahora)
        else { return }
        // Sin respuesta (sin internet), no más de un intento por hora.
        if let u = ultimoIntento, ahora.timeIntervalSince(u) < 60 * 60 - 5 { return }
        ultimoIntento = ahora
        preguntando = true
        sesion.dataTask(with: urlUltimaVersion) { [weak self] datos, respuesta, _ in
            let ok = (respuesta as? HTTPURLResponse)?.statusCode == 200
            let version = ok ? datos.flatMap(leerUltimaVersion) : nil
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.preguntando = false
                    guard ok else { return }
                    var p = self.modelo.preferencias
                    p.ultimaBusquedaVersion = Date()
                    if let version {
                        p.versionPublicada = version.numero
                        p.paginaVersionPublicada = version.pagina.absoluteString
                    }
                    self.modelo.preferencias = p
                }
            }
        }.resume()
    }
}
