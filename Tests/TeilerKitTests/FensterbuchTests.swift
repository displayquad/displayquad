import CoreGraphics
import TeilerKit
import XCTest

final class FensterbuchTests: XCTestCase {
    private func foto(_ zeit: TimeInterval, nummer: Int = 7, pid: Int32 = 42, app: String = "Editor") -> Buchfoto {
        Buchfoto(nummer: nummer, pid: pid, app: app,
                 wert: Buchwert(zeit: zeit, monitor: "u3", bereich: 4, kachelpunkt: CGPoint(x: 1800, y: 1215),
                                groesse: CGSize(width: 600, height: 400), vollbild: false))
    }

    private func pruefeAuswahl(_ zeiten: [TimeInterval], erwartet: TimeInterval, juenger: Bool,
                               file: StaticString = #filePath, line: UInt = #line) {
        let buch = Fensterbuch()
        for zeit in zeiten {
            buch.schreibe([foto(zeit)], darf: { true })
        }
        XCTAssertTrue(buch.ruhen(ab: 10), file: file, line: line)
        let wert = Buchwert(zeit: erwartet, monitor: "u3", bereich: 4, kachelpunkt: CGPoint(x: 1800, y: 1215),
                            groesse: CGSize(width: 600, height: 400), vollbild: false)
        // Teil 2: Ein Fenster, nur Fotos dieses Fensters → der gültige Wert ist genau dann „vorn“, wenn er nicht jünger ist.
        XCTAssertEqual(buch.gueltige(), [Bucheintrag(nummer: 7, pid: 42, app: "Editor", wert: wert, juenger: juenger,
                                                     vorn: !juenger)],
                       file: file, line: line)
    }

    func test_einWertAnOderNachDerGrenze() {
        // T = 10, T − 2 = 8. Genau 8 gilt, 9 ist jünger.
        pruefeAuswahl([8], erwartet: 8, juenger: false)
        pruefeAuswahl([9], erwartet: 9, juenger: true)
    }

    func test_zweiWerteMitUndOhneGueltigenWert() {
        // Von 7 und 9 gilt nur 7. Liegen beide nach 8, gilt der älteste (8,5).
        pruefeAuswahl([7, 9], erwartet: 7, juenger: false)
        pruefeAuswahl([8.5, 9], erwartet: 8.5, juenger: true)
    }

    func test_dreiWerteMitUndOhneGueltigenWert() {
        // 8 ist der jüngste Wert bis zur Grenze. Sind alle jünger, bleibt 8,5.
        pruefeAuswahl([7, 8, 9], erwartet: 8, juenger: false)
        pruefeAuswahl([8.5, 9, 9.5], erwartet: 8.5, juenger: true)
    }

    func test_vierterWertVerdraengtDenAeltesten() {
        // 7 wäre der einzige Wert bis 8. Nach dem Verdrängen ist 8,5 der älteste.
        pruefeAuswahl([7, 8.5, 9, 9.5], erwartet: 8.5, juenger: true)
    }

    func test_neuesteMetadatenUndFehlendesFensterBleibt() {
        let buch = Fensterbuch()
        buch.schreibe([foto(7, nummer: 11), foto(7)], darf: { true })
        buch.schreibe([foto(9, pid: 51, app: "Browser")], darf: { true })
        XCTAssertFalse(buch.ruht)
        XCTAssertEqual(buch.gueltige().map(\.nummer), [7, 11])
        XCTAssertEqual(buch.gueltige().map(\.wert.zeit), [9, 7])
        XCTAssertEqual(buch.gueltige().map(\.juenger), [false, false])

        XCTAssertTrue(buch.ruhen(ab: 10))
        // Für Nr. 7 gilt der Wert von 7, aber PID und App bleiben die von Zeit 9.
        let eintraege = buch.gueltige()
        XCTAssertEqual(eintraege.map(\.nummer), [7, 11])
        XCTAssertEqual(eintraege.map(\.wert.zeit), [7, 7])
        XCTAssertEqual(eintraege.map(\.pid), [51, 42])
        XCTAssertEqual(eintraege.map(\.app), ["Browser", "Editor"])
    }

