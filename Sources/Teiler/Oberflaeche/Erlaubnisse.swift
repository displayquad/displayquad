// Erlaubnisse.swift — was zur Einrichtung fehlt, anstoßen: Aufnahme-Erlaubnis (Systemeinstellungen) und Kurzbefehl (App Kurzbefehle).
// Ob beides da ist, sagt die Sitzung (`bildschirmaufnahmeErlaubt`, `kurzbefehlDa`) — nicht diese Datei.
import AppKit
import CoreGraphics
import TeilerKit

enum Erlaubnisse {
    /// Stößt die Nachfrage von macOS an (nur beim Klick auf „Erlauben“) und öffnet die passende Seite der Systemeinstellungen.
    @MainActor static func aufnahmeErlauben() {
        _ = CGRequestScreenCaptureAccess()
        oeffne(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }

    /// Öffnet den mitgelieferten Kurzbefehl in Apples App Kurzbefehle; hinzugefügt wird er erst mit dem Klick dort.
    @MainActor static func kurzbefehlHinzufuegen() {
        guard let datei = Bundle.main.url(forResource: Kurzbefehl.name, withExtension: "shortcut") else {
            Protokoll.schreibe("Oberfläche: \(Kurzbefehl.name).shortcut fehlt in der App")
            return
        }
        oeffne(datei)
    }

    @MainActor private static func oeffne(_ ziel: URL) {
        if !NSWorkspace.shared.open(ziel) {
            Protokoll.schreibe("Oberfläche: ließ sich nicht öffnen (\(ziel.isFileURL ? ziel.lastPathComponent : ziel.absoluteString))")
        }
    }
}
