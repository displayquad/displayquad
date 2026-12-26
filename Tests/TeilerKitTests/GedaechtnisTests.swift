import XCTest
@testable import TeilerKit

final class GedaechtnisTests: XCTestCase {
    private var suite: String!
    private var defaults: UserDefaults!
    private var g: Gedaechtnis!

    override func setUp() {
        suite = "GedaechtnisTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        g = Gedaechtnis(defaults: defaults)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    func test_setzenUndLesen() {
        XCTAssertNil(g.eintrag("A"))
        g.setze(uuid: "A", teilung: .vier, stufe: .mehr, zeit: Date(timeIntervalSince1970: 100))
        XCTAssertEqual(g.eintrag("A"), GemerkteTeilung(teilung: .vier, stufe: .mehr, aktiv: true,
                                                       zeit: Date(timeIntervalSince1970: 100)))
        XCTAssertTrue(g.gibtAktiven)
        // Ein zweites Gedächtnis über dieselbe Ablage sieht dasselbe (überlebt den App-Neustart).
        XCTAssertEqual(Gedaechtnis(defaults: defaults).eintrag("A")?.teilung, .vier)
    }

    func test_loeschenSetztNurAktivZurueck() {
        g.setze(uuid: "A", teilung: .dreiGrossLinks, stufe: .groesser)
        g.loesche(uuid: "A")
        let e = g.eintrag("A")
        XCTAssertEqual(e?.aktiv, false)
        XCTAssertEqual(e?.teilung, .dreiGrossLinks)
        XCTAssertEqual(e?.stufe, .groesser)
        XCTAssertFalse(g.gibtAktiven)
        g.loesche(uuid: "unbekannt")          // kein Eintrag: nichts
        XCTAssertNil(g.eintrag("unbekannt"))
    }

    func test_leereUUIDNie() {
        g.setze(uuid: "", teilung: .zwei, stufe: .wieHeute)
        XCTAssertTrue(g.eintraege.isEmpty)
        XCTAssertNil(defaults.dictionary(forKey: Gedaechtnis.Schluessel.eintraege))
    }

    func test_aktivAuswahl_zuletztBestaetigt() {
        g.setze(uuid: "A", teilung: .zwei, stufe: .wieHeute, zeit: Date(timeIntervalSince1970: 100))
        g.setze(uuid: "B", teilung: .vier, stufe: .wieHeute, zeit: Date(timeIntervalSince1970: 200))
        g.setze(uuid: "C", teilung: .drei, stufe: .wieHeute, zeit: Date(timeIntervalSince1970: 300))
        g.loesche(uuid: "C", zeit: Date(timeIntervalSince1970: 400))
        XCTAssertEqual(g.aktiverEintrag()?.uuid, "B")                       // C gelöscht, B jünger als A
        XCTAssertEqual(g.aktiverEintrag(unter: ["A", "C"])?.uuid, "A")      // B nicht online
        XCTAssertNil(g.aktiverEintrag(unter: ["C"]))                        // nur gelöschter online
        XCTAssertNil(g.aktiverEintrag(unter: []))
    }

    func test_pausiertSchluesselAufObersterEbene() {
        XCTAssertFalse(g.pausiert)
        // So setzt die Notfall-Karte ihn: `defaults write com.displayquad.app pausiert -bool true`.
        defaults.set(true, forKey: "pausiert")
        XCTAssertTrue(g.pausiert)
        g.pausiert = false
        XCTAssertEqual(defaults.object(forKey: "pausiert") as? Bool, false)
    }

    func test_merkerLaeuftUndRueckkehr() {
        XCTAssertFalse(g.laeuft); XCTAssertFalse(g.rueckkehrFaellig); XCTAssertFalse(g.vorigeAutomatischOhneBehalten)
        g.laeuft = true; g.rueckkehrFaellig = true; g.vorigeAutomatischOhneBehalten = true
        let neu = Gedaechtnis(defaults: defaults)
        XCTAssertTrue(neu.laeuft); XCTAssertTrue(neu.rueckkehrFaellig); XCTAssertTrue(neu.vorigeAutomatischOhneBehalten)
    }

    func test_kaputteEintraegeWerdenUebersprungen() {
        defaults.set(["A": ["teilung": 99, "stufe": 0, "aktiv": true],
                      "B": "Unsinn",
                      "C": ["teilung": 4, "stufe": 1, "aktiv": true, "zeit": 5.0]], forKey: Gedaechtnis.Schluessel.eintraege)
        XCTAssertEqual(Array(g.eintraege.keys), ["C"])
    }

    // MARK: Einordnen eines Endes

    private func ordne(_ grund: Endgrund, vonHand: Bool = false, automatisch: Bool = false, behalten: Bool = false,
                       standbild: Bool = false, vorige: Bool = false) -> Endeinordnung {
        Endeinordnung.einordnen(grund: grund, vonHand: vonHand, automatisch: automatisch, behalten: behalten,
                                standbild: standbild, vorigeOhneBehalten: vorige)
    }

    func test_einordnen_handlungDesNutzersLoescht() {
        let e = ordne(.nutzer, vonHand: true, behalten: true)
        XCTAssertTrue(e.loeschen); XCTAssertFalse(e.pausieren); XCTAssertFalse(e.rueckkehrFaellig)
        XCTAssertTrue(ordne(.notaus, vonHand: true, standbild: true).pausieren)
    }

