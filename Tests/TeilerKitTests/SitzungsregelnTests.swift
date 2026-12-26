import XCTest
@testable import TeilerKit

/// Reine Regeln der Sitzung auf Teilform (Ausbau Teil R): Startwahl, Platzprüfung, Übernahme, Protokolltexte.
final class SitzungsregelnTests: XCTestCase {
    private func m(_ uuid: String, x: CGFloat, w: CGFloat = 2880, h: CGFloat = 1620, id: UInt32, haupt: Bool = false,
                   eingebaut: Bool = false) -> Monitor {
        Monitor(id: id, uuid: uuid, name: "", rahmen: CGRect(x: x, y: 0, width: w, height: h), faktor: 2,
                istHaupt: haupt, istEingebaut: eingebaut, istGespiegelt: false, bildrate: 60)
    }
    private lazy var studioL = m("L", x: -2880, id: 2)
    private lazy var macbook = m("MB", x: 0, w: 1512, h: 982, id: 1, haupt: true, eingebaut: true)
    private lazy var studioR = m("R", x: 1512, id: 3)
    private lazy var alle = [studioL, studioR, macbook]

    private func s(_ z: Int, _ b: Int) -> Teilform.Spalte { Teilform.Spalte(zwoelftel: z, bereiche: b) }
    private var neun: Teilform { Teilform([s(4, 3), s(4, 3), s(4, 3)]) }
    private var frei: Teilform { Teilform([s(4, 1), s(8, 3)]) }

    private func rechnung(_ f: Teilform, _ st: Stufe, _ mon: Monitor) -> Aufteilungsfehler? {
        do {
            _ = try berechneAufteilung(monitor: mon, form: f, stufe: st, andere: alle.filter { $0.id != mon.id })
            return nil
        } catch { return error as? Aufteilungsfehler ?? .zuKlein }
    }

    private func platz(_ eintraege: [(Monitor, Teilform?, Stufe)]) -> Platz {
        Platz(monitore: eintraege.map { Platz.Eintrag(uuid: $0.0.uuid, rahmen: $0.0.rahmen, form: $0.1, stufe: $0.2) },
              zeit: Date(timeIntervalSince1970: 1))
    }

    // MARK: Startwahl

    func test_startwahl_keinerOhneForm() {
        XCTAssertEqual(Startwahl.waehle(formen: [:], monitore: alle), .keiner)
    }

    func test_startwahl_formNichtAngeschlossenerMonitorZaehltNicht() {
        XCTAssertEqual(Startwahl.waehle(formen: ["BUERO": Teilung.vier.form], monitore: alle), .keiner)
        XCTAssertEqual(Startwahl.waehle(formen: ["BUERO": Teilung.vier.form, "R": frei], monitore: alle),
                       .einer(uuid: "R", form: frei))
    }

    func test_startwahl_einerMitVorlageUndFreierForm() {
        XCTAssertEqual(Startwahl.waehle(formen: ["L": Teilung.dreiGrossRechts.form], monitore: alle),
                       .einer(uuid: "L", form: Teilung.dreiGrossRechts.form))
        XCTAssertEqual(Startwahl.waehle(formen: ["R": frei], monitore: alle), .einer(uuid: "R", form: frei))
    }

    func test_startwahl_ungueltigeFormZaehltNicht() {
        let kaputt = Teilform([s(12, 1)])                 // nur ein Bereich
        XCTAssertEqual(Startwahl.waehle(formen: ["L": kaputt], monitore: alle), .keiner)
    }

    func test_startwahl_mehrereUndZuViele() {
        XCTAssertEqual(Startwahl.waehle(formen: ["L": Teilung.zwei.form, "R": Teilung.vier.form], monitore: alle), .mehrere)
        XCTAssertEqual(Startwahl.waehle(formen: ["L": neun, "R": Teilung.vier.form], monitore: alle), .zuVieleBereiche)
    }

    // MARK: Platzprüfung

    func test_platz_vorlageUndFreieFormPassen() {
        let p = platz([(studioL, nil, .wieHeute), (studioR, frei, .mehr), (macbook, nil, .wieHeute)])
        XCTAssertNil(pruefePlatz(p, monitore: alle, mehrereMonitore: false, pruefe: rechnung))
        let v = platz([(studioL, Teilung.vier.form, .wieHeute), (studioR, nil, .wieHeute), (macbook, nil, .wieHeute)])
        XCTAssertNil(pruefePlatz(v, monitore: alle, mehrereMonitore: false, pruefe: rechnung))
    }

