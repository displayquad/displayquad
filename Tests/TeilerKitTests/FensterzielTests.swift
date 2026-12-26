import XCTest
import CoreGraphics
@testable import TeilerKit

/// Tests zu `zielRahmen` — Nutzflächen = 2×2 „rechts“, Stufe „wie heute“, mit 24 Punkten Menüleiste (reiner Testwert).
final class FensterzielTests: XCTestCase {

    private let nutzflaechen: [CGRect] = [
        CGRect(x: 166, y: -1596, width: 1440, height: 786),
        CGRect(x: 1606, y: -1596, width: 1440, height: 786),
        CGRect(x: 166, y: -786, width: 1440, height: 786),
        CGRect(x: 1606, y: -786, width: 1440, height: 786),
    ]

    func test_fenster_bleibt() {
        let f = CGRect(x: 300, y: -1500, width: 800, height: 600)
        XCTAssertEqual(zielRahmen(fenster: f, nutzflaechen: nutzflaechen), f)
    }

    func test_fenster_ueberGrenze() {
        let r = zielRahmen(fenster: CGRect(x: 1200, y: -1000, width: 800, height: 600), nutzflaechen: nutzflaechen)
        XCTAssertEqual(r, CGRect(x: 806, y: -786, width: 800, height: 600))
    }

    func test_fenster_zuGross() {
        let r = zielRahmen(fenster: CGRect(x: 100, y: -1600, width: 2000, height: 1200), nutzflaechen: nutzflaechen)
        XCTAssertEqual(r, CGRect(x: 166, y: -1596, width: 1440, height: 786))
    }

    func test_fenster_ausserhalb() {
        let r = zielRahmen(fenster: CGRect(x: 3000, y: -700, width: 200, height: 200), nutzflaechen: nutzflaechen)
        XCTAssertEqual(r, CGRect(x: 2846, y: -700, width: 200, height: 200))
    }

    func test_gleichstand_ersteDerListe() {
        // Zwei Flächen links/rechts neben dem Fenster-Mittelpunkt: nächste gewinnt, bei gleichem Abstand die erste der Liste.
        let a = CGRect(x: 0, y: 0, width: 100, height: 100)
        let b = CGRect(x: 300, y: 0, width: 100, height: 100)
        let r = zielRahmen(fenster: CGRect(x: 100, y: 0, width: 100, height: 100), nutzflaechen: [a, b])
        XCTAssertEqual(r, CGRect(x: 0, y: 0, width: 100, height: 100))   // Mittelpunkt (150,50): Abstand 50 zu a, 150 zu b → a
        let c = zielRahmen(fenster: CGRect(x: 100, y: 0, width: 200, height: 100), nutzflaechen: [b, a])
        XCTAssertEqual(c, CGRect(x: 300, y: 0, width: 100, height: 100)) // Mittelpunkt (200,50): Abstand 100 zu beiden → erste (b)
    }

    func test_keineNutzflaeche() {
        let f = CGRect(x: 10, y: 10, width: 50, height: 50)
        XCTAssertEqual(zielRahmen(fenster: f, nutzflaechen: []), f)
    }
}
