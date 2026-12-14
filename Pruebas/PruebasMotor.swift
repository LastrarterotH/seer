import Foundation
import CoreGraphics
import CoreImage

private func liso(_ c: RGBA, _ ancho: Int, _ alto: Int) -> CIImage {
    CIImage(color: CIColor(red: c.r, green: c.g, blue: c.b, alpha: c.a)).cropped(to: CGRect(x: 0, y: 0, width: ancho, height: alto))
}

private func eventos(muestras: [MuestraMouse] = [], camara: Bool = false, clics: [Clic] = []) -> Eventos {
    Eventos(anchoPixeles: 1600, altoPixeles: 1000, escala: 1, duracion: 20, pantallaInicio: 0,
            camaraInicio: camara ? 0 : nil, muestras: muestras, clics: clics)
}

private func proyecto(fondo: Fondo = .color(rojo), zooms: [BloqueZoom] = [], cursor: EstiloCursor? = nil,
                      camara: Bool = false) -> Proyecto {
    var estilo = Estilo.porDefecto
    estilo.fondo = fondo
    if let c = cursor { estilo.cursor = c }
    return Proyecto(estilo: estilo, zooms: zooms,
                    camara: camara ? [BloqueCamara(inicio: 0, fin: 20, posicion: .esquina(.inferiorDerecha))] : [],
                    salida: Salida(ancho: 384, alto: 216, fps: 60, codec: .h264))
}

