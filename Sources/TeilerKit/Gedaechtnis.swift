// Gedaechtnis.swift — „Teilung je Monitor merken“ (plaene/displayquad-und-merken.md, Teil C).
// Reiner Typ über ein injizierbares UserDefaults (Tests mit eigener Suite). Dazu die Entscheidungsregeln als reine
// Funktionen: Einordnen eines Endes (`Endeinordnung`) und der Riegel vor einem Wiederherstellungs-Versuch (`Riegelstand`).
//
// Schlüssel in UserDefaults (oberste Ebene; `pausiert` setzt auch die Notfall-Karte per `defaults write … pausiert -bool true`):
//   gemerkteTeilungen   Wörterbuch Monitor-UUID → {form: [[zwoelftel, bereiche], …] (Teilform, links → rechts; ist eine Spalte
//                       nicht glatt: [[breite, höhe, …], …] in 12 000steln),
//                       teilung: Int (Rohwert der Vorlage — nur geschrieben, wenn die Form eine der fünf Vorlagen ist; so
//                       liest eine ältere App-Fassung den Eintrag noch), stufe: Int, aktiv: Bool, zeit: Double (seit 1970)}
//                       Lesen: gültiges `form` zuerst, sonst `teilung` → Vorlage; Kaputtes wird übersprungen.
//                       Teil B: aktive Einträge mit genau gleicher `zeit` bilden eine Gruppe (zusammen bestätigt).
//   laeuft              Bool — Absturz-Merker: eine Teilung wurde gestartet und ist noch nicht sauber zu Ende
//   pausiert            Bool — Automatik angehalten, bis der Nutzer von Hand teilt und „Behalten“ wählt
//   rueckkehrFaellig    Bool — nach einer Unterbrechung soll die gemerkte Teilung wiederkommen
//   vorigeAutomatischOhneBehalten  Bool — die vorige automatische Teilung endete ohne „Behalten“ (zweiter Fehlschlag pausiert)
//   bestaetigteAufteilungen  [String] — Kennungen (`Aufteilungskennung`) der von Hand gestarteten und behaltenen Aufteilungen:
//                       Ihr nächster Start von Hand fragt nicht mehr „Behalten?“ (Akte 048)

import Foundation

/// Ein gemerkter Eintrag für EINEN Monitor.
public struct GemerkteTeilung: Equatable, Sendable {
    public var form: Teilform
    public var stufe: Stufe
    public var aktiv: Bool
    public var zeit: Date          // wann zuletzt bestätigt („Behalten“) bzw. gelöscht
    public init(form: Teilform, stufe: Stufe, aktiv: Bool, zeit: Date) {
        self.form = form; self.stufe = stufe; self.aktiv = aktiv; self.zeit = zeit
    }
    /// Hülle für eine heutige Teilung (Vorlage → Teilform).
    public init(teilung: Teilung, stufe: Stufe, aktiv: Bool, zeit: Date) {
        self.init(form: teilung.form, stufe: stufe, aktiv: aktiv, zeit: zeit)
    }
    /// Die Vorlage zur Form — nil, wenn die Form keine der fünf heutigen Teilungen ist.
    public var teilung: Teilung? { Teilung(form: form) }
}

/// Eine gemerkte Gruppe: die Monitore, die zusammen bestätigt wurden (gleiche gespeicherte Zeit).
public struct GemerkteGruppe: Equatable, Sendable {
    public var mitglieder: [Teilwahl]  // nach uuid sortiert
    public var zeit: Date
    public var schluessel: String      // uuids mit „+“ verbunden (Anzeige `Riegelstand.kandidat`, Abgleich)
    public init(mitglieder: [Teilwahl], zeit: Date) {
        self.mitglieder = mitglieder.sorted { $0.uuid < $1.uuid }
        self.zeit = zeit
        self.schluessel = self.mitglieder.map(\.uuid).joined(separator: "+")
    }
}

public struct Gedaechtnis: @unchecked Sendable {
    public enum Schluessel {
        public static let eintraege = "gemerkteTeilungen"
        public static let laeuft = "laeuft"
        public static let pausiert = "pausiert"
        public static let rueckkehrFaellig = "rueckkehrFaellig"
        public static let vorigeOhneBehalten = "vorigeAutomatischOhneBehalten"
        public static let bestaetigte = "bestaetigteAufteilungen"
    }

