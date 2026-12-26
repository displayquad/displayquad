// Wiederherstellung.swift — die gemerkte Teilung kommt wieder (plaene/displayquad-und-merken.md, Teil C).
//
// Ein Merker „Rückkehr fällig“ (im Gedächtnis) wird nach einer Unterbrechung und beim App-Start gesetzt. Solange er gesetzt
// ist, prüft eine Abfrage jede Sekunde den Riegel (`Riegelstand` in TeilerKit). Ist er zweimal hintereinander erfüllt, startet
// ein Versuch ohne Rückfrage (F1) und der Merker wird gelöscht. Fehlt ein Monitor der Gruppe, kommen nach sechs Takten die
// vorhandenen geteilt wieder (plaene/monitor-faellt-weg.md); die gemerkte Gruppe bleibt. Bildschirm-Meldungen lösen nie aus —
// nur diese Abfrage.
// Bei jedem Takt mit geändertem Ergebnis eine Protokollzeile mit allen Riegel-Werten, ausdrücklich dem rohen Wert von
// `CGSSessionScreenIsLocked` (fehlt/0/1) — Abnahme 3 liest daraus den gesperrten Zustand ab.
// Sperre doppelt: Gemessen ist nur „entsperrt → Schlüssel fehlt“. Deshalb führt ein ab App-Start immer angemeldeter
// Beobachter (`com.apple.screenIsLocked`/`…Unlocked`) einen zweiten Merker; gesperrt ist, wenn EINES der Signale es sagt.
// Billige Prüfungen zuerst: Monitore und Erlaubnisse (Event-Tap!) werden nur gemessen, wenn alles andere passt.

import CoreGraphics
import Foundation
import TeilerKit

