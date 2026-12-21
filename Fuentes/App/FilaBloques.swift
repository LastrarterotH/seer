import SwiftUI
import AppKit

// Las filas de ajustes de un zoom y de un bloque de cámara (diseño 3.6, `pintarAjustes` de la maqueta). Qué muestra cada una
// lo decide `contenidoFila` (Nucleo, con pruebas); aquí solo se pinta y se conectan los campos al modelo.

// MARK: Campo numérico

/// Una caja con unidad ("×" del nivel, "s" de la transición): lo escrito, las flechas y Esc siguen las reglas de los campos de
/// 3A (↩ y salir confirman en un paso; una ráfaga de flechas es un solo gesto; Esc la abandona). `leer` y `paso` son las
/// funciones del núcleo de cada campo; `aplicar` lleva el valor al modelo y su segundo parámetro dice si va dentro de una ráfaga.
private struct CampoNumero: View {
    let modelo: ModeloEditor
    let etiqueta: String
    let valor: Double
    let unidad: String
    var dibujada = false
    var mostrarEtiqueta = true
    var ayuda: String? = nil
    let leer: (String, Double) -> Double
    let paso: (Double, Int, Bool) -> Double
    let aplicar: (Double, Bool) -> Void

    var body: some View {
        Campo(etiqueta: mostrarEtiqueta ? etiqueta : nil) {
            CajaCampo(etiqueta: etiqueta, texto: formatoNumero(valor), ancho: 36, unidad: unidad, dibujada: dibujada,
                      confirmar: { s in
                          let v = leer(s, valor)
                          if abs(v - valor) > 1e-9 { aplicar(v, modelo.gestoDeCampoAbierto) }
                          modelo.cerrarCampo(cancelando: false)
                      },
                      paso: { flecha, mayusculas, s, enRafaga in
                          let v = paso(leer(s, valor), flecha, mayusculas)
                          aplicar(v, enRafaga)
                          return formatoNumero(v)
                      },
                      cancelar: { modelo.cerrarCampo(cancelando: true) })
        }
        .help(ayuda ?? "")
    }
}

// MARK: Zoom

/// `.ajustes` de un zoom: Nivel, Sigue al mouse o Fijo, Empieza, Termina, Transición, Aplicar a todos y Quitar zoom.
struct FilaDeZoom: View {
    let modelo: ModeloEditor
    let f: FilaZoom
    let i: Int
    var ayuda = true
    var etiquetas = true
    var dibujada = false

    // Al quitar el bloque, SwiftUI puede redibujar esta fila una vez más con su `i` de antes, antes de que la fila de
    // ajustes la saque (cierre del 2026-12-09 con ⌫ en Cámara): sin el bloque no dibuja nada.
    var body: some View {
        if modelo.proyecto.zooms.indices.contains(i) { fila }
    }

    @ViewBuilder private var fila: some View {
        let duracion = modelo.eventos.duracion
        HStack(spacing: 12) {
            CampoNumero(modelo: modelo, etiqueta: L("Nivel"), valor: f.nivel, unidad: "×", dibujada: dibujada, mostrarEtiqueta: etiquetas,
                        leer: confirmarCampoNivel, paso: { v, flecha, mayusculas in pasoCampoNivel(v, flecha: flecha, mayusculas: mayusculas) }) { n, r in
                modelo.cambiarNivelZoom(i, n, enRafaga: r)
            }
            Segmentos(opciones: [
                .init(titulo: L("Sigue al mouse"), encendida: f.sigueMouse) { modelo.cambiarModoZoom(i, .sigueMouse) },
                .init(titulo: L("Fijo"), encendida: !f.sigueMouse) { modelo.fijarZoom(i) },
            ], compacto: !etiquetas)
            CampoTiempoEditor(modelo: modelo, etiqueta: L("Empieza"), mostrarEtiqueta: etiquetas, valor: modelo.proyecto.zooms[i].inicio,
                              activo: true, fps: modelo.fps, duracion: duracion, vuelta: .bloque(esFin: false), dibujada: dibujada) { t, r in
                modelo.fijarInicioZoom(i, t, enRafaga: r)
            }
            CampoTiempoEditor(modelo: modelo, etiqueta: L("Termina"), mostrarEtiqueta: etiquetas, valor: modelo.proyecto.zooms[i].fin,
                              activo: true, fps: modelo.fps, duracion: duracion, vuelta: .bloque(esFin: true), dibujada: dibujada) { t, r in
                modelo.fijarFinZoom(i, t, enRafaga: r)
            }
            CampoNumero(modelo: modelo, etiqueta: L("Transición"), valor: f.transicion, unidad: "s", dibujada: dibujada, mostrarEtiqueta: etiquetas,
                        ayuda: L("Cuánto tarda el zoom en entrar y en salir"),
                        leer: confirmarCampoTransicion, paso: { v, flecha, mayusculas in pasoCampoTransicion(v, flecha: flecha, mayusculas: mayusculas) }) { s, r in
                modelo.cambiarTransicionZoom(i, s, enRafaga: r)
            }
            BotonFila(titulo: L("Aplicar a todos")) { modelo.aplicarZoomATodos(desde: i) }
                .help(L("Copia el nivel y la transición a todos los zooms"))
            BotonFila(titulo: botonActivar(todosDesactivados: !f.activo)) { modelo.ejecutar(.activarVarios(.zoom, [i], !f.activo)) }
                .help(L("Desactivado, el zoom queda en la barra pero no se aplica al video"))
            BotonFila(titulo: L("Quitar zoom"), tecla: "⌫") { modelo.ejecutar(.quitarZoom(i)) }
            if ayuda {
                Text(f.ayuda).font(.system(size: 12.5)).foregroundStyle(PaletaEditor.gris.color).lineLimit(1)
            }
        }
    }
}

