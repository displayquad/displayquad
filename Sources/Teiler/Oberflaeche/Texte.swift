// Texte.swift — alle Texte der Oberfläche paarweise Deutsch / Englisch (Menü, Fenster, Rückfrage, Erlaubnisse).
// Das Protokoll bleibt Deutsch: dafür gibt es feste deutsche Fassungen ohne `L` (z. B. `T.endgrundProtokoll`).
import CoreGraphics
import Foundation
import TeilerKit

enum Sprache: String {
    case de, en

    static let schluessel = "sprache"

    /// Gewählte Sprache (UserDefaults „sprache“); fehlt sie, gilt die Systemsprache: „de…“ → Deutsch, sonst Englisch.
    static var aktuell: Sprache {
        get {
            if let roh = UserDefaults.standard.string(forKey: schluessel), let s = Sprache(rawValue: roh) { return s }
            return (Locale.preferredLanguages.first ?? "").hasPrefix("de") ? .de : .en
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: schluessel) }
    }
}

/// Wohin die Fenster beim Beenden der Teilung kommen: dorthin, wo sie in der Teilung lagen (Standard), oder dorthin,
/// wo sie vor dem Start lagen. UserDefaults „fensterBeimEnde“; fehlt der Wert oder ist er unbekannt, gilt `.teilung`.
enum FensterBeimEnde: String {
    case teilung, start

    static let schluessel = "fensterBeimEnde"

    static var aktuell: FensterBeimEnde {
        get {
            UserDefaults.standard.string(forKey: schluessel).flatMap(FensterBeimEnde.init(rawValue:)) ?? .teilung
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: schluessel) }
    }
}

/// Wählt den Text der aktiven Sprache. Bewusst nicht `@MainActor`: auch Hintergrund-Code liest Texte.
func L(_ de: String, _ en: String) -> String {
    Sprache.aktuell == .de ? de : en
}

enum T {
    // Menüleiste
    static var menueSymbolBeschreibung: String { L("Bildschirm teilen", "Split Display") }
    static var menueTeilungBeenden: String { L("Teilung beenden (⌃⌥⌘Esc)", "End Split (⌃⌥⌘Esc)") }
    static var menueFensterOeffnen: String { L("Fenster öffnen …", "Open Window…") }
    static var menueAppBeenden: String { L("App beenden", "Quit App") }

    // Fenster
    static var fensterTitel: String { L("Bildschirm teilen", "Split Display") }
    static var welcheMonitore: String { L("Welche Monitore?", "Which displays?") }
    static var wieAufteilen: String { L("Wie aufteilen?", "How to split?") }
    static var wieVielPasst: String { L("Wie viel soll auf einen Bereich passen?", "How much should fit in one area?") }
    static var teilen: String { L("Teilen", "Split") }
    static func bereicheTeilen(_ n: Int) -> String { L("\(n) Bereiche teilen", "Split into \(n) areas") }
    static var zurueckJederzeit: String {
        L("Zurück: ⌃⌥⌘Esc oder Menü „Teilung beenden“.", "Revert: ⌃⌥⌘Esc or menu “End Split”.")
    }
    static var fensterBeimEndeTitel: String { L("Beim Beenden kommen die Fenster", "When you end the split, windows go") }
    static var fensterBeimEndeTeilung: String { L("dorthin, wo sie in der Teilung lagen", "where they were in the split") }
    static var fensterBeimEndeStart: String { L("dorthin, wo sie vor dem Start lagen", "where they were before you started") }
    static var fensterBeimEndeErklaerung: String {
        L("Neu geöffnete Fenster kommen immer dorthin, wo sie in der Teilung lagen. Nach Deckel zu/auf oder Ruhezustand kehrt jedes Fenster in seinen Bereich zurück, sobald die Teilung wiederkommt.",
          "Windows opened during the split always go where they were in the split. After closing/opening the lid or sleep, every window returns to its area once the split is back.")
    }
    static var nichtMoeglich: String { L("bei diesem Bildschirm nicht möglich", "not possible on this display") }
    static var hauptbildschirm: String { L("Hauptbildschirm", "Main display") }
    static var eingebaut: String { L("MacBook-Bildschirm", "MacBook display") }
    static var bildschirm: String { L("Bildschirm", "Display") }
    /// 25 s gemessen: Rückkehr nach dem Aufklappen, Abnahme 3 (`plaene/monitor-faellt-weg.md` §6).
    static var macbookBesserNicht: String {
        L("Empfehlung: Den MacBook-Bildschirm nur teilen, wenn es sein muss. Ist er geteilt, baut sich nach jedem Aufklappen alles neu auf (etwa 25 Sekunden).",
          "Recommendation: Split the MacBook display only if you need to. If it is split, everything is set up again each time you open the lid (about 25 seconds).")
    }
    static var teilungLaeuft: String {
        L("Eine Teilung läuft. Für eine andere Wahl zuerst die Teilung beenden.", "A split is running. To change the choice, end the split first.")
    }
    static var appBeendenFenster: String { L("⏻ App beenden", "⏻ Quit App") }
    /// Fensterfassung des Menüpunkts „Teilung beenden“ — ohne Tastenkürzel.
    static var teilungBeendenFenster: String { L("Teilung beenden", "End Split") }
    static var wirdBeendet: String { L("Wird beendet …", "Ending…") }

