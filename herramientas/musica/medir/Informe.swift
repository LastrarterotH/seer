// Las líneas JSON de musica-medir y el resumen que revisar.sh escribe con ellas. Los umbrales de cada
// control están aquí, en un solo lugar (diseño 3.8, juez 2 D10 y decisión 29 del plan 6).

import Foundation

/// El comienzo comparado con otro largo: `igual` es nil si no hay comienzo que comparar
/// (`inicioCadencia(T) − 50 ms` ≤ 0).
struct Comparacion: Codable {
    var contra: Double
    var cuadros: Int
    var igual: Bool?
}

/// Una línea del barrido: un render (`tipo` "render") o una medición de memoria ("memoria").
struct Linea: Codable {
    var tipo: String
    var estilo: String
    var version: Int?
    var semilla: UInt64?
    var segundos: Double
    var cuadros: Int?
    var cuadrosPedidos: Int?
    var sha: String?
    var noFinitos: Int?
    var continuaL: Double?
    var continuaR: Double?
    var picoDB: Double?
    var limitadorDB: Double?
    var banda1a4kDB: Double?
    var octava31DB: Double?
    /// Energía de 40 a 120 Hz sobre la total, y cuánto sobresale el ritmo de semicorcheas (6 a 8 Hz) en la
    /// envolvente de 150 Hz a 3 kHz. Se miden en todos los estilos; solo el épico las juzga.
    var graves40a120DB: Double?
    var modulacionSemicorcheaDB: Double?
    var saltos: Int?
    var saltosEjemplos: [String]?
    var ventanasAgudos: Int?
    var agudosMedianaDB: Double?
    var agudosEjemplos: [String]?
    var inicio10msDB: Double?
    var final50msDB: Double?
    var inicioCadencia: Double?
    var comienzo: [Comparacion]?
    var determinismo: Bool?
    var ventanasEstereo: Int?
    var balanceMaxDB: Double?
    var balanceMaxEn: Double?
    var correlacionMin: Double?
    var correlacionMinEn: Double?
    var segundosRender: Double?
    var segundosMedir: Double?
    var segundosCarga: Double?
    /// Carga media de 1 minuto de la máquina (`getloadavg`) leída justo antes del render. Las líneas viejas no la traen.
    var cargaAntes: Double?
    var velocidad: Double?
    var integradaFFmpeg: Double?
    var integradaMedidor: Double?
    var picoRealDB: Double?
    var momentaneaSobreMediana: Double?
    var cortaSobreMediana: Double?
    /// Memoria: "maximum resident set size" y "peak memory footprint" de `/usr/bin/time -l`, en MB (10^6 bytes).
    var rssMB: Double?
    var huellaMB: Double?
    var error: String?

    init(tipo: String, estilo: String, segundos: Double) {
        self.tipo = tipo
        self.estilo = estilo
        self.segundos = segundos
    }
}

enum Umbrales {
    static let continua = 1e-4
    /// Integrada: de −17,5 a −15 LUFS (−16, con −1,5 y +1). A 45 s pesa el cierre; el techo de −15 protege la voz.
    static let sonoridad = -16.0, sonoridadBajo = 1.5, sonoridadAlto = 1.0, sonoridadDesde = 45.0
    static let picoReal = -1.0
    static let limitador = 5.0
    /// La corta es el máximo de miles de ventanas y crece con el largo: +2,5 LU hasta 120 s, +3,5 LU después.
    static let momentanea = 7.5, cortaCorto = 2.5, cortaLarga = 3.5, cortaLargoCorto = 120.0
    static func corta(_ segundos: Double) -> Double { segundos <= cortaLargoCorto ? cortaCorto : cortaLarga }
    /// Banda de la voz: el ambient (secciones A/B/C, el brillo solo suena en las B) va en −9 en todos los largos; los demás conservan −10.
    static let banda1a4kOtros = -10.0, banda1a4kAmbient = -9.0
    static func banda1a4k(_ estilo: String) -> Double { estilo == "ambient" ? banda1a4kAmbient : banda1a4kOtros }
    static let octava31 = -20.0
    /// Decisión 10.1: que la mezcla suave no deje aguado al épico bajo la voz. Piso de graves de 40 a 120 Hz,
    /// piso de la corta sobre la mediana (el techo es el de todos los estilos) y ataques de semicorchea que
    /// sobresalgan de la modulación de fondo.
    static let graves40a120Epico: ClosedRange<Double> = -12.0 ... -6.0
    static let cortaMinimaEpico = 1.0
    static let modulacionEpico = 10.0
    static let inicio10ms = -60.0, final50ms = -90.0
    /// Balance y correlación del diseño, medidos solo en el cuerpo de la pieza: sin los primeros 3 s ni los
    /// últimos 8 s, como la momentánea y la corta (decisión del controlador tras el primer barrido rápido,
    /// que encontró la correlación del ambient en 0,07 en la cola de la reverb del cierre).
    static let balance = 4.0, correlacionOtros = 0.3, correlacionAmbient = 0.18
    static func correlacion(_ estilo: String) -> Double { estilo == "ambient" ? correlacionAmbient : correlacionOtros }
    /// La carga de la máquina solo suma tiempo: un render de 30x o más cumple aunque haya carga. Bajo 30x, si la
    /// carga de 1 minuto antes del render pasa de 2 o no está anotada, el render queda sin medir (ni falla ni aprueba).
    static let velocidad = 30.0, cargaMaxima = 2.0
    static let medidorContraFFmpeg = 0.2
    static let memoria = 180.0, memoriaCrecimiento = 10.0
}

