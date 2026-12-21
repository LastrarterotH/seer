import Foundation

// Lo que el panel de estilos sabe sin dibujar nada: los rangos de cada ajuste (los de la maqueta), el paso entre la
// unidad del panel (8 %) y la del modelo (0,08), el tope, qué muestra y qué lee cada caja, el tipo de fondo, la
// cadencia de la vista previa durante un arrastre, las pestañas, el efecto de clic del cursor y las formas y los colores
// del borde de la cámara.

/// Mínimo, máximo y paso de un ajuste, en la unidad que muestra el panel.
struct RangoAjuste: Equatable {
    let minimo, maximo, paso: Double
    let unidad: String

    /// El valor dentro del rango.
    func tope(_ v: Double) -> Double { min(max(v, minimo), maximo) }

    /// El valor al paso más cercano (contado desde el mínimo) y dentro del rango.
    func alPaso(_ v: Double) -> Double {
        let n = ((tope(v) - minimo) / paso + 1e-9).rounded()
        return tope((((minimo + n * paso) * 1e6).rounded()) / 1e6)
    }

    /// Dónde cae `v` en el riel, de 0 a 1.
    func fraccion(_ v: Double) -> Double { maximo > minimo ? (tope(v) - minimo) / (maximo - minimo) : 0 }

    /// El valor de un punto del riel (0 a 1), ya al paso.
    func valor(enFraccion f: Double) -> Double { alPaso(minimo + min(max(f, 0), 1) * (maximo - minimo)) }

    /// Lo que muestra la caja: entero, o con un decimal (y coma) cuando el paso es menor que 1.
    func texto(_ v: Double) -> String {
        let x = v.isFinite ? v : minimo
        if self.paso < 1 {
            let d = Int((x * 10).rounded())
            return "\(d / 10)\(Idioma.coma)\(abs(d % 10))"
        }
        return "\(Int(x.rounded()))"
    }

    /// Lo escrito en la caja ("12", "12 %", "1,5×", "1.5"), al paso y con tope; nada si no se entiende.
    func leer(_ s: String) -> Double? {
        var t = s.trimmingCharacters(in: .whitespaces)
        for u in [unidad, "x", "X"] where !u.isEmpty && t.hasSuffix(u) {
            t.removeLast(u.count)
            break
        }
        t = t.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, t.count <= 12 else { return nil }
        var separador = false, digito = false
        for c in t {
            if c.isASCII, c.isNumber { digito = true }
            else if c == "," || c == ".", !separador { separador = true }
            else { return nil }
        }
        guard digito, let v = Double(t.replacingOccurrences(of: ",", with: ".")), v.isFinite else { return nil }
        return alPaso(v)
    }

    /// Una flecha de la caja: un paso, o diez con ⇧; al paso y con tope.
    func paso(desde v: Double, flecha: Int, mayusculas: Bool) -> Double {
        alPaso(alPaso(v) + Double(flecha) * self.paso * (mayusculas ? 10 : 1))
    }
}

/// Los diez ajustes con deslizador del panel. El ángulo es solo de un degradado.
enum AjusteEstilo: CaseIterable {
    case desenfoque, margen, esquinas, sombra, angulo, camaraTamano, camaraBorde, camaraSombra, cursorTamano, cursorSuavizado
    case subtitulosTamano

    var rango: RangoAjuste {
        switch self {
        case .desenfoque, .sombra, .camaraSombra, .cursorSuavizado: RangoAjuste(minimo: 0, maximo: 100, paso: 5, unidad: "%")
        case .margen: RangoAjuste(minimo: 50, maximo: 100, paso: 1, unidad: "%")   // "Tamaño" de la grabación en el cuadro
        case .esquinas: RangoAjuste(minimo: 0, maximo: 48, paso: 1, unidad: "pt")
        case .angulo: RangoAjuste(minimo: 0, maximo: 360, paso: 5, unidad: "°")
        case .camaraTamano: RangoAjuste(minimo: 10, maximo: 40, paso: 1, unidad: "%")
        case .camaraBorde: RangoAjuste(minimo: 0, maximo: 16, paso: 1, unidad: "px")
        case .cursorTamano: RangoAjuste(minimo: 0.5, maximo: 3, paso: 0.1, unidad: "×")
        case .subtitulosTamano: RangoAjuste(minimo: 60, maximo: 180, paso: 5, unidad: "%")
        }
    }

