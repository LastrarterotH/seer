import Foundation
import CoreGraphics
import CoreImage
import AVFoundation

private func eventosDe(_ ancho: Int, _ alto: Int) -> Eventos {
    Eventos(anchoPixeles: ancho, altoPixeles: alto, escala: 1, duracion: 20, pantallaInicio: 0,
            camaraInicio: nil, muestras: [], clics: [])
}

private func proyectoDe(_ proporcion: ProporcionCuadro, margen: Double) -> Proyecto {
    var estilo = Estilo.porDefecto
    estilo.fondo = .color(rojo)
    estilo.proporcion = proporcion
    estilo.margen = margen
    estilo.zoomAutomatico = false
    return Proyecto(estilo: estilo, zooms: [], camara: [],
                    salida: Salida(ancho: 384, alto: 216, fps: 60, codec: .h264))
}

private func motorDe(_ p: Proyecto, _ e: Eventos) throws -> Motor {
    try Motor(proyecto: p, eventos: e, carpeta: URL(fileURLWithPath: NSTemporaryDirectory()))
}

private func pantallaAzul(_ ancho: Int, _ alto: Int) -> CIImage {
    CIImage(color: CIColor(red: 0, green: 0, blue: 1)).cropped(to: CGRect(x: 0, y: 0, width: ancho, height: alto))
}