    static var aufnahmeKurz: String { L("Aufnahme", "Recording") }

    // Baukasten (Entwurf 2b)
    static func vonInsgesamt(_ n: Int) -> String {
        L("\(n) von \(Teilform.hoechstensGesamt) insgesamt", "\(n) of \(Teilform.hoechstensGesamt) in total")
    }
    static func vonAufMonitor(_ n: Int) -> String {
        L("\(n) von \(Teilform.hoechstensJeMonitor) auf diesem Monitor", "\(n) of \(Teilform.hoechstensJeMonitor) on this display")
    }
    static func bereicheAnzahl(_ n: Int) -> String { bereicheAnzahl(String(n)) }
    static func bereicheAnzahl(_ n: String) -> String { L("\(n) Bereiche", "\(n) areas") }
    static var ungeteilt: String { L("ungeteilt", "not split") }
    static var nichtGeteilt: String { L("Nicht geteilt — dieser Monitor bleibt, wie er ist.", "Not split — this display stays as it is.") }
    static var linienHinweis: String { L("Breite und Höhe: Linien im Bild ziehen", "Width and height: drag the lines") }
    static var spaltenNebeneinander: String { L("Spalten nebeneinander", "Columns side by side") }
    static var bereicheUebereinander: String { L("Bereiche übereinander", "Areas stacked") }
    static var gleichBreit: String { L("Gleich breit", "Equal widths") }
    static var gleichHoch: String { L("Gleich hoch", "Equal heights") }
    static var einBereichWeniger: String { L("Ein Bereich weniger", "One area fewer") }
    static var einBereichMehr: String { L("Ein Bereich mehr", "One more area") }
    static var hoechstensUebereinander: String { L("Höchstens 3 übereinander", "At most 3 stacked") }
    static var hoechstensJeMonitor: String {
        L("Höchstens \(Teilform.hoechstensJeMonitor) auf einem Monitor", "At most \(Teilform.hoechstensJeMonitor) on one display")
    }
    static var hoechstensGesamt: String {
        L("Höchstens \(Teilform.hoechstensGesamt) insgesamt", "At most \(Teilform.hoechstensGesamt) in total")
    }
    static var hoechstensGesamtBitte: String {
        L("Höchstens \(Teilform.hoechstensGesamt) Bereiche insgesamt — bitte woanders weniger.",
          "At most \(Teilform.hoechstensGesamt) areas in total — please use fewer elsewhere.")
    }
    static var zuKleinTipp: String {
        L("Weniger übereinander, breitere Spalten oder eine andere Stufe wählen.",
          "Stack fewer areas, widen the columns or choose another level.")
    }
    static func andererMonitorGehtNicht(_ name: String) -> String {
        L("„\(name)“: diese Aufteilung geht dort so nicht.", "“\(name)”: this split is not possible there.")
    }

