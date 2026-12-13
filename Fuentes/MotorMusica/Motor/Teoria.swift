// Teoría: notas, escalas, acordes, grados y conducción de voces.
// Las clases de altura van de 0 (Do) a 11 (Si). Las notas son MIDI (60 = Do4, 69 = La4 = 440 Hz).

import Foundation

enum Nota {
    /// Nombres en español, con bemoles para las teclas negras (salvo Fa♯).
    static let nombres = ["Do", "Re♭", "Re", "Mi♭", "Mi", "Fa", "Fa♯", "Sol", "La♭", "La", "Si♭", "Si"]

    /// MIDI a Hz con La4 = 440 Hz. Acepta fracciones (cents = 0,01).
    @inline(__always)
    static func hz(_ midi: Double) -> Double {
        440.0 * pow(2.0, (midi - 69.0) / 12.0)
    }

    /// Clase de altura 0...11 de cualquier entero.
    @inline(__always)
    static func clase(_ n: Int) -> Int {
        ((n % 12) + 12) % 12
    }

    /// Nombre de una clase de altura: 5 -> "Fa".
    static func nombre(_ clase: Int) -> String {
        nombres[Nota.clase(clase)]
    }

    /// Nombre con octava: 60 -> "Do4".
    static func nombreConOctava(_ midi: Int) -> String {
        nombre(midi) + String(Int(floor(Double(midi) / 12.0)) - 1)
    }

    /// La nota MIDI de una clase que queda más cerca de una referencia.
    static func cercana(_ clase: Int, a referencia: Int) -> Int {
        let c = Nota.clase(clase)
        var m = referencia - Nota.clase(referencia) + c
        if m - referencia > 6 { m -= 12 }
        if referencia - m > 6 { m += 12 }
        return m
    }
}

/// Atajo: MIDI a Hz.
@inline(__always)
func midiAHz(_ midi: Double) -> Double { Nota.hz(midi) }

// MARK: - Escalas y modos

struct Escala: Equatable {
    let nombre: String
    let intervalos: [Int]

    static let mayor = Escala(nombre: "mayor", intervalos: [0, 2, 4, 5, 7, 9, 11])
    static let jonica = mayor
    static let dorica = Escala(nombre: "dórica", intervalos: [0, 2, 3, 5, 7, 9, 10])
    static let frigia = Escala(nombre: "frigia", intervalos: [0, 1, 3, 5, 7, 8, 10])
    static let lidia = Escala(nombre: "lidia", intervalos: [0, 2, 4, 6, 7, 9, 11])
    static let mixolidia = Escala(nombre: "mixolidia", intervalos: [0, 2, 4, 5, 7, 9, 10])
    static let menor = Escala(nombre: "menor", intervalos: [0, 2, 3, 5, 7, 8, 10])
    static let eolia = menor
    static let locria = Escala(nombre: "locria", intervalos: [0, 1, 3, 5, 6, 8, 10])
    static let menorArmonica = Escala(nombre: "menor armónica", intervalos: [0, 2, 3, 5, 7, 8, 11])
    static let menorMelodica = Escala(nombre: "menor melódica", intervalos: [0, 2, 3, 5, 7, 9, 11])
    static let pentatonicaMayor = Escala(nombre: "pentatónica mayor", intervalos: [0, 2, 4, 7, 9])
    static let pentatonicaMenor = Escala(nombre: "pentatónica menor", intervalos: [0, 3, 5, 7, 10])

    /// Semitonos desde la tónica para el grado n (1 = tónica). Pasa de octava si n > notas.
    func semitonos(grado n: Int) -> Int {
        let k = n - 1
        let c = intervalos.count
        let oct = Int(floor(Double(k) / Double(c)))
        let idx = k - oct * c
        return intervalos[idx] + 12 * oct
    }

    /// ¿La clase (relativa a la tónica) pertenece a la escala?
    func contiene(relativa: Int) -> Bool {
        intervalos.contains(Nota.clase(relativa))
    }
}

// MARK: - Tipos de acorde

enum TipoAcorde: CaseIterable {
    case mayor, menor, sus2, sus4, add9, madd9, seis, m6, seisNueve
    case maj7, maj9, maj7s11
    case m7, m9, m11, m7b5
    case dom7, dom9, dom13
    case sus7, sus9, sus13
    case disminuido, disminuido7, aumentado

