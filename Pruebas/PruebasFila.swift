import Foundation

/// El contenido de muestra de la etapa 2 (duración 125, 60 cuadros por segundo).
private func muestra() -> Proyecto {
    var p = Proyecto.inicial(eventos: Eventos(anchoPixeles: 1, altoPixeles: 1, escala: 1, duracion: 125, pantallaInicio: 0,
                                              muestras: [], clics: []))
    p.contenido = [Pedazo(inicio: 0, fin: 18), Pedazo(inicio: 18, fin: 26, cortado: true), Pedazo(inicio: 26, fin: 48),
                   Pedazo(inicio: 48, fin: 62, velocidad: 2), Pedazo(inicio: 62, fin: 95),
                   Pedazo(inicio: 95, fin: 103, velocidad: 4), Pedazo(inicio: 103, fin: 125)]
    return p
}

private func fila(_ p: Proyecto, _ i: Int) -> ContenidoFila {
    contenidoFila(proyecto: p, pedazo: i, rango: nil, mapa: MapaTiempo(contenido: p.contenido, duracion: 125))
}

private func pedazoDe(_ c: ContenidoFila) throws -> FilaPedazo {
    guard case .pedazo(let f) = c else { throw Falla(description: "no es un pedazo: \(c)") }
    return f
}