    func test_ruhenVerwirftTaktUndBehaeltErstenZeitpunkt() {
        let buch = Fensterbuch()
        buch.schreibe([foto(8)], darf: { true })
        buch.schreibe([foto(9)], darf: { true })
        XCTAssertTrue(buch.ruhen(ab: 10))
        XCTAssertTrue(buch.ruht)
        buch.schreibe([foto(9.5), foto(10, nummer: 11)], darf: { true })
        // Mit T = 11 wäre 9 gültig. Das erste T = 10 und damit die Wahl 8 bleiben.
        XCTAssertFalse(buch.ruhen(ab: 11))
        XCTAssertEqual(buch.gueltige().map(\.nummer), [7])
        XCTAssertEqual(buch.gueltige().map(\.wert.zeit), [8])

        buch.weiter()
        XCTAssertFalse(buch.ruht)
        XCTAssertEqual(buch.gueltige().map(\.wert.zeit), [9]) // Ein eingetragener Takt bei 9,5 wäre jetzt sichtbar.
        buch.schreibe([foto(11)], darf: { true })
        XCTAssertEqual(buch.gueltige().map(\.wert.zeit), [11])
        XCTAssertTrue(buch.ruhen(ab: 13)) // Neue Grenze 11.
        XCTAssertEqual(buch.gueltige().map(\.wert.zeit), [11])
    }

    func test_darfFalschVerwirftDasGanzeFoto() {
        let buch = Fensterbuch()
        buch.schreibe([foto(7)], darf: { true })
        var aufrufe = 0
        buch.schreibe([foto(8), foto(8, nummer: 11)], darf: {
            aufrufe += 1
            return false
        })
        XCTAssertEqual(aufrufe, 1)
        XCTAssertEqual(buch.gueltige().map(\.nummer), [7])
        XCTAssertEqual(buch.gueltige().map(\.wert.zeit), [7])
    }

    func test_behalteNurEntferntEintraegeUndVollbildMerker() {
        let buch = Fensterbuch()
        let rahmen = CGRect(x: 10, y: 20, width: 600, height: 400)
        buch.schreibe([foto(7), foto(7, nummer: 11)], darf: { true })
        buch.merkeVollbild(nummer: 7, rahmen: rahmen, wert: false)
        buch.merkeVollbild(nummer: 11, rahmen: rahmen, wert: true)
        buch.merkeVollbild(nummer: 13, rahmen: rahmen, wert: true)

        buch.behalteNur([])
        XCTAssertEqual(buch.gueltige().map(\.nummer), [7, 11])
        XCTAssertEqual(buch.vollbildWert(nummer: 13, rahmen: nil), true)
        XCTAssertTrue(buch.ruhen(ab: 10))
        buch.behalteNur([7])
        XCTAssertEqual(buch.gueltige().map(\.nummer), [7, 11])
        XCTAssertEqual(buch.vollbildWert(nummer: 11, rahmen: nil), true)
        XCTAssertEqual(buch.vollbildWert(nummer: 13, rahmen: nil), true)

        buch.weiter()
        buch.behalteNur([7])
        XCTAssertEqual(buch.gueltige().map(\.nummer), [7])
        XCTAssertEqual(buch.vollbildWert(nummer: 7, rahmen: nil), false)
        XCTAssertNil(buch.vollbildWert(nummer: 11, rahmen: nil))
        XCTAssertNil(buch.vollbildWert(nummer: 13, rahmen: nil)) // Merker ohne Bucheintrag.
    }

    // MARK: - Fensterbuch Teil 2: „außen“, „vorn“, eintrag(nummer:)

