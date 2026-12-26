import CoreGraphics
import XCTest
import TeilerKit

/// Teil B, B1 (plaene/teil-b-mehrere-monitore.md): Gesamtrechnung über mehrere geteilte Monitore.
/// Erwartungswerte der Fälle 1–4 und 7 aus dem Plan (von drei Prüfern unabhängig nachgerechnet); 5 und 6 im Bericht hergeleitet.
final class GesamtaufteilungTests: XCTestCase {
    // Sein Aufbau zu Hause (gemessen): MacBook Hauptbildschirm, zwei Studios auf seiner Oberkante, 11 Pt Lücke dazwischen.
    private let macbook = mon(1, 0, 0, 1512, 982, haupt: true)
    private let links = mon(4, -2725, -1620, 2880, 1620)
    private let rechts = mon(3, 166, -1620, 2880, 1620)
    private var zuhause: [Monitor] { [macbook, links, rechts] }
    // Büro: Monitor 1920 × 1080 oben links über dem MacBook (Faktor im Test 1).
    private let buero = mon(5, -679, -1080, 1920, 1080, faktor: 1)

    private let dreiMalDrei = Teilform([sp(4, 3), sp(4, 3), sp(4, 3)])

    // MARK: 1–4 Sein Aufbau (Planwerte)

    func test_1_beideWieHeute() throws {
        let g = try berechneGesamtaufteilung(monitore: zuhause, wahl: [
            Teilwahl(uuid: "3", form: Teilung.drei.form, stufe: .wieHeute),
            Teilwahl(uuid: "4", form: dreiMalDrei, stufe: .wieHeute),
        ])
        XCTAssertEqual(g.teile.map(\.monitor), [links, rechts])          // nach alter Lage, nicht nach Wahl-Reihenfolge
        XCTAssertEqual(g.teile.map(\.block), [links.rahmen, rechts.rahmen])
        XCTAssertEqual(g.parkplaetze, [rect(-5605, -3240, 2880, 1620), rect(3046, -3240, 2880, 1620)])
        XCTAssertEqual(g.ungeteilte, [Nachbar(id: 1, vorher: macbook.rahmen, ursprung: point(0, 0))])
        XCTAssertNil(g.hauptBereich)
        XCTAssertEqual(g.teile[0].bereiche.map(\.nummer), Array(1...9))
        XCTAssertEqual(g.teile[1].bereiche.map(\.nummer), [10, 11, 12])
        XCTAssertEqual(g.anzahl, 12)
        XCTAssertEqual(g.teile[0].bereiche.first?.rahmen, rect(-2725, -1620, 960, 540))
        XCTAssertEqual(g.teile[1].bereiche.map(\.rahmen), [
            rect(166, -1620, 960, 1620), rect(1126, -1620, 960, 1620), rect(2086, -1620, 960, 1620),
        ])
        XCTAssertEqual(g.teile.map(\.kanten), [[], []])
        // `andere` je Teil: ungeteilte an ihrem Ursprung, der andere geteilte an seinem Parkplatz, nach id.
        XCTAssertEqual(g.teile[0].andere, [
            Nachbar(id: 1, vorher: macbook.rahmen, ursprung: point(0, 0)),
            Nachbar(id: 3, vorher: rechts.rahmen, ursprung: point(3046, -3240)),
        ])
        XCTAssertEqual(g.teile[1].andere, [
            Nachbar(id: 1, vorher: macbook.rahmen, ursprung: point(0, 0)),
            Nachbar(id: 4, vorher: links.rahmen, ursprung: point(-5605, -3240)),
        ])
        XCTAssertEqual(g.wahl, [
            Teilwahl(uuid: "4", form: dreiMalDrei, stufe: .wieHeute),
            Teilwahl(uuid: "3", form: Teilung.drei.form, stufe: .wieHeute),
        ])
        pruefeInvarianten(g, zuhause, "Fall 1")
    }

