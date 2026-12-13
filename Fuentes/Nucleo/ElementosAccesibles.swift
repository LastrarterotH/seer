import AppKit

/// Guarda un `NSAccessibilityElement` por clave. Los clientes de accesibilidad (VoiceOver) retienen los elementos que
/// devuelve `accessibilityChildren()` solo de forma débil: si se crean nuevos en cada llamada, mueren al volver.
/// Aquí cada elemento se crea una vez y en cada petición se actualiza en el lugar.
final class ElementosAccesibles {
    private var porClave: [String: NSAccessibilityElement] = [:]

    /// El elemento de esa clave (el mismo mientras exista), con rol, etiqueta, marco en el espacio del padre y padre al día.
    /// El valor y la ayuda solo se ponen si se pasan; si no, se limpian para que no queden restos de una llamada anterior.
    func elemento(clave: String, padre: Any, rol: NSAccessibility.Role, etiqueta: String, marco: CGRect,
                  valor: String? = nil, ayuda: String? = nil) -> NSAccessibilityElement {
        let e: NSAccessibilityElement
        if let guardado = porClave[clave] { e = guardado } else {
            e = NSAccessibilityElement()
            porClave[clave] = e
        }
        e.setAccessibilityParent(padre)
        e.setAccessibilityRole(rol)
        e.setAccessibilityLabel(etiqueta)
        e.setAccessibilityFrameInParentSpace(marco)
        e.setAccessibilityValue(valor)
        e.setAccessibilityHelp(ayuda)
        return e
    }
}
