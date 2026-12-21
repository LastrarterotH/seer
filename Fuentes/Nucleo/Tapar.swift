import Foundation
import CoreGraphics

// Tapar: zonas de la grabación que no deben verse (un correo, una clave, un nombre). Lógica pura, con pruebas. El dibujo lo
// hace `Motor` (`tapas(en:)`); la barra, la fila de ajustes y los recuadros sobre la vista previa viven en App.

/// Cómo se tapa una zona. El color liso es el que no deja nada que adivinar: desenfocar y pixelar esconden el texto a la
/// vista, pero conservan algo de su forma.
enum EstiloTapar: String, Codable, Equatable, CaseIterable { case desenfocar, pixelar, solido }

/// De `inicio` a `fin` (segundos de la grabación) se tapan sus zonas. Cada zona es un rect normalizado 0…1 a la grabación,
/// con origen arriba-izquierda, así sigue al contenido cuando hay zoom. Aparece y desaparece de golpe: un fundido dejaría
/// ver un instante lo tapado.
struct BloqueTapar: Codable, Equatable {
    var inicio, fin: Double
    var zonas: [CGRect]
    var estilo = EstiloTapar.desenfocar
    /// Desactivada: sigue en la barra, en gris, pero no tapa nada.
    var activo = true
}

extension BloqueTapar {
    /// Un estilo desconocido (de una versión más nueva) se lee como desenfocar; las zonas inservibles se descartan.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        inicio = try c.decode(Double.self, forKey: .inicio)
        fin = try c.decode(Double.self, forKey: .fin)
        zonas = (try c.decodeIfPresent([CGRect].self, forKey: .zonas) ?? []).compactMap(zonaValida)
        estilo = (try? c.decodeIfPresent(EstiloTapar.self, forKey: .estilo)) ?? .desenfocar
        activo = (try? c.decodeIfPresent(Bool.self, forKey: .activo)) ?? true
    }

    enum CodingKeys: String, CodingKey { case inicio, fin, zonas, estilo, activo }

    /// `activo` se escribe solo cuando es falso.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(inicio, forKey: .inicio)
        try c.encode(fin, forKey: .fin)
        try c.encode(zonas, forKey: .zonas)
        try c.encode(estilo, forKey: .estilo)
        if !activo { try c.encode(false, forKey: .activo) }
    }
}

/// Lo más chico que puede medir una zona, en fracción de la grabación (en una ventana de 1.500 pt, 15 pt).
let ladoMinimoTapa = 0.01

/// La zona dentro de la grabación y con su lado mínimo; nil si no es un rect usable (NaN, vacío o fuera).
func zonaValida(_ r: CGRect) -> CGRect? {
    guard r.origin.x.isFinite, r.origin.y.isFinite, r.width.isFinite, r.height.isFinite else { return nil }
    let s = r.standardized
    // Una zona que ya cumple vuelve tal cual: así lo guardado se lee bit a bit igual.
    if s.minX >= 0, s.minY >= 0, s.maxX <= 1, s.maxY <= 1, s.width >= ladoMinimoTapa - 1e-9, s.height >= ladoMinimoTapa - 1e-9 { return s }
    let x0 = min(max(s.minX, 0), 1), y0 = min(max(s.minY, 0), 1)
    let x1 = min(max(s.maxX, 0), 1), y1 = min(max(s.maxY, 0), 1)
    guard x1 - x0 >= ladoMinimoTapa - 1e-9, y1 - y0 >= ladoMinimoTapa - 1e-9 else { return nil }
    return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
}

/// La zona de una tapa nueva: centrada, del 40 % del ancho y del 12 % del alto, como una línea de texto ancha.
let zonaTaparNueva = CGRect(x: 0.3, y: 0.44, width: 0.4, height: 0.12)

/// La zona movida `delta` sin salir de la grabación: conserva su tamaño y se detiene en el borde.
func zonaMovida(_ z: CGRect, delta: CGPoint) -> CGRect {
    let x = min(max(z.minX + delta.x, 0), max(1 - z.width, 0))
    let y = min(max(z.minY + delta.y, 0), max(1 - z.height, 0))
    return CGRect(x: x, y: y, width: z.width, height: z.height)
}

/// La zona con la esquina `esquina` (0 arriba-izquierda, 1 arriba-derecha, 2 abajo-izquierda, 3 abajo-derecha) llevada a `p`:
/// la esquina opuesta queda quieta, nada sale de la grabación y ningún lado baja del mínimo (la esquina no cruza a la opuesta).
func zonaPorEsquina(_ z: CGRect, esquina: Int, a p: CGPoint) -> CGRect {
    let derecha = esquina == 1 || esquina == 3, abajo = esquina >= 2
    let px = min(max(p.x, 0), 1), py = min(max(p.y, 0), 1)
    var x0 = z.minX, x1 = z.maxX, y0 = z.minY, y1 = z.maxY
    if derecha { x1 = max(px, x0 + ladoMinimoTapa) } else { x0 = min(px, x1 - ladoMinimoTapa) }
    if abajo { y1 = max(py, y0 + ladoMinimoTapa) } else { y0 = min(py, y1 - ladoMinimoTapa) }
    x0 = max(x0, 0); y0 = max(y0, 0); x1 = min(x1, 1); y1 = min(y1, 1)
    return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
}

