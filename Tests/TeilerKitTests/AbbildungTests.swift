import XCTest
import CoreGraphics
@testable import TeilerKit

/// Tests zu `Abbildung` — die Aufteilungen sind von Hand aus den Werten des Auftrags 0a zusammengesetzt
/// (`berechneAufteilung` wird hier bewusst nicht benutzt).
final class AbbildungTests: XCTestCase {

    // MARK: Bausteine

    private func mon(_ id: UInt32, _ x: CGFloat, _ y: CGFloat, _ b: CGFloat, _ h: CGFloat, haupt: Bool = false) -> Monitor {
        Monitor(id: id, uuid: "u\(id)", name: "", rahmen: CGRect(x: x, y: y, width: b, height: h), faktor: 2,
                istHaupt: haupt, istEingebaut: false, istGespiegelt: false, bildrate: 60)
    }

    private let macbook = CGRect(x: 0, y: 0, width: 1512, height: 982)
    private let links = CGRect(x: -2725, y: -1620, width: 2880, height: 1620)
    private let rechtsRahmen = CGRect(x: 166, y: -1620, width: 2880, height: 1620)

    private func kacheln(_ w: CGFloat, _ h: CGFloat) -> [CGRect] {
        [CGRect(x: 0, y: 0, width: w, height: h), CGRect(x: w, y: 0, width: w, height: h),
         CGRect(x: 0, y: h, width: w, height: h), CGRect(x: w, y: h, width: w, height: h)]
    }

    /// Vier Bereiche des Monitors „rechts“ — Rahmen aus den Ursprüngen (166/-origin) mit gegebener Bereichsgröße.
    private func vierRechts(stufe: Stufe, bereich: CGSize, blockOrigin: CGPoint, park: CGRect) -> Aufteilung {
        let k = kacheln(1440, 810)
        let o = blockOrigin
        let rahmen = [CGRect(x: o.x, y: o.y, width: bereich.width, height: bereich.height),
                      CGRect(x: o.x + bereich.width, y: o.y, width: bereich.width, height: bereich.height),
                      CGRect(x: o.x, y: o.y + bereich.height, width: bereich.width, height: bereich.height),
                      CGRect(x: o.x + bereich.width, y: o.y + bereich.height, width: bereich.width, height: bereich.height)]
        let bereiche = (0..<4).map {
            Bereich(nummer: $0 + 1, rahmen: rahmen[$0],
                    pixel: CGSize(width: bereich.width * 2, height: bereich.height * 2), kachel: k[$0])
        }
        return Aufteilung(
            monitor: mon(3, 166, -1620, 2880, 1620), teilung: .vier, stufe: stufe, bereiche: bereiche,
            block: CGRect(x: o.x, y: o.y, width: bereich.width * 2, height: bereich.height * 2), parkRahmen: park,
            kanten: [], andere: [Nachbar(id: 1, vorher: macbook, ursprung: macbook.origin),
                                 Nachbar(id: 4, vorher: links, ursprung: links.origin)],
            hauptBereich: nil)
    }

    /// A = rechts, vier, .amMeisten
    private var A: Aufteilung {
        vierRechts(stufe: .amMeisten, bereich: CGSize(width: 1920, height: 1080),
                   blockOrigin: CGPoint(x: 166, y: -2160), park: CGRect(x: 4004, y: -3780, width: 2880, height: 1620))
    }

    /// rechts, vier, .wieHeute
    private var heute: Aufteilung {
        vierRechts(stufe: .wieHeute, bereich: CGSize(width: 1440, height: 810),
                   blockOrigin: CGPoint(x: 166, y: -1620), park: CGRect(x: 3044, y: -3240, width: 2880, height: 1620))
    }