func f1(_ x: Double) -> String { String(format: "%.1f", x).replacingOccurrences(of: ".", with: ",") }
func f2(_ x: Double) -> String { String(format: "%.2f", x).replacingOccurrences(of: ".", with: ",") }
func segundosTexto(_ s: Double) -> String { s == s.rounded() ? "\(Int(s)) s" : f2(s) + " s" }

/// Un control: qué mide de cada línea (nil si no se aplica a esa línea) y cómo se ve.
private struct Control {
    let nombre: String
    let umbral: String
    /// Un aviso no hace fallar: lo que marca va a "Para revisar".
    var aviso = false
    /// (valor para el rango, cumple, texto del valor)
    let medir: (Linea) -> (Double?, Bool, String)?
    let formato: (Double) -> String
    /// Un render que no cumple pero que no se puede juzgar (la velocidad con carga): el motivo, o nil si se juzga
    /// normal. No cuenta como falla ni como aprobado.
    var sinMedir: ((Linea) -> String?)? = nil

    init(nombre: String, umbral: String, aviso: Bool = false, medir: @escaping (Linea) -> (Double?, Bool, String)?,
         formato: @escaping (Double) -> String, sinMedir: ((Linea) -> String?)? = nil) {
        self.sinMedir = sinMedir
        self.nombre = nombre
        self.umbral = umbral
        self.aviso = aviso
        self.medir = medir
        self.formato = formato
    }
}

private func nombreRender(_ l: Linea) -> String { "semilla \(l.semilla ?? 0), \(segundosTexto(l.segundos))" }

