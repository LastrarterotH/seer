import Foundation
import AppKit
import AVFoundation
import CoreGraphics

/// Único lugar donde la app consulta y pide permisos (Ajustes, el panel y Sesion pasan por aquí).
/// Nunca se piden Accesibilidad ni Monitoreo de entrada. Las notificaciones viven en `Notificaciones`.
enum Permisos {
    /// `CGPreflightScreenCaptureAccess`: no muestra ningún cuadro. Nunca hay "sin pedir" para la pantalla.
    static func pantalla() -> EstadoPermiso {
        CGPreflightScreenCaptureAccess() ? .permitido : .negado
    }

    nonisolated(unsafe) private static var pantallaPedida = false

    /// `CGRequestScreenCaptureAccess`: una sola vez por arranque; macOS ya muestra su cuadro la primera vez.
    static func pedirPantalla() {
        guard !pantallaPedida else { return }
        pantallaPedida = true
        _ = CGRequestScreenCaptureAccess()
    }

    /// Micrófono (`.audio`) o cámara (`.video`).
    static func estado(_ medio: AVMediaType) -> EstadoPermiso {
        switch AVCaptureDevice.authorizationStatus(for: medio) {
        case .authorized: return .permitido
        case .notDetermined: return .sinPedir
        default: return .negado
        }
    }

    /// Pide el permiso (cuadro del sistema solo si aún no se pidió). `true` si queda concedido.
    static func pedir(_ medio: AVMediaType) async -> Bool {
        await AVCaptureDevice.requestAccess(for: medio)
    }

    /// Lugar de Ajustes del Sistema de ese permiso.
    static func enlace(_ medio: AVMediaType) -> URL {
        medio == .audio ? EnlacesAjustes.microfono : EnlacesAjustes.camara
    }

    /// Después de dar el permiso de pantalla macOS exige reabrir la app: abre otra copia un segundo después y cierra esta.
    static func volverAAbrir() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open \"$1\"", "sh", Bundle.main.bundlePath]
        do { try p.run() } catch { NSLog("No pude volver a abrir \(Marca.nombre): \(error.localizedDescription)"); return }
        NSApp.terminate(nil)
    }
}
