import XCTest
import CoreGraphics
@testable import TeilerKit

/// Tests zu `Fensteruebersicht.offen` (Fensterbuch §7 A1) — Einträge wie in der echten Fensterliste (`NSNumber`/`String`).
final class FensteruebersichtTests: XCTestCase {

    private func eintrag(_ besitzer: String, ebene: Int, name: String = "") -> [String: Any] {
        [kCGWindowOwnerName as String: besitzer,
         kCGWindowLayer as String: NSNumber(value: ebene),
         kCGWindowName as String: name,
         kCGWindowNumber as String: NSNumber(value: 4711)]
    }

    func testWindowManagerAufEbene14IstOffen() {
        let liste = [eintrag("Finder", ebene: 0), eintrag("WindowManager", ebene: 14, name: "Spaces Bar")]
        XCTAssertTrue(Fensteruebersicht.offen(liste))
    }

    func testWindowManagerNurAufAnderenEbenenIstZu() {
        let liste = [eintrag("WindowManager", ebene: 0, name: "Window Highlight Overlay"),
                     eintrag("WindowManager", ebene: 2, name: "Window Highlight Overlay"),
                     eintrag("WindowManager", ebene: 19, name: "ExposeShieldWindow")]
        XCTAssertFalse(Fensteruebersicht.offen(liste))
    }

    func testAndererBesitzerAufEbene14IstZu() {
        XCTAssertFalse(Fensteruebersicht.offen([eintrag("Dock", ebene: 14), eintrag("Finder", ebene: 0)]))
    }

    func testLeereListeIstZu() {
        XCTAssertFalse(Fensteruebersicht.offen([]))
    }

    func testEbeneAlsFalscherTypZaehltNicht() {
        let liste: [[String: Any]] = [[kCGWindowOwnerName as String: "WindowManager", kCGWindowLayer as String: "14"]]
        XCTAssertFalse(Fensteruebersicht.offen(liste))
    }
}
