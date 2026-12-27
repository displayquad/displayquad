import CoreGraphics
import Foundation
import XCTest
@testable import TeilerKit

/// „Linien frei ziehen“: Rechnung mit krummen Anteilen und alle Züge an einer Linie.
final class LinienTests: XCTestCase {
    private let studio = mon(2880, 1620, 2), schirm2560 = mon(2560, 1440, 2)
    private let zwei = Teilung.zwei.form, drei = Teilung.drei.form, vier = Teilung.vier.form
    /// ¼ | 5/12 | ⅓: an 2560 Punkten 641, 1066 und 853 breit.
    private let viertelFuenfVier = Teilform([.init(zwoelftel: 3, bereiche: 1), .init(zwoelftel: 5, bereiche: 1), .init(zwoelftel: 4, bereiche: 1)])
    private let mitte = Linie.senkrecht(0)
    private var zug: Linienzug { Linienzug(monitor: studio, stufe: .wieHeute) }
    private var zug2560: Linienzug { Linienzug(monitor: schirm2560, stufe: .wieHeute) }

    private func breiten(_ f: Teilform, _ st: Stufe = .wieHeute, an m: Monitor? = nil) throws -> [CGFloat] {
        try bereichsmasse(monitor: m ?? studio, form: f, stufe: st).breiten
    }

    // MARK: Senkrecht ziehen

    func test_frei() throws {
        XCTAssertEqual(try breiten(zug.frei(zwei, mitte, nach: 0.62, fang: 0)), [1786, 1094])
        XCTAssertEqual(try breiten(zug.frei(zwei, mitte, nach: 0, fang: 0)), [640, 2240])       // klemmt an der Mindestbreite
        XCTAssertEqual(try breiten(zug.frei(zwei, mitte, nach: 1, fang: 0)), [2240, 640])
        let am = Linienzug(monitor: studio, stufe: .amMeisten).frei(zwei, mitte, nach: 0, fang: 0)
        let m = try bereichsmasse(monitor: studio, form: am, stufe: .amMeisten)
        XCTAssertEqual(m.kachelbreiten[0], 480)
        XCTAssertEqual(m.breiten[0], 640)
    }

    func test_raster() throws {
        XCTAssertEqual(try breiten(zug.raster(zwei, mitte, nach: 0.7)), [1918, 962])            // 1920 = 3840 Pixel, gesperrt
        XCTAssertEqual(try breiten(zug.raster(zwei, mitte, nach: 0.05)), [720, 2160])
    }

    func test_schritte() throws {
        let f = zug.frei(zwei, mitte, nach: 1919.0 / 2880, fang: 0)
        XCTAssertEqual(try breiten(f)[0], 1919)
        let rechts = zug.schritt(f, mitte, 1)
        XCTAssertEqual(try breiten(rechts)[0], 1921)                                          // über die gesperrten 1920 hinweg
        let zurueck = zug.schritt(rechts, mitte, -1)
        XCTAssertEqual(try breiten(zurueck)[0], 1919)
        XCTAssertEqual(try breiten(zug.schritt(zurueck, mitte, -10))[0], 1909)
        XCTAssertEqual(try breiten(zug.rasterschritt(f, mitte, 1)), [2160, 720])
    }

    func test_schritteTreffenJedenPunkt_undKommenZurSelbenForm() {
        XCTAssertEqual(zug2560.ort(drei, mitte), 854)
        var f = drei
        for (n, ort) in [(-1, 853), (-1, 852), (1, 853), (1, 854)] {
            f = zug2560.schritt(f, mitte, n)
            XCTAssertEqual(zug2560.ort(f, mitte), ort)
        }
        XCTAssertEqual(f, drei)          // keine neue „Behalten?“-Frage
    }

    /// Auf 640 ergibt der zurückgerechnete Anteil glatte Zwölftel (¼), deren Rest-Punkt die Linie auf 641 schiebt: Der Anteil daneben trifft.
    func test_schrittUeberspringtKeinenPunkt() {
        XCTAssertEqual(zug2560.ort(viertelFuenfVier, mitte), 641)
        for stufe in [Stufe.wieHeute, .mehr] {
            let z = Linienzug(monitor: schirm2560, stufe: stufe)
            XCTAssertEqual(z.ort(z.schritt(viertelFuenfVier, mitte, -1), mitte), 640, "\(stufe)")
        }
    }

    func test_gleicherOrtGleicheForm() {
        XCTAssertEqual(zug.frei(zwei, mitte, nach: 1918.0 / 2880, fang: 0), zug.raster(zwei, mitte, nach: 0.7))
        let drittel = Teilform([.init(zwoelftel: 4, bereiche: 1), .init(zwoelftel: 8, bereiche: 1)])
        XCTAssertEqual(zug2560.frei(drittel, mitte, nach: 854.0 / 2560, fang: 0), drittel)
    }

