import Foundation

// Imán, lupa, regla y teclas del editor. Lógica pura: las vistas la consumen tal cual.

enum TipoAncla: Equatable { case cabezal, clic, corte, zoom, camara, tramoAudio, tapar }
struct Ancla: Equatable { var t: Double; var tipo: TipoAncla }

/// Cabezal primero; clics que bajan; límites entre pedazos (salvo `excluirLimite`, el índice del límite
/// entre el pedazo i e i + 1); inicio y fin de cada zoom; inicio de cada bloque de cámara salvo el primero;
/// inicio y fin de cada tramo de voz, de apps y de música. `excluir` quita los bordes del bloque que se arrastra: `.zoom(i)` sus dos
/// bordes, `.camara(i)` el inicio del bloque i, `.tramo(c, i)` sus dos bordes; un pedazo no quita nada (para eso está
/// `excluirLimite`).
func anclas(proyecto: Proyecto, clics: [Clic], cabezal: Double, excluirLimite: Int? = nil, excluir: Seleccion? = nil) -> [Ancla] {
    var a = [Ancla(t: cabezal, tipo: .cabezal)]
    a += clics.filter { $0.baja }.map { Ancla(t: $0.t, tipo: .clic) }
    for i in proyecto.contenido.indices.dropFirst() where i - 1 != excluirLimite {
        a.append(Ancla(t: proyecto.contenido[i].inicio, tipo: .corte))
    }
    for (i, z) in proyecto.zooms.enumerated() where excluir != .zoom(i) {
        a += [Ancla(t: z.inicio, tipo: .zoom), Ancla(t: z.fin, tipo: .zoom)]
    }
    for (i, c) in proyecto.camara.enumerated().dropFirst() where excluir != .camara(i) { a.append(Ancla(t: c.inicio, tipo: .camara)) }
    for (i, b) in proyecto.bloquesTapar.enumerated() where excluir != .tapar(i) {
        a += [Ancla(t: b.inicio, tipo: .tapar), Ancla(t: b.fin, tipo: .tapar)]
    }
    for carril in [Carril.voz, .apps, .musica] {
        for (i, tr) in proyecto.tramos(carril).enumerated() where excluir != .tramo(carril, i) {
            a += [Ancla(t: tr.inicio, tipo: .tramoAudio), Ancla(t: tr.fin, tipo: .tramoAudio)]
        }
    }
    return a
}

struct Pegado: Equatable { var t: Double; var ancla: Ancla? }

/// Activo: la más cercana con |a.t − t| < umbral (empate: la primera). Si no, `round(t·fps)/fps` sin ancla.
func pegar(_ t: Double, anclas: [Ancla], umbral: Double, fps: Int, activo: Bool = true) -> Pegado {
    if activo {
        var mejor: Ancla?
        for a in anclas where abs(a.t - t) < umbral {
            if let m = mejor, abs(m.t - t) <= abs(a.t - t) { continue }
            mejor = a
        }
        if let m = mejor { return Pegado(t: m.t, ancla: m) }
    }
    return Pegado(t: (t * Double(fps)).rounded() / Double(fps), ancla: nil)
}

/// La porción de la línea de tiempo que se ve. Con `mapa` el eje es el del video final (decisión 1 de Seer 1.2): lo cortado
/// no ocupa lugar y un pedazo a ×2 mide la mitad. `t0`, `pps` y `visible` son de ese eje; `x(_:)` recibe tiempo de la
/// grabación y `t(_:)` lo devuelve, así quien edita sigue hablando en segundos de la grabación. Sin mapa el eje es la
/// grabación misma (la identidad): las pruebas y las cuentas viejas no cambian.
struct VistaLinea: Equatable {
    var t0: Double, pps: Double, ancho: Double          // segundo del eje en el borde, puntos por segundo, ancho del área de barras
    var mapa: MapaTiempo? = nil
    static let margen = 14.0, factor = 1.6, puntosPorCuadroMaximo = 44.0, cuadroPorCuadroDesde = 5.0