    func test_platz_ganzUngeteiltIstGueltig() {
        let p = platz([(studioL, nil, .wieHeute), (studioR, nil, .mehr)])
        XCTAssertNil(pruefePlatz(p, monitore: alle, mehrereMonitore: false, pruefe: rechnung))
    }

    func test_platz_ungueltigeForm() {
        let p = platz([(studioL, Teilform([s(6, 1), s(5, 1)]), .wieHeute)])   // 11 Zwölftel
        XCTAssertEqual(pruefePlatz(p, monitore: alle, mehrereMonitore: false, pruefe: rechnung), .ungueltigeForm)
    }

    func test_platz_monitorFehlt() {
        let p = platz([(studioL, Teilung.zwei.form, .wieHeute), (m("BUERO", x: 5000, id: 9), nil, .wieHeute)])
        XCTAssertEqual(pruefePlatz(p, monitore: alle, mehrereMonitore: false, pruefe: rechnung), .monitorFehlt)
    }

    func test_platz_mehrereGeteiltNurMitAbschnitt2() {
        let p = platz([(studioL, Teilung.zwei.form, .wieHeute), (studioR, Teilung.vier.form, .wieHeute)])
        XCTAssertEqual(pruefePlatz(p, monitore: alle, mehrereMonitore: false, pruefe: rechnung), .mehrereGeteilt)
        XCTAssertNil(pruefePlatz(p, monitore: alle, mehrereMonitore: true, pruefe: rechnung))
    }

    func test_platz_zuVieleBereiche() {
        let p = platz([(studioL, neun, .wieHeute), (studioR, Teilung.vier.form, .wieHeute)])
        XCTAssertEqual(pruefePlatz(p, monitore: alle, mehrereMonitore: true, pruefe: rechnung), .zuVieleBereiche)
    }

    func test_platz_rechnungSagtNein_vorhandenerFehler() {
        // 9 Bereiche auf dem MacBook-Bildschirm sind zu klein; Stufe an Faktor 1 geht nicht.
        let p = platz([(macbook, neun, .wieHeute)])
        XCTAssertEqual(pruefePlatz(p, monitore: alle, mehrereMonitore: false, pruefe: rechnung), .aufteilung(.zuKlein))
        var einfach = studioL
        einfach.faktor = 1
        let q = platz([(einfach, Teilung.zwei.form, .mehr)])
        XCTAssertEqual(pruefePlatz(q, monitore: [einfach], mehrereMonitore: false, pruefe: rechnung), .aufteilung(.stufeNurRetina))
    }

    func test_platz_pruefeBekommtGenauFormStufeUndMonitor() {
        var gesehen: [(Teilform, Stufe, String)] = []
        let p = platz([(studioR, frei, .nochMehr), (studioL, nil, .mehr)])
        _ = pruefePlatz(p, monitore: alle, mehrereMonitore: false) { f, st, mon in gesehen.append((f, st, mon.uuid)); return nil }
        XCTAssertEqual(gesehen.count, 1)
        XCTAssertEqual(gesehen.first?.0, frei)
        XCTAssertEqual(gesehen.first?.1, .nochMehr)
        XCTAssertEqual(gesehen.first?.2, "R")
    }

    // MARK: Übernahme der alten Einstellung

    func test_uebernahme() {
        XCTAssertEqual(Einstellungsuebernahme.formen(uuid: nil, teilungRoh: 4), [:])
        XCTAssertEqual(Einstellungsuebernahme.formen(uuid: "", teilungRoh: 4), [:])
        XCTAssertEqual(Einstellungsuebernahme.formen(uuid: "L", teilungRoh: 31), ["L": Teilung.dreiGrossLinks.form])
        XCTAssertEqual(Einstellungsuebernahme.formen(uuid: "L", teilungRoh: 0), ["L": Teilung.zwei.form])   // fehlt → zwei
        for t in Teilung.allCases {
            XCTAssertEqual(Einstellungsuebernahme.formen(uuid: "L", teilungRoh: t.rawValue), ["L": t.form])
        }
        XCTAssertEqual(Einstellungsuebernahme.stufen(uuid: "L", stufeRoh: nil), [:])
        XCTAssertEqual(Einstellungsuebernahme.stufen(uuid: "L", stufeRoh: 7), [:])
        XCTAssertEqual(Einstellungsuebernahme.stufen(uuid: "L", stufeRoh: -1), ["L": .groesser])
        XCTAssertEqual(Einstellungsuebernahme.stufen(uuid: nil, stufeRoh: 2), [:])
    }

