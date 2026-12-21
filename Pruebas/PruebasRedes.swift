import Foundation
import CoreGraphics
import CoreImage

// Formatos para redes (Seer 1.5): 9:16 y 4:5. El cuadro, el recorte que sigue al mouse, la cámara abajo, la vista previa y
// lo que se guarda.

private let verdeRedes = CIColor(red: 0.2, green: 0.6, blue: 0.2)
private let rojoCamara = CIColor(red: 0.8, green: 0.2, blue: 0.2)

private func liso(_ c: CIColor, _ ancho: Int, _ alto: Int) -> CIImage {
    CIImage(color: c).cropped(to: CGRect(x: 0, y: 0, width: ancho, height: alto))
}

/// Una grabación de 1600 × 1000 (o de `ancho` × `alto`) con el mouse quieto en `x`, y la cámara si se pide.
private func eventosRedes(mouseX: Double = 800, camara: Bool = false, ancho: Int = 1600, alto: Int = 1000) -> Eventos {
    Eventos(anchoPixeles: ancho, altoPixeles: alto, escala: 1, duracion: 20, pantallaInicio: 0,
            camaraInicio: camara ? 0 : nil,
            muestras: [MuestraMouse(t: 0, x: mouseX, y: Double(alto) / 2, forma: .flecha),
                       MuestraMouse(t: 20, x: mouseX, y: Double(alto) / 2, forma: .flecha)],
            clics: [])
}

private func proyectoRedes(_ proporcion: ProporcionCuadro, zooms: [BloqueZoom] = [], camara: [BloqueCamara] = [],
                           abajo: Bool = false, salida: Salida = Salida(ancho: 384, alto: 216, fps: 30, codec: .h264)) -> Proyecto {
    var e = Estilo.porDefecto
    e.fondo = .color(RGBA(r: 0, g: 0, b: 1, a: 1))
    e.proporcion = proporcion
    e.camaraAbajo = abajo
    e.cursor.oculto = true
    return Proyecto(estilo: e, zooms: zooms, camara: camara, salida: salida)
}

