// La entrada al motor desde fuera del módulo: planear, generar y el texto del plan.
// El motor no escribe archivos, no lee el entorno y no termina el proceso: todo falla con
// `ErrorMusica`. Cada llamada arma su propio grafo (pistas, parámetros, muestras) y lo suelta al volver.

import Foundation

/// Qué generar: estilo del catálogo, semilla y largo exacto en cuadros a 48 kHz estéreo.
public struct PedidoMusica: Equatable {
    public var estilo: String
    public var semilla: UInt64
    public var cuadros: Int

    public init(estilo: String, semilla: UInt64, cuadros: Int) {
        self.estilo = estilo
        self.semilla = semilla
        self.cuadros = cuadros
    }
}

/// Resultado de un render completo.
public struct InformeMusica: Equatable {
    /// Cuadros entregados (los del pedido).
    public let cuadros: Int
    /// Segundo en que empieza la cadencia final.
    public let inicioCadencia: Double
    /// Pico de muestra, en dBFS.
    public let picoDB: Double
    /// Lo más que bajó el limitador del máster, en dB.
    public let reduccionLimitadorDB: Double
    /// Lo que tardó el render, sin la carga de las muestras.
    public let segundosRender: Double
}

public enum ErrorMusica: Error, Equatable {
    /// El estilo no está en el catálogo.
    case estiloDesconocido(String)
    /// El estilo está en el catálogo pero su definición tiene un defecto (una sección sin compases,
    /// un ciclo entre retornos): no es culpa del pedido.
    case estiloMalArmado(String)
    /// Falta una carpeta de muestras o no se pudo leer.
    case muestras(String)
    /// El largo pedido no sirve (menos de 1 cuadro).
    case largoInvalido(String)
    /// `cancelado()` dio true antes de entregar un bloque.
    case cancelado
}

public enum GeneradorMusica {
    /// Cuadros de cada bloque que recibe `entregar` (el último, lo que sobre).
    static let cuadrosPorEntrega = 4096

    /// Solo para las herramientas de medición. Con `true`, cada instrumento de muestras se decodifica una
    /// sola vez por proceso y los renders siguientes reutilizan lo ya preparado (ver `BancoMuestras`).
    /// Por defecto es `false`: Seer y `musica-cli` no retienen memoria entre renders.
    public static var reutilizarMuestrasEntreRenders: Bool {
        get { BancoMuestras.compartirEntreRenders }
        set { BancoMuestras.compartirEntreRenders = newValue }
    }

    /// Solo planea, sin renderizar ni leer muestras. Segundos del comienzo de la cadencia.
    public static func inicioCadencia(_ p: PedidoMusica) throws -> Double {
        let e = try validar(p)
        return try e.planear(p.semilla, segundos(p)).inicioCadencia
    }

    /// Bloques de 4096 cuadros (izquierdo, derecho, cuántos). `cancelado` se mira antes de cada bloque.
    public static func generar(_ p: PedidoMusica, muestras: URL,
                               entregar: (UnsafePointer<Float>, UnsafePointer<Float>, Int) throws -> Void,
                               cancelado: () -> Bool) throws -> InformeMusica {
        let pieza = try armar(p, muestras: muestras)
        let capacidad = cuadrosPorEntrega
        let l = UnsafeMutablePointer<Float>.allocate(capacity: capacidad)
        let r = UnsafeMutablePointer<Float>.allocate(capacity: capacidad)
        defer {
            l.deallocate()
            r.deallocate()
        }
        var lleno = 0
        var entregados = 0
        func vaciar() throws {
            if lleno == 0 { return }
            if cancelado() { throw ErrorMusica.cancelado }
            try entregar(l, r, lleno)
            entregados += lleno
            lleno = 0
        }
        let inf = try pieza.renderizar { bl, br, n in
            var i = 0
            while i < n {
                let k = min(n - i, capacidad - lleno)
                (l + lleno).update(from: bl + i, count: k)
                (r + lleno).update(from: br + i, count: k)
                lleno += k
                i += k
                if lleno == capacidad { try vaciar() }
            }
        }
        try vaciar()
        return InformeMusica(cuadros: entregados, inicioCadencia: pieza.plan?.inicioCadencia ?? 0,
                             picoDB: inf.picoDB, reduccionLimitadorDB: inf.reduccionLimitador,
                             segundosRender: inf.segundosRender)
    }

