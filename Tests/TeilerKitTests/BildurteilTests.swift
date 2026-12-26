import XCTest
@testable import TeilerKit

final class BildurteilTests: XCTestCase {
    private func z(_ swap: Int64?, _ scanout: Int64, _ updates: Int64) -> Bildzaehler {
        Bildzaehler(swap: swap, scanout: scanout, updates: updates)
    }

    private func istUnbestimmt(_ b: Bildbefund, file: StaticString = #filePath, line: UInt = #line) {
        if case .unbestimmt = b { return }
        XCTFail("erwartet unbestimmt, war \(b)", file: file, line: line)
    }

    // MARK: bildurteilExtern

    func test_extern_keinKanal_swapFehlt() {
        XCTAssertEqual(bildurteilExtern([]), .unbestimmt("Kanal-EXT/swap-fehlt"))
        XCTAssertEqual(bildurteilExtern([nil, nil, nil, nil]), .unbestimmt("Kanal-EXT/swap-fehlt"))
    }

    func test_extern_nurNullen_keineUebernahme() {
        XCTAssertEqual(bildurteilExtern([nil, 0, 0, nil]), .unbestimmt("extern: keine Uebernahme"))
    }

    func test_extern_summePositiv_lebt() {
        XCTAssertEqual(bildurteilExtern([0, 5, nil, nil]), .lebt)
        XCTAssertEqual(bildurteilExtern([nil, nil, nil, 1]), .lebt)
    }

    func test_extern_nieEingefroren() {
        let muster: [[Int64?]] = [[], [nil], [0], [0, 0, 0, 0], [nil, 0, nil, 0], [nil, nil, nil, nil], [3, 0], [0, 0, 0, 7]]
        for m in muster { XCTAssertNotEqual(bildurteilExtern(m), .eingefroren, "Muster \(m)") }
    }

    // MARK: bildurteil

    func test_urteil_heil_lebt() {
        XCTAssertEqual(bildurteil(z(82, 207, 3), bildwechselErzwungen: true), .lebt)
        XCTAssertEqual(bildurteil(z(82, 207, 3), bildwechselErzwungen: false), .lebt)
    }

    func test_urteil_nachDemStoerfall_eingefroren() {
        // belegt: 0 Übernahmen bei rund 24 Ausgaben je Sekunde; 72 = 3 s davon
        XCTAssertEqual(bildurteil(z(0, 72, 3), bildwechselErzwungen: true), .eingefroren)
    }

    func test_urteil_bildschirmAus_unbestimmt() {
        istUnbestimmt(bildurteil(z(0, 0, 3), bildwechselErzwungen: true))
    }

    func test_urteil_ohneAuffrischung_unbestimmt() {
        istUnbestimmt(bildurteil(z(0, 72, 0), bildwechselErzwungen: true))
    }

    func test_urteil_ohneSwapKanal_unbestimmt() {
        istUnbestimmt(bildurteil(z(nil, 72, 3), bildwechselErzwungen: true))
        istUnbestimmt(bildurteil(z(nil, 0, 0), bildwechselErzwungen: false))
    }

    func test_urteil_nichtErzwungen_unbestimmt() {
        istUnbestimmt(bildurteil(z(0, 72, 3), bildwechselErzwungen: false))
    }

    // MARK: Bildbefund

    func test_befund_ausgangUndWort() {
        XCTAssertEqual(Bildbefund.lebt.exitcode, 0)
        XCTAssertEqual(Bildbefund.eingefroren.exitcode, 2)
        XCTAssertEqual(Bildbefund.unbestimmt("x").exitcode, 3)
        XCTAssertEqual(Bildbefund.lebt.wort, "LEBT")
        XCTAssertEqual(Bildbefund.eingefroren.wort, "EINGEFROREN")
        XCTAssertEqual(Bildbefund.unbestimmt("x").wort, "UNBESTIMMT")
    }

    func test_ausProzess_passend() {
        XCTAssertEqual(Bildbefund.ausProzess(exitcode: 0, zeile: "LEBT uebernommen=82 in 3.0 s scanout=207"), .lebt)
        XCTAssertEqual(Bildbefund.ausProzess(exitcode: 2, zeile: "EINGEFROREN uebernommen=0 in 3.0 s scanout=72"),
                       .eingefroren)
    }

