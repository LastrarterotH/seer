import Foundation
import AVFoundation
import Speech

/// La transcripción de la voz en el Mac (macOS 26 o más nuevo): `SpeechTranscriber` sobre cada archivo del micrófono, sin
/// internet y sin pedir permisos (medido el 2026-12-20: una app sin descripción de permiso transcribe igual). Si el modelo
/// del idioma no está en el Mac, macOS lo descarga una vez. Devuelve cada palabra con su tiempo en la grabación.
@available(macOS 26.0, *)
enum TranscriptorVoz {
    enum Falla: Error { case sinIdioma, sinVoz }

    /// `avance` va de 0 a 1 (en el hilo que sea).
    static func palabras(carpeta: URL, eventos: Eventos, avance: @escaping @Sendable (Double) -> Void) async throws -> [PalabraVoz] {
        // El idioma en que se usa el Mac (el primero de los preferidos); si no hay modelo para él, el de la región.
        var elegido: Locale? = nil
        if let primero = Locale.preferredLanguages.first {
            elegido = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: primero))
        }
        if elegido == nil { elegido = await SpeechTranscriber.supportedLocale(equivalentTo: Locale.current) }
        if elegido == nil { elegido = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "es_CL")) }
        guard let idioma = elegido else { throw Falla.sinIdioma }
        let archivos = archivosDeCarril(.voz, eventos: eventos).filter {
            FileManager.default.fileExists(atPath: carpeta.appendingPathComponent($0.archivo).path)
        }
        guard !archivos.isEmpty else { throw Falla.sinVoz }
        // Lo que dura cada archivo, para el avance.
        var duraciones: [Double] = []
        for a in archivos {
            let f = try? AVAudioFile(forReading: carpeta.appendingPathComponent(a.archivo))
            duraciones.append(f.map { Double($0.length) / $0.fileFormat.sampleRate } ?? 0)
        }
        let total = max(duraciones.reduce(0, +), 1)
        var hecho = 0.0
        var palabras: [PalabraVoz] = []
        for (k, a) in archivos.enumerated() {
            let u = ubicarAudio(inicio: a.inicio, pantallaInicio: eventos.pantallaInicio)
            let base = u.recorte - u.enVideo                      // tiempo del archivo = tiempo de la grabación + base
            let transcriptor = SpeechTranscriber(locale: idioma, transcriptionOptions: [], reportingOptions: [],
                                                 attributeOptions: [.audioTimeRange])
            if let pedido = try await AssetInventory.assetInstallationRequest(supporting: [transcriptor]) {
                try await pedido.downloadAndInstall()
            }
            let analizador = SpeechAnalyzer(modules: [transcriptor])
            let archivo = try AVAudioFile(forReading: carpeta.appendingPathComponent(a.archivo))
            let yaHecho = hecho, largo = max(duraciones[k], 1)
            let lector = Task { () -> [PalabraVoz] in
                var r: [PalabraVoz] = []
                for try await resultado in transcriptor.results {
                    for run in resultado.text.runs {
                        guard let rango = run.audioTimeRange else { continue }
                        let texto = String(resultado.text[run.range].characters)
                        let inicio = rango.start.seconds - base, fin = rango.end.seconds - base
                        // Lo de antes del recorte no está en el video.
                        guard fin > 0 else { continue }
                        r.append(PalabraVoz(texto: texto, inicio: max(0, inicio), fin: fin))
                    }
                    avance(min(1, (yaHecho + min(resultado.range.end.seconds, largo)) / total))
                }
                return r
            }
            try await analizador.start(inputAudioFile: archivo, finishAfterFile: true)
            palabras += try await lector.value
            hecho += duraciones[k]
            avance(min(1, hecho / total))
        }
        return palabras
    }
}
