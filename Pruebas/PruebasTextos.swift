import Foundation

private let zona = TimeZone(identifier: "UTC")!
private let ahora = Date(timeIntervalSince1970: 1_796_684_400)      // 2026-12-07 23:00 UTC
private func fecha(_ dia: Int, _ h: Int, _ m: Int) -> Date {         // diciembre de 2026, UTC
    var c = DateComponents(); c.year = 2026; c.month = 12; c.day = dia; c.hour = h; c.minute = m
    var cal = Calendar(identifier: .gregorian); cal.timeZone = zona
    return cal.date(from: c)!
}
private func graba(_ n: String, dia: Int = 7, h: Int = 22, m: Int = 41, duracion: Double? = 125, bytes: Int64 = 1_800_000_000,
                   tipo: TipoFuente? = .zona) -> Grabacion {
    Grabacion(carpeta: URL(fileURLWithPath: "/tmp/\(n)"), fecha: fecha(dia, h, m), duracion: duracion, bytes: bytes, tipo: tipo)
}
private func tarjeta(_ t: TipoTarjeta) -> ContenidoTarjeta { contenido(t, ahora: ahora, zona: zona) }

func pruebasTextos() {
    prueba("textos: accesibilidad del recuadro del zoom") {
        let z = BloqueZoom(inicio: 0, fin: 1, nivel: 1.5, modo: .fijo(centro: CGPoint(x: 0.5, y: 0.5)))
        try igual(etiquetaRecuadro, "Recuadro del zoom")
        try igual(valorRecuadro(z), "1,5×, fijo")
        try igual(etiquetaAsaRecuadro(.superiorIzquierda), "Esquina superior izquierda del recuadro")
        try igual(etiquetaAsaRecuadro(.inferiorDerecha), "Esquina inferior derecha del recuadro")
    }
    prueba("textos: accesibilidad de la cámara en la vista previa") {
        try igual(etiquetaCamaraPrevia, "Cámara en la vista previa")
        try igual(ayudaCamaraPrevia, "Arrástrala a una esquina, o al centro para dejarla grande")
    }
    // MARK: Catálogo de tarjetas
    prueba("textos: grabación lista, sin y con silencio y con faltas") {
        let g = graba("a")
        try igual(tarjeta(.lista(ResumenGrabacion(grabacion: g))), ContenidoTarjeta(
            titulo: "Grabación lista", cuerpo: "Hoy, 22:41", segunda: "Zona, 2:05, 1,8 GB", acciones: [.exportar, .mostrarEnFinder]))
        var sinTipo = g; sinTipo.tipo = nil
        try igual(tarjeta(.lista(ResumenGrabacion(grabacion: sinTipo))).segunda, "2:05, 1,8 GB")
        let todo = tarjeta(.lista(ResumenGrabacion(grabacion: g, silencio: .todo)))
        try igual(todo.lineas, ["El micrófono no captó sonido"])
        try igual(todo.acciones, [.exportar, .mostrarEnFinder, .escuchar])
        let tramo = tarjeta(.lista(ResumenGrabacion(grabacion: g, faltas: [Falta(pieza: .camara, motivo: .noSeAbrio)], silencio: .tramo(24))))
        try igual(tramo.lineas, ["Sin cámara: no se pudo abrir.", "El micrófono estuvo sin sonido 0:24"])
    }
    prueba("textos: cortada, detenida por disco, no guardada y rescatada") {
        let r = ResumenGrabacion(grabacion: graba("b", duracion: 252))
        try igual(tarjeta(.cortada(r)), ContenidoTarjeta(titulo: "La grabación se cortó a los 4:12",
            cuerpo: "Lo grabado hasta ahí está a salvo.", acciones: [.exportar, .mostrarEnFinder]))
        try igual(tarjeta(.cortada(ResumenGrabacion(grabacion: graba("b", duracion: nil)))).titulo, "La grabación se cortó")
        try igual(tarjeta(.detenidaPorDisco(r)), ContenidoTarjeta(titulo: "La grabación se detuvo",
            cuerpo: "El disco se llenó. Lo grabado hasta ahí está a salvo.", acciones: [.mostrarEnFinder]))
        try igual(tarjeta(.noGuardada(detalle: "x")), ContenidoTarjeta(titulo: "La grabación no se guardó",
            cuerpo: "No llegó ninguna imagen de la pantalla. Vuelve a intentarlo.", acciones: [.detalles], invertida: true, detalle: "x"))
        try igual(tarjeta(.rescatada(ResumenGrabacion(grabacion: graba("c", duracion: 14)))), ContenidoTarjeta(
            titulo: "Grabación rescatada", cuerpo: "La app se cerró, pero lo grabado quedó a salvo (0:14).", acciones: [.exportar, .mostrarEnFinder]))
        try igual(tarjeta(.rescatada(ResumenGrabacion(grabacion: graba("c", duracion: nil)))).cuerpo,
                  "La app se cerró, pero lo grabado quedó a salvo.")
    }
    prueba("textos: errores al empezar") {
        let p0 = tarjeta(.errorAlEmpezar(.permisoPantalla, detalle: "d", ajustesAbiertos: false))
        try igual(p0, ContenidoTarjeta(titulo: "La grabación no empezó", cuerpo: "Falta el permiso para ver la pantalla.",
            segunda: "Después de darlo, Seer se tiene que volver a abrir.", acciones: [.abrirAjustesPantalla, .detalles], invertida: true, detalle: "d"))
        try igual(tarjeta(.errorAlEmpezar(.permisoPantalla, detalle: "d", ajustesAbiertos: true)).acciones, [.volverAAbrir, .detalles])
        let v = tarjeta(.errorAlEmpezar(.ventanaCerrada, detalle: "d", ajustesAbiertos: false))
        try igual(v.cuerpo, "La ventana elegida se cerró. Elige otra.")
        try igual(v.acciones, [.elegirVentana])
        try esperar(v.invertida)
        let o = tarjeta(.errorAlEmpezar(.otra, detalle: "d", ajustesAbiertos: false))
        try igual(o.cuerpo, "Algo falló al preparar la captura. Vuelve a intentarlo.")
        try igual(o.acciones, [.reintentar, .detalles])
        try esperar(o.invertida && o.detalle == "d")
    }
    prueba("textos: exportando, video listo y errores al exportar") {
        let e = tarjeta(.exportando(nombre: "Hoy, 22:15", progreso: 0.68, restante: "Faltan unos 40 s", pausada: false))
        try igual(e, ContenidoTarjeta(titulo: "Exportando \"Hoy, 22:15\"", cuerpo: "Faltan unos 40 s", valor: "68 %",
                                      acciones: [.cancelar], progreso: 0.68))
        let p = tarjeta(.exportando(nombre: "Hoy, 22:15", progreso: 0.68, restante: "Faltan unos 40 s", pausada: true))
        try igual(p.cuerpo, "En pausa mientras grabas")
        let url = URL(fileURLWithPath: "/tmp/v.mp4")
        try igual(tarjeta(.videoListo(destino: url, duracion: 83, bytes: 215_000_000, faltas: [])), ContenidoTarjeta(
            titulo: "Video listo", cuerpo: "1:23, 215 MB", acciones: [.mostrarEnFinder, .abrir]))
        let f = tarjeta(.videoListo(destino: url, duracion: 83, bytes: 215_000_000, faltas: [Falta(pieza: .microfono, motivo: .noEstaEnLaGrabacion)]))
        try igual(f.lineas, ["Sin micrófono: esta grabación no lo tiene."])
        try igual(f.acciones, [.mostrarEnFinder, .abrir])
        try igual(tarjeta(.errorAlExportar(incompleta: true, detalle: "d")), ContenidoTarjeta(
            titulo: "No se pudo exportar", cuerpo: "Esta grabación está incompleta.", acciones: [.detalles], invertida: true, detalle: "d"))
        try igual(tarjeta(.errorAlExportar(incompleta: false, detalle: "d")), ContenidoTarjeta(
            titulo: "No se pudo exportar", cuerpo: "Cierra apps pesadas y vuelve a intentarlo.", acciones: [.reintentar, .detalles],
            invertida: true, detalle: "d"))
    }
    prueba("textos: etiquetas de las acciones") {
        let todas: [(AccionTarjeta, String)] = [(.exportar, "Exportar"), (.mostrarEnFinder, "Mostrar en el Finder"),
            (.abrir, "Abrir"), (.cancelar, "Cancelar"), (.reintentar, "Reintentar"), (.abrirAjustesPantalla, "Abrir Ajustes"),
            (.volverAAbrir, "Volver a abrir Seer"), (.elegirVentana, "Elegir ventana"), (.escuchar, "Escuchar"), (.detalles, "Detalles")]
        for (a, t) in todas { try igual(etiqueta(a), t) }
        try igual(etiqueta(AccionAviso.usarMicrofonoDelMac), "Usar el micrófono del Mac")
        try igual(etiqueta(AccionAviso.parar), "Parar")
        try igual(etiqueta(AccionAviso.pararAhora), "Parar ahora")
        try igual(etiqueta(AccionAviso.ignorar), "Ignorar")
    }

    // MARK: Faltas
    prueba("textos: una fila por motivo de textoFalta") {
        let filas: [(Pieza, MotivoFalta, String)] = [
            (.camara, .sinPermiso, "Sin cámara: falta el permiso."), (.microfono, .sinPermiso, "Sin micrófono: falta el permiso."),
            (.camara, .noConectada, "Sin cámara: no estaba conectada."), (.microfono, .noConectada, "Sin micrófono: no estaba conectado."),
            (.camara, .noSeAbrio, "Sin cámara: no se pudo abrir."), (.microfono, .noSeAbrio, "Sin micrófono: no se pudo abrir."),
            (.audioApps, .noSeAbrio, "Sin audio de apps: no se pudo grabar."),
            (.camara, .noSeGuardo, "Sin cámara: no se pudo guardar."), (.microfono, .noSeGuardo, "Sin micrófono: no se pudo guardar."),
            (.audioApps, .noSeGuardo, "Sin audio de apps: no se pudo guardar."),
            (.camara, .seCayo, "La cámara se desconectó a mitad."), (.microfono, .seCayo, "El micrófono se cortó a mitad."),
            (.audioApps, .seCayo, "El audio de apps se cortó a mitad."),
            (.camara, .noEstaEnLaGrabacion, "Sin cámara: esta grabación no la tiene."),
            (.microfono, .noEstaEnLaGrabacion, "Sin micrófono: esta grabación no lo tiene."),
            (.audioApps, .noEstaEnLaGrabacion, "Sin audio de apps: esta grabación no lo tiene."),
            (.camara, .noSeIncluyo, "Sin cámara: no se pudo incluir."), (.microfono, .noSeIncluyo, "Sin micrófono: no se pudo incluir."),
            (.audioApps, .noSeIncluyo, "Sin audio de apps: no se pudo incluir."),
        ]
        for (p, m, t) in filas { try igual(textoFalta(Falta(pieza: p, motivo: m)), t) }
    }
    prueba("textos: apps cerradas con 1, 2 y 3 nombres") {
        func t(_ n: [String]) -> String { textoFalta(Falta(pieza: .audioApps, motivo: .appsCerradas(n))) }
        try igual(t(["Spotify"]), "Sin audio de Spotify: estaba cerrada.")
        try igual(t(["Chrome", "Spotify"]), "Sin audio de Chrome y Spotify: estaban cerradas.")
        try igual(t(["Chrome", "Mail", "Spotify"]), "Sin audio de Chrome, Mail y Spotify: estaban cerradas.")
    }
    prueba("textos: registro de avisos y de la caída, sin prefijo doble") {
        try igual(textoRegistro(Aviso.falta(Falta(pieza: .camara, motivo: .noSeAbrio))), "Sin cámara: no se pudo abrir.")
        try igual(textoRegistro(Aviso.tecnico("tal cual")), "tal cual")
        try igual(textoRegistro(CausaCaida.sistema("x")), "La captura de pantalla se detuvo: x")
        try igual(textoRegistro(CausaCaida.discoLleno), "El disco se llenó.")
    }

    // MARK: Avisos en vivo
    prueba("textos: el aviso del micrófono usa el nombre corto") {
        let m = contenido(AvisoEnVivo.microfonoMudo(segundos: 20, nombre: "MacBook Air Microphone", puedeCambiar: true))
        try igual(m.cuerpo, "La grabación sigue. Revisa el MacBook Air o elige otro.")
    }
    prueba("textos: aviso en vivo del micrófono") {
        let a = contenido(AvisoEnVivo.microfonoMudo(segundos: 20, nombre: "AirPods Pro", puedeCambiar: true))
        try igual(a, ContenidoAviso(titulo: "Sin sonido del micrófono hace 20 s",
            cuerpo: "La grabación sigue. Revisa los AirPods Pro o elige otro.", acciones: [.usarMicrofonoDelMac, .ignorar]))
        let y = contenido(AvisoEnVivo.microfonoMudo(segundos: 20, nombre: "Yeti", puedeCambiar: false))
        try igual(y.cuerpo, "La grabación sigue. Revisa el Yeti o elige otro.")
        try igual(y.acciones, [.parar, .ignorar])
        try igual(contenido(AvisoEnVivo.microfonoMudo(segundos: 75, nombre: "Yeti", puedeCambiar: false)).titulo,
                  "Sin sonido del micrófono hace 1 min")
    }
    prueba("avisos: estilos") {
        // Corto, para que el aviso no tape los botones de la barra de abajo.
        try igual(texto(AvisoEditor.estiloAplicado("Clases")), "Estilo \"Clases\" aplicado")
        try igual(texto(AvisoEditor.estiloGuardado("Clases")), "Estilo \"Clases\" guardado")
        try igual(texto(AvisoEditor.estiloParaNuevas("Clases")), "Las grabaciones nuevas empezarán con \"Clases\"")
        try igual(texto(AvisoEditor.estiloBorrado("Clases")), "Estilo \"Clases\" borrado")
        try igual(texto(AvisoEditor.estiloActualizado("Clases")), "Estilo \"Clases\" actualizado")
        try igual(texto(AvisoEditor.estilosNoGuardados), "No pude guardar tus estilos. Siguen aquí mientras Seer esté abierto.")
    }

    prueba("confirmación: actualizar un estilo") {
        try igual(confirmacionActualizar(nombre: "Clases", esDeLasNuevas: false), ConfirmacionActualizar(
            titulo: "¿Actualizar \"Clases\" con el aspecto actual?",
            mensaje: "El estilo toma el aspecto de esta grabación. No se puede deshacer.", boton: "Actualizar"))
        try igual(confirmacionActualizar(nombre: "Clases", esDeLasNuevas: true).mensaje,
                  "Es el estilo de las grabaciones nuevas: empezarán con este aspecto. No se puede deshacer.")
    }

    prueba("avisos: renombrar el proyecto") {
        try igual(texto(ErrorNombre.vacio), "El nombre no puede quedar vacío.")
        try igual(texto(ErrorNombre.caracterNoValido), "El nombre no puede llevar \"/\" ni \":\".")
        try igual(texto(ErrorNombre.empiezaConPunto), "El nombre no puede empezar con un punto.")
        try igual(texto(ErrorNombre.yaExiste), "Ya hay un proyecto con ese nombre en esta carpeta.")
        try igual(texto(AvisoEditor.nombreNoValido(.vacio)), "El nombre no puede quedar vacío.")
        try igual(texto(AvisoEditor.renombrarExportando), "Espera a que termine la exportación para cambiar el nombre.")
        try igual(texto(AvisoEditor.noSeCambioNombre), "No se pudo cambiar el nombre.")
    }

    prueba("avisos: cursor oculto") {
        try igual(texto(AvisoEditor.cursorOculto(true)), "Cursor oculto en todo el video")
        try igual(texto(AvisoEditor.cursorOculto(false)), "Cursor visible")
        try igual(texto(AvisoEditor.marcadorBorrado), "Marcador borrado.")
        try igual(TextoMarcador.borrar, "Borrar marcador")
        try igual(TextoMarcador.etiqueta(Marcador(id: 2, t: 65)), "Marcador 2, 1:05")
    }
    prueba("textos: avisos en vivo de la cámara y del disco") {
        try igual(contenido(AvisoEnVivo.camaraDesconectada), ContenidoAviso(titulo: "La cámara se desconectó",
            cuerpo: "La grabación sigue sin cámara.", acciones: [.ignorar]))
        try igual(contenido(AvisoEnVivo.pocoEspacio), ContenidoAviso(titulo: "Queda poco espacio",
            cuerpo: "Al llegar a 1 GB libre, la grabación se detiene y se guarda.", acciones: [.pararAhora, .ignorar]))
    }
    prueba("textos: aviso en vivo del micrófono que no se guarda") {
        try igual(contenido(AvisoEnVivo.microfonoSinGuardar), ContenidoAviso(titulo: "El micrófono no se está guardando",
            cuerpo: "La grabación sigue sin micrófono.", acciones: [.parar, .ignorar]))
    }
    prueba("textos: textoHace") {
        try igual(textoHace(59.9), "59 s")
        try igual(textoHace(60), "1 min")
        try igual(textoHace(125), "2 min")
    }

    // MARK: Textos sueltos
    prueba("textos: notas de fila, notificaciones, cuenta y no disponible") {
        try igual(texto(NotaFila.zonaFuera), "Esta zona ya no cabe en ninguna pantalla.")
        try igual(texto(NotaFila.camaraAusente("FaceTime HD")), "FaceTime HD no está conectada.")
        try igual(texto(NotaFila.sinPermiso), "Sin permiso")
        try igual(texto(NotaFila.appCerrada), "cerrada")
        try igual(texto(NotaFila.atajoOcupado("⌘⇧2")), "⌘⇧2 lo usa otra app.")
        let v = contenido(Notificacion.videoListo(nombre: "Hoy, 22:15", duracion: 83))
        try igual(v.titulo, "Video listo"); try igual(v.cuerpo, "Hoy, 22:15 · 1:23")
        let r = contenido(Notificacion.rescatada(duracion: 14))
        try igual(r.titulo, "Grabación rescatada"); try igual(r.cuerpo, "Lo grabado quedó a salvo (0:14).")
        try igual(contenido(Notificacion.rescatada(duracion: nil)).cuerpo, "Lo grabado quedó a salvo.")
        try igual(textoCancelarCuenta(atajo: "⌘⇧2"), "Esc o ⌘⇧2 para cancelar")
        try igual(texto(NoDisponible.grabando), "Disponible cuando pares de grabar")
        try igual(texto(NoDisponible.exportandoEsta), "Disponible cuando termine de exportarse")
        try igual(texto(NoDisponible.otraExportacion), "Disponible cuando termine la exportación")
    }
    prueba("textos: Ajustes (nota de los atajos, carpeta de videos y estado de los interruptores)") {
        try igual(TextoAjustes.notaAtajo, "Haz clic en el campo y presiona las teclas nuevas.")
        try igual(TextoAjustes.carpetaExportados, "Carpeta de videos exportados")
        try igual(TextoAjustes.interruptor(true), "Activado")
        try igual(TextoAjustes.interruptor(false), "Desactivado")
    }
    prueba("textos: el nombre del proyecto en el título se puede cambiar") {
        try igual(TextoTitulo.ayudaNombre, "Cambiar el nombre del proyecto")
    }
    prueba("textos: la Papelera nombra el proyecto") {
        let g = Grabacion(carpeta: URL(fileURLWithPath: "/tmp/Clase de álgebra.seer"), fecha: fecha(7, 22, 15), duracion: 83, bytes: 1_200_000_000)
        try igual(textoPapelera(g), "¿Enviar a la Papelera \"Clase de álgebra\" (1,2 GB)?")
        let fechado = Grabacion(carpeta: URL(fileURLWithPath: "/tmp/2026-12-07 22.15.seer"), fecha: fecha(7, 22, 15), duracion: 83, bytes: 350_000_000)
        try igual(textoPapelera(fechado), "¿Enviar a la Papelera \"2026-12-07 22.15\" (350 MB)?")
    }
    prueba("textos del editor: Audio (cabecera, campos y título del rango)") {
        try igual(nombreCarril(.voz), "Voz")
        try igual(nombreCarril(.apps), "Apps")
        try igual(etiquetaCabeceraAudio(.voz, primera: true), "Audio, Voz")
        try igual(etiquetaCabeceraAudio(.apps, primera: false), "Apps")
        try igual(etiquetaCabeceraAudio(.apps, primera: true), "Audio, Apps")        // sin Voz, Apps abre el bloque
        try igual(etiquetaCampoVolumen, "Volumen")
        try igual(etiquetaCampoVolumenRango, "Volumen del rango")
        try igual(tituloRangoAudio(.voz), "Rango en Voz")
        try igual(tituloRangoAudio(.apps), "Rango en Apps")
    }
    prueba("textos del editor: zoom y cámara, esquinas y el cambio a bloque (decisión 23)") {
        try igual(texto(.zoomAgregado), "Zoom agregado en el cabezal")
        try igual(texto(.yaHayZoom), "Ya hay un zoom en el cabezal")
        try igual(texto(.noCabeZoom), "No cabe un zoom aquí")
        try igual(texto(.zoomQuitado), "Zoom quitado")
        try igual(texto(.camaraDividida(50)), "Cámara dividida en 0:50,00")
        try igual(texto(.camaraQuitada), "Bloque de cámara quitado")
        try igual(texto(.camaraUnBloque), "La cámara necesita al menos un bloque")
        try igual(texto(.camaraMuyCerca), "Muy cerca del borde del bloque: cada parte necesita al menos 6 cuadros")
        try igual(texto(.zoomAutomatico(true)), "Zoom automático encendido")
        try igual(texto(.zoomAutomatico(false)), "Zoom automático apagado: se quitaron los zooms que nadie tocó")
        try igual(texto(.aplicadoATodos(5)), "Nivel y transición aplicados a 5 zooms")
        try igual(texto(.camaraEn(.grande)), "Cámara grande")
        try igual(texto(.camaraEn(.oculta)), "Cámara oculta")
        try igual(texto(.camaraEn(.esquina(.inferiorDerecha))), "Cámara en la esquina inferior der.")
        try igual(texto(.camaraEn(.esquina(.superiorIzquierda))), "Cámara en la esquina superior izq.")
        try igual(nombreEsquina(.superiorIzquierda), "superior izq.")
        try igual(nombreEsquina(.superiorDerecha), "superior der.")
        try igual(nombreEsquina(.inferiorIzquierda), "inferior izq.")
        try igual(nombreEsquina(.inferiorDerecha), "inferior der.")
        try igual(nombreEsquinaCompleto(.superiorIzquierda), "Superior izquierda")
        try igual(nombreEsquinaCompleto(.superiorDerecha), "Superior derecha")
        try igual(nombreEsquinaCompleto(.inferiorIzquierda), "Inferior izquierda")
        try igual(nombreEsquinaCompleto(.inferiorDerecha), "Inferior derecha")
        try igual(texto(.eligeAlgo), "Elige un bloque o marca un rango")
        try igual(texto(.primeroYUltimo), "El primer y el último bloque se ajustan desde su borde")
    }

    prueba("textos: tramos de audio y porcentaje") {
        try igual(texto(.tramoSilenciado), "Tramo silenciado")
        try igual(texto(.tramoAlCien), "Tramo al 100 %")
        try igual(texto(.tramoQuitado), "Tramo de volumen quitado: vuelve al 100 %")
        try igual(texto(.eligeAudio), "Elige un tramo de audio o arrastra sobre Audio para marcar un rango")
        try igual(texto(.tramoCorto), "Un tramo necesita al menos 6 cuadros")
        try igual(texto(.pedazoCortado), "Ese pedazo no sale en el video final: recupéralo para cambiar su velocidad.")
        try igual(formatoPorcentaje(0.4), "40 %"); try igual(formatoPorcentaje(0), "0 %, silencio")
        try igual(formatoPorcentaje(1), "100 %"); try igual(formatoPorcentaje(2), "200 %")
        try igual(formatoPorcentaje(.nan), "100 %")
    }

    prueba("textos: emparejar volumen") {
        try igual(texto(.emparejado), "Volumen emparejado: las partes bajas suben y las altas bajan")
        try igual(texto(.emparejarApagado), "Emparejar volumen apagado")
        try igual(texto(.vozNoMedida), "No se pudo medir el volumen de la voz. Se oye como se grabó")
        try igual(textoMidiendo, "Midiendo…")
        try igual(etiquetaEmparejarVolumen, "Emparejar volumen")
        try igual(etiquetaInterruptorEmparejar(midiendo: false), "Emparejar volumen")
        try igual(etiquetaInterruptorEmparejar(midiendo: true), "Emparejar volumen, midiendo")
        try igual(textoExportadoSinEmparejar("sin permiso"),
                  "Se exportó sin emparejar el volumen: no se pudo medir la voz (sin permiso).")
    }

    prueba("textos: exportado sin música") {
        try igual(textoExportadoSinMusica("x"), "Se exportó sin música: x.")
    }

    prueba("textos: avisos de la música") {
        try igual(texto(.musicaDeFondo("Lo-fi tranquilo")), "Música de fondo: Lo-fi tranquilo")
        try igual(texto(.otraVersion("Lo-fi tranquilo")), "Otra versión de Lo-fi tranquilo")
        try igual(texto(.musicaApagada), "Música de fondo apagada")
        try igual(texto(.musicaNoPreparada), "No se pudo preparar la música. El video sigue sin música.")
        try igual(texto(.musicaVersionNueva("Lo-fi tranquilo")), "La música pasa a la versión nueva de Lo-fi tranquilo")
    }

    prueba("motivo sin exportar: preparando la música") {
        let m = motivoSinExportarEditor(grabando: false, otraEnCurso: false, duracionFinal: 20, preparandoAudio: true)
        try igual(m, .preparandoAudio)
        try igual(m.map(texto), "Disponible cuando termine de preparar el audio")
    }

    prueba("textos: limpiar voz") {
        try igual(texto(.limpiarVoz(70)), "Limpiar voz al 70 %: baja el ruido de fondo entre palabras")
        try igual(texto(.limpiarVozApagado), "Limpiar voz apagado")
        try igual(texto(.vozNoLimpia), "No se pudo limpiar la voz. Se oye la voz original")
        try igual(texto(NoDisponibleEditor.preparandoAudio), "Disponible cuando termine de preparar el audio")
        try igual(textoLimpiando(0.4), "Limpiando 40 %")
        try igual(textoLimpiando(0), "Limpiando 0 %")
        try igual(textoLimpiando(1.3), "Limpiando 100 %")
        try igual(textoLimpiando(.nan), "Limpiando 0 %")
        try igual(etiquetaLimpiarVoz, "Limpiar voz")
        try igual(etiquetaCuantoLimpiar, "Cuánto limpiar")
        try igual(ayudaCuantoLimpiar, "Cuánto limpiar el ruido de fondo")
        try igual(etiquetaInterruptorLimpiar(limpiando: nil), "Limpiar voz")
        try igual(etiquetaInterruptorLimpiar(limpiando: 0.4), "Limpiar voz, limpiando 40 %")
    }

    prueba("textos: ningún texto lleva raya larga, comillas latinas, .mov ni rutas") {
        var textos: [String] = []
        let g = graba("z")
        let r = ResumenGrabacion(grabacion: g, faltas: [Falta(pieza: .audioApps, motivo: .appsCerradas(["Chrome", "Mail"]))], silencio: .tramo(24))
        let url = URL(fileURLWithPath: "/tmp/v.mp4")
        let tipos: [TipoTarjeta] = [.lista(r), .cortada(r), .detenidaPorDisco(r), .rescatada(r), .noGuardada(detalle: "d"),
            .errorAlEmpezar(.permisoPantalla, detalle: "d", ajustesAbiertos: false), .errorAlEmpezar(.ventanaCerrada, detalle: "d", ajustesAbiertos: false),
            .errorAlEmpezar(.otra, detalle: "d", ajustesAbiertos: true),
            .exportando(nombre: "Hoy, 22:15", progreso: 0.5, restante: "Faltan unos 40 s", pausada: true),
            .videoListo(destino: url, duracion: 83, bytes: 215_000_000, faltas: r.faltas),
            .errorAlExportar(incompleta: true, detalle: "d"), .errorAlExportar(incompleta: false, detalle: "d"),
            .exportacionVacia(detalle: "d")]
        for t in tipos {
            let c = tarjeta(t)
            textos += [c.titulo, c.cuerpo ?? "", c.segunda ?? "", c.valor ?? ""] + c.lineas + c.acciones.map(etiqueta)
        }
        for a in [AvisoEnVivo.microfonoMudo(segundos: 20, nombre: "AirPods Pro", puedeCambiar: true), .camaraDesconectada, .pocoEspacio, .microfonoSinGuardar] {
            let c = contenido(a); textos += [c.titulo, c.cuerpo] + c.acciones.map(etiqueta)
        }
        for p in [Pieza.camara, .microfono, .audioApps] {
            for m in [MotivoFalta.sinPermiso, .noConectada, .noSeAbrio, .noSeGuardo, .seCayo, .appsCerradas(["A", "B"]), .noEstaEnLaGrabacion, .noSeIncluyo] {
                textos.append(textoFalta(Falta(pieza: p, motivo: m)))
            }
        }
        textos += [TextoPausa.pausar, TextoPausa.reanudar, TextoPausa.enPausa, TextoPausa.filaAjustes, TextoPausa.atajoRepetido, TextoMarcador.filaAjustes,
                    TextoEscritorio.ajuste, TextoEscritorio.nota, TextoMarcador.borrar, TextoMarcador.etiqueta(Marcador(id: 2, t: 65)), TextoCapitulos.fila, TextoCapitulos.copiar,
                    TextoCapitulos.copiado, TextoCapitulos.nota(4), TextoCapitulos.nota(0), textoCapitulos([0, 65]), texto(AvisoEditor.marcadorBorrado)]
        textos += [texto(NotaFila.zonaFuera), texto(NotaFila.camaraAusente("FaceTime HD")), texto(NotaFila.sinPermiso), texto(NotaFila.appCerrada),
                   texto(NotaFila.atajoOcupado("⌘⇧2")), textoCancelarCuenta(atajo: "⌘⇧2"), texto(NoDisponible.grabando),
                   texto(NoDisponible.exportandoEsta), texto(NoDisponible.otraExportacion), textoPapelera(g),
                   contenido(Notificacion.videoListo(nombre: "Hoy, 22:15", duracion: 83)).cuerpo,
                   contenido(Notificacion.rescatada(duracion: 14)).cuerpo, contenido(Notificacion.rescatada(duracion: nil)).cuerpo,
                   TextoPrimerUso.bienvenida, TextoPrimerUso.pie, TextoPrimerUso.entendido,
                   texto(ErrorNombre.vacio), texto(ErrorNombre.caracterNoValido), texto(ErrorNombre.empiezaConPunto), texto(ErrorNombre.yaExiste),
                   texto(AvisoEditor.nombreNoValido(.yaExiste)), texto(AvisoEditor.renombrarExportando), texto(AvisoEditor.noSeCambioNombre),
                   TextoAjustes.notaAtajo, TextoAjustes.carpetaExportados, TextoAjustes.interruptor(true), TextoAjustes.interruptor(false),
                   TextoTitulo.ayudaNombre]
        textos += TextoPrimerUso.pasos.flatMap { [$0.titulo, $0.detalle] }
        for t in textos {
            for malo in ["—", "«", "»", ".mov", "/Users"] { try esperar(!t.contains(malo), "\"\(t)\" contiene \(malo)") }
        }
        try esperar(textos.count > 80)
    }

    prueba("primer uso: los textos son los de la maqueta") {
        try igual(TextoPrimerUso.bienvenida, "Graba tu pantalla en tres pasos.")
        try igual(TextoPrimerUso.pasos.map(\.titulo), ["Elige qué grabar", "Graba con", "Exporta desde Grabaciones"])
        try igual(TextoPrimerUso.pasos.map(\.detalle),
                  ["Toda la pantalla, una ventana o una zona.", "El mismo atajo la detiene.", "Tus grabaciones quedan en la ventana Grabaciones, al pie del panel."])
        try igual(TextoPrimerUso.pie, "Cada permiso se pide cuando hace falta.")
        try igual(TextoPrimerUso.entendido, "Entendido")
    }

    // MARK: Tarjetas al parar, al empezar y al exportar
    let faltaCamara = Falta(pieza: .camara, motivo: .noSeAbrio)
    prueba("faltas(de:) descarta los avisos técnicos") {
        try igual(faltas(de: [.tecnico("a"), .falta(faltaCamara), .tecnico("b")]), [faltaCamara])
        try igual(faltas(de: []), [])
    }
    prueba("tarjetaAlParar: sin grabación, cortada, disco lleno y normal") {
        let g = graba("p")
        let avisos: [Aviso] = [.tecnico("x"), .falta(faltaCamara)]
        try igual(tarjetaAlParar(grabacion: nil, motivo: .discoLleno, avisos: avisos, silencio: nil, detalle: "sin cuadros"),
                  .noGuardada(detalle: "sin cuadros"))
        try igual(tarjetaAlParar(grabacion: g, motivo: .sistema("detalle del sistema"), avisos: avisos, silencio: nil, detalle: ""),
                  .cortada(ResumenGrabacion(grabacion: g, faltas: [faltaCamara])))
        try igual(tarjetaAlParar(grabacion: g, motivo: .discoLleno, avisos: avisos, silencio: .todo, detalle: ""),
                  .detenidaPorDisco(ResumenGrabacion(grabacion: g, faltas: [faltaCamara], silencio: .todo)))
        try igual(tarjetaAlParar(grabacion: g, motivo: nil, avisos: avisos, silencio: .tramo(24), detalle: ""),
                  .lista(ResumenGrabacion(grabacion: g, faltas: [faltaCamara], silencio: .tramo(24))))
    }
    prueba("tarjetaAlParar: micrófono sin ningún buffer dice que no captó sonido y no ofrece Escuchar; con pista, sí") {
        let g = graba("p")
        var d = DetectorSilencio(inicio: 0)
        let resumen = resumenSilencio(d.cerrar(en: 30), duracion: 30)       // 30 s sin una sola muestra
        try igual(resumen, .todo)
        let sinPista = tarjetaAlParar(grabacion: g, motivo: nil, avisos: [], silencio: resumen, pistaMicrofono: false, detalle: "")
        let c1 = contenido(sinPista, ahora: Date())
        try esperar(c1.lineas.contains("El micrófono no captó sonido"), "\(c1.lineas)")
        try esperar(!c1.acciones.contains(.escuchar))
        let conPista = tarjetaAlParar(grabacion: g, motivo: nil, avisos: [], silencio: resumen, pistaMicrofono: true, detalle: "")
        let c2 = contenido(conPista, ahora: Date())
        try esperar(c2.lineas.contains("El micrófono no captó sonido"))
        try esperar(c2.acciones.contains(.escuchar))
    }
    prueba("causaInicio: permiso de pantalla, ventana cerrada y cualquier otra") {
        try igual(causaInicio(ErrorCaptura.permisoPantalla), .permisoPantalla)
        try igual(causaInicio(ErrorCaptura.ventanaInvalida), .ventanaCerrada)
        try igual(causaInicio(ErrorCaptura.sinCuadros), .otra)
        try igual(causaInicio(ErrorCaptura.zonaInvalida), .otra)
        try igual(causaInicio(NSError(domain: "x", code: 1)), .otra)
    }
    prueba("motivoSinAccion: exportar y reintentar una exportación se apagan al grabar o con otra exportación") {
        let g = graba("m")
        let r = ResumenGrabacion(grabacion: g)
        let tipos: [TipoTarjeta] = [.lista(r), .cortada(r), .detenidaPorDisco(r), .rescatada(r)]
        for t in tipos {
            try igual(motivoSinAccion(.exportar, en: t, grabando: false, exportando: false), nil)
            try igual(motivoSinAccion(.exportar, en: t, grabando: false, exportando: true), .otraExportacion)
            try igual(motivoSinAccion(.exportar, en: t, grabando: true, exportando: true), .grabando)
            try igual(motivoSinAccion(.exportar, en: t, grabando: true, exportando: false), .grabando)
        }
        let falla = TipoTarjeta.errorAlExportar(incompleta: false, detalle: "d")
        try igual(motivoSinAccion(.reintentar, en: falla, grabando: false, exportando: false), nil)
        try igual(motivoSinAccion(.reintentar, en: falla, grabando: false, exportando: true), .otraExportacion)
        try igual(motivoSinAccion(.reintentar, en: falla, grabando: true, exportando: false), .grabando)
        // Reintentar un "no empezó" graba, no exporta; las demás acciones no dependen de la exportación.
        let noEmpezo = TipoTarjeta.errorAlEmpezar(.otra, detalle: "d", ajustesAbiertos: false)
        try igual(motivoSinAccion(.reintentar, en: noEmpezo, grabando: false, exportando: true), nil)
        for a in [AccionTarjeta.mostrarEnFinder, .abrir, .cancelar, .detalles, .escuchar, .elegirVentana] {
            try igual(motivoSinAccion(a, en: .lista(r), grabando: true, exportando: true), nil)
        }
    }
    prueba("tarjetaDeExportacion: cancelar no es falla, falta es incompleta, lo demás no") {
        try esperar(tarjetaDeExportacion(ErrorExportador.cancelada) == nil)
        try igual(tarjetaDeExportacion(ErrorExportador.falta("No encuentro pantalla.mov")),
                  .errorAlExportar(incompleta: true, detalle: "No encuentro pantalla.mov"))
        try igual(tarjetaDeExportacion(ErrorExportador.escritura("disco")), .errorAlExportar(incompleta: false, detalle: "disco"))
        try igual(tarjetaDeExportacion(ErrorExportador.lectura("x")), .errorAlExportar(incompleta: false, detalle: "x"))
        if case .errorAlExportar(false, let d)? = tarjetaDeExportacion(NSError(domain: "x", code: 1)) { try esperar(!d.isEmpty) }
        else { try esperar(false, "un error ajeno es una falla sin grabación incompleta") }
    }
    prueba("tarjeta: exportar con todo cortado") {
        guard let t = tarjetaDeExportacion(ErrorExportador.sinContenido), case .exportacionVacia(let d) = t else {
            throw Falla(description: "esperaba .exportacionVacia, obtuve \(String(describing: tarjetaDeExportacion(ErrorExportador.sinContenido)))")
        }
        let c = tarjeta(t)
        try igual(c.cuerpo, "Todo el contenido está cortado.")
        try igual(c.acciones, [.detalles])
        try esperar(!c.acciones.contains(.reintentar))
        try igual(c, ContenidoTarjeta(titulo: "No se pudo exportar", cuerpo: "Todo el contenido está cortado.",
                                      acciones: [.detalles], invertida: true, detalle: d))
        try igual(d, ErrorExportador.sinContenido.description)
    }

    // MARK: Cola de tarjetas
    func resumen(_ n: String) -> ResumenGrabacion { ResumenGrabacion(grabacion: graba(n)) }
    func carpeta(_ n: String) -> URL { URL(fileURLWithPath: "/tmp/\(n)") }
    prueba("cola: la última es la visible y al quitarla vuelve la anterior") {
        var c = ColaTarjetas()
        c.mostrar(.lista(resumen("g1")), carpeta: carpeta("g1"), panelAbierto: true)
        let id2 = c.mostrar(.rescatada(resumen("g2")), carpeta: carpeta("g2"), panelAbierto: true)
        try igual(c.visible?.carpeta, carpeta("g2"))
        try igual(c.tarjetas.count, 2)
        c.quitar(id: id2)
        try igual(c.visible?.carpeta, carpeta("g1"))
    }
    prueba("cola: una grabación tiene una sola tarjeta (lista, exportando, video listo)") {
        var c = ColaTarjetas()
        let a = c.mostrar(.lista(resumen("g1")), carpeta: carpeta("g1"), panelAbierto: true)
        let b = c.mostrar(.exportando(nombre: "Hoy", progreso: 0, restante: nil, pausada: false), carpeta: carpeta("g1"), panelAbierto: true)
        let d = c.mostrar(.videoListo(destino: URL(fileURLWithPath: "/tmp/v.mp4"), duracion: 5, bytes: 1, faltas: []), carpeta: carpeta("g1"), panelAbierto: true)
        try igual(c.tarjetas.count, 1)
        try esperar(a < b && b < d, "los ids crecen")
        try igual(c.visible?.id, d)
    }
    prueba("cola: reemplazar deja la tarjeta arriba y un rescate sin ver sigue en la fila") {
        var c = ColaTarjetas()
        c.mostrar(.rescatada(resumen("g1")), carpeta: carpeta("g1"), panelAbierto: false)
        c.mostrar(.exportando(nombre: "Hoy", progreso: 0, restante: nil, pausada: false), carpeta: carpeta("g2"), panelAbierto: true)
        c.mostrar(.lista(resumen("g2")), carpeta: carpeta("g2"), panelAbierto: true)
        try igual(c.tarjetas.count, 2)
        try igual(c.tarjetas.first?.carpeta, carpeta("g1"))
        try esperar(c.sinVer)
    }
    prueba("cola: un video listo con el panel cerrado no apaga la marca del rescate que sigue sin ver") {
        var c = ColaTarjetas()
        c.mostrar(.rescatada(resumen("g1")), carpeta: carpeta("g1"), panelAbierto: false)
        c.mostrar(.exportando(nombre: "Hoy", progreso: 0, restante: nil, pausada: false), carpeta: carpeta("g2"), panelAbierto: true)
        let listo = c.mostrar(.videoListo(destino: URL(fileURLWithPath: "/tmp/v.mp4"), duracion: 5, bytes: 1, faltas: []),
                              carpeta: carpeta("g2"), panelAbierto: false)
        try igual(c.tarjetas.count, 2)
        try igual(c.tarjetas.first?.carpeta, carpeta("g1"))
        try igual(c.visible?.id, listo)
        try esperar(c.sinVer)
        c.quitar(id: listo)
        try esperar(c.sinVer, "el rescate sigue sin ver")
        c.marcarVistas()
        try esperar(!c.sinVer)
    }
    prueba("cola: quitar la única sin ver apaga la marca aunque queden otras ya vistas") {
        var c = ColaTarjetas()
        c.mostrar(.lista(resumen("g1")), carpeta: carpeta("g1"), panelAbierto: true)
        let sin = c.mostrar(.rescatada(resumen("g2")), carpeta: carpeta("g2"), panelAbierto: false)
        try esperar(c.sinVer)
        c.quitar(id: sin)
        try igual(c.tarjetas.count, 1)
        try esperar(!c.sinVer, "la que sigue ya se vio")
        c.mostrar(.errorAlEmpezar(.otra, detalle: "a", ajustesAbiertos: false), carpeta: nil, panelAbierto: false)
        try esperar(c.sinVer)
        c.quitarErroresAlEmpezar()
        try esperar(!c.sinVer, "quitar el error sin ver apaga la marca")
        try igual(c.tarjetas.count, 1)
    }
    prueba("cola: quitar por carpeta saca todas las de esa grabación") {
        var c = ColaTarjetas()
        c.mostrar(.lista(resumen("g1")), carpeta: carpeta("g1"), panelAbierto: true)
        c.mostrar(.rescatada(resumen("g2")), carpeta: carpeta("g2"), panelAbierto: false)
        c.mostrar(.noGuardada(detalle: "x"), carpeta: nil, panelAbierto: true)
        c.quitar(carpeta: carpeta("g2"))
        try igual(c.tarjetas.count, 2)
        try esperar(!c.sinVer)
        try igual(c.tarjetas.compactMap { $0.carpeta }, [carpeta("g1")])
    }
    prueba("cola: sinVer con el panel cerrado, marcarVistas lo quita y actualizar no lo pone") {
        var c = ColaTarjetas()
        let id = c.mostrar(.lista(resumen("g1")), carpeta: carpeta("g1"), panelAbierto: true)
        try esperar(!c.sinVer)
        c.mostrar(.rescatada(resumen("g2")), carpeta: carpeta("g2"), panelAbierto: false)
        try esperar(c.sinVer)
        c.marcarVistas()
        try esperar(!c.sinVer)
        c.actualizar(id: id, .cortada(resumen("g1")))
        try esperar(!c.sinVer)
        try igual(c.tarjetas.map { $0.id }, [id, id + 1])
        try igual(c.tarjetas.first?.tipo, .cortada(resumen("g1")))
    }
    prueba("cola: dos errores al empezar dejan uno y quitarErroresAlEmpezar lo saca") {
        var c = ColaTarjetas()
        c.mostrar(.lista(resumen("g1")), carpeta: carpeta("g1"), panelAbierto: true)
        c.mostrar(.errorAlEmpezar(.otra, detalle: "a", ajustesAbiertos: false), carpeta: nil, panelAbierto: true)
        c.mostrar(.errorAlEmpezar(.ventanaCerrada, detalle: "b", ajustesAbiertos: false), carpeta: nil, panelAbierto: true)
        try igual(c.tarjetas.count, 2)
        try igual(c.visible?.tipo, .errorAlEmpezar(.ventanaCerrada, detalle: "b", ajustesAbiertos: false))
        c.quitarErroresAlEmpezar()
        try igual(c.tarjetas.count, 1)
        try igual(c.visible?.carpeta, carpeta("g1"))
    }

    // MARK: Editor (tarea 7)
    prueba("textos del editor: título, grabados, video final y apertura fallida") {
        let t = tituloEditor(graba("e"), ahora: ahora, zona: zona)
        try igual(t.nombre, "e"); try igual(t.detalle, "· Hoy, 22:41 · Zona · 2:05")
        let sinTipo = tituloEditor(graba("e", tipo: nil), ahora: ahora, zona: zona)
        try igual(sinTipo.nombre, "e"); try igual(sinTipo.detalle, "· Hoy, 22:41 · 2:05")
        // Con el nombre de la fecha que Seer le pone a cada grabación, la fecha ya está en el nombre y no se repite.
        let deFecha = tituloEditor(graba("Grabación 2026-12-07 22-41.seer"), ahora: ahora, zona: zona)
        try igual(deFecha.nombre, "Grabación 2026-12-07 22-41"); try igual(deFecha.detalle, "· Zona · 2:05")
        try igual(tituloEditor(graba("Grabación 2026-12-07 22-41 2.seer"), ahora: ahora, zona: zona).detalle, "· Zona · 2:05")
        try igual(tituloEditor(graba("Grabación 2026-12-07 22-41.seer", tipo: nil), ahora: ahora, zona: zona).detalle, "· 2:05")
        // Descompuesta (la "ó" en dos caracteres, como puede venir del disco), igual es el nombre de la fecha.
        let descompuesta = "Grabación 2026-12-07 22-41".decomposedStringWithCanonicalMapping + ".seer"
        try igual(tituloEditor(graba(descompuesta), ahora: ahora, zona: zona).detalle, "· Zona · 2:05")
        // Un nombre puesto por la persona lleva la fecha, aunque empiece igual o incluya una.
        for propio in ["Clase de álgebra.seer", "Grabación de la clase.seer", "Grabación 2026-12-07 22-41 final b.seer"] {
            try igual(tituloEditor(graba(propio), ahora: ahora, zona: zona).detalle, "· Hoy, 22:41 · Zona · 2:05")
        }
        try igual(Grabaciones.esNombreDeFecha(Grabaciones.nombreProyecto(fecha(7, 9, 5), zona: zona)), true)
        try igual(textoDuracionFinal(104), "de 1:44,00")            // 1.2: el reloj va en el video final
        try igual(textoGrabacion(125), "Grabación 2:05,00")
        let nueva = textoAperturaFallida(ErrorModelos.versionNueva(3))
        try igual(nueva.texto, ErrorModelos.versionNueva(3).errorDescription ?? "")
        try esperar(nueva.texto.contains("versión más nueva"))
        try igual(nueva.detalle, nil)
        let otra = textoAperturaFallida(NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoSuchFileError))
        try igual(otra.texto, "No se pudo abrir esta grabación.")
        try esperar(!(otra.detalle ?? "").isEmpty)
        try igual(texto(NoDisponibleEditor.comun(.grabando)), "Disponible cuando pares de grabar")
        try igual(texto(NoDisponibleEditor.comun(.otraExportacion)), "Disponible cuando termine la exportación")
        try igual(texto(NoDisponibleEditor.todoCortado), "Todo el contenido está cortado")
    }

    prueba("al parar: cuándo se abre el editor y cuándo la tarjeta queda sin ver") {
        try esperar(abreEditorAlParar(hayGrabacion: true, caida: false, errorAlGuardar: false, saliendo: false))
        try esperar(!abreEditorAlParar(hayGrabacion: false, caida: false, errorAlGuardar: false, saliendo: false))
        try esperar(!abreEditorAlParar(hayGrabacion: true, caida: true, errorAlGuardar: false, saliendo: false))
        try esperar(!abreEditorAlParar(hayGrabacion: true, caida: false, errorAlGuardar: true, saliendo: false))
        try esperar(!abreEditorAlParar(hayGrabacion: true, caida: false, errorAlGuardar: false, saliendo: true))
        let g = graba("p")
        let limpia = TipoTarjeta.lista(ResumenGrabacion(grabacion: g))
        let conFaltas = TipoTarjeta.lista(ResumenGrabacion(grabacion: g, faltas: [Falta(pieza: .camara, motivo: .seCayo)]))
        let conSilencio = TipoTarjeta.lista(ResumenGrabacion(grabacion: g, silencio: .todo))
        let cortada = TipoTarjeta.cortada(ResumenGrabacion(grabacion: g))
        try esperar(!quedaSinVer(limpia, abreEditor: true))
        try esperar(quedaSinVer(conFaltas, abreEditor: true))
        try esperar(quedaSinVer(conSilencio, abreEditor: true))
        try esperar(quedaSinVer(limpia, abreEditor: false))
        try esperar(cuentaComoVista(cortada, panelAbierto: true, abreEditor: false))
        try esperar(cuentaComoVista(limpia, panelAbierto: false, abreEditor: true))
        try esperar(!cuentaComoVista(conFaltas, panelAbierto: false, abreEditor: true))
        try esperar(!cuentaComoVista(limpia, panelAbierto: false, abreEditor: false))
    }

    prueba("al parar: si no se pudo guardar donde se pidió, la tarjeta lo dice y queda sin ver") {
        let g = graba("p")
        let t = tarjetaAlParar(grabacion: g, motivo: nil, avisos: [], silencio: nil, noSeGuardoAhi: true, detalle: "")
        try igual(t, .lista(ResumenGrabacion(grabacion: g, noSeGuardoAhi: true)))
        try igual(contenido(t, ahora: Date()).lineas, ["No pude guardarla ahí: queda en la carpeta de Seer."])
        try esperar(quedaSinVer(t, abreEditor: true))
        try esperar(!cuentaComoVista(t, panelAbierto: false, abreEditor: true))
        // Con el micrófono mudo, la línea del silencio sigue al final (la de "Escuchar").
        let mudo = tarjetaAlParar(grabacion: g, motivo: nil, avisos: [], silencio: .todo, noSeGuardoAhi: true, detalle: "")
        try igual(contenido(mudo, ahora: Date()).lineas,
                  ["No pude guardarla ahí: queda en la carpeta de Seer.", "El micrófono no captó sonido"])
        // Sin el aviso, la tarjeta es la de siempre.
        try igual(tarjetaAlParar(grabacion: g, motivo: nil, avisos: [], silencio: nil, detalle: ""),
                  .lista(ResumenGrabacion(grabacion: g)))
    }

    prueba("nombreCorto: quita Microphone, Mic y Camera al final y Micrófono de, Cámara al comienzo") {
        try igual(nombreCorto("MacBook Air Microphone"), "MacBook Air")
        try igual(nombreCorto("FaceTime HD Camera"), "FaceTime HD")
        try igual(nombreCorto("Micrófono de MacBook Air"), "MacBook Air")
        try igual(nombreCorto("Cámara FaceTime HD"), "FaceTime HD")
        try igual(nombreCorto("Studio Display Camera"), "Studio Display")
        try igual(nombreCorto("AirPods Pro"), "AirPods Pro")
        try igual(nombreCorto("Microphone"), "Microphone")
        try igual(nombreCorto("Cámara del escritorio"), "escritorio")
        try igual(nombreCorto("USB MIC"), "USB")
    }

    prueba("textos del editor: nivel de zoom y nombre del modo") {
        try igual(formatoNivel(2), "2×")
        try igual(formatoNivel(1.5), "1,5×")
        try igual(nombreModo(.sigueMouse), "sigue al mouse")
        try igual(nombreModo(.fijo(centro: CGPoint(x: 0.5, y: 0.5))), "fijo")
    }

    prueba("textos: pestaña Música") {
        try igual(etiquetaPestanasPanel, "Pestañas del panel")
        try igual(etiquetaMusicaDeFondo, "Música de fondo")
        try igual(notaMusicaBajaSola, "Baja sola cuando hablas")
        try igual(etiquetaEstiloMusica, "Estilo de la música")
        try igual(textoOtraVersion, "Otra versión")
        try igual(ayudaOtraVersion, "Cambia la música por otra del mismo estilo")
        try igual(etiquetaVolumenMusica, "Volumen de la música")
        try igual(rotuloVolumenMusica, "Volumen")
        try igual(notaMusica(.apagada), "Baja sola cuando hablas")
        try igual(notaMusica(.lista), "Baja sola cuando hablas")
        try igual(notaMusica(.preparando(0.4)), "Preparando la música 40 %")
        try igual(notaMusica(.preparando(0)), "Preparando la música 0 %")
        try igual(notaMusica(.preparando(nil)), "Preparando la música")
        try igual(notaMusica(.fallo), "No se pudo preparar la música. El video sigue sin música.")
        try igual(notaMusica(.videoCorto), "La música necesita un video de 10 s o más.")
        try igual(notaMusica(.estiloDesconocido), "Esta música es de una versión más nueva de \(Marca.nombre). El video sigue sin música.")
        try igual(etiquetaInterruptorMusica(.preparando(0.4)), "Música de fondo, preparando 40 %")
        try igual(etiquetaInterruptorMusica(.preparando(nil)), "Música de fondo")
        try igual(etiquetaInterruptorMusica(.lista), "Música de fondo")
        try igual(valorVolumenMusica(1), "100 %")
        try igual(valorVolumenMusica(2), "200 %")
    }
}
