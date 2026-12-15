import Foundation
import CryptoKit
import MotorMusica

// Pruebas del motor de música real. El audio que renderizan suma 34 s: las huellas de los seis estilos (6 × 3 s),
// el comienzo estable (dos cortes de 3 s) y los cuadros exactos (10 s), más un cuarto de segundo de la cancelación.
// La decisión 4 del plan 6 fijaba 29 s para todo `probar.sh`; los cuatro estilos de la 1.3 suman 3 s cada uno y lo
// dejan en 34 s. Las referencias de forma solo arman el plan, sin audio. Las demás pruebas usan un generador de tono.

private let carpetaMuestrasMusica: URL = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Recursos").appendingPathComponent("Musica")

private let archivoHuellasMusica: URL = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().appendingPathComponent("Datos").appendingPathComponent("huellas-musica.json")

/// Los 3 s que se miran en las huellas.
private let cuadrosHuella = 144_000

private struct CorteMusica: Error {}

/// Los primeros `cuadros` cuadros del pedido, intercalados (izquierdo, derecho, izquierdo…).
/// El render se corta lanzando un error desde `entregar` al pasar el límite.
private func primerosCuadros(_ pedido: PedidoMusica, _ cuadros: Int) throws -> [Float] {
    var salida: [Float] = []
    salida.reserveCapacity(cuadros * 2)
    do {
        _ = try GeneradorMusica.generar(pedido, muestras: carpetaMuestrasMusica, entregar: { l, r, n in
            let falta = cuadros - salida.count / 2
            for i in 0..<min(n, falta) { salida.append(l[i]); salida.append(r[i]) }
            if salida.count / 2 >= cuadros { throw CorteMusica() }
        }, cancelado: { false })
    } catch is CorteMusica {}
    return salida
}

/// SHA-256 (16 primeros caracteres) de las muestras como float32 little endian.
private func shaMusica(_ muestras: [Float]) -> String {
    var bytes = Data(capacity: muestras.count * 4)
    for m in muestras {
        var v = m.bitPattern.littleEndian
        withUnsafeBytes(of: &v) { bytes.append(contentsOf: $0) }
    }
    return SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined().prefix(16).description
}

/// RMS de los dos canales juntos cada 100 ms, en dB con dos decimales.
private func resumenMusica(_ muestras: [Float]) -> [Double] {
    let paso = 4800
    var salida: [Double] = []
    var inicio = 0
    while inicio + paso <= muestras.count / 2 {
        var suma = 0.0
        for i in inicio..<(inicio + paso) {
            let l = Double(muestras[2 * i]), r = Double(muestras[2 * i + 1])
            suma += l * l + r * r
        }
        let db = 10 * log10(max(suma / Double(2 * paso), 1e-20))
        salida.append((db * 100).rounded() / 100)
        inicio += paso
    }
    return salida
}

private struct HuellaMusica: Decodable { let sha: String; let resumen: [Double] }

private func huellaGuardada(_ clave: String, _ muestras: [Float]) throws -> HuellaMusica {
    let datos = try Data(contentsOf: archivoHuellasMusica)
    let todas = try JSONDecoder().decode([String: HuellaMusica].self, from: datos)
    guard let h = todas[clave] else {
        let resumen = resumenMusica(muestras).map { String(format: "%.2f", $0) }.joined(separator: ", ")
        throw Falla(description: "falta la huella \(clave); agrega a Pruebas/Datos/huellas-musica.json:\n\"\(clave)\": {\"sha\": \"\(shaMusica(muestras))\", \"resumen\": [\(resumen)]}")
    }
    return h
}

/// Compara el resumen (0,1 dB) y avisa si solo cambió la huella exacta.
private func compararHuella(_ clave: String, _ muestras: [Float]) throws {
    let h = try huellaGuardada(clave, muestras)
    let resumen = resumenMusica(muestras)
    try igual(resumen.count, h.resumen.count)
    for (i, v) in resumen.enumerated() {
        // Decisión del controlador sobre la decisión 5: bajo -80 dB en ambos lados (casi silencio)
        // el RMS es inestable, así que ahí la tolerancia es de 1 dB; en el resto, 0,1 dB.
        let casiSilencio = v < -80 && h.resumen[i] < -80
        try esperar(abs(v - h.resumen[i]) <= (casiSilencio ? 1.0 : 0.1), "\(clave): el resumen se movió en el tramo \(i): \(v) dB contra \(h.resumen[i]) dB")
    }
    let sha = shaMusica(muestras)
    if sha != h.sha {
        print("        Aviso: la huella exacta de \(clave.split(separator: "-").first ?? "") cambió y el resumen no")
    }
}