    /// test_haupt_allein, vier: 2560×1440, Hauptbildschirm, keine anderen.
    private var hauptAllein: Aufteilung {
        let k = kacheln(1280, 720)
        let rahmen = [CGRect(x: 0, y: -720, width: 1280, height: 720), CGRect(x: 1280, y: -720, width: 1280, height: 720),
                      CGRect(x: 0, y: 0, width: 1280, height: 720), CGRect(x: 1280, y: 0, width: 1280, height: 720)]
        let bereiche = (0..<4).map {
            Bereich(nummer: $0 + 1, rahmen: rahmen[$0], pixel: CGSize(width: 2560, height: 1440), kachel: k[$0])
        }
        return Aufteilung(monitor: mon(1, 0, 0, 2560, 1440, haupt: true), teilung: .vier, stufe: .wieHeute,
                          bereiche: bereiche, block: CGRect(x: 0, y: -720, width: 2560, height: 1440),
                          parkRahmen: CGRect(x: 2558, y: -2160, width: 2560, height: 1440),
                          kanten: [Kante(y: 0, xVon: 0, xBis: 2560)], andere: [], hauptBereich: 3)
    }

    /// test_haupt_macbook mit den Studios: MacBook (1512×982) als Hauptbildschirm, vier Bereiche 756×491.
    private var hauptMacbook: Aufteilung {
        let k = kacheln(756, 491)
        let rahmen = [CGRect(x: 0, y: -491, width: 756, height: 491), CGRect(x: 756, y: -491, width: 756, height: 491),
                      CGRect(x: 0, y: 0, width: 756, height: 491), CGRect(x: 756, y: 0, width: 756, height: 491)]
        let bereiche = (0..<4).map {
            Bereich(nummer: $0 + 1, rahmen: rahmen[$0], pixel: CGSize(width: 1512, height: 982), kachel: k[$0])
        }
        return Aufteilung(
            monitor: mon(1, 0, 0, 1512, 982, haupt: true), teilung: .vier, stufe: .wieHeute, bereiche: bereiche,
            block: CGRect(x: 0, y: -491, width: 1512, height: 982), parkRahmen: CGRect(x: 1510, y: 491, width: 1512, height: 982),
            kanten: [Kante(y: 0, xVon: 0, xBis: 1512)],
            andere: [Nachbar(id: 3, vorher: rechtsRahmen, ursprung: CGPoint(x: 166, y: -2111)),
                     Nachbar(id: 4, vorher: links, ursprung: CGPoint(x: -2725, y: -2111))],
            hauptBereich: 3)
    }

    /// rechts, groß links, .amMeisten (Lauf 1 der Abnahme): 1 = groß links 1918 × 2160, 2/3 = rechts oben/unten 1918 × 1080.
    private var grossLinks: Aufteilung {
        let rahmen = [CGRect(x: 166, y: -2160, width: 1918, height: 2160), CGRect(x: 2084, y: -2160, width: 1918, height: 1080),
                      CGRect(x: 2084, y: -1080, width: 1918, height: 1080)]
        let kacheln = [CGRect(x: 0, y: 0, width: 1440, height: 1620), CGRect(x: 1440, y: 0, width: 1440, height: 810),
                       CGRect(x: 1440, y: 810, width: 1440, height: 810)]
        let bereiche = (0..<3).map {
            Bereich(nummer: $0 + 1, rahmen: rahmen[$0],
                    pixel: CGSize(width: rahmen[$0].width * 2, height: rahmen[$0].height * 2), kachel: kacheln[$0])
        }
        return Aufteilung(
            monitor: mon(3, 166, -1620, 2880, 1620), teilung: .dreiGrossLinks, stufe: .amMeisten, bereiche: bereiche,
            block: CGRect(x: 166, y: -2160, width: 3836, height: 2160),
            parkRahmen: CGRect(x: 4002, y: -3780, width: 2880, height: 1620), kanten: [],
            andere: [Nachbar(id: 1, vorher: macbook, ursprung: macbook.origin),
                     Nachbar(id: 4, vorher: links, ursprung: links.origin)],
            hauptBereich: nil)
    }

