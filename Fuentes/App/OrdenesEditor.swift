import Foundation

// Las órdenes de edición que salen de las teclas (y, en las tareas siguientes, de los menús y los gestos).
// Qué orden toca la decide `ordenTecla` (Nucleo, con pruebas); aquí solo se aplica.

extension ModeloEditor {
    /// Un paso de deshacer por orden; deja `seleccion` válida. `.cortarRango(r)` corta el rango (`cortarElRango`), sea de
    /// Contenido o de Audio (imagen y sonido); `.dividirCamara` divide el bloque bajo el cabezal y lo deja elegido;
    /// `.silenciarRango(r)` pone un tramo al 0 % sobre el rango de Audio y lo deja elegido.
    func ejecutar(_ o: OrdenEditor) {
        switch o {
        case .dividirContenido:
            dividirAqui(cabezal)
        case .dividirCamara:
            dividirCamara(en: cabezal)
        case .dividirMusica:
            dividirMusica(en: cabezal)
        case .tramoEnRango(let r):
            guard r.barra == .audio(.musica) else { return }
            let duracion = eventos.duracion
            var indice: Int?
            cambiar { indice = $0.separarMusica(desde: r.inicio, hasta: r.fin, duracion: duracion, fps: fps) }
            if let indice {
                seleccion = .tramo(.musica, indice)
                rango = nil
                avisar(.tramoSeparado)
            } else {
                avisar(.tramoCorto)
            }
        case .alternarCorte(let i):
            cortarORecuperar(i)                     // ⌫ en un pedazo cortado recupera su costura entera
        case .cortarRango(let r):
            cortarElRango(r)
        case .silenciarRango(let r):
            guard case .audio(let carril) = r.barra else { return }
            var indice: Int?
            cambiar { indice = $0.ponerTramo(carril, desde: r.inicio, hasta: r.fin, volumen: 0, fps: fps) }
            if let indice {
                seleccion = .tramo(carril, indice)
                rango = nil
                avisar(.tramoSilenciado)
            } else {
                avisar(.tramoCorto)
            }
        case .alternarSilencio(let carril, let i):
            guard proyecto.tramos(carril).indices.contains(i) else { return }
            cambiar { $0.alternarSilencio(carril, i) }
            avisar(proyecto.tramos(carril)[i].volumen == 0 ? .tramoSilenciado : .tramoAlCien)
        case .quitarTramo(let carril, let i):
            guard proyecto.tramos(carril).indices.contains(i) else { return }
            cambiar { $0.quitarTramo(carril, i) }
            seleccion = nil
            avisar(.tramoQuitado)
        case .moverTramo(let carril, let i, let n):
            guard proyecto.tramos(carril).indices.contains(i) else { return }
            let destino = proyecto.tramos(carril)[i].inicio + Double(n) / Double(fps), duracion = eventos.duracion
            cambiar { $0.moverTramo(carril, i, aInicio: destino, duracion: duracion) }
        case .agregarZoom:
            let t = cabezal, duracion = eventos.duracion
            let encima = proyecto.zooms.contains { t >= $0.inicio - 1e-9 && t < $0.fin - 1e-9 }
            var indice: Int?
            cambiar { indice = $0.agregarZoom(en: t, duracion: duracion, fps: fps) }
            if let indice {
                seleccion = .zoom(indice)
                avisar(.zoomAgregado)
            } else {
                avisar(encima ? .yaHayZoom : .noCabeZoom)
            }
        case .agregarTapar:
            let t = cabezal, duracion = eventos.duracion
            let encima = proyecto.bloquesTapar.contains { t >= $0.inicio - 1e-9 && t < $0.fin - 1e-9 }
            var indice: Int?
            cambiar { indice = $0.agregarTapar(en: t, duracion: duracion, fps: fps) }
            if let indice {
                seleccion = .tapar(indice)
                rango = nil
                avisar(.taparAgregado)
            } else {
                avisar(encima ? .yaHayTapar : .noCabeTapar)
            }
        case .quitarSubtitulo(let i):
            guard proyecto.bloquesSubtitulos.indices.contains(i) else { return }
            cambiar { $0.quitarSubtitulo(i) }
            seleccion = nil
            avisar(.subtituloQuitado)
        case .moverSubtitulo(let i, let n):
            guard proyecto.bloquesSubtitulos.indices.contains(i) else { return }
            let destino = proyecto.bloquesSubtitulos[i].inicio + Double(n) / Double(fps), duracion = eventos.duracion
            cambiar { $0.moverSubtitulo(i, aInicio: destino, duracion: duracion) }
        case .quitarVarios(let barra, let idx):
            // Un solo paso de deshacer para todos; si ninguno existe, nada (ni un paso vacío).
            var prueba = proyecto
            let n = prueba.quitarVarios(barra, idx)
            guard n > 0 else { return }
            cambiar { $0.quitarVarios(barra, idx) }
            seleccion = nil
            avisar(.variosQuitados(barra, n))
        case .activarVarios(let barra, let idx, let activo):
            var prueba = proyecto
            let n = prueba.fijarActivos(barra, idx, activo)
            guard n > 0 else { return }
            cambiar { $0.fijarActivos(barra, idx, activo) }
            avisar(.activados(barra, n, activo))
        case .quitarTapar(let i):
            guard proyecto.bloquesTapar.indices.contains(i) else { return }
            cambiar { $0.quitarTapar(i) }
            seleccion = nil
            avisar(.taparQuitado)
        case .moverTapar(let i, let n):
            guard proyecto.bloquesTapar.indices.contains(i) else { return }
            let destino = proyecto.bloquesTapar[i].inicio + Double(n) / Double(fps), duracion = eventos.duracion
            cambiar { $0.moverTapar(i, aInicio: destino, duracion: duracion) }
            // Que el cabezal la acompañe: si no, la tapa se suelta al salir de él.
            let b = proyecto.bloquesTapar[i]
            if !taparContiene(b, t: cabezal, fps: fps) { cabezal = tiempoDentroDeTapar(cabezal, tapa: b, fps: fps) }
        case .quitarZoom(let i):
            guard proyecto.zooms.indices.contains(i) else { return }
            cambiar { $0.quitarZoom(i) }
            seleccion = nil
            avisar(.zoomQuitado)
        case .quitarCamara(let i):
            var quitado = false
            cambiar { quitado = $0.quitarCamara(i) }
            if quitado { seleccion = nil }
            avisar(quitado ? .camaraQuitada : .camaraUnBloque)
        case .velocidad(let i, let v):
            guard proyecto.contenido.indices.contains(i) else { return }
            var aviso: AvisoEditor?
            cambiar { aviso = velocidadPorTecla(&$0, pedazo: i, v) }
            if let aviso { avisar(aviso) }
        case .moverPedazo(let i, let n):
            guard proyecto.contenido.indices.contains(i) else { return }
            var valido = false
            cambiar { valido = $0.moverPedazo(i, en: Double(n) / Double(fps), fps: fps) }
            if !valido { avisar(.primeroYUltimo) }
        case .moverZoom(let i, let n):
            guard proyecto.zooms.indices.contains(i) else { return }
            let destino = proyecto.zooms[i].inicio + Double(n) / Double(fps), duracion = eventos.duracion
            cambiar { $0.moverZoom(i, aInicio: destino, duracion: duracion) }
        case .moverCamara(let i, let n):
            var valido = false
            cambiar { valido = $0.moverBloqueCamara(i, en: Double(n) / Double(fps), fps: fps) }
            if !valido { avisar(.primeroYUltimo) }
        case .aviso(let a):
            avisar(a)
        }
        seleccion = seleccionValida(seleccion, proyecto: proyecto)
    }

