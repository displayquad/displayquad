// Sitzung.swift — startet eine Teilung in der richtigen Reihenfolge und beendet sie in JEDEM Fall sicher (Aufgabe G).
//
// Ein Abbau für alles (plaene/ohne-warnseite.md A, Akte 042): Nach „bereit“ schließt die App bei jedem Grund nur die Eingabe, der
// Halter stellt die echten Bildschirme zurück und gibt die Bereiche frei. SIGTERM gibt es nur vor „bereit“ und als Rückfall.
// Jeder Fehlerweg führt zu `beenden(…)`; am Ende ist der Halter beendet und geerntet, der Zeigerfang gestoppt, die Ausgabe
// zu, `zustand == .aus`.
//
// Aufbau: Alles, was zu EINEM geteilten Monitor gehört, steckt in `MonitorTeil` (Aufteilung, Abbildung, Ausgabe, Abgriff,
// Fenster-Merkliste). Halterverbindung, Zeigerfang, Systemereignisse, Selbstwächter und Notaus gibt es einmal je Sitzung
// (`Sitzungslauf`). Jede Sitzung hat eine Nummer; Meldungen und Zeitgeber einer alten Sitzung bleiben wirkungslos.
// Nach JEDEM `await` im Start wird geprüft, ob die Sitzung noch gilt; sonst hält der Start das gerade Gestartete selbst an.

import AppKit
import CoreGraphics
import Foundation
import TeilerKit
import TeilerSystem

/// Führt `arbeit` auf dem Hauptthread aus — sofort, wenn wir schon dort sind (Sperre: jede Millisekunde zählt).
func aufHaupt(_ arbeit: @escaping @MainActor @Sendable () -> Void) {
    if Thread.isMainThread {
        MainActor.assumeIsolated { arbeit() }
    } else {
        DispatchQueue.main.async { MainActor.assumeIsolated { arbeit() } }
    }
}

// MARK: - Startparameter (nur Proben)

struct Startparameter {
    var zeitlimit: TimeInterval?
    var schwelle = SchwellenEinstellung(aktiv: false)   // App-Vorgabe aus seit 08.12. (Dock erscheint oben trotzdem nicht)
    var systemZeiger = false
    var haenger: TimeInterval?
    var teilen: (monitor: String, teilung: Teilung, stufe: Stufe)?
    /// `--teilen`, `--zeitlimit` oder `--haenger` erkannt — auch mit ungültigem Wert: Probe, Gedächtnis aus (ein Tippfehler
    /// darf keinen normalen Start mit Automatik ergeben).
    var istProbe = false

    /// `--zeitlimit <s>` · `--schwelle-weg <n>` · `--ohne-schwelle` · `--zeiger system` · `--haenger <s>` ·
    /// `--teilen <eingebaut|uuid> <2|3|4|31|32>` (31/32 = drei, groß links/rechts) · `--stufe <n>` (−1 … 3, nur mit `--teilen`). Unbekanntes → Protokoll.
    static func lies(_ argumente: [String]) -> Startparameter {
        var p = Startparameter()
        var stufe: Stufe = .wieHeute
        var i = 0
        func wert(_ n: Int = 1) -> [String]? {
            guard i + n < argumente.count else { return nil }
            return Array(argumente[(i + 1)...(i + n)])
        }
        while i < argumente.count {
            let a = argumente[i]
            switch a {
            case "--zeitlimit":
                p.istProbe = true
                if let w = wert(), let s = Double(w[0]), s > 0 { p.zeitlimit = s; i += 1 } else { Protokoll.schreibe("Start: --zeitlimit braucht Sekunden > 0") }
            case "--schwelle-weg":
                if let w = wert(), let n = Double(w[0]), n >= 0 { p.schwelle.weg = CGFloat(n); i += 1 } else { Protokoll.schreibe("Start: --schwelle-weg braucht eine Zahl") }
            case "--ohne-schwelle":
                p.schwelle.aktiv = false
            case "--zeiger":
                if let w = wert() { p.systemZeiger = (w[0] == "system"); i += 1 } else { Protokoll.schreibe("Start: --zeiger braucht „system“") }
            case "--haenger":
                p.istProbe = true
                if let w = wert(), let s = Double(w[0]), s > 0 { p.haenger = s; i += 1 } else { Protokoll.schreibe("Start: --haenger braucht Sekunden > 0") }
            case "--teilen":
                p.istProbe = true
                if let w = wert(2), let n = Int(w[1]), let t = Teilung(rawValue: n) {
                    p.teilen = (w[0], t, .wieHeute); i += 2
                } else { Protokoll.schreibe("Start: --teilen braucht <eingebaut|uuid> <2|3|4|31|32>") }
            case "--stufe":
                if let w = wert(), let n = Int(w[0]), let s = Stufe(rawValue: n) { stufe = s; i += 1 } else { Protokoll.schreibe("Start: --stufe braucht −1 … 3") }
            default:
                // macOS reicht beim Start eigene Schalter mit (z. B. -NSDocumentRevisionsDebugMode); nur protokollieren.
                Protokoll.schreibe("Start: Argument „\(a)“ ignoriert")
            }
            i += 1
        }
        if p.teilen != nil { p.teilen!.stufe = stufe }
        return p
    }
}

// MARK: - Teile einer Sitzung

/// Alles zu EINEM geteilten Monitor.
@MainActor final class MonitorTeil {
    private(set) var aufteilung: Aufteilung
    private(set) var abbildung: Abbildung
    let gemerkt: [Fensterwaechter.Merk]
    let abgriff = Abgriff()
    var ausgabe: Ausgabe?
    var neustart: (() async throws -> Void)?     // Sperre: Abgriff mit denselben Werten neu starten (ab Schritt 6)
    var nutzflaechen: [Int: CGRect] = [:]        // Fensterbuch B3: Bereichsnummer → Nutzfläche, gemessen in Schritt 6

    init(aufteilung: Aufteilung, gemerkt: [Fensterwaechter.Merk]) {
        self.aufteilung = aufteilung
        self.abbildung = Abbildung(aufteilung)
        self.gemerkt = gemerkt
    }

    /// Dieselben Bereiche in neuer Lage (Umstellen).
    func stelle(_ neu: Aufteilung) {
        aufteilung = neu
        abbildung = Abbildung(neu)
    }
}

/// Einmal erfüllbares Warten (Hauptthread). Wer zuerst erfüllt, gewinnt; späteres Erfüllen bleibt wirkungslos.
@MainActor final class Einmalwarten {
    private var ergebnis: Bool?
    private var fortsetzung: CheckedContinuation<Bool, Never>?

    func warte() async -> Bool {
        if let ergebnis { return ergebnis }
        return await withCheckedContinuation { (k: CheckedContinuation<Bool, Never>) in
            if let ergebnis { k.resume(returning: ergebnis) } else { fortsetzung = k }
        }
    }

    func erfuellen(_ wert: Bool) {
        guard ergebnis == nil else { return }
        ergebnis = wert
        let k = fortsetzung
        fortsetzung = nil
        k?.resume(returning: wert)
    }
}

/// Fotos mehrerer Monitore gleichzeitig, zusammen höchstens `hoechstens` s — auch wenn macOS nie antwortet (eine Task-Gruppe wartete
/// dann trotzdem auf jedes). Was später kommt, fällt weg.
@MainActor private final class Fotorunde {
    private var fotos: [UInt32: CGImage]? = [:]      // nil = Frist vorbei; eine nie beantwortete Aufnahme hielte sie sonst fest
    private var offen = 0
    private let fertig = Einmalwarten()

    func ausfuehren(_ monitore: [UInt32], hoechstens: TimeInterval) async -> [UInt32: CGImage] {
        offen = monitore.count
        for id in monitore {
            Task {
                let foto = await Vorhang.foto(von: id)
                fotos?[id] = foto
                offen -= 1
                if offen == 0 { fertig.erfuellen(true) }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + hoechstens) { [fertig] in
            MainActor.assumeIsolated { fertig.erfuellen(false) }
        }
        _ = await fertig.warte()
        defer { fotos = nil }
        return fotos ?? [:]
    }
}

/// Fensterbuch B2: ein Fenster im Startbuch — pid, Monitor-UUID und Rahmen relativ zum Monitor-Ursprung (vor dem Start).
struct Startmerk: Sendable {
    let pid: pid_t
    let monitor: String
    let rahmen: CGRect
}

/// Ein `lage` ist unterwegs — höchstens eines. Signale währenddessen stellen keine Frage; nach der Antwort wird ohnehin neu gemessen.
struct Umstellung {
    enum Art { case leihen, zurueck, umstellen }
    let runde: Int
    let art: Art
    let danach: Solllage?                    // nur `umstellen`: gilt, sobald der Halter „steht“ meldet
    var frist: DispatchSourceTimer?
}

/// Eine Sitzung = ein Teilen-bis-Ende.
@MainActor final class Sitzungslauf {
    let nummer: Int
    let notaus: Notaus
    let selbstwaechter = Selbstwaechter()
    let bereitWarten = Einmalwarten()
    var endeBegonnen = false
    var startlage: [Monitor] = []            // beim Start gemessen, bleibt
    var vorher: [Monitor] = []               // die vorhandenen Monitore ohne Teilung; nach dem Umstellen ohne den fehlenden
    /// Teil B: je geteiltem Monitor ein Teil, in der Reihenfolge der Gesamtrechnung (Bereichsnummern fortlaufend).
    /// Bauregel Schutz: ein Teil steht hier, bevor sein erster `await` beginnt, und seine Ausgabe, bevor sie gezeigt wird —
    /// der Abbau schließt alles, was hier steht.
    var teile: [MonitorTeil] = []
    /// Monitor → Foto von vor dem Umbau, bis „angelegt“; danach verdeckt der Vorhang den Monitor, beim Beenden das letzte Bild seiner Ausgabe.
    var fotos: [UInt32: CGImage] = [:]
    var vorhaenge: [UInt32: Vorhang] = [:]
    var zeigerfang: Zeigerfang?
    var halter: Halterverbindung?
    var bereitIDs: [Int: UInt32]?
    var halterEndetSelbst = false            // „fehler“/„ende“ gemeldet, Prozess-Ende oder Schreibfehler
    var standbild = false                    // Prüfer meldete während der Teilung EINGEFROREN
    // Gedächtnis (Teil C): was gestartet wurde, wie, und ob der Nutzer es beendet hat (Teil B: alle Monitore des Laufs)
    var wahl: [Teilwahl] = []
    var automatisch = false                  // Wiederherstellung ohne Rückfrage (F1)
    var kennung: String?                     // `Aufteilungskennung` beim Start; nil = Monitor fehlt oder kein Gedächtnis
    var ohneRueckfrage = false               // automatisch oder diese Aufteilung schon einmal bestätigt (Akte 048)
    /// automatisch, kein Fehlschlag: Riegel vor dem Halter-Start nicht mehr erfüllt, Frage von macOS offen oder ein weiterer Monitor
    /// der Gruppe kam dazu. Ein Standbild geht vor.
    var riegelAbbruch = false
    var behalten = false
    var vomNutzer = false                    // Menü/Fensterknopf „Teilung beenden“, Rückfrage „Zurück“, Notaus, „App beenden“
    var systemereignisse: Systemereignisse?
    var aktivitaet: NSObjectProtocol?
    var zaehler: DispatchSourceTimer?        // Rückfrage 15 s
    var zeitlimit: DispatchSourceTimer?      // --zeitlimit
    var startfrist: DispatchSourceTimer?     // App-Teil des Starts ab „bereit“ (`Startfristen.nachBereit`)
    // Stehen lassen (plaene/ohne-warnseite.md L): was die Sitzung für `Lageregel` weiß. Zeiten = `systemUptime`.
    var lagewissen: Lagewissen?              // ab Schritt 7
    var gemeldeterHauptbereich: Int?         // aus „bereit“
    var gesperrt = false, ruhezustand = false, benutzerwechsel = false
    var gesperrtSeit: TimeInterval?
    var wachSeit: TimeInterval?              // letztes „Bildschirme wach“ (nil = schlafen oder nie geschlafen)
    var offenSeit: TimeInterval?             // letztes „entsperrt“ oder „wach“
    var dunkelSeitBild = false               // seit dem letzten Bild gesperrt oder dunkel → Aufnahme neu
    var aufnahmeFehler: String?
    var lagefrage: DispatchSourceTimer?      // die nächste Frage an die Regel
    var nachlaufRunde = 0                    // jede neue Runde, erneute Sperre und jedes Ende zählt hoch
    /// Die bestätigte Lage, wie `Anordnung.abweichungen` sie braucht.
    var pruefwerte: Parkwache.Pruefwerte? {
        lagewissen.map { ($0.bestaetigt, Set($0.bestaetigt.keys), $0.bestaetigtHaupt) }
    }
    var gesamt: Gesamtaufteilung?            // wie gebaut, mit dem Hauptbereich, den der Halter genommen hat
    /// Die ganze Startlage, auch wenn ein Monitor fehlt: So kommt ein Rückkehrer an seinen alten Platz. Der Halter kürzt sie beim Räumen.
    var rueckweg: [Halterplan.Lage] = []
    var umstellung: Umstellung?
    var lageRunde = 0
    var hauptVorLeihe: UInt32?               // der Bereich, dem die Hauptrolle vor der Leihe gehörte; bis sie zurück ist
    var umstellVersuche = 0                  // Umstellen oder Rückgabe seit der letzten gelungenen
    var neustartOffen = false                // ein Nachlauf hat Aufnahmen angehalten und noch nicht alle neu gestartet
    var einrichtRunde = 0                    // Runde, die nach dem Umstellen gerade Ausgabe, Zaun und Fenster richtet
    let beginn = ProcessInfo.processInfo.systemUptime
    // Plan „Fenster“ F1 / „Fensterbuch“ B8
    var fensterregel = FensterBeimEnde.teilung   // beim Ende-Beginn einmal festgelegt
    let endeDarf = Wachschalter()            // Bild einfrieren, Fenster ordnen, Unterlage heilen beim Ende — aus durch Sperre, Ruhezustand, Benutzerwechsel und Notaus
    let wachschalter = Wachschalter()        // „Wache darf“ — aus ab Ende-Beginn, unter der Sperre und im Dunkeln
    var parkwache: Parkwache?                // ab Schritt 8 bis `endeAnstossen`; nil zwischen Umstellen und fertig eingerichtet
    /// Fensterbuch B3: gültige Einträge des ruhenden Buchs, einmal zu Beginn eines automatischen Starts gelesen (nil = kein B3).
    var buchEintraege: [Bucheintrag]?
    /// Fensterbuch §7 B: Ziele aus dem ersten Ordnen (7b) mit Ausgang „nicht gefunden“ — zweiter Versuch nach `behalten()`.
    var zweiterVersuch: [Fensterwaechter.Buchziel] = []
    // Plan „Hinweisfenster“ 1.3: H1 Nacharbeit nach `behalten()` (bis „Fensterbuch: schreibt wieder“), H2 laufender Teilschritt
    // und was die Schrittliste trägt — `mitBuch` beim Start festgehalten (die Einträge werden später geleert).
    var nacharbeit = false
    var vollbildAufPark: String?             // App, vom Park-Wächter gemeldet; Hinweis einmal, nach der Rückfrage
    var schritt: Warteschritt?
    var mitBuch = false
    var nacharbeitZeile = false              // Aufbau-Liste mit Nacharbeit (echter zweiter Versuch)
    var mitZurueck = false                   // Abbau-Liste mit „Fenster zurückstellen“ (B4 läuft wirklich)

    init(nummer: Int, notaus: Notaus) {
        self.nummer = nummer
        self.notaus = notaus
    }

    /// Zahl aller Bereiche über alle Teile (vor der Rechnung: aus der Wahl) — für Fristen und Einzelabbau. Weichende zählen mit: Der
    /// Halter kann sie noch halten.
    var bereichszahl: Int {
        (teile.isEmpty ? wahl.reduce(0) { $0 + $1.form.anzahl } : teile.reduce(0) { $0 + $1.aufteilung.bereiche.count })
            + (lagewissen?.weichende.count ?? 0)
    }
}

// MARK: - Sitzung

@MainActor final class Sitzung: SitzungSteuerung {
    private enum Schluessel {
        static let uuid = "gewaehlteUUID"
        static let teilung = "teilung"
        static let stufe = "stufe"
        // Ausbau (Teil R): je Monitor-UUID die Teilform bzw. Stufe, JSON. Fehlen sie, gilt die alte Wahl (Übernahme).
        static let formen = "teilformen"
        static let stufen = "teilstufen"
    }
    /// Fristen (Sekunden), laut Bauplan.
    private enum Frist {
        static let kurzbefehl: TimeInterval = 5
        static let ordnen: TimeInterval = 3          // Fenster in die Bereiche, zweiter Versuch, nach dem Ende
        static let ordnenVorEnde: TimeInterval = 2
        static let fotos: TimeInterval = 1           // alle geteilten Monitore zusammen
        static let rueckfrage = 15
        static let leihen: TimeInterval = 3          // Antwort des Halters ab dem Absenden: Das Kennwortfeld geht vor
        static let umstellen: TimeInterval = 4       // ebenso; auch die Rückgabe der Hauptrolle
        static let anhalten: TimeInterval = 1        // Bestätigung des Aufnahme-Anhaltens
        // Prüfung „Ausgangslage“: `Startfristen.ausgangslage(bereiche:)` (Z3b, nach Bereichszahl)
    }

    private let start: Startparameter
    private let fensterwaechter = Fensterwaechter()
    private var lauf: Sitzungslauf?
    private var naechsteNummer = 0
    private var appEndeWartet = false
    private var kurzbefehlStand = Kurzbefehl.vorhanden()   // beim Start einmal gemessen (≤ 0,5 s)
    private var kurzbefehlFrage = ProcessInfo.processInfo.systemUptime
    private var bildschirmBeobachter: NSObjectProtocol?
    /// Teilung je Monitor merken (Teil C). nil bei Proben (`--teilen`, `--zeitlimit`, `--haenger`): dann wird das Gedächtnis
    /// weder gelesen noch geschrieben.
    private let gedaechtnis: Gedaechtnis?
    private var wiederherstellung: Wiederherstellung?
    private let speicherplaetze = Speicherplaetze()
    /// Gewählter Speicherplatz, der nach dem Ende der laufenden Teilung (Nummer) starten soll.
    /// Z4c: jede Änderung meldet sich, damit das Wartefenster auf jedem Weg verschwindet, auf dem der Platz verfällt.
    private var platzNachEnde: (nummer: Int, index: Int, platz: Platz)? { didSet { aenderung?() } }
    /// Die Bildprüfung „danach“ läuft noch (nur gesetzt, wenn sie wirklich startet) — Riegel der Wiederherstellung.
    private(set) var befundDanachAussteht = false
    /// Feinschliff T2: Marke „Aufbau-Hinweis“ — gesetzt bei „aus“, wenn die Rückkehr fällig wird. Solange sie gilt und keine
    /// Teilung läuft, zeigt das Hinweisfenster „werden aufgebaut“ (Lücke bis zum automatischen Wiederaufbau). Endet (a) beim
    /// Start der nächsten Teilung, (b) im Riegel-Takt (`aufbauHinweisBeenden`), (c) wenn der Merker „Rückkehr fällig“
    /// außerhalb eines Starts gelöscht wird. Ohne didSet: wer sie ändert, meldet selbst (Reihenfolge gegen Flackern).
    private(set) var aufbauHinweisNachEnde = false
    /// Fensterbuch (plaene/fensterbuch.md B1): gehört der Sitzung, nicht dem Lauf — lebt, solange eine Teilung läuft oder eine
    /// Rückkehr fällig ist. Neu bei jedem Start von Hand und bei einem automatischen Start ohne Buch.
    private var buch: Fensterbuch?
    /// B2 Startbuch für „wo vor dem Start“: Fensternummer → Lage vor dem ersten Start der Kette. Verworfen mit dem Buch.
    private var startbuch: [Int: Startmerk]?
    /// Plan „Hinweisfenster“ 1.3 F: Marke „Fertig“ (laufende Zahl) — 5 s grün. Meldet beim Setzen selbst; `fertigSetzen` plant das
    /// Löschen, das nur greift, wenn die Marke noch dieselbe ist. `starteTeilung` und `endeAnstossen` löschen sie sofort.
    private var fertigMarke: Int? { didSet { if fertigMarke != oldValue { aenderung?() } } }
    private var fertigZaehler = 0
    private var fertigZusatz: String?            // Satz unter den Schritten; gilt nur mit der Marke

    // MARK: Werte für die Oberfläche

    private(set) var zustand: SitzungsZustand = .aus { didSet { if zustand != oldValue { aenderung?() } } }
    private(set) var hinweis: String? { didSet { aenderung?() } }
    private(set) var monitore: [Monitor] = []
    var aenderung: (() -> Void)?

    /// Z3c: Hinweisfenster — `.startet` → aufbau; `.endet` mit gestartetem Halter → abbau (bis zum Ende der Prüfung „Ausgangslage“).
    /// Z4c: Ohne laufende Teilung, aber mit gemerktem Platz (direkter Wechsel) → aufbau, damit das Fenster in der Lücke zwischen
    /// „abgebaut“ und „aufgebaut“ (Bildprüfung „danach“) stehen bleibt; geteilt sind dann die Monitore des Platzes mit Form.
    var wartehinweis: Wartehinweis? {
        guard let l = lauf else {
            // Vorrang: Speicherplatz-Wechsel (Z4c); sonst Feinschliff T2: Marke gesetzt → die Monitore der fälligen Gruppe.
            let uuids: [String]
            if let p = platzNachEnde {
                uuids = p.platz.monitore.filter { $0.form != nil }.map(\.uuid)
            } else if aufbauHinweisNachEnde, let g = gedaechtnis?.rueckkehr(unter: monitore.map(\.uuid))?.gruppe {
                uuids = g.mitglieder.map(\.uuid)
            } else {
                // F: nach dem Ende ist nichts geteilt — „fertig“ mit leerer Liste (das Fenster bleibt auf seinem Bildschirm).
                return fertigMarke != nil ? Wartehinweis(art: .fertig, geteilte: [], zusatz: fertigZusatz) : nil
            }
            var geteilte: [UInt32] = []
            for uuid in uuids {
                // Eine UUID, die nicht (mehr) bekannt ist → kein Hinweisfenster (sonst fehlte ein geteilter Monitor in der
                // Liste, und das Fenster könnte dort landen, obwohl ein ungeteilter frei ist).
                guard let m = monitore.first(where: { $0.uuid == uuid }) else { return nil }
                geteilte.append(UInt32(m.id))
            }
            if geteilte.isEmpty { return nil }
            return Wartehinweis(art: .aufbau, geteilte: geteilte, schritte: [.ruhigWarten], aktuell: 0)   // H2 Lücke
        }
        // Teil B: Kennungen aller Monitore der Wahl — auch bevor `teile` gefüllt ist. Eine unbekannte → kein Hinweisfenster
        // (sonst könnte es auf einem geteilten Monitor landen, obwohl ein ungeteilter frei ist).
        var geteilte: [UInt32] = []
        for w in l.wahl {
            let id = l.teile.first(where: { $0.aufteilung.monitor.uuid == w.uuid })?.aufteilung.monitor.id
                ?? monitore.first(where: { $0.uuid == w.uuid })?.id
            guard let id else { return nil }
            geteilte.append(UInt32(id))
        }
        guard !geteilte.isEmpty else { return nil }
        switch zustand {
        case .startet: return aufbauHinweis(l, geteilte)
        // Feinschliff T2: Start nach der Lücke — `lauf` ist schon gesetzt, `hinweis = nil` meldet vor `.startet`.
        case .aus where aufbauHinweisNachEnde: return aufbauHinweis(l, geteilte)
        // H1: Prüfzeit ohne Rückfrage; sonst übernimmt die Rückfrage (Fenster schließt sofort).
        case .probe where !rueckfrageZeigen: return aufbauHinweis(l, geteilte)
        // H1: nach `behalten()` bis „Fensterbuch: schreibt wieder“.
        case .laeuft where l.nacharbeit: return aufbauHinweis(l, geteilte)
        case .endet:
            guard l.halter != nil else { return nil }
            var schritte: [Warteschritt] = [.bereicheSchliessen, .macOrdnet]
            if l.mitZurueck { schritte.append(.fensterZurueck) }
            return Wartehinweis(art: .abbau, geteilte: geteilte, schritte: schritte, aktuell: l.schritt.flatMap(schritte.firstIndex))
        case .laeuft where fertigMarke != nil: return Wartehinweis(art: .fertig, geteilte: geteilte)   // F: sonst liegt nichts an
        default: return nil
        }
    }

