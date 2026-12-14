import Foundation

/// true si `a` y `b` son el mismo archivo en disco (aunque la ruta se escriba distinto); false si alguno no existe.
func mismoArchivo(_ a: URL, _ b: URL) -> Bool {
    guard let ia = identidadDeArchivo(a), let ib = identidadDeArchivo(b) else { return false }
    return ia.isEqual(ib)
}

/// La identidad del archivo en disco ahora. Una `URL` guarda en caché sus valores de recurso: sin una copia nueva, un
/// paquete movido o borrado seguiría dando la identidad de antes.
func identidadDeArchivo(_ url: URL) -> (any NSObjectProtocol)? {
    let fresca = URL(fileURLWithPath: url.path)
    return (try? fresca.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier) as? any NSObjectProtocol
}

/// Qué hacer cuando el sistema pide abrir un `.seer` (doble clic, arrastrar al ícono).
enum AperturaProyecto: Equatable {
    case abrir
    case traerAlFrente(URL)
    case grabandose
    case noEsProyecto
}

/// `grabando`: la carpeta que esta app graba ahora, si hay una. `abiertas`: las carpetas con editor abierto.
func decidirApertura(_ url: URL, grabando: URL?, abiertas: [URL]) -> AperturaProyecto {
    let fm = FileManager.default
    guard Grabaciones.esProyecto(url),
          fm.fileExists(atPath: url.appendingPathComponent("pantalla.mov").path)
            || fm.fileExists(atPath: url.appendingPathComponent("eventos.diario").path)
    else { return .noEsProyecto }
    if let grabando, mismoArchivo(grabando, url) { return .grabandose }
    if Grabaciones.enUso(url) { return .grabandose }
    if let abierta = abiertas.first(where: { mismoArchivo($0, url) }) { return .traerAlFrente(abierta) }
    return .abrir
}

/// La grabación de `lista` que es el paquete `url`, aunque su ruta se escriba distinto (otra carpeta, enlaces, `..`).
func grabacionConocida(_ url: URL, entre lista: [Grabacion]) -> Grabacion? {
    lista.first { mismoArchivo($0.carpeta, url) }
}
