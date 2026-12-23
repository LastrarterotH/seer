import AppKit
import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import CoreImage

/// Muestras dibujadas (decisión 10): cada estado construido en un PNG a 2x, con datos de ejemplo
/// copiados de la maqueta. Nunca toca preferencias ni grabaciones reales, ni llama a `refrescar()`;
/// las miniaturas se pintan en memoria.
@MainActor
enum Muestras {
    enum Falla: LocalizedError {
        case dibujo(String)
        var errorDescription: String? { if case .dibujo(let q) = self { return "No pude dibujar \(q)." }; return nil }
    }

    /// Escribe listo, listo-microfono (el recuadro del micrófono encendido), guardado (y guardado-mudo, la variante con el micrófono mudo, y guardado-no-se-movio, con el aviso de que no se pudo guardar donde se eligió, y guardando, mientras se mueve), exportando, rescatada, error,
    /// grabando, barra, ajustes, zona (el selector con una zona previa) y cuenta (la tarjeta con el marco),
    /// grabaciones (la ventana con cuatro, una exportándose, cada una con "Editar") y grabaciones-vacia, editor-inicial (la ventana del editor con la vista previa y la fila de atajos), editor-contenido y editor-rango (con su fila de ajustes), editor-chico, editor-chico-pedazo y editor-chico-rango (1100 × 720), editor-aviso y editor-atajos (la hoja del "?"), editor-estilos, editor-estilos-1280, editor-estilos-chico, estilos-cursor, estilos-cursor-formas, estilos-cursor-color, estilos-cursor-onda, editor-estilos-cursor-1280, cursores-lamina, estilos-lista, estilos-guardar, estilos-sin-guardar, editor-estilos-chico-lista, estilos-aviso, estilos-fondo-noche, estilos-fondo-favoritos, estilos-fondo-degradado, estilos-fondo-desde, estilos-fondo-color, estilos-fondo-imagen, estilos-fondo-quitar, estilos-camara y estilos-sin-camara (el panel de estilos) y editor-recorrido (la nota "Viendo…"), editor-exportar (la hoja de Exportar) y editor-exportar-monitor (con una grabación de un monitor sin Retina a 1440p: el aviso de que se agranda), editor-exportando (el botón al 45 %) y editor-otra-exportacion (el botón inactivo con su ayuda), y aviso (el aviso en vivo del micrófono mudo sobre el marco de la zona) y primer-uso (la bienvenida de permisos) y bienvenida y bienvenida-brillo (la ventana de bienvenida al abrir la app, sin y con el brillo a mitad de su recorrido), todos .png, en `carpeta` y devuelve sus rutas.
    /// El medidor va encendido y la cámara es una imagen pintada: nunca se abre el micrófono ni la cámara.
    static func dibujar(en carpeta: URL) throws -> [URL] {
        try FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        let modelo = modeloDeMuestra()
        var escritos: [URL] = []
        func panelEn(_ nombre: String) throws {
            escritos.append(try guardar(panel(modelo), en: carpeta.appendingPathComponent("\(nombre).png")))
        }
        func conTarjeta(_ t: TipoTarjeta, _ g: Grabacion?) -> Int {
            modelo.tarjetas = ColaTarjetas()
            return modelo.tarjetas.mostrar(t, carpeta: g?.carpeta, panelAbierto: true)
        }

        try panelEn("listo")

        // listo-microfono: "Probar" encendido con una onda de niveles fijos que sube y baja como una voz (nunca se abre el micrófono).
        modelo.probandoMicrofono = true
        for db in [-60.0, -48, -36, -22, -12, -30, -18, -8, -26, -40, -16, -6, -20, -34, -46, -28] { modelo.nivel.historial.agregar(db) }
        try panelEn("listo-microfono")
        modelo.probandoMicrofono = false
        modelo.nivel.historial.vaciar()

        // listo-audio: la lista de Audio de apps abierta. Todo el sistema apagado, Chrome y Spotify (cerrada) encendidos, dos apps apagadas.
        let conAudio = modeloDeMuestra()
        conAudio.apps = [Opcion(id: "com.google.Chrome", nombre: "Chrome"), Opcion(id: "com.apple.Safari", nombre: "Safari"),
                         Opcion(id: "com.apple.mail", nombre: "Mail")]
        conAudio.iconosApps["com.apple.Safari"] = glifoGlobo()      // Mail queda con la cajita sin imagen
        escritos.append(try guardar(panel(conAudio, audioAbierto: true), en: carpeta.appendingPathComponent("listo-audio.png")))

        // audio-1, audio-4 y audio-14: la fila cerrada de Audio de apps con 1, 4 y 14 apps (ícono y nombre, solo íconos, íconos y "+N").
        let nombresAudio = ["Chrome", "Spotify", "Calendar", "Claude", "Mail", "Notes", "Safari", "Slack", "Zoom", "Music",
                            "Messages", "Maps", "Photos", "Terminal"]
        for cuantas in [1, 4, 14] {
            let m = modeloDeMuestra()
            let ids = nombresAudio.prefix(cuantas).map { "muestra.\($0)" }
            m.preferencias.audio = .apps(ids)
            m.nombresApps = Dictionary(uniqueKeysWithValues: zip(ids, nombresAudio))
            m.iconosApps = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0 % 2 == 0 ? glifoGlobo() : glifoNota()) })
            m.apps = ids.enumerated().filter { $0.offset != 1 }.map { Opcion(id: $0.element, nombre: nombresAudio[$0.offset]) }   // la segunda, cerrada
            escritos.append(try guardar(panel(m), en: carpeta.appendingPathComponent("audio-\(cuantas).png")))
        }

        // #guardado, sin y con el micrófono mudo (la variante de la izquierda de la maqueta).
        let nueva = grabacion("Clase de álgebra", 0, 22, 41, 125, 1_800_000_000, .zona)
        modelo.miniaturas[nueva.carpeta.path] = miniDiapo()
        _ = conTarjeta(.lista(ResumenGrabacion(grabacion: nueva)), nueva)
        try panelEn("guardado")
        _ = conTarjeta(.lista(ResumenGrabacion(grabacion: nueva, silencio: .todo)), nueva)
        try panelEn("guardado-mudo")
        // guardado-no-se-movio: se eligió otra carpeta al terminar y no se pudo mover (decisión 5), con el micrófono mudo.
        _ = conTarjeta(.lista(ResumenGrabacion(grabacion: nueva, silencio: .todo, noSeGuardoAhi: true)), nueva)
        try panelEn("guardado-no-se-movio")
        // guardando: la tarjeta mientras el paquete se mueve a otro disco (decisión 5).
        _ = conTarjeta(.guardando(nombre: "Clase de álgebra"), nil)
        try panelEn("guardando")

        // #exportando: "Hoy, 22:15" al 68 %; la grabación de la tarjeta.
        let exportada = modelo.grabaciones[0]
        let id = conTarjeta(.exportando(nombre: fechaCorta(exportada.fecha, ahora: Date()), progreso: 0.68,
                                        restante: "Faltan unos 40 s", pausada: false), exportada)
        modelo.exportacion = Exportacion(carpeta: exportada.carpeta, progreso: 0.68, pausada: false, idTarjeta: id)
        try panelEn("exportando")
        modelo.exportacion = nil

        // #rescatada: la de "Ayer, 09:50" (0:14).
        let rescatada = modelo.grabaciones[2]
        _ = conTarjeta(.rescatada(ResumenGrabacion(grabacion: rescatada)), rescatada)
        try panelEn("rescatada")

        // #error: falta el permiso de pantalla.
        _ = conTarjeta(.errorAlEmpezar(.permisoPantalla, detalle: "Falta el permiso de grabación de pantalla.", ajustesAbiertos: false), nil)
        try panelEn("error")

        // Otra grabación (B) termina mientras A se exporta: su "Exportar" queda inactivo.
        modelo.tarjetas = ColaTarjetas()
        let idA = modelo.tarjetas.mostrar(.exportando(nombre: fechaCorta(exportada.fecha, ahora: Date()), progreso: 0.5,
                                                      restante: "Faltan unos 40 s", pausada: false), carpeta: exportada.carpeta, panelAbierto: true)
        modelo.exportacion = Exportacion(carpeta: exportada.carpeta, progreso: 0.5, pausada: false, idTarjeta: idA)
        modelo.tarjetas.mostrar(.lista(ResumenGrabacion(grabacion: nueva)), carpeta: nueva.carpeta, panelAbierto: true)
        try panelEn("guardado-ocupado")

        // Grabando B con A en pausa: el panel de grabación muestra la tarjeta de A.
        modelo.tarjetas.actualizar(id: idA, .exportando(nombre: fechaCorta(exportada.fecha, ahora: Date()), progreso: 0.5,
                                                        restante: nil, pausada: true))
        modelo.exportacion = Exportacion(carpeta: exportada.carpeta, progreso: 0.5, pausada: true, idTarjeta: idA)
        modelo.fase = .grabando
        modelo.segundos = 4 * 60 + 12
        try panelEn("grabando-exportando")

        modelo.tarjetas = ColaTarjetas()
        modelo.exportacion = nil
        try panelEn("grabando")
        escritos.append(try guardar(panel(modelo, preguntaDescartar: true), en: carpeta.appendingPathComponent("grabando-descartar.png")))

        escritos.append(try guardar(barra(), en: carpeta.appendingPathComponent("barra.png")))

        // #primer-uso: la bienvenida sobre el panel de una instalación nueva (Pantalla, micrófono y cámara en ninguno).
        escritos.append(try guardar(panel(modeloDeMuestra(primerUso: true)), en: carpeta.appendingPathComponent("primer-uso.png")))

        // bienvenida y bienvenida-brillo: la tarjeta con su sombra sobre transparente; la segunda con la banda a mitad del recorrido.
        for (nombre, brillo) in [("bienvenida", nil), ("bienvenida-brillo", Optional(0.5))] as [(String, Double?)] {
            let rb = ImageRenderer(content: VistaBienvenida(brillo: brillo))
            rb.scale = 2
            guard let imgBienvenida = rb.cgImage else { throw Falla.dibujo("la bienvenida") }
            escritos.append(try guardar(imgBienvenida, en: carpeta.appendingPathComponent("\(nombre).png")))
        }

        // grabaciones: la ventana con las cuatro de la maqueta, una "Rescatada" y la de "Hoy, 22:15" exportándose al 45 %;
        // grabaciones-vacia: sin ninguna.
        modelo.exportacion = Exportacion(carpeta: modelo.grabaciones[0].carpeta, progreso: 0.45, pausada: false, idTarjeta: 0)
        escritos.append(try guardar(ventanaGrabaciones(modelo), en: carpeta.appendingPathComponent("grabaciones.png")))
        modelo.exportacion = nil
        let sinGrabaciones = modeloDeMuestra(primerUso: true)
        escritos.append(try guardar(ventanaGrabaciones(sinGrabaciones), en: carpeta.appendingPathComponent("grabaciones-vacia.png")))

        // editor-inicial: la ventana del editor a 1440 × 900 pt, como claro-inicial.png de la maqueta del editor (las zonas
        // vacías las llenan las tareas siguientes); la vista previa es el Motor sobre una pantalla pintada, en 0:44,50.
        // editor-recorrido: el puntero recorre las barras en 0:31,50 con el cabezal en 0:29,00, como claro-hover.png.
        // editor-cuadros: cuadro por cuadro, 0,9 s a la vista centrados en 1:08,55 y el cabezal en 1:08,50, como claro-cuadros.png.
        escritos.append(try guardar(editor(), en: carpeta.appendingPathComponent("editor-inicial.png")))
        escritos.append(try guardar(editor(cabezal: 29, recorrido: 31.5), en: carpeta.appendingPathComponent("editor-recorrido.png")))
        escritos.append(try guardar(editor(cabezal: 68.5, visible: (centro: 68.55, segundos: 0.9)), en: carpeta.appendingPathComponent("editor-cuadros.png")))
        // editor-contenido: el pedazo ×2 de 48 a 62 elegido con el cabezal en 52, como claro-contenido.png (el cortado, la pastilla ×2).
        // editor-rango: un rango de 43,2 a 45,6 sobre Contenido con 14 s a la vista, como claro-rango.png (que lo marca en Voz).
        // editor-arrastre: el límite de 26 arrastrado a 31,5 pegado al clic, con 24 s a la vista, como claro-arrastre.png.
        escritos.append(try guardar(editor(cabezal: 52, seleccion: .pedazo(3)), en: carpeta.appendingPathComponent("editor-contenido.png")))
        // editor-cortes: la línea en el video final (Seer 1.2): el corte de 18 a 26 no ocupa lugar y su marca está elegida
        // (la fila muestra "Recuperar"), con 40 s a la vista para que se vean la marca, el ×2 de 48 a 62 y las ondas.
        escritos.append(try guardar(editor(cabezal: 26, visible: (centro: 30, segundos: 40), seleccion: .pedazo(1)),
                                    en: carpeta.appendingPathComponent("editor-cortes.png")))
        escritos.append(try guardar(editor(cabezal: 44, visible: (centro: 44.4, segundos: 14),
                                           rango: RangoMarcado(barra: .contenido, inicio: 43.2, fin: 45.6)),
                                    en: carpeta.appendingPathComponent("editor-rango.png")))
        escritos.append(try guardar(editor(cabezal: 29, visible: (centro: 31.5, segundos: 24), arrastre: (t: 31.5, texto: "0:31,50", detalle: "pegado a un clic")),
                                    en: carpeta.appendingPathComponent("editor-arrastre.png")))

        // editor-audio: los carriles de Audio con ondas y los tramos de la maqueta (la tos en silencio en 41,15 y las apps al 40 %), con
        // el tramo de voz elegido, el cabezal en 41,40, 9 s a la vista y Limpiar voz encendido al 70 %, como claro-audio.png.
        // editor-limpiando: lo mismo mientras calcula la voz limpia ("Limpiando 40 %" en el campo; la maqueta no lo tiene).
        // editor-rango-audio: un rango de 43,2 a 45,6 sobre Voz con 14 s a la vista, como claro-rango.png (su fila: Volumen,
        // Silenciar, Cortar el rango, Descartar).
        escritos.append(try guardar(editor(cabezal: 41.4, visible: (centro: 41.4, segundos: 9), seleccion: .tramo(.voz, 0), tramosAudio: true,
                                           limpiarVoz: true),
                                    en: carpeta.appendingPathComponent("editor-audio.png")))
        escritos.append(try guardar(editor(cabezal: 41.4, visible: (centro: 41.4, segundos: 9), seleccion: .tramo(.voz, 0), tramosAudio: true,
                                           limpiarVoz: true, limpiando: 0.4),
                                    en: carpeta.appendingPathComponent("editor-limpiando.png")))
        // editor-emparejar: Emparejar volumen encendido, con las ganancias medidas aplicadas a la onda; editor-midiendo: encendido
        // mientras mide (el rótulo dice "Midiendo…" en gris; la maqueta no lo tiene).
        escritos.append(try guardar(editor(cabezal: 41.4, visible: (centro: 41.4, segundos: 9), seleccion: .tramo(.voz, 0), tramosAudio: true,
                                           limpiarVoz: true, emparejar: true),
                                    en: carpeta.appendingPathComponent("editor-emparejar.png")))
        escritos.append(try guardar(editor(cabezal: 41.4, visible: (centro: 41.4, segundos: 9), seleccion: .tramo(.voz, 0), tramosAudio: true,
                                           limpiarVoz: true, emparejar: true, midiendo: true),
                                    en: carpeta.appendingPathComponent("editor-midiendo.png")))
        escritos.append(try guardar(editor(cabezal: 44, visible: (centro: 44.4, segundos: 14),
                                           rango: RangoMarcado(barra: .audio(.voz), inicio: 43.2, fin: 45.6), tramosAudio: true),
                                    en: carpeta.appendingPathComponent("editor-rango-audio.png")))

        // editor-zoom-activo: la barra Zoom con los cinco zooms y los clics de la maqueta y el cabezal en 33,2, como claro-zoom-activo.png
        // (más su cabecera con Automático y Nivel por defecto, que la maqueta no tiene). editor-arrastre-zoom: el borde final del zoom de
        // (30, 36,5) arrastrado a 34 y pegado al clic de 34, con la guía y la punta en acento.
        escritos.append(try guardar(editor(cabezal: 33.2, conZooms: true), en: carpeta.appendingPathComponent("editor-zoom-activo.png")))
        escritos.append(try guardar(editor(cabezal: 29, visible: (centro: 32, segundos: 24), conZooms: true,
                                           arrastreZoom: (t: 34, texto: "Termina 0:34,00", detalle: "pegado a un clic")),
                                    en: carpeta.appendingPathComponent("editor-arrastre-zoom.png")))

        // editor-zoom-fila: el zoom 3 (fijo, 1,5×) elegido con el cabezal en 69, con su fila de ajustes, contra claro-zoom.png.
        // editor-camara: la barra Cámara con sus tres bloques y el de (12, 100) elegido con el cabezal en 50, con su fila de
        // ajustes, contra oscuro-camara.png (la captura es oscura; los colores son los claros).
        escritos.append(try guardar(editor(cabezal: 69, seleccion: .zoom(2), conZooms: true),
                                    en: carpeta.appendingPathComponent("editor-zoom-fila.png")))
        // editor-zoom: el mismo zoom 3 con el cabezal en 70: el video sin acercar, el velo, el recuadro con sus asas y la pastilla
        // "1,5× fijo" (el Motor del reproductor se arma sin zooms con un zoom elegido, decisión 7), contra claro-zoom.png.
        escritos.append(try guardar(editor(cabezal: 70, seleccion: .zoom(2), conZooms: true),
                                    en: carpeta.appendingPathComponent("editor-zoom.png")))
        // editor-zoom-sigue: el zoom 2 (2×, sigue al mouse) con el cabezal en 33, donde el recuadro va con la pista del mouse.
        escritos.append(try guardar(editor(cabezal: 33, seleccion: .zoom(1), conZooms: true),
                                    en: carpeta.appendingPathComponent("editor-zoom-sigue.png")))
        escritos.append(try guardar(editor(cabezal: 50, seleccion: .camara(1), conCamara: true),
                                    en: carpeta.appendingPathComponent("editor-camara.png")))
        // editor-camara-arrastre: la cámara del bloque (12, 100) arrastrada a mitad de camino hacia la esquina superior izquierda
        // (silueta con filete blanco de 2 pt y relleno al 25 %, la forma y el tamaño de una esquina); el video no cambia hasta soltar.
        // Sin captura en la maqueta: se revisa contra el diseño 3.2.
        escritos.append(try guardar(editor(cabezal: 50, seleccion: .camara(1), conCamara: true, siluetaCamara: true),
                                    en: carpeta.appendingPathComponent("editor-camara-arrastre.png")))

        // editor-inicial, editor-contenido y editor-rango llevan su fila de ajustes (atajos, pedazo, rango), como claro-inicial,
        // claro-contenido y claro-rango. editor-chico: la ventana mínima de 1100 × 720 pt sin nada elegido, como chico-claro.png
        // (qué atajos se esconden y las alturas). editor-atajos: la hoja del "?" sobre la ventana, sin captura en la maqueta.
        escritos.append(try guardar(editor(ancho: 1100, alto: 720), en: carpeta.appendingPathComponent("editor-chico.png")))
        escritos.append(try guardar(editor(seleccion: .pedazo(3), ancho: 1100, alto: 720), en: carpeta.appendingPathComponent("editor-chico-pedazo.png")))
        escritos.append(try guardar(editor(cabezal: 44, visible: (centro: 44.4, segundos: 14),
                                           rango: RangoMarcado(barra: .contenido, inicio: 43.2, fin: 45.6), ancho: 1100, alto: 720),
                                    en: carpeta.appendingPathComponent("editor-chico-rango.png")))
        escritos.append(try guardar(editor(cabezal: 69, seleccion: .zoom(2), ancho: 1100, alto: 720, conZooms: true),
                                    en: carpeta.appendingPathComponent("editor-chico-zoom.png")))
        escritos.append(try guardar(editor(cabezal: 52, seleccion: .pedazo(3), aviso: .rangoVelocidad(2)), en: carpeta.appendingPathComponent("editor-aviso.png")))
        escritos.append(try guardar(editor(cabezal: 52, seleccion: .pedazo(3), aviso: .noSeGuardo), en: carpeta.appendingPathComponent("editor-aviso-guardado.png")))
        escritos.append(try guardar(editor(hojaAtajos: true), en: carpeta.appendingPathComponent("editor-atajos.png")))
        // El panel de estilos (tarea 6 de 4A): el editor con la pestaña Fondo, contra claro-fondo-degradado.png, y también a
        // 1280 × 800 (contra claro-1280x800.png) y a 1100 × 720, donde el panel tiene que caber sin dejar la vista previa
        // bajo 220 pt. estilos-cursor: solo el panel con la pestaña Cursor, contra claro-cursor.png. estilos-aviso: la
        // pestaña Fondo con un fondo de galería que no existe (el aviso arriba y el desenfoque encendido).
        escritos.append(try guardar(editor(), en: carpeta.appendingPathComponent("editor-estilos.png")))
        // editor-sin-fondo: el editor con "Como la grabación" y margen 0 sobre una pantalla de 16:10,4 (Esquinas y Sombra inactivas).
        escritos.append(try guardar(editor(sinFondo: true), en: carpeta.appendingPathComponent("editor-sin-fondo.png")))
        escritos.append(try guardar(editor(ancho: 1280, alto: 800), en: carpeta.appendingPathComponent("editor-estilos-1280.png")))
        escritos.append(try guardar(editor(ancho: 1100, alto: 720, pestana: .cursor), en: carpeta.appendingPathComponent("editor-estilos-chico.png")))
        // La pestaña Cursor (tarea 6 de 4B). estilos-cursor: Tecnomante con la espada, contra claro-cursor.png.
        // estilos-cursor-formas: Clásico con "Usar siempre el puntero" encendido (mano y texto apagados y la nota).
        // estilos-cursor-onda: Onda elegida, con el panel alto para ver todo hasta el pie (el recorte de la ventana lo hace
        // el desplazamiento, que un PNG no dibuja). editor-estilos-cursor-1280: la pestaña en la ventana de 1280 × 800.
        // cursores-lamina: los 31 dibujos a 3x sobre blanco y sobre #1C1C22.
        escritos.append(try guardar(panelEstilos(.cursor, cursor: { $0.nombre = "tecnomante"; $0.variante = "espada" }),
                                    en: carpeta.appendingPathComponent("estilos-cursor.png")))
        // estilos-cursor-1x: la misma pestaña como se ve en una pantalla sin Retina (un píxel por punto), para revisar con lupa
        // que los filetes y los íconos caen en píxeles enteros.
        escritos.append(try guardar(panelEstilos(.cursor, cursor: { $0.nombre = "tecnomante"; $0.variante = "espada" }, escala: 1),
                                    en: carpeta.appendingPathComponent("estilos-cursor-1x.png")))
        escritos.append(try guardar(panelEstilos(.cursor, cursor: { $0.siemprePuntero = true }),
                                    en: carpeta.appendingPathComponent("estilos-cursor-formas.png")))
        // estilos-cursor-color: la familia Color elegida (la última de la fila) queda a la vista en la fila de familias.
        escritos.append(try guardar(panelEstilos(.cursor, cursor: { $0.nombre = "color"; $0.variante = "rojo" }),
                                    en: carpeta.appendingPathComponent("estilos-cursor-color.png")))
        escritos.append(try guardar(panelEstilos(.cursor, altoPanel: 800, cursor: {
            $0.nombre = "tecnomante"; $0.variante = "espada"; $0.pulsoClic = true; $0.onda = true
        }), en: carpeta.appendingPathComponent("estilos-cursor-onda.png")))
        escritos.append(try guardar(editor(ancho: 1280, alto: 800, pestana: .cursor),
                                    en: carpeta.appendingPathComponent("editor-estilos-cursor-1280.png")))
        escritos.append(try guardar(laminaDeCursores(), en: carpeta.appendingPathComponent("cursores-lamina.png")))
        escritos.append(try guardar(panelEstilos(.fondo, fondo: .galeria(id: "muestra:no-existe")),
                                    en: carpeta.appendingPathComponent("estilos-aviso.png")))
        // La pestaña Estilos (tarea 9 de 4B). estilos-lista: contra claro-estilos.png; estilos-guardar: con el formulario
        // abierto; estilos-sin-guardar: un aspecto que no está en ningún estilo (se ve la ayuda); editor-estilos-chico-lista:
        // el editor a 1100 × 720 con la pestaña Estilos. estilos-destino (plan 5): como estilos-lista con la segunda tarjeta
        // marcada como destino de un arrastre (borde de acento).
        escritos.append(try guardar(panelEstilos(.estilos), en: carpeta.appendingPathComponent("estilos-lista.png")))
        escritos.append(try guardar(panelEstilos(.estilos, destinoEstilos: true), en: carpeta.appendingPathComponent("estilos-destino.png")))
        escritos.append(try guardar(panelEstilos(.estilos, altoPanel: 800, guardando: true), en: carpeta.appendingPathComponent("estilos-guardar.png")))
        escritos.append(try guardar(panelEstilos(.estilos, altoPanel: 800, cursor: { $0.nombre = "tecnomante"; $0.variante = "espada" }),
                                    en: carpeta.appendingPathComponent("estilos-sin-guardar.png")))
        escritos.append(try guardar(editor(ancho: 1100, alto: 720, pestana: .estilos),
                                    en: carpeta.appendingPathComponent("editor-estilos-chico-lista.png")))
        // La pestaña Música (música de fondo, tarea 10). musica-apagada: sin receta; musica-preparando: encendida y preparando
        // al 40 %; musica-lista: encendida con el volumen al 150 %; musica-seis-estilos: "Épico electrónico" resaltado (las seis filas y la fila de volumen); musica-falla: con falla; musica-video-corto: el interruptor
        // inactivo; musica-estilo-nuevo: una receta con un estilo que este programa no conoce.
        func receta(_ estilo: String = "lofi", volumen: Double = 1) -> MusicaProyecto {
            var r = MusicaProyecto(estilo: estilo, version: 1, semilla: 7)
            r.encendida = true
            r.volumen = volumen
            return r
        }
        escritos.append(try guardar(panelEstilos(.musica), en: carpeta.appendingPathComponent("musica-apagada.png")))
        escritos.append(try guardar(panelEstilos(.musica, musica: (receta(), .preparando(0.4))),
                                    en: carpeta.appendingPathComponent("musica-preparando.png")))
        escritos.append(try guardar(panelEstilos(.musica, musica: (receta(volumen: 1.5), .lista)),
                                    en: carpeta.appendingPathComponent("musica-lista.png")))
        escritos.append(try guardar(panelEstilos(.musica, musica: (receta("epico"), .lista)),
                                    en: carpeta.appendingPathComponent("musica-seis-estilos.png")))
        escritos.append(try guardar(panelEstilos(.musica, musica: (receta(), .fallo)),
                                    en: carpeta.appendingPathComponent("musica-falla.png")))
        escritos.append(try guardar(panelEstilos(.musica, musica: (nil, .videoCorto)),
                                    en: carpeta.appendingPathComponent("musica-video-corto.png")))
        escritos.append(try guardar(panelEstilos(.musica, musica: (receta("de-otra-version"), .estiloDesconocido)),
                                    en: carpeta.appendingPathComponent("musica-estilo-nuevo.png")))
        // La galería (tarea 7 de 4A): Noche con "noche:seer" elegido, contra claro-fondo-noche.png, y Favoritos con los tres
        // del comienzo y "aurora:indigo" elegido.
        escritos.append(try guardar(panelEstilos(.fondo, fondo: .galeria(id: "noche:seer")),
                                    en: carpeta.appendingPathComponent("estilos-fondo-noche.png")))
        escritos.append(try guardar(panelEstilos(.fondo, fondo: .galeria(id: "aurora:indigo"), categoria: .favoritos),
                                    en: carpeta.appendingPathComponent("estilos-fondo-favoritos.png")))
        // Degradado, Color e Imagen (tarea 8 de 4A). estilos-fondo-degradado: el de Seer en "Dos colores", contra
        // claro-fondo-degradado.png. estilos-fondo-desde: "Desde un color" con #5B3FD9, como la maqueta. estilos-fondo-color:
        // #1C1C22 con la ventana de 1280 × 800, contra claro-fondo-color-1280x800.png. estilos-fondo-imagen: dos últimas
        // usadas de prueba, la primera elegida, como la sección Imagen de la maqueta.
        escritos.append(try guardar(panelEstilos(.fondo, fondo: Estilo.porDefecto.fondo),
                                    en: carpeta.appendingPathComponent("estilos-fondo-degradado.png")))
        let baseMaqueta = RGBA(r: 0x5B/255.0, g: 0x3F/255.0, b: 0xD9/255.0, a: 1)
        let (desdeA, desdeB) = desdeColor(baseMaqueta)
        escritos.append(try guardar(panelEstilos(.fondo, fondo: .degradado(desdeA, desdeB, angulo: 135), base: baseMaqueta),
                                    en: carpeta.appendingPathComponent("estilos-fondo-desde.png")))
        escritos.append(try guardar(panelEstilos(.fondo, fondo: .color(SeccionColor.inicial), altoVentana: 800),
                                    en: carpeta.appendingPathComponent("estilos-fondo-color.png")))
        escritos.append(try guardar(try panelConImagenes(), en: carpeta.appendingPathComponent("estilos-fondo-imagen.png")))
        // estilos-fondo-quitar (plan 5): como estilos-fondo-imagen, con el "×" de quitar a la vista en la primera reciente.
        escritos.append(try guardar(try panelConImagenes(cruzALaVista: true),
                                    en: carpeta.appendingPathComponent("estilos-fondo-quitar.png")))
        // La pestaña Cámara (tarea 9 de 4A). estilos-camara: la cámara de la maqueta (Cuadrado, 22 %, 4 px, Rojo Seer,
        // sombra al 35 % y espejo), contra claro-camara.png. estilos-sin-camara: una grabación sin cámara.
        let camaraMaqueta = EstiloCamara(forma: .cuadrado, tamano: 0.22, borde: 4, espejo: true,
                                         colorBorde: bordesCamara[2].color, sombra: 0.35)
        escritos.append(try guardar(panelEstilos(.camara, camara: camaraMaqueta),
                                    en: carpeta.appendingPathComponent("estilos-camara.png")))
        escritos.append(try guardar(panelEstilos(.camara, sinCamara: true),
                                    en: carpeta.appendingPathComponent("estilos-sin-camara.png")))
        // editor-exportar: la hoja sobre el editor con 1:44, contra oscuro-exportar.png (la captura es oscura; los colores son los claros).
        // editor-exportando: el botón al 45 % con su "Cancelar" (decisión 18). editor-otra-exportacion: otra grabación exporta, el botón
        // queda inactivo y se dibuja la ayuda que el sistema muestra al pasar el puntero (decisión 26); ninguna tiene captura.
        escritos.append(try guardar(editor(hojaExportar: true), en: carpeta.appendingPathComponent("editor-exportar.png")))
        escritos.append(try guardar(editor(hojaExportar: true, monitor: true),
                                    en: carpeta.appendingPathComponent("editor-exportar-monitor.png")))
        // Con marcadores, la hoja trae la fila de capítulos para YouTube; con uno solo no alcanza y el botón queda inactivo.
        escritos.append(try guardar(editor(hojaExportar: true, marcadores: [33, 70, 104]),
                                    en: carpeta.appendingPathComponent("editor-exportar-capitulos.png")))
        escritos.append(try guardar(editor(hojaExportar: true, marcadores: [33]),
                                    en: carpeta.appendingPathComponent("editor-exportar-un-marcador.png")))
        escritos.append(try guardar(editor(exportando: 0.45), en: carpeta.appendingPathComponent("editor-exportando.png")))
        escritos.append(try guardar(editor(otraExportacion: true), en: carpeta.appendingPathComponent("editor-otra-exportacion.png")))

        // #ajustes: la ventana con los estados de permiso de la maqueta (nada se consulta al sistema).
        escritos.append(try guardar(ajustes(modelo), en: carpeta.appendingPathComponent("ajustes.png")))

        // El alto que pide el contenido de la ventana real de Ajustes, con y sin el aviso del atajo (vistas que nunca se muestran).
        func altoAjustes(_ aviso: String?) -> CGFloat {
            let e = EstadoAjustes()
            e.mensajeAtajo = aviso
            let v = NSHostingView(rootView: VistaAjustes(modelo: ModeloApp(preferencias: Preferencias(), guardarEn: nil), estado: e, acciones: AccionesAjustes()))
            v.frame = NSRect(x: 0, y: 0, width: 700, height: 100)
            v.layoutSubtreeIfNeeded()
            return v.fittingSize.height
        }
        print("Alto de Ajustes: sin aviso \(altoAjustes(nil)) pt, con aviso \(altoAjustes(Atajo.avisoDosTeclas)) pt")

        // ajustes-dos-teclas: el campo esperando y el aviso bajo la fila cuando se presionó una sola modificadora.
        escritos.append(try guardar(ajustes(modelo, dosTeclas: true), en: carpeta.appendingPathComponent("ajustes-dos-teclas.png")))

        // #zona y #cuenta: las piezas sobre la pantalla, a 2x sobre un gris liso de 1440 × 900.
        escritos.append(try guardar(selectorDeZona(), en: carpeta.appendingPathComponent("zona.png")))
        escritos.append(try guardar(cuentaRegresiva(), en: carpeta.appendingPathComponent("cuenta.png")))
        escritos.append(try guardar(avisoEnVivo(), en: carpeta.appendingPathComponent("aviso.png")))
        // aviso-ventana-*: el contenido de la VentanaAviso real al tamaño exacto que tendría la ventana (nunca se muestra).
        let ventanaAviso = VentanaAviso(nivel: NivelVivo())
        for (nombre, aviso) in [("microfono", AvisoEnVivo.microfonoMudo(segundos: 21, nombre: "MacBook Air", puedeCambiar: false)),
                                ("camara", .camaraDesconectada), ("disco", .pocoEspacio),
                                ("microfono-no-guarda", .microfonoSinGuardar)] {
            guard let img = ventanaAviso.imagenDeMuestra(aviso) else { throw Falla.dibujo("la ventana del aviso") }
            escritos.append(try guardar(img, en: carpeta.appendingPathComponent("aviso-ventana-\(nombre).png")))
        }
        return escritos
    }

    /// Una grabación de la maqueta (`REC`): día relativo a hoy (0 hoy, -1 ayer), hora y minuto.
    private static func grabacion(_ nombre: String, _ dia: Int, _ h: Int, _ min: Int, _ duracion: Double, _ bytes: Int64,
                                  _ tipo: TipoFuente, rescatada: Bool = false) -> Grabacion {
        let cal = Calendar.current
        let hoy = cal.startOfDay(for: Date())
        let fecha = cal.date(byAdding: DateComponents(day: dia, hour: h, minute: min), to: hoy) ?? hoy
        return Grabacion(carpeta: URL(fileURLWithPath: "/muestra/\(nombre).seer"), fecha: fecha, duracion: duracion, bytes: bytes,
                         tipo: tipo, rescatada: rescatada)
    }

    // MARK: Datos de la maqueta

    /// `primerUso`: una instalación nueva, con la bienvenida: Pantalla, sin micrófono ni cámara y sin grabaciones.
    private static func modeloDeMuestra(primerUso: Bool = false) -> ModeloApp {
        var p = Preferencias()
        p.primerUsoVisto = !primerUso
        p.fuente = .zona
        // Pantalla de 1440 × 932 pt a 2x: la zona de 640 × 360 pt da "Zona 1280 × 720", en el lugar de la silueta de la maqueta.
        p.zona = CGRect(x: 288, y: 932 - 289 - 360, width: 640, height: 360)
        p.microfono = .id("macbook")
        p.camara = .id("facetime")
        p.camaraEspejo = true
        p.audio = .apps(["com.google.Chrome", "com.spotify.client"])
        if primerUso { p.fuente = .pantalla; p.microfono = .ninguno; p.camara = .ninguno; p.audio = .ninguno }

        let m = ModeloApp(preferencias: p, guardarEn: nil)
        m.entradasVivas = false                 // las muestras no encienden el micrófono ni la cámara
        m.nivel.db = -27                        // 6 de 12 segmentos, como el 55 % de `.medidor b` en la maqueta
        m.camaraPintada = miniCamara()          // solo se ve si una muestra pone camaraALaVista = true
        m.permisoCamara = .permitido            // sin esto el recuadro no ofrece "Ver"
        m.pantallas = [PantallaPanel(nombre: "Pantalla integrada", marco: CGRect(x: 0, y: 0, width: 1440, height: 932), escala: 2)]
        m.marcoIcono = CGRect(x: 1186, y: 908, width: 32, height: 24)
        m.microfonos = [Opcion(id: "macbook", nombre: "MacBook Air Microphone")]
        m.camaras = [Opcion(id: "facetime", nombre: "FaceTime HD Camera")]
        m.apps = [Opcion(id: "com.google.Chrome", nombre: "Chrome")]               // Spotify está cerrada
        m.nombresApps = ["com.google.Chrome": "Chrome", "com.spotify.client": "Spotify"]
        m.iconosApps = ["com.google.Chrome": glifoGlobo(), "com.spotify.client": glifoNota()]
        m.bytesLibres = 41_000_000_000

        // REC.a, REC.b, REC.c y REC.d de la maqueta: cada estado muestra tres, sin la de su tarjeta.
        m.grabaciones = [
            grabacion("a", 0, 22, 15, 83, 1_200_000_000, .zona),
            grabacion("b", 0, 18, 40, 408, 5_300_000_000, .ventana),
            grabacion("c", -1, 9, 50, 14, 180_000_000, .pantalla, rescatada: true),
            grabacion("d", -1, 8, 12, 750, 9_600_000_000, .pantalla),
        ]
        m.miniaturas = ["/muestra/a": miniDiapo(), "/muestra/b": miniVentana(), "/muestra/c": miniPantalla(), "/muestra/d": miniCodigo()]
        if primerUso { m.grabaciones = []; m.miniaturas = [:] }
        return m
    }

    /// Las fotos de `--fotografiar`: las piezas que se ven a diario, cada una en una ventana de verdad (ver `Fotografo`).
    /// Mismos datos de ejemplo que las muestras; nada se lee de las grabaciones ni de las preferencias.
    static func fotografiar(en carpeta: URL) throws -> [URL] {
        try FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        var escritos: [URL] = []
        func foto(_ nombre: String, _ imagen: CGImage) throws {
            escritos.append(try guardar(imagen, en: carpeta.appendingPathComponent("\(nombre).png")))
        }
        let modelo = modeloDeMuestra()
        try foto("panel-listo", panel(modelo))
        try foto("panel-audio", panel(modelo, audioAbierto: true))
        // Con una versión más nueva publicada (de ejemplo): la línea sobre el pie.
        modelo.preferencias.versionPublicada = "9.0"
        modelo.preferencias.paginaVersionPublicada = "https://github.com/LastrarterotH/seer/releases/tag/v9.0"
        try foto("panel-version-nueva", panel(modelo))
        modelo.preferencias.versionPublicada = nil
        modelo.preferencias.paginaVersionPublicada = nil
        let nueva = grabacion("Clase de álgebra", 0, 22, 41, 125, 1_800_000_000, .zona)
        modelo.miniaturas[nueva.carpeta.path] = miniDiapo()
        modelo.tarjetas = ColaTarjetas()
        modelo.tarjetas.mostrar(.lista(ResumenGrabacion(grabacion: nueva)), carpeta: nueva.carpeta, panelAbierto: true)
        try foto("panel-guardado", panel(modelo))
        modelo.tarjetas = ColaTarjetas()
        modelo.fase = .grabando
        modelo.segundos = 4 * 60 + 12
        try foto("panel-grabando", panel(modelo))
        modelo.fase = .inactiva
        try foto("grabaciones", ventanaGrabaciones(modelo))
        try foto("ajustes", ajustes(modelo))

        try foto("estilos-fondo", panelEstilos(.fondo, fondo: Estilo.porDefecto.fondo))
        try foto("estilos-fondo-color", panelEstilos(.fondo, fondo: .color(SeccionColor.inicial)))
        try foto("estilos-fondo-degradado", panelEstilos(.fondo, fondo: .degradado(RGBA(r: 0.2, g: 0.3, b: 0.9, a: 1), RGBA(r: 0.9, g: 0.3, b: 0.5, a: 1), angulo: 135)))
        try foto("estilos-fondo-imagen", panelEstilos(.fondo, fondo: .imagen(ruta: "/muestra/no-existe.jpg")))
        try foto("estilos-cursor", panelEstilos(.cursor, cursor: { $0.nombre = "tecnomante"; $0.variante = "espada" }))
        try foto("estilos-cursor-clasico", panelEstilos(.cursor, altoPanel: 800, cursor: { $0.pulsoClic = true; $0.onda = true }))
        try foto("estilos-camara", panelEstilos(.camara))
        try foto("estilos-lista", panelEstilos(.estilos))
        try foto("estilos-guardar", panelEstilos(.estilos, altoPanel: 800, guardando: true))
        try foto("estilos-musica", panelEstilos(.musica))

        try foto("editor", editor())
        try foto("editor-cursor-1280", editor(ancho: 1280, alto: 800, pestana: .cursor))
        try foto("editor-zoom", editor(seleccion: .zoom(1), conZooms: true))
        try foto("editor-camara", editor(conCamara: true))
        try foto("editor-exportar", editor(hojaExportar: true, monitor: true))
        return escritos
    }

    // MARK: Render

    /// Con un fotógrafo puesto (`--fotografiar`), cada pieza de SwiftUI se abre en una ventana de verdad y lo que se guarda es
    /// la foto de esa ventana sola, a la escala de la pantalla; sin él, la dibuja `ImageRenderer`, al doble.
    static var fotografo: ((AnyView) -> CGImage?)?

    /// La escala de las piezas de AppKit que van dentro de una muestra (la línea de tiempo y la vista previa).
    private static var escalaPiezas: CGFloat { fotografo == nil ? 2 : (NSScreen.screens.first?.backingScaleFactor ?? 1) }

    private static func sacar<V: View>(_ vista: V, escala: CGFloat = 2) -> CGImage? {
        if let fotografo { return fotografo(AnyView(vista)) }
        let r = ImageRenderer(content: vista)
        r.scale = escala
        return r.cgImage
    }

    private static func panel(_ m: ModeloApp, audioAbierto: Bool = false, preguntaDescartar: Bool = false) throws -> CGImage {
        let medidas = MedidasPanel(altoMaximo: 2000)
        medidas.audioAbiertoAlInicio = audioAbierto
        medidas.preguntaDescartar = preguntaDescartar
        guard let img = sacar(VistaPanel(modelo: m, medidas: medidas)) else { throw Falla.dibujo("el panel") }
        return img
    }

    /// La ventana Grabaciones a 520 × 600 pt, con su barra de título dibujada a mano (como `ajustes`).
    private static func ventanaGrabaciones(_ m: ModeloApp) throws -> CGImage {
        guard let img = sacar(VistaGrabaciones(modelo: m, sinDesplazamiento: true).frame(width: 520, height: 600).clipShape(RoundedRectangle(cornerRadius: 12)))
        else { throw Falla.dibujo("la ventana Grabaciones") }
        return img
    }

    /// La ventana del editor con los datos de la maqueta (`S.cont`): "Hoy, 22:41 · Zona · 2:05", 2:05 grabados, 1:44 de
    /// video final, el cabezal en 0:44,50, todo a la vista y el imán encendido. Nada se lee del disco ni se guarda.
    private static func editor(cabezal: Double = 44.5, recorrido: Double? = nil,
                               visible: (centro: Double, segundos: Double)? = nil, seleccion: Seleccion? = nil,
                               rango: RangoMarcado? = nil, arrastre: (t: Double, texto: String, detalle: String)? = nil,
                               ancho: CGFloat = 1440, alto: CGFloat = 900, hojaAtajos: Bool = false, aviso: AvisoEditor? = nil,
                               hojaExportar: Bool = false, exportando: Double? = nil, otraExportacion: Bool = false,
                               conZooms: Bool = false, conCamara: Bool = false, arrastreZoom: (t: Double, texto: String, detalle: String)? = nil,
                               siluetaCamara: Bool = false, tramosAudio: Bool = false, limpiarVoz: Bool = false,
                               limpiando: Double? = nil, emparejar: Bool = false, midiendo: Bool = false,
                               pestana: PestanaEstilo = .fondo, estilos: EstilosGuardados? = nil,
                               sinFondo: Bool = false, monitor: Bool = false, marcadores: [Double] = []) throws -> CGImage {
        let g = grabacion("Clase de álgebra", 0, 22, 41, 125, 1_800_000_000, .zona)
        // Con zooms: los clics y los cinco zooms de la maqueta (`RUTA` y `S.zoom`), con el cuarto en modo fijo.
        let clics = conZooms ? [(7.2, 118.0, 172.0), (9.8, 445, 246), (31.5, 1250, 127), (34, 1150, 244), (52, 1130, 566),
                                (68.5, 1235, 813), (70.2, 700, 372), (86, 520, 724), (88.4, 1060, 724), (110.5, 388, 420),
                                (113, 980, 250)].map { Clic(t: $0.0, x: $0.1, y: $0.2, boton: .izquierdo, baja: true) } : []
        // sinFondo: una pantalla de 16:10,4 (la del MacBook Air), con "Como la grabación" y margen 0: sin fondo en el cuadro.
        // monitor: una ventana de un monitor externo sin Retina (1630 × 850 píxeles, escala 1).
        var eventos = Eventos(anchoPixeles: monitor ? 1630 : 2560, altoPixeles: monitor ? 850 : sinFondo ? 1664 : 1440,
                              escala: monitor ? 1 : 2, duracion: 125, pantallaInicio: 0, camaraInicio: 0,
                              fuente: "zona", muestras: [MuestraMouse(t: 0, x: 980, y: 300, forma: .flecha)], clics: clics)
        // Con voz y apps grabadas: los dos carriles de Audio, con las ondas pintadas de `picosDeMuestra`.
        eventos.microfonoInicio = 0
        eventos.appsInicio = 0
        if !marcadores.isEmpty { eventos.marcadores = marcadores.enumerated().map { Marcador(id: $0 + 1, t: $1) } }
        var proyecto = Proyecto.inicial(eventos: eventos)
        if monitor {                               // un monitor externo sin Retina: "Como la grabación" al 100 %; la hoja abre en Original, al doble
            proyecto.estilo.proporcion = .grabacion
            proyecto.estilo.margen = 0
        }
        if tramosAudio {                           // los de la maqueta (`S.voz` y `S.apps`): la tos en silencio y las apps al 40 %
            proyecto.audio.voz = [TramoAudio(inicio: 41.15, fin: 41.85, volumen: 0)]
            proyecto.audio.apps = [TramoAudio(inicio: 20, fin: 60, volumen: 0.4)]
        }
        if sinFondo { proyecto.estilo.proporcion = .grabacion; proyecto.estilo.margen = 0 }
        proyecto.audio.limpiarVoz = limpiarVoz
        proyecto.audio.emparejarVolumen = emparejar
        if emparejar && !midiendo {                // lo que mediría: la voz de la primera parte sube y la de la segunda baja
            proyecto.audio.gananciasVoz = [GananciaVoz(inicio: 0, fin: 60, ganancia: 1.8), GananciaVoz(inicio: 60, fin: 125, ganancia: 0.7)]
        }
        if conZooms {
            proyecto.zooms = [BloqueZoom(inicio: 5.8, fin: 12, nivel: 2, modo: .sigueMouse, transicion: 0.6),
                              BloqueZoom(inicio: 30, fin: 36.5, nivel: 2, modo: .sigueMouse, transicion: 0.6),
                              BloqueZoom(inicio: 66.6, fin: 74, nivel: 1.5, modo: .fijo(centro: CGPoint(x: 0.64, y: 0.6)), transicion: 0.6),
                              BloqueZoom(inicio: 84.5, fin: 90.5, nivel: 2, modo: .sigueMouse, transicion: 0.6),
                              BloqueZoom(inicio: 109, fin: 115.5, nivel: 2, modo: .sigueMouse, transicion: 0.6)]
            if let a = arrastreZoom { proyecto.zooms[1].fin = a.t }
        }
        if conCamara {                             // la cámara de la maqueta: (0, 12) grande, (12, 100) en la esquina, (100, 125) oculta
            proyecto.camara = [BloqueCamara(inicio: 0, fin: 12, posicion: .grande),
                               BloqueCamara(inicio: 12, fin: 100, posicion: .esquina(.inferiorDerecha)),
                               BloqueCamara(inicio: 100, fin: 125, posicion: .oculta)]
        }
        proyecto.contenido = [Pedazo(inicio: 0, fin: 18), Pedazo(inicio: 18, fin: 26, cortado: true), Pedazo(inicio: 26, fin: 48),
                              Pedazo(inicio: 48, fin: 62, velocidad: 2), Pedazo(inicio: 62, fin: 95),
                              Pedazo(inicio: 95, fin: 103, velocidad: 4), Pedazo(inicio: 103, fin: 125)]
        if let a = arrastre {                      // el límite entre el cortado y el siguiente, arrastrado hasta `a.t`
            proyecto.contenido[1].fin = a.t
            proyecto.contenido[2].inicio = a.t
        }
        let carga = CargaEditor()
        carga.titulo = tituloEditor(g, ahora: Date())
        let app = modeloDeMuestra()
        if let p = exportando { app.exportacion = Exportacion(carpeta: g.carpeta, progreso: p, pausada: false, idTarjeta: 1) }
        if otraExportacion {
            app.exportacion = Exportacion(carpeta: URL(fileURLWithPath: "/muestra/otra"), progreso: 0.3, pausada: false, idTarjeta: 1)
        }
        let m = ModeloEditor(ubicacion: UbicacionPaquete(fija: g.carpeta), eventos: eventos, proyecto: proyecto, grabacion: g, fps: 60,
                             app: app, guardar: nil)
        m.cabezal = cabezal
        m.recorrido = recorrido
        m.seleccion = arrastreZoom == nil ? seleccion : .zoom(1)
        m.rango = rango
        m.arrastre = arrastre?.t ?? arrastreZoom?.t
        m.hojaAtajos = hojaAtajos
        m.limpiando = limpiando
        m.midiendoVoz = midiendo
        m.pestanaEstilo = pestana
        if let aviso { m.avisar(aviso) }
        carga.modelo = m
        // La línea de tiempo es de AppKit: se dibuja aparte, antes que el resto, porque fija el ancho de la vista que lee el transporte.
        let linea = LineaTiempo(modelo: m, barras: barrasDeLaVentana(
            m, miniaturas: .pintadas { cuadro, fps in miniaturaDeMuestra(t: Double(cuadro) / Double(fps)) },
            carriles: [.voz, .apps], ondas: .pintadas { picosDeMuestra($0) }))
        linea.frame = NSRect(x: 0, y: 0, width: ancho, height: MedidasEditor.lineaDeTiempo)
        if let v = visible {
            m.vista.ancho = Double(ancho - MedidasEditor.cabeceras)
            m.vista.pps = (m.vista.ancho - 2 * VistaLinea.margen) / v.segundos
            m.vista.t0 = m.vista.aFinal(v.centro) - v.segundos / 2      // `centro` es de la grabación; `t0`, del video final
        }
        if let a = arrastre ?? arrastreZoom {      // la guía del imán y la punta de un arrastre pegado
            linea.mostrarGuia(en: a.t)
            linea.mostrarPunta(en: a.t, texto: a.texto, detalle: a.detalle, arrastre: true)
        }
        guard let lineaDibujada = linea.instantanea(escala: escalaPiezas) else { throw Falla.dibujo("la línea de tiempo") }
        let previa = try previaDibujada(m, en: arrastre?.t ?? arrastreZoom?.t ?? recorrido ?? cabezal, ancho: ancho, alto: alto, siluetaCamara: siluetaCamara)
        var sobrepuesta: AnyView? = nil
        if hojaExportar { sobrepuesta = AnyView(hojaDeMuestra(m)) }
        if otraExportacion, let motivo = m.motivoSinExportar { sobrepuesta = AnyView(ayudaDeMuestra(texto(motivo))) }
        let lista = try estilos ?? estilosDeMuestra()
        guard let img = sacar(VistaEditor(carga: carga, exportar: {}, biblioteca: bibliotecaDeMuestra,
                                          estilos: lista, semaforoDibujado: true, previaDibujada: previa,
                                          lineaDibujada: lineaDibujada, sobrepuesta: sobrepuesta)
            .frame(width: ancho, height: alto))
        else { throw Falla.dibujo("el editor") }
        return img
    }

    /// Los estilos de las muestras (los de la maqueta): "Predeterminado" (en uso y marcado), "Clases" y "LinkedIn", en una
    /// carpeta temporal que se borra al terminar (la biblioteca queda en memoria). Nunca se nombra `EstilosGuardados.compartidos`.
    private static func estilosDeMuestra() throws -> EstilosGuardados {
        let carpeta = FileManager.default.temporaryDirectory.appendingPathComponent("seer-muestras-estilos-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: carpeta) }
        let lista = EstilosGuardados(carpeta: carpeta)
        var clases = Estilo.porDefecto
        clases.fondo = .galeria(id: "aurora:lavanda")
        clases.margen = 0.10; clases.radioEsquinas = 18; clases.sombraPorcentaje = 35
        clases.cursor.nombre = "aula"; clases.cursor.variante = "lapiz"; clases.cursor.tamano = 1.8
        clases.cursor.pulsoClic = true; clases.cursor.onda = true
        clases.camara.forma = .cuadrado; clases.camara.tamano = 0.24; clases.camara.borde = 6
        var linkedin = Estilo.porDefecto
        linkedin.fondo = .galeria(id: "ondas:oceano")
        linkedin.margen = 0.07; linkedin.radioEsquinas = 10; linkedin.sombraPorcentaje = 50
        linkedin.cursor.tamano = 1.6; linkedin.cursor.suavizado = 0.45
        linkedin.camara.tamano = 0.26; linkedin.camara.borde = 3
        try lista.guardar(clases, nombre: "Clases")
        try lista.guardar(linkedin, nombre: "LinkedIn")
        return lista
    }

    /// Los favoritos de las muestras: una biblioteca de una carpeta temporal que no existe, así que empieza con los favoritos
    /// iniciales. Nunca se nombra `BibliotecaFondos.compartida`, que crearía la carpeta de soporte real.
    private static let bibliotecaDeMuestra = BibliotecaFondos(carpeta: FileManager.default.temporaryDirectory
        .appendingPathComponent("seer-muestras-\(UUID().uuidString)", isDirectory: true))

    /// La sección Imagen con dos últimas usadas de prueba (las de la maqueta: dos fondos de la galería guardados como
    /// archivos en una carpeta temporal) y la primera de fondo. La carpeta se borra al terminar.
    private static func panelConImagenes(cruzALaVista: Bool = false) throws -> CGImage {
        let carpeta = FileManager.default.temporaryDirectory
            .appendingPathComponent("seer-muestras-imagen-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: carpeta) }
        let biblioteca = BibliotecaFondos(carpeta: carpeta.appendingPathComponent("Soporte", isDirectory: true))
        var elegida: ImagenReciente?
        // La más antigua primero: importar pone la nueva al comienzo.
        for (nombre, id, tipo) in [("escritorio-casa.jpg", "ondas:bosque", UTType.jpeg),
                                   ("portada-curso.png", "aurora:citrico", UTType.png)] {
            guard let img = FondoMotor.base(.galeria(id: id), lienzo: CGSize(width: 640, height: 400), carpeta: carpeta)
            else { throw Falla.dibujo(nombre) }
            elegida = try biblioteca.importar(try guardar(img, en: carpeta.appendingPathComponent(nombre), tipo: tipo))
        }
        guard let elegida else { throw Falla.dibujo("las últimas usadas") }
        return try panelEstilos(.fondo, fondo: .imagen(ruta: elegida.ruta), biblioteca: biblioteca, cruzEnLaPrimera: cruzALaVista)
    }

    /// Solo el panel de estilos, de 312 × 481 pt (su alto en la ventana de 1440 × 900; `altoVentana` da otro), con un
    /// proyecto recién grabado y la pestaña pedida. `base` dibuja "Desde un color" y `biblioteca`, otras últimas usadas;
    /// `camara` da otro aspecto de la cámara y `sinCamara`, una grabación sin cámara.
    /// Nada se lee del disco salvo lo que `FondoMotor.disponible` mira para el fondo y las miniaturas de las imágenes.
    private static func panelEstilos(_ pestana: PestanaEstilo, fondo: Fondo? = nil, categoria: CategoriaGaleria? = nil,
                                     altoVentana: CGFloat = 900, base: RGBA? = nil, biblioteca: BibliotecaFondos? = nil,
                                     camara: EstiloCamara? = nil, sinCamara: Bool = false, altoPanel: CGFloat? = nil,
                                     cursor: ((inout EstiloCursor) -> Void)? = nil, estilos: EstilosGuardados? = nil,
                                     guardando: Bool = false, destinoEstilos: Bool = false,
                                     cruzEnLaPrimera: Bool = false,
                                     musica: (receta: MusicaProyecto?, estado: EstadoMusica)? = nil,
                                     escala: CGFloat = 2) throws -> CGImage {
        let g = grabacion("Clase de álgebra", 0, 22, 41, 125, 1_800_000_000, .zona)
        let eventos = Eventos(anchoPixeles: 2560, altoPixeles: 1440, escala: 2, duracion: 125, pantallaInicio: 0,
                              camaraInicio: sinCamara ? nil : 0,
                              fuente: "zona", muestras: [MuestraMouse(t: 0, x: 980, y: 300, forma: .flecha)], clics: [])
        var proyecto = Proyecto.inicial(eventos: eventos)
        if let fondo { proyecto.estilo.fondo = fondo }
        if let camara { proyecto.estilo.camara = camara }
        if let cursor { cursor(&proyecto.estilo.cursor) }
        if let musica { proyecto.audio.musica = musica.receta }
        let m = ModeloEditor(ubicacion: UbicacionPaquete(fija: g.carpeta), eventos: eventos, proyecto: proyecto, grabacion: g, fps: 60,
                             app: nil, guardar: nil)
        m.pestanaEstilo = pestana
        if let musica { m.musica = musica.estado }
        let lista = try estilos ?? estilosDeMuestra()
        let destino = destinoEstilos ? lista.estilos[1].id : nil
        let alto = altoPanel ?? altoVentana - MedidasEditor.barraTitulo - MedidasEditor.lineaDeTiempo - MedidasEditor.ajustes
        // En la foto van los controles de verdad (campos, listas con desplazamiento), como en la ventana del editor.
        let vista = PanelEstilos(modelo: m, biblioteca: biblioteca ?? bibliotecaDeMuestra, estilos: lista, dibujada: fotografo == nil,
                                 categoriaGaleria: categoria, baseDesdeUnColor: base,
                                 formularioAbierto: guardando, estiloDestino: destino,
                                 cruzEnLaPrimera: cruzEnLaPrimera)
            .frame(width: MedidasEditor.panel, height: alto)
            .environment(\.colorScheme, .light)
        guard let img = sacar(vista, escala: escala) else { throw Falla.dibujo("el panel de estilos") }
        return img
    }

    /// Los 31 dibujos de cursor a 3x, una fila por familia, sobre blanco (arriba) y sobre #1C1C22 (abajo), para compararlos a ojo
    /// con `cursores-claro.png`, `cursores-oscuro.png` y `cursores-sistema.png` de la maqueta.
    private static func laminaDeCursores() throws -> CGImage {
        let celda = 112, margen = 16, ancho = 6 * celda + 2 * margen, filaAlto = celda
        let filas = CatalogoCursores.familias.count
        let bloque = filas * filaAlto + 2 * margen
        guard let ctx = CGContext(data: nil, width: ancho, height: bloque * 2, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw Falla.dibujo("la lámina de cursores") }
        for (i, fondo) in [UInt32(0xFFFFFF), 0x1C1C22].enumerated() {
            let y0 = (1 - i) * bloque                         // arriba el blanco; el origen del contexto está abajo
            ctx.setFillColor(color(fondo))
            ctx.fill(CGRect(x: 0, y: y0, width: ancho, height: bloque))
            for (f, familia) in CatalogoCursores.familias.enumerated() {
                for (c, d) in familia.dibujos.enumerated() {
                    let x = margen + c * celda
                    let y = y0 + bloque - margen - (f + 1) * filaAlto
                    ctx.draw(ArteCursor.icono(d, ladoPixeles: 96), in: CGRect(x: x + 8, y: y + 8, width: 96, height: 96))
                }
            }
        }
        guard let img = ctx.makeImage() else { throw Falla.dibujo("la lámina de cursores") }
        return img
    }

    /// La hoja de Exportar sobre el editor como en la maqueta (`.hoja-fondo` y `.hoja`): el velo, y la hoja pegada a la barra,
    /// con las esquinas de arriba rectas y las de abajo de 12 pt.
    private static func hojaDeMuestra(_ m: ModeloEditor) -> some View {
        ZStack(alignment: .top) {
            Color(red: 10 / 255, green: 10 / 255, blue: 14 / 255).opacity(0.22)
            HojaExportar(modelo: m, alCancelar: {}, alExportar: { _ in })
                .background {
                    UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12)
                        .fill(PaletaEditor.ventana.color)
                        .shadow(color: .black.opacity(0.28), radius: 30, y: 24)
                }
                .overlay(UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12)
                    .strokeBorder(Color.black.opacity(0.2), lineWidth: 0.5))
        }
        .padding(.top, MedidasEditor.barraTitulo)
    }

    /// La ayuda del sistema bajo el botón Exportar (en la ventana real es `.help`, que un PNG no muestra).
    private static func ayudaDeMuestra(_ texto: String) -> some View {
        VStack {
            Text(texto)
                .font(.system(size: 11))
                .foregroundStyle(PaletaEditor.texto.color)
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 4).fill(PaletaEditor.ventana.color))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.black.opacity(0.25), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.15), radius: 3, y: 1)
                .padding(.top, MedidasEditor.barraTitulo - 6)
                .padding(.trailing, 14)
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    /// La `PreviaEditor` de la ventana de 1440 × 900 con el cuadro quieto que arma el `Motor` en `t` al tamaño de la escena
    /// (decisión 24), sobre la pantalla y la cámara pintadas, y la nota "Viendo…" si hay recorrido.
    private static func previaDibujada(_ m: ModeloEditor, en t: Double, ancho: CGFloat, alto: CGFloat, siluetaCamara: Bool = false) throws -> CGImage {
        let zona = CGSize(width: ancho - MedidasEditor.panel, height: alto - MedidasEditor.barraTitulo - MedidasEditor.transporte
                          - MedidasEditor.lineaDeTiempo - MedidasEditor.ajustes)
        let v = PreviaEditor(frame: NSRect(origin: .zero, size: zona))
        let lienzo = lienzoSalida(m.proyecto.salida, proporcion: m.proyecto.estilo.proporcion, grabacion: m.eventos.tamanoPuntos)
        v.aspecto = Double(lienzo.width) / Double(lienzo.height)
        v.proporcion = m.proyecto.estilo.proporcion
        v.grabacion = m.eventos.tamanoPuntos
        let escena = escenaCalzada(zona: zona, aspecto: v.aspecto, escala: escalaPiezas, proporcion: v.proporcion, grabacion: v.grabacion)
        let tam = tamanoPrevia(puntos: escena.size, escala: escalaPiezas)
        var p = m.proyecto
        p.salida.ancho = Int(tam.width)
        p.salida.alto = Int(tam.height)
        // Decisión 7: con un zoom elegido, el video sin zooms y el recuadro encima (como en la ventana real).
        let elegido: Int? = { if case .zoom(let i)? = m.seleccion, p.zooms.indices.contains(i) { return i }; return nil }()
        if elegido != nil { p.zooms = [] }
        let motor = try Motor(proyecto: p, eventos: m.eventos, carpeta: m.carpeta)
        if let i = elegido {
            let z = m.proyecto.zooms[i]
            var objetivo = motor.posicionZoom(en: t)
            if case .fijo(let c) = z.modo { objetivo = c }
            v.capa.geometria = (motor.lienzo, motor.areaContenido)
            v.capa.recuadro = CapaEdicionPrevia.Recuadro(rect: rectZoomPleno(nivel: z.nivel, objetivo: objetivo), nivel: z.nivel,
                                                         rotulo: rotuloRecuadro(z))
        }
        // La cámara arrastrable: donde está en `t`; con `siluetaCamara`, la silueta a mitad de camino hacia la esquina superior izquierda.
        let estiloCamara = p.estilo.camara
        if let d = motor.camara(en: motor.mapa.instante(grabacion: t)), d.opacidad > 0.001 {
            v.capa.geometria = (motor.lienzo, motor.areaContenido)
            v.capa.camara = (d, estiloCamara.forma)
            v.capa.tamanoSilueta = tamanoCamaraEsquina(estilo: estiloCamara, lienzo: motor.lienzo)
            if siluetaCamara {
                let esquina = disposicionCamara(en: 0.5, bloques: [BloqueCamara(inicio: 0, fin: 1, posicion: .esquina(.superiorIzquierda))],
                                                estilo: estiloCamara, lienzo: motor.lienzo).rect
                v.capa.siluetaEn = CGPoint(x: (d.rect.midX + esquina.midX) / 2, y: (d.rect.midY + esquina.midY) / 2)
            }
        }
        let cuadro = motor.cuadro(en: t, pantalla: CIImage(cgImage: pantallaPintada()), camara: camaraPintada().map { CIImage(cgImage: $0) })
        v.mostrarQuieto(Motor.imagen(cuadro, en: CGRect(origin: .zero, size: motor.lienzo)))
        v.nota = (m.recorrido ?? m.arrastre).map { textoRecorrido(viendo: m.mapa.aFinal($0), cabezal: m.mapa.aFinal(m.cabezal)) }
        guard let img = v.instantanea(escala: escalaPiezas) else { throw Falla.dibujo("la vista previa") }
        return img
    }

    /// Los picos (100 por segundo, 125 s) del audio de muestra: la voz, como palabras de 0,3 a 0,7 s con pausas entre frases y una
    /// piel de ruido bajo en los silencios, y las apps, una línea baja y casi plana. Determinista: la misma onda en cada muestra.
    private static func picosDeMuestra(_ archivo: String) -> [UInt8]? {
        var semilla: UInt64 = archivo.hasPrefix("microfono") ? 12345 : 6789
        func azar() -> Double {
            semilla = semilla &* 6364136223846793005 &+ 1442695040888963407
            return Double(semilla >> 33) / Double(1 << 31)
        }
        var picos = [UInt8](repeating: 0, count: 125 * 100)
        if archivo.hasPrefix("microfono") {
            var i = 0
            while i < picos.count {
                let fuerza = 0.3 + 0.6 * azar(), largo = Int((0.3 + 0.4 * azar()) * 100)
                for k in 0..<largo where i + k < picos.count {
                    let silabas = abs(sin(Double(k) / Double(largo) * Double.pi * (2 + (fuerza * 3).rounded())))
                    let envolvente = sin(Double(k) / Double(largo) * Double.pi)
                    let ruido = 0.75 + 0.25 * azar()
                    picos[i + k] = UInt8(min(255, (0.12 + 0.88 * fuerza * (0.35 + 0.65 * silabas) * envolvente * ruido) * 255))
                }
                i += largo
                let pausa = azar() < 0.18 ? Int((0.8 + 1.2 * azar()) * 100) : Int((0.08 + 0.1 * azar()) * 100)
                for k in 0..<pausa where i + k < picos.count { picos[i + k] = UInt8(4 + 5 * azar()) }
                i += pausa
            }
        } else {
            for k in picos.indices { picos[k] = UInt8(8 + 6 * azar()) }
        }
        return picos
    }

    /// La pantalla grabada de las muestras, 2560 × 1440 px (1280 × 720 pt a 2x): un escritorio con una app de clases como
    /// la de la maqueta (barra lateral, título, dos tarjetas, un gráfico de barras y un panel a la derecha).
    private static func pantallaPintada() -> CGImage {
        let c = CGContext(data: nil, width: 2560, height: 1440, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.translateBy(x: 0, y: 1440)
        c.scaleBy(x: 2, y: -2)                                   // puntos, origen arriba a la izquierda
        caja(c, 0, 0, 1280, 720, 0, 0xDADDE3)
        caja(c, 140, 70, 1000, 580, 10, 0xFFFFFF)                // la ventana
        caja(c, 140, 70, 1000, 34, 10, 0xF1F2F5)
        for (i, hex) in [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated() as EnumeratedSequence<[UInt32]> {
            c.setFillColor(color(hex)); c.fillEllipse(in: CGRect(x: 156 + Double(i) * 16, y: 82, width: 10, height: 10))
        }
        caja(c, 420, 80, 300, 14, 7, 0xE4E6EB)                   // buscador
        caja(c, 140, 104, 150, 546, 0, 0xF5F6F8)                 // barra lateral
        for k in 0..<6 { caja(c, 160, 124 + Double(k) * 34, k == 1 ? 112 : 84, 10, 5, k == 1 ? 0x4F5BD5 : 0xC9CDD6) }
        caja(c, 316, 128, 220, 16, 4, 0x1B2233)                  // "Semana 3: Fracciones"
        caja(c, 316, 152, 160, 8, 4, 0xA4AAB6)
        for k in 0..<2 {
            let x = 316 + Double(k) * 196
            caja(c, x, 180, 180, 70, 8, 0xF5F6F8)
            caja(c, x + 14, 196, 70, 8, 4, 0xA4AAB6)
            caja(c, x + 14, 216, 56, 18, 4, 0x1B2233)
            caja(c, x + 110, 220, 50, 6, 3, k == 0 ? 0x2FB36B : 0xF59E0B)
        }
        caja(c, 316, 268, 380, 220, 8, 0xF5F6F8)                 // el gráfico
        for (k, alto) in [70.0, 120, 90, 150, 110, 160, 130, 60].enumerated() {
            caja(c, 340 + Double(k) * 42, 470 - alto, 22, alto, 3, k == 7 ? 0xC9CDD6 : 0x4F5BD5)
        }
        caja(c, 316, 506, 380, 120, 8, 0xF5F6F8)                 // actividades
        for k in 0..<3 { caja(c, 332, 526 + Double(k) * 30, 340, 8, 4, 0xC9CDD6) }
        caja(c, 860, 104, 280, 546, 0, 0xFFFFFF)                 // panel "Nueva actividad"
        caja(c, 860, 104, 1, 546, 0, 0xE4E6EB)
        caja(c, 884, 132, 140, 12, 4, 0x1B2233)
        for k in 0..<4 { caja(c, 884, 176 + Double(k) * 62, 232, 30, 6, k == 0 ? 0xEEF1FF : 0xF5F6F8) }
        caja(c, 1016, 604, 100, 26, 6, 0x4F5BD5)
        return c.makeImage()!
    }

    /// La cámara de muestra (`miniCamara`) a 640 × 420 px.
    private static func camaraPintada() -> CGImage? {
        var rect = CGRect(x: 0, y: 0, width: 640, height: 420)
        return miniCamara().cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    /// La miniatura de muestra de un instante (`estadoPantalla` de la maqueta): antes de 31,5 s sin el panel, hasta 68,5 s con
    /// el panel "Nueva actividad" y después con el panel ya publicado. 192 × 120 px, como `MINI` de la maqueta.
    private static let miniaturasDeMuestra: [CGImage] = (0..<3).map { estado in
        let c = CGContext(data: nil, width: 192, height: 120, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.interpolationQuality = .high
        c.translateBy(x: 0, y: 120)
        c.scaleBy(x: 192.0 / 1280, y: -120.0 / 720)              // puntos de la pantalla de muestra, origen arriba a la izquierda
        c.saveGState()
        c.translateBy(x: 0, y: 720)
        c.scaleBy(x: 1, y: -1)
        c.draw(pantallaPintada(), in: CGRect(x: 0, y: 0, width: 1280, height: 720))
        c.restoreGState()
        if estado == 0 { caja(c, 860, 104, 281, 546, 0, 0xFFFFFF); caja(c, 884, 132, 140, 12, 4, 0xE4E6EB) }
        if estado == 2 { caja(c, 884, 176, 232, 30, 6, 0xE6F6EC); caja(c, 1016, 604, 100, 26, 6, 0x2FB36B) }
        return c.makeImage()!
    }

    private static func miniaturaDeMuestra(t: Double) -> CGImage {
        miniaturasDeMuestra[t < 31.5 ? 0 : (t < 68.5 ? 1 : 2)]
    }

    private static func ajustes(_ m: ModeloApp, dosTeclas: Bool = false) throws -> CGImage {
        let estado = EstadoAjustes()
        if dosTeclas { estado.mensajeAtajo = Atajo.avisoDosTeclas; estado.grabandoAtajo = true }
        estado.pantalla = .permitido
        estado.microfono = .permitido
        estado.camara = .negado
        estado.notificaciones = .sinPedir
        estado.iniciaSesion = true
        estado.carpeta = textoCarpeta(nombre: Marca.nombre, madre: "Películas")
        var p = Preferencias()
        p.fps = 60
        p.cuentaRegresiva = 3
        p.atajo = Atajo.porDefecto
        let modeloAjustes = ModeloApp(preferencias: p, guardarEn: nil)
        guard let img = sacar(VistaAjustes(modelo: modeloAjustes, estado: estado, acciones: AccionesAjustes(), conBarraDeTitulo: true, capaNativa: false)
            .clipShape(RoundedRectangle(cornerRadius: 12)))
        else { throw Falla.dibujo("Ajustes") }
        return img
    }

    // MARK: Piezas sobre la pantalla

    /// La zona de la maqueta (`.hueco`): 640 × 360 pt en (289, 276) desde arriba, en una pantalla de 1440 × 900 a 2x.
    private static let pantallaMuestra = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private static let zonaMuestra = CGRect(x: 289, y: 900 - 276 - 360, width: 640, height: 360)

    /// Dibuja `dibujo` sobre un gris liso del tamaño de la pantalla de muestra, a 2x.
    private static func escena(_ nombre: String, _ dibujo: () -> Void) throws -> CGImage {
        let p = pantallaMuestra
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(p.width * 2), pixelsHigh: Int(p.height * 2),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { throw Falla.dibujo(nombre) }
        rep.size = p.size                       // antes del contexto: así dibuja en puntos a 2x
        guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { throw Falla.dibujo(nombre) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
            NSColor(srgbRed: 0xC9 / 255, green: 0xCC / 255, blue: 0xD2 / 255, alpha: 1).setFill()
            p.fill()
            dibujo()
        }
        NSGraphicsContext.restoreGraphicsState()
        guard let cg = rep.cgImage else { throw Falla.dibujo(nombre) }
        return cg
    }

    /// `#zona`: el selector con la zona anterior, sus tiradores y la proporción que ya tiene (16:9).
    private static func selectorDeZona() throws -> CGImage {
        let vista = VistaSelector(marcoPantalla: pantallaMuestra, escala: 2, estado: EstadoSelector(previa: zonaMuestra))
        return try escena("el selector de zona") { vista.draw(vista.bounds) }
    }

    /// `#cuenta`: el marco en modo cuenta y la tarjeta con el 3, centrada en la zona.
    private static func cuentaRegresiva() throws -> CGImage {
        try escena("la cuenta regresiva") {
            VistaMarco.dibujar(zona: zonaMuestra, pantalla: pantallaMuestra, modo: .cuenta, medidas: "1280 × 720", t: 10, sinMovimiento: false)
            let c = NSRect(x: zonaMuestra.midX - VistaCuenta.ancho / 2, y: zonaMuestra.midY - VistaCuenta.alto / 2,
                           width: VistaCuenta.ancho, height: VistaCuenta.alto)
            VistaCuenta.dibujar(en: c, numero: 3, restante: 1, texto: textoCancelarCuenta(atajo: Atajo.porDefecto.texto))
        }
    }

    /// `#aviso`: el marco de la zona grabando y el aviso del micrófono mudo con su sombra, bajo un ícono de 28 pt de alto
    /// en la esquina derecha (el aviso queda alineado a su borde derecho). El medidor va plano: no hay sonido.
    private static func avisoEnVivo() throws -> CGImage {
        let aire: CGFloat = 60
        let r = ImageRenderer(content: VistaAviso(aviso: .microfonoMudo(segundos: 20, nombre: "MacBook Air Microphone", puedeCambiar: false),
                                                  nivel: NivelVivo())
            .shadow(color: .black.opacity(0.22), radius: 25, y: 10)
            .padding(aire))
        r.scale = 2
        guard let tarjeta = r.cgImage else { throw Falla.dibujo("el aviso") }
        let alto = CGFloat(tarjeta.height) / 2 - 2 * aire
        let icono = CGRect(x: 1398, y: pantallaMuestra.height - 28, width: 32, height: 28)
        let visible = CGRect(x: 0, y: 0, width: 1440, height: pantallaMuestra.height - 28)
        let lugar = ubicarPanel(icono: icono, visible: visible, tamano: CGSize(width: VistaAviso.ancho, height: alto))
        return try escena("el aviso en vivo") {
            VistaMarco.dibujar(zona: zonaMuestra, pantalla: pantallaMuestra, modo: .grabando, medidas: "1280 × 720", t: 10, sinMovimiento: false)
            NSImage(cgImage: tarjeta, size: NSSize(width: CGFloat(tarjeta.width) / 2, height: CGFloat(tarjeta.height) / 2))
                .draw(in: lugar.insetBy(dx: -aire, dy: -aire))
        }
    }

    /// Los siete estados del ícono (reposo, reposo con insignia, cuenta en 2, grabando en 0:12, la banderita de un marcador,
    /// exportando al 40 % con anillo y exportando con insignia) sobre el gris claro de la barra de menús de la maqueta, a 2x.
    private static func barra() throws -> CGImage {
        let estados: [EstadoIcono] = [.reposo(insignia: false), .reposo(insignia: true), .cuenta(2), .grabando("0:12"), .marcando("0:12"),
                                      .exportando(0.4, insignia: false), .exportando(0.4, insignia: true)]
        let imagenes = estados.map { imagenIcono($0) }
        let alto: CGFloat = 24, relleno: CGFloat = 10, separacion: CGFloat = 18, borde: CGFloat = 12
        let ancho = imagenes.reduce(borde * 2) { $0 + $1.size.width + relleno * 2 } + separacion * CGFloat(imagenes.count - 1)
        let escala: CGFloat = 2
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(ancho * escala), pixelsHigh: Int((alto + borde * 2) * escala),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { throw Falla.dibujo("la barra") }
        rep.size = NSSize(width: ancho, height: alto + borde * 2)      // antes del contexto: así dibuja en puntos a 2x
        guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { throw Falla.dibujo("la barra") }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
            // .barra de la maqueta: blanco al 50 % sobre #D7D9DE.
            NSColor(srgbRed: 0xEB / 255, green: 0xEC / 255, blue: 0xEF / 255, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: ancho, height: alto + borde * 2).fill()
            var x = borde
            for img in imagenes {
                let r = NSRect(x: x + relleno, y: borde + (alto - img.size.height) / 2, width: img.size.width, height: img.size.height)
                img.draw(in: r)
                x += img.size.width + relleno * 2 + separacion
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        guard let cg = rep.cgImage else { throw Falla.dibujo("la barra") }
        return cg
    }

    private static func guardar(_ img: CGImage, en url: URL, tipo: UTType = .png) throws -> URL {
        guard let destino = CGImageDestinationCreateWithURL(url as CFURL, tipo.identifier as CFString, 1, nil)
        else { throw Falla.dibujo(url.lastPathComponent) }
        CGImageDestinationAddImage(destino, img, nil)
        guard CGImageDestinationFinalize(destino) else { throw Falla.dibujo(url.lastPathComponent) }
        return url
    }

    // MARK: Miniaturas y glifos en memoria (constantes MINI e I de la maqueta)

    /// Imagen de `ancho` × `alto` pt a 4x, con origen arriba a la izquierda.
    private static func pintar(_ ancho: CGFloat, _ alto: CGFloat, plantilla: Bool = false, _ dibujo: @escaping (CGContext) -> Void) -> NSImage {
        let img = NSImage(size: NSSize(width: ancho, height: alto), flipped: true) { _ in
            if let c = NSGraphicsContext.current?.cgContext { dibujo(c) }
            return true
        }
        img.isTemplate = plantilla
        return img
    }

    private static func color(_ hex: UInt32) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    private static func caja(_ c: CGContext, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ hex: UInt32) {
        c.setFillColor(color(hex))
        c.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil))
        c.fillPath()
    }

    private static func miniDiapo() -> NSImage {
        pintar(48, 30) { c in
            caja(c, 0, 0, 48, 30, 0, 0xFFFFFF)
            caja(c, 4, 4, 16, 2.6, 1, 0x1B2233)
            c.setFillColor(color(0xFFC53D)); c.fillEllipse(in: CGRect(x: 11 - 3.6, y: 18 - 3.6, width: 7.2, height: 7.2))
            let hoja = CGMutablePath()
            hoja.move(to: CGPoint(x: 19, y: 18))
            hoja.addCurve(to: CGPoint(x: 33, y: 18), control1: CGPoint(x: 23, y: 12), control2: CGPoint(x: 29, y: 12))
            hoja.addCurve(to: CGPoint(x: 19, y: 18), control1: CGPoint(x: 29, y: 24), control2: CGPoint(x: 23, y: 24))
            c.setFillColor(color(0x2FB36B)); c.addPath(hoja); c.fillPath()
            caja(c, 36, 14, 8, 1.8, 0.9, 0x1B2233)
            caja(c, 36, 19, 8, 1.8, 0.9, 0x1B2233)
        }
    }

    /// `CAM` de la maqueta (58 × 38): degradado gris, un rectángulo claro, la cabeza y los hombros. Es la cámara de muestra.
    private static func miniCamara() -> NSImage {
        pintar(58, 38) { c in
            let fondo = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [color(0xB9BCC2), color(0x83868D)] as CFArray, locations: [0, 1])!
            c.drawLinearGradient(fondo, start: .zero, end: CGPoint(x: 58, y: 38), options: [])
            c.setFillColor(color(0xD7D9DD).copy(alpha: 0.7)!)
            c.addPath(CGPath(roundedRect: CGRect(x: 35, y: 9, width: 8, height: 10), cornerWidth: 1, cornerHeight: 1, transform: nil))
            c.fillPath()
            c.setFillColor(color(0x3A3C42)); c.fillEllipse(in: CGRect(x: 20, y: 9, width: 14, height: 14))
            let hombros = CGMutablePath()
            hombros.move(to: CGPoint(x: 12, y: 38))
            hombros.addCurve(to: CGPoint(x: 27, y: 25), control1: CGPoint(x: 13.5, y: 29), control2: CGPoint(x: 20, y: 25))
            hombros.addCurve(to: CGPoint(x: 42, y: 38), control1: CGPoint(x: 34, y: 25), control2: CGPoint(x: 40.5, y: 29))
            hombros.closeSubpath()
            c.setFillColor(color(0x2E3035)); c.addPath(hombros); c.fillPath()
        }
    }

    private static func miniVentana() -> NSImage {
        pintar(48, 30) { c in
            caja(c, 0, 0, 48, 30, 0, 0xE9EBEF)
            caja(c, 5, 4, 38, 23, 2, 0xFFFFFF)
            caja(c, 5, 4, 38, 4, 0, 0xECEDF0)
            caja(c, 9, 11, 14, 2, 1, 0x1B2233)
            caja(c, 9, 16, 30, 1.4, 0.7, 0xC9CEDA)
            caja(c, 9, 19.5, 24, 1.4, 0.7, 0xC9CEDA)
            caja(c, 9, 23, 18, 1.4, 0.7, 0xC9CEDA)
        }
    }

    private static func miniPantalla() -> NSImage {
        pintar(48, 30) { c in
            caja(c, 0, 0, 48, 30, 0, 0xC6C9D0)
            caja(c, 0, 0, 48, 2, 0, 0xE4E5E9)
            caja(c, 4, 5, 28, 20, 1.5, 0xFFFFFF)
            caja(c, 18, 9, 26, 17, 1.5, 0x1E2230)
            caja(c, 21, 13, 12, 1.6, 0.8, 0x5B8CFF)
            caja(c, 21, 16.5, 18, 1.6, 0.8, 0x6A7385)
        }
    }

    private static func miniCodigo() -> NSImage {
        pintar(48, 30) { c in
            caja(c, 0, 0, 48, 30, 0, 0x1E2230)
            caja(c, 5, 6, 10, 1.6, 0.8, 0xC792EA)
            caja(c, 17, 6, 14, 1.6, 0.8, 0x82AAFF)
            caja(c, 9, 10.5, 20, 1.6, 0.8, 0xC3E88D)
            caja(c, 9, 15, 16, 1.6, 0.8, 0x6A7385)
            caja(c, 5, 19.5, 8, 1.6, 0.8, 0xC792EA)
        }
    }

    private static func glifoGlobo() -> NSImage {
        pintar(12, 12, plantilla: true) { c in
            c.setStrokeColor(color(0x000000)); c.setLineWidth(1.2)
            c.strokeEllipse(in: CGRect(x: 6 - 4.6, y: 6 - 4.6, width: 9.2, height: 9.2))
            c.move(to: CGPoint(x: 1.4, y: 6)); c.addLine(to: CGPoint(x: 10.6, y: 6))
            c.move(to: CGPoint(x: 6, y: 1.4))
            c.addCurve(to: CGPoint(x: 6, y: 10.6), control1: CGPoint(x: 7.4, y: 2.9), control2: CGPoint(x: 7.4, y: 9.1))
            c.move(to: CGPoint(x: 6, y: 1.4))
            c.addCurve(to: CGPoint(x: 6, y: 10.6), control1: CGPoint(x: 4.6, y: 2.9), control2: CGPoint(x: 4.6, y: 9.1))
            c.strokePath()
        }
    }

    private static func glifoNota() -> NSImage {
        pintar(12, 12, plantilla: true) { c in
            c.setFillColor(color(0x000000))
            let viga = CGMutablePath()
            viga.addLines(between: [CGPoint(x: 4.4, y: 2.6), CGPoint(x: 9.4, y: 1.4), CGPoint(x: 9.4, y: 3.2), CGPoint(x: 4.4, y: 4.4)])
            viga.closeSubpath()
            c.addPath(viga)
            c.addRect(CGRect(x: 8.4, y: 1.6, width: 1, height: 6.2))
            c.addRect(CGRect(x: 4.4, y: 2.8, width: 1, height: 6))
            c.addEllipse(in: CGRect(x: 7.8 - 1.6, y: 7.8 - 1.6, width: 3.2, height: 3.2))
            c.addEllipse(in: CGRect(x: 3.8 - 1.6, y: 8.8 - 1.6, width: 3.2, height: 3.2))
            c.fillPath()
        }
    }
}
