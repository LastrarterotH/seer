import Foundation

// Lo elegido en la línea de tiempo y lo que hacen las teclas de edición con ello. Lógica pura, con pruebas.

/// Los carriles de la barra Audio. Voz y Apps son audio grabado; Música es la de fondo, que se genera.
enum Carril: String, Codable, Equatable { case voz, apps, musica }

/// Lo elegido. Decisión 13: un bloque por su índice en su lista.
/// `.musica` es la música entera (su entrada y su salida), que se elige en su cabecera o en los aros de sus puntas.
/// `grupo`: dos o más zooms, o dos o más tapas (Varios.swift); los índices van ordenados y sin repetir. Uno solo es `.zoom` o
/// `.tapar`, como siempre.
enum Seleccion: Equatable {
    case pedazo(Int), zoom(Int), camara(Int), tramo(Carril, Int), musica, tapar(Int), grupo(BarraEditor, [Int]), subtitulo(Int)
}

/// Las barras de la línea de tiempo.
enum BarraEditor: Equatable { case contenido, audio(Carril), zoom, tapar, subtitulos, camara }

/// Contenido, un carril de Audio por cada carril con audio grabado, el de Música si la música de fondo está encendida,
/// Zoom, Tapar (siempre, como Zoom: así se ve que se puede), y Cámara solo si `eventos.camaraInicio` existe y el proyecto
/// tiene bloques de cámara.
func barrasDelEditor(eventos: Eventos, proyecto: Proyecto, carriles: [Carril]) -> [BarraEditor] {
    var b: [BarraEditor] = [.contenido] + carriles.filter { $0 != .musica }.map(BarraEditor.audio)
    if pistaMusicaVisible(proyecto) { b.append(.audio(.musica)) }
    b.append(.zoom)
    b.append(.tapar)
    // Subtítulos: con voz grabada (de ahí salen), o si el proyecto ya los tiene.
    if carriles.contains(.voz) || !proyecto.bloquesSubtitulos.isEmpty { b.append(.subtitulos) }
    if eventos.camaraInicio != nil, !proyecto.camara.isEmpty { b.append(.camara) }
    return b
}

/// La pista de Música está en la línea de tiempo: con la música de fondo encendida.
func pistaMusicaVisible(_ p: Proyecto) -> Bool { p.audio.musica?.encendida == true }

/// Un rango marcado sobre una barra, en segundos de la grabación.
struct RangoMarcado: Equatable { var barra: BarraEditor; var inicio, fin: Double }

/// La selección si su bloque sigue existiendo; si no, nil (decisión 13 de 3A, para todas las barras).
func seleccionValida(_ s: Seleccion?, proyecto: Proyecto) -> Seleccion? {
    guard let s else { return nil }
    let existe: Bool
    switch s {
    case .pedazo(let i): existe = proyecto.contenido.indices.contains(i)
    case .zoom(let i): existe = proyecto.zooms.indices.contains(i)
    case .camara(let i): existe = proyecto.camara.indices.contains(i)
    case .tramo(let carril, let i):
        // Un tramo de Música vale mientras su pista esté a la vista: con la música apagada no hay dónde verlo.
        existe = proyecto.tramos(carril).indices.contains(i) && (carril != .musica || pistaMusicaVisible(proyecto))
    case .musica:
        existe = proyecto.audio.musica?.encendida == true
    case .tapar(let i): existe = proyecto.bloquesTapar.indices.contains(i)
    case .subtitulo(let i): existe = proyecto.bloquesSubtitulos.indices.contains(i)
    case .grupo(let b, let idx):
        // Los que siguen existiendo; si queda uno, pasa a ser la selección de ese bloque.
        let n = cuantosBloques(b, proyecto)
        return seleccionDeGrupo(b, idx.filter { $0 >= 0 && $0 < n })
    }
    return existe ? s : nil
}

/// ¿`t` (segundos de la grabación) está dentro del zoom? El rango es cerrado, con medio cuadro de tolerancia a cada lado.
func zoomContiene(_ z: BloqueZoom, t: Double, fps: Int) -> Bool {
    let medio = 0.5 / Double(max(fps, 1)) + 1e-9
    return t >= z.inicio - medio && t <= z.fin + medio
}