    private func assertPunkt(_ p: CGPoint?, _ x: CGFloat, _ y: CGFloat, file: StaticString = #filePath, line: UInt = #line) {
        guard let p else { return XCTFail("nil statt (\(x),\(y))", file: file, line: line) }
        XCTAssertEqual(p.x, x, accuracy: 1e-9, file: file, line: line)
        XCTAssertEqual(p.y, y, accuracy: 1e-9, file: file, line: line)
    }

    private func assertRahmen(_ r: CGRect?, _ x: CGFloat, _ y: CGFloat, _ b: CGFloat, _ h: CGFloat,
                              file: StaticString = #filePath, line: UInt = #line) {
        guard let r else { return XCTFail("nil statt (\(x),\(y),\(b),\(h))", file: file, line: line) }
        XCTAssertEqual(r.origin.x, x, accuracy: 1e-9, file: file, line: line)
        XCTAssertEqual(r.origin.y, y, accuracy: 1e-9, file: file, line: line)
        XCTAssertEqual(r.size.width, b, accuracy: 1e-9, file: file, line: line)
        XCTAssertEqual(r.size.height, h, accuracy: 1e-9, file: file, line: line)
    }

    // MARK: Tests

    func test_neueWelt() {
        let a = Abbildung(A)
        assertPunkt(a.neueWelt(CGPoint(x: 166, y: -1620)), 166, -2160)
        assertPunkt(a.neueWelt(CGPoint(x: 1606, y: -810)), 2086, -1080)
        assertPunkt(a.neueWelt(CGPoint(x: 886, y: -1215)), 1126, -1620)
        assertPunkt(a.neueWelt(CGPoint(x: 500, y: 300)), 500, 300)   // auf dem MacBook
    }

    func test_aufMonitor() {
        let a = Abbildung(A)
        assertPunkt(a.aufMonitor(CGPoint(x: 1126, y: -1620)), 720, 405)
        assertPunkt(a.aufMonitor(CGPoint(x: 2086, y: -1080)), 1440, 810)
        XCTAssertNil(a.aufMonitor(CGPoint(x: 4005, y: -3000)))        // im Park
    }

    func test_massstab() {
        let m = Abbildung(A).massstab
        XCTAssertEqual(m.width, 0.75, accuracy: 1e-9)
        XCTAssertEqual(m.height, 0.75, accuracy: 1e-9)
    }

    func test_fensterNeu() {
        assertRahmen(Abbildung(A).fensterNeu(CGRect(x: 300, y: -1500, width: 800, height: 600)), 478, -1900, 800, 600)
    }

    func test_fensterAufPark() {
        assertRahmen(Abbildung(A).fensterAufPark(CGRect(x: 478, y: -1900, width: 800, height: 600)), 4138, -3660, 800, 600)
        // Mittelpunkt nicht im Block → nil
        XCTAssertNil(Abbildung(A).fensterAufPark(CGRect(x: 4005, y: -3000, width: 100, height: 100)))
    }

    func test_startAufPark() {
        assertRahmen(Abbildung(A).startAufPark(CGRect(x: 300, y: -1500, width: 800, height: 600)), 4138, -3660, 800, 600)
    }

    func test_wieHeute_gleich() {
        let a = Abbildung(heute)
        let block = heute.block
        for p in [CGPoint(x: 166, y: -1620), CGPoint(x: 1606, y: -810), CGPoint(x: 1000, y: -300), CGPoint(x: 3045, y: -1)] {
            assertPunkt(a.neueWelt(p), p.x, p.y)
            assertPunkt(a.aufMonitor(p), p.x - block.origin.x, p.y - block.origin.y)
        }
        XCTAssertEqual(a.massstab.width, 1, accuracy: 1e-9)
        XCTAssertEqual(a.massstab.height, 1, accuracy: 1e-9)
    }

