import Foundation
import CoreGraphics
import CoreImage
import AVFoundation

private let tol = 0.08   // H.264 con submuestreo de croma desplaza los colores

/// Carpeta de 2 s con pantalla.mov (inicio 1000) y audio opcional. `inicio` en reloj del sistema.
private func prepararConAudio(_ nombre: String, mic: (frecuencia: Double, inicio: Double)? = nil,
                              apps: (frecuencia: Double, inicio: Double)? = nil,
                              silencioMic: Bool = false, registrarInicios: Bool = true) throws -> URL {
    let c = try prepararCarpeta(nombre, pantalla: [(0, azul)], duracion: 2)
    var e = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
    if let m = mic {
        try escribirAudioPrueba(c.appendingPathComponent("microfono.mov"), frecuencia: m.frecuencia, duracion: 2.5, inicio: m.inicio)
        if registrarInicios { e.microfonoInicio = m.inicio }
    }
    if let a = apps {
        try escribirAudioPrueba(c.appendingPathComponent("audio-apps.mov"), frecuencia: a.frecuencia, duracion: 2.5, inicio: a.inicio)
        if registrarInicios { e.appsInicio = a.inicio }
    }
    try e.guardar(c.appendingPathComponent("eventos.json"))
    if silencioMic {
        var p = try Proyecto.cargar(c.appendingPathComponent("proyecto.json"), eventos: e)
        p.audio.general = AjustesAudio(silencioMicrofono: true)
        try p.guardar(c.appendingPathComponent("proyecto.json"))
    }
    return c
}

private func ped(_ i: Double, _ f: Double, _ v: Double = 1, cortado: Bool = false,
                 sonido: SonidoPedazo = .automatico) -> Pedazo {
    Pedazo(inicio: i, fin: f, cortado: cortado, velocidad: v, sonido: sonido)
}

/// Un cuadro cada 1/30 s durante `duracion` s, del color que diga `color(t)`.
private func pantallaContinua(_ duracion: Double, _ color: (Double) -> RGBA) -> [(t: Double, color: RGBA)] {
    (0..<Int((duracion * 30).rounded())).map { k in (t: Double(k) / 30, color: color(Double(k) / 30)) }
}

/// Azul de 0 a 2, verde de 2 a 4 y amarilla de 4 a 6, un cuadro cada 1/30 s.
private let tresColores = pantallaContinua(6) { $0 < 2 ? azul : ($0 < 4 ? verde : amarillo) }

/// Guarda el proyecto de la carpeta con este contenido.
private func fijarContenido(_ c: URL, _ contenido: [Pedazo]) throws {
    let e = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
    var p = try Proyecto.cargar(c.appendingPathComponent("proyecto.json"), eventos: e)
    p.contenido = contenido
    try p.guardar(c.appendingPathComponent("proyecto.json"))
}

/// Suma a la carpeta un micrófono de 440 Hz que empieza `desde` s después de la pantalla y dura `largo` s.
private func agregarMicrofono(_ c: URL, desde: Double, largo: Double) throws {
    try escribirAudioPrueba(c.appendingPathComponent("microfono.mov"), frecuencia: 440, duracion: largo, inicio: 1000 + desde)
    var e = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
    e.microfonoInicio = 1000 + desde
    try e.guardar(c.appendingPathComponent("eventos.json"))
}

/// Cambia el proyecto guardado de la carpeta.
private func cambiarProyecto(_ c: URL, _ cambio: (inout Proyecto) -> Void) throws {
    let e = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
    var p = try Proyecto.cargar(c.appendingPathComponent("proyecto.json"), eventos: e)
    cambio(&p)
    try p.guardar(c.appendingPathComponent("proyecto.json"))
}

private func cercaTramos(_ a: [ClosedRange<Double>], _ b: [ClosedRange<Double>], linea: Int = #line) throws {
    let ok = a.count == b.count && zip(a, b).allSatisfy {
        abs($0.lowerBound - $1.lowerBound) < 1e-9 && abs($0.upperBound - $1.upperBound) < 1e-9
    }
    if !ok { throw Falla(description: "línea \(linea): esperaba \(b), obtuve \(a)") }
}

private func sinParciales(_ c: URL, linea: Int = #line) throws {
    let sobras = try FileManager.default.contentsOfDirectory(atPath: c.path).filter { $0.contains("parcial") }
    try esperar(sobras.isEmpty, "quedó un parcial: \(sobras)", linea: linea)
}

/// La primera pista de audio de un archivo, mono a 48 kHz, de 0 al final de la pista. Cada buffer se copia en el
/// índice de su PTS.
private func muestrasAudio(_ url: URL) throws -> [Float] {
    let asset = AVURLAsset(url: url)
    guard let pista = try esperarAsyncPrueba({ try await asset.loadTracks(withMediaType: .audio).first }) else {
        throw Falla(description: "sin pista de audio")
    }
    let rango = try esperarAsyncPrueba { try await pista.load(.timeRange) }
    var m = [Float](repeating: 0, count: Int((rango.duration.seconds * 48_000).rounded()))
    let lector = try AVAssetReader(asset: asset)
    let salida = AVAssetReaderTrackOutput(track: pista, outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
        AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false,
        AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1])
    lector.add(salida)
    guard lector.startReading() else { throw Falla(description: "no pude leer audio: \(lector.error?.localizedDescription ?? "")") }
    while let b = salida.copyNextSampleBuffer() {
        guard let datos = CMSampleBufferGetDataBuffer(b) else { continue }
        let largo = CMBlockBufferGetDataLength(datos)
        var v = [Float](repeating: 0, count: largo / 4)
        v.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(datos, atOffset: 0, dataLength: largo, destination: $0.baseAddress!) }
        let inicio = Int(((CMSampleBufferGetPresentationTimeStamp(b) - rango.start).seconds * 48_000).rounded())
        for (k, x) in v.enumerated() where inicio + k >= 0 && inicio + k < m.count { m[inicio + k] = x }
    }
    return m
}

