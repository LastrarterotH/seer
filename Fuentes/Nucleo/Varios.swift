import Foundation

// Varios elegidos (1.5): en Zoom y en Tapar se eligen varios bloques a la vez (un recuadro arrastrado sobre la barra, o ⇧ +
// clic), para quitarlos o desactivarlos juntos. Desactivado, un bloque sigue en la barra (en gris) pero no se aplica al video.
// Lógica pura, con pruebas.

/// Cuántos bloques tiene la barra (solo Zoom y Tapar eligen varios; las demás, 0).
func cuantosBloques(_ barra: BarraEditor, _ p: Proyecto) -> Int {
    switch barra {
    case .zoom: return p.zooms.count
    case .tapar: return p.bloquesTapar.count
    case .contenido, .audio, .subtitulos, .camara: return 0
    }
}

/// La selección de esos bloques: ninguno, nil; uno, `.zoom` o `.tapar`; dos o más, `.grupo` ordenado y sin repetir.
func seleccionDeGrupo(_ barra: BarraEditor, _ indices: [Int]) -> Seleccion? {
    let u = Array(Set(indices)).sorted()
    guard let primero = u.first else { return nil }
    switch barra {
    case .zoom: return u.count == 1 ? .zoom(primero) : .grupo(.zoom, u)
    case .tapar: return u.count == 1 ? .tapar(primero) : .grupo(.tapar, u)
    case .contenido, .audio, .subtitulos, .camara: return nil
    }
}

/// Los bloques elegidos de la barra: el único o los del grupo; ninguno si lo elegido es de otra barra.
func elegidosEn(_ s: Seleccion?, barra: BarraEditor) -> [Int] {
    switch s {
    case .zoom(let i)? where barra == .zoom: return [i]
    case .tapar(let i)? where barra == .tapar: return [i]
    case .grupo(let b, let idx)? where b == barra: return idx
    default: return []
    }
}

/// ⇧ + clic sobre el bloque `i`: lo suma a lo elegido de la barra, o lo saca si ya estaba.
func alternarEnSeleccion(_ s: Seleccion?, barra: BarraEditor, _ i: Int) -> Seleccion? {
    var e = elegidosEn(s, barra: barra)
    if let k = e.firstIndex(of: i) { e.remove(at: k) } else { e.append(i) }
    return seleccionDeGrupo(barra, e)
}

/// Los bloques que toca la franja de `a` a `b` (segundos de la grabación, en cualquier orden): los que tienen algo dentro
/// de ella, aunque sea un borde.
func bloquesEnFranja(_ bloques: [(inicio: Double, fin: Double)], desde a: Double, hasta b: Double) -> [Int] {
    let lo = min(a, b), hi = max(a, b)
    return bloques.indices.filter { bloques[$0].inicio <= hi && bloques[$0].fin >= lo }
}

/// Lo que elige un recuadro arrastrado sobre la barra: los bloques que toca, y con ⇧ además lo que ya estaba elegido.
func seleccionPorFranja(_ s: Seleccion?, barra: BarraEditor, bloques: [(inicio: Double, fin: Double)], desde a: Double,
                        hasta b: Double, sumar: Bool) -> Seleccion? {
    let nuevos = bloquesEnFranja(bloques, desde: a, hasta: b)
    return seleccionDeGrupo(barra, (sumar ? elegidosEn(s, barra: barra) : []) + nuevos)
}

extension Proyecto {
    /// Quita los bloques de la barra con esos índices (los que no existen no cuentan) y dice cuántos quitó.
    @discardableResult
    mutating func quitarVarios(_ barra: BarraEditor, _ indices: [Int]) -> Int {
        let n = cuantosBloques(barra, self)
        let validos = Array(Set(indices.filter { $0 >= 0 && $0 < n })).sorted(by: >)
        for i in validos {
            switch barra {
            case .zoom: zooms.remove(at: i)
            case .tapar: var t = bloquesTapar; t.remove(at: i); bloquesTapar = t
            case .contenido, .audio, .subtitulos, .camara: break
            }
        }
        return validos.count
    }

