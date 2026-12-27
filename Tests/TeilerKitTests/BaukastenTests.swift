import CoreGraphics
import XCTest
import TeilerKit

/// Die Rechnung „Baukasten“ an seinen Beispielen (Plan Teil A, Akte 017).
final class BaukastenTests: XCTestCase {
    private let macbook = mon(1, 0, 0, 1512, 982, haupt: true)
    private let links = mon(4, -2725, -1620, 2880, 1620)
    private let rechts = mon(3, 166, -1620, 2880, 1620)
    private let studioHaupt = mon(3, 0, 0, 2880, 1620, haupt: true)

    /// [¼ mit 2 | ½ | ¼ mit 2] — 5 Bereiche
    private let viertelHalbViertel = Teilform([s(3, 2), s(6, 1), s(3, 2)])
    /// [⅓ | ⅓ mit 2 | ⅓ mit 2] — 5 Bereiche
    private let drittelEinsZweiZwei = Teilform([s(4, 1), s(4, 2), s(4, 2)])
    /// [⅓ | ⅓ | ⅓ mit 2] — 4 Bereiche
    private let drittelEinsEinsZwei = Teilform([s(4, 1), s(4, 1), s(4, 2)])
    /// [⅓ mit 3 | ⅓ mit 3 | ⅓ mit 3] — 9 Bereiche
    private let neuner = Teilform([s(4, 3), s(4, 3), s(4, 3)])

    // MARK: - Seine Beispiele in allen Stufen, Studio und MacBook

    func test_beispiele_alleStufen() {
        // Erwartung je Form: welche Stufen gehen (Rest: zu klein).
        // Studio 2880 × 1620: ¼ = 720, ⅓ = 960, ½ = 1440 breit; Zeilen 810 (2 übereinander) bzw. 540 (3 übereinander).
        // Neuner bei „größer“: 540 → 480 Punkte hoch, unter 540 → zu klein.
        // MacBook 1512 × 982: ¼ = 378 breit (höchstens 504 < 640) → nie; ⅓ = 504 → nur „am meisten“ (672);
        // 3 übereinander 327 hoch → nie.
        let alle = Set(Stufe.allCases)
        let studioGeht: [(Teilform, Set<Stufe>)] = [
            (viertelHalbViertel, alle), (drittelEinsZweiZwei, alle), (drittelEinsEinsZwei, alle),
            (neuner, alle.subtracting([.groesser])),
        ]
        let macbookGeht: [(Teilform, Set<Stufe>)] = [
            (viertelHalbViertel, []), (drittelEinsZweiZwei, [.amMeisten]), (drittelEinsEinsZwei, [.amMeisten]),
            (neuner, []),
        ]
        let faelle: [(name: String, monitor: Monitor, andere: [Monitor], erwartung: [(Teilform, Set<Stufe>)])] = [
            ("Studio allein (Haupt)", studioHaupt, [], studioGeht),
            ("Studio rechts über MacBook", rechts, [macbook, links], studioGeht),
            ("Studio links über MacBook", links, [macbook, rechts], studioGeht),
            ("MacBook (Haupt) unter zwei Studios", macbook, [links, rechts], macbookGeht),
            ("MacBook allein", macbook, [], macbookGeht),
        ]
        var gueltig = 0
        for fall in faelle {
            for (form, geht) in fall.erwartung {
                for stufe in Stufe.allCases {
                    let text = "\(fall.name), \(form.spalten.map { "\($0.zwoelftel ?? 0)×\($0.bereiche)" }), \(stufe)"
                    do {
                        let a = try berechneAufteilung(monitor: fall.monitor, form: form, stufe: stufe, andere: fall.andere)
                        XCTAssertTrue(geht.contains(stufe), text)
                        pruefe(a, text)
                        gueltig += 1
                    } catch {
                        XCTAssertFalse(geht.contains(stufe), "\(text): \(error)")
                        XCTAssertEqual(error as? Aufteilungsfehler, .zuKlein, text)
                    }
                }
            }
        }
        // Studio: 3 Aufbauten × (5 + 5 + 5 + 4) = 57; MacBook: 2 Aufbauten × 2 = 4.
        XCTAssertEqual(gueltig, 61)
    }

    // MARK: - Einzelne Beispiele mit genauen Werten

