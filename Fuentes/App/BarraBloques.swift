import SwiftUI
import AppKit

// Lo común de las barras de bloques libres (Zoom aquí; los tramos de Audio en la tarea 9): el marco del bloque elegido y el
// arrastre con imán. Las reglas puras viven en Nucleo (`golpeBloques`, `anclas(…excluir:)`, `pegar`).

/// El marco de un bloque elegido (`marcoSel` de la maqueta): filete de 1,5 pt en tinta y dos asas de 3 × 16 pt si el
/// bloque pasa de 22 pt.
func marcoDeBloque(_ ctx: CGContext, _ r: CGRect, radio: CGFloat, asas: Bool = true) {
    ctx.addPath(redondo(r.insetBy(dx: 0.75, dy: 0.75), radio))
    ctx.setStrokeColor(PaletaEditor.texto.cg)
    ctx.setLineWidth(1.5)
    ctx.strokePath()
    // Con varios elegidos, sin asas: se mueven y se estiran de a uno.
    guard asas, r.width > 22 else { return }
    ctx.setFillColor(PaletaEditor.texto.cg)
    for x in [r.minX + 4, r.maxX - 7] {
        ctx.addPath(redondo(CGRect(x: x, y: r.midY - 8, width: 3, height: 16), 1.5))
        ctx.fillPath()
    }
}

/// Los límites de lo elegido en el proyecto: zoom, tapa, bloque de cámara o tramo de audio. nil si ya no existe.
func limitesDe(_ s: Seleccion, en p: Proyecto) -> (inicio: Double, fin: Double)? {
    switch s {
    case .zoom(let i): return p.zooms.indices.contains(i) ? (p.zooms[i].inicio, p.zooms[i].fin) : nil
    case .camara(let i): return p.camara.indices.contains(i) ? (p.camara[i].inicio, p.camara[i].fin) : nil
    case .tramo(let carril, let i):
        let tramos = p.tramos(carril)
        return tramos.indices.contains(i) ? (tramos[i].inicio, tramos[i].fin) : nil
    case .musica: return nil                     // la música entera no tiene bordes que arrastrar
    case .grupo: return nil                      // varios: se mueven de a uno
    case .subtitulo(let i):
        let s = p.bloquesSubtitulos
        return s.indices.contains(i) ? (s[i].inicio, s[i].fin) : nil
    case .tapar(let i):
        let b = p.bloquesTapar
        return b.indices.contains(i) ? (b[i].inicio, b[i].fin) : nil
    case .pedazo(let i): return p.contenido.indices.contains(i) ? (p.contenido[i].inicio, p.contenido[i].fin) : nil
    }
}

/// El arrastre de un bloque libre: el cuerpo (mueve), los bordes (estiran), el imán con `anclas(…excluir:)` (las del propio
/// bloque no cuentan), ⌘ que apaga el imán solo en ese arrastre, la guía y la punta. Abre el gesto del modelo al crearse (un
/// solo paso de deshacer) y lo cierra en `terminar`. Quien lo usa pone el cambio en `aplicar`, que recibe el inicio y el fin
/// pedidos; el modelo los limita (vecinos, mínimo de 6 cuadros) y lo que quedó es lo que se muestra. `prefijos: false` (un límite
/// entre dos bloques) rotula la punta solo con el tiempo, sin "Empieza" ni "Termina".
@MainActor
final class ArrastreBloque {
    /// El agarre del cuerpo va en puntos (`inicioArrastrado`): con la línea en tiempo final un segundo de la grabación no mide
    /// lo mismo en todas partes.
    private enum Modo { case cuerpo(agarre: Double), borde(inicio: Bool) }

    private let seleccion: Seleccion
    private let modo: Modo
    private let inicio0: Double, fin0: Double
    private let puntos: [Ancla]
    private let prefijos: Bool

