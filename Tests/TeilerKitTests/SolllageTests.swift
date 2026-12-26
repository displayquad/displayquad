import CoreGraphics
import XCTest
@testable import TeilerKit

/// „Umstellen“ beim Zu- und Aufklappen, an der Anordnung vom 13.12.2026 (zwei Studios über dem MacBook, 3 + 4 Bereiche).
final class SolllageTests: XCTestCase {
    private func monitor(_ id: UInt32, _ x: CGFloat, _ y: CGFloat, _ b: CGFloat, _ h: CGFloat, haupt: Bool = false) -> Monitor {
        Monitor(id: id, uuid: "U\(id)", name: "", rahmen: CGRect(x: x, y: y, width: b, height: h), faktor: 2, istHaupt: haupt,
                istEingebaut: id == 1, istGespiegelt: false, bildrate: 60)
    }
    private var startlage: [Monitor] {
        [monitor(1, 0, 0, 1512, 982, haupt: true), monitor(2, -2725, -1620, 2880, 1620), monitor(3, 166, -1620, 2880, 1620)]
    }
    private let wahl = [
        Teilwahl(uuid: "U2", form: Teilform([.init(zwoelftel: 8, bereiche: 1), .init(zwoelftel: 4, bereiche: 2)]), stufe: .groesser),
        Teilwahl(uuid: "U3", form: Teilform([.init(zwoelftel: 3, bereiche: 1), .init(zwoelftel: 3, bereiche: 1), .init(zwoelftel: 6, bereiche: 2)]),
                 stufe: .wieHeute),
    ]
    private func gebaut() throws -> Gesamtaufteilung { try berechneGesamtaufteilung(monitore: startlage, wahl: wahl) }
    private func ursprung(_ g: Gesamtaufteilung) -> [Int: CGPoint] {
        Dictionary(uniqueKeysWithValues: g.teile.flatMap(\.bereiche).map { ($0.nummer, $0.rahmen.origin) })
    }

    func test_startWieGemessen() throws {
        let g = try gebaut()
        XCTAssertEqual(ursprung(g)[1], CGPoint(x: -2405, y: -1440))
        XCTAssertEqual(ursprung(g)[3], CGPoint(x: -698, y: -720))
        XCTAssertEqual(g.parkplaetze.map(\.origin), [CGPoint(x: -5285, y: -3060), CGPoint(x: 3046, y: -3240)])
    }

    func test_deckelZu_bereich3WirdHauptbildschirm() throws {
        let soll = try XCTUnwrap(solllage(startlage: startlage, vorhandene: [2, 3], gebaut: gebaut(), haupt: .bereich(3)))
        XCTAssertEqual(ursprung(soll.gesamt), [
            1: CGPoint(x: -1707, y: -720), 2: CGPoint(x: 0, y: -720), 3: .zero, 4: CGPoint(x: 853, y: -720),
            5: CGPoint(x: 1573, y: -720), 6: CGPoint(x: 2293, y: -720), 7: CGPoint(x: 2293, y: 90),
        ])
        XCTAssertEqual(soll.gesamt.parkplaetze.map(\.origin), [CGPoint(x: -4587, y: -2340), CGPoint(x: 3733, y: -2340)])
        XCTAssertEqual(soll.gesamt.hauptBereich, 3)
        XCTAssertEqual(soll.gesamt.ungeteilte, [])
        // Rückweg: die beiden Studios ohne Lücke, genau eines bei (0,0).
        XCTAssertEqual(soll.monitore.map(\.id), [2, 3])
        XCTAssertEqual(soll.monitore.map(\.rahmen.origin), [CGPoint(x: -2880, y: 0), .zero])
        XCTAssertEqual(soll.monitore.map(\.istHaupt), [false, true])
    }

    func test_deckelAuf_wiederDieStartlage() throws {
        let g = try gebaut()
        XCTAssertEqual(solllage(startlage: startlage, vorhandene: [1, 2, 3], gebaut: g, haupt: .ungeteilt(1)), Solllage(monitore: startlage, gesamt: g))
    }

    /// Jede Wahl, die macOS treffen kann: genau ein Bildschirm bei (0,0), nichts überlappt.
    func test_jederBereichAlsHauptbildschirm() throws {
        let g = try gebaut()
        for vorhandene: Set<UInt32> in [[2, 3], [1, 2, 3]] {
            for n in 1...7 {
                let soll = try XCTUnwrap(solllage(startlage: startlage, vorhandene: vorhandene, gebaut: g, haupt: .bereich(n)))
                let rahmen = soll.gesamt.teile.flatMap(\.bereiche).map(\.rahmen) + soll.gesamt.parkplaetze + soll.gesamt.ungeteilte.map(\.rahmen)
                XCTAssertEqual(rahmen.filter { $0.origin == .zero }.count, 1)
                for (i, a) in rahmen.enumerated() { for b in rahmen.dropFirst(i + 1) { XCTAssertTrue(a.intersection(b).isEmpty, "\(a) \(b)") } }
            }
        }
    }

