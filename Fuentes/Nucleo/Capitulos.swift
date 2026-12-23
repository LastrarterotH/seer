import AppKit

// Capítulos para YouTube (Seer 1.5.2): la lista de tiempos que se pega en la descripción del video, armada con los marcadores
// puestos al grabar. YouTube la toma solo si parte en 00:00, va en orden, trae al menos tres tiempos y cada capítulo dura 10
// segundos o más (support.google.com/youtube/answer/9884579).

let minimoCapitulosYouTube = 3
let segundosMinimosCapitulo = 10

/// Los segundos enteros del video final donde empieza cada capítulo: el 0 y cada marcador, con los cortes y las velocidades
/// ya aplicados. Un marcador que dejaría un capítulo de menos de 10 s (muy cerca del anterior o del final) no entra. Vacío
/// si no alcanzan a ser tres: así YouTube no los tomaría.
func iniciosCapitulos(_ marcadores: [Marcador], mapa: MapaTiempo) -> [Int] {
    let fin = Int(mapa.duracionFinal)
    var r = [0]
    // El redondeo hacia abajo lleva un margen: un 65 que llega como 64,9999999 sigue siendo 1:05.
    for t in marcadores.map({ Int(mapa.aFinal($0.t) + 1e-6) }).sorted()
    where t - r[r.count - 1] >= segundosMinimosCapitulo && fin - t >= segundosMinimosCapitulo {
        r.append(t)
    }
    return r.count >= minimoCapitulosYouTube ? r : []
}

/// "01:05", o "1:02:05" desde la hora.
func tiempoCapitulo(_ s: Int) -> String {
    s < 3600 ? String(format: "%02d:%02d", s / 60, s % 60) : String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
}

/// Una línea por capítulo: "00:00 Inicio", "01:05 Capítulo 2"… Los nombres se cambian después de pegarla.
func textoCapitulos(_ inicios: [Int]) -> String {
    inicios.enumerated()
        .map { "\(tiempoCapitulo($1)) \($0 == 0 ? L("Inicio") : L("Capítulo \($0 + 1)"))" }
        .joined(separator: "\n")
}

func copiarCapitulos(_ inicios: [Int], en portapapeles: NSPasteboard = .general) {
    portapapeles.clearContents()
    portapapeles.setString(textoCapitulos(inicios), forType: .string)
}

enum TextoCapitulos {
    static let fila = L("Capítulos para YouTube")
    static let copiar = L("Copiar")
    static let copiado = L("Copiado")
    /// Bajo la fila: qué hacer con la lista, o por qué no se puede copiar.
    static func nota(_ cuantos: Int) -> String {
        cuantos > 0
            ? L("\(cuantos) capítulos, según tus marcadores. Pégalos en la descripción del video y ponles nombre.")
            : L("Con estos marcadores no alcanza: YouTube pide al menos tres capítulos, de 10 segundos o más cada uno.")
    }
}
