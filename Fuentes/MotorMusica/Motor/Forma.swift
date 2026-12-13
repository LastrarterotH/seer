// Planificador de forma y largo.
// La forma se genera de izquierda a derecha desde la semilla, sin mirar la duración.
// La duración solo decide dónde cae el golpe del acorde final y, antes de él,
// dónde empieza la cadencia (siempre en una barra de compás).

import Foundation

/// Papel de un tramo de la pieza.
enum Rol: String {
    case normal      // la sección en curso
    case cadencia    // los compases que llevan a la tónica (reemplazan a la sección)
    case final       // el acorde final que suena y se apaga
}

/// Un acorde con su duración en pulsos, dentro de un ciclo armónico.
struct AcordeEnCiclo {
    var acorde: Acorde
    var pulsos: Double
    init(_ acorde: Acorde, _ pulsos: Double) {
        self.acorde = acorde
        self.pulsos = pulsos
    }
}

/// Una sección de la forma (la crea el estilo).
struct Seccion {
    /// Nombre corto: "Intro", "A", "A'", "B".
    var nombre: String
    /// Largo en compases.
    var compases: Int
    /// Ciclo armónico que se repite a lo largo de la sección.
    var ciclo: [AcordeEnCiclo]
    /// Libre para el estilo (por ejemplo, cuántos instrumentos o qué tan vivo).
    var densidad: Double
    /// Libre para el estilo (por ejemplo, qué patrón usar).
    var variante: Int
    /// Marca de introducción (el estilo decide qué significa).
    var esIntro: Bool

    init(nombre: String, compases: Int, ciclo: [AcordeEnCiclo], densidad: Double = 1, variante: Int = 0,
         esIntro: Bool = false) {
        self.nombre = nombre
        self.compases = compases
        self.ciclo = ciclo
        self.densidad = densidad
        self.variante = variante
        self.esIntro = esIntro
    }
}

/// Cómo termina la pieza.
struct ReglasDeFinal {
    /// Acordes de la cadencia, en orden, con su duración en pulsos (por ejemplo ii9 2 + V13sus4 2).
    /// La cadencia empieza siempre en una barra de compás; si sobra espacio, el primer acorde se alarga;
    /// si la pieza es muy corta, se quitan acordes por la izquierda.
    var cadencia: [AcordeEnCiclo]
    /// Acorde del golpe final (la tónica).
    var acordeFinal: Acorde
    /// Cola mínima en segundos desde el golpe final hasta el último cuadro.
    var colaMinima: Double
    /// Dónde puede caer el golpe final, en pulsos: un compás (4) o medio compás (2).
    var granularidad: Double
    /// Duración del fundido de seguridad al final, en segundos.
    var fundido: Double

    init(cadencia: [AcordeEnCiclo], acordeFinal: Acorde, colaMinima: Double = 2.5, granularidad: Double = 4,
         fundido: Double = 1.5) {
        self.cadencia = cadencia
        self.acordeFinal = acordeFinal
        self.colaMinima = colaMinima
        self.granularidad = granularidad
        self.fundido = fundido
    }
}

/// Un acorde ubicado en la pieza (pulsos globales desde el inicio).
struct SegmentoAcorde {
    let indice: Int
    let acorde: Acorde
    let inicioPulso: Double
    let pulsos: Double
    let rol: Rol
    /// Índice en `plan.secciones` de la sección a la que pertenece (en cadencia y final: la última).
    let seccion: Int
    var finPulso: Double { inicioPulso + pulsos }
}

/// Una sección ya ubicada en la pieza.
struct SeccionEnPlan {
    let indice: Int
    let seccion: Seccion
    let compasInicio: Int
    /// Compases que realmente suenan (la cadencia puede cortar la última).
    let compases: Int
}

/// Un compás del plan.
struct CompasPlan {
    let indice: Int
    let inicioPulso: Double
    /// Inicio en segundos (sin swing).
    let inicio: Double
    /// .normal si todo el compás es de la sección; .cadencia si empieza dentro de la cadencia;
    /// .final si empieza en o después del golpe final.
    let rol: Rol
    /// ¿El golpe final cae dentro de este compás? (con granularidad de medio compás puede caer en el pulso 3)
    let contieneGolpeFinal: Bool
    /// Sección en curso (en cadencia y final, la última que sonó).
    let seccion: Seccion
    let indiceSeccion: Int
    /// Compás dentro de la sección (0 = primero).
    let compasEnSeccion: Int
    /// Acordes que suenan en este compás (segmentos completos, pueden empezar antes o terminar después).
    let segmentos: [SegmentoAcorde]
}

