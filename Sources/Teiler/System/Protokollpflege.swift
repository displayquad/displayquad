// Protokollpflege — hält das Protokoll auf rund vier Wochen (`Protokoll.begrenze`): beim App-Start und danach einmal am Tag,
// weil die App tagelang durchläuft. Läuft im Hintergrund, nie auf dem Hauptthread. Nur in der App, nicht im Halter.

import Foundation
import TeilerKit

enum Protokollpflege {
    /// Startet die Uhr. Der Aufrufer hält sie fest; ohne Halter endet sie.
    static func starten() -> DispatchSourceTimer {
        let uhr = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "Teiler.Protokollpflege", qos: .utility))
        // Wanduhr: Zeit im Ruhezustand zählt mit.
        uhr.schedule(wallDeadline: .now(), repeating: .seconds(24 * 60 * 60), leeway: .seconds(60))
        uhr.setEventHandler { pruefe() }
        uhr.resume()
        return uhr
    }

    private static func pruefe() {
        switch Protokoll.begrenze() {
        case .unveraendert: break
        case .gekuerzt(let von, let auf): Protokoll.schreibe("Protokoll: gekürzt von \(von) auf \(auf) Bytes")
        case .unvollstaendig(let fehlend): Protokoll.schreibe("Protokoll: beim Kürzen gingen \(fehlend) Bytes verloren (Schreibfehler)")
        }
    }
}
