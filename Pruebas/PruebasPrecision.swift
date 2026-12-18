import Foundation
import CoreGraphics

private func proyectoDePrueba() -> Proyecto {
    var p = Proyecto.inicial(eventos: Eventos(anchoPixeles: 1, altoPixeles: 1, escala: 1, duracion: 10,
                                              pantallaInicio: 0, muestras: [], clics: []))
    p.contenido = [Pedazo(inicio: 0, fin: 2), Pedazo(inicio: 2, fin: 4), Pedazo(inicio: 4, fin: 10)]
    p.zooms = [BloqueZoom(inicio: 1, fin: 3, nivel: 2, modo: .sigueMouse)]
    p.camara = [BloqueCamara(inicio: 0, fin: 5, posicion: .oculta), BloqueCamara(inicio: 5, fin: 10, posicion: .grande)]
    p.audio.voz = [TramoAudio(inicio: 6, fin: 7, volumen: 1)]
    return p
}

private func vista(pps: Double, t0: Double = 0, ancho: Double = 1028) -> VistaLinea {
    VistaLinea(t0: t0, pps: pps, ancho: ancho)
}

private func marcaEn(_ m: [MarcaRegla], _ t: Double) -> MarcaRegla? { m.first { abs($0.t - t) < 1e-9 } }