    func test_einordnen_standbildGewinntImmer() {
        for grund: Endgrund in [.ruhezustandOderSperre, .bildschirmGeaendert, .fehler("x"), .halterBeendet, .nichtBestaetigt] {
            let e = ordne(grund, behalten: true, standbild: true)
            XCTAssertTrue(e.pausieren, "\(grund)"); XCTAssertFalse(e.rueckkehrFaellig); XCTAssertFalse(e.loeschen)
        }
    }

    func test_einordnen_nichtBestaetigt() {
        let vonHand = ordne(.nichtBestaetigt)
        XCTAssertTrue(vonHand.loeschen); XCTAssertFalse(vonHand.pausieren); XCTAssertFalse(vonHand.rueckkehrFaellig)
        let auto = ordne(.nichtBestaetigt, automatisch: true)
        XCTAssertTrue(auto.pausieren); XCTAssertFalse(auto.loeschen)
    }

    func test_einordnen_unterbrechungMachtRueckkehrFaellig() {
        for grund: Endgrund in [.ruhezustandOderSperre, .bildschirmGeaendert, .fehler("x"), .halterBeendet, .haenger] {
            let e = ordne(grund, behalten: true)
            XCTAssertEqual(e, Endeinordnung(rueckkehrFaellig: true, vorigeOhneBehalten: false), "\(grund)")
        }
    }

    func test_einordnen_zweiterFehlschlagPausiert() {
        let erster = ordne(.fehler("Aufnahme"), automatisch: true)
        XCTAssertEqual(erster, Endeinordnung(rueckkehrFaellig: true, vorigeOhneBehalten: true))
        let zweiter = ordne(.bildschirmGeaendert, automatisch: true, vorige: erster.vorigeOhneBehalten)
        XCTAssertTrue(zweiter.pausieren); XCTAssertFalse(zweiter.rueckkehrFaellig)
        // Eine behaltene automatische Teilung ist kein Fehlschlag; der Zähler bleibt (zurück setzt ihn nur „Behalten“).
        let behalten = ordne(.ruhezustandOderSperre, automatisch: true, behalten: true, vorige: true)
        XCTAssertEqual(behalten, Endeinordnung(rueckkehrFaellig: true, vorigeOhneBehalten: true))
    }

    // MARK: Riegel

    private func riegel(gesperrt: Int? = nil, anKonsole: Int? = 1, pausiert: Bool = false, gibtAktiven: Bool = true,
                        kandidat: String? = "A", moeglich: Bool = true, keineTeilung: Bool = true,
                        befund: Bool = false, schlaeft: Bool = false) -> Riegelstand {
        Riegelstand(keineTeilung: keineTeilung, befundDanachAussteht: befund, anKonsole: anKonsole, gesperrt: gesperrt,
                    hauptSchlaeft: schlaeft, bildschirmaufnahme: true, kurzbefehl: true, pausiert: pausiert,
                    gibtAktiven: gibtAktiven, kandidat: kandidat, moeglich: moeglich)
    }

    func test_riegel() {
        XCTAssertEqual(riegel().urteil, .versuchen)
        XCTAssertEqual(riegel(gesperrt: 0).urteil, .versuchen)
        XCTAssertEqual(riegel(gesperrt: 1).urteil, .warten)
        XCTAssertEqual(riegel(anKonsole: 0).urteil, .warten)
        XCTAssertEqual(riegel(anKonsole: nil).urteil, .warten)
        XCTAssertEqual(riegel(kandidat: nil).urteil, .warten)
        XCTAssertEqual(riegel(keineTeilung: false).urteil, .warten)
        XCTAssertEqual(riegel(befund: true).urteil, .warten)
        XCTAssertEqual(riegel(schlaeft: true).urteil, .warten)
        XCTAssertEqual(riegel(pausiert: true).urteil, .aufgeben)
        XCTAssertEqual(riegel(gibtAktiven: false, kandidat: nil).urteil, .aufgeben)
        XCTAssertEqual(riegel(moeglich: false).urteil, .nichtMoeglich)
        XCTAssertEqual(riegel(gesperrt: 1, moeglich: false).urteil, .warten)
        XCTAssertTrue(riegel(gesperrt: 1).protokollzeile.contains("CGSSessionScreenIsLocked=1"))
        XCTAssertTrue(riegel().protokollzeile.contains("CGSSessionScreenIsLocked=fehlt"))
    }

    /// Sperre doppelt: Meldung „gesperrt“ allein genügt, auch wenn der Sitzungswert fehlt (ungemessener Fall).
    func test_riegel_sperrmeldungAllein() {
        var r = riegel()
        r.gesperrtLautMeldung = true
        XCTAssertFalse(r.entsperrt)
        XCTAssertEqual(r.urteil, .warten)
        XCTAssertTrue(r.protokollzeile.contains("screenIsLocked-Meldung=true"))
        XCTAssertTrue(riegel().protokollzeile.contains("screenIsLocked-Meldung=false"))
        XCTAssertTrue(Riegelstand.entsperrt(anKonsole: 1, gesperrt: nil, gesperrtLautMeldung: false))
        XCTAssertFalse(Riegelstand.entsperrt(anKonsole: 1, gesperrt: nil, gesperrtLautMeldung: true))
        XCTAssertFalse(Riegelstand.entsperrt(anKonsole: 1, gesperrt: 1, gesperrtLautMeldung: false))
    }

