import Carbon
import TeilerKit

final class Notaus {
    private final class HandlerKontext {
        weak var notaus: Notaus?
    }

    private static let kennung = EventHotKeyID(signature: 0x5445494C, id: 1) // TEIL
    private let ausloesen: () -> Void
    private var kuerzel: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var kontext: Unmanaged<HandlerKontext>?

    init(ausloesen: @escaping () -> Void) {
        self.ausloesen = ausloesen
    }

    deinit {
        aus()
    }

    func an() -> Bool {
        if kontext?.takeUnretainedValue().notaus != nil {
            return true
        }
        aus()
        guard kuerzel == nil, handler == nil else { return false }

        let ziel = GetApplicationEventTarget()
        var ereignis = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                     eventKind: UInt32(kEventHotKeyPressed))
        let neuerKontext = Unmanaged.passRetained(HandlerKontext())
        let handlerStatus = InstallEventHandler(ziel, { _, ereignis, daten in
            guard let ereignis, let daten else {
                Protokoll.schreibe("Notaus: Ereignis ohne Daten")
                return OSStatus(eventNotHandledErr)
            }
            guard let notaus = Unmanaged<HandlerKontext>.fromOpaque(daten).takeUnretainedValue().notaus else {
                Protokoll.schreibe("Notaus: Kürzel empfangen, aber nicht mehr angemeldet")
                return OSStatus(eventNotHandledErr)
            }
            var kennung = EventHotKeyID()
            let status = GetEventParameter(ereignis, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &kennung)
            guard status == noErr else {
                Protokoll.schreibe("Notaus: GetEventParameter: OSStatus \(status)")
                return OSStatus(eventNotHandledErr)
            }
            guard kennung.signature == Notaus.kennung.signature, kennung.id == Notaus.kennung.id else {
                Protokoll.schreibe("Notaus: fremdes Kürzel (Signatur \(kennung.signature), Nummer \(kennung.id)) — nicht unseres")
                return OSStatus(eventNotHandledErr)
            }
            Protokoll.schreibe("Notaus: ⌃⌥⌘Esc empfangen")
            notaus.ausloesen()
            return noErr
        }, 1, &ereignis, neuerKontext.toOpaque(), &handler)
        guard handlerStatus == noErr else {
            neuerKontext.release()
            Protokoll.schreibe("Notaus: InstallEventHandler: OSStatus \(handlerStatus)")
            return false
        }
        kontext = neuerKontext

        let modifikatoren = UInt32(controlKey | optionKey | cmdKey)
        let kuerzelStatus = RegisterEventHotKey(UInt32(kVK_Escape), modifikatoren, Self.kennung, ziel, 0, &kuerzel)
        guard kuerzelStatus == noErr else {
            Protokoll.schreibe("Notaus: RegisterEventHotKey: OSStatus \(kuerzelStatus)")
            aus()
            return false
        }
        neuerKontext.takeUnretainedValue().notaus = self
        Protokoll.schreibe("Notaus: angemeldet (⌃⌥⌘Esc)")
        return true
    }

    func aus() {
        // Carbon kann den Kontext bis zur erfolgreichen Handler-Abmeldung weiter verwenden.
        kontext?.takeUnretainedValue().notaus = nil
        if let kuerzel {
            let status = UnregisterEventHotKey(kuerzel)
            if status == noErr {
                self.kuerzel = nil
            } else {
                Protokoll.schreibe("Notaus: UnregisterEventHotKey: OSStatus \(status)")
            }
        }
        if let handler {
            let status = RemoveEventHandler(handler)
            if status == noErr {
                self.handler = nil
                kontext?.release()
                kontext = nil
            } else {
                Protokoll.schreibe("Notaus: RemoveEventHandler: OSStatus \(status)")
            }
        }
    }
}