    public let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    // MARK: Merker

    public var laeuft: Bool {
        get { defaults.bool(forKey: Schluessel.laeuft) }
        nonmutating set { defaults.set(newValue, forKey: Schluessel.laeuft) }
    }
    public var pausiert: Bool {
        get { defaults.bool(forKey: Schluessel.pausiert) }
        nonmutating set { defaults.set(newValue, forKey: Schluessel.pausiert) }
    }
    public var rueckkehrFaellig: Bool {
        get { defaults.bool(forKey: Schluessel.rueckkehrFaellig) }
        nonmutating set { defaults.set(newValue, forKey: Schluessel.rueckkehrFaellig) }
    }
    public var vorigeAutomatischOhneBehalten: Bool {
        get { defaults.bool(forKey: Schluessel.vorigeOhneBehalten) }
        nonmutating set { defaults.set(newValue, forKey: Schluessel.vorigeOhneBehalten) }
    }

    // MARK: Bestätigte Aufteilungen („Behalten?“ nur beim ersten Mal)

    public func istBestaetigt(_ kennung: String) -> Bool { bestaetigte.contains(kennung) }

    public func merkeBestaetigt(_ kennung: String) {
        guard !istBestaetigt(kennung) else { return }
        defaults.set(bestaetigte + [kennung], forKey: Schluessel.bestaetigte)
    }

    public func vergissBestaetigt(_ kennung: String) {
        guard istBestaetigt(kennung) else { return }
        defaults.set(bestaetigte.filter { $0 != kennung }, forKey: Schluessel.bestaetigte)
    }

    /// Nach jeder Störung: Jede Aufteilung fragt wieder einmal.
    public func vergissAlleBestaetigten() { defaults.removeObject(forKey: Schluessel.bestaetigte) }

    private var bestaetigte: [String] { defaults.stringArray(forKey: Schluessel.bestaetigte) ?? [] }

    // MARK: Einträge je Monitor

    /// Alle lesbaren Einträge (kaputte oder unbekannte Werte werden übersprungen).
    public var eintraege: [String: GemerkteTeilung] {
        guard let roh = defaults.dictionary(forKey: Schluessel.eintraege) else { return [:] }
        var ergebnis: [String: GemerkteTeilung] = [:]
        for (uuid, wert) in roh {
            guard !uuid.isEmpty, let d = wert as? [String: Any],
                  let f = Self.lese(form: d["form"]) ?? (d["teilung"] as? Int).flatMap(Teilung.init(rawValue:))?.form,
                  let s = (d["stufe"] as? Int).flatMap(Stufe.init(rawValue:)) else { continue }
            let aktiv = d["aktiv"] as? Bool ?? false
            let zeit = Date(timeIntervalSince1970: d["zeit"] as? Double ?? 0)
            ergebnis[uuid] = GemerkteTeilung(form: f, stufe: s, aktiv: aktiv, zeit: zeit)
        }
        return ergebnis
    }

    public func eintrag(_ uuid: String) -> GemerkteTeilung? { eintraege[uuid] }

    /// „Behalten“: Eintrag dieses Monitors aktiv mit der tatsächlich gestarteten Form/Stufe. Leere UUID oder ungültige
    /// Form: nichts.
    public func setze(uuid: String, form: Teilform, stufe: Stufe, zeit: Date = Date()) {
        guard form.istGueltig else { return }
        schreibe(uuid, GemerkteTeilung(form: form, stufe: stufe, aktiv: true, zeit: zeit))
    }

    /// Hülle: eine heutige Teilung (Vorlage) merken.
    public func setze(uuid: String, teilung: Teilung, stufe: Stufe, zeit: Date = Date()) {
        setze(uuid: uuid, form: teilung.form, stufe: stufe, zeit: zeit)
    }

    /// Ausschalten durch den Nutzer: `aktiv = false` (Teilung und Stufe bleiben zur Ansicht stehen). Kein Eintrag: nichts.
    public func loesche(uuid: String, zeit: Date = Date()) {
        guard var e = eintrag(uuid), e.aktiv else { return }
        e.aktiv = false
        e.zeit = zeit
        schreibe(uuid, e)
    }

