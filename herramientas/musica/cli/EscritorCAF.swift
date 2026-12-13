// Escritor de CAF de la prueba de concepto (motor/Archivo.swift), sin cambios: float32 estéreo a
// 48 kHz con AVAudioFile, por partes de 65 536 cuadros. Con los mismos ajustes, los bytes del
// archivo son los de la prueba (así se comparan las huellas).

import AVFoundation
import Foundation

// MARK: - Escritor de CAF

enum ErrorArchivo: Error, CustomStringConvertible {
    case formato
    case bufer
    var description: String {
        switch self {
        case .formato: return "no se pudo crear el formato de audio"
        case .bufer: return "no se pudo crear el búfer de audio"
        }
    }
}

/// Escribe CAF float32 estéreo a 48 kHz por partes (memoria constante).
final class EscritorCAF {
    private var archivo: AVAudioFile?
    private let bufer: AVAudioPCMBuffer
    private let capacidad: Int = 65536
    private var lleno = 0
    private(set) var escritos = 0

    init(ruta: String) throws {
        let url = URL(fileURLWithPath: ruta)
        if FileManager.default.fileExists(atPath: ruta) { try FileManager.default.removeItem(at: url) }
        let ajustes: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: FRECUENCIA_MUESTREO,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        guard let proc = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: FRECUENCIA_MUESTREO,
                                       channels: 2, interleaved: false) else { throw ErrorArchivo.formato }
        archivo = try AVAudioFile(forWriting: url, settings: ajustes, commonFormat: .pcmFormatFloat32,
                                  interleaved: false)
        guard let b = AVAudioPCMBuffer(pcmFormat: proc, frameCapacity: AVAudioFrameCount(capacidad)) else {
            throw ErrorArchivo.bufer
        }
        bufer = b
    }

    func escribir(_ l: UnsafePointer<Float>, _ r: UnsafePointer<Float>, _ n: Int) throws {
        var i = 0
        while i < n {
            let k = min(n - i, capacidad - lleno)
            let dl = bufer.floatChannelData![0], dr = bufer.floatChannelData![1]
            (dl + lleno).update(from: l + i, count: k)
            (dr + lleno).update(from: r + i, count: k)
            lleno += k
            i += k
            if lleno == capacidad { try vaciar() }
        }
    }

    private func vaciar() throws {
        if lleno == 0 { return }
        bufer.frameLength = AVAudioFrameCount(lleno)
        try archivo?.write(from: bufer)
        escritos += lleno
        lleno = 0
    }

    func cerrar() throws {
        try vaciar()
        archivo = nil  // al liberarse, AVAudioFile cierra el archivo
    }
}
