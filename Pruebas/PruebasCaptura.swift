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