final class Plan {
    let tiempo: Tiempo
    let segundos: Double
    let cuadros: Int
    let tonalidad: Tonalidad?
    let secciones: [SeccionEnPlan]
    let segmentos: [SegmentoAcorde]
    let compases: [CompasPlan]
    /// Pulso global del golpe del acorde final.
    let golpeFinalPulso: Double
    /// Pulso global donde empieza la cadencia (barra de compás).
    let inicioCadenciaPulso: Double
    /// Fundido final en segundos.
    let fundido: Double
    /// Líneas libres que el estilo quiera agregar a la cabecera del plan.
    var notas: [String] = []
    /// Texto que el estilo agrega al final del plan; se arma solo cuando se pide el texto.
    var anexo: (() -> String)? = nil

    init(tiempo: Tiempo, segundos: Double, cuadros: Int, tonalidad: Tonalidad?, secciones: [SeccionEnPlan],
         segmentos: [SegmentoAcorde], compases: [CompasPlan], golpeFinalPulso: Double,
         inicioCadenciaPulso: Double, fundido: Double) {
        self.tiempo = tiempo
        self.segundos = segundos
        self.cuadros = cuadros
        self.tonalidad = tonalidad
        self.secciones = secciones
        self.segmentos = segmentos
        self.compases = compases
        self.golpeFinalPulso = golpeFinalPulso
        self.inicioCadenciaPulso = inicioCadenciaPulso
        self.fundido = fundido
    }

    /// Segundo del golpe final (sin swing).
    var golpeFinal: Double { tiempo.segundosRecto(pulsos: golpeFinalPulso) }
    /// Segundo donde empieza la cadencia.
    var inicioCadencia: Double { tiempo.segundosRecto(pulsos: inicioCadenciaPulso) }
    /// Segundos desde el golpe final hasta el último cuadro.
    var cola: Double { segundos - golpeFinal }
    /// Segundo donde empieza el fundido de seguridad.
    var inicioFundido: Double { max(0, segundos - fundido) }
    /// Compás donde empieza la cadencia.
    var compasCadencia: Int { Int((inicioCadenciaPulso / Double(tiempo.pulsosPorCompas)).rounded(.down)) }
    /// Compás que contiene el golpe final.
    var compasGolpeFinal: Int { Int((golpeFinalPulso / Double(tiempo.pulsosPorCompas) + 1e-9).rounded(.down)) }

    /// Segmento de acorde que suena en un pulso global.
    func segmento(enPulso p: Double) -> SegmentoAcorde {
        var lo = 0, hi = segmentos.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if segmentos[mid].inicioPulso <= p + 1e-9 { lo = mid } else { hi = mid - 1 }
        }
        return segmentos[lo]
    }

    func acorde(enPulso p: Double) -> Acorde { segmento(enPulso: p).acorde }
    func rol(enPulso p: Double) -> Rol { segmento(enPulso: p).rol }

    /// Segmento siguiente a uno dado (o nil si es el último).
    func siguiente(a s: SegmentoAcorde) -> SegmentoAcorde? {
        s.indice + 1 < segmentos.count ? segmentos[s.indice + 1] : nil
    }
}

