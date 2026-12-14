import Foundation
import CoreGraphics

func pruebasModelos() {
    prueba("estilo: un proyecto de 3B abre con el aspecto de hoy") {
        let json = #"{"camara":{"borde":4,"espejo":true,"forma":"circulo","tamano":0.22},"cursor":{"nombre":"mac","ocultarQuieto":false,"pulsoClic":true,"suavizado":0.3,"tamano":1.5},"fondo":{"degradado":{"_0":{"a":1,"b":0.4196,"g":0.1176,"r":0.1686},"_1":{"a":1,"b":0.5255,"g":0.4863,"r":0.0549},"angulo":135}},"margen":0.08,"radioEsquinas":12,"sombraOpacidad":0.45,"sombraRadio":28,"zoomAutomatico":true}"#
        let e = try JSONDecoder().decode(Estilo.self, from: Data(json.utf8))
        try igual(e.desenfoque, 0)
        try igual(e.camara.colorBorde, EstiloCamara.colorBordeDeHoy)
        try igual(e.camara.sombra, 0)
        try igual(e.camara.forma, .circulo)
        try igual(e.margen, 0.08)
        try igual(e.sombraRadio, 28)
        try igual(e.cursor.nombre, "clasico")
        try igual(e.cursor.variante, "")
        try igual(e.cursor.siemprePuntero, false)
        try igual(e.cursor.volverAlInicio, false)
        try igual(e.cursor.oculto, false)
        try igual(e.cursor.onda, false)
    }
    prueba("cursor: ida y vuelta con lo nuevo") {
        let c = EstiloCursor(nombre: "aula", tamano: 2, suavizado: 0.5, ocultarQuieto: true, pulsoClic: true,
                             variante: "tiza", siemprePuntero: true, volverAlInicio: true, oculto: true, onda: true)
        let de = try JSONDecoder().decode(EstiloCursor.self, from: JSONEncoder().encode(c))
        try igual(de, c)
    }
    prueba("cursor: mac es el clásico") {
        let c = try JSONDecoder().decode(EstiloCursor.self, from: Data(#"{"nombre":"mac"}"#.utf8))
        try igual(c.nombre, "clasico")
    }
    prueba("estilo: le faltan campos de hoy") {
        let json = #"{"fondo":{"color":{"_0":{"r":1,"g":0,"b":0,"a":1}}},"camara":{"forma":"redondeado"}}"#
        let e = try JSONDecoder().decode(Estilo.self, from: Data(json.utf8))
        try igual(e.fondo, .color(RGBA(r: 1, g: 0, b: 0, a: 1)))
        try igual(e.camara.forma, .redondeado)
        try igual(e.camara.tamano, 0.22)
        try igual(e.camara.borde, 4)
        try igual(e.camara.espejo, true)
        try igual(e.margen, 0.08)
        try igual(e.radioEsquinas, 12)
        try igual(e.cursor, Estilo.porDefecto.cursor)
        try igual(e.zoomAutomatico, true)
    }
    prueba("estilo: ida y vuelta con lo nuevo") {
        var e = Estilo.porDefecto
        e.desenfoque = 0.4
        e.camara.forma = .cuadrado
        e.camara.colorBorde = RGBA(r: 0.898, g: 0.157, b: 0.122, a: 1)
        e.camara.sombra = 0.35
        let de = try JSONDecoder().decode(Estilo.self, from: JSONEncoder().encode(e))
        try igual(de, e)
    }
    prueba("estilo: la sombra en un porcentaje") {
        var e = Estilo.porDefecto
        try cerca(e.sombraPorcentaje, 45, 1e-9)
        e.sombraPorcentaje = 100
        try cerca(e.sombraOpacidad, 1, 1e-9); try cerca(e.sombraRadio, 48, 1e-9)
        e.sombraPorcentaje = 0
        try cerca(e.sombraOpacidad, 0, 1e-9); try cerca(e.sombraRadio, 12, 1e-9)
        e.sombraPorcentaje = 35
        try cerca(e.sombraOpacidad, 0.35, 1e-9); try cerca(e.sombraRadio, 24.6, 1e-9)
    }
    prueba("estilo por defecto") {
        let e = Estilo.porDefecto
        try igual(e.fondo, .degradado(RGBA(r: 0x2B/255.0, g: 0x1E/255.0, b: 0x6B/255.0, a: 1),
                                      RGBA(r: 0x0E/255.0, g: 0x7C/255.0, b: 0x86/255.0, a: 1), angulo: 135))
        try igual(e.margen, 0.08); try igual(e.radioEsquinas, 12)
        try igual(e.sombraRadio, 28); try igual(e.sombraOpacidad, 0.45)
        try igual(e.cursor, EstiloCursor(nombre: "clasico", tamano: 1.5, suavizado: 0.3, ocultarQuieto: false, pulsoClic: true))
        try igual(e.camara, EstiloCamara(forma: .circulo, tamano: 0.22, borde: 4, espejo: true))
        try igual(e.zoomAutomatico, true)
    }

    prueba("proyecto y eventos sobreviven ida y vuelta a JSON") {
        var estilo = Estilo.porDefecto
        estilo.fondo = .imagen(ruta: "/tmp/fondo.png")
        let proyecto = Proyecto(
            estilo: estilo,
            contenido: [Pedazo(inicio: 0, fin: 6)],
            zooms: [BloqueZoom(inicio: 1, fin: 3, nivel: 2, modo: .fijo(centro: CGPoint(x: 0.25, y: 0.75))),
                    BloqueZoom(inicio: 4, fin: 6, nivel: 1.5, modo: .sigueMouse)],
            camara: [BloqueCamara(inicio: 0, fin: 2, posicion: .grande),
                     BloqueCamara(inicio: 2, fin: 5, posicion: .esquina(.inferiorDerecha)),
                     BloqueCamara(inicio: 5, fin: 6, posicion: .oculta)],
            salida: Salida())
        let eventos = Eventos(
            anchoPixeles: 3420, altoPixeles: 2224, escala: 2, duracion: 6,
            pantallaInicio: 0.5, camaraInicio: 0.75,
            muestras: [MuestraMouse(t: 0, x: 10, y: 20, forma: .flecha),
                       MuestraMouse(t: 0.016, x: 12, y: 22, forma: .mano)],
            clics: [Clic(t: 1, x: 12, y: 22, boton: .izquierdo, baja: true),
                    Clic(t: 1.1, x: 12, y: 22, boton: .izquierdo, baja: false)])

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("grabadora-prueba-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let urlP = dir.appendingPathComponent("proyecto.json")
        let urlE = dir.appendingPathComponent("eventos.json")
        try proyecto.guardar(urlP)
        try eventos.guardar(urlE)
        try igual(try Proyecto.cargar(urlP, eventos: eventos), proyecto)
        try igual(try Eventos.cargar(urlE), eventos)
        let texto = try String(contentsOf: urlE, encoding: .utf8)
        try esperar(!texto.contains("tamanoPuntos"), "tamanoPuntos no debe guardarse")
    }

    prueba("coordenadas en la pantalla integrada (escala 2)") {
        let p = Coordenadas.aArea(global: CGPoint(x: 100, y: 800), marco: CGRect(x: 0, y: 0, width: 1710, height: 1112))
        try igual(p, CGPoint(x: 100, y: 312))
    }

    prueba("coordenadas en un monitor a la izquierda (origen negativo)") {
        let p = Coordenadas.aArea(global: CGPoint(x: -1820, y: 1000), marco: CGRect(x: -1920, y: 0, width: 1920, height: 1080))
        try igual(p, CGPoint(x: 100, y: 80))
    }

    prueba("tamaño en puntos según la escala") {
        let a = Eventos(anchoPixeles: 3420, altoPixeles: 2224, escala: 2, duracion: 0, pantallaInicio: 0,
                        camaraInicio: nil, muestras: [], clics: [])
        try igual(a.tamanoPuntos, CGSize(width: 1710, height: 1112))
        let b = Eventos(anchoPixeles: 1920, altoPixeles: 1080, escala: 1, duracion: 0, pantallaInicio: 0,
                        camaraInicio: nil, muestras: [], clics: [])
        try igual(b.tamanoPuntos, CGSize(width: 1920, height: 1080))
    }

    prueba("eventos versión 1 se cargan; versión nueva se rechaza") {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("grabadora-prueba-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        func json(_ v: Int) -> String {
            "{\"version\":\(v),\"anchoPixeles\":100,\"altoPixeles\":50,\"escala\":2,\"duracion\":3,\"pantallaInicio\":0.1,\"muestras\":[],\"clics\":[]}"
        }
        let u1 = dir.appendingPathComponent("e1.json"), u4 = dir.appendingPathComponent("e4.json")
        try json(1).write(to: u1, atomically: true, encoding: .utf8)
        try json(4).write(to: u4, atomically: true, encoding: .utf8)
        let e = try Eventos.cargar(u1)
        try igual(e.version, 1)
        try esperar(e.appsInicio == nil && e.microfonoInicio == nil && e.fuente == nil && e.desplazamientos == nil, "campos nuevos en nil")
        do { _ = try Eventos.cargar(u4); throw Falla(description: "debía rechazar versión 4") }
        catch let err as ErrorModelos { try igual(err, ErrorModelos.versionNueva(4))
            try igual(err.errorDescription, "Esta grabación es de una versión más nueva de Seer (versión 4). Actualiza la app para abrirla.") }
        try igual(Eventos(anchoPixeles: 1, altoPixeles: 1, escala: 1, duracion: 1, pantallaInicio: 0, muestras: [], clics: []).version, 3)
    }

    prueba("Eventos: un eventos.json de versión 2 se lee con empalmes nil; v3 ida y vuelta") {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("grabadora-prueba-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let u2 = dir.appendingPathComponent("e2.json")
        try "{\"version\":2,\"anchoPixeles\":100,\"altoPixeles\":50,\"escala\":2,\"duracion\":3,\"pantallaInicio\":0.1,\"muestras\":[],\"clics\":[]}"
            .write(to: u2, atomically: true, encoding: .utf8)
        let v2 = try Eventos.cargar(u2)
        try igual(v2.version, 2)
        try igual(v2.empalmes, nil)
        let v3 = Eventos(anchoPixeles: 100, altoPixeles: 50, escala: 2, duracion: 9, pantallaInicio: 0.1,
                         muestras: [], clics: [], empalmes: [2.5, 6])
        let u3 = dir.appendingPathComponent("e3.json")
        try v3.guardar(u3)
        let leido = try Eventos.cargar(u3)
        try igual(leido, v3)
        try igual(leido.version, 3)
        try igual(leido.empalmes, [2.5, 6])
    }

    prueba("Eventos sin marcadores se lee como nil; con marcadores ida y vuelta") {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("grabadora-prueba-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let u = dir.appendingPathComponent("sin.json")
        try "{\"version\":3,\"anchoPixeles\":100,\"altoPixeles\":50,\"escala\":2,\"duracion\":3,\"pantallaInicio\":0.1,\"muestras\":[],\"clics\":[]}"
            .write(to: u, atomically: true, encoding: .utf8)
        try igual(try Eventos.cargar(u).marcadores, nil)
        let con = Eventos(anchoPixeles: 100, altoPixeles: 50, escala: 2, duracion: 9, pantallaInicio: 0.1,
                          muestras: [], clics: [], marcadores: [Marcador(id: 1, t: 2.5), Marcador(id: 2, t: 6)])
        let u2 = dir.appendingPathComponent("con.json")
        try con.guardar(u2)
        let leido = try Eventos.cargar(u2)
        try igual(leido, con)
        try igual(leido.version, 3)
        try igual(leido.marcadores, [Marcador(id: 1, t: 2.5), Marcador(id: 2, t: 6)])
    }

    prueba("proyecto: audio opcional e ida y vuelta") {
        var p = Proyecto.inicial(eventos: Eventos(anchoPixeles: 1, altoPixeles: 1, escala: 1, duracion: 1, pantallaInicio: 0, muestras: [], clics: []))
        try igual(p.version, 2)
        let sin = try JSONDecoder().decode(Proyecto.self, from: JSONEncoder().encode(p))
        try igual(sin.audio.general, AjustesAudio())
        p.audio.general = AjustesAudio(volumenMicrofono: 0.5, silencioApps: true)
        let con = try JSONDecoder().decode(Proyecto.self, from: JSONEncoder().encode(p))
        try igual(con.audio.general, AjustesAudio(volumenMicrofono: 0.5, volumenApps: 1.0, silencioMicrofono: false, silencioApps: true))
    }

    prueba("receta: tras cada acción de la pestaña") {
        guard let lofi = estiloMusica("lofi"), let ambient = estiloMusica("ambient") else {
            throw Falla(description: "el catálogo no trae lofi y ambient")
        }
        // Encender sin receta: el estilo recordado, o "lofi" si no hay o no está en el catálogo.
        let recordada = recetaTrasAccion(nil, .alternar, estiloRecordado: "ambient", semillaNueva: 77)
        var esperada = MusicaProyecto(estilo: "ambient", version: ambient.version, semilla: 77)
        esperada.encendida = true
        try igual(recordada, esperada)
        for recordado in [nil, "jazz", ""] as [String?] {
            var lofiNueva = MusicaProyecto(estilo: "lofi", version: lofi.version, semilla: 5)
            lofiNueva.encendida = true
            try igual(recetaTrasAccion(nil, .alternar, estiloRecordado: recordado, semillaNueva: 5), lofiNueva)
        }
        // Encender una apagada conserva su semilla (y todo lo demás); apagar conserva todo menos `encendida`.
        var apagada = MusicaProyecto(estilo: "ambient", version: 1, semilla: 42)
        apagada.volumen = 0.5
        var encendida = apagada
        encendida.encendida = true
        try igual(recetaTrasAccion(apagada, .alternar, estiloRecordado: "lofi", semillaNueva: 9), encendida)
        try igual(recetaTrasAccion(encendida, .alternar, estiloRecordado: "lofi", semillaNueva: 9), apagada)
        // Elegir: el estilo con su versión, semilla nueva y encendida; reemplaza un estilo desconocido.
        var jazz = MusicaProyecto(estilo: "jazz", version: 3, semilla: 1)
        jazz.volumen = 1.5
        var elegida = MusicaProyecto(estilo: "ambient", version: ambient.version, semilla: 11)
        elegida.encendida = true
        elegida.volumen = 1.5
        try igual(recetaTrasAccion(jazz, .elegir("ambient"), estiloRecordado: nil, semillaNueva: 11), elegida)
        var elegidaSinReceta = MusicaProyecto(estilo: "lofi", version: lofi.version, semilla: 12)
        elegidaSinReceta.encendida = true
        try igual(recetaTrasAccion(nil, .elegir("lofi"), estiloRecordado: "ambient", semillaNueva: 12), elegidaSinReceta)
        // "Otra versión": semilla nueva y encendida.
        var otra = apagada
        otra.semilla = 13
        otra.encendida = true
        try igual(recetaTrasAccion(apagada, .otraVersion, estiloRecordado: "lofi", semillaNueva: 13), otra)
        var otraSinReceta = MusicaProyecto(estilo: "ambient", version: ambient.version, semilla: 14)
        otraSinReceta.encendida = true
        try igual(recetaTrasAccion(nil, .otraVersion, estiloRecordado: "ambient", semillaNueva: 14), otraSinReceta)
        // El volumen enciende y queda entre 0 y 2; la semilla no cambia.
        var conVolumen = encendida
        conVolumen.volumen = 1.4
        try igual(recetaTrasAccion(apagada, .volumen(1.4), estiloRecordado: nil, semillaNueva: 15), conVolumen)
        try igual(recetaTrasAccion(apagada, .volumen(5), estiloRecordado: nil, semillaNueva: 15)?.volumen, 2)
        try igual(recetaTrasAccion(apagada, .volumen(-1), estiloRecordado: nil, semillaNueva: 15)?.volumen, 0)
        try igual(recetaTrasAccion(apagada, .volumen(.nan), estiloRecordado: nil, semillaNueva: 15)?.volumen, 0.5)
        var volumenSinReceta = MusicaProyecto(estilo: "lofi", version: lofi.version, semilla: 16)
        volumenSinReceta.encendida = true
        volumenSinReceta.volumen = 0.6
        try igual(recetaTrasAccion(nil, .volumen(0.6), estiloRecordado: nil, semillaNueva: 16), volumenSinReceta)
    }

    prueba("receta: un arrastre de volumen es un solo paso") {
        var p = Proyecto.inicial(eventos: Eventos(anchoPixeles: 1, altoPixeles: 1, escala: 1, duracion: 30, pantallaInicio: 0,
                                                  muestras: [], clics: []))
        var antes = MusicaProyecto(estilo: "lofi", version: 1, semilla: 42)
        antes.encendida = true
        antes.volumen = 0.8
        p.audio.musica = antes
        let e = EstadoEdicion(proyecto: p, guardado: GuardadoDiferido(espera: 60, cola: DispatchQueue(label: "prueba.modelos")) { _ in true })
        func volumen(_ v: Double) -> (inout Proyecto) -> Void {
            { $0.audio.musica = recetaTrasAccion($0.audio.musica, .volumen(v), estiloRecordado: nil, semillaNueva: 99) }
        }
        e.empezarGesto()
        e.enGesto(volumen(1.2))
        e.enGesto(volumen(0.3))
        e.enGesto(volumen(1.7))
        e.terminarGesto()
        try igual(e.proyecto.audio.musica?.volumen, 1.7)
        try igual(e.proyecto.audio.musica?.semilla, 42)
        try esperar(e.deshacer(), "no había paso que deshacer")
        try igual(e.proyecto.audio.musica, antes)
        try esperar(!e.puedeDeshacer, "el arrastre dejó más de un paso")
    }
}
