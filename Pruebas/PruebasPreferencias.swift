import Foundation
import CoreGraphics

func pruebasPreferencias() {
    prueba("preferencias sobreviven ida y vuelta por UserDefaults") {
        try conDominioPrueba { _, d in
            var p = Preferencias()
            p.fuente = .zona
            p.zona = CGRect(x: 10, y: 20, width: 300, height: 200)
            p.audio = .apps(["com.google.Chrome"])
            p.microfono = .id("abc")
            p.camara = .ninguno
            p.fps = 30
            p.atajo = Atajo.opciones[1]
            p.guardar(en: d)
            try igual(Preferencias.cargar(de: d), p)
        }
    }

    prueba("preferencias dañadas o ausentes dan los valores por defecto") {
        try conDominioPrueba { _, d in
            try igual(Preferencias.cargar(de: d), Preferencias())
            d.set(Data("no es json".utf8), forKey: "preferencias")
            try igual(Preferencias.cargar(de: d), Preferencias())
        }
    }

    prueba("Preferencias sin atajoPausa toma ⌥⌘P y lo guarda ida y vuelta") {
        let sin = try JSONDecoder().decode(Preferencias.self, from: Data(#"{"fps":30,"atajo":{"texto":"⌥⌘R","tecla":15,"modificadores":2304}}"#.utf8))
        try igual(sin.atajoPausa, Atajo.porDefectoPausa)
        let roto = try JSONDecoder().decode(Preferencias.self, from: Data(#"{"atajoPausa":"basura","fps":30}"#.utf8))
        try igual(roto.atajoPausa, Atajo.porDefectoPausa)
        try igual(roto.fps, 30)
        try conDominioPrueba { _, d in
            var p = Preferencias()
            p.atajoPausa = Atajo(tecla: 35, modificadores: 4352, texto: "⌃⌘P")
            p.guardar(en: d)
            try igual(Preferencias.cargar(de: d).atajoPausa, Atajo(tecla: 35, modificadores: 4352, texto: "⌃⌘P"))
        }
    }

    prueba("Preferencias sin atajoMarcador toma ⌥⌘M y lo guarda ida y vuelta") {
        let sin = try JSONDecoder().decode(Preferencias.self, from: Data(#"{"fps":30}"#.utf8))
        try igual(sin.atajoMarcador, Atajo.porDefectoMarcador)
        let roto = try JSONDecoder().decode(Preferencias.self, from: Data(#"{"atajoMarcador":"basura","fps":30}"#.utf8))
        try igual(roto.atajoMarcador, Atajo.porDefectoMarcador)
        try igual(roto.fps, 30)
        try conDominioPrueba { _, d in
            var p = Preferencias()
            p.atajoMarcador = Atajo(tecla: 46, modificadores: 4352, texto: "⌃⌘M")
            p.guardar(en: d)
            try igual(Preferencias.cargar(de: d).atajoMarcador, Atajo(tecla: 46, modificadores: 4352, texto: "⌃⌘M"))
        }
    }

    prueba("Preferencias sin ocultarIconosEscritorio la toma como true y la guarda ida y vuelta") {
        try esperar(Preferencias().ocultarIconosEscritorio)
        let sin = try JSONDecoder().decode(Preferencias.self, from: Data(#"{"fps":30}"#.utf8))
        try esperar(sin.ocultarIconosEscritorio)
        let roto = try JSONDecoder().decode(Preferencias.self, from: Data(#"{"ocultarIconosEscritorio":"basura","fps":30}"#.utf8))
        try esperar(roto.ocultarIconosEscritorio)
        try conDominioPrueba { _, d in
            var p = Preferencias()
            p.ocultarIconosEscritorio = false
            p.guardar(en: d)
            try esperar(!Preferencias.cargar(de: d).ocultarIconosEscritorio)
        }
    }

    prueba("atajos") {
        try igual(Atajo.porDefecto.texto, "⌘⇧2")
        try igual(Atajo.opciones.count, 3)
        try igual(Atajo.opciones.map { $0.modificadores }, [768, 2304, 4352])
    }

    let jsonDeHoy = #"{"microfono":{"id":{"_0":"abc"}},"camara":{"predeterminado":{}},"fps":30,"fuente":"zona","camaraEspejo":false,"zona":[[100,200],[640,360]],"audio":{"apps":{"_0":["com.google.Chrome"]}},"atajo":{"texto":"⌥⌘R","tecla":15,"modificadores":2304}}"#

    prueba("el JSON que guardaba la versión anterior se lee entero") {
        let p = try JSONDecoder().decode(Preferencias.self, from: Data(jsonDeHoy.utf8))
        try igual(p.fuente, .zona)
        try igual(p.zona, CGRect(x: 100, y: 200, width: 640, height: 360))
        try igual(p.audio, .apps(["com.google.Chrome"]))
        try igual(p.microfono, .id("abc"))
        try igual(p.camara, .predeterminado)
        try igual(p.camaraEspejo, false)
        try igual(p.fps, 30)
        try igual(p.atajo, Atajo(tecla: 15, modificadores: 2304, texto: "⌥⌘R"))
        try igual(p.cuentaRegresiva, 3)
        try igual(p.carpeta, nil)
        try igual(p.primerUsoVisto, false)
    }

    prueba("un campo que falta o no se entiende no pierde los demás") {
        let roto = jsonDeHoy
            .replacingOccurrences(of: #""fps":30,"#, with: "")
            .replacingOccurrences(of: #""camaraEspejo":false"#, with: #""camaraEspejo":"sí""#)
        let p = try JSONDecoder().decode(Preferencias.self, from: Data(roto.utf8))
        try igual(p.fps, 60)
        try igual(p.camaraEspejo, true)
        try igual(p.fuente, .zona)
        try igual(p.zona, CGRect(x: 100, y: 200, width: 640, height: 360))
        try igual(p.audio, .apps(["com.google.Chrome"]))
        try igual(p.microfono, .id("abc"))
        try igual(p.camara, .predeterminado)
        try igual(p.atajo, Atajo(tecla: 15, modificadores: 2304, texto: "⌥⌘R"))
    }

    prueba("cargar de UserDefaults conserva lo legible de un JSON viejo") {
        try conDominioPrueba { _, d in
            d.set(Data(jsonDeHoy.replacingOccurrences(of: #""fps":30,"#, with: "").utf8), forKey: "preferencias")
            let p = Preferencias.cargar(de: d)
            try igual(p.fps, 60)
            try igual(p.microfono, .id("abc"))
        }
    }

    prueba("valores por defecto de una instalación nueva") {
        let p = Preferencias()
        try igual(p.microfono, .ninguno)
        try igual(p.camara, .ninguno)
        try igual(p.cuentaRegresiva, 3)
        try igual(p.carpeta, nil)
        try igual(p.primerUsoVisto, false)
    }

    prueba("los campos nuevos sobreviven ida y vuelta") {
        try conDominioPrueba { _, d in
            var p = Preferencias()
            p.cuentaRegresiva = 5
            p.carpeta = "/tmp/seer"
            p.primerUsoVisto = true
            p.guardar(en: d)
            try igual(Preferencias.cargar(de: d), p)
        }
    }

    prueba("Preferencias sin carpetaExportados la lee como nil y la guarda ida y vuelta") {
        let p = try JSONDecoder().decode(Preferencias.self, from: Data(jsonDeHoy.utf8))
        try igual(p.carpetaExportados, nil)
        try conDominioPrueba { _, d in
            var q = Preferencias()
            q.carpetaExportados = "/tmp/videos"
            q.guardar(en: d)
            try igual(Preferencias.cargar(de: d).carpetaExportados, "/tmp/videos")
        }
    }

    prueba("preferencias: la carpeta de la última exportación") {
        func leer(_ json: String) throws -> Preferencias { try JSONDecoder().decode(Preferencias.self, from: Data(json.utf8)) }
        try igual(try leer("{}").carpetaUltimaExportacion, nil)
        try igual(try leer(jsonDeHoy).carpetaUltimaExportacion, nil)
        try igual(try leer(#"{"carpetaUltimaExportacion": "/u/Clases"}"#).carpetaUltimaExportacion, "/u/Clases")
        // Un valor que no se entiende no arrastra a los demás.
        let p = try leer(#"{"carpetaUltimaExportacion": 5, "fps": 30}"#)
        try igual(p.carpetaUltimaExportacion, nil)
        try igual(p.fps, 30)
        try conDominioPrueba { _, d in
            var q = Preferencias()
            q.carpetaUltimaExportacion = "/u/Clases"
            q.guardar(en: d)
            try igual(Preferencias.cargar(de: d), q)
        }
    }

    prueba("preferencias: estilo de la música") {
        func leer(_ json: String) throws -> Preferencias { try JSONDecoder().decode(Preferencias.self, from: Data(json.utf8)) }
        try igual(try leer("{}").estiloMusica, nil)
        try igual(try leer(#"{"estiloMusica": "ambient"}"#).estiloMusica, "ambient")
        let p = try leer(#"{"estiloMusica": 5, "fps": 30, "cuentaRegresiva": 5}"#)
        try igual(p.estiloMusica, nil)
        try igual(p.fps, 30)
        try igual(p.cuentaRegresiva, 5)
        try conDominioPrueba { _, d in
            var q = Preferencias()
            q.estiloMusica = "lofi"
            q.guardar(en: d)
            try igual(Preferencias.cargar(de: d), q)
        }
    }

    prueba("preferencias: los campos nuevos tienen valor por defecto") {
        func leer(_ json: String) throws -> Preferencias { try JSONDecoder().decode(Preferencias.self, from: Data(json.utf8)) }
        // Un JSON de antes de la 1.2 no los tiene: preguntar viene encendido y no hay última carpeta.
        for viejo in ["{}", jsonDeHoy] {
            let p = try leer(viejo)
            try igual(p.preguntarAlGuardar, true)
            try igual(p.carpetaUltimoProyecto, nil)
        }
        try igual(Preferencias().preguntarAlGuardar, true)
        let p = try leer(#"{"preguntarAlGuardar": false, "carpetaUltimoProyecto": "/u/Clases"}"#)
        try igual(p.preguntarAlGuardar, false)
        try igual(p.carpetaUltimoProyecto, "/u/Clases")
        // Un valor que no se entiende no arrastra a los demás.
        let roto = try leer(#"{"preguntarAlGuardar": "no", "carpetaUltimoProyecto": 5, "fps": 30}"#)
        try igual(roto.preguntarAlGuardar, true)
        try igual(roto.carpetaUltimoProyecto, nil)
        try igual(roto.fps, 30)
        try conDominioPrueba { _, d in
            var q = Preferencias()
            q.preguntarAlGuardar = false
            q.carpetaUltimoProyecto = "/u/Clases"
            q.guardar(en: d)
            try igual(Preferencias.cargar(de: d), q)
        }
    }

    prueba("preferencias: cambiar en Ajustes una carpeta olvida la última elegida en su panel") {
        var p = Preferencias()
        p.carpetaUltimoProyecto = "/u/Clases"
        p.carpetaUltimaExportacion = "/u/Videos"
        p.cambiarCarpetaGrabaciones(a: "/u/Seer nueva")
        try igual(p.carpeta, "/u/Seer nueva")
        try igual(p.carpetaUltimoProyecto, nil)
        try igual(p.carpetaUltimaExportacion, "/u/Videos")      // la de exportar no se toca
        p.cambiarCarpetaExportados(a: "/u/Exportados")
        try igual(p.carpetaExportados, "/u/Exportados")
        try igual(p.carpetaUltimaExportacion, nil)
        // Con la última olvidada, el próximo panel propone la de Ajustes aunque la última siga existiendo.
        let siempre: (URL) -> Bool = { _ in true }
        try igual(Exportados.carpetaPropuesta(ultima: p.carpetaUltimoProyecto, porDefecto: URL(fileURLWithPath: "/u/Seer nueva"),
                                              existe: siempre).path, "/u/Seer nueva")
        try igual(Exportados.carpetaPropuesta(ultima: p.carpetaUltimaExportacion, porDefecto: URL(fileURLWithPath: "/u/Exportados"),
                                              existe: siempre).path, "/u/Exportados")
    }

    prueba("preferencias: guardar o exportar en la carpeta por defecto no la anota como última") {
        let c = try carpetaNueva("ultima-carpeta")
        defer { try? FileManager.default.removeItem(at: c) }
        let raiz = c.appendingPathComponent("Seer", isDirectory: true)
        let otra = c.appendingPathComponent("Clases", isDirectory: true)
        let videos = raiz.appendingPathComponent(Exportados.nombreCarpeta, isDirectory: true)
        for u in [raiz, otra, videos] { try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true) }
        // Un enlace a la carpeta de Seer es la misma carpeta.
        let enlace = c.appendingPathComponent("enlace")
        try FileManager.default.createSymbolicLink(at: enlace, withDestinationURL: raiz)
        var p = Preferencias()
        p.anotarCarpetaProyecto(otra, raiz: raiz)
        try igual(p.carpetaUltimoProyecto, otra.path)
        // La raíz, escrita de cualquier forma: nil, para que un cambio de carpeta en Ajustes se siga.
        for misma in [raiz, URL(fileURLWithPath: raiz.path + "/"), raiz.appendingPathComponent("x/.."), enlace] {
            p.carpetaUltimoProyecto = otra.path
            p.anotarCarpetaProyecto(misma, raiz: raiz)
            try igual(p.carpetaUltimoProyecto, nil)
        }
        // Lo mismo al exportar con la carpeta por defecto ("Videos exportados" o la de Ajustes).
        p.anotarCarpetaExportacion(otra, porDefecto: videos)
        try igual(p.carpetaUltimaExportacion, otra.path)
        p.anotarCarpetaExportacion(videos, porDefecto: videos)
        try igual(p.carpetaUltimaExportacion, nil)
        // Una carpeta que no existe (un disco desconectado) se compara por su ruta.
        p.anotarCarpetaProyecto(URL(fileURLWithPath: "/Volumes/No existe/Clases"), raiz: raiz)
        try igual(p.carpetaUltimoProyecto, "/Volumes/No existe/Clases")
    }

    prueba("Atajo.desde arma códigos y texto") {
        try igual(Atajo.desde(tecla: 15, caracter: "r", comando: true, opcion: true, control: false, mayusculas: false),
                  Atajo(tecla: 15, modificadores: 2304, texto: "⌥⌘R"))
        try igual(Atajo.desde(tecla: 19, caracter: "2", comando: true, opcion: false, control: true, mayusculas: true),
                  Atajo(tecla: 19, modificadores: 4864, texto: "⌃⇧⌘2"))
        try igual(Atajo.desde(tecla: 15, caracter: "r", comando: false, opcion: false, control: false, mayusculas: true), nil)  // ⇧R: una sola
        try igual(Atajo.desde(tecla: 15, caracter: "", comando: true, opcion: false, control: false, mayusculas: false), nil)
    }

    prueba("Atajo.evaluar: exige al menos dos teclas modificadoras") {
        func ev(_ t: UInt32, _ c: String, cmd: Bool = false, opt: Bool = false, ctl: Bool = false, may: Bool = false) -> ResultadoAtajo {
            Atajo.evaluar(tecla: t, caracter: c, comando: cmd, opcion: opt, control: ctl, mayusculas: may)
        }
        // Una sola: ⌘W, ⌥2, ⌃R.
        try igual(ev(13, "w", cmd: true), .unaSola)
        try igual(ev(19, "2", opt: true), .unaSola)
        try igual(ev(15, "r", ctl: true), .unaSola)
        // Valen: ⌘⇧2, ⌃⌥R, ⇧⌥2, con el mismo texto y los mismos códigos de siempre.
        try igual(ev(19, "2", cmd: true, may: true), .valido(Atajo(tecla: 19, modificadores: 768, texto: "⇧⌘2")))
        try igual(ev(15, "r", opt: true, ctl: true), .valido(Atajo(tecla: 15, modificadores: 6144, texto: "⌃⌥R")))
        try igual(ev(19, "2", opt: true, may: true), .valido(Atajo(tecla: 19, modificadores: 2560, texto: "⌥⇧2")))
        // Sin modificadoras útiles o sin tecla: no vale, y tampoco cuenta como "una sola".
        try igual(ev(19, "2", may: true), .unaSola)
        try igual(ev(19, "2"), .invalido)
        try igual(ev(15, "", cmd: true, may: true), .invalido)
        try igual(ev(15, "", cmd: true), .invalido)
        // `desde` solo entrega los válidos.
        try igual(Atajo.desde(tecla: 13, caracter: "w", comando: true, opcion: false, control: false, mayusculas: false), nil)
    }

    prueba("pruebas: un dominio de prueba no deja su plist, aunque la prueba falle") {
        let plist = { (n: String) in
            FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Preferences/\((n as NSString).lastPathComponent).plist").path
        }
        var anotado = ""
        try conDominioPrueba { nombre, d in
            d.set(1, forKey: "x")
            d.synchronize()
            anotado = nombre
        }
        try esperar((anotado as NSString).lastPathComponent.hasPrefix("grabadora-prueba-"), "no anotó el nombre")
        try esperar(anotado.contains("/.build/preferencias-de-prueba/"), "el dominio no vive en .build: \(anotado)")
        try esperar(!FileManager.default.fileExists(atPath: plist(anotado)), "quedó \(anotado).plist en Preferencias")
        try esperar(!FileManager.default.fileExists(atPath: anotado + ".plist"), "quedó \(anotado).plist")

        var anotadoFalla = ""
        var lanzo = false
        do {
            try conDominioPrueba { nombre, d in
                d.set(1, forKey: "x")
                d.synchronize()
                anotadoFalla = nombre
                throw Falla(description: "a propósito")
            }
        } catch { lanzo = true }
        try esperar(lanzo, "el error del cuerpo no salió")
        try esperar(anotadoFalla.contains("/.build/preferencias-de-prueba/"), "el dominio que falla no vive en .build: \(anotadoFalla)")
        try esperar(!FileManager.default.fileExists(atPath: plist(anotadoFalla)), "quedó \(anotadoFalla).plist en Preferencias")
        try esperar(!FileManager.default.fileExists(atPath: anotadoFalla + ".plist"), "quedó \(anotadoFalla).plist")
    }
}
