import Foundation
import AppKit
import Carbon.HIToolbox

/// Los ids de los atajos globales de Seer: cada `AtajoGlobal` solo atiende el suyo.
enum IdAtajo {
    static let grabar: UInt32 = 1, pausa: UInt32 = 2, marcador: UInt32 = 3
}

/// Atajo global con Carbon `RegisterEventHotKey`: no pide Accesibilidad ni Monitoreo de entrada.
final class AtajoGlobal {
    private var referencia: EventHotKeyRef?
    private var manejador: EventHandlerRef?
    private var alPulsar: (() -> Void)?
    let id: UInt32

    init(id: UInt32 = IdAtajo.grabar) { self.id = id }

    /// Registra el atajo (reemplaza el anterior). `false` si otra app ya lo usa.
    @discardableResult
    func registrar(_ atajo: Atajo, alPulsar: @escaping () -> Void) -> Bool {
        desregistrar()
        self.alPulsar = alPulsar
        if manejador == nil {
            var tipo = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let estado = InstallEventHandler(GetApplicationEventTarget(), { _, evento, datos in
                guard let datos, let evento else { return OSStatus(eventNotHandledErr) }
                var pulsado = EventHotKeyID()
                let leido = GetEventParameter(evento, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                              nil, MemoryLayout<EventHotKeyID>.size, nil, &pulsado)
                let yo = Unmanaged<AtajoGlobal>.fromOpaque(datos).takeUnretainedValue()
                guard leido == noErr, pulsado.signature == OSType(0x47524142), pulsado.id == yo.id else {
                    return OSStatus(eventNotHandledErr)       // es de otro atajo de Seer: sigue a su manejador
                }
                DispatchQueue.main.async { yo.alPulsar?() }
                return noErr
            }, 1, &tipo, Unmanaged.passUnretained(self).toOpaque(), &manejador)
            guard estado == noErr else { return false }
        }
        let clave = EventHotKeyID(signature: OSType(0x47524142), id: id)    // "GRAB"
        let r = RegisterEventHotKey(atajo.tecla, atajo.modificadores, clave, GetApplicationEventTarget(), 0, &referencia)
        if r != noErr { referencia = nil }
        return r == noErr
    }

    /// Si el atajo se puede registrar ahora: lo registra y lo suelta al tiro. Ajustes lo usa para avisar de uno ocupado.
    static func probar(_ a: Atajo) -> Bool {
        var ref: EventHotKeyRef?
        let r = RegisterEventHotKey(a.tecla, a.modificadores, EventHotKeyID(signature: OSType(0x50525542), id: 0),
                                    GetApplicationEventTarget(), 0, &ref)       // "PRUB"
        if let ref { UnregisterEventHotKey(ref) }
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
