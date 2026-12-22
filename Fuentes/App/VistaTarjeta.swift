import SwiftUI
import AppKit

/// Qué hace cada acción de una tarjeta. "Detalles" no pasa por aquí: lo despliega la propia tarjeta.
/// Las acciones que cierran el asunto de la tarjeta (mostrar, abrir, elegir ventana) la quitan.
@MainActor
extension ModeloApp {
    func ejecutar(_ a: AccionTarjeta, en tarjeta: Tarjeta) {
        // El paquete pudo renombrarse o moverse en el Finder con la tarjeta a la vista: se sigue antes de usar su ruta.
        var t = tarjeta
        if let vieja = t.carpeta, let actual = t.carpetaActual, actual.path != vieja.path {
            paqueteMovido(de: vieja, a: actual)
            t.carpeta = actual
        }
        switch a {
        case .exportar:
            if let c = t.carpeta { acciones.exportar(c) }              // la tarjeta de exportando la reemplaza
        case .mostrarEnFinder:
            if case .videoListo(let destino, _, _, _) = t.tipo { acciones.mostrarEnFinder(destino) }
            else if let c = t.carpeta { acciones.mostrarEnFinder(c) }
            tarjetas.quitar(id: t.id)
        case .abrir:
            if case .videoListo(let destino, _, _, _) = t.tipo { acciones.abrir(destino) }
            tarjetas.quitar(id: t.id)
        case .cancelar:
            acciones.cancelarExportacion()
        case .reintentar:
            if case .errorAlExportar = t.tipo {
                if let c = t.carpeta { acciones.exportar(c) }
            } else {
                tarjetas.quitar(id: t.id)
                acciones.grabar()
            }
        case .abrirAjustesPantalla:
            acciones.abrirAjustesDePantalla()
            // Después de dar el permiso hay que volver a abrir la app: el botón cambia.
            if case .errorAlEmpezar(let causa, let detalle, _) = t.tipo {
                tarjetas.actualizar(id: t.id, .errorAlEmpezar(causa, detalle: detalle, ajustesAbiertos: true))
            }
        case .volverAAbrir:
            acciones.volverAAbrir()
        case .elegirVentana:
            tarjetas.quitar(id: t.id)
            acciones.elegirVentana()
        case .escuchar:
            if let c = t.carpeta, let a = Grabaciones.primerArchivoDeMicrofono(en: c) { acciones.abrir(a) }
        case .detalles:
            break
        }
    }
}

/// Una tarjeta del panel (`.tarjeta` de la maqueta): arriba, bajo la cabecera, de a una. La de error va invertida.
struct VistaTarjeta: View {
    let modelo: ModeloApp
    let tarjeta: Tarjeta
    @State private var detallesAbiertos = false

    private static let grisSobreNegro = Color(red: 0xB4 / 255, green: 0xB4 / 255, blue: 0xBA / 255)
    private static let detalleSobreNegro = Color(red: 0x9C / 255, green: 0x9C / 255, blue: 0xA3 / 255)
    private static let pista = Color(red: 0xDC / 255, green: 0xDC / 255, blue: 0xE1 / 255)
    private static let filete = Color(red: 0xE1 / 255, green: 0xE1 / 255, blue: 0xE6 / 255)

    var body: some View {
        // Leer `panelAbierto` rehace la tarjeta cada vez que el panel se abre: si no, al otro día seguiría diciendo "Hoy".
        let _ = modelo.panelAbierto
        let c = contenido(tarjeta.tipo, ahora: Date())
        VStack(alignment: .leading, spacing: 0) {
            cabecera(c)
            switch tarjeta.tipo {
            case .exportando:
                exportando(c)
            default:
                if let cuerpo = c.cuerpo, !tieneObra { parrafo(cuerpo, c) }
                if tieneObra { obra(c) }
                ForEach(Array(faltas(c).enumerated()), id: \.offset) { _, linea in
                    parrafoSimple(linea, c).padding(.top, 8).padding(.leading, 24)
                }
                if let sub = c.segunda, c.invertida { subtitulo(sub) }
                acciones(c)
                if c.acciones.contains(.escuchar), let silencio = c.lineas.last { filaSilencio(silencio) }
                if detallesAbiertos, let d = c.detalle { detalle(d) }
            }
        }
        .padding(EdgeInsets(top: 14, leading: Diseno.margen, bottom: 16, trailing: Diseno.margen))
        .frame(maxWidth: .infinity, alignment: .leading)
        .filete(.top, c.invertida ? Diseno.tinta : Diseno.linea)
        .filete(.bottom, c.invertida ? Diseno.tinta : Diseno.linea)
        .background(c.invertida ? Diseno.tinta : Diseno.suave)
        .foregroundStyle(c.invertida ? Color.white : Diseno.tinta)
        .accessibilityElement(children: .contain)
    }

    // MARK: Piezas

