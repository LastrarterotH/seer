import Foundation

// El núcleo de los colores de la pestaña Fondo (Colores.swift): el hexadecimal, el HSV del selector, el degradado que sale
// de un color (la fórmula `desdeColor` de la maqueta), los preajustes, las muestras y los tonos de la maqueta, y cuándo
// sigue valiendo la base de "Desde un color".

func pruebasColores() {
    func hex(_ s: String, linea: Int = #line) throws -> RGBA {
        guard let c = rgbaDesdeHex(s) else { throw Falla(description: "línea \(linea): no pude leer \(s)") }
        return c
    }

    prueba("colores: hexadecimal") {
        let oscuro = RGBA(r: 0x1C/255, g: 0x1C/255, b: 0x22/255, a: 1)
        try igual(rgbaDesdeHex("#1C1C22"), oscuro)
        try igual(rgbaDesdeHex("1c1c22"), oscuro)
        try igual(rgbaDesdeHex("#FFF"), RGBA(r: 1, g: 1, b: 1, a: 1))
        // El campo muestra el "#" aparte: tres o seis cifras sin él también valen.
        try igual(rgbaDesdeHex("fff"), RGBA(r: 1, g: 1, b: 1, a: 1))
        try igual(rgbaDesdeHex("#12345"), nil)
        try igual(rgbaDesdeHex("zzz"), nil)
        try igual(rgbaDesdeHex(""), nil)
        try igual(rgbaDesdeHex("#1C1C2G"), nil)
        try igual(rgbaDesdeHex("##1C1C22"), nil)
        try igual(hexDesdeRGBA(RGBA(r: 0x2B/255, g: 0x1E/255, b: 0x6B/255, a: 1)), "#2B1E6B")
        // Canales redondeados y dentro de 0…255.
        try igual(hexDesdeRGBA(RGBA(r: 1.2, g: -0.1, b: 0.5, a: 1)), "#FF0080")
        try igual(hexDesdeRGBA(RGBA(r: .nan, g: 0, b: 0, a: 1)), "#000000")
    }

    prueba("colores: desde un color como la maqueta") {
        // Calculados con `desdeColor` de la maqueta (estilos.html).
        let casos: [(String, String, String)] = [
            ("#2B1E6B", "#2D4BAE", "#250C32"), ("#E5281F", "#F16596", "#94550A"), ("#14B8A6", "#30EE8D", "#063D60"),
            ("#FFFFFF", "#D1D1D1", "#999999"), ("#0B0B0D", "#464B53", "#1F1C21"),
        ]
        for (base, a, b) in casos {
            let par = desdeColor(try hex(base))
            try igual(hexDesdeRGBA(par.0), a)
            try igual(hexDesdeRGBA(par.1), b)
        }
    }

    prueba("colores: los de la maqueta") {
        try igual(ColoresMaqueta.preajustes.map { "\($0.a) \($0.b) \($0.nombre)" }, [
            "#2B1E6B #0E7C86 Seer", "#FF7E5F #FEB47B Durazno", "#4158D0 #C850C0 Neón suave", "#0F2027 #2C5364 Petróleo",
            "#11998E #38EF7D Brote", "#FC466B #3F5EFB Eléctrico", "#F7971E #FFD200 Sol", "#232526 #414345 Carbón",
        ])
        try igual(ColoresMaqueta.muestras, [
            "#FFFFFF", "#F2F2F5", "#C7CAD1", "#8E8E93", "#3A3A3F", "#1C1C22", "#0B0B0D", "#E5281F",
            "#FF8A3D", "#F5C542", "#34C77B", "#14B8A6", "#2F6BFF", "#5B4BDB", "#A855F7", "#EC4899",
        ])
        // Los tonos de "Desde un color" (`TONOS`).
        try igual(ColoresMaqueta.tonos, ["#E5281F", "#FF8A3D", "#F5C542", "#34C77B", "#14B8A6", "#2F6BFF", "#5B3FD9", "#EC4899"])
    }

    prueba("colores: hsv ida y vuelta") {
        for h in ColoresMaqueta.muestras + ColoresMaqueta.tonos { try igual(hexDesdeRGBA(rgba(hsv(try hex(h)))), h) }
        // El tono va en grados (0…360); saturación y brillo de 0 a 1, como `hexHsv` de la maqueta.
        let oscuro = hsv(try hex("#1C1C22"))
        try cerca(oscuro.h, 240, 1e-9)
        try cerca(oscuro.s, 6.0 / 34, 1e-9)
        try cerca(oscuro.v, 34.0 / 255, 1e-9)
        try igual(hsv(try hex("#00FF00")), HSV(h: 120, s: 1, v: 1))
        try igual(hsv(try hex("#FFFFFF")), HSV(h: 0, s: 0, v: 1))
        // 360 es el mismo rojo que 0.
        try igual(hexDesdeRGBA(rgba(HSV(h: 360, s: 1, v: 1))), "#FF0000")
    }

    prueba("colores: desde un color vale mientras el fondo sea el suyo") {
        let base = try hex("#5B3FD9")
        let (a, b) = desdeColor(base)
        try igual(baseVigente(base, en: .degradado(a, b, angulo: 135)), base)
        try igual(baseVigente(base, en: .degradado(a, b, angulo: 40)), base)        // el ángulo no cuenta
        try igual(baseVigente(base, en: .degradado(b, a, angulo: 135)), nil)        // otro degradado (⇄ o un ⌘Z)
        try igual(baseVigente(base, en: Estilo.porDefecto.fondo), nil)
        try igual(baseVigente(base, en: .color(a)), nil)
        try igual(baseVigente(nil, en: .degradado(a, b, angulo: 135)), nil)
    }
}
