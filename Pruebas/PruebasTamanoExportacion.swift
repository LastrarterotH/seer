import Foundation

// La opción "Original" al exportar y el aviso cuando el video agranda la grabación.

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

    prueba("exportar Original: el alto de la grabación, par") {
        try igual(altoOriginal(estilo: estilo(.grabacion), eventos: monitor), 850)
        try igual(altoOriginal(estilo: estilo(.grabacion), eventos: retina), 2060)
        try igual(altoOriginal(estilo: estilo(.grabacion), eventos: grabacion(1001, 851, escala: 1)), 850)
        try igual(altoOriginal(estilo: estilo(.dieciseisNovenos), eventos: retina), 2060)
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
        try igual(s.alto, 850)
        try igual(s.ancho, 1512)
        try igual(salidaOriginal(Salida(), estilo: estilo(.grabacion), eventos: monitor).alto, 850)
    }

    prueba("cuánto se agranda la grabación sin zoom") {
        try cerca(agrandamiento(salida: salida(alto: 1440), estilo: estilo(.grabacion), eventos: monitor), 1440.0 / 850, 0.01)
        try cerca(agrandamiento(salida: salida(alto: 1080), estilo: estilo(.grabacion), eventos: monitor), 1080.0 / 850, 0.01)
        // Tamaño 80 % (margen 0,1): la grabación ocupa menos y se agranda menos.
        try cerca(agrandamiento(salida: salida(alto: 1440), estilo: estilo(.grabacion, margen: 0.1), eventos: monitor),
                  1440.0 * 0.8 / 850, 0.01)
        try cerca(agrandamiento(salida: salida(alto: 1440), estilo: estilo(.grabacion), eventos: retina), 1440.0 / 2060, 0.01)
        let original = salidaOriginal(Salida(), estilo: estilo(.grabacion), eventos: monitor)
        try cerca(agrandamiento(salida: original, estilo: estilo(.grabacion), eventos: monitor), 1, 0.01)
    }

    prueba("medidas de la grabación con los miles del idioma") {
        try igual(medidasGrabacion(retina, locale: chile), "3.288 × 2.060")
        try igual(medidasGrabacion(monitor, locale: chile), "1.630 × 850")
    }

    prueba("aviso al exportar: solo si la grabación se agranda") {
        try igual(avisoAgrandamiento(salida: salida(alto: 1440), nombre: "1440p", estilo: estilo(.grabacion), eventos: monitor, locale: chile),
                  "Tu grabación mide 1.630 × 850. A 1440p se agranda 1,7 veces y el texto se verá menos nítido. Con \"Original\" queda a su tamaño.")
        try igual(avisoAgrandamiento(salida: salida(alto: 1080), nombre: "1080p", estilo: estilo(.grabacion), eventos: monitor, locale: chile),
                  "Tu grabación mide 1.630 × 850. A 1080p se agranda 1,3 veces y el texto se verá menos nítido. Con \"Original\" queda a su tamaño.")
        try igual(avisoAgrandamiento(salida: salida(alto: 1440), nombre: "1440p", estilo: estilo(.grabacion), eventos: retina), nil)
        let original = salidaOriginal(Salida(), estilo: estilo(.grabacion), eventos: monitor)
        try igual(avisoAgrandamiento(salida: original, nombre: "Original", estilo: estilo(.grabacion), eventos: monitor), nil)
        // Apenas más grande (menos de 5 %) no vale un aviso.
        try igual(avisoAgrandamiento(salida: salida(alto: 1080), nombre: "1080p", estilo: estilo(.grabacion),
                                     eventos: grabacion(1960, 1040, escala: 1)), nil)
    }
}
