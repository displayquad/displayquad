import CoreGraphics
import XCTest
import TeilerKit

final class AufteilungTests: XCTestCase {
    private let macbook = mon(1, 0, 0, 1512, 982, haupt: true)
    private let links = mon(4, -2725, -1620, 2880, 1620)
    private let rechts = mon(3, 166, -1620, 2880, 1620)
    private let h = mon(1, 0, 0, 2560, 1440, haupt: true)
    private let mitte = mon(2, 2560, 0, 2560, 1440)
    private let aussen = mon(3, 5120, 0, 2560, 1440)

    func test_vier_rechts() throws {
        let a = try berechneAufteilung(monitor: rechts, teilung: .vier, andere: [macbook, links])
        XCTAssertEqual(a.bereiche.map(\.rahmen), [
            rect(166, -1620, 1440, 810), rect(1606, -1620, 1440, 810),
            rect(166, -810, 1440, 810), rect(1606, -810, 1440, 810),
        ])
        XCTAssertEqual(a.bereiche.map(\.pixel), Array(repeating: size(2880, 1620), count: 4))
        XCTAssertEqual(a.bereiche.map(\.kachel), [
            rect(0, 0, 1440, 810), rect(1440, 0, 1440, 810),
            rect(0, 810, 1440, 810), rect(1440, 810, 1440, 810),
        ])
        XCTAssertEqual(a.block, rect(166, -1620, 2880, 1620))
        XCTAssertEqual(a.parkRahmen, rect(3046, -3240, 2880, 1620))
        XCTAssertEqual(a.kanten, [
            Kante(y: -810, xVon: 166, xBis: 3046),
            Kante(y: 0, xVon: 166, xBis: 1512, nurAbwaerts: true),
        ])
        XCTAssertEqual(lagen(a), [1: point(0, 0), 4: point(-2725, -1620)])
        XCTAssertEqual(a.hauptBereich, nil)
    }

    func test_drei_rechts() throws {
        let a = try berechneAufteilung(monitor: rechts, teilung: .drei, andere: [macbook, links])
        XCTAssertEqual(a.bereiche.map { $0.rahmen.width }, [960, 960, 960])
        XCTAssertEqual(a.kanten, [Kante(y: 0, xVon: 166, xBis: 1512, nurAbwaerts: true)])
    }

    func test_vier_links() throws {
        let a = try berechneAufteilung(monitor: links, teilung: .vier, andere: [macbook, rechts])
        XCTAssertEqual(a.parkRahmen, rect(-5605, -3240, 2880, 1620))
        XCTAssertEqual(a.kanten, [
            Kante(y: -810, xVon: -2725, xBis: 155),
            Kante(y: 0, xVon: 0, xBis: 155, nurAbwaerts: true),
        ])
    }

    func test_drei_mitRest() throws {
        let a = try berechneAufteilung(monitor: h, teilung: .drei, andere: [])
        XCTAssertEqual(a.hauptBereich, 1)
        XCTAssertEqual(a.bereiche.map { $0.rahmen.width }, [854, 853, 853])
        XCTAssertEqual(a.bereiche.map { $0.rahmen.minX }, [0, 854, 1707])
        XCTAssertEqual(a.bereiche.map { $0.kachel.minX }, [0, 854, 1707])
        XCTAssertEqual(a.bereiche.map { $0.pixel.width }, [1708, 1706, 1706])
        XCTAssertEqual(a.kanten, [])
    }

    func test_zwei_ohneHiDPI() throws {
        let m = mon(2, 1512, 0, 1920, 1080, faktor: 1)
        let a = try berechneAufteilung(monitor: m, teilung: .zwei, andere: [macbook])
        XCTAssertEqual(a.bereiche.map(\.rahmen), [rect(1512, 0, 960, 1080), rect(2472, 0, 960, 1080)])
        XCTAssertEqual(a.bereiche.map(\.pixel), [size(960, 1080), size(960, 1080)])
        XCTAssertThrowsError(try berechneAufteilung(monitor: m, teilung: .zwei, stufe: .mehr, andere: [macbook])) {
            XCTAssertEqual($0 as? Aufteilungsfehler, .stufeNurRetina)
        }
    }

