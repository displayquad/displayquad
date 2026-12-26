import XCTest
@testable import TeilerKit

final class RestlageTests: XCTestCase {
    private func lage(_ id: UInt32, _ x: CGFloat, _ y: CGFloat, _ breite: CGFloat, _ hoehe: CGFloat) -> Halterplan.Lage {
        Halterplan.Lage(id: id, ursprung: CGPoint(x: x, y: y), groesse: CGSize(width: breite, height: hoehe))
    }

    private var rueckweg: [Halterplan.Lage] {
        [lage(1, 0, 0, 1512, 982), lage(2, -2891, -1620, 2880, 1620), lage(3, 0, -1620, 2880, 1620)]
    }

    func test_ohneMacBookSchliesstSichDieLueckeVonElfPunkten() {
        let studios = restlage(rueckweg: rueckweg, vorhandene: [2, 3])
        XCTAssertEqual(studios, [lage(2, -2880, 0, 2880, 1620), lage(3, 0, 0, 2880, 1620)])
    }

    func test_vollstaendigOderOhneLueckeUnveraendert() {
        XCTAssertEqual(restlage(rueckweg: rueckweg, vorhandene: [1, 2, 3]), rueckweg)
        XCTAssertEqual(restlage(rueckweg: rueckweg, vorhandene: [1, 3]), [rueckweg[0], rueckweg[2]])
    }

    func test_einerOderKeinerUebrig() {
        XCTAssertEqual(restlage(rueckweg: rueckweg, vorhandene: [2]), [lage(2, 0, 0, 2880, 1620)])
        XCTAssertEqual(restlage(rueckweg: rueckweg, vorhandene: []), [])
    }

    func test_gleicherMittenabstandKleinereIDWirdHauptbildschirm() {
        let alt = [lage(1, 0, 0, 100, 100), lage(3, 100, 0, 100, 100), lage(2, -100, 0, 100, 100)]
        XCTAssertEqual(restlage(rueckweg: alt, vorhandene: [2, 3]),
                       [lage(3, 100, 0, 100, 100), lage(2, 0, 0, 100, 100)])
    }

    func test_kleineresStueckRuecktAlsGanzesAnDieNaechsteKante() {
        let alt = [lage(5, 0, 0, 200, 150), lage(4, 200, 0, 50, 100),
                   lage(2, 250, 0, 100, 100), lage(3, 250, 100, 100, 100)]
        XCTAssertEqual(restlage(rueckweg: alt, vorhandene: [2, 3, 5]),
                       [alt[0], lage(2, 200, 0, 100, 100), lage(3, 200, 100, 100, 100)])
    }

    func test_diagonalGenuegtEinPunktGemeinsameKante() {
        let alt = [lage(1, 0, 0, 100, 100), lage(2, 100, 0, 100, 130), lage(3, 110, 130, 50, 50)]
        // 11 nach links und 30 nach oben ist kürzer als 10 nach links und 31 nach oben.
        XCTAssertEqual(restlage(rueckweg: alt, vorhandene: [1, 3]), [alt[0], lage(3, 99, 100, 50, 50)])
    }

    func test_gleicheFlaecheHoehereIDRuecktZuerst() {
        let alt = [lage(1, 0, 0, 100, 100), lage(2, 100, 0, 40, 100), lage(3, 140, 0, 100, 100),
                   lage(4, 0, 100, 100, 100), lage(5, -30, 200, 100, 100)]
        // Rückte 1 nach rechts statt 3 nach links, läge 5 nach dem Ursprungswechsel bei x = −70.
        XCTAssertEqual(restlage(rueckweg: alt, vorhandene: [1, 3, 5]),
                       [alt[0], lage(3, 100, 0, 100, 100), lage(5, -30, 100, 100, 100)])
    }

