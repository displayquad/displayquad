import CoreGraphics
import Foundation
import XCTest
@testable import TeilerKit

/// Gemeinsame Typen des Ausbaus (plaene/ausbau-freie-aufteilung.md): Teilform, Vorlagen, Monitorset, Platz.
final class TypenAusbauTests: XCTestCase {
    private func s(_ z: Int, _ b: Int) -> Teilform.Spalte { Teilform.Spalte(zwoelftel: z, bereiche: b) }

    func testVorlagenSindGueltigUndUmkehrbar() {
        for t in Teilung.allCases {
            XCTAssertTrue(t.form.istGueltig, "\(t)")
            XCTAssertEqual(t.form.anzahl, t.anzahl, "\(t)")
            XCTAssertEqual(Teilung(form: t.form), t)
        }
        XCTAssertEqual(Teilung.dreiGrossLinks.form, Teilform([s(6, 1), s(6, 2)]))
        XCTAssertEqual(Teilung.dreiGrossRechts.form, Teilform([s(6, 2), s(6, 1)]))
        XCTAssertNil(Teilung(form: Teilform([s(3, 2), s(6, 1), s(3, 2)])))   // sein Beispiel: links zwei, Mitte lang, rechts zwei
    }

    func testGueltigkeit() {
        XCTAssertTrue(Teilform([s(3, 2), s(6, 1), s(3, 2)]).istGueltig)
        XCTAssertTrue(Teilform([s(4, 3), s(4, 3), s(4, 3)]).istGueltig)        // 9 = Höchstzahl je Monitor
        XCTAssertTrue(Teilform([s(12, 2)]).istGueltig)                        // eine Spalte, zwei übereinander
        XCTAssertFalse(Teilform([s(12, 1)]).istGueltig)                       // ungeteilt ist keine Teilform
        XCTAssertFalse(Teilform([]).istGueltig)
        XCTAssertTrue(Teilform([s(2, 1), s(10, 1)]).istGueltig)               // schmaler als ¼: die Mindestgröße prüft die Rechnung
        XCTAssertFalse(Teilform([s(6, 1), s(5, 1)]).istGueltig)               // Summe ≠ 12
        XCTAssertFalse(Teilform([s(6, 4), s(6, 1)]).istGueltig)               // mehr als 3 übereinander
        XCTAssertFalse(Teilform([s(3, 1), s(3, 1), s(3, 1), s(3, 1)]).istGueltig)   // mehr als 3 Spalten
        XCTAssertEqual(Teilform([s(4, 3), s(4, 3), s(4, 3)]).anzahl, Teilform.hoechstensJeMonitor)
    }

    func testMonitorsetIstUnabhaengigVonReihenfolge() {
        let a = Monitorset(uuids: ["B", "A", "", "B"])
        XCTAssertEqual(a.uuids, ["A", "B"])
        XCTAssertEqual(a, Monitorset(uuids: ["A", "B"]))
        XCTAssertEqual(a.schluessel, "A+B")
        XCTAssertNotEqual(a, Monitorset(uuids: ["A"]))                       // Büro: MacBook + ein Monitor = anderes Set
    }

    func testPlatzBereichszahlenVonLinksNachRechtsUndCodable() throws {
        let platz = Platz(monitore: [
            .init(uuid: "R", rahmen: CGRect(x: 2880, y: 0, width: 2880, height: 1620), form: Teilung.vier.form, stufe: .mehr),
            .init(uuid: "M", rahmen: CGRect(x: 1000, y: 1620, width: 1512, height: 982), form: nil, stufe: .wieHeute),
            .init(uuid: "L", rahmen: CGRect(x: 0, y: 0, width: 2880, height: 1620),
                  form: Teilform([s(3, 2), s(6, 1), s(3, 2)]), stufe: .wieHeute),
        ], zeit: Date(timeIntervalSince1970: 1_000))
        XCTAssertEqual(platz.bereichszahlen, [5, 4])
        XCTAssertEqual(platz.anzahl, 9)
        let daten = try JSONEncoder().encode(platz)
        XCTAssertEqual(try JSONDecoder().decode(Platz.self, from: daten), platz)
    }

    func testAufteilungTraegtFormUndVorlage() {
        let m = Monitor(id: 1, uuid: "U", name: "", rahmen: CGRect(x: 0, y: 0, width: 1000, height: 800), faktor: 1,
                        istHaupt: true, istEingebaut: false, istGespiegelt: false, bildrate: 60)
        let a = Aufteilung(monitor: m, teilung: .dreiGrossRechts, stufe: .wieHeute, bereiche: [], block: .zero,
                           parkRahmen: .zero, kanten: [], andere: [], hauptBereich: nil)
        XCTAssertEqual(a.form, Teilung.dreiGrossRechts.form)
        XCTAssertEqual(a.teilung, .dreiGrossRechts)
        var b = a
        b.form = Teilform([s(3, 2), s(6, 1), s(3, 2)])
        XCTAssertNil(b.teilung)
    }
}