    func test_viertelHalbViertel_studioHaupt() throws {
        let a = try berechneAufteilung(monitor: studioHaupt, form: viertelHalbViertel, andere: [])
        // Nummern spaltenweise (Spalten ungleich): links 1, 2 · Mitte 3 · rechts 4, 5. Hauptbereich: die Mitte (wenigste
        // Bereiche) — die Welt rückt um 720 nach links.
        XCTAssertEqual(a.hauptBereich, 3)
        XCTAssertEqual(a.bereiche.map(\.rahmen), [
            rect(-720, 0, 720, 810), rect(-720, 810, 720, 810), rect(0, 0, 1440, 1620),
            rect(1440, 0, 720, 810), rect(1440, 810, 720, 810),
        ])
        XCTAssertEqual(a.bereiche.map(\.kachel), [
            rect(0, 0, 720, 810), rect(0, 810, 720, 810), rect(720, 0, 1440, 1620),
            rect(2160, 0, 720, 810), rect(2160, 810, 720, 810),
        ])
        XCTAssertEqual(a.block, rect(-720, 0, 2880, 1620))
        XCTAssertEqual(a.kanten, [])   // die Zeilengrenze läuft nicht durch die Mitte
        XCTAssertEqual(a.parkRahmen, rect(2160, -1620, 2880, 1620))
        XCTAssertNil(a.teilung)
        XCTAssertEqual(a.form, viertelHalbViertel)
    }

    func test_viertelHalbViertel_amMeisten_sperrbreite() throws {
        // Die Mitte (½ = 1440) wird bei „am meisten“ 1920 Punkte = 3840 Pixel breit → 2 Punkte schmaler (wie heute).
        let a = try berechneAufteilung(monitor: studioHaupt, form: viertelHalbViertel, stufe: .amMeisten, andere: [])
        XCTAssertEqual(a.bereiche.map(\.rahmen), [
            rect(-960, 0, 960, 1080), rect(-960, 1080, 960, 1080), rect(0, 0, 1918, 2160),
            rect(1918, 0, 960, 1080), rect(1918, 1080, 960, 1080),
        ])
        XCTAssertEqual(a.bereiche[2].pixel, size(3836, 4320))
        XCTAssertEqual(a.block, rect(-960, 0, 3838, 2160))
    }

    func test_drittelEinsZweiZwei_studioUndMacbook() throws {
        let a = try berechneAufteilung(monitor: studioHaupt, form: drittelEinsZweiZwei, andere: [])
        XCTAssertEqual(a.hauptBereich, 1)
        XCTAssertEqual(a.bereiche.map(\.rahmen), [
            rect(0, 0, 960, 1620), rect(960, 0, 960, 810), rect(960, 810, 960, 810),
            rect(1920, 0, 960, 810), rect(1920, 810, 960, 810),
        ])
        // Die Zeilengrenze der Spalten 2 und 3 läuft nicht durch Spalte 1 → keine innere Kante.
        XCTAssertEqual(a.kanten, [])

        // MacBook (Haupt) unter den Studios, „am meisten“: Drittel 504 → 672, Zeilen 491 → 655. Hauptbereich links,
        // der Block bleibt bei (0,0) — die Studios müssen nicht rücken.
        let m = try berechneAufteilung(monitor: macbook, form: drittelEinsZweiZwei, stufe: .amMeisten, andere: [links, rechts])
        XCTAssertEqual(m.hauptBereich, 1)
        XCTAssertEqual(m.bereiche.map(\.rahmen), [
            rect(0, 0, 672, 1310), rect(672, 0, 672, 655), rect(672, 655, 672, 655),
            rect(1344, 0, 672, 655), rect(1344, 655, 672, 655),
        ])
        XCTAssertEqual(m.bereiche.map(\.kachel), [
            rect(0, 0, 504, 982), rect(504, 0, 504, 491), rect(504, 491, 504, 491),
            rect(1008, 0, 504, 491), rect(1008, 491, 504, 491),
        ])
        XCTAssertEqual(m.block, rect(0, 0, 2016, 1310))
        XCTAssertEqual(lagen(m), [4: point(-2725, -1620), 3: point(166, -1620)])
        XCTAssertThrowsError(try berechneAufteilung(monitor: macbook, form: drittelEinsZweiZwei, stufe: .nochMehr,
                                                    andere: [links, rechts])) {
            XCTAssertEqual($0 as? Aufteilungsfehler, .zuKlein)
        }
    }

