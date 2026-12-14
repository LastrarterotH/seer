import Foundation

/// true si `a` y `b` son el mismo archivo en disco (aunque la ruta se escriba distinto); false si alguno no existe.
func mismoArchivo(_ a: URL, _ b: URL) -> Bool {
    guard let ia = try? a.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier,
          let ib = try? b.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
    else { return false }
    return ia.isEqual(ib)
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
