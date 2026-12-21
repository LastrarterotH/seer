import Foundation
import CoreGraphics
import AVFoundation

func pruebasReproduccion() {
    prueba("entradaDeTecla: con reanudación pendiente vale la velocidad guardada y la reversa posible") {
        var r = Reanudacion()
        let sin = entradaDeTecla(reanudacion: r, reproduciendo: true, velocidadDelJugador: 2, puedeReversaDelJugador: false)
        try igual(sin.velocidad, 2)
        try esperar(!sin.puedeReversa, "sin reanudación, la reversa del jugador")
        let pausa = entradaDeTecla(reanudacion: r, reproduciendo: false, velocidadDelJugador: 2, puedeReversaDelJugador: true)
        try igual(pausa.velocidad, 0)
        _ = r.empezar(tiempo: 3, velocidad: 4)
        let con = entradaDeTecla(reanudacion: r, reproduciendo: true, velocidadDelJugador: 0, puedeReversaDelJugador: false)
        try igual(con.velocidad, 4)
        try esperar(con.puedeReversa, "con reanudación, reversa posible")
        // L sube desde la velocidad que llevaba, y J no cae en retroceder.
        try igual(pasoJKL(.adelante, velocidad: con.velocidad, puedeReversa: con.puedeReversa), .reproducir(8))
        var r2 = Reanudacion()
        _ = r2.empezar(tiempo: 3, velocidad: 1)
        let e2 = entradaDeTecla(reanudacion: r2, reproduciendo: true, velocidadDelJugador: 0, puedeReversaDelJugador: false)
        try igual(pasoJKL(.atras, velocidad: e2.velocidad, puedeReversa: e2.puedeReversa), .reproducir(-1))
    }
    prueba("Reanudacion: turno, velocidad guardada, búsqueda que no termina y cancelar") {
        var r = Reanudacion()
        try esperar(!r.pendiente && r.cancelar() == nil, "sin nada pendiente")
        let t1 = r.empezar(tiempo: 2.5, velocidad: 1)
        try esperar(r.pendiente, "pendiente")
        try igual(r.llego(turno: t1 - 1, terminado: true, reproduciendo: true, enBucle: false), .nada)   // turno viejo
        try esperar(r.pendiente, "el turno viejo no la apaga")
        try igual(r.llego(turno: t1, terminado: true, reproduciendo: true, enBucle: false), .seguir(1))
        try esperar(!r.pendiente, "ya llegó")
        // En pausa y con bucle no hace nada.
        let t2 = r.empezar(tiempo: 3, velocidad: 2)
        try igual(r.llego(turno: t2, terminado: true, reproduciendo: false, enBucle: false), .nada)
        let t3 = r.empezar(tiempo: 3, velocidad: 2)
        try igual(r.llego(turno: t3, terminado: true, reproduciendo: true, enBucle: true), .nada)
        // Una búsqueda que no termina, reproduciendo: pausa y deja el tiempo para cancelar.
        let t4 = r.empezar(tiempo: 4, velocidad: 1)
        try igual(r.llego(turno: t4, terminado: false, reproduciendo: true, enBucle: false), .pausar)
        try esperar(r.pendiente, "sigue pendiente hasta cancelar")
        try igual(r.cancelar(), 4)
        try esperar(!r.pendiente && r.cancelar() == nil, "cancelar la deja sin pendiente")
        // L o J a mitad de la búsqueda cambian la velocidad guardada.
        let t5 = r.empezar(tiempo: 5, velocidad: 1)
        r.cambiarVelocidad(-2)
        try igual(r.llego(turno: t5, terminado: true, reproduciendo: true, enBucle: false), .seguir(-2))
        // Un segundo empezar con una pendiente conserva el tiempo y la velocidad del primero; solo el último turno vale.
        let a = r.empezar(tiempo: 6, velocidad: 4)
        let b = r.empezar(tiempo: 0, velocidad: 1)
        try igual(r.llego(turno: a, terminado: false, reproduciendo: true, enBucle: false), .nada)
        try esperar(r.pendiente, "el primero ya no es el vigente")
        try igual(r.llego(turno: b, terminado: true, reproduciendo: true, enBucle: false), .seguir(4))
        // Cancelar invalida el turno en camino.
        let c = r.empezar(tiempo: 7, velocidad: 1)
        try igual(r.cancelar(), 7)
        try igual(r.llego(turno: c, terminado: true, reproduciendo: true, enBucle: false), .nada)
    }
    prueba("sigueReproduciendoAlRearmar: solo con el mismo contenido, reproduciendo, sin bucle y sin motivo") {
        let a = [Pedazo(inicio: 0, fin: 4)], b = [Pedazo(inicio: 0, fin: 3)]
        func sigue(_ antes: [Pedazo]?, _ despues: [Pedazo], rep: Bool = true, bucle: Bool = false, motivo: Bool = false) -> Bool {
            sigueReproduciendoAlRearmar(contenidoAntes: antes, contenidoDespues: despues, reproduciendo: rep, enBucle: bucle,
                                        motivoSinReproducir: motivo)
        }
        try esperar(sigue(a, a), "el caso normal")
        try esperar(!sigue(a, b), "contenido distinto")
        try esperar(!sigue(nil, a), "sin armado anterior")
        try esperar(!sigue(a, a, rep: false), "en pausa")
        try esperar(!sigue(a, a, bucle: true), "en el bucle de escucha")
        try esperar(!sigue(a, a, motivo: true), "con motivo para no reproducir")
    }
    prueba("sigueElBucleAlRearmar: el bucle de escucha sigue con el mismo contenido y sin motivo") {
        let a = [Pedazo(inicio: 0, fin: 4)], b = [Pedazo(inicio: 0, fin: 3)]
        func sigue(_ antes: [Pedazo]?, _ despues: [Pedazo], bucle: Bool = true, motivo: Bool = false) -> Bool {
            sigueElBucleAlRearmar(contenidoAntes: antes, contenidoDespues: despues, enBucle: bucle, motivoSinReproducir: motivo)
        }
        try esperar(sigue(a, a), "entra la música con el bucle abierto")
        try esperar(!sigue(a, a, bucle: false), "sin bucle")
        try esperar(!sigue(a, b), "contenido distinto")
        try esperar(!sigue(nil, a), "sin armado anterior")
        try esperar(!sigue(a, a, motivo: true), "con motivo para no reproducir")
    }
    prueba("J, K y L") {
        try igual(pasoJKL(.adelante, velocidad: 0, puedeReversa: true), .reproducir(1))
        try igual(pasoJKL(.adelante, velocidad: 1, puedeReversa: true), .reproducir(2))
        try igual(pasoJKL(.adelante, velocidad: 2, puedeReversa: true), .reproducir(4))
        try igual(pasoJKL(.adelante, velocidad: 4, puedeReversa: true), .reproducir(8))
        try igual(pasoJKL(.adelante, velocidad: 8, puedeReversa: true), .reproducir(8))
        try igual(pasoJKL(.adelante, velocidad: -2, puedeReversa: true), .reproducir(1))
        try igual(pasoJKL(.atras, velocidad: 0, puedeReversa: true), .reproducir(-1))
        try igual(pasoJKL(.atras, velocidad: -1, puedeReversa: true), .reproducir(-2))
        try igual(pasoJKL(.atras, velocidad: 2, puedeReversa: true), .reproducir(-1))
        try igual(pasoJKL(.atras, velocidad: 0, puedeReversa: false), .retroceder(1))
        try igual(pasoJKL(.atras, velocidad: 2, puedeReversa: false), .retroceder(1))
        try igual(pasoJKL(.pausar, velocidad: 4, puedeReversa: true), .pausar)
        try igual(pasoJKL(.dividir, velocidad: 1, puedeReversa: true), nil)
    }

    prueba("reproducir: motivo") {
        try igual(motivoSinReproducir(grabando: true, duracionFinal: 0), .comun(.grabando))
        try igual(motivoSinReproducir(grabando: false, duracionFinal: 0), .todoCortado)
        try igual(motivoSinReproducir(grabando: false, duracionFinal: 1), nil)
    }

    prueba("reproducir: desde dónde") {
        let m = mapaC()
        try cerca(inicioAlReproducir(cabezal: 1, mapa: m, fps: 60), 1, 1e-12)
        try cerca(inicioAlReproducir(cabezal: 3, mapa: m, fps: 60), 4, 1e-12)
        try cerca(inicioAlReproducir(cabezal: 10, mapa: m, fps: 60), 0, 1e-12)
        try cerca(inicioAlReproducir(cabezal: 9.995, mapa: m, fps: 60), 0, 1e-12)
        let cortado = MapaTiempo(contenido: [Pedazo(inicio: 0, fin: 10, cortado: true)], duracion: 10)
        try cerca(inicioAlReproducir(cabezal: 5, mapa: cortado, fps: 60), 0, 1e-12)
    }

    prueba("vista previa: reproductor o cuadro quieto") {
        let m = mapaC()
        try igual(modoPrevia(cabezal: 1, recorrido: 5, arrastre: nil, reproduciendo: true, mapa: m), .reproductor(1))
        try igual(modoPrevia(cabezal: 1, recorrido: 5, arrastre: nil, reproduciendo: false, mapa: m), .quieto(5))
        try igual(modoPrevia(cabezal: 1, recorrido: 5, arrastre: 6, reproduciendo: false, mapa: m), .quieto(6))
        try igual(modoPrevia(cabezal: 3, recorrido: nil, arrastre: nil, reproduciendo: false, mapa: m), .quieto(3))
        try igual(modoPrevia(cabezal: 5, recorrido: nil, arrastre: nil, reproduciendo: false, mapa: m), .reproductor(5))
    }

    prueba("vista previa: tamaño") {
        try igual(tamanoPrevia(puntos: CGSize(width: 1100, height: 618.75), escala: 2), CGSize(width: 1920, height: 1080))
        try igual(tamanoPrevia(puntos: CGSize(width: 600, height: 337.5), escala: 2), CGSize(width: 1200, height: 674))
        try igual(tamanoPrevia(puntos: CGSize(width: 800, height: 450), escala: 1), CGSize(width: 800, height: 450))
    }

    prueba("vista previa: escena con 18 pt de margen, centrada") {
        // La de la maqueta: zona de 1440 × 415, escena 16:9 de 673 × 379 a 18 pt de arriba.
        try igual(rectEscena(zona: CGSize(width: 1440, height: 415), aspecto: 16.0 / 9),
                  CGRect(x: 384, y: 18, width: 673, height: 379))
        // Zona angosta: manda el ancho.
        try igual(rectEscena(zona: CGSize(width: 400, height: 415), aspecto: 16.0 / 9),
                  CGRect(x: 18, y: 106, width: 364, height: 204))
    }

    prueba("vista previa: la escena mide justo lo que dibuja el motor") {
        // Lo que dibuja el motor para una escena: medidas pares y, con "Como la grabación", el ancho sacado del alto.
        func cuadro(_ r: CGRect, _ escala: Double, _ p: ProporcionCuadro, _ g: CGSize) -> CGSize {
            let t = tamanoPrevia(puntos: r.size, escala: escala)
            return lienzoSalida(Salida(ancho: Int(t.width), alto: Int(t.height)), proporcion: p, grabacion: g)
        }
        let grabacion = CGSize(width: 1552, height: 970)
        // Sin Retina, cualquier tamaño de ventana: la escena y el cuadro miden lo mismo, y la escena cae en píxeles enteros.
        for (ancho, alto) in [(1440.0, 415.0), (1401.0, 640.0), (1234.0, 777.0), (1000.0, 901.0), (997.0, 612.0)] {
            for p in [ProporcionCuadro.dieciseisNovenos, .grabacion] {
                let aspecto = p == .grabacion ? 1552.0 / 970 : 16.0 / 9
                let zona = CGSize(width: ancho, height: alto)
                let r = escenaCalzada(zona: zona, aspecto: aspecto, escala: 1, proporcion: p, grabacion: grabacion)
                try igual(r.size, cuadro(r, 1, p, grabacion))
                try esperar(r.minX == r.minX.rounded() && r.minY == r.minY.rounded(), "la escena no cae en píxeles enteros: \(r)")
                try esperar(r.minX >= 0 && r.minY >= 0 && r.maxX <= ancho && r.maxY <= alto, "la escena se sale de la zona: \(r)")
                let antes = rectEscena(zona: zona, aspecto: aspecto)
                try esperar(abs(r.width - antes.width) <= 4 && abs(r.height - antes.height) <= 4, "cambió más de 4 px: \(antes) → \(r)")
            }
        }
        // El caso que se veía blando: la escena de 673 × 379 y el cuadro de 672 × 378, estirado un píxel.
        try igual(rectEscena(zona: CGSize(width: 1440, height: 415), aspecto: 16.0 / 9).size, CGSize(width: 673, height: 379))
        try igual(escenaCalzada(zona: CGSize(width: 1440, height: 415), aspecto: 16.0 / 9, escala: 1, proporcion: .dieciseisNovenos,
                                grabacion: grabacion), CGRect(x: 384, y: 19, width: 672, height: 378))
        // En Retina los puntos ya son píxeles pares: en 16:9 queda como estaba.
        try igual(escenaCalzada(zona: CGSize(width: 1440, height: 415), aspecto: 16.0 / 9, escala: 2, proporcion: .dieciseisNovenos,
                                grabacion: grabacion), rectEscena(zona: CGSize(width: 1440, height: 415), aspecto: 16.0 / 9))
        // Una escena más grande que el tope de la vista previa se sigue estirando: queda como la da rectEscena.
        let grande = CGSize(width: 2400, height: 1400)
        try igual(escenaCalzada(zona: grande, aspecto: 16.0 / 9, escala: 2, proporcion: .dieciseisNovenos, grabacion: grabacion),
                  rectEscena(zona: grande, aspecto: 16.0 / 9))
    }

    prueba("vista previa: la forma sale de la salida del proyecto y el motor se arma ya con ella") {
        let salida = Salida(ancho: 1920, alto: 1080)
        let todas: [ProporcionCuadro] = [.dieciseisNovenos, .nueveDieciseis, .cuatroQuintos, .grabacion]
        // Una pantalla y una ventana casi cuadrada: con ella, "Como la grabación" también dejaba pegado el 16:9.
        for grabacion in [CGSize(width: 1920, height: 1080), CGSize(width: 900, height: 860)] {
            for zona in [CGSize(width: 1268, height: 323), CGSize(width: 700, height: 900)] {
                for escala in [1.0, 2.0] {
                    for despues in todas {
                        let t = tamanoDeEscena(zona: zona, escala: escala, salida: salida, proporcion: despues, grabacion: grabacion)!
                        let lienzo = lienzoSalida(Salida(ancho: Int(t.width), alto: Int(t.height)), proporcion: despues, grabacion: grabacion)
                        let real = lienzoSalida(salida, proporcion: despues, grabacion: grabacion)
                        try cerca(Double(lienzo.width / lienzo.height), Double(real.width / real.height), 0.02)
                        // Lo que la vista pide al acomodarse es lo que ya se armó: no hay un segundo armado.
                        let r = escenaCalzada(zona: zona, aspecto: aspectoEscena(salida: salida, proporcion: despues, grabacion: grabacion),
                                              escala: escala, proporcion: despues, grabacion: grabacion)
                        try igual(tamanoPrevia(puntos: r.size, escala: escala), t)
                    }
                }
            }
        }
        try igual(tamanoDeEscena(zona: .zero, escala: 2, salida: salida, proporcion: .dieciseisNovenos, grabacion: .zero), nil)
    }

    prueba("composición: el origen ya calculado se usa sin volver a leer el video") {
        let cuadros = stride(from: 0.0, to: 3, by: 1.0 / 30).map { (t: $0, color: azul) }
        let c = try prepararCarpeta("comp-origen-dado", pantalla: cuadros, duracion: 3, camara: true)
        var avisos: [Aviso] = []
        let origenes = ComposicionEditada.origenesDeVideo(carpeta: c, avisos: &avisos)
        try igual(Set(origenes.keys), ["pantalla.mov", "camara.mov"])
        try cerca(origenes["pantalla.mov"]?.seconds ?? -1, 0, 1e-9)
        try cerca(origenes["camara.mov"]?.seconds ?? -1, 0, 1e-9)
        try esperar(avisos.isEmpty, "\(avisos)")
        // Un origen dado (0,5 s, que no es el del archivo) se usa tal cual.
        let e = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
        let p = try Proyecto.cargar(c.appendingPathComponent("proyecto.json"), eventos: e)
        let mapa = MapaTiempo(contenido: p.contenido, duracion: e.duracion)
        let comp = try ComposicionEditada(proyecto: p, eventos: e, carpeta: c, mapa: mapa, conVideo: true,
                                          origenes: ["pantalla.mov": CMTime(value: 24_000, timescale: 48_000),
                                                     "camara.mov": .zero])
        guard let id = comp.pistaPantalla, let pista = comp.composicion.track(withTrackID: id),
              let primera = pista.segments.first(where: { !$0.isEmpty }) else { throw Falla(description: "sin pista de pantalla") }
        try cerca(primera.timeMapping.source.start.seconds, 0.5, 1.0 / 48_000)
        try cerca(pista.timeRange.end.seconds, 2.5, 1.0 / 48_000)
        try esperar(comp.pistaCamara != nil, "falta la pista de cámara")
    }

    prueba("la nota Viendo no sale si lo que se ve es el cabezal") {
        try igual(hayNotaViendo(viendo: 29, cabezal: 29, fps: 60), false)
        try igual(hayNotaViendo(viendo: 29.008, cabezal: 29, fps: 60), false)     // menos de medio cuadro
        try igual(hayNotaViendo(viendo: 29 + 1.0 / 60, cabezal: 29, fps: 60), true)
        try igual(hayNotaViendo(viendo: 31.5, cabezal: 29, fps: 60), true)
    }
}
