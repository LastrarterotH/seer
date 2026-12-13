// Contratos comunes: efectos estéreo y parámetros automatizables con rampas.

import Foundation

/// Un efecto estéreo que procesa bloques en el lugar.
protocol Efecto: AnyObject {
    /// Reserva memoria y calcula coeficientes. Se llama una vez antes de renderizar.
    func preparar()
    /// Procesa `n` cuadros en el lugar. `t0` = segundo del primer cuadro del bloque.
    func procesar(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int, _ t0: Double)
    /// Latencia en cuadros que agrega el efecto (el motor la compensa en el máster).
    var latencia: Int { get }
    /// Parámetros automatizables del efecto.
    var parametros: [Parametro] { get }
}

extension Efecto {
    var latencia: Int { 0 }
    var parametros: [Parametro] { [] }
}

/// Valor automatizable con rampas. Regla: en cada instante manda la última rampa que ya empezó;
/// después de terminar, la rampa sostiene su valor final. Así, agregar rampas en el final de la
/// pieza nunca cambia lo que sonaba antes (prefijo estable).
final class Parametro {
    enum Curva {
        case lineal
        /// Curva en S (suave al empezar y al terminar).
        case suave
        /// Interpolación geométrica (para frecuencias; ambos valores > 0).
        case exponencial
    }

    private struct Rampa {
        var t0: Double
        var t1: Double
        var desde: Double?
        var hasta: Double
        var curva: Curva
        var orden: Int
    }

    /// Valor antes de la primera rampa.
    var valor: Double
    private var rampas: [Rampa] = []
    private var cursor = 0
    private var ultimoT = -Double.infinity
    private var preparado = false

    init(_ valor: Double) {
        self.valor = valor
    }

    /// Rampa de `t0` a `t1` (segundos) hasta el valor `hasta`. Si `desde` es nil, parte del valor
    /// que tenía el parámetro en `t0`.
    func rampa(_ t0: Double, _ t1: Double, hasta: Double, desde: Double? = nil, curva: Curva = .suave) {
        rampas.append(Rampa(t0: t0, t1: max(t0, t1), desde: desde, hasta: hasta, curva: curva, orden: rampas.count))
        preparado = false
    }

    /// Cambio a un valor en el instante t, con una rampa corta de 20 ms (sin clic).
    func fijar(_ t: Double, _ v: Double) {
        rampa(t, t + 0.02, hasta: v)
    }

    /// Ordena y resuelve los puntos de partida. Lo llama el motor antes de renderizar.
    func preparar() {
        if preparado { return }
        rampas.sort { ($0.t0, $0.orden) < ($1.t0, $1.orden) }
        for k in 0..<rampas.count where rampas[k].desde == nil {
            rampas[k].desde = k == 0 ? valor : Parametro.evaluar(rampas[k - 1], rampas[k].t0)
        }
        cursor = 0
        ultimoT = -Double.infinity
        preparado = true
    }

    private static func evaluar(_ r: Rampa, _ t: Double) -> Double {
        let a = r.desde ?? r.hasta
        if t >= r.t1 || r.t1 <= r.t0 { return r.hasta }
        if t <= r.t0 { return a }
        var u = (t - r.t0) / (r.t1 - r.t0)
        switch r.curva {
        case .lineal:
            return a + (r.hasta - a) * u
        case .suave:
            u = u * u * (3 - 2 * u)
            return a + (r.hasta - a) * u
        case .exponencial:
            if a > 0 && r.hasta > 0 { return a * pow(r.hasta / a, u) }
            return a + (r.hasta - a) * u
        }
    }

    /// Valor en el instante t (acceso en orden creciente de t; si retrocede, vuelve a buscar).
    func valor(en t: Double) -> Double {
        if !preparado { preparar() }
        if rampas.isEmpty { return valor }
        if t < ultimoT { cursor = 0 }
        ultimoT = t
        while cursor + 1 < rampas.count && rampas[cursor + 1].t0 <= t { cursor += 1 }
        if rampas[cursor].t0 > t { return valor }
        return Parametro.evaluar(rampas[cursor], t)
    }

    /// ¿Tiene rampas?
    var automatizado: Bool { !rampas.isEmpty }
}