    // MARK: Protokolltexte

    func test_protokolltexte_vorlagenWieBisher() {
        XCTAssertEqual(Teilung.vier.form.beschreibung, "vier")
        XCTAssertEqual(Teilung.dreiGrossLinks.form.beschreibung, "dreiGrossLinks")
        XCTAssertEqual(Teilung.vier.form.protokollWert, "Teilung 4")
        XCTAssertEqual(Teilung.dreiGrossRechts.form.protokollWert, "Teilung 32")
        XCTAssertEqual(frei.beschreibung, "Form 4/1,8/3")
        XCTAssertEqual(frei.protokollWert, "Form 4/1,8/3")
    }

    // MARK: Startfristen nach Zahl der Bereiche (Nachbesserung FS)

    func test_startfristen_bisVierGleich() {
        for n in 2...4 {
            XCTAssertEqual(Startfristen.bereit(bereiche: n), 10)
            XCTAssertEqual(Startfristen.sichtbar(bereiche: n), 2)
            XCTAssertEqual(Startfristen.nachBereit(bereiche: n), 12)
            XCTAssertEqual(Startfristen.behalten(bereiche: n), 34)
        }
    }

    func test_aufbauPause_einzelnAbFuenf() {
        XCTAssertEqual(Startfristen.einzelnAb, 5)
        for n in 1...4 { XCTAssertEqual(Startfristen.aufbauPause(bereiche: n), 0, "n = \(n)") }
        for n in 5...12 { XCTAssertEqual(Startfristen.aufbauPause(bereiche: n), 0.5, "n = \(n)") }
    }

    func test_abbauPause_einzelnAbDrei() {
        XCTAssertEqual(Startfristen.einzelnAbbauAb, 3)
        for n in 1...2 { XCTAssertEqual(Startfristen.abbauPause(bereiche: n), 0, "n = \(n)") }
        for n in 3...12 { XCTAssertEqual(Startfristen.abbauPause(bereiche: n), 1.0, "n = \(n)") }
    }

    /// 1 s lesen + 2 s je möglicher Verschiebung (2 je Nebenmonitor + 1).
    func test_bereit_mitUmzug() {
        XCTAssertEqual(Startfristen.bereit(bereiche: 4, nebenmonitore: 0), 13)
        XCTAssertEqual(Startfristen.bereit(bereiche: 4, nebenmonitore: 1), 17)
        XCTAssertEqual(Startfristen.bereit(bereiche: 7, nebenmonitore: 2), 17.5 + 11)
    }

    func test_bereit_mitPausenNurZwischenBereichen() {
        XCTAssertEqual(Startfristen.bereit(bereiche: 4), 10)
        XCTAssertEqual(Startfristen.bereit(bereiche: 5), 13.5)
        XCTAssertEqual(Startfristen.bereit(bereiche: 8), 19.5)
        XCTAssertEqual(Startfristen.bereit(bereiche: 9), 21.5)
        XCTAssertEqual(Startfristen.bereit(bereiche: 12), 27.5)
    }

    func test_abbauStaffel_beiJederBereichszahl() {
        XCTAssertEqual([2, 4, 7, 12].map(Startfristen.abbauStaffel(bereiche:)), [10, 18, 30, 50])
        // schlimmster gemessener Fall: 11,2 s bis zum Setzen, dazu 0,8 s Prüfen, 1 s Tausch, 1 s Netz für die Vollbilder
        XCTAssertGreaterThan(Startfristen.umstellenBeimAbbau, 11.2 + 0.8 + 1 + 1)
        XCTAssertEqual(Startfristen.abbauWartenApp(bereiche: 4), 35)
        // gemessen 10.12.2026, 12 Bereiche „nacheinander“ mit 1,0 s Pause: 18,5 s von der ersten Freigabe bis zum letzten Verschwinden
        XCTAssertGreaterThan(Startfristen.abbauStaffel(bereiche: 12), 18.5 * 2)
    }

