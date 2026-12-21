import SwiftUI
import AppKit

/// Un color de la paleta del editor, a la vez como `CGColor` (para lo que se pinta a mano) y como `Color` (SwiftUI).
struct ColorEditor {
    let cg: CGColor
    var color: Color { Color(cgColor: cg) }
    var ns: NSColor { NSColor(cgColor: cg) ?? .black }

    init(_ hex: UInt32, alfa: CGFloat = 1) {
        cg = CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                     blue: CGFloat(hex & 0xFF) / 255, alpha: alfa)
    }

    /// El mismo color con otro alfa (por ejemplo, el acento al 10 %).
    func alfa(_ a: CGFloat) -> ColorEditor { ColorEditor(cg.copy(alpha: a) ?? cg) }

    private init(_ cg: CGColor) { self.cg = cg }
}

/// Todos los colores del editor, en su versión clara (maqueta `docs/editor/maquetas/editor.html`, `html[data-tema=claro]`).
/// También los de las barras que llenan el plan 3B, para que la paleta viva en un solo lugar.
enum PaletaEditor {
    static let ventana = ColorEditor(0xFFFFFF)
    static let mesa = ColorEditor(0xF5F5F7)
    static let texto = ColorEditor(0x111113)
    static let gris = ColorEditor(0x6E6E73)
    /// Las banderitas de marcador de la regla.
    static let marcador = ColorEditor(0xE5281F)
    static let gris2 = ColorEditor(0xA1A1A6)
    static let linea = ColorEditor(0xE5E5EA)
    static let suave = ColorEditor(0xF5F5F7)
    static let hover = ColorEditor(0xEFEFF2)
    static let acento = ColorEditor(0x2F6BFF)
    static let acentoSuave = acento.alfa(0.10)
    static let carril = ColorEditor(0xFBFBFC)
    static let velo = ColorEditor(0xF6F6F8, alfa: 0.82)
    static let rayado = ColorEditor(0x111113, alfa: 0.16)
    static let marca = ColorEditor(0x111113, alfa: 0.22)
    /// La pista apagada del interruptor de las cabeceras (`.sw` de la maqueta) y la sombra de su perilla.
    static let interruptorApagado = ColorEditor(0xD6D6DB)
    static let sombraPerilla = ColorEditor(0x000000, alfa: 0.2)
    /// Los deslizadores del panel de estilos (`.desl` de la maqueta de estilos): el riel, la perilla blanca, su filete de
    /// medio punto y su sombra.
    static let riel = ColorEditor(0xDCDCE1)
    static let perilla = ColorEditor(0xFFFFFF)
    static let filetePerilla = ColorEditor(0x000000, alfa: 0.3)
    static let sombraPerillaDeslizador = ColorEditor(0x000000, alfa: 0.28)
    /// El velo de la vista previa fuera del recuadro del zoom elegido.
    static let veloRecuadro = ColorEditor(0x080A14, alfa: 0.45)
    /// La silueta de la cámara mientras se arrastra: filete blanco y relleno blanco al 25 %.
    static let fileteSilueta = ColorEditor(0xFFFFFF)
    /// El contorno oscuro de 1 pt por fuera y por dentro del filete, para que la silueta se lea también sobre fondos claros.
    static let contornoSilueta = ColorEditor(0x111113, alfa: 0.7)
    static let rellenoSilueta = ColorEditor(0xFFFFFF, alfa: 0.25)
    /// La galería de la pestaña Fondo (`.mf` de la maqueta de estilos): el filete de medio punto de cada miniatura, el
    /// círculo oscuro de la estrella, la estrella de contorno y la de un favorito.
    static let fileteMiniatura = ColorEditor(0x000000, alfa: 0.18)
    static let fondoEstrella = ColorEditor(0x111113, alfa: 0.55)
    static let contornoEstrella = ColorEditor(0xFFFFFF)
    static let estrellaFavorito = ColorEditor(0xFFD23F)
    /// Degradado, Color e Imagen: el filete de una muestra y de la muestra de un campo de color, el del cuadro de
    /// saturación y brillo y de la barra de tono, la sombra de la perilla del cuadro y el borde punteado de la zona para
    /// soltar una imagen.
    static let fileteMuestra = ColorEditor(0x000000, alfa: 0.14)
    static let fileteSelector = ColorEditor(0x000000, alfa: 0.2)
    static let sombraPerillaColor = ColorEditor(0x000000, alfa: 0.35)
    static let bordeSoltar = ColorEditor(0xD4D4DA)
    /// La miniatura de un estilo guardado (`.esti canvas`): el filete de medio punto por fuera.
    static let fileteEstilo = ColorEditor(0x000000, alfa: 0.15)

