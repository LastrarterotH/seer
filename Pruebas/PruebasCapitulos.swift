import AppKit

// Capítulos para YouTube (Seer 1.5.2): los tiempos desde los marcadores, las reglas de YouTube y la lista que se copia.

private func marcas(_ t: Double...) -> [Marcador] { t.enumerated().map { Marcador(id: $0 + 1, t: $1) } }

func pruebasCapitulos() {
    prueba("los capítulos parten en 00:00 y siguen los marcadores, en orden") {
        let m = MapaTiempo.identidad(duracion: 300)
        try igual(iniciosCapitulos(marcas(125.9, 65), mapa: m), [0, 65, 125])
        try igual(textoCapitulos([0, 65, 3725]), "00:00 Inicio\n01:05 Capítulo 2\n1:02:05 Capítulo 3")
    }
    prueba("ningún capítulo dura menos de 10 segundos") {
        let m = MapaTiempo.identidad(duracion: 100)
        // El de 4 s queda pegado al inicio; el de 35, al de 30; el de 95, al final.
        try igual(iniciosCapitulos(marcas(4, 30, 35, 60, 95), mapa: m), [0, 30, 60])
        try igual(iniciosCapitulos(marcas(10, 90), mapa: m), [0, 10, 90])
    }
    prueba("con menos de tres capítulos no hay lista") {
        let m = MapaTiempo.identidad(duracion: 100)
        try igual(iniciosCapitulos([], mapa: m), [])
        try igual(iniciosCapitulos(marcas(50), mapa: m), [])
        try igual(iniciosCapitulos(marcas(50, 55), mapa: m), [])
        try igual(iniciosCapitulos(marcas(5, 10), mapa: .identidad(duracion: 0)), [])
    }
    prueba("los capítulos van en el tiempo del video final: cortes y velocidades") {
        // Se corta de 20 a 40 y lo de 100 a 200 va al doble.
        let m = MapaTiempo(contenido: [Pedazo(inicio: 0, fin: 20), Pedazo(inicio: 20, fin: 40, cortado: true),
                                       Pedazo(inicio: 40, fin: 100), Pedazo(inicio: 100, fin: 200, velocidad: 2),
                                       Pedazo(inicio: 200, fin: 300)], duracion: 300)
        // El de 30 cae en el corte: queda en su unión, como la banderita en la regla.
        try igual(iniciosCapitulos(marcas(30, 60, 150, 200), mapa: m), [0, 20, 40, 105, 130])
    }
    prueba("copiar capítulos deja la lista como texto en el portapapeles") {
        let p = NSPasteboard.withUniqueName()
        defer { p.releaseGlobally() }
        copiarCapitulos([0, 20, 40], en: p)
        try igual(p.string(forType: .string), "00:00 Inicio\n00:20 Capítulo 2\n00:40 Capítulo 3")
    }
}