    func test_aussenBleibtErhalten() {
        let buch = Fensterbuch()
        let wert = Buchwert(zeit: 7, monitor: "macbook", bereich: 0, kachelpunkt: CGPoint(x: 700, y: 400),
                            groesse: CGSize(width: 1512, height: 949), vollbild: false, aussen: true)
        buch.schreibe([Buchfoto(nummer: 7, pid: 42, app: "Excel", wert: wert)], darf: { true })
        XCTAssertEqual(buch.gueltige().map(\.wert.aussen), [true])
        XCTAssertEqual(buch.eintrag(nummer: 7)?.wert, wert)
        XCTAssertFalse(foto(7).wert.aussen)   // Vorgabe: nicht außen
    }

    func test_vornNurFuerWerteDesLetztenFotosVorDerGrenze() {
        // Foto 10 mit A (7) und B (11), Foto 11 nur mit A; ruhen ab 13,5 → Grenze 11,5: A vorn, B nicht.
        let buch = Fensterbuch()
        buch.schreibe([foto(10), foto(10, nummer: 11)], darf: { true })
        buch.schreibe([foto(11)], darf: { true })
        XCTAssertEqual(buch.gueltige().map(\.vorn), [true, false])   // ohne Ruhen: größte Fotozeit überhaupt (11)
        XCTAssertTrue(buch.ruhen(ab: 13.5))
        let e = buch.gueltige()
        XCTAssertEqual(e.map(\.nummer), [7, 11])
        XCTAssertEqual(e.map(\.wert.zeit), [11, 10])
        XCTAssertEqual(e.map(\.vorn), [true, false])
    }

    func test_vornGrenzeSchneidetJuengereFotosAb() {
        // Fotos 10 (A, B) und 12 (nur A); ruhen ab 13 → Grenze 11: Foto 10 ist das letzte → A und B vorn (Wert 10).
        let buch = Fensterbuch()
        buch.schreibe([foto(10), foto(10, nummer: 11)], darf: { true })
        buch.schreibe([foto(12)], darf: { true })
        XCTAssertTrue(buch.ruhen(ab: 13))
        XCTAssertEqual(buch.gueltige().map(\.wert.zeit), [10, 10])
        XCTAssertEqual(buch.gueltige().map(\.vorn), [true, true])
    }

    func test_fotosImRuhenOderOhneDarfZaehlenNichtAlsFotozeit() {
        let buch = Fensterbuch()
        buch.schreibe([foto(10), foto(10, nummer: 11)], darf: { true })
        buch.schreibe([foto(11)], darf: { false })                // verworfen → keine Fotozeit 11
        XCTAssertEqual(buch.gueltige().map(\.vorn), [true, true])
        XCTAssertTrue(buch.ruhen(ab: 20))
        buch.schreibe([foto(15)], darf: { true })                 // im Ruhen verworfen → keine Fotozeit 15
        buch.weiter()
        XCTAssertEqual(buch.gueltige().map(\.vorn), [true, true]) // größte Fotozeit bleibt 10
    }

    func test_juengerIstNieVorn() {
        let buch = Fensterbuch()
        buch.schreibe([foto(10)], darf: { true })
        buch.schreibe([foto(12, nummer: 11)], darf: { true })
        XCTAssertTrue(buch.ruhen(ab: 13))   // Grenze 11: letztes Foto vor der Grenze = 10
        let e = buch.gueltige()
        XCTAssertEqual(e.map(\.juenger), [false, true])
        XCTAssertEqual(e.map(\.vorn), [true, false])
    }

    func test_eintragGleichtGueltige() {
        let buch = Fensterbuch()
        buch.schreibe([foto(10), foto(10, nummer: 11)], darf: { true })
        buch.schreibe([foto(11)], darf: { true })
        buch.schreibe([foto(12, nummer: 13)], darf: { true })
        XCTAssertNil(buch.eintrag(nummer: 99))
        for e in buch.gueltige() { XCTAssertEqual(buch.eintrag(nummer: e.nummer), e) }
        XCTAssertTrue(buch.ruhen(ab: 13.5))
        XCTAssertEqual(buch.gueltige().count, 3)
        for e in buch.gueltige() { XCTAssertEqual(buch.eintrag(nummer: e.nummer), e) }
        XCTAssertEqual(buch.eintrag(nummer: 7)?.vorn, true)
        XCTAssertEqual(buch.eintrag(nummer: 13)?.juenger, true)
    }

