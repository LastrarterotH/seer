// Mezclador y render: pistas (instrumento + inserciones + volumen + paneo + envíos), buses,
// retornos de efectos y máster (inserciones → ganancia fija → limitador → fundidos).
// El render va por bloques de 128 cuadros desde el cuadro 0 y entrega cada bloque a una salida a
// medida que avanza: nada se calcula mirando el búfer completo, así el comienzo no depende de la duración.

import Foundation

/// Un envío post-fader de una pista, bus o retorno hacia un retorno.
final class Envio {
    let destino: Retorno
    /// Nivel del envío en dB (automatizable).
    let nivel: Parametro
    fileprivate var ultima: Float = 0
    fileprivate var hayUltima = false
    init(destino: Retorno, db: Double) {
        self.destino = destino
        self.nivel = Parametro(db)
    }
}

/// Lo común a pistas, buses y retornos: volumen, paneo, inserciones, envíos y salida.
class Canal {
    let nombre: String
    /// Volumen en dB (automatizable).
    let volumen: Parametro
    /// Paneo -1 (izquierda) ... 1 (derecha), potencia constante, 1 al centro (automatizable).
    let pan: Parametro
    /// Efectos en serie, antes del volumen.
    var inserciones: [Efecto] = []
    private(set) var envios: [Envio] = []
    /// Bus de salida (nil = máster).
    let salida: Bus?
    fileprivate var l: UnsafeMutablePointer<Float>
    fileprivate var r: UnsafeMutablePointer<Float>
    fileprivate var ultimaG = (Float(0), Float(0))
    fileprivate var hayUltima = false

    init(nombre: String, volumen: Double, pan: Double, salida: Bus?) {
        self.nombre = nombre
        self.volumen = Parametro(volumen)
        self.pan = Parametro(pan)
        self.salida = salida
        l = UnsafeMutablePointer<Float>.allocate(capacity: Pieza.bloque)
        r = UnsafeMutablePointer<Float>.allocate(capacity: Pieza.bloque)
        l.initialize(repeating: 0, count: Pieza.bloque)
        r.initialize(repeating: 0, count: Pieza.bloque)
    }

    deinit {
        l.deallocate()
        r.deallocate()
    }

    /// Envía (post-fader) a un retorno con un nivel en dB. Devuelve el envío (su nivel es automatizable).
    @discardableResult
    func enviar(a destino: Retorno, db: Double) -> Envio {
        let e = Envio(destino: destino, db: db)
        envios.append(e)
        return e
    }
}

/// Una pista: un instrumento con sus notas.
final class Pista: Canal {
    let instrumento: Instrumento
    /// Las notas se guardan en trozos fijos, sin juntarlas en un solo Array. Un Array que crece al doble dejaba holgura
    /// y bloques viejos que sumaban unos 5 MB: con eso el café a 2 h pasaba de 180 MB. Los trozos no se copian al
    /// crecer y el orden por tiempo se hace en el sitio (`ordenar`), sin una copia plana.
    fileprivate var trozos: [[EventoNota]] = []
    fileprivate var total = 0
    private static let TROZO_EVENTOS = 4096
    fileprivate var cursor = 0
    fileprivate let semillaPista: UInt64

    init(nombre: String, instrumento: Instrumento, volumen: Double, pan: Double, salida: Bus?, semilla: UInt64) {
        self.instrumento = instrumento
        self.semillaPista = Azar.combinar(semilla, Azar.hash("pista:" + nombre))
        super.init(nombre: nombre, volumen: volumen, pan: pan, salida: salida)
        instrumento.sembrar(semillaPista)
    }