    /// Teilgruppe (ein Monitor fehlt): 6 Takte mit demselben Kandidaten, und „nicht möglich“ gibt sie nie auf.
    func test_riegelfolge_teilgruppe() {
        var f = Riegelfolge()
        for _ in 1...5 { XCTAssertEqual(f.takt(.versuchen, kandidat: "L+R", ganz: false), .nichts) }
        XCTAssertEqual(f.takt(.versuchen, kandidat: "L+R", ganz: false), .starten)
        f = Riegelfolge()
        for _ in 1...20 { XCTAssertEqual(f.takt(.nichtMoeglich, kandidat: "L+R", ganz: false), .nichts) }
        XCTAssertEqual(f.takt(.aufgeben, kandidat: "L+R", ganz: false), .aufgeben)
    }

    func test_riegelfolge_kandidatenwechselBeginntVonVorn() {
        var f = Riegelfolge()
        for _ in 1...5 { _ = f.takt(.versuchen, kandidat: "M", ganz: false) }
        for _ in 1...5 { XCTAssertEqual(f.takt(.versuchen, kandidat: "L+M", ganz: false), .nichts) }
        XCTAssertEqual(f.takt(.versuchen, kandidat: "L+M+R"), .nichts)       // jetzt sind alle da: ganze Gruppe im 2. Takt
        XCTAssertEqual(f.takt(.versuchen, kandidat: "L+M+R"), .starten)
        f = Riegelfolge()
        XCTAssertEqual(f.takt(.nichtMoeglich, kandidat: "A"), .nichts)
        XCTAssertEqual(f.takt(.nichtMoeglich, kandidat: "B"), .nichts)
        XCTAssertEqual(f.takt(.nichtMoeglich, kandidat: "B"), .nichtMoeglich)
    }

    func test_riegel_teilgruppeImProtokoll() {
        var r = riegel()
        XCTAssertTrue(r.protokollzeile.contains(" ganz=true "))
        r.ganz = false
        XCTAssertTrue(r.protokollzeile.contains(" ganz=false "))
    }

    /// Billige Prüfungen zuerst: ohne sie keine Messung von Monitoren/Erlaubnissen; ungemessen heißt warten.
    func test_riegel_billigeZuerst() {
        XCTAssertTrue(riegel().billigeErfuellt)
        XCTAssertFalse(riegel(gesperrt: 1).billigeErfuellt)
        XCTAssertFalse(riegel(schlaeft: true).billigeErfuellt)
        XCTAssertFalse(riegel(keineTeilung: false).billigeErfuellt)
        XCTAssertFalse(riegel(befund: true).billigeErfuellt)
        XCTAssertFalse(riegel(pausiert: true).billigeErfuellt)
        var r = riegel()
        r.bildschirmaufnahme = nil
        r.kurzbefehl = nil
        XCTAssertEqual(r.urteil, .warten)
        XCTAssertTrue(r.protokollzeile.contains("kurzbefehl=ungemessen"))
        r.bildschirmaufnahme = true
        r.kurzbefehl = false
        XCTAssertEqual(r.urteil, .warten)
    }

    func test_riegelfolge() {
        var f = Riegelfolge()
        XCTAssertEqual(f.takt(.versuchen), .nichts)
        XCTAssertEqual(f.takt(.versuchen), .starten)
        f = Riegelfolge()
        XCTAssertEqual(f.takt(.nichtMoeglich), .nichts)          // ein einzelner Takt gibt nicht auf
        XCTAssertEqual(f.takt(.nichtMoeglich), .nichtMoeglich)
        f = Riegelfolge()
        XCTAssertEqual(f.takt(.nichtMoeglich), .nichts)
        XCTAssertEqual(f.takt(.warten), .nichts)                 // unterbrochen
        XCTAssertEqual(f.takt(.nichtMoeglich), .nichts)
        f = Riegelfolge()
        XCTAssertEqual(f.takt(.nichtMoeglich), .nichts)
        XCTAssertEqual(f.takt(.versuchen), .nichts)              // unterbrochen
        XCTAssertEqual(f.takt(.nichtMoeglich), .nichts)
        f = Riegelfolge()
        XCTAssertEqual(f.takt(.versuchen), .nichts)
        XCTAssertEqual(f.takt(.nichtMoeglich), .nichts)          // „zweimal hintereinander erfüllt“ unterbrochen
        XCTAssertEqual(f.takt(.versuchen), .nichts)
        XCTAssertEqual(f.takt(.aufgeben), .aufgeben)
        XCTAssertEqual(f, Riegelfolge())
    }

    // MARK: Pausiert mit gemerkter Teilung

    func test_pausiertMitAktivem_loeschtAlleAktiven() {
        XCTAssertFalse(g.pausiertMitAktivem)
        g.setze(uuid: "A", teilung: .zwei, stufe: .wieHeute)
        g.setze(uuid: "B", teilung: .vier, stufe: .mehr)
        XCTAssertFalse(g.pausiertMitAktivem)
        g.pausiert = true
        XCTAssertTrue(g.pausiertMitAktivem)
        XCTAssertEqual(g.loescheAlleAktiven(), ["A", "B"])
        XCTAssertFalse(g.gibtAktiven)
        XCTAssertFalse(g.pausiertMitAktivem)
        XCTAssertTrue(g.pausiert)                                // bleibt — zurück nur durch „Behalten“ von Hand
        XCTAssertEqual(g.eintrag("B")?.teilung, .vier)          // Teilung/Stufe bleiben zur Ansicht
        XCTAssertEqual(g.loescheAlleAktiven(), [])
    }
}