    private var glifo: Glifo {
        switch tarjeta.tipo {
        case .lista, .videoListo: return .check
        case .rescatada, .guardando: return .salva
        case .exportando: return .exporta
        case .cortada, .detenidaPorDisco, .noGuardada, .errorAlEmpezar, .errorAlExportar, .exportacionVacia: return .alerta
        }
    }

    /// Lista y video listo llevan la miniatura de la grabación junto a sus datos.
    private var tieneObra: Bool {
        switch tarjeta.tipo {
        case .lista, .videoListo: return true
        default: return false
        }
    }

    /// Se quitan con su acción o con la ×; la de exportando con Cancelar y la de "no empezó" con el siguiente intento.
    private var conCerrar: Bool {
        switch tarjeta.tipo {
        case .exportando, .errorAlEmpezar, .guardando: return false
        default: return true
        }
    }

    /// Las faltas en palabras: en `lista`, todas menos la del micrófono mudo, que va aparte con su botón.
    private func faltas(_ c: ContenidoTarjeta) -> [String] {
        c.acciones.contains(.escuchar) ? Array(c.lineas.dropLast()) : c.lineas
    }

    private func cabecera(_ c: ContenidoTarjeta) -> some View {
        HStack(spacing: 8) {
            Icono(glifo: glifo, tamano: 16)
            Text(c.titulo)
                .font(Diseno.letra(14, .semibold))
                .tracking(Diseno.espaciado(-0.005, 14))
                .lineLimit(1)
                .lineaCSS(14)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let v = c.valor {
                Text(v).font(Diseno.letra(14, .semibold)).monospacedDigit().lineaCSS(14)
            } else if conCerrar {
                Button { modelo.tarjetas.quitar(id: tarjeta.id) } label: {
                    Icono(glifo: .x, tamano: 14, trazo: 1.6)
                        .foregroundStyle(c.invertida ? Self.grisSobreNegro : Diseno.gris)
                        .padding(2)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Cerrar"))
            }
        }
    }

    /// `.t-texto`: 12,5 pt con interlineado 1,45 y sangría de 24; los paréntesis con la duración van en gris.
    private func parrafo(_ texto: String, _ c: ContenidoTarjeta) -> some View {
        parrafoSimple(texto, c, grisParentesis: true)
            .padding(.top, 5)
            .padding(.leading, 24)
    }

    private func parrafoSimple(_ texto: String, _ c: ContenidoTarjeta, grisParentesis: Bool = false) -> some View {
        let tamano: CGFloat = 12.5
        let extra = tamano * 1.45 - Diseno.altoLinea(tamano)
        var a = AttributedString(texto)
        if grisParentesis, !c.invertida, let r = texto.range(of: #"\(\d+(:\d\d)+\)"#, options: .regularExpression),
           let rango = Range(r, in: a) {
            a[rango].foregroundColor = Diseno.gris
        }
        return Text(a)
            .font(Diseno.letra(tamano))
            .lineSpacing(extra)
            .padding(.vertical, extra / 2)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// `.t-sub` de la tarjeta de error: 12 pt gris sobre negro, interlineado 1,4.
    private func subtitulo(_ texto: String) -> some View {
        let extra = 12 * 1.4 - Diseno.altoLinea(12)
        return Text(texto)
            .font(Diseno.letra(12))
            .foregroundStyle(Self.detalleSobreNegro)
            .lineSpacing(extra)
            .padding(.vertical, extra / 2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 8 - extra / 2)
            .padding(.leading, 24)
    }

    /// `.t-obra`: la miniatura de 64 × 40 y, al lado, los datos de la grabación.
    private func obra(_ c: ContenidoTarjeta) -> some View {
        HStack(spacing: 12) {
            Miniatura(imagen: tarjeta.carpeta.flatMap { modelo.miniaturas[$0.path] })
            VStack(alignment: .leading, spacing: 1) {
                if let titulo = c.cuerpo {
                    Text(titulo).font(Diseno.letra(13, .semibold)).monospacedDigit().lineaCSS(13).lineLimit(1)
                }
                if let datos = c.segunda {
                    Text(datos).font(Diseno.letra(12)).monospacedDigit().lineaCSS(12).foregroundStyle(Diseno.gris).lineLimit(1)
                }
            }
        }
        .padding(.top, 10)
        .padding(.leading, 24)
        .task(id: tarjeta.carpeta) { if let carpeta = tarjeta.carpeta { modelo.pedirMiniatura(de: carpeta) } }
    }

    /// `.progreso` y `.t-fila`: la línea de avance y, abajo, el tiempo restante con Cancelar.
    private func exportando(_ c: ContenidoTarjeta) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Rectangle().fill(Self.pista)
                    Rectangle().fill(Diseno.tinta).frame(width: g.size.width * max(0, min(1, c.progreso ?? 0)))
                }
            }
            .frame(height: 2)
            .padding(.top, 12)
            .accessibilityElement()
            .accessibilityLabel(L("Avance"))
            .accessibilityValue(c.valor ?? "")
            HStack {
                Text(c.cuerpo ?? "").font(Diseno.letra(12.5)).lineaCSS(12.5).foregroundStyle(Diseno.gris)
                Spacer(minLength: 8)
                ForEach(Array(c.acciones.enumerated()), id: \.offset) { _, a in
                    BotonTarjeta(texto: etiqueta(a), estilo: .secundario) { modelo.ejecutar(a, en: tarjeta) }
                }
            }
            .padding(.top, 9)
        }
        .padding(.leading, 24)
    }

    /// `.t-acc`: el primer botón es el principal; "Detalles" va a la derecha y "Escuchar" en la fila del micrófono.
    @ViewBuilder private func acciones(_ c: ContenidoTarjeta) -> some View {
        let botones = c.acciones.filter { $0 != .detalles && $0 != .escuchar }
        let conDetalles = c.acciones.contains(.detalles)
        if !botones.isEmpty || conDetalles {
            HStack(spacing: 8) {
                ForEach(Array(botones.enumerated()), id: \.offset) { i, a in
                    BotonTarjeta(texto: etiqueta(a), estilo: i > 0 ? .secundario : (c.invertida ? .principalInvertido : .principal),
                                 noDisponible: motivoSinAccion(a, en: tarjeta.tipo, grabando: modelo.grabando, exportando: modelo.exportacion != nil)) {
                        modelo.ejecutar(a, en: tarjeta)
                    }
                }
                Spacer(minLength: 8)
                if conDetalles {
                    Button { detallesAbiertos.toggle() } label: {
                        HStack(spacing: 4) {
                            Text(etiqueta(.detalles)).font(Diseno.letra(12.5, .medium)).lineaCSS(12.5)
                            Icono(glifo: .chev, tamano: 12, trazo: 2).rotationEffect(.degrees(detallesAbiertos ? 180 : 0))
                        }
                        .foregroundStyle(c.invertida ? Self.grisSobreNegro : Diseno.tinta)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(detallesAbiertos ? .isSelected : [])
                }
            }
            .padding(.top, 12)
            .padding(.leading, 24)
        }
    }

    /// `.t-alerta`: "El micrófono no captó sonido" con "Escuchar", bajo una línea fina.
    private func filaSilencio(_ texto: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(Self.filete).frame(height: 1).padding(.leading, 24)
            HStack(spacing: 8) {
                Icono(glifo: .micX, tamano: 16)
                Text(texto).font(Diseno.letra(12.5, .medium)).lineaCSS(12.5).frame(maxWidth: .infinity, alignment: .leading)
                Button { modelo.ejecutar(.escuchar, en: tarjeta) } label: {
                    Text(etiqueta(.escuchar)).font(Diseno.letra(12.5, .medium)).lineaCSS(12.5).padding(.vertical, 4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 11)
        }
        .padding(.top, 12)
    }

    /// El detalle técnico que despliega "Detalles".
    private func detalle(_ texto: String) -> some View {
        Text(texto)
            .font(Diseno.letra(11.5))
            .foregroundStyle(Self.detalleSobreNegro)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 10)
            .padding(.leading, 24)
    }
}

