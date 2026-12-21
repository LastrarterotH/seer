import Foundation
import CoreGraphics
import CoreImage
import Metal
import CoreVideo

/// Arma un cuadro de salida en un instante con Core Image. El instante trae los dos tiempos: el contenido
/// (cuadro, cursor, bloque activo) sigue el de la grabación y los efectos animados (transiciones de zoom y
/// de cámara, pulsos de clic) el del video final, para que duren lo mismo a cualquier velocidad.
/// Todo lo que no cambia en el tiempo (fondo, sombra, máscara, geometría, arte del cursor) se calcula una vez en `init`; `cuadro(en:)`
/// construye el grafo lazy de transformaciones, recortes y mezclas, con una excepción: la sombra de la cámara se desenfoca
/// la primera vez que se usa cada posición quieta, y ese cuadro la renderiza en el hilo que llama para guardarla (pocas a la
/// vez, ver `SombrasCamara`). Las coordenadas del modelo
/// tienen origen arriba-izquierda; Core Image tiene origen abajo-izquierda: el volteo vive solo aquí.
final class Motor {
    let lienzo: CGSize
    /// La proporción con que se armó (en la vista previa puede no ser la del proyecto: con un zoom elegido, la de la grabación).
    var proporcion: ProporcionCuadro { proyecto.estilo.proporcion }
    /// Píxeles del lienzo, origen arriba-izquierda.
    let areaContenido: CGRect
    /// Traduce entre el tiempo de la grabación y el del video final.
    let mapa: MapaTiempo

    private let proyecto: Proyecto
    private let eventos: Eventos
    private let capaFija: CIImage            // fondo y sombra ya rasterizados una vez
    private let mascaraEsquinas: CIImage
    /// Modo Ventana: la forma de las esquinas de la ventana, del tamaño de la grabación (ver `EsquinaVentana`).
    private let mascaraVentana: CIImage?
    /// Modo Ventana llegando al borde: el lado de su esquina, en píxeles de la grabación. Ahí no hay esquinas (Esquinas dice
    /// "Llega al borde"), así que las puntas de la ventana se rellenan con su propio borde en vez de mostrar el fondo.
    private let ladoRelleno: Int?
    private let areaCI: CGRect
    /// Redes: el recorte tiene la forma del área y sigue al mouse (`recorteBase`). Con la cámara abajo el área cambia con
    /// la cámara (`repartoAbajo`); si no, es `areaContenido` y su recorte, `baseFija`.
    let recorta: Bool
    private let abajo: Bool
    private let baseFija: CGSize
    private let encuadre: Encuadre
    private let pistaZoom: PistaMouse        // la que sigue `.sigueMouse`
    private let puntosPantalla: CGSize
    private let pistaCursor: PistaMouse
    private let opacidadCursor: PistaOpacidad
    private let bloquesCamara: [BloqueCamara]
    /// Las tapas con alguna zona, por inicio (Tapar.swift).
    private let tapas: [BloqueTapar]
    /// Los subtítulos que se dibujan (ninguno si el proyecto no los quiere en el video) y sus imágenes.
    private let subtitulos: [Subtitulo]
    private let cacheSubtitulos: CacheSubtitulos
    private let camaraIniciosFinal: [Double], camaraFinesFinal: [Double]    // `mapa.aFinal` de cada bloque, una vez
    private let clicsFinal: [Clic]           // los clics fuera de cortes, con t en el video final
    private let cursores: [FormaCursor: (imagen: CIImage, punta: CGPoint)]
    private let anillo: CIImage
    private let ondaDisco: CIImage
    private let escalaOnda: Double
    private let sombrasCamara: SombrasCamara

    /// Cuántas veces se desenfocó la sombra de la cámara, en vivo o para guardarla. Solo lo leen las pruebas.
    var desenfoquesSombraCamara: Int { sombrasCamara.desenfoques }
    /// Cuántas sombras de la cámara hay guardadas ahora. Solo lo leen las pruebas.
    var sombrasCamaraGuardadas: Int { sombrasCamara.guardadas }