    /// Agrega una nota: inicio y duración en segundos, tono MIDI (acepta fracciones), velocidad 0...1.
    /// `pan` desplaza la nota en estéreo (si el instrumento lo usa); `color` (0...1) cambia el timbre
    /// en algunos instrumentos (charles: abierto; bombo, caja, aro: matiz).
    func nota(_ inicio: Double, _ tono: Double, _ velocidad: Double, _ duracion: Double, pan: Double = 0,
              color: Double = 0.5) {
        let fs = FRECUENCIA_MUESTREO
        let ini = max(0, Int((inicio * fs).rounded()))
        let dur = max(1, Int((max(0.0, duracion) * fs).rounded()))
        let vel = min(1, max(0, velocidad))
        var s = Azar.combinar(semillaPista, UInt64(ini))
        s = Azar.combinar(s, UInt64(bitPattern: Int64((tono * 1000).rounded())))
        s = Azar.combinar(s, UInt64(bitPattern: Int64((vel * 1e6).rounded())))
        if trozos.isEmpty || trozos[trozos.count - 1].count == Pista.TROZO_EVENTOS {
            var nuevo: [EventoNota] = []
            nuevo.reserveCapacity(Pista.TROZO_EVENTOS)
            trozos.append(nuevo)
        }
        trozos[trozos.count - 1].append(EventoNota(inicio: ini, duracion: dur, tono: tono, velocidad: vel, pan: pan,
                                                   color: color, semilla: s, orden: total))
        total += 1
    }

    fileprivate func evento(_ i: Int) -> EventoNota { trozos[i / Pista.TROZO_EVENTOS][i % Pista.TROZO_EVENTOS] }

    private func poner(_ i: Int, _ e: EventoNota) { trozos[i / Pista.TROZO_EVENTOS][i % Pista.TROZO_EVENTOS] = e }

    private static func antes(_ a: EventoNota, _ b: EventoNota) -> Bool { (a.inicio, a.orden) < (b.inicio, b.orden) }

    /// Ordena por (inicio, orden) en el sitio con un heapsort. La clave es única (`orden` no se repite), así que
    /// el resultado es el mismo que daría cualquier otro orden.
    fileprivate func ordenar() {
        let n = total
        func hundir(_ raiz: Int, _ fin: Int) {
            var r = raiz
            let e = evento(r)
            while true {
                var h = 2 * r + 1
                if h >= fin { break }
                if h + 1 < fin && Pista.antes(evento(h), evento(h + 1)) { h += 1 }
                if !Pista.antes(e, evento(h)) { break }
                poner(r, evento(h))
                r = h
            }
            poner(r, e)
        }
        if n < 2 { return }
        for i in stride(from: n / 2 - 1, through: 0, by: -1) { hundir(i, n) }
        for fin in stride(from: n - 1, to: 0, by: -1) {
            let e = evento(0)
            poner(0, evento(fin))
            poner(fin, e)
            hundir(0, fin)
        }
    }

    /// Cantidad de notas registradas.
    var cantidadDeNotas: Int { total }

    /// (inicio en s, velocidad) de cada nota, para estadísticas.
    var resumenNotas: [(Double, Double)] {
        trozos.joined().map { (Double($0.inicio) / FRECUENCIA_MUESTREO, $0.velocidad) }
    }
}

/// Un bus de grupo (por ejemplo, la batería).
final class Bus: Canal {}

/// Un retorno de efecto (reverb, delay): recibe envíos y devuelve la señal procesada.
final class Retorno: Canal {
    let efecto: Efecto
    fileprivate let indice: Int

    init(nombre: String, efecto: Efecto, volumen: Double, indice: Int) {
        self.efecto = efecto
        self.indice = indice
        super.init(nombre: nombre, volumen: volumen, pan: 0, salida: nil)
    }
}

/// El máster: filtro de CC → inserciones → ganancia fija del estilo → limitador → fundidos.
final class Master {
    /// Efectos del máster en orden (ecualización, compresor, saturación, filtros...).
    var inserciones: [Efecto] = []
    /// Ganancia maestra fija del estilo, en dB (nunca se normaliza por archivo).
    var ganancia: Double = 0
    /// Limitador final con anticipación (techo en dBTP).
    var limitador = Limitador(techo: -1.3)
    /// Filtro de CC al comienzo del máster.
    var filtroCC = true
    /// Fundido de entrada en segundos (curva seno²).
    var fundidoEntrada: Double = 0.3
    /// Fundido de seguridad al final (s); si hay plan, manda el del plan.
    var fundidoSalida: Double = 1.5
    /// Exponente de la curva del fundido final (1 = seno², 1,5 = algo más firme al final).
    var curvaSalida: Double = 1.5
    fileprivate let cc = FiltroCC(hz: 5)
}

