import Foundation
import CoreGraphics
import CoreImage

// Tapar (Seer 1.5): zonas de la grabación que no deben verse. Las zonas, las tapas en la línea de tiempo, lo que se guarda,
// la selección y las teclas, y cómo las dibuja el motor.

private func eventosDe(_ duracion: Double) -> Eventos {
    Eventos(anchoPixeles: 1600, altoPixeles: 1000, escala: 1, duracion: duracion, pantallaInicio: 0, muestras: [], clics: [])
}

private func proyectoDe(_ duracion: Double = 60, tapas: [BloqueTapar] = []) -> Proyecto {
    var p = Proyecto.inicial(eventos: eventosDe(duracion))
    p.zooms = []
    p.bloquesTapar = tapas
    return p
}

private func tapa(_ i: Double, _ f: Double, _ zonas: [CGRect] = [zonaTaparNueva], _ e: EstiloTapar = .desenfocar) -> BloqueTapar {
    BloqueTapar(inicio: i, fin: f, zonas: zonas, estilo: e)
}

/// Ruido de colores opaco, un valor distinto en cada píxel: lo que mejor delata si algo se lee todavía.
private func ruido(_ ancho: Int, _ alto: Int) -> CIImage {
    let r = CGRect(x: 0, y: 0, width: ancho, height: alto)
    return CIFilter(name: "CIRandomGenerator")!.outputImage!.settingAlphaOne(in: r).cropped(to: r)
}

