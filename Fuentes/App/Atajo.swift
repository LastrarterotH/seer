import Foundation
import AppKit
import Carbon.HIToolbox

/// Atajo global con Carbon `RegisterEventHotKey`: no pide Accesibilidad ni Monitoreo de entrada.
final class AtajoGlobal {
    private var referencia: EventHotKeyRef?
    private var manejador: EventHandlerRef?
    private var alPulsar: (() -> Void)?

    /// Registra el atajo (reemplaza el anterior). `false` si otra app ya lo usa.
    @discardableResult
    func registrar(_ atajo: Atajo, alPulsar: @escaping () -> Void) -> Bool {
        desregistrar()
        self.alPulsar = alPulsar
        if manejador == nil {
            var tipo = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let estado = InstallEventHandler(GetApplicationEventTarget(), { _, _, datos in
                guard let datos else { return OSStatus(eventNotHandledErr) }
                let yo = Unmanaged<AtajoGlobal>.fromOpaque(datos).takeUnretainedValue()
                DispatchQueue.main.async { yo.alPulsar?() }
                return noErr
            }, 1, &tipo, Unmanaged.passUnretained(self).toOpaque(), &manejador)
            guard estado == noErr else { return false }
        }
        let id = EventHotKeyID(signature: OSType(0x47524142), id: 1)    // "GRAB"
        let r = RegisterEventHotKey(atajo.tecla, atajo.modificadores, id, GetApplicationEventTarget(), 0, &referencia)
        if r != noErr { referencia = nil }
        return r == noErr
    }

    func desregistrar() {
        if let r = referencia { UnregisterEventHotKey(r); referencia = nil }
    }

    deinit {
        desregistrar()
        if let m = manejador { RemoveEventHandler(m) }
    }
}

extension AtajoGlobal {
    /// Registra el nuevo; si no se puede, vuelve a registrar el anterior y devuelve false.
    @discardableResult
    func cambiar(a nuevo: Atajo, anterior: Atajo, alPulsar: @escaping () -> Void) -> Bool {
        if registrar(nuevo, alPulsar: alPulsar) { return true }
        registrar(anterior, alPulsar: alPulsar)
        return false
    }
}