    func test_rechts_amMeisten() throws {
        let a = try berechneAufteilung(monitor: rechts, teilung: .vier, stufe: .amMeisten, andere: [macbook, links])
        XCTAssertEqual(a.bereiche.map(\.rahmen), [
            rect(166, -2160, 1918, 1080), rect(2084, -2160, 1918, 1080),
            rect(166, -1080, 1918, 1080), rect(2084, -1080, 1918, 1080),
        ])
        XCTAssertEqual(a.bereiche.map(\.pixel), Array(repeating: size(3836, 2160), count: 4))
        XCTAssertEqual(a.bereiche.map(\.kachel), [
            rect(0, 0, 1440, 810), rect(1440, 0, 1440, 810),
            rect(0, 810, 1440, 810), rect(1440, 810, 1440, 810),
        ])
        XCTAssertEqual(a.block, rect(166, -2160, 3836, 2160))
        XCTAssertEqual(a.parkRahmen, rect(4002, -3780, 2880, 1620))
        XCTAssertEqual(a.kanten, [
            Kante(y: -1080, xVon: 166, xBis: 4002),
            Kante(y: 0, xVon: 166, xBis: 1512, nurAbwaerts: true),
        ])
        XCTAssertEqual(lagen(a), [1: point(0, 0), 4: point(-2725, -1620)])
    }

    func test_rechts_groesser() throws {
        let a = try berechneAufteilung(monitor: rechts, teilung: .vier, stufe: .groesser, andere: [macbook, links])
        XCTAssertEqual(a.bereiche.map { $0.rahmen.size }, Array(repeating: size(1280, 720), count: 4))
        XCTAssertEqual(a.block, rect(166, -1440, 2560, 1440))
        XCTAssertEqual(a.parkRahmen, rect(2726, -3060, 2880, 1620))
        XCTAssertEqual(a.kanten, [
            Kante(y: -720, xVon: 166, xBis: 2726),
            Kante(y: 0, xVon: 166, xBis: 1512, nurAbwaerts: true),
        ])
    }

    func test_rechts_drei_mehr() throws {
        let a = try berechneAufteilung(monitor: rechts, teilung: .drei, stufe: .mehr, andere: [macbook, links])
        XCTAssertEqual(a.bereiche.map { $0.rahmen.size }, Array(repeating: size(1067, 1800), count: 3))
        XCTAssertEqual(a.bereiche.map(\.pixel), Array(repeating: size(2134, 3600), count: 3))
        XCTAssertEqual(a.bereiche.map { $0.rahmen.minX }, [166, 1233, 2300])
        XCTAssertEqual(a.block, rect(166, -1800, 3201, 1800))
        XCTAssertEqual(a.parkRahmen, rect(3367, -3420, 2880, 1620))
    }

    func test_links_amMeisten() throws {
        let a = try berechneAufteilung(monitor: links, teilung: .vier, stufe: .amMeisten, andere: [macbook, rechts])
        XCTAssertEqual(a.block, rect(-3681, -2160, 3836, 2160))
        XCTAssertEqual(a.parkRahmen, rect(155, -3780, 2880, 1620))
        XCTAssertEqual(a.kanten, [
            Kante(y: -1080, xVon: -3681, xBis: 155),
            Kante(y: 0, xVon: 0, xBis: 155, nurAbwaerts: true),
        ])
        XCTAssertEqual(lagen(a), [1: point(0, 0), 3: point(166, -1620)])
    }

    func test_links_groesser() throws {
        let a = try berechneAufteilung(monitor: links, teilung: .vier, stufe: .groesser, andere: [macbook, rechts])
        XCTAssertEqual(a.block, rect(-2405, -1440, 2560, 1440))
        XCTAssertEqual(a.parkRahmen, rect(-5285, -3060, 2880, 1620))
        XCTAssertEqual(a.kanten.filter(\.nurAbwaerts), [Kante(y: 0, xVon: 0, xBis: 155, nurAbwaerts: true)])
    }

    func test_mitte_parktAussen() throws {
        let a = try berechneAufteilung(monitor: mitte, teilung: .vier, andere: [h, aussen])
        XCTAssertEqual(a.parkRahmen, rect(-2560, -1440, 2560, 1440))
    }

