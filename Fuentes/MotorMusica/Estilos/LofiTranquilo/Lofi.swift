// Estilo "Lo-fi tranquilo": armonía, forma y patrones.
// Todo lo de este archivo es puro: depende solo de la semilla, del número de sección y del
// número de compás, nunca de la duración. Así el comienzo de la pieza no cambia si el video
// se recorta (prefijo estable): main.swift solo usa la duración para la cadencia y el final.

import Foundation

// MARK: - Armonía

/// Acordes del estilo en una tonalidad mayor.
struct ArmoniaLofi {
    let ton: Tonalidad
    let I, I69, Isobre3, ii, iii, IV, iv, V13s, V9s, V13, vi: Acorde

    init(_ ton: Tonalidad) {
        self.ton = ton
        I = ton.grado(1, .maj9)
        I69 = ton.grado(1, .seisNueve)
        Isobre3 = ton.grado(1, .maj9, sobreGrado: 3)
        ii = ton.grado(2, .m9)
        iii = ton.grado(3, .m7)
        IV = ton.grado(4, .maj9)
        iv = ton.grado(4, .m9)
        V13s = ton.grado(5, .sus13)
        V9s = ton.grado(5, .sus9)
        V13 = ton.grado(5, .dom13)
        vi = ton.grado(6, .m9)
    }
}

/// Ciclos armónicos elegidos por la semilla.
struct CiclosLofi {
    /// Ciclo A (4 compases).
    let a: [AcordeEnCiclo]
    /// A': ocho compases, el ciclo A y luego el ciclo A con una sustitución.
    let aPrima: [AcordeEnCiclo]
    /// Ciclo B (4 compases) y el B de las rondas impares.
    let b: [AcordeEnCiclo]
    let b2: [AcordeEnCiclo]
    /// Intro de 2 compases: el final del ciclo A, que lleva a su primer acorde.
    let intro: [AcordeEnCiclo]
    /// Acorde final: Imaj9 o I6/9.
    let final: Acorde
    let descripcion: [String]

    init(_ h: ArmoniaLofi, semilla: UInt64) {
        var az = Azar(semilla: semilla).derivar("armonia")
        func c(_ x: Acorde, _ p: Double = 4) -> AcordeEnCiclo { AcordeEnCiclo(x, p) }
        // Ciclos A: cada uno con sus sustituciones posibles para la segunda mitad de A'.
        let opcionesA: [([AcordeEnCiclo], [(Int, AcordeEnCiclo)])] = [
            ([c(h.I), c(h.vi), c(h.ii), c(h.V13s)],
             [(1, c(h.iii)), (2, c(h.IV)), (3, c(h.V13)), (0, c(h.Isobre3))]),
            ([c(h.ii), c(h.V13), c(h.I), c(h.I69)],
             [(1, c(h.V13s)), (3, c(h.vi))]),
            ([c(h.I), c(h.iii), c(h.IV), c(h.ii, 2), c(h.V13s, 2)],
             [(1, c(h.Isobre3)), (1, c(h.vi)), (4, c(h.V13, 2))]),
            ([c(h.I), c(h.vi), c(h.IV), c(h.ii, 2), c(h.V9s, 2)],
             [(2, c(h.iv)), (1, c(h.iii)), (4, c(h.V13, 2))]),
        ]
        // Ciclos B: empiezan en el IV y terminan en movimiento (vi9 o V9sus4), para contrastar con A
        // y no quedarse dos compases en la tónica justo antes de volver a A.
        let opcionesB: [[AcordeEnCiclo]] = [
            [c(h.IV), c(h.iii), c(h.vi), c(h.V9s)],
            [c(h.IV), c(h.iv), c(h.I), c(h.vi)],
            [c(h.IV), c(h.V9s), c(h.iii), c(h.vi)],
            [c(h.IV), c(h.iv), c(h.iii), c(h.vi, 2), c(h.V9s, 2)],
        ]
        let ia = az.indiceConPesos([1.2, 0.9, 1.0, 1.0])
        let (cicloA, sustituciones) = opcionesA[ia]
        let ib = az.entero(0, opcionesB.count - 1)
        let ib2 = (ib + az.entero(1, opcionesB.count - 1)) % opcionesB.count
        let (pos, nuevo) = az.elegir(sustituciones)
        var segundo = cicloA
        segundo[pos] = nuevo
        a = cicloA
        aPrima = cicloA + segundo
        b = opcionesB[ib]
        b2 = opcionesB[ib2]
        // intro: los acordes de los dos últimos compases del ciclo A
        var cola: [AcordeEnCiclo] = []
        var pulsos = 0.0
        for x in cicloA.reversed() where pulsos < 8 - 1e-9 {
            cola.insert(x, at: 0)
            pulsos += x.pulsos
        }
        intro = cola
        final = az.prob(0.6) ? h.I : h.I69
        func texto(_ ciclo: [AcordeEnCiclo]) -> String {
            ciclo.map { $0.pulsos == 4 ? $0.acorde.romano : "\($0.acorde.romano)(\(Int($0.pulsos)))" }
                .joined(separator: " | ")
        }
        descripcion = [
            "Ciclo A: " + texto(a),
            "A' (segunda vuelta): " + texto(segundo),
            "Ciclo B: " + texto(b) + " · B' (rondas impares): " + texto(b2),
            "Intro: " + texto(intro) + " · cadencia ii9 → V13sus4 → " + final.romano,
        ]
    }
}