    public var gibtAktiven: Bool { eintraege.values.contains(where: \.aktiv) }

    /// Automatik angehalten, aber noch etwas gemerkt: „Teilung beenden“ bleibt sichtbar und löscht dann alle aktiven.
    public var pausiertMitAktivem: Bool { pausiert && gibtAktiven }

    /// Alle aktiven Einträge `aktiv = false` (Teilung/Stufe bleiben zur Ansicht). Gibt die gelöschten UUIDs zurück.
    @discardableResult
    public func loescheAlleAktiven(zeit: Date = Date()) -> [String] {
        let aktive = eintraege.filter(\.value.aktiv).keys.sorted()
        for uuid in aktive { loesche(uuid: uuid, zeit: zeit) }
        return aktive
    }

    /// Der aktive Eintrag, der wiederkommen soll: unter den genannten (online) Monitoren der zuletzt bestätigte.
    /// Ohne Liste: unter allen.
    public func aktiverEintrag(unter online: [String]? = nil) -> (uuid: String, eintrag: GemerkteTeilung)? {
        eintraege
            .filter { $0.value.aktiv && (online?.contains($0.key) ?? true) }
            .max { l, r in l.value.zeit != r.value.zeit ? l.value.zeit < r.value.zeit : l.key < r.key }
            .map { ($0.key, $0.value) }
    }

    // MARK: Gruppen (Teil B: mehrere Monitore gleichzeitig)
    //
    // Gruppe = alle aktiven Einträge mit genau derselben gespeicherten Zeit (exakte Gleichheit des gelesenen Werts, kein
    // Rundungsfenster). Alte Einzeleinträge mit verschiedenen Zeiten sind je eine Gruppe aus einem. Kein neuer Schlüssel.

    /// Alle aktiven Gruppen, neueste zuerst (Gleichstand der Zeit: größerer `schluessel` zuerst).
    public var aktiveGruppen: [GemerkteGruppe] {
        Dictionary(grouping: eintraege.filter(\.value.aktiv), by: \.value.zeit)
            .map { zeit, liste in
                GemerkteGruppe(mitglieder: liste.map { Teilwahl(uuid: $0.key, form: $0.value.form, stufe: $0.value.stufe) },
                               zeit: zeit)
            }
            .sorted { $0.zeit != $1.zeit ? $0.zeit > $1.zeit : $0.schluessel > $1.schluessel }
    }

    /// „Behalten“ für mehrere Monitore: alle Mitglieder aktiv mit derselben Zeit; die alten Gruppen der Mitglieder werden
    /// ganz inaktiv (keine halbe Gruppe bleibt), andere Gruppen bleiben (Büro und Zuhause). Ein Schreibvorgang. Leere Liste,
    /// leere oder doppelte UUID, ungültige Form: nichts.
    public func setze(gruppe: [Teilwahl], zeit: Date = Date()) {
        let uuids = gruppe.map(\.uuid)
        guard !gruppe.isEmpty, !uuids.contains(""), Set(uuids).count == uuids.count,
              gruppe.allSatisfy({ $0.form.istGueltig }) else { return }
        var neu = inaktiv(gruppenVon: uuids, zeit: zeit)
        for w in gruppe { neu[w.uuid] = GemerkteTeilung(form: w.form, stufe: w.stufe, aktiv: true, zeit: zeit) }
        schreibe(neu)
    }

    /// Unter den Gruppen, deren Mitglieder ALLE in `online` sind, die neueste (nie ein halber Start). nil = ohne Filter.
    public func faelligeGruppe(unter online: [String]?) -> GemerkteGruppe? {
        let da = online.map(Set.init)
        return aktiveGruppen.first { g in da.map { da in g.mitglieder.allSatisfy { da.contains($0.uuid) } } ?? true }
    }

    /// Was wiederkommen soll: die fällige Gruppe (`ganz`), sonst die vorhandenen Mitglieder der neuesten Gruppe, die mindestens eines hat.
    public func rueckkehr(unter online: [String]) -> (gruppe: GemerkteGruppe, ganz: Bool)? {
        if let g = faelligeGruppe(unter: online) { return (g, true) }
        let da = Set(online)
        for g in aktiveGruppen {
            let vorhandene = g.mitglieder.filter { da.contains($0.uuid) }
            if !vorhandene.isEmpty { return (GemerkteGruppe(mitglieder: vorhandene, zeit: g.zeit), false) }
        }
        return nil
    }