    func test_mitte_rueckt() throws {
        let gross = try berechneAufteilung(monitor: mitte, teilung: .zwei, stufe: .amMeisten, andere: [h, aussen])
        XCTAssertEqual(gross.bereiche.map { $0.rahmen.size }, [size(1707, 1920), size(1707, 1920)])
        XCTAssertEqual(gross.block, rect(2560, 0, 3414, 1920))
        XCTAssertEqual(lagen(gross), [1: point(0, 0), 3: point(5974, 0)])
        XCTAssertEqual(gross.parkRahmen, rect(5974, 1920, 2560, 1440))

        let klein = try berechneAufteilung(monitor: mitte, teilung: .zwei, stufe: .groesser, andere: [h, aussen])
        XCTAssertEqual(klein.bereiche.map { $0.rahmen.size }, [size(1138, 1280), size(1138, 1280)])
        XCTAssertEqual(klein.block, rect(2560, 0, 2276, 1280))
        XCTAssertEqual(lagen(klein)[3], point(4836, 0))
        XCTAssertEqual(klein.parkRahmen, rect(-2560, -1440, 2560, 1440))
    }

    func test_mitte_hauptRechts() throws {
        let a = mon(2, -5120, 0, 2560, 1440)
        let b = mon(3, -2560, 0, 2560, 1440)
        let ergebnis = try berechneAufteilung(monitor: b, teilung: .zwei, stufe: .amMeisten, andere: [a, h])
        XCTAssertEqual(ergebnis.block, rect(-3414, 0, 3414, 1920))
        XCTAssertEqual(lagen(ergebnis), [2: point(-5974, 0), 1: point(0, 0)])
        XCTAssertEqual(ergebnis.parkRahmen, rect(0, 1920, 2560, 1440))
    }

    func test_parkAussen() throws {
        let a = try berechneAufteilung(monitor: rechts, teilung: .vier, andere: [macbook, links], park: .aussen)
        XCTAssertEqual(a.parkRahmen, rect(1512, 982, 2880, 1620))
    }

    func test_ruecktNurWennNoetig() throws {
        let andere = [h, mon(3, 5120, 0, 1440, 2560), mon(4, 2560, 1440, 2560, 1120)]
        let klein = try berechneAufteilung(monitor: mitte, teilung: .zwei, stufe: .groesser, andere: andere)
        XCTAssertEqual(klein.block, rect(2560, 160, 2276, 1280))
        XCTAssertEqual(lagen(klein), [1: point(0, 0), 3: point(5120, 0), 4: point(2560, 1440)])
        XCTAssertEqual(klein.parkRahmen, rect(0, 2560, 2560, 1440))
        XCTAssertEqual(klein.kanten, [Kante(y: 1440, xVon: 2560, xBis: 4836, nurAbwaerts: true)])

        let gross = try berechneAufteilung(monitor: mitte, teilung: .zwei, stufe: .mehr, andere: andere)
        XCTAssertEqual(lagen(gross)[3], point(5404, 0))
        XCTAssertEqual(gross.block, rect(2560, -160, 2844, 1600))

        let heute = try berechneAufteilung(monitor: mitte, teilung: .zwei, andere: andere)
        XCTAssertEqual(heute.parkRahmen, rect(0, 2560, 2560, 1440))
    }

    func test_stufeNichtMoeglich() throws {
        let andere = [mon(2, -2730, -1620, 2880, 1620), mon(3, 1390, -1620, 2880, 1620)]
        XCTAssertThrowsError(try berechneAufteilung(monitor: macbook, teilung: .zwei, stufe: .groesser, andere: andere)) {
            XCTAssertEqual($0 as? Aufteilungsfehler, .stufeNichtMoeglich)
        }
        let heute = try berechneAufteilung(monitor: macbook, teilung: .zwei, andere: andere)
        XCTAssertEqual(heute.hauptBereich, 1)
        XCTAssertEqual(heute.parkRahmen, rect(1512, 982, 1512, 982))

        let mehr = try berechneAufteilung(monitor: macbook, teilung: .zwei, stufe: .mehr, andere: andere)
        XCTAssertEqual(mehr.block, rect(0, 0, 1680, 1091))
        XCTAssertEqual(lagen(mehr), [2: point(-2562, -1620), 3: point(1558, -1620)])
    }