/// Resultado del render.
struct Informe {
    var segundosRender: Double
    var cuadros: Int
    var picoDB: Double
    var rmsDB: Double
    var ccL: Double
    var ccR: Double
    var reduccionLimitador: Double
    var latencia: Int
}

final class Pieza {
    static let bloque = 128

    let semilla: UInt64
    let segundos: Double
    /// Cuadros exactos del archivo (segundos × 48000, redondeado).
    let cuadros: Int
    /// Plan de forma (para el archivo --plan y el fundido final).
    var plan: Plan?
    /// Nombre para la cabecera del plan.
    var nombre: String = "pieza"
    /// Las muestras de este render: cada instrumento se decodifica una vez y se suelta con la pieza.
    let banco = BancoMuestras()
    let master = Master()
    private(set) var pistas: [Pista] = []
    private(set) var buses: [Bus] = []
    private(set) var retornos: [Retorno] = []

    init(semilla: UInt64, segundos: Double) {
        self.semilla = semilla
        self.segundos = segundos
        self.cuadros = Int((segundos * FRECUENCIA_MUESTREO).rounded())
    }

    /// Generador derivado de la semilla de la pieza: `pieza.azar("piano", compas)`.
    func azar(_ clave: String, _ indices: Int...) -> Azar {
        Azar(semilla: semilla).derivar(clave, indices: indices)
    }

    /// Crea una pista. `volumen` en dB, `pan` en -1...1, `salida` = bus (nil = máster).
    @discardableResult
    func pista(_ nombre: String, _ instrumento: Instrumento, volumen: Double = 0, pan: Double = 0,
               salida: Bus? = nil) -> Pista {
        let p = Pista(nombre: nombre, instrumento: instrumento, volumen: volumen, pan: pan, salida: salida,
                      semilla: semilla)
        pistas.append(p)
        return p
    }

    /// Crea un bus de grupo.
    @discardableResult
    func bus(_ nombre: String, volumen: Double = 0, pan: Double = 0, salida: Bus? = nil) -> Bus {
        let b = Bus(nombre: nombre, volumen: volumen, pan: pan, salida: salida)
        buses.append(b)
        return b
    }

    /// Crea un retorno de efecto (sale al máster). Los retornos pueden enviarse entre sí (sin ciclos).
    @discardableResult
    func retorno(_ nombre: String, _ efecto: Efecto, volumen: Double = 0) -> Retorno {
        let r = Retorno(nombre: nombre, efecto: efecto, volumen: volumen, indice: retornos.count)
        retornos.append(r)
        return r
    }

    // MARK: render

    private func profundidad(_ b: Bus) -> Int {
        var d = 0
        var x: Bus? = b.salida
        while let y = x {
            d += 1
            x = y.salida
            if d > 64 { break }
        }
        return d
    }

    private func prepararCanal(_ c: Canal) {
        c.volumen.preparar()
        c.pan.preparar()
        for e in c.envios { e.nivel.preparar() }
        for fx in c.inserciones {
            fx.preparar()
            for p in fx.parametros { p.preparar() }
        }
    }