    var etiqueta: String {
        switch self {
        case .desenfoque: L("Desenfoque")
        case .margen: L("Tamaño")
        case .esquinas: L("Esquinas")
        case .angulo: L("Ángulo")
        case .sombra, .camaraSombra: L("Sombra")
        case .camaraTamano, .cursorTamano, .subtitulosTamano: L("Tamaño")
        case .camaraBorde: L("Borde")
        case .cursorSuavizado: L("Suavizado")
        }
    }

    /// Lo que lee VoiceOver como nombre del control (el "Tamaño" de la grabación no se confunde con el de la cámara).
    var etiquetaAccesible: String { self == .margen ? L("Tamaño de la grabación") : etiqueta }

    /// El valor en la unidad del panel: margen 0,08 da 84 (el tamaño de la grabación, (1 − 2·margen)·100). El ángulo de un fondo que no es degradado vale 0.
    func valor(en e: Estilo) -> Double {
        switch self {
        case .desenfoque: e.desenfoque * 100
        case .margen: (1 - 2 * e.margen) * 100
        case .esquinas: e.radioEsquinas
        case .sombra: e.sombraPorcentaje
        case .angulo:
            if case .degradado(_, _, let angulo) = e.fondo { angulo } else { 0 }
        case .camaraTamano: e.camara.tamano * 100
        case .camaraBorde: e.camara.borde
        case .camaraSombra: e.camara.sombra * 100
        case .cursorTamano: e.cursor.tamano
        case .cursorSuavizado: e.cursor.suavizado * 100
        case .subtitulosTamano: e.subtitulos.tamano * 100
        }
    }

    /// Escribe `v` (en la unidad del panel) con tope al rango. Si ya vale eso no toca nada: así un proyecto viejo
    /// conserva su radio de sombra hasta que la sombra cambia de verdad (decisión 4). El ángulo solo cambia un degradado.
    func fijar(_ v: Double, en e: inout Estilo) {
        guard v.isFinite else { return }
        let x = rango.tope(v)
        guard abs(x - valor(en: e)) > 1e-9 else { return }
        switch self {
        case .desenfoque: e.desenfoque = x / 100
        case .margen: e.margen = (100 - x) / 200
        case .esquinas: e.radioEsquinas = x
        case .sombra: e.sombraPorcentaje = x
        case .angulo:
            if case .degradado(let a, let b, _) = e.fondo { e.fondo = .degradado(a, b, angulo: x) }
        case .camaraTamano: e.camara.tamano = x / 100
        case .camaraBorde: e.camara.borde = x
        case .camaraSombra: e.camara.sombra = x / 100
        case .cursorTamano: e.cursor.tamano = x
        case .cursorSuavizado: e.cursor.suavizado = x / 100
        case .subtitulosTamano: e.subtitulos.tamano = x / 100
        }
    }

    /// Lo que muestra la caja (ver `RangoAjuste.texto`).
    func texto(_ v: Double) -> String { rango.texto(v) }

    /// Lo escrito en la caja, al paso y con tope (ver `RangoAjuste.leer`).
    func leer(_ s: String) -> Double? { rango.leer(s) }

    /// Una flecha de la caja (ver `RangoAjuste.paso`).
    func paso(desde v: Double, flecha: Int, mayusculas: Bool) -> Double {
        rango.paso(desde: v, flecha: flecha, mayusculas: mayusculas)
    }
}