func pruebasProporcion() {
    prueba("lienzoSalida: 16:9 es la salida de siempre") {
        try igual(lienzoSalida(Salida(), proporcion: .dieciseisNovenos, grabacion: CGSize(width: 2560, height: 1664)),
                  CGSize(width: 1920, height: 1080))
        try igual(lienzoSalida(Salida(ancho: 2560, alto: 1440), proporcion: .dieciseisNovenos, grabacion: CGSize(width: 10, height: 10)),
                  CGSize(width: 2560, height: 1440))
    }
    prueba("lienzoSalida: como la grabación mantiene el alto y el ancho sale de la grabación, al par") {
        // 1080 * 2560 / 1664 = 1661,54: al par más cercano, 1662.
        try igual(lienzoSalida(Salida(), proporcion: .grabacion, grabacion: CGSize(width: 2560, height: 1664)), CGSize(width: 1662, height: 1080))
        try igual(lienzoSalida(Salida(), proporcion: .grabacion, grabacion: CGSize(width: 1920, height: 1080)), CGSize(width: 1920, height: 1080))
        // 1440 * 1512 / 982 = 2217,18: al par, 2218.
        try igual(lienzoSalida(Salida(ancho: 2560, alto: 1440), proporcion: .grabacion, grabacion: CGSize(width: 1512, height: 982)),
                  CGSize(width: 2218, height: 1440))
    }
    prueba("lienzoSalida: un retrato y las medidas raras dan un ancho par y de 2 como mínimo") {
        let r = lienzoSalida(Salida(), proporcion: .grabacion, grabacion: CGSize(width: 1080, height: 1920))
        try igual(r.height, 1080)
        try igual(r.width, 608)                      // 607,5 al par más cercano
        let muyAngosto = lienzoSalida(Salida(), proporcion: .grabacion, grabacion: CGSize(width: 1, height: 100_000))
        try esperar(muyAngosto.width >= 2 && Int(muyAngosto.width) % 2 == 0, "\(muyAngosto)")
        for malo in [CGSize.zero, CGSize(width: 0, height: 500), CGSize(width: CGFloat.nan, height: 500)] {
            try igual(lienzoSalida(Salida(), proporcion: .grabacion, grabacion: malo), CGSize(width: 1920, height: 1080))
        }
    }
    prueba("estilo: sin proporción en el JSON se lee 16:9; ida y vuelta con como la grabación") {
        let json = #"{"margen":0.08,"radioEsquinas":12,"sombraOpacidad":0.45,"sombraRadio":28,"zoomAutomatico":true}"#
        let e = try JSONDecoder().decode(Estilo.self, from: Data(json.utf8))
        try igual(e.proporcion, .dieciseisNovenos)
        try igual(Estilo.porDefecto.proporcion, .dieciseisNovenos)
        var g = Estilo.porDefecto
        g.proporcion = .grabacion
        let de = try JSONDecoder().decode(Estilo.self, from: JSONEncoder().encode(g))
        try igual(de.proporcion, .grabacion)
        try igual(de, g)
        // Un valor desconocido (de una versión futura) no tira el estilo entero.
        let r = try JSONDecoder().decode(Estilo.self, from: Data(#"{"margen":0.2,"proporcion":"cuadrada"}"#.utf8))
        try igual(r.proporcion, .dieciseisNovenos)
        try igual(r.margen, 0.2)
    }
    prueba("estilos guardados: la proporción viaja con el aspecto") {
        var g = Estilo.porDefecto
        g.proporcion = .grabacion
        try igual(Estilo.porDefecto.conAspecto(de: g).proporcion, .grabacion)
    }
    prueba("motor: margen 0 y como la grabación, la grabación llena el cuadro entero") {
        let m = try motorDe(proyectoDe(.grabacion, margen: 0), eventosDe(1600, 1000))
        try igual(m.lienzo, CGSize(width: 346, height: 216))          // 216 * 1,6 = 345,6, al par
        try cercaRect(m.areaContenido, CGRect(x: 0, y: 0, width: 346, height: 216))
        let c = m.cuadro(en: 1, pantalla: pantallaAzul(1600, 1000), camara: nil)
        try cercaRect(c.extent, CGRect(x: 0, y: 0, width: 346, height: 216))
        for (x, y) in [(0, 0), (345, 0), (0, 215), (345, 215), (173, 108)] {
            try cercaColor(colorEn(c, x: x, y: y), azul)             // ni esquina redonda ni fondo
        }
    }
    prueba("motor: con 16:9 el lienzo es el de siempre y se ve el fondo a los lados") {
        let m = try motorDe(proyectoDe(.dieciseisNovenos, margen: 0), eventosDe(1600, 1000))
        try igual(m.lienzo, CGSize(width: 384, height: 216))
        try cercaRect(m.areaContenido, CGRect(x: 19.2, y: 0, width: 345.6, height: 216), 0.01)
        try cercaColor(colorEn(m.cuadro(en: 1, pantalla: pantallaAzul(1600, 1000), camara: nil), x: 3, y: 100), rojo)
    }
    prueba("motor: como la grabación con margen, el Tamaño es el mismo porcentaje del ancho y del alto") {
        let m = try motorDe(proyectoDe(.grabacion, margen: 0.1), eventosDe(1600, 1000))
        let a = m.areaContenido, l = m.lienzo
        try cerca(Double(a.width), 0.8 * Double(l.width), 1e-6)       // 80 % del ancho
        try cerca(Double(a.height), 0.8 * Double(l.height), 1e-6)     // y 80 % del alto
        try cerca(Double(a.minX), 0.1 * Double(l.width), 1e-6)        // márgenes laterales = margen · ancho
        try cerca(Double(a.minY), 0.1 * Double(l.height), 1e-6)       // verticales = margen · alto
        try cerca(Double(l.width - a.maxX), 0.1 * Double(l.width), 1e-6)
        try cerca(Double(l.height - a.maxY), 0.1 * Double(l.height), 1e-6)
    }
    prueba("motor: en 16:9 el margen sigue siendo margen · alto por los cuatro lados (proyectos viejos idénticos)") {
        let m = try motorDe(proyectoDe(.dieciseisNovenos, margen: 0.1), eventosDe(1600, 1000))
        try cercaRect(m.areaContenido, CGRect(x: 53.76, y: 21.6, width: 276.48, height: 172.8), 1e-6)
    }
    prueba("motor: \"como la grabación\" con margen 0 deja radio y sombra efectivos en 0 aunque el estilo guarde otros") {
        var e = Estilo.porDefecto
        e.proporcion = .grabacion
        e.radioEsquinas = 30; e.sombraOpacidad = 0.8; e.margen = 0
        try igual(grabacionLlegaAlBorde(e), true)
        try igual(radioEsquinasEfectivo(e), 0)
        try igual(sombraOpacidadEfectiva(e), 0)
        e.margen = 0.01
        try igual(grabacionLlegaAlBorde(e), false)
        try igual(radioEsquinasEfectivo(e), 30)
        try igual(sombraOpacidadEfectiva(e), 0.8)
        // En el cuadro: con el radio al máximo, la esquina de la pantalla no se recorta.
        var p = proyectoDe(.grabacion, margen: 0)
        p.estilo.radioEsquinas = 48; p.estilo.sombraOpacidad = 1
        let m = try motorDe(p, eventosDe(1600, 1000))
        try cercaColor(colorEn(m.cuadro(en: 1, pantalla: pantallaAzul(1600, 1000), camara: nil), x: 0, y: 0), azul)
    }
    prueba("motor: en 16:9 sin margen, una ventana casi 16:9 llena el cuadro y sus puntas no dejan ver el fondo") {
        // 350 × 196 es la ventana de 1750 × 980: le faltan 0,45 % para ser 16:9.
        var e = eventosDe(350, 196)
        e.esquinaVentana = medirEsquinaVentana(foto: fotoVentana(ancho: 350, alto: 196, radio: 12))
        try esperar(e.esquinaVentana != nil)
        var p = proyectoDe(.dieciseisNovenos, margen: 0)
        p.estilo.radioEsquinas = 0; p.estilo.sombraOpacidad = 0
        let m = try motorDe(p, e)
        try igual(m.areaContenido, CGRect(x: 0, y: 0, width: 384, height: 216))
        let cuadro = m.cuadro(en: 1, pantalla: pantallaAzul(350, 196), camara: nil)
        for (x, y) in [(0, 0), (383, 0), (0, 215), (383, 215), (192, 0), (192, 215), (2, 2)] {
            try cercaColor(colorEn(cuadro, x: x, y: y), azul)
        }
        // Con un poco de margen vuelve a verse el fondo alrededor y en las puntas de la ventana.
        p.estilo.margen = 0.02
        let conMargen = try motorDe(p, e)
        try esperar(conMargen.areaContenido.minX > 4)
        let c2 = conMargen.cuadro(en: 1, pantalla: pantallaAzul(350, 196), camara: nil)
        try cercaColor(colorEn(c2, x: 0, y: 0), rojo)
        try cercaColor(colorEn(c2, x: Int(conMargen.areaContenido.minX) + 1, y: Int(conMargen.areaContenido.minY) + 1), rojo)
        // Una ventana 16:10 sin margen sigue con sus franjas de fondo a los lados y sus puntas redondeadas.
        var ancha = eventosDe(320, 200)
        ancha.esquinaVentana = medirEsquinaVentana(foto: fotoVentana(ancho: 320, alto: 200, radio: 12))
        p.estilo.margen = 0
        let conFranjas = try motorDe(p, ancha)
        try cercaRect(conFranjas.areaContenido, CGRect(x: 19.2, y: 0, width: 345.6, height: 216), 1e-6)
        let c3 = conFranjas.cuadro(en: 1, pantalla: pantallaAzul(320, 200), camara: nil)
        try cercaColor(colorEn(c3, x: 5, y: 100), rojo)
        try cercaColor(colorEn(c3, x: 20, y: 0), rojo)
        try cercaColor(colorEn(c3, x: 192, y: 100), azul)
    }
    prueba("área de la grabación: sin margen llena el cuadro si le falta menos de un 1 %") {
        func area(_ w: Double, _ h: Double, margen: Double = 0) -> CGRect {
            var e = Estilo.porDefecto
            e.proporcion = .dieciseisNovenos; e.margen = margen
            return areaGrabacion(lienzo: CGSize(width: 1920, height: 1080), estilo: e, puntos: CGSize(width: w, height: h))
        }
        let lleno = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        try igual(area(1750, 980), lleno)                       // 0,45 % más ancha que 16:9
        try igual(area(1920, 1080), lleno)
        try igual(area(1902, 1080), lleno)                      // 0,94 % más angosta: dentro de la holgura
        try cercaRect(area(1896, 1080), CGRect(x: 12, y: 0, width: 1896, height: 1080), 1e-6)   // 1,25 %: ya no
        try cercaRect(area(1728, 1080), CGRect(x: 96, y: 0, width: 1728, height: 1080), 1e-6)   // 16:10: franjas a los lados
        try cercaRect(area(1750, 940), CGRect(x: 0, y: (1080 - 1920.0 * 940 / 1750) / 2, width: 1920, height: 1920.0 * 940 / 1750), 1e-6)
        // Con margen, por poco que sea, no llena el cuadro: queda con su margen parejo por los cuatro lados (5,4 píxeles; la
        // regla de siempre junta lo que difiera en menos de un píxel).
        try cercaRect(area(1750, 980, margen: 0.005), CGRect(x: 5.4, y: 5.4, width: 1909.2, height: 1069.2), 1e-6)
        try esperar(grabacionLlenaElCuadro(area: lleno, lienzo: lleno.size))
        try esperar(!grabacionLlenaElCuadro(area: area(1728, 1080), lienzo: lleno.size))
    }
    prueba("motor: un estilo viejo (16:9, margen 0, esquinas 12, sombra 45) conserva radio y sombra") {
        var e = Estilo.porDefecto
        e.margen = 0; e.radioEsquinas = 12; e.sombraOpacidad = 0.45
        try igual(e.proporcion, .dieciseisNovenos)
        try igual(grabacionLlegaAlBorde(e), false)
        try igual(radioEsquinasEfectivo(e), 12)
        try igual(sombraOpacidadEfectiva(e), 0.45)
    }
    prueba("motor y cámara: con un lienzo que no es 16:9 la cámara del Motor queda dentro del cuadro") {
        var e = eventosDe(1000, 1600)
        e.camaraInicio = 0
        var p = proyectoDe(.grabacion, margen: 0)
        p.camara = [BloqueCamara(inicio: 0, fin: 20, posicion: .esquina(.inferiorDerecha))]
        let m = try motorDe(p, e)
        try igual(m.lienzo, CGSize(width: 136, height: 216))          // 216 * 0,625 = 135, al par 136
        guard let d = m.camara(en: Instante(grabacion: 1, final: 1)) else { throw Falla(description: "el Motor no ubicó la cámara") }
        try esperar(d.rect.maxX <= m.lienzo.width + 1e-6 && d.rect.minX >= 0 && d.rect.minY >= 0 && d.rect.maxY <= m.lienzo.height + 1e-6,
                    "cámara fuera del cuadro: \(d.rect)")
    }
    prueba("exportar: como la grabación produce un video de las medidas del lienzo") {
        let c = try prepararCarpeta("proporcion", pantalla: [(0, azul)], duracion: 1)
        let e = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
        var p = try Proyecto.cargar(c.appendingPathComponent("proyecto.json"), eventos: e)
        p.estilo.proporcion = .grabacion
        p.estilo.margen = 0
        try p.guardar(c.appendingPathComponent("proyecto.json"))
        let salida = c.appendingPathComponent("video.mp4")
        _ = try Exportador(carpeta: c).exportar(a: salida)
        let cs = try leerCuadros(salida)
        try esperar(!cs.isEmpty, "sin cuadros")
        // La pantalla de prueba es de 320 × 200 (1,6) y la salida, de 108 de alto: 172,8, al par 172.
        try igual(cs[0].extent.size, CGSize(width: 172, height: 108))
        try cercaColor(colorEn(cs[0], x: 1, y: 1), azul, 0.08)       // sin fondo rojo en el borde
        try cercaColor(colorEn(cs[0], x: 170, y: 106), azul, 0.08)
    }
    prueba("peso estimado: usa las medidas reales del cuadro") {
        let nominal = Salida()
        let real = salidaReal(nominal, proporcion: .grabacion, grabacion: CGSize(width: 2560, height: 1664))
        try igual(real.ancho, 1662); try igual(real.alto, 1080)
        try esperar(pesoEstimado(duracionFinal: 60, salida: real, conAudio: true) < pesoEstimado(duracionFinal: 60, salida: nominal, conAudio: true),
                    "un cuadro más angosto debe pesar menos")
        try igual(salidaReal(nominal, proporcion: .dieciseisNovenos, grabacion: CGSize(width: 2560, height: 1664)), nominal)
    }
}

func pruebasTamanoGrabacion() {
    prueba("tamaño de la grabación: se muestra como (1 - 2·margen)·100 y guarda el mismo margen") {
        var e = Estilo.porDefecto
        for (margen, tamano) in [(0.08, 84.0), (0.0, 100.0), (0.25, 50.0)] {
            e.margen = margen
            try cerca(AjusteEstilo.margen.valor(en: e), tamano, 1e-9)
        }
        try igual(AjusteEstilo.margen.etiqueta, "Tamaño")
        try igual(AjusteEstilo.margen.etiquetaAccesible, "Tamaño de la grabación")
        try igual(AjusteEstilo.camaraTamano.etiquetaAccesible, "Tamaño")
    }
    prueba("tamaño de la grabación: fijar 90 da margen 0,05, 100 da 0, y fuera de rango se acota a 50...100") {
        var e = Estilo.porDefecto
        AjusteEstilo.margen.fijar(90, en: &e)
        try cerca(e.margen, 0.05, 1e-12)
        AjusteEstilo.margen.fijar(100, en: &e)
        try igual(e.margen, 0)
        AjusteEstilo.margen.fijar(10, en: &e)
        try igual(e.margen, 0.25)
        AjusteEstilo.margen.fijar(300, en: &e)
        try igual(e.margen, 0)
        try igual(AjusteEstilo.margen.rango.tope(10), 50)
        try igual(AjusteEstilo.margen.rango.tope(300), 100)
        // Un proyecto editado a mano con un margen fuera del rango del panel se acota al dibujar.
        var raro = Estilo.porDefecto
        raro.margen = -1; try igual(raro.acotado.margen, 0)
        raro.margen = 5; try igual(raro.acotado.margen, 0.25)
        raro.margen = 0.1; try igual(raro.acotado.margen, 0.1)
    }
}