// MARK: - Forma

enum TipoSeccionLofi: Int {
    case intro = 0, a, aPrima, b
}

/// Una sección con todas sus decisiones (puras: semilla e índice).
struct SeccionLofi {
    let indice: Int
    let tipo: TipoSeccionLofi
    /// Vuelta de la forma: A A' B es una ronda.
    let ronda: Int
    let nombre: String
    let compases: Int
    let ciclo: [AcordeEnCiclo]
    /// Semicorchea del segundo bombo: "y" del 2 (6) o "y" del 3 (10).
    let segundoBombo: Double
    /// La batería se detiene en los pulsos 3 y 4 del último compás (respiro antes de B).
    let parada: Bool
    /// Dos notas fantasma de caja al final del último compás.
    let redoble: Bool
    /// Compás de la sección (0...7) con la figura de vibráfono, solo en B.
    let compasVibrafono: Int?

    var paraPlanificador: Seccion {
        let dens: Double
        switch tipo {
        case .intro: dens = 0.3
        case .a: dens = 1
        case .aPrima: dens = 1.15
        case .b: dens = 1.1
        }
        return Seccion(nombre: nombre, compases: compases, ciclo: ciclo, densidad: dens, variante: tipo.rawValue,
                       esIntro: tipo == .intro)
    }
}

/// Forma del lo-fi: Intro(2), luego rondas de A(8) A'(8) B(8). Función pura del índice.
struct FormaLofi {
    let semilla: UInt64
    let ciclos: CiclosLofi
    static let compasesIntro = 2
    static let compasesSeccion = 8

    func seccion(_ i: Int) -> SeccionLofi {
        var az = Azar(semilla: semilla).derivar("seccion", i)
        if i == 0 {
            return SeccionLofi(indice: 0, tipo: .intro, ronda: 0, nombre: "Intro", compases: FormaLofi.compasesIntro,
                               ciclo: ciclos.intro, segundoBombo: 6, parada: false, redoble: false,
                               compasVibrafono: nil)
        }
        let k = i - 1
        let ronda = k / 3
        let tipo: TipoSeccionLofi = [.a, .aPrima, .b][k % 3]
        let segundo: Double = az.prob(0.6) ? 6 : 10
        switch tipo {
        case .a:
            return SeccionLofi(indice: i, tipo: .a, ronda: ronda, nombre: "A", compases: FormaLofi.compasesSeccion,
                               ciclo: ciclos.a, segundoBombo: segundo, parada: false, redoble: az.prob(0.3),
                               compasVibrafono: nil)
        case .aPrima:
            return SeccionLofi(indice: i, tipo: .aPrima, ronda: ronda, nombre: "A'",
                               compases: FormaLofi.compasesSeccion, ciclo: ciclos.aPrima, segundoBombo: segundo,
                               parada: az.prob(0.5), redoble: false, compasVibrafono: nil)
        default:
            let impar = ronda % 2 == 1
            let vib: Int? = az.prob(0.75) ? az.elegir([2, 6]) : nil
            return SeccionLofi(indice: i, tipo: .b, ronda: ronda, nombre: impar ? "B'" : "B",
                               compases: FormaLofi.compasesSeccion, ciclo: impar ? ciclos.b2 : ciclos.b,
                               segundoBombo: segundo, parada: false, redoble: az.prob(0.6), compasVibrafono: vib)
        }
    }

