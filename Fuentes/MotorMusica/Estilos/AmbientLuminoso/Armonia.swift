// Armonía del estilo "Ambient luminoso": voicing abierto para el pad y notas ligadas.
//
// El voicing del motor busca el menor movimiento y tiende a posiciones cerradas. Un pad ambient
// suena más luminoso con la forma de la serie armónica: intervalos amplios abajo y estrechos
// arriba, sin segundas menores ni novenas menores entre ninguna pareja de voces.

import Foundation

enum VoicingAmbient {
    /// Voicing abierto de `voces` notas dentro de `registro`, con el menor movimiento posible
    /// respecto de `previo`. Si el acorde tiene menos clases que voces, dobla raíz y quinta.
    /// `pesoBajo` multiplica la preferencia por raíz, quinta o novena en la voz grave (el acorde
    /// final la pide más estable que los de paso).
    static func abierto(_ acorde: Acorde, voces: Int, registro: ClosedRange<Int>, centro: Double,
                        previo: [Int]?, pesoBajo: Double = 1) -> [Int] {
        // Si faltan clases para llenar las voces, se prueban todas las duplicaciones de raíz y
        // quinta (con repetición) y gana el mejor voicing. Doblar siempre la raíz falla en los
        // maj7: la séptima queda a una segunda menor de alguna de las dos raíces.
        let base = acorde.clases(maxNotas: voces)
        var opciones: [[Int]] = []
        let falta = voces - base.count
        if falta <= 0 {
            opciones = [base]
        } else {
            var dobles = [acorde.raiz]
            let quinta = Nota.clase(acorde.raiz + 7)
            if acorde.contiene(quinta) { dobles.append(quinta) }
            func combinar(_ desde: Int, _ k: Int, _ actual: [Int]) {
                if k == 0 {
                    opciones.append(base + actual)
                    return
                }
                for j in desde..<dobles.count { combinar(j, k - 1, actual + [dobles[j]]) }
            }
            combinar(0, falta, [])
        }
        var mejor: [Int]? = nil
        var mejorPuntaje = Double.infinity
        for clases in opciones {
            let n = clases.count
            var candidatos: [[Int]] = []
            for c in clases {
                var lista: [Int] = []
                for m in registro where Nota.clase(m) == c { lista.append(m) }
                candidatos.append(lista)
            }
            if candidatos.contains(where: { $0.isEmpty }) { continue }
            var indices = [Int](repeating: 0, count: n)
            var actual = [Int](repeating: 0, count: n)
            // odómetro sobre las octavas de cada clase (orden fijo: determinista)
            while true {
                for j in 0..<n { actual[j] = candidatos[j][indices[j]] }
                let s = actual.sorted()
                if let p = puntuar(s, acorde: acorde, centro: centro, previo: previo, pesoBajo: pesoBajo),
                   p < mejorPuntaje {
                    mejorPuntaje = p
                    mejor = s
                }
                var j = 0
                while j < n {
                    indices[j] += 1
                    if indices[j] < candidatos[j].count { break }
                    indices[j] = 0
                    j += 1
                }
                if j == n { break }
            }
        }
        return mejor ?? reserva(acorde, voces, registro, previo)
    }