/// La zona que se dibuja arrastrando sobre la vista previa de `a` a `b` (normalizados a la grabación); nil mientras no
/// alcance el lado mínimo en los dos sentidos.
func zonaDibujada(desde a: CGPoint, hasta b: CGPoint) -> CGRect? {
    zonaValida(CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y)))
}

/// ¿`t` (segundos de la grabación) está dentro de la tapa? El rango es cerrado, con medio cuadro de tolerancia a cada lado,
/// como el de un zoom: el cabezal en su último cuadro todavía la tiene elegida.
func taparContiene(_ b: BloqueTapar, t: Double, fps: Int) -> Bool {
    let medio = 0.5 / Double(max(fps, 1)) + 1e-9
    return t >= b.inicio - medio && t <= b.fin + medio
}

/// Las tapas que se dibujan en `t`: [inicio, fin], con el fin incluido. Por privacidad sobra un cuadro antes que faltar uno:
/// con el borde pegado al cabezal (el imán lo lleva ahí), el cuadro del cabezal también queda tapado. En la unión de dos
/// tapas seguidas se dibujan las dos.
func tapasActivas(_ bloques: [BloqueTapar], en t: Double) -> [BloqueTapar] {
    bloques.filter { t >= $0.inicio - 1e-9 && t <= $0.fin + 1e-9 && !$0.zonas.isEmpty && $0.activo }
}

private let tolerancia = 1e-9
private func limitar(_ x: Double, _ bajo: Double, _ alto: Double) -> Double { min(max(x, bajo), alto) }

extension Proyecto {
    static let duracionTaparNueva = 3.0

    /// Las tapas, ordenadas por inicio y sin pisarse. En el JSON van en `tapar`, que falta en los proyectos sin tapas (así un
    /// proyecto sin tapas se sigue abriendo en la 1.4).
    var bloquesTapar: [BloqueTapar] {
        get { tapar ?? [] }
        set { tapar = newValue.isEmpty ? nil : newValue }
    }

    private func minimoTapar(_ fps: Int) -> Double { Double(Proyecto.cuadrosMinimos) / Double(max(fps, 1)) }

    /// T: de t a min(t + 3, inicio de la tapa siguiente, duracion), con una zona en el centro. nil sin cambios si t cae en
    /// [inicio, fin) de una tapa o si no caben 6 cuadros. Devuelve el índice de la nueva.
    @discardableResult
    mutating func agregarTapar(en t: Double, duracion: Double, fps: Int) -> Int? {
        guard t.isFinite, duracion.isFinite, t >= 0, t < duracion else { return nil }
        let b = bloquesTapar
        if b.contains(where: { t >= $0.inicio - tolerancia && t < $0.fin - tolerancia }) { return nil }
        let siguiente = b.filter { $0.inicio > t }.map(\.inicio).min() ?? .infinity
        return insertarTapar(desde: t, hasta: min(t + Proyecto.duracionTaparNueva, siguiente, duracion), fps: fps)
    }

    /// Una tapa sobre lo que se arrastró en la barra, de `a` a `b` en cualquier orden, recortada por sus vecinas (la que
    /// contiene el punto de partida manda) y por la grabación. nil si el punto de partida cae en una tapa o si no caben 6 cuadros.
    @discardableResult
    mutating func agregarTapar(desde a: Double, hasta b: Double, duracion: Double, fps: Int) -> Int? {
        guard a.isFinite, b.isFinite, duracion.isFinite, a >= 0, a < duracion else { return nil }
        let bloques = bloquesTapar
        if bloques.contains(where: { a >= $0.inicio - tolerancia && a < $0.fin - tolerancia }) { return nil }
        let antes = bloques.filter { $0.fin <= a + tolerancia }.map(\.fin).max() ?? 0
        let despues = bloques.filter { $0.inicio >= a - tolerancia }.map(\.inicio).min() ?? duracion
        let inicio = limitar(min(a, b), antes, a), fin = limitar(max(a, b), a, min(despues, duracion))
        return insertarTapar(desde: inicio, hasta: fin, fps: fps)
    }

    private mutating func insertarTapar(desde inicio: Double, hasta fin: Double, fps: Int) -> Int? {
        guard fin - inicio >= minimoTapar(fps) - tolerancia else { return nil }
        var b = bloquesTapar
        let i = b.firstIndex { $0.inicio > inicio } ?? b.count
        b.insert(BloqueTapar(inicio: inicio, fin: fin, zonas: [zonaTaparNueva]), at: i)
        bloquesTapar = b
        return i
    }

    /// Si `agregarTapar(en:)` sumaría una tapa en t, sin cambiar nada: activa "Tapar aquí" en el menú de la barra.
    func cabeTapar(en t: Double, duracion: Double, fps: Int) -> Bool {
        var copia = self
        return copia.agregarTapar(en: t, duracion: duracion, fps: fps) != nil
    }