    // Linien ziehen
    static var linienZiehen: String { L("Linien ziehen:", "Drag lines:") }
    static var linienRaster: String { L("Raster", "Grid") }
    static var linienFrei: String { L("Frei", "Free") }
    static var rastetEin: String { L("rastet bei ¼, ⅓, ½, ⅔ und ¾ ein", "snaps to ¼, ⅓, ½, ⅔ and ¾") }
    static var jedeStelle: String { L("jede Stelle ist möglich", "any position works") }
    static var zahlenZeigen: String {
        L("Die Zahlen zeigen, wie groß jeder Bereich wirkt.", "Each area behaves like a display of the size shown.")
    }
    static var pfeiltasten: String {
        L("Pfeiltasten verschieben die Linie um 1 Punkt, mit ⇧ um 10.", "Arrow keys move the line by 1 point, or by 10 with ⇧.")
    }
    static var imRasterFest: String {
        L("Im Raster geht hier keine andere Stelle. Mit „Frei“ lässt sich die Linie ziehen.",
          "The grid allows no other position here. Choose “Free” to move this line.")
    }
    static var linieFest: String {
        L("Diese Linie ist fest, sonst würde ein Bereich zu klein.", "This line can’t move: an area would become too small.")
    }
    /// Schild beim Ziehen, aus den Anteilen (12 000stel) der zwei Nachbarn: „⅓  |  ⅔“, „oben 40,0 %  |  unten 60,0 %“.
    static func linienschild(_ a: Int, _ b: Int, uebereinander: Bool, raster: Bool) -> String {
        let brueche = [3_000: "¼", 4_000: "⅓", 6_000: "½", 8_000: "⅔", 9_000: "¾"]
        func anteil(_ x: Int) -> String {
            if raster, let bruch = brueche[x] { return bruch }
            let zahl = String(format: "%.1f", Double(x) * 100 / Double(Teilform.ganz))
            return L(zahl.replacingOccurrences(of: ".", with: ",") + " %", zahl + "%")
        }
        return uebereinander ? "\(oben) \(anteil(a))  |  \(unten) \(anteil(b))" : "\(anteil(a))  |  \(anteil(b))"
    }

    // Speicherplätze (Entwurf 2b)
    static var gespeichertFuerSet: String { L("Gespeichert für dieses Monitorset", "Saved for these displays") }
    static var speichern: String { L("Speichern", "Save") }
    static var frei: String { L("frei", "free") }
    static var hierSpeichern: String { L("Hier speichern", "Save here") }
    static var geradeImFenster: String { L("gerade im Fenster", "as in the window") }
    static var alleBelegt: String {
        L("Alle \(Platz.anzahlJeSet) Plätze belegt — einen über ⋯ überschreiben.",
          "All \(Platz.anzahlJeSet) slots are taken — overwrite one via ⋯.")
    }
    static func schonGespeichert(_ n: Int) -> String { L("Liegt schon auf Platz \(n).", "Already saved in slot \(n).") }
    static var nichtsZuSpeichern: String { L("Erst einen Monitor aufteilen.", "Split a display first.") }
    static var platzLadenTipp: String {
        L("Klicken holt diese Aufteilung ins Fenster — „Teilen“ startet sie", "Click to load this split — “Split” starts it")
    }
    static var platzLadenGesperrt: String {
        L("Während einer Teilung gesperrt — im Menü oben startet ein Klick einen Platz sofort",
          "Locked while a split is running — in the menu, a click starts a slot right away")
    }
    static var mehrTipp: String { L("Überschreiben oder löschen", "Overwrite or delete") }
    static var ueberschreibenMenue: String { L("Mit aktueller Aufteilung überschreiben …", "Overwrite with current split…") }
    static var loeschenMenue: String { L("Löschen …", "Delete…") }
    static func frageUeberschreiben(_ n: Int, _ name: String) -> String {
        L("Platz \(n) „\(name)“ mit der aktuellen Aufteilung überschreiben?", "Overwrite slot \(n) “\(name)” with the current split?")
    }
    static func frageLoeschen(_ n: Int, _ name: String) -> String {
        L("Platz \(n) „\(name)“ löschen?", "Delete slot \(n) “\(name)”?")
    }
    static var abbrechen: String { L("Abbrechen", "Cancel") }
    static var ueberschreiben: String { L("Überschreiben", "Overwrite") }
    static var loeschen: String { L("Löschen", "Delete") }
    static var nochNichtsGespeichert: String {
        L("Für diese Monitore ist noch nichts gespeichert", "Nothing saved for these displays yet")
    }