extension Estilo {
    /// Una copia con cada número que el motor usa para dibujar dentro del rango de su control del panel (un `estilos.json` o
    /// un `proyecto.json` editado a mano puede traer 0, negativos o valores enormes que cuelgan o hacen caer el dibujo).
    /// Lo que está dentro del rango queda idéntico; no se guarda: es solo lo que el motor lee.
    var acotado: Estilo {
        func acotar(_ v: Double, _ a: AjusteEstilo, por escala: Double = 1) -> Double {
            let r = a.rango
            guard v.isFinite else { return r.minimo / escala }
            return min(max(v, r.minimo / escala), r.maximo / escala)
        }
        var e = self
        e.desenfoque = acotar(desenfoque, .desenfoque, por: 100)
        // El margen se guarda por lado (0 a 0,25); el panel lo muestra como el tamaño de la grabación (50 a 100 %).
        e.margen = margen.isFinite ? min(max(margen, 0), 0.25) : 0
        e.radioEsquinas = acotar(radioEsquinas, .esquinas)
        e.sombraOpacidad = acotar(sombraOpacidad, .sombra, por: 100)
        // El radio de la sombra es 12 + 0,36·v con v de 0 a 100 (ver `sombraPorcentaje`): de 12 a 48.
        let radioMinimo = 12 + 0.36 * AjusteEstilo.sombra.rango.minimo, radioMaximo = 12 + 0.36 * AjusteEstilo.sombra.rango.maximo
        e.sombraRadio = sombraRadio.isFinite ? min(max(sombraRadio, radioMinimo), radioMaximo) : radioMinimo
        e.camara.tamano = acotar(camara.tamano, .camaraTamano, por: 100)
        e.camara.borde = acotar(camara.borde, .camaraBorde)
        e.camara.sombra = acotar(camara.sombra, .camaraSombra, por: 100)
        e.cursor.tamano = acotar(cursor.tamano, .cursorTamano)
        e.cursor.suavizado = acotar(cursor.suavizado, .cursorSuavizado, por: 100)
        e.subtitulos.tamano = acotar(subtitulos.tamano, .subtitulosTamano, por: 100)
        return e
    }
}

/// Las cuatro clases de fondo que ofrece la pestaña Fondo.
enum TipoFondo: String, CaseIterable {
    case galeria, degradado, color, imagen

    var nombre: String {
        switch self {
        case .galeria: L("Galería")
        case .degradado: L("Degradado")
        case .color: L("Color")
        case .imagen: L("Imagen")
        }
    }
}

func tipoDeFondo(_ f: Fondo) -> TipoFondo {
    switch f {
    case .galeria: .galeria
    case .degradado: .degradado
    case .color: .color
    case .imagen: .imagen
    }
}

/// El desenfoque solo tiene sentido sobre una imagen: los fondos de la galería y las imágenes propias.
func desenfoqueAplica(_ f: Fondo) -> Bool {
    switch tipoDeFondo(f) {
    case .galeria, .imagen: true
    case .degradado, .color: false
    }
}

/// Deja pasar un aviso como mucho cada `intervalo` segundos. La primera vez siempre pasa.
struct Cadencia {
    let intervalo: Double
    private var ultimo: Double?
    /// Llegó un aviso que todavía no se rearmó.
    private var pendiente = false

    init(intervalo: Double) { self.intervalo = intervalo }

    mutating func toca(ahora: Double) -> Bool {
        if let u = ultimo, ahora - u < intervalo { return false }
        ultimo = ahora
        return true
    }

    /// Cuánto falta para que vuelva a tocar; 0 si ya toca.
    func falta(ahora: Double) -> Double {
        guard let u = ultimo else { return 0 }
        return max(intervalo - (ahora - u), 0)
    }