private let controles: [Control] = [
    Control(nombre: "Cuadros", umbral: "exactamente `round(segundos × 48000)`", medir: { l in
        guard let c = l.cuadros, let p = l.cuadrosPedidos else { return nil }
        return (Double(c - p), c == p, "\(c) de \(p)")
    }, formato: { "\(Int($0)) de diferencia" }),
    Control(nombre: "NaN e Inf", umbral: "0", medir: { l in
        guard let n = l.noFinitos else { return nil }
        return (Double(n), n == 0, "\(n)")
    }, formato: { "\(Int($0))" }),
    Control(nombre: "Componente continua", umbral: "bajo 1e-4", medir: { l in
        guard let a = l.continuaL, let b = l.continuaR else { return nil }
        let m = max(abs(a), abs(b))
        return (m, m < Umbrales.continua, String(format: "%.1e", m))
    }, formato: { String(format: "%.1e", $0) }),
    Control(nombre: "Sonoridad integrada (ffmpeg, desde 45 s)", umbral: "de −17,5 a −15 LUFS", medir: { l in
        guard l.tipo == "render", l.segundos >= Umbrales.sonoridadDesde else { return nil }
        guard let i = l.integradaFFmpeg else { return (nil, false, "sin medir") }
        return (i, i >= Umbrales.sonoridad - Umbrales.sonoridadBajo && i <= Umbrales.sonoridad + Umbrales.sonoridadAlto, f1(i) + " LUFS")
    }, formato: { f1($0) + " LUFS" }),
    Control(nombre: "Pico real (ffmpeg)", umbral: "−1 dBTP o menos", medir: { l in
        guard let p = l.picoRealDB else { return l.tipo == "render" ? (nil, false, "sin medir") : nil }
        return (p, p <= Umbrales.picoReal, f1(p) + " dBTP")
    }, formato: { f1($0) + " dBTP" }),
    Control(nombre: "Reducción del limitador del motor", umbral: "5 dB o menos", medir: { l in
        guard let x = l.limitadorDB else { return nil }
        return (abs(x), abs(x) <= Umbrales.limitador, f2(abs(x)) + " dB")
    }, formato: { f2($0) + " dB" }),
    Control(nombre: "Momentánea máxima sobre la mediana", umbral: "+7,5 LU o menos (sin los primeros 3 s ni los últimos 8 s)",
            medir: { l in
        guard let x = l.momentaneaSobreMediana else { return nil }
        return (x, x <= Umbrales.momentanea, "+" + f1(x) + " LU")
    }, formato: { "+" + f1($0) + " LU" }),
    Control(nombre: "Corta máxima sobre la mediana", umbral: "+2,5 LU o menos hasta 120 s y +3,5 LU o menos en más de 120 s (sin los primeros 3 s ni los últimos 8 s)",
            medir: { l in
        guard let x = l.cortaSobreMediana else { return nil }
        return (x, x <= Umbrales.corta(l.segundos), "+" + f1(x) + " LU")
    }, formato: { "+" + f1($0) + " LU" }),
    Control(nombre: "Banda de la voz, 1 a 4 kHz", umbral: "−9 dB o menos del total en el ambient y −10 dB o menos en los demás", medir: { l in
        guard let x = l.banda1a4kDB else { return nil }
        return (x, x <= Umbrales.banda1a4k(l.estilo), f1(x) + " dB")
    }, formato: { f1($0) + " dB" }),
    Control(nombre: "Graves, octava de 31,5 Hz", umbral: "−20 dB o menos del total", medir: { l in
        guard let x = l.octava31DB else { return nil }
        return (x, x <= Umbrales.octava31, f1(x) + " dB")
    }, formato: { f1($0) + " dB" }),
    Control(nombre: "Graves de 40 a 120 Hz (épico)", umbral: "de −12 a −6 dB del total", medir: { l in
        guard l.estilo == "epico" else { return nil }
        guard let x = l.graves40a120DB else { return (nil, false, "sin medir") }
        return (x, Umbrales.graves40a120Epico.contains(x), f1(x) + " dB")
    }, formato: { f1($0) + " dB" }),
    Control(nombre: "Corta sobre la mediana, piso del épico", umbral: "+1 LU o más (el techo es el de la corta de todos)", medir: { l in
        guard l.estilo == "epico" else { return nil }
        guard let x = l.cortaSobreMediana else { return (nil, false, "sin medir") }
        return (x, x >= Umbrales.cortaMinimaEpico, "+" + f1(x) + " LU")
    }, formato: { "+" + f1($0) + " LU" }),
    Control(nombre: "Ataques de semicorchea (épico)", umbral: "+10 dB o más sobre la modulación de fondo (de 6 a 8 Hz contra de 1 a 20 Hz)", medir: { l in
        guard l.estilo == "epico" else { return nil }
        guard let x = l.modulacionSemicorcheaDB else { return (nil, true, "sin envolvente que medir") }
        return (x, x >= Umbrales.modulacionEpico, "+" + f1(x) + " dB")
    }, formato: { "+" + f1($0) + " dB" }),
    Control(nombre: "Saltos (umbral de 15 dB, piso de −60 dBFS)", umbral: "0", medir: { l in
        guard let n = l.saltos else { return nil }
        let ej = (l.saltosEjemplos ?? []).joined(separator: ", ")
        return (Double(n), n == 0, n == 0 ? "0" : "\(n): \(ej)")
    }, formato: { "\(Int($0))" }),
    Control(nombre: "Ventanas de agudos (sobre 11 kHz, +24 dB sobre la mediana)",
            umbral: "aviso, no hace fallar: cada una se lista en \"Para revisar\"", aviso: true, medir: { l in
        guard let n = l.ventanasAgudos else { return nil }
        return (Double(n), n == 0, "\(n)")
    }, formato: { "\(Int($0))" }),
    Control(nombre: "Primeros 10 ms (pico)", umbral: "bajo −60 dBFS", medir: { l in
        guard let x = l.inicio10msDB else { return nil }
        return (x, x < Umbrales.inicio10ms, f1(x) + " dBFS")
    }, formato: { f1($0) + " dBFS" }),
    Control(nombre: "Últimos 50 ms (pico)", umbral: "bajo −90 dBFS", medir: { l in
        guard let x = l.final50msDB else { return nil }
        return (x, x < Umbrales.final50ms, f1(x) + " dBFS")
    }, formato: { f1($0) + " dBFS" }),
    Control(nombre: "Comienzo contra T + 1, T + 10 y T + 60 s", umbral: "idéntico hasta `inicioCadencia(T) − 50 ms`",
            medir: { l in
        guard let c = l.comienzo, !c.isEmpty else { return nil }
        if c.allSatisfy({ $0.igual == nil }) { return (nil, true, "sin comienzo que comparar") }
        let malos = c.filter { $0.igual == false }.map { segundosTexto($0.contra) }
        return (nil, malos.isEmpty, malos.isEmpty ? "idéntico" : "difiere contra " + malos.joined(separator: ", "))
    }, formato: { _ in "" }),
    Control(nombre: "Determinismo", umbral: "el mismo SHA dos veces", medir: { l in
        guard let d = l.determinismo else { return nil }
        return (nil, d, d ? "igual" : "distinto")
    }, formato: { _ in "" }),
    Control(nombre: "Estéreo: balance en ventanas de 3 s", umbral: "±4 dB (sin los primeros 3 s ni los últimos 8 s)",
            medir: { l in
        guard l.tipo == "render" else { return nil }
        guard let x = l.balanceMaxDB else { return (nil, true, "sin ventanas que medir") }
        return (abs(x), abs(x) <= Umbrales.balance, f1(x) + " dB en " + f1(l.balanceMaxEn ?? 0) + " s")
    }, formato: { f1($0) + " dB" }),
    Control(nombre: "Estéreo: correlación L/R en ventanas de 3 s", umbral: "sobre 0,18 en el ambient y sobre 0,3 en los demás (sin los primeros 3 s ni los últimos 8 s)",
            medir: { l in
        guard l.tipo == "render" else { return nil }
        guard let x = l.correlacionMin else { return (nil, true, "sin ventanas que medir") }
        return (x, x > Umbrales.correlacion(l.estilo), f2(x) + " en " + f1(l.correlacionMinEn ?? 0) + " s")
    }, formato: { f2($0) }),
    Control(nombre: "Velocidad del render (sin la carga ni el tiempo de medir)", umbral: "30 veces el tiempo real o más; bajo 30x, con la carga de 1 minuto sobre 2 o sin carga anotada, queda sin medir",
            medir: { l in
        guard l.tipo == "render", let v = l.velocidad else { return nil }
        return (v, v >= Umbrales.velocidad, f1(v) + "x")
    }, formato: { f1($0) + "x" }, sinMedir: { l in
        guard l.tipo == "render", let v = l.velocidad, v < Umbrales.velocidad else { return nil }
        guard let c = l.cargaAntes else { return "sin medir (sin carga anotada)" }
        return c > Umbrales.cargaMaxima ? "sin medir (carga \(f2(c)))" : nil
    }),
    Control(nombre: "Medidor de Seer contra ffmpeg (integrada)", umbral: "0,2 LU o menos de diferencia", medir: { l in
        guard l.tipo == "render" else { return nil }
        guard let a = l.integradaMedidor, let b = l.integradaFFmpeg else { return (nil, false, "sin medir") }
        return (abs(a - b), abs(a - b) <= Umbrales.medidorContraFFmpeg, f2(a - b) + " LU")
    }, formato: { f2($0) + " LU" }),
]

