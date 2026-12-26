import CoreGraphics
import XCTest
@testable import TeilerKit

/// Gerüst „ohne Warnseite“: `Teilform.hauptBereich`, Zuordnung je Monitor im Halterplan, `mitHauptbereich`.
final class HauptbereichTests: XCTestCase {
    private func monitor(_ id: UInt32, _ rahmen: CGRect, haupt: Bool = false, eingebaut: Bool = false) -> Monitor {
        Monitor(id: id, uuid: "U\(id)", name: "", rahmen: rahmen, faktor: 2, istHaupt: haupt, istEingebaut: eingebaut,
                istGespiegelt: false, bildrate: 60)
    }

    /// MacBook unten als Hauptbildschirm, zwei Studios darüber: 4 + 3 Bereiche.
    private func gesamt() throws -> Gesamtaufteilung {
        let monitore = [monitor(1, CGRect(x: 0, y: 0, width: 1512, height: 982), haupt: true, eingebaut: true),
                        monitor(2, CGRect(x: -2880, y: -1620, width: 2880, height: 1620)),
                        monitor(3, CGRect(x: 0, y: -1620, width: 2880, height: 1620))]
        return try berechneGesamtaufteilung(monitore: monitore, wahl: [
            Teilwahl(uuid: "U2", form: Teilung.vier.form, stufe: .wieHeute),
            Teilwahl(uuid: "U3", form: Teilung.dreiGrossRechts.form, stufe: .wieHeute),
        ])
    }

    func test_hauptBereichDerVorlagen() {
        XCTAssertEqual(Teilung.allCases.map(\.form.hauptBereich), [1, 1, 1, 3, 3])
    }

    func test_zuordnungZaehltUeberMonitoreWeiter() throws {
        XCTAssertEqual(halterplan(try gesamt(), millimeter: [:]).geteilte, [
            .init(monitor: 2, bereiche: [1, 2, 3, 4], hauptBereich: 3),
            .init(monitor: 3, bereiche: [5, 6, 7], hauptBereich: 7),
        ])
        XCTAssertEqual(halterplan(try gesamt(), millimeter: [:]).nebenmonitore, 2)
    }

    func test_mitHauptbereich_verschiebtAllesGleich() throws {
        let g = try gesamt()
        for n in 1...7 {
            let v = g.mitHauptbereich(n)
            XCTAssertEqual(v.teile.flatMap(\.bereiche).first { $0.nummer == n }?.rahmen.origin, .zero)
            XCTAssertEqual(v.hauptBereich, n)
            XCTAssertEqual(v.teile.map(\.hauptBereich), n <= 4 ? [n, nil] : [nil, n])
            // Ein einziger Versatz für alle Rahmen: Bereiche, Blöcke, Parks, ungeteilte, Nachbarn.
            func alle(_ g: Gesamtaufteilung) -> [CGPoint] {
                g.teile.flatMap { $0.bereiche.map(\.rahmen.origin) + [$0.block.origin, $0.parkRahmen.origin] + $0.andere.map(\.ursprung) }
                    + g.ungeteilte.map(\.ursprung)
            }
            let versatz = zip(alle(g), alle(v)).map { CGPoint(x: $1.x - $0.x, y: $1.y - $0.y) }
            XCTAssertTrue(versatz.allSatisfy { $0 == versatz[0] }, "n = \(n)")
            // Ein Plan daraus hat genau einen Eintrag bei (0,0).
            let plan = halterplan(v, millimeter: [:])
            XCTAssertEqual(plan.neu.filter { $0.ursprung == .zero }.count + plan.bestehende.filter { $0.ursprung == .zero }.count, 1)
            XCTAssertEqual(v.mitHauptbereich(n), v)
        }
        XCTAssertEqual(g.mitHauptbereich(99), g)
    }

    /// Bei einem Hauptbildschirm mit Kanten wandern auch die Kanten mit; der heutige Hauptbereich ergibt die heutige Rechnung.
    func test_mitHauptbereich_kantenUndHeutigerBereich() throws {
        let g = try berechneGesamtaufteilung(monitore: [monitor(3, CGRect(x: 0, y: 0, width: 2880, height: 1620), haupt: true)],
                                             wahl: [Teilwahl(uuid: "U3", form: Teilung.vier.form, stufe: .wieHeute)])
        XCTAssertEqual(g.mitHauptbereich(3), g)
        let v = g.mitHauptbereich(2)
        XCTAssertEqual(g.teile[0].kanten.map(\.y), [0])
        XCTAssertEqual(v.teile[0].kanten.map(\.y), [810])
        XCTAssertEqual(v.teile[0].kanten.map(\.xVon), [-1440])
    }
}