enum Planificador {
    /// Arma el plan. `forma(indice, anterior, &azar)` devuelve la sección número `indice`;
    /// no debe mirar la duración (así el comienzo no cambia si el video se recorta).
    /// Lanza `estiloMalArmado` si la forma devuelve una sección sin compases o sin acordes.
    static func planear(semilla: UInt64, segundos: Double, tiempo: Tiempo, final reglas: ReglasDeFinal,
                        tonalidad: Tonalidad? = nil,
                        forma: (_ indice: Int, _ anterior: Seccion?, _ azar: inout Azar) -> Seccion) throws -> Plan {
        let ppc = Double(tiempo.pulsosPorCompas)
        let spp = tiempo.segundosPorPulso
        let cuadros = Int((segundos * FRECUENCIA_MUESTREO).rounded())
        let dur = Double(cuadros) / FRECUENCIA_MUESTREO
        let totalPulsos = dur / spp
        let g = max(0.25, reglas.granularidad)

        // Golpe final: el último punto de la grilla que deja al menos la cola mínima.
        var golpe = floor((dur - reglas.colaMinima) / spp / g + 1e-9) * g
        if golpe < 0 { golpe = 0 }

        // Cadencia: empieza en la barra de compás que deja lugar a todos sus acordes.
        var cad = reglas.cadencia.filter { $0.pulsos > 0 }
        let cadPulsos = cad.reduce(0) { $0 + $1.pulsos }
        var inicioCad = floor((golpe - cadPulsos) / ppc + 1e-9) * ppc
        if inicioCad < 0 { inicioCad = 0 }
        let largoCad = golpe - inicioCad
        if !cad.isEmpty {
            var total = cadPulsos
            if largoCad >= total {
                cad[0].pulsos += largoCad - total
            } else {
                while total > largoCad + 1e-9 && !cad.isEmpty {
                    if total - cad[0].pulsos >= largoCad - 1e-9 {
                        total -= cad[0].pulsos
                        cad.removeFirst()
                    } else {
                        cad[0].pulsos -= total - largoCad
                        total = largoCad
                    }
                }
            }
        }
        let compasCad = Int((inicioCad / ppc).rounded())

        // Secciones, de izquierda a derecha, hasta cubrir el inicio de la cadencia.
        var azarForma = Azar(semilla: semilla).derivar("forma")
        var secciones: [SeccionEnPlan] = []
        var compas = 0
        var anterior: Seccion? = nil
        var i = 0
        repeat {
            let s = forma(i, anterior, &azarForma)
            if s.compases <= 0 { throw ErrorMusica.estiloMalArmado("sección '\(s.nombre)' sin compases") }
            if s.ciclo.isEmpty { throw ErrorMusica.estiloMalArmado("sección '\(s.nombre)' sin ciclo de acordes") }
            let real = max(0, min(s.compases, compasCad - compas))
            secciones.append(SeccionEnPlan(indice: i, seccion: s, compasInicio: compas, compases: real))
            compas += s.compases
            anterior = s
            i += 1
        } while compas < compasCad

        // Segmentos de acordes.
        var segs: [SegmentoAcorde] = []
        func agregar(_ a: Acorde, _ ini: Double, _ p: Double, _ rol: Rol, _ sec: Int) {
            if p <= 1e-9 { return }
            segs.append(SegmentoAcorde(indice: segs.count, acorde: a, inicioPulso: ini, pulsos: p, rol: rol, seccion: sec))
        }
        for s in secciones where s.compases > 0 {
            var p = Double(s.compasInicio) * ppc
            let fin = Double(s.compasInicio + s.compases) * ppc
            var k = 0
            while p < fin - 1e-9 {
                let c = s.seccion.ciclo[k % s.seccion.ciclo.count]
                let d = min(c.pulsos, fin - p)
                agregar(c.acorde, p, d, .normal, s.indice)
                p += c.pulsos
                k += 1
            }
        }
        let ultima = secciones.count - 1
        var p = inicioCad
        for c in cad {
            agregar(c.acorde, p, c.pulsos, .cadencia, ultima)
            p += c.pulsos
        }
        agregar(reglas.acordeFinal, golpe, max(totalPulsos - golpe, 1e-6) + 1e-6, .final, ultima)
        if segs.isEmpty {
            agregar(reglas.acordeFinal, 0, totalPulsos + 1e-6, .final, ultima)
        }

        // Compases.
        let nCompases = max(1, Int(ceil(totalPulsos / ppc - 1e-9)))
        var compases: [CompasPlan] = []
        var cursor = 0
        for b in 0..<nCompases {
            let ini = Double(b) * ppc
            let fin = ini + ppc
            let rol: Rol
            if fin <= inicioCad + 1e-9 { rol = .normal }
            else if ini < golpe - 1e-9 { rol = .cadencia }
            else { rol = .final }
            let contiene = golpe >= ini - 1e-9 && golpe < fin - 1e-9
            var secIdx = ultima
            for s in secciones where s.compases > 0 && b >= s.compasInicio && b < s.compasInicio + s.compases {
                secIdx = s.indice
            }
            while cursor < segs.count - 1 && segs[cursor].finPulso <= ini + 1e-9 { cursor += 1 }
            var lista: [SegmentoAcorde] = []
            var k = cursor
            while k < segs.count && segs[k].inicioPulso < fin - 1e-9 {
                if segs[k].finPulso > ini + 1e-9 { lista.append(segs[k]) }
                k += 1
            }
            let sp = secciones[secIdx]
            compases.append(CompasPlan(indice: b, inicioPulso: ini, inicio: tiempo.segundosRecto(pulsos: ini), rol: rol,
                                       contieneGolpeFinal: contiene, seccion: sp.seccion, indiceSeccion: secIdx,
                                       compasEnSeccion: max(0, b - sp.compasInicio), segmentos: lista))
        }

        return Plan(tiempo: tiempo, segundos: dur, cuadros: cuadros, tonalidad: tonalidad, secciones: secciones,
                    segmentos: segs, compases: compases, golpeFinalPulso: golpe, inicioCadenciaPulso: inicioCad,
                    fundido: reglas.fundido)
    }
}