// MARK: - „Behalten?“ nur beim ersten Mal (Akte 048): Kennung und bestätigte Aufteilungen

final class BestaetigteAufteilungenTests: XCTestCase {
    private var suite: String!
    private var defaults: UserDefaults!
    private var g: Gedaechtnis!

    override func setUp() {
        suite = "BestaetigteAufteilungenTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        g = Gedaechtnis(defaults: defaults)
    }
    override func tearDown() { defaults.removePersistentDomain(forName: suite) }

    private func monitor(_ uuid: String, breite: CGFloat = 2880, hoehe: CGFloat = 1620, faktor: Int = 2, x: CGFloat = 0) -> Monitor {
        Monitor(id: 1, uuid: uuid, name: "", rahmen: CGRect(x: x, y: 0, width: breite, height: hoehe), faktor: faktor,
                istHaupt: false, istEingebaut: false, istGespiegelt: false, bildrate: 60)
    }
    private func wahl(_ uuid: String, _ form: Teilform = Teilung.vier.form, _ stufe: Stufe = .wieHeute) -> Teilwahl {
        Teilwahl(uuid: uuid, form: form, stufe: stufe)
    }
    private func frei(_ links: Int) -> Teilform {
        Teilform([.init(zwoelftel: links, bereiche: 1), .init(zwoelftel: 12 - links, bereiche: 2)])
    }

    func test_kennung_wortlaut() {
        XCTAssertEqual(Aufteilungskennung.text(wahl: [wahl("A", Teilung.vier.form, .mehr)], monitore: [monitor("A")]),
                       "A|Teilung 4|\(Stufe.mehr.rawValue)|2880×1620@2")
    }

    func test_kennung_reihenfolgeUndLageEgal() {
        let a = Aufteilungskennung.text(wahl: [wahl("A"), wahl("B", frei(4))], monitore: [monitor("A"), monitor("B")])
        let b = Aufteilungskennung.text(wahl: [wahl("B", frei(4)), wahl("A")], monitore: [monitor("B", x: -2880), monitor("A")])
        XCTAssertNotNil(a)
        XCTAssertEqual(a, b)
        // Ein ungeteilter Bildschirm daneben zählt nicht.
        XCTAssertEqual(a, Aufteilungskennung.text(wahl: [wahl("A"), wahl("B", frei(4))],
                                                  monitore: [monitor("A"), monitor("B"), monitor("C")]))
    }

    func test_kennung_jedeAenderungIstNeu() {
        let alle = [
            Aufteilungskennung.text(wahl: [wahl("A", frei(4))], monitore: [monitor("A")]),
            Aufteilungskennung.text(wahl: [wahl("A", frei(5))], monitore: [monitor("A")]),              // Spaltenbreite
            Aufteilungskennung.text(wahl: [wahl("A", frei(4), .mehr)], monitore: [monitor("A")]),       // Stufe
            Aufteilungskennung.text(wahl: [wahl("A", frei(4))], monitore: [monitor("A", breite: 2560, hoehe: 1440)]),
            Aufteilungskennung.text(wahl: [wahl("A", frei(4))], monitore: [monitor("A", faktor: 1)]),
            Aufteilungskennung.text(wahl: [wahl("A", frei(4)), wahl("B")], monitore: [monitor("A"), monitor("B")]),
        ]
        XCTAssertFalse(alle.contains(nil))
        XCTAssertEqual(Set(alle).count, alle.count)
    }

    func test_kennung_fehltEinMonitor() {
        XCTAssertNil(Aufteilungskennung.text(wahl: [wahl("A"), wahl("B")], monitore: [monitor("A")]))
        XCTAssertNil(Aufteilungskennung.text(wahl: [], monitore: [monitor("A")]))
    }

    func test_bestaetigt_merkenOhneDoppelte() {
        XCTAssertFalse(g.istBestaetigt("x"))
        g.merkeBestaetigt("x"); g.merkeBestaetigt("y"); g.merkeBestaetigt("x")
        XCTAssertTrue(Gedaechtnis(defaults: defaults).istBestaetigt("x"))      // überlebt den App-Neustart
        XCTAssertEqual(defaults.stringArray(forKey: "bestaetigteAufteilungen")?.sorted(), ["x", "y"])
    }

    func test_bestaetigt_vergessen() {
        g.merkeBestaetigt("x"); g.merkeBestaetigt("y")
        g.vergissBestaetigt("x")
        g.vergissBestaetigt("unbekannt")
        XCTAssertFalse(g.istBestaetigt("x")); XCTAssertTrue(g.istBestaetigt("y"))
        g.merkeBestaetigt("x")
        g.vergissAlleBestaetigten()
        XCTAssertFalse(g.istBestaetigt("x")); XCTAssertFalse(g.istBestaetigt("y"))
    }
}

// MARK: - Teil S: Gedächtnis auf Teilform

