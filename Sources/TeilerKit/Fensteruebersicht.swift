// Fensteruebersicht.swift — Plan „Fensterbuch“ §7 A1: Ist die Fensterübersicht (Mission Control) offen?
// Gemessen 13.12.2026 (macOS 27.2, `probelauf/messung-fensteruebersicht-2026-12-13/`): Solange sie offen ist, liegt in der
// Fensterliste (`.optionOnScreenOnly`, ohne Schreibtisch-Elemente) je Bildschirm ein Fenster des Besitzers „WindowManager“
// auf Ebene 14 („Spaces Bar“) — 5 von 5 Öffnungen, sonst nie. Andere Ebenen (0, 2, 19) sind unzuverlässig: NUR Ebene 14.

import CoreGraphics
import Foundation

public enum Fensteruebersicht {
    /// Wahr, wenn ein Eintrag der Fensterliste dem Besitzer „WindowManager“ gehört UND auf Ebene 14 liegt.
    public static func offen(_ liste: [[String: Any]]) -> Bool {
        liste.contains { e in
            (e[kCGWindowOwnerName as String] as? String) == "WindowManager"
                && (e[kCGWindowLayer as String] as? NSNumber)?.intValue == 14
        }
    }
}
