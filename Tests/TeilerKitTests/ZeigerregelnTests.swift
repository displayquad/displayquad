import XCTest
import CoreGraphics
@testable import TeilerKit

final class ZeigerregelnTests: XCTestCase {
    // Lage beim Nutzer: `test_vier_rechts` aus dem Auftragsblatt 0a (rechts geteilt, vier Bereiche, Stufe wie heute).
    // Die Aufteilung ist von Hand zusammengesetzt (berechneAufteilung gehört nicht zu diesem Schritt).
    static func mon(_ id: UInt32, _ x: CGFloat, _ y: CGFloat, _ b: CGFloat, _ h: CGFloat, haupt: Bool = false) -> Monitor {
        Monitor(id: id, uuid: "u\(id)", name: "", rahmen: CGRect(x: x, y: y, width: b, height: h), faktor: 2,
                istHaupt: haupt, istEingebaut: haupt, istGespiegelt: false, bildrate: 60)
    }

    static let aufteilung: Aufteilung = {
        let pixel = CGSize(width: 2880, height: 1620)
        let bereiche = [
            Bereich(nummer: 1, rahmen: CGRect(x: 166, y: -1620, width: 1440, height: 810), pixel: pixel,
                    kachel: CGRect(x: 0, y: 0, width: 1440, height: 810)),
            Bereich(nummer: 2, rahmen: CGRect(x: 1606, y: -1620, width: 1440, height: 810), pixel: pixel,
                    kachel: CGRect(x: 1440, y: 0, width: 1440, height: 810)),
            Bereich(nummer: 3, rahmen: CGRect(x: 166, y: -810, width: 1440, height: 810), pixel: pixel,
                    kachel: CGRect(x: 0, y: 810, width: 1440, height: 810)),
            Bereich(nummer: 4, rahmen: CGRect(x: 1606, y: -810, width: 1440, height: 810), pixel: pixel,
                    kachel: CGRect(x: 1440, y: 810, width: 1440, height: 810)),
        ]
        let macbook = mon(1, 0, 0, 1512, 982, haupt: true)
        let links = mon(4, -2725, -1620, 2880, 1620)
        let rechts = mon(3, 166, -1620, 2880, 1620)
        return Aufteilung(
            monitor: rechts, teilung: .vier, stufe: .wieHeute, bereiche: bereiche,
            block: CGRect(x: 166, y: -1620, width: 2880, height: 1620),
            parkRahmen: CGRect(x: 3044, y: -3240, width: 2880, height: 1620),
            kanten: [Kante(y: -810, xVon: 166, xBis: 3046),
                     Kante(y: 0, xVon: 166, xBis: 1512, nurAbwaerts: true)],
            andere: [Nachbar(id: 1, vorher: macbook.rahmen, ursprung: macbook.rahmen.origin),
                     Nachbar(id: 4, vorher: links.rahmen, ursprung: links.rahmen.origin)],
            hauptBereich: nil)
    }()

    static let takt: TimeInterval = 0.016

    func neu(schwelleAn: Bool = true) -> Zeigerregeln {
        var z = Zeigerregeln(aufteilung: Self.aufteilung, einstellung: SchwellenEinstellung(aktiv: true, weg: 120, ruhe: 0.5))
        z.schwelleAn = schwelleAn
        return z
    }

    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    // MARK: Zaun

    func test_zaun() {
        var z = neu()
        XCTAssertEqual(z.pruefe(vorher: p(3040, -1615), nachher: p(3045, -1625), zeit: 1), .setzen(p(3040, -1615)))
    }

    func test_zaunBeideImPark() {
        var z = neu()
        XCTAssertEqual(z.pruefe(vorher: p(3100, -1700), nachher: p(3101, -1700), zeit: 1), .setzen(p(886, -1215)))
    }

    // MARK: Schwelle abwärts

    func test_haelt() {
        var z = neu()
        XCTAssertEqual(z.pruefe(vorher: p(500, -815), nachher: p(500, -805), zeit: 1), .setzen(p(500, -811)))
    }

    func test_durchNachWeg() {
        var z = neu()
        var t: TimeInterval = 1
        for _ in 0..<3 {
            XCTAssertEqual(z.pruefe(vorher: p(500, -811), nachher: p(500, -781), zeit: t), .setzen(p(500, -811)))
            t += Self.takt
        }
        XCTAssertEqual(z.pruefe(vorher: p(500, -811), nachher: p(500, -781), zeit: t), .lassen)
    }