    /// Un aviso de quien la usa (un paso del arrastre): si ya toca, rearmar ahora; si no, queda pendiente y se espera solo
    /// lo que falta para completar el intervalo (así nada se adelanta a la espera), o nada si ya hay una espera en curso.
    mutating func aviso(ahora: Double, hayEspera: Bool) -> PasoCadencia {
        if toca(ahora: ahora) {
            pendiente = false
            return .ahora
        }
        pendiente = true
        return hayEspera ? .nada : .esperar(falta(ahora: ahora))
    }

    /// Venció la espera programada: nada si un aviso ya rearmó con lo último; si queda algo pendiente, rearmar si ya toca o
    /// esperar lo que falta.
    mutating func alVencer(ahora: Double) -> PasoCadencia {
        guard pendiente else { return .nada }
        guard toca(ahora: ahora) else { return .esperar(falta(ahora: ahora)) }
        pendiente = false
        return .ahora
    }
}

/// Lo que hace quien usa una `Cadencia` con un aviso: rearmar ahora, programar una espera de tantos segundos, o nada.
enum PasoCadencia: Equatable {
    case ahora
    case esperar(Double)
    case nada
}

/// Las pestañas del panel de estilos. Es estado de la vista: no se guarda en el proyecto.
enum PestanaEstilo: String, CaseIterable {
    case fondo, cursor, camara, estilos, musica

    var nombre: String {
        switch self {
        case .fondo: L("Fondo")
        case .cursor: L("Cursor")
        case .camara: L("Cámara")
        case .estilos: L("Estilos")
        case .musica: L("Música")
        }
    }
}

/// El efecto del clic: nada, un anillo o una onda. Vive en dos campos del cursor: `pulsoClic` dice si hay efecto y
/// `onda` si es Onda en vez de Anillo.
enum EfectoClic: CaseIterable {
    case ninguno, anillo, onda

    init(_ c: EstiloCursor) { self = !c.pulsoClic ? .ninguno : (c.onda ? .onda : .anillo) }

    func aplicar(a c: inout EstiloCursor) {
        c.pulsoClic = self != .ninguno
        c.onda = self == .onda
    }

    var nombre: String {
        switch self {
        case .ninguno: L("Ninguno")
        case .anillo: L("Anillo")
        case .onda: L("Onda")
        }
    }
}

extension FormaCamara {
    /// El nombre en el panel. Sin `default`: sumar una forma sin nombre no compila.
    var nombre: String {
        switch self {
        case .circulo: L("Círculo")
        case .cuadrado: L("Cuadrado")
        case .redondeado: L("Rectángulo")
        }
    }
}

/// Orden y nombre en el panel: Círculo, Cuadrado, Rectángulo (.circulo, .cuadrado, .redondeado).
let formasCamaraPanel: [(forma: FormaCamara, nombre: String)] = [.circulo, .cuadrado, .redondeado].map { ($0, $0.nombre) }

/// Blanco (EstiloCamara.colorBordeDeHoy), Negro #111113 y Rojo Seer #E5281F, opacos los dos últimos.
let bordesCamara: [(color: RGBA, nombre: String)] = [
    (EstiloCamara.colorBordeDeHoy, L("Blanco")),
    (RGBA(r: 0x11/255.0, g: 0x11/255.0, b: 0x13/255.0, a: 1), L("Negro")),
    (RGBA(r: 0xE5/255.0, g: 0x28/255.0, b: 0x1F/255.0, a: 1), L("Rojo Seer")),
]

/// El índice en `bordesCamara`, o nil si es un color propio. Cuenta lo que se ve: los canales a 8 bits, como el
/// hexadecimal, y también el alfa, a menos de medio paso de 8 bits (el blanco de hoy va al 90 %, así que uno opaco es
/// un color propio).
func bordeCamaraElegido(_ c: RGBA) -> Int? {
    bordesCamara.firstIndex { hexDesdeRGBA($0.color) == hexDesdeRGBA(c) && abs($0.color.a - c.a) < 0.5 / 255 }
}
