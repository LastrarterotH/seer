import SwiftUI
import AppKit

/// Colores, letra y medidas del panel en un solo lugar. Valores del CSS de la maqueta
/// (docs/rediseno/maquetas/frame/frame.html): 1 px de la maqueta es 1 pt.
enum Diseno {
    // Colores (:root de la maqueta).
    static let tinta = Color(red: 0x11 / 255, green: 0x11 / 255, blue: 0x13 / 255)
    static let gris = Color(red: 0x6E / 255, green: 0x6E / 255, blue: 0x73 / 255)
    static let gris2 = Color(red: 0xA1 / 255, green: 0xA1 / 255, blue: 0xA6 / 255)
    static let linea = Color(red: 0xE5 / 255, green: 0xE5 / 255, blue: 0xEA / 255)
    static let suave = Color(red: 0xF5 / 255, green: 0xF5 / 255, blue: 0xF7 / 255)
    static let rojo = Color(red: 0xE5 / 255, green: 0x28 / 255, blue: 0x1F / 255)       // solo grabar
    static let rojoAppKit = NSColor(srgbRed: 0xE5 / 255, green: 0x28 / 255, blue: 0x1F / 255, alpha: 1)

    // Tonos de piezas puntuales.
    static let siluetaBorde = Color(red: 0xC7 / 255, green: 0xC7 / 255, blue: 0xCC / 255)
    static let siluetaFondo = Color(red: 0xFA / 255, green: 0xFA / 255, blue: 0xFB / 255)
    static let interruptorApagado = Color(red: 0xD9 / 255, green: 0xD9 / 255, blue: 0xDE / 255)
    static let cajaApp = Color(red: 0xED / 255, green: 0xED / 255, blue: 0xF0 / 255)
    /// Fondo del selector de fuente y de los botones chicos del panel.
    static let botonSuave = cajaApp.opacity(0.75)
    static let cajaAppCerrada = Color(red: 0xD1 / 255, green: 0xD1 / 255, blue: 0xD6 / 255)
    static let campoBorde = Color(red: 0xD1 / 255, green: 0xD1 / 255, blue: 0xD6 / 255)      // .grabador .campo
    static let teclaBorde = Color(red: 0xDC / 255, green: 0xDC / 255, blue: 0xE1 / 255)      // .tecla
    static let glifoApp = Color(red: 0x3A / 255, green: 0x3A / 255, blue: 0x3F / 255)

    // Medidas.
    static let ancho: CGFloat = 400
    static let radio: CGFloat = 12
    static let filo: CGFloat = 0.5
    static let margen: CGFloat = 22          // padding lateral de cada fila

    /// Letra del sistema (SF Pro) con el tamaño y peso del CSS.
    static func letra(_ tamano: CGFloat, _ peso: Font.Weight = .regular) -> Font {
        .system(size: tamano, weight: peso)
    }

    /// Caja de una línea con `line-height: normal`, como la arma el navegador con SF Pro: ascendente (0,952 em)
    /// y descendente (0,241 em) redondeados por separado. SwiftUI deja unas décimas más, que suman en el panel.
    static func altoLinea(_ tamano: CGFloat) -> CGFloat { (tamano * 0.952).rounded() + (tamano * 0.241).rounded() }

    /// `letter-spacing` en em del CSS, en puntos para `tracking`.
    static func espaciado(_ em: CGFloat, _ tamano: CGFloat) -> CGFloat { em * tamano }
}

/// Íconos de interfaz de la maqueta (constante `I`), dibujados en una caja de 16 × 16.
enum Glifo {
    case chev, mas, disco, engranaje, alerta, marca, carpeta
    // "Grabaciones" del pie: cuatro cuadraditos redondeados en 2 × 2.
    case grilla
    // Íconos de las tarjetas.
    case x, check, micX, salva, exporta
    // Parlante de "Todo el sistema" en la lista de audio de apps.
    case altavoz

