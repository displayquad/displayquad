import XCTest
import CoreGraphics
@testable import TeilerKit

final class FragefensterTests: XCTestCase {
    private let gross = CGSize(width: 260, height: 300)

    func testGemesseneFragenZaehlen() {
        XCTAssertTrue(Fragefenster.istFrage(besitzer: "UserNotificationCenter", ebene: 8, groesse: CGSize(width: 521, height: 580)))
        XCTAssertTrue(Fragefenster.istFrage(besitzer: "universalAccessAuthWarn", ebene: 0, groesse: CGSize(width: 463, height: 181)))
    }

    func testBesitzerZaehlenAufJederEbeneAbNull() {
        XCTAssertTrue(Fragefenster.istFrage(besitzer: "UserNotificationCenter", ebene: 8, groesse: gross))
        XCTAssertTrue(Fragefenster.istFrage(besitzer: "UserNotificationCenter", ebene: 0, groesse: gross))
        XCTAssertTrue(Fragefenster.istFrage(besitzer: "replayd", ebene: 1000, groesse: gross))
    }

    func testAndereBesitzerZaehlenNicht() {
        for name in ["", "Mitteilungszentrale", "Notification Center", "Window Server", "DisplayQuad"] {
            XCTAssertFalse(Fragefenster.istFrage(besitzer: name, ebene: 8, groesse: gross), name)
        }
    }

    func testWinzigeUndHintergrundfensterZaehlenNicht() {
        XCTAssertFalse(Fragefenster.istFrage(besitzer: "UserNotificationCenter", ebene: 8, groesse: CGSize(width: 1, height: 1)))
        XCTAssertFalse(Fragefenster.istFrage(besitzer: "UserNotificationCenter", ebene: 8, groesse: CGSize(width: 500, height: 24)))
        XCTAssertFalse(Fragefenster.istFrage(besitzer: "UserNotificationCenter", ebene: -1, groesse: gross))
    }
}