    /// (sección, compás dentro de la sección) de un compás de la pieza, según la forma.
    func ubicar(_ compas: Int) -> (seccion: Int, compasEnSeccion: Int) {
        if compas < FormaLofi.compasesIntro { return (0, compas) }
        let r = compas - FormaLofi.compasesIntro
        return (1 + r / FormaLofi.compasesSeccion, r % FormaLofi.compasesSeccion)
    }

    /// Acordes de la forma que suenan en un compás: (pulso dentro del compás, acorde), el primero en 0.
    func acordes(compas: Int) -> [(pulso: Double, acorde: Acorde)] {
        let (i, k) = ubicar(compas)
        let ciclo = seccion(i).ciclo
        let total = ciclo.reduce(0) { $0 + $1.pulsos }
        let ini = (Double(k) * 4).truncatingRemainder(dividingBy: total)
        var lista: [(Double, Acorde)] = []
        var p = 0.0
        var j = 0
        // recorre el ciclo (dos vueltas alcanzan) y toma lo que cae en [ini, ini + 4)
        while p < ini + 4 - 1e-9 && j < ciclo.count * 3 {
            let x = ciclo[j % ciclo.count]
            let fin = p + x.pulsos
            if fin > ini + 1e-9 {
                lista.append((max(0, p - ini), x.acorde))
            }
            p = fin
            j += 1
        }
        return lista
    }

    /// Primer acorde (el del pulso 1) de un compás según la forma.
    func primerAcorde(compas: Int) -> Acorde { acordes(compas: compas)[0].acorde }
    /// Último acorde que suena en un compás según la forma.
    func ultimoAcorde(compas: Int) -> Acorde { acordes(compas: compas).last!.acorde }
}

// MARK: - Patrones

/// Un golpe de acorde del piano: semicorchea (0...15), largo en semicorcheas, velocidad.
/// `siguiente` = toca el acorde que viene (anticipación).
struct GolpePiano {
    var semi: Double
    var largo: Double
    var vel: Double
    var siguiente: Bool = false
}

/// Qué nota toca el bajo.
enum FuncionBajo {
    case raiz, quinta, octava
    /// raíz del acorde que empieza en el pulso 3 (compases de dos acordes)
    case raizSegundo
    /// aproximación a la raíz del acorde siguiente
    case aproximacion
}

struct NotaBajo {
    var semi: Double
    var funcion: FuncionBajo
    var largo: Double
    var vel: Double
}

/// Golpe de batería: 0 bombo, 1 caja, 2 charles.
struct GolpeBateria {
    var pieza: Int
    var semi: Double
    var vel: Double
    var color: Double = 0.1
}

enum PatronesLofi {
    /// Piano, compás de un acorde, tranquilos (intro y A).
    static let pianoTranquilo: [[GolpePiano]] = [
        [GolpePiano(semi: 0, largo: 7, vel: 0.56), GolpePiano(semi: 7, largo: 9, vel: 0.45)],
        [GolpePiano(semi: 0, largo: 10, vel: 0.55), GolpePiano(semi: 10, largo: 6, vel: 0.43)],
        [GolpePiano(semi: 0, largo: 15, vel: 0.55)],
        [GolpePiano(semi: 2, largo: 9, vel: 0.53), GolpePiano(semi: 11, largo: 5, vel: 0.43)],
    ]
    /// Piano, compás de un acorde, algo más sincopados (A' y B).
    static let pianoVivo: [[GolpePiano]] = [
        [GolpePiano(semi: 0, largo: 6, vel: 0.55), GolpePiano(semi: 6, largo: 4, vel: 0.42),
         GolpePiano(semi: 10, largo: 6, vel: 0.45)],
        [GolpePiano(semi: 3, largo: 7, vel: 0.52), GolpePiano(semi: 10, largo: 6, vel: 0.44)],
        [GolpePiano(semi: 0, largo: 3, vel: 0.53), GolpePiano(semi: 3, largo: 8, vel: 0.46),
         GolpePiano(semi: 14, largo: 2, vel: 0.38)],
        [GolpePiano(semi: 2, largo: 6, vel: 0.52), GolpePiano(semi: 8, largo: 3, vel: 0.40),
         GolpePiano(semi: 11, largo: 5, vel: 0.45)],
    ]
    /// Piano, compás con dos acordes (2 pulsos cada uno); `siguiente` adelanta el segundo.
    static let pianoDosAcordes: [[GolpePiano]] = [
        [GolpePiano(semi: 0, largo: 7, vel: 0.55), GolpePiano(semi: 8, largo: 8, vel: 0.50)],
        [GolpePiano(semi: 0, largo: 6, vel: 0.55), GolpePiano(semi: 7, largo: 9, vel: 0.50, siguiente: true)],
        [GolpePiano(semi: 2, largo: 4, vel: 0.53), GolpePiano(semi: 6, largo: 10, vel: 0.50, siguiente: true)],
    ]