    func test_ausProzess_unpassend_unbestimmt() {
        istUnbestimmt(Bildbefund.ausProzess(exitcode: nil, zeile: "LEBT uebernommen=82 in 3.0 s"))
        istUnbestimmt(Bildbefund.ausProzess(exitcode: 0, zeile: ""))
        istUnbestimmt(Bildbefund.ausProzess(exitcode: 2, zeile: "LEBT uebernommen=82 in 3.0 s"))
        istUnbestimmt(Bildbefund.ausProzess(exitcode: 12, zeile: "LEBT uebernommen=82 in 3.0 s"))
        istUnbestimmt(Bildbefund.ausProzess(exitcode: 12, zeile: "EINGEFROREN uebernommen=0"))
    }

    func test_ausProzess_textNenntAusgangUndZeile() {
        guard case .unbestimmt(let text) = Bildbefund.ausProzess(exitcode: 12, zeile: "irgendwas") else {
            return XCTFail("erwartet unbestimmt")
        }
        XCTAssertTrue(text.contains("12"), text)
        XCTAssertTrue(text.contains("irgendwas"), text)
    }

    // MARK: Standwaechter

    func test_waechter_zweiNullenDannLebt_keinEreignis() {
        var w = Standwaechter()
        XCTAssertNil(w.sekunde(z(0, 24, 1)))
        XCTAssertNil(w.sekunde(z(0, 24, 1)))
        XCTAssertNil(w.sekunde(z(5, 24, 1)))
    }

    func test_waechter_dreiNullen_verdacht_dannWiederLebt() {
        var w = Standwaechter()
        XCTAssertNil(w.sekunde(z(0, 24, 1)))
        XCTAssertNil(w.sekunde(z(0, 24, 1)))
        XCTAssertEqual(w.sekunde(z(0, 24, 1)), .verdacht)
        XCTAssertNil(w.sekunde(z(0, 24, 1)))
        XCTAssertEqual(w.sekunde(z(5, 24, 1)), .wiederLebt)
        // danach kann erneut ein Verdacht gemeldet werden
        XCTAssertNil(w.sekunde(z(0, 24, 1)))
        XCTAssertNil(w.sekunde(z(0, 24, 1)))
        XCTAssertEqual(w.sekunde(z(0, 24, 1)), .verdacht)
    }

    func test_waechter_sekundeOhneAuffrischung_setztNichtZurueck() {
        var w = Standwaechter()
        XCTAssertNil(w.sekunde(z(0, 24, 1)))
        XCTAssertNil(w.sekunde(z(0, 0, 0)))
        XCTAssertNil(w.sekunde(z(0, 48, 2)))
        XCTAssertEqual(w.sekunde(z(0, 24, 1)), .verdacht)
    }

    func test_waechter_bildschirmSchlaeft_keinEreignis() {
        var w = Standwaechter()
        XCTAssertNil(w.sekunde(z(0, 0, 1)))
        XCTAssertNil(w.sekunde(z(0, 0, 1)))
        XCTAssertNil(w.sekunde(z(0, 0, 1)))
    }

    func test_waechter_scanoutNull_setztZaehlerZurueck_verdachtBleibt() {
        var w = Standwaechter()
        XCTAssertNil(w.sekunde(z(0, 24, 1)))
        XCTAssertNil(w.sekunde(z(0, 24, 1)))
        XCTAssertNil(w.sekunde(z(0, 0, 1)))     // Zähler 0
        XCTAssertNil(w.sekunde(z(0, 24, 1)))
        XCTAssertNil(w.sekunde(z(0, 24, 1)))
        XCTAssertEqual(w.sekunde(z(0, 24, 1)), .verdacht)
        XCTAssertNil(w.sekunde(z(nil, 24, 1)))  // Zähler 0, Verdacht bleibt
        XCTAssertNil(w.sekunde(z(0, 24, 1)))
        XCTAssertNil(w.sekunde(z(0, 24, 1)))
        XCTAssertNil(w.sekunde(z(0, 24, 1)))    // Verdacht läuft noch → kein zweites .verdacht
        XCTAssertEqual(w.sekunde(z(1, 24, 1)), .wiederLebt)
    }

    func test_waechter_eigeneSchwelle() {
        var w = Standwaechter(schwelle: 1)
        XCTAssertEqual(w.sekunde(z(0, 24, 1)), .verdacht)
    }
}