@MainActor final class Wiederherstellung: NSObject {
    private static let takt: TimeInterval = 1
    private weak var sitzung: Sitzung?
    private let gedaechtnis: Gedaechtnis
    private var zeitgeber: DispatchSourceTimer?
    private var folge = Riegelfolge()
    private var letzteZeile: String?
    private var frageOffen = false
    /// Letzte Sperr-Meldung war „gesperrt“ (bis „entsperrt“ kommt). Beginnt mit nein (Start unter Sperre: dann sagt es
    /// der Sitzungswert bzw. `kCGSSessionOnConsoleKey`).
    private(set) var gesperrtLautMeldung = false
    init(sitzung: Sitzung, gedaechtnis: Gedaechtnis) {
        self.sitzung = sitzung
        self.gedaechtnis = gedaechtnis
        super.init()
        // `.deliverImmediately`: Sonst hält macOS verteilte Meldungen zurück, solange die App nicht aktiv ist — bei einer
        // Menüleisten-App fast immer (SDK-Header NSDistributedNotificationCenter.h; wie Systemereignisse.swift). Lebt so lange
        // wie die App (die Sitzung hält die Wiederherstellung bis zum Prozess-Ende) — kein Abmelden nötig.
        for name in [Self.gesperrtMeldung, Self.entsperrtMeldung] {
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(sperrGemeldet(_:)),
                                                                name: name, object: nil, suspensionBehavior: .deliverImmediately)
        }
    }

    private static let gesperrtMeldung = Notification.Name("com.apple.screenIsLocked")
    private static let entsperrtMeldung = Notification.Name("com.apple.screenIsUnlocked")

    @objc private func sperrGemeldet(_ meldung: Notification) { sperrmeldung(meldung.name == Self.gesperrtMeldung) }

    private func sperrmeldung(_ gesperrt: Bool) {
        guard gesperrt != gesperrtLautMeldung else { return }
        gesperrtLautMeldung = gesperrt
        Protokoll.schreibe("Wiederherstellung: Meldung " + (gesperrt ? "com.apple.screenIsLocked" : "com.apple.screenIsUnlocked"))
    }

    /// Frisch, direkt vor dem Halter-Start einer automatischen Teilung: Konsole, Sperre (beide Signale), Hauptbildschirm wach.
    func sitzungJetztFrei() -> (frei: Bool, zeile: String) {
        let w = Self.sitzungswerte()
        let schlaeft = CGDisplayIsAsleep(CGMainDisplayID()) != 0
        let frei = !schlaeft
            && Riegelstand.entsperrt(anKonsole: w.anKonsole, gesperrt: w.gesperrt, gesperrtLautMeldung: gesperrtLautMeldung)
        let zeile = "kCGSSessionOnConsoleKey=\(w.anKonsole.map(String.init) ?? "fehlt")"
            + " CGSSessionScreenIsLocked=\(w.gesperrt.map(String.init) ?? "fehlt")"
            + " screenIsLocked-Meldung=\(gesperrtLautMeldung) hauptSchlaeft=\(schlaeft)"
        return (frei, zeile)
    }

    private static func sitzungswerte() -> (anKonsole: Int?, gesperrt: Int?) {
        let d = CGSessionCopyCurrentDictionary() as? [String: Any]
        return ((d?["kCGSSessionOnConsoleKey"] as? NSNumber)?.intValue, (d?["CGSSessionScreenIsLocked"] as? NSNumber)?.intValue)
    }

    /// Nach jeder Änderung des Merkers: gesetzt → Abfrage läuft (falls noch nicht); leer → Abfrage aus.
    func anstossen() {
        guard gedaechtnis.rueckkehrFaellig else { return anhalten() }
        guard zeitgeber == nil else { return }
        folge = Riegelfolge()
        letzteZeile = nil
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now() + Self.takt, repeating: Self.takt, leeway: .milliseconds(100))
        t.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.abfrage() } }
        zeitgeber = t
        t.resume()
        Protokoll.schreibe("Wiederherstellung: Abfrage alle \(Int(Self.takt)) s gestartet")
    }

    private func anhalten() {
        guard let t = zeitgeber else { return }
        t.cancel()
        zeitgeber = nil
        folge = Riegelfolge()
        letzteZeile = nil
        Protokoll.schreibe("Wiederherstellung: Abfrage beendet")
    }

    private func abfrage() {
        guard let s = sitzung, gedaechtnis.rueckkehrFaellig else { return anhalten() }
        let stand = messen(s)
        let zeile = stand.protokollzeile
        if zeile != letzteZeile {
            Protokoll.schreibe("Wiederherstellung: " + zeile)
            letzteZeile = zeile
        }
        // Feinschliff T2 (b): Der Hinweis „werden aufgebaut“ nach einem Ende gilt, solange der Befund „danach“ aussteht oder
        // der Riegel „versuchen“ sagt — der erste Takt ohne ausstehenden Befund mit anderem Urteil beendet ihn.
        if !stand.befundDanachAussteht, stand.urteil != .versuchen {
            s.aufbauHinweisBeenden("Riegel \(stand.urteil)")
        }
        // Zeigt macOS gerade eine Frage, wartet der Versuch, bis sie beantwortet ist — sonst bräche er alle paar Sekunden ab.
        if stand.urteil == .versuchen {
            let offen = Aufnahmeprobe.frageOffen()
            if offen != frageOffen {
                frageOffen = offen
                Protokoll.schreibe("Wiederherstellung: Frage von macOS " + (offen ? "offen — warte" : "beantwortet"))
            }
            if offen {
                folge = Riegelfolge()
                s.aufbauHinweisBeenden("Frage von macOS offen")
                return
            }
        }
        switch folge.takt(stand.urteil, kandidat: stand.kandidat, ganz: stand.ganz) {
        case .nichts:
            break
        case .aufgeben:
            s.rueckkehrAufgeben(hinweis: nil)
        case .nichtMoeglich:
            Protokoll.schreibe("Wiederherstellung: zweimal hintereinander „nicht möglich“ — aufgegeben")
            s.rueckkehrAufgeben(hinweis: T.gemerkteTeilungNichtMoeglich)
        case .starten:
            // Teil B: die Gruppe FRISCH lesen (der Kandidat ist ihr Schlüssel „uuid+uuid“, kein Eintrag) und mit dem geprüften
            // Kandidaten vergleichen — weicht sie ab (inzwischen geändert oder ein Monitor kam dazu), nichts starten.
            guard let kandidat = stand.kandidat else { return }
            let frisch = gedaechtnis.rueckkehr(unter: s.frischeMonitore().map(\.uuid))
            guard let (gruppe, ganz) = frisch, gruppe.schluessel == kandidat, ganz == stand.ganz else {
                Protokoll.schreibe("Wiederherstellung: fällige Gruppe \(frisch?.gruppe.schluessel ?? "keine") (ganz=\(frisch?.ganz ?? false)) statt geprüft "
                    + "\(kandidat) (ganz=\(stand.ganz)) — nichts gestartet")
                return
            }
            // Gemerkt ist die Form (Teil S); Vorlagen und freie Formen kommen gleich wieder (Teil R).
            Protokoll.schreibe("Wiederherstellung: Riegel \(ganz ? "zweimal" : "sechsmal") erfüllt — Versuch "
                + (ganz ? "ganze Gruppe" : "Teil einer Gruppe, der Rest fehlt,") + " \(gruppe.schluessel): "
                + gruppe.mitglieder.map { "Monitor \($0.uuid), \($0.form.protokollWert), Stufe \($0.stufe.rawValue)" }.joined(separator: " · "))
            s.automatischStarten(gruppe: gruppe)
        }
    }

    /// Alle Riegel-Werte frisch — erst die billigen; Monitore und Erlaubnisse nur, wenn die billigen passen (dann läuft
    /// auch keine Teilung, sonst zählten gedachte Bildschirme).
    private func messen(_ s: Sitzung) -> Riegelstand {
        let w = Self.sitzungswerte()
        var stand = Riegelstand(
            keineTeilung: !s.teilungAktiv,
            befundDanachAussteht: s.befundDanachAussteht,
            anKonsole: w.anKonsole,
            gesperrt: w.gesperrt,
            gesperrtLautMeldung: gesperrtLautMeldung,
            hauptSchlaeft: CGDisplayIsAsleep(CGMainDisplayID()) != 0,
            bildschirmaufnahme: nil,
            kurzbefehl: nil,
            pausiert: gedaechtnis.pausiert,
            gibtAktiven: gedaechtnis.gibtAktiven,
            kandidat: nil,
            moeglich: false)
        guard stand.billigeErfuellt else { return stand }
        let monitore = s.frischeMonitore()
        // Die neueste Gruppe, deren Monitore ALLE angeschlossen sind, sonst der vorhandene Teil der neuesten; Kandidat = Schlüssel.
        if let (gruppe, ganz) = gedaechtnis.rueckkehr(unter: monitore.map(\.uuid)) {
            stand.kandidat = gruppe.schluessel
            stand.ganz = ganz
            stand.moeglich = s.genauMoeglich(gruppe, unter: monitore)
        }
        guard stand.kandidat != nil else { return stand }      // kein gemerkter Monitor online: keine Erlaubnis-Probe (Event-Tap)
        stand.bildschirmaufnahme = s.bildschirmaufnahmeErlaubt
        stand.kurzbefehl = s.kurzbefehlDa
        return stand
    }
}
