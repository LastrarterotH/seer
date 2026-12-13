import Foundation

// Pruebas del medidor BS.1770 (`Sonoridad.swift`): señales generadas aquí, sin el motor de música.

/// Seno de 997 Hz a 48 kHz, con la amplitud de cada tramo (segundos, amplitud), en los dos canales.
private func senoPorTramos(_ tramos: [(Double, Float)]) -> [Float] {
    var salida: [Float] = []
    var n = 0
    for (segundos, amplitud) in tramos {
        let cuadros = Int((segundos * 48_000).rounded())
        for _ in 0..<cuadros {
            salida.append(amplitud * Float(sin(2 * Double.pi * 997 * Double(n) / 48_000)))
            n += 1
        }
    }
    return salida
}

/// Pasa la señal por un medidor de dos canales iguales, en bloques de 4096 cuadros como el motor.
private func medir(_ senal: [Float]) -> MedidorSonoridad {
    var medidor = MedidorSonoridad(canales: 2)
    senal.withUnsafeBufferPointer { p in
        let base = p.baseAddress!
        var i = 0
        while i < senal.count {
            let k = min(4096, senal.count - i)
            medidor.agregar([base + i, base + i], cuadros: k)
            i += k
        }
    }
    return medidor
}

func pruebasSonoridad() {
    prueba("sonoridad: seno de 997 Hz a −20 dBFS mide −20 LUFS") {
        let m = medir(senoPorTramos([(10, 0.1)]))
        guard let i = m.integrada else { throw Falla(description: "la integrada dio nil") }
        try cerca(i, -20, 0.1)
        try igual(m.energias10ms.count, 1000)
    }

    prueba("sonoridad: compuertas") {
        let conSilencio = medir(senoPorTramos([(10, 0.1), (10, 0)]))
        guard let a = conSilencio.integrada else { throw Falla(description: "con silencio dio nil") }
        try cerca(a, -20, 0.1)
        // La compuerta relativa (−10 LU) saca los bloques de −40.
        let conBajo = medir(senoPorTramos([(10, 0.1), (10, 0.01)]))
        guard let b = conBajo.integrada else { throw Falla(description: "con el tramo bajo dio nil") }
        try cerca(b, -20, 0.2)
        // Nada sobre −70 LUFS: no hay sonoridad.
        try esperar(medir(senoPorTramos([(5, 0)])).integrada == nil, "el silencio debe dar nil")
        try esperar(medir(senoPorTramos([(5, 0.0001)])).integrada == nil, "−80 dBFS debe dar nil")
    }

    prueba("sonoridad: desde energías igual que en directo") {
        let m = medir(senoPorTramos([(3, 0.05), (4, 0.2), (2, 0), (5, 0.02), (3, 0.1)]))
        guard let directo = m.integrada, let desde = sonoridadIntegrada(energias10ms: m.energias10ms) else {
            throw Falla(description: "alguna integrada dio nil")
        }
        try cerca(desde, directo, 0.01)
    }

    prueba("sonoridad: nivel en un byte") {
        var x = -120.0
        while x <= 7 {
            try cerca(dbDeByte(nivelEnByte(x)), x, 0.25)
            x += 0.01
        }
        try igual(nivelEnByte(-200), 0)
        try igual(nivelEnByte(20), 255)
        try igual(nivelEnByte(-.infinity), 0)
    }
}