    func test_einMonitorIstEineReineVerschiebung() throws {
        let zwei = [monitor(1, 0, 0, 1512, 982, haupt: true), monitor(2, -684, -1620, 2880, 1620)]
        let g = try berechneGesamtaufteilung(monitore: zwei, wahl: [Teilwahl(uuid: "U2", form: Teilung.vier.form, stufe: .wieHeute)])
        let soll = try XCTUnwrap(solllage(startlage: zwei, vorhandene: [2], gebaut: g, haupt: .bereich(4)))
        let versatz = zip(g.teile[0].bereiche, soll.gesamt.teile[0].bereiche).map { CGPoint(x: $1.rahmen.minX - $0.rahmen.minX, y: $1.rahmen.minY - $0.rahmen.minY) }
        XCTAssertEqual(Set(versatz.map(\.x)).count, 1)
        XCTAssertEqual(Set(versatz.map(\.y)).count, 1)
        XCTAssertEqual(soll.gesamt.teile[0].bereiche[3].rahmen.origin, .zero)
        XCTAssertEqual(soll.monitore.map(\.rahmen.origin), [.zero])
    }

    func test_nichtRechenbar() throws {
        let g = try gebaut()
        XCTAssertNil(solllage(startlage: startlage, vorhandene: [2, 3, 7], gebaut: g, haupt: .bereich(3)), "unbekannter Bildschirm")
        XCTAssertNil(solllage(startlage: startlage, vorhandene: [1, 3], gebaut: g, haupt: .ungeteilt(1)), "ein geteilter Monitor fehlt")
        XCTAssertNil(solllage(startlage: startlage, vorhandene: [2, 3], gebaut: g, haupt: .ungeteilt(1)), "Hauptbildschirm ist nicht da")
        XCTAssertNil(solllage(startlage: startlage, vorhandene: [2, 3], gebaut: g, haupt: .bereich(8)), "Bereich gibt es nicht")
        // Andere Stufe, also andere Größen: Aufnahme und Ausgabe liefen falsch weiter.
        var andere = g
        andere.teile[0].stufe = .wieHeute
        XCTAssertNil(solllage(startlage: startlage, vorhandene: [2, 3], gebaut: andere, haupt: .bereich(3)))
    }

    // MARK: - Ein geteilter Monitor fällt weg (gemessen 24.12.2026 mittags: MacBook 1, links 2, rechts 5)

    private var dreiMonitore: [Monitor] {
        [monitor(1, 0, 0, 1512, 982, haupt: true), monitor(2, -2725, -1620, 2880, 1620), monitor(5, 166, -1620, 2880, 1620)]
    }
    /// Links 1 und 2, MacBook 3 und 4, rechts 5, 6 und 7.
    private func dreiGeteilt() throws -> Gesamtaufteilung {
        func form(_ zwoelftel: [Int]) -> Teilform { Teilform(zwoelftel.map { .init(zwoelftel: $0, bereiche: 1) }) }
        return try berechneGesamtaufteilung(monitore: dreiMonitore, wahl: [
            Teilwahl(uuid: "U1", form: form([8, 4]), stufe: .amMeisten), Teilwahl(uuid: "U2", form: form([8, 4]), stufe: .groesser),
            Teilwahl(uuid: "U5", form: form([3, 3, 6]), stufe: .groesser),
        ])
    }
    private func pruefeLage(_ g: Gesamtaufteilung, zeile: UInt = #line) {
        let rahmen = g.teile.flatMap(\.bereiche).map(\.rahmen) + g.parkplaetze + g.ungeteilte.map(\.rahmen)
        XCTAssertEqual(rahmen.filter { $0.origin == .zero }.count, 1, line: zeile)
        for (i, a) in rahmen.enumerated() { for b in rahmen.dropFirst(i + 1) { XCTAssertTrue(a.intersection(b).isEmpty, "\(a) \(b)", line: zeile) } }
    }

    func test_ohne_nimmtTeileHerausUndBehaeltNummern() throws {
        let g = try dreiGeteilt()
        XCTAssertEqual(g.teile.map(\.monitor.id), [2, 1, 5])
        XCTAssertEqual(g.hauptBereich, 3)
        let ohneMacBook = g.ohne([1])
        XCTAssertEqual(ohneMacBook.teile, [g.teile[0], g.teile[2]])
        XCTAssertEqual(ohneMacBook.wahl.map(\.uuid), ["U2", "U5"])
        XCTAssertNil(ohneMacBook.hauptBereich)                    // Bereich 3 ging mit
        XCTAssertEqual(g.ohne([5, 9]).hauptBereich, 3)            // 9 gibt es nicht
        XCTAssertEqual(g.ohne([]), g)
    }