    /// Voicing de las cuerdas que sostienen el acorde bajo el pad (versión mixta).
    /// - Abajo, la raíz o la quinta del acorde (nunca tercera, séptima ni ♯11: en el grave ensucian).
    /// - Entre la voz de abajo y la siguiente, una cuarta o más (una quinta o más bajo Sol3).
    /// - Sin segundas ni novenas menores entre las cuerdas, ni contra `contra`: las notas del pad y
    ///   los parciales del zumbido que suenan a la vez (un Mi3 contra el Fa3 del zumbido bate).
    /// - Sin terceras bajo Mi3 ni segundas bajo Re4.
    /// Entre los voicings válidos gana el de menor movimiento respecto de `previo`, cerca de `centro`.
    /// Si ninguno cumple, devuelve raíz (o quinta) y quinta (o raíz), que nunca chocan.
    static func cuerdas(_ acorde: Acorde, voces: Int, registro: ClosedRange<Int>, centro: Double,
                        previo: [Int]?, contra: [Int]) -> [Int] {
        let clases = acorde.clases(maxNotas: 8)
        let candidatas = registro.filter { clases.contains(Nota.clase($0)) }
        func relativa(_ m: Int) -> Int { Nota.clase(m - acorde.raiz) }
        var mejor: [Int]? = nil
        var mejorPuntaje = Double.infinity
        var actual: [Int] = []
        func choca(_ d: Int) -> Bool { d == 1 || d == 13 || d == 25 || d == 37 }
        func evaluar(_ s: [Int]) {
            let n = s.count
            let rb = relativa(s[0])
            if rb != 0 && rb != 7 { return }
            var p = rb == 0 ? 0.0 : 0.6
            if n >= 2 {
                let iv = s[1] - s[0]
                if iv < 5 || (s[0] < 55 && iv < 7) { return }
                let r1 = relativa(s[1])
                if r1 == 2 || r1 == 6 || r1 == 10 || r1 == 11 { p += 1 }
            }
            for a in 0..<n {
                for b in (a + 1)..<max(a + 1, n) {
                    let d = s[b] - s[a]
                    if d == 0 || choca(d) { return }
                    if d == 2 && s[a] < 62 { return }
                    if d <= 4 && s[a] < 52 { return }
                }
                for c in contra where choca(abs(s[a] - c)) { return }
            }
            // tres clases distintas suenan a acorde; una octava doblada suena a quinta vacía
            var distintas: [Int] = []
            for v in s where !distintas.contains(Nota.clase(v)) { distintas.append(Nota.clase(v)) }
            p += 2.5 * Double(n - distintas.count)
            var media = 0.0
            for v in s { media += Double(v) }
            media /= Double(n)
            if let pr = previo, pr.count == n {
                for j in 0..<n { p += Double(abs(s[j] - pr[j])) }
                p += 0.5 * abs(media - centro)
            } else {
                p += 1.5 * abs(media - centro)
            }
            if p < mejorPuntaje {
                mejorPuntaje = p
                mejor = s
            }
        }
        // combinaciones crecientes de `voces` notas (orden fijo: determinista)
        func elegir(_ desde: Int) {
            if actual.count == voces {
                evaluar(actual)
                return
            }
            if desde >= candidatas.count { return }
            for k in desde..<candidatas.count {
                actual.append(candidatas[k])
                elegir(k + 1)
                actual.removeLast()
            }
        }
        elegir(0)
        if let m = mejor { return m }
        // reserva: raíz y quinta (o quinta y raíz) dentro del registro
        let raiz = registro.first { Nota.clase($0) == acorde.raiz } ?? registro.lowerBound
        return [raiz, raiz + 7].filter { registro.contains($0) }
    }

    private static func reserva(_ acorde: Acorde, _ voces: Int, _ registro: ClosedRange<Int>,
                                _ previo: [Int]?) -> [Int] {
        ConduccionDeVoces.voicing(acorde, notas: voces, sinRaiz: false, sinQuinta: false, previo: previo,
                                  registro: registro, aperturaMaxima: 24)
    }

    /// Puntaje (menor es mejor) o nil si el voicing no cumple las reglas.
    private static func puntuar(_ s: [Int], acorde: Acorde, centro: Double, previo: [Int]?,
                                pesoBajo: Double) -> Double? {
        let n = s.count
        if n == 0 { return nil }
        for j in 1..<max(1, n) where s[j] == s[j - 1] { return nil }
        let apertura = s[n - 1] - s[0]
        if apertura > 28 || (n >= 4 && apertura < 12) { return nil }
        var p = 0.0
        if n >= 2 {
            for j in 0..<(n - 1) {
                let iv = s[j + 1] - s[j]
                if iv == 1 { return nil }                 // sin segundas menores
                if iv == 2 && s[j] < 62 { return nil }    // segundas solo desde Re4
                if iv <= 4 && s[j] < 52 { return nil }    // terceras solo desde Mi3
                if j >= 1 && iv <= 2 && s[j] - s[j - 1] <= 2 { return nil }   // sin racimos de segundas
            }
            if s[1] - s[0] < 5 { return nil }             // abajo, una cuarta o más
            if s[1] - s[0] == 6 { p += 2 }                // tritono abajo: áspero
            for a in 0..<(n - 1) {
                for b in (a + 1)..<n {
                    let d = s[b] - s[a]
                    if d == 13 || d == 25 { return nil }  // sin novenas menores
                }
            }
        }
        // forma de serie armónica: los intervalos no deberían crecer hacia arriba
        if n >= 3 {
            for j in 0..<(n - 2) {
                let a = s[j + 1] - s[j], b = s[j + 2] - s[j + 1]
                if b > a { p += 0.2 * Double(b - a) }
            }
        }
        // la nota de abajo: raíz, quinta o novena; tercera o séptima abajo pesan
        switch Nota.clase(s[0] - acorde.raiz) {
        case 3, 4: p += 1.5 * pesoBajo
        case 6, 10, 11: p += 3 * pesoBajo
        default: break
        }
        var media = 0.0
        for v in s { media += Double(v) }
        media /= Double(n)
        if let pr = previo, !pr.isEmpty {
            if pr.count == n {
                for j in 0..<n { p += Double(abs(s[j] - pr[j])) }
            } else {
                for v in s {
                    var d = Int.max
                    for q in pr { d = min(d, abs(v - q)) }
                    p += Double(d)
                }
            }
            p += 0.5 * abs(media - centro)
        } else {
            p += 1.5 * abs(media - centro)
        }
        return p
    }
}