    /// Bajo, compás de un acorde.
    static let bajoUno: [[NotaBajo]] = [
        [NotaBajo(semi: 0, funcion: .raiz, largo: 9.5, vel: 0.78), NotaBajo(semi: 10, funcion: .quinta, largo: 5, vel: 0.55)],
        [NotaBajo(semi: 0, funcion: .raiz, largo: 13, vel: 0.78), NotaBajo(semi: 14, funcion: .aproximacion, largo: 1.8, vel: 0.52)],
        [NotaBajo(semi: 0, funcion: .raiz, largo: 5.5, vel: 0.78), NotaBajo(semi: 6, funcion: .raiz, largo: 3.5, vel: 0.56),
         NotaBajo(semi: 12, funcion: .quinta, largo: 3.5, vel: 0.52)],
        [NotaBajo(semi: 0, funcion: .raiz, largo: 15, vel: 0.80)],
    ]
    /// Bajo, compás de dos acordes.
    static let bajoDos: [[NotaBajo]] = [
        [NotaBajo(semi: 0, funcion: .raiz, largo: 7.5, vel: 0.78), NotaBajo(semi: 8, funcion: .raizSegundo, largo: 7.5, vel: 0.72)],
        [NotaBajo(semi: 0, funcion: .raiz, largo: 5.5, vel: 0.78), NotaBajo(semi: 6, funcion: .quinta, largo: 1.8, vel: 0.5),
         NotaBajo(semi: 8, funcion: .raizSegundo, largo: 7.5, vel: 0.72)],
    ]
}

// MARK: - Decisiones por compás (puras)

/// Decide los patrones de cada compás de la forma, de izquierda a derecha. No conoce la duración:
/// la cadencia (que depende de ella) se escribe aparte en main.swift.
struct ArregloLofi {
    let semilla: UInt64
    let forma: FormaLofi
    let h: ArmoniaLofi

    private func az(_ clave: String, _ i: Int) -> Azar { Azar(semilla: semilla).derivar(clave, i) }

    /// Factor de fraseo: el primer compás de cada ciclo de 4 algo más fuerte, el último más suave.
    func fraseo(_ compasEnSeccion: Int) -> Double { [1.0, 0.96, 0.98, 0.93][compasEnSeccion % 4] }

    /// Patrón base de una frase de 4 compases (la figura que el pianista repite en esa frase).
    private func basePiano(_ s: SeccionLofi, _ frase: Int, dosAcordes: Bool) -> Int {
        var a = Azar(semilla: semilla).derivar("piano-frase", s.indice, frase)
        if dosAcordes { return 100 + a.entero(0, PatronesLofi.pianoDosAcordes.count - 1) }
        let pVivo: Double
        switch s.tipo {
        case .intro: pVivo = 0
        case .a: pVivo = 0.25
        case .aPrima: pVivo = 0.6
        case .b: pVivo = 0.5
        }
        if a.prob(pVivo) { return 10 + a.entero(0, PatronesLofi.pianoVivo.count - 1) }
        return a.entero(0, PatronesLofi.pianoTranquilo.count - 1)
    }

    private func golpes(_ patron: Int) -> [GolpePiano] {
        if patron >= 100 { return PatronesLofi.pianoDosAcordes[patron - 100] }
        if patron >= 10 { return PatronesLofi.pianoVivo[patron - 10] }
        return PatronesLofi.pianoTranquilo[patron]
    }

