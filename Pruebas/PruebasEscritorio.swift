import Foundation
import CoreGraphics

func pruebasEscritorio() {
    let iconos = Int(CGWindowLevelForKey(.desktopIconWindow))
    let finder = "com.apple.finder"

    prueba("esVentanaDeEscritorio: solo las del Finder bajo la capa normal") {
        try esperar(esVentanaDeEscritorio(bundle: finder, capa: iconos))
        try esperar(!esVentanaDeEscritorio(bundle: finder, capa: 0))
        try esperar(!esVentanaDeEscritorio(bundle: "com.apple.dock", capa: iconos))
        try esperar(!esVentanaDeEscritorio(bundle: nil, capa: iconos))
    }

    prueba("planFiltro: oculta los íconos excluyendo el Finder y devolviendo sus ventanas normales") {
        let v = [VentanaVista(id: 1, bundle: finder, capa: iconos), VentanaVista(id: 7, bundle: finder, capa: 0),
                 VentanaVista(id: 8, bundle: finder, capa: 3), VentanaVista(id: 9, bundle: "com.apple.Safari", capa: 0)]
        try igual(planFiltro(v, propias: ["a"], ocultarIconos: true), PlanFiltro(excluirApps: ["a", finder], exceptoVentanas: [7, 8]))
        try igual(planFiltro(v, propias: ["a"], ocultarIconos: false), PlanFiltro(excluirApps: ["a"], exceptoVentanas: []))
    }

    prueba("planFiltro: sin ventanas del Finder o con el Finder ya excluido no repite la app") {
        try igual(planFiltro([], propias: ["a"], ocultarIconos: true), PlanFiltro(excluirApps: ["a", finder], exceptoVentanas: []))
        try igual(planFiltro([], propias: [finder], ocultarIconos: true), PlanFiltro(excluirApps: [finder], exceptoVentanas: []))
    }

    prueba("ventanasDelFinder: el conjunto de ids normales cambia al abrir o cerrar una ventana") {
        let a = [VentanaVista(id: 1, bundle: finder, capa: iconos), VentanaVista(id: 7, bundle: finder, capa: 0)]
        let b = a + [VentanaVista(id: 8, bundle: finder, capa: 0), VentanaVista(id: 9, bundle: "com.apple.Safari", capa: 0)]
        try igual(ventanasNormalesDelFinder(a), [7])
        try igual(ventanasNormalesDelFinder(b), [7, 8])
        try esperar(ventanasNormalesDelFinder(a) != ventanasNormalesDelFinder(b))
        try igual(ventanasNormalesDelFinder(b.reversed()), [7, 8])
    }
}
