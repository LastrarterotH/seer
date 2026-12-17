import Foundation

// La opción "Original" al exportar: el tamaño de la grabación, o el doble si es de una pantalla sin Retina.

private func grabacion(_ ancho: Int, _ alto: Int, escala: Double) -> Eventos {
    Eventos(anchoPixeles: ancho, altoPixeles: alto, escala: escala, duracion: 20, pantallaInicio: 0, muestras: [], clics: [])
}

private func estilo(_ proporcion: ProporcionCuadro, margen: Double = 0) -> Estilo {
    var e = Estilo.porDefecto
    e.proporcion = proporcion
    e.margen = margen
    return e
}

private func salida(alto: Int) -> Salida {
    var s = Salida()
    s.alto = alto
    s.ancho = alto == 1440 ? 2560 : 1920
    return s
}

func pruebasTamanoExportacion() {
    let monitor = grabacion(1630, 850, escala: 1)            // ventana en un monitor externo sin Retina
    let retina = grabacion(3288, 2060, escala: 2)            // ventana en la pantalla de un MacBook
    let chile = Locale(identifier: "es_CL")

    prueba("exportar Original: el alto de la grabación, par; el doble sin Retina") {
        try igual(altoOriginal(estilo: estilo(.grabacion), eventos: monitor), 1700)
        try igual(altoOriginal(estilo: estilo(.grabacion), eventos: retina), 2060)
        try igual(altoOriginal(estilo: estilo(.grabacion), eventos: grabacion(1001, 851, escala: 1)), 1702)
        try igual(altoOriginal(estilo: estilo(.dieciseisNovenos), eventos: retina), 2060)
        try igual(altoOriginal(estilo: estilo(.dieciseisNovenos), eventos: monitor), 1700)
    }

    prueba("exportar Original al doble: solo sin Retina y si cabe en 3840 × 2160") {
        try esperar(originalAlDoble(estilo: estilo(.grabacion), eventos: monitor))
        try esperar(!originalAlDoble(estilo: estilo(.grabacion), eventos: retina))
        // La ventana de 1552 × 970: 3104 × 1940, cada píxel convertido en cuatro.
        let ventana = grabacion(1552, 970, escala: 1)
        let s = salidaOriginal(Salida(), estilo: estilo(.grabacion), eventos: ventana)
        let real = salidaReal(s, proporcion: .grabacion, grabacion: ventana.tamanoPuntos)
        try igual(real.ancho, 3104); try igual(real.alto, 1940)
        try cerca(agrandamiento(salida: s, estilo: estilo(.grabacion), eventos: ventana), 2, 0.001)
        // La pantalla entera de un monitor de 1080p cabe justo.
        let pantalla = grabacion(1920, 1080, escala: 1)
        try esperar(originalAlDoble(estilo: estilo(.grabacion), eventos: pantalla))
        try esperar(originalAlDoble(estilo: estilo(.dieciseisNovenos), eventos: pantalla))
        try igual(altoOriginal(estilo: estilo(.grabacion), eventos: pantalla), 2160)
        // Más grande ya no cabe: queda a su tamaño.
        let grande = grabacion(2560, 1440, escala: 1)
        try esperar(!originalAlDoble(estilo: estilo(.grabacion), eventos: grande))
        try igual(altoOriginal(estilo: estilo(.grabacion), eventos: grande), 1440)
        // Un monitor vertical: el alto no cabe al doble.
        try esperar(!originalAlDoble(estilo: estilo(.grabacion), eventos: grabacion(1440, 2560, escala: 1)))
        // Una ventana muy ancha y baja: con "Como la grabación" manda el ancho; en 16:9, el alto.
        let ancha = grabacion(2400, 600, escala: 1)
        try esperar(!originalAlDoble(estilo: estilo(.grabacion), eventos: ancha))
        try esperar(originalAlDoble(estilo: estilo(.dieciseisNovenos), eventos: ancha))
        try esperar(!originalAlDoble(estilo: estilo(.grabacion), eventos: grabacion(0, 0, escala: 1)))
    }

    prueba("la hoja de Exportar abre en Original si ya estaba elegido o si aún no se eligió y sale al doble") {
        var p = Proyecto(estilo: estilo(.grabacion), zooms: [], camara: [], salida: Salida())
        try esperar(abreEnOriginal(p, eventos: monitor), "sin elegir y sin Retina: Original")
        try esperar(!abreEnOriginal(p, eventos: retina), "sin elegir y con Retina: 1080p, como siempre")
        p.ultimoVideo = "/tmp/video.mp4"                      // ya exportó a 1080p: se respeta
        try esperar(!abreEnOriginal(p, eventos: monitor))
        p.ultimoVideo = nil
        p.salida.fps = 30                                     // tocó la salida: ya eligió
        try esperar(!abreEnOriginal(p, eventos: monitor))
        p.salida = Salida(ancho: 3024, alto: 1700, fps: 60, codec: .h264)
        try esperar(abreEnOriginal(p, eventos: monitor))
        p.salida = Salida(ancho: 2560, alto: 1440, fps: 60, codec: .h264)
        try esperar(!abreEnOriginal(p, eventos: monitor))
        // Una ventana de 720 de alto sin Retina: el doble es justo 1440, el mismo video que "1440p". Se muestra Original.
        p.ultimoVideo = "/tmp/video.mp4"
        try esperar(abreEnOriginal(p, eventos: grabacion(1280, 720, escala: 1)))
        try esperar(!abreEnOriginal(p, eventos: grabacion(1280, 720, escala: 2)))
    }

    prueba("exportar Original: no pasa de 3840 × 2160") {
        let cincoK = grabacion(5120, 2880, escala: 2)
        try igual(altoOriginal(estilo: estilo(.grabacion), eventos: cincoK), 2160)
        try igual(altoOriginal(estilo: estilo(.dieciseisNovenos), eventos: cincoK), 2160)
        let ancha = grabacion(6880, 2880, escala: 2)          // más ancha que 16:9: manda el ancho de 3840
        let alto = altoOriginal(estilo: estilo(.grabacion), eventos: ancha)
        try esperar(alto % 2 == 0 && alto <= 1608 && alto >= 1604, "alto \(alto)")
        let s = salidaOriginal(Salida(), estilo: estilo(.grabacion), eventos: ancha)
        let real = salidaReal(s, proporcion: .grabacion, grabacion: ancha.tamanoPuntos)
        try esperar(real.ancho <= 3840, "ancho \(real.ancho)")
    }

    prueba("exportar Original: en 16:9 el ancho acompaña al alto") {
        let s = salidaOriginal(Salida(), estilo: estilo(.dieciseisNovenos), eventos: monitor)
        try igual(s.alto, 1700)
        try igual(s.ancho, 3022)
        try igual(salidaOriginal(Salida(), estilo: estilo(.grabacion), eventos: monitor).alto, 1700)
        let r = salidaOriginal(Salida(), estilo: estilo(.dieciseisNovenos), eventos: grabacion(3024, 1700, escala: 2))
        try igual(r.alto, 1700); try igual(r.ancho, 3022)
    }

    prueba("cuánto se agranda la grabación sin zoom") {
        try cerca(agrandamiento(salida: salida(alto: 1440), estilo: estilo(.grabacion), eventos: monitor), 1440.0 / 850, 0.01)
        try cerca(agrandamiento(salida: salida(alto: 1080), estilo: estilo(.grabacion), eventos: monitor), 1080.0 / 850, 0.01)
        // Tamaño 80 % (margen 0,1): la grabación ocupa menos y se agranda menos.
        try cerca(agrandamiento(salida: salida(alto: 1440), estilo: estilo(.grabacion, margen: 0.1), eventos: monitor),
                  1440.0 * 0.8 / 850, 0.01)
        try cerca(agrandamiento(salida: salida(alto: 1440), estilo: estilo(.grabacion), eventos: retina), 1440.0 / 2060, 0.01)
        let original = salidaOriginal(Salida(), estilo: estilo(.grabacion), eventos: monitor)
        try cerca(agrandamiento(salida: original, estilo: estilo(.grabacion), eventos: monitor), 2, 0.01)
        let originalRetina = salidaOriginal(Salida(), estilo: estilo(.grabacion), eventos: retina)
        try cerca(agrandamiento(salida: originalRetina, estilo: estilo(.grabacion), eventos: retina), 1, 0.01)
    }

    prueba("medidas de la grabación con los miles del idioma") {
        try igual(medidasGrabacion(retina, locale: chile), "3.288 × 2.060")
        try igual(medidasGrabacion(monitor, locale: chile), "1.630 × 850")
    }

    prueba("la frase de Original: al doble sin Retina; si no, que no se agranda") {
        try igual(fraseOriginal(estilo: estilo(.grabacion), eventos: monitor, locale: chile),
                  "Tu grabación mide 1.630 × 850. Se exporta al doble para que el texto se vea nítido aunque lo agranden.")
        // Una ventana chica en Retina: 1080p y 1440p la agrandarían; Original la deja a su tamaño.
        try igual(fraseOriginal(estilo: estilo(.grabacion), eventos: grabacion(1630, 850, escala: 2), locale: chile),
                  "Tu grabación mide 1.630 × 850. Así no se agranda y el texto se ve nítido.")
        // Sin Retina pero el doble no cabe: lo mismo si 1440p la agranda; nada si no.
        try igual(fraseOriginal(estilo: estilo(.grabacion), eventos: grabacion(2400, 1300, escala: 1), locale: chile),
                  "Tu grabación mide 2.400 × 1.300. Así no se agranda y el texto se ve nítido.")
        try igual(fraseOriginal(estilo: estilo(.grabacion), eventos: retina), nil)
        // Apenas más chica que 1440p (menos de 5 %) no vale una frase.
        try igual(fraseOriginal(estilo: estilo(.grabacion), eventos: grabacion(2500, 1400, escala: 2)), nil)
    }
}