    func test_nurFuenfFotozeitenGemerkt() {
        // Fotozeiten 1 (A) und 2…6 (B): die 1 wird verdrängt. Ruhen ab 3,5 → Grenze 1,5: keine gemerkte Fotozeit ≤ 1,5
        // → A (Wert 1) ist nicht vorn, obwohl sein Wert vor der Grenze liegt.
        let buch = Fensterbuch()
        buch.schreibe([foto(1)], darf: { true })
        for t in 2...6 { buch.schreibe([foto(TimeInterval(t), nummer: 11)], darf: { true }) }
        XCTAssertTrue(buch.ruhen(ab: 3.5))
        let a = buch.eintrag(nummer: 7)
        XCTAssertEqual(a?.wert.zeit, 1)
        XCTAssertEqual(a?.juenger, false)
        XCTAssertEqual(a?.vorn, false)

        // Gegenprobe mit nur vier Folgefotos: die 1 bleibt gemerkt → A vorn.
        let buch2 = Fensterbuch()
        buch2.schreibe([foto(1)], darf: { true })
        for t in 2...5 { buch2.schreibe([foto(TimeInterval(t), nummer: 11)], darf: { true }) }
        XCTAssertTrue(buch2.ruhen(ab: 3.5))
        XCTAssertEqual(buch2.eintrag(nummer: 7)?.vorn, true)
    }

    func test_leeresFotoTraegtKeineFotozeitEin() {
        let buch = Fensterbuch()
        buch.schreibe([foto(10)], darf: { true })
        buch.schreibe([], darf: { true })
        XCTAssertEqual(buch.eintrag(nummer: 7)?.vorn, true)
    }

    func test_vollbildMerkerVergleichtAlleVierRahmenwerte() {
        let buch = Fensterbuch()
        let rahmen = CGRect(x: 10, y: 20, width: 600, height: 400)
        XCTAssertNil(buch.vollbildWert(nummer: 7, rahmen: nil))
        XCTAssertTrue(buch.ruhen(ab: 10))
        buch.merkeVollbild(nummer: 7, rahmen: rahmen, wert: true)
        XCTAssertEqual(buch.vollbildWert(nummer: 7, rahmen: rahmen), true)
        // Alle vier Abweichungen liegen genau bei ±1. Jede einzelne Abweichung um 2 ist zu groß.
        XCTAssertEqual(buch.vollbildWert(nummer: 7, rahmen: CGRect(x: 11, y: 19, width: 599, height: 401)), true)
        for anders in [CGRect(x: 12, y: 20, width: 600, height: 400),
                       CGRect(x: 10, y: 22, width: 600, height: 400),
                       CGRect(x: 10, y: 20, width: 602, height: 400),
                       CGRect(x: 10, y: 20, width: 600, height: 402)] {
            XCTAssertNil(buch.vollbildWert(nummer: 7, rahmen: anders))
        }

        buch.merkeVollbild(nummer: 7, rahmen: CGRect(x: 30, y: 20, width: 600, height: 400), wert: false)
        XCTAssertNil(buch.vollbildWert(nummer: 7, rahmen: rahmen))
        XCTAssertEqual(buch.vollbildWert(nummer: 7, rahmen: nil), false)
    }

    // MARK: - Plätze vom Teilen (Abnahme 2, 24.12.2026): Fenster hinter einem Vollbild sieht kein Foto

