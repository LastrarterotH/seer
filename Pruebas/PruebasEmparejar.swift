import Foundation

// Emparejar volumen (tarea 11): ganancias por ventanas a partir de los niveles medidos. La lectura de los archivos y la
// mezcla se prueban en PruebasComposicion.swift ("emparejar: dos micrófonos").

private func db(_ x: Double) -> Double { pow(10, x / 20) }

/// `n` bloques en `nivel` dB.
private func bloques(_ n: Int, _ nivel: Double) -> [Double] { [Double](repeating: nivel, count: n) }

func pruebasEmparejar() {
    prueba("emparejar: una ventana") {
        let g = gananciasEmparejar([SegmentoVoz(enVideo: 0, recorte: 0, niveles: bloques(75, -30))])
        try igual(g.count, 1)
        try cerca(g[0].inicio, 0, 1e-6); try cerca(g[0].fin, 30, 1e-6)
        try cerca(g[0].ganancia, db(14), 1e-6)
    }
    prueba("emparejar: ventanas de 30 s") {
        let g = gananciasEmparejar([SegmentoVoz(enVideo: 0, recorte: 0, niveles: bloques(175, -20))])
        try igual(g.count, 2)
        try cerca(g[0].inicio, 0, 1e-6); try cerca(g[0].fin, 30, 1e-6)
        try cerca(g[1].inicio, 30, 1e-6); try cerca(g[1].fin, 70, 1e-6)    // el resto de 10 s (< 15) se suma a la anterior
        for x in g { try cerca(x.ganancia, db(4), 1e-6) }
        // Con 15 s o más de resto, es su propia ventana.
        let h = gananciasEmparejar([SegmentoVoz(enVideo: 0, recorte: 0, niveles: bloques(112, -20))])   // 44,8 s: sobran 14,8
        try igual(h.count, 1)
        let k = gananciasEmparejar([SegmentoVoz(enVideo: 0, recorte: 0, niveles: bloques(113, -20))])   // 45,2 s: sobran 15,2
        try igual(k.count, 2)
        try cerca(k[1].inicio, 30, 1e-6); try cerca(k[1].fin, 45.2, 1e-6)
    }
    prueba("emparejar: compuertas") {
        func ganancia(_ niveles: [Double]) -> Double {
            gananciasEmparejar([SegmentoVoz(enVideo: 0, recorte: 0, niveles: niveles)])[0].ganancia
        }
        let alternados = (0..<75).map { $0 % 2 == 0 ? -20.0 : -60.0 }
        try cerca(ganancia(alternados), db(4), 1e-6)                                  // la absoluta saca los de −60
        let mitades = bloques(38, -20) + bloques(37, -35)
        try cerca(ganancia(mitades), db(4), 1e-6)                                     // la relativa saca los de −35
        try cerca(ganancia(bloques(75, -55)), 1, 1e-9)                                // nada pasa: queda 1
        try cerca(ganancia(bloques(75, -45)), 10, 1e-9)                               // límite de 10
        try cerca(ganancia(bloques(75, 10)), 0.1, 1e-9)                               // límite de 0,1 (un nivel sobre 0 dBFS)
        // Una mezcla de niveles que pasan las dos compuertas promedia en potencia, no en dB.
        let mezcla = bloques(37, -20) + bloques(38, -26)
        let potencia = (37 * 0.01 + 38 * pow(10, -2.6)) / 75
        try cerca(ganancia(mezcla), db(-16 - 10 * log10(potencia)), 1e-6)
    }
    prueba("emparejar: ventana con poca voz") {
        let niveles = bloques(5, -20) + bloques(70, -70) + bloques(75, -30)             // 60 s
        let g = gananciasEmparejar([SegmentoVoz(enVideo: 0, recorte: 0, niveles: niveles)])
        try igual(g.count, 2)
        try cerca(g[0].ganancia, 4.005, 0.01)                                         // la del segmento entero
        try cerca(g[1].ganancia, db(14), 1e-6)
    }
    prueba("emparejar: tiempo de la grabación") {
        let g = gananciasEmparejar([SegmentoVoz(enVideo: 10, recorte: 0.4, niveles: bloques(75, -30))])
        try igual(g.count, 1)
        try cerca(g[0].inicio, 10, 1e-6); try cerca(g[0].fin, 39.6, 1e-6)
    }
    prueba("emparejar: sin bloques no hay ganancias, y cada segmento tiene las suyas") {
        try igual(gananciasEmparejar([]).isEmpty, true)
        try igual(gananciasEmparejar([SegmentoVoz(enVideo: 0, recorte: 0, niveles: [])]).isEmpty, true)
        let g = gananciasEmparejar([SegmentoVoz(enVideo: 0, recorte: 0, niveles: bloques(10, -30)),
                                    SegmentoVoz(enVideo: 4, recorte: 0, niveles: bloques(10, -20))])
        try igual(g.count, 2)
        try cerca(g[0].ganancia, db(14), 1e-6); try cerca(g[0].fin, 4, 1e-6)
        try cerca(g[1].ganancia, db(4), 1e-6); try cerca(g[1].inicio, 4, 1e-6)
    }
    prueba("emparejar: la última ventana termina con la duración real del segmento") {
        // 10,1 s: 25 bloques enteros y un último bloque parcial de 0,1 s que no cuenta como bloque; la ventana llega
        // igual hasta 10,1 (con el recorte, desde enVideo).
        let g = gananciasEmparejar([SegmentoVoz(enVideo: 2, recorte: 0.3, niveles: bloques(25, -30), duracion: 10.1)])
        try igual(g.count, 1)
        try cerca(g[0].inicio, 2, 1e-6); try cerca(g[0].fin, 2 + 10.1 - 0.3, 1e-6)
        // medirVoz pasa la duración del archivo: 4,1 s termina en 4,1, no en los 4,0 de los bloques.
        let c = try prepararCarpeta("emparejar-bloque-parcial", pantalla: [(0, azul)], duracion: 5)
        try escribirAudioPrueba(c.appendingPathComponent("microfono.mov"), frecuencia: 440, duracion: 4.1, inicio: 1000,
                                amplitud: 0.1, canales: 1)
        var e = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
        e.microfonoInicio = 1000
        try e.guardar(c.appendingPathComponent("eventos.json"))
        let m = try medirVoz(eventos: e, carpeta: c, cancelado: { false })
        try igual(m.count, 1)
        try cerca(m[0].fin, 4.1, 0.03)
    }
}