/// Pantalla quieta en 8 s con el contenido [(0,1), (1,5) cortado, (5,8)] y un cuadro vigente dentro del corte: el segundo tramo (5 a 8) empieza en el magenta de 3,0 s,
/// en un rango aparte del primero, así que se llega con un `reset` que arranca en ese cuadro. La ráfaga de 1,5 a
/// 2,5 s cae en el corte y no se decodifica. Magenta y no rojo: el fondo del proyecto de prueba es rojo.
/// Con `hevc`, la pantalla es un HEVC con un solo cuadro clave (el magenta depende del cuadro de 0).
private func probarPantallaEspaciada(_ nombre: String, hevc: Bool, tolerancia: Double) throws {
    let magenta = RGBA(r: 1, g: 0, b: 1, a: 1)
    let rafaga = stride(from: 1.5, through: 2.5 + 1e-9, by: 1.0 / 30).map { (t: $0, color: verde) }
    let c = try prepararCarpeta(nombre, pantalla: [(0, azul), (0.5, verde)] + rafaga + [(3.0, magenta), (6.0, amarillo)],
                                duracion: 8)
    if hevc { try escribirPantallaEspaciadaHEVC(c.appendingPathComponent("pantalla.mov")) }
    try fijarContenido(c, [ped(0, 1), ped(1, 5, cortado: true), ped(5, 8)])
    let salida = c.appendingPathComponent("video.mp4")
    let r = try Exportador(carpeta: c).exportar(a: salida)
    try igual(r.cuadros, 120)
    let cs = try leerCuadros(salida)
    try cercaColor(colorEn(cs[29], x: 96, y: 54), verde, tolerancia)
    try cercaColor(colorEn(cs[30], x: 96, y: 54), magenta, tolerancia)
    try cercaColor(colorEn(cs[59], x: 96, y: 54), magenta, tolerancia)
    try cercaColor(colorEn(cs[60], x: 96, y: 54), amarillo, tolerancia)
    // Leído entero serían 36 cuadros; por tramos, 2 del primero y 3 del segundo (más el de cierre, si lo entrega).
    try esperar(r.cuadrosLeidos <= 8, "leyó \(r.cuadrosLeidos) cuadros")
}