    private static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    /// Un solo CIContext para todo el proceso (cada uno abre su propio estado de Metal).
    static func contexto() -> CIContext { contextoCompartido }
    /// El cuadro como imagen etiquetada sRGB, como los cuadros del reproductor (`etiquetarSRGB`): así el cuadro quieto y el
    /// reproductor se ven igual en cualquier pantalla.
    static func imagen(_ cuadro: CIImage, en rect: CGRect) -> CGImage? {
        contexto().createCGImage(cuadro, from: rect, format: .RGBA8, colorSpace: sRGB)
    }
    /// Etiqueta como sRGB un cuadro que el motor pintó en sRGB, para la capa del reproductor de la vista previa. Sin etiqueta,
    /// la capa muestra los números tal cual, sin convertirlos a los colores de la pantalla, y en una pantalla P3 el video se ve
    /// más saturado que el cuadro quieto. No toca los píxeles ni la exportación, que lleva sus propias etiquetas.
    static func etiquetarSRGB(_ b: CVPixelBuffer) {
        CVBufferSetAttachment(b, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(b, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_sRGB, .shouldPropagate)
        CVBufferSetAttachment(b, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(b, kCVImageBufferCGColorSpaceKey, sRGB, .shouldPropagate)
    }
    private static let contextoCompartido: CIContext = {
        let opciones: [CIContextOption: Any] = [.workingColorSpace: sRGB, .cacheIntermediates: false]
        if let dispositivo = MTLCreateSystemDefaultDevice() { return CIContext(mtlDevice: dispositivo, options: opciones) }
        return CIContext(options: opciones)
    }()

    /// `duracion` es la exportable; nil = `eventos.duracion`. `topeSombrasCamara` es cuántas sombras de la cámara
    /// ya desenfocadas se guardan a la vez; 0 las arma en vivo en cada cuadro. `cacheFondo` en falso deja fuera su fondo de
    /// la caché de `FondoMotor`.
    init(proyecto: Proyecto, eventos: Eventos, carpeta: URL, duracion: Double? = nil, topeSombrasCamara: Int = 2,
         cacheFondo: Bool = true) throws {
        sombrasCamara = SombrasCamara(tope: topeSombrasCamara)
        var proyecto = proyecto
        proyecto.estilo = proyecto.estilo.acotado
        self.proyecto = proyecto
        self.eventos = eventos
        mapa = MapaTiempo(contenido: proyecto.contenido, duracion: duracion ?? eventos.duracion)
        clicsFinal = clicsEnFinal(eventos.clics, mapa: mapa)
        let estilo = proyecto.estilo
        lienzo = lienzoSalida(proyecto.salida, proporcion: estilo.proporcion, grabacion: eventos.tamanoPuntos)
        let ancho = Double(lienzo.width), alto = Double(lienzo.height)
        // Las medidas fijas (esquinas, sombra) van en proporción al alto, como en la 1.4; en 9:16 y 4:5, al ancho.
        let escalaAlto = ladoDeReferencia(lienzo, vertical: estilo.proporcion.recortaLaGrabacion) / 1080

        // Área de contenido: aspecto de la pantalla dentro del lienzo menos el margen, centrada (`areaGrabacion`).
        let puntos = eventos.tamanoPuntos
        areaContenido = areaGrabacion(lienzo: lienzo, estilo: estilo, puntos: puntos)
        let w = areaContenido.width, h = areaContenido.height
        areaCI = CGRect(x: areaContenido.minX, y: alto - areaContenido.maxY, width: w, height: h)
        recorta = estilo.proporcion.recortaLaGrabacion
        abajo = camaraAbajoAplica(estilo, hayCamara: eventos.camaraInicio != nil)
        baseFija = recorta && h > 0 && puntos.height > 0
            ? recorteBase(aspectoArea: Double(w / h), aspectoGrabacion: Double(puntos.width / puntos.height)) : recorteEntero
        // En modo Ventana el área se redondea al menos como la ventana, para que su sombra calce con ella; si la
        // grabación llega al borde, no: ahí las puntas se rellenan (paso 0).
        // También cuando la grabación llena el cuadro en 16:9 sin margen (una ventana de esa proporción, o casi): las puntas
        // de la ventana quedarían en las esquinas del video, con el fondo asomando por ellas.
        let alBorde = grabacionLlegaAlBorde(estilo) || grabacionLlenaElCuadro(area: areaContenido, lienzo: lienzo)
        let radioVentana = alBorde ? 0 : (eventos.esquinaVentana?.radio ?? 0) / eventos.escala * (w / puntos.width)
        let radio = max(radioEsquinasEfectivo(estilo) * escalaAlto, radioVentana)
        let completo = CGRect(x: 0, y: 0, width: ancho, height: alto)

        // Capa fija: fondo + sombra, rasterizada una sola vez.
        let fondo = FondoMotor.imagen(estilo.fondo, desenfoque: estilo.desenfoque, lienzo: lienzo, carpeta: carpeta,
                                       cache: cacheFondo)
        let sombraForma = Motor.rectRedondeado(areaCI.offsetBy(dx: 0, dy: -10 * escalaAlto), radio: radio,
                                               color: CIColor(red: 0, green: 0, blue: 0, alpha: sombraOpacidadEfectiva(estilo), colorSpace: Motor.sRGB)!)
        let sombra = sombraForma
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: estilo.sombraRadio * escalaAlto])
        let fija = sombra.composited(over: fondo).cropped(to: completo)
        if let cg = Motor.contexto().createCGImage(fija, from: completo, format: .RGBA8, colorSpace: Motor.sRGB) {
            capaFija = CIImage(cgImage: cg)
        } else {
            capaFija = fija
        }
        mascaraEsquinas = Motor.rectRedondeado(areaCI, radio: radio, color: CIColor.white)
        mascaraVentana = eventos.esquinaVentana?.mascara(ancho: eventos.anchoPixeles, alto: eventos.altoPixeles)
        ladoRelleno = alBorde ? eventos.esquinaVentana.map(\.lado) : nil

        // Pistas.
        let mousePropio = estilo.cursor.volverAlInicio ? conVueltaAlInicio(eventos.muestras, mapa: mapa) : eventos.muestras
        let suave = suavizar(mousePropio, frecuencia: frecuenciaCursor(suavizado: estilo.cursor.suavizado),
                             empalmes: eventos.empalmes ?? [])
        if estilo.cursor.volverAlInicio, let ultima = mousePropio.last {
            pistaCursor = asentarAlFinal(suave, destino: CGPoint(x: ultima.x, y: ultima.y), mapa: mapa)
        } else {
            pistaCursor = suave
        }
        pistaZoom = pistaDeZoom(eventos)
        puntosPantalla = puntos
        opacidadCursor = PistaOpacidad(muestras: mousePropio, clics: eventos.clics, tamanoPuntos: puntos,
                                       ocultarQuieto: estilo.cursor.ocultarQuieto, empalmes: eventos.empalmes ?? [])
        // Los zooms y las tapas desactivados no se aplican.
        encuadre = Encuadre(zooms: proyecto.zooms.filter(\.activo), pistaCamara: pistaZoom, tamanoPuntos: puntos, mapa: mapa)
        tapas = proyecto.bloquesTapar.filter { !$0.zonas.isEmpty && $0.activo }.sorted { $0.inicio < $1.inicio }
        subtitulos = proyecto.dibujaSubtitulos ? proyecto.bloquesSubtitulos.sorted { $0.inicio < $1.inicio } : []
        // La letra va en proporción al lado corto: 45 px en un cuadro de 1080.
        // La caja no pasa del 92 % del ancho del área de la grabación (con la cámara abajo, del cuadro entero).
        cacheSubtitulos = CacheSubtitulos(letra: (min(ancho, alto) * 0.042 * estilo.subtitulos.tamano).rounded(),
                                          estilo: estilo.subtitulos, anchoMaximo: (abajo ? ancho : w) * 0.92)
        let ordenados = proyecto.camara.sorted { $0.inicio < $1.inicio }
        bloquesCamara = ordenados
        let mapaFinal = mapa
        camaraIniciosFinal = ordenados.map { mapaFinal.aFinal($0.inicio) }
        camaraFinesFinal = ordenados.map { mapaFinal.aFinal($0.fin) }

        // Arte del cursor y del aro, una vez por forma. Cursor a escala 2x dibujado a 0,5 (nítido al zoom).
        let escalaArte = eventos.escala * estilo.cursor.tamano * 2
        var tabla: [FormaCursor: (imagen: CIImage, punta: CGPoint)] = [:]
        for forma in [FormaCursor.flecha, .mano, .texto, .otra] {
            let dibujo = CatalogoCursores.dibujo(familia: estilo.cursor.nombre, variante: estilo.cursor.variante, forma: forma,
                                                 siemprePuntero: estilo.cursor.siemprePuntero)
            let arte = ArteCursor.imagen(dibujo, escala: escalaArte)
            tabla[forma] = (CIImage(cgImage: arte.imagen), arte.punta)
        }
        cursores = tabla
        anillo = CIImage(cgImage: ArteCursor.anillo(escala: eventos.escala))
        ondaDisco = CIImage(cgImage: ArteCursor.discoOnda(escala: eventos.escala))
        escalaOnda = eventos.escala
    }