    /// Diese Wahl ist nur ein Teil einer aktiven Gruppe (ein Monitor fehlt).
    public func istTeil(_ wahl: [Teilwahl]) -> Bool { groessereGruppe(als: wahl) != nil }

    /// Von der Gruppe, deren Teil `wahl` ist, sind mehr Mitglieder da, als `wahl` hat: Die größere kann wiederkommen.
    public func mehrDa(als wahl: [Teilwahl], unter online: [String]) -> Bool {
        guard !pausiert, let g = groessereGruppe(als: wahl) else { return false }
        let da = Set(online)
        return g.mitglieder.filter { da.contains($0.uuid) }.count > wahl.count
    }

    /// Die aktive Gruppe, die alle Monitore der Wahl enthält und weitere.
    private func groessereGruppe(als wahl: [Teilwahl]) -> GemerkteGruppe? {
        let uuids = Set(wahl.map(\.uuid))
        return aktiveGruppen.first { uuids.isStrictSubset(of: $0.mitglieder.map(\.uuid)) }
    }

    /// Löschen mit Lauf: für jede UUID mit aktivem Eintrag deren ganze Gruppe `aktiv = false`. Gibt die gelöschten UUIDs
    /// (sortiert) zurück.
    @discardableResult
    public func loescheGruppen(von uuids: [String], zeit: Date = Date()) -> [String] {
        let neu = inaktiv(gruppenVon: uuids, zeit: zeit)
        schreibe(neu)
        return neu.keys.sorted()
    }

    /// Löschen ohne Lauf: die ganze Gruppe von `rueckkehr(unter: online)`, sonst die neueste überhaupt.
    @discardableResult
    public func loescheFaelligeGruppe(unter online: [String]?, zeit: Date = Date()) -> [String] {
        guard let g = online.flatMap({ rueckkehr(unter: $0)?.gruppe }) ?? faelligeGruppe(unter: nil) else { return [] }
        return loescheGruppen(von: g.mitglieder.map(\.uuid), zeit: zeit)
    }

    /// Die Mitglieder aller aktiven Gruppen, die eine der UUIDs enthalten, als inaktive Einträge mit neuer Zeit.
    private func inaktiv(gruppenVon uuids: [String], zeit: Date) -> [String: GemerkteTeilung] {
        let gesucht = Set(uuids)
        var neu: [String: GemerkteTeilung] = [:]
        for g in aktiveGruppen where g.mitglieder.contains(where: { gesucht.contains($0.uuid) }) {
            for m in g.mitglieder {
                neu[m.uuid] = GemerkteTeilung(form: m.form, stufe: m.stufe, aktiv: false, zeit: zeit)
            }
        }
        return neu
    }

    private func schreibe(_ uuid: String, _ e: GemerkteTeilung) {
        guard !uuid.isEmpty else { return }
        schreibe([uuid: e])
    }

    /// Schreibt alle Einträge mit EINEM `defaults.set` (leer: nichts).
    private func schreibe(_ neu: [String: GemerkteTeilung]) {
        guard !neu.isEmpty else { return }
        var roh = defaults.dictionary(forKey: Schluessel.eintraege) ?? [:]
        for (uuid, e) in neu {
            var d: [String: Any] = ["form": Self.roh(e.form), "stufe": e.stufe.rawValue,
                                    "aktiv": e.aktiv, "zeit": e.zeit.timeIntervalSince1970]
            if let t = e.teilung { d["teilung"] = t.rawValue }     // ältere App-Fassung liest nur diesen Rohwert
            roh[uuid] = d
        }
        defaults.set(roh, forKey: Schluessel.eintraege)
    }

    /// `[[zwoelftel, bereiche], …]` wie in Fassung 1.0, wenn alle Spalten glatt sind, sonst `[[breite, höhe, …], …]`.
    private static func roh(_ form: Teilform) -> [[Int]] {
        let glatt = form.spalten.compactMap { s in s.zwoelftel.map { [$0, s.bereiche] } }
        return glatt.count == form.spalten.count ? glatt : form.spalten.map { [$0.breite] + $0.hoehen }
    }