    /// Intervalos en semitonos desde la raíz (las tensiones van en su octava real: 14 = novena).
    var intervalos: [Int] {
        switch self {
        case .mayor: return [0, 4, 7]
        case .menor: return [0, 3, 7]
        case .sus2: return [0, 2, 7]
        case .sus4: return [0, 5, 7]
        case .add9: return [0, 4, 7, 14]
        case .madd9: return [0, 3, 7, 14]
        case .seis: return [0, 4, 7, 9]
        case .m6: return [0, 3, 7, 9]
        case .seisNueve: return [0, 4, 7, 9, 14]
        case .maj7: return [0, 4, 7, 11]
        case .maj9: return [0, 4, 7, 11, 14]
        case .maj7s11: return [0, 4, 7, 11, 18]
        case .m7: return [0, 3, 7, 10]
        case .m9: return [0, 3, 7, 10, 14]
        case .m11: return [0, 3, 7, 10, 14, 17]
        case .m7b5: return [0, 3, 6, 10]
        case .dom7: return [0, 4, 7, 10]
        case .dom9: return [0, 4, 7, 10, 14]
        case .dom13: return [0, 4, 7, 10, 14, 21]
        case .sus7: return [0, 5, 7, 10]
        case .sus9: return [0, 5, 7, 10, 14]
        case .sus13: return [0, 5, 7, 10, 14, 21]
        case .disminuido: return [0, 3, 6]
        case .disminuido7: return [0, 3, 6, 9]
        case .aumentado: return [0, 4, 8]
        }
    }

    /// Intervalos ordenados por importancia para reducir el acorde a pocas notas
    /// (primero las notas guía: tercera o cuarta y séptima; luego color; quinta y raíz al final).
    var prioridad: [Int] {
        switch self {
        case .mayor: return [4, 0, 7]
        case .menor: return [3, 0, 7]
        case .sus2: return [2, 7, 0]
        case .sus4: return [5, 7, 0]
        case .add9: return [4, 14, 7, 0]
        case .madd9: return [3, 14, 7, 0]
        case .seis: return [4, 9, 7, 0]
        case .m6: return [3, 9, 7, 0]
        case .seisNueve: return [4, 9, 14, 7, 0]
        case .maj7: return [4, 11, 7, 0]
        case .maj9: return [4, 11, 14, 7, 0]
        case .maj7s11: return [4, 11, 18, 7, 0]
        case .m7: return [3, 10, 7, 0]
        case .m9: return [3, 10, 14, 7, 0]
        case .m11: return [3, 10, 17, 14, 7, 0]
        case .m7b5: return [3, 10, 6, 0]
        case .dom7: return [4, 10, 7, 0]
        case .dom9: return [4, 10, 14, 7, 0]
        case .dom13: return [4, 10, 21, 14, 0, 7]
        case .sus7: return [5, 10, 7, 0]
        case .sus9: return [5, 10, 14, 7, 0]
        case .sus13: return [5, 10, 21, 14, 0, 7]
        case .disminuido: return [3, 6, 0]
        case .disminuido7: return [3, 6, 9, 0]
        case .aumentado: return [4, 8, 0]
        }
    }

    /// Sufijo del cifrado: "maj9", "m9", "6/9", "13sus4", "maj7(♯11)"...
    var sufijo: String {
        switch self {
        case .mayor: return ""
        case .menor: return "m"
        case .sus2: return "sus2"
        case .sus4: return "sus4"
        case .add9: return "(add9)"
        case .madd9: return "m(add9)"
        case .seis: return "6"
        case .m6: return "m6"
        case .seisNueve: return "6/9"
        case .maj7: return "maj7"
        case .maj9: return "maj9"
        case .maj7s11: return "maj7(♯11)"
        case .m7: return "m7"
        case .m9: return "m9"
        case .m11: return "m11"
        case .m7b5: return "m7♭5"
        case .dom7: return "7"
        case .dom9: return "9"
        case .dom13: return "13"
        case .sus7: return "7sus4"
        case .sus9: return "9sus4"
        case .sus13: return "13sus4"
        case .disminuido: return "°"
        case .disminuido7: return "°7"
        case .aumentado: return "+"
        }
    }

    /// ¿Tiene tercera menor? (define minúscula en el grado romano).
    var esMenor: Bool {
        switch self {
        case .menor, .madd9, .m6, .m7, .m9, .m11, .m7b5, .disminuido, .disminuido7: return true
        default: return false
        }
    }

    /// Sufijo para el número romano (en los menores se omite la "m": ii9 = iim9).
    var sufijoRomano: String {
        switch self {
        case .menor: return ""
        case .madd9: return "(add9)"
        case .m6: return "6"
        case .m7: return "7"
        case .m9: return "9"
        case .m11: return "11"
        case .m7b5: return "ø7"
        default: return sufijo
        }
    }
}

// MARK: - Acorde

struct Acorde: Equatable {
    /// Clase de altura de la raíz (0...11).
    var raiz: Int
    var tipo: TipoAcorde
    /// Bajo distinto de la raíz (acorde con barra), como clase de altura.
    var bajo: Int?
    /// Etiqueta en números romanos si se creó desde una tonalidad ("ii9", "IVmaj7(♯11)").
    var romano: String