    /// Trazos en unidades de la caja de 16; los puntos sueltos van como círculos rellenos.
    fileprivate func trazos(_ p: inout Path) {
        switch self {
        case .chev:
            p.move(to: CGPoint(x: 4.5, y: 6.5)); p.addLine(to: CGPoint(x: 8, y: 10)); p.addLine(to: CGPoint(x: 11.5, y: 6.5))
        case .mas:
            break
        case .disco:
            p.addRoundedRect(in: CGRect(x: 1.8, y: 8.8, width: 12.4, height: 4.4), cornerSize: CGSize(width: 1.2, height: 1.2))
            p.move(to: CGPoint(x: 3, y: 8.8)); p.addLine(to: CGPoint(x: 4.6, y: 3.5))
            p.addLine(to: CGPoint(x: 11.4, y: 3.5)); p.addLine(to: CGPoint(x: 13, y: 8.8))
        case .engranaje:
            p.addEllipse(in: CGRect(x: 8 - 2.2, y: 8 - 2.2, width: 4.4, height: 4.4))
            for (a, b) in [((8, 1.6), (8, 3.4)), ((8, 12.6), (8, 14.4)), ((1.6, 8), (3.4, 8)), ((12.6, 8), (14.4, 8)),
                           ((3.5, 3.5), (4.8, 4.8)), ((11.2, 11.2), (12.5, 12.5)), ((3.5, 12.5), (4.8, 11.2)), ((11.2, 4.8), (12.5, 3.5))] {
                p.move(to: CGPoint(x: a.0, y: a.1)); p.addLine(to: CGPoint(x: b.0, y: b.1))
            }
        case .alerta:
            p.move(to: CGPoint(x: 8, y: 2.2)); p.addLine(to: CGPoint(x: 14.2, y: 13.2)); p.addLine(to: CGPoint(x: 1.8, y: 13.2))
            p.closeSubpath()
            p.move(to: CGPoint(x: 8, y: 6.6)); p.addLine(to: CGPoint(x: 8, y: 9.6))
        case .marca:
            p.move(to: CGPoint(x: 3.5, y: 8.4)); p.addLine(to: CGPoint(x: 6.5, y: 11.4)); p.addLine(to: CGPoint(x: 12.5, y: 4.6))
        case .carpeta:
            p.move(to: CGPoint(x: 1.8, y: 4.2))
            p.addCurve(to: CGPoint(x: 2.8, y: 3.2), control1: CGPoint(x: 1.8, y: 3.6), control2: CGPoint(x: 2.2, y: 3.2))
            p.addLine(to: CGPoint(x: 6.1, y: 3.2)); p.addLine(to: CGPoint(x: 7.5, y: 4.7)); p.addLine(to: CGPoint(x: 13.2, y: 4.7))
            p.addCurve(to: CGPoint(x: 14.2, y: 5.7), control1: CGPoint(x: 13.8, y: 4.7), control2: CGPoint(x: 14.2, y: 5.1))
            p.addLine(to: CGPoint(x: 14.2, y: 12.3))
            p.addCurve(to: CGPoint(x: 13.2, y: 13.3), control1: CGPoint(x: 14.2, y: 12.9), control2: CGPoint(x: 13.8, y: 13.3))
            p.addLine(to: CGPoint(x: 2.8, y: 13.3))
            p.addCurve(to: CGPoint(x: 1.8, y: 12.3), control1: CGPoint(x: 2.2, y: 13.3), control2: CGPoint(x: 1.8, y: 12.9))
            p.closeSubpath()
        case .grilla:
            for (x, y) in [(2.2, 2.2), (9.0, 2.2), (2.2, 9.0), (9.0, 9.0)] {
                p.addRoundedRect(in: CGRect(x: x, y: y, width: 4.8, height: 4.8), cornerSize: CGSize(width: 1.2, height: 1.2))
            }
        case .x:
            p.move(to: CGPoint(x: 4.5, y: 4.5)); p.addLine(to: CGPoint(x: 11.5, y: 11.5))
            p.move(to: CGPoint(x: 11.5, y: 4.5)); p.addLine(to: CGPoint(x: 4.5, y: 11.5))
        case .check:
            p.addEllipse(in: CGRect(x: 8 - 6.6, y: 8 - 6.6, width: 13.2, height: 13.2))
            p.move(to: CGPoint(x: 5.2, y: 8.2)); p.addLine(to: CGPoint(x: 7.2, y: 10.2)); p.addLine(to: CGPoint(x: 10.9, y: 6.2))
        case .micX:
            p.addRoundedRect(in: CGRect(x: 5.6, y: 1.8, width: 4.8, height: 8), cornerSize: CGSize(width: 2.4, height: 2.4))
            // "M3.4 7.6a4.6 4.6 0 0 0 9.2 0": media vuelta por abajo, en dos cuartos de círculo.
            p.move(to: CGPoint(x: 3.4, y: 7.6))
            p.addCurve(to: CGPoint(x: 8, y: 12.2), control1: CGPoint(x: 3.4, y: 10.14), control2: CGPoint(x: 5.46, y: 12.2))
            p.addCurve(to: CGPoint(x: 12.6, y: 7.6), control1: CGPoint(x: 10.54, y: 12.2), control2: CGPoint(x: 12.6, y: 10.14))
            p.move(to: CGPoint(x: 8, y: 12.2)); p.addLine(to: CGPoint(x: 8, y: 14.2))
            p.move(to: CGPoint(x: 2.5, y: 2.5)); p.addLine(to: CGPoint(x: 13.5, y: 13.5))
        case .salva:
            p.addEllipse(in: CGRect(x: 8 - 6.4, y: 8 - 6.4, width: 12.8, height: 12.8))
            p.addEllipse(in: CGRect(x: 8 - 2.8, y: 8 - 2.8, width: 5.6, height: 5.6))
            for (a, b) in [((3.5, 3.5), (6.0, 6.0)), ((10.0, 10.0), (12.5, 12.5)), ((12.5, 3.5), (10.0, 6.0)), ((6.0, 10.0), (3.5, 12.5))] {
                p.move(to: CGPoint(x: a.0, y: a.1)); p.addLine(to: CGPoint(x: b.0, y: b.1))
            }
        case .altavoz:
            p.move(to: CGPoint(x: 2, y: 6)); p.addLine(to: CGPoint(x: 4.6, y: 6)); p.addLine(to: CGPoint(x: 8, y: 3.2))
            p.addLine(to: CGPoint(x: 8, y: 12.8)); p.addLine(to: CGPoint(x: 4.6, y: 10)); p.addLine(to: CGPoint(x: 2, y: 10))
            p.closeSubpath()
            p.move(to: CGPoint(x: 10.4, y: 5.9))
            p.addCurve(to: CGPoint(x: 10.4, y: 10.1), control1: CGPoint(x: 11.4, y: 6.9), control2: CGPoint(x: 11.4, y: 9.1))
            p.move(to: CGPoint(x: 12.2, y: 4.1))
            p.addCurve(to: CGPoint(x: 12.2, y: 11.9), control1: CGPoint(x: 14.2, y: 6.2), control2: CGPoint(x: 14.2, y: 9.8))
        case .exporta:
            p.move(to: CGPoint(x: 8, y: 10)); p.addLine(to: CGPoint(x: 8, y: 2.5))
            p.move(to: CGPoint(x: 5, y: 5.2)); p.addLine(to: CGPoint(x: 8, y: 2.2)); p.addLine(to: CGPoint(x: 11, y: 5.2))
            p.move(to: CGPoint(x: 3, y: 8.5)); p.addLine(to: CGPoint(x: 3, y: 12.8))
            p.addCurve(to: CGPoint(x: 4, y: 13.8), control1: CGPoint(x: 3, y: 13.4), control2: CGPoint(x: 3.4, y: 13.8))
            p.addLine(to: CGPoint(x: 12, y: 13.8))
            p.addCurve(to: CGPoint(x: 13, y: 12.8), control1: CGPoint(x: 12.6, y: 13.8), control2: CGPoint(x: 13, y: 13.4))
            p.addLine(to: CGPoint(x: 13, y: 8.5))
        }
    }