    func test_2_beideMehr() throws {
        let g = try berechneGesamtaufteilung(monitore: zuhause, wahl: [
            Teilwahl(uuid: "4", form: dreiMalDrei, stufe: .mehr),
            Teilwahl(uuid: "3", form: Teilung.drei.form, stufe: .mehr),
        ])
        XCTAssertEqual(g.teile.map(\.block), [rect(-3046, -1800, 3201, 1800), rect(166, -1800, 3201, 1800)])
        XCTAssertEqual(g.parkplaetze.map(\.origin), [point(-5926, -3420), point(3367, -3420)])
        XCTAssertEqual(g.ungeteilte.map(\.ursprung), [point(0, 0)])
        XCTAssertNil(g.hauptBereich)
        XCTAssertEqual(g.teile.flatMap(\.bereiche).map(\.nummer), Array(1...12))
        pruefeInvarianten(g, zuhause, "Fall 2")
    }

    func test_3_linksMehrRechtsWieHeute() throws {
        let g = try berechneGesamtaufteilung(monitore: zuhause, wahl: [
            Teilwahl(uuid: "4", form: dreiMalDrei, stufe: .mehr),
            Teilwahl(uuid: "3", form: Teilung.drei.form, stufe: .wieHeute),
        ])
        XCTAssertEqual(g.teile.map(\.block), [rect(-3046, -1800, 3201, 1800), rechts.rahmen])
        XCTAssertEqual(g.parkplaetze.map(\.origin), [point(155, -3420), point(3046, -3240)])
        pruefeInvarianten(g, zuhause, "Fall 3")
    }

    func test_4_hauptbildschirmGeteilt_ursprungswechsel() throws {
        let g = try berechneGesamtaufteilung(monitore: zuhause, wahl: [
            Teilwahl(uuid: "4", form: dreiMalDrei, stufe: .mehr),
            Teilwahl(uuid: "1", form: Teilung.dreiGrossRechts.form, stufe: .mehr),
        ])
        XCTAssertEqual(g.teile.map(\.monitor), [links, macbook])
        XCTAssertEqual(g.teile[0].block, rect(-3886, -1800, 3201, 1800))
        XCTAssertEqual(g.teile[1].block, rect(-840, 0, 1680, 1092))
        XCTAssertEqual(g.ungeteilte, [Nachbar(id: 3, vorher: rechts.rahmen, ursprung: point(-674, -1620))])
        XCTAssertEqual(g.parkplaetze.map(\.origin), [point(-685, -3420), point(840, 1092)])
        XCTAssertEqual(g.hauptBereich, 12)
        XCTAssertEqual(g.teile[1].hauptBereich, 12)
        XCTAssertNil(g.teile[0].hauptBereich)
        XCTAssertEqual(g.teile[1].bereiche.first { $0.nummer == 12 }?.rahmen.origin, point(0, 0))
        XCTAssertEqual(g.teile[1].bereiche.map(\.nummer), [10, 11, 12])
        pruefeInvarianten(g, zuhause, "Fall 4")
    }

    // MARK: 5–6 MacBook 2 × 2 „mehr“ (Ursprung rückt um 546 nach oben)

    func test_5_macbookVierMehr_mitStudioRechts() throws {
        let g = try berechneGesamtaufteilung(monitore: zuhause, wahl: [
            Teilwahl(uuid: "3", form: Teilung.drei.form, stufe: .wieHeute),
            Teilwahl(uuid: "1", form: Teilung.vier.form, stufe: .mehr),
        ])
        // MacBook (x 0) kommt vor dem Studio rechts (x 166): Nummern MacBook 1–4, Studio 5–7.
        XCTAssertEqual(g.teile.map(\.monitor), [macbook, rechts])
        XCTAssertEqual(g.teile[0].block, rect(0, -546, 1680, 1092))
        XCTAssertEqual(g.teile[0].bereiche.map(\.rahmen), [
            rect(0, -546, 840, 546), rect(840, -546, 840, 546), rect(0, 0, 840, 546), rect(840, 0, 840, 546),
        ])
        XCTAssertEqual(g.hauptBereich, 3)
        XCTAssertEqual(g.teile[1].block, rect(166, -2166, 2880, 1620))
        XCTAssertEqual(g.teile[1].bereiche.map(\.nummer), [5, 6, 7])
        XCTAssertEqual(g.ungeteilte, [Nachbar(id: 4, vorher: links.rahmen, ursprung: point(-2725, -2166))])
        XCTAssertEqual(g.parkplaetze.map(\.origin), [point(1680, 546), point(3046, -3786)])
        pruefeInvarianten(g, zuhause, "Fall 5")
    }

