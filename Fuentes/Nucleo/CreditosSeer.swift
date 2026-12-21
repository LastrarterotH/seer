import Foundation

/// La autoría de Seer: la que muestra "Acerca de Seer" y la bienvenida.
enum CreditosSeer {
    static let autoria = L("Seer se escribió desde cero, sin ingeniería inversa de ningún otro programa. Dirección del software: Luis Lastra. Desarrollo: Claude (Anthropic).")
    static let direccion = L("Dirección: Luis Lastra")
    static let desarrollo = L("Desarrollo: Claude (Anthropic)")
}

/// La ventana de bienvenida al abrir la app: tiempos en segundos, la frase y el brillo que cruza la tarjeta.
enum Bienvenida {
    static let entrada = 0.35
    static let visible = 5.0
    static let salida = 0.3
    static let escalaEntrada = 0.97
    static let escalaSalida = 0.98
    static let frase = L("Ve lo que haces. Muestra lo que sabes.")
    /// Cuánto tarda el brillo en cruzar la tarjeta, y cuándo empieza cada pasada (segundos desde que aparece).
    static let brilloDuracion = 1.3
    static let brillos = [0.5, 3.0]
    /// Inclinación de la banda respecto de la vertical.
    static let brilloGrados = 28.0

    /// Avance (0 a 1) del brillo `t` segundos después de aparecer; `nil` si ninguna pasada está en curso.
    static func progresoBrillo(en t: Double) -> Double? {
        for inicio in brillos {
            let u = (t - inicio) / brilloDuracion
            if u >= 0 && u <= 1 { return u }
        }
        return nil
    }
}
