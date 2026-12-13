import Foundation
import AVFoundation
import MotorMusica

// Pruebas de los nombres de la música, del escritor AAC y del preparador. Salvo la última, usan un generador de prueba
// (un seno de 440 Hz) que respeta `cancelado` y puede esperar una puerta antes de cada bloque para fijar el orden.

private let muestrasMusicaPreparador: URL = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Recursos").appendingPathComponent("Musica")

/// Una puerta que el generador de prueba cruza antes de cada bloque. Nunca espera más de 30 s (una prueba rota no cuelga).
private final class Puerta: @unchecked Sendable {
    private let c = NSCondition()
    private var abierta: Bool
    init(abierta: Bool) { self.abierta = abierta }
    func abrir() { c.lock(); abierta = true; c.broadcast(); c.unlock() }
    func pasar() {
        c.lock()
        let limite = Date().addingTimeInterval(30)
        while !abierta && c.wait(until: limite) {}
        c.unlock()
    }
}

/// El generador de prueba: un seno de 440 Hz a 0,3 de amplitud, continuo entre bloques.
private final class GeneradorPrueba: @unchecked Sendable {
    let puerta: Puerta
    /// Lanza un error propio antes de entregar ese bloque.
    var fallarEnBloque: Int?
    /// Entrega solo estos cuadros y termina sin error, como un generador roto o un disco que se llenó: el archivo queda corto.
    var entregarSolo: Int?
    private let c = NSCondition()
    private var _llamadas: [ArchivoMusica] = []
    private var _cancelados: [ArchivoMusica] = []

    init(abierta: Bool = true) { puerta = Puerta(abierta: abierta) }

    var llamadas: [ArchivoMusica] { c.lock(); defer { c.unlock() }; return _llamadas }
    var cancelados: [ArchivoMusica] { c.lock(); defer { c.unlock() }; return _cancelados }

    var generar: GenerarMusica { { [self] a, entregar, cancelado in try correr(a, entregar, cancelado) } }

    /// Espera hasta que el generador se haya llamado `n` veces.
    func esperarLlamadas(_ n: Int, linea: Int = #line) throws {
        try esperarCondicion({ _llamadas.count >= n }, "el generador no llegó a \(n) llamadas", linea: linea)
    }

    func esperarCancelados(_ n: Int, linea: Int = #line) throws {
        try esperarCondicion({ _cancelados.count >= n }, "el generador no vio \(n) cancelaciones", linea: linea)
    }

    private func esperarCondicion(_ cond: () -> Bool, _ mensaje: String, linea: Int) throws {
        c.lock(); defer { c.unlock() }
        let limite = Date().addingTimeInterval(20)
        while !cond() { if !c.wait(until: limite) { break } }
        if !cond() { throw Falla(description: "línea \(linea): \(mensaje)") }
    }

    private func correr(_ a: ArchivoMusica, _ entregar: (UnsafePointer<Float>, UnsafePointer<Float>, Int) throws -> Void,
                        _ cancelado: () -> Bool) throws {
        c.lock(); _llamadas.append(a); c.broadcast(); c.unlock()
        let l = UnsafeMutablePointer<Float>.allocate(capacity: 4096)
        let r = UnsafeMutablePointer<Float>.allocate(capacity: 4096)
        defer { l.deallocate(); r.deallocate() }
        var i = 0, bloque = 0
        let total = min(entregarSolo ?? a.cuadros, a.cuadros)
        while i < total {
            puerta.pasar()
            if cancelado() {
                c.lock(); _cancelados.append(a); c.broadcast(); c.unlock()
                throw ErrorPreparador.cancelado
            }
            if bloque == fallarEnBloque { throw Falla(description: "falla de prueba") }
            let n = min(4096, total - i)
            for k in 0..<n {
                let v = Float(0.3 * sin(2 * Double.pi * 440 * Double(i + k) / 48_000))
                l[k] = v
                r[k] = v
            }
            try entregar(l, r, n)
            i += n
            bloque += 1
        }
    }
}

/// Los avisos que recibe un interesado, en orden, y el hilo en que llegaron.
private final class Registro: @unchecked Sendable {
    private let c = NSCondition()
    private var _eventos: [EventoMusica] = []
    private var _enPrincipal = false

    var eventos: [EventoMusica] { c.lock(); defer { c.unlock() }; return _eventos }
    var algunoEnPrincipal: Bool { c.lock(); defer { c.unlock() }; return _enPrincipal }

    var aviso: (EventoMusica) -> Void {
        { [self] e in
            c.lock()
            _eventos.append(e)
            if Thread.isMainThread { _enPrincipal = true }
            c.broadcast()
            c.unlock()
        }
    }

    /// Espera el aviso final (`.completo` o `.fallo`) y lo devuelve.
    func esperarFinal(linea: Int = #line) throws -> EventoMusica {
        c.lock(); defer { c.unlock() }
        let limite = Date().addingTimeInterval(30)
        while true {
            if let f = _eventos.first(where: { esFinal($0) }) { return f }
            if !c.wait(until: limite) { throw Falla(description: "línea \(linea): no llegó el aviso final (\(_eventos))") }
        }
    }

    private func esFinal(_ e: EventoMusica) -> Bool {
        switch e {
        case .completo, .fallo: return true
        default: return false
        }
    }
}