/// Los colores RGBA8 de un cuadro entero, por filas desde arriba. Se dibuja entero a propósito: un pedazo chico puede
/// salir bien aunque el cuadro entero no (lo escalado se pasaba de su rect).
private func filas(_ img: CIImage) -> (ancho: Int, alto: Int, px: [UInt8]) {
    let w = Int(img.extent.width), h = Int(img.extent.height)
    var px = [UInt8](repeating: 0, count: w * h * 4)
    Motor.contexto().render(img, toBitmap: &px, rowBytes: w * 4, bounds: img.extent, format: .RGBA8,
                            colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
    return (w, h, px)
}

/// El color dominante de un píxel: "r", "g", "b" (o "?" si no es claro). `y` desde arriba.
private func tono(_ c: (ancho: Int, alto: Int, px: [UInt8]), _ x: Int, _ yArriba: Int) -> String {
    let o = (yArriba * c.ancho + x) * 4
    let r = Int(c.px[o]), g = Int(c.px[o + 1]), b = Int(c.px[o + 2])
    if r > g + 40 && r > b + 40 { return "r" }
    if g > r + 40 && g > b + 40 { return "g" }
    if b > r + 40 && b > g + 40 { return "b" }
    return "?"
}

private let carpetaTemporal = URL(fileURLWithPath: NSTemporaryDirectory())

func pruebasRedes() {
    prueba("el cuadro de 9:16 y de 4:5 toma el lado corto de la salida") {
        let g = CGSize(width: 1600, height: 1000)
        try igual(lienzoSalida(Salida(ancho: 1920, alto: 1080), proporcion: .nueveDieciseis, grabacion: g), CGSize(width: 1080, height: 1920))
        try igual(lienzoSalida(Salida(ancho: 2560, alto: 1440), proporcion: .nueveDieciseis, grabacion: g), CGSize(width: 1440, height: 2560))
        try igual(lienzoSalida(Salida(ancho: 1920, alto: 1080), proporcion: .cuatroQuintos, grabacion: g), CGSize(width: 1080, height: 1350))
        try igual(lienzoSalida(Salida(ancho: 2560, alto: 1440), proporcion: .cuatroQuintos, grabacion: g), CGSize(width: 1440, height: 1800))
        // La escena de la vista previa ya viene con la forma: se queda igual.
        try igual(lienzoSalida(Salida(ancho: 540, alto: 960), proporcion: .nueveDieciseis, grabacion: g), CGSize(width: 540, height: 960))
        try igual(lienzoSalida(Salida(ancho: 600, alto: 750), proporcion: .cuatroQuintos, grabacion: g), CGSize(width: 600, height: 750))
        try igual(salidaReal(Salida(ancho: 1920, alto: 1080), proporcion: .nueveDieciseis, grabacion: g).ancho, 1080)
        // Una salida "Original" guardada de antes no pasa de 1440 de ancho.
        try igual(lienzoSalida(Salida(ancho: 3228, alto: 1816), proporcion: .nueveDieciseis, grabacion: g), CGSize(width: 1440, height: 2560))
        try igual(salidaReal(Salida(ancho: 1920, alto: 1080), proporcion: .nueveDieciseis, grabacion: g).alto, 1920)
    }

    prueba("en redes la grabación llena el cuadro, con cualquier margen, y no hay tamaño real") {
        var e = Estilo.porDefecto
        e.proporcion = .nueveDieciseis
        e.margen = 0.2
        let lienzo = CGSize(width: 1080, height: 1920)
        try igual(areaGrabacion(lienzo: lienzo, estilo: e, puntos: CGSize(width: 1600, height: 1000)),
                  CGRect(x: 0, y: 0, width: 1080, height: 1920))
        try igual(grabacionLlegaAlBorde(e), true)
        try igual(radioEsquinasEfectivo(e), 0)
        try igual(sombraOpacidadEfectiva(e), 0)
        try igual(tamanoReal(estilo: e, eventos: eventosRedes()), nil)
        try esperar(!ProporcionCuadro.dieciseisNovenos.recortaLaGrabacion && !ProporcionCuadro.grabacion.recortaLaGrabacion)
        try esperar(ProporcionCuadro.nueveDieciseis.recortaLaGrabacion && ProporcionCuadro.cuatroQuintos.recortaLaGrabacion)
    }

    prueba("el recorte sin zoom tiene la forma del área") {
        try igual(recorteBase(aspectoArea: 1.6, aspectoGrabacion: 1.6), CGSize(width: 1, height: 1))
        let v = recorteBase(aspectoArea: 9.0 / 16, aspectoGrabacion: 1.6)
        try cerca(Double(v.width), 9.0 / 16 / 1.6, 1e-12)
        try igual(v.height, 1)
        let a = recorteBase(aspectoArea: 2, aspectoGrabacion: 0.5)
        try igual(a.width, 1)
        try cerca(Double(a.height), 0.25, 1e-12)
        try igual(recorteBase(aspectoArea: 0, aspectoGrabacion: 1.6), CGSize(width: 1, height: 1))
    }

    prueba("el recorte sigue al mouse sin zoom y se queda dentro de la grabación") {
        let base = recorteBase(aspectoArea: 9.0 / 16, aspectoGrabacion: 1.6)
        func rect(_ x: Double, zooms: [BloqueZoom] = [], t: Double = 5) -> CGRect {
            let ev = eventosRedes(mouseX: x)
            return Encuadre(zooms: zooms, pistaCamara: pistaDeZoom(ev), tamanoPuntos: ev.tamanoPuntos).rect(en: Instante(grabacion: t, final: t), base: base)
        }
        let centro = rect(800)
        try cerca(Double(centro.midX), 0.5, 1e-9)
        try cerca(Double(centro.width), Double(base.width), 1e-12)
        try igual(centro.minY, 0)
        try igual(centro.height, 1)
        try cerca(Double(rect(0).minX), 0, 1e-12)                       // en la orilla se queda contra el borde
        try cerca(Double(rect(1600).maxX), 1, 1e-12)
        try cerca(Double(rect(600).midX), 600.0 / 1600, 1e-9)
        // Un zoom ×2 fijo, ya entrado: la mitad del recorte, centrado en su punto.
        let z = BloqueZoom(inicio: 0, fin: 10, nivel: 2, modo: .fijo(centro: CGPoint(x: 0.7, y: 0.4)), transicion: 0)
        let r = rect(200, zooms: [z])
        try cerca(Double(r.width), Double(base.width) / 2, 1e-12)
        try cerca(Double(r.height), 0.5, 1e-12)
        try cerca(Double(r.midX), 0.7, 1e-9)
        try cerca(Double(r.midY), 0.4, 1e-9)
        // Con la base de siempre, lo mismo que antes.
        let ev = eventosRedes(mouseX: 300)
        let e = Encuadre(zooms: [z], pistaCamara: pistaDeZoom(ev), tamanoPuntos: ev.tamanoPuntos)
        let i = Instante(grabacion: 5, final: 5)
        try igual(e.rect(en: i, base: recorteEntero), e.rect(en: i))
    }

    prueba("el recuadro del zoom toma la forma del recorte al moverlo y al estirarlo") {
        let base = CGSize(width: 0.25, height: 1)
        let r = rectZoomPleno(nivel: 2, objetivo: CGPoint(x: 0.5, y: 0.5), base: base)
        try cercaRect(r, CGRect(x: 0.4375, y: 0.25, width: 0.125, height: 0.5), 1e-12)
        let c = centroArrastrado(CGPoint(x: 0.5, y: 0.5), delta: CGPoint(x: 0.6, y: 0.6), nivel: 2, base: base)
        try cerca(Double(c.x), 1 - 0.0625, 1e-12)
        try cerca(Double(c.y), 0.75, 1e-12)
        // La esquina a 0,0625 de ancho y 0,25 de alto del centro: ×2 por cualquiera de los dos lados.
        try cerca(nivelPorEsquina(centro: CGPoint(x: 0.5, y: 0.5), esquina: CGPoint(x: 0.5625, y: 0.6), base: base), 2, 1e-9)
        try cerca(nivelPorEsquina(centro: CGPoint(x: 0.5, y: 0.5), esquina: CGPoint(x: 0.52, y: 0.75), base: base), 2, 1e-9)
    }

    prueba("la cámara abajo solo va en 9:16, si se pide y si hay cámara") {
        var e = Estilo.porDefecto
        e.camaraAbajo = true
        e.proporcion = .nueveDieciseis
        try igual(camaraAbajoAplica(e, hayCamara: true), true)
        try igual(camaraAbajoAplica(e, hayCamara: false), false)
        e.proporcion = .cuatroQuintos
        try igual(camaraAbajoAplica(e, hayCamara: true), false)
        e.proporcion = .nueveDieciseis
        e.camaraAbajo = false
        try igual(camaraAbajoAplica(e, hayCamara: true), false)
    }

    prueba("el reparto con la cámara abajo y sus transiciones no dejan rendijas") {
        let l = CGSize(width: 1080, height: 1920)
        try igual(repartoAbajo(.oculta, lienzo: l), RepartoAbajo(pantalla: CGRect(x: 0, y: 0, width: 1080, height: 1920),
                                                                camara: CGRect(x: 0, y: 1920, width: 1080, height: 840)))
        try igual(repartoAbajo(.esquina(.superiorIzquierda), lienzo: l),
                  RepartoAbajo(pantalla: CGRect(x: 0, y: 0, width: 1080, height: 1080), camara: CGRect(x: 0, y: 1080, width: 1080, height: 840)))
        try igual(repartoAbajo(.grande, lienzo: l).camara, CGRect(x: 0, y: 0, width: 1080, height: 1920))
        let posiciones: [PosicionCamara] = [.oculta, .esquina(.inferiorDerecha), .grande, .oculta, .grande, .esquina(.superiorDerecha)]
        let bs = posiciones.enumerated().map { BloqueCamara(inicio: Double($0.offset) * 2, fin: Double($0.offset) * 2 + 2, posicion: $0.element) }
        var t = 0.0
        while t < 12 {
            let r = repartoAbajo(en: Instante(grabacion: t, final: t), bloques: bs, lienzo: l,
                                 inicioFinal: { bs[$0].inicio }, finFinal: { bs[$0].fin })
            try esperar(r.camara.minY <= r.pantalla.maxY + 1e-9, "rendija en \(t): \(r)")
            try esperar(r.pantalla.minY == 0 && r.pantalla.maxY <= 1920 + 1e-9)
            t += 0.05
        }
        // Sin bloques, como oculta.
        try igual(repartoAbajo(en: Instante(grabacion: 1, final: 1), bloques: [], lienzo: l, inicioFinal: { _ in 0 }, finFinal: { _ in 0 }),
                  repartoAbajo(.oculta, lienzo: l))
    }

    prueba("el motor en 9:16 recorta donde está el mouse") {
        // Mitad izquierda verdeRedes, mitad derecha roja.
        let pantalla = liso(verdeRedes, 800, 1000).composited(over: liso(rojoCamara, 1600, 1000))
        for (x, esperado) in [(100.0, "g"), (1500.0, "r")] {
            let m = try Motor(proyecto: proyectoRedes(.nueveDieciseis), eventos: eventosRedes(mouseX: x), carpeta: carpetaTemporal)
            try igual(m.lienzo, CGSize(width: 216, height: 384))
            try igual(m.areaContenido, CGRect(x: 0, y: 0, width: 216, height: 384))
            let c = filas(m.cuadro(en: 5, pantalla: pantalla, camara: nil))
            for (px, py) in [(2, 2), (108, 192), (213, 381)] { try igual(tono(c, px, py), esperado) }
        }
        let m45 = try Motor(proyecto: proyectoRedes(.cuatroQuintos), eventos: eventosRedes(), carpeta: carpetaTemporal)
        try igual(m45.lienzo, CGSize(width: 216, height: 270))
    }

    prueba("la cámara en 9:16 se mide con el ancho") {
        let l = CGSize(width: 216, height: 384)
        let ec = Estilo.porDefecto.camara
        let r = disposicionCamara(en: 1, bloques: [BloqueCamara(inicio: 0, fin: 5, posicion: .esquina(.inferiorDerecha))], estilo: ec, lienzo: l, vertical: true).rect
        try cerca(Double(r.height), ec.tamano * 216, 1e-9)
        try cerca(Double(r.maxX), 216 - 32 * 216.0 / 1080, 1e-9)
        let g = disposicionCamara(en: 1, bloques: [BloqueCamara(inicio: 0, fin: 5, posicion: .grande)], estilo: ec, lienzo: l, vertical: true).rect
        try cerca(Double(g.width), 0.8 * 216, 1e-9)                    // grande cabe a lo ancho
        // En 16:9, como siempre.
        let h = disposicionCamara(en: 1, bloques: [BloqueCamara(inicio: 0, fin: 5, posicion: .grande)], estilo: ec,
                                  lienzo: CGSize(width: 384, height: 216)).rect
        try cerca(Double(h.height), 0.8 * 216, 1e-9)
    }

    prueba("el motor con la cámara abajo: oculta, abajo y grande, en el cuadro entero") {
        let bs = [BloqueCamara(inicio: 0, fin: 5, posicion: .oculta),
                  BloqueCamara(inicio: 5, fin: 10, posicion: .esquina(.inferiorDerecha)),
                  BloqueCamara(inicio: 10, fin: 15, posicion: .grande),
                  BloqueCamara(inicio: 15, fin: 20, posicion: .oculta)]
        // A 1080 × 1920, con una grabación y una cámara que se agrandan: así Core Image dibuja el cuadro por pedazos, y ahí lo
        // escalado se pasaba de su rect (pidiendo unos pocos píxeles salía bien).
        let m = try Motor(proyecto: proyectoRedes(.nueveDieciseis, camara: bs, abajo: true, salida: Salida(ancho: 1920, alto: 1080)),
                          eventos: eventosRedes(mouseX: 470, camara: true, ancho: 1522, alto: 908), carpeta: carpetaTemporal)
        try igual(m.lienzo, CGSize(width: 1080, height: 1920))
        let pantalla = liso(verdeRedes, 1522, 908), camara = liso(rojoCamara, 1920, 1080)
        try igual(m.camara(en: m.mapa.instante(grabacion: 7)), nil)       // abajo no se arrastra
        let oculta = filas(m.cuadro(en: 2, pantalla: pantalla, camara: camara))
        for y in [1, 1000, 1500, 1918] { try igual(tono(oculta, 540, y), "g") }
        let abajo = filas(m.cuadro(en: 7, pantalla: pantalla, camara: camara))
        for y in [1, 500, 1078] { try igual(tono(abajo, 540, y), "g") }     // el cuadrado de arriba: 1080 × 1080
        for y in [1082, 1500, 1918] { try igual(tono(abajo, 540, y), "r") }
        // Sin el cuadro de la cámara, debajo de la pantalla se ve el fondo: la pantalla no se sale de su cuadrado.
        let sinCamara = filas(m.cuadro(en: 7, pantalla: pantalla, camara: nil))
        for y in [1082, 1500, 1918] { try igual(tono(sinCamara, 540, y), "b") }
        let grande = filas(m.cuadro(en: 12, pantalla: pantalla, camara: camara))
        for y in [1, 1000, 1918] { try igual(tono(grande, 540, y), "r") }
        // A mitad de una transición no se asoma el fondo azul en ninguna fila.
        let mitad = filas(m.cuadro(en: m.mapa.instante(grabacion: 5.25), pantalla: pantalla, camara: camara))
        for y in stride(from: 0, to: 1920, by: 3) { try esperar(tono(mitad, 540, y) != "b", "fondo en la fila \(y)") }
        // Sin el pedido (o en 4:5) la cámara va en su esquina, como siempre.
        let normal = try Motor(proyecto: proyectoRedes(.nueveDieciseis, camara: bs), eventos: eventosRedes(camara: true),
                               carpeta: carpetaTemporal)
        try esperar(normal.camara(en: normal.mapa.instante(grabacion: 7)) != nil)
    }

    prueba("con un zoom o una tapa elegidos, la vista previa de redes muestra la grabación entera") {
        var p = proyectoRedes(.nueveDieciseis, zooms: [BloqueZoom(inicio: 1, fin: 3, nivel: 2, modo: .sigueMouse),
                                                       BloqueZoom(inicio: 6, fin: 8, nivel: 2, modo: .sigueMouse)])
        p.bloquesTapar = [BloqueTapar(inicio: 4, fin: 5, zonas: [zonaTaparNueva])]
        try igual(proporcionParaVistaPrevia(p, seleccion: nil), .nueveDieciseis)
        try igual(proporcionParaVistaPrevia(p, seleccion: .zoom(0)), .grabacion)
        try igual(proporcionParaVistaPrevia(p, seleccion: .tapar(0)), .grabacion)
        try igual(proporcionParaVistaPrevia(p, seleccion: .zoom(5)), .nueveDieciseis)
        let conZoom = proyectoParaVistaPrevia(p, seleccion: .zoom(0))
        try igual(conZoom.zooms.count, 0)
        try igual(conZoom.estilo.proporcion, .grabacion)
        try igual(proyectoParaVistaPrevia(p, seleccion: .tapar(0)).estilo.proporcion, .grabacion)
        // En 16:9, como siempre: solo sale el zoom elegido.
        var h = p
        h.estilo.proporcion = .dieciseisNovenos
        try igual(proyectoParaVistaPrevia(h, seleccion: .zoom(0)).zooms.count, 1)
        try igual(proyectoParaVistaPrevia(h, seleccion: .zoom(0)).estilo.proporcion, .dieciseisNovenos)
    }

    prueba("el recorte del proyecto en el tiempo, con la cámara abajo") {
        let bs = [BloqueCamara(inicio: 0, fin: 5, posicion: .oculta), BloqueCamara(inicio: 5, fin: 20, posicion: .esquina(.inferiorDerecha))]
        var p = proyectoRedes(.nueveDieciseis, camara: bs, abajo: true)
        p.salida = Salida(ancho: 1920, alto: 1080)
        let ev = eventosRedes(camara: true)
        let entera = recorteBaseDelProyecto(p, eventos: ev, en: 2, mapa: nil)
        try cerca(Double(entera.width), 9.0 / 16 / 1.6, 1e-9)
        let cuadrada = recorteBaseDelProyecto(p, eventos: ev, en: 8, mapa: nil)
        try cerca(Double(cuadrada.width), 1 / 1.6, 1e-9)                  // la pantalla arriba es un cuadrado
        p.estilo.proporcion = .dieciseisNovenos
        try igual(recorteBaseDelProyecto(p, eventos: ev, en: 8, mapa: nil), CGSize(width: 1, height: 1))
    }

    prueba("la proporción y la cámara abajo se guardan; un proyecto viejo abre en 16:9") {
        var e = Estilo.porDefecto
        e.proporcion = .cuatroQuintos
        e.camaraAbajo = true
        let vuelta = try JSONDecoder().decode(Estilo.self, from: JSONEncoder().encode(e))
        try igual(vuelta.proporcion, .cuatroQuintos)
        try igual(vuelta.camaraAbajo, true)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Estilo.porDefecto)) as! [String: Any]
        json.removeValue(forKey: "camaraAbajo")
        json["proporcion"] = "algoQueNoExiste"
        let viejo = try JSONDecoder().decode(Estilo.self, from: JSONSerialization.data(withJSONObject: json))
        try igual(viejo.camaraAbajo, false)
        try igual(viejo.proporcion, .dieciseisNovenos)
    }

    prueba("la miniatura de un estilo de redes sale apaisada") {
        var e = Estilo.porDefecto
        e.proporcion = .nueveDieciseis
        let img = MiniaturaEstilo.imagen(e, carpeta: carpetaTemporal)
        try igual(img?.width, MiniaturaEstilo.ancho)
        try igual(img?.height, MiniaturaEstilo.alto)
    }

    prueba("la fila de un bloque de cámara dice qué hace cada posición con la cámara abajo") {
        var p = proyectoRedes(.nueveDieciseis, camara: [BloqueCamara(inicio: 0, fin: 20, posicion: .esquina(.inferiorDerecha))], abajo: true)
        guard case .camara(let f) = contenidoFila(proyecto: p, seleccion: .camara(0), rango: nil, mapa: MapaTiempo(contenido: [], duracion: 20))
        else { throw Falla(description: "no es la fila de cámara") }
        try igual(f.ayuda, ayudaFilaCamaraAbajo)
        p.estilo.camaraAbajo = false
        guard case .camara(let g) = contenidoFila(proyecto: p, seleccion: .camara(0), rango: nil, mapa: MapaTiempo(contenido: [], duracion: 20))
        else { throw Falla(description: "no es la fila de cámara") }
        try igual(g.ayuda, "También puedes arrastrar la cámara en la vista previa")
    }

    prueba("la cámara se mide con el alto, como en la 1.4; solo en 9:16 y 4:5 con el ancho") {
        let alta = CGSize(width: 800, height: 1200)                       // "Como la grabación" de una ventana alta
        let estilo = Estilo.porDefecto.camara
        let bloque = [BloqueCamara(inicio: 0, fin: 1, posicion: .esquina(.inferiorDerecha))]
        let comoAntes = disposicionCamara(en: 0.5, bloques: bloque, estilo: estilo, lienzo: alta).rect
        try cerca(Double(comoAntes.height), estilo.tamano * 1200, 1e-6)
        let vertical = disposicionCamara(en: 0.5, bloques: bloque, estilo: estilo, lienzo: alta, vertical: true).rect
        try cerca(Double(vertical.height), estilo.tamano * 800, 1e-6)
        try igual(ladoDeReferencia(CGSize(width: 1920, height: 1080), vertical: false), 1080)
        try igual(ladoDeReferencia(CGSize(width: 1080, height: 1920), vertical: true), 1080)
    }
}