    func test_dreiGross_tStoss() {
        let a = Abbildung(grossLinks)
        let sx: CGFloat = 1918 / 1440, sy: CGFloat = 2160 / 1620
        // Je ein Punkt in jedem Bereich (alte Welt, Monitor „rechts“ bei (166,-1620)).
        assertPunkt(a.neueWelt(CGPoint(x: 886, y: -810)), 166 + 720 * sx, -2160 + 810 * sy)        // 1 (groß)
        assertPunkt(a.neueWelt(CGPoint(x: 2326, y: -1215)), 2084 + 720 * sx, -2160 + 405 * sy)     // 2 (rechts oben)
        assertPunkt(a.neueWelt(CGPoint(x: 2326, y: -405)), 2084 + 720 * sx, -1080 + 405 * sy)      // 3 (rechts unten)
        // Knapp beidseits des T-Stoßes (Kachel x = 1440, y = 810): links → groß, rechts oben → 2, rechts unten → 3.
        assertPunkt(a.neueWelt(CGPoint(x: 1605.5, y: -810)), 166 + 1439.5 * sx, -1080)
        assertPunkt(a.neueWelt(CGPoint(x: 1606.5, y: -810.5)), 2084 + 0.5 * sx, -2160 + 809.5 * sy)
        assertPunkt(a.neueWelt(CGPoint(x: 1606.5, y: -809.5)), 2084 + 0.5 * sx, -1080 + 0.5 * sy)
        // Rückweg (neue Welt → Monitor) an denselben Stellen.
        assertPunkt(a.aufMonitor(CGPoint(x: 2083.5, y: -1080)), 1917.5 / sx, 1080 / sy)
        assertPunkt(a.aufMonitor(CGPoint(x: 2084.5, y: -1080.5)), 1440 + 0.5 / sx, 1079.5 / sy)
        assertPunkt(a.aufMonitor(CGPoint(x: 2084.5, y: -1079.5)), 1440 + 0.5 / sx, 810 + 0.5 / sy)
        XCTAssertNil(a.aufMonitor(CGPoint(x: 4002, y: -1080)))       // rechts außerhalb des Blocks
    }

    func test_haupt() {
        let a = Abbildung(hauptAllein)
        assertPunkt(a.neueWelt(CGPoint(x: 100, y: 100)), 100, -620)
        assertPunkt(a.neueWelt(CGPoint(x: 100, y: 800)), 100, 80)
        // MacBook als Hauptbildschirm, Studio „rechts“ rückt mit der Weltverschiebung
        assertPunkt(Abbildung(hauptMacbook).neueWelt(CGPoint(x: 1000, y: -800)), 1000, -1291)
    }
}