// MARK: Tapar

/// `.ajustes` de una tapa: cómo se tapa (Desenfocar, Pixelar, Color liso), Empieza, Termina, Agregar zona y Quitar tapa.
struct FilaDeTapar: View {
    let modelo: ModeloEditor
    let f: FilaTapar
    let i: Int
    var ayuda = true
    var etiquetas = true
    var dibujada = false

    var body: some View {
        if modelo.proyecto.bloquesTapar.indices.contains(i) { fila }
    }

    @ViewBuilder private var fila: some View {
        let duracion = modelo.eventos.duracion
        HStack(spacing: 12) {
            Segmentos(opciones: EstiloTapar.allCases.map { e in
                .init(titulo: nombreEstiloTapar(e), encendida: f.estilo == e) { modelo.cambiarEstiloTapar(i, e) }
            }, compacto: !etiquetas)
            .help(ayudaEstilosTapar)
            CampoTiempoEditor(modelo: modelo, etiqueta: L("Empieza"), mostrarEtiqueta: etiquetas, valor: modelo.proyecto.bloquesTapar[i].inicio,
                              activo: true, fps: modelo.fps, duracion: duracion, vuelta: .bloque(esFin: false), dibujada: dibujada) { t, r in
                modelo.fijarInicioTapar(i, t, enRafaga: r)
            }
            CampoTiempoEditor(modelo: modelo, etiqueta: L("Termina"), mostrarEtiqueta: etiquetas, valor: modelo.proyecto.bloquesTapar[i].fin,
                              activo: true, fps: modelo.fps, duracion: duracion, vuelta: .bloque(esFin: true), dibujada: dibujada) { t, r in
                modelo.fijarFinTapar(i, t, enRafaga: r)
            }
            BotonFila(titulo: L("Agregar zona")) { modelo.agregarZonaTapar(i) }
                .help(L("Tapa otra parte de la pantalla durante esta misma tapa"))
            BotonFila(titulo: botonActivar(todosDesactivados: !f.activo)) { modelo.ejecutar(.activarVarios(.tapar, [i], !f.activo)) }
                .help(L("Desactivada, la tapa queda en la barra pero no tapa nada"))
            BotonFila(titulo: L("Quitar tapa"), tecla: "⌫") { modelo.ejecutar(.quitarTapar(i)) }
            if ayuda {
                Text(f.ayuda).font(.system(size: 12.5)).foregroundStyle(PaletaEditor.gris.color).lineLimit(1)
            }
        }
    }
}

// MARK: Subtítulos

/// `.ajustes` de un subtítulo: el texto (se confirma con Return o al salir del campo, en un paso de deshacer), Empieza,
/// Termina y Quitar.
struct FilaDeSubtitulo: View {
    let modelo: ModeloEditor
    let f: FilaSubtitulo
    let i: Int
    var ayuda = true
    var dibujada = false
    @State private var texto = ""
    @FocusState private var escribiendo: Bool

    var body: some View {
        if modelo.proyecto.bloquesSubtitulos.indices.contains(i) { fila }
    }