final class GedaechtnisFormTests: XCTestCase {
    private var suite: String!
    private var defaults: UserDefaults!
    private var g: Gedaechtnis!

    override func setUp() {
        suite = "GedaechtnisFormTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        g = Gedaechtnis(defaults: defaults)
    }
    override func tearDown() { defaults.removePersistentDomain(forName: suite) }

    private func roh() -> [String: Any] { defaults.dictionary(forKey: Gedaechtnis.Schluessel.eintraege) ?? [:] }

    func test_alterEintragNurMitTeilungWirdAlsVorlageGelesen() {
        defaults.set(["A": ["teilung": 31, "stufe": 1, "aktiv": true, "zeit": 100.0] as [String: Any]],
                     forKey: Gedaechtnis.Schluessel.eintraege)
        let e = g.eintrag("A")
        XCTAssertEqual(e?.teilung, .dreiGrossLinks)
        XCTAssertEqual(e?.form, Teilung.dreiGrossLinks.form)
        XCTAssertEqual(e?.stufe, .mehr)
        XCTAssertEqual(e?.aktiv, true)
    }

    func test_freieFormOhneVorlageHinUndZurueck() {
        let f = Teilform([.init(zwoelftel: 3, bereiche: 2), .init(zwoelftel: 6, bereiche: 1), .init(zwoelftel: 3, bereiche: 2)])
        g.setze(uuid: "A", form: f, stufe: .nochMehr, zeit: Date(timeIntervalSince1970: 7))
        let e = Gedaechtnis(defaults: defaults).eintrag("A")
        XCTAssertEqual(e?.form, f)
        XCTAssertNil(e?.teilung)
        XCTAssertEqual(e?.stufe, .nochMehr)
        XCTAssertEqual(e?.aktiv, true)
        XCTAssertNil((roh()["A"] as? [String: Any])?["teilung"], "ohne Vorlage kein Rohwert")
        g.loesche(uuid: "A")                                   // bleibt zur Ansicht stehen, Form unverändert
        XCTAssertEqual(g.eintrag("A")?.form, f)
        XCTAssertEqual(g.eintrag("A")?.aktiv, false)
    }

    func test_vorlageSchreibtBeideFelder() {
        g.setze(uuid: "A", teilung: .dreiGrossRechts, stufe: .wieHeute)
        let d = roh()["A"] as? [String: Any]
        XCTAssertEqual(d?["teilung"] as? Int, 32)
        XCTAssertEqual(d?["form"] as? [[Int]], [[6, 2], [6, 1]])
        g.loesche(uuid: "A")
        XCTAssertEqual((roh()["A"] as? [String: Any])?["teilung"] as? Int, 32)   // auch nach dem Ausschalten
    }

    func test_kaputtesFormFaelltAufTeilungZurueck_sonstUebersprungen() {
        let ok: [String: Any] = ["stufe": 0, "aktiv": true, "zeit": 1.0]
        defaults.set([
            "A": ok.merging(["form": [[5, 1]], "teilung": 4]) { $1 },                    // Summe ≠ 12 → Rohwert gilt
            "B": ok.merging(["form": "quatsch"]) { $1 },                                 // kein Rohwert → übersprungen
            "C": ok.merging(["form": [[6, 1, 9], [6, 1]]]) { $1 },                       // falsche Paarlänge → übersprungen
            "D": ok.merging(["form": [[6, 1], [6, 1]], "teilung": 99]) { $1 },           // gültiges Form gewinnt
        ], forKey: Gedaechtnis.Schluessel.eintraege)
        XCTAssertEqual(g.eintrag("A")?.teilung, .vier)
        XCTAssertNil(g.eintrag("B"))
        XCTAssertNil(g.eintrag("C"))
        XCTAssertEqual(g.eintrag("D")?.teilung, .zwei)
    }

    func test_ungueltigeFormWirdNichtGemerkt() {
        g.setze(uuid: "A", form: Teilform([.init(zwoelftel: 12, bereiche: 1)]), stufe: .wieHeute)   // nur 1 Bereich
        XCTAssertNil(g.eintrag("A"))
        XCTAssertFalse(g.gibtAktiven)
    }
}

// MARK: - Teil B: Gruppen (mehrere Monitore gleichzeitig)

final class GedaechtnisGruppenTests: XCTestCase {
    private var suite: String!
    private var defaults: UserDefaults!
    private var g: Gedaechtnis!

    override func setUp() {
        suite = "GedaechtnisGruppenTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        g = Gedaechtnis(defaults: defaults)
    }
    override func tearDown() { defaults.removePersistentDomain(forName: suite) }

    private let links = "FD5AD79A-STUDIO-LINKS", rechts = "D6DA11BF-STUDIO-RECHTS", buero = "20662A9A-BUERO"
    private let macbook = "MACBOOK"
    private let t1519 = Date(timeIntervalSince1970: 1_765_376_340)      // Büro bestätigt 15:19
    private let t1953 = Date(timeIntervalSince1970: 1_765_392_780)      // Zuhause bestätigt 19:53
    private func w(_ uuid: String, _ t: Teilung = .vier, _ st: Stufe = .wieHeute) -> Teilwahl {
        Teilwahl(uuid: uuid, form: t.form, stufe: st)
    }
    private func heimUndBuero() {
        g.setze(gruppe: [w(buero, .zwei)], zeit: t1519)
        g.setze(gruppe: [w(rechts, .drei, .mehr), w(links)], zeit: t1953)
    }