/// El zoom elegido se suelta cuando el cabezal sale de él (`zoomContiene`). Solo los zooms; lo demás (y nil) queda igual.
/// Un índice que ya no existe también suelta. El cabezal y el zoom van en segundos de la grabación.
func seleccionTrasMoverCabezal(_ s: Seleccion?, cabezal: Double, proyecto: Proyecto, fps: Int) -> Seleccion? {
    // Una tapa, igual que un zoom: sus zonas se editan sobre el cuadro del cabezal, y fuera de ella no hay qué mostrar.
    if case .tapar(let i)? = s {
        guard proyecto.bloquesTapar.indices.contains(i) else { return nil }
        return taparContiene(proyecto.bloquesTapar[i], t: cabezal, fps: fps) ? s : nil
    }
    guard case .zoom(let i)? = s else { return s }
    guard proyecto.zooms.indices.contains(i) else { return nil }
    return zoomContiene(proyecto.zooms[i], t: cabezal, fps: fps) ? s : nil
}

/// El proyecto con el que se compone la vista previa: sin el zoom elegido (que se ve como recuadro) y con los demás. Sin un
/// zoom elegido válido, el proyecto tal cual.
func proyectoParaVistaPrevia(_ p: Proyecto, seleccion: Seleccion?) -> Proyecto {
    // Con una tapa elegida, la grabación entera y sin esa tapa: se ve qué hay debajo para calzar las zonas, que se ven como
    // recuadros (`zonasVisibles`). Las otras tapas sí se ven.
    if case .tapar(let i)? = seleccion, p.bloquesTapar.indices.contains(i) {
        var q = p
        q.zooms = []
        q.bloquesTapar.remove(at: i)
        q.estilo.proporcion = proporcionParaVistaPrevia(p, seleccion: seleccion)
        return q
    }
    guard case .zoom(let i)? = seleccion, p.zooms.indices.contains(i) else { return p }
    var q = p
    q.zooms.remove(at: i)
    // Redes: la grabación entera, sin ningún zoom, para ver dónde cae el recuadro (que tiene la forma del cuadro).
    if p.estilo.proporcion.recortaLaGrabacion { q.zooms = [] }
    q.estilo.proporcion = proporcionParaVistaPrevia(p, seleccion: seleccion)
    return q
}

/// La proporción con que se ve la vista previa. En las de redes, con un zoom o una tapa elegidos, "Como la grabación": el
/// cuadro de redes muestra solo una parte, y para ubicar el recuadro del zoom o las zonas de la tapa hay que ver la
/// grabación entera. Si no, la del proyecto.
func proporcionParaVistaPrevia(_ p: Proyecto, seleccion: Seleccion?) -> ProporcionCuadro {
    guard p.estilo.proporcion.recortaLaGrabacion else { return p.estilo.proporcion }
    switch seleccion {
    case .zoom(let i)? where p.zooms.indices.contains(i): return .grabacion
    case .tapar(let i)? where p.bloquesTapar.indices.contains(i): return .grabacion
    default: return p.estilo.proporcion
    }
}

/// El recuadro del zoom elegido se ve solo si `t` (el instante que muestra la vista) está dentro de ese zoom.
func recuadroVisible(seleccion: Seleccion?, t: Double, proyecto: Proyecto, fps: Int) -> Bool {
    guard case .zoom(let i)? = seleccion, proyecto.zooms.indices.contains(i) else { return false }
    return zoomContiene(proyecto.zooms[i], t: t, fps: fps)
}

/// Las zonas de la tapa elegida se ven solo si `t` (el instante que muestra la vista) está dentro de esa tapa.
func zonasVisibles(seleccion: Seleccion?, t: Double, proyecto: Proyecto, fps: Int) -> Bool {
    guard case .tapar(let i)? = seleccion, proyecto.bloquesTapar.indices.contains(i) else { return false }
    return taparContiene(proyecto.bloquesTapar[i], t: t, fps: fps)
}

/// `t` llevado a [inicio, fin] de la tapa y redondeado a un cuadro (como `tiempoDentroDeZoom`).
func tiempoDentroDeTapar(_ t: Double, tapa: BloqueTapar, fps: Int) -> Double {
    let f = Double(max(fps, 1))
    return (min(max(t, tapa.inicio), tapa.fin) * f).rounded() / f
}

/// `t` llevado a [inicio, fin] del zoom y redondeado a un cuadro. Por la tolerancia de medio cuadro de
/// `seleccionTrasMoverCabezal`, el resultado siempre cuenta como dentro.
func tiempoDentroDeZoom(_ t: Double, zoom: BloqueZoom, fps: Int) -> Double {
    let f = Double(max(fps, 1))
    return (min(max(t, zoom.inicio), zoom.fin) * f).rounded() / f
}

