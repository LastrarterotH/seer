import Foundation

// El núcleo del panel de estilos (AjustesEstilo.swift): los rangos de la maqueta, la unidad del panel, el tope, el tipo
// de fondo, la cadencia de la vista previa durante un arrastre, el efecto de clic, lo que muestran y leen las cajas, y las
// formas y los colores del borde de la cámara.

func pruebasAjustesEstilo() {
    prueba("ajustes de estilo: rangos de la maqueta") {
        let esperados: [(AjusteEstilo, RangoAjuste, String)] = [
            (.desenfoque, RangoAjuste(minimo: 0, maximo: 100, paso: 5, unidad: "%"), "Desenfoque"),
            (.margen, RangoAjuste(minimo: 50, maximo: 100, paso: 1, unidad: "%"), "Tamaño"),
            (.esquinas, RangoAjuste(minimo: 0, maximo: 48, paso: 1, unidad: "pt"), "Esquinas"),
            (.sombra, RangoAjuste(minimo: 0, maximo: 100, paso: 5, unidad: "%"), "Sombra"),
            (.angulo, RangoAjuste(minimo: 0, maximo: 360, paso: 5, unidad: "°"), "Ángulo"),
            (.camaraTamano, RangoAjuste(minimo: 10, maximo: 40, paso: 1, unidad: "%"), "Tamaño"),
            (.camaraBorde, RangoAjuste(minimo: 0, maximo: 16, paso: 1, unidad: "px"), "Borde"),
            (.camaraSombra, RangoAjuste(minimo: 0, maximo: 100, paso: 5, unidad: "%"), "Sombra"),
            (.cursorTamano, RangoAjuste(minimo: 0.5, maximo: 3, paso: 0.1, unidad: "×"), "Tamaño"),
            (.cursorSuavizado, RangoAjuste(minimo: 0, maximo: 100, paso: 5, unidad: "%"), "Suavizado"),
            (.subtitulosTamano, RangoAjuste(minimo: 60, maximo: 180, paso: 5, unidad: "%"), "Tamaño"),
        ]
        try igual(AjusteEstilo.allCases.count, esperados.count)
        for (k, (ajuste, rango, etiqueta)) in esperados.enumerated() {
            try igual(AjusteEstilo.allCases[k], ajuste)
            try igual(ajuste.rango, rango)
            try igual(ajuste.etiqueta, etiqueta)
        }
    }

    prueba("ajustes de estilo: en la unidad del panel") {
        let e = Estilo.porDefecto
        let esperados: [(AjusteEstilo, Double)] = [
            (.margen, 84), (.esquinas, 12), (.sombra, 45), (.desenfoque, 0), (.angulo, 135), (.camaraTamano, 22),
            (.camaraBorde, 4), (.camaraSombra, 0), (.cursorTamano, 1.5), (.cursorSuavizado, 30),
        ]
        for (ajuste, valor) in esperados { try cerca(ajuste.valor(en: e), valor, 1e-9) }
    }

    prueba("ajustes de estilo: el ángulo es solo del degradado") {
        guard case .degradado(let a0, let b0, _) = Estilo.porDefecto.fondo else {
            throw Falla(description: "el fondo de Estilo.porDefecto no es un degradado")
        }
        var e = Estilo.porDefecto
        AjusteEstilo.angulo.fijar(90, en: &e)
        var esperado = Estilo.porDefecto
        esperado.fondo = .degradado(a0, b0, angulo: 90)
        try igual(e, esperado)                                  // solo cambia el ángulo
        AjusteEstilo.angulo.fijar(400, en: &e)
        try igual(AjusteEstilo.angulo.valor(en: e), 360)        // con tope
        // En un color, una galería o una imagen no hay ángulo: vale 0 y fijarlo no toca nada.
        for fondo in [Fondo.color(a0), .galeria(id: "noche:seer"), .imagen(ruta: "/tmp/fondo.png")] {
            var otro = Estilo.porDefecto
            otro.fondo = fondo
            AjusteEstilo.angulo.fijar(90, en: &otro)
            try igual(otro.fondo, fondo)
            try igual(AjusteEstilo.angulo.valor(en: otro), 0)
        }
        // Lo que muestra y lee su caja: grados enteros, al paso de 5.
        try igual(AjusteEstilo.angulo.texto(135), "135")
        try igual(AjusteEstilo.angulo.leer("92°"), 90)
        try igual(AjusteEstilo.angulo.leer("137 °"), 135)
    }

    prueba("ajustes de estilo: fijar con tope") {
        var e = Estilo.porDefecto
        AjusteEstilo.margen.fijar(30, en: &e)
        try igual(e.margen, 0.25)          // 30 se acota a 50 %: margen 0,25
        AjusteEstilo.sombra.fijar(-5, en: &e)
        try igual(e.sombraPorcentaje, 0)
        AjusteEstilo.cursorTamano.fijar(4, en: &e)
        try igual(e.cursor.tamano, 3)
        AjusteEstilo.desenfoque.fijar(50, en: &e)
        try igual(e.desenfoque, 0.5)
        // Cada ajuste escribe solo su campo, en la unidad del modelo.
        var c = Estilo.porDefecto
        AjusteEstilo.camaraTamano.fijar(30, en: &c)
        AjusteEstilo.camaraBorde.fijar(9, en: &c)
        AjusteEstilo.camaraSombra.fijar(35, en: &c)
        AjusteEstilo.cursorSuavizado.fijar(60, en: &c)
        AjusteEstilo.esquinas.fijar(20, en: &c)
        try cerca(c.camara.tamano, 0.3, 1e-12)
        try igual(c.camara.borde, 9)
        try cerca(c.camara.sombra, 0.35, 1e-12)
        try cerca(c.cursor.suavizado, 0.6, 1e-12)
        try igual(c.radioEsquinas, 20)
        var esperado = Estilo.porDefecto
        esperado.camara.tamano = c.camara.tamano
        esperado.camara.borde = 9
        esperado.camara.sombra = c.camara.sombra
        esperado.cursor.suavizado = c.cursor.suavizado
        esperado.radioEsquinas = 20
        try igual(c, esperado)
    }

    prueba("ajustes de estilo: fijar el mismo valor no toca nada") {
        // Decisión 4: un proyecto viejo conserva su radio de sombra (28) hasta que la sombra cambia de verdad.
        var e = Estilo.porDefecto
        AjusteEstilo.sombra.fijar(45, en: &e)
        try igual(e, Estilo.porDefecto)
        AjusteEstilo.sombra.fijar(50, en: &e)
        try cerca(e.sombraRadio, 12 + 0.36 * 50, 1e-9)
        try cerca(e.sombraOpacidad, 0.5, 1e-12)
        var n = Estilo.porDefecto
        AjusteEstilo.margen.fijar(.nan, en: &n)
        try igual(n, Estilo.porDefecto)
    }

    prueba("ajustes de estilo: tipo de fondo") {
        let a = RGBA(r: 0.1, g: 0.2, b: 0.3, a: 1), b = RGBA(r: 0.9, g: 0.8, b: 0.7, a: 1)
        try igual(tipoDeFondo(.galeria(id: "aurora:amanecer")), .galeria)
        try igual(tipoDeFondo(.degradado(a, b, angulo: 135)), .degradado)
        try igual(tipoDeFondo(.color(a)), .color)
        try igual(tipoDeFondo(.imagen(ruta: "/tmp/fondo.png")), .imagen)
        try igual(desenfoqueAplica(.galeria(id: "noche:seer")), true)
        try igual(desenfoqueAplica(.imagen(ruta: "/tmp/fondo.png")), true)
        try igual(desenfoqueAplica(.degradado(a, b, angulo: 135)), false)
        try igual(desenfoqueAplica(.color(a)), false)
        try igual(TipoFondo.allCases, [.galeria, .degradado, .color, .imagen])
        try igual(TipoFondo.allCases.map(\.nombre), ["Galería", "Degradado", "Color", "Imagen"])
    }

    prueba("cadencia: como mucho cada 0,12 s") {
        var c = Cadencia(intervalo: 0.12)
        try igual(c.toca(ahora: 0), true)
        try igual(c.toca(ahora: 0.05), false)
        try igual(c.toca(ahora: 0.121), true)
        try igual(c.toca(ahora: 0.2), false)
        try igual(c.toca(ahora: 0.25), true)
        // Una nueva empieza de cero: la primera vez siempre toca.
        var otra = Cadencia(intervalo: 0.12)
        try igual(otra.toca(ahora: 0.26), true)
    }

    prueba("cadencia: lo que falta") {
        var c = Cadencia(intervalo: 0.12)
        try igual(c.falta(ahora: 5), 0)
        _ = c.toca(ahora: 0)
        try cerca(c.falta(ahora: 0.05), 0.07, 1e-12)
        try igual(c.falta(ahora: 0.12), 0)
        try igual(c.falta(ahora: 0.3), 0)
    }

    prueba("cadencia: un arrastre cada 10 ms rearma como mucho cada 0,12 s y llega al último valor") {
        // La misma lógica que `ModeloEditor.previaDuranteGestoEstilo`: cada paso del arrastre es un `aviso`; `.ahora` rearma,
        // `.esperar(f)` programa una espera (que al vencer llama a `alVencer`) y `.nada` no hace nada.
        var c = Cadencia(intervalo: 0.12)
        let eventos = (0...60).map { Double($0) * 0.01 }        // de 0 a 0,6 s
        var rearmados: [Double] = []
        var vence: Double? = nil
        func hacer(_ p: PasoCadencia, _ t: Double) {
            switch p {
            case .ahora: rearmados.append(t)
            case .esperar(let f): vence = t + f
            case .nada: break
            }
        }
        var i = 0
        while i < eventos.count || vence != nil {
            let proximo = i < eventos.count ? eventos[i] : .infinity
            if let v = vence, v < proximo {
                vence = nil
                hacer(c.alVencer(ahora: v), v)
            } else {
                hacer(c.aviso(ahora: proximo, hayEspera: vence != nil), proximo)
                i += 1
            }
        }
        let juntos = zip(rearmados, rearmados.dropFirst()).filter { $1 - $0 < 0.12 - 1e-9 }
        try esperar(juntos.isEmpty, "rearmados a menos de 0,12 s: \(juntos) de \(rearmados)")
        try esperar((rearmados.last ?? 0) >= 0.6 - 1e-9, "el último valor (0,6 s) no se rearmó: \(rearmados)")
        try esperar(rearmados.count <= 6, "más de 6 rearmados en 0,6 s: \(rearmados)")
    }

    prueba("cursor: efecto de clic") {
        func cursor(_ pulso: Bool, _ onda: Bool) -> EstiloCursor {
            var c = Estilo.porDefecto.cursor; c.pulsoClic = pulso; c.onda = onda; return c
        }
        try igual(EfectoClic.allCases, [.ninguno, .anillo, .onda])
        try igual(EfectoClic.allCases.map(\.nombre), ["Ninguno", "Anillo", "Onda"])
        try igual(EfectoClic(cursor(false, true)), .ninguno)
        try igual(EfectoClic(cursor(false, false)), .ninguno)
        try igual(EfectoClic(cursor(true, false)), .anillo)
        try igual(EfectoClic(cursor(true, true)), .onda)
        var c = cursor(true, true)
        EfectoClic.ninguno.aplicar(a: &c); try igual(c.pulsoClic, false); try igual(c.onda, false)
        EfectoClic.anillo.aplicar(a: &c); try igual(c.pulsoClic, true); try igual(c.onda, false)
        EfectoClic.onda.aplicar(a: &c); try igual(c.pulsoClic, true); try igual(c.onda, true)
    }

    prueba("pestañas del panel") {
        try igual(PestanaEstilo.allCases, [.fondo, .cursor, .camara, .estilos, .musica])
        try igual(PestanaEstilo.allCases.map(\.nombre), ["Fondo", "Cursor", "Cámara", "Estilos", "Música"])
    }

    prueba("cámara: formas del panel") {
        try igual(formasCamaraPanel.map(\.forma), [.circulo, .cuadrado, .redondeado])
        try igual(formasCamaraPanel.map(\.nombre), ["Círculo", "Cuadrado", "Rectángulo"])
    }

    prueba("ajustes: nombre de cada forma de cámara") {
        try igual(FormaCamara.circulo.nombre, "Círculo")
        try igual(FormaCamara.cuadrado.nombre, "Cuadrado")
        try igual(FormaCamara.redondeado.nombre, "Rectángulo")
        try igual(formasCamaraPanel.map(\.forma), [.circulo, .cuadrado, .redondeado])
    }

    prueba("cámara: colores del borde") {
        let negro = RGBA(r: 0x11/255.0, g: 0x11/255.0, b: 0x13/255.0, a: 1)
        let rojo = RGBA(r: 0xE5/255.0, g: 0x28/255.0, b: 0x1F/255.0, a: 1)
        try igual(bordesCamara.map(\.nombre), ["Blanco", "Negro", "Rojo Seer"])
        try igual(bordesCamara.map(\.color), [EstiloCamara.colorBordeDeHoy, negro, rojo])
        try igual(bordeCamaraElegido(EstiloCamara.colorBordeDeHoy), 0)
        try igual(bordeCamaraElegido(negro), 1)
        try igual(bordeCamaraElegido(rojo), 2)
        // Cuenta lo que se ve: el mismo rojo a 8 bits por canal (como un proyecto guardado o el selector) también es el 2.
        try igual(bordeCamaraElegido(RGBA(r: 0.898, g: 0.157, b: 0.122, a: 1)), 2)
        try igual(bordeCamaraElegido(RGBA(r: 0x34/255.0, g: 0xC7/255.0, b: 0x7B/255.0, a: 1)), nil)     // un verde
        // El blanco de hoy va al 90 %: uno opaco es un color propio.
        try igual(bordeCamaraElegido(RGBA(r: 1, g: 1, b: 1, a: 1)), nil)
    }

    prueba("ajustes de estilo: la caja y el riel") {
        // Lo que muestra la caja: entero, o con un decimal en el tamaño del cursor.
        try igual(AjusteEstilo.margen.texto(84), "84")
        try igual(AjusteEstilo.sombra.texto(45), "45")
        try igual(AjusteEstilo.esquinas.texto(12.4), "12")
        try igual(AjusteEstilo.cursorTamano.texto(1.5), "1,5")
        try igual(AjusteEstilo.cursorTamano.texto(2), "2,0")
        // Lo escrito: con coma o punto, con su unidad o sin ella, al paso y con tope; nil si no se entiende.
        try igual(AjusteEstilo.margen.leer("90"), 90)
        try igual(AjusteEstilo.margen.leer(" 90 % "), 90)
        try igual(AjusteEstilo.margen.leer("90,4"), 90)
        try igual(AjusteEstilo.margen.leer("30"), 50)
        try igual(AjusteEstilo.margen.leer("120"), 100)
        try igual(AjusteEstilo.esquinas.leer("20pt"), 20)
        try igual(AjusteEstilo.sombra.leer("47"), 45)
        try igual(AjusteEstilo.cursorTamano.leer("1.73"), 1.7)
        try igual(AjusteEstilo.cursorTamano.leer("2,26×"), 2.3)
        try igual(AjusteEstilo.cursorTamano.leer("1,75"), 1.8)
        try igual(AjusteEstilo.cursorTamano.leer("0"), 0.5)
        try igual(AjusteEstilo.margen.leer(""), nil)
        try igual(AjusteEstilo.margen.leer("abc"), nil)
        try igual(AjusteEstilo.margen.leer("-3"), nil)
        // Las flechas: un paso, o diez con ⇧; al paso y con tope.
        try igual(AjusteEstilo.margen.paso(desde: 84, flecha: 1, mayusculas: false), 85)
        try igual(AjusteEstilo.margen.paso(desde: 84, flecha: 1, mayusculas: true), 94)
        try igual(AjusteEstilo.margen.paso(desde: 100, flecha: 1, mayusculas: false), 100)
        try igual(AjusteEstilo.sombra.paso(desde: 45, flecha: -1, mayusculas: true), 0)
        try igual(AjusteEstilo.cursorTamano.paso(desde: 1.5, flecha: -1, mayusculas: false), 1.4)
        try igual(AjusteEstilo.cursorTamano.paso(desde: 1.3, flecha: 1, mayusculas: false), 1.4)
        // El riel: dónde cae un valor (0 a 1) y qué valor da un punto del riel, ya al paso.
        let r = AjusteEstilo.margen.rango
        try igual(r.fraccion(50), 0)
        try igual(r.fraccion(100), 1)
        try igual(r.fraccion(75), 0.5)
        try igual(r.fraccion(40), 0)
        try igual(r.valor(enFraccion: 0.33), 67)
        try igual(r.valor(enFraccion: -0.2), 50)
        try igual(r.valor(enFraccion: 1.4), 100)
        try igual(AjusteEstilo.cursorTamano.rango.valor(enFraccion: 0.4), 1.5)
        try igual(AjusteEstilo.cursorTamano.rango.alPaso(0.8 + 0.13), 0.9)
    }
}