func pruebasFila() {
    // Seer 1.2 (decisión 1): los tiempos de la fila son del video final. El contenido de muestra tiene un corte de 18 a
    // 26, un ×2 de 48 a 62 y un ×4 de 95 a 103; por eso 0:48 de la grabación se ve como 0:40.
    print("Fila de ajustes")

    prueba("fila: pedazo acelerado") {
        try igual(fila(muestra(), 3), .pedazo(FilaPedazo(duracion: "14,00 s", empieza: "0:40,00", termina: "0:47,00",
            empiezaActiva: true, terminaActiva: true, velocidad: 2, velocidadActiva: true, sonidoActivo: true, sonidoEfectivo: .acelerado,
            botonCorte: "Cortar", ayuda: "En el video final dura 0:07,00")))
    }

    prueba("fila: velocidad apagada en un pedazo cortado") {
        var p = muestra()
        try igual(try pedazoDe(fila(p, 1)).velocidadActiva, false)
        p.contenido[1].velocidad = 2
        try igual(try pedazoDe(fila(p, 1)).velocidadActiva, false)
        try igual(try pedazoDe(fila(p, 3)).velocidadActiva, true)
        // el sonido también: un pedazo cortado con velocidad distinta de 1 no sale en el video final
        try igual(try pedazoDe(fila(p, 1)).sonidoActivo, false)
        try igual(try pedazoDe(fila(p, 3)).sonidoActivo, true)
    }

    prueba("tecla de velocidad: un pedazo cortado no cambia y avisa") {
        var p = muestra()
        let antes = p.contenido
        try igual(velocidadPorTecla(&p, pedazo: 1, 4), AvisoEditor.pedazoCortado)
        try esperar(p.contenido == antes, "el pedazo cortado no debía cambiar")
        try igual(velocidadPorTecla(&p, pedazo: 0, 4), nil)
        try igual(p.contenido[0].velocidad, 4)
        try igual(velocidadPorTecla(&p, pedazo: 99, 4), nil)
    }

    prueba("fila: pedazo cortado, primero y último") {
        let p = muestra()
        let cortado = try pedazoDe(fila(p, 1))
        try igual(cortado.botonCorte, "Recuperar")
        try igual(cortado.ayuda, "No sale en el video final")
        try igual(cortado.sonidoActivo, false)
        try igual(try pedazoDe(fila(p, 0)).empiezaActiva, false)
        try igual(try pedazoDe(fila(p, 0)).terminaActiva, true)
        try igual(try pedazoDe(fila(p, 6)).terminaActiva, false)
        try igual(try pedazoDe(fila(p, 6)).empiezaActiva, true)
        try igual(try pedazoDe(fila(p, 5)).sonidoEfectivo, .acelerado)         // ×4 automático suena
        var q = p
        q.contenido[5].velocidad = 8
        try igual(try pedazoDe(fila(q, 5)).sonidoEfectivo, .silencio)          // ×8 automático, en silencio
        try igual(try pedazoDe(fila(q, 5)).sonidoActivo, true)
        try igual(try pedazoDe(fila(p, 2)).sonidoActivo, false)                // ×1: no hay qué elegir
    }

    prueba("fila: rango y atajos") {
        let p = muestra(), mapa = MapaTiempo(contenido: p.contenido, duracion: 125)
        try igual(contenidoFila(proyecto: p, pedazo: 3, rango: 43.2...45.6, mapa: mapa),
                  .rango(FilaRango(duracion: "2,40 s", desdeHasta: "0:35,20 a 0:37,60")))
        try igual(contenidoFila(proyecto: p, pedazo: nil, rango: nil, mapa: mapa), .atajos)
        try igual(contenidoFila(proyecto: p, pedazo: 99, rango: nil, mapa: mapa), .atajos)    // un índice que ya no existe
    }

    prueba("campos: flechas") {
        try cerca(pasoCampoTiempo(44.5, flecha: 1, mayusculas: false, fps: 60), 44.5 + 1.0 / 60, 1e-9)
        try cerca(pasoCampoTiempo(44.5, flecha: 1, mayusculas: true, fps: 60), 45.5, 1e-9)
        try cerca(pasoCampoTiempo(44.5, flecha: -1, mayusculas: true, fps: 60), 43.5, 1e-9)
        try cerca(pasoCampoTiempo(44.504, flecha: 0, mayusculas: false, fps: 60), 44.5, 1e-9)
        try cerca(pasoCampoTiempo(0, flecha: -1, mayusculas: false, fps: 60), 0, 1e-9)           // nunca antes de 0
        try cerca(pasoCampoVelocidad(2, flecha: 1, mayusculas: false), 2.1, 1e-9)
        try cerca(pasoCampoVelocidad(2, flecha: -1, mayusculas: true), 1, 1e-9)
        try cerca(pasoCampoVelocidad(20, flecha: 1, mayusculas: true), 20, 1e-9)
        try cerca(pasoCampoVelocidad(0.5, flecha: -1, mayusculas: false), 0.5, 1e-9)
        try cerca(pasoCampoVelocidad(1.3, flecha: 1, mayusculas: false), 1.4, 1e-9)               // sin ruido de coma flotante
    }

    prueba("campos: cuadro más cercano") {
        try cerca(cuadroMasCercano(44.504, fps: 60), 44.5, 1e-9)
        try cerca(cuadroMasCercano(66.6, fps: 30), 66.6, 1e-9)
        try cerca(cuadroMasCercano(-3, fps: 60), 0, 1e-9)
        try cerca(cuadroMasCercano(.nan, fps: 60), 0, 1e-9)
    }

    prueba("campos: confirmar") {
        try cerca(confirmarCampoTiempo("1:xx", actual: 3), 3, 1e-9)
        try cerca(confirmarCampoTiempo("1:06,60", actual: 3), 66.6, 1e-9)
        try cerca(confirmarCampoVelocidad("100", actual: 2), 20, 1e-9)
        try cerca(confirmarCampoVelocidad("0", actual: 2), 2, 1e-9)
        try cerca(confirmarCampoVelocidad("abc", actual: 2), 2, 1e-9)
        try cerca(confirmarCampoVelocidad("×1,5", actual: 2), 1.5, 1e-9)
        try cerca(confirmarCampoVelocidad("0,1", actual: 2), 0.5, 1e-9)
    }

    // Requisito: un tiempo escrito nunca queda fuera de la grabación.
    prueba("campos: un tiempo escrito se queda dentro de la grabación") {
        try cerca(confirmarCampoTiempo("9:59", actual: 3, duracion: 125), 125, 1e-9)             // más que la duración
        try cerca(confirmarCampoTiempo("2:05", actual: 3, duracion: 125), 125, 1e-9)
        try cerca(confirmarCampoTiempo("-5", actual: 3, duracion: 125), 3, 1e-9)                 // negativo: no se entiende
        try cerca(confirmarCampoTiempo("-0:05,00", actual: 3, duracion: 125), 3, 1e-9)
        // Y lo que llega a `fijarInicio` y `fijarFin` tampoco sale de los vecinos, aunque el campo dejara pasar algo.
        var p = muestra()
        p.fijarFin(5, confirmarCampoTiempo("9:59", actual: 103, duracion: 125), fps: 60)
        try cerca(p.contenido[5].fin, 125 - 0.1, 1e-9)                                           // el vecino conserva sus 6 cuadros
        try igual(p.contenido.last?.fin, 125)
        p.fijarInicio(5, -50, fps: 60)
        try cerca(p.contenido[5].inicio, p.contenido[4].inicio + 0.1, 1e-9)
        try igual(p.contenido.first?.inicio, 0)
    }

    prueba("atajos que caben") {
        let cien = (1...5).map { AtajoEditor(teclas: ["\($0)"], texto: "x") }
        try igual(atajosQueCaben(cien, ancho: 350) { _ in 100 }.count, 3)
        try igual(atajosQueCaben(cien, ancho: 332) { _ in 100 }.count, 3)
        try igual(atajosQueCaben(cien, ancho: 331) { _ in 100 }.count, 2)
        try igual(atajosQueCaben(cien, ancho: 50) { _ in 100 }.count, 0)
        try igual(atajosQueCaben(cien, ancho: 5000) { _ in 100 }.count, 5)
        try igual(atajosQueCaben(cien, ancho: 350) { _ in 100 }, Array(cien.prefix(3)))
    }

    prueba("campos: nivel") {
        try cerca(pasoCampoNivel(2, flecha: 1, mayusculas: false), 2.1, 1e-9)
        try cerca(pasoCampoNivel(4, flecha: 1, mayusculas: true), 4, 1e-9)
        try cerca(pasoCampoNivel(1.1, flecha: -1, mayusculas: false), 1.1, 1e-9)
        try cerca(pasoCampoNivel(2, flecha: 1, mayusculas: true), 2.5, 1e-9)
        try cerca(pasoCampoNivel(1.3, flecha: 1, mayusculas: false), 1.4, 1e-12)
        try cerca(confirmarCampoNivel("9", actual: 2), 4, 1e-9)
        try cerca(confirmarCampoNivel("abc", actual: 2), 2, 1e-9)
        try cerca(confirmarCampoNivel("×1,5", actual: 2), 1.5, 1e-9)
        try cerca(confirmarCampoNivel("2,5", actual: 2), 2.5, 1e-9)
        try cerca(confirmarCampoNivel("1.5", actual: 2), 1.5, 1e-9)
        try cerca(confirmarCampoNivel("2×", actual: 3), 2, 1e-9)
        try cerca(confirmarCampoNivel("0,5", actual: 2), 1.1, 1e-9)
    }

    /// El proyecto de muestra de la tarea 4: los zooms Z (el 2 a 1,5× fijo con transición 0,6) y la cámara K.
    func proyectoZoomCamara() -> Proyecto {
        var p = muestra()
        p.zooms = zoomsZ
        p.zooms[2].nivel = 1.5
        p.zooms[2].modo = .fijo(centro: CGPoint(x: 0.4, y: 0.6))
        p.zooms[2].transicion = 0.6
        p.camara = camaraK
        return p
    }
    func filaDe(_ s: Seleccion?, rango: RangoMarcado? = nil) -> ContenidoFila {
        let p = proyectoZoomCamara()
        return contenidoFila(proyecto: p, seleccion: s, rango: rango, mapa: MapaTiempo(contenido: p.contenido, duracion: 125))
    }

    prueba("fila: zoom") {
        try igual(filaDe(.zoom(2)), .zoom(FilaZoom(titulo: "Zoom 3", duracion: "7,40 s", nivel: 1.5, sigueMouse: false,
            empieza: "0:51,60", termina: "0:59,00", transicion: 0.6,
            ayuda: "En la vista previa: arrastra el recuadro o estira una esquina")))
        guard case .zoom(let f) = filaDe(.zoom(0)) else { throw Falla(description: "no es un zoom") }
        try igual(f.sigueMouse, true)
        try igual(f.titulo, "Zoom 1")
        try igual(f.transicion, BloqueZoom.transicionPorDefecto)
    }

    prueba("fila: cámara") {
        try igual(filaDe(.camara(1)), .camara(FilaCamara(duracion: "69,25 s", posicion: .esquina(.inferiorDerecha),
            empieza: "0:12,00", termina: "1:21,25", empiezaActiva: true, terminaActiva: true, transicion: 0.5,
            ayuda: "También puedes arrastrar la cámara en la vista previa")))
        guard case .camara(let primero) = filaDe(.camara(0)), case .camara(let ultimo) = filaDe(.camara(2)) else {
            throw Falla(description: "no es una cámara")
        }
        try igual(primero.empiezaActiva, false)
        try igual(primero.terminaActiva, true)
        try igual(ultimo.terminaActiva, false)
        try igual(ultimo.empiezaActiva, true)
        try igual(ultimo.posicion, .oculta)
    }

    prueba("fila: el rango gana y la de 3A sigue igual") {
        let rango = RangoMarcado(barra: .contenido, inicio: 43.2, fin: 45.6)
        let esperado = ContenidoFila.rango(FilaRango(duracion: "2,40 s", desdeHasta: "0:35,20 a 0:37,60"))
        try igual(filaDe(.zoom(0), rango: rango), esperado)
        try igual(filaDe(.camara(1), rango: rango), esperado)
        try igual(filaDe(nil), .atajos)
        try igual(filaDe(.zoom(9)), .atajos)                        // un índice que ya no existe
        try igual(filaDe(.camara(9)), .atajos)
        try igual(filaDe(.tramo(.voz, 0)), .atajos)                 // el tramo lo define la tarea 8
        let p = proyectoZoomCamara(), mapa = MapaTiempo(contenido: p.contenido, duracion: 125)
        try igual(contenidoFila(proyecto: p, pedazo: 3, rango: nil, mapa: mapa), filaDe(.pedazo(3)))
        try igual(contenidoFila(proyecto: p, pedazo: 3, rango: 43.2...45.6, mapa: mapa), esperado)
    }

    prueba("campos: transición") {
        try cerca(pasoCampoTransicion(0.8, flecha: 1, mayusculas: true), 1.3, 1e-12)
        try cerca(pasoCampoTransicion(0.8, flecha: 1, mayusculas: false), 0.9, 1e-12)
        try cerca(pasoCampoTransicion(2, flecha: 1, mayusculas: false), 2, 1e-12)
        try cerca(pasoCampoTransicion(0, flecha: -1, mayusculas: false), 0, 1e-12)
        try cerca(pasoCampoTransicion(0.3, flecha: -1, mayusculas: true), 0, 1e-12)
        try cerca(confirmarCampoTransicion("0,35", actual: 0.8), 0.35, 1e-12)
        try cerca(confirmarCampoTransicion("0.8 s", actual: 0.5), 0.8, 1e-12)
        try cerca(confirmarCampoTransicion("5", actual: 0.8), 2, 1e-12)
        try cerca(confirmarCampoTransicion("0", actual: 0.8), 0, 1e-12)
        try cerca(confirmarCampoTransicion("x", actual: 0.8), 0.8, 1e-12)
        try cerca(confirmarCampoTransicion("-1", actual: 0.8), 0.8, 1e-12)
        try igual(formatoNumero(0.8), "0,8")
        try igual(formatoNumero(2), "2")
        try igual(formatoNumero(0.35), "0,35")
        try igual(formatoNumero(0), "0")
    }

    prueba("fila: tramo") {
        var p = muestra()
        p.audio.voz = [TramoAudio(inicio: 41.15, fin: 41.85, volumen: 0)]
        p.audio.apps = [TramoAudio(inicio: 20, fin: 60, volumen: 0.4)]
        let mapa = MapaTiempo(contenido: p.contenido, duracion: 125)
        func f(_ s: Seleccion) -> ContenidoFila { contenidoFila(proyecto: p, seleccion: s, rango: nil, mapa: mapa) }
        try igual(f(.tramo(.voz, 0)), .tramo(FilaTramo(titulo: "Volumen de voz", duracion: "0,70 s", empieza: "0:33,15", termina: "0:33,85",
            volumen: 0, botonSilencio: "Devolver al 100 %", ayuda: "0 % es silencio; 100 % es el volumen grabado")))
        guard case .tramo(let a) = f(.tramo(.apps, 0)) else { throw Falla(description: "no es un tramo") }
        try igual(a.titulo, "Volumen de apps"); try igual(a.volumen, 40); try igual(a.botonSilencio, "Silenciar")
        try igual(a.duracion, "28,00 s")                         // 20 cae en el corte (unión 0:18) y 60 en el ×2 (0:46)
        try igual(f(.tramo(.voz, 5)), .atajos)                  // un índice que ya no existe
        p.audio.voz[0].volumen = 1.5
        guard case .tramo(let b) = f(.tramo(.voz, 0)) else { throw Falla(description: "no es un tramo") }
        try igual(b.volumen, 150)
    }

    prueba("fila: rango en audio") {
        let p = muestra(), mapa = MapaTiempo(contenido: p.contenido, duracion: 125)
        try igual(contenidoFila(proyecto: p, seleccion: nil, rango: RangoMarcado(barra: .audio(.voz), inicio: 43.2, fin: 45.6), mapa: mapa),
                  .rangoAudio(FilaRango(duracion: "2,40 s", desdeHasta: "0:35,20 a 0:37,60"), .voz))
        try igual(contenidoFila(proyecto: p, seleccion: nil, rango: RangoMarcado(barra: .contenido, inicio: 43.2, fin: 45.6), mapa: mapa),
                  .rango(FilaRango(duracion: "2,40 s", desdeHasta: "0:35,20 a 0:37,60")))
    }

    prueba("campos: porcentaje") {
        try igual(pasoCampoPorcentaje(40, flecha: 1, mayusculas: false, maximo: 200, pasoMayusculas: 25), 45)
        try igual(pasoCampoPorcentaje(40, flecha: 1, mayusculas: true, maximo: 200, pasoMayusculas: 25), 65)
        try igual(pasoCampoPorcentaje(195, flecha: 1, mayusculas: true, maximo: 200, pasoMayusculas: 25), 200)
        try igual(pasoCampoPorcentaje(0, flecha: -1, mayusculas: false, maximo: 200, pasoMayusculas: 25), 0)
        try igual(pasoCampoPorcentaje(70, flecha: 1, mayusculas: true, maximo: 100, pasoMayusculas: 10), 80)
        try igual(pasoCampoPorcentaje(95, flecha: 1, mayusculas: true, maximo: 100, pasoMayusculas: 10), 100)
        try igual(confirmarCampoPorcentaje("150 %", actual: 40, maximo: 200), 150)
        try igual(confirmarCampoPorcentaje("150", actual: 40, maximo: 200), 150)
        try igual(confirmarCampoPorcentaje("900", actual: 40, maximo: 200), 200)
        try igual(confirmarCampoPorcentaje("abc", actual: 40, maximo: 200), 40)
        try igual(confirmarCampoPorcentaje("-5", actual: 40, maximo: 200), 40)
        try igual(confirmarCampoPorcentaje("", actual: 40, maximo: 200), 40)
        try igual(confirmarCampoPorcentaje("0", actual: 40, maximo: 200), 0)
    }
}