    /// H2: Aufbau-Liste — anlegen + (mit Buch) Fenster stellen + (ohne Rückfrage) Bild prüfen + (Nacharbeit-Zeile).
    private func aufbauHinweis(_ l: Sitzungslauf, _ geteilte: [UInt32]) -> Wartehinweis {
        var schritte: [Warteschritt] = [.bereicheAnlegen]
        if l.mitBuch { schritte.append(.fensterStellen) }
        if l.ohneRueckfrage { schritte.append(.bildPruefen) }
        if l.nacharbeitZeile { schritte.append(.nacharbeitFenster) }
        // Nacharbeit ohne eigene Zeile (kein zweiter Versuch): alle Zeilen erledigt, kein Kreisel.
        let aktuell = l.schritt.flatMap { s in
            schritte.firstIndex(of: s) ?? (s == .nacharbeitFenster ? schritte.count : nil)
        }
        return Wartehinweis(art: .aufbau, geteilte: geteilte, schritte: schritte, aktuell: aktuell)
    }

    /// F: Marke „Fertig“ setzen (meldet selbst) und nach 5 s löschen — nur, wenn sie dann noch dieselbe ist.
    private func fertigSetzen(_ l: Sitzungslauf, zusatz: String? = nil) {
        fertigZusatz = zusatz                    // vor der Marke: Sie meldet
        fertigZaehler += 1
        let marke = fertigZaehler
        fertigMarke = marke
        protokoll(l, "Hinweis „Fertig“ für 5 s, \(zusatz == nil ? "ohne" : "mit") Satz zum Vollbild")
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.fertigMarke == marke else { return }
                self.fertigMarke = nil
            }
        }
    }

    init(start: Startparameter) {
        self.start = start
        gedaechtnis = start.istProbe ? nil : Gedaechtnis()
        monitore = Self.messeMonitore()
        // Übernahme der alten Wahl EINMAL festschreiben — IMMER, auch leer (frische Installation): sonst wanderte der
        // Rückfall mit jedem Anklicken eines Monitors (`gewaehlteUUID`) mit und ergäbe dort eine Zweier-Teilung. Nie im
        // Probemodus (Proben berühren die echten Einstellungen nicht).
        if !start.istProbe {
            if UserDefaults.standard.object(forKey: Schluessel.formen) == nil {
                let f = formen
                formen = f
            }
            if UserDefaults.standard.object(forKey: Schluessel.stufen) == nil {
                let st = stufen
                stufen = st
            }
        }
        bildschirmBeobachter = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.bildschirmeGeaendert() }
        }
        if let g = gedaechtnis { wiederherstellung = Wiederherstellung(sitzung: self, gedaechtnis: g) }
    }

    /// Außerhalb einer Teilung: Monitorliste frisch (während einer Teilung bleibt die Liste von vorher — ohne Bereiche).
    private func bildschirmeGeaendert() {
        guard lauf == nil else { return }
        monitore = Self.messeMonitore()
        aenderung?()
    }

    var gewaehlteUUID: String? {
        get {
            let u = UserDefaults.standard.string(forKey: Schluessel.uuid)
            return monitore.contains(where: { $0.uuid == u }) ? u : nil
        }
        set {
            UserDefaults.standard.set(newValue, forKey: Schluessel.uuid)
            aenderung?()
        }
    }

    // MARK: Wahl je Monitor (Ausbau Teil R): `formen`/`stufen` tragen die Wahl; die alten Glieder bleiben stimmig

    /// Monitor-UUID → Teilform (fehlt = ungeteilt). Fehlt der Schlüssel, gilt die alte Wahl (gewählter Monitor + Teilung).
    var formen: [String: Teilform] {
        get {
            let d = UserDefaults.standard
            guard d.object(forKey: Schluessel.formen) != nil else {
                return Einstellungsuebernahme.formen(uuid: d.string(forKey: Schluessel.uuid),
                                                     teilungRoh: d.integer(forKey: Schluessel.teilung))
            }
            guard let daten = d.data(forKey: Schluessel.formen),
                  let f = try? JSONDecoder().decode([String: Teilform].self, from: daten) else { return [:] }
            return f.filter { !$0.key.isEmpty && $0.value.istGueltig }
        }
        set {
            if let daten = try? JSONEncoder().encode(newValue) { UserDefaults.standard.set(daten, forKey: Schluessel.formen) }
            aenderung?()
        }
    }

    /// Monitor-UUID → Stufe (fehlt = „wie heute“). Fehlt der Schlüssel, gilt die alte Stufe am gewählten Monitor.
    var stufen: [String: Stufe] {
        get {
            let d = UserDefaults.standard
            guard d.object(forKey: Schluessel.stufen) != nil else {
                return Einstellungsuebernahme.stufen(uuid: d.string(forKey: Schluessel.uuid),
                                                     stufeRoh: d.object(forKey: Schluessel.stufe) as? Int)
            }
            guard let daten = d.data(forKey: Schluessel.stufen),
                  let s = try? JSONDecoder().decode([String: Stufe].self, from: daten) else { return [:] }
            return s
        }
        set {
            if let daten = try? JSONEncoder().encode(newValue) { UserDefaults.standard.set(daten, forKey: Schluessel.stufen) }
            aenderung?()
        }
    }

    /// Teil B: mehrere Monitore gleichzeitig (die Oberfläche lässt die Formen der anderen Monitore stehen; 12 gilt über alle).
    var mehrereMonitore: Bool { true }

    /// Alt: die Vorlage der Form des gewählten Monitors; hat er keine oder eine freie Form, die bisher gespeicherte Teilung.
    /// Nicht möglich → erste mögliche (wie bisher). Setzen = dieser Monitor mit dieser Vorlage, die anderen ungeteilt.
    var teilung: Teilung {
        get {
            let gemerkt = gewaehlteUUID.flatMap { formen[$0] }.flatMap(Teilung.init(form:))
            let roh = gemerkt ?? Teilung(rawValue: UserDefaults.standard.integer(forKey: Schluessel.teilung)) ?? .zwei
            let moeglich = moeglicheTeilungen
            return moeglich.isEmpty || moeglich.contains(roh) ? roh : moeglich[0]
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: Schluessel.teilung)
            if let u = gewaehlteUUID { formen = [u: newValue.form] }
            aenderung?()
        }
    }

    /// Alt: die Stufe des gewählten Monitors (sonst die bisher gespeicherte), angepasst an die nächstgelegene mögliche.
    var stufe: Stufe {
        get {
            let gespeichert = (UserDefaults.standard.object(forKey: Schluessel.stufe) as? Int).flatMap(Stufe.init(rawValue:))
            let roh = gewaehlteUUID.flatMap { stufen[$0] } ?? gespeichert ?? .wieHeute
            guard let m = gewaehlterMonitor else { return roh }
            return naechsteMoeglicheStufe(roh, monitor: m, form: formDesGewaehlten)
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: Schluessel.stufe)
            if let u = gewaehlteUUID {
                var neu = stufen
                neu[u] = newValue
                stufen = neu
            }
            aenderung?()
        }
    }

    private var gewaehlterMonitor: Monitor? {
        guard let u = gewaehlteUUID else { return nil }
        return monitore.first(where: { $0.uuid == u })
    }

    /// Form des gewählten Monitors für die alten Anzeigen: seine Form, sonst die Vorlage `teilung`.
    private var formDesGewaehlten: Teilform { gewaehlteUUID.flatMap { formen[$0] } ?? teilung.form }

    private func andere(als m: Monitor) -> [Monitor] { monitore.filter { $0.id != m.id } }

    var moeglicheTeilungen: [Teilung] {
        guard let m = gewaehlterMonitor else { return [] }
        let a = andere(als: m)
        // Möglich ist eine Teilung, wenn sie mit IRGENDEINER Stufe geht (Messung M0: ein Viertel des MacBook-Bildschirms
        // ist bei „wie heute“ zu niedrig für Retina, ab „Mehr“ geht es).
        return Teilung.allCases.filter { t in
            Stufe.allCases.contains { (try? berechneAufteilung(monitor: m, form: t.form, stufe: $0, andere: a)) != nil }
        }
    }

    /// Die gewünschte Stufe, wenn sie an diesem Monitor mit dieser Form geht — sonst die nächstgelegene mögliche
    /// (bei Gleichstand die mit mehr Platz). Geht keine, bleibt der Wunsch stehen (das Teilen meldet dann den Grund).
    private func naechsteMoeglicheStufe(_ wunsch: Stufe, monitor m: Monitor, form f: Teilform) -> Stufe {
        let a = andere(als: m)
        let moeglich = Stufe.allCases.filter { (try? berechneAufteilung(monitor: m, form: f, stufe: $0, andere: a)) != nil }
        if moeglich.isEmpty || moeglich.contains(wunsch) { return wunsch }
        return moeglich.min { l, r in
            let dl = abs(l.rawValue - wunsch.rawValue), dr = abs(r.rawValue - wunsch.rawValue)
            return dl != dr ? dl < dr : l.rawValue > r.rawValue
        }!
    }

    var moeglicheStufen: [Stufe] {
        guard let m = gewaehlterMonitor else { return [] }
        let a = andere(als: m)
        let f = formDesGewaehlten
        return Stufe.allCases.filter { (try? berechneAufteilung(monitor: m, form: f, stufe: $0, andere: a)) != nil }
    }

    var bereichsgroessen: [CGSize] {
        guard let m = gewaehlterMonitor,
              let a = try? berechneAufteilung(monitor: m, form: formDesGewaehlten, stufe: stufe, andere: andere(als: m))
        else { return [] }
        var groessen: [CGSize] = []
        for b in a.bereiche where !groessen.contains(b.rahmen.size) { groessen.append(b.rahmen.size) }
        return groessen
    }

    /// Lage von vor der Teilung: während einer Teilung die gemessene Liste `vorher` (vor Schritt 2: `monitore`, die während
    /// einer Teilung nicht nachgemessen wird), sonst die aktuelle Liste.
    private var lageVorDerTeilung: [Monitor] {
        if let l = lauf, !l.vorher.isEmpty { return l.vorher }
        return monitore
    }

    /// nil = diese Form mit genau dieser Stufe geht an diesem Monitor (gegen die Lage von vor der Teilung), sonst der Grund.
    /// Unbekannter Monitor: „zu klein“ (wie die Vorgabe der Schnittstelle; die Oberfläche fragt nur angezeigte Monitore).
    func pruefe(form: Teilform, stufe: Stufe, uuid: String) -> Aufteilungsfehler? {
        let liste = lageVorDerTeilung
        guard let m = liste.first(where: { $0.uuid == uuid }) else { return .zuKlein }
        do {
            _ = try berechneAufteilung(monitor: m, form: form, stufe: stufe, andere: liste.filter { $0.id != m.id })
            return nil
        } catch {
            return error as? Aufteilungsfehler ?? .zuKlein
        }
    }

    var rueckfrageflaechen: [[CGRect]] {
        guard let g = lauf?.gesamt else { return [] }
        return g.teile.map { $0.bereiche.map(\.rahmen) } + g.ungeteilte.map { [$0.rahmen] }
    }

    /// Alle Bereiche ALLER Teile haben ein gültiges Bild (kein Teil ohne Ausgabe).
    var alleBereicheHabenBild: Bool {
        guard let l = lauf, !l.teile.isEmpty else { return false }
        return l.teile.allSatisfy { $0.ausgabe?.alleBereicheHabenBild ?? false }
    }

    /// F1 und Akte 048: kein Rückfrage-Fenster bei einer automatischen Wiederherstellung und bei einer schon bestätigten Aufteilung.
    var rueckfrageZeigen: Bool { !(lauf?.ohneRueckfrage ?? false) }

    /// Eine gemerkte Teilung soll wiederkommen (Menü „Teilung beenden“ bleibt dann sichtbar und löscht sie).
    var rueckkehrFaellig: Bool { gedaechtnis?.rueckkehrFaellig ?? false }

    /// Automatik pausiert, aber noch eine Teilung gemerkt: „Teilung beenden“ bleibt sichtbar und löscht sie (sonst käme
    /// nach einem Notfall der Hinweis bei jedem Start wieder).
    var pausiertMitGemerkter: Bool { gedaechtnis?.pausiertMitAktivem ?? false }

    var bildschirmaufnahmeErlaubt: Bool { CGPreflightScreenCaptureAccess() }

    /// Der gemerkte Stand; höchstens alle 2 s fragt ein Hintergrund-Thread neu (die Oberfläche fragt bei jedem Neuzeichnen).
    /// Ändert er sich, meldet sich die Sitzung.
    var kurzbefehlDa: Bool {
        let jetzt = ProcessInfo.processInfo.systemUptime
        if jetzt - kurzbefehlFrage >= 2 {
            kurzbefehlFrage = jetzt
            Task.detached { [weak self] in
                let da = Kurzbefehl.vorhanden()
                await self?.kurzbefehlGemessen(da)
            }
        }
        return kurzbefehlStand
    }

    private func kurzbefehlGemessen(_ da: Bool) {
        guard da != kurzbefehlStand else { return }
        kurzbefehlStand = da
        aenderung?()
    }

    // MARK: - App-Start und App-Ende

    /// Nach `AppSteuerung.starten()`: `--teilen` ausführen (ohne Klick; die gemerkte Wahl bleibt unberührt).
    func nachDemStart() {
        if let g = gedaechtnis { gedaechtnisBeimStart(g) }
        guard let t = start.teilen else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                let ziel: Monitor?
                if t.monitor == "eingebaut" {
                    ziel = self.monitore.first(where: \.istEingebaut)
                } else {
                    ziel = self.monitore.first(where: { $0.uuid.caseInsensitiveCompare(t.monitor) == .orderedSame })
                }
                guard let ziel else {
                    Protokoll.schreibe("Start: --teilen — Monitor „\(t.monitor)“ nicht gefunden")
                    self.hinweis = T.teilenMonitorUnbekannt(t.monitor)
                    return
                }
                let stufe = self.naechsteMoeglicheStufe(t.stufe, monitor: ziel, form: t.teilung.form)
                Protokoll.schreibe("Start: --teilen \(ziel.uuid) \(t.teilung.rawValue) --stufe \(stufe.rawValue)"
                    + (stufe == t.stufe ? "" : " (gewünscht \(t.stufe.rawValue), hier nicht möglich)"))
                self.starteTeilung(wahl: [Teilwahl(uuid: ziel.uuid, form: t.teilung.form, stufe: stufe)])   // Probe: ein Monitor
            }
        }
    }

    /// Menü/Fensterknopf „App beenden“ (F2): zählt als Ausschalten — nur der Eintrag der laufenden oder fälligen Teilung
    /// wird gelöscht, andere gemerkte Monitore bleiben.
    func appBeenden() {
        platzVerwerfen("App beenden")
        if let l = lauf {
            nutzerBeendet(l, wie: "App beenden")
        } else if let g = gedaechtnis, g.rueckkehrFaellig {
            faelligeLoeschen(g, wie: "App beenden")
        }
        NSApp.terminate(nil)   // → AppDelegat.applicationShouldTerminate → vorAppEnde()
    }

    /// Für `applicationShouldTerminate`: ohne Teilung sofort; sonst erst beenden, dann `reply(…: true)`.
    /// Kommt auch beim Abmelden/Neustart (kein Löschen); Absturz-Merker schon hier aus — macOS kann die App vor dem Ende
    /// des Abbaus hart beenden.
    func vorAppEnde() -> NSApplication.TerminateReply {
        gedaechtnis?.laeuft = false
        guard let l = lauf else { return .terminateNow }
        appEndeWartet = true
        endeAnstossen(l, .nutzer, hinweis: nil)
        Protokoll.schreibe("App-Ende angefordert — zuerst endet die Teilung")
        return .terminateLater
    }

    // MARK: - Teilen

    /// Startet ALLE angeschlossenen Monitore mit Form (Teil B), je Monitor mit seiner Form und Stufe (nicht mögliche Stufe →
    /// die nächstgelegene mögliche, wie bisher), nach EINER Gesamtprüfung. Kein Monitor mit Form: nichts. Zu viele Bereiche
    /// oder Gesamtrechnung geht nicht: Hinweis, nichts gestartet.
    func teilen() {
        guard zustand == .aus, lauf == nil else { return }
        // Ein im Menü gewählter Platz wartet auf die Bildprüfung „danach“ der vorigen Teilung: er hat Vorrang (startet oder
        // verfällt danach wie vorgesehen) — höchstens 8 s (Frist der Bildprüfung).
        if let p = platzNachEnde {
            Protokoll.schreibe("Teilen: Speicherplatz \(p.index + 1) wartet auf die Bildprüfung „danach“ — nichts gestartet")
            hinweis = T.platzStartetGleich
            return
        }
        switch Gesamtstart.waehle(formen: formen, stufen: stufen, monitore: monitore) {
        case .keiner:
            Protokoll.schreibe("Teilen: kein angeschlossener Monitor hat eine Form — nichts gestartet")
        case .zuVieleBereiche:
            hinweis = T.zuVieleBereiche
        case .teile(let roh):
            var wahl: [Teilwahl] = []
            for w in roh {
                guard let m = monitore.first(where: { $0.uuid == w.uuid }) else { return }
                wahl.append(Teilwahl(uuid: w.uuid, form: w.form, stufe: naechsteMoeglicheStufe(w.stufe, monitor: m, form: w.form)))
            }
            // Erst rechnen (alle zusammen), dann starten: eine hier unmögliche Wahl startet keine Sitzung (nur der Grund).
            if let fehler = gesamtFehler(wahl, monitore: lageVorDerTeilung) {
                Protokoll.schreibe("Teilen: " + Self.wahlText(wahl) + " nicht möglich (\(fehler)) — nichts gestartet")
                hinweis = T.aufteilungsfehler(fehler)
                return
            }
            starteTeilung(wahl: wahl)
        }
    }

    /// nil = die Gesamtrechnung geht für diese Wahl auf dieser Lage, sonst der Grund.
    private func gesamtFehler(_ wahl: [Teilwahl], monitore liste: [Monitor]) -> Aufteilungsfehler? {
        do {
            _ = try berechneGesamtaufteilung(monitore: liste, wahl: wahl)
            return nil
        } catch {
            return error as? Aufteilungsfehler ?? .zuKlein
        }
    }

    /// „Monitor A, 4 Bereiche (vier), Stufe wieHeute · Monitor B, …“ — für einen Monitor genau die bisherige Zeile.
    private static func wahlText(_ wahl: [Teilwahl]) -> String {
        wahl.map { "Monitor \($0.uuid), \($0.form.anzahl) Bereiche (\($0.form.beschreibung)), Stufe \($0.stufe)" }
            .joined(separator: " · ")
    }

    private func starteTeilung(wahl: [Teilwahl], automatisch: Bool = false) {
        guard !wahl.isEmpty else { return }
        guard zustand == .aus, lauf == nil else { return }
        // Absturz-Merker vor dem ersten Eingriff; eine fällige Rückkehr ist mit jedem Start erledigt.
        if let g = gedaechtnis {
            g.laeuft = true
            if g.rueckkehrFaellig { rueckkehrSetzen(false, imStart: true) }
        }
        naechsteNummer += 1
        let nr = naechsteNummer
        let notaus = Notaus(ausloesen: { [weak self] in
            aufHaupt { self?.notausGedrueckt(nummer: nr) }
        })
        let l = Sitzungslauf(nummer: nr, notaus: notaus)
        l.wahl = wahl
        l.automatisch = automatisch
        // „Behalten?“ nur beim ersten Mal (Akte 048): Ohne Gedächtnis (Probe) und nach einer Störung fragt die App immer.
        if let g = gedaechtnis {
            l.kennung = Aufteilungskennung.text(wahl: wahl, monitore: Self.messeMonitore())
            l.ohneRueckfrage = !g.pausiert && l.kennung.map(g.istBestaetigt) == true
        }
        if automatisch { l.ohneRueckfrage = true }
        // Plan „Hinweisfenster“ H2: Schritt und Liste stehen vor der ersten Meldung des Laufs. B3-Einträge dafür schon hier
        // lesen (das ruhende Buch ändert sich nicht; unten werden dieselben Einträge übernommen).
        let b3: [Bucheintrag]? = automatisch && buch?.ruht == true ? buch?.fuerRueckkehr() : nil
        l.schritt = .bereicheAnlegen
        l.mitBuch = b3 != nil
        lauf = l
        if fertigMarke != nil { fertigMarke = nil }   // F: ein neuer Vorgang ersetzt das Grün sofort
        hinweis = nil
        zustand = .startet                    // vor dem ersten await
        _ = aufbauHinweisAus("Teilung startet")   // Feinschliff T2 (a): ab hier trägt der Aufbau-Hinweis des Laufs
        // Sperre und Ruhezustand gelten ab dem Klick (vor dem ersten await) — die Anordnung wird erst ab Schritt 7 geprüft.
        let ereignisse = Systemereignisse(melde: { [weak self] signal in
            aufHaupt { self?.systemsignal(signal, nummer: nr) }
        })
        l.systemereignisse = ereignisse
        ereignisse.starte()
        l.aktivitaet = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                             reason: "DisplayQuad: Bildschirm geteilt")
        if let s = start.zeitlimit {
            l.zeitlimit = einmalig(nach: s) { [weak self] in self?.beenden(.zeitlimit, nummer: nr) }
        }
        protokoll(l, "Start — " + Self.wahlText(wahl)
                  + (automatisch ? " — automatisch (Wiederherstellung, ohne Rückfrage)"
                     : l.ohneRueckfrage ? " — ohne Rückfrage (Aufteilung schon bestätigt)" : ""))
        // Fensterbuch B1/B2: Start von Hand → neues Buch (das alte verworfen); automatischer Start ohne Buch → neues Buch.
        // Mit ruhendem Buch: B3 — die gültigen Einträge EINMAL hier lesen.
        if !automatisch {
            buchVerwerfen("Start von Hand", l)
            buch = Fensterbuch()
            protokoll(l, "Fensterbuch: neu (Start von Hand)")
        } else if let b = buch {
            if b.ruht {
                let eintraege = b3 ?? b.fuerRueckkehr()
                l.buchEintraege = eintraege
                let aussen = eintraege.filter(\.wert.aussen).count   // Teil 2 M
                protokoll(l, "Fensterbuch: ruht weiter — Ordnen nach dem Wiederaufbau (\(eintraege.count) Fenster, davon "
                          + "\(eintraege.filter(\.wert.vollbild).count) im Vollbild"
                          + (aussen > 0 ? ", \(aussen) auf ungeteiltem Bildschirm" : "") + ")")
            }
        } else {
            buch = Fensterbuch()
            protokoll(l, "Fensterbuch: neu (automatischer Start ohne Buch)")
        }
        Task { await self.ablauf(l) }
    }

    /// Gilt die Sitzung noch (nach einem `await`)?
    private func gilt(_ l: Sitzungslauf) -> Bool { lauf === l && !l.endeBegonnen && zustand == .startet }

    /// macOS zeigt eine Frage: nicht teilen. Automatisch zählt das nicht als Fehlschlag (`endeEinordnen`).
    private func abbruchFrage(_ l: Sitzungslauf) {
        l.riegelAbbruch = l.automatisch
        abbruch(l, T.macOSFrageOffen(automatisch: l.automatisch))
    }

    /// Die 8 Startschritte. Jeder Fehlerweg endet in `endeAnstossen` (Halter-Ende = Rückweg).
    private func ablauf(_ l: Sitzungslauf) async {
        let nr = l.nummer
        guard gilt(l) else { return }             // beenden kam schon vor dem ersten Schritt

        // 1. Prüfen — Erlaubnis, Kurzbefehl, je Monitor der Wahl: angeschlossen
        guard CGPreflightScreenCaptureAccess() else { return abbruch(l, T.fehltBildschirmaufnahme) }
        guard l.notaus.an() else { return abbruch(l, T.notausGehtNicht) }   // vor dem ersten Warten
        let darf = l.wachschalter
        guard await Kurzbefehl.probe(darf: { darf.darf }, bis: ProcessInfo.processInfo.systemUptime + Frist.kurzbefehl) else {
            guard gilt(l) else { return }
            let da = await Task.detached { Kurzbefehl.vorhanden() }.value
            guard gilt(l) else { return }
            return abbruch(l, da ? T.kurzbefehlAntwortetNicht : T.fehltKurzbefehl)
        }
        guard gilt(l) else { return }
        guard let halterPfad = Self.halterPfad() else { return abbruch(l, T.halterFehlt) }
        let jetzt = Self.messeMonitore()
        var gefundene: [Monitor] = []
        for w in l.wahl {
            guard let m = jetzt.first(where: { $0.uuid == w.uuid }) else { return abbruch(l, T.monitorFehlt) }
            gefundene.append(m)
        }
        guard !jetzt.contains(where: \.istGespiegelt) else { return abbruch(l, T.spiegelung) }
        guard NSScreen.screensHaveSeparateSpaces else { return abbruch(l, T.keineEigenenSpaces) }
        // Ein Vollbild zieht der Halter in einen Bereich um. Lassen sich die Schreibtische nicht lesen, kann er das nicht.
        if await Task.detached(operation: { Schreibtischliste.lies() }).value == nil {
            let vollbild = gefundene.flatMap { Fensterwaechter.vollbilderAmRahmen(in: $0.rahmen) }
            guard gilt(l) else { return }
            guard vollbild.isEmpty else { return abbruch(l, T.vollbild(vollbild)) }
        }
        guard gilt(l) else { return }
        // Kurzer Bildzugriff, solange noch nichts umgestellt ist: Stellt macOS dabei eine Frage, muss sie erreichbar sein — auf
        // dem geparkten Monitor wäre sie es nicht (Aufnahmeprobe.swift). Automatisch: kein Fehlschlag, die Rückkehr bleibt
        // fällig, und die Wiederherstellung wartet, bis die Frage beantwortet ist.
        let frageOffen = await Aufnahmeprobe.gemeinsam.ausfuehren("Sitzung \(nr)")
        guard gilt(l) else { return }
        if frageOffen { return abbruchFrage(l) }

        // 2. „vorher“ messen, Zeigerlage und Fenster je Monitor merken, EINE Gesamtrechnung
        let vorher = Self.messeMonitore()
        var monitoreDerWahl: [Monitor] = []
        for w in l.wahl {
            guard let m = vorher.first(where: { $0.uuid == w.uuid }) else { return abbruch(l, T.monitorFehlt) }
            monitoreDerWahl.append(m)
        }
        let zeigerAlt = CGEvent(source: nil)?.location
        var gemerkt: [String: [Fensterwaechter.Merk]] = [:]
        for m in monitoreDerWahl {
            gemerkt[m.uuid] = await fensterwaechter.fenster(in: m.rahmen, auf: m.id)
            guard gilt(l) else { return }
        }
        // Fensterbuch B2 (Startbuch, nur ohne vorhandenes — erster Start der Kette) und B3 (Fenster aus dem Buch nicht in
        // `gemerkt`, sonst stellte Schritt 6 sie erst falsch hin).
        if startbuch == nil {
            var start: [Int: Startmerk] = [:]
            for m in monitoreDerWahl {
                for f in gemerkt[m.uuid] ?? [] {
                    start[f.nummer] = Startmerk(pid: f.pid, monitor: m.uuid, rahmen: f.rahmen.offsetBy(dx: -m.rahmen.minX, dy: -m.rahmen.minY))
                }
            }
            startbuch = start
            protokoll(l, "Startbuch: \(start.count) Fenster (für „wo vor dem Start“)")
        }
        // Teil 2 M: „außen“-Einträge zählen nicht — Schritt 6 legt sie wie heute in einen Bereich (Deckel zu: er sieht sie, R2). Ebenso
        // die eines Monitors, der jetzt nicht geteilt wird: 7b hat für sie kein Ziel, sonst legte sie niemand.
        let geteilt = Set(l.wahl.map(\.uuid))
        let imBuch = Set((l.buchEintraege ?? []).filter { !$0.wert.aussen && geteilt.contains($0.wert.monitor) }.map(\.nummer))
        if !imBuch.isEmpty {
            let zahl = gemerkt.values.joined().count
            gemerkt = gemerkt.mapValues { $0.filter { !imBuch.contains($0.nummer) } }
            protokoll(l, "Fensterbuch: \(zahl - gemerkt.values.joined().count) gemerkte Fenster stehen im Buch — Schritt 6 lässt sie aus")
        }
        // Auch die Fenster neben der Teilung: Der Umzug nimmt welche mit (24.12.2026: vom verdeckten Schreibtisch eines ungeteilten Studios in
        // einen Bereich), Schritt 6 stellt sie zurück. Mit Buch ordnet das 7b. Nie vom Hauptbildschirm: Dort sammelt macOS beim Abbau alles und
        // holt es beim nächsten Teilen selbst heim (gemessen: 6 Fenster), das bleibt so.
        var daneben: [(monitor: Monitor, fenster: Fensterwaechter.Merk)] = []
        if l.buchEintraege == nil {
            for m in Self.ungeteilte(vorher, wahl: l.wahl) where !m.istHaupt {
                daneben += await fensterwaechter.fenster(in: m.rahmen, auf: m.id).map { (m, $0) }
                guard gilt(l) else { return }
            }
        }
        var gesamt: Gesamtaufteilung
        do {
            gesamt = try berechneGesamtaufteilung(monitore: vorher, wahl: l.wahl)
        } catch {
            return abbruch(l, T.aufteilungsfehler(error))
        }
        l.startlage = vorher
        l.vorher = vorher
        // Bauregel Schutz: ALLE Teile stehen im Lauf, bevor irgendein Teil etwas startet (erster `await` eines Teils: Schritt 6).
        l.teile = gesamt.teile.map { MonitorTeil(aufteilung: $0, gemerkt: gemerkt[$0.monitor.uuid] ?? []) }
        let fensterZahl = l.teile.reduce(0) { $0 + $1.gemerkt.count }
        protokoll(l, "vorher: " + vorher.map { "\($0.id)\($0.istHaupt ? "*" : "") \(Self.text($0.rahmen))" }.joined(separator: ", ")
                  + " · \(fensterZahl) Fenster gemerkt · Bereiche "
                  + gesamt.teile.flatMap(\.bereiche).map { "\($0.nummer) \(Self.text($0.rahmen))" }.joined(separator: ", ")
                  + " · Park " + gesamt.parkplaetze.map(Self.text).joined(separator: ", ")
                  + (gesamt.hauptBereich.map { " · Hauptbereich \($0)" } ?? ""))

        // Für den Vorhang: Hier, vor dem Umbau, kann kein Foto einen halben Umbau zeigen. Fehlt eines, bleibt sein Monitor ohne Vorhang.
        let fotoBeginn = ProcessInfo.processInfo.systemUptime
        let fotos = await Fotorunde().ausfuehren(l.teile.map(\.aufteilung.monitor.id), hoechstens: Frist.fotos)
        guard gilt(l) else { return }
        l.fotos = fotos
        protokoll(l, "Vorhang: \(fotos.count) von \(l.teile.count) Fotos in \(Self.sekunden(fotoBeginn))")

        // Kam die Frage erst während der Schritte davor, ist sie hier zu sehen — noch ist nichts umgestellt.
        if Aufnahmeprobe.frageOffen() { return abbruchFrage(l) }

        // Automatisch: Riegel unmittelbar vor dem Halter-Start frisch prüfen — seit dem zweiten erfüllten Takt vergingen
        // Fensterabfragen; inzwischen kann gesperrt oder eingeschlafen sein. Abbruch zählt nicht als
        // Fehlschlag, „Rückkehr fällig“ wird wieder gesetzt (`endeEinordnen`).
        if l.automatisch, let w = wiederherstellung {
            let frisch = w.sitzungJetztFrei()
            if !frisch.frei {
                protokoll(l, "Riegel vor dem Halter-Start nicht mehr erfüllt — Abbruch ohne Fehlschlag (\(frisch.zeile))")
                l.riegelAbbruch = true
                return endeAnstossen(l, .ruhezustandOderSperre, hinweis: nil)
            }
            // Ein weiterer Monitor der Gruppe ist da: gleich die größere Teilung statt zweimal bauen. `endeAnstossen` merkt es sich.
            if mehrDa(l, Self.messeMonitore().map(\.uuid)) {
                return endeAnstossen(l, .bildschirmGeaendert, hinweis: nil)
            }
        }

        // 4. EIN Halter mit dem Gesamtplan: Plan → starten → warten auf „bereit“ (sein alarm beendet ihn, falls er hängt →
        //    Prozess-Ende → beenden). Millimeter je Monitor; fehlt einer, rechnet `halterplan` wie bisher mit 0,2646 mm/Pixel.
        var millimeter: [UInt32: CGSize] = [:]
        for teil in gesamt.teile { millimeter[teil.monitor.id] = CGDisplayScreenSize(teil.monitor.id) }
        var plan = halterplan(gesamt, millimeter: millimeter)
        // Fristen nach Zahl ALLER Bereiche (Anlegen dauert je Bereich länger).
        let anzahl = gesamt.anzahl
        plan.fristBereit = Startfristen.bereit(bereiche: anzahl, nebenmonitore: plan.nebenmonitore)
        plan.fristBehalten = Startfristen.behalten(bereiche: anzahl)
        // Rückkehr: Ein Vollbild soll wieder in den Bereich, in dem es vor dem Abbau lag. macOS bringt es nur auf den Monitor zurück.
        let vollbilder = gesamt.vollbildbereiche(l.buchEintraege ?? [])
        if !vollbilder.isEmpty {
            plan.geteilte = plan.geteilte?.map { g in
                var g = g
                g.vollbildBereich = vollbilder[g.monitor]
                return g
            }
            protokoll(l, "Vollbild lag in Bereich " + vollbilder.values.sorted().map(String.init).joined(separator: ", "))
        }
        plan.vollbilder = gesamt.vollbildwuensche(l.buchEintraege ?? [])   // jedes einzeln; `vollbildBereich` gilt nur für den Kreis
        let halter = Halterverbindung(
            nummer: nr, pfad: halterPfad,
            meldung: { [weak self] n, m in self?.halterMeldung(n, m) },
            prozessEnde: { [weak self] n, status, angefordert in self?.halterProzessEnde(n, status, angefordert) })
        l.halter = halter
        do {
            try halter.starte(plan: plan)
        } catch {
            return beenden(.fehler(T.halterStartetNicht(error.localizedDescription)), nummer: nr)
        }
        let bereit = await l.bereitWarten.warte()
        guard bereit, gilt(l), let ids = l.bereitIDs else { return }
        // Kann der Halter die Vollbilder nicht umhängen, nimmt er als Hauptbildschirm einen leeren Bereich statt des geplanten (sonst
        // käme eines auf den Park). Seine Wahl gilt: die ganze Rechnung rückt mit, bevor irgendetwas sie benutzt.
        if let h = l.gemeldeterHauptbereich, h != gesamt.hauptBereich {
            gesamt = gesamt.mitHauptbereich(h)
            plan = halterplan(gesamt, millimeter: millimeter)
            l.teile = gesamt.teile.map { MonitorTeil(aufteilung: $0, gemerkt: gemerkt[$0.monitor.uuid] ?? []) }
            protokoll(l, "Hauptbereich \(h) laut Halter — Bereiche " + gesamt.teile.flatMap(\.bereiche).map { "\($0.nummer) \(Self.text($0.rahmen))" }.joined(separator: ", ")
                      + " · Park " + gesamt.parkplaetze.map(Self.text).joined(separator: ", "))
        }

        l.gesamt = gesamt
        l.rueckweg = plan.rueckweg ?? []

        let alleBereiche = gesamt.teile.flatMap(\.bereiche)
        guard alleBereiche.allSatisfy({ ids[$0.nummer] != nil }) else {
            return beenden(.fehler(T.bereicheUnvollstaendig), nummer: nr)
        }
        // Die neue Welt laut Plan: alle Bereiche, alle Parkplätze, alle ungeteilten Monitore.
        let erwartet = Self.weltlage(gesamt, ids: ids)
        let hauptID = gesamt.hauptBereich.flatMap { ids[$0] } ?? (vorher.first(where: \.istHaupt)?.id ?? CGMainDisplayID())

        // Zaun scharf (EIN Zeigerfang mit allen Parkplätzen), erst jetzt: Während des Umzugs verschiebt der Halter die ganze Welt,
        // ein vorher scharfer Zaun zöge den Zeiger an falsche Stellen.
        let zeigerfang = Zeigerfang(gesamt: gesamt, einstellung: start.schwelle)
        l.zeigerfang = zeigerfang
        do {
            try await Task.detached { try zeigerfang.starte() }.value
        } catch {
            if gilt(l) { beenden(.fehler(T.zeigerfangfehler(error)), nummer: nr, hinweis: T.zeigerfangfehler(error)) } else { Task.detached { zeigerfang.stoppe() } }
            return
        }
        guard gilt(l) else { Task.detached { zeigerfang.stoppe() }; return }
        halter.uebergib(zeigerfang)
        // AppKit erfährt die neue Welt später als CoreGraphics; nach einem Umzug der Schreibtische hinkt auch die Lage nach, nicht nur die Liste.
        guard await appKitKennt(erwartet, bis: ProcessInfo.processInfo.systemUptime + Startfristen.sichtbar(bereiche: anzahl), gilt: { self.gilt(l) }) else {
            if gilt(l) { beenden(.fehler(T.bereicheNichtSichtbar), nummer: nr) }
            return
        }

        // 5. Zeiger in die neue Welt (lag er auf einem geteilten Monitor, liegt er jetzt im passenden Bereich)
        if let alt = zeigerAlt {
            let ziel = gesamt.neueWelt(alt)
            let fehler = CGWarpMouseCursorPosition(ziel)
            if fehler != .success { protokoll(l, "Zeiger setzen: CGError \(fehler.rawValue)") }
            let kopplung = CGAssociateMouseAndMouseCursorPosition(1)
            if kopplung != .success { protokoll(l, "Zeiger koppeln: CGError \(kopplung.rawValue)") }
        }

        // 6. Je Teil: Ausgabe (auf seinem geparkten Monitor) und Abgriff (Bildrate seines Monitors), danach die Fenster aller Teile
        //    in EINEM Auftrag. Bauregel Schutz: die Ausgabe steht im Teil, bevor sie gezeigt wird; nach jedem `await` erst
        //    `gilt(l)`, dann der nächste Teil (kein neues Fenster nach Beginn des Abbaus).
        var startziele: [Fensterwaechter.Buchziel] = []
        let eigenerZeiger = !start.systemZeiger && NSCursor.currentSystem != nil
        for teil in l.teile {
            let aufteilung = teil.aufteilung
            let ausgabe = Ausgabe(monitorID: aufteilung.monitor.id, aufteilung: aufteilung)
            ausgabe.eigenerZeiger = eigenerZeiger
            ausgabe.bereitschaft = { [weak self] in self?.aenderung?() }
            teil.ausgabe = ausgabe                       // eingetragen VOR `zeige()`
            do {
                try ausgabe.zeige()
            } catch {
                return beenden(.fehler(error.localizedDescription), nummer: nr, hinweis: T.bilduebertragungGescheitert)
            }
            let bereiche = aufteilung.bereiche.map { b in
                (nummer: b.nummer, id: ids[b.nummer]!, pixel: b.pixel, punkte: b.rahmen.size, faktor: aufteilung.monitor.faktor)
            }
            let abgriff = teil.abgriff
            let bildrate = aufteilung.monitor.bildrate
            let mitZeiger = !ausgabe.eigenerZeiger
            // Dieselbe Hülle (dieselben Werte und Rückrufe) für den ersten Start und den Neustart im Nachlauf.
            let starteAbgriff: () async throws -> Void = { [self, abgriff, ausgabe] in
                try await abgriff.starte(
                    bereiche: bereiche, bildrate: bildrate, mitZeiger: mitZeiger,
                    bild: { [ausgabe] n, probe in ausgabe.neuesBild(bereich: n, probe) },   // Bild an die Ausgabe DIESES Teils
                    fehler: { [self] text in      // Sitzung lebt so lange wie die App
                        aufHaupt { self.systemsignal(.aufnahmeFehler, text: text, nummer: nr) }
                    })
            }
            do {
                try await starteAbgriff()
            } catch {
                guard gilt(l) else { abgriff.stoppe(); ausgabe.schliesse(); return }
                return beenden(.fehler(error.localizedDescription), nummer: nr, hinweis: T.bilduebertragungGescheitert)
            }
            guard gilt(l) else { abgriff.stoppe(); ausgabe.schliesse(); return }
            teil.neustart = starteAbgriff
            let flaechen = Self.nutzflaechen(aufteilung, ids: ids)
            teil.nutzflaechen = flaechen                 // Fensterbuch B3: je Teil aufgehoben
            let nutzflaechen: [CGRect] = aufteilung.bereiche.map { flaechen[$0.nummer] ?? $0.rahmen }
            startziele += teil.gemerkt.map {
                Fensterwaechter.Buchziel(nummer: $0.nummer, pid: $0.pid, app: $0.app,
                                         ziel: zielRahmen(fenster: teil.abbildung.fensterNeu($0.rahmen), nutzflaechen: nutzflaechen))
            }
        }

        // 7. Ab jetzt jede Bildschirm-Änderung gegen die erwartete neue Welt prüfen — und sofort einmal.
        l.lagewissen = Lagewissen(bereiche: Set(ids.values), geteilte: Set(l.teile.map(\.aufteilung.monitor.id)),
                                  bestaetigt: erwartet, bestaetigtHaupt: hauptID)
        lageBeurteilen(l)
        guard gilt(l) else { return }
        startziele = await fensterwaechter.erreichbare(startziele)
        guard gilt(l) else { return }
        let zurueck = await fensterwaechter.verrutschte(daneben.map { m, f in
            let schirm = CGDisplayBounds(m.id)
            return (Fensterwaechter.Buchziel(nummer: f.nummer, pid: f.pid, app: f.app,
                                             ziel: f.rahmen.offsetBy(dx: schirm.minX - m.rahmen.minX, dy: schirm.minY - m.rahmen.minY)), schirm)
        })
        guard gilt(l) else { return }
        startziele += zurueck
        if !startziele.isEmpty {
            let schalter = l.wachschalter
            let bilanz = await fensterwaechter.ordne(startziele, darf: { schalter.darf }, bis: ProcessInfo.processInfo.systemUptime + Frist.ordnen)
            lageBeurteilen(l)                    // vor dem nächsten Auftrag: steht die Welt noch?
            guard gilt(l) else { return }
            protokoll(l, "Fenster in die Bereiche gestellt: " + bilanz.zeile
                      + (zurueck.isEmpty ? "" : " · davon zurück auf ungeteilte Bildschirme \(zurueck.count)"))
        }
        await plaetzeMerken(l)
        guard gilt(l) else { return }

        // 7b. Fensterbuch B3: nach dem Wiederaufbau die Fenster aus dem ruhenden Buch in ihre Bereiche ordnen (ohne Vollbild:
        //     die hat der Halter umgehängt). Vor Schritt 8 — der Park-Wächter startet erst danach.
        if let eintraege = l.buchEintraege {
            l.schritt = .fensterStellen          // Plan „Hinweisfenster“ H2
            aenderung?()
            let (gebucht, dazu) = buchziele(eintraege, in: l)
            let ziele = gebucht.map(\.ziel)
            var bilanz = Fensterwaechter.Bilanz()
            if !ziele.isEmpty {
                let schalter = l.wachschalter
                bilanz = await fensterwaechter.ordne(ziele, darf: { schalter.darf },
                                                     bis: ProcessInfo.processInfo.systemUptime + Frist.ordnen)
                let nichtGefunden = Set(bilanz.nichtGefundenNummern)   // §7 B: für den zweiten Versuch nach `behalten()`
                l.zweiterVersuch = ziele.filter { nichtGefunden.contains($0.nummer) }
            }
            protokoll(l, "Fenster geordnet (Wiederaufbau): " + bilanz.zeile + dazu)
            guard gilt(l) else { return }
        }

        // 8. Rückfrage „Aufteilung behalten?“ (ohne Rückfrage: nur die Prüfzeit)
        l.startfrist?.cancel()
        l.startfrist = nil
        if l.ohneRueckfrage { l.schritt = .bildPruefen }   // Plan „Hinweisfenster“ H2 — vor der ersten Meldung von `.probe`
        for teil in l.teile {
            guard let ausgabe = teil.ausgabe else { continue }
            l.vorhaenge[teil.aufteilung.monitor.id]?.oeffne(wenn: { ausgabe.alleBereicheHabenBild })
        }
        zustand = .probe(restSekunden: Frist.rueckfrage)
        protokoll(l, (l.ohneRueckfrage ? "Prüfzeit läuft, ohne Rückfrage" : "Rückfrage läuft")
                  + " (App-Teil des Starts \(Self.sekunden(l.beginn)))")
        parkwacheStarten(l)
        // Bildprüfung „während“: nimmt der eingebaute Bildschirm noch Bilder an? Nur Protokoll, Merker und Signalton —
        // kein Hinweis (er öffnete das App-Fenster und nähme der Rückfrage die Tastatur).
        Bildpruefung.starte { [weak self, weak l] zeile, befund in
            guard let self, let l, self.lauf === l else { return }
            self.protokoll(l, "BILD (während): \(zeile)")
            guard befund == .eingefroren else { return }
            l.standbild = true
            self.vorhaengeWeg(l, "Bildprüfung EINGEFROREN")
            NSSound.beep()
            if l.behalten {                      // automatisch behalten kann schon vorbei sein: sofort sagen, Automatik aus
                self.hinweisAnhaengen(T.standbild)
                if let g = self.gedaechtnis { self.pausieren(g, mitHinweis: false) }
                self.aenderung?()
            }
        }
        let z = DispatchSource.makeTimerSource(queue: .main)
        z.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(20))
        z.setEventHandler { [weak self, weak l] in
            MainActor.assumeIsolated {
                guard let self, let l, self.lauf === l, !l.endeBegonnen, case .probe(let rest) = self.zustand else { return }
                // F1 (geändert mit Akten 042 und 048): ohne Rückfrage von selbst behalten, sobald alle Bereiche Bild haben; nur ein
                // ERKANNTES Standbild hält das auf. Auf „LEBT“ wird nicht gewartet.
                if l.ohneRueckfrage, !l.standbild, self.alleBereicheHabenBild {
                    self.protokoll(l, "automatisch behalten (alle Bereiche mit Bild)")
                    self.behalten()
                    return
                }
                if rest <= 1 {
                    self.beenden(.nichtBestaetigt, nummer: l.nummer)
                } else {
                    self.zustand = .probe(restSekunden: rest - 1)
                }
            }
        }
        l.zaehler = z
        z.resume()
    }

    /// F1 Park-Wächter (B8) mit Foto fürs Fensterbuch (B1), für die jetzige Lage: Alle Werte werden hier (Hauptthread) gerechnet; die
    /// Wache ruft den Hauptthread nie.
    private func parkwacheStarten(_ l: Sitzungslauf) {
        guard let ids = l.bereitIDs, let pruefwerte = l.pruefwerte else { return }
        let fensterbuch = buch ?? Fensterbuch()  // Netz: jeder Start legt ein Buch an (`starteTeilung`)
        buch = fensterbuch
        let ungeteilte = Self.ungeteilte(l.vorher, wahl: l.wahl).map { Parkwache.Ungeteilt(uuid: $0.uuid, id: $0.id) }
        let wache = Parkwache(sitzung: l.nummer, teile: l.teile.map { teil in
            Parkwache.Teil(park: teil.aufteilung.parkRahmen, abbildung: teil.abbildung,
                           nutzflaechen: Self.nutzflaechen(teil.aufteilung, ids: ids),
                           monitor: teil.aufteilung.monitor.uuid,
                           bereiche: Dictionary(teil.aufteilung.bereiche.map { ($0.nummer, $0.rahmen) },
                                                uniquingKeysWith: { a, _ in a }))
        }, fensterwaechter: fensterwaechter, schalter: l.wachschalter, buch: fensterbuch, pruefwerte: pruefwerte,
           ungeteilte: ungeteilte,
           vollbildAufPark: { [weak self, weak l] app in
               guard let self, let l else { return }
               aufHaupt { self.vollbildAufParkGemeldet(l, app) }
           })
        l.parkwache = wache
        wache.starte()
        protokoll(l, "Park-Wächter: an (Park " + l.teile.map { Self.text($0.aufteilung.parkRahmen) }.joined(separator: ", ") + ")")
    }

    func behalten() {
        guard let l = lauf, !l.endeBegonnen, case .probe = zustand, alleBereicheHabenBild else { return }
        guard let h = l.halter, h.sende(.behalten) else { return halterWeg(l) }
        l.zaehler?.cancel()
        l.zaehler = nil
        if start.schwelle.aktiv { l.zeigerfang?.schwelleAn() }
        // Plan „Hinweisfenster“ H1/H2: Nacharbeit VOR `.laeuft` (sonst schlösse das Fenster zwischen beiden Zeilen); F: ohne
        // Buch ist ein Aufbau ohne Rückfrage hier fertig.
        l.nacharbeit = l.buchEintraege != nil
        if l.nacharbeit { l.schritt = .nacharbeitFenster }
        if l.ohneRueckfrage, l.buchEintraege == nil { fertigSetzen(l) }
        zustand = .laeuft
        protokoll(l, "behalten")
        l.behalten = true
        if let app = l.vollbildAufPark { hinweisAnhaengen(T.vollbildAufPark(app)) }
        if let g = gedaechtnis {
            // Kam nur ein Teil von selbst wieder, bleibt die ganze Gruppe gemerkt: Sie soll zurück, sobald der fehlende Monitor da ist.
            let nurTeil = l.automatisch && g.istTeil(l.wahl)
            if !nurTeil { g.setze(gruppe: l.wahl) }   // Teil B: immer als Gruppe (auch bei einem Monitor) — nie mehrmals `setze(uuid:)`
            g.vorigeAutomatischOhneBehalten = false
            if !l.ohneRueckfrage, g.pausiert {   // nur ein Klick auf „Behalten“ hebt die Pause auf
                g.pausiert = false
                g.vergissAlleBestaetigten()      // die Notfall-Karte setzt `pausiert` von außen, ohne `pausieren(_:)`
                protokoll(l, "Gedächtnis: Automatik wieder an (Behalten von Hand)")
            }
            if !l.automatisch, !g.pausiert, let k = l.kennung { g.merkeBestaetigt(k) }
            protokoll(l, "Gedächtnis: " + (nurTeil ? "Teil einer gemerkten Gruppe, Gruppe bleibt — " : "gemerkt — ")
                      + l.wahl.map { "Monitor \($0.uuid), \($0.form.protokollWert), Stufe \($0.stufe.rawValue)" }.joined(separator: " · "))
        }
        buchNachBehalten(l)                      // Fensterbuch B3: zweiter Versuch, dann schreibt das Buch wieder
        if let s = start.haenger {
            // Probe P4e: Hauptthread absichtlich blockieren — der Selbstwächter muss die App nach ≈ 5 s beenden.
            DispatchQueue.main.async {
                Protokoll.schreibe("Probe --haenger: Hauptthread blockiert für \(s) s")
                Thread.sleep(forTimeInterval: s)
                Protokoll.schreibe("Probe --haenger: Hauptthread wieder frei (der Selbstwächter hat nicht gegriffen)")
            }
        }
    }

    /// Ein Vollbild liegt auf dem beiseitegestellten Monitor. Der Hinweis öffnet das Fenster der App, deshalb erst nach der Rückfrage.
    private func vollbildAufParkGemeldet(_ l: Sitzungslauf, _ app: String) {
        guard lauf === l, !l.endeBegonnen, l.vollbildAufPark == nil else { return }
        l.vollbildAufPark = app
        if l.behalten { hinweisAnhaengen(T.vollbildAufPark(app)) }
    }

    // MARK: - Fensterbuch (plaene/fensterbuch.md)

    /// Ein Fenster aus dem Buch mit seinem Platz in der jetzigen Lage und dem Bildschirm (Bereich oder ungeteilter), auf den es gehört.
    private typealias Heimziel = (ziel: Fensterwaechter.Buchziel, heim: CGRect)

    /// Ziele der Buch-Einträge ohne Vollbild, dazu die Zahlen fürs Protokoll. Ein „außen“-Fenster gehört zurück auf seinen ungeteilten
    /// Bildschirm (Teil 2 M / §9 K-M: macOS schiebt es beim Aufbau in einen Bereich, gemessen 13.12. 22:51:47); fehlt der
    /// (Deckel zu), fasst es niemand an.
    private func buchziele(_ eintraege: [Bucheintrag], in l: Sitzungslauf) -> (ziele: [Heimziel], zeile: String) {
        var ziele: [Heimziel] = []
        var ohneTeil = 0, aussen = 0, zurueck = 0
        let geteilt = Set(l.wahl.map(\.uuid))
        for e in eintraege where !e.wert.vollbild {
            guard e.wert.aussen else {
                if let z = buchziel(e, in: l) { ziele.append(z) } else { ohneTeil += 1 }
                continue
            }
            guard let m = l.vorher.first(where: { $0.uuid == e.wert.monitor && !geteilt.contains($0.uuid) }) else { aussen += 1; continue }
            let r = CGDisplayBounds(m.id)
            let g = e.wert.groesse, p = e.wert.kachelpunkt
            // Gegenlese 1.6: so groß wie der Bildschirm (Vollbild auf dem MacBook) → nicht anfassen (bleibt).
            if abs(g.width - r.width) <= 2 && abs(g.height - r.height) <= 2 { aussen += 1; continue }
            let roh = CGRect(x: r.minX + p.x - g.width / 2, y: r.minY + p.y - g.height / 2, width: g.width, height: g.height)
            let ziel = zielRahmen(fenster: roh, nutzflaechen: [Self.sichtbareFlaeche(m.id, rahmen: r)])
            ziele.append((Fensterwaechter.Buchziel(nummer: e.nummer, pid: e.pid, app: e.app, ziel: ziel), r))
            zurueck += 1
        }
        return (ziele, (ohneTeil > 0 ? " · Monitor/Bereich fehlt \(ohneTeil)" : "")
                + (zurueck > 0 ? " · davon Ziel ungeteilter Bildschirm \(zurueck)" : "")
                + (aussen > 0 ? " · auf ungeteiltem Bildschirm (bleibt) \(aussen)" : ""))
    }

    /// B3: Ziel eines Eintrags, der in einen Bereich gehört — Teil mit seiner Monitor-UUID, Bereich an seinem Kachelpunkt, roher Rahmen
    /// in die Nutzfläche dieses Bereichs eingepasst. Kein Teil oder kein Bereich → nil (das Fenster bleibt liegen).
    private func buchziel(_ e: Bucheintrag, in l: Sitzungslauf) -> Heimziel? {
        guard let teil = l.teile.first(where: { $0.aufteilung.monitor.uuid == e.wert.monitor }),
              let (nummer, roh) = teil.abbildung.zielInBereich(kachelpunkt: e.wert.kachelpunkt, groesse: e.wert.groesse),
              let b = teil.aufteilung.bereiche.first(where: { $0.nummer == nummer }) else { return nil }
        let flaeche = teil.nutzflaechen[nummer] ?? b.rahmen
        return (Fensterwaechter.Buchziel(nummer: e.nummer, pid: e.pid, app: e.app,
                                         ziel: zielRahmen(fenster: roh, nutzflaechen: [flaeche])), b.rahmen)
    }

    /// Teil 2 M: ungeteilt = vorhandene Bildschirme außerhalb der Wahl, nie eigene gedachte (Hersteller 0x5445).
    private static func ungeteilte(_ monitore: [Monitor], wahl: [Teilwahl]) -> [Monitor] {
        let geteilt = Set(wahl.map(\.uuid))
        return monitore.filter { !geteilt.contains($0.uuid) && CGDisplayVendorNumber($0.id) != Kennung.hersteller }
    }

    /// Wo die eben gestellten Fenster, die auf ungeteilten Bildschirmen und die Vollbilder in den Bereichen jetzt liegen, ins Buch — auch
    /// Verdecktes, das der Park-Wächter nie sieht. Bei der Rückkehr kennt sonst niemand seinen Bereich.
    private func plaetzeMerken(_ l: Sitzungslauf) async {
        guard let b = buch, let gesamt = l.gesamt else { return }
        let zeit = ProcessInfo.processInfo.systemUptime
        let gestellt = await fensterwaechter.jetzt(l.teile.flatMap(\.gemerkt))
        guard gilt(l) else { return }            // sonst kämen Plätze aus einer Welt im Abbau ins Buch
        var plaetze = gestellt.compactMap { f in
            gesamt.buchplatz(fenster: f.rahmen).map { p in
                Buchfoto(nummer: f.nummer, pid: f.pid, app: f.app,
                         wert: Buchwert(zeit: zeit, monitor: p.monitor, bereich: p.bereich, kachelpunkt: p.kachelpunkt,
                                        groesse: f.rahmen.size, vollbild: false))
            }
        }
        for m in Self.ungeteilte(l.vorher, wahl: l.wahl) {
            let schirm = CGDisplayBounds(m.id)
            let fenster = await fensterwaechter.fenster(in: schirm, auf: m.id)
            guard gilt(l) else { return }
            plaetze += fenster.map { f in
                Buchfoto(nummer: f.nummer, pid: f.pid, app: f.app,
                         wert: .aussen(zeit: zeit, monitor: m.uuid, schirm: schirm, fenster: f.rahmen))
            }
        }
        let lage = await Task.detached { Schreibtischliste.lies() }.value ?? [:]
        guard gilt(l) else { return }
        // Nur Fenster des Programms, dem das Vollbild gehört: Mit darauf kann ein fremdes liegen.
        var vollbilder: [Int: Buchwert] = [:]
        for teil in gesamt.teile {
            for bereich in teil.bereiche {
                let satz = l.bereitIDs?[bereich.nummer].flatMap { lage[$0] } ?? []
                for nummer in satz.filter(\.istVollbild).flatMap(\.inhaber) {
                    vollbilder[Int(nummer)] = Buchwert(zeit: zeit, monitor: teil.monitor.uuid, bereich: bereich.nummer,
                                                       kachelpunkt: CGPoint(x: bereich.kachel.midX, y: bereich.kachel.midY),
                                                       groesse: bereich.rahmen.size, vollbild: true)
                }
            }
        }
        let fenster = await fensterwaechter.fenster(nummern: Array(vollbilder.keys))
        guard gilt(l) else { return }
        plaetze += fenster.compactMap { f in vollbilder[f.nummer].map { Buchfoto(nummer: f.nummer, pid: f.pid, app: f.app, wert: $0) } }
        let zahl = b.merkePlaetze(plaetze, ausser: Set((l.buchEintraege ?? []).map(\.nummer)))
        protokoll(l, "Fensterbuch: \(zahl) Plätze vom Teilen gemerkt")
    }

    /// Nach `behalten()`: die beim ersten Ordnen nicht gefundenen Fenster noch einmal stellen (Frist 3 s, „Wache darf“), dann schreibt
    /// das Buch wieder. Vollbilder liegen schon in ihren Bereichen (Halter), hier fasst sie niemand an.
    private func buchNachBehalten(_ l: Sitzungslauf) {
        let ziele = l.zweiterVersuch
        l.zweiterVersuch = []
        guard l.buchEintraege != nil else { return }
        l.buchEintraege = nil
        guard !ziele.isEmpty else { return buchWeiter(l) }
        let fw = fensterwaechter
        let schalter = l.wachschalter
        l.nacharbeitZeile = true                 // H2: die Nacharbeit stellt wirklich Fenster — Liste wächst um die Zeile
        aenderung?()
        Task { [weak self] in
            let b = await fw.ordne(ziele, darf: { schalter.darf }, bis: ProcessInfo.processInfo.systemUptime + Frist.ordnen)
            guard let self else { return }
            self.protokoll(l, "Fenster geordnet (Wiederaufbau, 2. Versuch): " + b.zeile)
            self.buchWeiter(l)                   // beendet die Nacharbeit in jedem Fall
        }
    }

    /// B3 Schluss: nur wenn `lauf === l && !l.endeBegonnen` (nicht `gilt(l)`, das `.startet` verlangt).
    private func buchWeiter(_ l: Sitzungslauf) {
        // H1: Nacharbeit endet nach „Fensterbuch: schreibt wieder“ (bzw. bei jedem Ausstieg hier).
        defer { if l.nacharbeit { l.nacharbeit = false; aenderung?() } }
        guard lauf === l, !l.endeBegonnen, let b = buch else { return }
        // Inzwischen ging ein Bildschirm: Das Buch ruht, bis umgestellt ist (`fensterNachUmstellen`).
        guard l.lagewissen?.ungeteilteGeaendert != true, l.parkwache != nil else { return }
        b.weiter()
        protokoll(l, "Fensterbuch: schreibt wieder")
        fertigSetzen(l)                          // F (a): automatischer Aufbau fertig — derselbe Lauf, das Buch schreibt wieder
    }

    /// B4 Ordnen beim endgültigen Ende (`abbauen` nach Schritt 5, vor Schritt 6). Bedingung: Buch ruht · keine Rückkehr folgt
    /// oder die App endet · „Ausgangslage erreicht“ · kein Standbild. Ziele: `endziele`; folgt eine Rückkehr (App-Ende), immer „wo in
    /// der Teilung“. Sperre und Notaus brechen über `endeDarf` ab (der Lauf-Schalter ist seit `endeAnstossen` aus). Danach Buch weg.
    /// Rückgabe: ob B4 lief.
    private func ordnenBeimEnde(_ l: Sitzungslauf, _ grund: Endgrund, ausgangslageErreicht: Bool) async -> Bool {
        guard let b = buch else { return false }
        let rueckkehr = rueckkehrFolgt(l, grund)
        let hindernis: String?
        if !b.ruht {
            hindernis = "Buch ruht nicht"
        } else if rueckkehr, !appEndeWartet {
            hindernis = "Rückkehr folgt"
        } else if l.halter == nil {
            hindernis = "keine Teilung aufgebaut (Halter lief nicht)"
        } else if !ausgangslageErreicht {
            hindernis = "Ausgangslage nicht erreicht"
        } else if l.standbild {
            hindernis = "Standbild"
        } else {
            hindernis = nil
        }
        if let hindernis {
            protokoll(l, "Ordnen beim Ende entfällt — \(hindernis)")
            return false
        }
        l.mitZurueck = true                      // Plan „Hinweisfenster“ H2: B4 läuft wirklich — Abbau-Liste wächst
        l.schritt = .fensterZurueck
        aenderung?()
        let modus = rueckkehr ? .teilung : l.fensterregel
        let (ziele, dazu) = endziele(b, l, modus)
        let darf = l.endeDarf
        let bilanz = await fensterwaechter.ordne(ziele, darf: { darf.darf }, bis: ProcessInfo.processInfo.systemUptime + Frist.ordnen)
        protokoll(l, "Fenster geordnet (Ende, " + (modus == .start ? "wo vor dem Start" : "wo in der Teilung") + "): " + bilanz.zeile + dazu)
        buchVerwerfen("nach dem Ordnen beim Ende", l)
        return true
    }

    /// Wohin die Fenster beim Ende gehören. Die Monitore sind frisch gemessen: Vor dem Abbau liegt ein geteilter an seinem Parkplatz
    /// (die Fenster wandern dann mit ihm zurück), danach an seinem Platz. (b) „wo vor dem Start“ → Startrahmen; (a) „wo in der
    /// Teilung“ → Kachelpunkt im sichtbaren Teil seiner Kachel. Ein Fenster ohne Bucheintrag bekommt in beiden Fällen seinen
    /// Startrahmen: Das erste Foto kommt erst 1 s nach Beginn der Rückfrage.
    private func endziele(_ b: Fensterbuch, _ l: Sitzungslauf, _ modus: FensterBeimEnde, ohneMonitor: String? = nil)
        -> (ziele: [Fensterwaechter.Buchziel], zeile: String) {
        let monitore = Dictionary(Self.messeMonitore().map { ($0.uuid, $0.id) }, uniquingKeysWith: { a, _ in a })
        var ziele: [Fensterwaechter.Buchziel] = []
        var monitorFehlt = 0, aussen = 0, vollbild = 0
        func lege(_ nummer: Int, _ pid: pid_t, _ app: String, _ s: Startmerk) {
            guard s.monitor != ohneMonitor else { return }
            guard let id = monitore[s.monitor] else { monitorFehlt += 1; return }
            let r = CGDisplayBounds(id)
            ziele.append(Fensterwaechter.Buchziel(nummer: nummer, pid: pid, app: app, ziel: s.rahmen.offsetBy(dx: r.minX, dy: r.minY)))
        }
        let eintraege = b.gueltige()
        for e in eintraege {
            if e.wert.vollbild { vollbild += 1; continue }   // bleibt Vollbild
            if e.wert.aussen { aussen += 1; continue }       // Teil 2 M: zuerst — sonst holte (b) ein aufs MacBook gezogenes Fenster zurück
            if modus == .start, let s = startbuch?[e.nummer], s.pid == e.pid { lege(e.nummer, e.pid, e.app, s); continue }   // Identität = Nummer + pid
            guard e.wert.monitor != ohneMonitor else { continue }
            guard let id = monitore[e.wert.monitor] else { monitorFehlt += 1; continue }
            let r = CGDisplayBounds(id)
            let sichtbar = Self.sichtbareFlaeche(id, rahmen: r)
            let ziel: CGRect
            if let teil = l.teile.first(where: { $0.aufteilung.monitor.uuid == e.wert.monitor }) {
                ziel = teil.abbildung.zielAufMonitor(kachelpunkt: e.wert.kachelpunkt, groesse: e.wert.groesse,
                                                     bereich: e.wert.bereich, monitorUrsprung: r.origin, sichtbar: sichtbar)
            } else {
                let g = e.wert.groesse, p = e.wert.kachelpunkt
                ziel = zielRahmen(fenster: CGRect(x: r.minX + p.x - g.width / 2, y: r.minY + p.y - g.height / 2, width: g.width, height: g.height),
                                  nutzflaechen: [sichtbar])
            }
            ziele.append(Fensterwaechter.Buchziel(nummer: e.nummer, pid: e.pid, app: e.app, ziel: ziel))
        }
        let imBuch = Set(eintraege.map(\.nummer))
        for (nummer, s) in startbuch ?? [:] where !imBuch.contains(nummer) { lege(nummer, s.pid, "ohne Bucheintrag", s) }
        return (ziele, (monitorFehlt > 0 ? " · Monitor fehlt \(monitorFehlt)" : "") + (vollbild > 0 ? " · Vollbild (bleibt) \(vollbild)" : "")
                + (aussen > 0 ? " · auf ungeteiltem Bildschirm (bleibt) \(aussen)" : ""))
    }

    /// Schritt 1 des Abbaus: Fenster aus den Bereichen auf ihren geparkten Monitor stellen; sie kehren mit ihm zurück. Der Monitor mit
    /// dem Hauptbereich bleibt außen vor (bei zugeklapptem Deckel kann der auf dem anderen liegen, gemeint ist der Hauptbildschirm des
    /// Rückwegs): Gibt der Halter die Rolle zurück, tauschen die Schreibtische, und vorher Gestelltes läge wieder im Bereich. Folgt eine
    /// Rückkehr, bleibt alles liegen — Weggestelltes brächte macOS nicht mehr heim.
    private func ordnenVorDemEnde(_ l: Sitzungslauf, _ grund: Endgrund) async {
        guard l.bereitIDs != nil, l.halter?.lebt == true, !l.halterEndetSelbst, !l.gesperrt, !l.standbild, !appEndeWartet,
              grund != .notaus, grund != .bildschirmGeaendert, grund != .ruhezustandOderSperre, !rueckkehrFolgt(l, grund),
              l.umstellung == nil, l.lagewissen?.ungeteilteGeaendert != true,   // sonst sind die Parkplätze gerade unterwegs
              let b = buch else { return }
        let ohne = l.gesamt?.hauptBereich == nil ? nil : l.vorher.first(where: \.istHaupt)?.uuid
        let (ziele, dazu) = endziele(b, l, l.fensterregel, ohneMonitor: ohne)
        guard !ziele.isEmpty else { return }
        let darf = l.endeDarf
        let bilanz = await fensterwaechter.ordne(ziele, darf: { darf.darf }, bis: ProcessInfo.processInfo.systemUptime + Frist.ordnenVorEnde)
        protokoll(l, "Fenster auf den geparkten Monitor gestellt: " + bilanz.zeile + dazu)
    }

    /// Vor dem Abbau: Nummern der Vollbild-Schreibtische in den Bereichen — nur wenn danach ein Hinweis folgt.
    private func vollbilderInBereichen(_ l: Sitzungslauf, _ grund: Endgrund) async -> Set<UInt64> {
        guard let ids = l.bereitIDs?.values, grund != .notaus, !l.standbild, !l.halterEndetSelbst, !appEndeWartet, !l.gesperrt,
              !rueckkehrFolgt(l, grund) else { return [] }
        let lage = await Task.detached { Schreibtischliste.lies() }.value
        return Set(ids.flatMap { lage?[$0] ?? [] }.filter(\.istVollbild).map(\.id))
    }

    /// Nach „Ausgangslage erreicht“: wo sie jetzt liegen, als Satz für den Nutzer. Was zu sehen ist, braucht keinen.
    private func vollbildNachEnde(_ gesucht: Set<UInt64>) async -> String? {
        guard !gesucht.isEmpty, let lage = await Task.detached(operation: { Schreibtischliste.lies() }).value else { return nil }
        let je = lage.mapValues { $0.filter { gesucht.contains($0.id) && !$0.istSichtbar }.count }.filter { $0.value > 0 }
        guard je.count < 2 else { return T.vollbilderNachEnde(anzahl: je.values.reduce(0, +)) }
        guard let (id, zahl) = je.first else { return nil }
        let name = Self.messeMonitore().first { $0.id == id }?.name ?? ""
        return name.isEmpty ? nil : T.vollbildNachEnde(anzahl: zahl, bildschirm: name)
    }

    /// Nach „Ausgangslage erreicht“ kann die schwarze Unterlage der App „Bildschirmfreigabe“ auf einem falschen Bildschirm liegen:
    /// Ein kurzer eigener Prozess (`teiler-halter stoss`) lässt sie neu bauen (plaene/schwarzer-kasten.md). Liegt sie danach noch falsch,
    /// genau einmal erneut: Bis etwa 2 s nach einem Umzug baut die fremde App noch am falschen Ort (gemessen 25.12.2026).
    /// `lage` = alle Bildschirme, wie sie jetzt stehen müssen. nil = nichts zu tun, sonst die Abweichungen von `lage`.
    private func unterlageNeuBauen(_ l: Sitzungslauf, lage: [CGDirectDisplayID: CGRect], haupt: CGDirectDisplayID) async -> [String]? {
        func versetzt() async -> [UInt32]? { await Task.detached { Schreibtischliste.versetzteUnterlagen() }.value }
        func abweichungen() async -> [String] {
            await Task.detached {
                Anordnung.warteBisGleich(erwartet: lage, pixel: [:], alleIDs: Set(lage.keys), hauptID: haupt, hoechstens: 3)
            }.value
        }
        func darf() -> Bool {                    // folgt ein Speicherplatz, wird gleich wieder umgestellt
            l.endeDarf.darf && !l.standbild && !appEndeWartet && platzNachEnde?.nummer != l.nummer
        }
        guard darf(), let pfad = Self.halterPfad() else { return nil }
        let vorab = await abweichungen()
        guard vorab.isEmpty else { return vorab }
        guard var offen = await versetzt(), !offen.isEmpty, darf() else { return nil }
        var danach: [String] = []
        for versuch in 1...2 {
            protokoll(l, "Unterlage \(offen) versetzt, Versuch \(versuch): Ein Platzhalter spiegelt kurz den Hauptbildschirm \(haupt)")
            let beginn = ProcessInfo.processInfo.systemUptime
            let fehler = await Self.stoss(pfad, haupt: haupt)
            danach = await abweichungen()
            let nachher = await versetzt()
            protokoll(l, "Unterlage " + (nachher.map { $0.isEmpty ? "geheilt" : "NICHT geheilt \($0)" } ?? "unbekannt")
                      + " nach \(Self.sekunden(beginn))" + (fehler.map { " (stoss: \($0))" } ?? ""))
            guard fehler == nil, danach.isEmpty, let nachher, !nachher.isEmpty, darf() else { break }
            offen = nachher
        }
        return danach
    }

    /// nil = gut. Wartet höchstens 22 s (der Prozess beendet sich nach 20 s selbst), ohne die Oberfläche anzuhalten.
    private static func stoss(_ pfad: URL, haupt: CGDirectDisplayID) async -> String? {
        let p = Process()
        p.executableURL = pfad
        p.arguments = ["stoss", String(haupt)]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return "nicht startbar" }
        let frist = ProcessInfo.processInfo.systemUptime + 22
        while p.isRunning, ProcessInfo.processInfo.systemUptime < frist { try? await Task.sleep(nanoseconds: 100_000_000) }
        guard !p.isRunning else { kill(p.processIdentifier, SIGKILL); return "hart beendet" }
        return p.terminationReason == .exit && p.terminationStatus == 0 ? nil : "Ausgang \(p.terminationStatus)"
    }

    /// Buch und Startbuch verwerfen (je eine Zeile mit Grund); ohne Buch nichts.
    private func buchVerwerfen(_ grund: String, _ l: Sitzungslauf? = nil) {
        guard let b = buch else { return }
        let zahl = b.gueltige().count
        buch = nil
        startbuch = nil
        Protokoll.schreibe((l.map { "Sitzung \($0.nummer): " } ?? "") + "Fensterbuch: verworfen — \(zahl) Fenster (\(grund))")
    }

    // MARK: - Meldungen des Halters

    /// App-Teil des Starts: ab „bereit“ bis zur Rückfrage.
    private func startfristStellen(_ l: Sitzungslauf) {
        l.startfrist?.cancel()
        l.startfrist = einmalig(nach: Startfristen.nachBereit(bereiche: l.bereichszahl)) { [weak self, weak l] in
            guard let self, let l, self.lauf === l, self.zustand == .startet else { return }
            self.beenden(.fehler(T.startDauertZuLange), nummer: l.nummer)
        }
    }

    private func halterMeldung(_ nr: Int, _ m: Haltermeldung) {
        guard let l = lauf, l.nummer == nr else { return }    // alte Sitzung: verwerfen
        switch m {
        case .angelegt:                          // Bereiche da, gleich beginnt der Umbau
            guard !l.endeBegonnen, l.bereitIDs == nil else { return }
            for (id, foto) in l.fotos { l.vorhaenge[id] = Vorhang(monitorID: id, foto: foto) }
            l.fotos = [:]
            protokoll(l, "Halter: Bereiche angelegt — Vorhang zu auf Monitor \(l.vorhaenge.keys.sorted())")
        case .bereit(let ids, let dauerMs, let hauptBereich, let umgezogen, let vollbildImPark):
            guard l.bereitIDs == nil, !l.endeBegonnen else { return }
            l.bereitIDs = ids
            l.fotos = [:]                        // „angelegt“ kam nie an
            l.gemeldeterHauptbereich = hauptBereich
            protokoll(l, "Halter bereit nach \(dauerMs) ms — " + ids.keys.sorted().map { "\($0)→\(ids[$0]!)" }.joined(separator: ", ")
                      + " · Hauptbereich \(hauptBereich.map(String.init) ?? "keiner"), umgezogen \(umgezogen), Vollbild im Park \(vollbildImPark)")
            // Puls-Takt und Selbstwächter starten gemeinsam.
            l.selbstwaechter.starte()
            l.halter?.starteTakt(
                jeTakt: { [weak l] in l?.selbstwaechter.stempel() },
                schreibfehler: { [weak self, weak l] in
                    guard let self, let l else { return }
                    self.halterWeg(l)
                })
            startfristStellen(l)
            l.bereitWarten.erfuellen(true)
        case .steht(let runde):
            protokoll(l, "Halter: Lage \(runde) steht")
            umgestellt(l, runde)
        case .stehtNicht(let runde, let grund):
            protokoll(l, "Halter: Lage \(runde) steht nicht — \(grund)")
            if l.umstellung?.runde == runde { umstellungGescheitert(l, nochmal: true) }
        case .fehler(let text):
            l.halterEndetSelbst = true
            protokoll(l, "Halter meldet Fehler: \(text)")
            beenden(.fehler(text), nummer: nr, hinweis: T.aufbauGescheitert)      // der Halter meldet Fehler nur vor „bereit“
        case .ende(let grund):
            l.halterEndetSelbst = true
            protokoll(l, "Halter meldet Ende: \(T.endgrundProtokoll(grund))")
            beenden(grund, nummer: nr)
        }
    }

    /// Prozess-Ende des Halters (der Zeigerfang ist schon im Hintergrund gestoppt).
    private func halterProzessEnde(_ nr: Int, _ status: Int32, _ angefordert: Bool) {
        guard let l = lauf, l.nummer == nr else { return }
        l.halterEndetSelbst = true
        if !l.endeBegonnen {
            protokoll(l, "Halter unerwartet beendet (\(status))")
            beenden(.halterBeendet, nummer: nr, hinweis: l.bereitIDs == nil ? T.aufbauGescheitert : nil)
        }
    }

    /// Schreibfehler zum Halter = Halter weg: Zeiger sofort frei, Ende ohne Halter-Schritt.
    private func halterWeg(_ l: Sitzungslauf) {
        if let zf = l.zeigerfang { Task.detached { zf.stoppe() } }
        l.halterEndetSelbst = true
        beenden(.halterBeendet, nummer: l.nummer)
    }

    // MARK: - Ende

    /// Alle stehenden Bilder sofort weg (auch beim Beenden: Das schließt die eingefrorenen Ausgaben).
    private func vorhaengeWeg(_ l: Sitzungslauf, _ grund: String) {
        l.fotos = [:]
        for v in l.vorhaenge.values { v.sofortWeg(grund) }
        l.vorhaenge = [:]
    }

    /// Nur von der Oberfläche gerufen (Menü/Fensterknopf „Teilung beenden“, Rückfrage „Zurück“/Esc) = Handlung des Nutzers:
    /// Gedächtnis sofort löschen, VOR `endeAnstossen` (das kehrt während `.endet` sofort zurück). Ohne Teilung, aber mit
    /// fälliger Rückkehr: nur Eintrag und Merker löschen. Ohne Teilung, pausiert mit gemerkter Teilung: alle aktiven
    /// Einträge löschen (`pausiert` bleibt — zurück setzt es nur „Behalten“ von Hand).
    func beenden(_ grund: Endgrund) {
        platzVerwerfen("Teilung beenden")
        guard let l = lauf else {
            guard let g = gedaechtnis else { return }
            if g.pausiertMitAktivem {
                let weg = g.loescheAlleAktiven()
                Protokoll.schreibe("Gedächtnis: Teilung beenden (pausiert) — gelöscht: " + weg.joined(separator: ", "))
                rueckkehrSetzen(false)
                hinweis = nil                                    // „nicht wiederhergestellt“ gilt nicht mehr
                aenderung?()
            } else if g.rueckkehrFaellig {
                faelligeLoeschen(g, wie: "Teilung beenden")
            }
            return
        }
        nutzerBeendet(l, wie: "Teilung beenden (\(T.endgrundProtokoll(grund)))")
        endeAnstossen(l, grund, hinweis: nil)
    }

    /// Notaus ⌃⌥⌘Esc = Handlung des Nutzers.
    private func notausGedrueckt(nummer: Int) {
        guard let l = lauf, l.nummer == nummer else { return }
        vorhaengeWeg(l, "Notaus")
        platzVerwerfen("Notaus")
        if l.endeBegonnen { l.endeDarf.setze(false) }   // zweiter Druck: auch das Ordnen der Fenster abbrechen
        nutzerBeendet(l, wie: "Notaus")
        beenden(.notaus, nummer: nummer)
    }

    /// `hinweis`: eigener Satz statt „Teilung beendet: <Grund>“ — ins Protokoll kommt immer der Grund.
    private func beenden(_ grund: Endgrund, nummer: Int, hinweis: String? = nil) {
        guard let l = lauf, l.nummer == nummer else { return }
        endeAnstossen(l, grund, hinweis: hinweis)
    }

    // MARK: - Stehen lassen (plaene/ohne-warnseite.md L)

    /// EIN Eingang für alle Systemsignale und den Aufnahmefehler: Merker setzen, dann fragen. Vor „läuft“ gelten die bisherigen
    /// Wege, danach entscheidet allein `Lageregel.tat` am frisch gemessenen Bestand.
    private func systemsignal(_ s: Systemsignal, text: String? = nil, nummer: Int) {
        Protokoll.schreibe("Sitzung \(nummer): Systemsignal: \(s.rawValue)" + (text.map { " — \($0)" } ?? ""))
        guard let l = lauf, l.nummer == nummer else { return }
        switch s {                               // auch im Abbau: Kennwortfeld und Aufwachen gehen vor
        case .gesperrt, .bildschirmeSchlafen, .ruhezustand, .sitzungInaktiv: vorhaengeWeg(l, "Systemsignal \(s.rawValue)")
        case .entsperrt, .bildschirmeWach, .bildschirmmeldung, .aufnahmeFehler: break
        }
        if l.endeBegonnen {                      // der Abbau läuft: Unter der Sperre stellt niemand mehr Fenster
            if s == .gesperrt { l.gesperrt = true }
            if s == .gesperrt || s == .ruhezustand || s == .sitzungInaktiv { l.endeDarf.setze(false) }
            return
        }
        let jetzt = ProcessInfo.processInfo.systemUptime
        switch s {
        case .gesperrt: l.gesperrt = true; l.gesperrtSeit = jetzt
        case .entsperrt: l.gesperrt = false; l.gesperrtSeit = nil; l.offenSeit = jetzt
        case .bildschirmeSchlafen: l.wachSeit = nil
        case .bildschirmeWach: l.wachSeit = jetzt; l.offenSeit = jetzt
        case .ruhezustand: l.ruhezustand = true
        case .sitzungInaktiv: l.benutzerwechsel = true
        case .aufnahmeFehler: l.aufnahmeFehler = text ?? ""
        case .bildschirmmeldung: ungeteilteVergleichen(l)
        }
        guard zustand == .laeuft else {
            switch s {
            case .gesperrt, .bildschirmeSchlafen, .ruhezustand, .sitzungInaktiv: beenden(.ruhezustandOderSperre, nummer: nummer)
            case .aufnahmeFehler: beenden(.fehler(text ?? ""), nummer: nummer, hinweis: T.bilduebertragungAbgebrochen)
            case .bildschirmmeldung: lageFragen(l, nach: 0.3)
            case .entsperrt, .bildschirmeWach: break
            }
            return
        }
        if s == .gesperrt || s == .bildschirmeSchlafen {
            l.nachlaufRunde += 1                 // ein älterer Nachlauf gilt nicht mehr
            l.dunkelSeitBild = true
            l.wachschalter.setze(false)          // keine Wache, bis Lage und Bild wieder bestätigt sind
        }
        switch s {
        case .gesperrt, .entsperrt, .ruhezustand, .sitzungInaktiv: lageFragen(l, nach: 0)
        // macOS beendet die Aufnahmen 0,02–0,15 s VOR „Bildschirme schlafen“ (09.12. 21:12:04): erst danach urteilen.
        case .aufnahmeFehler, .bildschirmeSchlafen: lageFragen(l, nach: 1)
        case .bildschirmmeldung: lageFragen(l, nach: l.gesperrt ? 0 : 1)
        case .bildschirmeWach:
            lageFragen(l, nach: l.gesperrt ? 0 : 1)
            DispatchQueue.main.asyncAfter(deadline: .now() + Lageregel.monitorFrist) { [weak self, weak l] in
                MainActor.assumeIsolated { if let self, let l, l.wachSeit == jetzt { self.lageFragen(l, nach: 0) } }
            }
        }
    }

    /// Seit der bestätigten Lage kam oder ging ein ungeteilter Bildschirm: Der Merker bleibt, auch wenn er zurückkehrt — macOS hat
    /// seinen Schreibtisch inzwischen aufgelöst. Leere Liste (alles schläft) zählt nicht.
    private func ungeteilteVergleichen(_ l: Sitzungslauf, _ gemessen: Set<CGDirectDisplayID>? = nil) {
        guard let w = l.lagewissen, !w.ungeteilteGeaendert else { return }
        let eigene = w.bereiche.union(w.geteilte).union(w.weichende)
        let aktive = gemessen ?? Set(Anordnung.messen().map(\.id))
        guard !aktive.isEmpty else { return }
        let vorher = Set(w.bestaetigt.keys).subtracting(eigene), jetzt = aktive.subtracting(eigene)
        guard vorher != jetzt else { return }
        l.lagewissen?.ungeteilteGeaendert = true
        if zustand == .laeuft {                  // macOS verlegt jetzt Fenster: nichts merken, nichts mehr nach der alten Lage stellen
            _ = buch?.ruhen(ab: ProcessInfo.processInfo.systemUptime)
            l.wachschalter.setze(false)
        }
        protokoll(l, "Lage: ungeteilte Bildschirme \(jetzt.sorted()) statt \(vorher.sorted())")
    }

    /// Fragt die Regel nach `sekunden`; ein neues Signal verschiebt die Frage („nach 1 s Ruhe“). 0 = sofort.
    private func lageFragen(_ l: Sitzungslauf, nach sekunden: TimeInterval) {
        l.lagefrage?.cancel()
        l.lagefrage = nil
        guard sekunden > 0 else { return lageBeurteilen(l) }
        l.lagefrage = einmalig(nach: sekunden) { [weak self, weak l] in
            guard let self, let l else { return }
            l.lagefrage = nil
            self.lageBeurteilen(l)
        }
    }

    private func lageBeurteilen(_ l: Sitzungslauf) {
        guard lauf === l, !l.endeBegonnen, let w = l.pruefwerte, let wissen = l.lagewissen else { return }   // vor Schritt 7: nichts zu prüfen
        guard l.umstellung == nil else { return }   // nach der Antwort des Halters wird neu gefragt
        guard zustand == .laeuft else {          // Start und Prüfzeit: jede Abweichung beendet
            let liste = Anordnung.abweichungen(erwartet: w.erwartet, pixel: [:], alleIDs: w.alleIDs, hauptID: w.hauptID)
            guard !liste.isEmpty else { return }
            protokoll(l, "Anordnung weicht ab — " + liste.joined(separator: "; "))
            return beenden(.bildschirmGeaendert, nummer: l.nummer)
        }
        lageHandeln(l, wissen, w)
    }

    /// Bestand messen, Regel fragen, Tat ausführen.
    private func lageHandeln(_ l: Sitzungslauf, _ wissen: Lagewissen,
                             _ w: (erwartet: [CGDirectDisplayID: CGRect], alleIDs: Set<CGDirectDisplayID>, hauptID: CGDirectDisplayID)) {
        let jetzt = ProcessInfo.processInfo.systemUptime
        let gemessen = Anordnung.messen()
        // Für Soll-Lage und Vergleich ohne die weichenden Bereiche, sonst gälten sie als fremde Monitore. Die Regel zieht sie selbst ab.
        let bleibende = gemessen.filter { !wissen.weichende.contains($0.id) }
        let d = UserDefaults.standard
        // Alle vier sind an. Ausschalten: `defaults write com.displayquad.app sperreHalten -bool false`, ebenso `sperreLeihen`,
        // `deckelUmstellen` und `monitorWegHalten` (ein geteilter Monitor fällt weg: die übrigen bleiben geteilt). Der Ruhezustand
        // bleibt Abbau.
        func an(_ schluessel: String) -> Bool { d.object(forKey: schluessel) == nil || d.bool(forKey: schluessel) }
        let schalter = Lageschalter(sperreHalten: an("sperreHalten"), leihen: an("sperreLeihen"), umstellen: an("deckelUmstellen"),
                                    verkleinern: an("monitorWegHalten"))
        let soll = schalter.umstellen && wissen.ungeteilteGeaendert
            ? sollLage(l, wissen, bleibende, haupt: CGMainDisplayID()) : nil
        let bestand = Lagebestand(
            rahmen: Dictionary(uniqueKeysWithValues: gemessen.map { ($0.id, $0.rahmen) }), haupt: CGMainDisplayID(),
            echteWach: Set(gemessen.map(\.id).filter { CGDisplayVendorNumber($0) != Kennung.hersteller && CGDisplayIsAsleep($0) == 0 }),
            gesperrt: l.gesperrt, ruhezustand: l.ruhezustand, benutzerwechsel: l.benutzerwechsel, halterLebt: l.halter?.lebt == true,
            sekundenSeitWach: l.wachSeit.map { jetzt - $0 }, sekundenSeitOffen: l.offenSeit.map { jetzt - $0 },
            sekundenSeitSperre: l.gesperrtSeit.map { jetzt - $0 },
            dunkelSeitBild: l.dunkelSeitBild, aufnahmeAbgebrochen: l.aufnahmeFehler != nil, sollRechenbar: soll != nil)
        let tat = Lageregel.tat(wissen: wissen, bestand: bestand, schalter: schalter)
        protokoll(l, "Lage: \(tat) — Bildschirme \(gemessen.map(\.id).sorted()), Hauptbildschirm \(bestand.haupt), echte wach \(bestand.echteWach.sorted())"
                  + (l.gesperrt ? ", gesperrt" : "") + (l.dunkelSeitBild ? ", war dunkel" : "") + (l.aufnahmeFehler == nil ? "" : ", Aufnahme abgebrochen")
                  + (wissen.weichende.isEmpty ? "" : ", weichen \(wissen.weichende.sorted())")
                  + (wissen.ungeteilteGeaendert ? ", ungeteilter Bildschirm geändert" : "") + (schalter.sperreHalten ? "" : ", Schalter sperreHalten aus"))
        switch tat {
        case .nichts:
            if bestand.echteWach.isEmpty { break }   // im Dunkeln bleibt die Wache aus
            if l.parkwache == nil { einrichten(l) } else { l.wachschalter.setze(true) }
        case .halten: break
        case .warten(let s):
            // Ein eingeplanter Nachlauf gilt nicht mehr; einer, der schon neu startet, läuft zu Ende (sonst bliebe ein Bild stehen).
            if l.dunkelSeitBild { l.nachlaufRunde += 1 }
            lageFragen(l, nach: s)
        case .nachlauf:
            l.nachlaufRunde += 1
            let runde = l.nachlaufRunde
            l.einrichtRunde = runde
            l.umstellVersuche = 0                // die Lage ist bestätigt
            Task {
                await self.nachlauf(l, runde: runde, beginn: l.offenSeit ?? jetzt)
                await self.fensterNachUmstellen(l, runde)
            }
        case .aufnahmeEnde: beenden(.fehler(l.aufnahmeFehler ?? ""), nummer: l.nummer, hinweis: T.bilduebertragungAbgebrochen)
        case .abbau(let grund):
            // Im Schlaf auf- oder zugeklappt: Die Meldung kam, als die Liste der Bildschirme noch leer war.
            if !wissen.ungeteilteGeaendert {
                ungeteilteVergleichen(l, Set(bleibende.map(\.id)))
                if l.lagewissen?.ungeteilteGeaendert == true { return lageBeurteilen(l) }
            }
            let liste = Anordnung.abweichungen(erwartet: w.erwartet, pixel: [:], alleIDs: w.alleIDs, hauptID: w.hauptID)
            if !liste.isEmpty { protokoll(l, "Anordnung weicht ab — " + liste.joined(separator: "; ")) }   // Rahmen ist/soll zum Nachlesen
            beenden(grund, nummer: l.nummer)
        case .verkleinern: verkleinern(l, vorhandene: Set(bleibende.map(\.id)))
        case .leihen: leihen(l)
        case .zurueckgeben: stelleUm(l, .zurueck, soll: Self.lagen(w.erwartet))
        case .leiheVergessen:
            l.lagewissen?.leihe = nil
            lageBeurteilen(l)
        case .umstellen(let mitNachlauf):
            guard let soll else { return beenden(.bildschirmGeaendert, nummer: l.nummer) }
            if mitNachlauf { l.dunkelSeitBild = true }   // danach verlangt die Regel von selbst den Nachlauf
            umstellen(l, soll)
        }
    }

    // MARK: Verkleinern: Ein geteilter Monitor ist weg, die übrigen bleiben geteilt (plaene/monitor-faellt-weg.md)

    /// Nimmt die fehlenden Monitore aus allem, was die App über die Teilung weiß; ihre Bereiche weichen. Alles Weitere ist der Weg
    /// `.umstellen`. Ohne `await`: Dazwischen sähe jeder andere eine halbe Teilung.
    private func verkleinern(_ l: Sitzungslauf, vorhandene: Set<UInt32>) {
        let fehlende = l.teile.filter { !vorhandene.contains($0.aufteilung.monitor.id) }
        var weichende = Set<UInt32>()
        for teil in fehlende {
            teil.ausgabe?.schliesse()
            teil.abgriff.stoppe()                // schaltet auch ihre Fehlermeldungen sofort stumm
            let nummern = teil.aufteilung.bereiche.map(\.nummer)
            for n in nummern { if let id = l.bereitIDs?.removeValue(forKey: n) { weichende.insert(id) } }
            protokoll(l, "Monitor \(teil.aufteilung.monitor.id) fehlt — Ausgabe geschlossen, Aufnahme angehalten, Bereiche \(nummern) weichen")
        }
        let monitore = Set(fehlende.map(\.aufteilung.monitor.id)), uuids = Set(fehlende.map(\.aufteilung.monitor.uuid))
        l.teile.removeAll { monitore.contains($0.aufteilung.monitor.id) }
        l.wahl.removeAll { uuids.contains($0.uuid) }
        l.gesamt = l.gesamt?.ohne(monitore)
        l.lagewissen?.bereiche.subtract(weichende)
        l.lagewissen?.geteilte.subtract(monitore)
        l.lagewissen?.weichende.formUnion(weichende)
        l.lagewissen?.ungeteilteGeaendert = true
        _ = buch?.ruhen(ab: ProcessInfo.processInfo.systemUptime)   // wie `ungeteilteVergleichen`: macOS verlegt jetzt Fenster
        l.wachschalter.setze(false)
        aenderung?()
        lageBeurteilen(l)
    }

    // MARK: Umstellen: Ein Bildschirm ging oder ein ungeteilter kam zurück (Deckel, Kabel) — die Teilung bleibt, nur die Lage rückt nach

    /// Die Lage der Teilung mit den jetzt vorhandenen Bildschirmen (`gemessen` ohne weichende). Hauptbildschirm bleibt, wen macOS gewählt
    /// hat; liegt die Rolle noch auf dem unter der Sperre geliehenen Monitor, bekommt sie der Bereich von vor der Leihe zurück. Lag sie
    /// auf einem Bereich, der weicht, gilt der Hauptbildschirm der gerechneten Lage. Ist mehr von der gemerkten Gruppe da als geteilt:
    /// nil, also Abbau, danach kommt die größere Gruppe.
    private func sollLage(_ l: Sitzungslauf, _ wissen: Lagewissen, _ gemessen: [Monitor], haupt: UInt32) -> Solllage? {
        guard let gebaut = l.gesamt, let ids = l.bereitIDs, !mehrDa(l, gemessen.map(\.uuid)) else { return nil }
        let vorhandene = Set(gemessen.map(\.id)).subtracting(wissen.bereiche)
        let h = wissen.geteilte.contains(haupt) ? l.hauptVorLeihe ?? haupt : haupt
        let wahl = ids.first { $0.value == h }.map { Hauptwahl.bereich($0.key) }
            ?? (vorhandene.subtracting(wissen.geteilte).contains(h) ? .ungeteilt(h) : nil)
        return solllage(startlage: l.startlage, vorhandene: vorhandene, gebaut: gebaut, haupt: wahl)
    }

    private func umstellen(_ l: Sitzungslauf, _ soll: Solllage) {
        guard let ids = l.bereitIDs else { return }
        l.nachlaufRunde += 1                     // ein Nachlauf oder Einrichten für die alte Lage gilt nicht mehr
        l.wachschalter.setze(false)
        l.parkwache?.stoppe()
        l.parkwache = nil                        // fehlt sie, richtet die Regel nach dem Umstellen neu ein
        _ = buch?.ruhen(ab: ProcessInfo.processInfo.systemUptime)
        stelleUm(l, .umstellen, soll: Self.lagen(Self.weltlage(soll.gesamt, ids: ids)), danach: soll)
    }

    /// Der Halter hat umgestellt: Ab jetzt ist das die bestätigte Lage — auch wenn inzwischen gesperrt wurde.
    private func lageUebernehmen(_ l: Sitzungslauf, _ soll: Solllage) {
        guard let ids = l.bereitIDs else { return }
        let lage = Self.weltlage(soll.gesamt, ids: ids)
        let haupt = lage.first { $0.value.origin == .zero }?.key ?? CGMainDisplayID()
        l.vorher = soll.monitore
        l.gesamt = soll.gesamt
        for (teil, neu) in zip(l.teile, soll.gesamt.teile) { teil.stelle(neu) }
        l.lagewissen?.bestaetigt = lage
        l.lagewissen?.bestaetigtHaupt = haupt
        l.lagewissen?.ungeteilteGeaendert = false
        monitore = soll.monitore
        protokoll(l, "Umgestellt — Bereiche " + soll.gesamt.teile.flatMap(\.bereiche).map { "\($0.nummer) \(Self.text($0.rahmen))" }.joined(separator: ", ")
                  + " · Park " + soll.gesamt.parkplaetze.map(Self.text).joined(separator: ", ") + " · Hauptbildschirm \(haupt)")
        aenderung?()
    }

    /// Ausgabe, Zaun, Fenster und Wache für die neue Lage, wenn die Aufnahmen durchgelaufen sind (sonst erledigt es der Nachlauf).
    private func einrichten(_ l: Sitzungslauf) {
        guard l.einrichtRunde != l.nachlaufRunde else { return }   // läuft schon
        l.nachlaufRunde += 1
        let runde = l.nachlaufRunde
        l.einrichtRunde = runde
        Task {
            guard await self.ausgabeUndZaun(l, runde) else { return }
            l.wachschalter.setze(l.lagewissen?.ungeteilteGeaendert != true)
            await self.fensterNachUmstellen(l, runde)
        }
    }

    /// Letzter Schritt nach dem Umstellen: was nicht mehr auf seinem Bildschirm liegt, laut Buch zurückstellen; dann wachen Park-Wächter
    /// und Buch weiter. Ohne vorheriges Umstellen (Park-Wächter läuft) nichts. Bricht eine Sperre ab, folgt es nach dem Entsperren.
    private func fensterNachUmstellen(_ l: Sitzungslauf, _ runde: Int) async {
        // Bewegt sich der Deckel schon wieder, richtet die nächste Umstellung alles neu.
        func aktuell() -> Bool { nachlaufGilt(l, runde) && l.lagewissen?.ungeteilteGeaendert != true }
        guard aktuell(), l.parkwache == nil, let ids = l.bereitIDs, let b = buch else { return }
        for teil in l.teile { teil.nutzflaechen = Self.nutzflaechen(teil.aufteilung, ids: ids) }
        let (ziele, dazu) = buchziele(b.gueltige(), in: l)
        let verrutscht = await fensterwaechter.verrutschte(ziele)
        guard aktuell() else { return }
        let schalter = l.wachschalter
        let bilanz = await fensterwaechter.ordne(verrutscht, darf: { schalter.darf }, bis: ProcessInfo.processInfo.systemUptime + Frist.ordnen)
        guard aktuell() else { return }
        protokoll(l, "Fenster nach dem Umstellen: \(ziele.count) im Buch, \(verrutscht.count) verrutscht — " + bilanz.zeile + dazu)
        parkwacheStarten(l)
        b.weiter()
        protokoll(l, "Fensterbuch: schreibt wieder")
    }

    /// Die Rahmen aller Bildschirme während der Teilung: Bereiche, geteilte Monitore an ihrem Parkplatz, ungeteilte.
    private static func weltlage(_ g: Gesamtaufteilung, ids: [Int: UInt32]) -> [CGDirectDisplayID: CGRect] {
        var lage: [CGDirectDisplayID: CGRect] = [:]
        for teil in g.teile {
            lage[teil.monitor.id] = teil.parkRahmen
            for b in teil.bereiche { if let id = ids[b.nummer] { lage[id] = b.rahmen } }
        }
        for u in g.ungeteilte { lage[u.id] = u.rahmen }
        return lage
    }

    private static func lagen(_ welt: [CGDirectDisplayID: CGRect]) -> [Halterplan.Lage] {
        welt.map { Halterplan.Lage(id: $0.key, ursprung: $0.value.origin, groesse: $0.value.size) }
    }

    // MARK: Leihen: Unter der Sperre gehört die Hauptrolle auf einen echten Bildschirm, sonst ist das Kennwortfeld nicht zu sehen

    /// Alle Bildschirme gemeinsam so verschieben, dass der geparkte Monitor, zu dem der Hauptbildschirm gehört, bei (0,0) liegt.
    private func leihen(_ l: Sitzungslauf) {
        let weichende = l.lagewissen?.weichende ?? []
        let lage = Anordnung.messen().filter { !weichende.contains($0.id) }, haupt = CGMainDisplayID()
        guard let teil = l.teile.first(where: { t in t.aufteilung.bereiche.contains { l.bereitIDs?[$0.nummer] == haupt } }),
              let park = lage.first(where: { $0.id == teil.aufteilung.monitor.id }) else {
            return beenden(.ruhezustandOderSperre, nummer: l.nummer)
        }
        ungeteilteVergleichen(l, Set(lage.map(\.id)))   // im Schlaf zugeklappt: Die Meldung kam, als die Liste noch leer war
        l.lagewissen?.leihe = Lagewissen.Leihe(bestand: Set(lage.map(\.id)), monitor: park.id)
        l.hauptVorLeihe = haupt
        // Der Zeiger kommt auf den Bildschirm mit dem Kennwortfeld.
        stelleUm(l, .leihen, soll: lage.map {
            Halterplan.Lage(id: $0.id, ursprung: CGPoint(x: $0.rahmen.minX - park.rahmen.minX, y: $0.rahmen.minY - park.rahmen.minY), groesse: $0.rahmen.size)
        }, zeiger: CGPoint(x: park.rahmen.midX, y: park.rahmen.midY))
    }

    /// EINE Umstellung durch den Halter. Der Zaun kennt nur die alte Lage und steht vorher still; einen neuen setzt `ausgabeUndZaun`.
    private func stelleUm(_ l: Sitzungslauf, _ art: Umstellung.Art, soll: [Halterplan.Lage], danach: Solllage? = nil,
                          zeiger: CGPoint? = nil) {
        l.lageRunde += 1
        let runde = l.lageRunde
        let was = switch art {
        case .leihen: "Hauptrolle an den echten Monitor (Sperre)"
        case .zurueck: "Hauptrolle zurück"
        case .umstellen: "Teilung in die neue Lage"
        }
        protokoll(l, "Lage \(runde): \(was)")
        if art != .leihen { l.umstellVersuche += 1 }
        l.umstellung = Umstellung(runde: runde, art: art, danach: danach)   // belegt, bevor der Zaun steht: keine zweite daneben
        let zaun = l.zeigerfang
        l.zeigerfang = nil
        Task { [self, l] in
            if let zaun { await Task.detached { zaun.stoppe() }.value }
            guard self.lauf === l, !l.endeBegonnen, l.umstellung?.runde == runde else { return }
            if let zeiger {
                CGWarpMouseCursorPosition(zeiger)
                CGAssociateMouseAndMouseCursorPosition(1)
            }
            guard let h = l.halter, h.sende(.lage(runde: runde, soll: soll, rueckweg: l.rueckweg)) else { return self.halterWeg(l) }
            l.umstellung?.frist = self.einmalig(nach: art == .leihen ? Frist.leihen : Frist.umstellen) { [weak self, weak l] in
                guard let self, let l, l.umstellung?.runde == runde else { return }
                self.protokoll(l, "Lage \(runde): keine Antwort des Halters")
                // Ein hängender Aufruf liest weder Befehl noch Eingabe-Ende, und das Kennwortfeld geht vor: der einzige harte Weg nach „bereit“.
                if art == .leihen { l.halter?.endeAnfordern() }
                self.umstellungGescheitert(l, nochmal: false)
            }
        }
    }

    private func umgestellt(_ l: Sitzungslauf, _ runde: Int) {
        guard let u = l.umstellung, u.runde == runde else { return }
        u.frist?.cancel()
        l.umstellung = nil
        guard !l.endeBegonnen else { return }
        if u.art != .leihen {                    // die Hauptrolle ist wieder dort, wo sie hingehört
            l.lagewissen?.leihe = nil
            l.hauptVorLeihe = nil
            l.umstellVersuche = 0
            // Währenddessen abgebrochene oder erst halb neu gestartete Aufnahmen holt der Nachlauf nach.
            if l.aufnahmeFehler != nil || l.neustartOffen { l.dunkelSeitBild = true }
        }
        if let soll = u.danach {
            lageUebernehmen(l, soll)
            ungeteilteVergleichen(l)             // Ging der Deckel währenddessen wieder auf, galt die Meldung noch der alten Lage
            if !l.gesperrt, l.lagewissen?.ungeteilteGeaendert == true { return lageFragen(l, nach: 1) }
        }
        lageBeurteilen(l)                        // Inzwischen kann entsperrt, wieder gesperrt oder umgesteckt worden sein
    }

    /// `nochmal`: Der Halter lebt und hat geantwortet. Schlug Umstellen oder Rückgabe fehl, weil sich gerade noch etwas änderte (schnell
    /// zu und wieder auf; Deckel auf und zugleich entsperrt), genügt einmal neu messen; sonst Abbau und Rückkehr.
    private func umstellungGescheitert(_ l: Sitzungslauf, nochmal: Bool) {
        guard let u = l.umstellung else { return }
        u.frist?.cancel()
        l.umstellung = nil
        if nochmal, u.art != .leihen, l.umstellVersuche < 2, !l.endeBegonnen { return lageFragen(l, nach: l.gesperrt ? 0 : 1) }
        beenden(u.art == .leihen ? .ruhezustandOderSperre : .bildschirmGeaendert, nummer: l.nummer)
    }

    /// Nach jeder Umstellung (sie nimmt den Zaun weg): Ausgabefenster auf ihre Monitore in der neuen Lage, neuer Zaun. false = Ende
    /// angestoßen, überholt oder die Regel wird neu gefragt.
    private func ausgabeUndZaun(_ l: Sitzungslauf, _ runde: Int) async -> Bool {
        guard l.zeigerfang == nil, let gesamt = l.gesamt, let w = l.pruefwerte else { return true }
        func scheitert(_ grund: String, endgueltig: Bool = false) -> Bool {
            protokoll(l, "Nach der Umstellung lässt sich die Teilung nicht einrichten — \(grund)")
            // Ging inzwischen ein weiterer geteilter Monitor (zweites Kabel), entscheidet die Regel neu. Die neue Runde lässt diese enden.
            // `endgueltig`: Eine Ausgabe hat sich geschlossen, ihr Monitor bliebe dunkel.
            let da = Set(Anordnung.messen().map(\.id))
            if !endgueltig, !da.isEmpty, l.teile.contains(where: { !da.contains($0.aufteilung.monitor.id) }) {
                l.nachlaufRunde += 1
                lageFragen(l, nach: 1)
            } else {
                beenden(.bildschirmGeaendert, nummer: l.nummer)
            }
            return false
        }
        let kennt = await appKitKennt(w.erwartet, bis: ProcessInfo.processInfo.systemUptime + Startfristen.sichtbar(bereiche: l.bereichszahl),
                                      gilt: { self.nachlaufGilt(l, runde) })
        guard nachlaufGilt(l, runde) else { return false }
        guard kennt else { return scheitert("AppKit kennt die Lage nicht") }
        let zaun = Zeigerfang(gesamt: gesamt, einstellung: start.schwelle)
        do {
            for teil in l.teile { try teil.ausgabe?.setze(teil.aufteilung) }
            try await Task.detached { try zaun.starte() }.value
        } catch {
            Task.detached { zaun.stoppe() }
            guard nachlaufGilt(l, runde) else { return false }
            if case Ausgabefehler.fensterFalsch = error { return scheitert("\(error)", endgueltig: true) }
            return scheitert("\(error)")
        }
        guard nachlaufGilt(l, runde) else { Task.detached { zaun.stoppe() }; return false }
        l.zeigerfang = zaun
        l.halter?.uebergib(zaun)
        return true
    }

    /// Wartet, bis `NSScreen` diese Bildschirme mit diesen Rahmen kennt (es erfährt Umstellungen später als CoreGraphics).
    private func appKitKennt(_ lage: [CGDirectDisplayID: CGRect], bis: TimeInterval, gilt: () -> Bool) async -> Bool {
        while gilt() {
            let hoehe = CGDisplayBounds(CGMainDisplayID()).height
            let ist = Dictionary(NSScreen.screens.compactMap { s in Self.anzeigeID(s).map { ($0, s.frame) } }, uniquingKeysWith: { a, _ in a })
            let passt = lage.allSatisfy { id, r in
                guard let f = ist[id] else { return false }
                return abs(f.minX - r.minX) < 1 && abs(f.minY - (hoehe - r.maxY)) < 1 && abs(f.width - r.width) < 1 && abs(f.height - r.height) < 1
            }
            if passt { return true }
            if ProcessInfo.processInfo.systemUptime >= bis { return false }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return false
    }

    /// „Bereich 1: 0.4 s complete (Bild 0.4 s) · Bereich 2: keine Probe“ über alle Teile.
    private func probenText(_ l: Sitzungslauf) -> String {
        var teile: [String] = []
        for teil in l.teile {
            let p = teil.abgriff.letzteProben()
            for b in teil.aufteilung.bereiche {
                guard let x = p[b.nummer] else { teile.append("Bereich \(b.nummer): keine Probe"); continue }
                teile.append("Bereich \(b.nummer): \(String(format: "%.1f", x.alter)) s \(x.status)"
                             + " (Bild \(x.bildAlter.map { String(format: "%.1f s", $0) } ?? "keins"))")
            }
        }
        return teile.isEmpty ? "keine Bereiche" : teile.joined(separator: " · ")
    }

    /// Gilt der Nachlauf dieser Runde noch? Vor jedem Schritt und nach jedem `await` (auch nach einem Wurf).
    private func nachlaufGilt(_ l: Sitzungslauf, _ runde: Int) -> Bool {
        lauf === l && !l.endeBegonnen && l.nachlaufRunde == runde
    }

    /// Nachlauf nach Sperre oder Dunkel, wenn die Lage bestätigt ist: Aufnahmen neu starten. Gilt die Runde nicht mehr: still beenden.
    private func nachlauf(_ l: Sitzungslauf, runde: Int, beginn: TimeInterval) async {
        guard nachlaufGilt(l, runde) else { return }
        protokoll(l, "Nachlauf Runde \(runde): letzte Proben vor dem Neustart — " + probenText(l))
        // Vor dem Neustart alle alten Ströme stumm schalten: Ein alter Strom könnte sonst mit einem Fehler die Teilung beenden.
        l.neustartOffen = true
        for teil in l.teile { teil.abgriff.stoppe() }
        guard await ausgabeUndZaun(l, runde) else { return }
        l.dunkelSeitBild = false
        l.aufnahmeFehler = nil
        l.wachschalter.setze(l.lagewissen?.ungeteilteGeaendert != true)   // Lage bestätigt → Wache und Buch dürfen wieder

        // Abgriff jedes Teils nacheinander mit denselben Werten neu starten (`starte` hält die alten Ströme selbst an).
        let neustartBeginn = ProcessInfo.processInfo.systemUptime
        for teil in l.teile {
            guard let neustart = teil.neustart else {
                protokoll(l, "Nachlauf: Teil ohne Neustart-Hülle — übersprungen")
                continue
            }
            do {
                try await neustart()
            } catch {
                guard nachlaufGilt(l, runde) else { return }
                protokoll(l, "Nachlauf: Neustart der Aufnahme scheitert — \(error.localizedDescription)")
                return endeAnstossen(l, .fehler(error.localizedDescription), hinweis: T.bilduebertragungAbgebrochen)
            }
            guard nachlaufGilt(l, runde) else { return }
        }
        l.neustartOffen = false
        let neustartDauer = ProcessInfo.processInfo.systemUptime - neustartBeginn

        // Bis 3 s auf das erste neue Bild je Bereich warten (nie blockierend, alle 0,1 s nachsehen).
        let warteBeginn = ProcessInfo.processInfo.systemUptime
        let alle = l.teile.reduce(0) { $0 + $1.aufteilung.bereiche.count }
        while true {
            let jetzt = ProcessInfo.processInfo.systemUptime
            let seitNeustart = jetzt - neustartBeginn
            var fehlend: [Int] = []
            for teil in l.teile {
                let p = teil.abgriff.letzteProben()
                for b in teil.aufteilung.bereiche {
                    // Neues Bild = Bild nach dem Neustart (jünger als der Neustart).
                    guard let bild = p[b.nummer]?.bildAlter, bild < seitNeustart else { fehlend.append(b.nummer); continue }
                }
            }
            if fehlend.isEmpty {
                return protokoll(l, "Nachlauf fertig — alle \(alle) Bereiche mit neuem Bild nach \(Self.sekunden(beginn))"
                                 + " seit entsperrt/wach (Neustart \(String(format: "%.2f s", neustartDauer)))")
            }
            if jetzt - warteBeginn >= 3 {
                return protokoll(l, "Nachlauf fertig — ohne neues Bild nach 3 s: Bereich "
                                 + fehlend.map(String.init).joined(separator: ", ") + " — " + probenText(l))
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
            guard nachlaufGilt(l, runde) else { return }
        }
    }

    /// Start abgebrochen (Prüfung fehlgeschlagen): Hinweis ist der Grund selbst, nicht „Teilung beendet: …“.
    private func abbruch(_ l: Sitzungslauf, _ text: String) {
        endeAnstossen(l, .fehler(text), hinweis: text)
    }

    /// Wirkt aus jedem Zustand, nur einmal je Sitzung, blockiert nicht (der Abbau läuft als Task mit Fristen).
    private func endeAnstossen(_ l: Sitzungslauf, _ grund: Endgrund, hinweis eigener: String?) {
        guard lauf === l, !l.endeBegonnen else { return }
        if l.automatisch, !l.behalten, !l.vomNutzer, mehrDa(l, Self.messeMonitore().map(\.uuid)) {
            l.riegelAbbruch = true
            protokoll(l, "Ein weiterer Monitor der gemerkten Gruppe ist da — die größere Teilung folgt")
        }
        // B8: „Wache darf“ aus als erste Handlung NACH den Prüfungen (für ein schon endendes oder altes Lauf-Objekt ist der
        // Schalter ohnehin aus), Park-Wächter anhalten. B1: unmittelbar danach ruht das Buch (nur, wenn es nicht schon ruht —
        // endet ein Wiederaufbau vor dem Ende von B3, gilt das erste T weiter).
        l.wachschalter.setze(false)
        l.parkwache?.stoppe()
        if let b = buch, b.ruhen(ab: ProcessInfo.processInfo.systemUptime) {
            let e = b.gueltige()
            let juenger = e.filter(\.juenger).count
            protokoll(l, "Fensterbuch: ruht — \(e.count) Fenster (Wert von ≥ 2 s vor dem Ende: \(e.count - juenger), jünger: \(juenger))")
        }
        l.endeBegonnen = true
        vorhaengeWeg(l, "Ende")                  // die des Starts; das Beenden hat eigene (`abbauen`)
        // „Zurück“ und die von Hand gestartete, abgelaufene Rückfrage: Es war nur ein Versuch, die Fenster gehören an ihren Startplatz.
        l.fensterregel = l.behalten || l.automatisch ? FensterBeimEnde.aktuell : .start
        // Ein Start von Hand kam nicht bis „behalten“: Der nächste mit dieser Aufteilung fragt wieder.
        if !l.automatisch, !l.behalten, let k = l.kennung { gedaechtnis?.vergissBestaetigt(k) }
        l.nachlaufRunde += 1                     // Sperre: ein laufender Nachlauf gilt nicht mehr
        l.lagefrage?.cancel(); l.lagefrage = nil
        if let u = l.umstellung, u.art != .leihen { u.frist?.cancel() }   // beim Leihen gilt sie weiter: Das Kennwortfeld geht vor
        if grund == .ruhezustandOderSperre, !l.riegelAbbruch { protokoll(l, "Sperre gemeldet") }
        protokoll(l, "Ende — \(T.endgrundProtokoll(grund)) (Zustand \(zustand))")
        l.zaehler?.cancel(); l.zaehler = nil
        l.zeitlimit?.cancel(); l.zeitlimit = nil
        l.startfrist?.cancel(); l.startfrist = nil
        l.schritt = .bereicheSchliessen          // Plan „Hinweisfenster“ H2 — vor der ersten Meldung von `.endet`
        if fertigMarke != nil { fertigMarke = nil }   // F: ein neuer Vorgang ersetzt das Grün sofort
        zustand = .endet                         // schließt die Rückfrage
        l.bereitWarten.erfuellen(false)          // ein wartender Start läuft weiter und sieht: gilt nicht mehr
        Task { await self.abbauen(l, grund, eigener) }
    }

    private func abbauen(_ l: Sitzungslauf, _ grund: Endgrund, _ eigener: String?) async {
        let endeBeginn = ProcessInfo.processInfo.systemUptime
        // 1. Fenster aus den Bereichen auf ihren Monitor. Alles Weitere erst danach festlegen: Inzwischen kann gesperrt worden sein.
        await ordnenVorDemEnde(l, grund)

        let sperre = grund == .ruhezustandOderSperre || l.gesperrt   // unter der Sperre zählt bei jedem Grund zuerst das Kennwortfeld
        let halterLief = l.halter != nil         // vor dem Abbau merken (für die Bildprüfung „danach“)
        // Die Hauptrolle liegt auf einem Bereich — laut Plan oder in Wirklichkeit (erst gesperrt, dann zugeklappt), auch auf einem weichenden.
        let halterZuerst = sperre && (l.teile.contains { $0.aufteilung.hauptBereich != nil }
                                      || l.bereitIDs?.values.contains(CGMainDisplayID()) == true
                                      || l.lagewissen?.weichende.contains(CGMainDisplayID()) == true)
        if l.gesperrt { l.endeDarf.setze(false) }   // unter der Sperre stellt niemand Fenster

        // EIN Abbau für jeden Grund (plaene/ohne-warnseite.md A): Nach „bereit“ — oder wenn der Halter sein Ende selbst gemeldet
        // hat — räumt der Halter auf; die App schließt nur die Eingabe und wartet. SIGTERM zuerst gibt es nur VOR „bereit“, weil
        // der Halter beim Anlegen nicht liest.
        let raeumtSelbst = l.halter?.lebt == true && (l.bereitIDs != nil || l.halterEndetSelbst)
        let nurFreigeben = sperre || l.standbild   // einmal festgelegt: ohne Umstellung, alle zugleich
        protokoll(l, raeumtSelbst ? "Abbau: Eingabe zu, Halter räumt auf" + (nurFreigeben ? " (nur freigeben)" : "")
                                  : "Abbau: Halter-Ende per SIGTERM (vor „bereit“ oder Halter schon weg)")
        func eingabeZu() {
            guard raeumtSelbst, let h = l.halter else { return }
            if nurFreigeben { h.sende(.nurFreigeben(heim: !l.standbild)) }   // Befehl und EOF unmittelbar nacheinander
            h.abraeumenAnfordern()
        }

        // Feinschliff T3: Nach fremder Bildschirm-Änderung steht das Bild der Ausgabe versetzt (Hauptbildschirm gewechselt) —
        // alle Ausgaben sofort schließen. Schritt 2 bleibt als Netz (`schliesse()` mehrfach aufrufbar), die Zeile „geschlossen“
        // erscheint je Ausgabe nur einmal.
        var schonZu = Set<ObjectIdentifier>()
        if grund == .bildschirmGeaendert, !halterZuerst {
            for teil in l.teile {
                guard let ausgabe = teil.ausgabe else { continue }
                ausgabe.schliesse()
                schonZu.insert(ObjectIdentifier(ausgabe))
                protokoll(l, "Ausgabe auf Monitor \(teil.aufteilung.monitor.id) geschlossen (sofort, Bildschirme geändert)")
            }
        }

        // Sperre, und die Hauptrolle liegt auf einem Bereich: zuerst die Eingabe schließen — das Kennwortfeld gehört auf einen
        // echten Bildschirm.
        if halterZuerst {
            if raeumtSelbst { eingabeZu() } else { l.halter?.endeAnfordern() }
            protokoll(l, "Sperre mit geteiltem Hauptbildschirm: Halter-Ende vor Ausgabe und Abgriff " + (raeumtSelbst ? "(Eingabe zu)" : "(SIGTERM)"))
        }

        // 2. Ausgaben einfrieren (das letzte Bild steht, bis der Monitor zurück ist) oder zu, Zeiger frei (die Regeln des Zaunes
        //    gelten nur für die Lage der Teilung), Aufnahmen gemeinsam anhalten (≤ 1 s; das Ergebnis protokolliert der Abgriff
        //    selbst), Selbstwächter aus. Systemereignisse und Notaus laufen bis nach dem Ordnen weiter: Nur Sperre, Ruhezustand,
        //    Benutzerwechsel und Notaus schalten `endeDarf` aus.
        //    Teil B (Bauregel Schutz): ALLE eingetragenen Ausgaben einfrieren (nur mit Bild) oder schließen — auch nach
        //    einem Abbruch mitten im Aufbau (Notaus) steht so kein schwarzes Fenster.
        let einfrieren = raeumtSelbst && !nurFreigeben && !l.halterEndetSelbst && l.endeDarf.darf
            && grund != .notaus && grund != .bildschirmGeaendert
        for teil in l.teile {
            guard let ausgabe = teil.ausgabe else { continue }
            let monitor = teil.aufteilung.monitor.id
            if einfrieren, let fenster = ausgabe.friere() {
                protokoll(l, "Ausgabe auf Monitor \(monitor) eingefroren")
                let vorhang = Vorhang(monitorID: monitor, fenster: fenster, danach: { [self, l] in
                    ausgabe.schliesse()
                    protokoll(l, "Ausgabe auf Monitor \(monitor) geschlossen")
                })
                vorhang.oeffneWennZurueck()
                l.vorhaenge[monitor] = vorhang
                continue
            }
            ausgabe.schliesse()
            if !schonZu.contains(ObjectIdentifier(ausgabe)) {   // Feinschliff T3: schon geschlossen
                protokoll(l, "Ausgabe auf Monitor \(monitor) geschlossen")
            }
        }
        l.selbstwaechter.stoppe()                // der Puls läuft, bis die Eingabe zugeht: Sonst hielte der Halter das Warten hier für einen Hänger
        if let zf = l.zeigerfang { await Task.detached { zf.stoppe() }.value }
        let vollbilder = await vollbilderInBereichen(l, grund)   // erst hier: Der Zeiger ist schon frei, die Bereiche leben noch
        if raeumtSelbst {
            let abgriffe = l.teile.map(\.abgriff)
            await withTaskGroup(of: Void.self) { gruppe in
                for abgriff in abgriffe {
                    gruppe.addTask { _ = await abgriff.stoppeUndWarte(hoechstens: Frist.anhalten) }
                }
            }
        } else {
            for teil in l.teile { teil.abgriff.stoppe() }
        }

        // 3. Halter räumt auf (`abbauWartenApp`); lebt er danach noch, SIGTERM, ≤ 3 s, dann SIGKILL.
        if let h = l.halter {
            if raeumtSelbst {
                if !halterZuerst { eingabeZu() }
                let frist = Startfristen.abbauWartenApp(bereiche: l.bereichszahl)
                if await h.warteAufEnde(hoechstens: frist) {
                    protokoll(l, "Halter nach Eingabe-Schließen beendet (\(Self.sekunden(endeBeginn))) — Ergebnis: Zeilen „dienst: abräumen …“")
                } else {
                    protokoll(l, "Halter nach \(Int(frist)) s noch da — Rückfall: SIGTERM")
                    h.endeAnfordern()
                    await h.warteAufEnde()
                }
            } else {
                h.endeAnfordern()
                await h.warteAufEnde()
            }
            protokoll(l, "Halter beendet (\(Self.sekunden(endeBeginn)))")
            for v in l.vorhaenge.values { v.oeffne(wenn: { true }) }   // Netz: Monitor kehrte nicht erkennbar zurück
        }

        // 5. Ausgangslage prüfen (nur wenn ein Halter lief — sonst wurde nichts umgestellt). Fehlt ein Bildschirm oder kam einer
        //    dazu, gibt es kein „wie vorher“: Dann genügt eine ruhige Lage aus echten Bildschirmen.
        l.schritt = .macOrdnet                   // Plan „Hinweisfenster“ H2
        aenderung?()
        var abweichend: [String] = []
        var ausgangslageErreicht = false         // Fensterbuch B4: nur nach dieser Zeile (nicht `abweichend.isEmpty`)
        if l.halter != nil, !l.vorher.isEmpty {
            var erwartet: [CGDirectDisplayID: CGRect] = [:]
            for m in l.vorher { erwartet[m.id] = m.rahmen }
            let alleIDs = Set(erwartet.keys)
            let hauptID = l.vorher.first(where: \.istHaupt)?.id ?? CGMainDisplayID()
            let frist = Startfristen.ausgangslage(bereiche: l.bereichszahl)
            let echte = Self.echteAktive()
            if !echte.isEmpty, echte != alleIDs {
                if await Self.warteAufRuhe(hoechstens: frist) {
                    protokoll(l, "Ausgangslage erreicht mit anderen Bildschirmen \(echte.sorted()) statt \(alleIDs.sorted())"
                              + " (\(Self.sekunden(endeBeginn)) nach Ende-Beginn)")
                    ausgangslageErreicht = true
                } else if !Self.keinBildschirmAktiv() {
                    protokoll(l, "Ausgangslage NICHT ruhig nach \(Int(frist)) s, Bildschirme \(Self.echteAktive().sorted())")
                }
            } else {
                abweichend = await Task.detached {
                    Anordnung.warteBisGleich(erwartet: erwartet, pixel: [:], alleIDs: alleIDs, hauptID: hauptID, hoechstens: frist)
                }.value
                if abweichend.isEmpty {
                    protokoll(l, "Ausgangslage erreicht (\(Self.sekunden(endeBeginn)) nach Ende-Beginn)")
                    ausgangslageErreicht = true
                    // Nur beim endgültigen Ende; folgt ein Aufbau, wird gleich wieder umgestellt. War kurz ein gedachter Bildschirm da,
                    // gilt die Lage danach.
                    if grund != .notaus, grund != .ruhezustandOderSperre, !rueckkehrFolgt(l, grund),
                       let danach = await unterlageNeuBauen(l, lage: erwartet, haupt: hauptID), !danach.isEmpty {
                        protokoll(l, "Ausgangslage danach NICHT erreicht: " + danach.joined(separator: "; "))
                        ausgangslageErreicht = false
                        if Self.echteAktive() == alleIDs { abweichend = danach }   // sonst Deckel zu oder Kabel ab: kein „wie vorher“, kein Warnhinweis
                    }
                } else if Self.keinBildschirmAktiv() {
                    // Deckel zu oder Ruhezustand: Ohne aktiven Bildschirm gibt es nichts zu vergleichen — kein Warnhinweis.
                    // Gemessen 07.12.2026 (Trockenlauf B, Lauf 3): Die Prüfung lief bei geschlossenem Deckel und meldete
                    // fälschlich eine Abweichung; nach dem Aufklappen war die Anordnung wie vorher.
                    protokoll(l, "Ausgangslage nicht prüfbar — kein Bildschirm aktiv (Deckel zu?): " + abweichend.joined(separator: "; "))
                    abweichend = []
                } else {
                    protokoll(l, "Ausgangslage NICHT erreicht: " + abweichend.joined(separator: "; "))
                }
            }
        }

        let vollbildHinweis = ausgangslageErreicht ? await vollbildNachEnde(vollbilder) : nil

        // 5b. Fensterbuch B4: Ordnen beim endgültigen Ende — nach Schritt 5, vor Schritt 6 (verzögert keinen Bildschirm).
        let b4Lief = await ordnenBeimEnde(l, grund, ausgangslageErreicht: ausgangslageErreicht)
        l.systemereignisse?.stoppe()
        l.notaus.aus()

        // 6. Fertig
        // Speicherplatz-Wechsel (Teil S): der neue Platz startet erst nach dem Ende — nicht, wenn das Ende auffällig war
        // (Ausgangslage abweichend, Standbild) oder die App endet; mit Halter erst nach der Bildprüfung „danach“.
        // Z4c: VOR `lauf = nil` entscheiden — sonst zeigte das Wartefenster bei einem verworfenen Platz kurz „aufgebaut“.
        var platzWeiter = false                  // der Platz bleibt in `platzNachEnde` bis zum Start; „Teilung beenden“ leert es
        if let p = platzNachEnde, p.nummer == l.nummer {
            if appEndeWartet {
                platzNachEnde = nil
                protokoll(l, "Speicherplatz \(p.index + 1): nicht gestartet — die App endet")
            } else if l.standbild || !abweichend.isEmpty {
                platzNachEnde = nil
                protokoll(l, "Speicherplatz \(p.index + 1): nicht gestartet — das Ende war auffällig (Standbild oder Ausgangslage)")
            } else {
                platzWeiter = true
            }
        }
        if let a = l.aktivitaet { ProcessInfo.processInfo.endActivity(a) }
        l.aktivitaet = nil
        // Feinschliff T2: Marke VOR `lauf = nil` — die erste Meldung danach (`hinweis = text`) zeigt schon „werden aufgebaut“
        // statt das Hinweisfenster zu schließen (kein Zu-und-wieder-Auf zwischen „abgebaut“ und „aufgebaut“).
        aufbauHinweisNachEnde = !appEndeWartet && rueckkehrFolgt(l, grund)
        if aufbauHinweisNachEnde { protokoll(l, "Aufbau-Hinweis nach dem Ende: an (Rückkehr folgt)") }
        // Plan „Hinweisfenster“ F (b): „Teilung beenden“ nach „behalten“ fertig — ohne Rückkehr, ohne folgenden Speicherplatz,
        // ohne App-Ende (`appEndeWartet` hier, vor dem Zurücksetzen unten), ohne Fehlertext (dieselben Teile wie `text` unten).
        // VOR `lauf = nil`: die erste Meldung danach zeigt schon „fertig“ statt das Fenster zu schließen.
        // Mit Grün steht der Satz zu den Vollbild-Fenstern dort, sonst unten im Text (öffnet das Fenster der App).
        let gruen = grund == .nutzer && l.behalten && !rueckkehrFolgt(l, grund) && !platzWeiter && !appEndeWartet && eigener == nil
            && abweichend.isEmpty && ausgangslageErreicht && !l.standbild
        if gruen { fertigSetzen(l, zusatz: vollbildHinweis) }
        vorhaengeWeg(l, "Ende fertig")
        lauf = nil
        monitore = Self.messeMonitore()
        // Fenster nur bei Fehlern: gewollte oder selbst erlebte Enden setzen keinen Text (plaene/feinschliff-und-dreier.md (1)).
        let still: [Endgrund] = [.nutzer, .notaus, .nichtBestaetigt, .zeitlimit, .ruhezustandOderSperre]
        var text = eigener ?? (still.contains(grund) ? nil : T.teilungBeendet(T.endgrund(grund)))
        // Ohne Rückfrage kam das Bild nicht rechtzeitig: Sonst verschwände die Teilung ohne ein Wort.
        if grund == .nichtBestaetigt, l.ohneRueckfrage, !l.automatisch, text == nil { text = T.bilduebertragungGescheitert }
        // Kommt die Teilung von selbst wieder (auch erst mit dem Anstecken), gibt es nichts zu melden: Jeder Text öffnet das Fenster der App.
        // Kam im Start ein weiterer Monitor dazu, gilt das bei jedem Grund: Je nach Schritt meldet ihn zuerst der Halter als Fehler.
        if grund == .bildschirmGeaendert || (l.riegelAbbruch && mehrDa(l, monitore.map(\.uuid))), rueckkehrFolgt(l, grund) { text = nil }
        if !abweichend.isEmpty { text = [text, T.ausgangslageWeichtAb].compactMap { $0 }.joined(separator: " ") }
        if l.standbild { text = [text, T.standbild].compactMap { $0 }.joined(separator: " ") }
        if let vollbildHinweis, !platzWeiter, !gruen { text = [text, vollbildHinweis].compactMap { $0 }.joined(separator: " ") }
        hinweis = text
        zustand = .aus
        gedaechtnis?.laeuft = false
        protokoll(l, "aus (Sitzung dauerte \(Self.sekunden(l.beginn)))")
        endeEinordnen(l, grund)
        // Fensterbuch B1: ohne fällige Rückkehr (und ohne B4) endet das Buch hier — die Fenster bleiben, wo macOS sie hinlegt.
        if !b4Lief, gedaechtnis?.rueckkehrFaellig != true { buchVerwerfen("Ende ohne fällige Rückkehr", l) }
        // Feinschliff T2: Netz — wurde der Merker doch nicht gesetzt, gäbe es keinen Takt, der die Marke beendet.
        if gedaechtnis?.rueckkehrFaellig != true { aufbauHinweisBeenden("Rückkehr nicht fällig") }
        if appEndeWartet {
            appEndeWartet = false
            NSApp.reply(toApplicationShouldTerminate: true)
        } else if halterLief {
            // Bildprüfung „danach“ (Ergebnis erst nach ein paar Sekunden): bei EINGEFROREN Signalton und — falls seither
            // keine neue Teilung begann — den Standbild-Text an den bestehenden Hinweis ANHÄNGEN.
            let nr = l.nummer
            befundDanachAussteht = true
            Bildpruefung.starte { [weak self] zeile, befund in
                guard let self else { return }
                self.befundDanachAussteht = false
                Protokoll.schreibe("Sitzung \(nr): BILD (danach): \(zeile)")
                defer { self.platzNachEndeStarten(nummer: nr, befund: befund) }
                guard befund == .eingefroren else { return }
                NSSound.beep()
                if self.lauf == nil, self.naechsteNummer == nr, self.hinweis?.contains(T.standbild) != true {
                    self.hinweis = [self.hinweis, T.standbild].compactMap { $0 }.joined(separator: " ")
                }
                if let g = self.gedaechtnis {        // Standbild gewinnt immer: „Rückkehr fällig“ → pausiert
                    Protokoll.schreibe("Sitzung \(nr): Gedächtnis: BILD (danach) EINGEFROREN — Automatik pausiert")
                    self.pausieren(g, mitHinweis: self.lauf == nil)
                }
            }
            if platzWeiter { Protokoll.schreibe("Sitzung \(nr): Speicherplatz wartet auf die Bildprüfung „danach“") }
        } else if platzWeiter {
            platzNachEndeStarten(nummer: l.nummer, befund: nil)
        }
    }

    // MARK: - Speicherplätze (Teil S)

    /// Die echten Monitore der Lage von vor der Teilung — gedachte Bildschirme (eigene Herstellerkennung) zählen nie.
    private var echteMonitore: [Monitor] {
        lageVorDerTeilung.filter { CGDisplayVendorNumber($0.id) != Kennung.hersteller }
    }

    private var monitorset: Monitorset { Monitorset(monitore: echteMonitore) }

    var plaetze: [Platz?] { speicherplaetze.plaetze(fuer: monitorset) }

    /// Speichert die aktuelle Wahl; während einer laufenden, bestätigten Teilung Form und Stufe ALLER Monitore des Laufs (die
    /// übrigen Monitore ungeteilt, ihre Stufen wie gewählt).
    func speichere(platz index: Int) {
        let monitore = echteMonitore
        var f = formen, st = stufen
        if let l = lauf, l.behalten, zustand == .laeuft {
            f = [:]                                  // Teil B: alle Monitore des Laufs geteilt, die übrigen ungeteilt
            for w in l.wahl {
                f[w.uuid] = w.form
                st[w.uuid] = w.stufe
            }
        }
        let p = Speicherplaetze.platz(monitore: monitore, formen: f, stufen: st, zeit: Date())
        speicherplaetze.speichere(p, an: index, fuer: Monitorset(monitore: monitore))
        Protokoll.schreibe("Speicherplatz \(index + 1) gespeichert: " + Self.platzText(p))
        aenderung?()
    }

    /// Der Platz des aktuellen Sets, dessen geteilte Monitore (Form und Stufe) genau der laufenden, bestätigten Teilung gleichen
    /// (sonst nil).
    var laufenderPlatz: Int? {
        guard let l = lauf, l.behalten, zustand == .laeuft else { return nil }
        return TeilerKit.laufenderPlatz(plaetze, wahl: l.wahl)
    }

    func loesche(platz index: Int) {
        speicherplaetze.loesche(an: index, fuer: monitorset)
        Protokoll.schreibe("Speicherplatz \(index + 1) gelöscht")
        aenderung?()
    }

    /// Erst prüfen (gegen die Lage von vor der Teilung) — passt er nicht, bleibt alles, wie es ist, und der Grund steht im
    /// Hinweis. Dann die Wahl übernehmen, eine laufende Teilung beenden und nach ihrem Ende frisch prüfen und teilen — die
    /// Rückfrage „Behalten?“ wie bei jedem Start von Hand nur, wenn diese Aufteilung noch nicht bestätigt ist.
    func starte(platz index: Int) {
        let liste = plaetze
        guard liste.indices.contains(index), let p = liste[index] else { return }
        if index == laufenderPlatz {
            Protokoll.schreibe("Speicherplatz \(index + 1) läuft schon — nichts geändert")
            return
        }
        if let fehler = platzFehler(p) {
            Protokoll.schreibe("Speicherplatz \(index + 1) passt nicht: \(fehler) — nichts geändert")
            hinweis = Self.text(fehler)
            return
        }
        Protokoll.schreibe("Speicherplatz \(index + 1) gewählt: " + Self.platzText(p))
        uebernimm(p)
        if let l = lauf {
            platzNachEnde = (nummer: l.nummer, index: index, platz: p)
            if !l.endeBegonnen {
                nutzerBeendet(l, wie: "Speicherplatz \(index + 1)")
                endeAnstossen(l, .nutzer, hinweis: nil)
            }
        } else if let warten = platzNachEnde {
            // Die vorige Teilung ist aus, ihre Bildprüfung „danach“ läuft noch: der neue Platz tritt an die Stelle des wartenden.
            platzNachEnde = (nummer: warten.nummer, index: index, platz: p)
        } else {
            platzStarten(p, index: index)
        }
    }

    /// Der Platz wird zur aktuellen Wahl: Formen ganz ersetzt (alle geteilten Monitore des Platzes), Stufen der Set-Monitore ersetzt.
    private func uebernimm(_ p: Platz) {
        var f: [String: Teilform] = [:]
        var st = stufen
        for e in p.monitore {
            if let form = e.form { f[e.uuid] = form }
            st[e.uuid] = e.stufe
        }
        formen = f
        stufen = st
        // Das Fenster zeigt danach den geteilten Monitor des Platzes (ein Platz ganz ohne Form lässt die Auswahl).
        if let geteilt = p.monitore.first(where: { $0.form != nil }) { gewaehlteUUID = geteilt.uuid }
    }

    /// Teil B: EINE Gesamtprüfung aller geteilten Monitore des Platzes auf der Lage von vor der Teilung — `starte(platz:)`
    /// ruft sie vor `uebernimm` und vor dem Abbau der laufenden Teilung.
    private func platzFehler(_ p: Platz) -> Platzfehler? {
        let lage = lageVorDerTeilung
        return pruefePlatz(p, monitore: lage) { [self] wahl in gesamtFehler(wahl, monitore: lage) }
    }

    /// Ohne laufende Teilung: frisch prüfen, dann teilen (Start von Hand: Rückfrage nur beim ersten Mal).
    private func platzStarten(_ p: Platz, index: Int) {
        guard zustand == .aus, lauf == nil else { return }
        monitore = Self.messeMonitore()
        guard p.monitorset == monitorset else {
            Protokoll.schreibe("Speicherplatz \(index + 1): nicht gestartet — angeschlossen sind andere Monitore als beim "
                               + "Speichern (\(monitorset.schluessel) statt \(p.monitorset.schluessel))")
            hinweis = T.platzAnderesMonitorset
            aenderung?()
            return
        }
        if let fehler = platzFehler(p) {
            Protokoll.schreibe("Speicherplatz \(index + 1): nach dem Ende nicht mehr möglich (\(fehler)) — nicht gestartet")
            hinweis = Self.text(fehler)
            aenderung?()
            return
        }
        uebernimm(p)                             // gestartet wird der geprüfte Platz, nicht eine inzwischen geänderte Wahl
        teilen()
    }

    /// Nach dem Ende der alten Teilung (und ggf. der Bildprüfung „danach“): den gemerkten Platz starten — nicht nach
    /// EINGEFROREN, nicht unter Sperre oder bei schlafendem Hauptbildschirm, nicht wenn inzwischen etwas anderes lief.
    private func platzNachEndeStarten(nummer: Int, befund: Bildbefund?) {
        guard let p = platzNachEnde, p.nummer == nummer else { return }
        platzNachEnde = nil
        hinweisPlatzWartetWeg()
        guard lauf == nil, zustand == .aus, naechsteNummer == nummer else {
            return Protokoll.schreibe("Speicherplatz \(p.index + 1): nicht gestartet — inzwischen begann eine andere Teilung")
        }
        if befund == .eingefroren {
            return Protokoll.schreibe("Speicherplatz \(p.index + 1): nicht gestartet — BILD (danach) EINGEFROREN")
        }
        if let w = wiederherstellung {
            let frisch = w.sitzungJetztFrei()
            guard frisch.frei else {
                Protokoll.schreibe("Speicherplatz \(p.index + 1): nicht gestartet — gesperrt oder Bildschirm schläft (\(frisch.zeile))")
                hinweis = T.platzNichtGestartet
                return
            }
        }
        platzStarten(p.platz, index: p.index)
    }

    /// Ein Wunsch-Platz verfällt, wenn der Nutzer selbst beendet (Menü, Notaus, App beenden).
    private func platzVerwerfen(_ wie: String) {
        guard let p = platzNachEnde else { return }
        platzNachEnde = nil
        hinweisPlatzWartetWeg()
        Protokoll.schreibe("Speicherplatz \(p.index + 1): verworfen (\(wie))")
    }

    /// „Der gewählte Speicherplatz startet gleich“ (aus `teilen()`) gilt nicht mehr, sobald der Platz startet oder verfällt.
    private func hinweisPlatzWartetWeg() {
        guard let h = hinweis, h.contains(T.platzStartetGleich) else { return }
        let rest = h.replacingOccurrences(of: T.platzStartetGleich, with: "").trimmingCharacters(in: .whitespaces)
        hinweis = rest.isEmpty ? nil : rest
    }

    private static func text(_ f: Platzfehler) -> String {
        switch f {
        case .ungueltigeForm: T.platzUngueltig
        case .monitorFehlt: T.platzMonitorFehlt
        case .mehrereGeteilt: T.nurEinMonitorGeteilt
        case .zuVieleBereiche: T.zuVieleBereiche
        case .aufteilung(let a): T.aufteilungsfehler(a)
        }
    }

    private static func platzText(_ p: Platz) -> String {
        p.monitore.map { "\($0.uuid) " + ($0.form.map { "\($0.beschreibung)" } ?? "ungeteilt") + " Stufe \($0.stufe.rawValue)" }
            .joined(separator: ", ")
    }

    // MARK: - Gedächtnis (Teil C)

    /// C1, beim App-Start: stand noch „Teilung läuft“ im Gedächtnis (Absturz, hartes Ende), wird pausiert; sonst kommt
    /// die gemerkte Teilung wieder, sobald der Riegel es erlaubt.
    private func gedaechtnisBeimStart(_ g: Gedaechtnis) {
        let liste = g.eintraege.sorted { $0.key < $1.key }
            .map { eintrag in
                let t = eintrag.value
                let was = t.teilung.map { String($0.rawValue) } ?? "Form " + t.form.kurz
                return "\(eintrag.key) \(was)/\(t.stufe.rawValue)\(t.aktiv ? " aktiv" : "")"
            }
        Protokoll.schreibe("Gedächtnis beim Start: " + (liste.isEmpty ? "leer" : liste.joined(separator: ", "))
                           + " · laeuft=\(g.laeuft) pausiert=\(g.pausiert)")
        if g.laeuft {
            g.laeuft = false
            Protokoll.schreibe("Gedächtnis: beim Start war noch eine Teilung als laufend vermerkt — Automatik pausiert")
            pausieren(g)
        } else if g.pausiert {
            rueckkehrSetzen(false)
            if g.gibtAktiven { hinweisAnhaengen(T.nichtWiederhergestellt) }
        } else if g.gibtAktiven {
            rueckkehrSetzen(true)
        } else {
            rueckkehrSetzen(false)
        }
    }

    /// Handlung des Nutzers während einer Teilung (auch während `.endet`): die Gruppen der Monitore dieses Laufs sofort löschen.
    private func nutzerBeendet(_ l: Sitzungslauf, wie: String) {
        l.vomNutzer = true
        guard let g = gedaechtnis else { return }
        let weg = g.loescheGruppen(von: l.wahl.map(\.uuid))
        protokoll(l, "Gedächtnis: \(wie) — gelöscht: " + (weg.isEmpty ? "nichts (kein aktiver Eintrag)" : weg.joined(separator: ", ")))
    }

    /// Ohne Teilung, „Rückkehr fällig“: die fällige Gruppe (die die Wiederherstellung wählen würde) und den Merker
    /// löschen. Andere gemerkte Gruppen bleiben.
    private func faelligeLoeschen(_ g: Gedaechtnis, wie: String) {
        let online = Self.messeMonitore().map(\.uuid)
        let weg = g.loescheFaelligeGruppe(unter: online)
        if !weg.isEmpty { Protokoll.schreibe("Gedächtnis: \(wie) — fällige Teilung gelöscht: " + weg.joined(separator: ", ")) }
        rueckkehrSetzen(false)
    }

    /// Merker „Rückkehr fällig“ setzen/leeren; die Wiederherstellung fragt nur, solange er gesetzt ist.
    /// Feinschliff T2 (c): Leeren außerhalb eines Starts beendet auch die Marke „Aufbau-Hinweis“ (danach käme kein Takt
    /// mehr) — vor der Meldung, damit sie den Hinweis schon schließt. Im Start (`imStart`) endet sie erst mit `.startet`.
    private func rueckkehrSetzen(_ wert: Bool, imStart: Bool = false) {
        guard let g = gedaechtnis else { return }
        let vorher = g.rueckkehrFaellig
        g.rueckkehrFaellig = wert
        if wert != vorher { Protokoll.schreibe("Gedächtnis: Rückkehr fällig = \(wert ? "ja" : "nein")") }
        let markeWeg = !wert && !imStart && aufbauHinweisAus("Rückkehr fällig = nein")
        // Fensterbuch B1: außerhalb eines Starts (Aufgeben, Pausieren, „Teilung beenden“ im Wartezustand) — und nur ohne
        // laufende Teilung (deren Buch lebt weiter; z. B. Pausieren aus einer späten Bildprüfung „danach“).
        if !wert, !imStart, lauf == nil { buchVerwerfen("Rückkehr fällig = nein") }
        wiederherstellung?.anstossen()
        if wert != vorher || markeWeg { aenderung?() }
    }

    /// Feinschliff T2 (b): vom Riegel-Takt, wenn kein Befund „danach“ mehr aussteht und das Urteil nicht „versuchen“ ist.
    /// Meldet nur bei Änderung.
    func aufbauHinweisBeenden(_ wie: String) {
        if aufbauHinweisAus(wie) { aenderung?() }
    }

    /// Marke „Aufbau-Hinweis“ löschen (ohne Meldung); true, wenn sie gesetzt war.
    private func aufbauHinweisAus(_ wie: String) -> Bool {
        guard aufbauHinweisNachEnde else { return false }
        aufbauHinweisNachEnde = false
        Protokoll.schreibe("Aufbau-Hinweis nach dem Ende: aus (\(wie))")
        return true
    }

    /// Feinschliff T2: Wird `endeEinordnen` den Merker „Rückkehr fällig“ setzen? Dieselbe reine Regel, vorab gerechnet —
    /// die Marke muss vor der ersten Oberflächen-Meldung bei „aus“ feststehen. („löschen“ und „Rückkehr fällig“ kommen in
    /// `Endeinordnung` nie zusammen vor, das Löschen ändert `gibtAktiven` hier also nicht.)
    private func rueckkehrFolgt(_ l: Sitzungslauf, _ grund: Endgrund) -> Bool {
        guard let g = gedaechtnis, g.gibtAktiven, !g.pausiert else { return false }
        if l.riegelAbbruch, !l.vomNutzer, !l.standbild { return true }
        let e = einordnung(l, grund, g)
        return e.rueckkehrFaellig && !e.pausieren
    }

    /// Von der gemerkten Gruppe sind mehr Monitore da, als dieser Lauf teilt.
    private func mehrDa(_ l: Sitzungslauf, _ uuids: [String]) -> Bool { gedaechtnis?.mehrDa(als: l.wahl, unter: uuids) ?? false }

    private func einordnung(_ l: Sitzungslauf, _ grund: Endgrund, _ g: Gedaechtnis) -> Endeinordnung {
        Endeinordnung.einordnen(grund: grund, vonHand: l.vomNutzer, automatisch: l.automatisch, behalten: l.behalten,
                                standbild: l.standbild, vorigeOhneBehalten: g.vorigeAutomatischOhneBehalten)
    }

    /// Automatik anhalten: `pausiert = ja`, Eintrag bleibt, Merker leer, Hinweis (nur wenn es etwas wiederherzustellen gab). Jede
    /// Aufteilung fragt danach wieder einmal: Sonst höbe „Behalten“ einer anderen die Pause auf, und die gestörte startete ohne Frage.
    private func pausieren(_ g: Gedaechtnis, mitHinweis: Bool = true) {
        g.pausiert = true
        g.vergissAlleBestaetigten()
        rueckkehrSetzen(false)
        if mitHinweis, g.gibtAktiven { hinweisAnhaengen(T.nichtWiederhergestellt) }
        aenderung?()                             // „Teilung beenden“ hängt an `pausiert` (pausiertMitGemerkter)
    }

    private func hinweisAnhaengen(_ text: String) {
        if hinweis?.contains(text) == true { return }
        hinweis = [hinweis, text].compactMap { $0 }.joined(separator: " ")
    }

    /// Ein Ende einordnen (nach dem Abbau, `zustand == .aus`): Regel `Endeinordnung.einordnen` in TeilerKit.
    private func endeEinordnen(_ l: Sitzungslauf, _ grund: Endgrund) {
        guard let g = gedaechtnis else { return }
        if l.riegelAbbruch, !l.vomNutzer, !l.standbild {
            protokoll(l, "Gedächtnis: Abbruch vor dem Halter-Start (Riegel oder Frage von macOS) oder ein weiterer Monitor der Gruppe kam dazu"
                      + " — kein Fehlschlag, Rückkehr bleibt fällig")
            if g.gibtAktiven, !g.pausiert { rueckkehrSetzen(true) }
            return
        }
        let e = einordnung(l, grund, g)
        g.vorigeAutomatischOhneBehalten = e.vorigeOhneBehalten
        protokoll(l, "Gedächtnis: Ende eingeordnet — vonHand=\(l.vomNutzer) automatisch=\(l.automatisch)"
                  + " behalten=\(l.behalten) standbild=\(l.standbild) → "
                  + (e.pausieren ? "pausieren" : e.loeschen ? "löschen" : e.rueckkehrFaellig ? "Rückkehr fällig" : "nichts")
                  + " (vorige automatische ohne Behalten: \(e.vorigeOhneBehalten))")
        if e.loeschen, !l.vomNutzer {
            let weg = g.loescheGruppen(von: l.wahl.map(\.uuid))
            if !weg.isEmpty { protokoll(l, "Gedächtnis: gelöscht: " + weg.joined(separator: ", ")) }
        }
        if e.pausieren {
            pausieren(g, mitHinweis: !l.vomNutzer)
        } else if e.rueckkehrFaellig, g.gibtAktiven, !g.pausiert {
            rueckkehrSetzen(true)
        }
    }

    // MARK: Für die Wiederherstellung (Wiederherstellung.swift)

    /// Läuft gerade eine Teilung (auch Start oder Abbau)?
    var teilungAktiv: Bool { lauf != nil || zustand != .aus }

    /// Frisch gemessene echte Bildschirme (ohne `monitore` zu ändern).
    func frischeMonitore() -> [Monitor] { Self.messeMonitore() }

    /// Geht genau diese gemerkte Gruppe (Formen und Stufen, keine Ersatzstufe) zusammen auf dieser Lage? (Gesamtrechnung)
    func genauMoeglich(_ gruppe: GemerkteGruppe, unter alle: [Monitor]) -> Bool {
        gesamtFehler(gruppe.mitglieder, monitore: alle) == nil
    }

    /// Riegel erfüllt: Merker löschen und die Gruppe (oder ihren vorhandenen Teil) ohne Rückfrage starten (F1).
    func automatischStarten(gruppe: GemerkteGruppe) {
        rueckkehrSetzen(false, imStart: true)    // Feinschliff T2: die Marke endet erst mit `.startet` (a)
        starteTeilung(wahl: gruppe.mitglieder, automatisch: true)
    }

    /// Riegel sagt „aufgeben“ (pausiert, kein aktiver Eintrag) oder „nicht möglich“ (mit Hinweis).
    func rueckkehrAufgeben(hinweis text: String?) {
        rueckkehrSetzen(false)
        if let text { hinweisAnhaengen(text) }
    }

    // MARK: - Helfer

    /// true, wenn macOS gerade gar keinen aktiven Bildschirm führt (Deckel zu, Ruhezustand).
    private static func keinBildschirmAktiv() -> Bool {
        var anzahl: UInt32 = 0
        return CGGetActiveDisplayList(0, nil, &anzahl) == .success && anzahl == 0
    }

    /// Aktive echte Bildschirme (ohne eigene Bereiche).
    private static func echteAktive() -> Set<CGDirectDisplayID> {
        Set(Anordnung.messen().map(\.id).filter { CGDisplayVendorNumber($0) != Kennung.hersteller })
    }

    /// true, sobald nur noch echte Bildschirme aktiv sind (mindestens einer), einer davon Hauptbildschirm ist und sich 0,5 s lang
    /// nichts ändert.
    private static func warteAufRuhe(hoechstens: TimeInterval) async -> Bool {
        let frist = ProcessInfo.processInfo.systemUptime + hoechstens
        var letzte: [CGDirectDisplayID: CGRect] = [:]
        var seit = ProcessInfo.processInfo.systemUptime
        while true {
            let jetzt = ProcessInfo.processInfo.systemUptime
            let lage = Dictionary(uniqueKeysWithValues: Anordnung.messen().map { ($0.id, $0.rahmen) })
            let nurEchte = !lage.isEmpty && lage.keys.allSatisfy { CGDisplayVendorNumber($0) != Kennung.hersteller }
                && lage[CGMainDisplayID()]?.origin == .zero
            if !nurEchte || lage != letzte { letzte = lage; seit = jetzt }
            if nurEchte, jetzt - seit >= 0.5 { return true }
            if jetzt >= frist { return false }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    /// Einmaliger Zeitgeber auf der Hauptwarteschlange (läuft auch bei offenem Menü).
    private func einmalig(nach sekunden: TimeInterval, _ arbeit: @escaping @MainActor () -> Void) -> DispatchSourceTimer {
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now() + sekunden, leeway: .milliseconds(20))
        t.setEventHandler { MainActor.assumeIsolated { arbeit() } }
        t.resume()
        return t
    }

    private func protokoll(_ l: Sitzungslauf, _ text: String) { Protokoll.schreibe("Sitzung \(l.nummer): \(text)") }

    /// Alle aktiven Bildschirme: externe von links nach rechts, der eingebaute zuletzt; Namen aus NSScreen ergänzt.
    private static func messeMonitore() -> [Monitor] {
        var liste = Anordnung.messen()
        let namen = Dictionary(NSScreen.screens.compactMap { s in anzeigeID(s).map { ($0, s.localizedName) } },
                               uniquingKeysWith: { a, _ in a })
        for i in liste.indices { liste[i].name = namen[liste[i].id] ?? "" }
        let externe = liste.filter { !$0.istEingebaut }
            .sorted { ($0.rahmen.minX, $0.rahmen.minY) < ($1.rahmen.minX, $1.rahmen.minY) }
        return externe + liste.filter(\.istEingebaut)
    }

    private static func anzeigeID(_ s: NSScreen) -> CGDirectDisplayID? {
        (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    nonisolated private static func gleich(_ a: CGRect, _ b: CGRect, toleranz t: CGFloat) -> Bool {
        abs(a.minX - b.minX) <= t && abs(a.minY - b.minY) <= t && abs(a.width - b.width) <= t && abs(a.height - b.height) <= t
    }

    /// Sichtbare Fläche eines Bildschirms in CG-Koordinaten (`visibleFrame` umgerechnet). Kennt AppKit den Bildschirm
    /// (noch) nicht oder mit anderem Rahmen als CoreGraphics (AppKit erfährt Änderungen später), gilt der ganze Rahmen.
    private static func sichtbareFlaeche(_ id: CGDirectDisplayID, rahmen: CGRect) -> CGRect {
        let haupthoehe = CGDisplayBounds(CGMainDisplayID()).height
        guard let s = NSScreen.screens.first(where: { anzeigeID($0) == id }) else { return rahmen }
        let f = s.frame, v = s.visibleFrame
        let ganz = CGRect(x: f.minX, y: haupthoehe - f.maxY, width: f.width, height: f.height)
        guard gleich(ganz, rahmen, toleranz: 1) else { return rahmen }
        return CGRect(x: v.minX, y: haupthoehe - v.maxY, width: v.width, height: v.height)
    }

    /// Nutzflächen eines Teils: Bereichsnummer → sichtbare Fläche (`visibleFrame`, in CG-Koordinaten umgerechnet); ohne
    /// passenden NSScreen der Bereichsrahmen. Höhe des Hauptbildschirms frisch gemessen, nie zwischengespeichert.
    private static func nutzflaechen(_ a: Aufteilung, ids: [Int: UInt32]) -> [Int: CGRect] {
        let haupthoehe = CGDisplayBounds(CGMainDisplayID()).height
        var ergebnis: [Int: CGRect] = [:]
        for b in a.bereiche {
            guard let id = ids[b.nummer], let s = NSScreen.screens.first(where: { anzeigeID($0) == id }) else {
                ergebnis[b.nummer] = b.rahmen
                continue
            }
            let v = s.visibleFrame
            ergebnis[b.nummer] = CGRect(x: v.minX, y: haupthoehe - v.maxY, width: v.width, height: v.height)
        }
        return ergebnis
    }

    /// `teiler-halter` liegt neben der App-Binärdatei (Bündel: Contents/MacOS/, Entwicklung: .build/debug/).
    private static func halterPfad() -> URL? {
        guard let url = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("teiler-halter"),
              FileManager.default.isExecutableFile(atPath: url.path) else { return nil }
        return url
    }

    private static func text(_ r: CGRect) -> String {
        "(\(Int(r.minX)), \(Int(r.minY)), \(Int(r.width))×\(Int(r.height)))"
    }

    private static func sekunden(_ seit: TimeInterval) -> String {
        String(format: "%.2f s", ProcessInfo.processInfo.systemUptime - seit)
    }
}