private func urlCompleto(_ e: EventoMusica, linea: Int = #line) throws -> URL {
    guard case .completo(let u) = e else { throw Falla(description: "línea \(linea): esperaba .completo, llegó \(e)") }
    return u
}

private func archivoPrueba(_ semilla: UInt32, cuadros: Int = 48_000) -> ArchivoMusica {
    ArchivoMusica(estilo: "lofi", version: 1, semilla: semilla, cuadros: cuadros)
}

private func nombresEn(_ carpeta: URL) -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: carpeta.appendingPathComponent(ArchivoMusica.carpeta).path))
     ?? []).sorted()
}

private func parcialesEn(_ carpeta: URL) -> [String] { nombresEn(carpeta).filter { $0.contains(".parcial-") } }

/// El canal izquierdo de un archivo de audio, decodificado con `AVAudioFile`.
private func leerIzquierdo(_ url: URL) throws -> [Float] {
    let f = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
    var salida: [Float] = []
    salida.reserveCapacity(Int(f.length))
    guard let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 65_536) else {
        throw Falla(description: "sin memoria")
    }
    while f.framePosition < f.length {
        try f.read(into: b)
        if b.frameLength == 0 { break }
        salida.append(contentsOf: UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength)))
    }
    return salida
}

/// Escribe `cuadros` de un tono de 997 Hz con el escritor de Seer.
private func escribirTono(_ url: URL, cuadros: Int) throws {
    let e = try EscritorMusica(url: url)
    let l = [Float]((0..<cuadros).map { Float(0.2 * sin(2 * Double.pi * 997 * Double($0) / 48_000)) })
    try l.withUnsafeBufferPointer { p in try e.escribir(p.baseAddress!, p.baseAddress!, cuadros) }
    e.cerrar()
}

/// Error relativo en dB entre `b` y la referencia `a` en `rango`.
private func errorDB(_ a: [Float], _ b: [Float], _ rango: Range<Int>, desfase: Int = 0) -> Double {
    var err = 0.0, ref = 0.0
    for k in rango {
        let e = Double(b[k + desfase] - a[k])
        err += e * e
        ref += Double(a[k]) * Double(a[k])
    }
    return 10 * log10(max(err, 1e-30) / ref)
}

private func fechar(_ url: URL, haceMinutos m: Double) throws {
    try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-m * 60)], ofItemAtPath: url.path)
}

/// Espera, con un tope de 20 s, a que `cola` termine lo que ya tiene encolado.
private func esperarCola(_ cola: DispatchQueue, linea: Int = #line) throws {
    let listo = DispatchSemaphore(value: 0)
    cola.async { listo.signal() }
    if listo.wait(timeout: .now() + 20) != .success { throw Falla(description: "línea \(linea): la cola no terminó") }
}

