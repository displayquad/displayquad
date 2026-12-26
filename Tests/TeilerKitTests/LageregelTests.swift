import XCTest
@testable import TeilerKit

final class LageregelTests: XCTestCase {
    private let rahmen: [UInt32: CGRect] = [
        1: CGRect(x: 0, y: 0, width: 1512, height: 982),
        2: CGRect(x: 1512, y: -1620, width: 2880, height: 1620),
        10: CGRect(x: 0, y: -1620, width: 1440, height: 1620),
        11: CGRect(x: 1440, y: -1620, width: 1440, height: 1620),
    ]
    private var wissen: Lagewissen {
        Lagewissen(bereiche: [10, 11], geteilte: [2], bestaetigt: rahmen, bestaetigtHaupt: 1)
    }
    private var bestand: Lagebestand {
        Lagebestand(rahmen: rahmen, haupt: 1, echteWach: [1, 2])
    }

    func test_halterUndSitzungVorLeererListe() {
        var b = Lagebestand(rahmen: [:], haupt: 0, echteWach: [], ruhezustand: true)
        XCTAssertEqual(Lageregel.tat(wissen: wissen, bestand: b, schalter: .init()), .abbau(.ruhezustandOderSperre))
        let halten = Lageschalter(ruhezustandHalten: true)
        XCTAssertEqual(Lageregel.tat(wissen: wissen, bestand: b, schalter: halten), .nichts)
        b.benutzerwechsel = true
        XCTAssertEqual(Lageregel.tat(wissen: wissen, bestand: b, schalter: halten), .abbau(.ruhezustandOderSperre))
        b.halterLebt = false
        XCTAssertEqual(Lageregel.tat(wissen: wissen, bestand: b, schalter: halten), .abbau(.halterBeendet))
    }

    func test_aufnahmefehlerKurzVorBildschirmschlaf() {
        // Die Sitzung fragt eine Sekunde nach dem Fehler mit dem dann aktuellen Bestand.
        for schlafNach in [0.02, 0.15] {
            var b = bestand
            b.aufnahmeAbgebrochen = true
            func messung(nach sekunden: Double) -> Lagebestand {
                if sekunden < schlafNach { return b }
                return Lagebestand(rahmen: [:], haupt: 0, echteWach: [], dunkelSeitBild: true, aufnahmeAbgebrochen: true)
            }
            XCTAssertEqual(Lageregel.tat(wissen: wissen, bestand: messung(nach: 0), schalter: .init()), .aufnahmeEnde)
            XCTAssertEqual(Lageregel.tat(wissen: wissen, bestand: messung(nach: 1), schalter: .init()), .nichts)
        }
    }

    func test_fehlenderBereichVorWachfrist() {
        var b = bestand
        b.rahmen[11] = nil
        b.rahmen[2] = nil
        b.echteWach = [1]
        b.sekundenSeitWach = 2.2
        XCTAssertEqual(Lageregel.tat(wissen: wissen, bestand: b, schalter: .init()), .abbau(.bildschirmGeaendert))
    }