enum OrdenEditor: Equatable {
    case dividirContenido, dividirCamara, dividirMusica, alternarCorte(Int), cortarRango(RangoMarcado), agregarZoom
    case tramoEnRango(RangoMarcado)                                             // C sobre un rango de Música: su tramo al 100 %
    case quitarZoom(Int), quitarCamara(Int), velocidad(Int, Double), agregarTapar, quitarTapar(Int), moverTapar(Int, Int)
    case quitarVarios(BarraEditor, [Int]), activarVarios(BarraEditor, [Int], Bool)  // zooms o tapas elegidos juntos
    case quitarSubtitulo(Int), moverSubtitulo(Int, Int)
    case moverPedazo(Int, Int), moverZoom(Int, Int), moverCamara(Int, Int)      // cuadros (±1)
    case silenciarRango(RangoMarcado), alternarSilencio(Carril, Int), quitarTramo(Carril, Int)
    case moverTramo(Carril, Int, Int)                                           // cuadros (±1)
    case aviso(AvisoEditor)
}

/// La velocidad de un pedazo por tecla. Un pedazo cortado no sale en el video final: no cambia y devuelve el aviso
/// (los controles de la fila también están apagados). Un índice que ya no existe no hace nada.
func velocidadPorTecla(_ p: inout Proyecto, pedazo i: Int, _ v: Double) -> AvisoEditor? {
    guard p.contenido.indices.contains(i) else { return nil }
    if p.contenido[i].cortado { return .pedazoCortado }
    p.cambiarVelocidad(i, v)
    return nil
}

/// Qué hace una tecla de edición con lo elegido (diseño 3.4 y 3.5). nil: la tecla no es de edición
/// (Espacio, flechas, J K L, lupa, ?, Esc, que siguen como en 3A).
func ordenTecla(_ a: AccionTecla, seleccion: Seleccion?, rango: RangoMarcado?) -> OrdenEditor? {
    switch a {
    case .dividir:
        if case .camara = seleccion { return .dividirCamara }
        // Con la música elegida (entera o uno de sus tramos), C la divide a ella; con un rango marcado en su pista, lo
        // separa como tramo.
        if case .musica = seleccion { return .dividirMusica }
        if case .tramo(.musica, _) = seleccion { return .dividirMusica }
        if seleccion == nil, let r = rango, r.barra == .audio(.musica) { return .tramoEnRango(r) }
        return .dividirContenido
    case .quitar:
        switch seleccion {
        case .pedazo(let i): return .alternarCorte(i)
        case .zoom(let i): return .quitarZoom(i)
        case .camara(let i): return .quitarCamara(i)
        case .tramo(let c, let i): return .quitarTramo(c, i)
        case .tapar(let i): return .quitarTapar(i)
        case .grupo(let b, let idx): return .quitarVarios(b, idx)
        case .subtitulo(let i): return .quitarSubtitulo(i)
        case .musica: return .aviso(.eligeAlgo)
        case nil:
            guard let r = rango else { return .aviso(.eligeAlgo) }
            switch r.barra {
            case .audio(.musica): return .aviso(.musicaNoSeCorta)     // la música no se corta: se silencia
            case .contenido, .audio: return .cortarRango(r)
            case .zoom, .tapar, .subtitulos, .camara: return .aviso(.eligeAlgo)
            }
        }
    case .zoom:
        return .agregarZoom
    case .tapar:
        return .agregarTapar
    case .velocidad(let v):
        if case .pedazo(let i) = seleccion { return .velocidad(i, v) }
        return .aviso(.eligeAlgo)
    case .silenciar:
        if case .tramo(let c, let i) = seleccion { return .alternarSilencio(c, i) }
        if let r = rango, case .audio = r.barra { return .silenciarRango(r) }
        return .aviso(.eligeAudio)
    case .moverElegido(let n):
        switch seleccion {
        case .pedazo(let i): return .moverPedazo(i, n)
        case .zoom(let i): return .moverZoom(i, n)
        case .camara(let i): return .moverCamara(i, n)
        case .tramo(let c, let i): return .moverTramo(c, i, n)
        case .tapar(let i): return .moverTapar(i, n)
        case .grupo: return .aviso(.unoALaVez)
        case .subtitulo(let i): return .moverSubtitulo(i, n)
        case .musica, nil: return .aviso(.eligeAlgo)
        }
    default:
        return nil
    }
}
