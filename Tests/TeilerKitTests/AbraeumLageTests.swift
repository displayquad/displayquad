import CoreGraphics
import Foundation
import XCTest
import TeilerKit

/// „Schonend abräumen“ (plaene/schonend-abraeumen.md): erst die echten Bildschirme an ihren alten Platz, die gedachten
/// in einer Reihe rechts daneben — bevor der Halter endet.
final class AbraeumLageTests: XCTestCase {
    private let macbook = Halterplan.Lage(id: 1, ursprung: point(0, 0), groesse: size(1512, 982))
    private let studio = Halterplan.Lage(id: 3, ursprung: point(166, -1620), groesse: size(2880, 1620))
    private let links = Halterplan.Lage(id: 4, ursprung: point(-2725, -1620), groesse: size(2880, 1620))

    func test_macbookAlleinGeteilt() {
        let gedachte = (10...13).map { (id: UInt32($0), groesse: size(756, 491)) }
        let lage = abraeumLage(rueckweg: [macbook], gedachte: gedachte)
        XCTAssertEqual(lage, [
            1: point(0, 0),
            10: point(1512, 0), 11: point(2268, 0), 12: point(3024, 0), 13: point(3780, 0),
        ])
        pruefe(lage, rueckweg: [macbook], gedachte: gedachte)
    }

    func test_studioNebenMacbook() {
        let gedachte = (20...23).map { (id: UInt32($0), groesse: size(1440, 810)) }
        let lage = abraeumLage(rueckweg: [macbook, studio], gedachte: gedachte)
        XCTAssertEqual(lage[20], point(3046, -1620))
        XCTAssertEqual(lage[23], point(3046 + 3 * 1440, -1620))
        pruefe(lage, rueckweg: [macbook, studio], gedachte: gedachte)
    }

    func test_dreiBildschirme() {
        let gedachte = [(id: UInt32(30), groesse: size(960, 1620)), (id: 31, groesse: size(960, 1620)),
                        (id: 32, groesse: size(960, 1620))]
        let lage = abraeumLage(rueckweg: [links, macbook, studio], gedachte: gedachte)
        XCTAssertEqual(lage[30], point(3046, -1620))
        XCTAssertEqual(lage[32], point(3046 + 2 * 960, -1620))
        pruefe(lage, rueckweg: [links, macbook, studio], gedachte: gedachte)
    }

    func test_halterplanJSON_mitUndOhneRueckweg() throws {
        let neu = Halterplan.Neu(nummer: 1, punkte: size(1440, 810), pixel: size(2880, 1620), faktor: 2, bildrate: 60,
                                 millimeter: size(300, 170), ursprung: .zero)
        let ohne = Halterplan(neu: [neu], bestehende: [studio])
        XCTAssertNil(ohne.rueckweg)
        XCTAssertEqual(try rundreise(ohne), ohne)

        let mit = Halterplan(neu: [neu], bestehende: [studio], rueckweg: [macbook, studio])
        XCTAssertEqual(try rundreise(mit), mit)

        // Ein alter Plan ohne das Feld bleibt lesbar.
        var objekt = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(mit)) as? [String: Any])
        objekt.removeValue(forKey: "rueckweg")
        let alt = try JSONDecoder().decode(Halterplan.self, from: JSONSerialization.data(withJSONObject: objekt))
        XCTAssertNil(alt.rueckweg)
        XCTAssertEqual(alt.neu, mit.neu)
    }

    func test_halterplanFuelltRueckweg() throws {
        let a = try berechneAufteilung(monitor: mon(3, 166, -1620, 2880, 1620), teilung: .vier,
                                       andere: [mon(1, 0, 0, 1512, 982, haupt: true), mon(4, -2725, -1620, 2880, 1620)])
        let plan = halterplan(a, monitorMillimeter: size(600, 340))
        XCTAssertEqual(plan.rueckweg?.sorted { $0.id < $1.id }, [macbook, studio, links])

        let allein = try berechneAufteilung(monitor: mon(1, 0, 0, 2560, 1440, haupt: true), teilung: .vier, andere: [])
        XCTAssertEqual(halterplan(allein, monitorMillimeter: size(600, 340)).rueckweg,
                       [Halterplan.Lage(id: 1, ursprung: point(0, 0), groesse: size(2560, 1440))])
    }

    // MARK: - Hilfen

    private func pruefe(_ lage: [UInt32: CGPoint], rueckweg: [Halterplan.Lage],
                        gedachte: [(id: UInt32, groesse: CGSize)], datei: StaticString = #filePath, zeile: UInt = #line) {
        XCTAssertEqual(lage.count, rueckweg.count + gedachte.count, file: datei, line: zeile)
        for echt in rueckweg {
            XCTAssertEqual(lage[echt.id], echt.ursprung, "echte unverändert", file: datei, line: zeile)
        }
        XCTAssertEqual(lage.values.filter { $0 == .zero }.count, 1, "genau einer bei (0,0)", file: datei, line: zeile)

        var rahmen = rueckweg.map { CGRect(origin: $0.ursprung, size: $0.groesse) }
        rahmen += gedachte.map { CGRect(origin: lage[$0.id] ?? .zero, size: $0.groesse) }
        for (i, a) in rahmen.enumerated() {
            for b in rahmen.dropFirst(i + 1) {
                XCTAssertTrue(a.intersection(b).isEmpty, "keine Überlappung: \(a) / \(b)", file: datei, line: zeile)
            }
        }
        for (vorige, naechste) in zip(gedachte, gedachte.dropFirst()) {
            let a = CGRect(origin: lage[vorige.id] ?? .zero, size: vorige.groesse)
            XCTAssertEqual(lage[naechste.id], CGPoint(x: a.maxX, y: a.minY), "Reihe lückenlos", file: datei, line: zeile)
        }
    }

    private func rundreise<Wert: Codable>(_ wert: Wert) throws -> Wert {
        try JSONDecoder().decode(Wert.self, from: JSONEncoder().encode(wert))
    }
}

private func mon(_ id: UInt32, _ x: CGFloat, _ y: CGFloat, _ b: CGFloat, _ h: CGFloat, haupt: Bool = false) -> Monitor {
    Monitor(id: id, uuid: String(id), name: "", rahmen: CGRect(x: x, y: y, width: b, height: h), faktor: 2,
            istHaupt: haupt, istEingebaut: false, istGespiegelt: false, bildrate: 60)
}

private func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

private func size(_ b: CGFloat, _ h: CGFloat) -> CGSize { CGSize(width: b, height: h) }