    init(raiz: Int, tipo: TipoAcorde, bajo: Int? = nil, romano: String = "") {
        self.raiz = Nota.clase(raiz)
        self.tipo = tipo
        self.bajo = bajo.map { Nota.clase($0) }
        self.romano = romano
    }

    /// Cifrado en español: "Fa maj9", "Re m9", "Re (add9)/Do".
    var simbolo: String {
        var s = Nota.nombre(raiz)
        let suf = tipo.sufijo
        if !suf.isEmpty { s += suf.hasPrefix("(") ? suf : " " + suf }
        if let b = bajo { s += "/" + Nota.nombre(b) }
        return s
    }

    /// Cifrado más el grado: "Re m9 (ii9)".
    var descripcion: String {
        romano.isEmpty ? simbolo : "\(simbolo) (\(romano))"
    }

    /// Todas las clases de altura del acorde, en orden de intervalos.
    var clases: [Int] {
        tipo.intervalos.map { Nota.clase(raiz + $0) }
    }

    /// Clase del bajo (la barra o la raíz).
    var claseBajo: Int { bajo ?? raiz }

    /// Clases ordenadas por importancia, reducidas. `sinRaiz` (el bajo ya la toca),
    /// `sinQuinta` y `maxNotas` permiten voicings sin raíz, típicos del piano eléctrico.
    func clases(maxNotas: Int = 8, sinRaiz: Bool = false, sinQuinta: Bool = false) -> [Int] {
        var ints = tipo.prioridad
        if sinRaiz && ints.count > 3 { ints.removeAll { $0 == 0 } }
        if sinQuinta && ints.count > 3 { ints.removeAll { $0 == 7 } }
        var vistos: [Int] = []
        for i in ints {
            let c = Nota.clase(raiz + i)
            if !vistos.contains(c) { vistos.append(c) }
            if vistos.count >= maxNotas { break }
        }
        return vistos
    }

    /// ¿La clase pertenece al acorde?
    func contiene(_ clase: Int) -> Bool {
        clases.contains(Nota.clase(clase))
    }

    /// Nota grave (MIDI) del bajo dentro del registro, lo más cerca posible de `cercaDe`.
    func notaGrave(registro: ClosedRange<Int> = 36...50, cercaDe: Int? = nil) -> Int {
        let c = claseBajo
        var opciones: [Int] = []
        for m in registro where Nota.clase(m) == c { opciones.append(m) }
        if opciones.isEmpty { return registro.lowerBound + Nota.clase(c - registro.lowerBound) }
        let ref = cercaDe ?? (registro.lowerBound + registro.upperBound) / 2
        var mejor = opciones[0]
        for m in opciones where abs(m - ref) < abs(mejor - ref) { mejor = m }
        return mejor
    }

    /// Todas las notas MIDI del acorde dentro de un registro, de grave a agudo.
    func notas(en registro: ClosedRange<Int>) -> [Int] {
        let cs = clases
        return registro.filter { cs.contains(Nota.clase($0)) }
    }

    /// La nota MIDI del intervalo dado (0 raíz, 4 tercera, 14 novena...) más cercana a una referencia.
    func nota(intervalo: Int, cercaDe referencia: Int) -> Int {
        Nota.cercana(raiz + intervalo, a: referencia)
    }
}

// MARK: - Tonalidad y grados

struct Tonalidad {
    /// Clase de altura de la tónica (0 = Do, 5 = Fa...).
    var tonica: Int
    var escala: Escala

    init(tonica: Int, escala: Escala = .mayor) {
        self.tonica = Nota.clase(tonica)
        self.escala = escala
    }

    /// "Fa mayor".
    var nombre: String { "\(Nota.nombre(tonica)) \(escala.nombre)" }

    /// Clase de la raíz del grado n (1...7), con alteración en semitonos (-1 = ♭).
    func raiz(grado n: Int, alteracion: Int = 0) -> Int {
        Nota.clase(tonica + escala.semitonos(grado: n) + alteracion)
    }

    /// Acorde sobre el grado n. El tipo decide la calidad: `grado(4, .m9)` da el iv menor prestado.
    /// `sobreGrado` pone un bajo de la escala: `grado(2, .add9, sobreGrado: 1)` = II(add9)/I.
    func grado(_ n: Int, _ tipo: TipoAcorde, alteracion: Int = 0, sobreGrado: Int? = nil) -> Acorde {
        let r = raiz(grado: n, alteracion: alteracion)
        let romanos = ["I", "II", "III", "IV", "V", "VI", "VII"]
        let idx = ((n - 1) % 7 + 7) % 7
        var num = romanos[idx]
        if tipo.esMenor { num = num.lowercased() }
        let alt = alteracion < 0 ? String(repeating: "♭", count: -alteracion)
            : String(repeating: "♯", count: max(0, alteracion))
        var etiqueta = alt + num + tipo.sufijoRomano
        var bajo: Int? = nil
        if let g = sobreGrado {
            bajo = raiz(grado: g)
            etiqueta += "/" + romanos[((g - 1) % 7 + 7) % 7]
        }
        return Acorde(raiz: r, tipo: tipo, bajo: bajo, romano: etiqueta)
    }

