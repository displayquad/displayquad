import XCTest
@testable import TeilerKit

final class SpeicherplaetzeTests: XCTestCase {
    private var suite: String!
    private var defaults: UserDefaults!
    private var sp: Speicherplaetze!
    private let buero = Monitorset(uuids: ["B", "A"])
    private let heim = Monitorset(uuids: ["A", "C", "D"])

    override func setUp() {
        suite = "SpeicherplaetzeTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        sp = Speicherplaetze(defaults: defaults)
    }
    override func tearDown() { defaults.removePersistentDomain(forName: suite) }

    private func platz(_ form: Teilform?, zeit: Double = 1) -> Platz {
        Platz(monitore: [Platz.Eintrag(uuid: "A", rahmen: CGRect(x: 0, y: 0, width: 100, height: 50), form: form, stufe: .mehr)],
              zeit: Date(timeIntervalSince1970: zeit))
    }

    func test_leerHatFuenfFreiePlaetze() {
        let p = sp.plaetze(fuer: buero)
        XCTAssertEqual(p.count, Platz.anzahlJeSet)
        XCTAssertTrue(p.allSatisfy { $0 == nil })
    }

    func test_speichernUndLesen_ueberlebtNeustart() {
        let f = Teilung.vier.form
        sp.speichere(platz(f), an: 2, fuer: buero)
        let p = Speicherplaetze(defaults: defaults).plaetze(fuer: buero)
        XCTAssertEqual(p.count, 5)
        XCTAssertEqual(p[2], platz(f))
        XCTAssertEqual(p.compactMap { $0 }.count, 1)
    }

    func test_ueberschreiben() {
        sp.speichere(platz(Teilung.zwei.form, zeit: 1), an: 0, fuer: buero)
        sp.speichere(platz(Teilung.drei.form, zeit: 2), an: 0, fuer: buero)
        XCTAssertEqual(sp.plaetze(fuer: buero)[0], platz(Teilung.drei.form, zeit: 2))
    }

    func test_loeschen() {
        sp.speichere(platz(nil), an: 4, fuer: buero)
        sp.speichere(platz(nil), an: 1, fuer: buero)
        sp.loesche(an: 4, fuer: buero)
        let p = sp.plaetze(fuer: buero)
        XCTAssertNil(p[4])
        XCTAssertNotNil(p[1])
        sp.loesche(an: 3, fuer: buero)         // schon frei: nichts, kein Absturz
        XCTAssertEqual(sp.plaetze(fuer: buero).compactMap { $0 }.count, 1)
    }

    func test_zweiSetsGetrennt_undReihenfolgeEgal() {
        sp.speichere(platz(Teilung.zwei.form), an: 0, fuer: buero)
        sp.speichere(platz(Teilung.vier.form), an: 0, fuer: heim)
        XCTAssertEqual(sp.plaetze(fuer: buero)[0], platz(Teilung.zwei.form))
        XCTAssertEqual(sp.plaetze(fuer: heim)[0], platz(Teilung.vier.form))
        XCTAssertEqual(sp.plaetze(fuer: Monitorset(uuids: ["A", "B"]))[0], platz(Teilung.zwei.form))   // gleiche Monitore
        sp.loesche(an: 0, fuer: heim)
        XCTAssertNotNil(sp.plaetze(fuer: buero)[0])                                                  // Büro bleibt
        XCTAssertNil(sp.plaetze(fuer: heim)[0])
    }

    func test_indexAusserhalbTutNichts() {
        for i in [-1, 5, 99] {
            sp.speichere(platz(nil), an: i, fuer: buero)
            sp.loesche(an: i, fuer: buero)
        }
        XCTAssertNil(defaults.data(forKey: Speicherplaetze.Schluessel.plaetze))
        XCTAssertTrue(sp.plaetze(fuer: buero).allSatisfy { $0 == nil })
    }

    func test_kaputteDatenSindLeer_undSchreibenRepariert() {
        defaults.set(Data("kein json".utf8), forKey: Speicherplaetze.Schluessel.plaetze)
        XCTAssertTrue(sp.plaetze(fuer: buero).allSatisfy { $0 == nil })
        defaults.set("kein Data", forKey: Speicherplaetze.Schluessel.plaetze)
        XCTAssertEqual(sp.plaetze(fuer: buero).count, 5)
        sp.speichere(platz(nil), an: 0, fuer: buero)
        XCTAssertNotNil(sp.plaetze(fuer: buero)[0])
    }

    func test_einKaputterPlatzVerwirftNichtDieAnderen() throws {
        sp.speichere(platz(Teilung.zwei.form), an: 0, fuer: buero)
        sp.speichere(platz(Teilung.drei.form), an: 3, fuer: buero)
        // Platz 0 verderben: sein Feld „zeit“ wird Text (Platz 3 bleibt heil).
        var alles = try XCTUnwrap(JSONSerialization.jsonObject(
            with: try XCTUnwrap(defaults.data(forKey: Speicherplaetze.Schluessel.plaetze))) as? [String: [Any]])
        var nullter = try XCTUnwrap(alles[buero.schluessel]?[0] as? [String: Any])
        nullter["zeit"] = "x"
        alles[buero.schluessel]?[0] = nullter
        defaults.set(try JSONSerialization.data(withJSONObject: alles), forKey: Speicherplaetze.Schluessel.plaetze)
        let p = sp.plaetze(fuer: buero)
        XCTAssertEqual(p.count, 5)
        XCTAssertNil(p[0])
        XCTAssertEqual(p[3], platz(Teilung.drei.form))
    }

    func test_zuLangeListeWirdAufFuenfBegrenzt() throws {
        let sechs: [Platz?] = Array(repeating: platz(nil), count: 7)
        let daten = try JSONEncoder().encode([buero.schluessel: sechs])
        defaults.set(daten, forKey: Speicherplaetze.Schluessel.plaetze)
        XCTAssertEqual(sp.plaetze(fuer: buero).count, 5)
    }

    func test_platzAusLaufendem() {
        let m1 = Monitor(id: 1, uuid: "A", name: "", rahmen: CGRect(x: 0, y: 0, width: 2560, height: 1440), faktor: 2,
                         istHaupt: true, istEingebaut: false, istGespiegelt: false, bildrate: 60)
        let m2 = Monitor(id: 2, uuid: "B", name: "", rahmen: CGRect(x: 2560, y: 0, width: 1920, height: 1080), faktor: 1,
                         istHaupt: false, istEingebaut: false, istGespiegelt: false, bildrate: 60)
        let z = Date(timeIntervalSince1970: 50)
        let p = Speicherplaetze.platz(monitore: [m1, m2], formen: ["A": Teilung.vier.form], stufen: ["A": .nochMehr], zeit: z)
        XCTAssertEqual(p.zeit, z)
        XCTAssertEqual(p.monitore.map(\.uuid), ["A", "B"])
        XCTAssertEqual(p.monitore[0].rahmen, m1.rahmen)
        XCTAssertEqual(p.monitore[0].form, Teilung.vier.form)
        XCTAssertEqual(p.monitore[0].stufe, .nochMehr)
        XCTAssertNil(p.monitore[1].form)
        XCTAssertEqual(p.monitore[1].stufe, .wieHeute)
    }
}