/// Los bytes RGBA8 de un cuadro entero, para comparar dos cuadros píxel a píxel.
private func bytesCuadro(_ img: CIImage) -> [UInt8] {
    let w = Int(img.extent.width), h = Int(img.extent.height)
    var px = [UInt8](repeating: 0, count: w * h * 4)
    Motor.contexto().render(img, toBitmap: &px, rowBytes: w * 4, bounds: img.extent, format: .RGBA8,
                            colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
    return px
}

/// La mayor diferencia de un canal entre dos cuadros, en pasos de 1/255.
private func diferenciaMaxima(_ a: CIImage, _ b: CIImage) -> Int {
    zip(bytesCuadro(a), bytesCuadro(b)).reduce(0) { max($0, abs(Int($1.0) - Int($1.1))) }
}

/// El único elemento de una lista de pulsos; falla si hay otra cantidad.
private func esperarUno(_ pulsos: [Pulso]) throws -> Pulso {
    guard pulsos.count == 1 else { throw Falla(description: "se esperaba un pulso y hay \(pulsos.count)") }
    return pulsos[0]
}

private func motor(_ p: Proyecto, _ e: Eventos) throws -> Motor {
    try Motor(proyecto: p, eventos: e, carpeta: URL(fileURLWithPath: NSTemporaryDirectory()))
}

func pruebasMotor() {
    let pantallaAzul = liso(azul, 1600, 1000)

    prueba("fondo alrededor y pantalla al centro") {
        let m = try motor(proyecto(), eventos())
        let c = m.cuadro(en: 1, pantalla: pantallaAzul, camara: nil)
        try cercaColor(colorEn(c, x: 2, y: 2), rojo)
        try cercaColor(colorEn(c, x: 192, y: 108), azul)
        try cercaRect(m.areaContenido, CGRect(x: 46.85, y: 17.28, width: 290.30, height: 181.44), 0.05)
        try cercaRect(c.extent, CGRect(x: 0, y: 0, width: 384, height: 216))
    }
    prueba("esquinas redondeadas") {   // radioEsquinas 12 por defecto (2,4 px a 216 de alto): se usa 40 (8 px)
        var p = proyecto(); p.estilo.radioEsquinas = 40
        let m = try motor(p, eventos())
        let c = m.cuadro(en: 1, pantalla: pantallaAzul, camara: nil)
        try esperar(colorEn(c, x: 47, y: 18).b < 0.5)
        try cercaColor(colorEn(c, x: 60, y: 31), azul)
    }
    // Modo Ventana: la ventana (azul, esquinas de 100 px) llega sobre negro, como en el video sin alfa.
    let fotoAzul = fotoVentana(ancho: 1600, alto: 1000, radio: 100)
    let ventanaSobreNegro = CIImage(cgImage: fotoVentana(ancho: 1600, alto: 1000, radio: 100,
                                                         fondo: CGColor(red: 0, green: 0, blue: 0, alpha: 1)),
                                    options: [.colorSpace: NSNull()])
    var eventosVentana = eventos()
    eventosVentana.esquinaVentana = medirEsquinaVentana(foto: fotoAzul)

    prueba("modo Ventana: fuera de la curva de la ventana se ve el fondo, no negro") {
        // El área empieza en (46,85; 17,28) y la esquina de la ventana mide 100 · 0,18 ≈ 18 px en el lienzo.
        let antes = try motor(proyecto(), eventos()).cuadro(en: 1, pantalla: ventanaSobreNegro, camara: nil)
        try esperar(colorEn(antes, x: 49, y: 19).r < 0.1, "sin la forma de la ventana la punta sale negra")
        let c = try motor(proyecto(), eventosVentana).cuadro(en: 1, pantalla: ventanaSobreNegro, camara: nil)
        for (x, y) in [(49, 19), (334, 19), (49, 196), (334, 196)] {
            let px = colorEn(c, x: x, y: y)
            try esperar(px.r > 0.5 && px.b < 0.2, "(\(x), \(y)) debería mostrar el fondo rojo y es \(px)")
        }
        // Adentro de la ventana nada cambia: el centro y el borde izquierdo a media altura, igual que sin la forma.
        try cercaColor(colorEn(c, x: 192, y: 108), colorEn(antes, x: 192, y: 108), 0.01)
        try cercaColor(colorEn(c, x: 47, y: 108), colorEn(antes, x: 47, y: 108), 0.01)
        try esperar(colorEn(c, x: 192, y: 108).b > 0.9)
    }

    prueba("modo Ventana: con zoom en una esquina, la punta agrandada también muestra el fondo") {
        let z = BloqueZoom(inicio: 0, fin: 10, nivel: 2, modo: .fijo(centro: CGPoint(x: 0.25, y: 0.25)))
        let antes = try motor(proyecto(zooms: [z]), eventos()).cuadro(en: 5, pantalla: ventanaSobreNegro, camara: nil)
        try esperar(colorEn(antes, x: 55, y: 25).r < 0.1, "sin la forma de la ventana la punta agrandada sale negra")
        let c = try motor(proyecto(zooms: [z]), eventosVentana).cuadro(en: 5, pantalla: ventanaSobreNegro, camara: nil)
        let px = colorEn(c, x: 55, y: 25)
        try esperar(px.r > 0.4 && px.b < 0.2, "la punta agrandada debería mostrar el fondo y es \(px)")
        try cercaColor(colorEn(c, x: 192, y: 108), colorEn(antes, x: 192, y: 108), 0.01)
    }

    prueba("modo Ventana llegando al borde: las puntas toman el color de la ventana, sin fondo") {
        // "Como la grabación" y margen 0: Esquinas dice "Llega al borde", así que no puede quedar fondo en las puntas.
        var p = proyecto(); p.estilo.proporcion = .grabacion; p.estilo.margen = 0
        let antes = try motor(p, eventos()).cuadro(en: 1, pantalla: ventanaSobreNegro, camara: nil)
        let c = try motor(p, eventosVentana).cuadro(en: 1, pantalla: ventanaSobreNegro, camara: nil)
        let w = Int(c.extent.width), h = Int(c.extent.height)
        for (x, y) in [(1, 1), (w - 2, 1), (1, h - 2), (w - 2, h - 2)] {
            let px = colorEn(c, x: x, y: y)
            try esperar(px.b > 0.8 && px.r < 0.2, "(\(x), \(y)) debería ser del azul de la ventana y es \(px)")
        }
        try cercaColor(colorEn(c, x: w / 2, y: h / 2), colorEn(antes, x: w / 2, y: h / 2), 0.01)
        try cercaColor(colorEn(c, x: 1, y: h / 2), colorEn(antes, x: 1, y: h / 2), 0.01)
    }

    prueba("zoom fijo muestra la mitad izquierda") {
        let mitad = liso(verde, 800, 1000).composited(over: liso(azul, 1600, 1000))
        let z = BloqueZoom(inicio: 0, fin: 10, nivel: 2, modo: .fijo(centro: CGPoint(x: 0.25, y: 0.5)))
        let m = try motor(proyecto(zooms: [z]), eventos())
        let c = m.cuadro(en: 5, pantalla: mitad, camara: nil)
        try cercaColor(colorEn(c, x: 192, y: 108), verde)
        try cercaColor(colorEn(c, x: 334, y: 108), verde)
    }
    prueba("el cursor se dibuja encima") {
        let e = eventos(muestras: [MuestraMouse(t: 0, x: 800, y: 500, forma: .flecha)])
        let cur = EstiloCursor(nombre: "mac", tamano: 10, suavizado: 0.3, ocultarQuieto: false, pulsoClic: true)
        let m = try motor(proyecto(cursor: cur), e)
        let c = m.cuadro(en: 1, pantalla: pantallaAzul, camara: nil)
        try esperar(!parecido(colorEn(c, x: 194, y: 116), azul))
    }
    prueba("el cursor cae en el mismo lugar con una imagen a la mitad del tamaño nativo") {
        let e = eventos(muestras: [MuestraMouse(t: 0, x: 800, y: 500, forma: .flecha)])
        let cur = EstiloCursor(nombre: "mac", tamano: 10, suavizado: 0.3, ocultarQuieto: false, pulsoClic: true)
        let m = try motor(proyecto(cursor: cur), e)
        let completa = m.cuadro(en: 1, pantalla: pantallaAzul, camara: nil)
        let mitad = m.cuadro(en: 1, pantalla: liso(azul, 800, 500), camara: nil)
        try esperar(!parecido(colorEn(completa, x: 194, y: 116), azul))
        try esperar(!parecido(colorEn(mitad, x: 194, y: 116), azul), "el cursor no cayó en el centro con la imagen a la mitad")
    }
    prueba("motor: el cursor salta en el empalme sin deslizarse") {
        let cur = EstiloCursor(nombre: "mac", tamano: 10, suavizado: 0.3, ocultarQuieto: false, pulsoClic: true)
        let quieto = try motor(proyecto(cursor: cur), eventos(muestras: [MuestraMouse(t: 0, x: 1200, y: 500, forma: .flecha)]))
        // La última muestra antes 0,1 ms antes del empalme y la primera después 8 ms tarde, como con el registro a 120 Hz.
        var e = eventos(muestras: muestrasConEmpalme(desde: CGPoint(x: 400, y: 500), hasta: CGPoint(x: 1200, y: 500),
                                                     antes: 0.0001, despues: 0.008))
        let sinEmpalme = try motor(proyecto(cursor: cur), e)
        e.empalmes = [2]
        let conEmpalme = try motor(proyecto(cursor: cur), e)
        for t in [2.01, 2.2] {
            let referencia = quieto.cuadro(en: t, pantalla: pantallaAzul, camara: nil)
            try esperar(diferenciaMaxima(conEmpalme.cuadro(en: t, pantalla: pantallaAzul, camara: nil), referencia) <= 1,
                        "con el empalme el cursor no está ya del otro lado en \(t)")
        }
        try esperar(diferenciaMaxima(sinEmpalme.cuadro(en: 2.01, pantalla: pantallaAzul, camara: nil),
                                     quieto.cuadro(en: 2.01, pantalla: pantallaAzul, camara: nil)) > 1,
                    "sin el empalme el cursor ya llegó: la prueba no mide nada")
    }
    prueba("motor: cursor ilustrado") {
        let e = eventos(muestras: [MuestraMouse(t: 0, x: 800, y: 500, forma: .flecha)])
        func cuadro(_ nombre: String, _ variante: String = "") throws -> CIImage {
            let cur = EstiloCursor(nombre: nombre, tamano: 10, suavizado: 0.3, ocultarQuieto: false, pulsoClic: true, variante: variante)
            return try motor(proyecto(cursor: cur), e).cuadro(en: 1, pantalla: pantallaAzul, camara: nil)
        }
        let clasico = try cuadro("clasico"), espada = try cuadro("tecnomante", "espada")
        var distinto = false
        for y in 112...132 { for x in 190...210 {
            let a = colorEn(clasico, x: x, y: y), b = colorEn(espada, x: x, y: y)
            if abs(a.r - b.r) > 0.2 || abs(a.g - b.g) > 0.2 || abs(a.b - b.b) > 0.2 { distinto = true }
        } }
        try esperar(distinto, "la espada se ve igual que el Clásico junto al cursor")
        try cercaColor(colorEn(espada, x: 40, y: 40), colorEn(clasico, x: 40, y: 40), 1e-3)
    }
    prueba("motor: siempre el puntero") {
        func cuadro(_ forma: FormaCursor, siempre: Bool) throws -> CIImage {
            let e = eventos(muestras: [MuestraMouse(t: 0, x: 800, y: 500, forma: forma)])
            var cur = Estilo.porDefecto.cursor; cur.tamano = 10; cur.siemprePuntero = siempre
            return try motor(proyecto(cursor: cur), e).cuadro(en: 1, pantalla: pantallaAzul, camara: nil)
        }
        let flecha = try cuadro(.flecha, siempre: false)
        let manoSiempre = try cuadro(.mano, siempre: true), manoLibre = try cuadro(.mano, siempre: false)
        try esperar(diferenciaMaxima(manoSiempre, flecha) <= 1, "la mano con siempre el puntero no es la flecha")
        try esperar(diferenciaMaxima(manoLibre, flecha) > 1, "sin siempre el puntero la mano sale como la flecha")
    }
    prueba("motor: cursor oculto") {
        let muestras = [MuestraMouse(t: 0, x: 800, y: 500, forma: .flecha)]
        var cur = Estilo.porDefecto.cursor; cur.tamano = 10; cur.oculto = true
        let con = try motor(proyecto(cursor: cur), eventos(muestras: muestras, clics: [Clic(t: 0.9, x: 800, y: 500, boton: .izquierdo, baja: true)]))
        let vacio = try motor(proyecto(), eventos())
        try esperar(diferenciaMaxima(con.cuadro(en: 1, pantalla: pantallaAzul, camara: nil),
                                     vacio.cuadro(en: 1, pantalla: pantallaAzul, camara: nil)) <= 1,
                    "con el cursor oculto aparece cursor o efecto de clic")
    }
    // Un clic que baja en el centro de la pantalla en t = 1; el lienzo es de 384 x 216 y el centro cae en (192, 108).
    func cuadroDeClic(_ t: Double, anillo: Bool, onda: Bool, clic: Bool = true) throws -> CIImage {
        var cur = Estilo.porDefecto.cursor
        cur.tamano = 10; cur.oculto = false; cur.pulsoClic = anillo || onda; cur.onda = onda
        let clics = clic ? [Clic(t: 1, x: 800, y: 500, boton: .izquierdo, baja: true)] : []
        return try motor(proyecto(cursor: cur), eventos(muestras: [MuestraMouse(t: 0, x: 0, y: 0, forma: .flecha)], clics: clics))
            .cuadro(en: t, pantalla: pantallaAzul, camara: nil)
    }
    /// Verdadero si algún píxel a una distancia de `centro` entre `desde` y `hasta` px es más claro (rojo) que la pantalla azul.
    func hayAnilloClaro(_ img: CIImage, desde: Double, hasta: Double) -> Bool {
        for y in 0..<216 { for x in 0..<384 {
            let d = hypot(Double(x) + 0.5 - 192, Double(y) + 0.5 - 108)
            if d >= desde, d <= hasta, colorEn(img, x: x, y: y).r > 0.1 { return true }
        } }
        return false
    }
    prueba("motor: onda de clic") {
        // En t = 1,2 el disco mide lo que dice `radiosOnda` para el progreso del pulso, en puntos de la pantalla; el
        // lienzo da `pxPorPunto` px por punto (el área del contenido ya la fija "fondo alrededor y pantalla al centro").
        let c = try cuadroDeClic(1.2, anillo: false, onda: true)
        let clic = Clic(t: 1, x: 800, y: 500, boton: .izquierdo, baja: true)
        let pulso = try esperarUno(pulsos(en: 1.2, clics: [clic]))
        let pxPorPunto = try motor(proyecto(), eventos()).areaContenido.width / 1600
        let radio = ArteCursor.radiosOnda(progreso: pulso.progreso).disco * pxPorPunto
        try esperar(hayAnilloClaro(c, desde: 0.7 * radio, hasta: 0.95 * radio), "no hay onda junto al borde del disco")
        try esperar(colorEn(c, x: 192, y: 108).r < 0.1, "el centro de la onda se ve")
        let despues = try cuadroDeClic(1.5, anillo: false, onda: true), sin = try cuadroDeClic(1.5, anillo: false, onda: false, clic: false)
        try igual(diferenciaMaxima(despues, sin), 0)
    }
    prueba("motor: el anillo como hoy") {
        // En t = 1,2 el anillo mide el radio del pulso, en puntos de la pantalla (ver "motor: onda de clic").
        let c = try cuadroDeClic(1.2, anillo: true, onda: false)
        let clic = Clic(t: 1, x: 800, y: 500, boton: .izquierdo, baja: true)
        let pulso = try esperarUno(pulsos(en: 1.2, clics: [clic]))
        let pxPorPunto = try motor(proyecto(), eventos()).areaContenido.width / 1600
        let radio = pulso.radio * pxPorPunto
        try esperar(hayAnilloClaro(c, desde: radio - 1, hasta: radio + 1), "no hay anillo")
        try esperar(colorEn(c, x: 192, y: 108).r < 0.1, "el centro del anillo cambia")
    }
    prueba("motor: volver al inicio") {
        var muestras: [MuestraMouse] = []
        for i in 0...120 {
            let k = Double(i) / 120
            muestras.append(MuestraMouse(t: k, x: 200 + 1200 * k, y: 200 + 600 * k, forma: .flecha))
        }
        muestras.append(MuestraMouse(t: 10, x: 1400, y: 800, forma: .flecha))
        var cur = Estilo.porDefecto.cursor
        cur.tamano = 10; cur.suavizado = 0; cur.ocultarQuieto = false; cur.volverAlInicio = true
        var sinVuelta = cur; sinVuelta.volverAlInicio = false
        func eventosDe(_ ms: [MuestraMouse]) -> Eventos {
            Eventos(anchoPixeles: 1600, altoPixeles: 1000, escala: 1, duracion: 10, pantallaInicio: 0,
                    camaraInicio: nil, muestras: ms, clics: [])
        }
        let con = try motor(proyecto(cursor: cur), eventosDe(muestras))
        let quieto = try motor(proyecto(cursor: sinVuelta), eventosDe([MuestraMouse(t: 0, x: 200, y: 200, forma: .flecha)]))
        try esperar(diferenciaMaxima(con.cuadro(en: 10, pantalla: pantallaAzul, camara: nil),
                                     quieto.cuadro(en: 10, pantalla: pantallaAzul, camara: nil)) <= 2,
                    "al final el cursor no está donde empezó")
        let a = con.cuadro(en: 5, pantalla: pantallaAzul, camara: nil)
        try esperar(diferenciaMaxima(a, quieto.cuadro(en: 5, pantalla: pantallaAzul, camara: nil)) > 2, "a mitad del video ya volvió")
    }
    // Las muestras de "motor: volver al inicio": de (200, 200) a (1400, 800) en el primer segundo y quietas hasta t = 10.
    func muestrasDeIda() -> [MuestraMouse] {
        var ms: [MuestraMouse] = []
        for i in 0...120 {
            let k = Double(i) / 120
            ms.append(MuestraMouse(t: k, x: 200 + 1200 * k, y: 200 + 600 * k, forma: .flecha))
        }
        ms.append(MuestraMouse(t: 10, x: 1400, y: 800, forma: .flecha))
        return ms
    }
    func eventosDeVuelta(_ ms: [MuestraMouse]) -> Eventos {
        Eventos(anchoPixeles: 1600, altoPixeles: 1000, escala: 1, duracion: 10, pantallaInicio: 0,
                camaraInicio: nil, muestras: ms, clics: [])
    }
    prueba("motor: vuelta al inicio con suavizado alto") {
        var cur = Estilo.porDefecto.cursor
        cur.tamano = 10; cur.suavizado = 1; cur.ocultarQuieto = false; cur.volverAlInicio = true
        var sinVuelta = cur; sinVuelta.volverAlInicio = false
        let con = try motor(proyecto(cursor: cur), eventosDeVuelta(muestrasDeIda()))
        let quieto = try motor(proyecto(cursor: sinVuelta), eventosDeVuelta([MuestraMouse(t: 0, x: 200, y: 200, forma: .flecha)]))
        try esperar(diferenciaMaxima(con.cuadro(en: 10, pantalla: pantallaAzul, camara: nil),
                                     quieto.cuadro(en: 10, pantalla: pantallaAzul, camara: nil)) <= 2,
                    "con suavizado alto el cursor no termina donde empezó")
    }
    prueba("motor: el zoom no sigue la vuelta al inicio") {
        var cur = Estilo.porDefecto.cursor
        cur.volverAlInicio = true
        var sinVuelta = cur; sinVuelta.volverAlInicio = false
        let con = try motor(proyecto(cursor: cur), eventosDeVuelta(muestrasDeIda()))
        let sin = try motor(proyecto(cursor: sinVuelta), eventosDeVuelta(muestrasDeIda()))
        let a = con.posicionZoom(en: 9.95), b = sin.posicionZoom(en: 9.95)
        try cerca(Double(a.x), Double(b.x), 1e-12); try cerca(Double(a.y), Double(b.y), 1e-12)
        try cerca(Double(a.x), 1400.0 / 1600, 1e-3); try cerca(Double(a.y), 800.0 / 1000, 1e-3)
    }
    prueba("motor: variante desconocida") {
        let e = eventos(muestras: [MuestraMouse(t: 0, x: 800, y: 500, forma: .flecha)])
        func cuadro(_ variante: String) throws -> CIImage {
            let cur = EstiloCursor(nombre: "aula", tamano: 10, suavizado: 0.3, ocultarQuieto: false, pulsoClic: true, variante: variante)
            return try motor(proyecto(cursor: cur), e).cuadro(en: 1, pantalla: pantallaAzul, camara: nil)
        }
        let nada = try cuadro("nada"), lapiz = try cuadro(CatalogoCursores.varianteInicial("aula"))
        try igual(diferenciaMaxima(nada, lapiz), 0)
    }
    prueba("cámara con los tiempos precalculados") {
        let bs = [BloqueCamara(inicio: 0, fin: 3, posicion: .oculta), BloqueCamara(inicio: 3, fin: 6, posicion: .grande),
                  BloqueCamara(inicio: 6, fin: 10, posicion: .esquina(.inferiorDerecha))].map { b -> BloqueCamara in
            var b = b; b.transicion = 0.5; return b
        }
        let m = mapaC(), ec = Estilo.porDefecto.camara, l = CGSize(width: 1920, height: 1080)
        let inicios = bs.map { m.aFinal($0.inicio) }, fines = bs.map { m.aFinal($0.fin) }
        for k in 0...200 {
            let t = Double(k) * 0.05
            let i = m.instante(grabacion: t)
            let a = disposicionCamara(en: i, bloques: bs, estilo: ec, lienzo: l, mapa: m)
            let b = disposicionCamara(en: i, bloques: bs, estilo: ec, lienzo: l, iniciosFinal: inicios, finesFinal: fines)
            try cercaRect(b.rect, a.rect, 1e-9)
            try cerca(b.opacidad, a.opacidad, 1e-9)
        }
    }
    prueba("cámara en su círculo") {
        let m = try motor(proyecto(camara: true), eventos(camara: true))
        let c = m.cuadro(en: 1, pantalla: pantallaAzul, camara: liso(amarillo, 1280, 720))
        try cercaColor(colorEn(c, x: 354, y: 186), amarillo)
        try cercaColor(colorEn(c, x: 331, y: 163), azul)
    }
    prueba("sin cámara no se dibuja nada ahí") {
        let m = try motor(proyecto(camara: true), eventos(camara: true))
        let c = m.cuadro(en: 1, pantalla: pantallaAzul, camara: nil)
        try cercaColor(colorEn(c, x: 354, y: 186), rojo)
    }
    // Cámara en la esquina inferior derecha de 384 × 216: fondo y pantalla blancos, sin borde salvo que se diga.
    let blanco = RGBA(r: 1, g: 1, b: 1, a: 1)
    let grisCamara = RGBA(r: 0.5, g: 0.5, b: 0.5, a: 1)
    func cuadroCamara(forma: FormaCamara, borde: Double = 0, colorBorde: RGBA? = nil, sombra: Double = 0) throws -> (CIImage, CGRect) {
        var p = proyecto(fondo: .color(blanco), camara: true)
        p.estilo.camara.forma = forma
        p.estilo.camara.borde = borde
        p.estilo.camara.sombra = sombra
        if let c = colorBorde { p.estilo.camara.colorBorde = c }
        let m = try motor(p, eventos(camara: true))
        let rect = disposicionCamara(en: 1, bloques: p.camara, estilo: p.estilo.camara, lienzo: CGSize(width: 384, height: 216)).rect
        return (m.cuadro(en: 1, pantalla: liso(blanco, 1600, 1000), camara: liso(grisCamara, 640, 480)), rect)
    }
    prueba("cámara redondeada: como hoy") {
        let (c, r) = try cuadroCamara(forma: .redondeado)
        try cercaColor(colorEn(c, x: Int(r.minX), y: Int(r.minY)), blanco, 0.05)
        try cercaColor(colorEn(c, x: Int(r.midX), y: Int(r.midY)), grisCamara, 0.05)
    }
    prueba("cámara cuadrada: esquinas redondeadas") {
        let (c, r) = try cuadroCamara(forma: .cuadrado)
        try cerca(r.width, r.height, 1e-9)
        try cercaColor(colorEn(c, x: Int(r.minX), y: Int(r.minY)), blanco, 0.05)
        try cercaColor(colorEn(c, x: Int(r.midX), y: Int(r.midY)), grisCamara, 0.05)
    }
    prueba("cámara: color del borde") {
        let (c, r) = try cuadroCamara(forma: .cuadrado, borde: 16, colorBorde: rojo)
        try cercaColor(colorEn(c, x: Int(r.minX) + 1, y: Int(r.midY)), rojo, 0.05)
        try cercaColor(colorEn(c, x: Int(r.midX), y: Int(r.midY)), grisCamara, 0.05)
    }
    prueba("cámara: sombra") {
        let (sin, r) = try cuadroCamara(forma: .cuadrado)
        let (con, _) = try cuadroCamara(forma: .cuadrado, sombra: 1)
        let x = Int(r.midX), y = Int(r.maxY) + 3
        try esperar(colorEn(sin, x: x, y: y).r - colorEn(con, x: x, y: y).r >= 0.1, "la sombra no oscurece debajo de la cámara")
    }
    prueba("cámara: la sombra no deja bandas") {
        for forma in [FormaCamara.cuadrado, .redondeado, .circulo] {
            let (c, r) = try cuadroCamara(forma: forma, sombra: 1)
            let sigma = 0.16 * r.height
            let izq = colorEn(c, x: Int(r.minX - 3.5 * sigma), y: Int(r.midY))
            let arriba = colorEn(c, x: Int(r.midX), y: Int(r.minY - 3.5 * sigma))
            for (donde, px) in [("izquierda", izq), ("arriba", arriba)] {
                try esperar(px.r >= 0.98 && px.g >= 0.98 && px.b >= 0.98, "\(forma) \(donde): sombra con banda recta, color \(px)")
            }
        }
    }
    // Cámara grande con borde y sombra al 100 %, el caso que más pesa; `tope` 0 arma la sombra en vivo en cada cuadro.
    func motorSombra(forma: FormaCamara = .cuadrado, bloques: [BloqueCamara]? = nil, tope: Int = 2,
                     salida: Salida? = nil) throws -> Motor {
        var p = proyecto(fondo: .color(blanco), camara: true)
        if let s = salida { p.salida = s }
        p.camara = bloques ?? [BloqueCamara(inicio: 0, fin: 20, posicion: .grande)]
        p.estilo.camara.forma = forma
        p.estilo.camara.borde = AjusteEstilo.camaraBorde.rango.maximo
        p.estilo.camara.sombra = 1
        return try Motor(proyecto: p, eventos: eventos(camara: true), carpeta: URL(fileURLWithPath: NSTemporaryDirectory()),
                         topeSombrasCamara: tope)
    }
    let camaraGris = liso(grisCamara, 640, 480), pantallaBlanca = liso(blanco, 1600, 1000)
    prueba("cámara: la sombra quieta se desenfoca una sola vez") {
        let m = try motorSombra()
        for k in 0..<5 {
            _ = bytesCuadro(m.cuadro(en: 1 + Double(k) / 60, pantalla: pantallaBlanca, camara: camaraGris))
        }
        try igual(m.desenfoquesSombraCamara, 1)
    }
    prueba("cámara: la sombra guardada se ve igual que la recién calculada y que la armada en vivo") {
        for forma in [FormaCamara.cuadrado, .redondeado, .circulo] {
            let m = try motorSombra(forma: forma)
            let vivo = try motorSombra(forma: forma, tope: 0)
            let primero = m.cuadro(en: 1, pantalla: pantallaBlanca, camara: camaraGris)
            let segundo = m.cuadro(en: 1.5, pantalla: pantallaBlanca, camara: camaraGris)
            let hoy = vivo.cuadro(en: 1, pantalla: pantallaBlanca, camara: camaraGris)
            try igual(m.desenfoquesSombraCamara, 1)
            try esperar(diferenciaMaxima(primero, hoy) <= 2, "\(forma): la guardada difiere de la armada en vivo")
            try esperar(diferenciaMaxima(segundo, hoy) <= 2, "\(forma): la reutilizada difiere de la armada en vivo")
        }
    }
    prueba("cámara: la sombra en la esquina a media resolución se ve igual que la armada en vivo") {
        // A 854 × 480 la esquina tiene sigma ≈ 16,9: se guarda a media resolución y su recorte cae dentro del lienzo.
        let salida = Salida(ancho: 854, alto: 480, fps: 60, codec: .h264)
        let esquina = [BloqueCamara(inicio: 0, fin: 20, posicion: .esquina(.inferiorDerecha))]
        for forma in [FormaCamara.cuadrado, .redondeado, .circulo] {
            let m = try motorSombra(forma: forma, bloques: esquina, salida: salida)
            let vivo = try motorSombra(forma: forma, bloques: esquina, tope: 0, salida: salida)
            let guardada = m.cuadro(en: 1, pantalla: pantallaBlanca, camara: camaraGris)
            let hoy = vivo.cuadro(en: 1, pantalla: pantallaBlanca, camara: camaraGris)
            try igual(m.sombrasCamaraGuardadas, 1)
            try esperar(diferenciaMaxima(guardada, hoy) <= 2, "\(forma): la guardada difiere de la armada en vivo")
        }
    }
    prueba("cámara: transiciones y desvanecimiento iguales con la sombra guardada") {
        let bloques = [BloqueCamara(inicio: 0, fin: 3, posicion: .esquina(.inferiorDerecha)),
                       BloqueCamara(inicio: 3, fin: 6, posicion: .grande), BloqueCamara(inicio: 6, fin: 10, posicion: .oculta)]
            .map { b -> BloqueCamara in var b = b; b.transicion = 0.5; return b }
        let m = try motorSombra(bloques: bloques)
        let vivo = try motorSombra(bloques: bloques, tope: 0)
        for t in [1, 3.1, 3.25, 3.4, 4, 4.5, 6.1, 6.25, 6.4, 1.5, 4.8] {
            let a = m.cuadro(en: t, pantalla: pantallaBlanca, camara: camaraGris)
            let b = vivo.cuadro(en: t, pantalla: pantallaBlanca, camara: camaraGris)
            try esperar(diferenciaMaxima(a, b) <= 2, "t = \(t): difiere de la armada en vivo")
        }
        // La esquina y la grande se desenfocan una vez cada una; los 3 cuadros de la transición de posición, en vivo.
        // El fundido a `.oculta` y las vueltas a 1,5 y 4,8 reutilizan las guardadas.
        try igual(m.desenfoquesSombraCamara, 5)
    }
    prueba("degradado: esquinas con los dos colores") {
        let a = RGBA(r: 1, g: 0, b: 0, a: 1), b = RGBA(r: 0, g: 0, b: 1, a: 1)
        let m = try motor(proyecto(fondo: .degradado(a, b, angulo: 135)), eventos())
        let c = m.cuadro(en: 1, pantalla: pantallaAzul, camara: nil)
        try esperar(colorEn(c, x: 1, y: 1).r > 0.9)
        try esperar(colorEn(c, x: 382, y: 214).b > 0.9)
    }
    prueba("motor: fondo de galería") {
        let m = try motor(proyecto(fondo: .galeria(id: "ondas:bosque")), eventos())
        let c = m.cuadro(en: 1, pantalla: pantallaAzul, camara: nil)
        guard let propio = FondosPropios.imagen("ondas:bosque", ancho: 384, alto: 216) else {
            throw Falla(description: "ondas:bosque no se dibujó")
        }
        try cercaColor(colorEn(c, x: 2, y: 2), colorEn(CIImage(cgImage: propio), x: 2, y: 2))
    }
    prueba("motor: galería desconocida usa el fondo de Seer") {
        let m = try motor(proyecto(fondo: .galeria(id: "aurora:nada")), eventos())
        let seer = try motor(proyecto(fondo: Estilo.porDefecto.fondo), eventos())
        try cercaColor(colorEn(m.cuadro(en: 1, pantalla: pantallaAzul, camara: nil), x: 2, y: 2),
                       colorEn(seer.cuadro(en: 1, pantalla: pantallaAzul, camara: nil), x: 2, y: 2))
    }
    prueba("encuadre: un bloque corto acorta sus transiciones en el video final") {
        let mapa = MapaTiempo(contenido: [Pedazo(inicio: 0, fin: 10, velocidad: 0.5)], duracion: 10)
        let z = BloqueZoom(inicio: 2, fin: 3, nivel: 2, modo: .fijo(centro: CGPoint(x: 0.5, y: 0.5)), transicion: 0.8)
        let e = Encuadre(zooms: [z], pistaCamara: PistaMouse(muestras: []), tamanoPuntos: CGSize(width: 1600, height: 1000), mapa: mapa)
        try cerca(e.rect(en: mapa.instante(grabacion: 2.4)).width, 0.5, 1e-9)
    }
    prueba("pulsos: duran lo mismo a ×4") {
        let mapa = MapaTiempo(contenido: [Pedazo(inicio: 0, fin: 10, velocidad: 4)], duracion: 10)
        let clic = Clic(t: 2, x: 100, y: 100, boton: .izquierdo, baja: true)
        let finales = clicsEnFinal([clic], mapa: mapa)
        try igual(pulsos(en: 0.94, clics: finales).count, 1)
        try igual(pulsos(en: 0.96, clics: finales).count, 0)
    }
    prueba("motor: posición del zoom") {
        let muestras = [MuestraMouse(t: 0, x: 200, y: 300, forma: .flecha), MuestraMouse(t: 5, x: 1200, y: 800, forma: .flecha)]
        let ev = eventos(muestras: muestras)
        let m = try motor(proyecto(), ev)
        let p = pistaDeZoom(ev).posicion(en: 2)
        let q = m.posicionZoom(en: 2)
        try cerca(q.x, p.x / ev.tamanoPuntos.width, 1e-9)
        try cerca(q.y, p.y / ev.tamanoPuntos.height, 1e-9)
    }
}

func pruebasImagenMotor() {
    prueba("motor: la imagen de un cuadro va en sRGB") {
        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
        let cuadro = CIImage(color: CIColor(red: 1, green: 0.1, blue: 0, alpha: 1, colorSpace: srgb)!)
            .cropped(to: CGRect(x: 0, y: 0, width: 4, height: 4))
        guard let img = Motor.imagen(cuadro, en: CGRect(x: 0, y: 0, width: 4, height: 4)) else { throw Falla(description: "sin imagen") }
        try igual(img.colorSpace?.name as String?, CGColorSpace.sRGB as String)
        guard let datos = img.dataProvider?.data, let p = CFDataGetBytePtr(datos) else { throw Falla(description: "sin datos") }
        try cerca(Double(p[0]), 255, 1)
        try cerca(Double(p[1]), 26, 1)
        try cerca(Double(p[2]), 0, 1)
    }
}

func pruebasEtiquetaReproductor() {
    prueba("motor: los cuadros del reproductor van etiquetados sRGB") {
        var b: CVPixelBuffer?
        guard CVPixelBufferCreate(nil, 4, 4, kCVPixelFormatType_32BGRA, nil, &b) == kCVReturnSuccess, let b else {
            throw Falla(description: "sin buffer")
        }
        Motor.etiquetarSRGB(b)
        func valor(_ clave: CFString) -> CFTypeRef? { CVBufferCopyAttachment(b, clave, nil) }
        try igual(valor(kCVImageBufferColorPrimariesKey) as? String, kCVImageBufferColorPrimaries_ITU_R_709_2 as String)
        try igual(valor(kCVImageBufferTransferFunctionKey) as? String, kCVImageBufferTransferFunction_sRGB as String)
        try igual(valor(kCVImageBufferYCbCrMatrixKey) as? String, kCVImageBufferYCbCrMatrix_ITU_R_709_2 as String)
        let espacio = valor(kCVImageBufferCGColorSpaceKey).map { $0 as! CGColorSpace }
        try igual(espacio?.name as String?, CGColorSpace.sRGB as String)
        // Se propagan: los copia quien copie el cuadro (la capa del reproductor los usa para convertir los colores).
        var modo = CVAttachmentMode.shouldNotPropagate
        _ = CVBufferCopyAttachment(b, kCVImageBufferTransferFunctionKey, &modo)
        try igual(modo, .shouldPropagate)
    }
}