    mutating func quitarTapar(_ i: Int) {
        guard bloquesTapar.indices.contains(i) else { return }
        bloquesTapar.remove(at: i)
    }

    /// La tapa entera, sin pisar a sus vecinas ni salir de [0, duracion].
    mutating func moverTapar(_ i: Int, aInicio t: Double, duracion: Double) {
        var b = bloquesTapar
        guard b.indices.contains(i), t.isFinite else { return }
        let largo = b[i].fin - b[i].inicio
        let bajo = i > 0 ? b[i - 1].fin : 0
        let alto = (i + 1 < b.count ? b[i + 1].inicio : duracion) - largo
        guard bajo <= alto + tolerancia else { return }
        let inicio = limitar(t, bajo, max(bajo, alto))
        guard inicio != b[i].inicio else { return }
        b[i].inicio = inicio
        b[i].fin = inicio + largo
        bloquesTapar = b
    }

    /// Un borde de la tapa: queda a 6 cuadros o más del otro y sin pisar a su vecina.
    mutating func fijarBordeTapar(_ i: Int, inicio: Bool, a t: Double, duracion: Double, fps: Int) {
        var b = bloquesTapar
        guard b.indices.contains(i), t.isFinite else { return }
        let m = minimoTapar(fps)
        if inicio {
            let bajo = i > 0 ? b[i - 1].fin : 0, alto = b[i].fin - m
            guard bajo <= alto + tolerancia else { return }
            b[i].inicio = limitar(t, bajo, max(bajo, alto))
        } else {
            let bajo = b[i].inicio + m, alto = i + 1 < b.count ? b[i + 1].inicio : duracion
            guard bajo <= alto + tolerancia else { return }
            b[i].fin = limitar(t, bajo, max(bajo, alto))
        }
        bloquesTapar = b
    }

    mutating func cambiarEstiloTapar(_ i: Int, _ e: EstiloTapar) {
        guard bloquesTapar.indices.contains(i), bloquesTapar[i].estilo != e else { return }
        bloquesTapar[i].estilo = e
    }

    /// Cambia una zona; una inservible (`zonaValida`) no cambia nada.
    mutating func cambiarZonaTapar(_ i: Int, zona k: Int, a r: CGRect) {
        guard bloquesTapar.indices.contains(i), bloquesTapar[i].zonas.indices.contains(k), let z = zonaValida(r) else { return }
        bloquesTapar[i].zonas[k] = z
    }

    /// Suma una zona a la tapa; devuelve su índice, o nil si la zona no sirve.
    @discardableResult
    mutating func agregarZonaTapar(_ i: Int, _ r: CGRect) -> Int? {
        guard bloquesTapar.indices.contains(i), let z = zonaValida(r) else { return nil }
        bloquesTapar[i].zonas.append(z)
        return bloquesTapar[i].zonas.count - 1
    }

    /// Una zona nueva para "Agregar zona": la de siempre, corrida hacia abajo si ya hay una igual, hasta encontrar un lugar libre.
    func zonaParaAgregar(_ i: Int) -> CGRect {
        guard bloquesTapar.indices.contains(i) else { return zonaTaparNueva }
        var z = zonaTaparNueva
        for _ in 0..<8 where bloquesTapar[i].zonas.contains(where: { abs($0.minX - z.minX) < 0.005 && abs($0.minY - z.minY) < 0.005 }) {
            z = zonaMovida(z, delta: CGPoint(x: 0.03, y: 0.06))
        }
        return z
    }

    /// Quita una zona. La última no se quita: una tapa sin zonas no taparía nada (se quita la tapa entera con ⌫).
    @discardableResult
    mutating func quitarZonaTapar(_ i: Int, zona k: Int) -> Bool {
        guard bloquesTapar.indices.contains(i), bloquesTapar[i].zonas.indices.contains(k), bloquesTapar[i].zonas.count > 1 else { return false }
        bloquesTapar[i].zonas.remove(at: k)
        return true
    }
}

// MARK: Textos

/// El nombre del estilo, para la fila de ajustes, el menú y el rótulo del bloque.
func nombreEstiloTapar(_ e: EstiloTapar) -> String {
    switch e {
    case .desenfocar: return L("Desenfocar")
    case .pixelar: return L("Pixelar")
    case .solido: return L("Color liso")
    }
}

/// El rótulo de una tapa en la barra: el estilo y, con más de una zona, cuántas ("Desenfocar · 2 zonas").
func rotuloTapar(_ b: BloqueTapar) -> String {
    let n = b.zonas.count
    return n > 1 ? L("\(nombreEstiloTapar(b.estilo)) · \(n) zonas") : nombreEstiloTapar(b.estilo)
}

let tituloBarraTapar = L("Tapar")
let subtituloBarraTapar = L("Oculta datos privados")
let ayudaEstilosTapar = L("Color liso cubre la zona con su color promedio y no deja nada que adivinar")
let ayudaFilaTapar = L("En la vista previa: mueve o estira el recuadro; arrastra sobre el video para tapar otra zona")
