import Foundation
import AppKit

func pruebasAccesibilidad() {
    prueba("accesibilidad: la misma clave devuelve la misma instancia, con marco y etiqueta nuevos") {
        let padre = NSView()
        let almacen = ElementosAccesibles()
        let a = almacen.elemento(clave: "recuadro", padre: padre, rol: .group, etiqueta: "Uno", marco: CGRect(x: 1, y: 2, width: 3, height: 4))
        let b = almacen.elemento(clave: "recuadro", padre: padre, rol: .group, etiqueta: "Dos", marco: CGRect(x: 10, y: 20, width: 30, height: 40))
        try esperar(a === b, "debía ser la misma instancia")
        try igual(b.accessibilityLabel(), "Dos")
        try igual(b.accessibilityFrameInParentSpace(), CGRect(x: 10, y: 20, width: 30, height: 40))
        try esperar(b.accessibilityParent() as AnyObject? === padre, "el padre debía quedar puesto")
        try igual(b.accessibilityRole(), NSAccessibility.Role.group)
    }
    prueba("accesibilidad: claves distintas devuelven instancias distintas") {
        let padre = NSView()
        let almacen = ElementosAccesibles()
        let a = almacen.elemento(clave: "camara", padre: padre, rol: .group, etiqueta: "A", marco: .zero)
        let b = almacen.elemento(clave: "recuadro", padre: padre, rol: .group, etiqueta: "B", marco: .zero)
        try esperar(a !== b, "debían ser instancias distintas")
    }
    prueba("accesibilidad: el valor y la ayuda quedan puestos cuando se pasan") {
        let padre = NSView()
        let almacen = ElementosAccesibles()
        let e = almacen.elemento(clave: "recuadro", padre: padre, rol: .group, etiqueta: "R", marco: .zero, valor: "2x, fijo", ayuda: "Arrástrala")
        try igual(e.accessibilityValue() as? String, "2x, fijo")
        try igual(e.accessibilityHelp(), "Arrástrala")
    }
}
