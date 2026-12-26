// Autostart.swift — Anmeldeobjekt über SMAppService (Muster ChargeLimit `Autostart.swift`; Bauplan Teil C „Autostart“, F3).
// Angelegt oder entfernt wird NUR auf Klick des Nutzers (`umschalten()` aus dem Fenster) — nie von selbst, nie beim Start.
import AppKit
import ServiceManagement
import TeilerKit

enum Autostart {
    /// Der von macOS gelesene Zustand; grüner Haken nur bei `.enabled`.
    static var status: SMAppService.Status { SMAppService.mainApp.status }

    /// Klick auf den Schalter: an → aus; „wartet auf Erlaubnis“ → Systemeinstellungen öffnen
    /// (nicht erneut registrieren); sonst → einschalten.
    static func umschalten() {
        do {
            switch status {
            case .enabled: try SMAppService.mainApp.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default: try SMAppService.mainApp.register()
            }
        } catch {
            Protokoll.schreibe("Autostart: \(error.localizedDescription)")
        }
    }

    static func erlaubenOeffnen() { SMAppService.openSystemSettingsLoginItems() }
}
