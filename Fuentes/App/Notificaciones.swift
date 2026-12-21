import Foundation
import AppKit
import UserNotifications

/// Sin delegado, macOS no muestra las notificaciones mientras la app está al frente (por ejemplo con el panel abierto).
/// También atiende "Mostrar": la acción de la notificación y el clic en ella muestran la grabación en el Finder.
final class DelegadoNotificaciones: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let id = response.actionIdentifier
        if id == Notificaciones.accionMostrar || id == UNNotificationDefaultActionIdentifier,
           let ruta = response.notification.request.content.userInfo[Notificaciones.claveRuta] as? String {
            let url = URL(fileURLWithPath: ruta)
            DispatchQueue.main.async { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
        completionHandler()
    }
}

/// Notificaciones del sistema: complemento de las tarjetas del panel, nunca el único canal.
/// Nunca se piden solas: `pedir()` es solo para Ajustes.
enum Notificaciones {
    fileprivate static let accionMostrar = "mostrar"
    fileprivate static let claveRuta = "ruta"
    private static let categoria = "grabacion"
    private static let delegado = DelegadoNotificaciones()

    /// Se llama al arrancar la app de la barra de menús (el centro guarda el delegado sin retenerlo: vive aquí).
    /// Registra la categoría con la acción "Mostrar".
    static func instalarDelegado() {
        let centro = UNUserNotificationCenter.current()
        centro.delegate = delegado
        let mostrar = UNNotificationAction(identifier: accionMostrar, title: L("Mostrar"), options: [])
        centro.setNotificationCategories([
            UNNotificationCategory(identifier: categoria, actions: [mostrar], intentIdentifiers: [], options: [])
        ])
    }

    /// Lo que decidió la persona en el sistema; no pide nada.
    static func estado() async -> EstadoPermiso {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: return .permitido
        case .denied: return .negado
        default: return .sinPedir
        }
    }

    /// Pide el permiso (solo desde Ajustes). `true` si quedó permitido.
    static func pedir() async -> Bool {
        do { return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
        catch {
            NSLog("Autorización de notificaciones: \(error.localizedDescription)")
            return false
        }
    }

    /// Publica la notificación solo si ya están permitidas; con "Mostrar" que muestra `mostrar` en el Finder.
    static func notificar(_ n: Notificacion, mostrar: URL) {
        let texto = contenido(n)
        Task {
            guard await estado() == .permitido else { return }
            let c = UNMutableNotificationContent()
            c.title = texto.titulo
            c.body = texto.cuerpo
            c.categoryIdentifier = categoria
            c.userInfo = [claveRuta: mostrar.path]
            do { try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil)) }
            catch { NSLog("No pude publicar la notificación: \(error.localizedDescription)") }
        }
    }
}