    func test_haupt_allein() throws {
        let vier = try berechneAufteilung(monitor: h, teilung: .vier, andere: [])
        XCTAssertEqual(vier.hauptBereich, 3)
        XCTAssertEqual(vier.bereiche.map(\.rahmen), [
            rect(0, -720, 1280, 720), rect(1280, -720, 1280, 720),
            rect(0, 0, 1280, 720), rect(1280, 0, 1280, 720),
        ])
        XCTAssertEqual(vier.block, rect(0, -720, 2560, 1440))
        XCTAssertEqual(vier.parkRahmen, rect(2560, -2160, 2560, 1440))
        XCTAssertEqual(vier.kanten, [Kante(y: 0, xVon: 0, xBis: 2560)])

        let zwei = try berechneAufteilung(monitor: h, teilung: .zwei, andere: [])
        XCTAssertEqual(zwei.hauptBereich, 1)
        XCTAssertEqual(zwei.bereiche.map(\.rahmen), [rect(0, 0, 1280, 1440), rect(1280, 0, 1280, 1440)])
        XCTAssertEqual(zwei.parkRahmen, rect(2560, -1440, 2560, 1440))
    }

    func test_haupt_macbook() throws {
        // Seit der Messung am Gerät (05.12.2026): Bei Faktor 2 ist ein Bereich unter 540 Punkten Höhe zu klein.
        for andere in [[], [links, rechts]] {
            XCTAssertThrowsError(try berechneAufteilung(monitor: macbook, teilung: .vier, andere: andere)) {
                XCTAssertEqual($0 as? Aufteilungsfehler, .zuKlein)
            }
        }

        let allein = try berechneAufteilung(monitor: macbook, teilung: .vier, stufe: .mehr, andere: [])
        XCTAssertEqual(allein.hauptBereich, 3)
        XCTAssertEqual(allein.bereiche.map(\.rahmen), [
            rect(0, -546, 840, 546), rect(840, -546, 840, 546),
            rect(0, 0, 840, 546), rect(840, 0, 840, 546),
        ])
        XCTAssertEqual(allein.bereiche.map(\.pixel), Array(repeating: size(1680, 1092), count: 4))
        XCTAssertEqual(allein.block, rect(0, -546, 1680, 1092))
        XCTAssertEqual(allein.parkRahmen, rect(1680, -1528, 1512, 982))

        let a = try berechneAufteilung(monitor: macbook, teilung: .vier, stufe: .mehr, andere: [links, rechts])
        XCTAssertEqual(a.hauptBereich, 3)
        XCTAssertEqual(a.bereiche[2].rahmen, rect(0, 0, 840, 546))
        XCTAssertEqual(a.block, rect(0, -546, 1680, 1092))
        XCTAssertEqual(lagen(a), [4: point(-2725, -2166), 3: point(166, -2166)])
        XCTAssertEqual(a.parkRahmen, rect(1680, 546, 1512, 982))
        XCTAssertEqual(a.kanten, [Kante(y: 0, xVon: 0, xBis: 1680)])
        XCTAssertThrowsError(try berechneAufteilung(monitor: macbook, teilung: .drei, andere: [links, rechts])) {
            XCTAssertEqual($0 as? Aufteilungsfehler, .zuKlein)
        }
    }

    func test_haupt_studio() throws {
        let studio = mon(3, 0, 0, 2880, 1620, haupt: true)
        let andere = [mon(1, -166, 1620, 1512, 982), mon(4, -2891, 0, 2880, 1620)]
        let a = try berechneAufteilung(monitor: studio, teilung: .vier, stufe: .amMeisten, andere: andere)
        XCTAssertEqual(a.block, rect(0, -1080, 3836, 2160))
        XCTAssertEqual(a.hauptBereich, 3)
        XCTAssertEqual(lagen(a), [1: point(-166, 1080), 4: point(-2891, -540)])
        XCTAssertEqual(a.parkRahmen, rect(3836, -2700, 2880, 1620))
        XCTAssertEqual(a.kanten, [
            Kante(y: 0, xVon: 0, xBis: 3836),
            Kante(y: 1080, xVon: 0, xBis: 1346, nurAbwaerts: true),
        ])
    }

