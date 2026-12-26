// SitzungTexte.swift — Texte der Sitzung für Teilform und Speicherplätze (Ausbau Teil R), zweisprachig wie Texte.swift.
import TeilerKit

extension T {
    static var nurEinMonitorGeteilt: String {
        L("Es kann nur ein Monitor zugleich geteilt werden.", "Only one display can be split at a time.")
    }
    static var zuVieleBereiche: String {
        L("Höchstens \(Teilform.hoechstensGesamt) Bereiche zusammen.", "At most \(Teilform.hoechstensGesamt) areas in total.")
    }
    static var platzUngueltig: String {
        L("Dieser Speicherplatz enthält eine ungültige Aufteilung.", "This slot contains an invalid layout.")
    }
    static var platzMonitorFehlt: String {
        L("Ein Monitor dieses Speicherplatzes ist nicht angeschlossen.", "A display of this slot is not connected.")
    }
    static var platzNichtGestartet: String {
        L("Speicherplatz nicht gestartet — der Bildschirm war gesperrt.", "Slot not started — the screen was locked.")
    }
    static var platzStartetGleich: String {
        L("Der gewählte Speicherplatz startet gleich — bitte einen Moment warten.",
          "The chosen slot starts in a moment — please wait.")
    }
    static var platzAnderesMonitorset: String {
        L("Speicherplatz nicht gestartet — es sind andere Monitore angeschlossen als beim Speichern.",
          "Slot not started — different displays are connected than when it was saved.")
    }
}
