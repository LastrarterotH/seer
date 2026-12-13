import Foundation
import CoreGraphics

/// Cada número del `Estilo` que el motor usa para dibujar, con cómo escribir un valor en la unidad del panel sin el tope
/// del panel (como lo haría un `estilos.json` o un `proyecto.json` editado a mano).
let numerosDelEstilo: [(nombre: String, ajuste: AjusteEstilo, escribir: (inout Estilo, Double) -> Void)] = [
    ("desenfoque", .desenfoque, { $0.desenfoque = $1 / 100 }),
    ("margen (como tamaño de la grabación)", .margen, { $0.margen = (100 - $1) / 200 }),
    ("esquinas", .esquinas, { $0.radioEsquinas = $1 }),
    ("sombra de la pantalla (opacidad y radio)", .sombra, { $0.sombraOpacidad = $1 / 100; $0.sombraRadio = 12 + 0.36 * $1 }),
    ("tamaño de la cámara", .camaraTamano, { $0.camara.tamano = $1 / 100 }),
    ("borde de la cámara", .camaraBorde, { $0.camara.borde = $1 }),
    ("sombra de la cámara", .camaraSombra, { $0.camara.sombra = $1 / 100 }),
    ("tamaño del cursor", .cursorTamano, { $0.cursor.tamano = $1 }),
    ("suavizado del cursor", .cursorSuavizado, { $0.cursor.suavizado = $1 / 100 }),
]

/// Dibuja la miniatura de un estilo con ese número fuera de rango; falla si el motor no se arma o no dibuja.
func dibujarConNumero(_ indice: Int, valor: Double, carpeta: URL) throws {
    var e = Estilo.porDefecto
    e.fondo = .color(RGBA(r: 1, g: 0, b: 0, a: 1))
    numerosDelEstilo[indice].escribir(&e, valor)
    guard let img = MiniaturaEstilo.imagen(e, carpeta: carpeta) else {
        throw Falla(description: "\(numerosDelEstilo[indice].nombre) = \(valor): sin imagen")
    }
    try igual(img.width, MiniaturaEstilo.ancho)
}

func pruebasEstiloAcotado() {
    let carpeta = URL(fileURLWithPath: NSTemporaryDirectory())
    for (i, n) in numerosDelEstilo.enumerated() {
        let r = n.ajuste.rango
        prueba("estilo fuera de rango: \(n.nombre) en 0, negativo y 100 veces el máximo") {
            for v in [0, -r.maximo, -1, r.maximo * 100] { try dibujarConNumero(i, valor: v, carpeta: carpeta) }
        }
    }
    prueba("estilo fuera de rango: un valor dentro del rango dibuja igual que antes") {
        let a = MiniaturaEstilo.imagen(Estilo.porDefecto, carpeta: carpeta)
        var e = Estilo.porDefecto
        e.cursor.tamano = 3          // el tope del panel
        let b = MiniaturaEstilo.imagen(e, carpeta: carpeta)
        var f = Estilo.porDefecto
        f.cursor.tamano = 300        // se acota a ese tope
        let c = MiniaturaEstilo.imagen(f, carpeta: carpeta)
        try esperar(a != nil && b != nil && c != nil, "sin imagen")
        try esperar(b!.dataProvider!.data == c!.dataProvider!.data, "300 no dibuja como el tope 3")
        try esperar(a!.dataProvider!.data != b!.dataProvider!.data, "el tamaño no cambia nada")
    }
    prueba("cursor: el arte con escala 0 o negativa no cae") {
        let d = CatalogoCursores.dibujo(familia: "clasico", variante: "", forma: .flecha, siemprePuntero: false)
        for escala in [0.0, -3, 1e-9] {
            let a = ArteCursor.imagen(d, escala: escala)
            try esperar(a.imagen.width >= 1 && a.imagen.height >= 1, "escala \(escala)")
        }
    }
}