    func test_einerVonZweiGeteiltenFehltAuchUnterSperre() {
        var w = wissen
        w.geteilte.insert(3)
        var b = bestand
        b.gesperrt = true
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: .init()), .abbau(.bildschirmGeaendert))
        b.sekundenSeitWach = 2.2
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: .init()), .warten(4 - 2.2))
        b.sekundenSeitWach = 4
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: .init()), .abbau(.bildschirmGeaendert))
    }

    /// Vorprobe V5: Mitten im Aufbau des Sperrbildschirms umgestellt, hängt dieser; nach dem Aufwachen steht er schon.
    func test_leihenErstWennDerSperrbildschirmSteht() {
        var b = bestand
        b.gesperrt = true
        b.haupt = 11
        let schalter = Lageschalter()
        b.sekundenSeitSperre = 0
        XCTAssertEqual(Lageregel.tat(wissen: wissen, bestand: b, schalter: schalter), .warten(0.6))
        b.sekundenSeitSperre = 0.5
        guard case .warten(let rest) = Lageregel.tat(wissen: wissen, bestand: b, schalter: schalter) else { return XCTFail("wartet nicht") }
        XCTAssertEqual(rest, 0.1, accuracy: 0.001)
        for seit in [0.6, 45, nil] {
            b.sekundenSeitSperre = seit
            XCTAssertEqual(Lageregel.tat(wissen: wissen, bestand: b, schalter: schalter), .leihen)
        }
        b.sekundenSeitSperre = 0
        XCTAssertEqual(Lageregel.tat(wissen: wissen, bestand: b, schalter: .init(leihen: false)), .abbau(.ruhezustandOderSperre))
    }

    func test_erstSperrenDannZuklappenUndEntsperren() {
        var b = bestand
        var w = wissen
        let schalter = Lageschalter()
        let aus = Lageschalter(sperreHalten: false)
        b.gesperrt = true
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: aus), .abbau(.ruhezustandOderSperre))
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: schalter), .halten)

        b.rahmen[1] = nil
        b.echteWach = [2]
        b.haupt = 10
        w.ungeteilteGeaendert = true
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: aus), .abbau(.ruhezustandOderSperre))
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: .init(leihen: false)), .abbau(.ruhezustandOderSperre))
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: schalter), .leihen)

        w.leihe = .init(bestand: [2, 10, 11], monitor: 2)
        b.haupt = 2
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: schalter), .halten)
        b.gesperrt = false
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: schalter), .abbau(.bildschirmGeaendert))
        b.sollRechenbar = true                   // in EINER Umstellung: Rolle zurück und neue Lage
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: schalter), .umstellen(nachlauf: true))
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: .init(umstellen: false)), .abbau(.bildschirmGeaendert))
    }

    func test_leiheNurBeiGleichemBestandUndGleicherRolleZurueckgeben() {
        var w = wissen
        w.leihe = .init(bestand: Set(rahmen.keys), monitor: 2)
        var b = bestand
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: .init()), .leiheVergessen)
        b.haupt = 2
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: .init()), .zurueckgeben)
        b.rahmen[1] = nil
        b.echteWach = [2]
        w.ungeteilteGeaendert = true
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: .init()), .leiheVergessen)
    }

    func test_bestaetigtNachlaufVorAufnahmeEnde() {
        var b = bestand
        XCTAssertEqual(Lageregel.tat(wissen: wissen, bestand: b, schalter: .init()), .nichts)
        b.aufnahmeAbgebrochen = true
        XCTAssertEqual(Lageregel.tat(wissen: wissen, bestand: b, schalter: .init()), .aufnahmeEnde)
        b.dunkelSeitBild = true
        XCTAssertEqual(Lageregel.tat(wissen: wissen, bestand: b, schalter: .init()), .nachlauf)
    }

    func test_ungeteilterSchonWiederDa() {
        var w = wissen
        w.ungeteilteGeaendert = true
        var b = bestand
        let umstellen = Lageschalter()
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: umstellen), .abbau(.bildschirmGeaendert))
        b.sollRechenbar = true
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: .init(umstellen: false)), .abbau(.bildschirmGeaendert))
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: umstellen), .umstellen(nachlauf: false))
        b.dunkelSeitBild = true
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: umstellen), .umstellen(nachlauf: true))
        b.dunkelSeitBild = false
        b.aufnahmeAbgebrochen = true
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: umstellen), .umstellen(nachlauf: true))
    }

    func test_nurHauptrolleOderRahmenAnders() {
        var b = bestand
        b.dunkelSeitBild = true
        b.sollRechenbar = true
        let schalter = Lageschalter()
        b.haupt = 10
        XCTAssertEqual(Lageregel.tat(wissen: wissen, bestand: b, schalter: schalter), .abbau(.bildschirmGeaendert))
        b.haupt = 1
        b.rahmen[2]?.origin.x += 1
        XCTAssertEqual(Lageregel.tat(wissen: wissen, bestand: b, schalter: schalter), .abbau(.bildschirmGeaendert))
    }

    func test_kurzNachWachIstDieListeNochLeer() {
        // Bildschirme schliefen vor der Sperre ein, die Hauptrolle liegt auf einem Bereich: nach dem Aufwachen muss die Regel dranbleiben.
        var b = Lagebestand(rahmen: [:], haupt: 0, echteWach: [], gesperrt: true, sekundenSeitWach: 0.01, dunkelSeitBild: true)
        XCTAssertEqual(Lageregel.tat(wissen: wissen, bestand: b, schalter: .init()), .warten(0.3))
        b.sekundenSeitWach = 4
        XCTAssertEqual(Lageregel.tat(wissen: wissen, bestand: b, schalter: .init()), .nichts)
        b.sekundenSeitWach = nil
        XCTAssertEqual(Lageregel.tat(wissen: wissen, bestand: b, schalter: .init()), .nichts)
        b = bestand
        b.gesperrt = true; b.haupt = 10; b.sekundenSeitWach = 0.31; b.dunkelSeitBild = true
        XCTAssertEqual(Lageregel.tat(wissen: wissen, bestand: b, schalter: .init()), .leihen)
        XCTAssertEqual(Lageregel.tat(wissen: wissen, bestand: b, schalter: .init(leihen: false)), .abbau(.ruhezustandOderSperre))
    }

    func test_lageStehtNachDemEntsperrenNochNicht() {
        var b = bestand
        b.rahmen[2]?.origin.x += 5
        b.dunkelSeitBild = true
        b.sekundenSeitOffen = 0
        XCTAssertEqual(Lageregel.tat(wissen: wissen, bestand: b, schalter: .init()), .warten(0.3))
        b.sekundenSeitOffen = 4
        XCTAssertEqual(Lageregel.tat(wissen: wissen, bestand: b, schalter: .init()), .abbau(.bildschirmGeaendert))
        // Ohne Dunkel oder Sperre, oder wenn ein ungeteilter Bildschirm kam oder ging, gibt es nichts abzuwarten.
        b.sekundenSeitOffen = 0; b.dunkelSeitBild = false
        XCTAssertEqual(Lageregel.tat(wissen: wissen, bestand: b, schalter: .init()), .abbau(.bildschirmGeaendert))
        b.dunkelSeitBild = true
        var w = wissen
        w.ungeteilteGeaendert = true
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: .init()), .abbau(.bildschirmGeaendert))
        // Ruhezustand und Benutzerwechsel gehen dem Warten vor.
        b.ruhezustand = true
        XCTAssertEqual(Lageregel.tat(wissen: wissen, bestand: b, schalter: .init()), .abbau(.ruhezustandOderSperre))
    }

    // MARK: - Ein geteilter Monitor fällt weg (plaene/monitor-faellt-weg.md §3)

    /// 2 und 3 geteilt, 3 fehlt; seine Bereiche 12 und 13 leben weiter (24.12.2026, 12:39: alle anderen Rahmen unverändert).
    private var zweiGeteilt: (wissen: Lagewissen, bestand: Lagebestand) {
        var w = wissen, b = bestand
        w.geteilte = [2, 3]
        w.bereiche = [10, 11, 12, 13]
        b.rahmen[12] = CGRect(x: 2880, y: -1620, width: 1440, height: 1620)
        b.rahmen[13] = CGRect(x: 4320, y: -1620, width: 1440, height: 1620)
        w.bestaetigt = b.rahmen
        w.bestaetigt[3] = CGRect(x: 5760, y: -3240, width: 2880, height: 1620)
        return (w, b)
    }

    func test_geteilterFehlt_verkleinern() {
        let (w, b) = zweiGeteilt
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: .init()), .verkleinern)
        var wach = b
        wach.sekundenSeitWach = 2.2
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: wach, schalter: .init()), .warten(4 - 2.2))
        wach.sekundenSeitWach = 4
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: wach, schalter: .init()), .verkleinern)
    }

    func test_geteilterFehlt_abbauWennNichtErlaubt() {
        let (w, b) = zweiGeteilt
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: .init(verkleinern: false)), .abbau(.bildschirmGeaendert))
        var gesperrt = b
        gesperrt.gesperrt = true
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: gesperrt, schalter: .init()), .abbau(.bildschirmGeaendert))
        var geliehen = w
        geliehen.leihe = .init(bestand: Set(b.rahmen.keys), monitor: 2)
        XCTAssertEqual(Lageregel.tat(wissen: geliehen, bestand: b, schalter: .init()), .abbau(.bildschirmGeaendert))
        var beideWeg = b
        beideWeg.rahmen[2] = nil
        beideWeg.echteWach = [1]
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: beideWeg, schalter: .init()), .abbau(.bildschirmGeaendert))
        var bereichWeg = b
        bereichWeg.rahmen[13] = nil
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: bereichWeg, schalter: .init()), .abbau(.bildschirmGeaendert))
    }

    /// Bereich 12 des weggefallenen Monitors lebt noch, bis der Halter ihn freigibt.
    func test_weichendeZaehlenNicht() {
        var w = wissen, b = bestand
        w.weichende = [12]
        b.rahmen[12] = CGRect(x: 4392, y: -1620, width: 1440, height: 1620)
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: .init()), .nichts)
        var verschoben = b
        verschoben.rahmen[11]?.origin.x += 5
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: verschoben, schalter: .init()), .abbau(.bildschirmGeaendert))

        b.gesperrt = true
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: .init()), .halten)
        b.haupt = 12
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: .init()), .abbau(.ruhezustandOderSperre))

        // Der Bestand beim Leihen ist ohne sie gemerkt: Verschwindet 12 unter der Sperre, bleibt die Leihe gültig.
        w.leihe = .init(bestand: Set(rahmen.keys), monitor: 2)
        b.gesperrt = false
        b.haupt = 2
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: .init()), .zurueckgeben)
        b.rahmen[12] = nil
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: .init()), .zurueckgeben)
    }

    /// Gleich nach `.verkleinern`: Die Hauptrolle liegt noch auf dem weichenden Bereich, der vorhandene Weg stellt um.
    func test_nachDemVerkleinernUmstellen() {
        var w = wissen, b = bestand
        w.weichende = [12]
        w.ungeteilteGeaendert = true
        b.rahmen[12] = CGRect(x: 4392, y: -1620, width: 1440, height: 1620)
        b.haupt = 12
        b.sollRechenbar = true
        XCTAssertEqual(Lageregel.tat(wissen: w, bestand: b, schalter: .init()), .umstellen(nachlauf: false))
    }
}