    /// Activa o desactiva esos bloques y dice cuántos cambiaron.
    @discardableResult
    mutating func fijarActivos(_ barra: BarraEditor, _ indices: [Int], _ activo: Bool) -> Int {
        let n = cuantosBloques(barra, self)
        var cambiados = 0
        for i in Set(indices) where i >= 0 && i < n {
            switch barra {
            case .zoom:
                if zooms[i].activo != activo { zooms[i].activo = activo; cambiados += 1 }
            case .tapar:
                var t = bloquesTapar
                if t[i].activo != activo { t[i].activo = activo; cambiados += 1; bloquesTapar = t }
            case .contenido, .audio, .subtitulos, .camara: break
            }
        }
        return cambiados
    }

    /// Si todos esos bloques están desactivados (entonces el botón dice "Activar"; si no, "Desactivar").
    func todosDesactivados(_ barra: BarraEditor, _ indices: [Int]) -> Bool {
        let n = cuantosBloques(barra, self)
        let validos = indices.filter { $0 >= 0 && $0 < n }
        guard !validos.isEmpty else { return false }
        switch barra {
        case .zoom: return validos.allSatisfy { !zooms[$0].activo }
        case .tapar: return validos.allSatisfy { !bloquesTapar[$0].activo }
        case .contenido, .audio, .subtitulos, .camara: return false
        }
    }
}

// MARK: Textos

/// "zoom", "zooms", "tapa", "tapas".
func nombreBloques(_ barra: BarraEditor, _ n: Int) -> String {
    switch barra {
    case .tapar: return n == 1 ? L("tapa") : L("tapas")
    default: return n == 1 ? L("zoom") : L("zooms")
    }
}

/// "3 zooms elegidos", "2 tapas elegidas".
func tituloGrupo(_ barra: BarraEditor, _ n: Int) -> String {
    barra == .tapar ? L("\(n) tapas elegidas") : L("\(n) zooms elegidos")
}

/// El botón y el menú: "Activar" si todos están desactivados; si no, "Desactivar".
func botonActivar(todosDesactivados: Bool) -> String { todosDesactivados ? L("Activar") : L("Desactivar") }

/// La ayuda de la fila con varios elegidos.
func ayudaGrupo(_ barra: BarraEditor) -> String {
    barra == .tapar ? L("⇧ + clic suma o quita una tapa; ⇧ + arrastrar en el espacio vacío elige varias")
                    : L("⇧ + clic suma o quita un zoom; arrastrar en el espacio vacío elige varios")
}

/// "Zoom quitado"... para uno usa el de siempre; para varios, "3 zooms quitados", "2 tapas quitadas".
func textoVariosQuitados(_ barra: BarraEditor, _ n: Int) -> String {
    if n == 1 { return barra == .tapar ? L("Tapa quitada") : L("Zoom quitado") }
    return barra == .tapar ? L("\(n) tapas quitadas") : L("\(n) zooms quitados")
}

/// "Zoom desactivado: no se aplica al video", "Tapa activada", "3 zooms desactivados", "2 tapas activadas".
func textoActivados(_ barra: BarraEditor, _ n: Int, _ activo: Bool) -> String {
    let fem = barra == .tapar
    if n == 1 {
        if activo { return fem ? L("Tapa activada") : L("Zoom activado") }
        return fem ? L("Tapa desactivada: no tapa nada") : L("Zoom desactivado: no se aplica al video")
    }
    if fem { return activo ? L("\(n) tapas activadas") : L("\(n) tapas desactivadas") }
    return activo ? L("\(n) zooms activados") : L("\(n) zooms desactivados")
}

/// El ítem del menú de un bloque: "Desactivar zoom", "Activar tapa", "Desactivar 3 zooms".
func itemActivar(_ barra: BarraEditor, _ n: Int, todosDesactivados: Bool) -> String {
    let verbo = botonActivar(todosDesactivados: todosDesactivados)
    return n == 1 ? "\(verbo) \(nombreBloques(barra, 1))" : "\(verbo) \(n) \(nombreBloques(barra, n))"
}

/// "Quitar 3 zooms", "Quitar 2 tapas".
func itemQuitarVarios(_ barra: BarraEditor, _ n: Int) -> String { L("Quitar \(n) \(nombreBloques(barra, n))") }