    func test_6_hauptbildschirmInDerMitte() throws {
        let g = try berechneGesamtaufteilung(monitore: zuhause, wahl: [
            Teilwahl(uuid: "4", form: Teilung.vier.form, stufe: .wieHeute),
            Teilwahl(uuid: "1", form: Teilung.vier.form, stufe: .mehr),
            Teilwahl(uuid: "3", form: Teilung.vier.form, stufe: .wieHeute),
        ])
        XCTAssertEqual(g.teile.map(\.monitor), [links, macbook, rechts])
        XCTAssertEqual(g.teile.map(\.block), [
            rect(-2725, -2166, 2880, 1620), rect(0, -546, 1680, 1092), rect(166, -2166, 2880, 1620),
        ])
        XCTAssertEqual(g.teile.map { $0.bereiche.map(\.nummer) }, [[1, 2, 3, 4], [5, 6, 7, 8], [9, 10, 11, 12]])
        XCTAssertEqual(g.hauptBereich, 7)
        XCTAssertEqual(g.ungeteilte, [])
        XCTAssertEqual(g.parkplaetze.map(\.origin), [point(-5605, -3786), point(1680, 546), point(3046, -3786)])
        pruefeInvarianten(g, zuhause, "Fall 6")
    }

    // MARK: 7 Büro

    func test_7_buero_zweiSpalten() throws {
        let monitore = [macbook, buero]
        let g = try berechneGesamtaufteilung(monitore: monitore, wahl: [
            Teilwahl(uuid: "1", form: Teilung.zwei.form, stufe: .wieHeute),
            Teilwahl(uuid: "5", form: Teilung.zwei.form, stufe: .wieHeute),
        ])
        XCTAssertEqual(g.teile.map(\.monitor), [buero, macbook])
        XCTAssertEqual(g.parkplaetze.map(\.origin), [point(1241, -2160), point(1512, -982)])
        XCTAssertEqual(g.hauptBereich, 3)
        XCTAssertEqual(g.ungeteilte, [])
        pruefeInvarianten(g, monitore, "Fall 7")
    }

    func test_7_buero_gespeicherteForm() throws {
        let monitore = [macbook, buero]
        let form = Teilform([sp(8, 1), sp(4, 2)])
        let g = try berechneGesamtaufteilung(monitore: monitore, wahl: [
            Teilwahl(uuid: "5", form: form, stufe: .wieHeute),
            Teilwahl(uuid: "1", form: Teilung.zwei.form, stufe: .wieHeute),
        ])
        XCTAssertEqual(g.anzahl, 5)
        XCTAssertEqual(g.wahl.map(\.form), [form, Teilung.zwei.form])
        pruefeInvarianten(g, monitore, "Fall 7 Büro-Form")
    }

    // MARK: 8 Einpunkt-Regression (ein Teil = heutige Rechnung)