    func test_lueckenlos() throws {
        var gueltig = 0
        var zuKlein = 0
        var nichtMoeglich = 0
        var schmaler = 0
        for breite: CGFloat in [1920, 2560, 2880, 3008, 5120] {
            for hoehe: CGFloat in [1080, 1440, 1620, 1692, 2160] {
                let m = mon(2, 1512, 0, breite, hoehe)
                for teilung in Teilung.allCases {
                    for stufe in Stufe.allCases {
                        let fall = "\(breite) × \(hoehe), \(teilung), \(stufe)"
                        // Zu klein: Breite (drei Bereiche bei 1920, „größer“: 569 Punkte) oder Höhe (Teilungen mit
                        // Vierer-Maßen — vier, groß links/rechts — bei 1080, „größer“: 480 Punkte, Mindesthöhe bei
                        // Faktor 2 ist 540).
                        let breiteZuKlein = breite == 1920 && teilung == .drei && stufe == .groesser
                        let hoeheZuKlein = hoehe == 1080 && teilung.zeilen == 2 && stufe == .groesser
                        if breiteZuKlein { XCTAssertEqual(stufe.punkte(640), 569, fall) }
                        let a: Aufteilung
                        do {
                            a = try berechneAufteilung(monitor: m, teilung: teilung, stufe: stufe, andere: [macbook])
                        } catch Aufteilungsfehler.zuKlein {
                            XCTAssertTrue(breiteZuKlein || hoeheZuKlein, fall)
                            zuKlein += 1
                            continue
                        } catch Aufteilungsfehler.stufeNichtMoeglich {
                            // „4K-Breite“ bei „wie heute“ — kommt in dieser Matrix nicht vor.
                            XCTAssertEqual(stufe, .wieHeute, fall)
                            nichtMoeglich += 1
                            continue
                        }
                        XCTAssertFalse(breiteZuKlein || hoeheZuKlein, fall)
                        pruefeUeberdeckung(a.bereiche.map(\.kachel), rect(0, 0, breite, hoehe), fall)
                        pruefeUeberdeckung(a.bereiche.map(\.rahmen), a.block, fall)
                        XCTAssertEqual(a.block.origin, point(1512, 0), fall)
                        if stufe == .wieHeute {
                            XCTAssertEqual(a.block, m.rahmen, fall)
                        }
                        // 4K-Breite: kein Bereich hat 3840 oder 4096 Pixel; wo einer so breit gewesen wäre, ist er 2 Punkte schmaler.
                        for bereich in a.bereiche {
                            XCTAssertFalse([3840, 4096].contains(bereich.pixel.width), fall)
                        }
                        if a.bereiche.contains(where: { $0.rahmen.width != stufe.punkte($0.kachel.width) }) {
                            schmaler += 1
                        }
                        XCTAssertEqual(a.bereiche.count, teilung.anzahl, fall)
                        XCTAssertEqual(a.bereiche.map(\.nummer), Array(1...teilung.anzahl), fall)
                        XCTAssertNil(a.hauptBereich, fall)
                        // Dieselbe Größe als Hauptbildschirm: genau ein Bereich bei (0,0), und es ist `hauptBereich`
                        // (bei groß links/rechts der große). Der Halter erkennt den Hauptbildschirm am Eintrag bei (0,0).
                        var hm = m
                        hm.rahmen.origin = .zero
                        hm.istHaupt = true
                        let h = try berechneAufteilung(monitor: hm, teilung: teilung, stufe: stufe, andere: [])
                        pruefeUeberdeckung(h.bereiche.map(\.rahmen), h.block, fall)
                        let amUrsprung = h.bereiche.filter { $0.rahmen.origin == .zero }.map(\.nummer)
                        XCTAssertEqual(amUrsprung, h.hauptBereich.map { [$0] }, fall)
                        let plan = halterplan(h, monitorMillimeter: size(600, 340))
                        XCTAssertEqual(plan.neu.filter { $0.ursprung == .zero }.map(\.nummer), amUrsprung, fall)
                        XCTAssertFalse(plan.bestehende.contains { $0.ursprung == .zero }, fall)
                        if teilung == .dreiGrossLinks || teilung == .dreiGrossRechts {
                            let groesste = h.bereiche.max { $0.rahmen.height < $1.rahmen.height }!
                            XCTAssertEqual(h.hauptBereich, groesste.nummer, fall)
                            XCTAssertEqual(h.hauptBereich, teilung == .dreiGrossLinks ? 1 : 3, fall)
                        }
                        gueltig += 1
                    }
                }
            }
        }
        // 25 Monitorgrößen × 5 Teilungen × 5 Stufen = 625 Fälle: 20 zu klein (5 × „drei, 1920 breit, größer“ +
        // je 5 × „vier / groß links / groß rechts, 1080 hoch, größer“), 0 × „Stufe nicht möglich“, 605 gültig; davon
        // 20 mit schmalerem Bereich (2880 breit, zwei, vier, groß links oder groß rechts, „am meisten“: 1920 Punkte =
        // 3840 Pixel, je 5 Höhen).
        XCTAssertEqual(gueltig, 605)
        XCTAssertEqual(zuKlein, 20)
        XCTAssertEqual(nichtMoeglich, 0)
        XCTAssertEqual(schmaler, 20)
    }