    /// `x` es el puntero al empezar (puntos del área de barras): en el cuerpo, de ahí sale a cuántos puntos del inicio se agarró.
    /// `sinAnclaEn`: un instante que no hace de ancla (el corte que se mueve es también el borde de su vecino).
    init(seleccion: Seleccion, golpe: GolpeBarra, inicio: Double, fin: Double, en x: Double, contexto c: ContextoLinea,
         prefijos: Bool = true, sinAnclaEn: Double? = nil) {
        self.seleccion = seleccion
        self.prefijos = prefijos
        inicio0 = inicio
        fin0 = fin
        if case .borde(_, let alInicio) = golpe { modo = .borde(inicio: alInicio) } else { modo = .cuerpo(agarre: x - c.vista.x(inicio)) }
        let m = c.modelo
        var todas = anclas(proyecto: m.proyecto, clics: m.eventos.clics, cabezal: m.cabezal, excluir: seleccion)
        // El fin de un bloque de cámara que se mueve es el inicio del siguiente: tampoco es un ancla para él.
        if case .camara = seleccion, case .cuerpo = modo { todas.removeAll { $0.tipo == .camara && abs($0.t - fin) < 1e-9 } }
        if let suelto = sinAnclaEn { todas.removeAll { $0.tipo != .cabezal && abs($0.t - suelto) < 1e-6 } }
        puntos = todas
        m.empezarGesto()
    }

    /// `x` es el puntero ahora (puntos del área de barras).
    func mover(x: Double, comando: Bool, _ c: ContextoLinea, aplicar: (_ inicio: Double, _ fin: Double) -> Void) {
        let m = c.modelo
        guard m.hayGesto else { return }                              // un deshacer o una tecla lo cerraron por fuera
        let activo = m.iman && !comando                                // ⌘ apaga el imán solo en este arrastre
        let umbral = 8 / c.vista.pps                                   // decisión 1: 8 pt en pantalla
        func pegado(_ x: Double) -> Pegado { pegar(x, anclas: puntos, umbral: umbral, fps: c.fps, activo: activo) }
        let largo = fin0 - inicio0
        var pedido: Double                                             // el instante que pidió el imán
        var ancla: Ancla?
        var alFin = false                                              // en el cuerpo: el que se pegó fue el final
        switch modo {
        case .borde(let alInicio):
            let s = pegado(c.vista.t(x))
            pedido = s.t; ancla = s.ancla
            aplicar(alInicio ? s.t : inicio0, alInicio ? fin0 : s.t)
        case .cuerpo(let agarre):
            let inicio = inicioArrastrado(x: x, agarre: agarre, vista: c.vista)
            let a = pegado(inicio), b = pegado(inicio + largo)
            switch (a.ancla, b.ancla) {
            case (nil, nil), (_?, nil): pedido = a.t; ancla = a.ancla
            case (nil, _?): pedido = b.t - largo; ancla = b.ancla; alFin = true
            case (let x?, let y?):                                     // los dos bordes caen en un ancla: la más cercana
                if abs(y.t - (inicio + largo)) < abs(x.t - inicio) { pedido = b.t - largo; ancla = y; alFin = true }
                else { pedido = a.t; ancla = x }
            }
            aplicar(pedido, pedido + largo)
        }
        guard let (inicio, fin) = limitesDe(seleccion, en: m.proyecto) else { return }
        switch modo {
        case .borde(let alInicio):
            let borde = alInicio ? inicio : fin
            let pegado = ancla != nil && abs(borde - pedido) < 1e-6      // un tope (vecino, mínimo) desengancha el imán
            let (texto, detalle) = textoPunta(borde, vista: c.vista, fps: c.fps, pegado: pegado ? ancla : nil,
                                              prefijo: prefijos ? (alInicio ? L("Empieza") : L("Termina")) : nil)
            mostrar(en: borde, guia: pegado, texto: texto, detalle: detalle, c)
        case .cuerpo:
            let borde = alFin ? fin : inicio
            let pegado = ancla != nil && abs(inicio - pedido) < 1e-6
            let punta = textoDesdeHasta(inicio, fin, vista: c.vista)               // en el video final, como la regla
            mostrar(en: pegado ? borde : (inicio + fin) / 2, guia: pegado, texto: punta.texto,
                    detalle: pegado ? L("pegado") : punta.detalle, c, cuadroQuieto: inicio)
        }
    }