    func test_8_einTeil_gleichHeutigerRechnung() {
        let aufbauten: [[Monitor]] = [
            zuhause,
            [mon(1, 0, 0, 2560, 1440, haupt: true), mon(2, 2560, 0, 2560, 1440), mon(3, 5120, 0, 2560, 1440)],
            [mon(3, 0, 0, 2880, 1620, haupt: true)],
            [mon(1, 0, 0, 1920, 1200, haupt: true), mon(2, 1920, 0, 3440, 1440, faktor: 1)],
            [macbook, buero],
        ]
        var gueltig = 0
        for monitore in aufbauten {
            for geteilt in monitore {
                let andere = monitore.filter { $0.id != geteilt.id }
                for park in [Parkwahl.auto, .aussen] {
                    for teilung in Teilung.allCases {
                        for stufe in Stufe.allCases {
                            let fall = "Monitor \(geteilt.id) von \(monitore.count), \(teilung), \(stufe), \(park)"
                            let heute = Result {
                                try berechneAufteilung(monitor: geteilt, form: teilung.form, stufe: stufe, andere: andere, park: park)
                            }
                            let gesamt = Result {
                                try berechneGesamtaufteilung(monitore: monitore, wahl: [
                                    Teilwahl(uuid: geteilt.uuid, form: teilung.form, stufe: stufe),
                                ], park: park)
                            }
                            switch (heute, gesamt) {
                            case let (.success(a), .success(g)):
                                XCTAssertEqual(g.teile, [a], fall)
                                XCTAssertEqual(g.ungeteilte, a.andere, fall)
                                XCTAssertEqual(g.hauptBereich, a.hauptBereich, fall)
                                let mm = CGSize(width: 600, height: 340)
                                XCTAssertEqual(halterplan(g, millimeter: [geteilt.id: mm]),
                                               halterplan(a, monitorMillimeter: mm), fall)
                                gueltig += 1
                            case let (.failure(a), .failure(g)):
                                XCTAssertEqual(g as? Aufteilungsfehler, a as? Aufteilungsfehler, fall)
                            default:
                                XCTFail("\(fall): heute \(heute), gesamt \(gesamt)")
                            }
                        }
                    }
                }
            }
        }
        XCTAssertGreaterThan(gueltig, 100)
    }

    /// Fehlt die Größe in Millimetern, gilt wie in der App 0,2646 mm je Pixel.
    func test_8_halterplan_ohneMillimeter() throws {
        let g = try berechneGesamtaufteilung(monitore: zuhause, wahl: [
            Teilwahl(uuid: "3", form: Teilung.zwei.form, stufe: .wieHeute),
        ])
        let ersatz = CGSize(width: 2880 * 2 * 0.2646, height: 1620 * 2 * 0.2646)
        XCTAssertEqual(halterplan(g, millimeter: [:]), halterplan(g.teile[0], monitorMillimeter: ersatz))
    }

    func test_halterplan_zweiTeile() throws {
        let g = try berechneGesamtaufteilung(monitore: zuhause, wahl: [
            Teilwahl(uuid: "4", form: dreiMalDrei, stufe: .mehr),
            Teilwahl(uuid: "1", form: Teilung.dreiGrossRechts.form, stufe: .mehr),
        ])
        let plan = halterplan(g, millimeter: [4: CGSize(width: 600, height: 340), 1: CGSize(width: 302, height: 196)])
        XCTAssertEqual(plan.neu.map(\.nummer), Array(1...12))
        XCTAssertEqual(plan.neu.filter { $0.ursprung == .zero }.map(\.nummer), [12])
        XCTAssertEqual(plan.neu[0].millimeter.width, 200, accuracy: 1e-9)
        XCTAssertEqual(plan.neu[0].millimeter.height, 340.0 / 3, accuracy: 1e-9)
        XCTAssertEqual(plan.neu[9].bildrate, 60)
        XCTAssertEqual(plan.bestehende, [
            Halterplan.Lage(id: 3, ursprung: point(-674, -1620), groesse: rechts.rahmen.size),
            Halterplan.Lage(id: 4, ursprung: point(-685, -3420), groesse: links.rahmen.size),
            Halterplan.Lage(id: 1, ursprung: point(840, 1092), groesse: macbook.rahmen.size),
        ])
        XCTAssertEqual(plan.rueckweg, [
            Halterplan.Lage(id: 3, ursprung: rechts.rahmen.origin, groesse: rechts.rahmen.size),
            Halterplan.Lage(id: 4, ursprung: links.rahmen.origin, groesse: links.rahmen.size),
            Halterplan.Lage(id: 1, ursprung: macbook.rahmen.origin, groesse: macbook.rahmen.size),
        ])
    }

    // MARK: neueWelt