    func test_dreiGross_macbookHaupt() throws {
        // MacBook 1512 × 982 als Hauptbildschirm, groß rechts, „am meisten“: Felder 1008 × 655, der große Bereich
        // (rechts, 1008 × 1310) liegt bei (0,0) und trägt Menüleiste und Dock. Nachbarn wie in test_haupt_macbook:
        // ohne Verschiebung lägen sie bei (-2725,-1620) und (166,-1620); die Welt rückt um dx = -1008, dy = 0.
        let a = try berechneAufteilung(monitor: macbook, teilung: .dreiGrossRechts, stufe: .amMeisten, andere: [links, rechts])
        XCTAssertEqual(a.hauptBereich, 3)
        XCTAssertEqual(a.bereiche.map(\.nummer), [1, 2, 3])
        XCTAssertEqual(a.bereiche.map(\.rahmen), [
            rect(-1008, 0, 1008, 655), rect(-1008, 655, 1008, 655), rect(0, 0, 1008, 1310),
        ])
        XCTAssertEqual(a.bereiche.map(\.pixel), [size(2016, 1310), size(2016, 1310), size(2016, 2620)])
        XCTAssertEqual(a.bereiche.map(\.kachel), [
            rect(0, 0, 756, 491), rect(0, 491, 756, 491), rect(756, 0, 756, 982),
        ])
        XCTAssertEqual(a.block, rect(-1008, 0, 2016, 1310))
        XCTAssertEqual(lagen(a), [4: point(-3733, -1620), 3: point(-842, -1620)])
        XCTAssertEqual(a.parkRahmen, rect(1008, 1310, 1512, 982))
        XCTAssertEqual(a.kanten, [])

        XCTAssertThrowsError(try berechneAufteilung(monitor: macbook, teilung: .dreiGrossRechts, andere: [links, rechts])) {
            XCTAssertEqual($0 as? Aufteilungsfehler, .zuKlein)
        }
    }

