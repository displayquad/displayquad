import XCTest
@testable import TeilerKit

/// Plan „Hinweisfenster“ 1.3 H2 (§3): Vorlauf mit Haken — nur reguläre Übergänge nehmen Haken mit.
final class WarteverlaufTests: XCTestCase {
    typealias S = Warteschritt

    private func h(_ art: Wartehinweis.Art, _ schritte: [S], _ aktuell: Int?) -> Wartehinweis {
        Wartehinweis(art: art, geteilte: [2], schritte: schritte, aktuell: aktuell)
    }

    /// Spielt eine Folge von Hinweisen ab, so wie das Fenster sie nacheinander bekommt.
    private func folge(_ hinweise: [Wartehinweis], ab start: Warteverlauf? = nil) -> Warteverlauf? {
        hinweise.reduce(start) { Warteverlauf.weiter(bisher: $0, neu: $1) }
    }

    private func staende(_ v: Warteverlauf?) -> [Warteverlauf.Stand] { v?.zeilen.map(\.stand) ?? [] }

    static let abbau: [S] = [.bereicheSchliessen, .macOrdnet]
    static let luecke: [S] = [.ruhigWarten]
    static let aufbauDeckel: [S] = [.bereicheAnlegen, .fensterStellen, .bildPruefen, .nacharbeitFenster]

    func test_deckel_zyklus_mit_vollbild_zeigt_sieben_zeilen() {
        let v = folge([
            h(.abbau, Self.abbau, 0), h(.abbau, Self.abbau, 1),
            h(.aufbau, Self.luecke, 0),
            h(.aufbau, Self.aufbauDeckel, 0), h(.aufbau, Self.aufbauDeckel, 1), h(.aufbau, Self.aufbauDeckel, 2),
            h(.aufbau, Self.aufbauDeckel, 3),
        ])
        XCTAssertEqual(v?.zeilen.map(\.schritt), Self.abbau + Self.luecke + Self.aufbauDeckel)
        XCTAssertEqual(staende(v), [.erledigt, .erledigt, .erledigt, .erledigt, .erledigt, .erledigt, .laufend])
        XCTAssertEqual(v?.laufend, .nacharbeitFenster)
        // … und „fertig“ hakt alle sieben ab
        let f = Warteverlauf.weiter(bisher: v, neu: h(.fertig, [], nil))
        XCTAssertEqual(f.zeilen.count, 7)
        XCTAssertEqual(Set(staende(f)), [.erledigt])
        XCTAssertNil(f.laufend)
    }

    func test_platzwechsel_zeigt_fuenf_zeilen() {
        let abbau3: [S] = [.bereicheSchliessen, .macOrdnet, .fensterZurueck]
        let v = folge([
            h(.abbau, Self.abbau, 0), h(.abbau, Self.abbau, 1), h(.abbau, abbau3, 2),
            h(.aufbau, Self.luecke, 0),
            h(.aufbau, [.bereicheAnlegen], 0),
        ])
        XCTAssertEqual(v?.zeilen.map(\.schritt), abbau3 + Self.luecke + [.bereicheAnlegen])
        XCTAssertEqual(staende(v), [.erledigt, .erledigt, .erledigt, .erledigt, .laufend])
    }

    func test_abbruch_mitten_im_aufbau_beginnt_neu() {
        let v = folge([
            h(.abbau, Self.abbau, 1), h(.aufbau, Self.luecke, 0), h(.aufbau, Self.aufbauDeckel, 1),
            h(.abbau, Self.abbau, 0),
        ])
        XCTAssertEqual(v?.zeilen.map(\.schritt), Self.abbau)
        XCTAssertEqual(staende(v), [.laufend, .kommend])
    }

    func test_abbruch_vor_dem_halter_beginnt_neu_ohne_falsche_haken() {
        // Aufbau begann, der Lauf endete vor dem Halter (kein „abgebaut“) — die Lücke danach übernimmt keine Haken.
        let v = folge([h(.aufbau, [.bereicheAnlegen, .bildPruefen], 0), h(.aufbau, Self.luecke, 0)])
        XCTAssertEqual(v?.vorlauf, [])
        XCTAssertEqual(staende(v), [.laufend])
        // Lücke ohne Abbau davor → Aufbau übernimmt nur den Lücke-Schritt
        let w = folge([h(.aufbau, Self.aufbauDeckel, 0)], ab: v)
        XCTAssertEqual(w?.vorlauf, Self.luecke)
    }

