import Foundation

func pruebasPanel() {
    let utc = TimeZone(identifier: "UTC")!
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = utc
    func fecha(_ a: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int) -> Date {
        cal.date(from: DateComponents(year: a, month: m, day: d, hour: h, minute: min))!
    }
    let ahora = fecha(2026, 12, 7, 23, 0)

    prueba("fechaCorta: hoy, ayer, otro día y otro año") {
        try igual(fechaCorta(fecha(2026, 12, 7, 22, 15), ahora: ahora, zona: utc), "Hoy, 22:15")
        try igual(fechaCorta(fecha(2026, 12, 6, 9, 50), ahora: ahora, zona: utc), "Ayer, 09:50")
        try igual(fechaCorta(fecha(2026, 12, 5, 18, 40), ahora: ahora, zona: utc), "5 dic, 18:40")
        try igual(fechaCorta(fecha(2025, 12, 5, 18, 40), ahora: ahora, zona: utc), "5 dic 2025, 18:40")
    }

    prueba("nombreTipo") {
        try igual(nombreTipo(.pantalla), "Pantalla")
        try igual(nombreTipo(.ventana), "Ventana")
        try igual(nombreTipo(.zona), "Zona")
    }

    prueba("tipoDesdeFuente reconoce pantalla, zona y ventana con detalle") {
        try igual(tipoDesdeFuente("pantalla"), .pantalla)
        try igual(tipoDesdeFuente("zona"), .zona)
        try igual(tipoDesdeFuente("ventana: Safari - Inicio"), .ventana)
        try igual(tipoDesdeFuente("ventana"), .ventana)
        try igual(tipoDesdeFuente(nil), nil)
        try igual(tipoDesdeFuente("otra cosa"), nil)
    }

    prueba("filaReciente con y sin tipo") {
        let carpeta = URL(fileURLWithPath: "/tmp/Clase 1.seer")
        var g = Grabacion(carpeta: carpeta, fecha: fecha(2026, 12, 7, 22, 15), duracion: 83, bytes: 1_200_000_000)
        g.tipo = .zona
        try igual(filaReciente(g, ahora: ahora, zona: utc),
                  FilaReciente(titulo: "Clase 1", detalle: "Zona, 1,2 GB", duracion: "1:23", rescatada: false))
        g.tipo = nil
        try igual(filaReciente(g, ahora: ahora, zona: utc).detalle, "1,2 GB")
        g.duracion = nil; g.rescatada = true
        let f = filaReciente(g, ahora: ahora, zona: utc)
        try igual(f.duracion, nil)
        try igual(f.rescatada, true)
    }

    prueba("pesoPorMinuto suma las tasas de lo que se graba") {
        try igual(pesoPorMinuto(camara: true, microfono: true, apps: true), 272_400_000)
        try igual(pesoPorMinuto(camara: false, microfono: false, apps: false), 225_000_000)
    }

    prueba("textoDisco por tramos") {
        var r = textoDisco(bytesLibres: 41_000_000_000, pesoPorMinuto: 272_400_000)
        try igual(r.texto, "Quedan 41 GB, alcanza para varias horas"); try igual(r.nivel, .normal)
        r = textoDisco(bytesLibres: 12_500_000_000, pesoPorMinuto: 225_000_000)
        try igual(r.texto, "Quedan 12 GB, alcanza para unos 45 minutos"); try igual(r.nivel, .normal)
        r = textoDisco(bytesLibres: 3_100_000_000, pesoPorMinuto: 225_000_000)
        try igual(r.texto, "Quedan 3,1 GB, alcanza para unos 4 minutos"); try igual(r.nivel, .bajo)
        r = textoDisco(bytesLibres: 2_100_000_000, pesoPorMinuto: 225_000_000)
        try igual(r.texto, "Quedan 2,1 GB, alcanza para menos de un minuto"); try igual(r.nivel, .bajo)
        r = textoDisco(bytesLibres: 1_800_000_000, pesoPorMinuto: 225_000_000)
        try igual(r.texto, "Quedan 1,8 GB: libera espacio para grabar."); try igual(r.nivel, .sinEspacio)
    }

    prueba("textoDisco: un minuto y el borde de 120 minutos") {
        // (libres - 2 GB) / 225 MB por minuto
        var r = textoDisco(bytesLibres: 2_000_000_000 + 225_000_000, pesoPorMinuto: 225_000_000)
        try igual(r.texto, "Quedan 2,2 GB, alcanza para un minuto"); try igual(r.nivel, .bajo)
        r = textoDisco(bytesLibres: 2_000_000_000 + 120 * 225_000_000, pesoPorMinuto: 225_000_000)
        try igual(r.nivel, .normal)
        try esperar(r.texto.hasSuffix("alcanza para varias horas"), r.texto)
    }

    prueba("textoRestante redondea como dice el plan") {
        try igual(textoRestante(segundos: 4), "unos 10 s")
        try igual(textoRestante(segundos: 40), "unos 40 s")
        try igual(textoRestante(segundos: 41), "unos 50 s")
        try igual(textoRestante(segundos: 70), "1 min")
        try igual(textoRestante(segundos: 180), "unos 3 min")
    }

    prueba("EstimadorRestante espera 3 s, usa la media y se rebasa al reanudar") {
        var e = EstimadorRestante(inicio: 0)
        try igual(e.texto(progreso: 0.1, en: 2), nil)
        try igual(e.texto(progreso: 0.3, en: 6), "Faltan unos 20 s")
        try igual(e.texto(progreso: 0, en: 10), nil)
        e.reanudar(en: 20, progreso: 0.5)
        try igual(e.texto(progreso: 0.6, en: 22), nil)
        try igual(e.texto(progreso: 0.7, en: 24), "Faltan unos 10 s")
    }

    prueba("estadoIcono: cuenta, grabando, exportando sin pausa y reposo") {
        try igual(estadoIcono(fase: .grabando, cuenta: nil, segundos: 12.7, exportando: 0.4, pausada: true, sinVer: true),
                  .grabando("0:12"))
        try igual(estadoIcono(fase: .inactiva, cuenta: nil, segundos: 0, exportando: 0.4, pausada: false, sinVer: true),
                  .exportando(0.4, insignia: true))
        try igual(estadoIcono(fase: .inactiva, cuenta: nil, segundos: 0, exportando: nil, pausada: false, sinVer: true),
                  .reposo(insignia: true))
        try igual(estadoIcono(fase: .cuentaRegresiva, cuenta: 2, segundos: 0, exportando: 0.4, pausada: false, sinVer: true),
                  .cuenta(2))
    }

    prueba("estadoIcono: grabando en pausa muestra la pausa con el tiempo") {
        try igual(estadoIcono(fase: .grabando, cuenta: nil, segundos: 75, exportando: nil, pausada: false, sinVer: false, grabacionEnPausa: true),
                  .enPausa("1:15"))
        try igual(estadoIcono(fase: .grabando, cuenta: nil, segundos: 75, exportando: nil, pausada: false, sinVer: false, grabacionEnPausa: false),
                  .grabando("1:15"))
        try igual(estadoIcono(fase: .grabando, cuenta: nil, segundos: 75, exportando: nil, pausada: false, sinVer: false),
                  .grabando("1:15"))
        // Fuera de la grabación la pausa no cuenta.
        try igual(estadoIcono(fase: .inactiva, cuenta: nil, segundos: 0, exportando: nil, pausada: false, sinVer: false, grabacionEnPausa: true),
                  .reposo(insignia: false))
    }

    prueba("estadoIcono: un marcador recién puesto muestra la banderita; en pausa, no") {
        try igual(estadoIcono(fase: .grabando, cuenta: nil, segundos: 12, exportando: nil, pausada: false, sinVer: false, marcaReciente: true),
                  .marcando("0:12"))
        try igual(estadoIcono(fase: .grabando, cuenta: nil, segundos: 12, exportando: nil, pausada: false, sinVer: false, marcaReciente: false),
                  .grabando("0:12"))
        try igual(estadoIcono(fase: .grabando, cuenta: nil, segundos: 12, exportando: nil, pausada: false, sinVer: false,
                              grabacionEnPausa: true, marcaReciente: true), .enPausa("0:12"))
        try igual(estadoIcono(fase: .inactiva, cuenta: nil, segundos: 0, exportando: nil, pausada: false, sinVer: false, marcaReciente: true),
                  .reposo(insignia: false))
    }

    prueba("la fila de pausa del panel solo está activa mientras se graba") {
        try esperar(pausaDisponible(.grabando))
        for f in [FaseSesion.inactiva, .eligiendo, .cuentaRegresiva, .empezando, .parando] {
            try esperar(!pausaDisponible(f), "activa en \(f)")
        }
    }

    prueba("atajos por defecto de pausa y choque entre atajos") {
        try igual(Atajo.porDefectoPausa, Atajo(tecla: 35, modificadores: 2304, texto: "⌥⌘P"))
        try esperar(!atajosChocan(Atajo.porDefecto, Atajo.porDefectoPausa))
        try esperar(atajosChocan(Atajo.porDefectoPausa, Atajo(tecla: 35, modificadores: 2304, texto: "otro")))
        try esperar(!atajosChocan(Atajo.porDefectoPausa, Atajo(tecla: 35, modificadores: 768, texto: "⌘⇧P")))
        try esperar(!atajosChocan(Atajo.porDefectoPausa, Atajo(tecla: 15, modificadores: 2304, texto: "⌥⌘R")))
    }

    prueba("atajo de marcador por defecto ⌥⌘M y no choca con grabar ni pausar") {
        try igual(Atajo.porDefectoMarcador, Atajo(tecla: 46, modificadores: 2304, texto: "⌥⌘M"))
        try esperar(!atajosChocan(Atajo.porDefectoMarcador, Atajo.porDefectoPausa) && !atajosChocan(Atajo.porDefectoMarcador, Atajo.porDefecto))
    }

    prueba("accionPausa: solo se pausa y se reanuda mientras se graba, y el tiempo tiene que avanzar") {
        try igual(accionPausa(fase: .grabando, enPausa: false, ahora: 10, ultimoCambio: nil), .pausar)
        try igual(accionPausa(fase: .grabando, enPausa: true, ahora: 20, ultimoCambio: 10), .reanudar)
        // El mismo instante exacto (o uno anterior) del último cambio se ignora.
        try igual(accionPausa(fase: .grabando, enPausa: false, ahora: 20, ultimoCambio: 20), .ignorar)
        try igual(accionPausa(fase: .grabando, enPausa: true, ahora: 9, ultimoCambio: 10), .ignorar)
        for f in [FaseSesion.inactiva, .eligiendo, .cuentaRegresiva, .empezando, .parando] {
            try igual(accionPausa(fase: f, enPausa: false, ahora: 10, ultimoCambio: nil), .ignorar)
            // Reanudar mientras se para o fuera de la grabación tampoco.
            try igual(accionPausa(fase: f, enPausa: true, ahora: 10, ultimoCambio: nil), .ignorar)
        }
    }

    prueba("estadoIcono: empezando y parando también son grabando; la pausa no muestra la exportación") {
        try igual(estadoIcono(fase: .empezando, cuenta: nil, segundos: 0, exportando: nil, pausada: false, sinVer: false),
                  .grabando("0:00"))
        try igual(estadoIcono(fase: .parando, cuenta: nil, segundos: 65, exportando: nil, pausada: false, sinVer: false),
                  .grabando("1:05"))
        try igual(estadoIcono(fase: .inactiva, cuenta: nil, segundos: 0, exportando: 0.4, pausada: true, sinVer: false),
                  .reposo(insignia: false))
    }

    prueba("ubicarPanel: bajo el ícono, alineado a su derecha y dentro de la pantalla") {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 875)
        try cercaRect(ubicarPanel(icono: CGRect(x: 1300, y: 875, width: 30, height: 24), visible: visible,
                                  tamano: CGSize(width: 400, height: 600)),
                      CGRect(x: 930, y: 270, width: 400, height: 600))
        try cerca(Double(ubicarPanel(icono: CGRect(x: 100, y: 875, width: 30, height: 24), visible: visible,
                                     tamano: CGSize(width: 400, height: 600)).minX), 8, 1e-9)
        let alto = ubicarPanel(icono: CGRect(x: 1300, y: 875, width: 30, height: 24), visible: visible,
                               tamano: CGSize(width: 400, height: 2000))
        try cerca(Double(alto.height), 862, 1e-9)
        try cerca(Double(alto.minY), 8, 1e-9)
    }

    prueba("cabecera y textoGrabando") {
        try igual(cabecera(exportando: false), "Lista para grabar")
        try igual(cabecera(exportando: true), "Exportando")
        try igual(textoGrabando(.zona), "Grabando una zona")
        try igual(textoGrabando(.pantalla), "Grabando la pantalla")
        try igual(textoGrabando(.ventana), "Grabando una ventana")
    }

    prueba("textoReloj trunca el reloj en marcha") {
        try igual(textoReloj(segundos: 12.7), "0:12")
        try igual(textoReloj(segundos: 0), "0:00")
        try igual(textoReloj(segundos: 725.9), "12:05")
        try igual(textoReloj(segundos: 3725), "1:02:05")
        try igual(textoReloj(segundos: -3), "0:00")
    }

    prueba("filaFuente: zona, pantalla y ventana") {
        var f = filaFuente(.zona, pantalla: "Pantalla integrada", anchoPx: 2560, altoPx: 1440, ventana: nil)
        try igual(f.titulo, "Zona 2560 × 1440"); try igual(f.detalle, "Pantalla integrada")
        f = filaFuente(.pantalla, pantalla: "Pantalla integrada", anchoPx: 2880, altoPx: 1864, ventana: nil)
        try igual(f.titulo, "Pantalla integrada"); try igual(f.detalle, "Toda la pantalla, 2880 × 1864")
        f = filaFuente(.ventana, pantalla: "Pantalla integrada", anchoPx: 0, altoPx: 0,
                       ventana: VentanaElegida(app: "Chrome", titulo: "YouTube"))
        try igual(f.titulo, "Chrome"); try igual(f.detalle, "YouTube")
        f = filaFuente(.ventana, pantalla: "Pantalla integrada", anchoPx: 0, altoPx: 0, ventana: nil)
        try igual(f.titulo, "Ventana"); try igual(f.detalle, "Elige una ventana")
    }

    prueba("alternar agrega o quita una app del audio") {
        try igual(alternar(app: "a", en: .ninguno), .apps(["a"]))
        try igual(alternar(app: "a", en: .sistema), .apps(["a"]))
        try igual(alternar(app: "a", en: .apps(["a", "b"])), .apps(["b"]))
        try igual(alternar(app: "a", en: .apps(["a"])), .ninguno)
        try igual(alternar(app: "c", en: .apps(["a"])), .apps(["a", "c"]))
    }
    prueba("audio de apps: cuántos íconos caben en la fila cerrada") {
        try igual(iconosVisibles(total: 3, ancho: 288), 3)
        try igual(iconosVisibles(total: 10, ancho: 288), 10)
        try igual(iconosVisibles(total: 14, ancho: 288), 10)
        try igual(iconosVisibles(total: 14, ancho: 60), 1)
        try igual(iconosVisibles(total: 0, ancho: 288), 0)
    }
    prueba("audio de apps: Todo el sistema se alterna entre sistema y ninguno, y atenúa las apps solo encendido") {
        try igual(alternarSistema(.ninguno), .sistema)
        try igual(alternarSistema(.apps(["a"])), .sistema)
        try igual(alternarSistema(.sistema), .ninguno)
        try igual(appsAtenuadas(.sistema), true)
        try igual(appsAtenuadas(.ninguno), false)
        try igual(appsAtenuadas(.apps(["a"])), false)
    }

    prueba("sesion: qué hace un pedido de grabar según la fase") {
        // Atajo (alterna) y botón Grabar del panel.
        try igual(accionGrabar(fase: .inactiva, alternar: true), .iniciar)
        try igual(accionGrabar(fase: .inactiva, alternar: false), .iniciar)
        try igual(accionGrabar(fase: .eligiendo, alternar: true), .cancelarEleccion)
        try igual(accionGrabar(fase: .eligiendo, alternar: false), .cancelarEleccion)
        try igual(accionGrabar(fase: .cuentaRegresiva, alternar: true), .cancelarCuenta)
        try igual(accionGrabar(fase: .cuentaRegresiva, alternar: false), .ignorar)
        try igual(accionGrabar(fase: .grabando, alternar: true), .parar)
        try igual(accionGrabar(fase: .grabando, alternar: false), .ignorar)
        try igual(accionGrabar(fase: .empezando, alternar: true), .ignorar)
        try igual(accionGrabar(fase: .parando, alternar: true), .ignorar)
    }

    prueba("ajustes: textos de permisos y de la carpeta") {
        try igual(textoPermiso(.permitido), "Permitido")
        try igual(textoPermiso(.negado), "Negado")
        try igual(textoPermiso(.sinPedir), "Sin pedir")
        try igual(textoCarpeta(nombre: "Seer", madre: "Películas"), "Seer, dentro de Películas")
    }

    prueba("ajustes: una preferencia fuera de las opciones muestra la predeterminada") {
        try igual(opcionVigente(60, entre: [30, 60], predeterminada: 60), 60)
        try igual(opcionVigente(30, entre: [30, 60], predeterminada: 60), 30)
        try igual(opcionVigente(24, entre: [30, 60], predeterminada: 60), 60)
        try igual(opcionVigente(0, entre: [0, 3, 5], predeterminada: 3), 0)
        try igual(opcionVigente(4, entre: [0, 3, 5], predeterminada: 3), 3)
    }

    prueba("ajustes: solo las teclas con carácter imprimible sirven de atajo") {
        try igual(teclaDeAtajo("r"), "r")
        try igual(teclaDeAtajo("2"), "2")
        try igual(teclaDeAtajo(","), ",")
        try igual(teclaDeAtajo("\u{F702}"), nil)      // flecha izquierda
        try igual(teclaDeAtajo("\u{F704}"), nil)      // F1
        try igual(teclaDeAtajo(" "), nil)
        try igual(teclaDeAtajo("\r"), nil)
        try igual(teclaDeAtajo(""), nil)
        try igual(teclaDeAtajo("ab"), nil)
    }
    prueba("revisarAntesDeGrabar: el permiso de pantalla va primero, luego el disco") {
        try igual(revisarAntesDeGrabar(permisoPantalla: false, bytesLibres: 50_000_000_000), .faltaPermisoPantalla)
        try igual(revisarAntesDeGrabar(permisoPantalla: false, bytesLibres: 1_000_000_000), .faltaPermisoPantalla)
        try igual(revisarAntesDeGrabar(permisoPantalla: false, bytesLibres: nil), .faltaPermisoPantalla)
        try igual(revisarAntesDeGrabar(permisoPantalla: true, bytesLibres: 1_500_000_000), .sinEspacio)
        try igual(revisarAntesDeGrabar(permisoPantalla: true, bytesLibres: 1_999_999_999), .sinEspacio)
        try igual(revisarAntesDeGrabar(permisoPantalla: true, bytesLibres: 2_000_000_000), .seguir)
        try igual(revisarAntesDeGrabar(permisoPantalla: true, bytesLibres: 3_000_000_000), .seguir)
        try igual(revisarAntesDeGrabar(permisoPantalla: true, bytesLibres: nil), .seguir)
    }

    prueba("notaEntrada: Elegir sin dispositivo, Sin permiso con Abrir Ajustes, cámara ausente con Elegir") {
        // Ninguno: solo el botón Elegir, sin nota.
        try igual(notaEntrada(.ninguno, conectado: false, permiso: .sinPedir, esCamara: false), NotaEntrada(nota: nil, boton: .elegir))
        try igual(notaEntrada(.ninguno, conectado: false, permiso: .negado, esCamara: true), NotaEntrada(nota: nil, boton: .elegir))
        // Negado: "Sin permiso" y Abrir Ajustes, con predeterminado o con uno elegido.
        try igual(notaEntrada(.predeterminado, conectado: true, permiso: .negado, esCamara: false),
                  NotaEntrada(nota: .sinPermiso, boton: .abrirAjustes))
        try igual(notaEntrada(.id("a"), conectado: true, permiso: .negado, esCamara: true),
                  NotaEntrada(nota: .sinPermiso, boton: .abrirAjustes))
        // Con permiso o sin pedir, nada que decir.
        try igual(notaEntrada(.id("a"), conectado: true, permiso: .permitido, esCamara: true), nil)
        try igual(notaEntrada(.id("a"), conectado: true, permiso: .sinPedir, esCamara: false), nil)
        try igual(notaEntrada(.predeterminado, conectado: false, permiso: .permitido, esCamara: true), nil)
        // Cámara elegida que no está conectada: la nota del catálogo y Elegir; sin nombre conocido, "La cámara".
        try igual(notaEntrada(.id("a"), conectado: false, permiso: .permitido, esCamara: true),
                  NotaEntrada(nota: .camaraAusente("La cámara"), boton: .elegir))
        try igual(notaEntrada(.id("a"), conectado: false, permiso: .permitido, esCamara: true, nombre: "FaceTime HD"),
                  NotaEntrada(nota: .camaraAusente("FaceTime HD"), boton: .elegir))
        try igual(texto(notaEntrada(.id("a"), conectado: false, permiso: .sinPedir, esCamara: true, nombre: "FaceTime HD")!.nota!),
                  "FaceTime HD no está conectada.")
        // El micrófono que no está conectado no tiene nota: el catálogo no la trae.
        try igual(notaEntrada(.id("a"), conectado: false, permiso: .permitido, esCamara: false), nil)
    }

    prueba("altoListaDisponible: lo que sobra bajo el ícono, nunca menos de 60") {
        try cerca(altoListaDisponible(altoMaximo: 1000, resto: 600), 400, 1e-9)
        try cerca(altoListaDisponible(altoMaximo: 700, resto: 680), 60, 1e-9)
        try cerca(altoListaDisponible(altoMaximo: 500, resto: 600), 60, 1e-9)
    }

    prueba("subtituloGrabacion: el peso, el avance truncado o la pausa") {
        try igual(subtituloGrabacion(tipo: "Zona", peso: "48 MB", progreso: nil, pausada: false), "Zona, 48 MB")
        try igual(subtituloGrabacion(tipo: "Zona", peso: "48 MB", progreso: 0.45, pausada: false), "Zona, exportando 45 %")
        try igual(subtituloGrabacion(tipo: "Pantalla", peso: "1,2 GB", progreso: 0.999, pausada: false), "Pantalla, exportando 99 %")
        try igual(subtituloGrabacion(tipo: "Zona", peso: "48 MB", progreso: 0.3, pausada: true), "Zona, exportación en pausa")
        try igual(subtituloGrabacion(tipo: "Zona", peso: "48 MB", progreso: 0, pausada: false), "Zona, exportando 0 %")
        // Sin tipo (grabaciones de la versión 1): solo el peso, o el avance sin prefijo.
        try igual(subtituloGrabacion(tipo: "", peso: "48 MB", progreso: nil, pausada: false), "48 MB")
        try igual(subtituloGrabacion(tipo: "", peso: "48 MB", progreso: 0.45, pausada: false), "Exportando 45 %")
        try igual(subtituloGrabacion(tipo: "", peso: "48 MB", progreso: 0.3, pausada: true), "Exportación en pausa")
    }

    prueba("PedidosMiniatura: una ruta se pide una sola vez por sesión, salga bien o mal") {
        var p = PedidosMiniatura()
        try igual(p.pedir("/a"), true)
        try igual(p.pedir("/a"), false)          // sigue en curso
        try igual(p.pedir("/b"), true)           // otra ruta
        p.terminar("/a", ok: true)
        try igual(p.pedir("/a"), false)          // ya cargada
        p.terminar("/b", ok: false)
        try igual(p.pedir("/b"), false)          // falló: no se reintenta
        try igual(p.pedir("/c"), true)
    }
}