    func test_gruppe_schreibtAlleMitDerselbenZeit_mitgliederSortiert() {
        g.setze(gruppe: [w(rechts, .drei, .mehr), w(links)], zeit: t1953)
        XCTAssertEqual(g.aktiveGruppen.count, 1)
        let gr = g.aktiveGruppen[0]
        XCTAssertEqual(gr.mitglieder, [w(rechts, .drei, .mehr), w(links)].sorted { $0.uuid < $1.uuid })
        XCTAssertEqual(gr.zeit, t1953)
        XCTAssertEqual(gr.schluessel, "\(rechts)+\(links)")                 // D6… < FD… (sortiert nach uuid)
        XCTAssertEqual(g.eintrag(links)?.zeit, g.eintrag(rechts)?.zeit)
    }

    func test_gruppe_vollstaendigOnline_jeOrtDieRichtige() {
        heimUndBuero()
        XCTAssertEqual(g.aktiveGruppen.map(\.mitglieder.count), [2, 1])       // neueste zuerst
        XCTAssertEqual(g.faelligeGruppe(unter: [macbook, links, rechts])?.zeit, t1953)
        XCTAssertEqual(g.faelligeGruppe(unter: [macbook, links, rechts])?.mitglieder.map(\.uuid).sorted(),
                       [rechts, links].sorted())
        XCTAssertEqual(g.faelligeGruppe(unter: [macbook, buero])?.schluessel, buero)
        XCTAssertEqual(g.faelligeGruppe(unter: nil)?.zeit, t1953)             // ohne Filter: neueste überhaupt
    }

    func test_gruppe_mitgliedFehlt_keineGruppe() {
        heimUndBuero()
        XCTAssertNil(g.faelligeGruppe(unter: [macbook, links]))              // rechts fehlt — nie ein halber Start
        XCTAssertNil(g.faelligeGruppe(unter: [macbook]))
        XCTAssertNil(g.faelligeGruppe(unter: []))
    }

    func test_neueGruppe_machtNurAlteGruppeIhrerMitgliederInaktiv() {
        heimUndBuero()
        let t2000 = t1953.addingTimeInterval(420)
        g.setze(gruppe: [w(links, .zwei)], zeit: t2000)
        XCTAssertEqual(g.eintrag(links), GemerkteTeilung(teilung: .zwei, stufe: .wieHeute, aktiv: true, zeit: t2000))
        // rechts: inaktiv, Form/Stufe bleiben zur Ansicht, Zeit = neuer Zeitpunkt (wie `loesche`)
        XCTAssertEqual(g.eintrag(rechts), GemerkteTeilung(teilung: .drei, stufe: .mehr, aktiv: false, zeit: t2000))
        XCTAssertEqual(g.eintrag(buero)?.aktiv, true)                         // Büro-Gruppe bleibt
        XCTAssertEqual(g.eintrag(buero)?.zeit, t1519)
        XCTAssertEqual(g.aktiveGruppen.map(\.schluessel), [links, buero])
        XCTAssertNil(g.faelligeGruppe(unter: [macbook, rechts]))
    }

    func test_neueGruppe_einSchreibvorgang() {
        let name = suite + "-zaehler"
        let z = ZaehlDefaults(suiteName: name)!
        defer { z.removePersistentDomain(forName: name) }
        let h = Gedaechtnis(defaults: z)
        h.setze(gruppe: [w(buero, .zwei)], zeit: t1519)
        h.setze(gruppe: [w(rechts, .drei, .mehr), w(links)], zeit: t1953)
        z.schreibvorgaenge = 0
        h.setze(gruppe: [w(links, .zwei), w(buero)], zeit: t1953.addingTimeInterval(60))
        XCTAssertEqual(z.schreibvorgaenge, 1)
        XCTAssertEqual(h.aktiveGruppen.map(\.schluessel), ["\(buero)+\(links)"])   // Heim- und Büro-Gruppe abgelöst
        XCTAssertEqual(h.eintrag(rechts)?.aktiv, false)
        z.schreibvorgaenge = 0
        h.loescheGruppen(von: [buero])
        XCTAssertEqual(z.schreibvorgaenge, 1)
        h.loescheGruppen(von: [buero])                                         // nichts aktiv: kein Schreiben
        XCTAssertEqual(z.schreibvorgaenge, 1)
    }

    func test_setzeGruppe_ungueltigeEingabenSchreibenNichts() {
        let kaputt = Teilwahl(uuid: links, form: Teilform([.init(zwoelftel: 12, bereiche: 1)]), stufe: .wieHeute)
        g.setze(gruppe: [])
        g.setze(gruppe: [w(""), w(rechts)])
        g.setze(gruppe: [w(links), w(links, .zwei)])
        g.setze(gruppe: [kaputt, w(rechts)])
        XCTAssertNil(defaults.dictionary(forKey: Gedaechtnis.Schluessel.eintraege))
        // Auch eine bestehende Gruppe bleibt dabei unangetastet.
        heimUndBuero()
        let vorher = g.eintraege
        g.setze(gruppe: [kaputt, w(rechts)], zeit: t1953.addingTimeInterval(60))
        XCTAssertEqual(g.eintraege, vorher)
    }

