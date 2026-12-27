import CoreGraphics
import XCTest
import TeilerKit

/// Regressionswache (Plan Teil A): Die neue Rechnung über die Teilform muss für die fünf heutigen Teilungen exakt dasselbe
/// liefern wie die alte Rechnung (`AlteRechnung.swift`) — gleiche Aufteilung (Bereiche, Block, Kanten, Parkplatz, Nachbarn,
/// Hauptbereich) oder gleicher Fehler, und gleicher Halterplan.
final class RegressionswacheTests: XCTestCase {
    /// Die Aufbauten seiner Monitore: je Aufbau alle Bildschirme; jeder wird einmal der geteilte.
    private let aufbauten: [(name: String, monitore: [Monitor])] = [
        ("MacBook + zwei Studios darüber", [
            mon(1, 0, 0, 1512, 982, haupt: true), mon(4, -2725, -1620, 2880, 1620), mon(3, 166, -1620, 2880, 1620),
        ]),
        ("2560er-Reihe", [
            mon(1, 0, 0, 2560, 1440, haupt: true), mon(2, 2560, 0, 2560, 1440), mon(3, 5120, 0, 2560, 1440),
        ]),
        ("Studio allein", [mon(3, 0, 0, 2880, 1620, haupt: true)]),
        ("Mac mini + 3440 rechts", [
            mon(1, 0, 0, 1920, 1200, haupt: true), mon(2, 1920, 0, 3440, 1440, faktor: 1),
        ]),
    ]

    func test_neueGleichAlte_seineAufbauten() {
        var faelle = 0
        var gueltig = 0
        for aufbau in aufbauten {
            for geteilt in aufbau.monitore {
                let andere = aufbau.monitore.filter { $0.id != geteilt.id }
                for park in [Parkwahl.auto, .aussen] {
                    for teilung in Teilung.allCases {
                        for stufe in Stufe.allCases {
                            let fall = "\(aufbau.name), Monitor \(geteilt.id), \(teilung), \(stufe), \(park)"
                            if vergleiche(geteilt, andere, teilung, stufe, park, fall) { gueltig += 1 }
                            faelle += 1
                        }
                    }
                }
            }
        }
        // 9 Monitore × 2 Parkwahlen × 5 Teilungen × 5 Stufen
        XCTAssertEqual(faelle, 450)
        XCTAssertGreaterThan(gueltig, 100)   // die Wache vergleicht wirklich Ergebnisse, nicht nur Fehler
    }

    /// Eine Größenmatrix wie in `test_lueckenlos`, erweitert (36 Größen × Faktor 1 und 2): neben dem MacBook und als
    /// Hauptbildschirm allein.
    func test_neueGleichAlte_groessenMatrix() {
        let macbook = mon(1, 0, 0, 1512, 982, haupt: true)
        for breite: CGFloat in [1920, 2560, 2880, 3008, 3440, 5120] {
            for hoehe: CGFloat in [1080, 1200, 1440, 1620, 1692, 2160] {
                for faktor in [1, 2] {
                    let m = mon(2, 1512, 0, breite, hoehe, faktor: faktor)
                    let hm = mon(2, 0, 0, breite, hoehe, haupt: true, faktor: faktor)
                    for teilung in Teilung.allCases {
                        for stufe in Stufe.allCases {
                            let fall = "\(breite) × \(hoehe) f\(faktor), \(teilung), \(stufe)"
                            vergleiche(m, [macbook], teilung, stufe, .auto, fall + ", neben MacBook")
                            vergleiche(hm, [], teilung, stufe, .auto, fall + ", Haupt allein")
                        }
                    }
                }
            }
        }
    }

    /// Ein 4K-Monitor (Sperrbreiten 3840/4096 Pixel) und ein 4096er: Wo die alte Rechnung bei „wie heute“ wegen einer Sperrbreite
    /// absagte, weicht die neue aus; überall sonst liefern beide dasselbe.
    func test_neueGleichAlte_sperrbreiten() throws {
        let macbook = mon(1, 0, 0, 1512, 982, haupt: true)
        var ausgewichen = 0
        for (b, h) in [(CGFloat(3840), CGFloat(2160)), (4096, 2304), (7680, 2160), (8192, 2304), (3840, 1620)] {
            for faktor in [1, 2] {
                let m = mon(2, 1512, 0, b, h, faktor: faktor)
                for teilung in Teilung.allCases {
                    for stufe in Stufe.allCases {
                        let fall = "\(b) × \(h) f\(faktor), \(teilung), \(stufe)"
                        // Bei „wie heute“ wächst der Block nicht: „nicht möglich“ kann hier nur von einer Sperrbreite kommen.
                        let alt = Result { try alteBerechneAufteilung(monitor: m, teilung: teilung, stufe: stufe, andere: [macbook]) }
                        guard stufe == .wieHeute, case .failure(Aufteilungsfehler.stufeNichtMoeglich) = alt else {
                            vergleiche(m, [macbook], teilung, stufe, .auto, fall)
                            continue
                        }
                        let neu = try berechneAufteilung(monitor: m, form: teilung.form, stufe: stufe, andere: [macbook])
                        XCTAssertFalse(neu.bereiche.contains { [3840, 4096].contains($0.pixel.width) }, fall)
                        XCTAssertEqual(neu.block.size, m.rahmen.size, fall)
                        XCTAssertEqual(neu.bereiche.reduce(0) { $0 + $1.rahmen.width * $1.rahmen.height }, b * h, fall)
                        ausgewichen += 1
                    }
                }
            }
        }
        XCTAssertGreaterThan(ausgewichen, 0)
    }

    @discardableResult
    private func vergleiche(
        _ m: Monitor, _ andere: [Monitor], _ teilung: Teilung, _ stufe: Stufe, _ park: Parkwahl, _ fall: String
    ) -> Bool {
        let alt = Result { try alteBerechneAufteilung(monitor: m, teilung: teilung, stufe: stufe, andere: andere, park: park) }
        let neu = Result { try berechneAufteilung(monitor: m, form: teilung.form, stufe: stufe, andere: andere, park: park) }
        let huelle = Result { try berechneAufteilung(monitor: m, teilung: teilung, stufe: stufe, andere: andere, park: park) }
        switch (alt, neu, huelle) {
        case let (.success(a), .success(n), .success(hu)):
            XCTAssertEqual(n, a, fall)
            XCTAssertEqual(hu, a, fall)
            XCTAssertEqual(n.teilung, teilung, fall)
            let mm = CGSize(width: 600, height: 340)
            XCTAssertEqual(halterplan(n, monitorMillimeter: mm), halterplan(a, monitorMillimeter: mm), fall)
            return true
        case let (.failure(a), .failure(n), .failure(hu)):
            XCTAssertEqual(n as? Aufteilungsfehler, a as? Aufteilungsfehler, fall)
            XCTAssertEqual(hu as? Aufteilungsfehler, a as? Aufteilungsfehler, fall)
            return false
        default:
            XCTFail("\(fall): alt \(alt), neu \(neu), Hülle \(huelle)")
            return false
        }
    }
}

private func mon(
    _ id: UInt32, _ x: CGFloat, _ y: CGFloat, _ b: CGFloat, _ h: CGFloat,
    haupt: Bool = false, faktor: Int = 2
) -> Monitor {
    Monitor(
        id: id, uuid: String(id), name: "", rahmen: CGRect(x: x, y: y, width: b, height: h), faktor: faktor,
        istHaupt: haupt, istEingebaut: false, istGespiegelt: false, bildrate: 60
    )
}
