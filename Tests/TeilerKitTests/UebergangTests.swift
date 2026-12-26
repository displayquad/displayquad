import XCTest
@testable import TeilerKit

/// Übergang beim Teilen und Beenden: altes Bild aus, kurz dunkel, neues Bild ein.
final class UebergangTests: XCTestCase {
    func test_genugZeit_volleLaenge() {
        let u = Uebergang(seitBeginn: 2.5)
        XCTAssertEqual(u.aus, 0.6, accuracy: 0.001)
        XCTAssertEqual(u.dunkel, 0.4, accuracy: 0.001)
        XCTAssertEqual(u.ein, 0.8, accuracy: 0.001)
    }

    /// Spät dran: alle drei Teile kürzer, damit das neue Bild noch vor der Frist von 6 s ganz zu sehen ist.
    func test_knappeZeit_gleichmaessigKuerzer() {
        let u = Uebergang(seitBeginn: 5.0)
        XCTAssertEqual(u.aus + u.dunkel + u.ein, 0.9, accuracy: 0.001)
        XCTAssertEqual(u.aus / u.ein, 0.6 / 0.8, accuracy: 0.001)
    }

    func test_keineZeitMehr_nieNegativ() {
        for t in [5.9, 5.99, 7.0] {
            let u = Uebergang(seitBeginn: t)
            XCTAssertEqual(u.aus, 0); XCTAssertEqual(u.dunkel, 0); XCTAssertEqual(u.ein, 0)
        }
    }
}
