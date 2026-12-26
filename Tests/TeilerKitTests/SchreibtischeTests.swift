import CoreGraphics
import XCTest
@testable import TeilerKit

/// Umzug der Schreibtische (plaene/ohne-warnseite.md H). Modell wie gemessen (24.12.2026, 6 von 6 Wechseln): Beim
/// Rollenwechsel tauschen alter und neuer Hauptbildschirm den ganzen Schreibtisch-Satz, alle anderen bleiben.
final class SchreibtischeTests: XCTestCase {
    // MacBook 1, Studio 2 (Bereiche 11–14, klein klein klein groß), Studio 3 (Bereiche 21–23).
    private let studio2 = Schreibtische.Teil(monitor: 2, bereiche: [11, 12, 13, 14], hauptBereich: 13)
    private let studio3 = Schreibtische.Teil(monitor: 3, bereiche: [21, 22, 23], hauptBereich: 23)
    private let rahmen: [UInt32: CGRect] = [
        1: CGRect(x: 0, y: 0, width: 1512, height: 982),
        2: CGRect(x: -5000, y: -3000, width: 2880, height: 1620), 3: CGRect(x: 5000, y: -3000, width: 2880, height: 1620),
        11: CGRect(x: -2880, y: -1620, width: 960, height: 810), 12: CGRect(x: -1920, y: -1620, width: 960, height: 810),
        13: CGRect(x: -2880, y: -810, width: 960, height: 810), 14: CGRect(x: -960, y: -1620, width: 960, height: 1620),
        21: CGRect(x: 0, y: -1620, width: 1920, height: 1620), 22: CGRect(x: 1920, y: -1620, width: 960, height: 810),
        23: CGRect(x: 1920, y: -810, width: 960, height: 810),
    ]

    private func normal(_ id: UInt64, _ fenster: [UInt32] = []) -> Schreibtisch {
        Schreibtisch(id: id, istVollbild: false, istSichtbar: true, fenster: fenster)
    }
    private func voll(_ id: UInt64, _ fenster: [UInt32]) -> Schreibtisch {
        Schreibtisch(id: id, istVollbild: true, istSichtbar: false, fenster: fenster)
    }
    /// Alle Bereiche leer (Schreibtisch-Nummer = 1000 + ID), echte Bildschirme mit je einem Fenster.
    private func lage(_ anders: Schreibtischlage = [:]) -> Schreibtischlage {
        var l: Schreibtischlage = [1: [normal(6, [60])], 2: [normal(9, [90])], 3: [normal(10, [100])]]
        for b in studio2.bereiche + studio3.bereiche { l[b] = [normal(1000 + UInt64(b))] }
        return l.merging(anders) { $1 }
    }
    /// Das Modell: den Weg abgehen und bei jedem Wechsel tauschen.
    private func gehe(_ weg: [UInt32], ab start: UInt32, _ lage: Schreibtischlage) -> Schreibtischlage {
        var (l, haupt) = (lage, start)
        for ziel in weg { l = Schreibtische.getauscht(l, haupt, ziel); haupt = ziel }
        return l
    }

    // MARK: Leerer Bereich

    func test_leererBereich_heutigerWennLeer_sonstGroessterLeerer() {
        func wahl(_ l: Schreibtischlage, bevorzugt: UInt32?, ausser: Set<UInt32> = []) -> UInt32? {
            Schreibtische.leererBereich(studio2, lage: l, rahmen: rahmen, bevorzugt: bevorzugt, ausser: ausser)
        }
        XCTAssertEqual(wahl(lage(), bevorzugt: 13), 13)                         // für E: der heutige
        XCTAssertEqual(wahl(lage(), bevorzugt: nil), 14)                        // für den Umzug: sofort der größte
        XCTAssertEqual(wahl(lage([13: [normal(1, [5])]]), bevorzugt: 13), 14)   // heutiger belegt
        XCTAssertEqual(wahl(lage([14: [normal(1, [5])]]), bevorzugt: nil), 11)  // gleich groß: kleinste Nummer
        XCTAssertEqual(wahl(lage(), bevorzugt: nil, ausser: [14]), 11)
    }