    func test_neueWelt() throws {
        let g = try berechneGesamtaufteilung(monitore: zuhause, wahl: [
            Teilwahl(uuid: "4", form: dreiMalDrei, stufe: .mehr),
            Teilwahl(uuid: "1", form: Teilung.dreiGrossRechts.form, stufe: .mehr),
        ])
        // Studio rechts (ungeteilt) rückt um (−840, 0).
        XCTAssertEqual(g.neueWelt(point(200, -100)), point(-640, -100))
        // Mitte des MacBook liegt im großen Bereich 12 (rechte Hälfte, Ursprung (0,0)).
        XCTAssertEqual(g.neueWelt(point(1134, 491)), Abbildung(g.teile[1]).neueWelt(point(1134, 491)))
        XCTAssertTrue(g.teile[1].bereiche.first { $0.nummer == 12 }!.rahmen.contains(g.neueWelt(point(1134, 491))))
        // Linke obere Ecke des Studio links → Bereich 1.
        XCTAssertEqual(g.neueWelt(point(-2725, -1620)), point(-3886, -1800))
        // Außerhalb aller Bildschirme: unverändert.
        XCTAssertEqual(g.neueWelt(point(5000, 5000)), point(5000, 5000))
    }

    // MARK: 9 Ablehnung

    /// 2560er-Reihe: der mittlere Monitor wächst mit „mehr“ nach rechts und müsste den rechten schieben. Allein geht das
    /// (heutige Rechnung schiebt), zusammen mit dem rechten als zweitem Teil nicht.
    func test_9_teilMuessteNachbarSchieben() throws {
        let reihe = [mon(1, 0, 0, 2560, 1440, haupt: true), mon(2, 2560, 0, 2560, 1440), mon(3, 5120, 0, 2560, 1440)]
        let allein = try berechneGesamtaufteilung(monitore: reihe, wahl: [
            Teilwahl(uuid: "2", form: Teilung.zwei.form, stufe: .mehr),
        ])
        XCTAssertNotEqual(allein.ungeteilte.first { $0.id == 3 }?.ursprung, point(5120, 0))   // allein: wird geschoben
        XCTAssertThrowsError(try berechneGesamtaufteilung(monitore: reihe, wahl: [
            Teilwahl(uuid: "2", form: Teilung.zwei.form, stufe: .mehr),
            Teilwahl(uuid: "3", form: Teilung.zwei.form, stufe: .wieHeute),
        ])) { XCTAssertEqual($0 as? Aufteilungsfehler, .stufeNichtMoeglich) }
    }

    func test_unbekannteDoppelteLeereWahl() {
        for wahl in [
            [],
            [Teilwahl(uuid: "99", form: Teilung.zwei.form, stufe: .wieHeute)],
            [Teilwahl(uuid: "3", form: Teilung.zwei.form, stufe: .wieHeute),
             Teilwahl(uuid: "3", form: Teilung.drei.form, stufe: .wieHeute)],
        ] {
            XCTAssertThrowsError(try berechneGesamtaufteilung(monitore: zuhause, wahl: wahl)) {
                XCTAssertEqual($0 as? Aufteilungsfehler, .zuKlein)
            }
        }
    }

    // MARK: 10 Invarianten-Matrix

    func test_10_invariantenMatrix() {
        let paare = [(links, rechts), (links, macbook), (rechts, macbook)]
        var gueltig = 0
        var faelle = 0
        for (a, b) in paare {
            for ta in Teilung.allCases {
                for sa in Stufe.allCases {
                    for tb in Teilung.allCases {
                        for sb in Stufe.allCases {
                            faelle += 1
                            let fall = "\(a.id) \(ta) \(sa) + \(b.id) \(tb) \(sb)"
                            let wahl = [Teilwahl(uuid: a.uuid, form: ta.form, stufe: sa),
                                        Teilwahl(uuid: b.uuid, form: tb.form, stufe: sb)]
                            guard let g = try? berechneGesamtaufteilung(monitore: zuhause, wahl: wahl) else { continue }
                            gueltig += 1
                            pruefeInvarianten(g, zuhause, fall)
                        }
                    }
                }
            }
        }
        XCTAssertEqual(faelle, 3 * 625)
        XCTAssertGreaterThan(gueltig, 300)
    }

    // MARK: Invarianten