    /// La guía del imán (solo pegado), la punta (en acento si está pegado) y el cuadro quieto de la vista previa.
    private func mostrar(en t: Double, guia: Bool, texto: String, detalle: String, _ c: ContextoLinea, cuadroQuieto: Double? = nil) {
        c.linea?.mostrarGuia(en: guia ? t : nil)
        c.linea?.mostrarPunta(en: t, texto: texto, detalle: detalle, arrastre: guia)
        c.modelo.arrastre = cuadroQuieto ?? t
    }

    /// Suelta el gesto: un solo paso de deshacer; la vista previa se rearma.
    func terminar(_ c: ContextoLinea) {
        c.modelo.terminarGesto()
        limpiar(c)
    }

    /// Quita la guía, la punta y el cuadro quieto (también cuando el gesto se cerró por fuera).
    func limpiar(_ c: ContextoLinea) {
        c.modelo.arrastre = nil
        c.linea?.mostrarGuia(en: nil)
        c.linea?.ocultarPunta()
    }
}

// MARK: Varios elegidos y desactivados (1.5)

/// Un bloque desactivado: blanco con filete gris y rayado diagonal, para que se lea "está pero no se aplica".
func bloqueDesactivado(_ ctx: CGContext, _ marco: CGRect, radio: CGFloat) {
    let r = CGRect(x: marco.minX + 0.5, y: marco.minY + 0.5, width: marco.width - 1, height: marco.height - 1)
    ctx.addPath(redondo(r, radio))
    ctx.setFillColor(PaletaEditor.ventana.cg)
    ctx.setStrokeColor(PaletaEditor.gris2.cg)
    ctx.setLineWidth(1)
    ctx.drawPath(using: .fillStroke)
    ctx.saveGState()
    ctx.addPath(redondo(r, radio))
    ctx.clip()
    ctx.setStrokeColor(PaletaEditor.rayado.cg)
    ctx.setLineWidth(1)
    var x = marco.minX - marco.height
    while x < marco.maxX {
        ctx.move(to: CGPoint(x: x, y: marco.maxY)); ctx.addLine(to: CGPoint(x: x + marco.height, y: marco.minY))
        x += 7
    }
    ctx.strokePath()
    ctx.restoreGState()
}

/// El recuadro que se arrastra para elegir varios: de `xa` a `xb`, todo el alto de la barra, en el azul de la selección.
func franjaDeSeleccion(_ ctx: CGContext, xa: CGFloat, xb: CGFloat, alto: CGFloat) {
    let r = CGRect(x: min(xa, xb), y: 2, width: abs(xb - xa), height: alto - 4)
    guard r.width >= 1 else { return }
    ctx.addPath(redondo(r.insetBy(dx: 0.5, dy: 0.5), 5))
    ctx.setFillColor(PaletaEditor.acentoSuave.cg)
    ctx.setStrokeColor(PaletaEditor.acento.cg)
    ctx.setLineWidth(1)
    ctx.drawPath(using: .fillStroke)
}

/// Los bloques en segundos del video final, para compararlos con un recuadro arrastrado: uno que no se ve (cae entero en un
/// corte) no lo toca ningún recuadro.
func bloquesEnFinal(_ bloques: [(inicio: Double, fin: Double)], vista: VistaLinea) -> [(inicio: Double, fin: Double)] {
    bloques.map { vista.seVe(inicio: $0.inicio, fin: $0.fin) ? (vista.aFinal($0.inicio), vista.aFinal($0.fin)) : (.infinity, -.infinity) }
}