/// Park-Rückweg aus dem Zweig „fenster“ mit der Aufteilung der Sitzung vom 12.12.
final class FensterRechnungTests: XCTestCase {
    private func mon(_ id: UInt32, _ x: CGFloat, _ y: CGFloat, _ b: CGFloat, _ h: CGFloat, haupt: Bool = false) -> Monitor {
        Monitor(id: id, uuid: String(id), name: "", rahmen: CGRect(x: x, y: y, width: b, height: h), faktor: 2,
                istHaupt: haupt, istEingebaut: false, istGespiegelt: false, bildrate: 60)
    }
    private func r(_ x: CGFloat, _ y: CGFloat, _ b: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x, y: y, width: b, height: h) }

    private var zuhause: [Monitor] {
        [mon(1, 0, 0, 1512, 982, haupt: true), mon(4, -2725, -1620, 2880, 1620), mon(3, 166, -1620, 2880, 1620)]
    }
    private let form812 = Teilform([Teilform.Spalte(zwoelftel: 8, bereiche: 1), Teilform.Spalte(zwoelftel: 4, bereiche: 2)])

    private func gesamt(_ links: Stufe, _ rechts: Stufe) throws -> Gesamtaufteilung {
        try berechneGesamtaufteilung(monitore: zuhause, wahl: [
            Teilwahl(uuid: "4", form: form812, stufe: links), Teilwahl(uuid: "3", form: Teilung.vier.form, stufe: rechts)])
    }

    // Parkursprung (155, -3420), Fenstermitte (2076, -2340) → Kachelpunkt (1921, 1080).
    // Kachel 3 beginnt bei (1920, 810), ihr Rahmen bei (-912, -900). Die Faktoren
    // 1067/960 und 900/810 ergeben die Mitte (-910,888…, -600), abzüglich (959, 540).
    // g. fensterAusPark: M1-Fund ChatGPT auf dem Park links.
    func test_g_ausPark() throws {
        let g = try gesamt(.mehr, .groesser)
        let t = g.teile[0], a = Abbildung(t)
        let z = try XCTUnwrap(a.fensterAusPark(r(1117, -2880, 1918, 1080)))
        XCTAssertEqual(z.nummer, 3)
        XCTAssertEqual(z.rahmen.origin.x, -1869.8885416666667, accuracy: 1e-9)
        XCTAssertEqual(z.rahmen.origin.y, -1140, accuracy: 1e-9)
        XCTAssertEqual(z.rahmen.size, CGSize(width: 1918, height: 1080))
        XCTAssertNil(a.fensterAusPark(r(0, 0, 100, 100)))                          // Mitte auf keinem Park
        XCTAssertNil(a.fensterAusPark(r(t.parkRahmen.maxX - 50, t.parkRahmen.minY, 200, 100)))   // Mitte genau am rechten Rand (halboffen)
        let erwartet: [Int: CGRect] = [1: r(-2278.5, -1100, 600, 400), 2: r(-678.5, -1550, 600, 400), 3: r(-678.5, -650, 600, 400)]
        for b in t.bereiche {
            let f = r(t.parkRahmen.minX + b.kachel.midX - 300, t.parkRahmen.minY + b.kachel.midY - 200, 600, 400)
            let k = try XCTUnwrap(a.fensterAusPark(f))
            XCTAssertEqual(k.nummer, b.nummer)
            XCTAssertEqual(k.rahmen, erwartet[b.nummer])
        }
    }
}

extension AbbildungTests {
    func test_buchHinUndZurueckUeberDreiStufen() throws {
        let groesser = vierRechts(stufe: .groesser, bereich: CGSize(width: 1280, height: 720),
                                 blockOrigin: CGPoint(x: 166, y: -1440),
                                 park: CGRect(x: 2726, y: -3060, width: 2880, height: 1620))
        let mehr = vierRechts(stufe: .mehr, bereich: CGSize(width: 1600, height: 900),
                              blockOrigin: CGPoint(x: 166, y: -1800),
                              park: CGRect(x: 3366, y: -3420, width: 2880, height: 1620))

        // In Bereich 4 liegt die Mitte bei 1/4 der Breite und 1/2 der Höhe.
        // Kachel (1440, 810, 1440, 810) → (1800, 1215) in allen drei Stufen.
        // Rahmenmitten: (1966, -405), (1766, -360), (2166, -450).
        // Für die rohen Fenster davon je (300, 200) bzw. (900, 550) abziehen.
        // 1800 × 1100 übersteigt beide Maße jedes Bereichs und wird auf dessen Rahmen begrenzt.
        let faelle: [(Aufteilung, CGRect, CGRect, CGRect)] = [
            (heute, CGRect(x: 1666, y: -605, width: 600, height: 400),
             CGRect(x: 1066, y: -955, width: 1800, height: 1100), CGRect(x: 1606, y: -810, width: 1440, height: 810)),
            (groesser, CGRect(x: 1466, y: -560, width: 600, height: 400),
             CGRect(x: 866, y: -910, width: 1800, height: 1100), CGRect(x: 1446, y: -720, width: 1280, height: 720)),
            (mehr, CGRect(x: 1866, y: -650, width: 600, height: 400),
             CGRect(x: 1266, y: -1000, width: 1800, height: 1100), CGRect(x: 1766, y: -900, width: 1600, height: 900))
        ]

        for (aufteilung, passend, zuGross, erwartet) in faelle {
            let abbildung = Abbildung(aufteilung)
            let nutzflaeche = aufteilung.bereiche[3].rahmen
            for (fenster, eingepasst) in [(passend, passend), (zuGross, erwartet)] {
                let buchung = try XCTUnwrap(abbildung.buchpunkt(fenster: fenster))
                XCTAssertEqual(buchung.bereich, 4)
                assertPunkt(buchung.kachelpunkt, 1800, 1215)
                let ziel = try XCTUnwrap(abbildung.zielInBereich(kachelpunkt: buchung.kachelpunkt, groesse: fenster.size))
                XCTAssertEqual(ziel.bereich, 4)
                assertRahmen(ziel.rahmen, fenster.minX, fenster.minY, fenster.width, fenster.height)

                let begrenzt = zielRahmen(fenster: ziel.rahmen, nutzflaechen: [nutzflaeche])
                assertRahmen(begrenzt, eingepasst.minX, eingepasst.minY, eingepasst.width, eingepasst.height)
                XCTAssertTrue(nutzflaeche.contains(begrenzt))
            }
        }
    }