    var visible: Double { max(ancho - 2 * VistaLinea.margen, 1) / max(pps, 1e-9) }

    /// De la grabación al eje y vuelta. En una unión (lo cortado) manda el tramo siguiente, como en `MapaTiempo`.
    func aFinal(_ t: Double) -> Double { mapa?.aFinal(t) ?? t }
    func aGrabacion(_ tf: Double) -> Double { mapa?.aGrabacion(tf) ?? tf }
    /// El largo del eje: el del video final con mapa; sin él, `duracion` (la de la grabación) tal cual.
    func largo(_ duracion: Double) -> Double { mapa?.duracionFinal ?? duracion }

    /// Puntos y eje sin pasar por el mapa: la regla marca el tiempo del video final y se ubica con estas.
    func xFinal(_ tf: Double) -> Double { VistaLinea.margen + (tf - t0) * pps }
    func tFinal(_ x: Double) -> Double { t0 + (x - VistaLinea.margen) / pps }

    /// `t` en segundos de la grabación; lo que cae en un corte va a la unión.
    func x(_ t: Double) -> Double { xFinal(aFinal(t)) }
    /// Segundos de la grabación bajo `x`; con mapa nunca cae dentro de un corte y queda dentro de la grabación.
    func t(_ x: Double) -> Double { aGrabacion(tFinal(x)) }

    /// false si el bloque (segundos de la grabación) queda entero dentro de un corte: no se dibuja ni se toca.
    func seVe(inicio: Double, fin: Double) -> Bool { mapa.map { bloqueVisible(inicio: inicio, fin: fin, mapa: $0) } ?? true }

    func ppsAjuste(duracion: Double) -> Double { max(ancho - 2 * VistaLinea.margen, 1) / max(largo(duracion), 1e-3) }

    /// pps entre "todo a la vista" y 44 puntos por cuadro; t0 entre 0 y largo − visible. Con mapa, el largo es el del video
    /// final aunque `duracion` sea la de la grabación.
    mutating func limitar(duracion: Double, fps: Int) {
        let tope = VistaLinea.puntosPorCuadroMaximo * Double(max(fps, 1))
        let ajuste = ppsAjuste(duracion: duracion)
        pps = pps.isFinite ? max(min(pps, tope), ajuste) : ajuste
        t0 = t0.isFinite ? min(max(t0, 0), max(largo(duracion) - visible, 0)) : 0
    }

    /// El punto `ancla` (segundos de la grabación) no se mueve de la pantalla.
    mutating func lupa(_ f: Double, ancla: Double, duracion: Double, fps: Int) {
        guard f.isFinite, f > 0, ancla.isFinite else { return }
        let a = aFinal(ancla)
        let xa = xFinal(a)
        pps *= f
        limitar(duracion: duracion, fps: fps)      // fija el pps definitivo; el t0 se recalcula con él
        t0 = a - (xa - VistaLinea.margen) / pps
        limitar(duracion: duracion, fps: fps)
    }

    /// Si `t` (segundos de la grabación) no se ve, lo deja al 30 % de la vista.
    mutating func mostrar(_ t: Double, duracion: Double, fps: Int) {
        guard t.isFinite else { return }
        let tf = aFinal(t)
        if tf < t0 || tf > t0 + visible { t0 = tf - visible * 0.3 }
        limitar(duracion: duracion, fps: fps)
    }

    /// Durante la reproducción: si el cabezal (segundos de la grabación) pasa de `ancho − 30`, lo deja al 15 % de la vista.
    mutating func seguir(_ t: Double, duracion: Double, fps: Int) {
        guard t.isFinite else { return }
        let tf = aFinal(t)
        if xFinal(tf) > ancho - 30 { t0 = tf - visible * 0.15 }
        limitar(duracion: duracion, fps: fps)
    }