    func test_leererBereich_keinerLeer() {
        let belegt: Schreibtischlage = [11: [normal(1, [1])], 12: [normal(2, [2])], 13: [normal(3, [3])],
                                        14: [normal(4), voll(5, [4])]]
        XCTAssertEqual(Schreibtische.leererBereich(studio2, lage: lage(belegt), rahmen: rahmen, bevorzugt: 13), 11)
        var alleVoll = lage()
        for b in studio2.bereiche { alleVoll[b] = [normal(1), voll(2, [3])] }
        XCTAssertNil(Schreibtische.leererBereich(studio2, lage: alleVoll, rahmen: rahmen, bevorzugt: 13))
        // Nicht in der Liste = unbekannt, nie „leer“.
        XCTAssertNil(Schreibtische.leererBereich(studio2, lage: [1: [normal(6)]], rahmen: rahmen, bevorzugt: 13))
    }

    // MARK: Weg und Endlage

    func test_rollenweg() {
        XCTAssertEqual(Schreibtische.rollenweg(start: 1, faelle: [], ende: 1), [])
        XCTAssertEqual(Schreibtische.rollenweg(start: 2, faelle: [], ende: 13), [13])
        XCTAssertEqual(Schreibtische.rollenweg(start: 1, faelle: [.init(monitor: 2, ziel: 14)], ende: 1), [14, 2, 1])
        XCTAssertEqual(Schreibtische.rollenweg(start: 1, faelle: [.init(monitor: 2, ziel: 14), .init(monitor: 3, ziel: 21)], ende: 1),
                       [14, 2, 21, 3, 1])
    }

    func test_verschoben_allesUmDenselbenBetrag() {
        for haupt in rahmen.keys {
            let neu = Schreibtische.verschoben(rahmen, haupt: haupt)!
            XCTAssertEqual(neu[haupt]!.origin, .zero)
            for (id, r) in neu {
                XCTAssertEqual(r.size, rahmen[id]!.size)
                XCTAssertEqual(r.minX - rahmen[id]!.minX, -rahmen[haupt]!.minX)
                XCTAssertEqual(r.minY - rahmen[id]!.minY, -rahmen[haupt]!.minY)
            }
        }
        XCTAssertEqual(Schreibtische.verschoben(rahmen, haupt: 1), rahmen)
        XCTAssertNil(Schreibtische.verschoben(rahmen, haupt: 99))
    }

    // MARK: Tausch nachgerechnet

    /// H0 ungeteilt (MacBook), Vollbild auf einem und auf zwei geteilten Monitoren.
    func test_tausch_h0Ungeteilt() {
        for zwei in [false, true] {
            let start = lage([1: [normal(6, [60]), voll(7, [70])], 2: [normal(9, [90]), voll(26, [260])],
                              3: zwei ? [normal(10, [100]), voll(30, [300]), normal(31)] : [normal(10, [100])]])
            let p = Schreibtische.plane(lage: start, start: 1, planHaupt: 1, teile: [studio2, studio3], rahmen: rahmen)
            XCTAssertEqual(p.ende, 1)
            XCTAssertEqual(p.weg, zwei ? [14, 2, 21, 3, 1] : [14, 2, 1])
            let ende = gehe(p.weg, ab: 1, start)
            XCTAssertEqual(ende[1], start[1], "H0 unverändert")
            XCTAssertEqual(ende[14], start[2])
            XCTAssertTrue(Schreibtische.istLeer(ende[2]))
            XCTAssertEqual(zwei ? ende[21] : ende[3], start[3])
            if zwei { XCTAssertTrue(Schreibtische.istLeer(ende[3])) }
            XCTAssertEqual(Schreibtische.umgezogen(p.faelle, vorher: start, nachher: ende), zwei ? [2, 3] : [2])
            XCTAssertEqual(Schreibtische.vollbilder(ende, auf: [2, 3]), 0)
            XCTAssertEqual(Set(ende.values.flatMap { $0.map(\.id) }), Set(start.values.flatMap { $0.map(\.id) }))
        }
    }

