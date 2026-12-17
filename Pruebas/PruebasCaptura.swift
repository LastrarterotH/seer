import Foundation

func pruebasCaptura() {
    prueba("duracionTrasFalloDePantalla usa la menor y descarta archivos ilegibles o vacíos") {
        try igual(Captura.duracionTrasFalloDePantalla(regla: 10, archivo: 7), 7)
        try igual(Captura.duracionTrasFalloDePantalla(regla: 10, archivo: 12), 10)
        try igual(Captura.duracionTrasFalloDePantalla(regla: 10, archivo: nil), nil)
        try igual(Captura.duracionTrasFalloDePantalla(regla: 10, archivo: 0), nil)
        try igual(Captura.duracionTrasFalloDePantalla(regla: 10, archivo: .nan), nil)
    }
    prueba("aTiempoRelativo resta el inicio y descarta lo anterior (muestras)") {
        let m = [999.5, 1000.0, 1000.25].map { MuestraMouse(t: $0, x: 1, y: 2, forma: .flecha) }
        let r = aTiempoRelativo(m, inicio: 1000)
        try igual(r.map { $0.t }, [0, 0.25])
        try igual(r.map { $0.x }, [1, 1])
    }
    prueba("aTiempoRelativo resta el inicio y descarta lo anterior (clics)") {
        let c = [999.5, 1000.0, 1000.25].map { Clic(t: $0, x: 3, y: 4, boton: .izquierdo, baja: true) }
        let r = aTiempoRelativo(c, inicio: 1000)
        try igual(r.map { $0.t }, [0, 0.25])
        try igual(r.map { $0.baja }, [true, true])
    }
    prueba("geometriaZona pasa a locales con origen arriba y pares en píxeles") {
        let g = geometriaZona(CGRect(x: 100, y: 200, width: 801, height: 451),
                              pantalla: CGRect(x: 0, y: 0, width: 1710, height: 1112), escala: 2)
        try esperar(g != nil)
        try cercaRect(g!.fuente, CGRect(x: 100, y: 461, width: 801, height: 451))
        try igual(g!.ancho, 1602); try igual(g!.alto, 902)
    }
    prueba("geometriaZona: la fuente mide justo los píxeles del video y empieza en un píxel entero") {
        // Una zona de lados impares en una pantalla sin Retina: si la fuente midiera 801 × 451 y el video 800 × 450, el
        // sistema la reescalaría y toda la grabación quedaría blanda.
        let pant = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let g = geometriaZona(CGRect(x: 100, y: 200, width: 801, height: 451), pantalla: pant, escala: 1)
        try esperar(g != nil)
        try igual(g!.ancho, 800); try igual(g!.alto, 450)
        try cercaRect(g!.fuente, CGRect(x: 100, y: 429, width: 800, height: 450))
        // Con el origen entre dos píxeles: se lleva al píxel.
        let h = geometriaZona(CGRect(x: 100.4, y: 200.3, width: 800, height: 450), pantalla: pant, escala: 1)!
        try cercaRect(h.fuente, CGRect(x: 100, y: 430, width: 800, height: 450))
        try igual(h.ancho, 800); try igual(h.alto, 450)
        // En Retina los medios puntos son píxeles enteros.
        let r = geometriaZona(CGRect(x: 100.5, y: 200, width: 400.5, height: 300), pantalla: CGRect(x: 0, y: 0, width: 1710, height: 1112), escala: 2)!
        try igual(r.ancho, 800); try igual(r.alto, 600)
        try cercaRect(r.fuente, CGRect(x: 100.5, y: 612, width: 400, height: 300))
        // Una pantalla a la izquierda de la principal (origen negativo) y la zona pegada a su borde derecho.
        let izq = CGRect(x: -1440, y: 0, width: 1440, height: 2560)
        let b = geometriaZona(CGRect(x: -500.6, y: 100, width: 500.6, height: 301), pantalla: izq, escala: 1)!
        try esperar(b.fuente.maxX <= 1440 && b.fuente.maxY <= 2560, "la fuente se sale de la pantalla: \(b.fuente)")
        try igual(Double(b.ancho), Double(b.fuente.width)); try igual(Double(b.alto), Double(b.fuente.height))
        try igual(b.ancho % 2, 0); try igual(b.alto % 2, 0)
    }
    prueba("medidasDeCaptura: pares, y con recorte cuando el contenido no calza justo") {
        // La ventana de 1553 × 971 en una pantalla sin Retina: sin recorte el sistema la reescala al 99,9 %.
        let impar = medidasDeCaptura(puntos: CGSize(width: 1553, height: 971), escala: 1)
        try igual(impar.ancho, 1552); try igual(impar.alto, 970)
        try esperar(impar.recorte != nil)
        try cercaRect(impar.recorte!, CGRect(x: 0, y: 0, width: 1552, height: 970))
        // Solo un lado impar.
        let unLado = medidasDeCaptura(puntos: CGSize(width: 1420, height: 971), escala: 1)
        try igual(unLado.ancho, 1420); try igual(unLado.alto, 970)
        try cercaRect(unLado.recorte!, CGRect(x: 0, y: 0, width: 1420, height: 970))
        // Si calza, no hace falta recorte: lo de siempre.
        try esperar(medidasDeCaptura(puntos: CGSize(width: 1552, height: 970), escala: 1).recorte == nil)
        let retina = medidasDeCaptura(puntos: CGSize(width: 1553, height: 971), escala: 2)
        try igual(retina.ancho, 3106); try igual(retina.alto, 1942)
        try esperar(retina.recorte == nil)
        // Medio punto en Retina es un píxel de más.
        let medio = medidasDeCaptura(puntos: CGSize(width: 800.5, height: 600), escala: 2)
        try igual(medio.ancho, 1600); try igual(medio.alto, 1200)
        try cercaRect(medio.recorte!, CGRect(x: 0, y: 0, width: 800, height: 600))
        // Sin medidas: nada que grabar, y quien llama lo rechaza.
        let nada = medidasDeCaptura(puntos: .zero, escala: 1)
        try igual(nada.ancho, 0); try igual(nada.alto, 0); try esperar(nada.recorte == nil)
    }
    prueba("geometriaZona recorta lo que se sale y descarta zonas chicas") {
        let pant = CGRect(x: 0, y: 0, width: 1710, height: 1112)
        let g = geometriaZona(CGRect(x: 1600, y: 100, width: 400, height: 300), pantalla: pant, escala: 2)
        try esperar(g != nil)
        try cercaRect(g!.fuente, CGRect(x: 1600, y: 712, width: 110, height: 300))
        try igual(g!.ancho, 220); try igual(g!.alto, 600)
        try esperar(geometriaZona(CGRect(x: 10, y: 10, width: 50, height: 50), pantalla: pant, escala: 2) == nil)
        try esperar(geometriaZona(CGRect(x: 5000, y: 10, width: 300, height: 300), pantalla: pant, escala: 2) == nil)
    }
    prueba("geometriaZona usa coordenadas locales en una pantalla con origen negativo") {
        let g = geometriaZona(CGRect(x: -1820, y: 100, width: 200, height: 100),
                              pantalla: CGRect(x: -1920, y: 0, width: 1920, height: 1080), escala: 1)
        try esperar(g != nil)
        try cercaRect(g!.fuente, CGRect(x: 100, y: 880, width: 200, height: 100))
        try igual(g!.ancho, 200); try igual(g!.alto, 100)
    }
    prueba("elegirDispositivo respeta ninguno, predeterminado e id") {
        try esperar(elegirDispositivo(.id("airpods"), disponibles: ["mac"], predeterminado: "mac") == nil)
        try igual(elegirDispositivo(.id("mac"), disponibles: ["mac", "otro"], predeterminado: "otro"), "mac")
        try igual(elegirDispositivo(.predeterminado, disponibles: ["mac"], predeterminado: "mac"), "mac")
        try esperar(elegirDispositivo(.ninguno, disponibles: ["mac"], predeterminado: "mac") == nil)
    }
    prueba("evaluarEspacio: error bajo 2 GB, aviso bajo 5 GB, coma decimal") {
        let e = evaluarEspacio(bytesLibres: 1_500_000_000)
        try igual(e.error?.errorDescription, "Queda muy poco espacio en el disco (1,5 GB): libera espacio antes de grabar.")
        let poco = evaluarEspacio(bytesLibres: 4_000_000_000)
        try esperar(poco.error == nil)
        if case .tecnico? = poco.aviso {} else { throw Falla(description: "esperaba un aviso técnico, obtuve \(String(describing: poco.aviso))") }
        let ok = evaluarEspacio(bytesLibres: 50_000_000_000)
        try esperar(ok.error == nil && ok.aviso == nil)
    }
    prueba("el error de poco espacio no lleva el prefijo de escritura") {
        let d = evaluarEspacio(bytesLibres: 1_500_000_000).error?.errorDescription ?? ""
        try esperar(d.hasPrefix("Queda muy poco espacio"), d)
        try esperar(!d.contains("Falló la escritura"), d)
    }
    prueba("los errores de fuente no dicen que falló la escritura") {
        for e in [ErrorCaptura.zonaInvalida, ErrorCaptura.ventanaInvalida] {
            let d = e.errorDescription ?? ""
            try esperar(!d.isEmpty && !d.hasPrefix("Falló la escritura"), d)
        }
    }

    prueba("TurnoDeRotacion: con una rotación en curso no hay otra, y al terminar vuelve a haber") {
        let t = TurnoDeRotacion()
        try esperar(t.empezar(a: "b", actual: "a"))
        try esperar(t.rotando)
        try esperar(!t.empezar(a: "c", actual: "a"))
        t.terminar()
        try esperar(!t.rotando)
        try esperar(t.empezar(a: "c", actual: "a"))
    }
    prueba("TurnoDeRotacion: después de pedir el cierre no empieza ninguna") {
        let t = TurnoDeRotacion()
        t.pedirCierre()
        try esperar(!t.empezar(a: "b", actual: "a"))
        try esperar(!t.rotando)
    }
    prueba("TurnoDeRotacion: el mismo micrófono que el actual no rota") {
        let t = TurnoDeRotacion()
        try esperar(!t.empezar(a: "a", actual: "a"))
        try esperar(!t.rotando)
    }
    prueba("TurnoDeRotacion: cien llamadas concurrentes dejan exactamente una") {
        let t = TurnoDeRotacion()
        let candado = NSLock()
        var ganadoras = 0
        DispatchQueue.concurrentPerform(iterations: 100) { _ in
            if t.empezar(a: "b", actual: "a") { candado.lock(); ganadoras += 1; candado.unlock() }
        }
        try igual(ganadoras, 1)
    }

    prueba("DatosDeMicrofono: id y nombre se leen y escriben juntos desde varios hilos") {
        let d = DatosDeMicrofono()
        d.poner(id: "a", nombre: "A")
        try igual(d.id, "a"); try igual(d.nombre, "A")
        let candado = NSLock()
        var rotos = 0
        DispatchQueue.concurrentPerform(iterations: 200) { i in
            if i % 2 == 0 { d.poner(id: "b", nombre: "B") } else { d.poner(id: "a", nombre: "A") }
            let (id, nombre) = d.actual
            if (id == "a") != (nombre == "A") { candado.lock(); rotos += 1; candado.unlock() }
        }
        try igual(rotos, 0)
    }
}