    /// Liest beide Schreibweisen, erst die freie (Summe 12 000), dann die alte (Summe 12); ungültig oder kaputt → nil (dann gilt der
    /// Rohwert `teilung`).
    private static func lese(form roh: Any?) -> Teilform? {
        guard let zeilen = roh as? [[Int]], zeilen.allSatisfy({ $0.count >= 2 }) else { return nil }
        let frei = Teilform(zeilen.map { Teilform.Spalte(breite: $0[0], hoehen: Array($0.dropFirst())) })
        if frei.istGueltig { return frei }
        guard zeilen.allSatisfy({ $0.count == 2 }) else { return nil }
        let glatt = Teilform(zeilen.map { Teilform.Spalte(zwoelftel: $0[0], bereiche: $0[1]) })
        return glatt.istGueltig ? glatt : nil
    }
}

// MARK: - Kennung einer Aufteilung (reine Rechnung)

/// Woran die App eine schon bestätigte Aufteilung wiedererkennt: je geteiltem Monitor Form, Stufe und Auflösung. Jede Abweichung und
/// jeder weitere geteilte Monitor ergibt eine neue Aufteilung. Lage und Hauptbildschirm zählen nicht (sonst fragte die App nach
/// jedem Deckelwechsel wieder).
public enum Aufteilungskennung {
    /// nil, wenn ein Monitor der Wahl fehlt (dann wird gefragt).
    public static func text(wahl: [Teilwahl], monitore: [Monitor]) -> String? {
        guard !wahl.isEmpty else { return nil }
        var teile: [String] = []
        for w in wahl.sorted(by: { $0.uuid < $1.uuid }) {
            guard let m = monitore.first(where: { $0.uuid == w.uuid }) else { return nil }
            teile.append("\(w.uuid)|\(w.form.protokollWert)|\(w.stufe.rawValue)|"
                         + "\(Int(m.rahmen.width))×\(Int(m.rahmen.height))@\(m.faktor)")
        }
        return teile.joined(separator: "+")
    }
}

// MARK: - Einordnen eines Endes (reine Regel)

/// Was nach dem Ende einer Teilung mit dem Gedächtnis geschieht (Plan Teil C, „Einordnen eines Endes“).
public struct Endeinordnung: Equatable, Sendable {
    public var loeschen: Bool              // Eintrag des Monitors `aktiv = false`
    public var pausieren: Bool             // `pausiert = ja`, „Rückkehr fällig“ leeren, Hinweis
    public var rueckkehrFaellig: Bool      // Merker setzen
    public var vorigeOhneBehalten: Bool    // neuer Wert des Zählers „vorige automatische ohne Behalten“

    public init(loeschen: Bool = false, pausieren: Bool = false, rueckkehrFaellig: Bool = false, vorigeOhneBehalten: Bool) {
        self.loeschen = loeschen; self.pausieren = pausieren; self.rueckkehrFaellig = rueckkehrFaellig
        self.vorigeOhneBehalten = vorigeOhneBehalten
    }

    /// - vonHand: Menü/Fensterknopf „Teilung beenden“, Rückfrage „Zurück“/Esc, Notaus, „App beenden“ — gelöscht wurde
    ///   schon beim Befehl; hier nur noch Standbild → pausieren.
    /// - Sonst in dieser Reihenfolge: (1) Standbild pausiert immer; „nicht bestätigt“ ohne „Behalten“: automatisch →
    ///   pausieren, von Hand → löschen. (2) Unterbrechung (Sperre, Ruhezustand, Abstecken, Fehler, Halter weg, Hänger …) →
    ///   „Rückkehr fällig“. (3) Endet eine automatische Teilung ohne „Behalten“ und war schon die vorige so → pausieren.
    public static func einordnen(grund: Endgrund, vonHand: Bool, automatisch: Bool, behalten: Bool, standbild: Bool,
                                 vorigeOhneBehalten: Bool) -> Endeinordnung {
        let fehlschlag = automatisch && !behalten
        if vonHand {
            return Endeinordnung(loeschen: true, pausieren: standbild, vorigeOhneBehalten: vorigeOhneBehalten)
        }
        if standbild {
            return Endeinordnung(pausieren: true, vorigeOhneBehalten: vorigeOhneBehalten || fehlschlag)
        }
        if grund == .nichtBestaetigt, !behalten {
            return automatisch
                ? Endeinordnung(pausieren: true, vorigeOhneBehalten: true)
                : Endeinordnung(loeschen: true, vorigeOhneBehalten: vorigeOhneBehalten)
        }
        if fehlschlag {
            return vorigeOhneBehalten
                ? Endeinordnung(pausieren: true, vorigeOhneBehalten: true)
                : Endeinordnung(rueckkehrFaellig: true, vorigeOhneBehalten: true)
        }
        return Endeinordnung(rueckkehrFaellig: true, vorigeOhneBehalten: vorigeOhneBehalten)
    }
}