    func test_drittelEinsEinsZwei_nummernUndHaupt() throws {
        // Gleichstand bei den wenigsten Bereichen (Spalten 1 und 2) → die linke trägt den Hauptbereich.
        let a = try berechneAufteilung(monitor: studioHaupt, form: drittelEinsEinsZwei, andere: [])
        XCTAssertEqual(a.hauptBereich, 1)
        XCTAssertEqual(a.bereiche.map(\.rahmen), [
            rect(0, 0, 960, 1620), rect(960, 0, 960, 1620), rect(1920, 0, 960, 810), rect(1920, 810, 960, 810),
        ])
        XCTAssertEqual(a.kanten, [])
    }

    func test_neuner_studio() throws {
        // „Wie heute“: neun Bereiche 960 × 540 (die Mindesthöhe bei Retina, genau erreicht); zeilenweise nummeriert,
        // Hauptbereich unten links (7); zwei durchgehende Zeilengrenzen → zwei innere Kanten.
        let a = try berechneAufteilung(monitor: studioHaupt, form: neuner, andere: [])
        XCTAssertEqual(a.bereiche.map(\.nummer), Array(1...9))
        XCTAssertEqual(Set(a.bereiche.map { $0.rahmen.size }), [size(960, 540)])
        XCTAssertEqual(a.hauptBereich, 7)
        XCTAssertEqual(a.bereiche[0].rahmen, rect(0, -1080, 960, 540))
        XCTAssertEqual(a.bereiche[4].rahmen, rect(960, -540, 960, 540))
        XCTAssertEqual(a.bereiche[6].rahmen, rect(0, 0, 960, 540))
        XCTAssertEqual(a.bereiche[8].rahmen, rect(1920, 0, 960, 540))
        XCTAssertEqual(a.bereiche[8].kachel, rect(1920, 1080, 960, 540))
        XCTAssertEqual(a.block, rect(0, -1080, 2880, 1620))
        XCTAssertEqual(a.kanten, [Kante(y: -540, xVon: 0, xBis: 2880), Kante(y: 0, xVon: 0, xBis: 2880)])

        XCTAssertThrowsError(try berechneAufteilung(monitor: studioHaupt, form: neuner, stufe: .groesser, andere: [])) {
            XCTAssertEqual($0 as? Aufteilungsfehler, .zuKlein)
        }
        // Über dem MacBook (nicht Haupt): Kanten innen + Unterkante über dem MacBook.
        let r = try berechneAufteilung(monitor: rechts, form: neuner, andere: [macbook, links])
        XCTAssertNil(r.hauptBereich)
        XCTAssertEqual(r.kanten, [
            Kante(y: -1080, xVon: 166, xBis: 3046), Kante(y: -540, xVon: 166, xBis: 3046),
            Kante(y: 0, xVon: 166, xBis: 1512, nurAbwaerts: true),
        ])
    }

    // MARK: - Rundung, Sperrbreiten, Grenzfälle

    func test_ungleicheBreiten_2560() throws {
        let h = mon(1, 0, 0, 2560, 1440, haupt: true)
        // ⅓ | ⅔: 853,33 → 853 und 1706,67 → 1706; der Rest (1) geht an die erste Spalte.
        let a = try berechneAufteilung(monitor: h, form: Teilform([s(4, 1), s(8, 1)]), andere: [])
        XCTAssertEqual(a.bereiche.map(\.rahmen), [rect(0, 0, 854, 1440), rect(854, 0, 1706, 1440)])
        XCTAssertEqual(a.bereiche.map(\.kachel), [rect(0, 0, 854, 1440), rect(854, 0, 1706, 1440)])
        // 5/12 | 7/12: 1066,67 → 1066 und 1493,33 → 1493, Rest 1 an die erste.
        let b = try berechneAufteilung(monitor: h, form: Teilform([s(5, 1), s(7, 1)]), andere: [])
        XCTAssertEqual(b.bereiche.map { $0.rahmen.width }, [1067, 1493])
        // ¼ | ⅓ | 5/12: 640, 853, 1066 → Rest 1 an die erste: 641, 853, 1066. Bei „mehr“ jede Kachel einzeln skaliert.
        let c = try berechneAufteilung(monitor: h, form: Teilform([s(3, 1), s(4, 1), s(5, 1)]), andere: [])
        XCTAssertEqual(c.bereiche.map { $0.kachel.width }, [641, 853, 1066])
        XCTAssertEqual(c.bereiche.map { $0.kachel.minX }, [0, 641, 1494])
        let d = try berechneAufteilung(monitor: h, form: Teilform([s(3, 1), s(4, 1), s(5, 1)]), stufe: .mehr, andere: [])
        XCTAssertEqual(d.bereiche.map { $0.rahmen.width }, [712, 948, 1184])
        XCTAssertEqual(d.block.width, 2844)
        XCTAssertEqual(d.hauptBereich, 1)
    }

