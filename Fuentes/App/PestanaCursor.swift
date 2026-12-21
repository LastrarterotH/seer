import SwiftUI

/// La pestaña Cursor del panel de estilos, de arriba abajo como la maqueta: Tamaño; "Estilo" con la fila de familias y su
/// descripción; "Formas" o "Variante"; los cuatro interruptores (siempre el puntero, ocultar si no se mueve, volver al punto
/// de partida y ocultar el cursor, que avisa en la fila de ajustes); Suavizado con su ayuda; y el efecto de clic (Ninguno,
/// Anillo u Onda). Ocultar el cursor no apaga los demás controles, como en la maqueta.
struct PestanaCursor: View {
    let modelo: ModeloEditor
    var dibujada = false

    var body: some View {
        let cursor = modelo.proyecto.estilo.cursor
        let efecto = EfectoClic(cursor)
        VStack(alignment: .leading, spacing: 0) {
            // `.ctl.fila` lleva 5 pt arriba (la regla `.fila` de la maqueta); después de un separador el margen se junta con
            // los 6 pt de este, como en CSS.
            AjusteEnFila(modelo: modelo, ajuste: .cursorTamano, dibujada: dibujada)
                .padding(.top, 5)
            TituloSeccionEstilo(texto: L("Estilo"))
            FilaFamilias(modelo: modelo, dibujada: dibujada)
            GrillaVariantes(modelo: modelo)
            SeparadorEstilo()
            InterruptorConNota(titulo: L("Usar siempre el puntero"), nota: L("No cambia a la mano ni al cursor de texto"),
                               encendido: cursor.siemprePuntero) {
                modelo.cambiarEstilo { $0.cursor.siemprePuntero.toggle() }
            }
            InterruptorConNota(titulo: L("Ocultar si no se mueve"), nota: L("Se desvanece tras dos segundos quieto"),
                               encendido: cursor.ocultarQuieto) {
                modelo.cambiarEstilo { $0.cursor.ocultarQuieto.toggle() }
            }
            InterruptorConNota(titulo: L("Volver al punto de partida al final"),
                               nota: L("Cerca del final del video, el cursor vuelve a donde empezó"),
                               encendido: cursor.volverAlInicio) {
                modelo.cambiarEstilo { $0.cursor.volverAlInicio.toggle() }
            }
            InterruptorConNota(titulo: L("Ocultar el cursor"), icono: AnyView(OjoTachado()), encendido: cursor.oculto) {
                let oculto = !cursor.oculto
                modelo.cambiarEstilo { $0.cursor.oculto = oculto }
                modelo.avisar(.cursorOculto(oculto))
            }
            SeparadorEstilo()
            AjusteEnFila(modelo: modelo, ajuste: .cursorSuavizado, dibujada: dibujada)
            AyudaEstilo(texto: L("Más suavizado: el recorrido se ve más fluido y llega un poco después."))
                .padding(.top, 2)
            TituloSeccionEstilo(texto: L("Efecto de clic"))
            Segmentos(opciones: EfectoClic.allCases.map { e in
                Segmentos.Opcion(titulo: e.nombre, encendida: e == efecto) {
                    modelo.cambiarEstilo { e.aplicar(a: &$0.cursor) }
                }
            }, lleno: true)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L("Efecto de clic"))
        }
    }
}

/// El ojo tachado de "Ocultar el cursor" (`.ic` de 15 × 15 de la maqueta, dibujado en su caja de 16): párpados, pupila y la
/// raya, con trazo de 1,6 y puntas redondas.
private struct OjoTachado: View {
    var body: some View {
        Canvas { ctx, size in
            let k = size.width / 16
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }
            var parpados = Path()
            parpados.move(to: p(1.8, 8))
            parpados.addCurve(to: p(8, 3.7), control1: p(1.8, 8), control2: p(4.1, 3.7))
            parpados.addCurve(to: p(14.2, 8), control1: p(11.9, 3.7), control2: p(14.2, 8))
            parpados.addCurve(to: p(8, 12.3), control1: p(14.2, 8), control2: p(11.9, 12.3))
            parpados.addCurve(to: p(1.8, 8), control1: p(4.1, 12.3), control2: p(1.8, 8))
            parpados.closeSubpath()
            var pupila = Path()
            pupila.addEllipse(in: CGRect(x: (8 - 1.9) * k, y: (8 - 1.9) * k, width: 3.8 * k, height: 3.8 * k))
            var raya = Path()
            raya.move(to: p(2.5, 13.5))
            raya.addLine(to: p(13.5, 2.5))
            let trazo = StrokeStyle(lineWidth: 1.6 * k, lineCap: .round, lineJoin: .round)
            for camino in [parpados, pupila, raya] { ctx.stroke(camino, with: .color(PaletaEditor.texto.color), style: trazo) }
        }
        .frame(width: 15, height: 15)
        .accessibilityHidden(true)
    }
}