    /// Lo escrito va al proyecto letra por letra, en una ráfaga que deja un solo paso de deshacer: así no se pierde nada aunque
    /// se haga clic en otro subtítulo sin apretar Return. Return o salir del campo cierran la ráfaga.
    private func escribir(_ nuevo: String) {
        guard modelo.proyecto.bloquesSubtitulos.indices.contains(i), modelo.proyecto.bloquesSubtitulos[i].texto != nuevo else { return }
        modelo.cambiarDeCampo(enRafaga: true) { $0.cambiarTextoSubtitulo(i, nuevo) }
    }

    private func confirmar() { modelo.cerrarCampo(cancelando: false) }

    @ViewBuilder private var fila: some View {
        let duracion = modelo.eventos.duracion
        HStack(spacing: 12) {
            TextField("", text: $texto)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .padding(.horizontal, 8).frame(width: 420, height: 26)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(PaletaEditor.linea.color, lineWidth: 1))
                .focused($escribiendo)
                .onSubmit { confirmar() }
                .onChange(of: escribiendo) { _, ahora in if !ahora { confirmar() } }
                .onChange(of: texto) { _, nuevo in if escribiendo { escribir(nuevo) } }
                .onAppear { texto = f.texto }
                .onChange(of: f.texto) { _, nuevo in if !escribiendo { texto = nuevo } }
                .accessibilityLabel(L("Texto del subtítulo"))
            CampoTiempoEditor(modelo: modelo, etiqueta: L("Empieza"), valor: modelo.proyecto.bloquesSubtitulos[i].inicio,
                              activo: true, fps: modelo.fps, duracion: duracion, vuelta: .bloque(esFin: false), dibujada: dibujada) { t, r in
                modelo.fijarInicioSubtitulo(i, t, enRafaga: r)
            }
            CampoTiempoEditor(modelo: modelo, etiqueta: L("Termina"), valor: modelo.proyecto.bloquesSubtitulos[i].fin,
                              activo: true, fps: modelo.fps, duracion: duracion, vuelta: .bloque(esFin: true), dibujada: dibujada) { t, r in
                modelo.fijarFinSubtitulo(i, t, enRafaga: r)
            }
            BotonFila(titulo: L("Quitar"), tecla: "⌫") { modelo.ejecutar(.quitarSubtitulo(i)) }
            if ayuda {
                Text(f.ayuda).font(.system(size: 12.5)).foregroundStyle(PaletaEditor.gris.color).lineLimit(1)
            }
        }
    }
}

// MARK: Varios

/// Varios zooms o varias tapas elegidos juntos: Activar o Desactivar, Quitar (⌫) y la ayuda de cómo se eligen.
struct FilaDeGrupo: View {
    let modelo: ModeloEditor
    let f: FilaGrupo
    var ayuda = true

    var body: some View {
        HStack(spacing: 12) {
            BotonFila(titulo: botonActivar(todosDesactivados: f.todosDesactivados)) {
                modelo.ejecutar(.activarVarios(f.barra, f.indices, f.todosDesactivados))
            }
            BotonFila(titulo: L("Quitar"), tecla: "⌫") { modelo.ejecutar(.quitarVarios(f.barra, f.indices)) }
            if ayuda {
                Text(f.ayuda).font(.system(size: 12.5)).foregroundStyle(PaletaEditor.gris.color).lineLimit(1)
            }
        }
    }
}

// MARK: Cámara

/// `.esquinas` de la maqueta: cuatro recuadros de 18 × 11 pt en dos columnas; el de la esquina actual va en tinta.
private struct GrupoEsquinas: View {
    let actual: Esquina?
    let elegir: (Esquina) -> Void
    private let orden: [[Esquina]] = [[.superiorIzquierda, .superiorDerecha], [.inferiorIzquierda, .inferiorDerecha]]

    var body: some View {
        VStack(spacing: 3) {
            ForEach(Array(orden.enumerated()), id: \.offset) { _, fila in
                HStack(spacing: 3) {
                    ForEach(fila, id: \.self) { e in
                        let encendida = actual == e
                        Button { elegir(e) } label: {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(encendida ? PaletaEditor.texto.color : PaletaEditor.suave.color)
                                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(PaletaEditor.linea.color, lineWidth: encendida ? 0 : 1))
                                .frame(width: 18, height: 11)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(L("Esquina \(nombreEsquinaCompleto(e))"))
                        .accessibilityLabel(nombreEsquinaCompleto(e))
                    }
                }
            }
        }
        .padding(3)
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(PaletaEditor.linea.color, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Esquina"))
        .fixedSize()
    }
}

/// `.ajustes` de un bloque de cámara: Posición (con las cuatro esquinas si es Esquina), Empieza, Termina y Transición.
struct FilaDeCamara: View {
    let modelo: ModeloEditor
    let f: FilaCamara
    let i: Int
    var ayuda = true
    var etiquetas = true
    var dibujada = false

