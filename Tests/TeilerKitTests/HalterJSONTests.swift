import CoreGraphics
import Foundation
import XCTest
import TeilerKit

final class HalterJSONTests: XCTestCase {
    func test_seriennummer() {
        XCTAssertEqual(Kennung.seriennummer(nummer: 1), 1)
        XCTAssertEqual(Kennung.seriennummer(nummer: 4), 4)
        XCTAssertEqual(Kennung.seriennummer(nummer: 16), 16)
    }

    func test_halterJSON() throws {
        let plan = Halterplan(
            neu: [.init(
                nummer: 1, punkte: CGSize(width: 1440, height: 810),
                pixel: CGSize(width: 2880, height: 1620), faktor: 2, bildrate: 60,
                millimeter: CGSize(width: 300, height: 170), ursprung: .zero
            )],
            bestehende: [.init(
                id: 3, ursprung: CGPoint(x: 3044, y: -3240), groesse: CGSize(width: 2880, height: 1620)
            )],
            geteilte: [.init(monitor: 3, bereiche: [1], hauptBereich: 1, vollbildBereich: 1)]
        )
        XCTAssertEqual(try rundreise(plan), plan)
        XCTAssertNil(try rundreise(plan).vollbilder)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(plan), as: UTF8.self).contains("vollbilder"), "ohne Buch bleibt die Zeile wie bisher")

        var mitVollbild = plan
        mitVollbild.vollbilder = [.init(fenster: 4368, bereich: 1, vorn: true), .init(fenster: 4345, bereich: 1, vorn: false)]
        XCTAssertEqual(try rundreise(mitVollbild), mitVollbild)

        for befehl in [Halterbefehl.puls, .behalten, .nurFreigeben(heim: true), .nurFreigeben(heim: false),
                       .lage(runde: 3, soll: plan.bestehende, rueckweg: plan.bestehende)] {
            XCTAssertEqual(try rundreise(befehl), befehl)
        }
        // Eine Zeile wie `behalten` — so liest der Halter sie (Teil Z2).
        XCTAssertEqual(String(decoding: try JSONEncoder().encode(Halterbefehl.nurFreigeben(heim: true)), as: UTF8.self),
                       #"{"nurFreigeben":{"heim":true}}"#)
        for meldung in [Haltermeldung.angelegt, .bereit(ids: [1: 42, 2: 43], dauerMs: 812, hauptBereich: 2, umgezogen: [3], vollbildImPark: 1),
                        .bereit(ids: [1: 42], dauerMs: 1, hauptBereich: nil, umgezogen: [], vollbildImPark: 0),
                        .steht(runde: 3), .stehtNicht(runde: 4, grund: "x"), .fehler("x"), .ende(.fehler("x"))] {
            XCTAssertEqual(try rundreise(meldung), meldung)
        }
    }

    private func rundreise<Wert: Codable>(_ wert: Wert) throws -> Wert {
        try JSONDecoder().decode(Wert.self, from: JSONEncoder().encode(wert))
    }
}