    /// Golpes del piano en un compás y si anticipa el compás siguiente. Cada frase de 4 compases
    /// tiene una figura base que se repite, con variaciones ocasionales (como comping de verdad).
    /// `anteriorAnticipo`: el compás anterior ya tocó el acorde de este (se omite la primera mitad).
    func piano(compas b: Int, anteriorAnticipo: Bool) -> (golpes: [GolpePiano], anticipa: Bool, patron: Int) {
        var a = az("piano", b)
        let (i, k) = forma.ubicar(b)
        let s = forma.seccion(i)
        let dos = forma.acordes(compas: b).count > 1
        var patron = basePiano(s, k / 4, dosAcordes: dos)
        if s.tipo == .intro && k == 0 {
            patron = 1                                   // entrada: el 1 largo y un golpe suave en el "y" del 3
        } else {
            let pVariacion: Double = s.tipo == .intro ? 0 : (k % 4 == 3 ? 0.45 : 0.22)
            if a.prob(pVariacion) {
                if dos {
                    patron = 100 + (patron - 100 + a.entero(1, PatronesLofi.pianoDosAcordes.count - 1))
                        % PatronesLofi.pianoDosAcordes.count
                } else if patron >= 10 {
                    patron = a.prob(0.5) ? a.entero(0, PatronesLofi.pianoTranquilo.count - 1)
                        : 10 + (patron - 10 + a.entero(1, PatronesLofi.pianoVivo.count - 1)) % PatronesLofi.pianoVivo.count
                } else {
                    patron = a.prob(0.5) ? 10 + a.entero(0, PatronesLofi.pianoVivo.count - 1)
                        : (patron + a.entero(1, PatronesLofi.pianoTranquilo.count - 1)) % PatronesLofi.pianoTranquilo.count
                }
            }
        }
        var golpes = golpes(patron)
        // fraseo y sección
        let fs = fraseo(k) * (s.tipo == .intro ? 0.9 : 1.0)
        for j in 0..<golpes.count { golpes[j].vel *= fs }
        // el acorde ya sonaba desde el compás anterior (anticipado y sostenido hasta el pulso 3):
        // la primera mitad no se toca; si no queda nada, un golpe suave en el "y" del 3
        if anteriorAnticipo {
            golpes.removeAll { $0.semi < 8 }
            if golpes.isEmpty { golpes = [GolpePiano(semi: 10, largo: 6, vel: 0.43 * fs)] }
        }
        // anticipación al compás siguiente: solo si el siguiente empieza en el ii9, el mismo acorde con
        // que empieza la cadencia, así el comienzo no depende de dónde caiga el final. El acorde
        // anticipado se sostiene la primera mitad del compás siguiente (lo mismo que dura el ii9 de
        // la cadencia).
        var anticipa = false
        let siguiente = forma.primerAcorde(compas: b + 1)
        if siguiente == h.ii && forma.ultimoAcorde(compas: b) != h.ii && a.prob(0.55) {
            anticipa = true
            let semi: Double = a.prob(0.4) ? 15 : 14
            golpes.removeAll { $0.semi >= semi - 1 }
            for j in 0..<golpes.count where golpes[j].semi + golpes[j].largo > semi - 0.5 {
                golpes[j].largo = max(1.5, semi - 0.5 - golpes[j].semi)
            }
            golpes.append(GolpePiano(semi: semi, largo: 16 - semi + 7.6, vel: 0.5 * fs, siguiente: true))
        }
        return (golpes, anticipa, patron)
    }

    /// Notas del bajo en un compás (vacío en la intro). La aproximación al compás siguiente solo
    /// apunta al ii9 (igual que la cadencia); si no, toca la octava o la quinta del acorde actual.
    func bajo(compas b: Int) -> [NotaBajo] {
        var a = az("bajo", b)
        let (i, k) = forma.ubicar(b)
        let s = forma.seccion(i)
        if s.tipo == .intro { return [] }
        let acs = forma.acordes(compas: b)
        var notas: [NotaBajo]
        var fr = Azar(semilla: semilla).derivar("bajo-frase", i, k / 4)
        if acs.count > 1 {
            let base = fr.prob(s.tipo == .a ? 0.3 : 0.5) ? 1 : 0
            notas = PatronesLofi.bajoDos[a.prob(0.25) ? 1 - base : base]
        } else if i == 1 && k == 0 {
            notas = PatronesLofi.bajoUno[3]          // entrada: una redonda que asienta, sin golpe
            notas[0].vel = 0.68
        } else {
            let pesos: [Double]
            switch s.tipo {
            case .a: pesos = [1.0, 1.0, 0.4, 0.8]
            default: pesos = [1.0, 1.1, 0.8, 0.4]
            }
            let base = fr.indiceConPesos(pesos)
            notas = PatronesLofi.bajoUno[a.prob(0.3) ? a.indiceConPesos(pesos) : base]
        }
        let f = fraseo(k)
        for j in 0..<notas.count {
            notas[j].vel *= f
            if notas[j].funcion == .aproximacion {
                let siguiente = forma.primerAcorde(compas: b + 1)
                if !(siguiente == h.ii && forma.ultimoAcorde(compas: b) != h.ii) {
                    notas[j].funcion = a.prob(0.6) ? .octava : .quinta
                }
            }
        }
        return notas
    }