    func test_andereLinieBleibtStehen() {
        let f = zug2560.frei(drei, .senkrecht(1), nach: 1708.0 / 2560, fang: 0)
        XCTAssertEqual(zug2560.ort(f, .senkrecht(1)), 1708)
        XCTAssertEqual(zug2560.ort(f, mitte), 853)
        let g = zug2560.schritt(f, .senkrecht(1), 1)
        XCTAssertEqual(zug2560.ort(g, .senkrecht(1)), 1709)
        XCTAssertEqual(zug2560.ort(g, mitte), 853)
    }

    // MARK: Waagerecht ziehen

    func test_waagerechtKlemmtAnDerMindesthoehe() throws {
        let f = zug.frei(vier, .waagerecht(spalte: 0, 0), nach: 0, fang: 0)
        XCTAssertEqual(try bereichsmasse(monitor: studio, form: f, stufe: .wieHeute).hoehen, [[540, 1080], [810, 810]])
    }

    func test_waagerechteUntereLinie_untererRand() {
        let z = Linienzug(monitor: schirm2560, stufe: .nochMehr)
        let f = Teilform([.init(breite: 6000, hoehen: [3683, 3675, 4642]), .init(zwoelftel: 6, bereiche: 1)])
        XCTAssertEqual(z.spielraum(f, .waagerecht(spalte: 0, 1))?.lowerBound, 883)
    }

    func test_fang() throws {
        let links = try XCTUnwrap(vier.mit(.waagerecht(spalte: 0, 0), lage: 7000))
        let rechts = Linie.waagerecht(spalte: 1, 0)
        XCTAssertEqual(zug.frei(links, rechts, nach: 0.59, fang: 0.02).lage(rechts), 7000)
        XCTAssertNotEqual(zug.frei(links, rechts, nach: 0.59, fang: 0).lage(rechts), 7000)
    }

    func test_fangNimmtDieNaechsteZulaessige() {
        func anteil(_ p: Int) -> Int { (p * 12_000 + 810) / 1620 }
        func spalte(_ orte: [Int]) -> Teilform.Spalte {
            let kanten = [0] + orte.map(anteil) + [12_000]
            return .init(breite: 4000, hoehen: zip(kanten.dropFirst(), kanten).map { $0 - $1 })
        }
        // 600 läge näher, ließe dem mittleren Bereich links aber zu wenig Höhe.
        let z = Linienzug(monitor: studio, stufe: .mehr), oben = Linie.waagerecht(spalte: 0, 0)
        let f = Teilform([spalte([520, 1080]), spalte([600]), spalte([590])])
        XCTAssertEqual(z.ort(z.frei(f, oben, nach: 599.0 / 1620, fang: 0.02), oben), 590)
    }

    func test_gleicheLageGleicheHoehe() throws {
        let f = Teilform([.init(breite: 6000, hoehen: [3630, 3637, 4733]), .init(breite: 6000, hoehen: [3630, 8370])])
        XCTAssertEqual(try bereichsmasse(monitor: studio, form: f, stufe: .mehr).hoehen.map(\.first), [545, 545])
    }

    func test_beweglich() {
        let linie = Linie.waagerecht(spalte: 0, 0)
        let zweiHoch = Teilform([.init(zwoelftel: 12, bereiche: 2)]), dreiHoch = Teilform([.init(zwoelftel: 12, bereiche: 3)])
        let groesser = Linienzug(monitor: studio, stufe: .groesser)
        XCTAssertFalse(groesser.beweglich(zweiHoch, linie, raster: true))
        XCTAssertTrue(groesser.beweglich(zweiHoch, linie, raster: false))
        XCTAssertFalse(zug.beweglich(dreiHoch, linie, raster: true))
        XCTAssertFalse(zug.beweglich(dreiHoch, linie, raster: false))
    }

    // MARK: Ränder der Rechnung

    func test_sperrbreite() throws {
        // Die mittlere von drei Spalten gibt 4 Pixel an die nächste ab, die Linie davor bleibt stehen.
        let f = Teilform([.init(breite: 1500, hoehen: [12_000]), .init(breite: 9000, hoehen: [12_000]), .init(breite: 1500, hoehen: [12_000])])
        XCTAssertEqual(try breiten(f, an: mon(5120, 1440, 1)), [640, 3836, 644])
        // Eine einzelne Spalte kann nicht ausweichen.
        XCTAssertThrowsError(try breiten(Teilform([.init(zwoelftel: 12, bereiche: 2)]), an: mon(1920, 1080, 2))) {
            XCTAssertEqual($0 as? Aufteilungsfehler, .stufeNichtMoeglich)
        }
    }