    func test_ungleicheHoehen_restAnDieErsten() throws {
        // 3008 × 1692 (Faktor 2), [½ mit 3 | ½ mit 2], „mehr“: Zeilen 564 → 627 (× 3 = 1881 = Blockhöhe); die rechte Spalte
        // teilt 1881 in 941 + 940 (Rest an die erste). Kacheln: 564 × 3 links, 846 × 2 rechts.
        let m = mon(2, 1512, 0, 3008, 1692)
        let a = try berechneAufteilung(monitor: m, form: Teilform([s(6, 3), s(6, 2)]), stufe: .mehr, andere: [macbook])
        XCTAssertEqual(a.bereiche.map { $0.rahmen.height }, [627, 627, 627, 941, 940])
        XCTAssertEqual(a.bereiche.map { $0.kachel.height }, [564, 564, 564, 846, 846])
        XCTAssertEqual(a.bereiche.map(\.nummer), [1, 2, 3, 4, 5])
        XCTAssertEqual(a.block.height, 1881)
        XCTAssertEqual(a.kanten, [])
        pruefe(a, "3008 × 1692, [½ mit 3 | ½ mit 2], mehr")
    }

    func test_sperrbreite_inEinerForm() {
        // ⅔ eines 2880 breiten Studios = 1920 Punkte = 3840 Pixel → bei „wie heute“ gehen 2 Punkte an die Nachbarspalte.
        let form = Teilform([s(8, 1), s(4, 1)])
        let studio = try? berechneAufteilung(monitor: studioHaupt, form: form, andere: [])
        XCTAssertEqual(studio?.bereiche.map { $0.rahmen.width }, [1918, 962])
        XCTAssertEqual(studio?.bereiche.map { $0.kachel.width }, [1918, 962])      // Bild weiter 1:1
        // ⅔ eines 3072 breiten Monitors = 2048 Punkte = 4096 Pixel → ebenso.
        let breit = try? berechneAufteilung(monitor: mon(2, 1512, 0, 3072, 1728), form: form, andere: [macbook])
        XCTAssertEqual(breit?.bereiche.map { $0.rahmen.width }, [2046, 1026])
        // [¼ | ¼ | ½] bei „am meisten“: ½ = 1440 → 1920 → 1918 Punkte; die Viertel bleiben 960.
        let a = try? berechneAufteilung(monitor: studioHaupt, form: Teilform([s(3, 1), s(3, 1), s(6, 1)]),
                                        stufe: .amMeisten, andere: [])
        XCTAssertEqual(a?.bereiche.map { $0.rahmen.width }, [960, 960, 1918])
        XCTAssertEqual(a?.bereiche.map { $0.pixel.width }, [1920, 1920, 3836])
    }

    func test_ungueltigeForm_zuKlein() {
        let ungueltig = [
            Teilform([s(6, 1), s(5, 1)]),                       // 11 Zwölftel
            Teilform([s(12, 1)]),                               // nur ein Bereich
            Teilform([s(2, 1), s(10, 1)]),                      // schmaler als ¼
            Teilform([s(6, 4), s(6, 1)]),                       // 4 übereinander
            Teilform([s(3, 1), s(3, 1), s(3, 1), s(3, 1)]),    // 4 Spalten
            Teilform([]),
        ]
        for form in ungueltig {
            XCTAssertThrowsError(try berechneAufteilung(monitor: studioHaupt, form: form, andere: [])) {
                XCTAssertEqual($0 as? Aufteilungsfehler, .zuKlein, "\(form)")
            }
        }
        // Die Prüfreihenfolge bleibt: gespiegelt/Faktor/Stufe vor der Form.
        var gespiegelt = studioHaupt
        gespiegelt.istGespiegelt = true
        XCTAssertThrowsError(try berechneAufteilung(monitor: gespiegelt, form: Teilform([]), andere: [])) {
            XCTAssertEqual($0 as? Aufteilungsfehler, .istGespiegelt)
        }
    }

