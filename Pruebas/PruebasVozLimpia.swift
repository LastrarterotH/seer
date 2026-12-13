import Foundation
import Accelerate

/// El desfase (en muestras) en que la correlación entre `limpio` y `original` es máxima, buscado en ±`margen`: `limpio[t +
/// desfase]` se parece a `original[t]`. Un segundo desde `desde`.
private func desfaseDeMaximaCorrelacion(original: URL, limpio: URL, desde: Double, margen: Int) throws -> Int {
    let o = try muestrasMono(original, desde: desde, hasta: desde + 1)
    let m = Double(margen) / 48_000
    let l = try muestrasMono(limpio, desde: desde - m, hasta: desde + 1 + m)
    let largo = min(o.count, l.count - 2 * margen)
    guard largo > 1000 else { throw Falla(description: "muy pocas muestras: \(o.count) y \(l.count)") }
    var resultado = [Float](repeating: 0, count: 2 * margen + 1)
    vDSP_conv(l, 1, o, 1, &resultado, 1, vDSP_Length(resultado.count), vDSP_Length(largo))
    var mayor: Float = 0
    var indice: vDSP_Length = 0
    vDSP_maxvi(resultado, 1, &mayor, &indice, vDSP_Length(resultado.count))
    return Int(indice) - margen
}

/// Una carpeta con eventos de 12 s, microfono.mov (la voz de prueba, desde el comienzo) y microfono-2.mov (otra copia, desde
/// los 6 s), sin pantalla.
private func carpetaDosSegmentos(_ nombre: String) throws -> (carpeta: URL, eventos: Eventos) {
    let voz = try vozDePrueba()
    let c = try carpetaNueva(nombre)
    try FileManager.default.copyItem(at: voz.original, to: c.appendingPathComponent("microfono.mov"))
    try FileManager.default.copyItem(at: voz.original, to: c.appendingPathComponent("microfono-2.mov"))
    var e = Eventos(anchoPixeles: 320, altoPixeles: 200, escala: 1, duracion: 12, pantallaInicio: 1000, muestras: [], clics: [])
    e.microfonoInicio = 1000
    e.microfonoSegmentos = [SegmentoAudio(archivo: "microfono-2.mov", inicio: 1006)]
    try e.guardar(c.appendingPathComponent("eventos.json"))
    return (c, e)
}