    func test_rueckkehrKenntAuchFensterOhneFoto() {
        let buch = Fensterbuch()
        buch.merkePlaetze([foto(5, nummer: 11)])
        buch.schreibe([foto(7)], darf: { true })
        XCTAssertTrue(buch.ruhen(ab: 10))
        XCTAssertEqual(buch.fuerRueckkehr().map(\.nummer), [7, 11])
        XCTAssertEqual(buch.fuerRueckkehr().last?.wert, foto(5).wert)
    }

    func test_fotoGehtVorPlatz() {
        let buch = Fensterbuch()
        buch.merkePlaetze([foto(5)])
        buch.schreibe([foto(7)], darf: { true })
        XCTAssertEqual(buch.fuerRueckkehr().map(\.wert.zeit), [7])
    }

    func test_plaetzeZaehlenNurFuerDieRueckkehr() {
        let buch = Fensterbuch()
        buch.merkePlaetze([foto(5)])
        XCTAssertEqual(buch.gueltige(), [])                      // Beenden, Umstellen: wie bisher
        XCTAssertNil(buch.eintrag(nummer: 7))                    // Park-Wächter: wie bisher
        XCTAssertEqual(buch.fuerRueckkehr().map(\.nummer), [7])
    }

    func test_platzAuchWaehrendDasBuchRuht() {                   // ein bei der Rückkehr neu hinzugekommenes Fenster
        let buch = Fensterbuch()
        XCTAssertTrue(buch.ruhen(ab: 10))
        buch.merkePlaetze([foto(11)])
        XCTAssertEqual(buch.fuerRueckkehr().map(\.nummer), [7])
    }

    func test_behalteNurEntferntAuchPlaetze() {
        let buch = Fensterbuch()
        buch.merkePlaetze([foto(5), foto(5, nummer: 11)])
        buch.behalteNur([11])
        XCTAssertEqual(buch.fuerRueckkehr().map(\.nummer), [11])
    }