    func test_buchpunktUndBereichAnDenKanten() throws {
        let abbildung = Abbildung(heute)
        let groesse = CGSize(width: 20, height: 20)
        // Die Mitte (1606, -810) liegt an beiden inneren Kanten und gehört zu Bereich 4.
        let buchung = try XCTUnwrap(abbildung.buchpunkt(fenster: CGRect(x: 1596, y: -820, width: 20, height: 20)))
        XCTAssertEqual(buchung.bereich, 4)
        assertPunkt(buchung.kachelpunkt, 1440, 810)
        let ziel = try XCTUnwrap(abbildung.zielInBereich(kachelpunkt: CGPoint(x: 1440, y: 810), groesse: groesse))
        XCTAssertEqual(ziel.bereich, 4)
        assertRahmen(ziel.rahmen, 1596, -820, 20, 20)

        // Der rechte Rand x = 3046 bzw. Kachel-x = 2880 liegt außerhalb.
        XCTAssertNil(abbildung.buchpunkt(fenster: CGRect(x: 3036, y: -820, width: 20, height: 20)))
        XCTAssertNil(abbildung.zielInBereich(kachelpunkt: CGPoint(x: 2880, y: 810), groesse: groesse))
    }

    func test_buchpunktWirdInAndererFormNachStelleEingeordnet() throws {
        let buchung = try XCTUnwrap(Abbildung(heute).buchpunkt(fenster: CGRect(x: 1666, y: -605, width: 600, height: 400)))
        XCTAssertEqual(buchung.bereich, 4)
        assertPunkt(buchung.kachelpunkt, 1800, 1215)

        let bereiche = [
            Bereich(nummer: 6, rahmen: CGRect(x: 166, y: -1440, width: 1280, height: 1440),
                    pixel: CGSize(width: 2560, height: 2880), kachel: CGRect(x: 0, y: 0, width: 1440, height: 1620)),
            Bereich(nummer: 7, rahmen: CGRect(x: 1446, y: -1440, width: 1280, height: 1440),
                    pixel: CGSize(width: 2560, height: 2880), kachel: CGRect(x: 1440, y: 0, width: 1440, height: 1620))
        ]
        let zwei = Aufteilung(monitor: heute.monitor, teilung: .zwei, stufe: .groesser, bereiche: bereiche,
                              block: CGRect(x: 166, y: -1440, width: 2560, height: 1440), parkRahmen: heute.parkRahmen,
                              kanten: [], andere: [], hauptBereich: nil)
        // (1800, 1215) liegt in Kachel 7 bei (360, 1215) relativ zu ihrer Ecke.
        // × 8/9 → (320, 1080), plus (1446, -1440) → (1766, -360), abzüglich (300, 200).
        let ziel = try XCTUnwrap(Abbildung(zwei).zielInBereich(kachelpunkt: buchung.kachelpunkt,
                                                             groesse: CGSize(width: 600, height: 400)))
        XCTAssertEqual(ziel.bereich, 7)
        assertRahmen(ziel.rahmen, 1466, -560, 600, 400)
    }