    // Autostart (Knopf im Fenster; Haken grün = eingeschaltet)
    static var autostart: String { L("Beim Anmelden starten", "Launch at Login") }
    static var autostartWartet: String {
        L("Wartet auf Erlaubnis — in den Systemeinstellungen unter „Anmeldeobjekte“ erlauben.",
          "Waiting for approval — allow it in System Settings under “Login Items”.")
    }

    /// „1920 × 1080“ — in beiden Sprachen gleich.
    static func groesse(_ breite: Int, _ hoehe: Int) -> String { "\(breite) × \(hoehe)" }

    static func stufe(_ s: Stufe) -> String {
        switch s {
        case .groesser: L("Größer", "Larger")
        case .wieHeute: L("Wie heute", "As today")
        case .mehr: L("Mehr", "More")
        case .nochMehr: L("Noch mehr", "Even more")
        case .amMeisten: L("Am meisten", "Most")
        }
    }

    // Lage-Wörter bei gleichnamigen Monitoren
    static var links: String { L("links", "left") }
    static var rechts: String { L("rechts", "right") }
    static var oben: String { L("oben", "top") }
    static var unten: String { L("unten", "bottom") }
    static var mitte: String { L("Mitte", "middle") }
    static func nummer(_ n: Int) -> String { L("Nr. \(n)", "No. \(n)") }

    // Erlaubnisse
    static var bildschirmaufnahme: String { L("Bildschirmaufnahme", "Screen Recording") }
    static var kurzbefehlKurz: String { L("Kurzbefehl", "Shortcut") }
    static var kurzbefehlErklaerung: String {
        L("DisplayQuad stellt Fenster mit einem Kurzbefehl in ihre Bereiche.",
          "DisplayQuad uses a shortcut to place windows in their areas.")
    }
    /// Wortlaut wie der Knopf in Apples App Kurzbefehle.
    static var kurzbefehlHinzufuegen: String { L("Kurzbefehl hinzufügen", "Add Shortcut") }
    static var erlauben: String { L("Erlauben", "Allow") }
    static var erlaubnisHinweis: String {
        L("Steht der Schalter an und es bleibt ✗: Eintrag mit „−“ entfernen und neu erlauben.",
          "If the switch is on and it still shows ✗: remove the entry with “−” and allow it again.")
    }

    // Rückfrage
    static var rueckfrageTitel: String { L("Aufteilung behalten?", "Keep this split?") }
    static func zurueckIn(_ sekunden: Int) -> String { L("Zurück in \(sekunden) s", "Reverting in \(sekunden) s") }
    static var zurueck: String { L("Zurück", "Revert") }
    static var behalten: String { L("Behalten", "Keep") }
    static var wartetAufBild: String { L("Die Bereiche bauen ihr Bild auf …", "The areas are building up their picture …") }

    // Hinweisfenster (Z3c; Plan „Hinweisfenster“ 1.3 H2/H3/F)
    static var wartenAufbau: String { L("Bildschirme werden aufgebaut", "Setting up displays") }
    static var wartenAbbau: String { L("Bildschirme werden abgebaut", "Removing displays") }
    static var wartenFertig: String { L("Fertig – Sie können weiterarbeiten", "Done – you can continue working") }
    static var wartenFuss: String {
        L("Bitte noch nicht weiterarbeiten – dieses Fenster schließt sich, sobald alles fertig ist.",
          "Please don’t continue working yet – this window closes as soon as everything is done.")
    }
    static var wartenFussAbbau: String {
        L("Ihr Monitor ist gleich wieder frei. DisplayQuad räumt im Hintergrund auf und ordnet zum Schluss die Fenster.",
          "Your display will be free again in a moment. DisplayQuad tidies up in the background and arranges the windows last.")
    }
    static func warteschritt(_ s: Warteschritt) -> String {
        switch s {
        case .bereicheSchliessen: return L("Bereiche schließen", "Closing the areas")
        case .macOrdnet: return L("Warten, bis macOS die Bildschirme neu geordnet hat", "Waiting for macOS to rearrange the displays")
        case .fensterZurueck: return L("Fenster an ihren Platz zurückstellen", "Moving windows back")
        case .ruhigWarten: return L("Bild prüfen und kurz warten", "Checking the picture")
        case .bereicheAnlegen: return L("Bereiche anlegen", "Creating the areas")
        case .fensterStellen: return L("Fenster in ihre Bereiche stellen", "Placing windows in their areas")
        case .bildPruefen: return L("Bild der Bereiche prüfen", "Checking the picture in the areas")
        case .nacharbeitFenster: return L("Übrige Fenster stellen", "Placing remaining windows")
        }
    }
}

