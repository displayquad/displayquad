import XCTest
import CoreGraphics
@testable import TeilerKit

final class HinweisortTests: XCTestCase {
    typealias B = (id: UInt32, rahmen: CGRect, gedacht: Bool)
    static let haupt: B = (1, CGRect(x: 0, y: 0, width: 1512, height: 982), false)
    static let rechts: B = (2, CGRect(x: 1512, y: 0, width: 2560, height: 1440), false)
    static let bereich: B = (9, CGRect(x: 4072, y: 0, width: 1280, height: 720), true)

    func test_zeiger_auf_anderem_echten_bildschirm() {
        let o = Hinweisort.waehle(zeiger: CGPoint(x: 100, y: 100), bildschirme: [Self.haupt, Self.rechts],
                                  geteilte: [2], haupt: 1)
        XCTAssertEqual(o, 1)
        let p = Hinweisort.waehle(zeiger: CGPoint(x: 2000, y: 100), bildschirme: [Self.haupt, Self.rechts],
                                  geteilte: [], haupt: 1)
        XCTAssertEqual(p, 2)
    }

    func test_zeiger_auf_geteiltem_monitor_gibt_hauptbildschirm() {
        let o = Hinweisort.waehle(zeiger: CGPoint(x: 2000, y: 100), bildschirme: [Self.haupt, Self.rechts],
                                  geteilte: [2], haupt: 1)
        XCTAssertEqual(o, 1)
    }

    func test_haupt_ist_gedacht_zeiger_auf_bereich_gibt_ersten_uebrigen_echten() {
        let gedachtHaupt: B = (1, CGRect(x: 0, y: 0, width: 1512, height: 982), true)
        let o = Hinweisort.waehle(zeiger: CGPoint(x: 100, y: 100), bildschirme: [gedachtHaupt, Self.bereich, Self.rechts],
                                  geteilte: [], haupt: 1)
        XCTAssertEqual(o, 2)
    }

    func test_zeiger_nil_gibt_hauptbildschirm() {
        let o = Hinweisort.waehle(zeiger: nil, bildschirme: [Self.rechts, Self.haupt], geteilte: [], haupt: 1)
        XCTAssertEqual(o, 1)
    }

    // Rückfall (Feinschliff T1): kein ungeteilter echter Bildschirm da → echte geteilte Monitore, gleiche Vorrangregel.
    static let linksStudio: B = (5, CGRect(x: -2560, y: 0, width: 2560, height: 1440), false)
    static let rechtsStudio: B = (7, CGRect(x: 0, y: 0, width: 2560, height: 1440), false)

    func test_nur_geteilte_echte_zeiger_monitor_gewinnt() {
        for liste in [[Self.linksStudio, Self.rechtsStudio, Self.bereich], [Self.bereich, Self.rechtsStudio, Self.linksStudio]] {
            let o = Hinweisort.waehle(zeiger: CGPoint(x: -100, y: 100), bildschirme: liste, geteilte: [5, 7], haupt: 7)
            XCTAssertEqual(o, 5)
        }
    }

    func test_nur_geteilte_echte_ohne_zeigertreffer_gibt_hauptbildschirm() {
        for liste in [[Self.linksStudio, Self.rechtsStudio], [Self.rechtsStudio, Self.linksStudio]] {
            XCTAssertEqual(Hinweisort.waehle(zeiger: CGPoint(x: 9000, y: 9000), bildschirme: liste, geteilte: [5, 7], haupt: 7), 7)
            XCTAssertEqual(Hinweisort.waehle(zeiger: nil, bildschirme: liste, geteilte: [5, 7], haupt: 7), 7)
        }
    }

    func test_nur_geteilte_echte_weder_zeiger_noch_haupt_gibt_kleinste_id_in_jeder_reihenfolge() {
        let eins = Hinweisort.waehle(zeiger: nil, bildschirme: [Self.linksStudio, Self.rechtsStudio, Self.bereich],
                                     geteilte: [5, 7], haupt: 99)
        let zwei = Hinweisort.waehle(zeiger: nil, bildschirme: [Self.rechtsStudio, Self.bereich, Self.linksStudio],
                                     geteilte: [5, 7], haupt: 99)
        XCTAssertEqual(eins, 5)
        XCTAssertEqual(zwei, 5)
    }