    func test_unbrauchbarerMonitor_keinAbsturz() {
        XCTAssertEqual(roheBereichsmasse(monitor: mon(2880, 1620, 0), form: zwei, stufe: .wieHeute).breiten, [1440, 1440])
        for m in [mon(0, 0, 2), mon(2880, 1620, 0)] {
            let z = Linienzug(monitor: m, stufe: .wieHeute)
            for l in vier.linien {
                _ = z.ort(vier, l)
                _ = z.beweglich(vier, l, raster: true)
                for f in [z.frei(vier, l, nach: 0.4, fang: 0.02), z.raster(vier, l, nach: 0.4), z.schritt(vier, l, 1),
                          z.rasterschritt(vier, l, 1)] { XCTAssertTrue(f.istGueltig) }
            }
        }
        XCTAssertEqual(Linienzug(monitor: mon(0, 0, 2), stufe: .wieHeute).frei(zwei, mitte, nach: 0.5, fang: 0), zwei)
    }

    /// Eine Linie, die es in der Form nicht (mehr) gibt: Jeder Zug lässt die Form, wie sie ist.
    func test_unbekannteLinie_unveraendert() {
        for l in [Linie.senkrecht(1), .senkrecht(-1), .waagerecht(spalte: 0, 0), .waagerecht(spalte: 5, 0)] {
            XCTAssertNil(zwei.lage(l))
            XCTAssertNil(zwei.mit(l, lage: 6000))
            XCTAssertNil(zug.ort(zwei, l))
            XCTAssertNil(zug.ort(Teilform([]), l))
            XCTAssertEqual(zug.frei(zwei, l, nach: 0.3, fang: 0.02), zwei)
            XCTAssertEqual(zug.raster(zwei, l, nach: 0.3), zwei)
            XCTAssertEqual(zug.schritt(zwei, l, 1), zwei)
            XCTAssertEqual(zug.rasterschritt(zwei, l, 1), zwei)
            XCTAssertFalse(zug.beweglich(zwei, l, raster: true))
            XCTAssertFalse(zug.beweglich(zwei, l, raster: false))
        }
    }

    /// Jeder Punkt des Spielraums ist genau erreichbar, außer ein Nachbar der Linie wäre dort 3840 oder 4096 Pixel breit.
    func test_jederPunktErreichbar() {
        for m in [studio, schirm2560, mon(1512, 982, 2), mon(5120, 1440, 1), mon(1920, 1080, 1)] {
            for stufe in Stufe.allCases {
                let z = Linienzug(monitor: m, stufe: stufe)
                for form in [zwei, drei, vier, viertelFuenfVier] { for l in form.linien {
                    guard let r = z.spielraum(form, l) else { continue }
                    let fehlt = r.filter { z.auf($0, form, l) == nil }
                    var gesperrt: [Int] = []
                    if case .senkrecht(let j) = l, stufe == .wieHeute {
                        let links = j == 0 ? 0 : z.ort(form, .senkrecht(j - 1))!
                        let rechts = j == form.spalten.count - 2 ? Int(m.rahmen.width) : z.ort(form, .senkrecht(j + 1))!
                        gesperrt = r.filter { p in [p - links, rechts - p].contains { [3840, 4096].contains($0 * m.faktor) } }
                    }
                    XCTAssertEqual(fehlt, gesperrt, "\(m.rahmen.size) \(stufe) \(form.kurz) \(l)")
                } }
            }
        }
    }

    // MARK: Speichern

    func test_freieForm_hinUndZurueck() throws {
        let frei = Teilform([.init(breite: 7441, hoehen: [12_000]), .init(breite: 4559, hoehen: [5000, 7000])])
        let daten = try JSONEncoder().encode(frei)
        XCTAssertEqual(try JSONSerialization.jsonObject(with: daten) as? NSDictionary, [
            "spalten": [["breite": 7441, "hoehen": [12_000]], ["breite": 4559, "hoehen": [5000, 7000]]],
        ])
        XCTAssertEqual(try JSONDecoder().decode(Teilform.self, from: daten), frei)
        XCTAssertEqual(frei.protokollWert, "Form 7441/12000,4559/5000+7000")

        let suite = "LinienTests-\(UUID().uuidString)", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let g = Gedaechtnis(defaults: defaults)
        // Glatte Breite, krumme Höhe: die ganze Form steht in der neuen Schreibweise.
        let gemischt = Teilform([.init(zwoelftel: 6, bereiche: 1), .init(breite: 6000, hoehen: [5000, 7000])])
        for f in [frei, gemischt] {
            g.setze(uuid: "A", form: f, stufe: .mehr)
            XCTAssertEqual(g.eintrag("A")?.form, f)
        }
        let roh = defaults.dictionary(forKey: Gedaechtnis.Schluessel.eintraege)?["A"] as? [String: Any]
        XCTAssertEqual(roh?["form"] as? [[Int]], [[6000, 12_000], [6000, 5000, 7000]])
        XCTAssertNil(roh?["teilung"])
    }