func pruebasVozLimpia() {
    prueba("limpiar voz: baja el ruido") {
        let voz = try vozDePrueba()
        let antes = try energiaAudio(voz.original, desde: 0.1, hasta: 0.9)
        let despues = try energiaAudio(voz.limpio, desde: 0.1, hasta: 0.9)
        try esperar(antes > 0.01, "el original casi no tiene ruido: \(antes)")
        try esperar(despues < 0.3 * antes, "RMS del ruido antes \(antes), después \(despues)")
    }
    prueba("limpiar voz: queda alineada") {
        let voz = try vozDePrueba()
        // La latencia de la unidad ronda los 90 ms (unas 4.400 muestras): el margen de búsqueda la cubre de sobra.
        let desfase = try desfaseDeMaximaCorrelacion(original: voz.original, limpio: voz.limpio,
                                                     desde: voz.frase.lowerBound + 0.5, margen: 6_000)
        try esperar(abs(desfase) <= 96, "desfase \(desfase) muestras")
    }
    prueba("limpiar voz: misma duración") {
        let voz = try vozDePrueba()
        guard let original = try duracionAudio(voz.original), let limpio = try duracionAudio(voz.limpio) else {
            throw Falla(description: "sin pista de audio")
        }
        try cerca(limpio, original, 0.01)
        try esperar(VozLimpia.completo(voz.limpio, original: voz.original), "no quedó completo")
    }
    prueba("limpiar voz: cancelar no deja archivo") {
        let voz = try vozDePrueba()
        let c = try carpetaNueva("voz-cancelar")
        let original = c.appendingPathComponent("microfono.mov")
        try FileManager.default.copyItem(at: voz.original, to: original)
        let destino = VozLimpia.archivo(para: "microfono.mov", en: c)
        try FileManager.default.createDirectory(at: destino.deletingLastPathComponent(), withIntermediateDirectories: true)
        var avanzo = false
        do {
            try limpiarVoz(original, a: destino, progreso: { _ in avanzo = true }, cancelado: { avanzo })
        } catch {}
        try esperar(avanzo, "nunca avisó el avance")
        try esperar(!FileManager.default.fileExists(atPath: destino.path), "quedó el destino")
        let parcial = VozLimpia.parcial(para: "microfono.mov", en: c)
        try igual(parcial.lastPathComponent, "microfono.mov.parcial.caf")
        try esperar(!FileManager.default.fileExists(atPath: parcial.path), "quedó el parcial")
    }
    prueba("voz limpia: dañada, parcial, pendientes y disponibles") {
        let voz = try vozDePrueba()
        let (c, e) = try carpetaDosSegmentos("voz-pendientes")
        let original = c.appendingPathComponent("microfono.mov")
        let destino = VozLimpia.archivo(para: "microfono.mov", en: c)
        try igual(destino.path, c.appendingPathComponent("voz-limpia/microfono.mov.caf").path)
        try FileManager.default.createDirectory(at: destino.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Bytes basura: no está completo.
        try Data((0..<4096).map { UInt8(truncatingIfNeeded: $0 &* 31) }).write(to: destino)
        try esperar(!VozLimpia.completo(destino, original: original), "un limpio dañado quedó completo")
        try igual(VozLimpia.pendientes(eventos: e, carpeta: c), ["microfono.mov", "microfono-2.mov"])
        // Un limpio bueno con nombre de parcial: no está completo.
        let parcial = VozLimpia.parcial(para: "microfono.mov", en: c)
        try FileManager.default.copyItem(at: voz.limpio, to: parcial)
        try esperar(!VozLimpia.completo(parcial, original: original), "un parcial quedó completo")
        // Solo el primero limpio.
        try FileManager.default.removeItem(at: destino)
        try FileManager.default.copyItem(at: voz.limpio, to: destino)
        try igual(VozLimpia.disponibles(eventos: e, carpeta: c), ["microfono.mov": destino])
        try igual(VozLimpia.pendientes(eventos: e, carpeta: c), ["microfono-2.mov"])
    }
    prueba("limpiador: no revive una carpeta borrada") {
        let (c, e) = try carpetaDosSegmentos("voz-borrada")
        let limpiador = LimpiadorVoz(carpeta: c, eventos: e)
        try FileManager.default.removeItem(at: c)
        let hecho = DispatchSemaphore(value: 0)
        var resultado: Bool?
        limpiador.empezar(progreso: { _ in }, listo: { resultado = $0; hecho.signal() })
        try esperar(hecho.wait(timeout: .now() + 30) == .success, "no terminó")
        try igual(resultado, false)
        try esperar(!FileManager.default.fileExists(atPath: c.path), "revivió la carpeta")
    }
    prueba("limpiador: uno cancelado y otro nuevo sobre la misma carpeta no se pisan") {
        let (c, e) = try carpetaDosSegmentos("voz-dos-limpiadores")
        let viejo = LimpiadorVoz(carpeta: c, eventos: e)
        let nuevo = LimpiadorVoz(carpeta: c, eventos: e)
        let hechos = DispatchSemaphore(value: 0)
        let candado = NSLock()
        var resultadoViejo: Bool?, resultadoNuevo: Bool?, lanzado = false
        let nuevoAvanzo = DispatchSemaphore(value: 0)
        var avisoNuevo = false
        // Al cerrar a mitad de cálculo: el viejo se cancela con el parcial abierto y el editor reabierto lanza el nuevo. El
        // viejo espera hasta 2 s a que el nuevo avance antes de seguir (y borrar su parcial): si corrieran a la vez, el nuevo
        // escribiría su parcial en ese rato y el viejo se lo borraría; en serie, el nuevo no puede avanzar y la espera vence.
        viejo.empezar(progreso: { p in
            candado.lock()
            guard p > 0, !lanzado else { candado.unlock(); return }
            lanzado = true
            candado.unlock()
            viejo.cancelar()
            nuevo.empezar(progreso: { p in
                candado.lock(); defer { candado.unlock() }
                if p > 0, !avisoNuevo { avisoNuevo = true; nuevoAvanzo.signal() }
            }, listo: { r in candado.lock(); resultadoNuevo = r; candado.unlock(); hechos.signal() })
            _ = nuevoAvanzo.wait(timeout: .now() + 2)
        }, listo: { r in candado.lock(); resultadoViejo = r; candado.unlock(); hechos.signal() })
        try esperar(hechos.wait(timeout: .now() + 60) == .success && hechos.wait(timeout: .now() + 60) == .success, "no terminaron")
        candado.lock(); let (rv, rn, l) = (resultadoViejo, resultadoNuevo, lanzado); candado.unlock()
        try esperar(l, "el viejo nunca avisó avance")
        try igual(rv, false)
        try igual(rn, true)
        try igual(VozLimpia.pendientes(eventos: e, carpeta: c), [])
        let sobras = try FileManager.default.contentsOfDirectory(atPath: c.appendingPathComponent(VozLimpia.carpeta).path)
            .filter { $0.contains("parcial") }
        try esperar(sobras.isEmpty, "quedó un parcial: \(sobras)")
    }
    prueba("limpiador: cancelar termina con false sin dejar parcial") {
        let (c, e) = try carpetaDosSegmentos("voz-limpiador-cancelado")
        let limpiador = LimpiadorVoz(carpeta: c, eventos: e)
        let hecho = DispatchSemaphore(value: 0)
        var resultado: Bool?
        limpiador.empezar(progreso: { p in if p > 0 { limpiador.cancelar() } }, listo: { resultado = $0; hecho.signal() })
        try esperar(hecho.wait(timeout: .now() + 60) == .success, "no terminó")
        try igual(resultado, false)
        let sobras = (try? FileManager.default.contentsOfDirectory(atPath: c.appendingPathComponent(VozLimpia.carpeta).path)) ?? []
        try esperar(!sobras.contains { $0.contains("parcial") }, "quedó un parcial: \(sobras)")
        try igual(VozLimpia.pendientes(eventos: e, carpeta: c), ["microfono.mov", "microfono-2.mov"])
    }
    prueba("limpiador: limpia los pendientes en orden y avisa el avance") {
        let (c, e) = try carpetaDosSegmentos("voz-limpiador")
        let limpiador = LimpiadorVoz(carpeta: c, eventos: e)
        let hecho = DispatchSemaphore(value: 0)
        let candado = NSLock()
        var avances: [Double] = []
        var resultado: Bool?
        limpiador.empezar(progreso: { p in candado.lock(); avances.append(p); candado.unlock() },
                          listo: { resultado = $0; hecho.signal() })
        try esperar(hecho.wait(timeout: .now() + 60) == .success, "no terminó")
        try igual(resultado, true)
        try igual(VozLimpia.pendientes(eventos: e, carpeta: c), [])
        try igual(VozLimpia.disponibles(eventos: e, carpeta: c).count, 2)
        candado.lock(); let vistos = avances; candado.unlock()
        try esperar(!vistos.isEmpty && zip(vistos, vistos.dropFirst()).allSatisfy { $0 <= $1 }, "avances \(vistos)")
        try esperar((vistos.last ?? 0) > 0.95 && (vistos.last ?? 2) <= 1, "último avance \(vistos.last ?? -1)")
    }
}
