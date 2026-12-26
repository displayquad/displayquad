import XCTest
import CoreGraphics
@testable import TeilerKit

/// Schlüsselwahl für den Kurzbefehl — die Fälle der Vorprobe vom 24.12.2026 und die vier Neuerungen danach. Erfundene Fenster.
final class KurzbefehleingabeTests: XCTestCase {
    private typealias K = Kurzbefehleingabe

    private let r = CGRect(x: -1512, y: 33, width: 1512, height: 949)
    private let s = CGRect(x: 10, y: 40, width: 300, height: 200)
    private var liste: [K.Fenster] { [(r, "Mappe 1.2"), (r, "Mappe2"), (s, "Brief.docx")] }

    private func eintrag(_ von: CGRect, _ nach: CGRect) -> K.Eintrag { K.Eintrag(von: von, nach: nach) }

    // MARK: Fälle der Vorprobe

    func testAlleinNachLage() {
        XCTAssertEqual(K.eintraege(liste, ziele: [2: r], offen: [2]), ["10_40_300_200": eintrag(s, r)])
    }

    func testGleicherRahmenNachTitelPunktWirdLeerzeichen() {
        XCTAssertEqual(K.eintraege(liste, ziele: [0: s], offen: [0]), ["-1512_33_1512_949_Mappe 1 2": eintrag(r, s)])
    }

    func testNichtZielMitGleichemRahmenZaehltMit() {
        XCTAssertEqual(K.eintraege(liste, ziele: [1: s], offen: [1]).keys.sorted(), ["-1512_33_1512_949_Mappe2"])
    }

    func testDreiZieleDreiEintraege() {
        let e = K.eintraege(liste, ziele: [0: s, 1: s.offsetBy(dx: 9, dy: 9), 2: r], offen: [0, 1, 2])
        XCTAssertEqual(e.count, 3)
        XCTAssertEqual(e["-1512_33_1512_949_Mappe2"], eintrag(r, s.offsetBy(dx: 9, dy: 9)))
    }

    func testGleicherSchluesselVerschiedeneZieleBleibtStehen() {
        let gleich: [K.Fenster] = [(r, "Mappe"), (r, "Mappe")]
        XCTAssertTrue(K.eintraege(gleich, ziele: [0: s, 1: s.offsetBy(dx: 9, dy: 9)], offen: [0, 1]).isEmpty)
    }

    func testGleicherSchluesselGleichesZielEinEintrag() {
        let gleich: [K.Fenster] = [(r, "Mappe"), (r, "Mappe")]
        XCTAssertEqual(K.eintraege(gleich, ziele: [0: s, 1: s], offen: [0, 1]), ["-1512_33_1512_949_Mappe": eintrag(r, s)])
    }

    func testNichtZielDessenTitelErstNachDemErsetzenGleichIst() {
        let punkt: [K.Fenster] = [(r, "Mappe 1.2"), (r, "Mappe 1 2")]
        XCTAssertTrue(K.eintraege(punkt, ziele: [0: s], offen: [0]).isEmpty)
    }

    func testLageSchluesselNieBeiGleichemRahmen() {
        let e = K.eintraege(liste, ziele: [0: s, 1: s], offen: [0, 1])
        XCTAssertEqual(e.count, 2)
        XCTAssertNil(e["-1512_33_1512_949"])
    }

    func testEinesStehtSchonRichtigNurDasAndere() {
        XCTAssertEqual(K.eintraege(liste, ziele: [0: s, 1: r], offen: [0]), ["-1512_33_1512_949_Mappe 1 2": eintrag(r, s)])
    }

    // MARK: Neu gegenüber der Vorprobe

    func testGleicheGroesseOhneWundH() {
        XCTAssertEqual(eintrag(s, s.offsetBy(dx: 5, dy: -60)).json, ["x": 15, "y": -20])
        XCTAssertEqual(eintrag(s, CGRect(x: 0, y: 0, width: 300.9, height: 200)).json, ["x": 0, "y": 0])
        XCTAssertEqual(eintrag(s, CGRect(x: 0, y: 0, width: 300, height: 199)).json, ["x": 0, "y": 0, "w": 300, "h": 199])
    }

    func testZielInGanzenPunktenBleibtInDerFlaeche() {
        let e = eintrag(r, CGRect(x: 89.5, y: 0.4, width: 10.5, height: 99.6))   // Fläche 0…100
        XCTAssertEqual(e.json, ["x": 90, "y": 0, "w": 10, "h": 99])
    }

    func testBruchImRahmenNachTitel() {
        let halb = CGRect(x: 33.5, y: -10, width: 300, height: 200)
        XCTAssertNil(K.lageSchluessel(halb))
        XCTAssertEqual(K.titelSchluessel((halb, "Brief")), "33\(Locale.current.decimalSeparator == "," ? "," : " ")5_-10_300_200_Brief")
        XCTAssertEqual(K.titelSchluessel((halb, "Brief"), dezimalzeichen: ","), "33,5_-10_300_200_Brief")
        XCTAssertEqual(K.titelSchluessel((halb, "Brief"), dezimalzeichen: "."), "33 5_-10_300_200_Brief")
        XCTAssertEqual(Array(K.eintraege([(halb, "Brief")], ziele: [0: s], offen: [0]).keys), [K.titelSchluessel((halb, "Brief"))])
    }

    func testTitelMitPunkt() {
        XCTAssertEqual(K.titelSchluessel((s, "Brief.v2.docx")), "10_40_300_200_Brief v2 docx")
    }

    func testNichtZielMitGleichemRahmenUndTitelEintragFaelltWeg() {
        let gleich: [K.Fenster] = [(r, "Mappe"), (r, "Mappe"), (s, "Brief")]
        XCTAssertEqual(K.eintraege(gleich, ziele: [0: s, 2: r], offen: [0, 2]), ["10_40_300_200": eintrag(s, r)])
    }
}