func pruebasFilaDesplazable() {
    prueba("fila: desplazar para ver la elegida") {
        func ver(_ inicio: Double, _ fin: Double, _ x: Double) -> Double? {
            desplazamientoParaVer(inicio: inicio, fin: fin, x: x, visible: 230, contenido: 440, margen: 26)
        }
        try igual(ver(65, 121, 0), nil)
        try igual(ver(375, 431, 0), 210)
        try igual(ver(251, 307, 0), 103)
        try igual(ver(65, 121, 147.5), 39)
        try igual(ver(3, 59, 0), nil)
        try igual(ver(375, 431, 210), nil)
    }

    prueba("fila: bordes del desplazamiento") {
        func ver(_ inicio: Double, _ fin: Double, _ x: Double, visible: Double = 230, contenido: Double = 440) -> Double? {
            desplazamientoParaVer(inicio: inicio, fin: fin, x: x, visible: visible, contenido: contenido, margen: 26)
        }
        // Contenido más angosto que lo visible: el tope no baja de 0 (nunca un desplazamiento negativo).
        try igual(ver(65, 121, 0, contenido: 200), nil)
        try igual(ver(30, 86, 10, contenido: 200), 0)
        // Contenido igual a lo visible: no hay nada que mover.
        try igual(ver(65, 121, 0, contenido: 230), nil)
        // Celda justo en los márgenes (inicio 26, fin 204 con visible 230): ya se ve entera.
        try igual(ver(26, 204, 0), nil)
        // Un movimiento de menos de 0,5 pt no se hace (pediría 100,3).
        try igual(ver(250, 304.3, 100), nil)
        // Y uno apenas mayor sí (pide 100,6).
        try igual(ver(250, 304.6, 100) ?? -1 > 100.5, true)
    }
}