    private var esquinaActual: Esquina? {
        if case .esquina(let e) = f.posicion { return e }
        return nil
    }

    // Al quitar el bloque, SwiftUI puede redibujar esta fila una vez más con su `i` de antes, antes de que la fila de
    // ajustes la saque (cierre del 2026-12-09 con ⌫ en Cámara): sin el bloque no dibuja nada.
    var body: some View {
        if modelo.proyecto.camara.indices.contains(i) { fila }
    }

    @ViewBuilder private var fila: some View {
        let duracion = modelo.eventos.duracion, esquina = esquinaActual
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                if etiquetas { Text(L("Posición")).font(.system(size: 12.5)).foregroundStyle(PaletaEditor.gris.color) }
                Segmentos(opciones: [
                    .init(titulo: L("Grande"), encendida: f.posicion == .grande) { modelo.cambiarPosicionCamara(i, .grande) },
                    .init(titulo: L("Esquina"), encendida: esquina != nil) {
                        // Venía de otra posición: la inferior derecha, como en un bloque nuevo.
                        if esquina == nil { modelo.cambiarPosicionCamara(i, .esquina(.inferiorDerecha)) }
                    },
                    .init(titulo: L("Oculta"), encendida: f.posicion == .oculta) { modelo.cambiarPosicionCamara(i, .oculta) },
                ], compacto: !etiquetas)
            }
            .fixedSize()
            if esquina != nil {
                GrupoEsquinas(actual: esquina) { modelo.cambiarPosicionCamara(i, .esquina($0)) }
            }
            CampoTiempoEditor(modelo: modelo, etiqueta: L("Empieza"), mostrarEtiqueta: etiquetas, valor: modelo.proyecto.camara[i].inicio,
                              activo: f.empiezaActiva, fps: modelo.fps, duracion: duracion, vuelta: .bloque(esFin: false), dibujada: dibujada) { t, r in
                modelo.fijarInicioCamara(i, t, enRafaga: r)
            }
            CampoTiempoEditor(modelo: modelo, etiqueta: L("Termina"), mostrarEtiqueta: etiquetas, valor: modelo.proyecto.camara[i].fin,
                              activo: f.terminaActiva, fps: modelo.fps, duracion: duracion, vuelta: .bloque(esFin: true), dibujada: dibujada) { t, r in
                modelo.fijarFinCamara(i, t, enRafaga: r)
            }
            CampoNumero(modelo: modelo, etiqueta: L("Transición"), valor: f.transicion, unidad: "s", dibujada: dibujada, mostrarEtiqueta: etiquetas,
                        ayuda: L("Cuánto tarda la cámara en llegar a esta posición"),
                        leer: confirmarCampoTransicion, paso: { v, flecha, mayusculas in pasoCampoTransicion(v, flecha: flecha, mayusculas: mayusculas) }) { s, r in
                modelo.cambiarTransicionCamara(i, s, enRafaga: r)
            }
            if ayuda {
                Text(f.ayuda).font(.system(size: 12.5)).foregroundStyle(PaletaEditor.gris.color).lineLimit(1)
            }
        }
    }
}

// MARK: Audio

/// La caja "%" del volumen: 0 a 200, de 5 en 5 y de 25 en 25 con ⇧ (`pasoCampoPorcentaje`). `valor` es el porcentaje.
private struct CampoVolumen: View {
    let modelo: ModeloEditor
    let etiqueta: String
    let valor: Int
    var dibujada = false
    var mostrarEtiqueta = true
    /// Confirmar aplica aunque el número no cambie (el rango no tiene volumen propio: decide quien aplica).
    var aplicarSiempre = false
    /// Lo que decide aplicar: el porcentaje y si va dentro de una ráfaga de flechas.
    let aplicar: (Int, Bool) -> Void