    /// H0 geteilt (Studio 2 ist Hauptbildschirm): sein Satz landet im künftigen Hauptbereich, auch ohne Umzugsfall.
    func test_tausch_h0Geteilt() {
        for (vollbildAuf3, belegt13) in [(false, false), (true, false), (true, true)] {
            var start = lage([2: [normal(9, [90]), voll(26, [260])]])
            if vollbildAuf3 { start[3] = [normal(10, [100]), voll(30, [300])] }
            if belegt13 { start[13] = [normal(1013), voll(40, [400])] }
            let p = Schreibtische.plane(lage: start, start: 2, planHaupt: 13, teile: [studio2, studio3], rahmen: rahmen)
            let e: UInt32 = belegt13 ? 14 : 13
            XCTAssertEqual(p.ende, e)
            XCTAssertEqual(p.weg, vollbildAuf3 ? [21, 3, e] : [e])
            let ende = gehe(p.weg, ab: 2, start)
            XCTAssertEqual(ende[e], start[2])
            XCTAssertTrue(Schreibtische.istLeer(ende[2]))
            XCTAssertEqual(ende[1], start[1])
            if vollbildAuf3 { XCTAssertEqual(ende[21], start[3]); XCTAssertTrue(Schreibtische.istLeer(ende[3])) }
            if belegt13 { XCTAssertEqual(ende[13], start[13], "heimgekehrtes Vollbild bleibt in seinem Bereich") }
        }
    }

    /// H0 geteilt, dazu zwei weitere geteilte Monitore mit Vollbild (zwei Umzugsfälle).
    func test_tausch_h0Geteilt_zweiFaelle() {
        let macbook = Schreibtische.Teil(monitor: 1, bereiche: [31, 32], hauptBereich: 31)
        var r = rahmen
        r[31] = CGRect(x: 0, y: 0, width: 756, height: 982); r[32] = CGRect(x: 756, y: 0, width: 756, height: 982)
        let start = lage([1: [normal(6), voll(7, [70])], 2: [normal(9), voll(26, [260])], 3: [normal(10), voll(30, [300])],
                          31: [normal(1031)], 32: [normal(1032)]])
        let p = Schreibtische.plane(lage: start, start: 1, planHaupt: 31, teile: [macbook, studio2, studio3], rahmen: r)
        XCTAssertEqual(p.weg, [14, 2, 21, 3, 31])
        let ende = gehe(p.weg, ab: 1, start)
        XCTAssertEqual([ende[31], ende[14], ende[21]], [start[1], start[2], start[3]])
        for park: UInt32 in [1, 2, 3] { XCTAssertTrue(Schreibtische.istLeer(ende[park])) }
    }

    /// macOS gab die Rolle schon beim Anlegen einem Bereich (12.12.2026): mit und ohne Tausch landet alles im Bereich.
    func test_startSchonAufEinemBereich() {
        let vorher = lage([2: [normal(9, [90]), voll(26, [260])]])
        // mit Tausch: der Satz liegt schon auf 11, der heutige Hauptbereich 13 ist leer
        let getauscht = Schreibtische.getauscht(vorher, 2, 11)
        let p = Schreibtische.plane(lage: getauscht, start: 11, planHaupt: 13, teile: [studio2], rahmen: rahmen)
        XCTAssertEqual(p.weg, [13])
        XCTAssertEqual(gehe(p.weg, ab: 11, getauscht)[13], vorher[2])
        // schon auf dem heutigen Hauptbereich: nichts zu tun
        let amZiel = Schreibtische.getauscht(vorher, 2, 13)
        XCTAssertEqual(Schreibtische.plane(lage: amZiel, start: 13, planHaupt: 13, teile: [studio2], rahmen: rahmen).weg, [])
        // ohne Tausch: der Park ist ein Umzugsfall, sein Ziel nie der künftige Hauptbereich
        let q = Schreibtische.plane(lage: vorher, start: 13, planHaupt: 13, teile: [studio2], rahmen: rahmen)
        XCTAssertEqual(q.weg, [14, 2, 13])
        XCTAssertEqual(gehe(q.weg, ab: 13, vorher)[14], vorher[2])
    }

    func test_keinPlatz_bleibtBeimHeutigen() {
        var start = lage([3: [normal(10), voll(30, [300])]])
        for b in studio2.bereiche + studio3.bereiche { start[b] = [normal(1000 + UInt64(b)), voll(2000 + UInt64(b), [b])] }
        let p = Schreibtische.plane(lage: start, start: 2, planHaupt: 13, teile: [studio2, studio3], rahmen: rahmen)
        XCTAssertEqual(p.ende, 13)
        XCTAssertEqual(p.faelle, [])
        XCTAssertEqual(Schreibtische.vollbilder(gehe(p.weg, ab: 2, start), auf: [2, 3]), 2)
    }

    // MARK: Rückkehr: Vollbild in seinen früheren Bereich

