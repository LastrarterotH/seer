import Foundation
import CoreGraphics

/// Lo que se sabe de una ventana para decidir si sale en el video: su id, la app dueña y su capa.
struct VentanaVista: Equatable { var id: UInt32; var bundle: String?; var capa: Int }

/// Qué apps excluir del video y qué ventanas de esas apps dejar visibles.
struct PlanFiltro: Equatable { var excluirApps: [String]; var exceptoVentanas: [UInt32] }

let bundleFinder = "com.apple.finder"

/// Las ventanas que dibujan los íconos del escritorio son del Finder y están bajo la capa normal (la de los íconos,
/// `kCGDesktopIconWindowLevel`). El fondo de pantalla es del Dock, así que no cae aquí.
func esVentanaDeEscritorio(bundle: String?, capa: Int) -> Bool { bundle == bundleFinder && capa < 0 }

/// Las ventanas normales del Finder (capa 0 o más), sin los íconos, ordenadas por id.
func ventanasNormalesDelFinder(_ ventanas: [VentanaVista]) -> [UInt32] {
    ventanas.filter { $0.bundle == bundleFinder && !esVentanaDeEscritorio(bundle: $0.bundle, capa: $0.capa) }.map(\.id).sorted()
}

/// El filtro de la pantalla: siempre se excluyen las apps `propias`. Con `ocultarIconos` se excluye también el Finder
/// y se le devuelven sus ventanas normales, así solo desaparecen las de los íconos. ScreenCaptureKit no permite
/// excluir ventanas sueltas y apps a la vez, y las ventanas de las apps propias nacen durante la grabación.
func planFiltro(_ ventanas: [VentanaVista], propias: [String], ocultarIconos: Bool) -> PlanFiltro {
    guard ocultarIconos else { return PlanFiltro(excluirApps: propias, exceptoVentanas: []) }
    let apps = propias.contains(bundleFinder) ? propias : propias + [bundleFinder]
    return PlanFiltro(excluirApps: apps, exceptoVentanas: ventanasNormalesDelFinder(ventanas))
}

enum Escritorio {
    /// Cada cuánto se miran las ventanas del Finder mientras se graba sin los íconos (segundos). Corto: un menú contextual
    /// o un diálogo del Finder dura poco y no sale en el video hasta que el filtro lo devuelve.
    static let intervaloVigia = 0.15
}

enum TextoEscritorio {
    static let ajuste = L("Ocultar los íconos del escritorio")
    static let nota = L("Solo en el video de la pantalla o de una zona. En tu pantalla se siguen viendo.")
}