    var body: some View {
        Campo(etiqueta: mostrarEtiqueta ? L("Volumen") : nil) {
            CajaCampo(etiqueta: etiqueta, texto: "\(valor)", ancho: 36, unidad: "%", dibujada: dibujada,
                      confirmar: { s in
                          let v = confirmarCampoPorcentaje(s, actual: valor, maximo: 200)
                          if aplicarSiempre || v != valor { aplicar(v, modelo.gestoDeCampoAbierto) }
                          modelo.cerrarCampo(cancelando: false)
                      },
                      paso: { flecha, mayusculas, s, enRafaga in
                          let v = pasoCampoPorcentaje(confirmarCampoPorcentaje(s, actual: valor, maximo: 200), flecha: flecha,
                                                      mayusculas: mayusculas, maximo: 200, pasoMayusculas: 25)
                          aplicar(v, enRafaga)
                          return "\(v)"
                      },
                      cancelar: { modelo.cerrarCampo(cancelando: true) })
        }
    }
}

/// La caja "s" de un fundido de la música (`pasoCampoFundido`, `confirmarCampoFundido`), entre `minimo` y `maximo` segundos.
private struct CampoFundido: View {
    let modelo: ModeloEditor
    let etiqueta: String
    let valor: Double
    let minimo: Double, maximo: Double
    let ayuda: String
    var dibujada = false
    var mostrarEtiqueta = true
    let aplicar: (Double, Bool) -> Void

    var body: some View {
        CampoNumero(modelo: modelo, etiqueta: etiqueta, valor: valor, unidad: "s", dibujada: dibujada, mostrarEtiqueta: mostrarEtiqueta,
                    ayuda: ayuda,
                    leer: { s, actual in confirmarCampoFundido(s, actual: actual, minimo: minimo, maximo: maximo) },
                    paso: { v, flecha, mayusculas in pasoCampoFundido(v, flecha: flecha, mayusculas: mayusculas, minimo: minimo, maximo: maximo) },
                    aplicar: aplicar)
    }
}

/// `.ajustes` de un tramo de volumen: Empieza, Termina, Volumen, Silenciar (o Devolver al 100 %) y Quitar tramo. Un tramo de
/// Música suma su Entrada y su Salida.
struct FilaDeTramo: View {
    let modelo: ModeloEditor
    let f: FilaTramo
    let carril: Carril
    let i: Int
    var ayuda = true
    var etiquetas = true
    var dibujada = false

    // Al quitar el bloque, SwiftUI puede redibujar esta fila una vez más con su `i` de antes, antes de que la fila de
    // ajustes la saque (cierre del 2026-12-09 con ⌫ en Cámara): sin el bloque no dibuja nada.
    var body: some View {
        if modelo.proyecto.tramos(carril).indices.contains(i) { fila }
    }

    @ViewBuilder private var fila: some View {
        let duracion = modelo.eventos.duracion
        let tramo = modelo.proyecto.tramos(carril)[i]
        HStack(spacing: 12) {
            CampoTiempoEditor(modelo: modelo, etiqueta: L("Empieza"), mostrarEtiqueta: etiquetas, valor: tramo.inicio,
                              activo: true, fps: modelo.fps, duracion: duracion, vuelta: .bloque(esFin: false), dibujada: dibujada) { t, r in
                modelo.fijarInicioTramo(carril, i, t, enRafaga: r)
            }
            CampoTiempoEditor(modelo: modelo, etiqueta: L("Termina"), mostrarEtiqueta: etiquetas, valor: tramo.fin,
                              activo: true, fps: modelo.fps, duracion: duracion, vuelta: .bloque(esFin: true), dibujada: dibujada) { t, r in
                modelo.fijarFinTramo(carril, i, t, enRafaga: r)
            }
            CampoVolumen(modelo: modelo, etiqueta: etiquetaCampoVolumen, valor: f.volumen, dibujada: dibujada, mostrarEtiqueta: etiquetas) { v, r in
                modelo.cambiarVolumenTramo(carril, i, Double(v) / 100, enRafaga: r)
            }
            if let entrada = f.entrada, let salida = f.salida {
                CampoFundido(modelo: modelo, etiqueta: L("Entrada"), valor: entrada, minimo: MusicaProyecto.fundidoTramoMinimo,
                             maximo: MusicaProyecto.fundidoTramoMaximo, ayuda: ayudaEntradaTramo, dibujada: dibujada,
                             mostrarEtiqueta: etiquetas) { s, r in
                    modelo.fijarFundidoTramo(carril, i, entrada: true, s, enRafaga: r)
                }
                CampoFundido(modelo: modelo, etiqueta: L("Salida"), valor: salida, minimo: MusicaProyecto.fundidoTramoMinimo,
                             maximo: MusicaProyecto.fundidoTramoMaximo, ayuda: ayudaSalidaTramo, dibujada: dibujada,
                             mostrarEtiqueta: etiquetas) { s, r in
                    modelo.fijarFundidoTramo(carril, i, entrada: false, s, enRafaga: r)
                }
            }
            BotonFila(titulo: f.botonSilencio, tecla: "S") { modelo.ejecutar(.alternarSilencio(carril, i)) }
            BotonFila(titulo: L("Quitar tramo"), tecla: "⌫") { modelo.ejecutar(.quitarTramo(carril, i)) }
            if ayuda {
                Text(f.ayuda).font(.system(size: 12.5)).foregroundStyle(PaletaEditor.gris.color).lineLimit(1)
            }
        }
    }
}

