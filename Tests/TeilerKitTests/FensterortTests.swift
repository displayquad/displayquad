import CoreGraphics
import XCTest
@testable import TeilerKit

final class FensterortTests: XCTestCase {
    // Sichtbare Flächen, also ohne Menüleiste (30 Punkte, am MacBook-Bildschirm 33).
    private let studio = CGSize(width: 2560, height: 1410)
    private let hoch = CGSize(width: 960, height: 1590)
    private let schmal = CGSize(width: 853, height: 1410)
    private let breit = CGSize(width: 1707, height: 1410)
    private let halbhoch = CGSize(width: 1440, height: 780)
    private let macbook = CGSize(width: 1512, height: 949)

    /// 884 breit, 845 hoch und 28 Titelleiste; Rand wie in der App.
    private func pruefe(_ flaechen: [CGSize], klick: Int?, stelle: Int, breite: CGFloat = 884, amKlick: Bool,
                        zeile: UInt = #line) {
        let r = Fensterort.waehle(flaechen: flaechen, angeklickt: klick, gewuenscht: CGSize(width: 884, height: 873),
                                  rand: CGSize(width: 16, height: 20))
        XCTAssertEqual(r?.stelle, stelle, line: zeile)
        XCTAssertEqual(r?.breite, breite, line: zeile)
        XCTAssertEqual(r?.amKlick, amKlick, line: zeile)
    }

    func test_passtAufDenAngeklickten() {
        pruefe([macbook, studio], klick: 1, stelle: 1, amKlick: true)
        pruefe([hoch, hoch, hoch, macbook], klick: 1, stelle: 1, amKlick: true)
        pruefe([macbook], klick: 0, stelle: 0, amKlick: true)
    }

    func test_zuSchmal_nimmtDenHoechstenMitGenugBreite() {
        pruefe([schmal, breit, macbook], klick: 0, stelle: 1, amKlick: false)
        pruefe([schmal, schmal, schmal, macbook], klick: 2, stelle: 3, amKlick: false)   // höher sind nur die zu schmalen
    }

    func test_nurSchmaleBereiche_fensterSoBreitWieDerAngeklickte() {
        pruefe([schmal, schmal, schmal], klick: 1, stelle: 1, breite: 837, amKlick: true)
    }

    func test_zuNiedrig_nimmtDenHoechsten() {
        pruefe([halbhoch, halbhoch, macbook], klick: 0, stelle: 2, amKlick: false)
    }

    /// Ist keiner höher, bleibt das Fenster beim Klick (Deckel zu, vier halbhohe Bereiche).
    func test_alleGleichNiedrig_bleibtBeimAngeklickten() {
        pruefe([halbhoch, halbhoch, halbhoch, halbhoch], klick: 3, stelle: 3, amKlick: true)
    }

    func test_genauAnDerGrenze() {
        pruefe([CGSize(width: 900, height: 893), studio], klick: 0, stelle: 0, amKlick: true)
        pruefe([CGSize(width: 899, height: 893), studio], klick: 0, stelle: 1, amKlick: false)
        pruefe([CGSize(width: 900, height: 892), studio], klick: 0, stelle: 1, amKlick: false)
    }

    func test_ohneAngeklickten() {
        pruefe([macbook, studio, schmal], klick: nil, stelle: 1, amKlick: false)
        pruefe([schmal, schmal], klick: nil, stelle: 0, breite: 837, amKlick: false)
        XCTAssertNil(Fensterort.waehle(flaechen: [], angeklickt: nil, gewuenscht: studio, rand: .zero))
    }
}
