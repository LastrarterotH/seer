import Foundation

private func nombrePrueba() -> String {
    "local.grabadora-pantalla.prueba-\(getpid())-\(UUID().uuidString)"
}

private func carpetaTemporal() -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("parar-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}

private func escribirVacio(_ carpeta: URL, _ nombre: String, contenido: String = "") {
    try? Data(contenido.utf8).write(to: carpeta.appendingPathComponent(nombre))
}

private final class Contador: @unchecked Sendable {
    private let candado = NSLock()
    private var n = 0
    var valor: Int { candado.lock(); defer { candado.unlock() }; return n }
    @discardableResult func sumar() -> Int { candado.lock(); defer { candado.unlock() }; n += 1; return n }
}

/// Una grabación de mentira: candado tomado, `pantalla.mov` y `eventos.diario` vacíos. `terminar` es lo que hace
/// la acción de parar: guarda (o no) y suelta el candado.
private final class GrabacionFalsa: @unchecked Sendable {
    let carpeta = carpetaTemporal()
    let nombre = nombrePrueba()
    let cola = DispatchQueue(label: "prueba.parar.canal")
    let paradas = Contador()
    let acciones = Contador()
    private var bloqueo: BloqueoGrabacion?
    private var canal: CanalParar?
    private let guardar: Bool

    init(guardar: Bool) throws {
        self.guardar = guardar
        bloqueo = try Grabaciones.bloquear(carpeta)
        escribirVacio(carpeta, "pantalla.mov")
        escribirVacio(carpeta, "eventos.diario")
        canal = CanalParar(nombre: nombre, cola: cola) { [unowned self] in
            if self.paradas.sumar() == 1 {
                // La acción se programa después de responder, en la misma cola.
                self.cola.asyncAfter(deadline: .now() + 0.2) { self.terminar() }
                return RespuestaParar(estado: .parando, carpeta: self.carpeta.path)
            }
            return RespuestaParar(estado: .yaParando, carpeta: self.carpeta.path)
        }
    }

    private func terminar() {
        acciones.sumar()
        if guardar {
            escribirVacio(carpeta, "eventos.json", contenido: "{}")
            escribirVacio(carpeta, "proyecto.json", contenido: "{}")
            try? FileManager.default.removeItem(at: carpeta.appendingPathComponent("eventos.diario"))
        }
        bloqueo?.soltar()
    }

    var abierto: Bool { canal != nil }

    func limpiar() {
        canal?.cerrar()
        canal = nil
        bloqueo?.soltar()
        try? FileManager.default.removeItem(at: carpeta)
    }
}

func pruebasParar() {
    prueba("parar: qué hace según la fase") {
        let casos: [(FaseSesion, AccionParar, RespuestaParar.Estado)] = [
            (.inactiva, .nada, .nadaQueParar),
            (.eligiendo, .nada, .nadaQueParar),
            (.cuentaRegresiva, .cancelarCuenta, .cuentaCancelada),
            (.empezando, .pararAlEmpezar, .parando),
            (.grabando, .parar, .parando),
            (.parando, .nada, .yaParando),
        ]
        for (fase, accion, estado) in casos {
            let r = accionParar(fase: fase)
            try igual(r.accion, accion)
            try igual(r.estado, estado)
        }
    }

    prueba("parar: salida y códigos") {
        let c = "/tmp/x"
        let parando = PedidoParar.respuesta(RespuestaParar(estado: .parando, carpeta: c))
        let ya = PedidoParar.respuesta(RespuestaParar(estado: .yaParando, carpeta: c))
        let nada = "No hay ninguna grabación en curso."
        let recuperar = "La grabación paró, pero no terminó de guardarse. Se puede recuperar con: /ruta/Seer --recuperar '/tmp/x'"
        let noEmpezo = "La grabación no llegó a empezar: no se grabó nada."
        let sigue = "La grabación sigue guardándose en /tmp/x; revisa en un momento."
        let filas: [(PedidoParar, Bool, EstadoParada?, Int32, String)] = [
            (parando, true, .guardada, 0, "Listo: /tmp/x"),
            (ya, true, .guardada, 0, "Listo: /tmp/x"),
            (.nadie, false, nil, 3, nada),
            (.respuesta(RespuestaParar(estado: .nadaQueParar, carpeta: nil)), false, nil, 3, nada),
            (.respuesta(RespuestaParar(estado: .cuentaCancelada, carpeta: nil)), false, nil, 4,
             "Cancelé la cuenta regresiva: no se grabó nada."),
            (parando, true, .sinTerminar, 1, recuperar),
            (ya, true, .sinTerminar, 1, recuperar),
            (parando, true, .sinGrabacion, 1, noEmpezo),
            (parando, false, nil, 1, sigue),
            (ya, false, .guardada, 1, sigue),
            (.sinRespuesta, false, nil, 1, "Seer no respondió al pedido de parar."),
        ]
        for (pedido, solto, estado, codigo, mensaje) in filas {
            let s = salidaDeParar(pedido, solto: solto, estado: estado, ejecutable: "/ruta/Seer")
            try igual(s.codigo, codigo)
            try igual(s.mensaje, mensaje)
            try igual(s.aError, codigo != 0)
        }
        // Una carpeta con espacio y comilla simple queda lista para pegar en la terminal.
        let rara = PedidoParar.respuesta(RespuestaParar(estado: .parando, carpeta: "/tmp/Mi grabación/it's"))
        let s = salidaDeParar(rara, solto: true, estado: .sinTerminar, ejecutable: "/Applications/Seer.app/Contents/MacOS/Seer")
        try igual(s.mensaje, "La grabación paró, pero no terminó de guardarse. Se puede recuperar con: "
                  + "/Applications/Seer.app/Contents/MacOS/Seer --recuperar '/tmp/Mi grabación/it'\\''s'")
    }

    prueba("parar: estado de la carpeta") {
        let c = carpetaTemporal(); defer { try? FileManager.default.removeItem(at: c) }
        try igual(estadoTrasParar(c), .sinGrabacion)
        try igual(estadoTrasParar(c.appendingPathComponent("no-existe")), .sinGrabacion)
        escribirVacio(c, "eventos.json", contenido: "{}")
        escribirVacio(c, "proyecto.json", contenido: "{}")
        try igual(estadoTrasParar(c), .guardada)
        escribirVacio(c, "eventos.diario")
        try igual(estadoTrasParar(c), .sinTerminar)
    }

    prueba("parar: esperar que suelte") {
        let c = carpetaTemporal(); defer { try? FileManager.default.removeItem(at: c) }
        let bloqueo = try Grabaciones.bloquear(c)
        DispatchQueue(label: "prueba.parar.soltar").asyncAfter(deadline: .now() + 0.3) { bloqueo.soltar() }
        let inicio = Date()
        try esperar(esperarQueSuelte(c, cada: 0.05, tope: 2))
        try esperar(Date().timeIntervalSince(inicio) < 2, "tardó demasiado")

        let otra = carpetaTemporal(); defer { try? FileManager.default.removeItem(at: otra) }
        let tomado = try Grabaciones.bloquear(otra)
        try esperar(!esperarQueSuelte(otra, cada: 0.05, tope: 0.3))
        tomado.soltar()
    }

    prueba("canal: ida y vuelta") {
        let nombre = nombrePrueba()
        let cola = DispatchQueue(label: "prueba.canal.ida")
        let veces = Contador()
        let canal = CanalParar(nombre: nombre, cola: cola) {
            veces.sumar()
            return RespuestaParar(estado: .parando, carpeta: "/tmp/ida")
        }
        defer { canal?.cerrar() }
        try esperar(canal != nil)
        let esperada = RespuestaParar(estado: .parando, carpeta: "/tmp/ida")
        try igual(CanalParar.pedir(nombre: nombre, espera: 2), .respuesta(esperada))
        try igual(veces.valor, 1)
        try igual(CanalParar.pedir(nombre: nombre, espera: 2), .respuesta(esperada))
        try igual(veces.valor, 2)
    }

    prueba("canal: un nombre ocupado no se abre") {
        let nombre = nombrePrueba()
        let cola = DispatchQueue(label: "prueba.canal.ocupado")
        let primero = CanalParar(nombre: nombre, cola: cola) { RespuestaParar(estado: .yaParando, carpeta: "/tmp/uno") }
        defer { primero?.cerrar() }
        try esperar(primero != nil)
        let segundo = CanalParar(nombre: nombre, cola: cola) { RespuestaParar(estado: .parando, carpeta: "/tmp/dos") }
        try esperar(segundo == nil, "el segundo canal no debía abrirse")
        try igual(CanalParar.pedir(nombre: nombre, espera: 2),
                  .respuesta(RespuestaParar(estado: .yaParando, carpeta: "/tmp/uno")))
    }

    prueba("canal: al cerrar queda libre") {
        let nombre = nombrePrueba()
        let cola = DispatchQueue(label: "prueba.canal.cerrar")
        let canal = CanalParar(nombre: nombre, cola: cola) { RespuestaParar(estado: .parando, carpeta: "/tmp/a") }
        try esperar(canal != nil)
        canal?.cerrar()
        canal?.cerrar()
        try igual(CanalParar.pedir(nombre: nombre, espera: 2), .nadie)
        let otro = CanalParar(nombre: nombre, cola: cola) { RespuestaParar(estado: .yaParando, carpeta: "/tmp/b") }
        defer { otro?.cerrar() }
        try esperar(otro != nil, "el nombre debía quedar libre")
        try igual(CanalParar.pedir(nombre: nombre, espera: 2),
                  .respuesta(RespuestaParar(estado: .yaParando, carpeta: "/tmp/b")))
    }

    prueba("parar: de punta a punta") {
        let g = try GrabacionFalsa(guardar: true); defer { g.limpiar() }
        try esperar(g.abierto)
        let s = pararGrabacion(nombre: g.nombre, tope: 5, ejecutable: "/ruta/Seer")
        try igual(s.codigo, 0)
        try igual(s.mensaje, "Listo: \(g.carpeta.path)")
        try igual(estadoTrasParar(g.carpeta), .guardada)
        try igual(g.acciones.valor, 1)
    }

    prueba("parar: dos pedidos seguidos") {
        let g = try GrabacionFalsa(guardar: true); defer { g.limpiar() }
        var primero: SalidaParar?
        var segundo: SalidaParar?
        let listo = DispatchSemaphore(value: 0)
        let nombre = g.nombre
        // El segundo pedido sale desde otra cola mientras la acción sigue programada.
        DispatchQueue(label: "prueba.parar.primero").async { primero = pararGrabacion(nombre: nombre, tope: 5, ejecutable: "/ruta/Seer"); listo.signal() }
        Thread.sleep(forTimeInterval: 0.05)
        DispatchQueue(label: "prueba.parar.segundo").async { segundo = pararGrabacion(nombre: nombre, tope: 5, ejecutable: "/ruta/Seer"); listo.signal() }
        try esperar(listo.wait(timeout: .now() + 10) == .success, "el primer comando no terminó")
        try esperar(listo.wait(timeout: .now() + 10) == .success, "el segundo comando no terminó")
        try igual(primero?.codigo, 0)
        try igual(segundo?.codigo, 0)
        try igual(g.paradas.valor, 2)
        try igual(g.acciones.valor, 1)
    }

    prueba("parar: queda el diario") {
        let g = try GrabacionFalsa(guardar: false); defer { g.limpiar() }
        let s = pararGrabacion(nombre: g.nombre, tope: 5, ejecutable: "/ruta/Seer")
        try igual(s.codigo, 1)
        try esperar(s.mensaje.contains("--recuperar"), s.mensaje)
        try esperar(s.aError)
    }

    prueba("parar: sin nadie") {
        let s = pararGrabacion(nombre: nombrePrueba(), tope: 1, ejecutable: "/ruta/Seer")
        try igual(s.codigo, 3)
        try igual(s.mensaje, "No hay ninguna grabación en curso.")
    }
}
