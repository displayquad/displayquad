import CoreGraphics
import XCTest
@testable import TeilerKit

/// Ergänzungen aus der Gegenlese von Schritt 0a (05.12.2026): drei Zweige, die die Tests des Bauplans nicht durchlaufen.
final class AufteilungErgaenzungTests: XCTestCase {
    private func mon(_ id: UInt32, _ x: CGFloat, _ y: CGFloat, _ b: CGFloat, _ h: CGFloat,
                     haupt: Bool = false, faktor: Int = 2) -> Monitor {
        Monitor(id: id, uuid: String(id), name: "", rahmen: CGRect(x: x, y: y, width: b, height: h), faktor: faktor,
                istHaupt: haupt, istEingebaut: false, istGespiegelt: false, bildrate: 60)
    }

    /// Drei Monitore übereinander, der mittlere wird geteilt und wächst nach unten: der untere rückt senkrecht mit.
    func test_ruecktSenkrecht() throws {
        let oben = mon(1, 0, 0, 2560, 1440, haupt: true), mitte = mon(2, 0, 1440, 2560, 1440), unten = mon(3, 0, 2880, 2560, 1440)
        let a = try berechneAufteilung(monitor: mitte, teilung: .zwei, stufe: .amMeisten, andere: [oben, unten])
        XCTAssertEqual(a.block, CGRect(x: 0, y: 1440, width: 3414, height: 1920))
        XCTAssertEqual(a.andere.first { $0.id == 1 }?.ursprung, CGPoint(x: 0, y: 0))
        XCTAssertEqual(a.andere.first { $0.id == 3 }?.ursprung, CGPoint(x: 0, y: 3360))
    }

    /// Ohne andere Bildschirme gibt es außen keine Ecke.
    func test_keinParkplatz() {
        XCTAssertNil(parkRahmen(groesse: CGSize(width: 2560, height: 1440), block: CGRect(x: 0, y: 0, width: 2560, height: 1440),
                                andere: [], park: .aussen, ueberlapp: 2))
    }

    /// Reihenfolge der Fehler: „nur Retina“ kommt vor „zu klein“.
    func test_fehlerReihenfolge() {
        XCTAssertThrowsError(try berechneAufteilung(monitor: mon(2, 0, 0, 1200, 800, faktor: 1), teilung: .drei, stufe: .mehr, andere: [])) {
            XCTAssertEqual($0 as? Aufteilungsfehler, .stufeNurRetina)
        }
    }

    /// Mindesthöhe bei Faktor 2: 540 Punkte (gemessen 05.12.2026), nicht mehr 480.
    func test_mindesthoeheRetina() throws {
        let macbook = mon(1, 0, 0, 1512, 982, haupt: true)
        let zwei = try berechneAufteilung(monitor: macbook, teilung: .zwei, andere: [])
        XCTAssertEqual(zwei.bereiche.map(\.rahmen.size), Array(repeating: CGSize(width: 756, height: 982), count: 2))
        XCTAssertThrowsError(try berechneAufteilung(monitor: macbook, teilung: .vier, andere: [])) {
            XCTAssertEqual($0 as? Aufteilungsfehler, .zuKlein)
        }
        let mehr = try berechneAufteilung(monitor: macbook, teilung: .vier, stufe: .mehr, andere: [])
        XCTAssertEqual(mehr.bereiche.map(\.rahmen.size), Array(repeating: CGSize(width: 840, height: 546), count: 4))
    }

    /// 4K-Breite (gemessen 05.12.2026): Ein Bereich mit genau 3840 Pixeln Breite wird bei „wie heute“ abgelehnt.
    func test_4kBreite_wieHeute() {
        let breit = mon(1, 0, 0, 7680, 2160, haupt: true, faktor: 1)
        XCTAssertThrowsError(try berechneAufteilung(monitor: breit, teilung: .zwei, andere: [])) {
            XCTAssertEqual($0 as? Aufteilungsfehler, .stufeNichtMoeglich)
        }
    }

    /// 4K-Breite bei einer anderen Stufe: Der Bereich wird 2 Punkte schmaler (statt 1920 Punkte = 3840 Pixel: 1918 = 3836).
    func test_4kBreite_stufe() throws {
        let studio = mon(1, 0, 0, 2880, 1620, haupt: true)
        let a = try berechneAufteilung(monitor: studio, teilung: .vier, stufe: .amMeisten, andere: [])
        XCTAssertEqual(a.bereiche.map(\.rahmen.width), [1918, 1918, 1918, 1918])
        XCTAssertEqual(a.bereiche.map(\.pixel.width), [3836, 3836, 3836, 3836])
        XCTAssertEqual(a.block.width, 3836)
    }
}