    /// 24.12.2026, 22:28:35, Rückkehr nach dem Ruhezustand: Das linke Vollbild (6914) lag vorher in Bereich 1 (53) und kam in Bereich 2.
    private func ruhezustand(vollbildBereich: UInt32?) -> (lage: Schreibtischlage, teile: [Schreibtische.Teil], rahmen: [UInt32: CGRect]) {
        ([1: [normal(6, [6918, 5562, 68])], 2: [normal(399, [6916, 6915, 5777]), voll(381, [6917])], 5: [voll(376, [6914]), normal(402)],
          53: [normal(405, [6913, 6912, 2780])], 54: [normal(407)], 55: [normal(410)], 56: [normal(414, [5516, 138])]],
         [.init(monitor: 1, bereiche: [55, 56], hauptBereich: 55),
          .init(monitor: 5, bereiche: [53, 54], hauptBereich: 53, vollbildBereich: vollbildBereich)],
         [1: CGRect(x: 2016, y: 1309, width: 1512, height: 982), 2: CGRect(x: 166, y: -1620, width: 2880, height: 1620),
          5: CGRect(x: -5285, y: -3060, width: 2880, height: 1620), 53: CGRect(x: -2405, y: -1440, width: 1707, height: 1440),
          54: CGRect(x: -698, y: -1440, width: 853, height: 1440), 55: CGRect(x: 0, y: 0, width: 1344, height: 1309),
          56: CGRect(x: 1344, y: 0, width: 672, height: 1309)])
    }

    func test_rueckkehr_vollbildInSeinenBereich() {
        let ohne = ruhezustand(vollbildBereich: nil)
        XCTAssertEqual(Schreibtische.plane(lage: ohne.lage, start: 1, planHaupt: 55, teile: ohne.teile, rahmen: ohne.rahmen).weg, [54, 5, 55],
                       "ohne Buch wie gemessen: der leere Nachbar")
        let mit = ruhezustand(vollbildBereich: 53)
        let p = Schreibtische.plane(lage: mit.lage, start: 1, planHaupt: 55, teile: mit.teile, rahmen: mit.rahmen)
        XCTAssertEqual(p.weg, [53, 5, 55])
        let ende = gehe(p.weg, ab: 1, mit.lage)
        XCTAssertEqual(ende[53], mit.lage[5])
        XCTAssertEqual(ende[55], mit.lage[1])
        XCTAssertEqual(ende[2], mit.lage[2])
        XCTAssertEqual(Schreibtische.vollbilder(ende, auf: [1, 5]), 0)
        XCTAssertEqual(ende[1], mit.lage[53], "seine Fenster liegen im Park vorn, dort stellt sie das Buch zurück")
    }

    func test_rueckkehr_vollbildbereichNurWennErGeht() {
        func ziel(_ wunsch: UInt32, start: UInt32 = 1, _ anders: Schreibtischlage = [:]) -> UInt32? {
            let r = ruhezustand(vollbildBereich: wunsch)
            return Schreibtische.plane(lage: r.lage.merging(anders) { $1 }, start: start, planHaupt: 55, teile: r.teile, rahmen: r.rahmen)
                .faelle.first { $0.monitor == 5 }?.ziel
        }
        XCTAssertEqual(ziel(53), 53)
        XCTAssertEqual(ziel(53, [53: [normal(405), voll(9, [1])]]), 54, "dort ist schon ein Vollbild heimgekehrt")
        XCTAssertEqual(ziel(53, [53: []]), 54, "ohne Auskunft nicht")
        XCTAssertEqual(ziel(53, [53: [normal(405), normal(406, [8])]]), 54, "Fenster eines verdeckten Schreibtischs holte niemand vom Park")
        XCTAssertEqual(ziel(53, start: 53), 54, "macOS gab ihm schon die Hauptrolle")
        XCTAssertEqual(ziel(56), 54, "Bereich eines anderen Monitors")
        XCTAssertEqual(ziel(53, [5: [normal(376), normal(402)]]), 54, "kein Vollbild mehr da: niemanden stören")
    }

    // MARK: Schwarze Unterlage der Bildschirmfreigabe (plaene/schwarzer-kasten.md)