    func test_gedachte_werden_nie_gewaehlt_auch_wenn_zeiger_oder_haupt_darauf() {
        // Rückfall-Weg: Zeiger im Bereich (id 9), Haupt = gedachter 9 → trotzdem der echte geteilte.
        let o = Hinweisort.waehle(zeiger: CGPoint(x: 4100, y: 100), bildschirme: [Self.bereich, Self.rechts],
                                  geteilte: [2], haupt: 9)
        XCTAssertEqual(o, 2)
        // Normaler Weg: Zeiger im Bereich, Haupt gedacht → ungeteilter echter.
        let p = Hinweisort.waehle(zeiger: CGPoint(x: 4100, y: 100), bildschirme: [Self.bereich, Self.haupt],
                                  geteilte: [], haupt: 9)
        XCTAssertEqual(p, 1)
    }

    func test_nur_gedachte_oder_leere_liste_gibt_nil() {
        XCTAssertNil(Hinweisort.waehle(zeiger: CGPoint(x: 4100, y: 100), bildschirme: [Self.bereich], geteilte: [], haupt: 9))
        XCTAssertNil(Hinweisort.waehle(zeiger: nil, bildschirme: [Self.bereich], geteilte: [9], haupt: 9))
        XCTAssertNil(Hinweisort.waehle(zeiger: nil, bildschirme: [], geteilte: [], haupt: 1))
    }

    func test_ungeteilter_echter_vorhanden_geteilte_bleiben_aussen_vor() {
        // Heutiges Ergebnis unverändert: der geteilte Monitor 2 trägt den Zeiger, gewählt wird trotzdem der ungeteilte (erster der Liste).
        let o = Hinweisort.waehle(zeiger: CGPoint(x: 2000, y: 100), bildschirme: [Self.rechts, Self.haupt],
                                  geteilte: [2], haupt: 99)
        XCTAssertEqual(o, 1)
    }
}

// Plan „Hinweisfenster“ 1.3 H3: der bisherige Bildschirm bleibt, solange er in der Stufe liegt, aus der die Regel wählt.
extension HinweisortTests {
    func test_bisher_bleibt_in_der_stufe_auch_wenn_zeiger_woanders() {
        // ungeteilte echte: 1 und 2; Zeiger auf 2, bisher 1 → bleibt 1 (kein Springen)
        let o = Hinweisort.waehle(zeiger: CGPoint(x: 2000, y: 100), bildschirme: [Self.haupt, Self.rechts],
                                  geteilte: [], haupt: 1, bisher: 1)
        XCTAssertEqual(o, 1)
        // Rückfall-Stufe (alle echten geteilt, Deckel zu): bisher 7 bleibt, auch wenn Zeiger auf 5
        let p = Hinweisort.waehle(zeiger: CGPoint(x: -100, y: 100), bildschirme: [Self.linksStudio, Self.rechtsStudio],
                                  geteilte: [5, 7], haupt: 5, bisher: 7)
        XCTAssertEqual(p, 7)
    }

    func test_bisher_wechselt_wenn_ungeteilter_frei_wird_oder_bisher_gedacht_oder_weg() {
        // bisher auf geteiltem 2, jetzt ist der ungeteilte 1 da → Regel verlangt die obere Stufe → 1
        let o = Hinweisort.waehle(zeiger: nil, bildschirme: [Self.haupt, Self.rechts], geteilte: [2], haupt: 1, bisher: 2)
        XCTAssertEqual(o, 1)
        // bisher ist ein gedachter Bereich → nie gewählt
        let p = Hinweisort.waehle(zeiger: nil, bildschirme: [Self.bereich, Self.rechts], geteilte: [], haupt: 2, bisher: 9)
        XCTAssertEqual(p, 2)
        // bisher nicht mehr da → Regel wie heute
        let q = Hinweisort.waehle(zeiger: nil, bildschirme: [Self.rechts, Self.haupt], geteilte: [], haupt: 1, bisher: 42)
        XCTAssertEqual(q, 1)
    }
}