func pruebasExportador() {
    prueba("tasa de bits") {
        try igual(Exportador.tasaDeBits(Salida()), 16_000_000)
        try igual(Exportador.tasaDeBits(Salida(fps: 30)), 8_000_000)
        try igual(Exportador.tasaDeBits(Salida(ancho: 3840, alto: 2160)), 64_000_000)
        try igual(Exportador.tasaDeBits(Salida(codec: .hevc)), 11_200_000)
    }

    prueba("ubicar audio: desfase positivo y negativo") {
        let a = ubicarAudio(inicio: 1000.5, pantallaInicio: 1000)
        try cerca(a.enVideo, 0.5, 1e-9); try cerca(a.recorte, 0, 1e-9)
        let b = ubicarAudio(inicio: 999.7, pantallaInicio: 1000)
        try cerca(b.enVideo, 0, 1e-9); try cerca(b.recorte, 0.3, 1e-9)
    }
    prueba("audio: micrófono que empieza 0,5 s tarde, con silencio al inicio") {
        let c = try prepararConAudio("mictarde", mic: (1000, 1000.5))
        let salida = c.appendingPathComponent("video.mp4")
        let r = try Exportador(carpeta: c).exportar(a: salida)
        try esperar(r.avisos.isEmpty, "\(r.avisos)")
        try cerca(duracionAudio(salida) ?? 0, 2.0, 0.1)
        let e1 = try energiaAudio(salida, desde: 0.05, hasta: 0.4)
        try esperar(e1 < 0.01, "energía \(e1)")
        let e2 = try energiaAudio(salida, desde: 0.7, hasta: 1.5)
        try esperar(e2 > 0.1, "energía \(e2)")
    }
    prueba("audio: el audio que empieza antes que la pantalla se recorta") {
        let c = try prepararConAudio("micantes", mic: (1000, 999.5))
        let salida = c.appendingPathComponent("video.mp4")
        _ = try Exportador(carpeta: c).exportar(a: salida)
        try cerca(duracionAudio(salida) ?? 0, 2.0, 0.1)
        let e_ = try energiaAudio(salida, desde: 0.1, hasta: 1.9)
        try esperar(e_ > 0.1, "energía \(e_)")
    }
    prueba("audio: micrófono y apps salen mezclados en una sola pista") {
        let solo = try prepararConAudio("mezcla-mic", mic: (1000, 1000))
        let soloApps = try prepararConAudio("mezcla-apps", apps: (1500, 1000))
        let ambos = try prepararConAudio("mezcla-ambos", mic: (1000, 1000), apps: (1500, 1000))
        var energias: [Double] = []
        for c in [solo, soloApps, ambos] {
            let s = c.appendingPathComponent("video.mp4")
            _ = try Exportador(carpeta: c).exportar(a: s)
            energias.append(try energiaAudio(s, desde: 0.3, hasta: 1.7))
        }
        try esperar(energias[2] > energias[0] * 1.2 && energias[2] > energias[1] * 1.2, "\(energias)")
        let asset = AVURLAsset(url: ambos.appendingPathComponent("video.mp4"))
        let n = try esperarAsyncPrueba { try await asset.loadTracks(withMediaType: .audio).count }
        try igual(n, 1)
    }
    prueba("audio: los segmentos del micrófono se mezclan en su lugar") {
        let c = try prepararCarpeta("segmentos", pantalla: [(0, azul)], duracion: 5)
        try escribirAudioPrueba(c.appendingPathComponent("microfono.mov"), frecuencia: 440, duracion: 2, inicio: 1000)
        try escribirAudioPrueba(c.appendingPathComponent("microfono-2.mov"), frecuencia: 880, duracion: 2, inicio: 1003)
        var e = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
        e.microfonoInicio = 1000
        e.microfonoSegmentos = [SegmentoAudio(archivo: "microfono-2.mov", inicio: 1003)]
        try e.guardar(c.appendingPathComponent("eventos.json"))
        let salida = c.appendingPathComponent("video.mp4")
        let r = try Exportador(carpeta: c).exportar(a: salida)
        try esperar(r.avisos.isEmpty, "\(r.avisos)")
        let antes = try energiaAudio(salida, desde: 0.5, hasta: 1.5)
        let hueco = try energiaAudio(salida, desde: 2.2, hasta: 2.8)
        let despues = try energiaAudio(salida, desde: 3.5, hasta: 4.5)
        try esperar(antes > 0.1, "energía antes \(antes)")
        try esperar(hueco < 0.01, "energía en el hueco \(hueco)")
        try esperar(despues > 0.1, "energía después \(despues)")
    }
    prueba("audio: solo segmentos, sin microfono.mov, se mezclan en su lugar y no avisan") {
        let c = try prepararCarpeta("solo-segmentos", pantalla: [(0, azul)], duracion: 5)
        try escribirAudioPrueba(c.appendingPathComponent("microfono-2.mov"), frecuencia: 880, duracion: 2, inicio: 1003)
        var e = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
        e.microfonoInicio = nil
        e.microfonoSegmentos = [SegmentoAudio(archivo: "microfono-2.mov", inicio: 1003)]
        try e.guardar(c.appendingPathComponent("eventos.json"))
        let salida = c.appendingPathComponent("video.mp4")
        let r = try Exportador(carpeta: c).exportar(a: salida)
        try esperar(r.avisos.isEmpty, "\(r.avisos)")
        let antes = try energiaAudio(salida, desde: 0.5, hasta: 2.5)
        let despues = try energiaAudio(salida, desde: 3.5, hasta: 4.5)
        try esperar(antes < 0.01, "energía antes \(antes)")
        try esperar(despues > 0.1, "energía después \(despues)")
    }
    prueba("audio: silenciar el micrófono deja la pista en silencio") {
        let c = try prepararConAudio("silencio", mic: (1000, 1000), silencioMic: true)
        let salida = c.appendingPathComponent("video.mp4")
        _ = try Exportador(carpeta: c).exportar(a: salida)
        let e_ = try energiaAudio(salida, desde: 0.1, hasta: 1.9)
        try esperar(e_ < 0.01, "energía \(e_)")
    }
    prueba("audio: sin archivos de audio no hay pista") {
        let c = try prepararConAudio("sinaudio")
        let salida = c.appendingPathComponent("video.mp4")
        let r = try Exportador(carpeta: c).exportar(a: salida)
        let da_ = try duracionAudio(salida)
        try esperar(da_ == nil)
        try esperar(r.avisos.isEmpty)
    }
    prueba("audio: un micrófono dañado o vacío se omite y el video sale igual") {
        for (nombre, datos) in [("dañado", Data("esto no es un mov".utf8)), ("vacío", Data())] {
            let c = try prepararConAudio("roto-\(nombre)", mic: (1000, 1000))
            try datos.write(to: c.appendingPathComponent("microfono.mov"))
            let salida = c.appendingPathComponent("video.mp4")
            let r = try Exportador(carpeta: c).exportar(a: salida)
            let da_ = try duracionAudio(salida)
        try esperar(da_ == nil)
            try cerca(duracionDe(salida), 2.0, 0.1)
            try esperar(r.avisos.count == 2, "\(r.avisos)")
            try igual(r.avisos[0], .falta(Falta(pieza: .microfono, motivo: .noSeIncluyo)))   // no se pudo leer
            if case .tecnico? = r.avisos.last {} else { throw Falla(description: "falta el aviso técnico: \(r.avisos)") }
        }
    }
    prueba("audio: archivo sin inicio registrado y inicio sin archivo avisan") {
        let c = try prepararConAudio("sininicio", mic: (1000, 1000), registrarInicios: false)
        var r = try Exportador(carpeta: c).exportar(a: c.appendingPathComponent("video.mp4"))
        try esperar(r.avisos.count == 2, "\(r.avisos)")
        try igual(r.avisos[0], .falta(Falta(pieza: .microfono, motivo: .noEstaEnLaGrabacion)))
        if case .tecnico(let t)? = r.avisos.last { try esperar(t.contains("no sé cuándo empezó"), t) } else { throw Falla(description: "\(r.avisos)") }
        let d = try prepararConAudio("sinarchivo")
        var e = try Eventos.cargar(d.appendingPathComponent("eventos.json"))
        e.appsInicio = 1000
        try e.guardar(d.appendingPathComponent("eventos.json"))
        r = try Exportador(carpeta: d).exportar(a: d.appendingPathComponent("video.mp4"))
        try esperar(r.avisos.count == 2, "\(r.avisos)")
        try igual(r.avisos[0], .falta(Falta(pieza: .audioApps, motivo: .noEstaEnLaGrabacion)))
    }
    prueba("pantalla quieta: se mantiene el último cuadro y no se acorta el video") {
        let c = try prepararCarpeta("quieta", pantalla: [(0, azul), (0.5, verde), (3.0, azul)], duracion: 3.5)
        let salida = c.appendingPathComponent("video.mp4")
        let r = try Exportador(carpeta: c).exportar(a: salida)
        try igual(r.cuadros, 105)
        try cerca(duracionDe(salida), 3.5, 0.05)
        let cs = try leerCuadros(salida)
        try igual(cs.count, 105)
        try cercaColor(colorEn(cs[0], x: 96, y: 54), azul, tol)
        try cercaColor(colorEn(cs[30], x: 96, y: 54), verde, tol)
        try cercaColor(colorEn(cs[95], x: 96, y: 54), azul, tol)
        try cercaColor(colorEn(cs[0], x: 2, y: 2), rojo, tol)
    }
    prueba("cámara que empieza tarde y termina antes") {
        let c = try prepararCarpeta("camara", pantalla: [(0, azul)], duracion: 3.5, camara: true)
        let salida = c.appendingPathComponent("video.mp4")
        _ = try Exportador(carpeta: c).exportar(a: salida)
        let p = try Proyecto.cargar(c.appendingPathComponent("proyecto.json"), eventos: try Eventos.cargar(c.appendingPathComponent("eventos.json")))
        let d = disposicionCamara(en: 0, bloques: p.camara, estilo: Estilo.porDefecto.camara, lienzo: CGSize(width: 192, height: 108))
        let cx = Int(d.rect.midX), cy = Int(d.rect.midY)
        let cs = try leerCuadros(salida)
        try igual(cs.count, 105)
        try cercaColor(colorEn(cs[15], x: cx, y: cy), rojo, tol)
        try cercaColor(colorEn(cs[60], x: cx, y: cy), amarillo, tol)
        try cercaColor(colorEn(cs[102], x: cx, y: cy), rojo, tol)
    }
    prueba("sin cámara y sin clics exporta igual") {
        let c = try prepararCarpeta("sincamara", pantalla: [(0, azul)], duracion: 1)
        let salida = c.appendingPathComponent("video.mp4")
        let r = try Exportador(carpeta: c).exportar(a: salida, ajustes: Salida(ancho: 128, alto: 72, fps: 30, codec: .hevc))
        try igual(r.cuadros, 30)
        try esperar(r.velocidad > 0)
        try igual(try leerCuadros(salida)[0].extent.width, 128)
    }
    prueba("reemplaza una exportación anterior") {
        let c = try prepararCarpeta("reemplazo", pantalla: [(0, azul)], duracion: 1)
        let salida = c.appendingPathComponent("video.mp4")
        let e = try Exportador(carpeta: c)
        _ = try e.exportar(a: salida)
        let r = try e.exportar(a: salida)
        try igual(r.cuadros, 30)
        try cerca(duracionDe(salida), 1, 0.05)
    }
    prueba("un error de lectura a mitad del video no se exporta como cola congelada") {
        let cuadros: [(t: Double, color: RGBA)] = stride(from: 0.0, to: 4.0, by: 1.0 / 30).map { (t: Double($0), color: ($0 < 2 ? azul : verde)) }
        let c = try prepararCarpeta("corrupto", pantalla: cuadros, duracion: 4)
        let url = c.appendingPathComponent("pantalla.mov")
        var datos = try Data(contentsOf: url)
        // Se destruye el interior de los datos de video (el contenedor y su índice quedan intactos).
        guard let marca = datos.range(of: Data("mdat".utf8)) else { throw Falla(description: "sin mdat") }
        let tamano = datos[(marca.lowerBound - 4)..<marca.lowerBound].reduce(0) { $0 << 8 | Int($1) }
        let desde = marca.upperBound + tamano * 4 / 10, hasta = marca.upperBound + tamano * 7 / 10
        for i in desde..<hasta { datos[i] = 0xFF }
        try datos.write(to: url)
        let salida = c.appendingPathComponent("video.mp4")
        var avance = 0.0
        do {
            _ = try Exportador(carpeta: c).exportar(a: salida) { avance = $0 }
            throw Falla(description: "debía fallar con el video dañado")
        } catch is Falla { throw Falla(description: "exportó un video dañado como si estuviera bien") }
        catch {}
        try esperar(avance > 0.1 && avance < 1, "el error debía ocurrir a mitad de la exportación (avance \(avance))")
        try esperar(!FileManager.default.fileExists(atPath: salida.path), "quedó un archivo parcial")
    }
    prueba("un video de pantalla más corto que la grabación se exporta hasta donde llega, con aviso") {
        let c = try prepararCarpeta("cortoPantalla", pantalla: [(0, azul)], duracion: 2)
        var e = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
        e.duracion = 3
        try e.guardar(c.appendingPathComponent("eventos.json"))
        let salida = c.appendingPathComponent("video.mp4")
        let r = try Exportador(carpeta: c).exportar(a: salida)
        try cerca(duracionDe(salida), 2, 0.1)
        try igual(r.cuadros, 60)
        try esperar(r.avisos.contains(.tecnico("El video de la pantalla termina antes que la grabación: se exportó hasta donde llega.")), "avisos: \(r.avisos)")
    }
    prueba("duracionExportable: recorta solo si el video es más corto que media vuelta de cuadro") {
        try igual(Exportador.duracionExportable(grabacion: 3, pantalla: 2, fps: 30), 2)
        try igual(Exportador.duracionExportable(grabacion: 3, pantalla: 2.98, fps: 30), 2.98)
        try igual(Exportador.duracionExportable(grabacion: 3, pantalla: 2.99, fps: 30), 3)
        try igual(Exportador.duracionExportable(grabacion: 3, pantalla: 5, fps: 30), 3)
    }
    prueba("no exporta encima de los archivos de la grabación") {
        let c = try prepararCarpeta("proteccion", pantalla: [(0, azul)], duracion: 1)
        let original = try Data(contentsOf: c.appendingPathComponent("pantalla.mov"))
        for nombre in ["pantalla.mov", "eventos.json", "proyecto.json"] {
            do {
                _ = try Exportador(carpeta: c).exportar(a: c.appendingPathComponent(nombre))
                throw Falla(description: "debía negarse a escribir \(nombre)")
            } catch is ErrorExportador { }
        }
        let despues = try Data(contentsOf: c.appendingPathComponent("pantalla.mov"))
        try esperar(despues == original, "pantalla.mov cambió")
        try esperar(!FileManager.default.fileExists(atPath: c.appendingPathComponent("camara.mov").path))
    }
    prueba("una exportación fallida deja intacta la salida anterior") {
        let cuadros: [(t: Double, color: RGBA)] = stride(from: 0.0, to: 4.0, by: 1.0 / 30).map { (t: Double($0), color: ($0 < 2 ? azul : verde)) }
        let c = try prepararCarpeta("conservar", pantalla: cuadros, duracion: 4)
        let salida = c.appendingPathComponent("video.mp4")
        let previo = Data("salida anterior".utf8)
        try previo.write(to: salida)
        let url = c.appendingPathComponent("pantalla.mov")
        var datos = try Data(contentsOf: url)
        guard let marca = datos.range(of: Data("mdat".utf8)) else { throw Falla(description: "sin mdat") }
        let tamano = datos[(marca.lowerBound - 4)..<marca.lowerBound].reduce(0) { $0 << 8 | Int($1) }
        for i in (marca.upperBound + tamano * 4 / 10)..<(marca.upperBound + tamano * 7 / 10) { datos[i] = 0xFF }
        try datos.write(to: url)
        do {
            _ = try Exportador(carpeta: c).exportar(a: salida)
            throw Falla(description: "debía fallar")
        } catch is Falla { throw Falla(description: "exportó un video dañado") } catch {}
        let actual = try Data(contentsOf: salida)
        try esperar(actual == previo, "la salida anterior no quedó intacta")
        let sobras = try FileManager.default.contentsOfDirectory(atPath: c.path).filter { $0.contains("parcial") }
        try esperar(sobras.isEmpty, "quedó un temporal: \(sobras)")
    }

    prueba("cancelar desde el progreso: lanza cancelada, sin destino ni parcial") {
        let c = try prepararCarpeta("cancelar", pantalla: [(0, azul)], duracion: 3)
        let salida = c.appendingPathComponent("video.mp4")
        let control = ControlExportacion()
        do {
            _ = try Exportador(carpeta: c).exportar(a: salida, control: control) { p in if p >= 0.3 { control.cancelar() } }
            throw Falla(description: "debía cancelarse")
        } catch ErrorExportador.cancelada {}
        try esperar(!FileManager.default.fileExists(atPath: salida.path), "quedó el destino")
        let sobras = try FileManager.default.contentsOfDirectory(atPath: c.path).filter { $0.contains("parcial") }
        try esperar(sobras.isEmpty, "quedó un parcial: \(sobras)")
        try igual(ErrorExportador.cancelada.description, "Exportación cancelada")
        try esperar(control.cancelada)
    }
    prueba("pausar y reanudar desde otra cola: termina igual y tarda lo de la pausa") {
        let c = try prepararCarpeta("pausa", pantalla: [(0, azul)], duracion: 3)
        let salida = c.appendingPathComponent("video.mp4")
        let control = ControlExportacion()
        var pausado = false
        let inicio = Date()
        let r = try Exportador(carpeta: c).exportar(a: salida, control: control) { p in
            if p >= 0.2 && !pausado {
                pausado = true
                control.pausar()
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { control.reanudar() }
            }
        }
        try esperar(Date().timeIntervalSince(inicio) >= 0.3, "no esperó la pausa")
        try esperar(!control.pausada && !control.cancelada)
        try igual(r.cuadros, 90)
        try cerca(duracionDe(salida), 3, 0.05)
    }
    prueba("cancelar mientras está en pausa también lanza cancelada") {
        let c = try prepararCarpeta("cancelar-pausa", pantalla: [(0, azul)], duracion: 3)
        let salida = c.appendingPathComponent("video.mp4")
        let control = ControlExportacion()
        var pausado = false
        do {
            _ = try Exportador(carpeta: c).exportar(a: salida, control: control) { p in
                if p >= 0.2 && !pausado {
                    pausado = true
                    control.pausar()
                    DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { control.cancelar() }
                }
            }
            throw Falla(description: "debía cancelarse")
        } catch ErrorExportador.cancelada {}
        try esperar(!FileManager.default.fileExists(atPath: salida.path), "quedó el destino")
        let sobras = try FileManager.default.contentsOfDirectory(atPath: c.path).filter { $0.contains("parcial") }
        try esperar(sobras.isEmpty, "quedó un parcial: \(sobras)")
    }

    // MARK: Cortes, velocidades y lectura por tramos

    prueba("exportar con cortes: solo lo que queda") {
        let c = try prepararCarpeta("cortes", pantalla: tresColores, duracion: 6)
        try fijarContenido(c, [ped(0, 2), ped(2, 4, cortado: true), ped(4, 6)])
        let salida = c.appendingPathComponent("video.mp4")
        let r = try Exportador(carpeta: c).exportar(a: salida)
        try igual(r.cuadros, 120)
        try cerca(duracionDe(salida), 4.0, 0.05)
        let cs = try leerCuadros(salida)
        try cercaColor(colorEn(cs[30], x: 96, y: 54), azul, tol)
        try cercaColor(colorEn(cs[90], x: 96, y: 54), amarillo, tol)
        for i in 55...65 { try esperar(!parecido(colorEn(cs[i], x: 96, y: 54), verde, tol), "el cuadro \(i) es verde") }
    }
    prueba("exportar con velocidad") {
        let c = try prepararCarpeta("velocidad", pantalla: tresColores, duracion: 6)
        try fijarContenido(c, [ped(0, 2), ped(2, 4, 2), ped(4, 6)])
        let salida = c.appendingPathComponent("video.mp4")
        let r = try Exportador(carpeta: c).exportar(a: salida)
        try igual(r.cuadros, 150)
        let cs = try leerCuadros(salida)
        try cercaColor(colorEn(cs[75], x: 96, y: 54), verde, tol)
        try cercaColor(colorEn(cs[100], x: 96, y: 54), amarillo, tol)
    }
    prueba("lectura por tramos: los cortes no se decodifican") {
        let c = try prepararCarpeta("tramos-cortes", pantalla: pantallaContinua(10) { _ in azul }, duracion: 10)
        let salida = c.appendingPathComponent("video.mp4")
        try fijarContenido(c, [ped(0, 2), ped(2, 8, cortado: true), ped(8, 10)])
        let conCortes = try Exportador(carpeta: c).exportar(a: salida)
        try esperar(conCortes.cuadrosLeidos <= 136, "con cortes leyó \(conCortes.cuadrosLeidos) cuadros")
        try fijarContenido(c, [])
        let sinCortes = try Exportador(carpeta: c).exportar(a: salida)
        try esperar(sinCortes.cuadrosLeidos >= 295, "sin cortes leyó \(sinCortes.cuadrosLeidos) cuadros")
    }
    prueba("lectura por tramos: el primer tramo no empieza en 0") {
        let c = try prepararCarpeta("primer-tramo", pantalla: tresColores, duracion: 6)
        try fijarContenido(c, [ped(0, 2, cortado: true), ped(2, 6)])
        let salida = c.appendingPathComponent("video.mp4")
        let r = try Exportador(carpeta: c).exportar(a: salida)
        try igual(r.cuadros, 120)
        let cs = try leerCuadros(salida)
        try cercaColor(colorEn(cs[0], x: 96, y: 54), verde, tol)
        try cercaColor(colorEn(cs[60], x: 96, y: 54), amarillo, tol)
        try esperar(r.cuadrosLeidos <= 126, "leyó \(r.cuadrosLeidos) cuadros")
    }
    prueba("lectura por tramos: pantalla quieta con cuadros espaciados") {
        try probarPantallaEspaciada("espaciada", hevc: false, tolerancia: tol)
    }
    prueba("lectura por tramos: HEVC espaciado con un solo cuadro clave") {
        try probarPantallaEspaciada("espaciada-hevc", hevc: true, tolerancia: 0.15)
    }
    prueba("tramos de lectura") {
        let m = MapaTiempo(contenido: [ped(0, 2), ped(2, 4, cortado: true), ped(4, 8, 2), ped(8, 10)], duracion: 10)
        try cercaTramos(tramosDeLectura(m, desfase: 0), [0...2.1, 4...10.1])
        try cercaTramos(tramosDeLectura(m, desfase: -1), [0...1.1, 3...9.1])
    }
    prueba("tramos con el cuadro vigente") {
        let tramos: [ClosedRange<Double>] = [0...2.1, 4...10.1]
        try cercaTramos(conCuadroVigente(tramos, vigente: { floor($0 / 3) * 3 }), [0...2.1, 3...10.1])
        try cercaTramos(conCuadroVigente(tramos, vigente: { _ in 1 }), [0...10.1])
        try cercaTramos(conCuadroVigente(tramos, vigente: { _ in nil }), tramos)
    }
    prueba("lectura por tramos: el cuadro vigente con cuadros B y lista de ediciones va en el tiempo de la pista") {
        // libx264 con cuadros B y la lista de ediciones de ffmpeg: el cursor (tiempo del medio) va 2 cuadros
        // adelante del lector (tiempo de la pista).
        let url = try carpetaNueva("vigente-b").appendingPathComponent("pantalla.mov")
        try correrFFmpeg(["-f", "lavfi", "-i", "testsrc=s=320x200:r=30", "-t", "3",
                          "-c:v", "libx264", "-bf", "2", "-pix_fmt", "yuv420p", url.path])
        let asset = AVURLAsset(url: url)
        guard let pista = try esperarAsyncPrueba({ try await asset.loadTracks(withMediaType: .video).first }) else {
            throw Falla(description: "sin pista de video")
        }
        let rango = try esperarAsyncPrueba { try await pista.load(.timeRange) }
        let pts = try ptsLeidos(url)
        try cerca(pts.first ?? -1, 0, 1e-6)
        if let cursor = pista.makeSampleCursorAtFirstSampleInDecodeOrder() {
            try cerca(cursor.presentationTimeStamp.seconds, 2.0 / 30, 1e-6)
        }
        var avisos: [Aviso] = []
        let origen = origenDeVideo(pista, de: asset, avisos: &avisos)
        guard let buscador = BuscadorVigente(pista: pista, origen: origen, fin: rango.end) else {
            throw Falla(description: "la pista no da cursores")
        }
        for t in [0, 0.02, 0.5, 1.0, 1.01, 2.5, 2.98] {
            let esperado = pts.last { $0 <= origen.seconds + t + 1e-9 }.map { $0 - origen.seconds }
            let obtenido = try buscador.vigente(t)
            let ok = (esperado == nil && obtenido == nil) || (esperado.map { e in obtenido.map { abs($0 - e) < 1e-6 } ?? false } ?? false)
            try esperar(ok, "vigente(\(t)): esperaba \(String(describing: esperado)), obtuve \(String(describing: obtenido))")
        }
        let enUno = try buscador.vigente(1.0)
        try cerca(enUno ?? -1, 1.0, 1e-6)
        try esperar(avisos.isEmpty, "\(avisos)")
    }
    prueba("exportar con sonido acelerado y en silencio") {
        let c = try prepararCarpeta("sonido", pantalla: [(0, azul)], duracion: 6)
        try agregarMicrofono(c, desde: 0, largo: 6)
        try fijarContenido(c, [ped(0, 2), ped(2, 4, 2, sonido: .acelerado), ped(4, 6, 8)])
        let salida = c.appendingPathComponent("video.mp4")
        let r = try Exportador(carpeta: c).exportar(a: salida)
        try esperar(r.avisos.isEmpty, "\(r.avisos)")
        try cerca(duracionDe(salida), 3.25, 0.05)
        let acelerado = try energiaAudio(salida, desde: 2.1, hasta: 2.9)
        try esperar(acelerado > 0.01, "energía acelerada \(acelerado)")
        let f = frecuencia(try muestrasAudio(salida), desde: 2.1, hasta: 2.9)
        try esperar(abs(f - 440) <= 25, "frecuencia \(f)")
        let silencio = try energiaAudio(salida, desde: 3.05, hasta: 3.2)
        try esperar(silencio < 1e-4, "energía a ×8 \(silencio)")
    }
    prueba("audio que no suena: todo en cortes o en pedazos sin sonido exporta sin pista de audio y sin aviso") {
        for (nombre, contenido) in [("audio-cortado", [ped(0, 1), ped(1, 3, cortado: true), ped(3, 4)]),
                                    ("audio-x8", [ped(0, 1), ped(1, 3, 8), ped(3, 4)])] {
            let c = try prepararCarpeta(nombre, pantalla: [(0, azul)], duracion: 4)
            try agregarMicrofono(c, desde: 1, largo: 2)
            try fijarContenido(c, contenido)
            let salida = c.appendingPathComponent("video.mp4")
            let r = try Exportador(carpeta: c).exportar(a: salida)
            let audio = try duracionAudio(salida)
            try esperar(audio == nil, "\(nombre): hay pista de audio")
            try esperar(r.avisos.isEmpty, "\(nombre): \(r.avisos)")
            try esperar(r.cuadros > 0)
        }
    }
    prueba("si falla la composición del audio, el video sale sin audio y avisa lo que no se incluyó") {
        // Solo una falla técnica avisa, y solo por lo que habría sonado: el micrófono que cae en un corte no.
        for (nombre, contenido, faltas) in [("audio-falla", [ped(0, 4)], [Pieza.microfono]),
                                            ("audio-falla-cortado", [ped(0, 1), ped(1, 3, cortado: true), ped(3, 4)], [])] {
            let c = try prepararCarpeta(nombre, pantalla: [(0, azul)], duracion: 4)
            try agregarMicrofono(c, desde: 1, largo: 2)
            try fijarContenido(c, contenido)
            let salida = c.appendingPathComponent("video.mp4")
            let exportador = try Exportador(carpeta: c)
            exportador.armarAudio = { _, _, _, _, _ in throw ErrorExportador.lectura("composición rota a propósito") }
            let r = try exportador.exportar(a: salida)
            try esperar(r.cuadros > 0)
            let audio = try duracionAudio(salida)
            try esperar(audio == nil, "\(nombre): hay pista de audio")
            let faltas = faltas.map { Aviso.falta(Falta(pieza: $0, motivo: .noSeIncluyo)) }
            try igual(r.avisos.filter { if case .falta = $0 { return true } else { return false } }, faltas)
            try esperar(r.avisos.contains { if case .tecnico(let t) = $0 { return t.contains("composición rota a propósito") }
                                            else { return false } }, "\(nombre): \(r.avisos)")
        }
    }
    prueba("exportar con tramos de volumen") {
        let c = try prepararCarpeta("tramos-volumen", pantalla: [(0, azul)], duracion: 4)
        try agregarMicrofono(c, desde: 0, largo: 4)
        try cambiarProyecto(c) { $0.audio.voz = [TramoAudio(inicio: 1.5, fin: 2.5, volumen: 0)] }
        let salida = c.appendingPathComponent("video.mp4")
        let r = try Exportador(carpeta: c).exportar(a: salida)
        try esperar(r.avisos.isEmpty, "\(r.avisos)")
        let callado = try energiaAudio(salida, desde: 1.7, hasta: 2.3)
        try esperar(callado < 1e-3, "energía en el tramo al 0 % \(callado)")
        let antes = try energiaAudio(salida, desde: 0.3, hasta: 1.2)
        try esperar(antes > 0.05, "energía antes del tramo \(antes)")
    }
    prueba("exportar con limpiar voz sin calcular") {
        let c = try carpetaConVoz("exp-voz-sin-calcular", duracion: 4, conLimpio: false)
        func hablaDeVozOriginal(_ avisos: [Aviso]) -> Bool {
            avisos.contains { if case .tecnico(let t) = $0 { return t.contains("voz original") }; return false }
        }
        let sinLimpiar = c.appendingPathComponent("video-sin.mp4")
        let r0 = try Exportador(carpeta: c).exportar(a: sinLimpiar)
        try esperar(!hablaDeVozOriginal(r0.avisos), "\(r0.avisos)")
        try cambiarProyecto(c) { $0.audio.limpiarVoz = true }
        let encendido = c.appendingPathComponent("video-con.mp4")
        let r1 = try Exportador(carpeta: c).exportar(a: encendido)
        try cerca(duracionDe(encendido), 4.0, 0.05)
        try esperar(hablaDeVozOriginal(r1.avisos), "\(r1.avisos)")
        try igual(r1.avisos.filter { if case .falta = $0 { return true }; return false }, [])
        let e0 = try energiaAudio(sinLimpiar, desde: 0.5, hasta: 1.5)
        let e1 = try energiaAudio(encendido, desde: 0.5, hasta: 1.5)
        try esperar(e0 > 0.01 && abs(e1 - e0) <= 0.05 * e0, "energía sin limpiar \(e0), encendido \(e1)")
    }
    prueba("exportar con Emparejar encendido y sin ganancias mide la voz para esa exportación") {
        // Dos segmentos del micrófono a 20 dB de distancia; el proyecto pide Emparejar pero no trae ganancias (el editor
        // se cerró antes de medir, o se exporta desde Grabaciones o con --exportar).
        let c = try prepararCarpeta("exp-emparejar-sin-medir", pantalla: [(0, azul)], duracion: 8)
        try escribirAudioPrueba(c.appendingPathComponent("microfono.mov"), frecuencia: 440, duracion: 4, inicio: 1000,
                                amplitud: 0.03, canales: 1)
        try escribirAudioPrueba(c.appendingPathComponent("microfono-2.mov"), frecuencia: 440, duracion: 4, inicio: 1004,
                                amplitud: 0.3, canales: 1)
        var e = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
        e.microfonoInicio = 1000
        e.microfonoSegmentos = [SegmentoAudio(archivo: "microfono-2.mov", inicio: 1004)]
        try e.guardar(c.appendingPathComponent("eventos.json"))
        try cambiarProyecto(c) { $0.audio.emparejarVolumen = true }
        func dB(_ url: URL, _ a: Double, _ b: Double) throws -> Double { 20 * log10(try energiaAudio(url, desde: a, hasta: b)) }
        let medido = c.appendingPathComponent("video-medido.mp4")
        let r = try Exportador(carpeta: c).exportar(a: medido)
        try esperar(r.avisos.isEmpty, "\(r.avisos)")
        let bajo = try dB(medido, 1, 3), alto = try dB(medido, 5, 7)
        try esperar(abs(bajo - alto) < 1.5, "emparejado: \(bajo) y \(alto) dB")
        // Las ganancias medidas no se guardan en el proyecto.
        let guardado = try Proyecto.cargar(c.appendingPathComponent("proyecto.json"), eventos: e)
        try esperar(guardado.audio.emparejarVolumen && guardado.audio.gananciasVoz.isEmpty, "\(guardado.audio)")
        // Si la medición falla, sale sin emparejar y lo avisa.
        let fallido = c.appendingPathComponent("video-fallido.mp4")
        let exportador = try Exportador(carpeta: c)
        exportador.medirVozParaEmparejar = { _, _, _ in throw ErrorEmparejar.falla("medición rota a propósito") }
        let r2 = try exportador.exportar(a: fallido)
        try esperar(r2.avisos.contains { if case .tecnico(let t) = $0 {
            return t.hasPrefix("Se exportó sin emparejar el volumen") && t.contains("medición rota a propósito")
        }; return false }, "\(r2.avisos)")
        let bajo2 = try dB(fallido, 1, 3), alto2 = try dB(fallido, 5, 7)
        try esperar(abs(bajo2 - alto2) > 15, "sin emparejar: \(bajo2) y \(alto2) dB")
    }
    prueba("exportar: la suma de voz y apps no satura") {
        let c = try prepararCarpeta("suma-no-satura", pantalla: [(0, azul)], duracion: 4)
        try escribirAudioPrueba(c.appendingPathComponent("microfono.mov"), frecuencia: 440, duracion: 4, inicio: 1000,
                                amplitud: 0.6, canales: 1)
        try escribirAudioPrueba(c.appendingPathComponent("audio-apps.mov"), frecuencia: 660, duracion: 4, inicio: 1000,
                                amplitud: 0.6, canales: 1)
        var e = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
        e.microfonoInicio = 1000
        e.appsInicio = 1000
        try e.guardar(c.appendingPathComponent("eventos.json"))
        try cambiarProyecto(c) { $0.audio.voz = [TramoAudio(inicio: 0, fin: 4, volumen: 2)] }
        let salida = c.appendingPathComponent("video.mp4")
        let r = try Exportador(carpeta: c).exportar(a: salida)
        try esperar(r.avisos.isEmpty, "\(r.avisos)")
        // Todo por canal: leído en mono, AVFoundation baja el estéreo a 0,707·(L + R) y con L = R mide √2 de más (pico
        // 1,27 y RMS 0,68 para este mismo archivo). Sin el limitador final, el pico por canal llega a 1,43.
        let maximo = try picoAudio(salida, desde: 0.5, hasta: 3.5)
        try esperar(maximo <= 0.95, "máximo \(maximo)")
        // RMS esperado por canal: 0,48 (la voz a 1,2 limitada a 0,891 más las apps a 0,6 dan picos de unos 1,42; el
        // limitador final deja g cerca de 0,63 y 0,76 · 0,63 ≈ 0,48; simulado muestra a muestra, 0,4815). El umbral
        // deja margen bajo ese valor y cae si el limitador apaga de más.
        let rms = try energiaAudio(salida, desde: 0.5, hasta: 3.5, porCanal: true)
        try esperar(rms > 0.4, "RMS \(rms)")
    }
    prueba("un proyecto v1 exporta igual que antes") {
        let c = try prepararCarpeta("v1", pantalla: [(0, azul), (0.5, verde), (3.0, azul)], duracion: 3.5, camara: true)
        var estilo = Estilo.porDefecto
        estilo.fondo = .color(rojo)
        let v1 = ProyectoV1(estilo: estilo, zooms: [BloqueZoom(inicio: 0.5, fin: 2.5, nivel: 2, modo: .sigueMouse)],
                            camara: [BloqueCamara(inicio: 0, fin: 3.5, posicion: .esquina(.inferiorDerecha))],
                            salida: Salida(ancho: 192, alto: 108, fps: 30, codec: .h264), audio: nil)
        // Como lo escribe la app de hoy: sin origen ni transición en los bloques y sin audio.
        guard var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(v1)) as? [String: Any] else {
            throw Falla(description: "el proyecto no es un objeto JSON")
        }
        json.removeValue(forKey: "audio")
        for clave in ["zooms", "camara"] {
            json[clave] = (json[clave] as? [[String: Any]] ?? []).map { bloque -> [String: Any] in
                var b = bloque
                b.removeValue(forKey: "origen"); b.removeValue(forKey: "transicion")
                return b
            }
        }
        let datos = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys])
        try datos.write(to: c.appendingPathComponent("proyecto.json"))
        let texto = String(decoding: datos, as: UTF8.self)
        try esperar(!texto.contains("transicion") && !texto.contains("origen") && !texto.contains("\"audio\""), texto)
        let salida = c.appendingPathComponent("video.mp4")
        let r = try Exportador(carpeta: c).exportar(a: salida)
        try igual(r.cuadros, 105)
        try cerca(duracionDe(salida), 3.5, 0.05)
    }
    prueba("todo cortado no exporta") {
        let c = try prepararCarpeta("todo-cortado", pantalla: [(0, azul)], duracion: 2)
        try fijarContenido(c, [ped(0, 2, cortado: true)])
        let salida = c.appendingPathComponent("video.mp4")
        do {
            _ = try Exportador(carpeta: c).exportar(a: salida)
            throw Falla(description: "debía negarse a exportar")
        } catch ErrorExportador.sinContenido {}
        try esperar(!FileManager.default.fileExists(atPath: salida.path), "quedó el destino")
        try sinParciales(c)
        try igual(ErrorExportador.sinContenido.description, "No queda nada que exportar: todo el contenido está cortado.")
    }
    prueba("reemplaza previo: manda el video anterior a la papelera y respeta el de otro proyecto") {
        let c = try prepararCarpeta("reemplaza-1", pantalla: [(0, azul)], duracion: 1)
        let d = try carpetaNueva("reemplaza-1-d")
        let ajeno = d.appendingPathComponent("Clase 2.mp4")
        try Data(count: 10).write(to: ajeno)
        let e = try Exportador(carpeta: c)
        _ = try e.exportar(a: d.appendingPathComponent("Clase 1.mp4"))
        var enviados: [URL] = []
        e.papelera = { enviados.append($0); try FileManager.default.removeItem(at: $0) }
        let previo = d.appendingPathComponent("Clase 1.mp4")
        let r = try e.exportar(como: VideoDelProyecto(nombre: "Clase 2", carpeta: d, previo: { previo }))
        try igual(enviados.map(\.lastPathComponent), ["Clase 1.mp4"])
        try igual(r.destino.lastPathComponent, "Clase 2 2.mp4")
        try cerca(duracionDe(d.appendingPathComponent("Clase 2 2.mp4")), 1, 0.05)
        try igual(try Data(contentsOf: ajeno).count, 10)
        try esperar(!r.previoSinBorrar, "no debía avisar")
        try sinParciales(d)
    }
    prueba("reemplaza previo en la misma ruta: el anterior va a la papelera y queda el nuevo") {
        let c = try prepararCarpeta("reemplaza-2", pantalla: [(0, azul)], duracion: 1)
        let d = try carpetaNueva("reemplaza-2-d")
        let destino = d.appendingPathComponent("Clase 1.mp4")
        let e = try Exportador(carpeta: c)
        _ = try e.exportar(a: destino)
        var enviados: [URL] = []
        e.papelera = { enviados.append($0); try FileManager.default.removeItem(at: $0) }
        let r = try e.exportar(como: VideoDelProyecto(nombre: "Clase 1", carpeta: d, previo: { destino }))
        try igual(enviados, [destino])
        try igual(r.destino, destino)
        try esperar(FileManager.default.fileExists(atPath: destino.path), "falta el video nuevo")
        try cerca(duracionDe(destino), 1, 0.05)
        try sinParciales(d)
    }
    prueba("si la papelera falla el video nuevo igual queda y se avisa") {
        let c = try prepararCarpeta("reemplaza-3", pantalla: [(0, azul)], duracion: 1)
        let d = try carpetaNueva("reemplaza-3-d")
        let previo = d.appendingPathComponent("Clase 1.mp4")
        let e = try Exportador(carpeta: c)
        _ = try e.exportar(a: previo)
        let antes = try Data(contentsOf: previo)
        e.papelera = { _ in throw CocoaError(.fileWriteNoPermission) }
        let r = try e.exportar(como: VideoDelProyecto(nombre: "Clase 2", carpeta: d, previo: { previo }))
        try esperar(r.previoSinBorrar, "debía avisar que el anterior quedó")
        try igual(r.destino.lastPathComponent, "Clase 2.mp4")
        try esperar(FileManager.default.fileExists(atPath: r.destino.path), "falta el video nuevo")
        try igual(try Data(contentsOf: previo), antes)
        try sinParciales(d)
    }
    prueba("misma ruta y la papelera falla: el nuevo toma un nombre libre y el anterior queda intacto") {
        let c = try prepararCarpeta("reemplaza-3b", pantalla: [(0, azul)], duracion: 1)
        let d = try carpetaNueva("reemplaza-3b-d")
        let previo = d.appendingPathComponent("Clase 1.mp4")
        let e = try Exportador(carpeta: c)
        _ = try e.exportar(a: previo)
        let antes = try Data(contentsOf: previo)
        e.papelera = { _ in throw CocoaError(.fileWriteNoPermission) }
        let r = try e.exportar(como: VideoDelProyecto(nombre: "Clase 1", carpeta: d, previo: { previo }))
        try esperar(r.previoSinBorrar, "debía avisar que el anterior quedó")
        try igual(r.destino.lastPathComponent, "Clase 1 2.mp4")
        try cerca(duracionDe(r.destino), 1, 0.05)
        try igual(try Data(contentsOf: previo), antes)
        try sinParciales(d)
    }
    prueba("un previo que ya no existe no llama a la papelera") {
        let c = try prepararCarpeta("reemplaza-4", pantalla: [(0, azul)], duracion: 1)
        let d = try carpetaNueva("reemplaza-4-d")
        let e = try Exportador(carpeta: c)
        var enviados: [URL] = []
        e.papelera = { enviados.append($0) }
        let fantasma = d.appendingPathComponent("Fantasma.mp4")
        let r = try e.exportar(como: VideoDelProyecto(nombre: "Clase 1", carpeta: d, previo: { fantasma }))
        try igual(enviados, [])
        try esperar(!r.previoSinBorrar)
        try igual(r.destino.lastPathComponent, "Clase 1.mp4")
    }
    prueba("un archivo que aparece en el destino mientras se exporta no se pisa") {
        let c = try prepararCarpeta("reemplaza-5", pantalla: [(0, azul)], duracion: 1)
        let d = try carpetaNueva("reemplaza-5-d")
        let ajeno = d.appendingPathComponent("Clase 1.mp4")
        let e = try Exportador(carpeta: c)
        var enviados: [URL] = []
        e.papelera = { enviados.append($0) }
        var escrito = false
        let r = try e.exportar(como: VideoDelProyecto(nombre: "Clase 1", carpeta: d, previo: { nil })) { _ in
            if !escrito { escrito = true; try? Data(count: 7).write(to: ajeno) }
        }
        try igual(try Data(contentsOf: ajeno).count, 7)
        try igual(r.destino.lastPathComponent, "Clase 1 2.mp4")
        try cerca(duracionDe(r.destino), 1, 0.05)
        try igual(enviados, [])
        try sinParciales(d)
    }
    prueba("si otro archivo toma la ruta del previo mientras se exporta, no va a la papelera ni se pisa") {
        let c = try prepararCarpeta("reemplaza-6", pantalla: [(0, azul)], duracion: 1)
        let d = try carpetaNueva("reemplaza-6-d")
        let previo = d.appendingPathComponent("Clase 1.mp4")
        let e0 = try Exportador(carpeta: c)
        _ = try e0.exportar(a: previo)
        try Exportados.recordar(previo, en: c)
        let e = try Exportador(carpeta: c)
        try esperar(Exportados.previo(de: e.proyecto, paquete: c) == previo, "el previo propio no se reconoce")
        var enviados: [URL] = []
        e.papelera = { enviados.append($0) }
        var cambiado = false
        let video = VideoDelProyecto(paquete: UbicacionPaquete(fija: c), proyecto: e.proyecto, carpeta: d)
        let r = try e.exportar(como: video) { _ in
            if !cambiado { cambiado = true; try? Data(count: 7).write(to: previo) }
        }
        try igual(enviados, [])
        try igual(try Data(contentsOf: previo).count, 7)
        try esperar(r.destino != previo, "el nuevo no debía quedar en la ruta del ajeno")
        try cerca(duracionDe(r.destino), 1, 0.05)
        try esperar(!r.previoSinBorrar, "no había previo propio que borrar")
        try sinParciales(d)
    }
    prueba("una salida elegida a mano devuelve esa ruta como destino") {
        let c = try prepararCarpeta("reemplaza-7", pantalla: [(0, azul)], duracion: 1)
        let salida = c.appendingPathComponent("video.mp4")
        let r = try Exportador(carpeta: c).exportar(a: salida)
        try igual(r.destino, salida)
    }
    prueba("se exporta el proyecto recibido") {
        let c = try prepararCarpeta("recibido", pantalla: tresColores, duracion: 6)
        let e = try Eventos.cargar(c.appendingPathComponent("eventos.json"))
        var p = try Proyecto.cargar(c.appendingPathComponent("proyecto.json"), eventos: e)
        try igual(p.contenido, [ped(0, 6)])
        p.contenido = [ped(0, 2), ped(2, 4, cortado: true), ped(4, 6)]
        let r = try Exportador(carpeta: c, proyecto: p).exportar(a: c.appendingPathComponent("video.mp4"))
        try igual(r.cuadros, 120)
        let guardado = try Proyecto.cargar(c.appendingPathComponent("proyecto.json"), eventos: e)
        try igual(guardado.contenido, [ped(0, 6)])
    }
}