    /// La posición de la pista de zoom en t (segundos de la grabación), normalizada al área de contenido y sin limitar: lo
    /// que mira un zoom `.sigueMouse`.
    func posicionZoom(en t: Double) -> CGPoint {
        let p = pistaZoom.posicion(en: t)
        return CGPoint(x: p.x / puntosPantalla.width, y: p.y / puntosPantalla.height)
    }

    /// Dónde está la cámara en `instante` (la que dibuja `cuadro`); nil sin bloques de cámara o sin archivo de cámara, y con la
    /// cámara abajo (ahí no se arrastra: su lugar lo da el reparto).
    func camara(en instante: Instante) -> Disposicion? {
        guard eventos.camaraInicio != nil, !bloquesCamara.isEmpty, !abajo else { return nil }
        return disposicionCamara(en: instante, bloques: bloquesCamara, estilo: proyecto.estilo.camara, lienzo: lienzo,
                                 iniciosFinal: camaraIniciosFinal, finesFinal: camaraFinesFinal, vertical: recorta)
    }

    // MARK: Piezas fijas

    private static func rectRedondeado(_ rect: CGRect, radio: Double, color: CIColor) -> CIImage {
        let f = CIFilter(name: "CIRoundedRectangleGenerator")!
        f.setValue(CIVector(cgRect: rect), forKey: kCIInputExtentKey)
        f.setValue(max(0, radio), forKey: kCIInputRadiusKey)
        f.setValue(color, forKey: kCIInputColorKey)
        return f.outputImage!
    }