    func test_ruheSetztZurueck() {
        var z = neu()
        var t: TimeInterval = 1
        for _ in 0..<3 {
            XCTAssertEqual(z.pruefe(vorher: p(500, -811), nachher: p(500, -781), zeit: t), .setzen(p(500, -811)))
            t += Self.takt
        }
        t += 0.57
        XCTAssertEqual(z.pruefe(vorher: p(500, -811), nachher: p(500, -781), zeit: t), .setzen(p(500, -811)))
    }

    // MARK: Schwelle aufwärts

    func test_nachOben() {
        var z = neu()
        XCTAssertEqual(z.pruefe(vorher: p(500, -805), nachher: p(500, -815), zeit: 1), .setzen(p(500, -810)))
    }

    func test_nachOben_durch() {
        var z = neu()
        var t: TimeInterval = 1
        for _ in 0..<3 {
            XCTAssertEqual(z.pruefe(vorher: p(500, -810), nachher: p(500, -840), zeit: t), .setzen(p(500, -810)))
            t += Self.takt
        }
        XCTAssertEqual(z.pruefe(vorher: p(500, -810), nachher: p(500, -840), zeit: t), .lassen)
    }

    func test_zurueckSetztZurueck() {
        var z = neu()
        var t: TimeInterval = 1
        for _ in 0..<3 {  // Schub 90
            XCTAssertEqual(z.pruefe(vorher: p(500, -811), nachher: p(500, -781), zeit: t), .setzen(p(500, -811)))
            t += Self.takt
        }
        // von der Kante weg: Schub 0, durchlassen
        XCTAssertEqual(z.pruefe(vorher: p(500, -811), nachher: p(500, -830), zeit: t), .lassen)
        t += Self.takt
        // erneut hin: zählt von 0 (30 < 120), sonst wäre es 90 + 30 = 120 → durch
        XCTAssertEqual(z.pruefe(vorher: p(500, -830), nachher: p(500, -781), zeit: t), .setzen(p(500, -811)))
    }

    // MARK: Unterkante des Blocks (nur abwärts)

    func test_untereKante() {
        var z = neu()
        XCTAssertEqual(z.pruefe(vorher: p(500, -5), nachher: p(500, 3), zeit: 1), .setzen(p(500, -1)))
    }

    func test_vomMacBookNachOben() {
        var z = neu()
        XCTAssertEqual(z.pruefe(vorher: p(500, 3), nachher: p(500, -5), zeit: 1), .lassen)
    }

    func test_diagonal() {
        var z = neu()
        // Schnittpunkt x = 1490 + 30 · 1/10 = 1493 liegt in [166,1512); Haltestelle x auf 1511 begrenzt
        XCTAssertEqual(z.pruefe(vorher: p(1490, -1), nachher: p(1520, 9), zeit: 1), .setzen(p(1511, -1)))
        XCTAssertEqual(z.pruefe(vorher: p(1511, -1), nachher: p(1511, 9), zeit: 1 + Self.takt), .setzen(p(1511, -1)))
    }

    // MARK: Aus / unberührt

    func test_aus() {
        var z = neu(schwelleAn: false)
        XCTAssertEqual(z.pruefe(vorher: p(500, -815), nachher: p(500, -805), zeit: 1), .lassen)
        XCTAssertEqual(z.pruefe(vorher: p(500, -5), nachher: p(500, 3), zeit: 2), .lassen)
        // der Zaun wirkt trotzdem
        XCTAssertEqual(z.pruefe(vorher: p(3040, -1615), nachher: p(3045, -1625), zeit: 3), .setzen(p(3040, -1615)))
        XCTAssertEqual(z.pruefe(vorher: p(3100, -1700), nachher: p(3101, -1700), zeit: 4), .setzen(p(886, -1215)))
    }

    func test_unberuehrt() {
        var z = neu()
        XCTAssertEqual(z.pruefe(vorher: p(700, 500), nachher: p(705, 505), zeit: 1), .lassen)
        XCTAssertEqual(z.pruefe(vorher: p(1600, -1000), nachher: p(1610, -1000), zeit: 2), .lassen)
    }

    // MARK: Teil B — mehrere Parks (Zaun in jedem, Rückfall-Punkt, keine Kanten)