    mutating func desplazar(puntos: Double, duracion: Double, fps: Int) {
        guard puntos.isFinite else { return }
        t0 += puntos / pps
        limitar(duracion: duracion, fps: fps)
    }
}

/// La vista tras un mapa nuevo (cortar, recuperar, una velocidad, deshacer, rehacer). El eje es el video final y se mueve
/// bajo `t0`: si `t0` se quedara fijo, lo que se ve saltaría segundos y el cabezal podría salir de la vista. Así que:
/// - `ajustada` (todo estaba a la vista): sigue todo a la vista, con el largo nuevo.
/// - si no, el cabezal (segundos de la grabación) se queda en `xCabezal`, la x que tenía antes del cambio, cuando esa x
///   estaba en la vista: `t0` se recalcula con el mapa nuevo. Fuera de la vista no hay nada que sostener y `t0` se queda.
/// Al final `limitar`, que puede correrlo si cerca del final ya no alcanza.
func vistaTrasMapa(_ v: VistaLinea, mapa: MapaTiempo, ajustada: Bool, cabezal: Double, xCabezal: Double?,
                   duracion: Double, fps: Int) -> VistaLinea {
    var n = v
    n.mapa = mapa
    if ajustada {
        n.pps = n.ppsAjuste(duracion: duracion)
    } else if let x = xCabezal, x.isFinite, x >= 0, x <= n.ancho {
        n.t0 = n.aFinal(cabezal) - (x - VistaLinea.margen) / n.pps
    }
    n.limitar(duracion: duracion, fps: fps)
    return n
}

struct MarcaRegla: Equatable { var t: Double; var mayor: Bool; var texto: String? }

/// Con 5 o más puntos por cuadro, una marca por cuadro; si no, marcas por segundos. Solo entre 0 y el largo del eje (el del
/// video final si la vista tiene mapa). `t` es del eje: se ubica con `VistaLinea.xFinal`, no con `x`.
func marcasRegla(_ v: VistaLinea, duracion: Double, fps: Int) -> [MarcaRegla] {
    let duracion = v.largo(duracion)
    guard v.pps > 0, v.pps.isFinite, duracion > 0, fps > 0 else { return [] }
    let tA = max(v.tFinal(0), 0), tB = min(v.tFinal(v.ancho), duracion)
    guard tB >= tA else { return [] }
    var marcas: [MarcaRegla] = []
    let pxC = v.pps / Double(fps)
    if pxC >= VistaLinea.cuadroPorCuadroDesde {
        let n = [1, 2, 5, 10, 15, 30].first { Double($0) * pxC >= 30 } ?? 30
        let ultimo = Int((tB * Double(fps)).rounded(.down) + 1e-6)
        var f = Int((tA * Double(fps)).rounded(.up) - 1e-6)
        while f <= ultimo {
            let cuadro = f % fps
            if cuadro == 0 {
                marcas.append(MarcaRegla(t: Double(f) / Double(fps), mayor: true, texto: reglaEntero(f / fps)))
            } else {
                let rotulada = cuadro % n == 0 && pxC * Double(n) >= 24
                marcas.append(MarcaRegla(t: Double(f) / Double(fps), mayor: false, texto: rotulada ? String(cuadro) : nil))
            }
            f += 1
        }
    } else {
        let st = [0.1, 0.2, 0.5, 1, 2, 5, 10, 15, 30, 60].first { $0 * v.pps >= 68 } ?? 60
        let div = st == 15 ? 3 : (String(st).hasPrefix("2") ? 4 : 5)
        let paso = st / Double(div)
        var k = Int((tA / paso).rounded(.up) - 1e-6)
        while Double(k) * paso <= tB + 1e-9 {
            let t = Double(k) * paso
            let mayor = k % div == 0
            var texto: String?
            if mayor {
                if st < 1 {
                    let decimas = Int((t * 10).rounded())
                    texto = "\(reglaEntero(decimas / 10))\(Idioma.coma)\(decimas % 10)"
                } else {
                    texto = reglaEntero(Int(t.rounded()))
                }
            }
            marcas.append(MarcaRegla(t: t, mayor: mayor, texto: texto))
            k += 1
        }
    }
    return marcas
}