func pruebasPreparadorMusica() {
    print("Preparador de música")

    prueba("música: AAC escrito y releído") {
        let c = try carpetaNueva("musica-aac")
        defer { try? FileManager.default.removeItem(at: c) }
        let url = c.appendingPathComponent("chirrido.m4a")
        let cuadros = 480_007
        // Un chirrido: un seno daría un desfase falso de un período (decisión 12).
        let original = (0..<cuadros).map { i -> Float in
            let t = Double(i) / 48_000
            return Float(0.3 * sin(2 * .pi * (200 + 300 * t) * t) * min(1, t * 4))
        }
        let e = try EscritorMusica(url: url)
        try original.withUnsafeBufferPointer { p in
            var i = 0
            while i < cuadros {   // en bloques de 4096, como el motor
                let n = min(4096, cuadros - i)
                try e.escribir(p.baseAddress! + i, p.baseAddress! + i, n)
                i += n
            }
        }
        e.cerrar()
        try igual(try AVAudioFile(forReading: url).length, AVAudioFramePosition(cuadros))
        let asset = AVURLAsset(url: url)
        guard let pista = try esperarAsyncPrueba({ try await asset.loadTracks(withMediaType: .audio).first }) else {
            throw Falla(description: "sin pista de audio")
        }
        let comp = AVMutableComposition()
        guard let p = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw Falla(description: "sin pista en la composición")
        }
        try p.insertTimeRange(CMTimeRange(start: .zero, duration: CMTime(value: CMTimeValue(cuadros), timescale: 48_000)),
                              of: pista, at: .zero)
        let lector = try AVAssetReader(asset: comp)
        let salida = AVAssetReaderAudioMixOutput(audioTracks: comp.tracks(withMediaType: .audio), audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false,
            AVLinearPCMIsBigEndianKey: false])
        lector.add(salida)
        try esperar(lector.startReading(), "no se pudo leer la composición")
        var izq: [Float] = []
        while let m = salida.copyNextSampleBuffer() {
            guard let b = CMSampleBufferGetDataBuffer(m) else { continue }
            let n = CMBlockBufferGetDataLength(b) / 4
            var tmp = [Float](repeating: 0, count: n)
            _ = tmp.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(b, atOffset: 0, dataLength: n * 4, destination: $0.baseAddress!) }
            for k in stride(from: 0, to: n, by: 2) { izq.append(tmp[k]) }
        }
        try igual(izq.count, cuadros)
        var mejor = 0, mejorV = -Double.infinity
        for d in -3000...3000 {
            var s = 0.0
            for k in 24_000..<28_800 where k + d >= 0 && k + d < izq.count { s += Double(izq[k + d] * original[k]) }
            if s > mejorV { mejorV = s; mejor = d }
        }
        try igual(mejor, 0)
        try esperar(errorDB(original, izq, 24_000..<(cuadros - 24_000)) < -60, "el AAC releído difiere demasiado")
    }

    prueba("archivo de música: nombres") {
        let a = ArchivoMusica(estilo: "lofi", version: 1, semilla: 42, cuadros: 480_000)
        let id = UUID()
        try igual(a.nombre, "lofi-v1-s42-480000.m4a")
        try igual(a.nombreAdelanto, "lofi-v1-s42-480000-adelanto.m4a")
        try igual(a.nombreParcial(id), "lofi-v1-s42-480000.parcial-\(id.uuidString).m4a")
        try igual(a.nombreParcialAdelanto(id), "lofi-v1-s42-480000-adelanto.parcial-\(id.uuidString).m4a")
        try cerca(a.segundos, 10, 1e-12)
        try igual(ArchivoMusica(nombre: a.nombre), a)
        try igual(ArchivoMusica(nombre: a.nombreAdelanto), nil)
        try igual(ArchivoMusica(nombre: a.nombreParcial(id)), nil)
        try igual(ArchivoMusica(nombre: a.nombreParcialAdelanto(id)), nil)
        try igual(ArchivoMusica(nombre: "otra.m4a"), nil)
        let grande = ArchivoMusica(estilo: "ambient", version: 3, semilla: UInt32.max, cuadros: 345_600_000)
        try igual(ArchivoMusica(nombre: grande.nombre), grande)
        try igual(cuadrosMusica(125.5), 6_024_000)
        try igual(cuadrosMusica(7200), 345_600_000)
        // La receta: estilo, versión y semilla (los cuadros no son de la receta).
        var m = MusicaProyecto(estilo: "lofi", version: 1, semilla: 42)
        try esperar(a.mismaReceta(m))
        m.semilla = 43
        try esperar(!a.mismaReceta(m))
        m = MusicaProyecto(estilo: "lofi", version: 2, semilla: 42)
        try esperar(!a.mismaReceta(m))
        m = MusicaProyecto(estilo: "ambient", version: 1, semilla: 42)
        try esperar(!a.mismaReceta(m))
    }

    prueba("archivo de música: completo") {
        let c = try carpetaNueva("musica-completo")
        defer { try? FileManager.default.removeItem(at: c) }
        let dir = c.appendingPathComponent(ArchivoMusica.carpeta)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let justo = archivoPrueba(1)
        try escribirTono(dir.appendingPathComponent(justo.nombre), cuadros: justo.cuadros)
        try igual(completoMusica(justo, en: c)?.lastPathComponent, justo.nombre)
        let corto48 = archivoPrueba(2)
        try escribirTono(dir.appendingPathComponent(corto48.nombre), cuadros: corto48.cuadros - 48)
        try igual(completoMusica(corto48, en: c)?.lastPathComponent, corto48.nombre)
        let corto49 = archivoPrueba(3)
        try escribirTono(dir.appendingPathComponent(corto49.nombre), cuadros: corto49.cuadros - 49)
        try igual(completoMusica(corto49, en: c), nil)
        let roto = archivoPrueba(4)
        try Data("no soy audio".utf8).write(to: dir.appendingPathComponent(roto.nombre))
        try igual(completoMusica(roto, en: c), nil)
        try igual(completoMusica(archivoPrueba(5), en: c), nil)
    }

    prueba("adelanto: segundos") {
        try igual(segundosAdelanto(duracion: 300, cabezal: 0), 60)
        try igual(segundosAdelanto(duracion: 300, cabezal: 100), 160)
        try igual(segundosAdelanto(duracion: 300, cabezal: 290), nil)
        try igual(segundosAdelanto(duracion: 60, cabezal: 0), nil)
        try igual(segundosAdelanto(duracion: 61, cabezal: 0), 60)
        try igual(segundosAdelanto(duracion: 7200, cabezal: 0), 60)
    }

    prueba("preparador: adelanto y completo") {
        let c = try carpetaNueva("musica-adelanto")
        defer { try? FileManager.default.removeItem(at: c) }
        let gen = GeneradorPrueba()
        let prep = PreparadorMusica(generar: gen.generar)
        let a = archivoPrueba(7, cuadros: cuadrosMusica(90))
        let reg = Registro()
        prep.pedir(a, en: c, para: .editor(UUID()), cabezal: 0, aviso: reg.aviso)
        let completo = try urlCompleto(try reg.esperarFinal())
        let ev = reg.eventos
        guard let iAd = ev.firstIndex(where: { if case .adelanto = $0 { return true }; return false }),
              case .adelanto(let urlAd, let hasta) = ev[iAd] else {
            throw Falla(description: "no llegó el adelanto: \(ev)")
        }
        try esperar(iAd < ev.count - 1, "el adelanto llegó después del completo")
        try cerca(hasta, 60, 1e-9)
        try igual(urlAd.lastPathComponent, a.nombreAdelanto)
        try igual(completo.lastPathComponent, a.nombre)
        try esperar(!reg.algunoEnPrincipal, "un aviso llegó en el hilo principal")
        // Los avances suben, a lo más cada 1 %, y llegan a 1.
        let avances = ev.compactMap { e -> Double? in if case .avance(let p) = e { return p }; return nil }
        try esperar(avances.count <= 101 && avances == avances.sorted() && avances.last == 1, "avances: \(avances)")
        let largoAd = try AVAudioFile(forReading: urlAd).length
        try cerca(Double(largoAd) / 48_000, 60, 0.001)
        let izqAd = try leerIzquierdo(urlAd)
        let izqCompleto = try leerIzquierdo(completo)
        try esperar(errorDB(izqCompleto, izqAd, 0..<Int(59.9 * 48_000)) < -60, "el adelanto no coincide con el completo")
        try igual(parcialesEn(c), [])
        try esperar(FileManager.default.fileExists(atPath: urlAd.path), "el preparador borró el adelanto")
    }

    prueba("preparador: sin adelanto hasta 60 s ni para exportar") {
        let c = try carpetaNueva("musica-sin-adelanto")
        defer { try? FileManager.default.removeItem(at: c) }
        let prep = PreparadorMusica(generar: GeneradorPrueba().generar)
        let reg60 = Registro()
        prep.pedir(archivoPrueba(1, cuadros: cuadrosMusica(60)), en: c, para: .editor(UUID()), cabezal: 0, aviso: reg60.aviso)
        _ = try urlCompleto(try reg60.esperarFinal())
        let reg90 = Registro()
        prep.pedir(archivoPrueba(2, cuadros: cuadrosMusica(90)), en: c, para: .exportacion(UUID()), cabezal: nil,
                   aviso: reg90.aviso)
        _ = try urlCompleto(try reg90.esperarFinal())
        for e in reg60.eventos + reg90.eventos { if case .adelanto = e { throw Falla(description: "llegó un adelanto") } }
        try esperar(!nombresEn(c).contains { $0.contains("adelanto") }, "quedó un adelanto: \(nombresEn(c))")
    }

    prueba("preparador: guarda 3 completos") {
        let c = try carpetaNueva("musica-tres")
        defer { try? FileManager.default.removeItem(at: c) }
        let prep = PreparadorMusica(generar: GeneradorPrueba().generar)
        let editor = InteresadoMusica.editor(UUID())
        var urls: [URL] = []
        for s in UInt32(1)...4 {
            let reg = Registro()
            prep.pedir(archivoPrueba(s), en: c, para: editor, cabezal: 0, aviso: reg.aviso)
            urls.append(try urlCompleto(try reg.esperarFinal()))
        }
        try igual(nombresEn(c), [archivoPrueba(2).nombre, archivoPrueba(3).nombre, archivoPrueba(4).nombre].sorted())

        // `usar` sobre el más viejo antes del cuarto lo salva: se va el segundo.
        let d = try carpetaNueva("musica-tres-usar")
        defer { try? FileManager.default.removeItem(at: d) }
        urls = []
        for s in UInt32(1)...3 {
            let reg = Registro()
            prep.pedir(archivoPrueba(s), en: d, para: editor, cabezal: 0, aviso: reg.aviso)
            urls.append(try urlCompleto(try reg.esperarFinal()))
        }
        try fechar(urls[0], haceMinutos: 3)
        try fechar(urls[1], haceMinutos: 2)
        try fechar(urls[2], haceMinutos: 1)
        prep.usar(urls[0])
        let reg = Registro()
        prep.pedir(archivoPrueba(4), en: d, para: editor, cabezal: 0, aviso: reg.aviso)
        _ = try urlCompleto(try reg.esperarFinal())
        try igual(nombresEn(d), [archivoPrueba(1).nombre, archivoPrueba(3).nombre, archivoPrueba(4).nombre].sorted())
    }

    prueba("preparador: la poda salta lo que una exportación retiene") {
        let c = try carpetaNueva("musica-retenido")
        defer { try? FileManager.default.removeItem(at: c) }
        let prep = PreparadorMusica(generar: GeneradorPrueba().generar)
        let editor = InteresadoMusica.editor(UUID())
        var urls: [URL] = []
        for s in UInt32(1)...3 {
            let reg = Registro()
            prep.pedir(archivoPrueba(s), en: c, para: editor, cabezal: 0, aviso: reg.aviso)
            urls.append(try urlCompleto(try reg.esperarFinal()))
        }
        // Dos exportaciones con el mismo archivo: queda retenido hasta que lo suelta la segunda.
        prep.retener(urls[0]); prep.retener(urls[0]); prep.liberar(urls[0])
        try esperar(prep.retenido(urls[0]), "una exportación todavía lo usa")
        try fechar(urls[0], haceMinutos: 3)
        try fechar(urls[1], haceMinutos: 2)
        try fechar(urls[2], haceMinutos: 1)
        let reg4 = Registro()
        prep.pedir(archivoPrueba(4), en: c, para: editor, cabezal: 0, aviso: reg4.aviso)
        _ = try urlCompleto(try reg4.esperarFinal())
        // 4 completos y uno retenido: el retenido queda, aunque sea el más viejo, y no le quita lugar a los 3 más nuevos.
        try igual(nombresEn(c), (UInt32(1)...4).map { archivoPrueba($0).nombre }.sorted())
        // Suelto, vuelve a la poda de siempre.
        prep.liberar(urls[0])
        try esperar(!prep.retenido(urls[0]), "sigue retenido")
        let reg5 = Registro()
        prep.pedir(archivoPrueba(5), en: c, para: editor, cabezal: 0, aviso: reg5.aviso)
        _ = try urlCompleto(try reg5.esperarFinal())
        try igual(nombresEn(c), (UInt32(3)...5).map { archivoPrueba($0).nombre }.sorted())
    }

    prueba("preparador: cancelar no deja parciales") {
        let c = try carpetaNueva("musica-cancelar")
        defer { try? FileManager.default.removeItem(at: c) }
        let gen = GeneradorPrueba(abierta: false)
        let prep = PreparadorMusica(generar: gen.generar)
        let editor = InteresadoMusica.editor(UUID())
        let x = archivoPrueba(1, cuadros: 48_000 * 5), y = archivoPrueba(2)
        let regX = Registro(), regY = Registro()
        prep.pedir(x, en: c, para: editor, cabezal: 0, aviso: regX.aviso)
        try gen.esperarLlamadas(1)
        try esperar(!parcialesEn(c).isEmpty, "el trabajo de X no abrió su parcial")
        prep.pedir(y, en: c, para: editor, cabezal: 0, aviso: regY.aviso)
        gen.puerta.abrir()
        try gen.esperarCancelados(1)
        try igual(gen.cancelados, [x])
        try igual(try urlCompleto(try regY.esperarFinal()).lastPathComponent, y.nombre)
        try igual(parcialesEn(c), [])
        try igual(nombresEn(c), [y.nombre])
        try igual(regX.eventos.filter { if case .avance = $0 { return false }; return true }, [])
    }

    prueba("preparador: el más nuevo gana") {
        let c = try carpetaNueva("musica-nuevo")
        defer { try? FileManager.default.removeItem(at: c) }
        let gen = GeneradorPrueba(abierta: false)
        let prep = PreparadorMusica(generar: gen.generar)
        let editor = InteresadoMusica.editor(UUID())
        let x = archivoPrueba(1), y = archivoPrueba(2), z = archivoPrueba(3)
        let regZ = Registro()
        prep.pedir(x, en: c, para: editor, cabezal: 0, aviso: Registro().aviso)
        try gen.esperarLlamadas(1)
        prep.pedir(y, en: c, para: editor, cabezal: 0, aviso: Registro().aviso)
        prep.pedir(z, en: c, para: editor, cabezal: 0, aviso: regZ.aviso)
        gen.puerta.abrir()
        try igual(try urlCompleto(try regZ.esperarFinal()).lastPathComponent, z.nombre)
        try igual(gen.llamadas, [x, z])
        try igual(gen.cancelados, [x])
        try igual(nombresEn(c), [z.nombre])
    }

    prueba("preparador: repetir el pedido en curso no lo reinicia") {
        let c = try carpetaNueva("musica-repetir")
        defer { try? FileManager.default.removeItem(at: c) }
        let gen = GeneradorPrueba(abierta: false)
        let prep = PreparadorMusica(generar: gen.generar)
        let editor = InteresadoMusica.editor(UUID())
        let x = archivoPrueba(1)
        let primero = Registro(), segundo = Registro()
        prep.pedir(x, en: c, para: editor, cabezal: 0, aviso: primero.aviso)
        try gen.esperarLlamadas(1)
        prep.pedir(x, en: c, para: editor, cabezal: 0, aviso: segundo.aviso)
        gen.puerta.abrir()
        try igual(try urlCompleto(try segundo.esperarFinal()).lastPathComponent, x.nombre)
        try igual(gen.llamadas, [x])
        try igual(gen.cancelados, [])
        try esperar(!primero.eventos.contains { if case .completo = $0 { return true }; return false },
                    "el aviso reemplazado recibió el completo")
    }

    prueba("preparador: se suma a un trabajo") {
        let c = try carpetaNueva("musica-suma")
        defer { try? FileManager.default.removeItem(at: c) }
        let gen = GeneradorPrueba(abierta: false)
        let prep = PreparadorMusica(generar: gen.generar)
        let x = archivoPrueba(1)
        let regE = Registro(), regX = Registro()
        prep.pedir(x, en: c, para: .editor(UUID()), cabezal: 0, aviso: regE.aviso)
        try gen.esperarLlamadas(1)
        prep.pedir(x, en: c, para: .exportacion(UUID()), cabezal: nil, aviso: regX.aviso)
        gen.puerta.abrir()
        try igual(try urlCompleto(try regE.esperarFinal()).lastPathComponent, x.nombre)
        try igual(try urlCompleto(try regX.esperarFinal()).lastPathComponent, x.nombre)
        try igual(gen.llamadas, [x])
    }

    prueba("preparador: dos editores y una exportación") {
        let c = try carpetaNueva("musica-dos-editores")
        defer { try? FileManager.default.removeItem(at: c) }
        let gen = GeneradorPrueba(abierta: false)
        let prep = PreparadorMusica(generar: gen.generar)
        let a = InteresadoMusica.editor(UUID()), b = InteresadoMusica.editor(UUID())
        let e = InteresadoMusica.exportacion(UUID())
        let x = archivoPrueba(1, cuadros: 48_000 * 3), y = archivoPrueba(2)
        let regA = Registro(), regAY = Registro(), regB = Registro(), regE = Registro()
        prep.pedir(x, en: c, para: a, cabezal: 0, aviso: regA.aviso)
        prep.pedir(x, en: c, para: b, cabezal: 0, aviso: regB.aviso)
        prep.pedir(x, en: c, para: e, cabezal: nil, aviso: regE.aviso)
        try gen.esperarLlamadas(1)
        prep.pedir(y, en: c, para: a, cabezal: 0, aviso: regAY.aviso)
        prep.soltar(b)
        gen.puerta.abrir()
        try igual(try urlCompleto(try regE.esperarFinal()).lastPathComponent, x.nombre)
        try igual(try urlCompleto(try regAY.esperarFinal()).lastPathComponent, y.nombre)
        try igual(gen.llamadas, [x, y])
        try igual(gen.cancelados, [])
        try esperar(completoMusica(x, en: c) != nil, "el completo de X no quedó")
        for r in [regA, regB] {
            try esperar(!r.eventos.contains { if case .completo = $0 { return true }; return false },
                        "un editor que se fue recibió el completo de X")
        }
    }

    prueba("preparador: falla") {
        let c = try carpetaNueva("musica-falla")
        defer { try? FileManager.default.removeItem(at: c) }
        let gen = GeneradorPrueba(abierta: false)
        gen.fallarEnBloque = 3
        let prep = PreparadorMusica(generar: gen.generar)
        let x = archivoPrueba(1)
        let regE = Registro(), regX = Registro()
        prep.pedir(x, en: c, para: .editor(UUID()), cabezal: 0, aviso: regE.aviso)
        prep.pedir(x, en: c, para: .exportacion(UUID()), cabezal: nil, aviso: regX.aviso)
        try gen.esperarLlamadas(1)
        gen.puerta.abrir()
        for r in [regE, regX] {
            guard case .fallo(let m) = try r.esperarFinal() else { throw Falla(description: "esperaba .fallo") }
            try esperar(!m.isEmpty && !m.contains("/") && !m.contains("prueba"), "frase de falla: \(m)")
        }
        try igual(parcialesEn(c), [])
        gen.fallarEnBloque = nil
        let otra = Registro()
        prep.pedir(x, en: c, para: .editor(UUID()), cabezal: 0, aviso: otra.aviso)
        _ = try urlCompleto(try otra.esperarFinal())
        try igual(gen.llamadas, [x, x])
    }

    prueba("preparador: un completo corto no llega a su nombre") {
        let c = try carpetaNueva("musica-corto")
        defer { try? FileManager.default.removeItem(at: c) }
        let gen = GeneradorPrueba()
        gen.entregarSolo = 24_000
        let prep = PreparadorMusica(generar: gen.generar)
        let x = archivoPrueba(1)
        let reg = Registro()
        prep.pedir(x, en: c, para: .editor(UUID()), cabezal: 0, aviso: reg.aviso)
        guard case .fallo(let m) = try reg.esperarFinal() else { throw Falla(description: "esperaba .fallo") }
        try igual(m, "no se pudo guardar la música en el disco")
        // Ni con su nombre ni como parcial: no cuenta entre los 3 completos.
        try igual(nombresEn(c), [])
    }

    prueba("preparador: parciales ajenos, adelantos viejos y grabación borrada") {
        let c = try carpetaNueva("musica-ajenos")
        defer { try? FileManager.default.removeItem(at: c) }
        let dir = c.appendingPathComponent(ArchivoMusica.carpeta)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let viejo = archivoPrueba(7), conCompleto = archivoPrueba(8), reciente = archivoPrueba(9)
        let id = UUID()
        let borrar = [viejo.nombreParcial(id), viejo.nombreParcialAdelanto(id), viejo.nombreAdelanto,
                      conCompleto.nombreAdelanto]
        let quedan = [reciente.nombreParcial(id), reciente.nombreParcialAdelanto(id), reciente.nombreAdelanto]
        for n in borrar + quedan { try Data("x".utf8).write(to: dir.appendingPathComponent(n)) }
        try escribirTono(dir.appendingPathComponent(conCompleto.nombre), cuadros: conCompleto.cuadros)
        for n in borrar { try fechar(dir.appendingPathComponent(n), haceMinutos: 11) }
        for n in quedan { try fechar(dir.appendingPathComponent(n), haceMinutos: 1) }
        let prep = PreparadorMusica(generar: GeneradorPrueba().generar)
        let reg = Registro()
        let nuevo = archivoPrueba(10)
        prep.pedir(nuevo, en: c, para: .editor(UUID()), cabezal: 0, aviso: reg.aviso)
        _ = try urlCompleto(try reg.esperarFinal())
        try igual(nombresEn(c), (quedan + [conCompleto.nombre, nuevo.nombre]).sorted())

        // La grabación se borra a mitad del render: falla y la carpeta no reaparece.
        let g = try carpetaNueva("musica-borrada")
        defer { try? FileManager.default.removeItem(at: g) }
        let gen = GeneradorPrueba(abierta: false)
        let prep2 = PreparadorMusica(generar: gen.generar)
        let reg2 = Registro()
        prep2.pedir(archivoPrueba(1, cuadros: 48_000 * 3), en: g, para: .editor(UUID()), cabezal: 0, aviso: reg2.aviso)
        try gen.esperarLlamadas(1)
        try FileManager.default.removeItem(at: g)
        gen.puerta.abrir()
        guard case .fallo = try reg2.esperarFinal() else { throw Falla(description: "esperaba .fallo") }
        try esperar(!FileManager.default.fileExists(atPath: g.path), "la carpeta de la grabación reapareció")
    }

    prueba("preparador: al cerrar el editor se van los adelantos con completo y los parciales huérfanos") {
        let c = try carpetaNueva("musica-cerrar")
        defer { try? FileManager.default.removeItem(at: c) }
        let dir = c.appendingPathComponent(ArchivoMusica.carpeta)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let conCompleto = archivoPrueba(1), sinCompleto = archivoPrueba(2), otroLargo = archivoPrueba(3, cuadros: 96_000)
        let huerfano = archivoPrueba(4)
        try escribirTono(dir.appendingPathComponent(conCompleto.nombre), cuadros: conCompleto.cuadros)
        // La receta 3 tiene completo, pero de otro largo: ese adelanto queda.
        try escribirTono(dir.appendingPathComponent(archivoPrueba(3).nombre), cuadros: archivoPrueba(3).cuadros)
        let id = UUID()
        let borrar = [conCompleto.nombreAdelanto, huerfano.nombreParcial(id), huerfano.nombreParcialAdelanto(id)]
        let quedan = [sinCompleto.nombreAdelanto, otroLargo.nombreAdelanto]
        for n in borrar + quedan {
            try Data("x".utf8).write(to: dir.appendingPathComponent(n))
            try fechar(dir.appendingPathComponent(n), haceMinutos: 2)   // la limpieza de 10 min no los borraría
        }
        // Un parcial tocado recién puede ser de un render vivo de otro proceso: queda.
        let reciente = archivoPrueba(5).nombreParcial(UUID())
        try Data("x".utf8).write(to: dir.appendingPathComponent(reciente))
        let cola = DispatchQueue(label: "prueba.musica.cerrar")
        let prep = PreparadorMusica(generar: GeneradorPrueba().generar, cola: cola)
        prep.soltar(.editor(UUID()), cerrando: c)
        try esperarCola(cola)
        try igual(nombresEn(c), (quedan + [reciente, conCompleto.nombre, archivoPrueba(3).nombre]).sorted())

        // Con una exportación que todavía espera en esa carpeta, cerrar el editor no limpia nada.
        try Data("x".utf8).write(to: dir.appendingPathComponent(conCompleto.nombreAdelanto))
        let gen = GeneradorPrueba(abierta: false)
        let prep2 = PreparadorMusica(generar: gen.generar, cola: cola)
        let reg = Registro()
        prep2.pedir(archivoPrueba(6), en: c, para: .exportacion(UUID()), cabezal: nil, aviso: reg.aviso)
        try gen.esperarLlamadas(1)
        prep2.soltar(.editor(UUID()), cerrando: c)
        gen.puerta.abrir()
        _ = try urlCompleto(try reg.esperarFinal())
        try esperarCola(cola)
        try esperar(nombresEn(c).contains(conCompleto.nombreAdelanto), "limpió con una exportación esperando: \(nombresEn(c))")
    }

    prueba("preparador: al cerrar quedan 3 completos aunque una exportación retuvo uno") {
        let c = try carpetaNueva("musica-cerrar-tres")
        defer { try? FileManager.default.removeItem(at: c) }
        let prep = PreparadorMusica(generar: GeneradorPrueba().generar)
        let editor = InteresadoMusica.editor(UUID())
        var urls: [URL] = []
        for s in UInt32(1)...3 {
            let reg = Registro()
            prep.pedir(archivoPrueba(s), en: c, para: editor, cabezal: 0, aviso: reg.aviso)
            urls.append(try urlCompleto(try reg.esperarFinal()))
        }
        try fechar(urls[0], haceMinutos: 4)
        try fechar(urls[1], haceMinutos: 3)
        try fechar(urls[2], haceMinutos: 2)
        // Una exportación retiene el tercero mientras el editor pide la cuarta versión: la poda lo salta.
        prep.retener(urls[2])
        let reg4 = Registro()
        prep.pedir(archivoPrueba(4), en: c, para: editor, cabezal: 0, aviso: reg4.aviso)
        _ = try urlCompleto(try reg4.esperarFinal())
        prep.liberar(urls[2])
        try igual(nombresEn(c).count, 4)
        // Al cerrar el editor quedan los 3 de fecha más reciente.
        let cola = DispatchQueue(label: "prueba.musica.cerrar-tres")
        let prep2 = PreparadorMusica(generar: GeneradorPrueba().generar, cola: cola)
        prep2.soltar(editor, cerrando: c)
        try esperarCola(cola)
        try igual(nombresEn(c), [archivoPrueba(2).nombre, archivoPrueba(3).nombre, archivoPrueba(4).nombre].sorted())
    }

    prueba("preparador: al cerrar no borra un completo que una exportación sigue reteniendo") {
        let c = try carpetaNueva("musica-cerrar-retenido")
        defer { try? FileManager.default.removeItem(at: c) }
        let dir = c.appendingPathComponent(ArchivoMusica.carpeta)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var urls: [URL] = []
        for s in UInt32(1)...5 {
            let a = archivoPrueba(s)
            let u = dir.appendingPathComponent(a.nombre)
            try escribirTono(u, cuadros: a.cuadros)
            try fechar(u, haceMinutos: Double(10 - Int(s)))
            urls.append(u)
        }
        let cola = DispatchQueue(label: "prueba.musica.cerrar-retenido")
        let prep = PreparadorMusica(generar: GeneradorPrueba().generar, cola: cola)
        prep.retener(urls[0])
        prep.soltar(.editor(UUID()), cerrando: c)
        try esperarCola(cola)
        // El retenido (el más viejo) queda y no cuenta; de los otros, los 3 más recientes.
        try igual(nombresEn(c), [archivoPrueba(1).nombre, archivoPrueba(3).nombre, archivoPrueba(4).nombre,
                                 archivoPrueba(5).nombre].sorted())
        prep.liberar(urls[0])
    }

    prueba("preparador: un completo que ya existe") {
        let c = try carpetaNueva("musica-existe")
        defer { try? FileManager.default.removeItem(at: c) }
        let x = archivoPrueba(1)
        let dir = c.appendingPathComponent(ArchivoMusica.carpeta)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try escribirTono(dir.appendingPathComponent(x.nombre), cuadros: x.cuadros)
        let gen = GeneradorPrueba(abierta: false)
        let prep = PreparadorMusica(generar: gen.generar)
        let reg = Registro()
        prep.pedir(x, en: c, para: .editor(UUID()), cabezal: 0, aviso: reg.aviso)
        try igual(try urlCompleto(try reg.esperarFinal()).lastPathComponent, x.nombre)
        try igual(reg.eventos.count, 1)
        try igual(gen.llamadas, [])
        gen.puerta.abrir()
    }

    prueba("preparador: esperar desde el hilo principal") {
        try esperar(Thread.isMainThread, "las pruebas corren en el hilo principal")
        let c = try carpetaNueva("musica-esperar")
        defer { try? FileManager.default.removeItem(at: c) }
        let prep = PreparadorMusica(generar: GeneradorPrueba().generar)
        let x = archivoPrueba(1, cuadros: 48_000 * 4)
        var avances: [Double] = []
        var fueraDelPrincipal = false
        let url = try prep.esperar(x, en: c, para: .exportacion(UUID()), avance: { p in
            if !Thread.isMainThread { fueraDelPrincipal = true }
            avances.append(p)
        }, cancelado: { false })
        try igual(url.lastPathComponent, x.nombre)
        try esperar(!fueraDelPrincipal, "avance se llamó fuera del hilo principal")
        try esperar(avances.last == 1 && avances == avances.sorted(), "avances: \(avances)")
    }

    prueba("preparador: esperar se cancela") {
        let c = try carpetaNueva("musica-esperar-cancela")
        defer { try? FileManager.default.removeItem(at: c) }
        let gen = GeneradorPrueba(abierta: false)
        let prep = PreparadorMusica(generar: gen.generar)
        let x = archivoPrueba(1)
        var vueltas = 0
        do {
            _ = try prep.esperar(x, en: c, para: .exportacion(UUID()), avance: { _ in }, cancelado: {
                vueltas += 1
                return gen.llamadas.count >= 1 && vueltas > 3
            })
            throw Falla(description: "esperar no se canceló")
        } catch ErrorPreparador.cancelado {}
        gen.puerta.abrir()
        try gen.esperarCancelados(1)
        try igual(gen.cancelados, [x])
        // El trabajo cancelado borra su parcial (el generador ya volvió; el `defer` corre enseguida después).
        let limite = Date().addingTimeInterval(5)
        while !parcialesEn(c).isEmpty && Date() < limite { Thread.sleep(forTimeInterval: 0.01) }
        try igual(parcialesEn(c), [])
        try igual(completoMusica(x, en: c), nil)
    }

    prueba("preparador: con el motor real") {
        try igual(estiloMusica(""), nil)
        try igual(estiloMusica("nada"), nil)
        try igual(catalogoMusica.map(\.id), CatalogoMusica.estilos.map(\.id))
        try igual(estiloMusica("ambient")?.nombre, "Ambient luminoso")
        let a = ArchivoMusica(estilo: "ambient", version: 1, semilla: 1, cuadros: 480_000)
        try igual(try PuenteMusica.inicioCadencia(a),
                  try GeneradorMusica.inicioCadencia(PedidoMusica(estilo: "ambient", semilla: 1, cuadros: 480_000)))
        // Una versión que no es la del catálogo y un estilo desconocido fallan con una frase, sin generar.
        for malo in [ArchivoMusica(estilo: "ambient", version: 99, semilla: 1, cuadros: 480_000),
                     ArchivoMusica(estilo: "nada", version: 1, semilla: 1, cuadros: 480_000)] {
            do {
                try PuenteMusica.generar(malo, muestras: muestrasMusicaPreparador, entregar: { _, _, _ in
                    throw Falla(description: "no debía generar")
                }, cancelado: { false })
                throw Falla(description: "\(malo.nombre) no falló")
            } catch ErrorPreparador.falla(let m) {
                try esperar(!m.isEmpty && !m.contains("/"), "frase: \(m)")
            }
        }
        let c = try carpetaNueva("musica-real")
        defer { try? FileManager.default.removeItem(at: c) }
        let prep = PreparadorMusica(generar: {
            try PuenteMusica.generar($0, muestras: muestrasMusicaPreparador, entregar: $1, cancelado: $2)
        })
        let url = try prep.esperar(a, en: c, para: .exportacion(UUID()), avance: { _ in }, cancelado: { false })
        try igual(completoMusica(a, en: c), url)
        try igual(parcialesEn(c), [])
    }
}
