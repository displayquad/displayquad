import CoreGraphics
import Foundation
import XCTest
import TeilerKit

/// Was Fassung 1.0 gespeichert hat, wird gleich gelesen und mit denselben Schlüsseln und Werten wieder geschrieben: aktuelle Wahl,
/// Speicherplätze, gemerkte Teilungen und die Kennung bestätigter Aufteilungen.
final class AltbestandTests: XCTestCase {
    private var suite: String!
    private var defaults: UserDefaults!

    override func setUp() {
        suite = "AltbestandTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
    }
    override func tearDown() { defaults.removePersistentDomain(forName: suite) }

    private let drittel = Teilform([.init(zwoelftel: 4, bereiche: 1), .init(zwoelftel: 8, bereiche: 3)])
    private let viertel = Teilform([.init(zwoelftel: 3, bereiche: 2), .init(zwoelftel: 6, bereiche: 1), .init(zwoelftel: 3, bereiche: 2)])

    private func woerterbuch(_ daten: Data) throws -> NSDictionary? {
        try JSONSerialization.jsonObject(with: daten) as? NSDictionary
    }

    func test_aktuelleWahl() throws {
        let alt = Data("""
            {"A":{"spalten":[{"zwoelftel":4,"bereiche":1},{"zwoelftel":8,"bereiche":3}]},
             "B":{"spalten":[{"zwoelftel":3,"bereiche":2},{"zwoelftel":6,"bereiche":1},{"zwoelftel":3,"bereiche":2}]},
             "C":{"spalten":[{"zwoelftel":12,"bereiche":2}]}}
            """.utf8)
        let gelesen = try JSONDecoder().decode([String: Teilform].self, from: alt)
        XCTAssertEqual(gelesen, ["A": drittel, "B": viertel, "C": Teilform([.init(zwoelftel: 12, bereiche: 2)])])
        XCTAssertEqual(try woerterbuch(JSONEncoder().encode(gelesen)), try woerterbuch(alt))
    }

    func test_speicherplatz() throws {
        let platz = """
            {"zeit":1000,"monitore":[
              {"uuid":"A","rahmen":[[0,0],[2880,1620]],"stufe":1,
               "form":{"spalten":[{"zwoelftel":4,"bereiche":1},{"zwoelftel":8,"bereiche":3}]}},
              {"uuid":"B","rahmen":[[2880,0],[1512,982]],"stufe":0}]}
            """
        defaults.set(Data("{\"A+B\":[\(platz),null,null,null,null]}".utf8), forKey: Speicherplaetze.Schluessel.plaetze)
        let sp = Speicherplaetze(defaults: defaults), set = Monitorset(uuids: ["A", "B"])
        let p = try XCTUnwrap(sp.plaetze(fuer: set)[0])
        XCTAssertEqual(p.monitore.map(\.form), [drittel, nil])
        XCTAssertEqual(p.monitore.map(\.stufe), [.mehr, .wieHeute])

        sp.speichere(p, an: 1, fuer: set)                // schreibt alle Plätze neu
        let neu = try XCTUnwrap(defaults.data(forKey: Speicherplaetze.Schluessel.plaetze))
        XCTAssertEqual(try woerterbuch(neu), try woerterbuch(Data("{\"A+B\":[\(platz),\(platz),null,null,null]}".utf8)))
    }

    func test_gemerkteTeilungen() {
        let alt: [String: Any] = [
            "A": ["form": [[4, 1], [8, 3]], "stufe": 1, "aktiv": true, "zeit": 100.0] as [String: Any],
            "B": ["form": [[6, 2], [6, 2]], "teilung": 4, "stufe": 0, "aktiv": true, "zeit": 100.0] as [String: Any],
        ]
        defaults.set(alt, forKey: Gedaechtnis.Schluessel.eintraege)
        let g = Gedaechtnis(defaults: defaults)
        XCTAssertEqual(g.eintrag("A")?.form, drittel)
        XCTAssertEqual(g.eintrag("B")?.form, Teilung.vier.form)

        let wahl = g.aktiveGruppen[0].mitglieder
        defaults.removeObject(forKey: Gedaechtnis.Schluessel.eintraege)
        g.setze(gruppe: wahl, zeit: Date(timeIntervalSince1970: 100))
        XCTAssertEqual(defaults.dictionary(forKey: Gedaechtnis.Schluessel.eintraege) as NSDictionary?, alt as NSDictionary)
    }

    /// Dieselbe Kennung wie in 1.0: Bestätigte Aufteilungen fragen nach dem Wechsel der Fassung nicht neu.
    func test_kennungUndProtokollwert() {
        let m = Monitor(id: 1, uuid: "A", name: "", rahmen: CGRect(x: 0, y: 0, width: 2880, height: 1620), faktor: 2,
                        istHaupt: true, istEingebaut: false, istGespiegelt: false, bildrate: 60)
        let faelle: [(Teilform, String)] = [
            (Teilung.zwei.form, "Teilung 2"), (Teilung.drei.form, "Teilung 3"), (Teilung.dreiGrossLinks.form, "Teilung 31"),
            (Teilung.dreiGrossRechts.form, "Teilung 32"), (Teilung.vier.form, "Teilung 4"),
            (Teilform([.init(zwoelftel: 4, bereiche: 1), .init(zwoelftel: 8, bereiche: 1)]), "Form 4/1,8/1"),
        ]
        for (form, text) in faelle {
            XCTAssertEqual(form.protokollWert, text)
            XCTAssertEqual(Aufteilungskennung.text(wahl: [Teilwahl(uuid: "A", form: form, stufe: .wieHeute)], monitore: [m]),
                           "A|\(text)|0|2880×1620@2")
        }
    }
}