private func reglaEntero(_ s: Int) -> String { "\(s / 60):" + (s % 60 < 10 ? "0" : "") + "\(s % 60)" }

enum AccionTecla: Equatable {
    case reproducir, cuadros(Int), segundos(Int), dividir, quitar, velocidad(Double), moverElegido(Int)
    case atras, pausar, adelante, verAtajos, soltar, lupa(Int), zoom, silenciar, tapar
}

/// ⌘Z y ⇧⌘Z se atienden en la raíz del editor cuando el foco quedó fuera de ella (un globo abierto) y no se edita un campo.
func atiendeDeshacerFueraDeRaiz(primerRespondedorEnRaiz: Bool, editandoTexto: Bool) -> Bool {
    !primerRespondedorEnRaiz && !editandoTexto
}

enum AtajoDeshacer: Equatable { case deshacer, rehacer }

/// ⌘Z y ⇧⌘Z se leen por la letra (no por el código físico de la tecla, que en otras distribuciones es otra letra), como el menú.
func atajoDeshacer(caracteres: String, comando: Bool, mayusculas: Bool, opcion: Bool, control: Bool) -> AtajoDeshacer? {
    guard comando, !opcion, !control, caracteres.lowercased() == "z" else { return nil }
    return mayusculas ? .rehacer : .deshacer
}

/// Códigos: espacio 49, ← 123, → 124, ⌫ 51, ⌦ 117, Esc 53. Con ⌘ solo "+", "=" y "-" (⌘Z es Deshacer). S es Silenciar.
func accionTecla(caracteres: String, codigo: UInt16, comando: Bool, opcion: Bool, control: Bool, mayusculas: Bool) -> AccionTecla? {
    if comando {
        switch caracteres {
        case "+", "=": return .lupa(1)
        case "-", "−": return .lupa(-1)
        default: return nil
        }
    }
    if control { return nil }
    switch codigo {
    case 123, 124:
        let signo = codigo == 123 ? -1 : 1
        if opcion { return .moverElegido(signo) }
        return mayusculas ? .segundos(signo) : .cuadros(signo)
    case 49: return opcion ? nil : .reproducir
    case 51, 117: return opcion ? nil : .quitar
    case 53: return .soltar
    default: break
    }
    if opcion { return nil }
    if caracteres.count == 1, let v = Double(caracteres), velocidadesRapidas.contains(v) { return .velocidad(v) }
    switch caracteres.lowercased() {
    case "c": return .dividir
    case "z": return .zoom
    case "t": return .tapar
    case "s": return .silenciar
    case "j": return .atras
    case "k": return .pausar
    case "l": return .adelante
    case "?": return .verAtajos
    default: return nil
    }
}

/// Lo que hace una tecla de la fila de abajo al tocarla. ⌘Z no es una `AccionTecla` (el teclado lo atiende el menú), por eso `deshacer`.
enum AccionAtajo: Equatable { case tecla(AccionTecla), deshacer }

/// `acciones` va tecla por tecla (mismo largo que `teclas`); nil = no es botón (⇧ y ⌥ solo son modificadores). La hoja de "?"
/// no las lleva: allí las teclas son solo informativas.
struct AtajoEditor: Equatable {
    var teclas: [String]
    var texto: String
    var acciones: [AccionAtajo?]

    init(teclas: [String], texto: String, acciones: [AccionAtajo?]? = nil) {
        self.teclas = teclas; self.texto = texto
        self.acciones = acciones ?? Array(repeating: nil, count: teclas.count)
    }

