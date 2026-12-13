import Foundation

// El núcleo de la galería de la pestaña Fondo (GaleriaFondos.swift): las categorías con sus ayudas, los ids de cada una,
// el nombre de un fondo, la categoría de un id, la que se ve al abrir la pestaña y "Uno al azar".

func pruebasGaleria() {
    prueba("galería: categorías y ayudas") {
        try igual(CategoriaGaleria.allCases, [.favoritos, .aurora, .ondas, .noche])
        try igual(CategoriaGaleria.allCases.map(\.nombre), ["Favoritos", "Aurora", "Ondas", "Noche"])
        try igual(CategoriaGaleria.allCases.map(\.ayuda), [
            "Pasa el mouse por un fondo y toca la estrella para guardarlo aquí.",
            "Degradados de malla luminosos. Seer los dibuja al tamaño del video, sin fotos.",
            "Capas de ondas con profundidad. Seer las dibuja al tamaño del video, sin fotos.",
            "Fondos oscuros con cintas de luz, para que la pantalla resalte.",
        ])
    }

    prueba("galería: ids de cada categoría") {
        try igual(idsGaleria(.aurora, favoritos: []), [
            "aurora:amanecer", "aurora:laguna", "aurora:lavanda", "aurora:citrico",
            "aurora:indigo", "aurora:menta", "aurora:coral", "aurora:glaciar",
        ])
        try igual(idsGaleria(.ondas, favoritos: []).first, "ondas:oceano")
        try igual(idsGaleria(.ondas, favoritos: []).count, 8)
        try igual(idsGaleria(.noche, favoritos: []).first, "noche:seer")
        try igual(idsGaleria(.noche, favoritos: []).count, 8)
        // Las categorías propias no dependen de los favoritos.
        try igual(idsGaleria(.noche, favoritos: ["aurora:indigo"]), idsGaleria(.noche, favoritos: []))
        // Favoritos: en el orden guardado y sin los ids que no existen.
        try igual(idsGaleria(.favoritos, favoritos: ["noche:seer", "mac:Sonoma.heic", "aurora:indigo", "x", "ondas:oceano"]),
                  ["noche:seer", "aurora:indigo", "ondas:oceano"])
        try igual(idsGaleria(.favoritos, favoritos: []), [])
    }

    prueba("galería: nombre") {
        try igual(nombreGaleria("noche:seer"), "Seer")
        try igual(nombreGaleria("aurora:citrico"), "Cítrico")
        try igual(nombreGaleria("ondas:oceano"), "Océano")
        // Un id que no existe no muestra nada (nunca el id crudo).
        try igual(nombreGaleria("aurora:no-existe"), "")
        try igual(nombreGaleria("mac:Sonoma.heic"), "")
    }

    prueba("galería: uno al azar") {
        let ids = idsGaleria(.noche, favoritos: [])
        for fijo in [0.0, 0.125, 0.5, 0.99, 0.999_999] {
            let elegido = fondoAlAzar(entre: ids, actual: "noche:seer", aleatorio: { fijo })
            try esperar(elegido != nil && elegido != "noche:seer", "con \(fijo) dio \(elegido ?? "nil")")
            try esperar(ids.contains(elegido ?? ""), "\(elegido ?? "nil") no es de la categoría")
        }
        // Con el actual de otra categoría, cualquiera de la lista vale; con 0 sale el primero.
        try igual(fondoAlAzar(entre: ids, actual: "aurora:indigo", aleatorio: { 0 }), "noche:seer")
        try igual(fondoAlAzar(entre: ids, actual: nil, aleatorio: { 0.999_999 }), "noche:marea")
        try igual(fondoAlAzar(entre: ["noche:seer"], actual: "noche:seer", aleatorio: { 0.5 }), nil)
        try igual(fondoAlAzar(entre: [], actual: nil, aleatorio: { 0.5 }), nil)
        try igual(fondoAlAzar(entre: [], actual: "noche:seer", aleatorio: { 0.5 }), nil)
    }

    prueba("galería: categoría de un id") {
        try igual(categoriaDe("ondas:rosa"), .ondas)
        try igual(categoriaDe("noche:seer"), .noche)
        try igual(categoriaDe("aurora:indigo"), .aurora)
        try igual(categoriaDe("mac:Sonoma.heic"), nil)
        try igual(categoriaDe("x"), nil)
        try igual(categoriaDe("favoritos:noche:seer"), nil)
    }

    prueba("galería: categoría al abrir la pestaña") {
        let iniciales = BibliotecaFondos.favoritosIniciales
        // La del fondo actual si es de la galería.
        try igual(categoriaInicial(.galeria(id: "noche:seer"), favoritos: iniciales), .noche)
        try igual(categoriaInicial(.galeria(id: "ondas:rosa"), favoritos: []), .ondas)
        // Si no es de la galería (o el id no existe), Favoritos, o Aurora si no hay favoritos.
        let degradado = Fondo.degradado(RGBA(r: 0, g: 0, b: 0, a: 1), RGBA(r: 1, g: 1, b: 1, a: 1), angulo: 135)
        try igual(categoriaInicial(degradado, favoritos: iniciales), .favoritos)
        try igual(categoriaInicial(.galeria(id: "aurora:no-existe"), favoritos: iniciales), .favoritos)
        try igual(categoriaInicial(degradado, favoritos: []), .aurora)
        try igual(categoriaInicial(.color(RGBA(r: 1, g: 0, b: 0, a: 1)), favoritos: ["mac:Sonoma.heic"]), .aurora)
    }
}