    func test_loeschenMitLauf_ganzeGruppe() {
        heimUndBuero()
        let t = t1953.addingTimeInterval(600)
        XCTAssertEqual(g.loescheGruppen(von: [links], zeit: t), [links, rechts].sorted())
        XCTAssertEqual(g.eintrag(links)?.aktiv, false)
        XCTAssertEqual(g.eintrag(rechts)?.aktiv, false)
        XCTAssertEqual(g.eintrag(rechts)?.zeit, t)
        XCTAssertEqual(g.eintrag(rechts)?.teilung, .drei)
        XCTAssertEqual(g.eintrag(buero)?.aktiv, true)
        XCTAssertEqual(g.loescheGruppen(von: [links, "unbekannt"], zeit: t), [])   // nichts mehr aktiv: nichts
    }

    func test_loeschenOhneLauf_vollstaendigeGruppeSonstNeuesteUeberhaupt() {
        heimUndBuero()
        // Büro online: die Büro-Gruppe, obwohl die Heim-Gruppe neuer ist
        XCTAssertEqual(g.loescheFaelligeGruppe(unter: [macbook, buero]), [buero])
        XCTAssertEqual(g.eintrag(links)?.aktiv, true)
        // Nur MacBook online (keine Gruppe vollständig) → die neueste überhaupt
        heimUndBuero()
        XCTAssertEqual(g.loescheFaelligeGruppe(unter: [macbook]), [links, rechts].sorted())
        XCTAssertEqual(g.eintrag(buero)?.aktiv, true)
        XCTAssertEqual(g.loescheFaelligeGruppe(unter: [macbook]), [buero])
        XCTAssertEqual(g.loescheFaelligeGruppe(unter: [macbook]), [])           // nichts aktiv
        XCTAssertFalse(g.gibtAktiven)
    }

    // MARK: Ein geteilter Monitor fehlt (plaene/monitor-faellt-weg.md)

    func test_rueckkehr_ganzeGruppeSonstDieVorhandenen() {
        g.setze(gruppe: [w(buero, .zwei)], zeit: t1519)
        g.setze(gruppe: [w(macbook, .zwei), w(links), w(rechts, .drei, .mehr)], zeit: t1953)
        let ganz = g.rueckkehr(unter: [macbook, links, rechts])
        XCTAssertEqual(ganz?.gruppe, g.aktiveGruppen[0])
        XCTAssertEqual(ganz?.ganz, true)
        let teil = g.rueckkehr(unter: [links, rechts])
        XCTAssertEqual(teil?.gruppe, GemerkteGruppe(mitglieder: [w(links), w(rechts, .drei, .mehr)], zeit: t1953))
        XCTAssertEqual(teil?.ganz, false)
        XCTAssertNil(g.rueckkehr(unter: ["FREMD"]))
        XCTAssertNil(g.rueckkehr(unter: []))
        // Eine ganze Gruppe geht einer neueren vor, von der nur ein Teil da ist.
        XCTAssertEqual(g.rueckkehr(unter: [macbook, buero])?.gruppe.schluessel, buero)
        XCTAssertEqual(g.rueckkehr(unter: [macbook, buero])?.ganz, true)
    }

    func test_istTeil_undMehrDa() {
        let alle = [w(macbook, .zwei), w(links), w(rechts, .drei, .mehr)]
        g.setze(gruppe: alle, zeit: t1953)
        let studios = [w(links), w(rechts, .drei, .mehr)]
        XCTAssertTrue(g.istTeil(studios))
        XCTAssertFalse(g.istTeil(alle))
        XCTAssertFalse(g.istTeil([w(links), w(buero)]))
        XCTAssertTrue(g.mehrDa(als: studios, unter: [macbook, links, rechts]))
        XCTAssertFalse(g.mehrDa(als: studios, unter: [links, rechts]))
        XCTAssertFalse(g.mehrDa(als: studios, unter: [links, rechts, "FREMD"]))
        XCTAssertFalse(g.mehrDa(als: alle, unter: [macbook, links, rechts]))
        g.pausiert = true
        XCTAssertFalse(g.mehrDa(als: studios, unter: [macbook, links, rechts]))
        g.pausiert = false
        g.loescheGruppen(von: [links])
        XCTAssertFalse(g.istTeil(studios))
        XCTAssertFalse(g.mehrDa(als: studios, unter: [macbook, links, rechts]))
    }

    /// „Teilung beenden“, während Monitore fehlen: vergisst die ganze Gruppe, auch vor einer neueren, von der niemand da ist.
    func test_loeschenOhneLauf_teilgruppeVergisstDieGanze() {
        g.setze(gruppe: [w(macbook, .zwei), w(links), w(rechts)], zeit: t1519)
        g.setze(gruppe: [w(buero, .zwei)], zeit: t1953)
        XCTAssertEqual(g.loescheFaelligeGruppe(unter: [links]), [macbook, links, rechts].sorted())
        XCTAssertEqual(g.eintrag(buero)?.aktiv, true)
    }