    func test_zielAufMonitorBegrenztUebergroesseAufSichtbareKachel() {
        var aufteilung = heute
        aufteilung.bereiche[3].nummer = 8
        let ursprung = CGPoint(x: -500, y: 200)
        let sichtbar = CGRect(x: -500, y: 220, width: 2880, height: 1580)
        // Globale Nr. 8: Kachel (1440, 810, 1440, 810), frisch versetzt auf (940, 1010).
        // Sichtbar endet bei y = 1800 und kürzt die Kachel um 20 pt auf 790 pt Höhe.
        let flaeche = CGRect(x: 940, y: 1010, width: 1440, height: 790)
        let abbildung = Abbildung(aufteilung)
        let kachelpunkt = CGPoint(x: 1800, y: 1215)
        let gross = abbildung.zielAufMonitor(kachelpunkt: kachelpunkt, groesse: CGSize(width: 1800, height: 1000),
                                             bereich: 8, monitorUrsprung: ursprung, sichtbar: sichtbar)
        assertRahmen(gross, 940, 1010, 1440, 790)
        XCTAssertTrue(flaeche.contains(gross))
        XCTAssertTrue(sichtbar.contains(gross))

        // Passend: frischer Ursprung + Kachelpunkt = (1300, 1415), abzüglich (300, 200).
        let passend = abbildung.zielAufMonitor(kachelpunkt: kachelpunkt, groesse: CGSize(width: 600, height: 400),
                                               bereich: 8, monitorUrsprung: ursprung, sichtbar: sichtbar)
        assertRahmen(passend, 1000, 1215, 600, 400)
    }

    func test_zielAufMonitorFaelltBeiLeeremSchnittAufSichtbarZurueck() {
        let abbildung = Abbildung(heute)
        let ursprung = CGPoint(x: -500, y: 200)
        // Kachel 4 beginnt absolut bei y = 1010. Sichtbar endet bei y = 825 bzw. berührt sie bei y = 1010.
        // In beiden Fällen wird die rohe obere Kante y = 1215 auf sichtbar.maxY − 400 begrenzt.
        let faelle: [(CGRect, CGFloat)] = [
            (CGRect(x: -480, y: 225, width: 2820, height: 600), 425),
            (CGRect(x: -480, y: 225, width: 2820, height: 785), 610)
        ]
        for (sichtbar, y) in faelle {
            let ziel = abbildung.zielAufMonitor(kachelpunkt: CGPoint(x: 1800, y: 1215),
                                                groesse: CGSize(width: 600, height: 400),
                                                bereich: 4, monitorUrsprung: ursprung, sichtbar: sichtbar)
            assertRahmen(ziel, 1000, y, 600, 400)
            XCTAssertTrue(sichtbar.contains(ziel))
        }
    }

    func test_zielAufMonitorFaelltBeiUnbekannterNummerAufSichtbarZurueck() {
        let sichtbar = CGRect(x: -480, y: 225, width: 2820, height: 1575)
        // Nr. 99 fehlt. Rohe Ecke (1970, 200) aus Mitte (2270, 400).
        // Sichtbar erzwingt x ≤ 2340 − 600 = 1740 und y ≥ 225.
        let ziel = Abbildung(heute).zielAufMonitor(kachelpunkt: CGPoint(x: 2770, y: 200),
                                                   groesse: CGSize(width: 600, height: 400), bereich: 99,
                                                   monitorUrsprung: CGPoint(x: -500, y: 200), sichtbar: sichtbar)
        assertRahmen(ziel, 1740, 225, 600, 400)
        XCTAssertTrue(sichtbar.contains(ziel))
    }
}
