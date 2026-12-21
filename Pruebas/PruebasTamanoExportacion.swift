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
        try igual(medidasGrabacion(monitor, locale: Locale(identifier: "en")), "1,630 × 850")   // en inglés, la coma de los miles
        try igual(medidasEnPixeles(3260, 1700, locale: chile), "3.260 × 1.700")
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

    // La marca de tamaño real del deslizador de Tamaño.
    let ventana = grabacion(1552, 970, escala: 1)            // la ventana de las pruebas de nitidez
    func enMarca(_ p: ProporcionCuadro, _ eventos: Eventos) -> Estilo {
        var e = estilo(p, margen: 0.08)
        if let real = tamanoReal(estilo: e, eventos: eventos) { AjusteEstilo.margen.fijar(real.tamano, en: &e) }
        return e
    }

    prueba("tamaño real: la marca en 1080p si cabe, en 1440p si no, y ninguna si no cabe o queda fuera del deslizador") {
        let dieciseis = tamanoReal(estilo: estilo(.dieciseisNovenos, margen: 0.08), eventos: ventana)
        try igual(dieciseis?.alto, 1080)
        try cerca(dieciseis?.tamano ?? 0, 970.0 / 1080 * 100, 1e-9)
        let como = tamanoReal(estilo: estilo(.grabacion, margen: 0.08), eventos: ventana)
        try igual(como?.alto, 1080)
        try cerca(como?.tamano ?? 0, 970.0 / 1080 * 100, 1e-9)
        // Retina: los mismos puntos, la misma marca (el video lleva la mitad justa de los píxeles).
        try igual(tamanoReal(estilo: estilo(.dieciseisNovenos), eventos: grabacion(3104, 1940, escala: 2)), dieciseis)
        // Más ancha que alta: manda el ancho (1920 - 1900 = 20 píxeles de margen entre los dos lados).
        try cerca(tamanoReal(estilo: estilo(.dieciseisNovenos), eventos: grabacion(1900, 900, escala: 1))?.tamano ?? 0,
                  (1 - 20.0 / 1080) * 100, 1e-9)
        // La pantalla entera de 1080p: tamaño real es sin margen.
        try igual(tamanoReal(estilo: estilo(.dieciseisNovenos), eventos: grabacion(1920, 1080, escala: 1)),
                  TamanoReal(tamano: 100, alto: 1080))
        // No cabe en 1080p: la marca es la de 1440p.
        let alta = tamanoReal(estilo: estilo(.dieciseisNovenos), eventos: grabacion(2000, 1300, escala: 1))
        try igual(alta?.alto, 1440)
        try cerca(alta?.tamano ?? 0, 1300.0 / 1440 * 100, 1e-9)
        // No cabe en ninguna, o es tan chica que la marca caería bajo el 50 %.
        try igual(tamanoReal(estilo: estilo(.dieciseisNovenos), eventos: grabacion(3000, 2000, escala: 1)), nil)
        try igual(tamanoReal(estilo: estilo(.dieciseisNovenos), eventos: grabacion(600, 400, escala: 1)), nil)
        try igual(tamanoReal(estilo: estilo(.grabacion), eventos: grabacion(0, 0, escala: 1)), nil)
    }

    prueba("tamaño real: con el Tamaño en la marca, la grabación ocupa justo sus píxeles, en píxeles enteros") {
        for p in [ProporcionCuadro.dieciseisNovenos, .grabacion] {
            let e = enMarca(p, ventana)
            let lienzo = lienzoSalida(salida(alto: 1080), proporcion: p, grabacion: ventana.tamanoPuntos)
            let area = areaGrabacion(lienzo: lienzo, estilo: e, puntos: ventana.tamanoPuntos)
            try igual(area, CGRect(x: (lienzo.width - 1552) / 2, y: 55, width: 1552, height: 970))
            try cerca(agrandamiento(salida: salida(alto: 1080), estilo: e, eventos: ventana), 1, 1e-12)
            try igual(tamanoRealElegido(estilo: e, eventos: ventana)?.alto, 1080)
        }
        // "Como la grabación" con medidas que no dan un lienzo justo (1366 × 768 en 1080 de alto son 1920,9 de ancho):
        // igual queda a su medida, no a una fracción de píxel.
        let rara = grabacion(1366, 768, escala: 1)
        let e = enMarca(.grabacion, rara)
        let lienzo = lienzoSalida(salida(alto: 1080), proporcion: .grabacion, grabacion: rara.tamanoPuntos)
        try igual(areaGrabacion(lienzo: lienzo, estilo: e, puntos: rara.tamanoPuntos).size, CGSize(width: 1366, height: 768))
        // Fuera de la marca nada cambia: el Tamaño de fábrica sigue dando el 84 % justo.
        let fabrica = areaGrabacion(lienzo: CGSize(width: 1920, height: 1080), estilo: estilo(.dieciseisNovenos, margen: 0.08),
                                    puntos: ventana.tamanoPuntos)
        try cerca(Double(fabrica.height), 1080 * 0.84, 1e-9)
        try igual(tamanoRealElegido(estilo: estilo(.dieciseisNovenos, margen: 0.08), eventos: ventana), nil)
        // Un Tamaño a un paso de la marca (90 %) no se calza.
        try cerca(Double(areaGrabacion(lienzo: CGSize(width: 1920, height: 1080), estilo: estilo(.dieciseisNovenos, margen: 0.05),
                                       puntos: ventana.tamanoPuntos).height), 972, 1e-9)
        // "Como la grabación" sin margen sigue llenando el cuadro, también cuando el lienzo se redondeó al par.
        let impar = CGSize(width: 1553, height: 971)
        let lleno = areaGrabacion(lienzo: lienzoSalida(salidaOriginalDePrueba(971), proporcion: .grabacion, grabacion: impar),
                                  estilo: estilo(.grabacion), puntos: impar)
        try igual(lleno, CGRect(x: 0, y: 0, width: 1554, height: 972))
    }

    prueba("tamaño real: el imán de la caja y del deslizador") {
        let rango = AjusteEstilo.margen.rango
        let marca = 970.0 / 1080 * 100                       // 89,8: la caja dice "90"
        try igual(conIman(90, marcas: [marca], rango: rango), marca)
        try igual(conIman(89, marcas: [marca], rango: rango), 89)
        try igual(conIman(91, marcas: [marca], rango: rango), 91)
        try igual(conIman(88.6, marcas: [marca], rango: rango, cerca: 1.3), marca)
        try igual(conIman(88.4, marcas: [marca], rango: rango, cerca: 1.3), 88.4)
        try igual(conIman(84, marcas: [], rango: rango, cerca: 1.3), 84)
        // El valor de la marca se guarda sin redondear al paso y vuelve igual.
        var e = estilo(.dieciseisNovenos, margen: 0.08)
        AjusteEstilo.margen.fijar(marca, en: &e)
        try cerca(AjusteEstilo.margen.valor(en: e), marca, 1e-9)
        try igual(AjusteEstilo.margen.texto(AjusteEstilo.margen.valor(en: e)), "90")
    }

    prueba("tamaño real: la hoja de Exportar abre en la resolución de la marca y lo dice") {
        var p = Proyecto(estilo: enMarca(.dieciseisNovenos, ventana), zooms: [], camara: [], salida: Salida())
        try esperar(!abreEnOriginal(p, eventos: ventana), "en la marca no abre en Original, aunque sea sin Retina")
        try igual(altoAlAbrir(p, eventos: ventana), 1080)
        try igual(fraseTamanoReal(alto: 1080, estilo: p.estilo, eventos: ventana), "La grabación sale a tamaño real y el texto se ve nítido.")
        try igual(fraseTamanoReal(alto: 1440, estilo: p.estilo, eventos: ventana), nil)
        // La marca de 1440p manda sobre el 1080p guardado.
        let alta = grabacion(2000, 1300, escala: 1)
        p.estilo = enMarca(.dieciseisNovenos, alta)
        try igual(altoAlAbrir(p, eventos: alta), 1440)
        try igual(fraseTamanoReal(alto: 1440, estilo: p.estilo, eventos: alta), "La grabación sale a tamaño real y el texto se ve nítido.")
        // Fuera de la marca todo sigue como antes.
        p.estilo = estilo(.dieciseisNovenos, margen: 0.08)
        try esperar(abreEnOriginal(p, eventos: ventana))
        try igual(altoAlAbrir(p, eventos: ventana), 1080)
        p.salida = salida(alto: 1440)
        try igual(altoAlAbrir(p, eventos: ventana), 1440)
        try igual(fraseTamanoReal(alto: 1080, estilo: p.estilo, eventos: ventana), nil)
        // La pantalla entera sin margen: la marca está en el 100 %, que es también el tope; la hoja sigue abriendo en Original,
        // y con 1080p elegido igual dice que sale a tamaño real.
        let entera = grabacion(1920, 1080, escala: 1)
        p.salida = Salida()
        p.estilo = estilo(.dieciseisNovenos)
        try esperar(abreEnOriginal(p, eventos: entera))
        try igual(fraseTamanoReal(alto: 1080, estilo: p.estilo, eventos: entera), "La grabación sale a tamaño real y el texto se ve nítido.")
        try igual(ayudaTamanoReal(TamanoReal(tamano: 89.8, alto: 1080)),
                  "La marca es el tamaño real en 1080p: la grabación sale sin agrandarse ni achicarse.")
    }
}

/// Una salida con ese alto, como la que arma "Original" (el ancho lo pone `lienzoSalida` con "Como la grabación").
private func salidaOriginalDePrueba(_ alto: Int) -> Salida {
    var s = Salida()
    s.alto = max(2, Int((Double(alto) / 2).rounded(.up)) * 2)
    return s
}
