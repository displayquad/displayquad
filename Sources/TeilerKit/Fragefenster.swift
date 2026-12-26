// Fragefenster.swift — zeigt macOS gerade eine Frage (z. B. „… möchte die Systemauswahl für private Fenster umgehen“)?
// Gemessen am 23.12.2026 (macOS 27.3): Diese Frage zeigt der Prozess „UserNotificationCenter“, Ebene 8, 521×580, rund 0,4 s nach
// dem ersten Bildzugriff (`replayd` stellt sie über CFUserNotification; sein Name gilt vorsorglich mit). „… möchte den Bildschirm
// aufnehmen“ und „… möchte diesen Mac steuern“ zeigt „universalAccessAuthWarn“, Ebene 0, 463×181; das Fenster bleibt stehen,
// auch wenn die Erlaubnis schon erteilt ist. Auf dem geparkten Monitor wäre jedes davon unerreichbar.

import CoreGraphics
import Foundation

public enum Fragefenster {
    public static let besitzer: Set<String> = ["UserNotificationCenter", "universalAccessAuthWarn", "replayd"]
    /// Kleinere Fenster (unsichtbare Hilfsfenster) sind keine Frage.
    public static let mindestgroesse = CGSize(width: 150, height: 80)

    public static func istFrage(besitzer name: String, ebene: Int, groesse: CGSize) -> Bool {
        besitzer.contains(name) && ebene >= 0
            && groesse.width >= mindestgroesse.width && groesse.height >= mindestgroesse.height
    }
}