    /// Suma el canal en su destino y en sus envíos, con volumen y paneo interpolados en el bloque.
    @inline(__always)
    private func mezclar(_ c: Canal, _ n: Int, _ t0: Double, _ dl: UnsafeMutablePointer<Float>,
                         _ dr: UnsafeMutablePointer<Float>) {
        let t1 = t0 + Double(n) / FRECUENCIA_MUESTREO
        let v1 = dbALineal(c.volumen.valor(en: t1))
        let p1 = panPotencia(c.pan.valor(en: t1))
        let gl1 = Float(v1) * p1.0, gr1 = Float(v1) * p1.1
        var gl0 = gl1, gr0 = gr1
        if c.hayUltima {
            gl0 = c.ultimaG.0
            gr0 = c.ultimaG.1
        } else {
            let v0 = dbALineal(c.volumen.valor(en: t0))
            let p0 = panPotencia(c.pan.valor(en: t0))
            gl0 = Float(v0) * p0.0
            gr0 = Float(v0) * p0.1
        }
        c.ultimaG = (gl1, gr1)
        c.hayUltima = true
        let dgl = (gl1 - gl0) / Float(n), dgr = (gr1 - gr0) / Float(n)
        let sl = c.l, sr = c.r
        var a = gl0, b = gr0
        for i in 0..<n {
            a += dgl
            b += dgr
            let xl = sl[i] * a, xr = sr[i] * b
            sl[i] = xl
            sr[i] = xr
            dl[i] += xl
            dr[i] += xr
        }
        for e in c.envios {
            let g1 = Float(dbALineal(e.nivel.valor(en: t1)))
            let g0 = e.hayUltima ? e.ultima : Float(dbALineal(e.nivel.valor(en: t0)))
            e.ultima = g1
            e.hayUltima = true
            let dg = (g1 - g0) / Float(n)
            var g = g0
            let ol = e.destino.l, or = e.destino.r
            for i in 0..<n {
                g += dg
                ol[i] += sl[i] * g
                or[i] += sr[i] * g
            }
        }
    }