    /// 24.12.2026, 12:38–12:40: alle drei Monitore geteilt, je Studio ein Vollbild. Nach Abbau und Rückkehr lagen die fünf Fenster
    /// dahinter in den Bereichen 3 und 4 des MacBooks statt in 1 und 7.
    func test_rueckkehrLegtFensterHinterVollbildInIhrenBereich() throws {
        func monitor(_ id: UInt32, _ x: CGFloat, _ y: CGFloat, _ b: CGFloat, _ h: CGFloat) -> Monitor {
            Monitor(id: id, uuid: "U\(id)", name: "", rahmen: CGRect(x: x, y: y, width: b, height: h), faktor: 2, istHaupt: id == 1,
                    istEingebaut: id == 1, istGespiegelt: false, bildrate: 60)
        }
        func form(_ zwoelftel: [Int]) -> Teilform { Teilform(zwoelftel.map { .init(zwoelftel: $0, bereiche: 1) }) }
        let g = try berechneGesamtaufteilung(
            monitore: [monitor(2, -2725, -1620, 2880, 1620), monitor(5, 166, -1620, 2880, 1620), monitor(1, 0, 0, 1512, 982)],
            wahl: [Teilwahl(uuid: "U2", form: form([8, 4]), stufe: .groesser), Teilwahl(uuid: "U1", form: form([8, 4]), stufe: .amMeisten),
                   Teilwahl(uuid: "U5", form: form([3, 3, 6]), stufe: .groesser)])
        XCTAssertEqual(g.teile.flatMap(\.bereiche).map(\.rahmen.origin.x), [-2405, -698, 0, 1344, 166, 806, 1446])   // wie gemessen

        // Nach dem Teilen gemessen: Nummer → Bereich, Rahmen darin.
        let gemessen: [(nummer: Int, bereich: Int, rahmen: CGRect)] = [
            (69, 7, CGRect(x: 390, y: 839, width: 890, height: 566)), (2780, 1, CGRect(x: 0, y: 106, width: 1691, height: 1295)),
            (3941, 1, CGRect(x: 62, y: 114, width: 800, height: 500)), (3942, 1, CGRect(x: 0, y: 642, width: 1707, height: 600)),
            (3945, 7, CGRect(x: 0, y: 642, width: 1280, height: 600))]
        let buch = Fensterbuch()
        buch.merkePlaetze(gemessen.compactMap { m in
            let b = g.teile.flatMap(\.bereiche).first { $0.nummer == m.bereich }!
            return g.buchplatz(fenster: m.rahmen.offsetBy(dx: b.rahmen.minX, dy: b.rahmen.minY)).map { p in
                Buchfoto(nummer: m.nummer, pid: 42, app: "",
                         wert: Buchwert(zeit: 1, monitor: p.monitor, bereich: p.bereich, kachelpunkt: p.kachelpunkt,
                                        groesse: m.rahmen.size, vollbild: false))
            }
        })
        XCTAssertTrue(buch.ruhen(ab: 10))

        let zurueck = buch.fuerRueckkehr().compactMap { e -> (nummer: Int, bereich: Int, rahmen: CGRect)? in
            let teil = g.teile.first { $0.monitor.uuid == e.wert.monitor }!
            return Abbildung(teil).zielInBereich(kachelpunkt: e.wert.kachelpunkt, groesse: e.wert.groesse).map { (e.nummer, $0.bereich, $0.rahmen) }
        }
        XCTAssertEqual(zurueck.map(\.nummer), gemessen.map(\.nummer))
        XCTAssertEqual(zurueck.map(\.bereich), gemessen.map(\.bereich))
        for (z, m) in zip(zurueck, gemessen) {
            let b = g.teile.flatMap(\.bereiche).first { $0.nummer == m.bereich }!
            let soll = m.rahmen.offsetBy(dx: b.rahmen.minX, dy: b.rahmen.minY)
            XCTAssertEqual(z.rahmen.minX, soll.minX, accuracy: 0.01)
            XCTAssertEqual(z.rahmen.minY, soll.minY, accuracy: 0.01)
            XCTAssertEqual(z.rahmen.size, soll.size)
        }
    }

    // MARK: - Ruhezustand (Abnahme 2, 24.12.2026, 22:28)

    /// Auf dem ungeteilten rechten Studio lagen zwei Fenster hinter einem Vollbild; nach der Rückkehr waren sie auf dem MacBook.
    func test_platzAufUngeteiltemBildschirm() {
        let schirm = CGRect(x: 166, y: -1620, width: 2880, height: 1620)
        for fenster in [CGRect(x: 286, y: -1460, width: 800, height: 500), CGRect(x: 666, y: -860, width: 1900, height: 600)] {
            let w = Buchwert.aussen(zeit: 3, monitor: "U2", schirm: schirm, fenster: fenster)
            XCTAssertTrue(w.aussen)
            XCTAssertFalse(w.vollbild)
            XCTAssertEqual(w.monitor, "U2")
            XCTAssertEqual(w.bereich, 0)
            XCTAssertEqual(CGRect(x: schirm.minX + w.kachelpunkt.x - w.groesse.width / 2, y: schirm.minY + w.kachelpunkt.y - w.groesse.height / 2,
                                  width: w.groesse.width, height: w.groesse.height), fenster)
        }
    }

    /// Bei der Rückkehr liegen Fenster aus dem Buch vorübergehend falsch: Ihr alter Platz bleibt stehen.
    func test_platzBekannterFensterBleibt() {
        let buch = Fensterbuch()
        buch.merkePlaetze([foto(5, nummer: 11)])
        XCTAssertEqual(buch.merkePlaetze([foto(9, nummer: 11), foto(9, nummer: 12)], ausser: [11]), 1)
        XCTAssertEqual(buch.fuerRueckkehr().map(\.wert.zeit), [5, 9])
    }