    // MARK: Zufallsprobe

    /// 2000 Züge aller Arten: Die Bereiche decken den Block und die Kacheln den Monitor lückenlos, ein Schritt geht nie in die falsche
    /// Richtung, und an den Größen seiner Bildschirme rückt eine nicht gezogene Linie höchstens um 1 Punkt.
    func test_zufaelligeZuege() throws {
        var g = Zufall(stand: 27_12_2026)
        let schirme = [(studio, true), (schirm2560, true), (mon(1512, 982, 2), true), (mon(5120, 1440, 1), false),
                       (mon(3840, 2160, 1), false), (mon(3440, 1440, 1), false), (mon(1920, 1080, 1), false)]
        var zuege = 0
        while zuege < 2000 {
            let (m, seiner) = schirme.randomElement(using: &g)!, stufe = Stufe.allCases.randomElement(using: &g)!
            let k = Int.random(in: 1...3, using: &g)
            var form = Teilform((0..<k).map { _ in
                .init(zwoelftel: 12 / k, bereiche: Int.random(in: (k == 1 ? 2 : 1)...3, using: &g))
            })
            guard (try? berechneAufteilung(monitor: m, form: form, stufe: stufe, andere: [])) != nil else { continue }
            let z = Linienzug(monitor: m, stufe: stufe)
            for _ in 0..<6 {
                let l = form.linien.randomElement(using: &g)!, vor = form
                let ziel = Double.random(in: -0.1...1.1, using: &g)
                let fall = "\(m.rahmen.size) \(stufe) \(vor.kurz) \(l) \(ziel)"
                var richtung = 0
                switch Int.random(in: 0...3, using: &g) {
                case 0: form = z.frei(form, l, nach: ziel, fang: 0.02)
                case 1: form = z.raster(form, l, nach: ziel)
                case 2: richtung = ziel > 0.5 ? 1 : -1; form = z.rasterschritt(form, l, richtung)
                default: richtung = [-10, -1, 1, 10].randomElement(using: &g)!; form = z.schritt(form, l, richtung)
                }
                zuege += 1
                if form != vor, richtung != 0 { XCTAssertGreaterThan((z.ort(form, l)! - z.ort(vor, l)!) * richtung, 0, fall) }
                if seiner {
                    for q in form.linien where q != l { XCTAssertLessThanOrEqual(abs(z.ort(form, q)! - z.ort(vor, q)!), 1, fall) }
                }
                let a = try berechneAufteilung(monitor: m, form: form, stufe: stufe, andere: [])
                pruefeUeberdeckung(a.bereiche.map(\.rahmen), a.block, fall)
                pruefeUeberdeckung(a.bereiche.map(\.kachel), CGRect(origin: .zero, size: m.rahmen.size), fall)
                XCTAssertEqual(try JSONDecoder().decode(Teilform.self, from: JSONEncoder().encode(form)), form, fall)
            }
        }
    }

    private func pruefeUeberdeckung(_ rahmen: [CGRect], _ ziel: CGRect, _ fall: String) {
        XCTAssertEqual(rahmen.reduce(CGRect.null) { $0.union($1) }, ziel, fall)
        XCTAssertEqual(rahmen.reduce(0) { $0 + $1.width * $1.height }, ziel.width * ziel.height, fall)
        for (i, a) in rahmen.enumerated() {
            for b in rahmen[(i + 1)...] { XCTAssertTrue(a.intersection(b).isEmpty, fall) }
        }
    }
}

/// Zufall mit festem Start (SplitMix64): Jeder Lauf prüft dieselben Züge.
private struct Zufall: RandomNumberGenerator {
    var stand: UInt64
    mutating func next() -> UInt64 {
        stand &+= 0x9E37_79B9_7F4A_7C15
        var z = stand
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

private func mon(_ b: CGFloat, _ h: CGFloat, _ faktor: Int) -> Monitor {
    Monitor(id: 1, uuid: "U", name: "", rahmen: CGRect(x: 0, y: 0, width: b, height: h), faktor: faktor,
            istHaupt: true, istEingebaut: false, istGespiegelt: false, bildrate: 60)
}