    func test_ausgangslage_wachstMitBereichen() {
        XCTAssertEqual(Startfristen.ausgangslage(bereiche: 2), 5)
        XCTAssertEqual(Startfristen.ausgangslage(bereiche: 6), 9)
        XCTAssertEqual(Startfristen.ausgangslage(bereiche: 9), 12)
        XCTAssertEqual(Startfristen.ausgangslage(bereiche: 12), 15)
        // gemessen 10.12.2026, alter Abbau beim Prozess-Ende: 9 Bereiche ~9 s bis alle weg — die Frist muss darüber liegen
        XCTAssertGreaterThan(Startfristen.ausgangslage(bereiche: 9), 9)
        XCTAssertGreaterThanOrEqual(Startfristen.ausgangslage(bereiche: 1), 3)   // nie kürzer als bisher
    }

    func test_startfristen_gestaffeltMitGemessenemAbstand() {
        // gemessen: Anlegen 8 Bereiche 6,2 s, 12 Bereiche 9,9 s; dazu (n − 1) Pausen zu 0,5 s (einzeln ab 5 Bereichen)
        XCTAssertEqual(Startfristen.bereit(bereiche: 8), 19.5)
        XCTAssertEqual(Startfristen.bereit(bereiche: 12), 27.5)
        XCTAssertGreaterThan(Startfristen.bereit(bereiche: 8), 6.2 + 3.5)
        XCTAssertGreaterThan(Startfristen.bereit(bereiche: 12), 9.9 + 5.5)
        XCTAssertEqual(Startfristen.sichtbar(bereiche: 9), 4.5)
        XCTAssertEqual(Startfristen.sichtbar(bereiche: 12), 6)
        XCTAssertEqual(Startfristen.nachBereit(bereiche: 12), 20)
        XCTAssertEqual(Startfristen.behalten(bereiche: 12), 42)
        for n in 1...Teilform.hoechstensGesamt {
            // App-Teil des Starts umfasst das Warten auf NSScreen; der Halter wartet länger als App-Start + 15 s Rückfrage;
            // der Halter nimmt nur bereit ≤ 120 s und behalten ≤ 600 s an.
            XCTAssertGreaterThanOrEqual(Startfristen.nachBereit(bereiche: n) - Startfristen.sichtbar(bereiche: n), 6)
            XCTAssertGreaterThan(Startfristen.behalten(bereiche: n), Startfristen.nachBereit(bereiche: n) + 15)
            XCTAssertLessThanOrEqual(Startfristen.bereit(bereiche: n), 120)
            XCTAssertLessThanOrEqual(Startfristen.behalten(bereiche: n), 600)
        }
    }

    // MARK: Platz und Monitorset, laufender Platz

    func test_platz_monitorsetGleichDemDerMonitore() {
        let p = platz([(studioR, neun, .wieHeute), (macbook, nil, .mehr), (studioL, nil, .wieHeute)])
        XCTAssertEqual(p.monitorset, Monitorset(monitore: alle))
        XCTAssertNotEqual(p.monitorset, Monitorset(monitore: [studioR, macbook]))
        XCTAssertNotEqual(platz([(studioR, neun, .wieHeute)]).monitorset, Monitorset(monitore: alle))
    }

    func test_laufenderPlatz_gleicheFormUndStufe() {
        let a = platz([(studioL, nil, .wieHeute), (studioR, neun, .wieHeute), (macbook, nil, .mehr)])
        let b = platz([(studioL, nil, .wieHeute), (studioR, frei, .mehr), (macbook, nil, .wieHeute)])
        let liste: [Platz?] = [nil, a, b, nil, nil]
        XCTAssertEqual(laufenderPlatz(liste, uuid: "R", form: neun, stufe: .wieHeute), 1)
        XCTAssertEqual(laufenderPlatz(liste, uuid: "R", form: frei, stufe: .mehr), 2)
        XCTAssertNil(laufenderPlatz(liste, uuid: "R", form: frei, stufe: .wieHeute))   // andere Stufe
        XCTAssertNil(laufenderPlatz(liste, uuid: "L", form: neun, stufe: .wieHeute))   // anderer Monitor
        XCTAssertNil(laufenderPlatz(liste, uuid: "R", form: Teilung.vier.form, stufe: .wieHeute))
        XCTAssertNil(laufenderPlatz([nil, nil], uuid: "R", form: neun, stufe: .wieHeute))
    }

