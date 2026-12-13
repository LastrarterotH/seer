import SwiftUI

/// La pestaña Música del panel (diseño 3.2): el interruptor con su nota, el estilo, "Otra versión" y el volumen. Todo se
/// pide al modelo (tarea 9); aquí solo se dibuja. Los controles siguen activos mientras la música se prepara; solo el
/// interruptor, el estilo, "Otra versión" y el volumen se apagan según el estado (`EstadoMusica`).
struct PestanaMusica: View {
    let modelo: ModeloEditor
    var dibujada = false

    /// El rango del volumen en la unidad del panel: 100 % es el nivel de siempre y llega hasta 200 %.
    static let rangoVolumen = RangoAjuste(minimo: 0, maximo: 200, paso: 5, unidad: "%")

    var body: some View {
        let receta = modelo.proyecto.audio.musica
        let estado = modelo.musica
        let elegido = receta.flatMap { estiloMusica($0.estilo) }
        // Sin receta se resalta lo que sonaría al encender: el estilo recordado (la misma regla que la receta nueva).
        let activa = estado.versionYVolumenActivos
        let resaltado = receta == nil ? estiloMusica(estiloMusicaInicial(recordado: modelo.estiloMusicaRecordado)) : elegido
        VStack(alignment: .leading, spacing: 0) {
            InterruptorConNota(titulo: etiquetaMusicaDeFondo, nota: notaMusica(estado),
                               etiquetaAccesible: etiquetaInterruptorMusica(estado), notaEsAviso: estado.notaEsAviso,
                               inactivo: !estado.interruptorActivo,
                               encendido: receta?.encendida == true) { modelo.alternarMusica() }
            // El `Segmentos` se atenúa solo (`activo`); el título, la descripción y las filas, aquí.
            TituloSeccionEstilo(texto: "Estilo").opacity(estado.estiloActivo ? 1 : 0.4)
            VStack(alignment: .leading, spacing: 0) {
                selectorEstilo(elegido: resaltado?.id, activo: estado.estiloActivo)
                if let descripcion = resaltado?.descripcion {
                    AyudaEstilo(texto: descripcion).padding(.top, 6).opacity(estado.estiloActivo ? 1 : 0.4)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(etiquetaEstiloMusica)
            Group {
                BotonFila(titulo: textoOtraVersion) { modelo.otraVersionMusica() }
                    .help(ayudaOtraVersion)
                    .accessibilityHint(ayudaOtraVersion)
                    .padding(.top, 8)
                    .opacity(activa ? 1 : 0.4)
                SeparadorEstilo()
                filaVolumen(receta?.volumen ?? 1, activa: activa)
            }
            .disabled(!activa)
        }
    }

    /// Con menos de cuatro estilos, el `Segmentos` (como en el resto del panel); con cuatro o más no caben y van en una
    /// lista de filas.
    @ViewBuilder private func selectorEstilo(elegido: String?, activo: Bool) -> some View {
        if catalogoMusica.count >= 4 {
            VStack(spacing: 4) {
                ForEach(catalogoMusica, id: \.id) { e in
                    Button { modelo.elegirEstiloMusica(e.id) } label: {
                        Text(e.nombre).font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(e.id == elegido ? PaletaEditor.ventana.color : PaletaEditor.texto.color)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).frame(height: 28)
                            .background(RoundedRectangle(cornerRadius: 7).fill(e.id == elegido ? PaletaEditor.texto.color : .clear))
                            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(PaletaEditor.linea.color, lineWidth: 1))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!activo)
                    .opacity(activo ? 1 : 0.4)
                    .accessibilityAddTraits(e.id == elegido ? .isSelected : [])
                }
            }
        } else {
            Segmentos(opciones: catalogoMusica.map { e in
                Segmentos.Opcion(titulo: e.nombre, encendida: e.id == elegido) { modelo.elegirEstiloMusica(e.id) }
            }, activo: activo, lleno: true)
        }
    }

    /// `.ctl.fila`: el rótulo en 76 pt, el deslizador y la caja, 32 pt de alto (como `AjusteEnFila`).
    /// La caja es un campo de AppKit y no obedece `.disabled`: se apaga con `activa`, y ella misma se atenúa.
    private func filaVolumen(_ volumen: Double, activa: Bool) -> some View {
        let rango = Self.rangoVolumen
        let v = rango.tope(volumen * 100)
        return HStack(spacing: 10) {
            Text(rotuloVolumenMusica).font(.system(size: 12.5)).lineLimit(1).frame(width: 76, alignment: .leading)
                .opacity(activa ? 1 : 0.4)
            Deslizador(rango: rango, etiqueta: etiquetaVolumenMusica, valorAccesible: valorVolumenMusica(v / 100), valor: v,
                       empezar: { modelo.empezarGestoVolumenMusica() },
                       mover: { modelo.enGestoVolumenMusica($0 / 100) },
                       terminar: { modelo.terminarGestoVolumenMusica() },
                       pasoAccesible: { d in modelo.fijarVolumenMusica(rango.paso(desde: v, flecha: d, mayusculas: false) / 100) })
                .opacity(activa ? 1 : 0.4)
            CajaCampo(etiqueta: etiquetaVolumenMusica, texto: rango.texto(v), ancho: 30, unidad: rango.unidad, activa: activa, dibujada: dibujada,
                      compacta: true,
                      confirmar: { s in
                          if let n = rango.leer(s), abs(n - v) > 1e-9 {
                              modelo.cambiarVolumenMusicaDeCampo(n / 100, enRafaga: modelo.gestoDeCampoAbierto)
                          }
                          modelo.cerrarCampo(cancelando: false)
                      },
                      paso: { flecha, mayusculas, s, enRafaga in
                          let n = rango.paso(desde: rango.leer(s) ?? v, flecha: flecha, mayusculas: mayusculas)
                          modelo.cambiarVolumenMusicaDeCampo(n / 100, enRafaga: enRafaga)
                          return rango.texto(n)
                      },
                      cancelar: { modelo.cerrarCampo(cancelando: true) })
        }
        .frame(minHeight: 32)
    }
}