    func test_macBookFaelltWeg_nummernBleiben() throws {
        let rest = try dreiGeteilt().ohne([1])
        let soll = try XCTUnwrap(solllage(startlage: dreiMonitore, vorhandene: [2, 5], gebaut: rest, haupt: nil))
        XCTAssertEqual(soll.gesamt.teile.map { $0.bereiche.map(\.nummer) }, [[1, 2], [5, 6, 7]])
        let haupt = try XCTUnwrap(soll.gesamt.hauptBereich)
        XCTAssertEqual(ursprung(soll.gesamt)[haupt], .zero)
        XCTAssertEqual(soll.gesamt.teile.compactMap(\.hauptBereich), [haupt])
        pruefeLage(soll.gesamt)

        // Die Hauptwahl meint die alten Nummern: 6 ist der mittlere Bereich rechts, 3 ging mit dem MacBook.
        for n in [1, 2, 5, 6, 7] {
            let s = try XCTUnwrap(solllage(startlage: dreiMonitore, vorhandene: [2, 5], gebaut: rest, haupt: .bereich(n)))
            XCTAssertEqual(s.gesamt.hauptBereich, n)
            XCTAssertEqual(ursprung(s.gesamt)[n], .zero)
            pruefeLage(s.gesamt)
        }
        let sechs = try XCTUnwrap(solllage(startlage: dreiMonitore, vorhandene: [2, 5], gebaut: rest, haupt: .bereich(6)))
        XCTAssertEqual(sechs.gesamt.teile[1].bereiche[1].rahmen.origin, .zero)
        XCTAssertNil(solllage(startlage: dreiMonitore, vorhandene: [2, 5], gebaut: rest, haupt: .bereich(3)))
    }

    /// Beide Kabel nacheinander: erst das MacBook, dann der linke Monitor; der zweite Schritt rechnet auf der Lage des ersten weiter.
    func test_zweimalHintereinanderVerkleinern() throws {
        let eins = try XCTUnwrap(solllage(startlage: dreiMonitore, vorhandene: [2, 5], gebaut: dreiGeteilt().ohne([1]), haupt: nil))
        let zwei = try XCTUnwrap(solllage(startlage: dreiMonitore, vorhandene: [5], gebaut: eins.gesamt.ohne([2]), haupt: nil))
        XCTAssertEqual(zwei.gesamt.teile.flatMap(\.bereiche).map(\.nummer), [5, 6, 7])
        XCTAssertEqual(zwei.gesamt.hauptBereich.flatMap { ursprung(zwei.gesamt)[$0] }, .zero)
        pruefeLage(zwei.gesamt)
    }

    /// Beide Studios nacheinander ab, in jeder Reihenfolge; das MacBook bleibt mit seinen Bereichen 3 und 4 und der Hauptrolle.
    func test_beideStudiosNacheinander_macBookBleibt() throws {
        for (erstes, zweites) in [(UInt32(2), UInt32(5)), (5, 2)] {
            let eins = try XCTUnwrap(solllage(startlage: dreiMonitore, vorhandene: [1, zweites], gebaut: dreiGeteilt().ohne([erstes]), haupt: .bereich(3)))
            pruefeLage(eins.gesamt)
            let zwei = try XCTUnwrap(solllage(startlage: dreiMonitore, vorhandene: [1], gebaut: eins.gesamt.ohne([zweites]), haupt: .bereich(3)))
            XCTAssertEqual(zwei.gesamt.teile.flatMap(\.bereiche).map(\.nummer), [3, 4])
            XCTAssertEqual(ursprung(zwei.gesamt)[3], .zero)
            pruefeLage(zwei.gesamt)
        }
    }

    /// Nur die Studios geteilt, das rechte fällt weg: Hauptbildschirm bleibt das ungeteilte MacBook.
    func test_studioFaelltWeg_macBookUngeteilt() throws {
        let g = try berechneGesamtaufteilung(monitore: dreiMonitore, wahl: dreiGeteilt().ohne([1]).wahl)
        for haupt in [Hauptwahl.ungeteilt(1), nil] {
            let soll = try XCTUnwrap(solllage(startlage: dreiMonitore, vorhandene: [1, 2], gebaut: g.ohne([5]), haupt: haupt))
            XCTAssertEqual(soll.gesamt.teile.flatMap(\.bereiche).map(\.nummer), [1, 2])
            XCTAssertNil(soll.gesamt.hauptBereich)
            XCTAssertEqual(soll.gesamt.ungeteilte.map(\.id), [1])
            XCTAssertEqual(soll.gesamt.ungeteilte.map(\.ursprung), [.zero])
            pruefeLage(soll.gesamt)
        }
    }

    /// Der Rückweg im Halter bleibt immer die ganze Startlage; `restlage` macht daraus für jede Teilmenge denselben wie `solllage`.
    func test_ganzeStartlageTaugtAlsRueckweg() throws {
        let g = try dreiGeteilt()
        let ganz = try XCTUnwrap(halterplan(g, millimeter: [:]).rueckweg)
        for vorhandene: Set<UInt32> in [[1], [2], [5], [1, 2], [1, 5], [2, 5], [1, 2, 5]] {
            let soll = try XCTUnwrap(solllage(startlage: dreiMonitore, vorhandene: vorhandene,
                                              gebaut: g.ohne(Set([1, 2, 5]).subtracting(vorhandene)), haupt: nil), "\(vorhandene)")
            XCTAssertEqual(restlage(rueckweg: ganz, vorhandene: vorhandene).sorted { $0.id < $1.id }, soll.rueckweg, "\(vorhandene)")
        }
    }
}