func pruebasPrecision() {
    prueba("imán: pega a la más cercana") {
        let a = [Ancla(t: 5.0, tipo: .cabezal), Ancla(t: 5.05, tipo: .clic), Ancla(t: 7, tipo: .corte)]
        let r1 = pegar(5.04, anclas: a, umbral: 0.08, fps: 60)
        try cerca(r1.t, 5.05, 1e-12); try igual(r1.ancla?.tipo, .clic)
        let r2 = pegar(5.02, anclas: a, umbral: 0.08, fps: 60)
        try cerca(r2.t, 5.0, 1e-12); try igual(r2.ancla?.tipo, .cabezal)
        let r3 = pegar(6.004, anclas: a, umbral: 0.08, fps: 60)
        try cerca(r3.t, 6.0, 1e-12); try esperar(r3.ancla == nil)
        let r4 = pegar(5.04, anclas: a, umbral: 0.08, fps: 60, activo: false)
        try cerca(r4.t, 302.0 / 60, 1e-12); try esperar(r4.ancla == nil)
    }

    prueba("imán: empate gana la primera") {
        let r = pegar(5.01, anclas: [Ancla(t: 5, tipo: .cabezal), Ancla(t: 5, tipo: .clic)], umbral: 0.08, fps: 60)
        try igual(r.ancla?.tipo, .cabezal)
    }

    prueba("anclas del proyecto") {
        let clics = [Clic(t: 1.5, x: 0, y: 0, boton: .izquierdo, baja: true),
                     Clic(t: 1.6, x: 0, y: 0, boton: .izquierdo, baja: false)]
        let a = anclas(proyecto: proyectoDePrueba(), clics: clics, cabezal: 9)
        func hay(_ t: Double, _ tipo: TipoAncla) -> Bool { a.contains(Ancla(t: t, tipo: tipo)) }
        try igual(a.first, Ancla(t: 9, tipo: .cabezal))
        try esperar(hay(1.5, .clic)); try esperar(!a.contains { $0.t == 1.6 })
        try esperar(hay(2, .corte)); try esperar(hay(4, .corte))
        try esperar(hay(1, .zoom)); try esperar(hay(3, .zoom))
        try esperar(hay(5, .camara)); try esperar(!hay(0, .camara))
        try esperar(hay(6, .tramoAudio)); try esperar(hay(7, .tramoAudio))
        try igual(a.count, 9)
        let b = anclas(proyecto: proyectoDePrueba(), clics: clics, cabezal: 9, excluirLimite: 0)
        try esperar(!b.contains(Ancla(t: 2, tipo: .corte))); try esperar(b.contains(Ancla(t: 4, tipo: .corte)))
    }

    prueba("vista: lupa") {
        var v = vista(pps: 8)
        try cerca(v.ppsAjuste(duracion: 125), 8, 1e-12)
        v.lupa(1.6, ancla: 50, duracion: 125, fps: 60)
        try cerca(v.pps, 12.8, 1e-9)
        try cerca(v.x(50), 14 + 50 * 8, 1e-9)
        v.lupa(1 / 1.6, ancla: 50, duracion: 125, fps: 60)
        try cerca(v.pps, 8, 1e-9); try cerca(v.t0, 0, 1e-9)
        for _ in 0..<30 { v.lupa(1.6, ancla: 50, duracion: 125, fps: 60) }
        try cerca(v.pps, 2640, 1e-9)
        try cerca(v.t(v.x(33.3)), 33.3, 1e-9)
    }

    prueba("vista: seguir y mostrar") {
        var v = vista(pps: 20, ancho: 428)
        try cerca(v.visible, 20, 1e-12)
        v.seguir(19.5, duracion: 125, fps: 60)
        try cerca(v.t0, 16.5, 1e-9)
        v.mostrar(50, duracion: 125, fps: 60)
        try cerca(v.t0, 44, 1e-9)
    }

    prueba("vista: desplazar y límites") {
        var v = vista(pps: 20, ancho: 428)
        v.desplazar(puntos: -100, duracion: 125, fps: 60)
        try cerca(v.t0, 0, 1e-12)
        v.desplazar(puntos: 1_000_000, duracion: 125, fps: 60)
        try cerca(v.t0, 105, 1e-9)
        var w = vista(pps: 1)
        w.limitar(duracion: 125, fps: 60)
        try cerca(w.pps, 8, 1e-12)
    }

    prueba("rótulos") {
        let todo = vista(pps: 8)
        let r1 = rotuloLupa(todo, duracion: 125, fps: 60)
        try igual(r1.negrita, "Todo"); try igual(r1.resto, " a la vista")
        let r2 = rotuloLupa(vista(pps: 400 / 24.0, ancho: 428), duracion: 125, fps: 60)
        try igual(r2.negrita, "24 s"); try igual(r2.resto, " a la vista")
        let r3 = rotuloLupa(vista(pps: 400 / 2.5, ancho: 428), duracion: 125, fps: 60)
        try igual(r3.negrita, "2,50 s")
        let r4 = rotuloLupa(vista(pps: 300), duracion: 125, fps: 60)
        try igual(r4.negrita, "Cuadro por cuadro"); try igual(r4.resto, "")
        try igual(rotuloRegla(vista(pps: 300), fps: 60), "Regla en cuadros, 60 por segundo")
        try igual(rotuloRegla(vista(pps: 300), fps: 30), "Regla en cuadros, 30 por segundo")
        try igual(rotuloRegla(vista(pps: 8), fps: 60), "Regla en segundos")
    }

    prueba("regla en segundos") {
        let m = marcasRegla(vista(pps: 8), duracion: 125, fps: 60)
        try igual(m.first?.t, 0); try cerca(m.last?.t ?? -1, 124, 1e-9); try igual(m.count, 63)
        try esperar(m.allSatisfy { $0.t >= 0 && $0.t <= 125 })
        for (i, x) in m.enumerated() { try cerca(x.t, Double(i) * 2, 1e-9) }
        try esperar(marcaEn(m, 0)?.mayor == true); try esperar(marcaEn(m, 10)?.mayor == true)
        try esperar(marcaEn(m, 20)?.mayor == true); try esperar(marcaEn(m, 2)?.mayor == false)
        try igual(marcaEn(m, 60)?.texto, "1:00"); try esperar(marcaEn(m, 2)?.texto == nil)
    }

    prueba("regla en cuadros") {
        let m = marcasRegla(vista(pps: 600), duracion: 125, fps: 60)
        let uno = marcaEn(m, 1)
        try esperar(uno?.mayor == true); try igual(uno?.texto, "0:01")
        try igual(marcaEn(m, 5.0 / 60)?.texto, "5"); try esperar(marcaEn(m, 3.0 / 60)?.texto == nil)
        try esperar(marcaEn(m, 3.0 / 60)?.mayor == false)
    }

    prueba("regla: pasos intermedios y décimas") {
        // pps 100: st = 1 (100 >= 68), marcas cada 0,2 s y mayores cada 1 s
        let n = marcasRegla(vista(pps: 100, ancho: 428), duracion: 125, fps: 60)
        try esperar(marcaEn(n, 0.2)?.mayor == false); try igual(marcaEn(n, 1)?.texto, "0:01")
        // pps 400 a 30 cps: 13 puntos por cuadro, una marca por cuadro
        let o = marcasRegla(vista(pps: 400, ancho: 428), duracion: 125, fps: 30)
        try igual(marcaEn(o, 1)?.texto, "0:01"); try esperar(marcaEn(o, 1.0 / 30)?.mayor == false)
        // pps 40: st = 2 (2*40 = 80 >= 68), div 4, marcas cada 0,5 s
        let p = marcasRegla(vista(pps: 40, ancho: 428), duracion: 125, fps: 60)
        try esperar(marcaEn(p, 0.5)?.mayor == false); try igual(marcaEn(p, 2)?.texto, "0:02")
    }

    prueba("tiempos") {
        try igual(formatoTiempo(66.6), "1:06,60")
        try igual(formatoTiempo(-1), "0:00,00")
        try igual(formatoTiempo(59.999), "1:00,00")
        try igual(partesTiempo(66.6).minutosSegundos, "1:06"); try igual(partesTiempo(66.6).centesimas, "60")
        try cerca(leerTiempo("1:06,60") ?? -1, 66.6, 1e-9)
        try cerca(leerTiempo("66,6") ?? -1, 66.6, 1e-9)
        try cerca(leerTiempo("66.6") ?? -1, 66.6, 1e-9)
        try cerca(leerTiempo("1:06") ?? -1, 66, 1e-9)
        for malo in ["", "abc", "1:xx", "-3", "1:2:3", ":", "nan", "inf", "1e3"] { try esperar(leerTiempo(malo) == nil, malo) }
        try igual(formatoSegundos(8), "8,00 s")
        try igual(cuadroDe(31.5, fps: 60), 30)
    }

    prueba("velocidades") {
        try igual(formatoVelocidad(2), "×2"); try igual(formatoVelocidad(1.5), "×1,5"); try igual(formatoVelocidad(0.75), "×0,75")
        try cerca(leerVelocidad("×1,5") ?? -1, 1.5, 1e-12)
        try cerca(leerVelocidad("1.5") ?? -1, 1.5, 1e-12)
        try cerca(leerVelocidad("15") ?? -1, 15, 1e-12)
        try cerca(leerVelocidad("100") ?? -1, 100, 1e-12)
        for malo in ["abc", "0", "-2", "", "×", "nan", "inf"] { try esperar(leerVelocidad(malo) == nil, malo) }
    }

    prueba("teclas") {
        func k(_ c: String, _ cod: UInt16 = 0, cmd: Bool = false, opt: Bool = false, ctl: Bool = false, may: Bool = false) -> AccionTecla? {
            accionTecla(caracteres: c, codigo: cod, comando: cmd, opcion: opt, control: ctl, mayusculas: may)
        }
        try igual(k(" ", 49), .reproducir)
        try igual(k("", 123), .cuadros(-1)); try igual(k("", 124), .cuadros(1))
        try igual(k("", 124, may: true), .segundos(1)); try igual(k("", 123, may: true), .segundos(-1))
        try igual(k("", 123, opt: true), .moverElegido(-1)); try igual(k("", 124, opt: true), .moverElegido(1))
        try igual(k("c"), .dividir); try igual(k("C", may: true), .dividir)
        try igual(k("", 51), .quitar); try igual(k("", 117), .quitar)
        try igual(k("1"), .velocidad(1)); try igual(k("2"), .velocidad(2))
        try igual(k("4"), .velocidad(4)); try igual(k("8"), .velocidad(8)); try esperar(k("3") == nil)
        try igual(k("j"), .atras); try igual(k("k"), .pausar); try igual(k("l"), .adelante)
        try igual(k("?", may: true), .verAtajos); try igual(k("", 53), .soltar)
        try igual(k("+", cmd: true), .lupa(1)); try igual(k("=", cmd: true), .lupa(1)); try igual(k("-", cmd: true), .lupa(-1))
        try esperar(k("c", cmd: true) == nil)
        try esperar(k("1", cmd: true) == nil); try esperar(k("c", ctl: true) == nil)
        try esperar(k("+") == nil)
        for v in velocidadesRapidas where v == v.rounded() && v < 10 { try igual(k(String(Int(v))), .velocidad(v)) }
        try esperar(k("1.5") == nil)
        let fila = atajosCompletos.first { $0.texto.hasPrefix("Velocidad") }
        try igual(fila?.teclas ?? [], velocidadesRapidas.filter { $0 == $0.rounded() && $0 < 10 }.map { String(Int($0)) })
    }

    prueba("teclas: Z") {
        func k(_ c: String, _ cod: UInt16 = 6, cmd: Bool = false, opt: Bool = false, may: Bool = false) -> AccionTecla? {
            accionTecla(caracteres: c, codigo: cod, comando: cmd, opcion: opt, control: false, mayusculas: may)
        }
        try igual(k("z"), .zoom); try igual(k("Z", may: true), .zoom)
        try esperar(k("z", cmd: true) == nil); try esperar(k("Z", cmd: true, may: true) == nil)
        try esperar(k("z", opt: true) == nil)
    }

    prueba("deshacer fuera de la raíz") {
        try esperar(atiendeDeshacerFueraDeRaiz(primerRespondedorEnRaiz: false, editandoTexto: false))
        try esperar(!atiendeDeshacerFueraDeRaiz(primerRespondedorEnRaiz: true, editandoTexto: false))
        try esperar(!atiendeDeshacerFueraDeRaiz(primerRespondedorEnRaiz: false, editandoTexto: true))
        try esperar(!atiendeDeshacerFueraDeRaiz(primerRespondedorEnRaiz: true, editandoTexto: true))
    }

    prueba("atajo de deshacer por la letra") {
        func a(_ c: String, cmd: Bool = true, may: Bool = false, opt: Bool = false, ctl: Bool = false) -> AtajoDeshacer? {
            atajoDeshacer(caracteres: c, comando: cmd, mayusculas: may, opcion: opt, control: ctl)
        }
        try igual(a("z"), .deshacer)
        try igual(a("Z", may: true), .rehacer); try igual(a("z", may: true), .rehacer)
        try esperar(a("w") == nil); try esperar(a("z", cmd: false) == nil)
        try esperar(a("z", opt: true) == nil); try esperar(a("z", ctl: true) == nil)
        try esperar(a("") == nil)
    }

    prueba("teclas: S") {
        func k(_ c: String, cmd: Bool = false, opt: Bool = false, may: Bool = false) -> AccionTecla? {
            accionTecla(caracteres: c, codigo: 1, comando: cmd, opcion: opt, control: false, mayusculas: may)
        }
        try igual(k("s"), .silenciar); try igual(k("S", may: true), .silenciar)
        try esperar(k("s", cmd: true) == nil); try esperar(k("s", opt: true) == nil)
    }

    prueba("atajos de la fila: cada tecla sabe qué hace") {
        func k(_ c: String, _ cod: UInt16, cmd: Bool = false, opt: Bool = false, may: Bool = false) -> AccionAtajo? {
            accionTecla(caracteres: c, codigo: cod, comando: cmd, opcion: opt, control: false, mayusculas: may).map { .tecla($0) }
        }
        func de(_ t: String) -> AtajoEditor { atajosFila.first { $0.texto == t }! }
        for a in atajosFila { try igual(a.acciones.count, a.teclas.count) }
        try igual(de("Reproducir").acciones, [.tecla(.reproducir)])
        try igual(de("Un cuadro").acciones, [.tecla(.cuadros(-1)), .tecla(.cuadros(1))])
        try igual(de("Un segundo").acciones, [nil, .tecla(.segundos(-1)), .tecla(.segundos(1))])
        try igual(de("Dividir").acciones, [.tecla(.dividir)])
        try igual(de("Zoom").acciones, [.tecla(.zoom)])
        try igual(de("Deshacer").acciones, [.deshacer])
        try igual(de("Lupa").acciones, [.tecla(.lupa(1)), .tecla(.lupa(-1))])
        // Y cada una es lo que el teclado produce con esa tecla.
        try igual(de("Reproducir").acciones[0], k(" ", 49))
        try igual(de("Un cuadro").acciones, [k("", 123), k("", 124)])
        try igual(de("Un segundo").acciones, [nil, k("", 123, may: true), k("", 124, may: true)])
        try igual(de("Dividir").acciones[0], k("c", 8))
        try igual(de("Zoom").acciones[0], k("z", 6))
        try igual(de("Lupa").acciones, [k("+", 24, cmd: true), k("-", 27, cmd: true)])
        try esperar(atajosCompletos.allSatisfy { $0.acciones.allSatisfy { $0 == nil } })
    }

    prueba("atajos de la fila y de la hoja") {
        try igual(atajosFila.map(\.texto), ["Reproducir", "Un cuadro", "Un segundo", "Dividir", "Zoom", "Tapar", "Deshacer", "Lupa"])
        try igual(atajosFila.first, AtajoEditor(teclas: ["Espacio"], texto: "Reproducir"))
        for t in ["Quitar", "Silenciar", "Mover bloque"] { try esperar(!atajosFila.contains { $0.texto == t }) }
        try esperar(!atajosFila.contains { $0.texto == "Mover pedazo" })
        try esperar(atajosCompletos.count >= atajosFila.count)
        try esperar(atajosCompletos.contains(AtajoEditor(teclas: ["Z"], texto: "Agregar un zoom en el cabezal")))
        try esperar(atajosCompletos.contains(AtajoEditor(
            teclas: ["C"], texto: "Dividir en el cabezal (Contenido; Cámara si hay un bloque de cámara elegido)")))
        try esperar(atajosCompletos.contains(AtajoEditor(teclas: ["⌥←", "⌥→"], texto: "Mover el bloque elegido un cuadro")))
        try esperar(atajosCompletos.contains(AtajoEditor(teclas: ["⌫"], texto: "Quitar lo elegido")))
        try esperar(atajosCompletos.contains(AtajoEditor(teclas: ["S"], texto: "Silenciar el rango marcado (Audio)")))
    }

    prueba("atajos de la fila: ninguno se queda sin efecto con la fila a la vista") {
        for a in atajosFila {
            for acc in a.acciones {
                guard case .tecla(let t)? = acc else { continue }
                if case .aviso(_)? = ordenTecla(t, seleccion: nil, rango: nil) { throw Falla(description: "\(a.texto): \(t) solo avisa") }
            }
        }
    }

    prueba("atajosCompletos es la tabla 3.5 del diseño, en orden") {
        let tabla: [(String, [String])] = [
            ("Reproducir y pausar", ["Espacio"]),
            ("Un cuadro", ["←", "→"]),
            ("Un segundo", ["⇧←", "⇧→"]),
            ("Dividir en el cabezal (Contenido; Cámara si hay un bloque de cámara elegido)", ["C"]),
            ("Quitar lo elegido", ["⌫"]),
            ("Agregar un zoom en el cabezal", ["Z"]),
            ("Tapar una zona desde el cabezal", ["T"]),
            ("Silenciar el rango marcado (Audio)", ["S"]),
            ("Mover el bloque elegido un cuadro", ["⌥←", "⌥→"]),
            ("Deshacer y rehacer", ["⌘Z", "⇧⌘Z"]),
            ("Lupa", ["⌘+", "⌘−"]),
            ("Velocidad ×1, ×2, ×4, ×8 del pedazo elegido", ["1", "2", "4", "8"]),
            ("Reproducir hacia atrás, pausar, reproducir; L otra vez acelera la vista previa (×2, ×4, ×8) sin cambiar el video", ["J", "K", "L"]),
            ("Ver todos los atajos", ["?"]),
            ("Soltar lo elegido", ["Esc"]),
        ]
        try igual(atajosCompletos.count, tabla.count)
        for (a, (texto, teclas)) in zip(atajosCompletos, tabla) {
            try igual(a.texto, texto); try igual(a.teclas, teclas)
        }
    }

    prueba("textos del editor sin caracteres prohibidos") {
        let avisos: [AvisoEditor] = [.dividido(44.5), .yaDividido, .cortado, .recuperado, .rangoCortado(43.2, 45.6), .rangoVelocidad(2),
                                     .deshecho, .rehecho, .nadaQueDeshacer, .nadaQueRehacer, .imanActivado, .imanDesactivado,
                                     .eligeAlgo, .primeroYUltimo, .zoomAgregado, .yaHayZoom, .noCabeZoom, .zoomQuitado,
                                     .camaraDividida(50), .camaraQuitada, .camaraUnBloque, .zoomAutomatico(true), .zoomAutomatico(false),
                                     .aplicadoATodos(5), .camaraEn(.grande), .camaraEn(.oculta), .camaraEn(.esquina(.inferiorDerecha)),
                                     .tramoSilenciado, .tramoAlCien, .tramoQuitado, .eligeAudio, .tramoCorto, .pedazoCortado,
                                     .limpiarVoz(70), .limpiarVozApagado, .vozNoLimpia]
        var textos = avisos.map { texto($0) }
        textos += [textoLimpiando(0.4), texto(NoDisponibleEditor.preparandoAudio)]
        for a in atajosFila + atajosCompletos { textos.append(a.texto); textos += a.teclas }
        let tipos: [TipoAncla] = [.cabezal, .clic, .corte, .zoom, .camara, .tramoAudio]
        textos += tipos.map { nombre($0) }
        for pps in [8.0, 100, 300] {
            let v = vista(pps: pps)
            let l = rotuloLupa(v, duracion: 125, fps: 60)
            textos += [l.negrita, l.resto, rotuloRegla(v, fps: 60)]
        }
        textos.append(textoRecorrido(viendo: 31.5, cabezal: 29))
        let p1 = textoPunta(31.5, fps: 60, pegado: nil), p2 = textoPunta(31.5, fps: 60, pegado: Ancla(t: 31.5, tipo: .clic), prefijo: "Empieza")
        textos += [p1.texto, p1.detalle, p2.texto, p2.detalle]
        for t in textos {
            for malo in ["—", "«", "»", "Gracias"] { try esperar(!t.contains(malo), "\(t) contiene \(malo)") }
        }
        try igual(texto(.dividido(44.5)), "Contenido dividido en 0:44,50")
        try igual(texto(.rangoCortado(43.2, 45.6)), "Cortado de 0:43,20 a 0:45,60")
        try igual(texto(.rangoVelocidad(2)), "Rango a ×2")
        try igual(textoRecorrido(viendo: 31.5, cabezal: 29), "Viendo 0:31,50 · el cabezal sigue en 0:29,00")
        try igual(p1.texto, "0:31,50"); try igual(p1.detalle, "cuadro 30")
        try igual(p2.texto, "Empieza 0:31,50"); try igual(p2.detalle, "pegado a un clic")
    }
    prueba("peso estimado") {
        var s = Salida()
        try igual(pesoEstimado(duracionFinal: 104, salida: s, conAudio: true), Int64((16_000_000 + 192_000) * 104 / 8))
        try igual(pesoEstimado(duracionFinal: 104, salida: s, conAudio: false), Int64(16_000_000 * 104 / 8))
        s.codec = .hevc
        try igual(pesoEstimado(duracionFinal: 104, salida: s, conAudio: false), Int64(Exportador.tasaDeBits(s)) * 104 / 8)
        try igual(Exportador.tasaDeBits(s), 11_200_000)
        try igual(pesoEstimado(duracionFinal: 0, salida: Salida(), conAudio: true), 0)
        try igual(pesoEstimado(duracionFinal: -5, salida: Salida(), conAudio: true), 0)
    }

    prueba("subtítulo de la hoja") {
        try igual(subtituloHoja(duracionFinal: 104, bytes: 210_496_000), "MP4 de 1:44 · hasta 210 MB")
        try igual(subtituloHoja(duracionFinal: 104, bytes: pesoEstimado(duracionFinal: 104, salida: Salida(), conAudio: true)),
                  "MP4 de 1:44 · hasta 210 MB")
        try igual(subtituloHoja(duracionFinal: 3000, bytes: 2_000_000_000), "MP4 de 50:00 · hasta 2,0 GB")
    }

    prueba("texto de la barra al exportar") {
        try igual(textoExportandoBarra(0.45), "Exportando 45 %")
        try igual(textoExportandoBarra(0), "Exportando 0 %")
        try igual(textoExportandoBarra(1.7), "Exportando 100 %")
        try igual(textoExportandoBarra(.nan), "Exportando 0 %")
    }

    prueba("motivo para no exportar") {
        try igual(motivoSinExportarEditor(grabando: true, otraEnCurso: true, duracionFinal: 0), NoDisponibleEditor.comun(.grabando))
        try igual(motivoSinExportarEditor(grabando: false, otraEnCurso: true, duracionFinal: 0), NoDisponibleEditor.comun(.otraExportacion))
        try igual(motivoSinExportarEditor(grabando: false, otraEnCurso: false, duracionFinal: 0), NoDisponibleEditor.todoCortado)
        try esperar(motivoSinExportarEditor(grabando: false, otraEnCurso: false, duracionFinal: 1) == nil)
        try igual(texto(NoDisponibleEditor.comun(.grabando)), "Disponible cuando pares de grabar")
        try igual(texto(NoDisponibleEditor.comun(.otraExportacion)), "Disponible cuando termine la exportación")
        try igual(texto(NoDisponibleEditor.todoCortado), "Todo el contenido está cortado")
    }

    prueba("motivo para no exportar: preparando el audio") {
        try igual(motivoSinExportarEditor(grabando: true, otraEnCurso: false, duracionFinal: 1, preparandoAudio: true),
                  NoDisponibleEditor.comun(.grabando))
        try igual(motivoSinExportarEditor(grabando: false, otraEnCurso: true, duracionFinal: 1, preparandoAudio: true),
                  NoDisponibleEditor.comun(.otraExportacion))
        try igual(motivoSinExportarEditor(grabando: false, otraEnCurso: false, duracionFinal: 0, preparandoAudio: true),
                  NoDisponibleEditor.todoCortado)
        try igual(motivoSinExportarEditor(grabando: false, otraEnCurso: false, duracionFinal: 1, preparandoAudio: true),
                  NoDisponibleEditor.preparandoAudio)
        try esperar(motivoSinExportarEditor(grabando: false, otraEnCurso: false, duracionFinal: 1, preparandoAudio: false) == nil)
        try igual(texto(NoDisponibleEditor.preparandoAudio), "Disponible cuando termine de preparar el audio")
    }

    prueba("anclas: sin el bloque arrastrado") {
        var p = proyectoDePrueba()
        p.zooms = [BloqueZoom(inicio: 1, fin: 3, nivel: 2, modo: .sigueMouse), BloqueZoom(inicio: 5, fin: 7, nivel: 2, modo: .sigueMouse)]
        p.camara = [BloqueCamara(inicio: 0, fin: 4, posicion: .oculta), BloqueCamara(inicio: 4, fin: 10, posicion: .grande)]
        p.audio.voz = [TramoAudio(inicio: 6, fin: 7, volumen: 1)]
        func hay(_ a: [Ancla], _ t: Double, _ tipo: TipoAncla) -> Bool { a.contains(Ancla(t: t, tipo: tipo)) }
        let z = anclas(proyecto: p, clics: [], cabezal: 9, excluir: .zoom(0))
        try esperar(!hay(z, 1, .zoom)); try esperar(!hay(z, 3, .zoom))
        try esperar(hay(z, 5, .zoom)); try esperar(hay(z, 7, .zoom))
        let c = anclas(proyecto: p, clics: [], cabezal: 9, excluir: .camara(1))
        try esperar(!hay(c, 4, .camara))
        try esperar(hay(c, 1, .zoom))
        // El tramo de voz de 6 a 7 deja de ser ancla; el borde del zoom que cae en 7 sigue siéndolo.
        let t = anclas(proyecto: p, clics: [], cabezal: 9, excluir: .tramo(.voz, 0))
        try esperar(!hay(t, 6, .tramoAudio)); try esperar(!hay(t, 7, .tramoAudio))
        try esperar(hay(t, 7, .zoom))
        // Sin `excluir` y con un pedazo elegido todo sigue como antes.
        try igual(anclas(proyecto: p, clics: [], cabezal: 9, excluir: .pedazo(0)), anclas(proyecto: p, clics: [], cabezal: 9))
    }
}
