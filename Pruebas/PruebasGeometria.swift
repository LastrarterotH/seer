import Foundation
import CoreGraphics

func pruebasGeometria() {
    let pantalla = CGRect(x: 0, y: 0, width: 1000, height: 800)

    prueba("mover deja la zona entera dentro del límite") {
        let r = CGRect(x: 100, y: 100, width: 200, height: 100)
        try cercaRect(mover(r, por: CGVector(dx: -150, dy: 0), dentro: pantalla), CGRect(x: 0, y: 100, width: 200, height: 100))
        try cercaRect(mover(r, por: CGVector(dx: 0, dy: 800), dentro: pantalla), CGRect(x: 100, y: 700, width: 200, height: 100))
        try cercaRect(mover(r, por: CGVector(dx: 30, dy: -20), dentro: pantalla), CGRect(x: 130, y: 80, width: 200, height: 100))
    }

    prueba("redimensionar fija el lado o la esquina opuesta") {
        let r = CGRect(x: 100, y: 100, width: 200, height: 100)
        try cercaRect(redimensionar(r, tirador: .abajoDer, a: CGPoint(x: 400, y: 50), proporcion: .libre, dentro: pantalla),
                      CGRect(x: 100, y: 50, width: 300, height: 150))
        try cercaRect(redimensionar(r, tirador: .abajoDer, a: CGPoint(x: 400, y: 50), proporcion: .r16x9, dentro: pantalla),
                      CGRect(x: 100, y: 31.25, width: 300, height: 168.75))
        try cercaRect(redimensionar(r, tirador: .derecha, a: CGPoint(x: 150, y: 999), proporcion: .libre, dentro: pantalla),
                      CGRect(x: 100, y: 100, width: 50, height: 100))
    }

    prueba("redimensionar no se sale del límite, ni libre ni con proporción") {
        let r = CGRect(x: 100, y: 100, width: 200, height: 100)
        try cercaRect(redimensionar(r, tirador: .arribaIzq, a: CGPoint(x: -50, y: 900), proporcion: .libre, dentro: pantalla),
                      CGRect(x: 0, y: 100, width: 300, height: 700))
        let c = redimensionar(r, tirador: .abajoDer, a: CGPoint(x: 5000, y: -500), proporcion: .r1x1, dentro: pantalla)
        try esperar(pantalla.contains(c), "quedó fuera: \(c)")
        try cerca(c.width, c.height, 1e-9)
        try cerca(c.minX, 100, 1e-9)
        try cerca(c.maxY, 200, 1e-9)
    }

    prueba("redimensionar con un tirador de lado conserva la proporción") {
        let r = CGRect(x: 100, y: 100, width: 160, height: 90)
        let a = redimensionar(r, tirador: .derecha, a: CGPoint(x: 420, y: 0), proporcion: .r16x9, dentro: pantalla)
        try cerca(a.width, 320, 1e-9); try cerca(a.height, 180, 1e-9); try cerca(a.minX, 100, 1e-9); try cerca(a.midY, r.midY, 1e-9)
        let b = redimensionar(r, tirador: .arriba, a: CGPoint(x: 0, y: 280), proporcion: .r16x9, dentro: pantalla)
        try cerca(b.height, 180, 1e-9); try cerca(b.width, 320, 1e-9); try cerca(b.minY, 100, 1e-9); try cerca(b.midX, r.midX, 1e-9)
    }

    prueba("redimensionar al pasar al otro lado de la esquina fija invierte la zona") {
        let r = CGRect(x: 100, y: 100, width: 200, height: 100)
        try cercaRect(redimensionar(r, tirador: .abajoDer, a: CGPoint(x: 50, y: 250), proporcion: .libre, dentro: pantalla),
                      CGRect(x: 50, y: 200, width: 50, height: 50))
    }

    prueba("aplicarProporcion conserva el centro y el ancho") {
        let r = CGRect(x: 100, y: 100, width: 320, height: 100)
        try cercaRect(aplicarProporcion(r, .r16x9, dentro: pantalla), CGRect(x: 100, y: 60, width: 320, height: 180))
        try cercaRect(aplicarProporcion(r, .r1x1, dentro: pantalla), CGRect(x: 100, y: 0, width: 320, height: 320))
        try cercaRect(aplicarProporcion(r, .libre, dentro: pantalla), r)
    }

    prueba("aplicarProporcion se achica con la proporción si no cabe") {
        let r = CGRect(x: 100, y: 100, width: 500, height: 200)
        let c = aplicarProporcion(r, .r9x16, dentro: pantalla)
        try esperar(pantalla.contains(c), "quedó fuera: \(c)")
        try cerca(c.height / c.width, 16.0 / 9.0, 1e-9)
        try cerca(c.height, 800, 1e-9)
    }

    prueba("la proporción detectada es la que ya tiene la zona") {
        try igual(Proporcion.detectada(en: CGRect(x: 0, y: 0, width: 640, height: 360)), .r16x9)
        try igual(Proporcion.detectada(en: CGRect(x: 0, y: 0, width: 300, height: 300)), .r1x1)
        try igual(Proporcion.detectada(en: CGRect(x: 0, y: 0, width: 360, height: 640)), .r9x16)
        try igual(Proporcion.detectada(en: CGRect(x: 0, y: 0, width: 500, height: 200)), .libre)
    }

    prueba("una zona de menos de 64 pt por lado es muy chica") {
        try esperar(esMuyChica(CGRect(x: 0, y: 0, width: 63, height: 200)))
        try esperar(esMuyChica(CGRect(x: 0, y: 0, width: 200, height: 63)))
        try esperar(!esMuyChica(CGRect(x: 0, y: 0, width: 64, height: 64)))
    }

    prueba("el marco queda fuera de la zona, dentro de la pantalla y sin el lado que toca el borde") {
        let p = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let zona = CGRect(x: 0, y: 100, width: 300, height: 200)
        let trazos = trazosMarco(zona: zona, pantalla: p, grosor: 1.5, largoEsquina: 24)
        try esperar(!trazos.isEmpty)
        for t in trazos {
            let i = t.intersection(zona)
            try esperar(i.isNull || i.width * i.height == 0, "toca la zona: \(t)")
            try esperar(t.minX >= 0, "minX < 0: \(t)")
            try esperar(p.contains(t), "fuera de la pantalla: \(t)")
        }
        // El lado izquierdo no se dibuja: ningún trazo vertical queda a la izquierda de la zona.
        try esperar(!trazos.contains { $0.maxX <= zona.minX && $0.height > $0.width })
    }

    prueba("el marco completo rodea la zona a 4 pt sin tocarla") {
        let p = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let zona = CGRect(x: 289, y: 264, width: 640, height: 360)
        let trazos = trazosMarco(zona: zona, pantalla: p, grosor: 1.5, largoEsquina: 24)
        let hueco = zona.insetBy(dx: -4, dy: -4)
        for t in trazos {
            let i = t.intersection(hueco)
            try esperar(i.isNull || i.width * i.height == 0, "invade el espacio de 4 pt: \(t)")
        }
        let union = trazos.dropFirst().reduce(trazos[0]) { $0.union($1) }
        try cercaRect(union, zona.insetBy(dx: -(4 + 3), dy: -(4 + 3)))
    }

    prueba("la etiqueta del marco va arriba por fuera y baja o entra si no cabe") {
        let p = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let tam = CGSize(width: 130, height: 22)
        let libre = CGRect(x: 289, y: 264, width: 640, height: 360)
        let arriba = ubicacionEtiqueta(zona: libre, pantalla: p, tamano: tam)
        try esperar(arriba.minY >= libre.maxY, "no quedó arriba: \(arriba)")
        try cerca(arriba.minX, libre.minX - 7, 1e-9)
        let pegadaArriba = CGRect(x: 289, y: 540, width: 640, height: 360)
        let abajo = ubicacionEtiqueta(zona: pegadaArriba, pantalla: p, tamano: tam)
        try esperar(abajo.maxY <= pegadaArriba.minY, "no quedó abajo: \(abajo)")
        let toda = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let dentro = ubicacionEtiqueta(zona: toda, pantalla: p, tamano: tam)
        try esperar(toda.contains(dentro), "no quedó adentro: \(dentro)")
        try esperar(dentro.minX < toda.minX + 40 && dentro.maxY > toda.maxY - 40, "no está arriba a la izquierda: \(dentro)")
    }

    prueba("los controles del selector van solo en la pantalla que contiene el centro de la zona") {
        let p = [CGRect(x: 0, y: 0, width: 1440, height: 900), CGRect(x: 1440, y: 0, width: 1920, height: 1080)]
        try igual(pantallaConControles(zona: CGRect(x: 2000, y: 200, width: 640, height: 360), pantallas: p), 1)
        try igual(pantallaConControles(zona: CGRect(x: 289, y: 264, width: 640, height: 360), pantallas: p), 0)
        // Una zona a caballo entre las dos va con la que tiene su centro.
        try igual(pantallaConControles(zona: CGRect(x: 1200, y: 100, width: 600, height: 300), pantallas: p), 1)
        try igual(pantallaConControles(zona: CGRect(x: 5000, y: 0, width: 100, height: 100), pantallas: p), 0)
        try igual(pantallaConControles(zona: CGRect(x: 0, y: 0, width: 100, height: 100), pantallas: []), nil)
    }

    prueba("zonaCabe pide que alguna pantalla contenga el centro de la zona") {
        let p = [CGRect(x: 0, y: 0, width: 1440, height: 900)]
        try esperar(zonaCabe(CGRect(x: 100, y: 100, width: 200, height: 100), pantallas: p))
        try esperar(!zonaCabe(CGRect(x: 2000, y: 100, width: 200, height: 100), pantallas: p))
        try esperar(zonaCabe(CGRect(x: 1400, y: 100, width: 200, height: 100), pantallas: p + [CGRect(x: 1440, y: 0, width: 800, height: 600)]))
        try esperar(!zonaCabe(CGRect(x: 100, y: 100, width: 200, height: 100), pantallas: []))
    }

    prueba("el marco pulsa 0,6 s al grabar y parpadea dos veces en 2 s") {
        let inicio = animacionMarco(modo: .grabando, t: 0, sinMovimiento: false)
        try cerca(inicio.alfa, 0, 1e-9); try cerca(inicio.escala, 1.035, 1e-9)
        let fin = animacionMarco(modo: .grabando, t: 0.6, sinMovimiento: false)
        try cerca(fin.alfa, 1, 1e-9); try cerca(fin.escala, 1, 1e-9)
        try cerca(animacionMarco(modo: .grabando, t: 0, sinMovimiento: true).escala, 1, 1e-9)
        try cerca(animacionMarco(modo: .grabando, t: 0, sinMovimiento: true).alfa, 1, 1e-9)

        func encendidos(_ sinMovimiento: Bool) -> [Bool] {
            stride(from: 0.0, to: 2.0, by: 0.2).map { animacionMarco(modo: .parpadeo, t: $0, sinMovimiento: sinMovimiento).visible }
        }
        try igual(encendidos(false), [true, true, true, false, false, true, true, true, false, false])
        try igual(encendidos(true), Array(repeating: true, count: 10))
        try esperar(!animacionMarco(modo: .parpadeo, t: 2.0, sinMovimiento: true).visible)
        try esperar(!animacionMarco(modo: .parpadeo, t: 2.0, sinMovimiento: false).visible)
        try esperar(animacionMarco(modo: .cuenta, t: 99, sinMovimiento: false).visible)
    }
}