/// Lo que cumple cada estilo nuevo de la 1.3 (lo usan las pruebas de referencia de cafe y de los que siguen):
/// con la semilla de referencia y 600 s, el tempo, el swing y la tonalidad de la cabecera del plan, y al menos
/// tres tipos de sección además de la primera; con 3 h y la semilla más grande, la cadencia llega tarde.
private func revisarEstiloNuevo(_ id: String, semilla: UInt64, tempo: ClosedRange<Double>, swing: String,
                                tonalidad: String) throws {
    let texto = try GeneradorMusica.textoPlan(PedidoMusica(estilo: id, semilla: semilla, cuadros: 28_800_000),
                                              muestras: carpetaMuestrasMusica)
    let lineas = texto.split(separator: "\n").map(String.init)
    guard let lineaTempo = lineas.first(where: { $0.hasPrefix("# Tempo ") }) else {
        throw Falla(description: "\(id): el plan no trae la línea de tempo")
    }
    let numero = lineaTempo.dropFirst("# Tempo ".count).prefix { $0.isNumber || $0 == "." }
    guard let bpm = Double(numero) else { throw Falla(description: "\(id): no se lee el tempo de \"\(lineaTempo)\"") }
    try esperar(tempo.contains(bpm), "\(id): el tempo \(bpm) BPM está fuera de \(tempo)")
    try esperar(lineaTempo.contains("swing \(swing)"), "\(id): falta swing \(swing) en \"\(lineaTempo)\"")
    try esperar(lineas.contains("# Tonalidad: \(tonalidad)"), "\(id): falta la tonalidad \(tonalidad)")
    guard let lineaForma = lineas.first(where: { $0.hasPrefix("# Forma: ") }) else {
        throw Falla(description: "\(id): el plan no trae la forma")
    }
    let nombres = lineaForma.dropFirst("# Forma: ".count).split(separator: " ").map { palabra in
        String(palabra.prefix { $0 != "(" }).replacingOccurrences(of: "'", with: "")
    }
    let otros = Set(nombres.dropFirst().filter { $0 != nombres.first })
    try esperar(otros.count >= 3, "\(id): la forma solo tiene \(otros.count) tipos de sección además de la primera: \(lineaForma)")
    let cadencia = try GeneradorMusica.inicioCadencia(PedidoMusica(estilo: id, semilla: 4_294_967_295,
                                                                   cuadros: 518_400_000))
    try esperar(cadencia > 10_700, "\(id): con 3 h la cadencia empieza en \(cadencia) s, antes de 10 700 s")
}

