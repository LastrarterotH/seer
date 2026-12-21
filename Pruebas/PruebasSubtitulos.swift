import Foundation
import CoreGraphics
import CoreImage

// Subtítulos (Seer 1.5): armarlos desde las palabras, partirlos en líneas, el .srt en el tiempo del video final, editarlos,
// guardarlos y dibujarlos.

private func palabras(_ texto: String, desde t0: Double, cada paso: Double = 0.3) -> [PalabraVoz] {
    texto.split(separator: " ").enumerated().map { k, p in
        PalabraVoz(texto: " " + p, inicio: t0 + Double(k) * paso, fin: t0 + Double(k) * paso + paso * 0.9)
    }
}

func pruebasSubtitulos() {
    prueba("las palabras se juntan en subtítulos: por largo, por silencio, por duración y por punto") {
        // Un silencio de 2 s parte.
        let a = armarSubtitulos(palabras("hola a todos", desde: 1) + palabras("vamos a empezar", desde: 4))
        try igual(a.map(\.texto), ["hola a todos", "vamos a empezar"])
        try cerca(a[0].inicio, 1, 1e-9)
        // Un texto largo se parte antes de pasar de dos líneas (84 caracteres) y de 6 s.
        let largo = Array(repeating: "palabra", count: 30).joined(separator: " ")
        let b = armarSubtitulos(palabras(largo, desde: 0, cada: 0.15))
        try esperar(b.count >= 3, "\(b.count)")
        try esperar(b.allSatisfy { $0.texto.count <= caracteresPorSubtitulo }, b.map(\.texto).description)
        try esperar(b.allSatisfy { $0.fin - $0.inicio <= duracionMaximaSubtitulo + 0.3 })
        // Tras un punto, si ya hay media línea, empieza otro.
        let c = armarSubtitulos(palabras("esto es una frase que termina aquí. Y esta es otra", desde: 0))
        try igual(c.map(\.texto), ["esto es una frase que termina aquí.", "Y esta es otra"])
        // Uno muy corto se queda a la vista 1 s si el siguiente no empieza antes.
        let d = armarSubtitulos([PalabraVoz(texto: "Sí.", inicio: 2, fin: 2.3)])
        try cerca(d[0].fin, 3, 1e-9)
        try igual(armarSubtitulos([]), [])
        try igual(armarSubtitulos([PalabraVoz(texto: "  ", inicio: 0, fin: 1)]), [])
    }

    prueba("el texto en una o dos líneas, cortado cerca de la mitad") {
        try igual(lineasSubtitulo("corto"), ["corto"])
        let l = lineasSubtitulo("Vamos a hablar acerca de algo que es bastante abstracto, pero la idea es")
        try igual(l.count, 2)
        try esperar(abs(l[0].count - l[1].count) <= 12, l.description)
        try igual(l.joined(separator: " "), "Vamos a hablar acerca de algo que es bastante abstracto, pero la idea es")
        try igual(lineasSubtitulo("   "), [])
    }

    prueba("qué subtítulo se ve en cada instante") {
        let s = [Subtitulo(inicio: 1, fin: 2, texto: "a"), Subtitulo(inicio: 2, fin: 3, texto: "b"), Subtitulo(inicio: 5, fin: 6, texto: " ")]
        try igual(subtituloEn(s, t: 0.5), nil)
        try igual(subtituloEn(s, t: 1), 0)
        try igual(subtituloEn(s, t: 2), 1)
        try igual(subtituloEn(s, t: 3.5), nil)
        try igual(subtituloEn(s, t: 5.5), nil)                           // en blanco no se dibuja
    }

    prueba("el .srt va en el tiempo del video final: sin lo cortado y con lo acelerado") {
        try igual(tiempoSRT(3723.5), "01:02:03,500")
        let subs = [Subtitulo(inicio: 1, fin: 2, texto: "uno"), Subtitulo(inicio: 11, fin: 12, texto: "dos"),
                    Subtitulo(inicio: 21, fin: 23, texto: "tres")]
        let contenido = [Pedazo(inicio: 0, fin: 10), Pedazo(inicio: 10, fin: 20, cortado: true), Pedazo(inicio: 20, fin: 30, velocidad: 2)]
        let srt = textoSRT(subs, mapa: MapaTiempo(contenido: contenido, duracion: 30))
        try igual(srt, "1\n00:00:01,000 --> 00:00:02,000\nuno\n\n2\n00:00:10,500 --> 00:00:11,500\ntres\n\n")
    }

    prueba("mover, estirar, cambiar el texto y quitar un subtítulo") {
        let ev = Eventos(anchoPixeles: 100, altoPixeles: 100, escala: 1, duracion: 30, pantallaInicio: 0, muestras: [], clics: [])
        var p = Proyecto.inicial(eventos: ev)
        try igual(p.subtitulos, nil)
        p.bloquesSubtitulos = [Subtitulo(inicio: 1, fin: 3, texto: "a"), Subtitulo(inicio: 5, fin: 6, texto: "b")]
        p.moverSubtitulo(0, aInicio: 4, duracion: 30)                // no pisa al siguiente
        try cerca(p.bloquesSubtitulos[0].inicio, 3, 1e-9)
        p.fijarBordeSubtitulo(1, inicio: false, a: 40, duracion: 30, fps: 30)
        try cerca(p.bloquesSubtitulos[1].fin, 30, 1e-9)
        p.fijarBordeSubtitulo(1, inicio: true, a: 2, duracion: 30, fps: 30)
        try cerca(p.bloquesSubtitulos[1].inicio, 5, 1e-9)            // no antes del fin del anterior
        p.cambiarTextoSubtitulo(0, "corregido")
        try igual(p.bloquesSubtitulos[0].texto, "corregido")
        p.quitarSubtitulo(0)
        p.quitarSubtitulo(0)
        try igual(p.subtitulos, nil)
        try igual(ordenTecla(.quitar, seleccion: .subtitulo(2), rango: nil), .quitarSubtitulo(2))
        try igual(ordenTecla(.moverElegido(-1), seleccion: .subtitulo(2), rango: nil), .moverSubtitulo(2, -1))
    }

    prueba("de entrada se dibujan en el video y no se escribe el .srt; un proyecto sin subtítulos no guarda nada nuevo") {
        let ev = Eventos(anchoPixeles: 100, altoPixeles: 100, escala: 1, duracion: 30, pantallaInicio: 0, muestras: [], clics: [])
        var p = Proyecto.inicial(eventos: ev)
        try igual(p.dibujaSubtitulos, true)
        try igual(p.escribeSubtitulos, false)
        // Sin subtítulos no se guarda su lista ni sus opciones de exportar (el estilo sí lleva cómo se verían).
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(p)) as? [String: Any] ?? [:]
        try esperar(json["subtitulos"] == nil && json["subtitulosEnVideo"] == nil && json["subtitulosEnArchivo"] == nil,
                    "se guardó una clave de subtítulos sin subtítulos")
        p.bloquesSubtitulos = [Subtitulo(inicio: 1, fin: 2, texto: "hola")]
        p.subtitulosEnArchivo = true
        let vuelta = try JSONDecoder().decode(Proyecto.self, from: JSONEncoder().encode(p))
        try igual(vuelta.bloquesSubtitulos, p.bloquesSubtitulos)
        try igual(vuelta.escribeSubtitulos, true)
    }

    prueba("la barra Subtítulos está con voz grabada o con subtítulos") {
        let ev = Eventos(anchoPixeles: 100, altoPixeles: 100, escala: 1, duracion: 30, pantallaInicio: 0, muestras: [], clics: [])
        var p = Proyecto.inicial(eventos: ev)
        try esperar(barrasDelEditor(eventos: ev, proyecto: p, carriles: [.voz]).contains(.subtitulos))
        try esperar(!barrasDelEditor(eventos: ev, proyecto: p, carriles: [.apps]).contains(.subtitulos))
        p.bloquesSubtitulos = [Subtitulo(inicio: 1, fin: 2, texto: "hola")]
        try esperar(barrasDelEditor(eventos: ev, proyecto: p, carriles: []).contains(.subtitulos))
    }

    prueba("el motor dibuja el subtítulo solo mientras dura, y nada si no van en el video") {
        let ev = Eventos(anchoPixeles: 1600, altoPixeles: 1000, escala: 1, duracion: 20, pantallaInicio: 0, muestras: [], clics: [])
        let pantalla = CIImage(color: CIColor(red: 0.2, green: 0.6, blue: 0.2)).cropped(to: CGRect(x: 0, y: 0, width: 1600, height: 1000))
        func cuadro(_ t: Double, enVideo: Bool = true) throws -> [UInt8] {
            var p = Proyecto.inicial(eventos: ev)
            p.zooms = []
            p.estilo.cursor.oculto = true
            p.salida = Salida(ancho: 384, alto: 216, fps: 30, codec: .h264)
            p.bloquesSubtitulos = [Subtitulo(inicio: 2, fin: 4, texto: "Un subtítulo de prueba")]
            p.subtitulosEnVideo = enVideo
            let m = try Motor(proyecto: p, eventos: ev, carpeta: URL(fileURLWithPath: NSTemporaryDirectory()))
            let img = m.cuadro(en: t, pantalla: pantalla, camara: nil)
            var px = [UInt8](repeating: 0, count: 384 * 216 * 4)
            Motor.contexto().render(img, toBitmap: &px, rowBytes: 384 * 4, bounds: img.extent, format: .RGBA8,
                                    colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
            return px
        }
        let antes = try cuadro(1), durante = try cuadro(3), despues = try cuadro(5), apagado = try cuadro(3, enVideo: false)
        try igual(antes, despues)
        try esperar(durante != antes, "no se dibujó el subtítulo")
        try igual(apagado, antes)
        // Lo dibujado cae en el tercio de abajo y al centro.
        var distintos = 0, arriba = 0
        for y in 0..<216 { for x in 0..<384 where durante[(y * 384 + x) * 4] != antes[(y * 384 + x) * 4] {
            distintos += 1; if y < 216 * 2 / 3 { arriba += 1 }
        } }
        try esperar(distintos > 200 && arriba == 0, "distintos \(distintos), arriba \(arriba)")
        try esperar(ArteSubtitulo.imagen(["hola"], letra: 40) != nil)
    }

    prueba("el estilo de los subtítulos: tamaño, fondo y posición cambian lo que dibuja el motor") {
        let ev = Eventos(anchoPixeles: 1600, altoPixeles: 1000, escala: 1, duracion: 20, pantallaInicio: 0, muestras: [], clics: [])
        let pantalla = CIImage(color: CIColor(red: 0.2, green: 0.6, blue: 0.2)).cropped(to: CGRect(x: 0, y: 0, width: 1600, height: 1000))
        func distintos(_ cambio: (inout EstiloSubtitulos) -> Void) throws -> (total: Int, arriba: Int, medio: Int, abajo: Int) {
            func cuadro(_ t: Double) throws -> [UInt8] {
                var p = Proyecto.inicial(eventos: ev)
                p.zooms = []
                p.estilo.cursor.oculto = true
                p.estilo.margen = 0
                p.estilo.proporcion = .grabacion
                p.salida = Salida(ancho: 384, alto: 240, fps: 30, codec: .h264)
                p.bloquesSubtitulos = [Subtitulo(inicio: 2, fin: 4, texto: "Un subtítulo de prueba")]
                cambio(&p.estilo.subtitulos)
                let m = try Motor(proyecto: p, eventos: ev, carpeta: URL(fileURLWithPath: NSTemporaryDirectory()))
                let img = m.cuadro(en: t, pantalla: pantalla, camara: nil)
                let w = Int(img.extent.width), h = Int(img.extent.height)
                var px = [UInt8](repeating: 0, count: w * h * 4)
                Motor.contexto().render(img, toBitmap: &px, rowBytes: w * 4, bounds: img.extent, format: .RGBA8,
                                        colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
                return px
            }
            let a = try cuadro(1), b = try cuadro(3)
            let w = 384, h = a.count / 4 / w
            var r = (total: 0, arriba: 0, medio: 0, abajo: 0)
            for y in 0..<h { for x in 0..<w where a[(y * w + x) * 4] != b[(y * w + x) * 4] {
                r.total += 1
                if y < h / 3 { r.arriba += 1 } else if y < 2 * h / 3 { r.medio += 1 } else { r.abajo += 1 }
            } }
            return r
        }
        let base = try distintos { _ in }
        try esperar(base.abajo > 0 && base.arriba == 0 && base.medio == 0, "\(base)")
        let arriba = try distintos { $0.posicion = .arriba }
        try esperar(arriba.arriba > 0 && arriba.abajo == 0, "\(arriba)")
        let medio = try distintos { $0.posicion = .medio }
        try esperar(medio.medio > 0 && medio.arriba == 0 && medio.abajo == 0, "\(medio)")
        let grande = try distintos { $0.tamano = 1.6 }
        try esperar(grande.total > base.total, "grande \(grande.total), de entrada \(base.total)")
        let contorno = try distintos { $0.fondo = .contorno }
        try esperar(contorno.total < base.total, "sin caja cambia menos: \(contorno.total) contra \(base.total)")
        let claro = try distintos { $0.fondo = .claro; $0.color = EstiloSubtitulos.colores[3].color }
        try esperar(claro.total > 0)
    }

    prueba("el estilo de los subtítulos se guarda con el estilo; uno viejo abre con el de entrada") {
        var e = Estilo.porDefecto
        try igual(e.subtitulos, EstiloSubtitulos())
        e.subtitulos = EstiloSubtitulos(tamano: 1.4, color: EstiloSubtitulos.colores[1].color, fondo: .contorno, posicion: .arriba)
        let vuelta = try JSONDecoder().decode(Estilo.self, from: JSONEncoder().encode(e))
        try igual(vuelta.subtitulos, e.subtitulos)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Estilo.porDefecto)) as! [String: Any]
        json.removeValue(forKey: "subtitulos")
        let viejo = try JSONDecoder().decode(Estilo.self, from: JSONSerialization.data(withJSONObject: json))
        try igual(viejo.subtitulos, EstiloSubtitulos())
        let raro = try JSONDecoder().decode(EstiloSubtitulos.self, from: Data(#"{"fondo":"neon","tamano":9}"#.utf8))
        try igual(raro.fondo, .oscuro)
        var acotado = Estilo.porDefecto
        acotado.subtitulos.tamano = 9
        try cerca(acotado.acotado.subtitulos.tamano, 1.8, 1e-9)
        try igual(AjusteEstilo.subtitulosTamano.valor(en: e), 140)
    }

    prueba("un subtítulo largo se parte para caber a lo ancho, también en 9:16") {
        // Con un ancho por letra de 10: 42 letras miden 420.
        let medir: (String) -> Double = { Double($0.count) * 10 }
        let texto = "Comprende ya cómo funciona un mapa un mapa conceptual desde el punto de vista de"
        try igual(lineasParaAncho(texto, anchoMaximo: 1000, medir: medir), lineasSubtitulo(texto))
        let angostas = lineasParaAncho(texto, anchoMaximo: 300, medir: medir)
        try esperar(angostas.count >= 3 && angostas.allSatisfy { medir($0) <= 300 }, angostas.description)
        try igual(angostas.joined(separator: " "), texto)
        try igual(lineasParaAncho("palabraenormesinespacios", anchoMaximo: 50, medir: medir), ["palabraenormesinespacios"])
        // En el motor: en 9:16, con letra grande, nada del subtítulo toca los bordes del cuadro.
        let ev = Eventos(anchoPixeles: 1600, altoPixeles: 1000, escala: 1, duracion: 20, pantallaInicio: 0, muestras: [], clics: [])
        let pantalla = CIImage(color: CIColor(red: 0.2, green: 0.6, blue: 0.2)).cropped(to: CGRect(x: 0, y: 0, width: 1600, height: 1000))
        func cuadro(_ t: Double) throws -> [UInt8] {
            var p = Proyecto.inicial(eventos: ev)
            p.zooms = []
            p.estilo.cursor.oculto = true
            p.estilo.proporcion = .nueveDieciseis
            p.estilo.subtitulos.tamano = 1.8
            p.salida = Salida(ancho: 384, alto: 216, fps: 30, codec: .h264)
            p.bloquesSubtitulos = [Subtitulo(inicio: 2, fin: 4, texto: texto)]
            let m = try Motor(proyecto: p, eventos: ev, carpeta: URL(fileURLWithPath: NSTemporaryDirectory()))
            let img = m.cuadro(en: t, pantalla: pantalla, camara: nil)
            var px = [UInt8](repeating: 0, count: 216 * 384 * 4)
            Motor.contexto().render(img, toBitmap: &px, rowBytes: 216 * 4, bounds: img.extent, format: .RGBA8,
                                    colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
            return px
        }
        let a = try cuadro(1), b = try cuadro(3)
        var orillas = 0, dentro = 0
        for y in 0..<384 { for x in 0..<216 where a[(y * 216 + x) * 4] != b[(y * 216 + x) * 4] {
            if x < 3 || x > 212 { orillas += 1 } else { dentro += 1 }
        } }
        try esperar(dentro > 0 && orillas == 0, "dentro \(dentro), en las orillas \(orillas)")
    }

    prueba("el .srt no pasa del final del video exportado") {
        let subs = [Subtitulo(inicio: 1, fin: 3, texto: "Uno"), Subtitulo(inicio: 8, fin: 11, texto: "Dos"),
                    Subtitulo(inicio: 12, fin: 14, texto: "Tres")]
        let mapa = MapaTiempo(contenido: [Pedazo(inicio: 0, fin: 20)], duracion: 20)
        let srt = textoSRT(subs, mapa: mapa, hasta: 10)
        try igual(srt, "1\n00:00:01,000 --> 00:00:03,000\nUno\n\n2\n00:00:08,000 --> 00:00:10,000\nDos\n\n")
    }

    prueba("la puntuación que llega al comienzo de la palabra siguiente va con la anterior") {
        let palabras = [PalabraVoz(texto: "Le", inicio: 18.0, fin: 18.3), PalabraVoz(texto: "escribo", inicio: 18.3, fin: 18.8),
                        PalabraVoz(texto: ". Hola", inicio: 22.9, fin: 23.3), PalabraVoz(texto: "Enano", inicio: 23.3, fin: 23.8),
                        PalabraVoz(texto: ".", inicio: 23.8, fin: 23.9), PalabraVoz(texto: "¿Cómo", inicio: 24.0, fin: 24.3),
                        PalabraVoz(texto: "estás?", inicio: 24.3, fin: 24.8)]
        let subs = armarSubtitulos(palabras)
        try igual(subs.map(\.texto), ["Le escribo.", "Hola Enano. ¿Cómo estás?"])
        try igual(subs.allSatisfy { !$0.texto.hasPrefix(".") }, true)
    }
}