    /// Rahmen aus dem Mitschnitt vom 25.12.2026: 16413 = Vollbild, 16456 = Unterlage, 16382 = gewöhnliches Fenster derselben App.
    private func freigabe(vollbildAuf: UInt32, vollbild: CGRect, unterlage: CGRect, unterlagePid: Int32 = 500)
        -> (lage: Schreibtischlage, fenster: [Schreibtische.Fensterzeile]) {
        ([1: [normal(6)], 2: [normal(680)], 5: [normal(689, [16382, 16456])], 106: [normal(703)]]
            .merging([vollbildAuf: [normal(700), voll(694, [16413])]]) { $0 + $1 },
         [.init(nummer: 16382, pid: 500, ebene: 0, rahmen: CGRect(x: -560, y: -1041, width: 715, height: 487)),
          .init(nummer: 16413, pid: 500, ebene: 0, rahmen: vollbild),
          .init(nummer: 16456, pid: unterlagePid, ebene: -1, rahmen: unterlage)])
    }
    private let echte: [UInt32: CGRect] = [1: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                           2: CGRect(x: 166, y: -1620, width: 2880, height: 1620),
                                           5: CGRect(x: -2725, y: -1620, width: 2880, height: 1620)]
    private var geteilt: [UInt32: CGRect] {
        echte.merging([5: CGRect(x: -5285, y: -3060, width: 2880, height: 1620), 106: CGRect(x: -2405, y: -1440, width: 1707, height: 1440),
                       107: CGRect(x: -698, y: -1440, width: 853, height: 1440)]) { $1 }
    }

    func test_versetzteUnterlagen_passend() {
        // 16:16:01, vor dem Teilen: Vollbild verdeckt, Unterlage auf dem gewöhnlichen Schreibtisch desselben Monitors
        let f = freigabe(vollbildAuf: 5, vollbild: CGRect(x: -2245, y: -1410, width: 1920, height: 1200), unterlage: echte[5]!)
        XCTAssertEqual(Schreibtische.versetzteUnterlagen(f.lage, fenster: f.fenster, rahmen: echte), [])
        // bis 2 Punkte Abweichung gilt sie als passend
        let knapp = freigabe(vollbildAuf: 5, vollbild: .zero, unterlage: echte[5]!.offsetBy(dx: 2, dy: -2))
        XCTAssertEqual(Schreibtische.versetzteUnterlagen(knapp.lage, fenster: knapp.fenster, rahmen: echte), [])
    }

    func test_versetzteUnterlagen_nachDemTeilenUndNachDemBeenden() {
        // 16:16:41: Vollbild in Bereich 1, Unterlage in alter Größe daneben
        let auf = freigabe(vollbildAuf: 106, vollbild: CGRect(x: -2405, y: -1254, width: 1707, height: 1068),
                           unterlage: CGRect(x: -1925, y: -2228, width: 2880, height: 1620))
        XCTAssertEqual(Schreibtische.versetzteUnterlagen(auf.lage, fenster: auf.fenster, rahmen: geteilt), [16456])
        // 16:20:00: Vollbild auf dem MacBook, Unterlage auf dem rechten Studio
        let ab = freigabe(vollbildAuf: 1, vollbild: CGRect(x: 0, y: 35, width: 1512, height: 945),
                          unterlage: CGRect(x: 2346, y: -444, width: 2880, height: 1620))
        XCTAssertEqual(Schreibtische.versetzteUnterlagen(ab.lage, fenster: ab.fenster, rahmen: echte), [16456])
        // Sie deckt einen anderen Bildschirm genau ab, dort liegt aber kein Vollbild der App.
        let fremd = freigabe(vollbildAuf: 1, vollbild: CGRect(x: 0, y: 35, width: 1512, height: 945), unterlage: echte[2]!)
        XCTAssertEqual(Schreibtische.versetzteUnterlagen(fremd.lage, fenster: fremd.fenster, rahmen: echte), [16456])
    }

    /// Bei verdecktem Vollbild liegt die Unterlage unsichtbar auf einem anderen Schreibtisch: Sie stört niemanden.
    func test_versetzteUnterlagen_nurSichtbare() {
        var f = freigabe(vollbildAuf: 1, vollbild: CGRect(x: 0, y: 35, width: 1512, height: 945),
                         unterlage: CGRect(x: 2346, y: -444, width: 2880, height: 1620))
        XCTAssertEqual(Schreibtische.versetzteUnterlagen(f.lage, fenster: f.fenster, rahmen: echte), [16456])
        f.fenster[2].sichtbar = false
        XCTAssertEqual(Schreibtische.versetzteUnterlagen(f.lage, fenster: f.fenster, rahmen: echte), [])
        // Ob das Vollbild selbst zu sehen ist, ändert nichts.
        f.fenster[1].sichtbar = false; f.fenster[2].sichtbar = true
        XCTAssertEqual(Schreibtische.versetzteUnterlagen(f.lage, fenster: f.fenster, rahmen: echte), [16456])
    }

