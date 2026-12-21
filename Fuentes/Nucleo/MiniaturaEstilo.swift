import Foundation
import CoreGraphics
import CoreImage

/// La miniatura de un estilo guardado: la dibuja el propio `Motor` (lo que se ve es lo que sale) sobre un material
/// sintético armado en memoria. Es una función pura: no guarda nada y se puede llamar desde cualquier hilo.
enum MiniaturaEstilo {
    /// 92 × 58 pt a 2x.
    static let ancho = 184, alto = 116

    private static let pantallaPuntos = CGSize(width: 240, height: 150)

    /// El estilo dibujado por el Motor sobre el material sintético de la decisión 22; nil si el Motor no se pudo armar.
    static func imagen(_ e: Estilo, carpeta: URL) -> CGImage? {
        let ancho = Double(Self.ancho), alto = Double(Self.alto)
        // La miniatura es apaisada: un estilo de redes se muestra en 16:9 (el recorte vertical no cabría).
        var e = e
        if e.proporcion.recortaLaGrabacion { e.proporcion = .dieciseisNovenos }
        let eventos = Eventos(anchoPixeles: Int(pantallaPuntos.width), altoPixeles: Int(pantallaPuntos.height), escala: 1,
                              duracion: 1, pantallaInicio: 0, camaraInicio: 0,
                              muestras: [MuestraMouse(t: 0, x: 120, y: 63, forma: .flecha)], clics: [])
        let proyecto = Proyecto(estilo: e, zooms: [],
                                camara: [BloqueCamara(inicio: 0, fin: 1, posicion: .esquina(.inferiorDerecha))],
                                salida: Salida(ancho: Self.ancho, alto: Self.alto, fps: 30, codec: .h264))
        guard let motor = try? Motor(proyecto: proyecto, eventos: eventos, carpeta: carpeta, cacheFondo: false) else { return nil }
        let cuadro = motor.cuadro(en: 0.5, pantalla: pantalla(), camara: camara())
        return Motor.imagen(cuadro, en: CGRect(x: 0, y: 0, width: ancho, height: alto))
    }

    /// Una pantalla clara de 240 × 150 con la barra superior (el 12 % del alto) un tono más oscura.
    private static func pantalla() -> CIImage {
        let completa = CGRect(origin: .zero, size: pantallaPuntos)
        let barra = CGRect(x: 0, y: pantallaPuntos.height * 0.88, width: pantallaPuntos.width, height: pantallaPuntos.height * 0.12)
        let cuerpo = CIImage(color: CIColor(red: 0xF6 / 255.0, green: 0xF7 / 255.0, blue: 0xFA / 255.0)).cropped(to: completa)
        return CIImage(color: CIColor(red: 0xE3 / 255.0, green: 0xE5 / 255.0, blue: 0xEA / 255.0)).cropped(to: barra)
            .composited(over: cuerpo)
    }

    /// La cámara: un cuadro gris de 640 × 480.
    private static func camara() -> CIImage {
        CIImage(color: CIColor(red: 0.55, green: 0.55, blue: 0.55)).cropped(to: CGRect(x: 0, y: 0, width: 640, height: 480))
    }
}

private func bajarPrimeraLetra(_ s: String) -> String { s.prefix(1).lowercased() + s.dropFirst() }

/// "<fondo> · <familia>[ <variante>] · cámara <forma>" (decisión 23). La variante, con la primera letra en minúscula,
/// solo en las familias Tecnomante, Aula y Señales.
func resumenEstilo(_ e: Estilo) -> String {
    let fondo: String
    switch e.fondo {
    case .degradado: fondo = L("Degradado")
    case .color(let c): fondo = L("Color \(hexDesdeRGBA(c))")
    case .imagen: fondo = L("Imagen")
    case .galeria(let id):
        let nombre = nombreGaleria(id)
        fondo = nombre.isEmpty ? L("Galería") : nombre
    }
    let familia = CatalogoCursores.familia(e.cursor.nombre)
    var cursor = familia.nombre
    if ["tecnomante", "aula", "senales"].contains(familia.id) {
        let dibujo = CatalogoCursores.dibujo(familia: familia.id, variante: e.cursor.variante, forma: .flecha, siemprePuntero: false)
        cursor += " " + bajarPrimeraLetra(dibujo.nombre)
    }
    let forma = e.camara.forma.nombre.lowercased()
    return L("\(fondo) · \(cursor) · cámara \(forma)")
}
