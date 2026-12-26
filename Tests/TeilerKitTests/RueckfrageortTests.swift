import CoreGraphics
import XCTest
@testable import TeilerKit

final class RueckfrageortTests: XCTestCase {
    private let macbook = [CGRect(x: 0, y: 0, width: 1512, height: 982)]
    private let links = [CGRect(x: -2880, y: -1620, width: 960, height: 810), CGRect(x: -2880, y: -810, width: 960, height: 810),
                         CGRect(x: -1920, y: -1620, width: 1920, height: 1620)]
    private let rechts = [CGRect(x: 0, y: -1620, width: 1440, height: 1620), CGRect(x: 1440, y: -1620, width: 1440, height: 1620)]

    func test_jeMonitorEineUnterDemZeigerSonstDieGroesste() {
        let r = Rueckfrageort.waehle(monitore: [links, rechts, macbook], zeiger: CGPoint(x: 2000, y: -100))
        XCTAssertEqual(r.orte, [links[2], rechts[1], macbook[0]])
        XCTAssertEqual(r.mitZeiger, 1)
    }

    func test_zeigerAufDemUngeteilten() {
        let r = Rueckfrageort.waehle(monitore: [links, rechts, macbook], zeiger: CGPoint(x: 700, y: 500))
        XCTAssertEqual(r.orte, [links[2], rechts[0], macbook[0]])
        XCTAssertEqual(r.mitZeiger, 2)
    }

    func test_ohneZeigerUndOhneFlaechen() {
        let r = Rueckfrageort.waehle(monitore: [links, []], zeiger: nil)
        XCTAssertEqual(r.orte, [links[2]])
        XCTAssertEqual(r.mitZeiger, 0)
        XCTAssertTrue(Rueckfrageort.waehle(monitore: [], zeiger: .zero).orte.isEmpty)
    }
}