    /// Nota MIDI del grado n en una octava (octava 4 contiene al Do4 = 60).
    func nota(grado n: Int, octava: Int) -> Int {
        12 * (octava + 1) + tonica + escala.semitonos(grado: n)
    }

    /// Notas MIDI de la escala dentro de un registro.
    func notasDeEscala(en registro: ClosedRange<Int>) -> [Int] {
        registro.filter { escala.contiene(relativa: $0 - tonica) }
    }
}

// MARK: - Conducción de voces

enum ConduccionDeVoces {
    /// Elige la octava de cada clase para que el acorde se mueva lo mínimo desde `previo`,
    /// quede en el registro y sin barro: sin segundas bajo Mi3 (52), sin terceras bajo Do3 (48),
    /// sin segunda menor entre las dos voces graves. Devuelve notas MIDI de grave a agudo.
    static func voicing(_ clases: [Int], previo: [Int]? = nil, registro: ClosedRange<Int> = 52...76,
                        aperturaMaxima: Int = 19) -> [Int] {
        var pcs: [Int] = []
        for c in clases {
            let k = Nota.clase(c)
            if !pcs.contains(k) { pcs.append(k) }
        }
        if pcs.isEmpty { return [] }
        let lo = registro.lowerBound, hi = registro.upperBound
        var candidatos: [[Int]] = []
        for pc in pcs {
            var lista: [Int] = []
            var m = lo
            while m <= hi {
                if Nota.clase(m) == pc { lista.append(m) }
                m += 1
            }
            if lista.isEmpty { lista.append(lo + Nota.clase(pc - lo)) }
            candidatos.append(lista)
        }
        let centro = Double(lo + hi) / 2.0
        let n = pcs.count
        var indices = [Int](repeating: 0, count: n)
        var actual = [Int](repeating: 0, count: n)
        var mejor: [Int]? = nil
        var mejorPuntaje = Double.infinity

        func puntuar(_ s: [Int]) -> Double? {
            let apertura = s[n - 1] - s[0]
            if n > 1 && apertura > aperturaMaxima { return nil }
            var penal = 0.0
            if n > 1 {
                for k in 0..<(n - 1) {
                    let iv = s[k + 1] - s[k]
                    if iv <= 2 && s[k] < 52 { return nil }
                    if iv <= 4 && s[k] < 48 { return nil }
                    if iv == 1 {
                        if k == 0 { return nil }
                        penal += 3
                    }
                }
            }
            var media = 0.0
            for v in s { media += Double(v) }
            media /= Double(n)
            var p = penal + 0.05 * Double(apertura)
            if let prev = previo, !prev.isEmpty {
                let pr = prev.sorted()
                if pr.count == n {
                    for k in 0..<n { p += Double(abs(s[k] - pr[k])) }
                } else {
                    for v in s {
                        var d = Int.max
                        for q in pr { d = min(d, abs(v - q)) }
                        p += Double(d)
                    }
                }
                p += 0.3 * abs(media - centro)
            } else {
                p += abs(media - centro)
            }
            return p
        }

        // Odómetro sobre las combinaciones de octavas (orden fijo: determinista).
        while true {
            for k in 0..<n { actual[k] = candidatos[k][indices[k]] }
            let s = actual.sorted()
            if let p = puntuar(s), p < mejorPuntaje {
                mejorPuntaje = p
                mejor = s
            }
            var k = 0
            while k < n {
                indices[k] += 1
                if indices[k] < candidatos[k].count { break }
                indices[k] = 0
                k += 1
            }
            if k == n { break }
        }
        if let m = mejor { return m }
        // Sin solución con las reglas: cada clase en la octava más cercana al centro.
        return pcs.map { Nota.cercana($0, a: Int(centro)) }.sorted()
    }

    /// Atajo: voicing de un acorde con reducción típica (sin raíz si el bajo la toca).
    static func voicing(_ acorde: Acorde, notas: Int = 4, sinRaiz: Bool = true, sinQuinta: Bool = true,
                        previo: [Int]? = nil, registro: ClosedRange<Int> = 52...76,
                        aperturaMaxima: Int = 19) -> [Int] {
        let cs = acorde.clases(maxNotas: notas, sinRaiz: sinRaiz, sinQuinta: sinQuinta)
        return voicing(cs, previo: previo, registro: registro, aperturaMaxima: aperturaMaxima)
    }
}