// MARK: - Riegel vor einem Wiederherstellungs-Versuch (reine Regel)

/// Alle Werte, die vor einem automatischen Versuch stimmen müssen (2-s-Abfrage; zweimal hintereinander erfüllt).
public struct Riegelstand: Equatable, Sendable {
    public var keineTeilung: Bool
    public var befundDanachAussteht: Bool
    public var anKonsole: Int?             // kCGSSessionOnConsoleKey (nil = fehlt)
    public var gesperrt: Int?              // CGSSessionScreenIsLocked roh (nil = fehlt; gesperrter Wert ungemessen)
    public var gesperrtLautMeldung: Bool   // zuletzt „com.apple.screenIsLocked“ (und kein „…Unlocked“ danach)
    public var hauptSchlaeft: Bool         // CGDisplayIsAsleep(CGMainDisplayID()) != 0
    public var bildschirmaufnahme: Bool?   // nil = nicht gemessen (billige Prüfungen nicht erfüllt oder kein gemerkter Monitor online)
    public var kurzbefehl: Bool?     // Kurzbefehl „DisplayQuad“ vorhanden; nil = nicht gemessen (nur wenn nötig)
    public var pausiert: Bool
    public var gibtAktiven: Bool           // irgendein aktiver Eintrag (auch offline)
    public var kandidat: String?           // UUID: Monitor mit aktivem Eintrag, online, zuletzt bestätigt
    public var ganz: Bool                  // alle Monitore der Gruppe sind da (sonst kommt nur der vorhandene Teil)
    public var moeglich: Bool              // gemerkte Teilung/Stufe dort genau so möglich

    public init(keineTeilung: Bool, befundDanachAussteht: Bool, anKonsole: Int?, gesperrt: Int?,
                gesperrtLautMeldung: Bool = false, hauptSchlaeft: Bool, bildschirmaufnahme: Bool?, kurzbefehl: Bool?,
                pausiert: Bool, gibtAktiven: Bool, kandidat: String?, moeglich: Bool, ganz: Bool = true) {
        self.keineTeilung = keineTeilung; self.befundDanachAussteht = befundDanachAussteht; self.anKonsole = anKonsole
        self.gesperrt = gesperrt; self.gesperrtLautMeldung = gesperrtLautMeldung
        self.hauptSchlaeft = hauptSchlaeft; self.bildschirmaufnahme = bildschirmaufnahme
        self.kurzbefehl = kurzbefehl; self.pausiert = pausiert; self.gibtAktiven = gibtAktiven
        self.kandidat = kandidat; self.moeglich = moeglich; self.ganz = ganz
    }

    public enum Urteil: Equatable, Sendable {
        case versuchen             // alles erfüllt
        case warten                // noch nicht (z. B. gesperrt, Monitor offline)
        case aufgeben              // Merker leeren: pausiert, kein aktiver Eintrag mehr
        case nichtMoeglich         // Merker leeren + Hinweis: gemerkte Teilung geht an diesem Monitor so nicht
    }

    /// Gesperrt, sobald EINES der beiden Signale „gesperrt“ sagt (Sitzungswert oder Meldung) — Schutzregel: nie unter dem
    /// Sperrbildschirm teilen. Auch direkt vor dem Halter-Start einer automatischen Teilung frisch geprüft.
    public static func entsperrt(anKonsole: Int?, gesperrt: Int?, gesperrtLautMeldung: Bool) -> Bool {
        anKonsole == 1 && (gesperrt == nil || gesperrt == 0) && !gesperrtLautMeldung
    }