func pruebasMotorMusica() {
    prueba("motor: catálogo") {
        let e = CatalogoMusica.estilos
        try igual(e.map(\.id), ["lofi", "ambient", "cafe", "synthwave", "steampunk", "epico"])
        try igual(e.map(\.nombre), ["Lo-fi tranquilo", "Ambient luminoso", "Jazz de café", "Synthwave retro", "Steampunk techno",
                                      "Épico electrónico"])
        try igual(e.map(\.descripcion), ["Piano eléctrico, bajo y batería suave.",
                                          "Cuerdas y piano sobre un fondo sostenido, sin batería.",
                                          "Cuarteto de bossa nova suave: escobillas, bajo, piano eléctrico y vibráfono.",
                                          "Pad de sierras, arpegio con eco y caja de ritmos, todo sintetizado.",
                                          "Tictac de relojería, vapor, bombo, bajo de pistón y caja de música.",
                                          "Arpegios, bajo pulsante y bombo firme, con aire de himno."])
        try igual(e.map(\.version), [1, 1, 1, 1, 1, 1])
        try igual(e.map(\.duracionMinima), [10, 10, 10, 10, 10, 10])
        for estilo in e {
            for instrumento in estilo.instrumentos {
                var esCarpeta: ObjCBool = false
                let existe = FileManager.default.fileExists(
                    atPath: carpetaMuestrasMusica.appendingPathComponent(instrumento).path, isDirectory: &esCarpeta)
                try esperar(existe && esCarpeta.boolValue, "falta la carpeta \(instrumento) de \(estilo.id)")
            }
        }
    }

    prueba("motor: errores") {
        var bloques = 0
        let entregar: (UnsafePointer<Float>, UnsafePointer<Float>, Int) throws -> Void = { _, _, _ in bloques += 1 }
        func lanza(_ pedido: PedidoMusica, muestras: URL = carpetaMuestrasMusica, esperado: ErrorMusica,
                   linea: Int = #line) throws {
            do {
                _ = try GeneradorMusica.generar(pedido, muestras: muestras, entregar: entregar, cancelado: { false })
                throw Falla(description: "línea \(linea): no lanzó \(esperado)")
            } catch let e as ErrorMusica {
                if e != esperado { throw Falla(description: "línea \(linea): esperaba \(esperado), obtuve \(e)") }
            }
        }
        try lanza(PedidoMusica(estilo: "jazz", semilla: 1, cuadros: 480_000), esperado: .estiloDesconocido("jazz"))
        let inexistente = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("sin-muestras-\(UUID().uuidString)")
        do {
            _ = try GeneradorMusica.generar(PedidoMusica(estilo: "lofi", semilla: 1, cuadros: 480_000),
                                            muestras: inexistente, entregar: entregar, cancelado: { false })
            throw Falla(description: "con muestras inexistentes no lanzó")
        } catch ErrorMusica.muestras {}
        do {
            _ = try GeneradorMusica.generar(PedidoMusica(estilo: "lofi", semilla: 1, cuadros: 0),
                                            muestras: carpetaMuestrasMusica, entregar: entregar, cancelado: { false })
            throw Falla(description: "con 0 cuadros no lanzó")
        } catch ErrorMusica.largoInvalido {}
        do {
            _ = try GeneradorMusica.inicioCadencia(PedidoMusica(estilo: "jazz", semilla: 1, cuadros: 480_000))
            throw Falla(description: "inicioCadencia con jazz no lanzó")
        } catch let e as ErrorMusica { try igual(e, .estiloDesconocido("jazz")) }
        try igual(bloques, 0)
    }

    prueba("motor: huella de lofi") {
        let m = try primerosCuadros(PedidoMusica(estilo: "lofi", semilla: 1, cuadros: 960_000), cuadrosHuella)
        try igual(m.count, cuadrosHuella * 2)
        try compararHuella("lofi-v1", m)
    }

    prueba("motor: huella de ambient") {
        let m = try primerosCuadros(PedidoMusica(estilo: "ambient", semilla: 1, cuadros: 960_000), cuadrosHuella)
        try igual(m.count, cuadrosHuella * 2)
        try compararHuella("ambient-v1", m)
    }

    prueba("motor: huella de cafe") {
        let m = try primerosCuadros(PedidoMusica(estilo: "cafe", semilla: 1, cuadros: 960_000), cuadrosHuella)
        try igual(m.count, cuadrosHuella * 2)
        try compararHuella("cafe-v1", m)
    }

    prueba("motor: cafe, referencia, forma y 3 h") {
        try revisarEstiloNuevo("cafe", semilla: 1, tempo: 132...132, swing: "0.50", tonalidad: "Fa mayor")
    }

    prueba("motor: huella de synthwave") {
        let m = try primerosCuadros(PedidoMusica(estilo: "synthwave", semilla: 2, cuadros: 960_000), cuadrosHuella)
        try igual(m.count, cuadrosHuella * 2)
        try compararHuella("synthwave-v1", m)
    }

    prueba("motor: synthwave, referencia, forma y 3 h") {
        try revisarEstiloNuevo("synthwave", semilla: 2, tempo: 104...104, swing: "0.50", tonalidad: "La menor")
    }

    prueba("motor: huella de steampunk") {
        let m = try primerosCuadros(PedidoMusica(estilo: "steampunk", semilla: 2, cuadros: 960_000), cuadrosHuella)
        try igual(m.count, cuadrosHuella * 2)
        try compararHuella("steampunk-v1", m)
    }

    prueba("motor: steampunk, referencia, forma y 3 h") {
        try revisarEstiloNuevo("steampunk", semilla: 2, tempo: 118...118, swing: "0.58", tonalidad: "Re menor")
    }

    prueba("motor: huella de epico") {
        let m = try primerosCuadros(PedidoMusica(estilo: "epico", semilla: 1, cuadros: 960_000), cuadrosHuella)
        try igual(m.count, cuadrosHuella * 2)
        try compararHuella("epico-v1", m)
    }

    prueba("motor: epico, referencia, forma y 3 h") {
        try revisarEstiloNuevo("epico", semilla: 1, tempo: 102...106, swing: "0.50", tonalidad: "Re menor")
    }

    prueba("motor: una huella que falta se imprime lista para pegar en el JSON") {
        let m = [Float](repeating: 0, count: cuadrosHuella * 2)
        do {
            try compararHuella("nuevo-v1", m)
            throw Falla(description: "debía fallar por la huella que falta")
        } catch let f as Falla {
            let lineas = f.description.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            try igual(lineas.count, 2)
            try igual(lineas[0], "falta la huella nuevo-v1; agrega a Pruebas/Datos/huellas-musica.json:")
            let esperada = "\"nuevo-v1\": {\"sha\": \"\(shaMusica(m))\", \"resumen\": [\(resumenMusica(m).map { String(format: "%.2f", $0) }.joined(separator: ", "))]}"
            try igual(lineas[1], esperada)
            try igual(shaMusica(m).count, 16)
            try igual(resumenMusica(m).count, 30)
        }
    }

    prueba("motor: comienzo estable") {
        let corto = PedidoMusica(estilo: "lofi", semilla: 1, cuadros: 960_000)
        let largo = PedidoMusica(estilo: "lofi", semilla: 1, cuadros: 1_440_000)
        let a = try primerosCuadros(corto, cuadrosHuella)
        let b = try primerosCuadros(largo, cuadrosHuella)
        try igual(a.count, cuadrosHuella * 2)
        try igual(b.count, cuadrosHuella * 2)
        try esperar(a == b, "los primeros 3 s de 30 s difieren de los de 20 s")
        let cadencia = try GeneradorMusica.inicioCadencia(corto)
        try esperar(cadencia > 3.05, "la cadencia de 20 s empieza en \(cadencia) s, antes de 3,05 s")
    }

    prueba("motor: cuadros exactos, cierre y cadencia") {
        let pedido = PedidoMusica(estilo: "lofi", semilla: 2, cuadros: 480_000)
        var tamanos: [Int] = []
        var izq: [Float] = [], der: [Float] = []
        izq.reserveCapacity(480_000); der.reserveCapacity(480_000)
        let informe = try GeneradorMusica.generar(pedido, muestras: carpetaMuestrasMusica, entregar: { l, r, n in
            tamanos.append(n)
            izq.append(contentsOf: UnsafeBufferPointer(start: l, count: n))
            der.append(contentsOf: UnsafeBufferPointer(start: r, count: n))
        }, cancelado: { false })
        try igual(izq.count, 480_000)
        try igual(der.count, 480_000)
        try igual(tamanos.count, 118)
        try esperar(tamanos.dropLast().allSatisfy { $0 == 4096 }, "algún bloque no es de 4096")
        try igual(tamanos.last ?? 0, 768)
        try esperar(izq.allSatisfy { $0.isFinite } && der.allSatisfy { $0.isFinite }, "hay NaN o infinitos")
        func pico(_ a: ArraySlice<Float>, _ b: ArraySlice<Float>) -> Double {
            let m = max(a.map { abs($0) }.max() ?? 0, b.map { abs($0) }.max() ?? 0)
            return 20 * log10(max(Double(m), 1e-12))
        }
        let inicio = pico(izq.prefix(480), der.prefix(480))
        let final = pico(izq.suffix(2400), der.suffix(2400))
        try esperar(inicio < -60, "pico de los primeros 10 ms: \(inicio) dBFS")
        try esperar(final < -90, "pico de los últimos 50 ms: \(final) dBFS")
        try igual(informe.cuadros, 480_000)
        try igual(informe.inicioCadencia, try GeneradorMusica.inicioCadencia(pedido))
    }

    prueba("motor: cancelación") {
        var bloques = 0
        do {
            _ = try GeneradorMusica.generar(PedidoMusica(estilo: "lofi", semilla: 1, cuadros: 480_000),
                                            muestras: carpetaMuestrasMusica,
                                            entregar: { _, _, _ in bloques += 1 },
                                            cancelado: { bloques >= 2 })
            throw Falla(description: "no lanzó .cancelado")
        } catch let e as ErrorMusica { try igual(e, .cancelado) }
        try igual(bloques, 2)
    }
}
