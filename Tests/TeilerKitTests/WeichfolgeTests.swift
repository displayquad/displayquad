import XCTest
import TeilerKit

/// Überzählige Bereiche nach `steht` einzeln freigeben (plaene/monitor-faellt-weg.md §4, 28). Zeiten in Sekunden, frei gewählt.
final class WeichfolgeTests: XCTestCase {
    /// Monitor 2 und Bereich 20 bleiben, 11 und 12 weichen.
    private let alle: [UInt32] = [2, 11, 12, 20]

    func test_hoechsteNummerZuerstMitAbstand() {
        var folge = Weichfolge()
        XCTAssertFalse(folge.beschaeftigt)
        XCTAssertEqual(folge.schritt(jetzt: 99, aktive: alle, wach: true), .nichts)
        folge.merke([1: 11, 2: 12], ab: 100)
        XCTAssertTrue(folge.beschaeftigt)
        XCTAssertEqual(folge.schritt(jetzt: 100.75, aktive: alle, wach: true), .nichts)
        XCTAssertEqual(folge.schritt(jetzt: 101, aktive: alle, wach: true), .freigeben(nummer: 2, id: 12))
        // Nie zwei gleichzeitig: 11 wartet, bis 12 verschwunden ist und 1 s Ruhe war.
        XCTAssertEqual(folge.schritt(jetzt: 102.25, aktive: alle, wach: true), .nichts)
        XCTAssertEqual(folge.schritt(jetzt: 102.5, aktive: [2, 11, 20], wach: true), .weg(nummer: 2, id: 12, nach: 1.5))
        XCTAssertEqual(folge.schritt(jetzt: 103.25, aktive: [2, 11, 20], wach: true), .nichts)
        XCTAssertEqual(folge.schritt(jetzt: 103.5, aktive: [2, 11, 20], wach: true), .freigeben(nummer: 1, id: 11))
        XCTAssertTrue(folge.beschaeftigt)
        XCTAssertEqual(folge.schritt(jetzt: 104, aktive: [2, 20], wach: true), .weg(nummer: 1, id: 11, nach: 0.5))
        XCTAssertFalse(folge.beschaeftigt)
        XCTAssertEqual(folge.schritt(jetzt: 110, aktive: [2, 20], wach: true), .nichts)
    }

    func test_neuesStehtVerschiebtAuchOhneNeue() {
        var folge = Weichfolge()
        folge.merke([1: 11], ab: 100)
        folge.merke([1: 11], ab: 100.75)
        XCTAssertEqual(folge.schritt(jetzt: 101.5, aktive: alle, wach: true), .nichts)
        XCTAssertEqual(folge.schritt(jetzt: 101.75, aktive: alle, wach: true), .freigeben(nummer: 1, id: 11))
    }

    /// `merke` nennt immer alle: Was die neue Soll-Lage wieder braucht, wird nicht freigegeben.
    func test_merkeErsetzt() {
        var folge = Weichfolge()
        folge.merke([1: 11, 2: 12], ab: 100)
        folge.merke([1: 11], ab: 100)
        XCTAssertEqual(folge.schritt(jetzt: 101, aktive: alle, wach: true), .freigeben(nummer: 1, id: 11))
    }

    func test_schlafendGibtNichtsFrei() {
        var folge = Weichfolge()
        folge.merke([1: 11], ab: 100)
        XCTAssertEqual(folge.schritt(jetzt: 105, aktive: alle, wach: false), .nichts)
        XCTAssertTrue(folge.beschaeftigt)
        XCTAssertEqual(folge.schritt(jetzt: 105.25, aktive: alle, wach: true), .freigeben(nummer: 1, id: 11))
    }

    /// Leere oder unlesbare Liste sagt nichts über den Bereich: weder weg noch hängend.
    func test_leereListeSagtNichts() {
        var folge = Weichfolge()
        folge.merke([1: 11], ab: 100)
        XCTAssertEqual(folge.schritt(jetzt: 101, aktive: alle, wach: true), .freigeben(nummer: 1, id: 11))
        XCTAssertEqual(folge.schritt(jetzt: 101.5, aktive: [], wach: false), .nichts)
        XCTAssertEqual(folge.schritt(jetzt: 105, aktive: nil, wach: false), .nichts)
        XCTAssertEqual(folge.schritt(jetzt: 105.5, aktive: [2, 20], wach: true), .weg(nummer: 1, id: 11, nach: 4.5))
    }

    func test_haengerEinmalGemeldetUndSpaeterDochWeg() {
        var folge = Weichfolge()
        folge.merke([1: 11, 2: 12], ab: 100)
        XCTAssertEqual(folge.schritt(jetzt: 101, aktive: alle, wach: true), .freigeben(nummer: 2, id: 12))
        XCTAssertEqual(folge.schritt(jetzt: 103.75, aktive: alle, wach: true), .nichts)
        XCTAssertEqual(folge.schritt(jetzt: 104, aktive: alle, wach: true), .haengt(nummer: 2, id: 12))
        XCTAssertEqual(folge.schritt(jetzt: 104.25, aktive: alle, wach: true), .nichts)
        XCTAssertEqual(folge.schritt(jetzt: 130, aktive: alle, wach: true), .nichts)
        XCTAssertEqual(folge.schritt(jetzt: 131, aktive: [2, 11, 20], wach: true), .weg(nummer: 2, id: 12, nach: 30))
        XCTAssertEqual(folge.schritt(jetzt: 132, aktive: [2, 11, 20], wach: true), .freigeben(nummer: 1, id: 11))
    }

    /// Zweites Kabel, während ein Bereich noch unterwegs ist: erst der, dann nach 1 s der höchste der neuen Liste.
    func test_zweitesMerkeWaehrendEinerUnterwegsIst() {
        var folge = Weichfolge()
        folge.merke([1: 11, 2: 12], ab: 100)
        XCTAssertEqual(folge.schritt(jetzt: 101, aktive: alle, wach: true), .freigeben(nummer: 2, id: 12))
        folge.merke([1: 11, 3: 20], ab: 101.25)
        XCTAssertEqual(folge.schritt(jetzt: 102.5, aktive: alle, wach: true), .nichts)
        XCTAssertEqual(folge.schritt(jetzt: 102.75, aktive: [2, 11, 20], wach: true), .weg(nummer: 2, id: 12, nach: 1.75))
        XCTAssertEqual(folge.schritt(jetzt: 103.5, aktive: [2, 11, 20], wach: true), .nichts)
        XCTAssertEqual(folge.schritt(jetzt: 103.75, aktive: [2, 11, 20], wach: true), .freigeben(nummer: 3, id: 20))
    }
}
