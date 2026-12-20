import Foundation
import CoreGraphics
import CoreImage

// Varios elegidos (Seer 1.5): elegir varios zooms o varias tapas, quitarlos o desactivarlos juntos, y que lo desactivado no
// se aplique al video.

private func eventosVarios() -> Eventos {
    Eventos(anchoPixeles: 1600, altoPixeles: 1000, escala: 1, duracion: 60, pantallaInicio: 0,
            muestras: [MuestraMouse(t: 0, x: 400, y: 300, forma: .flecha), MuestraMouse(t: 60, x: 400, y: 300, forma: .flecha)],
            clics: [])
}

private func zoomVarios(_ a: Double, _ b: Double, activo: Bool = true) -> BloqueZoom {
    var z = BloqueZoom(inicio: a, fin: b, nivel: 2, modo: .fijo(centro: CGPoint(x: 0.3, y: 0.3)), transicion: 0)
    z.activo = activo
    return z
}

private func proyectoVarios() -> Proyecto {
    var p = Proyecto.inicial(eventos: eventosVarios())
    p.zooms = [zoomVarios(2, 5), zoomVarios(10, 14), zoomVarios(20, 22), zoomVarios(30, 35)]
    p.bloquesTapar = [BloqueTapar(inicio: 1, fin: 3, zonas: [zonaTaparNueva]), BloqueTapar(inicio: 8, fin: 9, zonas: [zonaTaparNueva]),
                      BloqueTapar(inicio: 40, fin: 44, zonas: [zonaTaparNueva])]
    return p
}