// MARK: - Sitzung (Aufgabe G): Hinweise beim Start, Endgründe
extension T {
    static var keinMonitorGewaehlt: String { L("Bitte zuerst einen Monitor wählen.", "Please choose a display first.") }
    static var fehltBildschirmaufnahme: String {
        L("Teilen geht erst mit der Erlaubnis „Bildschirmaufnahme“.", "Splitting needs the “Screen Recording” permission.")
    }
    static var fehltKurzbefehl: String {
        L("Teilen geht erst mit dem Kurzbefehl „DisplayQuad“. Bitte unten auf „Kurzbefehl hinzufügen“ klicken.",
          "Splitting needs the “DisplayQuad” shortcut. Please click “Add Shortcut” below.")
    }
    /// Der Kurzbefehl ist da, antwortet aber nicht (Schritt 1: Leerlauf vor dem ersten Eingriff).
    static var kurzbefehlAntwortetNicht: String {
        L("Der Kurzbefehl „DisplayQuad“ antwortet nicht. Bitte teilen Sie noch einmal. Hilft das nicht, löschen Sie ihn in der App Kurzbefehle und klicken Sie hier unten auf „Kurzbefehl hinzufügen“.",
          "The “DisplayQuad” shortcut isn’t responding. Please split again. If that doesn’t help, delete it in the Shortcuts app and click “Add Shortcut” below.")
    }
    /// Nach dem Ende: Vollbild bleibt Vollbild und liegt als eigener Schreibtisch auf seinem Monitor. Hier alle auf demselben.
    static func vollbildNachEnde(anzahl: Int, bildschirm: String) -> String {
        anzahl == 1
            ? L("1 Vollbild-Fenster liegt jetzt auf „\(bildschirm)“. Sie erreichen es mit ⌃→ oder durch Wischen mit drei Fingern.",
                "1 full-screen window is now on “\(bildschirm)”. To get to it, press ⌃→ or swipe with three fingers.")
            : L("\(anzahl) Vollbild-Fenster liegen jetzt auf „\(bildschirm)“. Sie erreichen sie mit ⌃→ oder durch Wischen mit drei Fingern.",
                "\(anzahl) full-screen windows are now on “\(bildschirm)”. To get to them, press ⌃→ or swipe with three fingers.")
    }
    /// Dasselbe, auf mehrere Monitore verteilt (immer Mehrzahl).
    static func vollbilderNachEnde(anzahl: Int) -> String {
        L("\(anzahl) Vollbild-Fenster liegen jetzt auf ihren Monitoren neben dem Schreibtisch. Sie erreichen sie mit ⌃→ oder durch Wischen mit drei Fingern.",
          "\(anzahl) full-screen windows are now on their displays, next to the desktop. To get to them, press ⌃→ or swipe with three fingers.")
    }
    /// Ein Vollbild liegt auf dem beiseitegestellten Monitor (nur wenn beim Start kein Bereich frei war).
    static func vollbildAufPark(_ app: String) -> String {
        L("Ein Vollbild-Fenster von „\(app)“ ist gerade nicht zu sehen. Klicken Sie im Dock auf \(app) und drücken Sie ⌃⌘F, dann holt DisplayQuad das Fenster in einen Bereich. Oder beenden Sie die Teilung.",
          "A full-screen window of “\(app)” is out of sight right now. Click \(app) in the Dock and press ⌃⌘F, and DisplayQuad brings the window into an area. Or end the split.")
    }
    static var halterFehlt: String {
        L("Das Hilfsprogramm „teiler-halter“ fehlt neben der App — bitte die App neu installieren.",
          "The helper program “teiler-halter” is missing next to the app — please reinstall the app.")
    }
    static var notausGehtNicht: String {
        L("Das Notaus-Kürzel ⌃⌥⌘Esc ließ sich nicht anmelden — ohne diesen Rückweg wird nicht geteilt.",
          "The emergency shortcut ⌃⌥⌘Esc could not be registered — without this way back, splitting will not start.")
    }
    static var monitorFehlt: String { L("Der gewählte Monitor ist nicht angeschlossen.", "The chosen display is not connected.") }
    static var spiegelung: String {
        L("Ein Bildschirm wird gespiegelt — bitte zuerst die Spiegelung ausschalten (Systemeinstellungen → Displays).",
          "A display is mirrored — please turn mirroring off first (System Settings → Displays).")
    }
    static var keineEigenenSpaces: String {
        L("Bitte „Monitore verwenden verschiedene Spaces“ einschalten (Systemeinstellungen → Schreibtisch & Dock) und neu anmelden.",
          "Please turn on “Displays have separate Spaces” (System Settings → Desktop & Dock), then log out and back in.")
    }
    static func vollbild(_ apps: [String]) -> String {
        L("Auf diesem Monitor ist ein Vollbild-Fenster offen (\(apps.joined(separator: ", "))). Bitte zuerst das Vollbild verlassen.",
          "A full-screen window is open on this display (\(apps.joined(separator: ", "))). Please leave full screen first.")
    }
    /// `automatisch`: Wiederaufbau — die Teilung kommt nach der Antwort von selbst.
    static func macOSFrageOffen(automatisch: Bool) -> String {
        automatisch
            ? L("macOS zeigt gerade eine Frage. Bitte beantworten (bei DisplayQuad: „Erlauben“) — die Teilung kommt danach von selbst wieder.",
                "macOS is asking you a question. Please answer it (for DisplayQuad, choose “Allow”) — the split then comes back by itself.")
            : L("macOS zeigt gerade eine Frage. Bitte zuerst beantworten (bei DisplayQuad: „Erlauben“), dann erneut teilen.",
                "macOS is asking you a question. Please answer it first (for DisplayQuad, choose “Allow”), then split again.")
    }
    static func halterStartetNicht(_ grund: String) -> String {
        L("Das Hilfsprogramm startet nicht (\(grund)).", "The helper program does not start (\(grund)).")
    }
    static var bereicheUnvollstaendig: String {
        L("Das Hilfsprogramm meldete nicht alle Bereiche.", "The helper program did not report all areas.")
    }
    static var bereicheNichtSichtbar: String { L("Die Bereiche erschienen nicht rechtzeitig.", "The areas did not appear in time.") }
    /// Eigener Hinweis (nicht hinter „Teilung beendet:“): Hilfsprogramm scheitert oder endet, bevor die Bereiche bereit sind.
    static var aufbauGescheitert: String {
        L("Die Bereiche konnten nicht aufgebaut werden. Fragt macOS nach der Lage eines Bildschirms, bitte antworten und erneut teilen. Bleibt es dabei, steht der Grund im Protokoll (~/Library/Logs/Teiler).",
          "The areas could not be set up. If macOS asks where a display should appear, please answer, then split again. If it keeps happening, the reason is in the log (~/Library/Logs/Teiler).")
    }
    /// Eigener Hinweis: Bildaufnahme oder Bildausgabe scheitert beim Start.
    static var bilduebertragungGescheitert: String {
        L("Die Bildübertragung ist gescheitert. Bitte die Erlaubnis Bildschirmaufnahme prüfen und erneut teilen.",
          "The picture could not be transferred. Please check the Screen Recording permission and split again.")
    }
    /// Mitten in einer Teilung bricht die Aufnahme meist ab, weil die Bildschirme schlafen gehen (Protokolle Dezember 2026) —
    /// darum hier kein Rat zur Erlaubnis.
    static var bilduebertragungAbgebrochen: String {
        teilungBeendet(L("die Bildübertragung brach ab", "the picture transfer was interrupted"))
    }
    static var startDauertZuLange: String { L("Der Start dauerte zu lange.", "Starting took too long.") }
    static var ausgangslageWeichtAb: String {
        L("Die Bildschirm-Anordnung ist nicht ganz wie vorher — bitte unter Systemeinstellungen → Displays nachsehen.",
          "The display arrangement is not quite as before — please check System Settings → Displays.")
    }
    static var standbild: String {
        L("Standbild erkannt: Der MacBook-Bildschirm nimmt keine neuen Bilder an. Nichts an- oder abstecken.",
          "Frozen picture detected: the MacBook display is not accepting new frames. Do not plug or unplug anything.")
    }
    // Teilung je Monitor merken (Teil C)
    static var nichtWiederhergestellt: String {
        L("Teilung nicht wiederhergestellt — bitte von Hand teilen.", "Split not restored — please split manually.")
    }
    static var gemerkteTeilungNichtMoeglich: String {
        L("Die gemerkte Teilung geht an diesem Monitor so nicht mehr — bitte von Hand teilen.",
          "The remembered split is no longer possible on this display — please split manually.")
    }
    static func teilenMonitorUnbekannt(_ m: String) -> String {
        L("Startparameter --teilen: Monitor „\(m)“ nicht gefunden.", "Launch argument --teilen: display “\(m)” not found.")
    }
    /// Einige Gründe sind schon ganze Sätze mit Punkt — dann keinen zweiten anhängen.
    static func teilungBeendet(_ grund: String) -> String {
        let g = grund.hasSuffix(".") ? String(grund.dropLast()) : grund
        return L("Teilung beendet: \(g).", "Split ended: \(g).")
    }