    func test_fertig_hakt_alles_ab_und_danach_beginnt_neu() {
        let v = folge([h(.abbau, Self.abbau, 0), h(.abbau, Self.abbau, 1), h(.fertig, [], nil)])
        XCTAssertEqual(v?.art, .fertig)
        XCTAssertEqual(v?.zeilen.map(\.schritt), Self.abbau)
        XCTAssertEqual(Set(staende(v)), [.erledigt])
        // zweites „fertig“ ändert nichts
        XCTAssertEqual(folge([h(.fertig, [], nil)], ab: v), v)
        // nach „fertig“ beginnt jede neue Liste neu — auch eine mit gleichem erstem Schritt
        let neu = folge([h(.abbau, Self.abbau, 0)], ab: v)
        XCTAssertEqual(neu?.vorlauf, [])
        XCTAssertEqual(staende(neu), [.laufend, .kommend])
        let lueckeDanach = folge([h(.aufbau, Self.luecke, 0)], ab: v)
        XCTAssertEqual(lueckeDanach?.vorlauf, [])
    }

    func test_anderer_laufender_schritt_in_gleicher_liste_behaelt_den_vorlauf() {
        let v = folge([h(.abbau, Self.abbau, 1), h(.aufbau, Self.luecke, 0), h(.aufbau, Self.aufbauDeckel, 0)])
        let w = folge([h(.aufbau, Self.aufbauDeckel, 2)], ab: v)
        XCTAssertEqual(w?.vorlauf, Self.abbau + Self.luecke)
        XCTAssertEqual(w?.laufend, .bildPruefen)
        XCTAssertEqual(staende(w), [.erledigt, .erledigt, .erledigt, .erledigt, .erledigt, .laufend, .kommend])
    }

    func test_gewachsene_abbau_liste_behaelt_den_vorlauf() {
        // Abbau nach einem Aufbau mit Vorlauf? Nein — Abbau beginnt neu; aber innerhalb der Abbau-Phase wächst die Liste.
        let v = folge([h(.abbau, Self.abbau, 1), h(.abbau, Self.abbau + [.fensterZurueck], 2)])
        XCTAssertEqual(v?.zeilen.map(\.schritt), Self.abbau + [.fensterZurueck])
        XCTAssertEqual(staende(v), [.erledigt, .erledigt, .laufend])
        // gewachsene Aufbau-Liste (Nacharbeit-Zeile kommt erst mit dem zweiten Versuch) behält den Vorlauf
        let a = folge([h(.aufbau, Self.luecke, 0), h(.aufbau, [.bereicheAnlegen, .fensterStellen, .bildPruefen], 2),
                       h(.aufbau, [.bereicheAnlegen, .fensterStellen, .bildPruefen, .nacharbeitFenster], 3)],
                      ab: folge([h(.abbau, Self.abbau, 1)]))
        XCTAssertEqual(a?.vorlauf, Self.abbau + Self.luecke)
        XCTAssertEqual(a?.laufend, .nacharbeitFenster)
    }

    func test_zusatz_nur_bei_fertig_durchgereicht_und_verglichen() {
        let satz = "2 Vollbild-Fenster liegen jetzt auf „Studio Display“."
        func fertig(_ zusatz: String?) -> Wartehinweis { Wartehinweis(art: .fertig, geteilte: [], zusatz: zusatz) }
        let vorher = folge([h(.abbau, Self.abbau, 1)])
        let v = folge([fertig(satz)], ab: vorher)
        XCTAssertEqual(v?.zusatz, satz)
        XCTAssertEqual(staende(v), [.erledigt, .erledigt])
        XCTAssertNotEqual(v, folge([fertig(nil)], ab: vorher))                 // sonst setzte das Fenster den Inhalt nicht neu
        XCTAssertEqual(folge([fertig(satz)], ab: v), v)
        let spaeter = folge([fertig(satz)], ab: folge([fertig(nil)], ab: vorher))
        XCTAssertEqual(spaeter, v)                                             // ein zweites „fertig“ bringt nur den Satz nach
        XCTAssertEqual(Warteverlauf.weiter(bisher: nil, neu: fertig(satz)).zusatz, satz)
        // Beim Auf- und Abbau gibt es ihn nicht, und die nächste Liste beginnt ohne ihn.
        XCTAssertNil(Wartehinweis(art: .abbau, geteilte: [], schritte: Self.abbau, aktuell: 0, zusatz: satz).zusatz)
        XCTAssertNil(folge([h(.aufbau, Self.luecke, 0)], ab: v)?.zusatz)
    }

    func test_ohne_bisher_beginnt_jede_liste_neu() {
        let v = Warteverlauf.weiter(bisher: nil, neu: h(.aufbau, Self.aufbauDeckel, 1))
        XCTAssertEqual(v.vorlauf, [])
        XCTAssertEqual(staende(v), [.erledigt, .laufend, .kommend, .kommend])
    }
}