    func test_versetzteUnterlagen_nurMitVollbildDerselbenApp() {
        let versetzt = CGRect(x: 2346, y: -444, width: 2880, height: 1620)
        let andere = freigabe(vollbildAuf: 1, vollbild: CGRect(x: 0, y: 35, width: 1512, height: 945), unterlage: versetzt, unterlagePid: 501)
        XCTAssertEqual(Schreibtische.versetzteUnterlagen(andere.lage, fenster: andere.fenster, rahmen: echte), [])
        var ohne = freigabe(vollbildAuf: 1, vollbild: .zero, unterlage: versetzt)
        ohne.lage[1] = [normal(6, [16413])]
        XCTAssertEqual(Schreibtische.versetzteUnterlagen(ohne.lage, fenster: ohne.fenster, rahmen: echte), [])
    }

    /// Rahmen aus der Abnahme 6 (26.12.2026, 09:37–09:38): beide Studios geteilt, zwei Vollbilder auf Bereich 1 (ID 52), er wischt.
    func test_beimWischen_nurDaheimZaehlt() {
        let rahmen: [UInt32: CGRect] = [1: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                        52: CGRect(x: -2405, y: -1440, width: 1707, height: 1440), 53: CGRect(x: -698, y: -1440, width: 853, height: 1440),
                                        54: CGRect(x: 166, y: -1440, width: 853, height: 1440), 55: CGRect(x: 1019, y: -1440, width: 1707, height: 1440)]
        func satz(_ id: UInt64, _ fenster: [UInt32] = [], voll: Bool = false) -> Schreibtisch {
            Schreibtisch(id: id, istVollbild: voll, istSichtbar: !voll, fenster: fenster)
        }
        let orte = Schreibtische.fensterorte([1: [satz(6, [99, 7]), satz(479, [12059], voll: true)],
                                                     52: [satz(500), satz(489, [105, 7], voll: true), satz(472, [12035, 12033, 7], voll: true)],
                                                     54: [satz(506, [148])]])
        XCTAssertEqual(orte, [99: .init(schirme: [1]), 12059: .init(schirme: [1], vollbild: true), 105: .init(schirme: [52], vollbild: true),
                              12035: .init(schirme: [52], vollbild: true), 12033: .init(schirme: [52], vollbild: true),
                              7: .init(schirme: [1, 52], vollbild: true), 148: .init(schirme: [54])], "7 liegt auf allen Schreibtischen")
        func daheim(_ x: CGFloat) -> Bool {      // Bildschirmfreigabe: kleiner als der Bereich, darum half die Größe nicht
            let r = CGRect(x: x, y: -1254, width: 1707, height: 1068)
            return Schreibtische.istDaheim(mitte: CGPoint(x: r.midX, y: r.midY), schirme: orte[12033]!.schirme, rahmen: rahmen)
        }
        XCTAssertTrue(daheim(-2405), "in Ruhe")
        XCTAssertTrue(daheim(-2404), "fast zur Ruhe gekommen")
        for x: CGFloat in [-1187, -707, -635, 44, 707, 1059] { XCTAssertFalse(daheim(x), "beim Wischen, x \(x)") }
        // Gewöhnliches Fenster in Bereich 3, gemessen beim Wischen auf dem ungeteilten Studio (x −607): Mitte über Bereich 2.
        XCTAssertFalse(Schreibtische.istDaheim(mitte: CGPoint(x: -607 + 853 / 2, y: -700), schirme: orte[148]!.schirme, rahmen: rahmen))
        let mitte = CGPoint(x: 600, y: -700)
        XCTAssertTrue(Schreibtische.istDaheim(mitte: mitte, schirme: [52, 54], rahmen: rahmen), "liegt auf allen Schreibtischen")
        XCTAssertTrue(Schreibtische.istDaheim(mitte: mitte, schirme: [99], rahmen: rahmen), "Rahmen unbekannt: wie bisher")
    }
}