    func test_vollbildbereiche() throws {
        func monitor(_ id: UInt32, _ x: CGFloat, _ y: CGFloat, _ b: CGFloat, _ h: CGFloat) -> Monitor {
            Monitor(id: id, uuid: "U\(id)", name: "", rahmen: CGRect(x: x, y: y, width: b, height: h), faktor: 2, istHaupt: id == 1,
                    istEingebaut: id == 1, istGespiegelt: false, bildrate: 60)
        }
        let form = Teilform([8, 4].map { .init(zwoelftel: $0, bereiche: 1) })
        let g = try berechneGesamtaufteilung(
            monitore: [monitor(5, -2725, -1620, 2880, 1620), monitor(2, 166, -1620, 2880, 1620), monitor(1, 0, 0, 1512, 982)],
            wahl: [Teilwahl(uuid: "U1", form: form, stufe: .amMeisten), Teilwahl(uuid: "U5", form: form, stufe: .groesser)])
        func eintrag(_ nummer: Int, _ bereich: Int, vollbild: Bool = true, zeit: Double = 1, monitor: String? = nil) -> Bucheintrag {
            let r = g.teile.flatMap(\.bereiche).first { $0.nummer == bereich }!.rahmen
            let p = g.buchplatz(fenster: r)!
            return Bucheintrag(nummer: nummer, pid: 1, app: "", wert: Buchwert(zeit: zeit, monitor: monitor ?? p.monitor, bereich: p.bereich,
                                                                               kachelpunkt: p.kachelpunkt, groesse: r.size, vollbild: vollbild),
                               juenger: false)
        }
        let links = g.teile.first { $0.monitor.id == 5 }!.bereiche.map(\.nummer)
        XCTAssertEqual(g.vollbildbereiche([eintrag(1, links[0]), eintrag(2, links[1], vollbild: false)]), [5: links[0]])
        XCTAssertEqual(g.vollbildbereiche([eintrag(1, links[1])]), [5: links[1]])
        XCTAssertEqual(g.vollbildbereiche([eintrag(1, links[0]), eintrag(2, links[1], zeit: 2)]), [5: links[1]], "das zuletzt sichtbare")
        XCTAssertEqual(g.vollbildbereiche([eintrag(1, links[1]), eintrag(2, links[0])]), [5: links[0]], "gleich alt: der erste")
        let mac = g.teile.first { $0.monitor.istHaupt }!.bereiche[1].nummer
        XCTAssertEqual(g.vollbildbereiche([eintrag(1, mac)]), [1: mac], "auch der Hauptbildschirm: Die Rolle kann beim Anlegen schon gewechselt haben")
        XCTAssertEqual(g.vollbildbereiche([eintrag(1, links[0], monitor: "U9")]), [:], "Monitor ist nicht dabei")
        XCTAssertEqual(g.vollbildbereiche([]), [:])
    }