    /// Golpes de batería de un compás (vacío en la intro).
    func bateria(compas b: Int) -> [GolpeBateria] {
        var a = az("bateria", b)
        let (i, k) = forma.ubicar(b)
        let s = forma.seccion(i)
        if s.tipo == .intro { return [] }
        var g: [GolpeBateria] = []
        // el primer compás de la batería entra más bajo: el groove llega sin un golpe de volumen
        let entrada = (i == 1 && k == 0) ? 0.75 : 1.0
        let ultimo = k == s.compases - 1
        let parar = ultimo && s.parada
        // bombo
        g.append(GolpeBateria(pieza: 0, semi: 0, vel: 0.80 * entrada))
        if !(parar && s.segundoBombo >= 8) {
            g.append(GolpeBateria(pieza: 0, semi: s.segundoBombo, vel: 0.60 * entrada))
        }
        let pExtra: Double = s.tipo == .a ? 0.12 : 0.25
        if !parar && a.prob(pExtra) {
            g.append(GolpeBateria(pieza: 0, semi: a.prob(0.5) ? 11 : 15, vel: 0.42))
        }
        // caja (escobilla) en el 2 y el 4, con fantasmas
        g.append(GolpeBateria(pieza: 1, semi: 4, vel: 0.60 * entrada))
        if !parar { g.append(GolpeBateria(pieza: 1, semi: 12, vel: 0.63 * entrada)) }
        let pFantasma: Double = s.tipo == .a ? 0.15 : 0.3
        if !parar && a.prob(pFantasma) {
            g.append(GolpeBateria(pieza: 1, semi: a.elegir([7.0, 9.0, 15.0]), vel: a.rango(0.13, 0.19)))
        }
        if ultimo && s.redoble {
            g.append(GolpeBateria(pieza: 1, semi: 14, vel: 0.17))
            g.append(GolpeBateria(pieza: 1, semi: 15, vel: 0.23))
        }
        // charles en corcheas con swing, fantasmas en semicorcheas y alguno abierto en B
        let pSemis: Double
        switch s.tipo {
        case .a: pSemis = 0.18
        case .aPrima: pSemis = 0.26
        default: pSemis = 0.38
        }
        for n in 0..<8 {
            let semi = Double(n * 2)
            if a.prob(0.04) { continue }
            var vel = n % 2 == 0 ? 0.40 : 0.28
            if n % 4 == 0 { vel += 0.03 }
            var color = 0.1
            if s.tipo == .b && n == 7 && a.prob(0.3) {
                color = 0.6
                vel = 0.27
            }
            if parar && n >= 4 { vel *= 0.6 }
            g.append(GolpeBateria(pieza: 2, semi: semi, vel: vel * entrada, color: color))
        }
        for n in 0..<8 where a.prob(pSemis) {
            g.append(GolpeBateria(pieza: 2, semi: Double(n * 2 + 1), vel: a.rango(0.11, 0.17)))
        }
        return g
    }

    /// Figura de vibráfono (3 a 5 notas) en un compás de B, o vacío.
    func vibrafono(compas b: Int) -> [(semi: Double, nota: Int, vel: Double, largo: Double)] {
        let (i, k) = forma.ubicar(b)
        let s = forma.seccion(i)
        guard s.tipo == .b, let cv = s.compasVibrafono, cv == k else { return [] }
        var a = az("vibrafono", b)
        let acorde = forma.acordes(compas: b)[0].acorde
        let notas = acorde.notas(en: 69...84)
        if notas.count < 3 { return [] }
        let n = a.entero(3, 5)
        // empieza arriba y baja por notas del acorde (a veces vuelve a subir al final)
        var idx = a.entero(max(2, notas.count - 3), notas.count - 1)
        var r: [(Double, Int, Double, Double)] = []
        let ritmos: [[Double]] = [[6, 9, 12, 14, 15], [4, 7, 10, 12, 14], [6, 8, 11, 14, 15]]
        let ritmo = a.elegir(ritmos)
        for j in 0..<n {
            let v = 0.36 - 0.025 * Double(j)
            r.append((ritmo[j], notas[idx], v, 1.1))
            if j == n - 2 && a.prob(0.35) { idx = min(notas.count - 1, idx + 1) } else { idx = max(0, idx - 1) }
        }
        return r
    }
}
