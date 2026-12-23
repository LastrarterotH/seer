import Foundation

private let rutaBuildSh: URL = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build.sh")

func pruebasBienvenida() {
    prueba("bienvenida: la frase y los tiempos son los acordados") {
        try igual(Bienvenida.frase, "Ve lo que haces. Muestra lo que sabes.")
        try igual(Bienvenida.entrada, 0.35)
        try igual(Bienvenida.visible, 5.0)
        try igual(Bienvenida.salida, 0.3)
        try igual(Bienvenida.escalaEntrada, 0.97)
        try igual(Bienvenida.escalaSalida, 0.98)
    }

    prueba("bienvenida: el brillo pasa dos veces, a los 0,5 s y a los 3,0 s, durante 1,3 s") {
        try igual(Bienvenida.brilloDuracion, 1.3)
        try igual(Bienvenida.brillos, [0.5, 3.0])
        try esperar(Bienvenida.progresoBrillo(en: 0.4) == nil, "antes del primero")
        try cerca(Bienvenida.progresoBrillo(en: 0.5) ?? -1, 0, 1e-9)
        try cerca(Bienvenida.progresoBrillo(en: 0.5 + 0.65) ?? -1, 0.5, 1e-9)
        try esperar(Bienvenida.progresoBrillo(en: 2.0) == nil, "entre los dos")
        try cerca(Bienvenida.progresoBrillo(en: 3.0 + 1.3 * 0.25) ?? -1, 0.25, 1e-9)
        try esperar(Bienvenida.progresoBrillo(en: 4.4) == nil, "después del segundo")
        // El último brillo termina antes de que la ventana se vaya.
        try esperar(Bienvenida.brillos.last! + Bienvenida.brilloDuracion < Bienvenida.entrada + Bienvenida.visible, "el brillo llega al cierre")
    }

    prueba("créditos de Seer: textos exactos, con los nombres y sin raya") {
        try igual(CreditosSeer.autoria, "Seer se escribió desde cero, sin ingeniería inversa de ningún otro programa. Dirección del software: Luis Lastra. Desarrollo: Claude (Anthropic).")
        try igual(CreditosSeer.direccion, "Dirección: Luis Lastra")
        try igual(CreditosSeer.desarrollo, "Desarrollo: Claude (Anthropic)")
        for t in [CreditosSeer.autoria, CreditosSeer.direccion, CreditosSeer.desarrollo] {
            try esperar(!t.contains("\u{2014}"), "lleva raya: \(t)")
        }
        for q in ["Luis Lastra", "Claude (Anthropic)", "desde cero", "ingeniería inversa"] {
            try esperar(CreditosSeer.autoria.contains(q), "la autoría no dice \"\(q)\"")
        }
        try esperar(CreditosSeer.direccion.contains("Luis Lastra"), "la dirección no nombra a Luis")
        try esperar(CreditosSeer.desarrollo.contains("Claude (Anthropic)"), "el desarrollo no nombra a Claude")
    }

    prueba("versión 1.5.2 y la de build.sh coincide con Marca.version") {
        try igual(Marca.version, "1.5.2")
        let texto = try String(contentsOf: rutaBuildSh, encoding: .utf8)
        let clave = "<key>CFBundleShortVersionString</key><string>"
        guard let r = texto.range(of: clave), let fin = texto[r.upperBound...].firstIndex(of: "<")
        else { throw Falla(description: "build.sh no trae CFBundleShortVersionString") }
        try igual(String(texto[r.upperBound..<fin]), Marca.version)
    }
}
