// El plan compás por compás, en texto. El escritor CAF y la línea de comandos de la prueba de
// concepto viven en herramientas/musica/cli: el módulo no escribe archivos ni lee argumentos.

import Foundation

// MARK: - Plan en texto

enum EscritorPlan {
    /// El texto que la prueba de concepto escribía con `--plan`.
    static func texto(_ pieza: Pieza) -> String {
        var t = ""
        let f2 = { (x: Double) in String(format: "%.2f", x) }
        let f3 = { (x: Double) in String(format: "%.3f", x) }
        t += "# Plan de \(pieza.nombre) · semilla \(pieza.semilla) · \(f3(Double(pieza.cuadros) / FRECUENCIA_MUESTREO)) s (\(pieza.cuadros) cuadros a 48 kHz)\n"
        guard let plan = pieza.plan else {
            t += "# (sin plan de forma)\n"
            for p in pieza.pistas { t += "# \(p.nombre): \(p.cantidadDeNotas) notas\n" }
            return t
        }
        let ti = plan.tiempo
        t += "# Tempo \(String(format: "%.1f", ti.bpm)) BPM · compás de \(ti.pulsosPorCompas) pulsos (\(f3(ti.segundosPorCompas)) s) · swing \(f2(ti.swing))"
        if ti.swingCorcheas != 0.5 { t += " · swing de corcheas \(f2(ti.swingCorcheas))" }
        t += "\n"
        if let ton = plan.tonalidad { t += "# Tonalidad: \(ton.nombre)\n" }
        var forma = ""
        for s in plan.secciones where s.compases > 0 {
            forma += "\(s.seccion.nombre)(\(s.compases)\(s.compases < s.seccion.compases ? "/\(s.seccion.compases)" : "")) "
        }
        t += "# Forma: \(forma.isEmpty ? "(solo final)" : forma)\n"
        let ppc = Double(ti.pulsosPorCompas)
        let golpeCompas = Int((plan.golpeFinalPulso / ppc + 1e-9).rounded(.down))
        let golpePulso = plan.golpeFinalPulso - Double(golpeCompas) * ppc + 1
        t += "# Cadencia desde el compás \(plan.compasCadencia) (\(f3(plan.inicioCadencia)) s) · golpe final en el compás \(golpeCompas), pulso \(String(format: "%.0f", golpePulso)) (\(f3(plan.golpeFinal)) s) · cola \(f2(plan.cola)) s · fundido desde \(f3(plan.inicioFundido)) s\n"
        for n in plan.notas { t += "# \(n)\n" }
        t += "#\n# compás | inicio (s) | sección | rol | acordes | instrumentos activos (notas · velocidad media)\n"

        // estadísticas por compás y pista (en orden de creación de las pistas)
        let nC = plan.compases.count
        let spc = ti.segundosPorCompas
        var cuentas = [[Int]](repeating: [Int](repeating: 0, count: pieza.pistas.count), count: nC)
        var sumas = [[Double]](repeating: [Double](repeating: 0, count: pieza.pistas.count), count: nC)
        for (k, p) in pieza.pistas.enumerated() {
            for (ini, vel) in p.resumenNotas {
                let c = min(nC - 1, max(0, Int(floor((ini + 0.03) / spc))))
                cuentas[c][k] += 1
                sumas[c][k] += vel
            }
        }
        for c in plan.compases {
            let sec = c.rol == .normal ? "\(c.seccion.nombre) \(c.compasEnSeccion + 1)/\(c.seccion.compases)" : "(fin)"
            var acs: [String] = []
            for s in c.segmentos {
                var a = s.acorde.descripcion
                let rel = s.inicioPulso - c.inicioPulso
                if rel > 1e-6 { a += " @\(String(format: "%.1f", rel + 1))" }
                if s.rol != c.rol && s.rol != .normal { a += " [\(s.rol.rawValue)]" }
                acs.append(a)
            }
            var inst: [String] = []
            for (k, p) in pieza.pistas.enumerated() {
                if p.instrumento.esGenerador {
                    let medio = c.inicio + spc * 0.5
                    if p.volumen.valor(en: medio) > -80 { inst.append(p.nombre) }
                } else if cuentas[c.indice][k] > 0 {
                    let v = sumas[c.indice][k] / Double(cuentas[c.indice][k])
                    inst.append("\(p.nombre) \(cuentas[c.indice][k]) · \(f2(v))")
                }
            }
            let linea = String(format: "%4d | %8.3f | ", c.indice, c.inicio) + sec + " | " + c.rol.rawValue
                + (c.contieneGolpeFinal ? " (golpe final)" : "") + " | " + acs.joined(separator: " → ") + " | "
                + inst.joined(separator: ", ")
            t += linea + "\n"
        }
        if let anexo = plan.anexo { t += anexo() }
        return t
    }
}
