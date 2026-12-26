import CoreGraphics
import TeilerKit

/// Alles, was die Oberfläche von einer Sitzung braucht — die einzige Verbindung zwischen Oberfläche (Aufgabe D)
/// und Sitzung (Aufgabe G). Die Oberfläche kennt nur dieses Protokoll.
@MainActor protocol SitzungSteuerung: AnyObject {
    var zustand: SitzungsZustand { get }
    var monitore: [Monitor] { get }               // ALLE Bildschirme: externe von links nach rechts, der eingebaute zuletzt
    var gewaehlteUUID: String? { get set }        // UserDefaults
    var teilung: Teilung { get set }              // UserDefaults; nicht möglich → erste mögliche
    var stufe: Stufe { get set }                  // UserDefaults; nicht möglich → die nächstgelegene mögliche
    var moeglicheTeilungen: [Teilung] { get }     // für den gewählten Monitor: geht mit mindestens einer Stufe
    var moeglicheStufen: [Stufe] { get }          // für Monitor + Teilung: `berechneAufteilung` wirft nicht
    var bereichsgroessen: [CGSize] { get }        // verschiedene Bereichsgrößen (Punkte) bei der gewählten Stufe, für die Anzeige
    var rueckfrageflaechen: [[CGRect]] { get }    // je Monitor, wo die Rückfrage stehen kann: seine Bereiche oder sein Rahmen (leer ohne Teilung)
    var alleBereicheHabenBild: Bool { get }       // „Behalten“ erst dann klickbar
    var bildschirmaufnahmeErlaubt: Bool { get }
    var kurzbefehlDa: Bool { get }
    var hinweis: String? { get }
    var rueckfrageZeigen: Bool { get }            // false = kein Rückfrage-Fenster (automatisch oder schon bestätigt)
    var rueckkehrFaellig: Bool { get }            // gemerkte Teilung soll wiederkommen: Menü „Teilung beenden“ sichtbar
    var pausiertMitGemerkter: Bool { get }        // Automatik pausiert, Teilung gemerkt: „Teilung beenden“ sichtbar, löscht alle
    func teilen()
    func behalten()
    func beenden(_ grund: Endgrund)
    func appBeenden()                             // = beenden(.nutzer); NSApp.terminate erst, wenn das Ende fertig ist (zustand == .aus;
                                                  //   applicationShouldTerminate → .terminateLater, am Ende reply)
    var aenderung: (() -> Void)? { get set }      // bei jeder Änderung der Werte oben

    // MARK: Ausbau „Baukasten, Speicherplätze“ (plaene/ausbau-freie-aufteilung.md, Teile C/R/S). Die Vorgaben unten bilden
    // die heutige Sitzung (eine Teilung am gewählten Monitor) ab, bis Teil R sie in der echten Sitzung ersetzt.
    var formen: [String: Teilform] { get set }    // Monitor-UUID → Teilform; fehlt = ungeteilt
    var stufen: [String: Stufe] { get set }       // Monitor-UUID → Stufe; fehlt = .wieHeute
    var mehrereMonitore: Bool { get }             // false (Abschnitt 1): höchstens EIN Monitor geteilt — die Oberfläche
                                                  //   setzt beim Teilen eines anderen Monitors den bisherigen auf ungeteilt
    /// nil = an diesem Monitor mit dieser Stufe möglich, sonst der Grund (Texte für den Nutzer: `Texte.swift`).
    func pruefe(form: Teilform, stufe: Stufe, uuid: String) -> Aufteilungsfehler?
    var plaetze: [Platz?] { get }                 // genau `Platz.anzahlJeSet` Einträge für das aktuelle Monitorset; nil = frei
    func speichere(platz: Int)                    // 0 … 4: aktuelle Einstellung (während einer Teilung: die laufende,
                                                  //   bestätigte) speichern; überschreibt — die Rückfrage macht die Oberfläche
    func loesche(platz: Int)
    func starte(platz: Int)                       // prüfen → laufende beenden → starten; Fehler → `hinweis`
    var laufenderPlatz: Int? { get }              // Platz (0 … 4), der gerade läuft (gleiche Formen/Stufen), für den Haken im Menü
    var wartehinweis: Wartehinweis? { get }       // Z3c: Hinweisfenster „Bildschirme werden auf-/abgebaut“; nil = keins
}

extension SitzungSteuerung {
    var pausiertMitGemerkter: Bool { false }      // Vorgabe (Attrappe); die echte Sitzung liest das Gedächtnis

    // Vorgaben „Ausbau“ — Übergang bis Teil R: nur die fünf Vorlagen am gewählten Monitor sind bekannt.
    var formen: [String: Teilform] {
        get { gewaehlteUUID.map { [$0: teilung.form] } ?? [:] }
        set {
            guard newValue.count == 1, let eintrag = newValue.first, let t = Teilung(form: eintrag.value) else { return }
            gewaehlteUUID = eintrag.key
            teilung = t
        }
    }
    var stufen: [String: Stufe] {
        get { gewaehlteUUID.map { [$0: stufe] } ?? [:] }
        set { if let uuid = gewaehlteUUID, let s = newValue[uuid] { stufe = s } }
    }
    var mehrereMonitore: Bool { false }
    func pruefe(form: Teilform, stufe: Stufe, uuid: String) -> Aufteilungsfehler? {
        // Übergang: Unbekanntes gilt als „zu klein“ (die heutige Sitzung kann es nicht starten).
        guard form.istGueltig, let t = Teilung(form: form), uuid == gewaehlteUUID, moeglicheTeilungen.contains(t) else {
            return .zuKlein
        }
        return t == teilung && !moeglicheStufen.contains(stufe) ? .stufeNichtMoeglich : nil
    }
    var plaetze: [Platz?] { Array(repeating: nil, count: Platz.anzahlJeSet) }
    func speichere(platz: Int) {}
    func loesche(platz: Int) {}
    func starte(platz: Int) {}
    var laufenderPlatz: Int? { nil }
    var wartehinweis: Wartehinweis? { nil }

    /// Stufen, mit denen diese Form an diesem Monitor geht (für die Stufenwahl je Monitor).
    func moeglicheStufen(form: Teilform, uuid: String) -> [Stufe] {
        Stufe.allCases.filter { pruefe(form: form, stufe: $0, uuid: uuid) == nil }
    }
}
