import Foundation

/// El proyecto de la versión 1 (el formato anterior al editor), y su paso a la versión 2.
struct ProyectoV1: Codable {
    var version = 1
    var estilo: Estilo
    var zooms: [BloqueZoom]
    var camara: [BloqueCamara]
    var salida: Salida
    var audio: AjustesAudio?         // nil = valores por defecto
}

extension ProyectoV1 {
    /// Un solo pedazo de 0 a la duración a ×1. Los zooms que coinciden con `zoomsAutomaticos` de esta grabación
    /// quedan "automático"; los demás, "tocado". Las transiciones son las de siempre (0,8 s y 0,5 s).
    /// El audio pasa entero a `audio.general`; `zoomAutomatico` sale del estilo.
    func migrada(eventos: Eventos) -> Proyecto {
        let automaticos = zoomsAutomaticos(clics: eventos.clics, duracion: eventos.duracion)
        let zoomsV2 = zooms.map { z -> BloqueZoom in
            var z = z
            let esAutomatico = automaticos.contains {
                $0.inicio == z.inicio && $0.fin == z.fin && $0.nivel == z.nivel && $0.modo == z.modo
            }
            z.origen = esAutomatico ? .automatico : .tocado
            z.transicion = BloqueZoom.transicionPorDefecto
            return z
        }
        let camaraV2 = camara.map { b -> BloqueCamara in
            var b = b; b.transicion = BloqueCamara.transicionPorDefecto; return b
        }
        var p = Proyecto(estilo: estilo,
                         contenido: [Pedazo(inicio: 0, fin: eventos.duracion)],
                         zooms: zoomsV2,
                         zoomAutomatico: estilo.zoomAutomatico,
                         camara: camaraV2,
                         salida: salida)
        p.audio.general = audio ?? AjustesAudio()
        return p
    }
}