func pruebasVarios() {
    prueba("uno elegido es el de siempre; dos o más, un grupo ordenado y sin repetir") {
        try igual(seleccionDeGrupo(.zoom, []), nil)
        try igual(seleccionDeGrupo(.zoom, [3]), .zoom(3))
        try igual(seleccionDeGrupo(.tapar, [1]), .tapar(1))
        try igual(seleccionDeGrupo(.zoom, [5, 2, 5]), .grupo(.zoom, [2, 5]))
        try igual(seleccionDeGrupo(.tapar, [2, 0]), .grupo(.tapar, [0, 2]))
        try igual(seleccionDeGrupo(.contenido, [1, 2]), nil)
        try igual(elegidosEn(.grupo(.zoom, [1, 3]), barra: .zoom), [1, 3])
        try igual(elegidosEn(.grupo(.zoom, [1, 3]), barra: .tapar), [])
        try igual(elegidosEn(.tapar(2), barra: .tapar), [2])
        try igual(elegidosEn(.pedazo(0), barra: .zoom), [])
    }

    prueba("⇧ + clic suma o saca un bloque de lo elegido") {
        var s = alternarEnSeleccion(.zoom(1), barra: .zoom, 3)
        try igual(s, .grupo(.zoom, [1, 3]))
        s = alternarEnSeleccion(s, barra: .zoom, 0)
        try igual(s, .grupo(.zoom, [0, 1, 3]))
        s = alternarEnSeleccion(s, barra: .zoom, 1)
        try igual(s, .grupo(.zoom, [0, 3]))
        s = alternarEnSeleccion(s, barra: .zoom, 0)
        try igual(s, .zoom(3))
        try igual(alternarEnSeleccion(s, barra: .zoom, 3), nil)
        // Lo elegido en otra barra no se suma: empieza de nuevo en esta.
        try igual(alternarEnSeleccion(.tapar(0), barra: .zoom, 2), .zoom(2))
    }

    prueba("el recuadro arrastrado elige lo que toca, en cualquier sentido; con ⇧ suma") {
        let b: [(inicio: Double, fin: Double)] = [(2, 5), (10, 14), (20, 22), (30, 35)]
        try igual(bloquesEnFranja(b, desde: 4, hasta: 21), [0, 1, 2])
        try igual(bloquesEnFranja(b, desde: 21, hasta: 4), [0, 1, 2])
        try igual(bloquesEnFranja(b, desde: 5, hasta: 10), [0, 1])         // tocar un borde cuenta
        try igual(bloquesEnFranja(b, desde: 6, hasta: 9), [])
        try igual(bloquesEnFranja(b, desde: 11, hasta: 12), [1])
        try igual(seleccionPorFranja(.zoom(3), barra: .zoom, bloques: b, desde: 4, hasta: 11, sumar: false), .grupo(.zoom, [0, 1]))
        try igual(seleccionPorFranja(.zoom(3), barra: .zoom, bloques: b, desde: 4, hasta: 11, sumar: true), .grupo(.zoom, [0, 1, 3]))
        try igual(seleccionPorFranja(.zoom(3), barra: .zoom, bloques: b, desde: 6, hasta: 9, sumar: false), nil)
        // Un bloque que no se ve (en un corte) no lo toca ningún recuadro.
        let invisible: [(inicio: Double, fin: Double)] = [(.infinity, -.infinity), (10, 14)]
        try igual(bloquesEnFranja(invisible, desde: 0, hasta: 100), [1])
    }

    prueba("un grupo sigue valiendo con los bloques que quedan") {
        var p = proyectoVarios()
        try igual(seleccionValida(.grupo(.zoom, [0, 2]), proyecto: p), .grupo(.zoom, [0, 2]))
        p.zooms.removeLast(2)
        try igual(seleccionValida(.grupo(.zoom, [0, 2, 3]), proyecto: p), .zoom(0))
        try igual(seleccionValida(.grupo(.tapar, [5, 6]), proyecto: p), nil)
        // Mover el cabezal no suelta un grupo.
        try igual(seleccionTrasMoverCabezal(.grupo(.zoom, [0, 1]), cabezal: 50, proyecto: proyectoVarios(), fps: 30),
                  .grupo(.zoom, [0, 1]))
    }

    prueba("⌫ con varios los quita; las flechas piden elegir uno") {
        try igual(ordenTecla(.quitar, seleccion: .grupo(.zoom, [0, 2]), rango: nil), .quitarVarios(.zoom, [0, 2]))
        try igual(ordenTecla(.quitar, seleccion: .grupo(.tapar, [1, 2]), rango: nil), .quitarVarios(.tapar, [1, 2]))
        try igual(ordenTecla(.moverElegido(1), seleccion: .grupo(.zoom, [0, 2]), rango: nil), .aviso(.unoALaVez))
    }

    prueba("quitar varios saca justo esos y dice cuántos") {
        var p = proyectoVarios()
        try igual(p.quitarVarios(.zoom, [3, 0, 9, 0]), 2)
        try igual(p.zooms.map(\.inicio), [10, 20])
        try igual(p.quitarVarios(.tapar, [0, 2]), 2)
        try igual(p.bloquesTapar.map(\.inicio), [8])
        try igual(p.quitarVarios(.tapar, [0]), 1)
        try igual(p.tapar, nil)                                      // sin tapas, la clave no va
        try igual(p.quitarVarios(.camara, [0]), 0)
    }

    prueba("activar y desactivar varios, y saber si todos están desactivados") {
        var p = proyectoVarios()
        try igual(p.todosDesactivados(.zoom, [0, 1]), false)
        try igual(p.fijarActivos(.zoom, [0, 1], false), 2)
        try igual(p.zooms.map(\.activo), [false, false, true, true])
        try igual(p.todosDesactivados(.zoom, [0, 1]), true)
        try igual(p.todosDesactivados(.zoom, [0, 2]), false)
        try igual(p.fijarActivos(.zoom, [0, 2], false), 1)          // el 0 ya estaba: cambia uno
        try igual(p.fijarActivos(.tapar, [1], false), 1)
        try igual(p.bloquesTapar.map(\.activo), [true, false, true])
        try igual(p.todosDesactivados(.tapar, []), false)
    }

    prueba("lo desactivado se guarda; un proyecto sin desactivados se escribe igual que antes") {
        let z = zoomVarios(1, 2)
        let json = String(data: try JSONEncoder().encode(z), encoding: .utf8) ?? ""
        try esperar(!json.contains("activo"), json)
        let apagado = zoomVarios(1, 2, activo: false)
        try igual(try JSONDecoder().decode(BloqueZoom.self, from: JSONEncoder().encode(apagado)).activo, false)
        try igual(try JSONDecoder().decode(BloqueZoom.self, from: JSONEncoder().encode(z)), z)
        let viejo = #"{"inicio":1,"fin":2,"nivel":2,"modo":{"sigueMouse":{}}}"#.data(using: .utf8)!
        try igual(try JSONDecoder().decode(BloqueZoom.self, from: viejo).activo, true)
        var t = BloqueTapar(inicio: 1, fin: 2, zonas: [zonaTaparNueva])
        let jsonTapa = String(data: try JSONEncoder().encode(t), encoding: .utf8) ?? ""
        try esperar(!jsonTapa.contains("activo"))
        t.activo = false
        try igual(try JSONDecoder().decode(BloqueTapar.self, from: JSONEncoder().encode(t)), t)
    }

    prueba("un zoom o una tapa desactivados no se aplican al video") {
        let carpeta = URL(fileURLWithPath: NSTemporaryDirectory())
        let ev = eventosVarios()
        // Una pantalla con mitad izquierda negra y derecha blanca: el zoom fijo en (0,3; 0,3) cambia el cuadro.
        let pantalla = CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: 800, height: 1000))
            .composited(over: CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: 1600, height: 1000)))
        func cuadro(_ zooms: [BloqueZoom], tapas: [BloqueTapar] = []) throws -> [UInt8] {
            var p = Proyecto.inicial(eventos: ev)
            p.zooms = zooms
            p.bloquesTapar = tapas
            p.estilo.cursor.oculto = true
            p.salida = Salida(ancho: 384, alto: 216, fps: 30, codec: .h264)
            let m = try Motor(proyecto: p, eventos: ev, carpeta: carpeta)
            let img = m.cuadro(en: 3, pantalla: pantalla, camara: nil)
            var px = [UInt8](repeating: 0, count: 384 * 216 * 4)
            Motor.contexto().render(img, toBitmap: &px, rowBytes: 384 * 4, bounds: img.extent, format: .RGBA8,
                                    colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
            return px
        }
        let sin = try cuadro([])
        let conZoom = try cuadro([zoomVarios(2, 5)]), zoomApagado = try cuadro([zoomVarios(2, 5, activo: false)])
        try esperar(conZoom != sin, "el zoom activo no cambió el cuadro")
        try esperar(zoomApagado == sin, "el zoom desactivado cambió el cuadro")
        var tapa = BloqueTapar(inicio: 2, fin: 5, zonas: [CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2)], estilo: .solido)
        let tapado = try cuadro([], tapas: [tapa])
        try esperar(tapado != sin, "la tapa activa no tapó")
        tapa.activo = false
        let tapaApagada = try cuadro([], tapas: [tapa])
        try esperar(tapaApagada == sin, "la tapa desactivada tapó")
        try igual(tapasActivas([tapa], en: 3).count, 0)
    }

    prueba("la fila de varios elegidos y la de uno desactivado") {
        var p = proyectoVarios()
        let mapa = MapaTiempo(contenido: p.contenido, duracion: 60)
        guard case .grupo(let f) = contenidoFila(proyecto: p, seleccion: .grupo(.zoom, [0, 1, 3]), rango: nil, mapa: mapa)
        else { throw Falla(description: "no es la fila de varios") }
        try igual(f.titulo, "3 zooms elegidos")
        try igual(f.todosDesactivados, false)
        try igual(f.indices, [0, 1, 3])
        p.fijarActivos(.tapar, [0, 2], false)
        guard case .grupo(let g) = contenidoFila(proyecto: p, seleccion: .grupo(.tapar, [0, 2]), rango: nil, mapa: mapa)
        else { throw Falla(description: "no es la fila de varias") }
        try igual(g.titulo, "2 tapas elegidas")
        try igual(g.todosDesactivados, true)
        p.fijarActivos(.zoom, [1], false)
        guard case .zoom(let z) = contenidoFila(proyecto: p, seleccion: .zoom(1), rango: nil, mapa: mapa)
        else { throw Falla(description: "no es la fila de un zoom") }
        try igual(z.activo, false)
        try igual(z.ayuda, "Zoom desactivado: no se aplica al video")
    }

    prueba("los textos de varios") {
        try igual(textoVariosQuitados(.zoom, 3), "3 zooms quitados")
        try igual(textoVariosQuitados(.tapar, 2), "2 tapas quitadas")
        try igual(textoVariosQuitados(.tapar, 1), "Tapa quitada")
        try igual(textoActivados(.zoom, 1, false), "Zoom desactivado: no se aplica al video")
        try igual(textoActivados(.tapar, 1, false), "Tapa desactivada: no tapa nada")
        try igual(textoActivados(.tapar, 1, true), "Tapa activada")
        try igual(textoActivados(.zoom, 4, true), "4 zooms activados")
        try igual(textoActivados(.tapar, 2, false), "2 tapas desactivadas")
        try igual(itemActivar(.zoom, 1, todosDesactivados: false), "Desactivar zoom")
        try igual(itemActivar(.tapar, 3, todosDesactivados: true), "Activar 3 tapas")
        try igual(itemQuitarVarios(.zoom, 3), "Quitar 3 zooms")
        try igual(texto(.unoALaVez), "Con varios elegidos, ⌫ los quita; para moverlos, elige uno")
    }
}