    fileprivate var puntos: [(CGPoint, CGFloat)] {
        switch self {
        case .mas: return [(CGPoint(x: 3.5, y: 8), 1.3), (CGPoint(x: 8, y: 8), 1.3), (CGPoint(x: 12.5, y: 8), 1.3)]
        case .disco: return [(CGPoint(x: 11.2, y: 11), 1)]
        case .alerta: return [(CGPoint(x: 8, y: 11.4), 0.95)]
        default: return []
        }
    }
}

/// Un glifo de `tamano` pt con trazo `trazo` (en unidades de la caja de 16, como `stroke-width` del SVG).
struct Icono: View {
    var glifo: Glifo
    var tamano: CGFloat = 16
    var trazo: CGFloat = 1.6

    var body: some View {
        Canvas { ctx, size in
            let k = size.width / 16
            ctx.scaleBy(x: k, y: k)
            var p = Path()
            glifo.trazos(&p)
            ctx.stroke(p, with: .foreground, style: StrokeStyle(lineWidth: trazo, lineCap: .round, lineJoin: .round))
            for (c, r) in glifo.puntos {
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .foreground)
            }
        }
        .frame(width: tamano, height: tamano)
        .accessibilityHidden(true)
    }
}

/// El logotipo: el nombre en negrita con el punto rojo sobre la línea base (`.logo` de la maqueta).
struct Logotipo: View {
    var tamano: CGFloat
    var espaciado: CGFloat = -0.04

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: tamano * 0.05) {
            Text(Marca.nombre)
                .font(Diseno.letra(tamano, .bold))
                .tracking(Diseno.espaciado(espaciado, tamano))
            Circle()
                .fill(Diseno.rojo)
                .frame(width: tamano * 0.19, height: tamano * 0.19)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] }
        }
        .foregroundStyle(Diseno.tinta)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Marca.nombre)
    }
}