    func test_eineSpalte_kanteDurchgehend() throws {
        // Eine Spalte mit 2 übereinander: die Zeilengrenze läuft über „alle“ Spalten → innere Kante (dieselbe Regel).
        let a = try berechneAufteilung(monitor: studioHaupt, form: Teilform([s(12, 2)]), andere: [])
        XCTAssertEqual(a.bereiche.map(\.rahmen), [rect(0, -810, 2880, 810), rect(0, 0, 2880, 810)])
        XCTAssertEqual(a.hauptBereich, 2)
        XCTAssertEqual(a.kanten, [Kante(y: 0, xVon: 0, xBis: 2880)])
    }

    // MARK: - Hilfen

    /// Allgemeine Prüfungen: Kacheln überdecken den Monitor, Bereiche den Block lückenlos; Nummern 1…n; Pixel = Punkte ×
    /// Faktor; Mindestgröße; Hauptbereich (wenn Haupt) liegt als einziger bei (0,0); Parkplatz frei.
    private func pruefe(_ a: Aufteilung, _ fall: String) {
        let m = a.monitor
        pruefeUeberdeckung(a.bereiche.map(\.kachel), CGRect(origin: .zero, size: m.rahmen.size), fall)
        pruefeUeberdeckung(a.bereiche.map(\.rahmen), a.block, fall)
        XCTAssertEqual(a.bereiche.map(\.nummer), Array(1...a.form.anzahl), fall)
        let f = CGFloat(m.faktor)
        for b in a.bereiche {
            XCTAssertEqual(b.pixel, size(b.rahmen.width * f, b.rahmen.height * f), fall)
            XCTAssertGreaterThanOrEqual(b.rahmen.width, 640, fall)
            XCTAssertGreaterThanOrEqual(b.rahmen.height, m.faktor == 2 ? 540 : 480, fall)
            XCTAssertFalse([3840, 4096].contains(b.pixel.width), fall)
        }
        if m.istHaupt {
            XCTAssertEqual(a.bereiche.filter { $0.rahmen.origin == .zero }.map(\.nummer), a.hauptBereich.map { [$0] }, fall)
        } else {
            XCTAssertNil(a.hauptBereich, fall)
        }
        XCTAssertTrue(a.parkRahmen.intersection(a.block).isEmpty, fall)
        for n in a.andere {
            XCTAssertTrue(n.rahmen.intersection(a.block).isEmpty, fall)
            XCTAssertTrue(n.rahmen.intersection(a.parkRahmen).isEmpty, fall)
        }
    }

    private func pruefeUeberdeckung(_ rahmen: [CGRect], _ ziel: CGRect, _ fall: String) {
        XCTAssertEqual(rahmen.reduce(CGRect.null) { $0.union($1) }, ziel, fall)
        XCTAssertEqual(rahmen.reduce(0) { $0 + $1.width * $1.height }, ziel.width * ziel.height, fall)
        for (index, erster) in rahmen.enumerated() {
            for zweiter in rahmen.dropFirst(index + 1) {
                XCTAssertTrue(erster.intersection(zweiter).isEmpty, fall)
            }
        }
    }

    private func lagen(_ a: Aufteilung) -> [UInt32: CGPoint] {
        Dictionary(uniqueKeysWithValues: a.andere.map { ($0.id, $0.ursprung) })
    }
}

private func s(_ zwoelftel: Int, _ bereiche: Int) -> Teilform.Spalte {
    Teilform.Spalte(zwoelftel: zwoelftel, bereiche: bereiche)
}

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

private func size(_ b: CGFloat, _ h: CGFloat) -> CGSize {
    CGSize(width: b, height: h)
}