/// El informe en Markdown de un archivo de líneas (uno o varios estilos).
func resumen(_ lineas: [Linea], modo: String, commit: String, fecha: String) -> String {
    var t = ""
    let estilos = lineas.map(\.estilo).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
    for estilo in estilos {
        let delEstilo = lineas.filter { $0.estilo == estilo }
        let renders = delEstilo.filter { $0.tipo == "render" }
        let version = delEstilo.compactMap(\.version).first ?? 0
        let largos = Set(renders.map(\.segundos)).sorted().map(segundosTexto).joined(separator: ", ")
        let semillas = Set(renders.compactMap(\.semilla)).sorted()
        t += "## \(estilo) v\(version): barrido \(modo)\n\n"
        t += "- Fecha: \(fecha). Commit: \(commit).\n"
        t += "- \(renders.count) renders: semillas \(rangoTexto(semillas)), con \(largos).\n"
        let errores = delEstilo.filter { $0.error != nil }
        for e in errores { t += "- Error en \(nombreRender(e)): \(e.error!)\n" }
        t += "\n| Control | Umbral | Medido | Fallas |\n|---|---|---|---|\n"
        var detalle: [String] = []
        var sinMedirTodos: [String] = []
        for c in controles {
            var valores: [Double] = []
            var aplicados = 0
            var fallas: [String] = []
            var textos = Set<String>()
            var sinMedir: [String] = []
            for l in delEstilo {
                guard let (v, ok, texto) = c.medir(l) else { continue }
                aplicados += 1
                if let v = v { valores.append(v) } else { textos.insert(texto) }
                if !ok {
                    if let motivo = c.sinMedir?(l) {
                        sinMedir.append("\(nombreRender(l)): \(texto), \(motivo)")
                    } else {
                        fallas.append("\(nombreRender(l)): \(texto)")
                    }
                }
            }
            sinMedirTodos += sinMedir
            if aplicados == 0 {
                t += "| \(c.nombre) | \(c.umbral) | no se aplica a estos largos | |\n"
                continue
            }
            let medido: String
            if let mn = valores.min(), let mx = valores.max() {
                medido = mn == mx ? c.formato(mn) : "\(c.formato(mn)) a \(c.formato(mx))"
            } else {
                medido = textos.sorted().joined(separator: "; ")
            }
            if c.aviso {
                t += "| \(c.nombre) | \(c.umbral) | \(medido) (\(aplicados)) | 0 (\(fallas.count) para revisar) |\n"
                continue
            }
            let cuenta = fallas.isEmpty ? "0" : "**\(fallas.count)**"
            let sinCarga = sinMedir.filter { $0.contains("sin carga anotada") }.count
            let porCarga = sinMedir.count - sinCarga
            var motivos: [String] = []
            if sinCarga > 0 { motivos.append("\(sinCarga) sin medir: sin carga anotada") }
            if porCarga > 0 { motivos.append("\(porCarga) sin medir por carga") }
            let aparte = motivos.isEmpty ? "" : " (" + motivos.joined(separator: "; ") + ")"
            t += "| \(c.nombre) | \(c.umbral) | \(medido) (\(aplicados)) | \(cuenta)\(aparte) |\n"
            if !fallas.isEmpty { detalle.append("- **\(c.nombre)**: " + fallas.joined(separator: "; ")) }
        }
        // semillas distintas, SHA distinto (por largo)
        var repetidos: [String] = []
        for s in Set(renders.map(\.segundos)).sorted() {
            let shas = renders.filter { $0.segundos == s }.compactMap(\.sha)
            if Set(shas).count != shas.count { repetidos.append(segundosTexto(s)) }
        }
        t += "| Semillas distintas | SHA distinto | \(repetidos.isEmpty ? "todos distintos" : "repetidos en " + repetidos.joined(separator: ", ")) | \(repetidos.isEmpty ? "0" : "**\(repetidos.count)**") |\n"
        if !repetidos.isEmpty { detalle.append("- **Semillas distintas**: SHA repetido en " + repetidos.joined(separator: ", ")) }
        // memoria
        let memoria = delEstilo.filter { $0.tipo == "memoria" }
        if !memoria.isEmpty {
            // Una lectura que faltó (rssMB null) falla el control y se dice, nunca como 0 MB.
            func rss(_ m: Linea) -> String { m.rssMB.map { f1($0) + " MB" } ?? "no se pudo leer" }
            let textos = memoria.map { m in "\(segundosTexto(m.segundos)): \(rss(m))" }
            let malas = memoria.filter { ($0.rssMB ?? .infinity) > Umbrales.memoria }
            var fallasMem = malas.map { "\(segundosTexto($0.segundos)): \(rss($0))" }
            var crece = ""
            if let a = memoria.first(where: { $0.segundos == 10 })?.rssMB,
               let b = memoria.first(where: { $0.segundos == 3600 })?.rssMB {
                crece = "; de 10 s a 1 h, " + (b - a >= 0 ? "+" : "") + f1(b - a) + " MB"
                if b - a > Umbrales.memoriaCrecimiento { fallasMem.append("crece " + f1(b - a) + " MB de 10 s a 1 h") }
            }
            t += "| Memoria (RSS de `musica-cli … --nada`) | 180 MB o menos, y a 1 h no más de 10 MB sobre 10 s | \(textos.joined(separator: ", "))\(crece) | \(fallasMem.isEmpty ? "0" : "**\(fallasMem.count)**") |\n"
            if !fallasMem.isEmpty { detalle.append("- **Memoria**: " + fallasMem.joined(separator: "; ")) }
            let velocidades = memoria.compactMap { m in m.velocidad.map { "\(segundosTexto(m.segundos)) a " + f1($0) + "x" } }
            let huellas = memoria.compactMap { m in m.huellaMB.map { "\(segundosTexto(m.segundos)): " + f1($0) + " MB" } }
            t += "\nMemoria como dato: huella máxima (\"peak memory footprint\") \(huellas.joined(separator: ", ")). "
            t += "Velocidad de esos renders sin medir nada: \(velocidades.joined(separator: ", ")).\n"
        }
        if !sinMedirTodos.isEmpty {
            t += "\nLa velocidad tiene \(sinMedirTodos.count) renders sin medir: el veredicto sale de `herramientas/musica/velocidad.sh` con el Mac sin otra carga.\n"
        }
        let cargas = renders.compactMap(\.segundosCarga)
        if let mn = cargas.min(), let mx = cargas.max() {
            t += "\nCarga de las muestras y armado de la pieza (aparte de la velocidad): \(f2(mn)) a \(f2(mx)) s.\n"
        }
        t += "\n### Lo que falló\n\n" + (detalle.isEmpty ? "Nada.\n" : detalle.joined(separator: "\n") + "\n")
        // ventanas de agudos: una línea por ventana (estilo, semilla, largo, instante y nivel)
        t += "\n### Para revisar (no hacen fallar)\n\n"
        var listadas: [String] = []
        for l in renders {
            for ej in l.agudosEjemplos ?? [] { listadas.append("- Ventana de agudos: \(estilo), \(nombreRender(l)), en \(ej).") }
            let n = l.ventanasAgudos ?? 0, mostradas = l.agudosEjemplos?.count ?? 0
            if n > mostradas { listadas.append("- \(estilo), \(nombreRender(l)): \(n - mostradas) ventanas más sin listar.") }
        }
        for s in sinMedirTodos { listadas.append("- Velocidad sin medir: \(estilo), \(s).") }
        t += listadas.isEmpty ? "Nada.\n" : listadas.joined(separator: "\n") + "\n"
        t += "\n### Cada render\n\n| Render | LUFS ffmpeg / Seer | Pico real | Limitador | M / S sobre la mediana | 1 a 4 kHz | 31,5 Hz | 40 a 120 Hz / ataques | Balance / correlación | Velocidad | SHA |\n|---|---|---|---|---|---|---|---|---|---|---|\n"
        for l in renders {
            let lufs = "\(l.integradaFFmpeg.map(f1) ?? "?") / \(l.integradaMedidor.map(f2) ?? "?")"
            let ms = "\(l.momentaneaSobreMediana.map { "+" + f1($0) } ?? "–") / \(l.cortaSobreMediana.map { "+" + f1($0) } ?? "–")"
            let ataques = "\(l.graves40a120DB.map(f1) ?? "–") / \(l.modulacionSemicorcheaDB.map { "+" + f1($0) } ?? "–")"
            let est = "\(l.balanceMaxDB.map(f1) ?? "–") / \(l.correlacionMin.map(f2) ?? "–")"
            t += "| \(nombreRender(l)) | \(lufs) | \(l.picoRealDB.map(f1) ?? "?") | \(l.limitadorDB.map { f2(abs($0)) } ?? "?") | \(ms) | \(l.banda1a4kDB.map(f1) ?? "?") | \(l.octava31DB.map(f1) ?? "?") | \(ataques) | \(est) | \(l.velocidad.map { f1($0) + "x" } ?? "?") | `\(l.sha ?? "?")` |\n"
        }
        t += "\n"
    }
    return t
}

/// "1 a 3" si son seguidas; si no, la lista.
private func rangoTexto(_ s: [UInt64]) -> String {
    guard let a = s.first, let b = s.last else { return "ninguna" }
    if s.count > 2 && Int(b - a) == s.count - 1 { return "\(a) a \(b)" }
    return s.map(String.init).joined(separator: ", ")
}