/// Miniatura de 64 × 40 de la grabación (`.t-obra .mini`); en blanco mientras se carga.
private struct Miniatura: View {
    var imagen: NSImage?

    var body: some View {
        ZStack {
            Color.white
            if let imagen {
                Image(nsImage: imagen).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
            }
        }
        .frame(width: 64, height: 40)
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.black.opacity(0.22), lineWidth: 0.5))
        .accessibilityHidden(true)
    }
}

/// `.btn-p` y `.btn-s`: 28 pt de alto, esquinas de 7 pt, 12,5 pt. El principal va en tinta (o en blanco sobre la tarjeta negra).
struct BotonTarjeta: View {
    enum Estilo { case principal, principalInvertido, secundario }
    var texto: String
    var estilo: Estilo
    /// Si no está disponible, el botón queda inactivo con esta ayuda.
    var noDisponible: NoDisponible? = nil
    var accion: () -> Void

    var body: some View {
        Button(action: accion) {
            Text(texto)
                .font(Diseno.letra(12.5, estilo == .secundario ? .medium : .semibold))
                .lineaCSS(12.5)
                .foregroundStyle(estilo == .principal ? Color.white : Diseno.tinta)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(fondo)
                .contentShape(RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .fixedSize()
        .disabled(noDisponible != nil)
        .opacity(noDisponible == nil ? 1 : 0.4)
        .help(noDisponible.map { Seer.texto($0) } ?? "")
    }

    @ViewBuilder private var fondo: some View {
        switch estilo {
        case .principal:
            RoundedRectangle(cornerRadius: 7).fill(Diseno.tinta)
        case .principalInvertido:
            RoundedRectangle(cornerRadius: 7).fill(Color.white)
        case .secundario:
            RoundedRectangle(cornerRadius: 7).fill(Color.white)
                .shadow(color: .black.opacity(0.08), radius: 0.5, y: 0.5)
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.black.opacity(0.22), lineWidth: 0.5))
        }
    }
}