    // MARK: Por cuadro

    private static func conAlfa(_ img: CIImage, _ a: Double) -> CIImage {
        a >= 0.999 ? img : img.applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: a)])
    }

    func cuadro(en t: Double, pantalla: CIImage, camara: CIImage?) -> CIImage {
        cuadro(en: mapa.instante(grabacion: t), pantalla: pantalla, camara: camara)
    }

    func cuadro(en instante: Instante, pantalla: CIImage, camara: CIImage?) -> CIImage {
        let t = instante.grabacion
        let completo = CGRect(origin: .zero, size: lienzo)
        let completoArriba = completo.insetBy(dx: 0.5, dy: 0.5)     // lo que de verdad se ve (un rect justo debajo no cuenta)
        // Posiciones del mouse (en puntos) a píxeles de la imagen real: sirve aunque los cuadros
        // decodificados no estén a tamaño nativo.
        let e = pantalla.extent
        let puntos = eventos.tamanoPuntos
        let escX = e.width / puntos.width, escY = e.height / puntos.height
        func enImagen(_ p: CGPoint) -> CGPoint {
            CGPoint(x: e.minX + p.x * escX, y: e.minY + e.height - p.y * escY)
        }

        // 0. Modo Ventana: fuera de la curva de sus esquinas la grabación es negra (el video no tiene alfa). Esa parte
        // pasa a transparente con el alfa que tenía la ventana; el color guardado ya viene multiplicado por ese alfa
        // (sobre negro), así que se deja tal cual: al mezclar con la máscara y dividir por el alfa queda igual.
        var fuente = pantalla
        if let m = mascaraVentana {
            let ajuste = CGAffineTransform(scaleX: e.width / Double(eventos.anchoPixeles), y: e.height / Double(eventos.altoPixeles))
                .concatenating(CGAffineTransform(translationX: e.minX, y: e.minY))
            fuente = pantalla.applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: CIImage(color: .clear).cropped(to: e),
                kCIInputMaskImageKey: m.transformed(by: ajuste)])
                .unpremultiplyingAlpha().cropped(to: e)
            // Llegando al borde, la punta transparente se tapa estirando hacia el lado la columna que queda justo
            // pasada la curva: el borde de arriba y el de abajo siguen derechos hasta la orilla.
            if let lado = ladoRelleno, 2 * (lado + 1) < eventos.anchoPixeles {
                let px = e.width / Double(eventos.anchoPixeles)
                let relleno = pantalla.cropped(to: e.insetBy(dx: Double(lado + 1) * px, dy: 0)).clampedToExtent().cropped(to: e)
                fuente = fuente.composited(over: relleno).cropped(to: e)
            }
        }

        // 0b. Tapar: cada zona de las tapas de este instante se cambia por su versión tapada, en píxeles de la grabación y antes
        // del zoom, así la tapa sigue al contenido. El cursor y sus pulsos van encima, como siempre.
        for b in tapasActivas(tapas, en: t) {
            for z in b.zonas { fuente = Motor.tapada(fuente, zona: z, en: e, estilo: b.estilo, escala: escX) }
        }

        // 1. Pulsos y cursor, en píxeles de origen. Van en una capa aparte que se pone sobre la grabación ya llevada al
        // área: así la grabación pasa sola por el filtro que la escala y el arte del cursor, que es más grande que como se
        // dibuja, sigue nítido al agrandarse.
        var encima: CIImage?
        func sobre(_ img: CIImage) { encima = encima.map { img.composited(over: $0) } ?? img }
        let cursor = proyecto.estilo.cursor
        if cursor.pulsoClic && !cursor.oculto {
            for p in pulsos(en: instante.final, clics: clicsFinal) where p.opacidad > 0.001 {
                let centro = enImagen(p.centro)
                /// La imagen centrada en `centro` y escalada por `s`.
                func centrada(_ img: CIImage, _ s: Double, alfa: Double) -> CIImage {
                    let lado = img.extent.width
                    return Motor.conAlfa(img, alfa)
                        .transformed(by: CGAffineTransform(translationX: -lado / 2, y: -lado / 2)
                            .concatenating(CGAffineTransform(scaleX: s, y: s))
                            .concatenating(CGAffineTransform(translationX: centro.x, y: centro.y)))
                }
                if cursor.onda {
                    // Decisión 12 de 4B: disco y aro crecen con los radios de `radiosOnda` y se apagan con 1 - x. El disco es
                    // una imagen escalada; el aro se dibuja al radio que toca para que su grosor no cambie (decisión 7).
                    let radios = ArteCursor.radiosOnda(progreso: p.progreso), alfa = 1 - p.progreso
                    let aro = CIImage(cgImage: ArteCursor.aroOnda(radio: radios.aro, escala: escalaOnda))
                    sobre(centrada(ondaDisco, radios.disco / ArteCursor.radioDiscoOnda, alfa: alfa))
                    sobre(centrada(aro, 1, alfa: alfa))
                } else {
                    sobre(centrada(anillo, p.radio / 32, alfa: p.opacidad))
                }
            }
        }
        let opacidad = opacidadCursor.opacidad(en: t)
        if opacidad > 0.001, !cursor.oculto, let c = cursores[pistaCursor.forma(en: t)] {
            let pos = pistaCursor.posicion(en: t)
            let punto = enImagen(pos)
            let origen = CGPoint(x: punto.x - c.punta.x * 0.5,
                                 y: punto.y - (c.imagen.extent.height - c.punta.y) * 0.5)
            let img = Motor.conAlfa(c.imagen, opacidad)
                .transformed(by: CGAffineTransform(scaleX: 0.5, y: 0.5).concatenating(CGAffineTransform(translationX: origen.x, y: origen.y)))
            sobre(img)
        }

        // 2. Recorte al encuadre y paso al área de contenido (`Reescalador`: sin ablandar el texto). Con la cámara abajo, el
        // área de este instante sale del reparto, y el recorte toma su forma.
        // En píxeles enteros hacia afuera: donde la pantalla y la cámara se tocan se pisan un píxel en vez de dejar una rendija.
        let reparto = abajo ? repartoAbajo(en: instante, bloques: bloquesCamara, lienzo: lienzo,
                                           inicioFinal: { self.camaraIniciosFinal[$0] }, finFinal: { self.camaraFinesFinal[$0] })
            .redondeado : nil
        var destino = areaCI, base = baseFija
        if let reparto, reparto.pantalla.width > 0, reparto.pantalla.height > 0 {
            let p = reparto.pantalla
            destino = CGRect(x: p.minX, y: Double(lienzo.height) - p.maxY, width: p.width, height: p.height)
            base = recorteBase(aspectoArea: Double(p.width / p.height), aspectoGrabacion: Double(puntos.width / puntos.height))
        }
        let r = recorta ? encuadre.rect(en: instante, base: base) : encuadre.rect(en: instante)
        let recorte = CGRect(x: e.minX + r.minX * e.width, y: e.minY + (1 - r.minY - r.height) * e.height,
                             width: r.width * e.width, height: r.height * e.height)
        let sx = destino.width / recorte.width, sy = destino.height / recorte.height
        var contenido = Reescalador.aplicar(fuente, recorte: recorte, destino: destino)
        if let encima {
            let capa = encima.cropped(to: recorte)
                .transformed(by: CGAffineTransform(translationX: -recorte.minX, y: -recorte.minY)
                    .concatenating(CGAffineTransform(scaleX: sx, y: sy))
                    .concatenating(CGAffineTransform(translationX: destino.minX, y: destino.minY)))
            contenido = capa.composited(over: contenido)
        }

        // 3. Esquinas redondeadas sobre la capa fija. En modo Ventana el contenido tiene partes transparentes: va
        // primero sobre la capa fija para que ahí se vea el fondo.
        // Con la cámara abajo el área cambia con el reparto: la máscara es la de este instante. Lo escalado puede pasarse de su
        // rect al dibujar el cuadro entero (no al pedir unos pocos píxeles): la máscara es la que lo deja en su lugar.
        let mascara = reparto != nil ? CIImage(color: CIColor.white).cropped(to: destino) : mascaraEsquinas
        var escena = (mascaraVentana == nil ? contenido : contenido.composited(over: capaFija))
            .applyingFilter("CIBlendWithAlphaMask", parameters: [
            kCIInputBackgroundImageKey: capaFija, kCIInputMaskImageKey: mascara])

        // 4. Cámara. Abajo, llena su rect del reparto (sin forma, aro ni sombra); oculta queda fuera del cuadro.
        if let camara, let reparto {
            if reparto.camara.intersects(completoArriba) {
                let r = reparto.camara
                let rect = CGRect(x: r.minX, y: Double(lienzo.height) - r.maxY, width: r.width, height: r.height)
                escena = capaCamaraLlena(camara, rect).applyingFilter("CIBlendWithAlphaMask", parameters: [
                    kCIInputBackgroundImageKey: escena, kCIInputMaskImageKey: CIImage(color: CIColor.white).cropped(to: rect)])
            }
        } else if let camara = camara {
            let d = disposicionCamara(en: instante, bloques: bloquesCamara, estilo: proyecto.estilo.camara, lienzo: lienzo,
                                     iniciosFinal: camaraIniciosFinal, finesFinal: camaraFinesFinal, vertical: recorta)
            if d.opacidad > 0.001 {
                // Quieta si un instante después sigue en el mismo rect: fuera de las transiciones de posición.
                let despues = Instante(grabacion: t, final: instante.final + 0.001)
                let quieta = disposicionCamara(en: despues, bloques: bloquesCamara, estilo: proyecto.estilo.camara, lienzo: lienzo,
                                               iniciosFinal: camaraIniciosFinal, finesFinal: camaraFinesFinal, vertical: recorta).rect == d.rect
                escena = capaCamara(camara, d, quieta: quieta).composited(over: escena)
            }
        }

        // 5. Subtítulo: centrado a lo ancho y, a lo alto, a un 6 % del lado corto del borde de abajo (o del de arriba) del área
        // de la grabación, o en su medio (con la cámara abajo, el área del reparto de este instante). Encima de todo.
        if let k = subtituloEn(subtitulos, t: t), let img = cacheSubtitulos.imagen(subtitulos[k].texto) {
            let area = reparto?.pantalla ?? areaContenido
            let margen = min(Double(lienzo.width), Double(lienzo.height)) * 0.06
            let h = Double(img.extent.height), altoLienzo = Double(lienzo.height)
            let y: Double                                         // el borde de abajo de la imagen, en coordenadas de Core Image
            switch proyecto.estilo.subtitulos.posicion {
            case .abajo: y = altoLienzo - Double(area.maxY) + margen
            case .arriba: y = altoLienzo - Double(area.minY) - margen - h
            case .medio: y = altoLienzo - Double(area.midY) - h / 2
            }
            let x = ((Double(lienzo.width) - Double(img.extent.width)) / 2).rounded()
            escena = img.transformed(by: CGAffineTransform(translationX: x, y: y.rounded())).composited(over: escena)
        }
        return escena.cropped(to: completo)
    }

    /// La zona `z` de `img` (normalizada a la grabación, origen arriba-izquierda; `e` es el rect de la grabación en la imagen),
    /// tapada. Lo tapado sale solo de los píxeles de la zona: lo de afuera no se mezcla. `escala` son los píxeles de la imagen
    /// por punto de la pantalla grabada, para que el desenfoque y los cuadros midan lo mismo en la vista previa y en el video.
    /// Los dos tienen un mínimo pensado para que una línea de texto no se lea. La zona se reemplaza (no se pone encima): aunque
    /// lo tapado tuviera transparencias, lo de abajo no se asoma.
    static func tapada(_ img: CIImage, zona z: CGRect, en e: CGRect, estilo: EstiloTapar, escala: Double) -> CIImage {
        let r = CGRect(x: e.minX + z.minX * e.width, y: e.minY + (1 - z.maxY) * e.height,
                       width: z.width * e.width, height: z.height * e.height).integral.intersection(e)
        guard !r.isNull, r.width >= 1, r.height >= 1 else { return img }
        let lado = min(r.width, r.height)
        let tapa: CIImage
        switch estilo {
        case .desenfocar:
            let sigma = min(max(8 * escala, lado * 0.22), 40 * escala)
            tapa = img.cropped(to: r).clampedToExtent().applyingGaussianBlur(sigma: sigma).cropped(to: r)
        case .pixelar:
            let cuadro = min(max(10 * escala, lado / 5), 40 * escala)
            tapa = img.cropped(to: r).clampedToExtent()
                .applyingFilter("CIPixellate", parameters: [kCIInputScaleKey: cuadro, kCIInputCenterKey: CIVector(x: r.minX, y: r.minY)])
                .cropped(to: r)
        case .solido:
            tapa = img.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: r)])
                .clampedToExtent().cropped(to: r)
        }
        return tapa.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: img, kCIInputMaskImageKey: CIImage(color: .white).cropped(to: r)])
            .cropped(to: img.extent)
    }

    /// La cámara abajo: llena `rect` (coordenadas de Core Image) con un recorte central de esa forma, en espejo si el estilo lo
    /// pide. Sin forma, aro ni sombra: va de borde a borde. Quien la pone la limita a `rect` con una máscara.
    private func capaCamaraLlena(_ camara: CIImage, _ rect: CGRect) -> CIImage {
        let e = camara.extent
        guard rect.width > 0, rect.height > 0, e.width > 0, e.height > 0 else { return CIImage.empty() }
        let aspecto = rect.width / rect.height
        var cw = e.width, ch = e.height
        if cw / ch > aspecto { cw = ch * aspecto } else { ch = cw / aspecto }
        let recorte = CGRect(x: e.midX - cw / 2, y: e.midY - ch / 2, width: cw, height: ch)
        var fuente = camara
        if proyecto.estilo.camara.espejo { fuente = camara.transformed(by: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: e.minX + e.maxX, ty: 0)) }
        return Reescalador.aplicar(fuente, recorte: recorte, destino: rect).cropped(to: rect)
    }

    private func capaCamara(_ camara: CIImage, _ d: Disposicion, quieta: Bool) -> CIImage {
        let estilo = proyecto.estilo.camara
        let alto = lienzo.height
        let rect = CGRect(x: d.rect.minX, y: alto - d.rect.maxY, width: d.rect.width, height: d.rect.height)
        let e = camara.extent
        // Recorte central: cuadrado para círculo y cuadrado, 16:9 para el rectángulo redondeado.
        let aspecto = aspectoCamara(estilo.forma)
        var cw = e.width, ch = e.height
        if cw / ch > aspecto { cw = ch * aspecto } else { ch = cw / aspecto }
        let recorte = CGRect(x: e.midX - cw / 2, y: e.midY - ch / 2, width: cw, height: ch)
        // El espejo da vuelta la imagen sobre su propio centro (el recorte es central: queda en el mismo lugar), y de ahí
        // va a su lugar con el mismo filtro que la grabación: la cámara casi siempre se achica mucho, y sin promediar
        // sus píxeles titila.
        var fuente = camara
        if estilo.espejo { fuente = camara.transformed(by: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: e.minX + e.maxX, ty: 0)) }
        let imagen = Reescalador.aplicar(fuente, recorte: recorte, destino: rect)

        let borde = estilo.borde * ladoDeReferencia(lienzo, vertical: recorta) / 1080
        let c = estilo.colorBorde
        let aro = CIColor(red: c.r, green: c.g, blue: c.b, alpha: c.a, colorSpace: Motor.sRGB)!
        let forma: (CGRect, CIColor) -> CIImage
        if estilo.forma == .circulo {
            forma = { r, c in Motor.circulo(r, color: c) }
        } else {
            let f = estilo.forma
            forma = { r, c in Motor.rectRedondeado(r, radio: radioCamara(f, rect: rect) * r.height / rect.height, color: c) }
        }
        let exterior = forma(rect, aro)
        let interior = forma(rect.insetBy(dx: borde, dy: borde), CIColor.white)
        let capa = imagen.applyingFilter("CIBlendWithAlphaMask", parameters: [
            kCIInputBackgroundImageKey: borde > 0 ? exterior : CIImage.empty(), kCIInputMaskImageKey: interior])
        // Sombra: se desvanece junto con la cámara.
        guard estilo.sombra > 0.001 else { return Motor.conAlfa(capa, d.opacidad) }
        let sombra = sombraCamara(rect, forma: forma, alfa: estilo.sombra, quieta: quieta)
        return Motor.conAlfa(capa.composited(over: sombra), d.opacidad)
    }

    /// La sombra de la cámara en `rect`: la misma forma en negro, desenfocada y corrida hacia abajo. Con la cámara quieta
    /// se desenfoca una vez por rect y se guarda rasterizada; en una transición el rect cambia en cada cuadro y se arma en vivo.
    private func sombraCamara(_ rect: CGRect, forma: (CGRect, CIColor) -> CIImage, alfa: Double, quieta: Bool) -> CIImage {
        let guardar = quieta && sombrasCamara.tope > 0
        if guardar, let guardada = sombrasCamara.buscar(rect) { return guardada }
        sombrasCamara.contarDesenfoque()
        let sigma = 0.16 * rect.height, corrida = -0.06 * rect.height
        let negro = CIColor(red: 0, green: 0, blue: 0, alpha: alfa, colorSpace: Motor.sRGB)!
        let enVivo = forma(rect.offsetBy(dx: 0, dy: corrida), negro)
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: sigma])
            .cropped(to: rect.insetBy(dx: -4 * sigma, dy: -4 * sigma).offsetBy(dx: 0, dy: corrida))
        guard guardar else { return enVivo }
        // Solo lo que cae dentro del lienzo, en píxeles enteros para no correr la grilla. Va a un búfer con IOSurface y
        // no a un CGImage: Core Image lo lee directo en la GPU, mientras que un CGImage se vuelve a subir en cada cuadro.
        // Desenfocada es tan suave que con sigma grande basta guardarla a media resolución y estirarla al usarla:
        // pesa un cuarto y cuesta casi nada mezclarla.
        let zona = enVivo.extent.intersection(CGRect(origin: .zero, size: lienzo)).integral
        guard !zona.isNull, !zona.isEmpty else { return enVivo }
        let escala: CGFloat = sigma >= 16 ? 0.5 : 1
        // Se rasteriza con 4 px de más alrededor: al estirarla, el borde de la zona (a veces el del lienzo) se mezcla con la
        // sombra de verdad y no con un texel repetido ni con el transparente de afuera. Después se recorta a la zona.
        let conMargen = zona.insetBy(dx: -4, dy: -4)
        let ancho = Int((conMargen.width * escala).rounded(.up)), alto = Int((conMargen.height * escala).rounded(.up))
        var creado: CVPixelBuffer?
        let atributos: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
                                        kCVPixelBufferMetalCompatibilityKey as String: true]
        guard CVPixelBufferCreate(nil, ancho, alto, kCVPixelFormatType_32BGRA, atributos as CFDictionary, &creado) == kCVReturnSuccess,
              let bufer = creado
        else { return enVivo }
        let aBufer = CGAffineTransform(translationX: -conMargen.minX, y: -conMargen.minY).concatenating(CGAffineTransform(scaleX: escala, y: escala))
        Motor.contexto().render(enVivo.transformed(by: aBufer), to: bufer,
                                bounds: CGRect(x: 0, y: 0, width: ancho, height: alto), colorSpace: Motor.sRGB)
        let imagen = CIImage(cvPixelBuffer: bufer, options: [.colorSpace: Motor.sRGB])
            .transformed(by: aBufer.inverted())
            .cropped(to: zona)
        sombrasCamara.guardar(rect, imagen)
        return imagen
    }

    /// Círculo de borde duro (suavizado de 1 px) inscrito en `rect`, lazy y barato.
    private static func circulo(_ rect: CGRect, color: CIColor) -> CIImage {
        let r = min(rect.width, rect.height) / 2
        let f = CIFilter(name: "CIRadialGradient")!
        f.setValue(CIVector(x: rect.midX, y: rect.midY), forKey: kCIInputCenterKey)
        f.setValue(max(0, r - 0.5), forKey: "inputRadius0")
        f.setValue(r + 0.5, forKey: "inputRadius1")
        f.setValue(color, forKey: "inputColor0")
        f.setValue(CIColor.clear, forKey: "inputColor1")
        return f.outputImage!
    }
}