    func test_zweiParks() {
        let parkLinks = CGRect(x: -5605, y: -3240, width: 2880, height: 1620)
        let parkRechts = CGRect(x: 3046, y: -3240, width: 2880, height: 1620)
        let rueckfall = p(-2245, -1350)
        var z = Zeigerregeln(parks: [parkLinks, parkRechts], rueckfall: rueckfall,
                             einstellung: SchwellenEinstellung(aktiv: true, weg: 120, ruhe: 0.5))
        z.schwelleAn = true
        // Zaun im linken und im rechten Park: zurück auf die vorige Stelle.
        XCTAssertEqual(z.pruefe(vorher: p(-2720, -1625), nachher: p(-2730, -1630), zeit: 1), .setzen(p(-2720, -1625)))
        XCTAssertEqual(z.pruefe(vorher: p(3040, -1625), nachher: p(3050, -1630), zeit: 2), .setzen(p(3040, -1625)))
        // Beginnt die Bewegung schon in einem Park: auf den Rückfall-Punkt.
        XCTAssertEqual(z.pruefe(vorher: p(-4000, -2000), nachher: p(-4001, -2000), zeit: 3), .setzen(rueckfall))
        XCTAssertEqual(z.pruefe(vorher: p(4000, -2000), nachher: p(4001, -2001), zeit: 4), .setzen(rueckfall))
        // Außerhalb beider Parks: durchlassen — auch senkrecht über Stellen, an denen früher Kanten lagen.
        XCTAssertEqual(z.pruefe(vorher: p(500, -815), nachher: p(500, -805), zeit: 5), .lassen)
        XCTAssertEqual(z.pruefe(vorher: p(500, -5), nachher: p(500, 5), zeit: 6), .lassen)
        XCTAssertEqual(z.pruefe(vorher: p(3040, -1700), nachher: p(3045, -1700), zeit: 7), .lassen)
    }

    // MARK: Ecken der Parkplätze (plaene/zeiger-ecke-und-mitschreiben.md, T2) — echte Rahmen der Sitzung vom 21.12.2026

    static let eckParks = [CGRect(x: -5285, y: -3060, width: 2880, height: 1620),
                           CGRect(x: 2726, y: -3060, width: 2880, height: 1620)]
    static let eckBereiche = [CGRect(x: -2405, y: -1440, width: 1707, height: 1440),
                              CGRect(x: -698, y: -1440, width: 853, height: 1440),
                              CGRect(x: 166, y: -1440, width: 853, height: 1440),
                              CGRect(x: 1019, y: -1440, width: 1707, height: 1440)]
    static let eckMacBook = CGRect(x: 0, y: 0, width: 1512, height: 982)
    static let eckErlaubt = eckBereiche + [eckMacBook]

    func neuEcke(erlaubt: [CGRect] = eckErlaubt) -> Zeigerregeln {
        Zeigerregeln(parks: Self.eckParks, rueckfall: p(-1551.5, -720),
                     einstellung: SchwellenEinstellung(aktiv: true, weg: 120, ruhe: 0.5), erlaubt: erlaubt)
    }

    /// Woran das nächste Ereignis ansetzt, nachdem der Zaun zurückgesetzt hat (nicht gemessen, darum beide Fälle).
    enum Annahme {
        case a      // an der zurückgesetzten Stelle
        case b      // die Ereignislage bleibt im Park und wandert dort mit der Handbewegung
    }

    /// macOS hält die Ereignislage auf den Bildschirmen: liegt `nach` auf keinem, wird auf den Bildschirm von `von` begrenzt.
    func begrenzt(von: CGPoint, nach: CGPoint) -> CGPoint {
        let alle = Self.eckErlaubt + Self.eckParks
        if alle.contains(where: { $0.contains(nach) }) { return nach }
        guard let r = alle.first(where: { $0.contains(von) }) else { return von }
        return p(min(max(nach.x, r.minX), r.maxX - 1), min(max(nach.y, r.minY), r.maxY - 1))
    }

    /// 60 Ereignisse schräg in die Ecke, dann 30 nach innen. Liefert die Zeigerlage nach jedem der beiden Abschnitte.
    func fahreInDieEcke(start: CGPoint, hinein: CGVector, annahme: Annahme) -> (gehalten: CGPoint, zuletzt: CGPoint, treffer: Int) {
        var z = neuEcke()
        var vorher = start, lage = start, gehalten = start
        var treffer = 0
        for i in 0..<90 {
            let bewegung = i < 60 ? hinein : CGVector(dx: -hinein.dx, dy: -hinein.dy)
            lage = begrenzt(von: lage, nach: p(lage.x + bewegung.dx, lage.y + bewegung.dy))
            switch z.pruefe(vorher: vorher, nachher: lage, zeit: 1 + Double(i) * Self.takt, bewegung: bewegung) {
            case .lassen:
                vorher = lage
            case .setzen(let ziel):
                treffer += 1
                vorher = ziel
                if annahme == .a { lage = ziel }
            }
            XCTAssertFalse(Self.eckParks.contains { $0.contains(vorher) }, "Zeiger im Park bei Ereignis \(i)")
            if i == 59 { gehalten = vorher }
        }
        return (gehalten, vorher, treffer)
    }