/// Los bytes RGBA8 de un rect de la imagen (en coordenadas de Core Image).
private func bytes(_ img: CIImage, _ r: CGRect) -> [UInt8] {
    var px = [UInt8](repeating: 0, count: Int(r.width) * Int(r.height) * 4)
    Motor.contexto().render(img, toBitmap: &px, rowBytes: Int(r.width) * 4, bounds: r, format: .RGBA8,
                            colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
    return px
}

/// Cuánto cambia el rojo de un píxel al de al lado, en promedio, dentro de un rect: alto en el ruido, casi nada si se tapó.
private func aspereza(_ img: CIImage, _ r: CGRect) -> Double {
    let px = bytes(img, r), w = Int(r.width), h = Int(r.height)
    var suma = 0.0, n = 0
    for y in 0..<h { for x in 0..<(w - 1) { suma += abs(Double(px[(y * w + x) * 4]) - Double(px[(y * w + x + 1) * 4])); n += 1 } }
    return suma / Double(max(n, 1))
}

func pruebasTapar() {
    prueba("una zona se queda dentro de la grabación y con su lado mínimo") {
        try cercaRect(zonaValida(CGRect(x: -0.1, y: 0.5, width: 0.3, height: 0.8))!, CGRect(x: 0, y: 0.5, width: 0.2, height: 0.5), 1e-12)
        try cercaRect(zonaValida(CGRect(x: 0.6, y: 0.6, width: -0.2, height: -0.1))!, CGRect(x: 0.4, y: 0.5, width: 0.2, height: 0.1), 1e-12)
        try igual(zonaValida(CGRect(x: 0.5, y: 0.5, width: 0.005, height: 0.3)), nil)
        try igual(zonaValida(CGRect(x: 1.2, y: 0.5, width: 0.3, height: 0.3)), nil)
        try igual(zonaValida(CGRect(x: .nan, y: 0.5, width: 0.3, height: 0.3)), nil)
    }

    prueba("mover una zona no la saca de la grabación ni le cambia el tamaño") {
        let z = CGRect(x: 0.7, y: 0.1, width: 0.2, height: 0.1)
        try cercaRect(zonaMovida(z, delta: CGPoint(x: 0.05, y: 0.05)), CGRect(x: 0.75, y: 0.15, width: 0.2, height: 0.1))
        try cercaRect(zonaMovida(z, delta: CGPoint(x: 0.5, y: -0.5)), CGRect(x: 0.8, y: 0, width: 0.2, height: 0.1))
    }

    prueba("estirar una esquina deja quieta la opuesta") {
        let z = CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.2)
        // Abajo a la derecha hasta (0,9; 0,7): arriba a la izquierda no se mueve.
        try cercaRect(zonaPorEsquina(z, esquina: 3, a: CGPoint(x: 0.9, y: 0.7)), CGRect(x: 0.2, y: 0.2, width: 0.7, height: 0.5))
        // Arriba a la izquierda más allá de la opuesta: se detiene a un lado mínimo de ella.
        try cercaRect(zonaPorEsquina(z, esquina: 0, a: CGPoint(x: 0.9, y: 0.9)),
                      CGRect(x: 0.6 - ladoMinimoTapa, y: 0.4 - ladoMinimoTapa, width: ladoMinimoTapa, height: ladoMinimoTapa))
        // Fuera de la grabación: hasta el borde.
        try cercaRect(zonaPorEsquina(z, esquina: 1, a: CGPoint(x: 1.4, y: -0.3)), CGRect(x: 0.2, y: 0, width: 0.8, height: 0.4))
    }

    prueba("dibujar una zona arrastrando, en cualquier sentido") {
        try cercaRect(zonaDibujada(desde: CGPoint(x: 0.6, y: 0.5), hasta: CGPoint(x: 0.2, y: 0.3))!,
                      CGRect(x: 0.2, y: 0.3, width: 0.4, height: 0.2))
        try igual(zonaDibujada(desde: CGPoint(x: 0.6, y: 0.5), hasta: CGPoint(x: 0.605, y: 0.7)), nil)
    }

    prueba("T agrega una tapa de 3 s en el cabezal, sin pisar a la siguiente") {
        var p = proyectoDe(60, tapas: [tapa(10, 12)])
        try igual(p.agregarTapar(en: 2, duracion: 60, fps: 30), 0)
        try igual(p.bloquesTapar.map(\.inicio), [2, 10])
        try igual(p.bloquesTapar[0].fin, 5)
        try igual(p.bloquesTapar[0].zonas, [zonaTaparNueva])
        try igual(p.bloquesTapar[0].estilo, .desenfocar)
        try igual(p.agregarTapar(en: 8.5, duracion: 60, fps: 30), 1)          // hasta la siguiente
        try igual(p.bloquesTapar[1].fin, 10)
        try igual(p.agregarTapar(en: 11, duracion: 60, fps: 30), nil)         // dentro de una tapa
        try igual(p.agregarTapar(en: 9.9, duracion: 60, fps: 30), nil)        // no caben 6 cuadros
        try igual(p.agregarTapar(en: 59, duracion: 60, fps: 30), 3)           // hasta el final
        try igual(p.bloquesTapar[3].fin, 60)
        try esperar(!p.cabeTapar(en: 4, duracion: 60, fps: 30))
        try esperar(p.cabeTapar(en: 20, duracion: 60, fps: 30))
    }

    prueba("arrastrar en la barra crea una tapa sobre lo arrastrado, recortada por sus vecinas") {
        var p = proyectoDe(60, tapas: [tapa(10, 12), tapa(20, 22)])
        try igual(p.agregarTapar(desde: 18, hasta: 14, duracion: 60, fps: 30), 1)   // hacia atrás
        try igual([p.bloquesTapar[1].inicio, p.bloquesTapar[1].fin], [14, 18])
        var q = proyectoDe(60, tapas: [tapa(10, 12), tapa(20, 22)])
        try igual(q.agregarTapar(desde: 15, hasta: 40, duracion: 60, fps: 30), 1)    // se detiene en la siguiente
        try igual([q.bloquesTapar[1].inicio, q.bloquesTapar[1].fin], [15, 20])
        try igual(q.agregarTapar(desde: 13, hasta: 5, duracion: 60, fps: 30), 1)     // y en la anterior
        try igual([q.bloquesTapar[1].inicio, q.bloquesTapar[1].fin], [12, 13])
        var r = proyectoDe(60, tapas: [tapa(10, 12)])
        try igual(r.agregarTapar(desde: 11, hasta: 30, duracion: 60, fps: 30), nil)  // empieza dentro de una tapa
        try igual(r.agregarTapar(desde: 30, hasta: 30.1, duracion: 60, fps: 30), nil) // menos de 6 cuadros
        try igual(r.bloquesTapar.count, 1)
    }

    prueba("mover y estirar una tapa sin pisar a sus vecinas") {
        var p = proyectoDe(60, tapas: [tapa(10, 12), tapa(20, 22)])
        p.moverTapar(0, aInicio: 19, duracion: 60)
        try igual([p.bloquesTapar[0].inicio, p.bloquesTapar[0].fin], [18, 20])
        p.moverTapar(1, aInicio: 70, duracion: 60)
        try igual([p.bloquesTapar[1].inicio, p.bloquesTapar[1].fin], [58, 60])
        p.fijarBordeTapar(0, inicio: false, a: 59, duracion: 60, fps: 30)
        try igual(p.bloquesTapar[0].fin, 58)
        p.fijarBordeTapar(0, inicio: true, a: 57.99, duracion: 60, fps: 30)
        try cerca(p.bloquesTapar[0].inicio, 58 - 6.0 / 30, 1e-9)
    }

    prueba("zonas: agregar, cambiar y quitar; la última no se quita") {
        var p = proyectoDe(60, tapas: [tapa(10, 12)])
        let otra = p.zonaParaAgregar(0)
        try esperar(otra != zonaTaparNueva)
        try igual(p.agregarZonaTapar(0, otra), 1)
        p.cambiarZonaTapar(0, zona: 1, a: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.05))
        try igual(p.bloquesTapar[0].zonas[1], CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.05))
        p.cambiarZonaTapar(0, zona: 1, a: CGRect(x: 0.1, y: 0.1, width: 0.001, height: 0.05))      // inservible: no cambia
        try igual(p.bloquesTapar[0].zonas[1], CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.05))
        try esperar(p.quitarZonaTapar(0, zona: 0))
        try igual(p.bloquesTapar[0].zonas, [CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.05)])
        try esperar(!p.quitarZonaTapar(0, zona: 0))
        try igual(p.bloquesTapar[0].zonas.count, 1)
        p.cambiarEstiloTapar(0, .solido)
        try igual(p.bloquesTapar[0].estilo, .solido)
    }

    prueba("un proyecto sin tapas se guarda sin la clave y uno de antes se abre") {
        let p = proyectoDe(60)
        let datos = try JSONEncoder().encode(p)
        try esperar(!String(decoding: datos, as: UTF8.self).contains("tapar"))
        var q = proyectoDe(60, tapas: [tapa(1, 4, [CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.1)], .pixelar)])
        q.bloquesTapar[0].zonas.append(CGRect(x: 0.5, y: 0.5, width: 0.1, height: 0.1))
        let leido = try JSONDecoder().decode(Proyecto.self, from: JSONEncoder().encode(q))
        try igual(leido.bloquesTapar, q.bloquesTapar)
        // Un estilo que esta versión no conoce se lee como desenfocar, y una zona inservible se descarta.
        let raro = #"{"inicio": 1, "fin": 2, "estilo": "acuarela", "zonas": [[[0.1, 0.1], [0.2, 0.2]], [[0.5, 0.5], [0, 0.2]]]}"#
        let b = try JSONDecoder().decode(BloqueTapar.self, from: Data(raro.utf8))
        try igual(b.estilo, .desenfocar)
        try igual(b.zonas, [CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2)])
    }

    prueba("la barra Tapar está siempre, bajo Zoom") {
        let p = proyectoDe(60)
        try igual(barrasDelEditor(eventos: eventosDe(60), proyecto: p, carriles: []), [.contenido, .zoom, .tapar])
    }

    prueba("una tapa elegida: vale mientras exista y el cabezal esté en ella") {
        let p = proyectoDe(60, tapas: [tapa(10, 12)])
        try igual(seleccionValida(.tapar(0), proyecto: p), .tapar(0))
        try igual(seleccionValida(.tapar(1), proyecto: p), nil)
        try igual(seleccionTrasMoverCabezal(.tapar(0), cabezal: 12, proyecto: p, fps: 30), .tapar(0))
        try igual(seleccionTrasMoverCabezal(.tapar(0), cabezal: 12.5, proyecto: p, fps: 30), nil)
        try esperar(zonasVisibles(seleccion: .tapar(0), t: 11, proyecto: p, fps: 30))
        try esperar(!zonasVisibles(seleccion: .tapar(0), t: 13, proyecto: p, fps: 30))
        try igual(tiempoDentroDeTapar(15, tapa: p.bloquesTapar[0], fps: 30), 12)
    }

    prueba("con una tapa elegida, la vista previa va sin zoom y sin esa tapa") {
        var p = proyectoDe(60, tapas: [tapa(10, 12), tapa(20, 22)])
        p.zooms = [BloqueZoom(inicio: 9, fin: 13, nivel: 2, modo: .sigueMouse)]
        let v = proyectoParaVistaPrevia(p, seleccion: .tapar(1))
        try igual(v.zooms, [])
        try igual(v.bloquesTapar, [p.bloquesTapar[0]])
        try igual(proyectoParaVistaPrevia(p, seleccion: nil), p)
    }

    prueba("teclas: T agrega, ⌫ quita, ⌥ flechas mueven") {
        try igual(accionTecla(caracteres: "t", codigo: 17, comando: false, opcion: false, control: false, mayusculas: false), .tapar)
        try igual(accionTecla(caracteres: "T", codigo: 17, comando: false, opcion: false, control: false, mayusculas: true), .tapar)
        try igual(ordenTecla(.tapar, seleccion: nil, rango: nil), .agregarTapar)
        try igual(ordenTecla(.quitar, seleccion: .tapar(2), rango: nil), .quitarTapar(2))
        try igual(ordenTecla(.moverElegido(-1), seleccion: .tapar(2), rango: nil), .moverTapar(2, -1))
        try igual(ordenTecla(.quitar, seleccion: nil, rango: RangoMarcado(barra: .tapar, inicio: 1, fin: 2)), .aviso(.eligeAlgo))
    }

    prueba("los bordes de las tapas atraen el imán, menos los de la que se arrastra") {
        let p = proyectoDe(60, tapas: [tapa(10, 12), tapa(20, 22)])
        let todas = anclas(proyecto: p, clics: [], cabezal: 0, excluir: .tapar(0)).filter { $0.tipo == .tapar }.map(\.t)
        try igual(todas, [20, 22])
    }

    prueba("la fila de una tapa") {
        let p = proyectoDe(60, tapas: [tapa(10, 12.5, [zonaTaparNueva, CGRect(x: 0.1, y: 0.1, width: 0.1, height: 0.1)], .pixelar)])
        try igual(contenidoFila(proyecto: p, seleccion: .tapar(0), rango: nil, mapa: MapaTiempo.identidad(duracion: 60)),
                  .tapar(FilaTapar(duracion: "2,50 s", estilo: .pixelar, zonas: 2, ayuda: ayudaFilaTapar)))
        try igual(rotuloTapar(p.bloquesTapar[0]), "Pixelar · 2 zonas")
        try igual(rotuloTapar(tapa(1, 2)), "Desenfocar")
    }

    prueba("solo se dibujan las tapas del instante, con su último instante incluido") {
        let b = [tapa(10, 12), tapa(12, 14, [zonaTaparNueva], .solido)]
        try igual(tapasActivas(b, en: 9.99).count, 0)
        try igual(tapasActivas(b, en: 10).map(\.estilo), [.desenfocar])
        try igual(tapasActivas(b, en: 11).map(\.estilo), [.desenfocar])
        try igual(tapasActivas(b, en: 12).map(\.estilo), [.desenfocar, .solido])     // en la unión, las dos
        try igual(tapasActivas(b, en: 14).map(\.estilo), [.solido])                   // el fin también se tapa
        try igual(tapasActivas(b, en: 14.01).count, 0)
    }

    // MARK: Motor

    let pantalla = ruido(1600, 1000)
    // La zona (0,25; 0,3; 0,5; 0,4) en píxeles de Core Image (origen abajo): x 400…1200, y 300…700.
    let zona = CGRect(x: 0.25, y: 0.3, width: 0.5, height: 0.4)
    let dentro = CGRect(x: 600, y: 400, width: 200, height: 100)
    let fuera = CGRect(x: 40, y: 40, width: 200, height: 100)

    prueba("desenfocar: dentro ya no se distingue nada y fuera queda igual") {
        let t = Motor.tapada(pantalla, zona: zona, en: pantalla.extent, estilo: .desenfocar, escala: 1)
        try esperar(aspereza(pantalla, dentro) > 40, "el ruido de prueba no es ruido")
        try esperar(aspereza(t, dentro) < 2, "dentro: \(aspereza(t, dentro))")
        try igual(bytes(t, fuera), bytes(pantalla, fuera))
        try cercaRect(t.extent, pantalla.extent)
    }

    prueba("pixelar: cuadros parejos de al menos 10 px") {
        let t = Motor.tapada(pantalla, zona: zona, en: pantalla.extent, estilo: .pixelar, escala: 1)
        // Los cuadros parten en la esquina de la zona (400, 300) y miden 40 px (lado 400 / 5, entre 10 y 40).
        let celda = bytes(t, CGRect(x: 401, y: 301, width: 38, height: 38))
        try esperar(Set(stride(from: 0, to: celda.count, by: 4).map { celda[$0] }).count == 1, "un cuadro no es parejo")
        try esperar(aspereza(t, dentro) < 3)
        try igual(bytes(t, fuera), bytes(pantalla, fuera))
    }

    prueba("color liso: toda la zona de un mismo color, el promedio") {
        let t = Motor.tapada(pantalla, zona: zona, en: pantalla.extent, estilo: .solido, escala: 1)
        let px = bytes(t, CGRect(x: 400, y: 300, width: 800, height: 400))
        try esperar(Set(stride(from: 0, to: px.count, by: 4).map { px[$0] }).count == 1, "la zona no es pareja")
        try cerca(Double(px[0]), 127, 12)                                     // el ruido promedia gris medio
        try igual(bytes(t, fuera), bytes(pantalla, fuera))
    }

    prueba("lo de fuera de la zona no se cuela en el desenfoque") {
        // Una pantalla blanca con la zona negra: tapada, la zona sigue negra hasta el borde.
        let blanca = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: 1600, height: 1000))
        let negra = CIImage(color: .black).cropped(to: CGRect(x: 400, y: 300, width: 800, height: 400)).composited(over: blanca)
        let t = Motor.tapada(negra, zona: zona, en: negra.extent, estilo: .desenfocar, escala: 1)
        let borde = bytes(t, CGRect(x: 400, y: 300, width: 1, height: 1))
        try esperar(borde[0] < 5, "el borde de la zona se aclaró: \(borde[0])")
    }

    prueba("el motor tapa solo dentro de la tapa, y la tapa sigue al contenido con zoom") {
        var p = proyectoDe(20, tapas: [tapa(2, 4, [zona])])
        p.salida = Salida(ancho: 1600, alto: 1000, fps: 30, codec: .h264)
        p.estilo.margen = 0
        p.estilo.proporcion = .grabacion
        let m = try Motor(proyecto: p, eventos: eventosDe(20), carpeta: URL(fileURLWithPath: NSTemporaryDirectory()))
        let antes = m.cuadro(en: 1, pantalla: pantalla, camara: nil)
        let durante = m.cuadro(en: 3, pantalla: pantalla, camara: nil)
        try esperar(aspereza(antes, dentro) > 40)
        try esperar(aspereza(durante, dentro) < 3, "durante: \(aspereza(durante, dentro))")
        // Con un zoom ×2 fijo en el centro, la zona (que va del 25 al 75 % del ancho) llena el cuadro: todo tapado.
        var z = p
        z.zooms = [BloqueZoom(inicio: 0, fin: 20, nivel: 2, modo: .fijo(centro: CGPoint(x: 0.5, y: 0.5)), transicion: 0)]
        let mz = try Motor(proyecto: z, eventos: eventosDe(20), carpeta: URL(fileURLWithPath: NSTemporaryDirectory()))
        let cerca = mz.cuadro(en: 3, pantalla: pantalla, camara: nil)
        try esperar(aspereza(cerca, CGRect(x: 300, y: 300, width: 1000, height: 400)) < 3)
    }
}