/// Las sombras de la cámara ya desenfocadas, por rect. Guarda pocas porque cada una puede pesar lo que el lienzo.
/// La llaman varios hilos a la vez: todo pasa bajo el candado.
private final class SombrasCamara: @unchecked Sendable {
    let tope: Int
    private let candado = NSLock()
    private var entradas: [(rect: CGRect, imagen: CIImage)] = []
    private var cuenta = 0

    init(tope: Int) { self.tope = max(0, tope) }

    var desenfoques: Int { candado.withLock { cuenta } }
    var guardadas: Int { candado.withLock { entradas.count } }
    func contarDesenfoque() { candado.withLock { cuenta += 1 } }

    /// La sombra guardada para `rect`, que pasa a ser la última usada.
    func buscar(_ rect: CGRect) -> CIImage? {
        candado.withLock {
            guard let i = entradas.firstIndex(where: { $0.rect == rect }) else { return nil }
            let entrada = entradas.remove(at: i)
            entradas.append(entrada)
            return entrada.imagen
        }
    }

    /// Guarda la sombra de `rect` y suelta las menos usadas si pasan del tope. Si dos hilos la calcularon a la vez, queda una.
    func guardar(_ rect: CGRect, _ imagen: CIImage) {
        candado.withLock {
            entradas.removeAll { $0.rect == rect }
            entradas.append((rect, imagen))
            if entradas.count > tope { entradas.removeFirst(entradas.count - tope) }
        }
    }
}
