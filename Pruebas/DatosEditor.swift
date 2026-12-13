import Foundation

// Datos de prueba comunes del editor (3B). Cada prueba que los muta lo hace sobre su propia copia.

/// Contenido C de la tarea 2 de 3A: [(0,2) ×1, (2,4) cortado, (4,8) ×2, (8,10) ×1], duración 10.
let contenidoC = [Pedazo(inicio: 0, fin: 2), Pedazo(inicio: 2, fin: 4, cortado: true),
                  Pedazo(inicio: 4, fin: 8, velocidad: 2), Pedazo(inicio: 8, fin: 10)]
func mapaC() -> MapaTiempo { MapaTiempo(contenido: contenidoC, duracion: 10) }

/// Tres zooms tocados de nivel 2 (duración 125): (5,8 a 12), (30 a 36,5), (66,6 a 74).
let zoomsZ = [BloqueZoom(inicio: 5.8, fin: 12, nivel: 2, modo: .sigueMouse),
              BloqueZoom(inicio: 30, fin: 36.5, nivel: 2, modo: .sigueMouse),
              BloqueZoom(inicio: 66.6, fin: 74, nivel: 2, modo: .sigueMouse)]

/// Cámara de 0 a 125: (0,12) grande, (12,100) en la esquina inferior derecha, (100,125) oculta.
let camaraK = [BloqueCamara(inicio: 0, fin: 12, posicion: .grande),
               BloqueCamara(inicio: 12, fin: 100, posicion: .esquina(.inferiorDerecha)),
               BloqueCamara(inicio: 100, fin: 125, posicion: .oculta)]