    func test_dreiGross_studio() throws {
        // Studio „rechts“ (über dem MacBook), „am meisten“: die Maße der Vierer-Teilung (test_rechts_amMeisten),
        // die große Seite aus zwei Feldern zusammengelegt. Kein Hauptbildschirm → Block und Nachbarn wie beim Vierer.
        let gl = try berechneAufteilung(monitor: rechts, teilung: .dreiGrossLinks, stufe: .amMeisten, andere: [macbook, links])
        XCTAssertEqual(gl.bereiche.map(\.rahmen), [
            rect(166, -2160, 1918, 2160), rect(2084, -2160, 1918, 1080), rect(2084, -1080, 1918, 1080),
        ])
        XCTAssertEqual(gl.bereiche.map(\.pixel), [size(3836, 4320), size(3836, 2160), size(3836, 2160)])
        XCTAssertEqual(gl.bereiche.map(\.kachel), [
            rect(0, 0, 1440, 1620), rect(1440, 0, 1440, 810), rect(1440, 810, 1440, 810),
        ])
        XCTAssertEqual(gl.block, rect(166, -2160, 3836, 2160))
        XCTAssertEqual(gl.parkRahmen, rect(4002, -3780, 2880, 1620))
        XCTAssertEqual(gl.kanten, [Kante(y: 0, xVon: 166, xBis: 1512, nurAbwaerts: true)])
        XCTAssertEqual(lagen(gl), [1: point(0, 0), 4: point(-2725, -1620)])
        XCTAssertNil(gl.hauptBereich)

        let gr = try berechneAufteilung(monitor: rechts, teilung: .dreiGrossRechts, stufe: .amMeisten, andere: [macbook, links])
        XCTAssertEqual(gr.bereiche.map(\.rahmen), [
            rect(166, -2160, 1918, 1080), rect(166, -1080, 1918, 1080), rect(2084, -2160, 1918, 2160),
        ])
        XCTAssertEqual(gr.bereiche.map(\.kachel), [
            rect(0, 0, 1440, 810), rect(0, 810, 1440, 810), rect(1440, 0, 1440, 1620),
        ])
        XCTAssertEqual(gr.block, gl.block)
    }

    func test_fehler() {
        let klein = mon(2, 0, 0, 1200, 800)
        var gespiegelt = klein
        gespiegelt.istGespiegelt = true
        gespiegelt.faktor = 3
        var unbekannt = klein
        unbekannt.faktor = 3
        let faelle: [(Monitor, Aufteilungsfehler)] = [
            (gespiegelt, .istGespiegelt), (unbekannt, .unbekannterFaktor), (klein, .zuKlein),
        ]
        for (m, erwartet) in faelle {
            XCTAssertThrowsError(try berechneAufteilung(monitor: m, teilung: .drei, andere: [])) {
                XCTAssertEqual($0 as? Aufteilungsfehler, erwartet)
            }
        }
    }

    func test_halterplan() throws {
        let a = try berechneAufteilung(monitor: rechts, teilung: .vier, andere: [macbook, links])
        let mm = size(600, 340)
        let plan = halterplan(a, monitorMillimeter: mm)
        XCTAssertEqual(plan.neu.count, 4)
        XCTAssertEqual(plan.neu[1].ursprung, point(1606, -1620))
        XCTAssertEqual(plan.neu[0], Halterplan.Neu(
            nummer: 1, punkte: size(1440, 810), pixel: size(2880, 1620), faktor: 2,
            bildrate: 60, millimeter: size(300, 170), ursprung: point(166, -1620)
        ))
        XCTAssertEqual(plan.bestehende.sorted { $0.id < $1.id }, [
            Halterplan.Lage(id: 1, ursprung: point(0, 0), groesse: size(1512, 982)),
            Halterplan.Lage(id: 3, ursprung: point(3046, -3240), groesse: size(2880, 1620)),
            Halterplan.Lage(id: 4, ursprung: point(-2725, -1620), groesse: size(2880, 1620)),
        ])

        let allein = try berechneAufteilung(monitor: h, teilung: .vier, andere: [])
        let hauptplan = halterplan(allein, monitorMillimeter: mm)
        XCTAssertEqual(hauptplan.neu[2].ursprung, point(0, 0))
        XCTAssertEqual(hauptplan.bestehende, [
            Halterplan.Lage(id: 1, ursprung: point(2560, -2160), groesse: size(2560, 1440)),
        ])
    }

    private func lagen(_ a: Aufteilung) -> [UInt32: CGPoint] {
        Dictionary(uniqueKeysWithValues: a.andere.map { ($0.id, $0.ursprung) })
    }

    private func pruefeUeberdeckung(_ rahmen: [CGRect], _ ziel: CGRect, _ fall: String) {
        XCTAssertEqual(rahmen.reduce(CGRect.null) { $0.union($1) }, ziel, fall)
        XCTAssertEqual(rahmen.reduce(0) { $0 + $1.width * $1.height }, ziel.width * ziel.height, fall)
        for (index, erster) in rahmen.enumerated() {
            for zweiter in rahmen.dropFirst(index + 1) {
                XCTAssertEqual(erster.intersection(zweiter).isEmpty, true, fall)
            }
        }
    }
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
