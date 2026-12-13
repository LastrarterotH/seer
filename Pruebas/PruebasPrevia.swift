import Foundation
import CoreGraphics

func pruebasPrevia() {
    prueba("recuadro: rect pleno") {
        try cercaRect(rectZoomPleno(nivel: 2, objetivo: CGPoint(x: 0.5, y: 0.5)), CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5), 1e-9)
        try cercaRect(rectZoomPleno(nivel: 2, objetivo: CGPoint(x: 0.9, y: 0.1)), CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5), 1e-9)
        let l = 2.0 / 3
        try cercaRect(rectZoomPleno(nivel: 1.5, objetivo: CGPoint(x: 0.64, y: 0.6)),
                      CGRect(x: 0.64 - 1.0 / 3, y: 0.6 - 1.0 / 3, width: l, height: l), 1e-9)
    }
    prueba("recuadro: coincide con el Motor") {
        let z = BloqueZoom(inicio: 2, fin: 6, nivel: 1.5, modo: .fijo(centro: CGPoint(x: 0.64, y: 0.6)))
        let e = Encuadre(zooms: [z], pistaCamara: PistaMouse(muestras: []), tamanoPuntos: CGSize(width: 1600, height: 1000))
        try cercaRect(e.rect(en: 4), rectZoomPleno(nivel: 1.5, objetivo: CGPoint(x: 0.64, y: 0.6)), 1e-9)
    }
    prueba("recuadro: arrastrar") {
        let a = centroArrastrado(CGPoint(x: 0.5, y: 0.5), delta: CGPoint(x: 0.4, y: 0), nivel: 2)
        try cerca(a.x, 0.75, 1e-9); try cerca(a.y, 0.5, 1e-9)
        let b = centroArrastrado(CGPoint(x: 0.3, y: 0.3), delta: CGPoint(x: -0.1, y: -0.1), nivel: 2)
        try cerca(b.x, 0.25, 1e-9); try cerca(b.y, 0.25, 1e-9)
    }
    prueba("recuadro: esquina") {
        let c = CGPoint(x: 0.5, y: 0.5)
        try cerca(nivelPorEsquina(centro: c, esquina: CGPoint(x: 0.75, y: 0.6)), 2, 1e-9)
        try cerca(nivelPorEsquina(centro: c, esquina: CGPoint(x: 0.52, y: 0.5)), 4, 1e-9)
        try cerca(nivelPorEsquina(centro: c, esquina: CGPoint(x: 1, y: 1)), 1.1, 1e-9)
        try cerca(nivelPorEsquina(centro: c, esquina: CGPoint(x: 0.8, y: 0.5)), 1.7, 1e-9)
        try cerca(nivelPorEsquina(centro: c, esquina: c), 4, 1e-9)
    }
    prueba("escena: conversiones") {
        let esc = EscenaPrevia(marco: CGRect(x: 100, y: 50, width: 800, height: 450), lienzo: CGSize(width: 1920, height: 1080),
                               areaContenido: CGRect(x: 200, y: 100, width: 1520, height: 880))
        let r = esc.aVista(contenido: CGRect(x: 0, y: 0, width: 1, height: 1))
        try cercaRect(r, CGRect(x: 100 + 200.0 * 800 / 1920, y: 50 + 100.0 * 450 / 1080, width: 1520.0 * 800 / 1920, height: 880.0 * 450 / 1080), 1e-9)
        let c = esc.aContenido(vista: CGPoint(x: r.midX, y: r.midY))
        try cerca(c.x, 0.5, 1e-9); try cerca(c.y, 0.5, 1e-9)
        let fuera = esc.aContenido(vista: CGPoint(x: r.minX - r.width, y: r.maxY + r.height))
        try cerca(fuera.x, -1, 1e-9); try cerca(fuera.y, 2, 1e-9)
    }
    prueba("rótulo del recuadro") {
        let a = rotuloRecuadro(BloqueZoom(inicio: 0, fin: 1, nivel: 1.5, modo: .fijo(centro: CGPoint(x: 0.5, y: 0.5))))
        try igual(a.nivel, "1,5×"); try igual(a.modo, "fijo")
        let b = rotuloRecuadro(BloqueZoom(inicio: 0, fin: 1, nivel: 2, modo: .sigueMouse))
        try igual(b.nivel, "2×"); try igual(b.modo, "sigue al mouse")
    }
    prueba("cámara al soltar") {
        try igual(posicionAlSoltar(CGPoint(x: 0.5, y: 0.5)), .grande)
        try igual(posicionAlSoltar(CGPoint(x: 0.6, y: 0.4)), .grande)
        try igual(posicionAlSoltar(CGPoint(x: 0.9, y: 0.9)), .esquina(.inferiorDerecha))
        try igual(posicionAlSoltar(CGPoint(x: 0.1, y: 0.2)), .esquina(.superiorIzquierda))
        try igual(posicionAlSoltar(CGPoint(x: 1.4, y: -0.3)), .esquina(.superiorDerecha))
        try igual(posicionAlSoltar(CGPoint(x: 0.7, y: 0.5)), .esquina(.inferiorDerecha))
        try igual(posicionAlSoltar(CGPoint(x: 0.2, y: 0.8)), .esquina(.inferiorIzquierda))
    }
    prueba("cámara: qué bloque cambia") {
        try igual(bloqueCamaraParaArrastre(seleccion: .camara(2), cabezal: 50, camara: camaraK), 2)
        try igual(bloqueCamaraParaArrastre(seleccion: .zoom(0), cabezal: 50, camara: camaraK), 1)
        try igual(bloqueCamaraParaArrastre(seleccion: nil, cabezal: 5, camara: camaraK), 0)
        try igual(bloqueCamaraParaArrastre(seleccion: .camara(2), cabezal: 50, camara: []), nil)
        try igual(bloqueCamaraParaArrastre(seleccion: nil, cabezal: 50, camara: []), nil)
    }
    prueba("cámara cuadrada: es cuadrada") {
        let l = CGSize(width: 1920, height: 1080)
        let bloques = [BloqueCamara(inicio: 0, fin: 1, posicion: .esquina(.inferiorDerecha))]
        var estilo = Estilo.porDefecto.camara
        estilo.forma = .cuadrado
        let c = disposicionCamara(en: 0.5, bloques: bloques, estilo: estilo, lienzo: l).rect
        try cerca(c.width, c.height, 1e-9)
        estilo.forma = .redondeado
        let r = disposicionCamara(en: 0.5, bloques: bloques, estilo: estilo, lienzo: l).rect
        try cerca(r.width / r.height, 16.0 / 9, 1e-9)
        let t = tamanoCamaraEsquina(estilo: { var e = estilo; e.forma = .cuadrado; return e }(), lienzo: l)
        try cerca(t.width, t.height, 1e-9)
    }
    prueba("cámara: radio de cada forma") {
        try cerca(radioCamara(.cuadrado, rect: CGRect(x: 0, y: 0, width: 100, height: 100)), 24, 1e-9)
        try cerca(radioCamara(.redondeado, rect: CGRect(x: 0, y: 0, width: 160, height: 90)), 10.8, 1e-9)
        try cerca(radioCamara(.circulo, rect: CGRect(x: 0, y: 0, width: 100, height: 100)), 50, 1e-9)
    }
    prueba("cámara: tocar") {
        let rect = CGRect(x: 100, y: 100, width: 200, height: 200)
        let d = Disposicion(rect: rect, opacidad: 1)
        try igual(tocaCamara(CGPoint(x: 110, y: 110), disposicion: d, forma: .circulo), false)
        try igual(tocaCamara(CGPoint(x: 200, y: 200), disposicion: d, forma: .circulo), true)
        try igual(tocaCamara(CGPoint(x: 110, y: 110), disposicion: d, forma: .redondeado), true)
        try igual(tocaCamara(CGPoint(x: 50, y: 50), disposicion: d, forma: .redondeado), false)
        try igual(tocaCamara(CGPoint(x: 200, y: 200), disposicion: Disposicion(rect: rect, opacidad: 0.3), forma: .circulo), false)
    }
    prueba("cámara: el cuadrado se toca como un rectángulo") {
        let d = Disposicion(rect: CGRect(x: 100, y: 100, width: 200, height: 200), opacidad: 1)
        try igual(tocaCamara(CGPoint(x: 105, y: 105), disposicion: d, forma: .cuadrado), true)
        try igual(tocaCamara(CGPoint(x: 105, y: 105), disposicion: d, forma: .circulo), false)
        try igual(tocaCamara(CGPoint(x: 99, y: 150), disposicion: d, forma: .cuadrado), false)
        try igual(tocaCamara(CGPoint(x: 99, y: 150), disposicion: d, forma: .circulo), false)
    }
    prueba("escena: de la vista al lienzo") {
        let esc = EscenaPrevia(marco: CGRect(x: 100, y: 50, width: 800, height: 450), lienzo: CGSize(width: 1920, height: 1080),
                               areaContenido: CGRect(x: 200, y: 100, width: 1520, height: 880))
        let a = esc.aLienzo(vista: CGPoint(x: 500, y: 275))
        try cerca(a.x, 960, 1e-9); try cerca(a.y, 540, 1e-9)
        let b = esc.aLienzo(vista: CGPoint(x: 0, y: 500))
        try cerca(b.x, -240, 1e-9); try cerca(b.y, 1080, 1e-9)
    }
    prueba("cámara: tamaño de la silueta") {
        let l = CGSize(width: 1920, height: 1080)
        var e = Estilo.porDefecto.camara
        e.forma = .circulo
        let c = tamanoCamaraEsquina(estilo: e, lienzo: l)
        try cerca(c.width, c.height, 1e-9)
        try cerca(c.height, e.tamano * 1080, 1e-9)
        e.forma = .redondeado
        let r = tamanoCamaraEsquina(estilo: e, lienzo: l)
        try cerca(r.width, r.height * 16 / 9, 1e-9)
    }
    prueba("motor: disposición de la cámara") {
        func motor(camara: [BloqueCamara], archivo: Bool = true) throws -> Motor {
            var estilo = Estilo.porDefecto
            estilo.fondo = .color(RGBA(r: 1, g: 0, b: 0, a: 1))
            let p = Proyecto(estilo: estilo, zooms: [], camara: camara, salida: Salida(ancho: 384, alto: 216, fps: 60, codec: .h264))
            let e = Eventos(anchoPixeles: 1600, altoPixeles: 1000, escala: 1, duracion: 20, pantallaInicio: 0,
                            camaraInicio: archivo ? 0 : nil, muestras: [], clics: [])
            return try Motor(proyecto: p, eventos: e, carpeta: URL(fileURLWithPath: NSTemporaryDirectory()))
        }
        let bs = [BloqueCamara(inicio: 0, fin: 10, posicion: .grande), BloqueCamara(inicio: 10, fin: 20, posicion: .esquina(.inferiorDerecha))]
        let m = try motor(camara: bs)
        for t in [3.0, 15.0] {
            let esperada = disposicionCamara(en: t, bloques: bs, estilo: Estilo.porDefecto.camara, lienzo: m.lienzo)
            try igual(m.camara(en: m.mapa.instante(grabacion: t)), esperada)
        }
        try igual(try motor(camara: []).camara(en: Instante(grabacion: 3, final: 3)), nil)
        try igual(try motor(camara: bs, archivo: false).camara(en: Instante(grabacion: 3, final: 3)), nil)
    }
}