    func test_neueRechtsMitGleicherOberkante() {
        let alt = [lage(3, 100, -40, 100, 100), lage(1, 0, 0, 100, 100)]
        let neue = [lage(7, -30, -30, 80, 90), lage(6, 0, 0, 60, 70)]
        XCTAssertEqual(restlage(rueckweg: alt, vorhandene: [1, 3], neue: neue),
                       alt + [lage(7, 200, -40, 80, 90), lage(6, 280, -40, 60, 70)])
        XCTAssertEqual(restlage(rueckweg: alt, vorhandene: [], neue: neue),
                       [lage(7, 0, 0, 80, 90), lage(6, 80, 0, 60, 70)])
    }

    /// Zusagen von `restlage` an zufälligen gültigen Anordnungen (fester Startwert): ganzzahlig, ohne Überlappung, verbunden,
    /// genau einer bei (0,0).
    func test_zufaelligeAnordnungenBleibenGueltig() {
        var zustand: UInt64 = 20261224
        func zufall(_ n: Int) -> Int {
            zustand = zustand &* 6364136223846793005 &+ 1442695040888963407
            return Int((zustand >> 33) % UInt64(n))
        }
        func beruehren(_ a: CGRect, _ b: CGRect) -> Bool {
            let hoehe = min(a.maxY, b.maxY) - max(a.minY, b.minY), breite = min(a.maxX, b.maxX) - max(a.minX, b.minX)
            return ((a.maxX == b.minX || b.maxX == a.minX) && hoehe >= 1) || ((a.maxY == b.minY || b.maxY == a.minY) && breite >= 1)
        }
        let groessen = [(1512, 982), (2880, 1620), (1920, 1080), (1080, 1920), (2560, 1440)]
        for fall in 0..<3000 {
            // Eine gültige alte Lage: jeder weitere Bildschirm hängt an einem früheren.
            var alt = [lage(1, 0, 0, 1512, 982)]
            while alt.count < 2 + fall % 4 {
                let an = CGRect(origin: alt[zufall(alt.count)].ursprung, size: .zero), g = groessen[zufall(5)]
                let anker = alt.first { $0.ursprung == an.origin }!, r = CGRect(origin: anker.ursprung, size: anker.groesse)
                let (b, h) = (CGFloat(g.0), CGFloat(g.1))
                let quer = r.minX - b + 1 + CGFloat(zufall(Int(r.width + b) - 1)), hoch = r.minY - h + 1 + CGFloat(zufall(Int(r.height + h) - 1))
                let ort = [CGPoint(x: r.maxX, y: hoch), CGPoint(x: r.minX - b, y: hoch), CGPoint(x: quer, y: r.maxY), CGPoint(x: quer, y: r.minY - h)][zufall(4)]
                let neu = CGRect(origin: ort, size: CGSize(width: b, height: h))
                if alt.allSatisfy({ CGRect(origin: $0.ursprung, size: $0.groesse).intersection(neu).isEmpty }) {
                    alt.append(lage(UInt32(alt.count + 1), ort.x, ort.y, b, h))
                }
            }
            let fehlt = UInt32(1 + zufall(alt.count))
            let r = restlage(rueckweg: alt, vorhandene: Set(alt.map(\.id)).subtracting([fehlt]), neue: fall % 3 == 0 ? [lage(99, 0, 0, 1920, 1080)] : [])
            let rahmen = r.map { CGRect(origin: $0.ursprung, size: $0.groesse) }
            XCTAssertEqual(rahmen.filter { $0.origin == .zero }.count, 1, "Fall \(fall)")
            XCTAssertTrue(rahmen.allSatisfy { $0 == $0.integral }, "Fall \(fall)")
            var erreicht: Set<Int> = [0], offen = [0]
            for i in rahmen.indices { for j in rahmen.indices where j > i { XCTAssertTrue(rahmen[i].intersection(rahmen[j]).isEmpty, "Fall \(fall): \(alt) ohne \(fehlt)") } }
            while let i = offen.popLast() { for j in rahmen.indices where beruehren(rahmen[i], rahmen[j]) && erreicht.insert(j).inserted { offen.append(j) } }
            XCTAssertEqual(erreicht.count, rahmen.count, "Fall \(fall) nicht verbunden: \(alt) ohne \(fehlt)")
        }
    }
}