    private func pruefeInvarianten(
        _ g: Gesamtaufteilung, _ monitore: [Monitor], _ fall: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        // Eingabe unverändert (alte Welt).
        for teil in g.teile {
            XCTAssertEqual(monitore.first { $0.uuid == teil.monitor.uuid }, teil.monitor, fall, file: file, line: line)
        }
        // Mitte jeder Kachel bildet in ihren Bereich ab — je Teil und über die Gesamtabbildung.
        for teil in g.teile {
            for b in teil.bereiche {
                let alt = CGPoint(x: teil.monitor.rahmen.minX + b.kachel.midX, y: teil.monitor.rahmen.minY + b.kachel.midY)
                XCTAssertTrue(b.rahmen.contains(Abbildung(teil).neueWelt(alt)), "\(fall), Bereich \(b.nummer)",
                              file: file, line: line)
                XCTAssertTrue(b.rahmen.contains(g.neueWelt(alt)), "\(fall), Bereich \(b.nummer)", file: file, line: line)
            }
        }
        // Nichts überlappt (Blöcke, Parks, ungeteilte).
        let rahmen = g.teile.map(\.block) + g.parkplaetze + g.ungeteilte.map(\.rahmen)
        for (i, r) in rahmen.enumerated() {
            for s in rahmen.dropFirst(i + 1) {
                XCTAssertTrue(r.intersection(s).isEmpty, "\(fall): \(r) ∩ \(s)", file: file, line: line)
            }
        }
        // Genau ein Ursprung (0,0) unter Bereichen, Parks und ungeteilten.
        let ursprunge = g.teile.flatMap { $0.bereiche.map(\.rahmen.origin) } + g.parkplaetze.map(\.origin)
            + g.ungeteilte.map(\.ursprung)
        XCTAssertEqual(ursprunge.filter { $0 == .zero }.count, 1, fall, file: file, line: line)
        // Nummern 1…n ohne Lücke, Hauptbereich passt.
        let nummern = g.teile.flatMap { $0.bereiche.map(\.nummer) }
        XCTAssertEqual(nummern, Array(1...max(1, g.anzahl)), fall, file: file, line: line)
        if let h = g.hauptBereich {
            XCTAssertEqual(g.teile.flatMap(\.bereiche).first { $0.nummer == h }?.rahmen.origin, .zero, fall,
                           file: file, line: line)
        }
        // `andere` je Teil = alle übrigen echten Bildschirme.
        for teil in g.teile {
            XCTAssertEqual(Set(teil.andere.map(\.id)), Set(monitore.map(\.id)).subtracting([teil.monitor.id]), fall,
                           file: file, line: line)
        }
        // Halterplan: bestehende = alle echten, Rückweg = alte Ursprünge, genau ein Eintrag bei (0,0).
        let plan = halterplan(g, millimeter: [:])
        XCTAssertEqual(Set(plan.bestehende.map(\.id)), Set(monitore.map(\.id)), fall, file: file, line: line)
        XCTAssertEqual(plan.bestehende.count, monitore.count, fall, file: file, line: line)
        let alt = Dictionary(uniqueKeysWithValues: monitore.map { ($0.id, $0.rahmen.origin) })
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: (plan.rueckweg ?? []).map { ($0.id, $0.ursprung) }), alt, fall,
                       file: file, line: line)
        let nullen = plan.neu.filter { $0.ursprung == .zero }.count + plan.bestehende.filter { $0.ursprung == .zero }.count
        XCTAssertEqual(nullen, 1, fall, file: file, line: line)
    }
}

private func sp(_ z: Int, _ b: Int) -> Teilform.Spalte { Teilform.Spalte(zwoelftel: z, bereiche: b) }

private func mon(
    _ id: UInt32, _ x: CGFloat, _ y: CGFloat, _ b: CGFloat, _ h: CGFloat,
    haupt: Bool = false, faktor: Int = 2
) -> Monitor {
    Monitor(
        id: id, uuid: String(id), name: "", rahmen: rect(x, y, b, h), faktor: faktor,
        istHaupt: haupt, istEingebaut: false, istGespiegelt: false, bildrate: 60
    )
}

private func rect(_ x: CGFloat, _ y: CGFloat, _ b: CGFloat, _ h: CGFloat) -> CGRect {
    CGRect(x: x, y: y, width: b, height: h)
}

private func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
    CGPoint(x: x, y: y)
}