    func test_laufenderPlatz_zweiGeteilteOderKeinerZaehlenNicht() {
        let zwei = platz([(studioL, neun, .wieHeute), (studioR, neun, .wieHeute), (macbook, nil, .wieHeute)])
        let keiner = platz([(studioL, nil, .wieHeute), (studioR, nil, .wieHeute), (macbook, nil, .wieHeute)])
        XCTAssertNil(laufenderPlatz([zwei, keiner], uuid: "R", form: neun, stufe: .wieHeute))
    }

    // MARK: Teil B — Gesamtstart, laufender Platz (Wahl), Platzprüfung mit Gesamtrechnung

    private func tw(_ mon: Monitor, _ f: Teilform, _ st: Stufe = .wieHeute) -> Teilwahl {
        Teilwahl(uuid: mon.uuid, form: f, stufe: st)
    }

    func test_gesamtstart_keinerOhneFormOderNurNichtAngeschlossene() {
        XCTAssertEqual(Gesamtstart.waehle(formen: [:], stufen: [:], monitore: alle), .keiner)
        XCTAssertEqual(Gesamtstart.waehle(formen: ["BUERO": Teilung.vier.form], stufen: ["BUERO": .mehr], monitore: alle),
                       .keiner)
        XCTAssertEqual(Gesamtstart.waehle(formen: ["L": Teilform([s(12, 1)])], stufen: [:], monitore: alle), .keiner)
    }

    func test_gesamtstart_mehrereSortiertNachLage_fehlendeStufeWieHeute() {
        // R liegt rechts vom MacBook, L links: Reihenfolge L, MB, R; fehlende Stufe → .wieHeute; Büro offline zählt nicht.
        let wahl = Gesamtstart.waehle(formen: ["R": frei, "L": Teilung.zwei.form, "MB": Teilung.zwei.form,
                                               "BUERO": Teilung.vier.form],
                                      stufen: ["R": .mehr, "BUERO": .mehr], monitore: alle)
        XCTAssertEqual(wahl, .teile([tw(studioL, Teilung.zwei.form), tw(macbook, Teilung.zwei.form), tw(studioR, frei, .mehr)]))
        XCTAssertEqual(Gesamtstart.waehle(formen: ["R": frei], stufen: [:], monitore: alle), .teile([tw(studioR, frei)]))
    }

    func test_gesamtstart_gleicheLage_dannOben_dannUUID() {
        var oben = m("OBEN", x: 0, id: 7)
        oben.rahmen.origin.y = -1620
        let b = m("B", x: 5000, id: 8), a = m("A", x: 5000, id: 9)     // gleiche Lage → nach uuid
        let z = Teilung.zwei.form                                       // 4 × 2 = 8 Bereiche
        let wahl = Gesamtstart.waehle(formen: ["MB": z, "OBEN": z, "B": z, "A": z], stufen: [:],
                                      monitore: [macbook, oben, b, a])
        XCTAssertEqual(wahl, .teile([tw(oben, z), tw(macbook, z), tw(a, z), tw(b, z)]))
    }

    func test_gesamtstart_grenzeZwoelf() {
        XCTAssertEqual(Gesamtstart.waehle(formen: ["L": neun, "R": Teilung.vier.form], stufen: [:], monitore: alle),
                       .zuVieleBereiche)
        // 9 + 3 = 12 geht noch
        let ergebnis = Gesamtstart.waehle(formen: ["L": neun, "R": Teilung.drei.form], stufen: [:], monitore: alle)
        XCTAssertEqual(ergebnis, .teile([tw(studioL, neun), tw(studioR, Teilung.drei.form)]))
    }

    func test_laufenderPlatzWahl_mehrereMonitoreAlsMenge() {
        let a = platz([(studioL, neun, .wieHeute), (studioR, Teilung.drei.form, .mehr), (macbook, nil, .mehr)])
        let b = platz([(studioL, nil, .wieHeute), (studioR, frei, .mehr), (macbook, nil, .wieHeute)])
        let liste: [Platz?] = [nil, a, b, nil, nil]
        // Reihenfolge der Wahl egal; ungeteilter MacBook-Eintrag (auch mit Stufe) zählt nicht
        XCTAssertEqual(laufenderPlatz(liste, wahl: [tw(studioR, Teilung.drei.form, .mehr), tw(studioL, neun)]), 1)
        XCTAssertEqual(laufenderPlatz(liste, wahl: [tw(studioR, frei, .mehr)]), 2)
        XCTAssertNil(laufenderPlatz(liste, wahl: [tw(studioL, neun)]))                                  // Teilmenge
        XCTAssertNil(laufenderPlatz(liste, wahl: [tw(studioR, Teilung.drei.form), tw(studioL, neun)]))  // andere Stufe
        XCTAssertNil(laufenderPlatz(liste, wahl: [tw(studioR, Teilung.drei.form, .mehr), tw(studioL, neun),
                                                  tw(macbook, Teilung.zwei.form)]))                     // Obermenge
        XCTAssertNil(laufenderPlatz(liste, wahl: []))
        XCTAssertNil(laufenderPlatz([nil, nil], wahl: [tw(studioR, frei, .mehr)]))
    }