    /// Renderiza y entrega el audio a `salida` (izquierdo, derecho, cuántos cuadros), en bloques de
    /// hasta 128 cuadros ya compensados por la latencia del máster: en total, exactamente `cuadros`.
    /// Un error de `salida` corta el render y sale tal cual. Devuelve el informe.
    func renderizar(salida: (UnsafePointer<Float>, UnsafePointer<Float>, Int) throws -> Void) throws -> Informe {
        let inicioReloj = DispatchTime.now().uptimeNanoseconds
        let B = Pieza.bloque
        let fs = FRECUENCIA_MUESTREO

        // preparación
        // orden de los retornos: el que alimenta a otro va antes (sin ciclos)
        var ordenRetornos: [Retorno] = []
        var estado = [Int](repeating: 0, count: retornos.count)
        func visitar(_ i: Int) throws {
            if estado[i] == 2 { return }
            if estado[i] == 1 {
                throw ErrorMusica.estiloMalArmado("los envíos entre retornos forman un ciclo ('\(retornos[i].nombre)')")
            }
            estado[i] = 1
            for j in 0..<retornos.count where retornos[j].envios.contains(where: { $0.destino === retornos[i] }) {
                try visitar(j)
            }
            estado[i] = 2
            ordenRetornos.append(retornos[i])
        }
        for i in 0..<retornos.count { try visitar(i) }
        for p in pistas {
            p.ordenar()
            p.cursor = 0
            p.instrumento.preparar()
            for q in p.instrumento.parametros { q.preparar() }
            prepararCanal(p)
        }
        for b in buses { prepararCanal(b) }
        for r in retornos {
            r.efecto.preparar()
            for q in r.efecto.parametros { q.preparar() }
            prepararCanal(r)
        }
        let ordenBuses = buses.enumerated().sorted { a, b in
            let da = profundidad(a.element), db = profundidad(b.element)
            return da != db ? da > db : a.offset < b.offset
        }.map { $0.element }
        master.cc.preparar()
        for fx in master.inserciones {
            fx.preparar()
            for q in fx.parametros { q.preparar() }
        }
        master.limitador.preparar()
        var latencia = master.limitador.latencia
        for fx in master.inserciones { latencia += fx.latencia }
        let ganancia = Float(dbALineal(master.ganancia))

        let ml = UnsafeMutablePointer<Float>.allocate(capacity: B)
        let mr = UnsafeMutablePointer<Float>.allocate(capacity: B)
        defer {
            ml.deallocate()
            mr.deallocate()
        }

        let fundidoSalida = plan?.fundido ?? master.fundidoSalida
        let nEntrada = max(1, Int(master.fundidoEntrada * fs))
        let nSalida = max(1, min(cuadros, Int(fundidoSalida * fs)))
        let curva = master.curvaSalida

        var escritos = 0
        var pico: Float = 0
        var sumaL = 0.0, sumaR = 0.0, sumaCuad = 0.0
        let total = cuadros + latencia
        var pos = 0
        let salL = UnsafeMutablePointer<Float>.allocate(capacity: B)
        let salR = UnsafeMutablePointer<Float>.allocate(capacity: B)
        defer {
            salL.deallocate()
            salR.deallocate()
        }

        while pos < total {
            let n = min(B, total - pos)
            let t0 = Double(pos) / fs
            ml.update(repeating: 0, count: n)
            mr.update(repeating: 0, count: n)
            for b in buses {
                b.l.update(repeating: 0, count: n)
                b.r.update(repeating: 0, count: n)
            }
            for r in retornos {
                r.l.update(repeating: 0, count: n)
                r.r.update(repeating: 0, count: n)
            }
            // pistas
            for p in pistas {
                p.l.update(repeating: 0, count: n)
                p.r.update(repeating: 0, count: n)
                let fin = pos + n
                while p.cursor < p.total && p.evento(p.cursor).inicio < fin {
                    let e = p.evento(p.cursor)
                    p.instrumento.recibir(e, desfase: e.inicio - pos)
                    p.cursor += 1
                }
                p.instrumento.renderizar(p.l, p.r, n, pos)
                for fx in p.inserciones { fx.procesar(p.l, p.r, n, t0) }
                if let s = p.salida { mezclar(p, n, t0, s.l, s.r) } else { mezclar(p, n, t0, ml, mr) }
            }
            // buses (los más profundos primero)
            for b in ordenBuses {
                for fx in b.inserciones { fx.procesar(b.l, b.r, n, t0) }
                if let s = b.salida { mezclar(b, n, t0, s.l, s.r) } else { mezclar(b, n, t0, ml, mr) }
            }
            // retornos (los que alimentan a otros, primero)
            for r in ordenRetornos {
                r.efecto.procesar(r.l, r.r, n, t0)
                for fx in r.inserciones { fx.procesar(r.l, r.r, n, t0) }
                mezclar(r, n, t0, ml, mr)
            }
            // máster
            if master.filtroCC { master.cc.procesar(ml, mr, n, t0) }
            for fx in master.inserciones { fx.procesar(ml, mr, n, t0) }
            for i in 0..<n {
                ml[i] *= ganancia
                mr[i] *= ganancia
            }
            master.limitador.procesar(ml, mr, n, t0)
            // salida con compensación de latencia y fundidos
            var k = 0
            for i in 0..<n {
                let o = pos + i - latencia
                if o < 0 || o >= cuadros { continue }
                var g: Float = 1
                if o < nEntrada {
                    let u = Double(o) / Double(nEntrada)
                    let s = sin(0.5 * Double.pi * u)
                    g *= Float(s * s)
                }
                let quedan = cuadros - 1 - o
                if quedan < nSalida {
                    let u = Double(quedan) / Double(nSalida)
                    let s = sin(0.5 * Double.pi * u)
                    g *= Float(pow(s * s, curva))
                }
                let a = ml[i] * g, b = mr[i] * g
                salL[k] = a
                salR[k] = b
                k += 1
                pico = max(pico, max(abs(a), abs(b)))
                sumaL += Double(a)
                sumaR += Double(b)
                sumaCuad += Double(a * a + b * b)
            }
            if k > 0 {
                try salida(salL, salR, k)
                escritos += k
            }
            pos += n
        }
        let fin = DispatchTime.now().uptimeNanoseconds
        let c = Double(max(1, cuadros))
        return Informe(segundosRender: Double(fin - inicioReloj) / 1e9, cuadros: escritos,
                       picoDB: linealADb(Double(pico)), rmsDB: 10 * log10(max(1e-24, sumaCuad / (2 * c))),
                       ccL: sumaL / c, ccR: sumaR / c, reduccionLimitador: master.limitador.reduccionMaxima,
                       latencia: latencia)
    }
}