    /// Tonos de la raya de cada cabecera (`--t-cont`, `--t-audio`, `--t-zoom`, `--t-cam`).
    enum Tono {
        static let contenido = ColorEditor(0xA9B4CB)
        static let audio = ColorEditor(0x5FAFA8)
        static let zoom = ColorEditor(0x9B91E3)
        static let camara = ColorEditor(0xD2AC66)
        static let tapar = ColorEditor(0xD98FA3)
        static let subtitulos = ColorEditor(0x8FB3D9)
    }

    /// Bloques de Contenido: fondo, línea, texto y la pastilla de velocidad.
    enum Contenido {
        static let f = ColorEditor(0xE8ECF4)
        static let l = ColorEditor(0xB3BDD2)
        static let t = ColorEditor(0x2F3D5C)
        static let pill = ColorEditor(0x2F3D5C)
        static let pillT = ColorEditor(0xFFFFFF)
    }

    /// Carriles de Audio: fondo, onda, línea, texto, la zona de un tramo (la onda al 10 %) y la pastilla de su volumen.
    enum Audio {
        static let f = ColorEditor(0xE7F2F0)
        static let w = ColorEditor(0x2A8781)
        static let l = ColorEditor(0x2A8781)
        static let t = ColorEditor(0x1C5F5A)
        static let zona = w.alfa(0.10)
        static let pill = ColorEditor(0x1C5F5A)
        static let pillT = ColorEditor(0xFFFFFF)
    }

    /// La pista de Música: fondo, onda (más clara que las de Voz y Apps: aquí manda la línea), la línea del volumen pedido, la
    /// zona que se aparta del volumen normal y la pastilla de un tramo.
    enum Musica {
        static let f = ColorEditor(0xE7F2F0)
        static let w = ColorEditor(0x9CCBC6)
        static let l = ColorEditor(0x1C5F5A)
        static let zona = ColorEditor(0xD3E8E4)
        static let pill = ColorEditor(0x1C5F5A)
        static let pillT = ColorEditor(0xFFFFFF)
    }

    enum Zoom {
        static let f = ColorEditor(0xECE9FB)
        static let l = ColorEditor(0xA79EE6)
        static let t = ColorEditor(0x3E3199)
    }

    /// Las tapas: el bloque en su barra y la zona sobre la vista previa (relleno, filete y su contorno, que la separa de un
    /// fondo blanco o negro).
    /// Bloques de Subtítulos: fondo, línea y texto (azul claro).
    enum Subtitulos {
        static let f = ColorEditor(0xEAF1FA)
        static let l = ColorEditor(0xA9C3E2)
        static let t = ColorEditor(0x2C4E73)
    }

    enum Tapar {
        static let f = ColorEditor(0xFBE9EE)
        static let l = ColorEditor(0xE2A3B4)
        static let t = ColorEditor(0x8C2C4A)
        static let zona = ColorEditor(0xD6456E, alfa: 0.16)
        static let filete = ColorEditor(0xD6456E)
        static let contorno = ColorEditor(0xFFFFFF, alfa: 0.9)
    }

    enum Camara {
        static let f = ColorEditor(0xF6EDDB)
        static let l = ColorEditor(0xD8B676)
        static let t = ColorEditor(0x6B4A10)
    }
}