    public var entsperrt: Bool { Self.entsperrt(anKonsole: anKonsole, gesperrt: gesperrt, gesperrtLautMeldung: gesperrtLautMeldung) }

    /// Die billigen Prüfungen (keine WindowServer-Abfrage, kein Event-Tap). Nur wenn sie passen, werden Monitore und
    /// Erlaubnisse gemessen — sonst fragte die App die ganze Nacht unter Sperre den WindowServer ab.
    public var billigeErfuellt: Bool {
        !pausiert && gibtAktiven && keineTeilung && !befundDanachAussteht && entsperrt && !hauptSchlaeft
    }

    public var urteil: Urteil {
        if pausiert || !gibtAktiven { return .aufgeben }
        guard billigeErfuellt, bildschirmaufnahme == true, kurzbefehl == true, kandidat != nil else { return .warten }
        return moeglich ? .versuchen : .nichtMoeglich
    }

    /// Eine Protokollzeile mit allen Riegel-Werten (Abnahme 3 liest daraus den gesperrten Zustand ab).
    public var protokollzeile: String {
        func roh(_ w: Int?) -> String { w.map(String.init) ?? "fehlt" }
        func gemessen(_ w: Bool?) -> String { w.map { "\($0)" } ?? "ungemessen" }
        return "Riegel: keineTeilung=\(keineTeilung) befundDanachAussteht=\(befundDanachAussteht)"
            + " kCGSSessionOnConsoleKey=\(roh(anKonsole)) CGSSessionScreenIsLocked=\(roh(gesperrt))"
            + " screenIsLocked-Meldung=\(gesperrtLautMeldung)"
            + " hauptSchlaeft=\(hauptSchlaeft) bildschirmaufnahme=\(gemessen(bildschirmaufnahme))"
            + " kurzbefehl=\(gemessen(kurzbefehl))"
            + " pausiert=\(pausiert) gibtAktiven=\(gibtAktiven) kandidat=\(kandidat ?? "keiner") ganz=\(ganz) moeglich=\(moeglich)"
            + " → \(urteil)"
    }
}

// MARK: - Folge der Riegel-Takte (reine Regel)

/// Zählt die 2-s-Takte: „versuchen“ startet erst beim zweiten erfüllten Takt in Folge, „nicht möglich“ gibt erst beim
/// zweiten Takt in Folge auf (ein einzelner Messwert während einer Bildschirm-Umstellung soll nichts entscheiden).
/// „warten“ und jedes andere Urteil unterbrechen die Folge, ein anderer Kandidat beginnt sie neu.
/// Teilgruppe (`ganz` = false): erst beim 6. Takt, weil die Monitore bis zu einer Sekunde nacheinander kommen, einmal nach 3 s noch
/// einer fehlte; „nicht möglich“ gibt sie nie auf, denn der fehlende Monitor kann noch kommen.
public struct Riegelfolge: Equatable, Sendable {
    public private(set) var erfuelltInFolge = 0
    public private(set) var nichtMoeglichInFolge = 0
    private var kandidat: String?
    private var ganz = true

    public enum Schritt: Equatable, Sendable {
        case nichts
        case starten           // zweimal hintereinander erfüllt (Teilgruppe: sechsmal)
        case aufgeben          // Merker leeren (pausiert, kein aktiver Eintrag)
        case nichtMoeglich     // zweimal hintereinander „nicht möglich“: Merker leeren + Hinweis
    }

    public init() {}

    public mutating func takt(_ urteil: Riegelstand.Urteil, kandidat: String? = nil, ganz: Bool = true) -> Schritt {
        if kandidat != self.kandidat || ganz != self.ganz {
            self = Riegelfolge()
            self.kandidat = kandidat
            self.ganz = ganz
        }
        switch urteil {
        case .warten:
            self = Riegelfolge()
            return .nichts
        case .aufgeben:
            self = Riegelfolge()
            return .aufgeben
        case .nichtMoeglich:
            erfuelltInFolge = 0
            nichtMoeglichInFolge += 1
            return ganz && nichtMoeglichInFolge >= 2 ? .nichtMoeglich : .nichts
        case .versuchen:
            nichtMoeglichInFolge = 0
            erfuelltInFolge += 1
            return erfuelltInFolge >= (ganz ? 2 : 6) ? .starten : .nichts
        }
    }
}