/// Un acorde de un instrumento sostenido: notas que suenan entre `inicio` y `fin` (segundos).
struct Bloque {
    let inicio: Double
    let fin: Double
    let notas: [Int]
}

/// Una nota sostenida ya ligada: la nota común a dos bloques seguidos no se vuelve a atacar.
struct NotaLigada {
    let inicio: Double
    let fin: Double
    let tono: Int
    /// Posición en el voicing donde empezó (0 = la más grave) y cantidad de voces de ese voicing.
    let posicion: Int
    let voces: Int
}

/// Liga las notas comunes de bloques contiguos. Si hay un hueco entre dos bloques, todo se suelta.
/// `solape`: la nota que no sigue en el bloque siguiente se suelta ese tiempo después del cambio,
/// para que el acorde nuevo entre antes de que el viejo se apague (sin valle de volumen).
/// Devuelve las notas en orden canónico (inicio, tono): así el orden de inserción en la pista no
/// depende de cuándo se cerró cada nota, y el prefijo queda idéntico entre dos duraciones.
func ligar(_ bloques: [Bloque], solape: Double = 0) -> [NotaLigada] {
    struct Abierta {
        let tono: Int
        let inicio: Double
        let posicion: Int
        let voces: Int
    }
    var abiertas: [Abierta] = []
    var salida: [NotaLigada] = []
    var finAnterior = -1.0
    func cerrar(_ a: Abierta, _ t: Double) {
        if t - a.inicio > 1e-4 {
            salida.append(NotaLigada(inicio: a.inicio, fin: t, tono: a.tono, posicion: a.posicion, voces: a.voces))
        }
    }
    for b in bloques {
        if b.inicio > finAnterior + 1e-6 {
            for a in abiertas { cerrar(a, finAnterior) }
            abiertas.removeAll()
        }
        var quedan: [Abierta] = []
        for a in abiertas {
            if b.notas.contains(a.tono) { quedan.append(a) } else { cerrar(a, b.inicio + solape) }
        }
        abiertas = quedan
        for (k, n) in b.notas.enumerated() where !abiertas.contains(where: { $0.tono == n }) {
            abiertas.append(Abierta(tono: n, inicio: b.inicio, posicion: k, voces: b.notas.count))
        }
        finAnterior = b.fin
    }
    for a in abiertas { cerrar(a, finAnterior) }
    salida.sort { ($0.inicio, $0.tono) < ($1.inicio, $1.tono) }
    return salida
}

/// Como `ligar`, pero una nota común no se sostiene más de `largoMaximo` segundos: en el primer
/// cambio de bloque después de ese largo se vuelve a tocar (la vieja se suelta `solape` después,
/// como un cambio de arco). Sirve para las cuerdas grabadas: su bucle dura unos 4 s y una nota
/// ligada durante medio minuto lo repetiría muchas veces.
func ligarConLimite(_ bloques: [Bloque], solape: Double, largoMaximo: Double) -> [NotaLigada] {
    struct Abierta {
        let tono: Int
        let inicio: Double
        let posicion: Int
        let voces: Int
    }
    var abiertas: [Abierta] = []
    var salida: [NotaLigada] = []
    var finAnterior = -1.0
    func cerrar(_ a: Abierta, _ t: Double) {
        if t - a.inicio > 1e-4 {
            salida.append(NotaLigada(inicio: a.inicio, fin: t, tono: a.tono, posicion: a.posicion, voces: a.voces))
        }
    }
    for b in bloques {
        if b.inicio > finAnterior + 1e-6 {
            for a in abiertas { cerrar(a, finAnterior) }
            abiertas.removeAll()
        }
        var quedan: [Abierta] = []
        for a in abiertas {
            if b.notas.contains(a.tono) && b.inicio - a.inicio < largoMaximo - 1e-6 {
                quedan.append(a)
            } else {
                cerrar(a, b.inicio + solape)
            }
        }
        abiertas = quedan
        for (k, n) in b.notas.enumerated() where !abiertas.contains(where: { $0.tono == n }) {
            abiertas.append(Abierta(tono: n, inicio: b.inicio, posicion: k, voces: b.notas.count))
        }
        finAnterior = b.fin
    }
    for a in abiertas { cerrar(a, finAnterior) }
    salida.sort { ($0.inicio, $0.tono) < ($1.inicio, $1.tono) }
    return salida
}
