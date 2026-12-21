import Foundation

/// El contenido de muestra de la etapa 2 (duración 125) y su vista con todo a la vista a 8 pt por segundo.
private let pedazosMuestra: [Pedazo] = [
    Pedazo(inicio: 0, fin: 18), Pedazo(inicio: 18, fin: 26, cortado: true), Pedazo(inicio: 26, fin: 48),
    Pedazo(inicio: 48, fin: 62, velocidad: 2), Pedazo(inicio: 62, fin: 95),
    Pedazo(inicio: 95, fin: 103, velocidad: 4), Pedazo(inicio: 103, fin: 125),
]
private let vistaMuestra = VistaLinea(t0: 0, pps: 8, ancho: 1028)

private func eventosConMarcadores(_ ms: [Marcador]?) -> Eventos {
    var e = Eventos(anchoPixeles: 1, altoPixeles: 1, escala: 1, duracion: 125, pantallaInicio: 0, muestras: [], clics: [])
    e.marcadores = ms
    return e
}

func pruebasLinea() {
    prueba("marcadoresVisibles quita los borrados y ordena por tiempo") {
        let e = eventosConMarcadores([Marcador(id: 2, t: 8), Marcador(id: 1, t: 3), Marcador(id: 3, t: 5)])
        var p = Proyecto.inicial(eventos: e)
        p.marcadoresBorrados = [3]
        try igual(marcadoresVisibles(e, p), [Marcador(id: 1, t: 3), Marcador(id: 2, t: 8)])
        try igual(marcadoresVisibles(eventosConMarcadores(nil), p), [])
    }
    prueba("marcadoresVisibles usa tiempo de grabación: uno dentro de un corte o de un tramo acelerado va en su x") {
        // pedazosMuestra: corte en 18..26, ×2 en 48..62. La línea del editor está en tiempo de grabación.
        let e = eventosConMarcadores([Marcador(id: 1, t: 20), Marcador(id: 2, t: 55)])
        var p = Proyecto.inicial(eventos: e)
        p.contenido = pedazosMuestra
        let vis = marcadoresVisibles(e, p)
        try igual(vis.map(\.id), [1, 2])
        try igual(vistaMuestra.x(vis[0].t), 14 + 20 * 8)
        try igual(vistaMuestra.x(vis[1].t), 14 + 55 * 8)
        try igual(golpeMarcador(x: 14 + 20 * 8, marcadores: vis, vista: vistaMuestra)?.id, 1)
        try igual(golpeMarcador(x: 14 + 55 * 8, marcadores: vis, vista: vistaMuestra)?.id, 2)
    }
    prueba("golpeMarcador: de 4 pt antes a 9 pt después del asta (cubre el banderín); da el asta más cercana") {
        let v = VistaLinea(t0: 0.14, pps: 100, ancho: 1000)         // x(1) = 14 + 86 = 100, x(1,08) = 108
        let m = [Marcador(id: 1, t: 1), Marcador(id: 2, t: 1.08)]
        try igual(golpeMarcador(x: 103, marcadores: m, vista: v)?.id, 1)
        try igual(golpeMarcador(x: 105, marcadores: m, vista: v)?.id, 2)
        try igual(golpeMarcador(x: 114.5, marcadores: m, vista: v)?.id, 2)     // sobre el banderín del segundo
        try igual(golpeMarcador(x: 117, marcadores: m, vista: v)?.id, 2)       // la punta del banderín, con margen
        try igual(golpeMarcador(x: 117.5, marcadores: m, vista: v), nil)
        try igual(golpeMarcador(x: 130, marcadores: m, vista: v), nil)
        try igual(golpeMarcador(x: 96, marcadores: m, vista: v)?.id, 1)
        try igual(golpeMarcador(x: 95.5, marcadores: m, vista: v), nil)
        try igual(golpeMarcador(x: 100, marcadores: [], vista: v), nil)
        // Uno solo: todo su banderín (de x + 1 a x + 8) cuenta.
        let solo = [Marcador(id: 7, t: 1)]
        for x in stride(from: 101.0, through: 108, by: 0.5) { try igual(golpeMarcador(x: x, marcadores: solo, vista: v)?.id, 7) }
    }
    prueba("rótulo de la cámara") {
        let siete: (String) -> Double = { Double($0.count) * 7 }
        try igual(rotuloCamara(.esquina(.inferiorDerecha), ancho: 200, anchoDe: siete), "Esquina inferior der.")
        try igual(rotuloCamara(.esquina(.inferiorDerecha), ancho: 80, anchoDe: siete), "Esquina")
        try igual(rotuloCamara(.esquina(.inferiorDerecha), ancho: 40, anchoDe: siete), nil)
        try igual(rotuloCamara(.grande, ancho: 80, anchoDe: siete), "Grande")
        try igual(rotuloCamara(.oculta, ancho: 80, anchoDe: siete), "Oculta")
    }

    prueba("zona de la línea") {
        try igual(zonaLinea(y: 10, altosBarras: [68]), .regla)
        try igual(zonaLinea(y: 30, altosBarras: [68]), .barra(0))
        try igual(zonaLinea(y: 96, altosBarras: [68]), .nada)
        try igual(zonaLinea(y: 100, altosBarras: [68, 54]), .barra(1))
        try igual(zonaLinea(y: 27.9, altosBarras: [68]), .regla)
        try igual(zonaLinea(y: 28, altosBarras: [68]), .barra(0))
        try igual(zonaLinea(y: -1, altosBarras: [68]), .nada)
    }

    prueba("golpe sobre los pedazos") {
        func golpe(_ x: Double) -> GolpeBarra { golpePedazos(x: x, pedazos: pedazosMuestra, vista: vistaMuestra) }
        try igual(golpe(160), .limite(0))              // el borde de 18 s está en x 158
        try igual(golpe(15), .recorteInicio)
        try igual(golpe(1013), .recorteFinal)
        try igual(golpe(254), .pedazo(2))              // 30 s
        try igual(golpe(100), .pedazo(0))              // 10,75 s
        try igual(golpe(1100), .nada)
        try igual(golpe(2), .nada)
        // Dos bordes a menos de 6 pt: gana el más cercano.
        let juntos = [Pedazo(inicio: 0, fin: 10), Pedazo(inicio: 10, fin: 10.5), Pedazo(inicio: 10.5, fin: 20)]
        let v = VistaLinea(t0: 0, pps: 8, ancho: 1028)         // bordes en x 94 y 98
        try igual(golpePedazos(x: 95, pedazos: juntos, vista: v), .limite(0))
        try igual(golpePedazos(x: 97, pedazos: juntos, vista: v), .limite(1))
        // Sin pedazos no hay nada que golpear.
        try igual(golpePedazos(x: 100, pedazos: [], vista: v), .nada)
    }

    prueba("pedazo y rango bajo el puntero") {
        // El borde de 18 s está en x 158: pegado a él, el pedazo sigue siendo el de la derecha (golpe sin umbral).
        try igual(pedazoBajo(x: 160, pedazos: pedazosMuestra, vista: vistaMuestra), 1)
        try igual(pedazoBajo(x: 156, pedazos: pedazosMuestra, vista: vistaMuestra), 0)
        try igual(pedazoBajo(x: 254, pedazos: pedazosMuestra, vista: vistaMuestra), 2)
        try igual(pedazoBajo(x: 1100, pedazos: pedazosMuestra, vista: vistaMuestra), nil)
        try igual(pedazoBajo(x: 2, pedazos: pedazosMuestra, vista: vistaMuestra), nil)
        try igual(pedazoBajo(x: 100, pedazos: [], vista: vistaMuestra), nil)
        // Rango de 43,2 a 45,6 s: x 358,6 a 377,8.
        try esperar(rangoBajo(x: 360, inicio: 43.2, fin: 45.6, vista: vistaMuestra))
        try esperar(!rangoBajo(x: 350, inicio: 43.2, fin: 45.6, vista: vistaMuestra))
        try esperar(!rangoBajo(x: 380, inicio: 43.2, fin: 45.6, vista: vistaMuestra))
        try esperar(rangoBajo(x: vistaMuestra.x(43.2), inicio: 43.2, fin: 45.6, vista: vistaMuestra))
    }

    prueba("tiempo bajo el puntero") {
        func t(_ x: Double) -> Double? { tiempoBajoPuntero(x: x, vista: vistaMuestra, duracion: 125, fps: 60) }
        try cerca(t(266) ?? -1, 31.5, 1e-12)
        try cerca(t(266.1) ?? -1, 1891.0 / 60, 1e-12)
        try igual(t(5), nil)
        try igual(t(1020), nil)
        try cerca(t(14) ?? -1, 0, 1e-12)
        try cerca(t(1014) ?? -1, 125, 1e-12)
    }

    prueba("porción visible") {
        try igual(porcionVisible(vistaMuestra, duracion: 125) == nil, true)
        let p = porcionVisible(VistaLinea(t0: 30, pps: 16, ancho: 1028), duracion: 125)
        try cerca(p?.x ?? -1, 254, 1e-9)
        try cerca(p?.ancho ?? -1, 500, 1e-9)
    }

    prueba("cabezal con flechas") {
        try cerca(moverCabezal(44.5, .cuadros(1), fps: 60, duracion: 125) ?? -1, 44.5 + 1.0 / 60, 1e-12)
        try cerca(moverCabezal(0, .cuadros(-1), fps: 60, duracion: 125) ?? -1, 0, 1e-12)
        try cerca(moverCabezal(124.5, .segundos(1), fps: 60, duracion: 125) ?? -1, 125, 1e-12)
        try cerca(moverCabezal(44.504, .cuadros(0), fps: 60, duracion: 125) ?? -1, 44.5, 1e-12)
        try cerca(moverCabezal(44.5, .segundos(-1), fps: 60, duracion: 125) ?? -1, 43.5, 1e-12)
        try igual(moverCabezal(44.5, .dividir, fps: 60, duracion: 125), nil)
    }

    prueba("cabezal bajo el puntero: el mismo tiempo que t(x), con la lupa y el desplazamiento") {
        // Con la lupa a distintos aumentos y con desplazamiento, el cabezal que fija un clic en x es el cuadro de vista.t(x).
        let duracion = 125.0
        var v = VistaLinea(t0: 0, pps: 1, ancho: 1028)
        v.pps = v.ppsAjuste(duracion: duracion)
        for paso in [0, 1, 2, 3, 5, 7, 9] {
            v.lupa(pow(VistaLinea.factor, Double(paso == 0 ? 0 : 1)), ancla: 40 + Double(paso), duracion: duracion, fps: 60)
            v.desplazar(puntos: 37.5, duracion: duracion, fps: 60)
            for x in stride(from: 14.0, through: 1014.0, by: 97.3) {
                let esperado = min(max((v.t(x) * 60).rounded() / 60, 0), duracion)
                try cerca(tiempoCabezalEn(x: x, vista: v, duracion: duracion, fps: 60), esperado, 1e-12)
                if let r = tiempoBajoPuntero(x: x, vista: v, duracion: duracion, fps: 60) {
                    try cerca(r, tiempoCabezalEn(x: x, vista: v, duracion: duracion, fps: 60), 1e-12)
                }
                // Ida y vuelta de los puntos al tiempo y de vuelta.
                try cerca(v.x(v.t(x)), x, 1e-9)
            }
        }
        // Fuera del área se queda en los extremos.
        try cerca(tiempoCabezalEn(x: -500, vista: vistaMuestra, duracion: 125, fps: 60), 0, 1e-12)
        try cerca(tiempoCabezalEn(x: 5000, vista: vistaMuestra, duracion: 125, fps: 60), 125, 1e-12)
    }

    prueba("ida y vuelta t(x(t)) con la lupa a cualquier aumento") {
        let duracion = 125.0
        for pps: Double in [8, 12.8, 20.48, 100, 480, 2640] {
            for t0: Double in [0, 17.3, 60, 124] {
                var v = VistaLinea(t0: t0, pps: pps, ancho: 1028)
                v.limitar(duracion: duracion, fps: 60)
                for t in [0.0, 0.016666, 31.5, 68.55, 124.99] {
                    try cerca(v.t(v.x(t)), t, 1e-9)
                }
                // La marca de un cuadro cae en x(t) sin corrimiento de medio punto: la inversa la devuelve.
                let cuadro = 4113.0 / 60
                try cerca(tiempoCabezalEn(x: v.x(cuadro), vista: v, duracion: duracion, fps: 60), cuadro, 1e-9)
            }
        }
    }

    prueba("golpe sobre bloques libres") {
        let zs = zoomsZ.map { (inicio: $0.inicio, fin: $0.fin) }
        func golpe(_ x: Double, _ bs: [(inicio: Double, fin: Double)] = zs, umbral: Double = 6, minimo: Double = 0) -> GolpeBarra {
            golpeBloques(x: x, bloques: bs, vista: vistaMuestra, umbral: umbral, anchoMinimo: minimo)
        }
        try igual(golpe(109), .borde(0, inicio: false))          // el final de 12 s está en x 110
        try igual(golpe(61), .borde(0, inicio: true))            // el inicio de 5,8 s, en x 60,4
        try igual(golpe(80), .bloque(0))
        try igual(golpe(200), .nada)
        // Un bloque de 1,6 pt: el borde más cercano; en su mitad derecha gana el final.
        let fino = [(inicio: 40.0, fin: 40.2)]                    // x 334 a 335,6
        try igual(golpe(334.8 + 0.5, fino), .borde(0, inicio: false))
        try igual(golpe(334.8 - 0.5, fino), .borde(0, inicio: true))
        // Sin imán de bordes y con un ancho mínimo de 8 pt, el cuerpo se toca en 8 pt centrados.
        try igual(golpe(334.8 + 3, fino, umbral: 0, minimo: 8), .bloque(0))
        try igual(golpe(334.8 + 5, fino, umbral: 0, minimo: 8), .nada)
        try igual(golpe(80, [], umbral: 6), .nada)
        // Dos bloques pegados: en el borde común gana el final del primero.
        try igual(golpe(vistaMuestra.x(20), [(inicio: 10, fin: 20), (inicio: 20, fin: 30)]), .borde(0, inicio: false))
    }

    prueba("golpe sobre bloques seguidos") {
        let cs = camaraK.map { (inicio: $0.inicio, fin: $0.fin) }
        func golpe(_ x: Double) -> GolpeBarra { golpeSeguidos(x: x, bloques: cs, vista: vistaMuestra) }
        try igual(golpe(110), .limite(0))                         // 12 s en x 110
        try igual(golpe(400), .bloque(1))                         // 48,25 s
        try igual(golpe(1100), .nada)
        try igual(golpe(40), .bloque(0))
        try igual(golpe(2), .nada)
        try igual(golpeSeguidos(x: 40, bloques: [], vista: vistaMuestra), .nada)
    }

    prueba("rótulo del zoom") {
        func ancho(_ s: String) -> Double { Double(s.count) * 7 }
        let sigue = BloqueZoom(inicio: 0, fin: 5, nivel: 2, modo: .sigueMouse)
        try igual(rotuloZoom(sigue, ancho: 160, anchoDe: ancho), .completo("2× · sigue al mouse"))
        try igual(rotuloZoom(sigue, ancho: 150, anchoDe: ancho), .nivelConIcono("2×"))
        try igual(rotuloZoom(sigue, ancho: 40, anchoDe: ancho), .nivel("2×"))
        try igual(rotuloZoom(sigue, ancho: 30, anchoDe: ancho), .ninguno)
        let fijo = BloqueZoom(inicio: 0, fin: 5, nivel: 1.5, modo: .fijo(centro: CGPoint(x: 0.5, y: 0.5)))
        try igual(rotuloZoom(fijo, ancho: 200, anchoDe: ancho), .completo("1,5× · fijo"))
        try igual(rotuloZoom(fijo, ancho: 90, anchoDe: ancho), .nivelConIcono("1,5×"))
    }

    prueba("barras del editor") {
        func eventos(camara: Bool) -> Eventos {
            Eventos(anchoPixeles: 1, altoPixeles: 1, escala: 1, duracion: 125, pantallaInicio: 0,
                    camaraInicio: camara ? 0 : nil, muestras: [], clics: [])
        }
        var p = Proyecto.inicial(eventos: eventos(camara: false))
        try igual(barrasDelEditor(eventos: eventos(camara: false), proyecto: p, carriles: []), [.contenido, .zoom, .tapar])
        p.camara = camaraK
        try igual(barrasDelEditor(eventos: eventos(camara: true), proyecto: p, carriles: [.voz, .apps]),
                  [.contenido, .audio(.voz), .audio(.apps), .zoom, .tapar, .subtitulos, .camara])
        // Sin cámara grabada, los bloques de cámara no dan barra.
        try igual(barrasDelEditor(eventos: eventos(camara: false), proyecto: p, carriles: []), [.contenido, .zoom, .tapar])
        // Con cámara grabada pero sin bloques, tampoco.
        p.camara = []
        try igual(barrasDelEditor(eventos: eventos(camara: true), proyecto: p, carriles: []), [.contenido, .zoom, .tapar])
        try igual(barrasDelEditor(eventos: eventos(camara: false), proyecto: p, carriles: [.apps]), [.contenido, .audio(.apps), .zoom, .tapar])
    }
}