    /// Der Plan nennt jedes Vollbild einzeln, auch zwei desselben Monitors.
    func test_vollbildwuensche() throws {
        func monitor(_ id: UInt32, _ x: CGFloat, _ y: CGFloat, _ b: CGFloat, _ h: CGFloat) -> Monitor {
            Monitor(id: id, uuid: "U\(id)", name: "", rahmen: CGRect(x: x, y: y, width: b, height: h), faktor: 2, istHaupt: id == 1,
                    istEingebaut: id == 1, istGespiegelt: false, bildrate: 60)
        }
        let form = Teilform([8, 4].map { .init(zwoelftel: $0, bereiche: 1) })
        let g = try berechneGesamtaufteilung(
            monitore: [monitor(5, -2725, -1620, 2880, 1620), monitor(2, 166, -1620, 2880, 1620), monitor(1, 0, 0, 1512, 982)],
            wahl: [Teilwahl(uuid: "U1", form: form, stufe: .amMeisten), Teilwahl(uuid: "U5", form: form, stufe: .groesser)])
        let bereiche = Dictionary(uniqueKeysWithValues: g.teile.flatMap(\.bereiche).map { ($0.nummer, $0) })
        func platz(_ nummer: Int, _ bereich: Int, zeit: Double = 1, vollbild: Bool = true) -> Buchfoto {
            let r = bereiche[bereich]!.rahmen, p = g.buchplatz(fenster: r)!
            return Buchfoto(nummer: nummer, pid: 1, app: "", wert: Buchwert(zeit: zeit, monitor: p.monitor, bereich: bereich,
                                                                          kachelpunkt: p.kachelpunkt, groesse: r.size, vollbild: vollbild))
        }
        let links = g.teile.first { $0.monitor.id == 5 }!.bereiche.map(\.nummer), mac = g.teile.first { $0.monitor.id == 1 }!.bereiche.map(\.nummer)
        // 11 zuletzt gesehen, 12 früher gesehen und seither verdeckt, 13 nie zu sehen: Es hat nur seinen Platz vom Teilen.
        let buch = Fensterbuch()
        buch.merkePlaetze([platz(11, links[0]), platz(12, links[1]), platz(13, mac[1])])
        buch.schreibe([platz(12, links[1], zeit: 2)], darf: { true })
        buch.schreibe([platz(11, links[0], zeit: 5), platz(20, mac[0], zeit: 5, vollbild: false)], darf: { true })
        XCTAssertTrue(buch.ruhen(ab: 10))
        XCTAssertEqual(g.vollbildwuensche(buch.fuerRueckkehr()),
                       [.init(fenster: 11, bereich: links[0], vorn: true), .init(fenster: 12, bereich: links[1], vorn: false),
                        .init(fenster: 13, bereich: mac[1], vorn: false)])
        // Monitor nicht geteilt, Stelle in keiner Kachel, leeres Buch: kein Wunsch.
        var fremd = platz(14, links[0]); fremd.wert.monitor = "U2"
        var daneben = platz(15, links[0]); daneben.wert.kachelpunkt = CGPoint(x: -5, y: 0)
        let ohne = Fensterbuch()
        ohne.merkePlaetze([fremd, daneben])
        XCTAssertEqual(ohne.fuerRueckkehr().count, 2)
        XCTAssertEqual(g.vollbildwuensche(ohne.fuerRueckkehr()), [])
        XCTAssertEqual(g.vollbildwuensche([]), [])
    }

    /// Fenster eines Monitors, der in diesem Lauf fehlt, behält sein Buch: kein Foto überschreibt den alten Platz.
    func test_wartetAufEinenFehlendenMonitor() {
        func auf(_ nummer: Int, _ monitor: String, aussen: Bool = false, zeit: TimeInterval = 5) -> Buchfoto {
            var f = foto(zeit, nummer: nummer)
            f.wert.monitor = monitor
            f.wert.aussen = aussen
            return f
        }
        let buch = Fensterbuch()
        buch.merkePlaetze([auf(3, "FEHLT"), auf(4, "DA"), auf(5, "FEHLT")])
        buch.schreibe([auf(1, "FEHLT"), auf(2, "FEHLT", aussen: true), auf(5, "DA"), auf(6, "DA")], darf: { true })
        func wartet(_ nummer: Int, pid: Int32 = 42) -> Bool { buch.wartet(nummer: nummer, pid: pid, bekannte: ["DA"]) }
        XCTAssertTrue(wartet(1), "geteilter Monitor")
        XCTAssertTrue(wartet(2), "ungeteilter Monitor (außen)")
        XCTAssertTrue(wartet(3), "nur in den Plätzen")
        XCTAssertFalse(wartet(4))
        XCTAssertFalse(wartet(5), "das Foto geht dem Platz vor")
        XCTAssertFalse(wartet(6))
        XCTAssertFalse(wartet(1, pid: 43), "Nummer neu vergeben")
        XCTAssertFalse(wartet(3, pid: 43))
        XCTAssertFalse(wartet(99), "unbekannt")
    }
}
