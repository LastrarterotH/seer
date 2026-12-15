// Vocabulario del estilo "Épico electrónico": acordes, escaleras del arpegio, voicings del colchón, raíces del bajo
// y patrones, reescritos desde la música A del tráiler de Seer. Todo va en Re menor, con el La mayor de la menor
// armónica como dominante.

import Foundation

enum VocabularioEpico {
    // MARK: - Acordes

    static let tonalidad = Tonalidad(tonica: 2, escala: .menor)
    /// Re m, Si♭, Fa, Sol m, La y Si♭maj7, con su grado en Re menor.
    static let reMenor = tonalidad.grado(1, .menor)
    static let siBemol = tonalidad.grado(6, .mayor)
    static let fa = tonalidad.grado(3, .mayor)
    static let solMenor = tonalidad.grado(4, .menor)
    /// El V mayor: el Do♯ de la menor armónica le da al La su tirón hacia la tónica.
    static let la = tonalidad.grado(5, .mayor)
    static let siBemolMaj7 = tonalidad.grado(6, .maj7)

    // MARK: - Alturas

    /// Intervalos de la escalera del arpegio desde la raíz, según la calidad del acorde.
    private static func intervalosEscalera(_ a: Acorde) -> [Int] {
        switch a.tipo {
        case .menor: return [0, 3, 7, 12, 15, 19, 24, 27]
        case .maj7: return [0, 4, 7, 11, 12, 16, 19, 23]
        default: return [0, 4, 7, 12, 16, 19, 24, 28]
        }
    }

    /// Escalera del arpegio: ocho notas desde la raíz, que cae entre Sol2 y Fa♯3 (43 a 54). Va una octava más abajo
    /// que la del tráiler para que el arpegio deje libre la banda de la voz.
    static func escalera(_ a: Acorde) -> [Int] {
        let raiz = 43 + Nota.clase(a.raiz - 7)
        return intervalosEscalera(a).map { raiz + $0 }
    }

    /// Voicing del colchón: las notas del acorde entre Re3 y Do♯4 (50 a 61) más la raíz una octava arriba; con
    /// `grave`, también la raíz entre Re2 y Do♯3 (el bajón y el final).
    static func colchon(_ a: Acorde, grave: Bool = false) -> [Int] {
        let intervalos: [Int]
        switch a.tipo {
        case .menor: intervalos = [0, 3, 7]
        case .maj7: intervalos = [0, 4, 7, 11]
        default: intervalos = [0, 4, 7]
        }
        var notas = intervalos.map { 50 + Nota.clase(a.raiz + $0 - 2) }.sorted()
        notas.append(50 + Nota.clase(a.raiz - 2) + 12)
        if grave { notas.insert(38 + Nota.clase(a.raiz - 2), at: 0) }
        return notas
    }

    /// Raíz del bajo entre Sol1 y Fa♯2 (31 a 42): Re 38, Si♭ 34, Fa 41, Sol 31 y La 33, como en el tráiler.
    static func raizBajo(_ a: Acorde) -> Int { 31 + Nota.clase(a.raiz - 7) }

    // MARK: - Patrones

    /// Figuras del arpegio: el índice en la escalera de cada semicorchea del compás. `pupila` abre la pieza, `p1` a
    /// `p4` van con las secciones A a D y `subida` es la reconstrucción que lleva al golpe.
    enum Patron { case pupila, p1, p2, p3, p4, subida }

    static func figura(_ p: Patron) -> [Int] {
        switch p {
        case .pupila: return [0, 2, 1, 3, 2, 4, 3, 5, 0, 2, 1, 3, 2, 4, 3, 5]
        case .p1: return [0, 2, 1, 3, 2, 4, 3, 5, 3, 2, 4, 3, 1, 2, 0, 1]
        case .p2: return [0, 2, 1, 3, 2, 4, 3, 5, 4, 6, 5, 3, 4, 2, 3, 1]
        case .p3: return [0, 1, 2, 1, 3, 2, 1, 2, 0, 1, 2, 1, 3, 2, 4, 2]
        case .p4: return [2, 4, 3, 5, 4, 6, 5, 7, 5, 7, 6, 4, 5, 3, 4, 2]
        case .subida: return [0, 2, 1, 3, 2, 4, 3, 5, 4, 6, 5, 7, 6, 7, 6, 7]
        }
    }

    /// Acentos del bajo pulsante en las 16 semicorcheas (3 + 3 + 2, dos veces).
    static let ACENTOS: [Bool] = [true, false, false, true, false, false, true, false,
                                  true, false, false, true, false, false, true, false]

    /// Saltos del bajo sobre la raíz (semitonos) en cada semicorchea, según el patrón de la sección.
    static func octavasBajo(_ p: Patron) -> [Int] {
        switch p {
        case .p1: return [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 7, 12]
        case .p2: return [0, 0, 12, 0, 0, 12, 0, 0, 0, 0, 12, 0, 0, 12, 7, 12]
        case .p4: return [0, 0, 12, 0, 0, 12, 0, 12, 0, 0, 12, 0, 0, 12, 7, 12]
        default: return [Int](repeating: 0, count: 16)
        }
    }

    /// Corte base del arpegio por patrón (Hz, antes de la escala del estilo): la sección C es la más cerrada.
    static func corteArpegio(_ p: Patron) -> Double {
        switch p {
        case .p1: return 2300
        case .p2: return 3000
        case .p3: return 1700
        case .p4: return 3800
        default: return 2000
        }
    }

    /// Figura en corcheas del arpegio del bajón, sobre la escalera de Si♭maj7.
    static let FIGURA_BAJON = [0, 2, 1, 3, 2, 4, 3, 1]
}