    func test_altEinzeleintraege_jeEineGruppeAusEinem() {
        g.setze(uuid: links, teilung: .vier, stufe: .mehr, zeit: Date(timeIntervalSince1970: 100))
        g.setze(uuid: rechts, teilung: .zwei, stufe: .wieHeute, zeit: Date(timeIntervalSince1970: 200))
        XCTAssertEqual(g.aktiveGruppen.map(\.schluessel), [rechts, links])
        XCTAssertEqual(g.aktiveGruppen.map(\.mitglieder.count), [1, 1])
        // Löschen mit Lauf trifft nur den eigenen Eintrag
        XCTAssertEqual(g.loescheGruppen(von: [links]), [links])
        XCTAssertEqual(g.eintrag(rechts)?.aktiv, true)
    }

    func test_einMonitor_faelligeGruppeWieAktiverEintrag() {
        // Einzeleinträge wie Teil C heute; Gleichstand der Zeit (A, B je 200) → größere uuid gewinnt, wie `aktiverEintrag`.
        g.setze(uuid: "A", teilung: .zwei, stufe: .wieHeute, zeit: Date(timeIntervalSince1970: 200))
        g.setze(uuid: "B", teilung: .vier, stufe: .mehr, zeit: Date(timeIntervalSince1970: 300))
        g.setze(uuid: "C", teilung: .drei, stufe: .wieHeute, zeit: Date(timeIntervalSince1970: 100))
        g.setze(uuid: "D", teilung: .drei, stufe: .wieHeute, zeit: Date(timeIntervalSince1970: 400))
        g.loesche(uuid: "D", zeit: Date(timeIntervalSince1970: 500))
        for online in [nil, ["A", "C"], ["C"], ["D"], [], ["A", "B", "C", "D"]] as [[String]?] {
            let alt = g.aktiverEintrag(unter: online)
            let neu = g.faelligeGruppe(unter: online)
            XCTAssertEqual(neu?.schluessel, alt?.uuid, "online \(String(describing: online))")
            XCTAssertEqual(neu?.mitglieder.first, alt.map { Teilwahl(uuid: $0.uuid, form: $0.eintrag.form, stufe: $0.eintrag.stufe) })
            XCTAssertEqual(neu?.zeit, alt?.eintrag.zeit)
        }
    }

    func test_einMonitor_gleichstandDerZeit_groessererSchluessel() {
        // Zwei Einzeleinträge mit exakt gleicher Zeit sind eine Gruppe; ein dritter, jüngerer Einzeleintrag ist eine eigene.
        let t = Date(timeIntervalSince1970: 200)
        g.setze(uuid: "A", teilung: .zwei, stufe: .wieHeute, zeit: t)
        g.setze(uuid: "B", teilung: .zwei, stufe: .wieHeute, zeit: t)
        XCTAssertEqual(g.aktiveGruppen.map(\.schluessel), ["A+B"])
        g.setze(uuid: "C", teilung: .zwei, stufe: .wieHeute, zeit: Date(timeIntervalSince1970: 100))
        g.setze(uuid: "D", teilung: .zwei, stufe: .wieHeute, zeit: Date(timeIntervalSince1970: 100))
        XCTAssertEqual(g.faelligeGruppe(unter: ["C", "D"])?.schluessel, "C+D")
        XCTAssertEqual(g.faelligeGruppe(unter: ["C"]), nil)
    }

    func test_setzeGruppeMitEinemMitglied_gleicheWerteWieSetzeUUID() {
        let andere = UserDefaults(suiteName: suite + "-vergleich")!
        defer { andere.removePersistentDomain(forName: suite + "-vergleich") }
        let h = Gedaechtnis(defaults: andere)
        let frei = Teilform([.init(zwoelftel: 4, bereiche: 1), .init(zwoelftel: 8, bereiche: 3)])
        for x in [g!, h] {           // gleicher Vorlauf: ein anderer Eintrag und ein alter eigener
            x.setze(uuid: rechts, teilung: .zwei, stufe: .wieHeute, zeit: Date(timeIntervalSince1970: 100))
            x.setze(uuid: links, teilung: .vier, stufe: .mehr, zeit: Date(timeIntervalSince1970: 50))
        }
        let t = Date(timeIntervalSince1970: 300.25)
        g.setze(uuid: links, form: frei, stufe: .nochMehr, zeit: t)
        h.setze(gruppe: [Teilwahl(uuid: links, form: frei, stufe: .nochMehr)], zeit: t)
        XCTAssertEqual(defaults.dictionary(forKey: Gedaechtnis.Schluessel.eintraege) as NSDictionary?,
                       andere.dictionary(forKey: Gedaechtnis.Schluessel.eintraege) as NSDictionary?)
        g.setze(uuid: buero, teilung: .vier, stufe: .wieHeute, zeit: t)
        h.setze(gruppe: [w(buero)], zeit: t)
        XCTAssertEqual(defaults.dictionary(forKey: Gedaechtnis.Schluessel.eintraege) as NSDictionary?,
                       andere.dictionary(forKey: Gedaechtnis.Schluessel.eintraege) as NSDictionary?)
    }
}

/// Zählt die Schreibvorgänge (`set(_:forKey:)`), um „ein Schreibvorgang“ zu prüfen.
private final class ZaehlDefaults: UserDefaults, @unchecked Sendable {
    var schreibvorgaenge = 0
    override func set(_ value: Any?, forKey defaultName: String) {
        schreibvorgaenge += 1
        super.set(value, forKey: defaultName)
    }
}