/// `.ajustes` de un rango de Audio: desde y hasta, Volumen (confirmar pone un tramo con ese volumen y lo elige), Silenciar,
/// Cortar el rango y Descartar rango. En Música no se corta (la música no es parte de la grabación) y, si cabe, la fila
/// cuenta que se puede tirar de la línea.
struct FilaDeRangoAudio: View {
    let modelo: ModeloEditor
    let f: FilaRango
    var carril = Carril.voz
    var dibujada = false

    var body: some View {
        if carril == .musica {
            ViewThatFits(in: .horizontal) {
                fila(ayuda: true)
                fila(ayuda: false)
            }
        } else {
            fila(ayuda: false)
        }
    }

    private func fila(ayuda: Bool) -> some View {
        HStack(spacing: 16) {
            let partes = f.desdeHasta.components(separatedBy: " a ")
            HStack(spacing: 4) {
                ForEach(Array(partes.enumerated()), id: \.offset) { k, p in
                    if k > 0 { Text("a").foregroundStyle(PaletaEditor.gris.color) }
                    Text(p).fontWeight(.semibold).foregroundStyle(PaletaEditor.texto.color)
                }
            }
            .font(.system(size: 12.5)).monospacedDigit().fixedSize()
            // Un rango no tiene volumen propio: la caja arranca en 100 % y, al confirmar, el rango se vuelve un tramo y la fila pasa
            // a ser la de ese tramo. Las flechas de la caja lo hacen de inmediato; ↑ y ↓ dentro del campo solo mueven el número.
            // En 100 % sin tramos debajo, confirmar no cambia nada (un clic dentro y fuera de la caja no ensucia el historial).
            CampoVolumen(modelo: modelo, etiqueta: etiquetaCampoVolumenRango, valor: 100, dibujada: dibujada, aplicarSiempre: true) { v, enRafaga in
                if enRafaga { return }
                if v != 100 || modelo.rangoDeAudioPisaTramos { modelo.ponerTramoEnRango(volumen: Double(v) / 100) }
            }
            BotonFila(titulo: L("Silenciar"), tecla: "S") { if let r = modelo.rango { modelo.ejecutar(.silenciarRango(r)) } }
            if carril != .musica { BotonFila(titulo: L("Cortar el rango"), tecla: "⌫") { modelo.cortarRangoMarcado() } }
            BotonFila(titulo: L("Descartar rango"), tecla: "esc") { modelo.rango = nil }
            if ayuda {
                Text(ayudaRangoMusica).font(.system(size: 12.5)).foregroundStyle(PaletaEditor.gris.color).lineLimit(1)
            }
        }
    }
}

/// `.ajustes` de la música completa: su Entrada y su Salida (los fundidos del comienzo y del final del video).
struct FilaDeMusica: View {
    let modelo: ModeloEditor
    let f: FilaMusica
    var ayuda = true
    var dibujada = false