    static func endgrund(_ g: Endgrund) -> String {
        switch g {
        case .nutzer: L("auf Wunsch", "on request")
        case .nichtBestaetigt: L("nicht bestätigt", "not confirmed")
        case .notaus: L("Notaus ⌃⌥⌘Esc", "emergency stop ⌃⌥⌘Esc")
        case .haenger: L("die App reagierte nicht", "the app stopped responding")
        case .zeitlimit: L("Zeitlimit erreicht", "time limit reached")
        case .ruhezustandOderSperre: L("Ruhezustand oder Sperre", "sleep or lock")
        case .bildschirmGeaendert: L("Bildschirme wurden geändert", "displays were changed")
        case .halterBeendet: L("das Hilfsprogramm wurde unerwartet beendet", "the helper program quit unexpectedly")
        case .fehler(let text): text
        }
    }

    /// Feste deutsche Fassung für das Protokoll (immer Deutsch, unabhängig von der gewählten Sprache).
    /// Feste Endgründe immer Deutsch; bei `.fehler(text)` steht der Text, wie er entstand.
    static func endgrundProtokoll(_ g: Endgrund) -> String {
        switch g {
        case .nutzer: "auf Wunsch"
        case .nichtBestaetigt: "nicht bestätigt"
        case .notaus: "Notaus ⌃⌥⌘Esc"
        case .haenger: "die App reagierte nicht"
        case .zeitlimit: "Zeitlimit erreicht"
        case .ruhezustandOderSperre: "Ruhezustand oder Sperre"
        case .bildschirmGeaendert: "Bildschirme wurden geändert"
        case .halterBeendet: "das Hilfsprogramm wurde unerwartet beendet"
        case .fehler(let text): text
        }
    }