    /// Dos atajos son el mismo si dicen lo mismo: las acciones son comportamiento, no contenido (la hoja y las pruebas comparan por texto).
    static func == (a: AtajoEditor, b: AtajoEditor) -> Bool { a.teclas == b.teclas && a.texto == b.texto }
}

/// La fila de la maqueta. Solo se ve sin nada elegido, así que deja fuera las teclas que necesitan algo elegido
/// (⌫ quitar, S silenciar, ⌥←→ mover el bloque): ahí solo darían un aviso. Siguen en la hoja de "?" (`atajosCompletos`).
let atajosFila: [AtajoEditor] = [
    AtajoEditor(teclas: [L("Espacio")], texto: L("Reproducir"), acciones: [.tecla(.reproducir)]),
    AtajoEditor(teclas: ["←", "→"], texto: L("Un cuadro"), acciones: [.tecla(.cuadros(-1)), .tecla(.cuadros(1))]),
    AtajoEditor(teclas: ["⇧", "←", "→"], texto: L("Un segundo"), acciones: [nil, .tecla(.segundos(-1)), .tecla(.segundos(1))]),
    AtajoEditor(teclas: ["C"], texto: L("Dividir"), acciones: [.tecla(.dividir)]),
    AtajoEditor(teclas: ["Z"], texto: L("Zoom"), acciones: [.tecla(.zoom)]),
    AtajoEditor(teclas: ["T"], texto: L("Tapar"), acciones: [.tecla(.tapar)]),
    AtajoEditor(teclas: ["⌘Z"], texto: L("Deshacer"), acciones: [.deshacer]),
    AtajoEditor(teclas: ["⌘+", "⌘−"], texto: L("Lupa"), acciones: [.tecla(.lupa(1)), .tecla(.lupa(-1))]),
]

/// Las velocidades de `velocidadesRapidas` que caben en una tecla (un dígito entero).
private let teclasDeVelocidad: [Double] = velocidadesRapidas.filter { $0 == $0.rounded() && $0 >= 0 && $0 < 10 }

/// La tabla 3.5 del diseño.
let atajosCompletos: [AtajoEditor] = [
    AtajoEditor(teclas: [L("Espacio")], texto: L("Reproducir y pausar")),
    AtajoEditor(teclas: ["←", "→"], texto: L("Un cuadro")),
    AtajoEditor(teclas: ["⇧←", "⇧→"], texto: L("Un segundo")),
    AtajoEditor(teclas: ["C"], texto: L("Dividir en el cabezal (Contenido; Cámara si hay un bloque de cámara elegido)")),
    AtajoEditor(teclas: ["⌫"], texto: L("Quitar lo elegido")),
    AtajoEditor(teclas: ["Z"], texto: L("Agregar un zoom en el cabezal")),
    AtajoEditor(teclas: ["T"], texto: L("Tapar una zona desde el cabezal")),
    AtajoEditor(teclas: ["S"], texto: L("Silenciar el rango marcado (Audio)")),
    AtajoEditor(teclas: ["⌥←", "⌥→"], texto: L("Mover el bloque elegido un cuadro")),
    AtajoEditor(teclas: ["⌘Z", "⇧⌘Z"], texto: L("Deshacer y rehacer")),
    AtajoEditor(teclas: ["⌘+", "⌘−"], texto: L("Lupa")),
    AtajoEditor(teclas: teclasDeVelocidad.map { String(Int($0)) },
                texto: L("Velocidad ") + teclasDeVelocidad.map { formatoVelocidad($0) }.joined(separator: ", ") + L(" del pedazo elegido")),
    AtajoEditor(teclas: ["J", "K", "L"],
                texto: L("Reproducir hacia atrás, pausar, reproducir; L otra vez acelera la vista previa (×2, ×4, ×8) sin cambiar el video")),
    AtajoEditor(teclas: ["?"], texto: L("Ver todos los atajos")),
    AtajoEditor(teclas: [L("Esc")], texto: L("Soltar lo elegido")),
]
