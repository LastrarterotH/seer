// Los estilos que el motor sabe tocar, en el orden en que Seer los muestra (diseño 3.1).

import Foundation

/// Un estilo del catálogo: lo que Seer necesita saber de él sin generar nada.
public struct EstiloCatalogo: Equatable {
    public let id: String, nombre: String, version: Int, duracionMinima: Double, descripcion: String
    /// Carpetas de `Recursos/Musica` que usa.
    public let instrumentos: [String]
}

public enum CatalogoMusica {
    /// Del más tranquilo al más enérgico (diseño 3.1 de la 1.3).
    public static let estilos: [EstiloCatalogo] = [
        EstiloCatalogo(id: "lofi", nombre: "Lo-fi tranquilo", version: 1, duracionMinima: 10,
                       descripcion: "Piano eléctrico, bajo y batería suave.",
                       instrumentos: ["rhodes", "vibrafono", "bajo", "bateria"]),
        EstiloCatalogo(id: "ambient", nombre: "Ambient luminoso", version: 1, duracionMinima: 10,
                       descripcion: "Cuerdas y piano sobre un fondo sostenido, sin batería.",
                       instrumentos: ["cuerdas", "piano"]),
        EstiloCatalogo(id: "cafe", nombre: "Jazz de café", version: 1, duracionMinima: 10,
                       descripcion: "Cuarteto de bossa nova suave: escobillas, bajo, piano eléctrico y vibráfono.",
                       instrumentos: ["rhodes", "vibrafono", "bajo", "bateria"]),
        EstiloCatalogo(id: "synthwave", nombre: "Synthwave retro", version: 1, duracionMinima: 10,
                       descripcion: "Pad de sierras, arpegio con eco y caja de ritmos, todo sintetizado.",
                       instrumentos: []),
        EstiloCatalogo(id: "steampunk", nombre: "Steampunk techno", version: 1, duracionMinima: 10,
                       descripcion: "Tictac de relojería, vapor, bombo, bajo de pistón y caja de música.",
                       instrumentos: []),
        EstiloCatalogo(id: "epico", nombre: "Épico electrónico", version: 1, duracionMinima: 10,
                       descripcion: "Arpegios, bajo pulsante y bombo firme, con aire de himno.",
                       instrumentos: []),
    ]
}