    var body: some View {
        HStack(spacing: 12) {
            CampoFundido(modelo: modelo, etiqueta: L("Entrada"), valor: f.entrada, minimo: 0, maximo: MusicaProyecto.fundidoPuntaMaximo,
                         ayuda: ayudaEntradaMusica, dibujada: dibujada) { s, r in
                modelo.fijarFundidoMusica(entrada: true, s, enRafaga: r)
            }
            CampoFundido(modelo: modelo, etiqueta: L("Salida"), valor: f.salida, minimo: 0, maximo: MusicaProyecto.fundidoPuntaMaximo,
                         ayuda: ayudaSalidaMusica, dibujada: dibujada) { s, r in
                modelo.fijarFundidoMusica(entrada: false, s, enRafaga: r)
            }
            BotonFila(titulo: L("Dividir"), tecla: "C") { modelo.ejecutar(.dividirMusica) }
                .help(ayudaDividirMusica)
            if ayuda {
                Text(f.ayuda).font(.system(size: 12.5)).foregroundStyle(PaletaEditor.gris.color).lineLimit(1)
            }
        }
    }
}

// MARK: Cambios que hacen los campos y los botones

extension ModeloEditor {
    /// Deja el zoom "Fijo" en el punto donde estaba el mouse a mitad del bloque (decisión 6). Si ya era fijo no lo mueve.
    func fijarZoom(_ i: Int) {
        guard proyecto.zooms.indices.contains(i) else { return }
        if case .fijo = proyecto.zooms[i].modo { return }
        let centro = centroAlFijar(proyecto.zooms[i], pista: pistaZoom, area: eventos.tamanoPuntos)
        cambiarModoZoom(i, .fijo(centro: centro))
    }

    /// Nivel y transición del zoom elegido a todos los zooms; un paso de deshacer.
    func aplicarZoomATodos(desde i: Int) {
        guard proyecto.zooms.indices.contains(i) else { return }
        cambiar { $0.aplicarZoomATodos(desde: i) }
        avisar(.aplicadoATodos(proyecto.zooms.count))
    }

    func cambiarNivelZoom(_ i: Int, _ n: Double, enRafaga: Bool) {
        cambiarDeCampo(enRafaga: enRafaga) { $0.cambiarZoom(i, nivel: n) }
    }

    func cambiarTransicionZoom(_ i: Int, _ s: Double, enRafaga: Bool) {
        cambiarDeCampo(enRafaga: enRafaga) { $0.cambiarZoom(i, transicion: s) }
    }

    func cambiarTransicionCamara(_ i: Int, _ s: Double, enRafaga: Bool) {
        cambiarDeCampo(enRafaga: enRafaga) { $0.cambiarCamara(i, transicion: s) }
    }

    /// Devuelven el valor que quedó, que puede ser otro si un vecino o el mínimo del bloque lo limitaron.
    func fijarInicioZoom(_ i: Int, _ t: Double, enRafaga: Bool) -> Double {
        let duracion = eventos.duracion, fps = fps
        cambiarDeCampo(enRafaga: enRafaga) { $0.fijarBordeZoom(i, inicio: true, a: t, duracion: duracion, fps: fps) }
        return proyecto.zooms.indices.contains(i) ? proyecto.zooms[i].inicio : t
    }

    func fijarFinZoom(_ i: Int, _ t: Double, enRafaga: Bool) -> Double {
        let duracion = eventos.duracion, fps = fps
        cambiarDeCampo(enRafaga: enRafaga) { $0.fijarBordeZoom(i, inicio: false, a: t, duracion: duracion, fps: fps) }
        return proyecto.zooms.indices.contains(i) ? proyecto.zooms[i].fin : t
    }

    /// El borde de un bloque de cámara es el límite que comparte con su vecino: Empieza mueve el límite con el anterior y
    /// Termina el límite con el siguiente (en el primero y el último bloque esos campos están inactivos).
    func fijarInicioCamara(_ i: Int, _ t: Double, enRafaga: Bool) -> Double {
        let fps = fps
        guard i > 0, proyecto.camara.indices.contains(i) else { return proyecto.camara.indices.contains(i) ? proyecto.camara[i].inicio : t }
        cambiarDeCampo(enRafaga: enRafaga) { $0.moverLimiteCamara(i - 1, a: t, fps: fps) }
        return proyecto.camara.indices.contains(i) ? proyecto.camara[i].inicio : t
    }

    func fijarFinCamara(_ i: Int, _ t: Double, enRafaga: Bool) -> Double {
        let fps = fps
        guard proyecto.camara.indices.contains(i), i + 1 < proyecto.camara.count else {
            return proyecto.camara.indices.contains(i) ? proyecto.camara[i].fin : t
        }
        cambiarDeCampo(enRafaga: enRafaga) { $0.moverLimiteCamara(i, a: t, fps: fps) }
        return proyecto.camara.indices.contains(i) ? proyecto.camara[i].fin : t
    }
}