    static func aufteilungsfehler(_ f: Error) -> String {
        switch f as? Aufteilungsfehler {
        case .istGespiegelt: spiegelung
        case .unbekannterFaktor: L("Die Einstellung dieses Bildschirms wird nicht unterstützt.", "This display's setting is not supported.")
        case .stufeNurRetina: L("Diese Stufe geht nur an Retina-Bildschirmen.", "This level only works on Retina displays.")
        case .zuKlein:
            L("Ein Bereich wäre zu klein (mindestens 640 × 540 Punkte, ohne Retina 640 × 480).",
              "An area would be too small (at least 640 × 540 points, without Retina 640 × 480).")
        case .stufeNichtMoeglich:
            L("Mit dieser Stufe würden sich Bildschirme überlappen oder auseinanderrücken.",
              "With this level, displays would overlap or move apart.")
        case .keinParkplatz:
            L("Es gibt keinen freien Platz, um den Monitor während der Teilung beiseitezustellen.",
              "There is no free space to set the display aside during the split.")
        case nil: L("Aufteilung nicht möglich (\(f.localizedDescription)).", "Splitting is not possible (\(f.localizedDescription)).")
        }
    }

    static func zeigerfangfehler(_ f: Error) -> String {
        switch f as? Zeigerfangfehler {
        case .beendet: L("Der Start wurde abgebrochen.", "Starting was canceled.")
        case .threadStartetNicht: L("Der Mauszeiger-Wächter startete nicht rechtzeitig.", "The pointer guard did not start in time.")
        case nil: L("Mauszeiger-Wächter: \(f.localizedDescription)", "Pointer guard: \(f.localizedDescription)")
        }
    }
}