    /// Lo que escribía `--plan` en la prueba de concepto: arma la pieza (con sus muestras) sin renderizar.
    public static func textoPlan(_ p: PedidoMusica, muestras: URL) throws -> String {
        EscritorPlan.texto(try armar(p, muestras: muestras))
    }

    // MARK: - interno

    /// Las dos partes de un estilo (decisión 3 del plan).
    private struct EstiloMotor {
        let catalogo: EstiloCatalogo
        let planear: (UInt64, Double) throws -> Plan
        let armar: (Pieza, URL) throws -> Void
    }

    private static func estiloMotor(_ c: EstiloCatalogo) -> EstiloMotor? {
        switch c.id {
        case "lofi":
            return EstiloMotor(catalogo: c, planear: { try LofiTranquilo.planear(semilla: $0, segundos: $1) },
                               armar: { try LofiTranquilo.armar($0, muestras: $1) })
        case "ambient":
            return EstiloMotor(catalogo: c, planear: { try AmbientLuminoso.planear(semilla: $0, segundos: $1) },
                               armar: { try AmbientLuminoso.armar($0, muestras: $1) })
        case "cafe":
            return EstiloMotor(catalogo: c, planear: { try JazzDeCafe.planear(semilla: $0, segundos: $1) },
                               armar: { try JazzDeCafe.armar($0, muestras: $1) })
        case "synthwave":
            return EstiloMotor(catalogo: c, planear: { try SynthwaveRetro.planear(semilla: $0, segundos: $1) },
                               armar: { try SynthwaveRetro.armar($0, muestras: $1) })
        case "steampunk":
            return EstiloMotor(catalogo: c, planear: { try SteampunkTechno.planear(semilla: $0, segundos: $1) },
                               armar: { try SteampunkTechno.armar($0, muestras: $1) })
        case "epico":
            return EstiloMotor(catalogo: c, planear: { try EpicoElectronico.planear(semilla: $0, segundos: $1) },
                               armar: { try EpicoElectronico.armar($0, muestras: $1) })
        default:
            return nil
        }
    }

    /// El estilo del pedido y su largo, antes de armar nada.
    private static func validar(_ p: PedidoMusica) throws -> EstiloMotor {
        guard let c = CatalogoMusica.estilos.first(where: { $0.id == p.estilo }), let e = estiloMotor(c) else {
            throw ErrorMusica.estiloDesconocido(p.estilo)
        }
        if p.cuadros < 1 { throw ErrorMusica.largoInvalido("se pidieron \(p.cuadros) cuadros (mínimo 1)") }
        return e
    }

    /// El motor trabaja en segundos: los cuadros exactos vuelven a salir de ellos al redondear.
    private static func segundos(_ p: PedidoMusica) -> Double { Double(p.cuadros) / FRECUENCIA_MUESTREO }

    /// Valida el pedido y las carpetas de muestras, y arma la pieza entera.
    private static func armar(_ p: PedidoMusica, muestras: URL) throws -> Pieza {
        let e = try validar(p)
        for nombre in e.catalogo.instrumentos {
            var esCarpeta: ObjCBool = false
            let ruta = muestras.appendingPathComponent(nombre).path
            if !FileManager.default.fileExists(atPath: ruta, isDirectory: &esCarpeta) || !esCarpeta.boolValue {
                throw ErrorMusica.muestras("falta la carpeta de muestras '\(nombre)'")
            }
        }
        let pieza = Pieza(semilla: p.semilla, segundos: segundos(p))
        try e.armar(pieza, muestras)
        return pieza
    }
}