    /// Corta de r.inicio a r.fin con `Proyecto.cortarRango(desde:hasta:fps:)`: el único camino de la orden ⌫ y del menú
    /// "Cortar el rango", para rangos de Contenido y de Audio. Los de Zoom, Tapar y Cámara no cortan nada.
    func cortarElRango(_ r: RangoMarcado) {
        switch r.barra {
        case .contenido, .audio: break
        case .zoom, .tapar, .subtitulos, .camara: return
        }
        cambiarConservandoElegido { $0.cortarRango(desde: r.inicio, hasta: r.fin, fps: fps) }
        rango = nil
        avisar(.rangoCortado(r.inicio, r.fin))
    }

    /// Parte en `t` el bloque de cámara que lo contiene y deja elegido el que empieza ahí. Un paso de deshacer.
    func dividirCamara(en t: Double) {
        var dividido = false
        cambiar { dividido = $0.dividirCamara(en: t, fps: fps) }
        if dividido {
            seleccion = proyecto.camara.firstIndex { $0.inicio - 1e-9 <= t && t < $0.fin - 1e-9 }.map(Seleccion.camara)
            avisar(.camaraDividida(t))
        } else {
            avisar(proyecto.avisoSinDividirCamara(en: t))
        }
    }

    /// Divide la música en `t` y deja elegida la parte que empieza ahí: tirar de su línea le cambia el volumen solo a
    /// ella. Un paso de deshacer.
    func dividirMusica(en t: Double) {
        let duracion = eventos.duracion
        var resultado = DivisionMusica.sinMusica
        cambiar { resultado = $0.dividirMusica(en: t, duracion: duracion, fps: fps) }
        switch resultado {
        case .dividida(let i):
            seleccion = .tramo(.musica, i)
            rango = nil
            avisar(.musicaDividida(t))
        case .muyCerca:
            avisar(.musicaMuyCerca)
        case .sinMusica:
            break
        }
    }

    /// Las teclas de edición (C, ⌫, Z, 1 2 4 8, ⌥← ⌥→, Esc, ?). false si la tecla no es de aquí o no hay nada que soltar.
    func atenderEdicion(_ a: AccionTecla) -> Bool {
        // Con la hoja de atajos abierta, solo ? y Esc llegan; el resto no edita detrás de ella.
        if hojaAtajos, !teclaPasaConHoja(a) { return true }
        if let orden = ordenTecla(a, seleccion: seleccionValida(seleccion, proyecto: proyecto), rango: rango) {
            ejecutar(orden)
            return true
        }
        switch a {
        case .verAtajos:
            hojaAtajos.toggle()
        case .soltar:
            if hojaAtajos { hojaAtajos = false; return true }
            guard seleccion != nil || rango != nil else { return false }
            seleccion = nil
            rango = nil
        default:
            return false
        }
        return true
    }
}