    func test_laufenderPlatzWahl_einMonitorWieAlteForm() {
        let a = platz([(studioL, nil, .wieHeute), (studioR, neun, .wieHeute), (macbook, nil, .mehr)])
        let b = platz([(studioL, nil, .wieHeute), (studioR, frei, .mehr), (macbook, nil, .wieHeute)])
        let zwei = platz([(studioL, neun, .wieHeute), (studioR, neun, .wieHeute)])
        let liste: [Platz?] = [nil, a, b, zwei, nil]
        for (uuid, f, st) in [("R", neun, Stufe.wieHeute), ("R", frei, .mehr), ("R", frei, .wieHeute), ("L", neun, .wieHeute)] {
            XCTAssertEqual(laufenderPlatz(liste, wahl: [Teilwahl(uuid: uuid, form: f, stufe: st)]),
                           laufenderPlatz(liste, uuid: uuid, form: f, stufe: st), "\(uuid) \(f.kurz) \(st)")
        }
        XCTAssertEqual(laufenderPlatz(liste, wahl: [tw(studioL, neun), tw(studioR, neun)]), 3)
    }

    func test_platzGesamt_mehrereGeteiltErlaubt_einAufrufSortiert() {
        var aufrufe: [[Teilwahl]] = []
        let p = platz([(studioR, frei, .mehr), (macbook, nil, .nochMehr), (studioL, Teilung.zwei.form, .wieHeute)])
        XCTAssertNil(pruefePlatz(p, monitore: alle) { aufrufe.append($0); return nil })
        XCTAssertEqual(aufrufe, [[tw(studioL, Teilung.zwei.form), tw(studioR, frei, .mehr)]])
    }

    func test_platzGesamt_fehlerDerGesamtrechnung() {
        let p = platz([(studioL, Teilung.zwei.form, .wieHeute), (studioR, Teilung.vier.form, .wieHeute)])
        XCTAssertEqual(pruefePlatz(p, monitore: alle) { _ in .zuKlein }, .aufteilung(.zuKlein))
    }

    func test_platzGesamt_reihenfolgeDerPruefungen_ohneGesamtrechnung() {
        var aufgerufen = false
        let gesamt: ([Teilwahl]) -> Aufteilungsfehler? = { _ in aufgerufen = true; return .zuKlein }
        // ganz ungeteilt: gültig, keine Gesamtrechnung
        XCTAssertNil(pruefePlatz(platz([(studioL, nil, .wieHeute), (studioR, nil, .mehr)]), monitore: alle, gesamt: gesamt))
        // ungültige Form vor fehlendem Monitor
        let kaputt = platz([(studioL, Teilform([s(6, 1), s(5, 1)]), .wieHeute), (m("BUERO", x: 5000, id: 9), nil, .wieHeute)])
        XCTAssertEqual(pruefePlatz(kaputt, monitore: alle, gesamt: gesamt), .ungueltigeForm)
        // fehlender Monitor vor Anzahl
        let fehlt = platz([(studioL, neun, .wieHeute), (studioR, Teilung.vier.form, .wieHeute), (m("BUERO", x: 5000, id: 9), nil, .wieHeute)])
        XCTAssertEqual(pruefePlatz(fehlt, monitore: alle, gesamt: gesamt), .monitorFehlt)
        // Anzahl vor Gesamtrechnung
        let viele = platz([(studioL, neun, .wieHeute), (studioR, Teilung.vier.form, .wieHeute)])
        XCTAssertEqual(pruefePlatz(viele, monitore: alle, gesamt: gesamt), .zuVieleBereiche)
        XCTAssertFalse(aufgerufen)
    }
}
