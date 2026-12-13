import Foundation
import CoreGraphics
import CoreImage

private func ped(_ i: Double, _ f: Double, _ v: Double = 1, cortado: Bool = false) -> Pedazo {
    Pedazo(inicio: i, fin: f, cortado: cortado, velocidad: v)
}

private func bcm(_ i: Double, _ f: Double, _ p: PosicionCamara) -> BloqueCamara { BloqueCamara(inicio: i, fin: f, posicion: p) }
private func clicBaja(_ t: Double) -> Clic { Clic(t: t, x: 800, y: 500, boton: .izquierdo, baja: true) }
private let areaMapa = CGSize(width: 1600, height: 1000)
private func quietaMapa() -> PistaMouse { PistaMouse(muestras: [MuestraMouse(t: 0, x: 800, y: 500, forma: .flecha)]) }

func pruebasMapa() {
    prueba("mapa: duración final y tramos") {
        let m = mapaC()
        try cerca(m.duracionFinal, 6, 1e-12)
        try cerca(m.duracion, 10, 1e-12)
        try igual(m.tramos.count, 3)
        try igual(m.tramos.map(\.inicioFinal), [0, 2, 4])
        try igual(m.tramos.map(\.indice), [0, 2, 3])
        try igual(m.tramos.map(\.velocidad), [1, 2, 1])
    }
    prueba("mapa: de grabación a final") {
        let m = mapaC()
        for (t, esperado) in [(1.0, 1.0), (3, 2), (5, 2.5), (9, 5), (10, 6), (-1, 0), (99, 6)] {
            try cerca(m.aFinal(t), esperado, 1e-12)
        }
    }
    prueba("mapa: de final a grabación") {
        let m = mapaC()
        for (tf, esperado) in [(1.0, 1.0), (2, 4), (3, 6), (4.5, 8.5), (6, 10), (7, 10)] {
            try cerca(m.aGrabacion(tf), esperado, 1e-12)
        }
    }
    prueba("mapa: ida y vuelta") {
        let m = mapaC()
        var tf = 0.0
        while tf <= 6.0 + 1e-9 {
            try cerca(m.aFinal(m.aGrabacion(tf)), tf, 1e-9)
            tf += 0.05
        }
    }
    prueba("mapa: instantes") {
        let m = mapaC()
        try igual(m.instante(grabacion: 5), Instante(grabacion: 5, final: 2.5))
        try igual(m.instante(grabacion: 3), Instante(grabacion: 3, final: 2))
        try igual(m.instante(final: 3), Instante(grabacion: 6, final: 3))
        try igual(m.estaCortado(3), true)
        try igual(m.estaCortado(2), true)
        try igual(m.estaCortado(4), false)
        try igual(m.estaCortado(1), false)
    }
    prueba("mapa: todo cortado") {
        let m = MapaTiempo(contenido: [ped(0, 10, cortado: true)], duracion: 10)
        try cerca(m.duracionFinal, 0, 1e-12)
        try igual(m.tramos.count, 0)
        try igual(m.instante(final: 1), Instante(grabacion: 0, final: 0))
        try cerca(m.aFinal(5), 0, 1e-12)
        try cerca(m.aGrabacion(3), 0, 1e-12)
        try igual(m.estaCortado(5), true)
    }
    prueba("mapa: duración cero o negativa es contenido vacío") {
        for d in [0.0, -3.0] {
            for contenido in [[Pedazo](), [ped(0, 0)], normalizarContenido([], duracion: d)] {
                let m = MapaTiempo(contenido: contenido, duracion: d)
                try cerca(m.duracionFinal, 0, 1e-12)
                try igual(m.tramos.count, 0)
                try cerca(m.aFinal(1), 0, 1e-12)
                try cerca(m.aGrabacion(1), 0, 1e-12)
                try igual(m.instante(final: 1), Instante(grabacion: 0, final: 0))
                try igual(m.instante(grabacion: 1).final, 0)
                try igual(m.estaCortado(0), false)
            }
        }
        try cerca(MapaTiempo.identidad(duracion: 0).duracionFinal, 0, 1e-12)
        try igual(clicsEnFinal([clicBaja(0)], mapa: MapaTiempo.identidad(duracion: 0)).count, 1)
    }
    prueba("mapa: contenido vacío es toda la grabación") {
        let m = MapaTiempo(contenido: [], duracion: 5)
        try cerca(m.duracionFinal, 5, 1e-12)
        try cerca(m.aFinal(3), 3, 1e-12)
        let id = MapaTiempo.identidad(duracion: 5)
        try igual(id.tramos, m.tramos)
        try igual(id.tramos, [TramoMapa(inicio: 0, fin: 5, inicioFinal: 0, velocidad: 1, suena: true, indice: 0)])
    }
    prueba("mapa: la duración recorta el contenido") {
        let m = MapaTiempo(contenido: [ped(0, 10)], duracion: 6)
        try cerca(m.duracionFinal, 6, 1e-12)
        try cerca(m.tramos[0].fin, 6, 1e-12)
    }
    prueba("mapa: suena") {
        let m = MapaTiempo(contenido: [ped(0, 2, 2), ped(2, 4, 8)], duracion: 4)
        try igual(m.tramos.map(\.suena), [true, false])
        var p = ped(2, 4, 8); p.sonido = .acelerado
        try igual(MapaTiempo(contenido: [p], duracion: 4).tramos[0].suena, true)
    }
    prueba("clics en el video final") {
        let m = mapaC()
        let r = clicsEnFinal([clicBaja(1), clicBaja(3), clicBaja(5)], mapa: m)
        try igual(r.map(\.t), [1, 2.5])
        let p = pulsos(en: 2.7, clics: r)
        try igual(p.count, 1)
        let x = 0.2 / 0.45
        try cerca(p[0].radio, 30 * (1 - pow(1 - x, 3)), 1e-9)
    }
    prueba("encuadre: la transición sigue el video final") {
        let z = BloqueZoom(inicio: 2, fin: 6, nivel: 2, modo: .fijo(centro: CGPoint(x: 0.5, y: 0.5)))
        let m = MapaTiempo(contenido: [ped(0, 8, 4)], duracion: 8)
        let e = Encuadre(zooms: [z], pistaCamara: quietaMapa(), tamanoPuntos: areaMapa, mapa: m)
        try cerca(e.rect(en: m.instante(grabacion: 3)).width, 1 / 1.5, 1e-4)
        let identidad = Encuadre(zooms: [z], pistaCamara: quietaMapa(), tamanoPuntos: areaMapa,
                                 mapa: MapaTiempo.identidad(duracion: 8))
        try cerca(identidad.rect(en: 3).width, 0.5, 1e-4)
        try cerca(e.rect(en: 3).width, 1 / 1.5, 1e-4)   // la conveniencia usa el mapa
    }
    prueba("encuadre: transición propia del bloque") {
        var z = BloqueZoom(inicio: 2, fin: 6, nivel: 2, modo: .fijo(centro: CGPoint(x: 0.5, y: 0.5)))
        z.transicion = 0.2
        let id = MapaTiempo.identidad(duracion: 8)
        let e = Encuadre(zooms: [z], pistaCamara: quietaMapa(), tamanoPuntos: areaMapa, mapa: id)
        try cerca(e.rect(en: 2.1).width, 1 / 1.5, 1e-4)
        z.transicion = 0
        let e0 = Encuadre(zooms: [z], pistaCamara: quietaMapa(), tamanoPuntos: areaMapa, mapa: id)
        try cerca(e0.rect(en: 2.01).width, 0.5, 1e-4)
    }
    prueba("encuadre: un bloque que dura menos que sus transiciones las acorta") {
        let z = BloqueZoom(inicio: 2, fin: 4, nivel: 2, modo: .fijo(centro: CGPoint(x: 0.5, y: 0.5)))
        let m = MapaTiempo(contenido: [ped(0, 10, 4)], duracion: 10)    // 0,5 s finales: trans = 0,25
        let e = Encuadre(zooms: [z], pistaCamara: quietaMapa(), tamanoPuntos: areaMapa, mapa: m)
        try cerca(e.rect(en: m.instante(grabacion: 3)).width, 0.5, 1e-4)   // a mitad: entrada y salida completas
    }
    prueba("cámara: la transición sigue el video final") {
        let ec = Estilo.porDefecto.camara, l = CGSize(width: 1920, height: 1080)
        let bs = [bcm(0, 4, .grande), bcm(4, 8, .esquina(.inferiorDerecha))]
        let m = MapaTiempo(contenido: [ped(0, 8, 4)], duracion: 8)
        let grande = disposicionCamara(en: 2, bloques: bs, estilo: ec, lienzo: l).rect
        let esquina = disposicionCamara(en: 7, bloques: bs, estilo: ec, lienzo: l).rect
        let medio = CGRect(x: (grande.minX + esquina.minX) / 2, y: (grande.minY + esquina.minY) / 2,
                           width: (grande.width + esquina.width) / 2, height: (grande.height + esquina.height) / 2)
        let d = disposicionCamara(en: m.instante(grabacion: 5), bloques: bs, estilo: ec, lienzo: l, mapa: m)
        try cercaRect(d.rect, medio, 0.5)
        // sin mapa la misma grabación 5 ya terminó la transición (pasó 1 s)
        try cercaRect(disposicionCamara(en: 5, bloques: bs, estilo: ec, lienzo: l).rect, esquina, 1e-9)
    }

    // MARK: La identidad no cambia nada (la exportación de hoy)

    /// Cada 1/60 s en [0, d): lo que da el mapa identidad es exactamente lo que da `nil`.
    func barrido(_ d: Double, _ cuerpo: (Double) throws -> Void) throws {
        var i = 0
        while Double(i) / 60 < d { try cuerpo(Double(i) / 60); i += 1 }
    }
    prueba("identidad: el encuadre es el mismo que sin mapa, también a mitad de una transición") {
        let d = 10.0
        let id = MapaTiempo.identidad(duracion: d)
        var corto = BloqueZoom(inicio: 9.2, fin: 9.6, nivel: 3, modo: .sigueMouse)
        corto.transicion = 0.5
        var propio = BloqueZoom(inicio: 7, fin: 8, nivel: 2, modo: .fijo(centro: CGPoint(x: 0.2, y: 0.7)))
        propio.transicion = 0.1
        let zooms = [BloqueZoom(inicio: 2, fin: 6, nivel: 2, modo: .fijo(centro: CGPoint(x: 0.3, y: 0.4))),
                     BloqueZoom(inicio: 5, fin: 5.5, nivel: 2.5, modo: .sigueMouse),
                     propio, corto]
        let pista = PistaMouse(muestras: (0...20).map {
            MuestraMouse(t: Double($0) / 2, x: 100 + Double($0) * 70, y: 900 - Double($0) * 40, forma: .flecha) })
        let sin = Encuadre(zooms: zooms, pistaCamara: pista, tamanoPuntos: areaMapa)
        let con = Encuadre(zooms: zooms, pistaCamara: pista, tamanoPuntos: areaMapa, mapa: id)
        var mitad = 0
        try barrido(d) { t in
            let r = sin.rect(en: t)
            if r.width < 1 - 1e-9 && r.width > 0.5 + 1e-9 { mitad += 1 }
            try cercaRect(con.rect(en: t), r, 1e-12)
            try cercaRect(con.rect(en: id.instante(grabacion: t)), r, 1e-12)
        }
        try esperar(mitad > 20, "el barrido debía pasar por transiciones (\(mitad) cuadros)")
    }
    prueba("identidad: la cámara es la misma que sin mapa, también a mitad de una transición") {
        let d = 10.0
        let id = MapaTiempo.identidad(duracion: d)
        let ec = Estilo.porDefecto.camara, l = CGSize(width: 1920, height: 1080)
        var propio = bcm(8, 9, .grande); propio.transicion = 0.2
        let bs = [bcm(0, 3, .oculta), bcm(3, 6, .grande), bcm(6, 6.2, .esquina(.inferiorDerecha)),
                  bcm(6.2, 8, .esquina(.superiorIzquierda)), propio, bcm(9, 10, .esquina(.inferiorIzquierda))]
        var mitad = 0
        try barrido(d) { t in
            let a = disposicionCamara(en: t, bloques: bs, estilo: ec, lienzo: l)
            let b = disposicionCamara(en: id.instante(grabacion: t), bloques: bs, estilo: ec, lienzo: l, mapa: id)
            let c = disposicionCamara(en: Instante(grabacion: t, final: t), bloques: bs, estilo: ec, lienzo: l, mapa: nil)
            if a.opacidad > 0 && a.opacidad < 1 { mitad += 1 }
            try cercaRect(b.rect, a.rect, 1e-9)
            try cercaRect(c.rect, a.rect, 1e-12)
            try cerca(b.opacidad, a.opacidad, 1e-12)
        }
        try esperar(mitad > 5, "el barrido debía pasar por el fundido de la cámara (\(mitad) cuadros)")
    }
    prueba("identidad: los clics y los instantes no cambian") {
        let d = 10.0
        let id = MapaTiempo.identidad(duracion: d)
        var clics: [Clic] = []
        for i in 0..<200 {
            let boton: Boton = i % 5 == 0 ? .derecho : .izquierdo
            clics.append(Clic(t: Double(i) / 20 + 0.013, x: Double(i), y: Double(2 * i), boton: boton, baja: i % 3 != 0))
        }
        try igual(clicsEnFinal(clics, mapa: id), clics)
        try barrido(d) { t in
            try igual(id.aFinal(t), t)
            try igual(id.instante(grabacion: t), Instante(grabacion: t, final: t))
            try cerca(id.aGrabacion(t), t, 1e-12)
        }
    }

    // MARK: Motor con dos tiempos

    let azul = RGBA(r: 0, g: 0, b: 1, a: 1)
    let pantalla = CIImage(color: CIColor(red: 0, green: 0, blue: 1)).cropped(to: CGRect(x: 0, y: 0, width: 1600, height: 1000))
    func motor(contenido: [Pedazo], duracion: Double? = nil) throws -> Motor {
        var estilo = Estilo.porDefecto
        estilo.fondo = .color(RGBA(r: 1, g: 0, b: 0, a: 1))
        let p = Proyecto(estilo: estilo, contenido: contenido, zooms: [], camara: [],
                         salida: Salida(ancho: 384, alto: 216, fps: 60, codec: .h264))
        let e = Eventos(anchoPixeles: 1600, altoPixeles: 1000, escala: 1, duracion: 20, pantallaInicio: 0,
                        camaraInicio: nil, muestras: [], clics: [clicBaja(1)])
        return try Motor(proyecto: p, eventos: e, carpeta: URL(fileURLWithPath: NSTemporaryDirectory()), duracion: duracion)
    }
    func hayAro(_ c: CIImage) -> Bool {
        (2...12).contains { k in !parecido(colorEn(c, x: 192 + k, y: 108), azul, 0.02) }
    }
    prueba("motor: el mapa por defecto es la identidad") {
        let m = try motor(contenido: [])
        try igual(m.mapa.tramos, MapaTiempo.identidad(duracion: 20).tramos)
        let c = try motor(contenido: [], duracion: 6)
        try cerca(c.mapa.duracionFinal, 6, 1e-12)
    }
    prueba("motor: los pulsos duran lo mismo en el video final") {
        let rapido = try motor(contenido: [ped(0, 20, 4)])
        // grabación 2 s después del clic = 0,25 s finales: el pulso vive
        try esperar(hayAro(rapido.cuadro(en: 2, pantalla: pantalla, camara: nil)), "el pulso debía verse a ×4")
        try esperar(hayAro(rapido.cuadro(en: Instante(grabacion: 2, final: 0.4), pantalla: pantalla, camara: nil)))
        // a ×1 el mismo instante de grabación ya no tiene pulso
        let normal = try motor(contenido: [])
        try esperar(!hayAro(normal.cuadro(en: 2, pantalla: pantalla, camara: nil)), "a ×1 el pulso ya terminó")
    }
    prueba("motor: el clic en un pedazo cortado no dibuja pulso") {
        let m = try motor(contenido: [ped(0, 0.5), ped(0.5, 2, cortado: true), ped(2, 20)])
        try esperar(!hayAro(m.cuadro(en: Instante(grabacion: 1.1, final: 0.6), pantalla: pantalla, camara: nil)))
        let sin = try motor(contenido: [])
        try esperar(hayAro(sin.cuadro(en: 1.1, pantalla: pantalla, camara: nil)), "control: sin corte el pulso se ve")
    }
}