    func pruefeEcke(_ ecke: CGPoint, innen: CGRect, starts: [CGPoint], hinein: CGVector, annahme: Annahme) {
        for start in starts {
            let e = fahreInDieEcke(start: start, hinein: hinein, annahme: annahme)
            XCTAssertGreaterThan(e.treffer, 0, "Ecke nicht getroffen ab \(start)")
            // In der Ecke gehalten: läuft nicht von selbst weg.
            XCTAssertLessThanOrEqual(abs(e.gehalten.x - ecke.x), 10, "ab \(start)")
            XCTAssertLessThanOrEqual(abs(e.gehalten.y - ecke.y), 10, "ab \(start)")
            // Nach innen gezogen (30 × 4 und 30 × 3 Punkte): kommt frei.
            XCTAssertTrue(innen.contains(e.zuletzt), "ab \(start): \(e.zuletzt)")
            XCTAssertGreaterThanOrEqual(abs(e.zuletzt.x - ecke.x), 100, "ab \(start)")
            XCTAssertGreaterThanOrEqual(abs(e.zuletzt.y - ecke.y), 75, "ab \(start)")
        }
    }

    func pruefeEckeLinks(_ annahme: Annahme) {
        pruefeEcke(p(-2405, -1440), innen: Self.eckBereiche[0],
                   starts: [p(-2405, -1440), p(-2404.6, -1439.3), p(-2400, -1430), p(-2398.25, -1436.75)],
                   hinein: CGVector(dx: -4, dy: -3), annahme: annahme)
    }

    func pruefeEckeRechts(_ annahme: Annahme) {
        pruefeEcke(p(2726, -1440), innen: Self.eckBereiche[3],
                   starts: [p(2725, -1440), p(2725.6, -1439.4), p(2726, -1440), p(2720, -1430)],
                   hinein: CGVector(dx: 4, dy: -3), annahme: annahme)
    }

    func test_eckeLinks_annahmeA() { pruefeEckeLinks(.a) }
    func test_eckeLinks_annahmeB() { pruefeEckeLinks(.b) }
    func test_eckeRechts_annahmeA() { pruefeEckeRechts(.a) }
    func test_eckeRechts_annahmeB() { pruefeEckeRechts(.b) }

    func test_eckeZielNichtErlaubt() {
        var z = neuEcke()
        let ecke = p(-2405, -1440), imPark = p(-2500, -1500)
        // Ziel auf keinem Bildschirm (links neben Bereich 1, unter dem Park) → wie bisher `vorher`.
        XCTAssertEqual(z.pruefe(vorher: ecke, nachher: imPark, zeit: 1, bewegung: CGVector(dx: -5, dy: 5)), .setzen(ecke))
        // Ziel im Park → `vorher`.
        XCTAssertEqual(z.pruefe(vorher: ecke, nachher: imPark, zeit: 2, bewegung: CGVector(dx: -5, dy: -5)), .setzen(ecke))
        // Ziel erlaubt → folgt der Handbewegung.
        XCTAssertEqual(z.pruefe(vorher: ecke, nachher: imPark, zeit: 3, bewegung: CGVector(dx: 5, dy: 5)), .setzen(p(-2400, -1435)))
        // Ohne Handbewegung (Takt) → `vorher`; `vorher` schon im Park → Rückfallpunkt, auch mit Handbewegung.
        XCTAssertEqual(z.pruefe(vorher: ecke, nachher: imPark, zeit: 4), .setzen(ecke))
        XCTAssertEqual(z.pruefe(vorher: imPark, nachher: imPark, zeit: 5, bewegung: CGVector(dx: 200, dy: 200)), .setzen(p(-1551.5, -720)))
        // Ohne Liste der erlaubten Rahmen ändert die Handbewegung nichts.
        var ohne = neuEcke(erlaubt: [])
        XCTAssertEqual(ohne.pruefe(vorher: ecke, nachher: imPark, zeit: 6, bewegung: CGVector(dx: 5, dy: 5)), .setzen(ecke))
    }
}
