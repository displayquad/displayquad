import CoreGraphics
import TeilerKit
import XCTest

/// MacBook = 1, rechtes Studio = 2, linkes = 5; größere Nummern sind Bereiche. Die Lagen stammen aus Messungen am Gerät (Datum und
/// Uhrzeit stehen dabei) oder aus den Zeilen „umzug: gelesen“ des Protokolls.
final class VollbildplatzTests: XCTestCase {
    private typealias S = Schreibtische
    private typealias Wunsch = Schreibtische.Wunsch
    private typealias Griff = Schreibtische.Griff

    private func n(_ id: UInt64, _ fenster: [UInt32] = [], vorn: Bool = true) -> Schreibtisch {
        Schreibtisch(id: id, istVollbild: false, istSichtbar: vorn, fenster: fenster)
    }
    /// `fremd`: Fenster anderer Programme auf demselben Schreibtisch.
    private func v(_ id: UInt64, _ inhaber: UInt32, vorn: Bool = false, fremd: [UInt32] = []) -> Schreibtisch {
        Schreibtisch(id: id, istVollbild: true, istSichtbar: vorn, fenster: fremd + [inhaber], inhaber: [inhaber])
    }

    /// Was macOS aus den Griffen und der einen Umstellung macht (gemessen 25. und 26.12.2026): Umgehängtes liegt verdeckt hinter dem
    /// ersten Schreibtisch; war es zu sehen, zeigt der alte Ort seinen gewöhnlichen; mit der Hauptrolle tauschen die ganzen Sätze.
    private func wirke(_ lage: Schreibtischlage, _ griffe: [Griff], jetzt: UInt32, dann: UInt32) -> Schreibtischlage {
        var l = lage
        for g in griffe where g.liegt != g.muss {
            guard let i = l[g.liegt]?.firstIndex(where: { $0.id == g.schreibtisch }) else { continue }
            var s = l[g.liegt]!.remove(at: i)
            if s.istSichtbar, let k = l[g.liegt]!.firstIndex(where: { !$0.istVollbild }) { l[g.liegt]![k].istSichtbar = true }
            s.istSichtbar = false
            l[g.muss, default: []].insert(s, at: min(1, l[g.muss]?.count ?? 0))
        }
        for g in griffe where g.zeigen { for k in l[g.muss]!.indices { l[g.muss]![k].istSichtbar = l[g.muss]![k].id == g.schreibtisch } }
        return jetzt == dann ? l : S.getauscht(l, jetzt, dann)
    }
    /// Vollbild → „Bildschirm“ oder „Bildschirm vorn“.
    private func orte(_ lage: Schreibtischlage) -> [UInt64: String] {
        var aus: [UInt64: String] = [:]
        for (id, satz) in lage { for s in satz where s.istVollbild { aus[s.id] = "\(id)" + (s.istSichtbar ? " vorn" : "") } }
        return aus
    }
    private func schirme(_ lage: Schreibtischlage) -> [UInt64: UInt32] {
        var aus: [UInt64: UInt32] = [:]
        for (id, satz) in lage { for s in satz where s.istVollbild { aus[s.id] = id } }
        return aus
    }
    private func teile(_ lage: Schreibtischlage, _ teile: [S.Teil], _ wuensche: [UInt32: Wunsch] = [:], jetzt: UInt32 = 1, dann: UInt32 = 1,
                       bewegt: Set<UInt32>? = nil) -> (griffe: [Griff], nachher: Schreibtischlage) {
        let p = S.plaetzeBeimTeilen(lage, teile: teile, wuensche: wuensche, jetzt: jetzt, dann: dann, rahmen: rahmen)
        let g = S.griffe(lage, soll: p.soll, vorn: p.vorn, jetzt: jetzt, dann: dann, bewegt: bewegt ?? Set(lage.keys))
        return (g, wirke(lage, g, jetzt: jetzt, dann: dann))
    }
    private func beende(_ lage: Schreibtischlage, _ teile: [S.Teil], jetzt: UInt32 = 1, dann: UInt32 = 1)
        -> (griffe: [Griff], nachher: Schreibtischlage) {
        let g = S.griffe(lage, soll: S.plaetzeBeimBeenden(lage, monitorVon: monitorVon(teile)), vorn: [], jetzt: jetzt, dann: dann, bewegt: [])
        return (g, wirke(lage, g, jetzt: jetzt, dann: dann))
    }
    private func monitorVon(_ teile: [S.Teil]) -> [UInt32: UInt32] {
        Dictionary(uniqueKeysWithValues: teile.flatMap { t in t.bereiche.map { ($0, t.monitor) } })
    }

    // MARK: Lagen

    /// Messung 9 (25.12.2026, 23:33:50): beide Studios in je zwei Hälften, MacBook ungeteilt.
    private let studios = [S.Teil(monitor: 5, bereiche: [22, 23], hauptBereich: 22), S.Teil(monitor: 2, bereiche: [24, 25], hauptBereich: 24)]
    private var messung9: Schreibtischlage {
        [1: [n(6, [152, 154]), v(47, 1112)], 2: [n(13, [104, 108], vorn: false), v(297, 4368, vorn: true), v(293, 4345)],
         5: [n(61, [105, 148], vorn: false), v(289, 625, vorn: true)], 22: [n(301)], 23: [n(304)], 24: [n(307)], 25: [n(310)]]
    }
    private let wuensche9: [UInt32: Schreibtische.Wunsch] = [4368: .init(bereich: 24, vorn: true), 4345: .init(bereich: 25, vorn: false),
                                                             625: .init(bereich: 22, vorn: true)]

    /// Messung 10, zweite Teilung (26.12.2026, 00:01): MacBook in zwei Hälften. macOS hat 327 schon beim Anlegen auf den künftigen
    /// Hauptbildschirm geholt; auf 331 liegt ein fremdes, unsichtbares Fenster (199).
    private let macbook10 = [S.Teil(monitor: 1, bereiche: [32, 33], hauptBereich: 32)]
    private var messung10: Schreibtischlage {
        [1: [n(6, [152, 154], vorn: false), v(331, 5282, vorn: true, fremd: [199]), v(47, 1112)], 2: [n(13, [104, 108])],
         5: [n(61, [105, 148]), v(289, 625)], 32: [n(341), v(327, 5259)], 33: [n(344)]]
    }

    /// Messung 11 (26.12.2026, 00:05): wie 10, das sichtbare Vollbild soll in den Nebenbereich.
    private let macbook11 = [S.Teil(monitor: 1, bereiche: [36, 37], hauptBereich: 36)]
    private var messung11: Schreibtischlage {
        [1: [n(6, [152, 154], vorn: false), v(357, 5715, vorn: true, fremd: [199]), v(348, 1112)], 2: [n(13, [104, 108])],
         5: [n(61, [105, 148]), v(289, 625)], 36: [n(367), v(353, 5692)], 37: [n(370)]]
    }

    /// Protokoll 25.12.2026, 00:39:01: Rückkehr mit allen drei Monitoren, die Vollbilder liegen verdeckt auf dem MacBook, und auf allen
    /// dreien liegt dasselbe fremde Fenster 5476.
    private let alleDrei = [S.Teil(monitor: 5, bereiche: [94, 95], hauptBereich: 94), S.Teil(monitor: 1, bereiche: [96, 97], hauptBereich: 96),
                            S.Teil(monitor: 2, bereiche: [98, 99], hauptBereich: 99)]
    private var rueckkehr: Schreibtischlage {
        [1: [n(6, [9856, 9853, 5476]), v(555, 9852, fremd: [5476]), v(560, 9855, fremd: [5476]), v(565, 9857, fremd: [5476])], 2: [n(626)],
         5: [n(610, [138])], 94: [n(650, [5562, 2780])], 95: [n(653, [5516])], 96: [n(656)], 97: [n(659)], 98: [n(662)],
         99: [n(665, [5777, 9633])]]
    }

    /// Größen der Bereiche; nur sie entscheiden, welcher leere gewählt wird.
    private let rahmen: [UInt32: CGRect] = {
        func r(_ b: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: 0, y: 0, width: b, height: h) }
        var aus: [UInt32: CGRect] = [94: r(1707, 1440), 95: r(853, 1440), 96: r(1344, 1309), 97: r(672, 1309), 98: r(853, 1440), 99: r(1707, 1440)]
        for id: UInt32 in 10...25 { aus[id] = r(1280, 1440) }
        for id: UInt32 in 32...47 { aus[id] = r(672, 873) }
        return aus
    }()

    // MARK: vorort

    func test_vorort_istSeineEigeneUmkehrung() {
        for jetzt: UInt32 in [1, 2, 36] { for dann: UInt32 in [1, 36, 37] { for soll: UInt32 in [1, 2, 5, 36, 37] {
            let muss = S.vorort(soll, jetzt: jetzt, dann: dann)
            XCTAssertEqual(S.vorort(muss, jetzt: jetzt, dann: dann), soll, "\(soll) bei \(jetzt) → \(dann)")
            // Er sagt den Tausch voraus: Was vorher auf `muss` liegt, liegt danach auf `soll`.
            let lage: Schreibtischlage = [1: [n(1)], 2: [n(2)], 5: [n(5)], 36: [n(36)], 37: [n(37)]]
            XCTAssertEqual(S.getauscht(lage, jetzt, dann)[soll], lage[muss])
        } } }
        XCTAssertEqual(S.vorort(36, jetzt: 1, dann: 36), 1)
        XCTAssertEqual(S.vorort(1, jetzt: 1, dann: 36), 36)
        XCTAssertEqual(S.vorort(37, jetzt: 1, dann: 36), 37)
    }

    // MARK: Teilen

    func test_messung9_beideStudios() {
        // Bewegt wird alles außer dem MacBook.
        let r = teile(messung9, studios, wuensche9, bewegt: [2, 5, 22, 23, 24, 25])
        XCTAssertEqual(r.griffe, [Griff(schreibtisch: 289, liegt: 5, muss: 22, soll: 22, zeigen: true),
                                  Griff(schreibtisch: 293, liegt: 2, muss: 25, soll: 25, zeigen: false),
                                  Griff(schreibtisch: 297, liegt: 2, muss: 24, soll: 24, zeigen: true)])
        XCTAssertEqual(orte(r.nachher), [297: "24 vorn", 293: "25", 289: "22 vorn", 47: "1"])                 // wie gemessen
        XCTAssertEqual(S.vollbilder(r.nachher, auf: [2, 5]), 0)
    }

    func test_messung10_schonAufDemKuenftigenHauptbildschirm() {
        let w: [UInt32: Wunsch] = [5282: .init(bereich: 33, vorn: true), 5259: .init(bereich: 32, vorn: false), 1112: .init(bereich: 32, vorn: false)]
        let r = teile(messung10, macbook10, w, dann: 32, bewegt: [1, 32, 33])
        // 327 muss erst zurück auf das MacBook: Der Tausch trüge es sonst vom Hauptbereich weg.
        XCTAssertEqual(r.griffe, [Griff(schreibtisch: 327, liegt: 32, muss: 1, soll: 32, zeigen: false),
                                  Griff(schreibtisch: 331, liegt: 1, muss: 33, soll: 33, zeigen: true)])
        XCTAssertEqual(orte(r.nachher), [331: "33 vorn", 327: "32", 47: "32", 289: "5"])
        // Ohne Buch bleibt 327, wo macOS es hingeholt hat; das sichtbare wandert mit der Hauptrolle.
        let ohne = teile(messung10, macbook10, dann: 32, bewegt: [1, 32, 33])
        XCTAssertEqual(ohne.griffe, [Griff(schreibtisch: 327, liegt: 32, muss: 1, soll: 32, zeigen: false)])
        XCTAssertEqual(orte(ohne.nachher), [331: "32 vorn", 327: "32", 47: "32", 289: "5"])
    }

    func test_messung11_sichtbaresInDenNebenbereich() {
        let w: [UInt32: Wunsch] = [5715: .init(bereich: 37, vorn: true), 5692: .init(bereich: 36, vorn: false), 1112: .init(bereich: 36, vorn: false)]
        let r = teile(messung11, macbook11, w, dann: 36, bewegt: [1, 36, 37])
        XCTAssertEqual(r.griffe, [Griff(schreibtisch: 353, liegt: 36, muss: 1, soll: 36, zeigen: false),
                                  Griff(schreibtisch: 357, liegt: 1, muss: 37, soll: 37, zeigen: true)])
        XCTAssertEqual(orte(r.nachher), [357: "37 vorn", 353: "36", 348: "36", 289: "5"])                    // wie gemessen
        // So erkennt der Halter den Tausch: gegen die Lage nach den Griffen, nicht gegen die davor.
        let nachGriffen = wirke(messung11, r.griffe, jetzt: 1, dann: 1)
        XCTAssertTrue(S.istGetauscht(1, 36, vorher: nachGriffen, jetzt: r.nachher))
        XCTAssertFalse(S.istGetauscht(1, 36, vorher: messung11, jetzt: r.nachher))
    }

    /// Wiederaufbau: alle verdeckt auf dem MacBook, `vorn` kommt aus dem Buch. Das fremde Fenster 5476 steht mit eigenem Wunsch darin
    /// und entscheidet nichts, obwohl es auf jedem der drei Schreibtische zuerst kommt.
    func test_wiederaufbau_ausDemBuch_fremdesFensterZaehltNicht() {
        let w: [UInt32: Wunsch] = [9852: .init(bereich: 94, vorn: true), 9857: .init(bereich: 96, vorn: true), 9855: .init(bereich: 98, vorn: true),
                                   5476: .init(bereich: 97, vorn: true)]
        let r = teile(rueckkehr, alleDrei, w, dann: 96)
        XCTAssertEqual(r.griffe, [Griff(schreibtisch: 565, liegt: 1, muss: 1, soll: 96, zeigen: true),
                                  Griff(schreibtisch: 560, liegt: 1, muss: 98, soll: 98, zeigen: true),
                                  Griff(schreibtisch: 555, liegt: 1, muss: 94, soll: 94, zeigen: true)])
        XCTAssertEqual(orte(r.nachher), [555: "94 vorn", 565: "96 vorn", 560: "98 vorn"])
    }

    /// Dasselbe ohne `vorn` (war bis zuletzt verdeckt): richtig gelegt, nichts gezeigt.
    func test_wiederaufbau_verdecktBleibtVerdeckt() {
        let w: [UInt32: Wunsch] = [9852: .init(bereich: 94, vorn: false), 9855: .init(bereich: 98, vorn: false)]
        let r = teile(rueckkehr, alleDrei, w, dann: 96)
        XCTAssertEqual(r.griffe.map(\.zeigen), [false, false])
        XCTAssertEqual(orte(r.nachher), [555: "94", 565: "96", 560: "98"])
    }

    /// macOS gab die Hauptrolle schon beim Anlegen einem Bereich (12.12.2026), der Satz des MacBooks liegt also dort.
    func test_hauptrolleSchonAufEinemBereich() {
        var lage = messung9
        lage[1] = [n(301)]
        lage[22] = [n(6, [152, 154], vorn: false), v(47, 1112, vorn: true)]
        // MacBook ungeteilt: 47 geht mit der Rolle zurück und bekommt keinen Bereich. Die Studios wählen nicht den Bereich mit der Rolle.
        let r = teile(lage, studios, jetzt: 22, dann: 1)
        XCTAssertEqual(orte(r.nachher), [47: "1 vorn", 289: "23 vorn", 297: "24 vorn", 293: "24"])
        XCTAssertNil(S.plaetzeBeimTeilen(lage, teile: studios, wuensche: [:], jetzt: 22, dann: 1, rahmen: rahmen).soll[47])
        // MacBook geteilt, Rolle auf dem falschen Bereich: Alle kommen mit ihr in den Hauptbereich.
        let falsch: Schreibtischlage = [1: [n(367)], 36: [n(370)], 37: [n(6, [152], vorn: false), v(357, 5715, vorn: true), v(353, 5692)]]
        XCTAssertEqual(orte(teile(falsch, macbook11, jetzt: 37, dann: 36).nachher), [357: "36 vorn", 353: "36"])
        // Rolle schon richtig: Nur der Wunsch bewegt etwas.
        let richtig: Schreibtischlage = [1: [n(367)], 37: [n(370)], 36: [n(6, [152], vorn: false), v(357, 5715, vorn: true), v(353, 5692)]]
        let g = teile(richtig, macbook11, [5692: .init(bereich: 37, vorn: false)], jetzt: 36, dann: 36)
        XCTAssertEqual(g.griffe, [Griff(schreibtisch: 353, liegt: 36, muss: 37, soll: 37, zeigen: false)])
        XCTAssertEqual(orte(g.nachher), [357: "36 vorn", 353: "37"])
    }

    /// Der Plan nennt Bereichsnummern. Gibt es eine nicht, fällt der Wunsch beim Auflösen weg und die Regeln ohne Buch gelten.
    func test_wunschAufEinenBereichDenEsNichtGibt() {
        let plan = [Halterplan.Vollbild(fenster: 4368, bereich: 3, vorn: true), .init(fenster: 4345, bereich: 9, vorn: true)]
        let ids: [Int: UInt32] = [1: 22, 2: 23, 3: 24, 4: 25]
        let w = Dictionary(plan.compactMap { p in ids[p.bereich].map { (p.fenster, Wunsch(bereich: $0, vorn: p.vorn)) } }, uniquingKeysWith: { a, _ in a })
        XCTAssertEqual(w, [4368: .init(bereich: 24, vorn: true)])
        XCTAssertEqual(orte(teile(messung9, studios, w).nachher), [297: "24 vorn", 293: "24", 289: "22 vorn", 47: "1"])
    }

    /// Erster Start von Hand: Zwei Vollbilder desselben Monitors kommen ohne Buch in denselben Bereich, das sichtbare bleibt vorn.
    func test_ohneWuensche_gemeinsamerBereich() {
        let r = teile(messung9, studios)
        XCTAssertEqual(orte(r.nachher), [297: "24 vorn", 293: "24", 289: "22 vorn", 47: "1"])
        // Der größte leere zählt: Mit einem Fenster in 24 nehmen beide 25.
        var belegt = messung9
        belegt[24] = [n(307, [147])]
        XCTAssertEqual(orte(teile(belegt, studios).nachher), [297: "25 vorn", 293: "25", 289: "22 vorn", 47: "1"])
        // In jedem Bereich liegt schon ein Vollbild: der Hauptbereich.
        belegt[24] = [n(307), v(900, 90)]; belegt[25] = [n(310), v(901, 91)]
        XCTAssertEqual(schirme(teile(belegt, studios).nachher), [297: 24, 293: 24, 289: 22, 47: 1, 900: 24, 901: 25])
    }

    /// Messung 7, zweite Teilung (25.12.2026, 23:02): macOS hat beide schon getrennt heimgeholt, ohne Buch ist nichts zu tun.
    func test_schonGetrenntHeimgeholteBleiben() {
        let teil = [S.Teil(monitor: 5, bereiche: [12, 13], hauptBereich: 12)]
        let lage: Schreibtischlage = [1: [n(6, [152]), v(51, 625), v(47, 1112)], 2: [n(13, [104])], 5: [n(61, [105])],
                                      12: [n(245, vorn: false), v(235, 3027, vorn: true)], 13: [n(248), v(231, 3004)]]
        let p = S.plaetzeBeimTeilen(lage, teile: teil, wuensche: [:], jetzt: 1, dann: 1, rahmen: rahmen)
        XCTAssertEqual(p.soll, [235: 12, 231: 13])
        let r = teile(lage, teil)
        XCTAssertEqual(r.griffe, [])
        XCTAssertEqual(schirme(beende(r.nachher, teil).nachher), [235: 5, 231: 5, 51: 1, 47: 1])
    }

    func test_zweiAmSelbenPlatz_nurEinesVorn() {
        func vorn(_ a: Wunsch?, _ b: Wunsch?, _ lage: Schreibtischlage) -> Set<UInt64> {
            var w: [UInt32: Wunsch] = [:]
            w[4368] = a; w[625] = b
            return S.plaetzeBeimTeilen(lage, teile: studios, wuensche: w, jetzt: 1, dann: 1, rahmen: rahmen).vorn
        }
        let ja = Wunsch(bereich: 24, vorn: true), nein = Wunsch(bereich: 24, vorn: false)
        // 297 (Studio 2) und 289 (Studio 5) sind beide zu sehen und sollen beide nach 24.
        XCTAssertEqual(vorn(nein, nein, messung9), [289], "gleich: die kleinere Nummer")
        XCTAssertEqual(vorn(ja, nein, messung9), [297], "das Buch geht vor")
        XCTAssertEqual(vorn(ja, ja, messung9), [289])
        var verdeckt = messung9
        verdeckt[5] = [n(61), v(289, 625)]
        XCTAssertEqual(vorn(ja, ja, verdeckt), [297], "beide im Buch vorn: das jetzt sichtbare")
        XCTAssertEqual(vorn(nein, ja, verdeckt), [289], "Buch vor Augenblick")
    }

    /// Mehrere Fenster desselben Vollbilds im Buch: Steht eines davon vorn, gilt es.
    func test_mehrereFensterDesInhabers() {
        var lage = rueckkehr
        lage[1]![1].inhaber = [9860, 9852]
        let r = teile(lage, alleDrei, [9860: .init(bereich: 94, vorn: false), 9852: .init(bereich: 94, vorn: true)], dann: 96)
        XCTAssertEqual(orte(r.nachher)[555], "94 vorn")
    }

    /// Nur die Umstellung räumt den alten Schreibtisch weg. Bewegt sich der Bildschirm nicht, wird nicht gezeigt.
    func test_zeigenNurWoSichDerBildschirmBewegt() {
        let p = S.plaetzeBeimTeilen(messung9, teile: studios, wuensche: wuensche9, jetzt: 1, dann: 1, rahmen: rahmen)
        func gezeigt(_ bewegt: Set<UInt32>) -> [UInt64] {
            S.griffe(messung9, soll: p.soll, vorn: p.vorn, jetzt: 1, dann: 1, bewegt: bewegt).filter(\.zeigen).map(\.schreibtisch)
        }
        XCTAssertEqual(gezeigt([22, 24]), [289, 297])
        XCTAssertEqual(gezeigt([24]), [297])
        XCTAssertEqual(gezeigt([]), [])
        // Liegt es schon richtig und ist zu sehen, gibt es gar keinen Griff.
        let fertig = teile(messung9, studios, wuensche9).nachher
        XCTAssertEqual(S.griffe(fertig, soll: p.soll, vorn: p.vorn, jetzt: 1, dann: 1, bewegt: Set(fertig.keys)), [])
    }

    // MARK: Beenden

    func test_beenden_ohneHauptrolleAufEinemBereich() {
        let innen = teile(messung9, studios, wuensche9).nachher
        let r = beende(innen, studios)
        XCTAssertEqual(r.griffe, [Griff(schreibtisch: 293, liegt: 25, muss: 2, soll: 2, zeigen: false),
                                  Griff(schreibtisch: 297, liegt: 24, muss: 2, soll: 2, zeigen: false),
                                  Griff(schreibtisch: 289, liegt: 22, muss: 5, soll: 5, zeigen: false)])
        XCTAssertEqual(orte(r.nachher), [297: "2", 293: "2", 289: "5", 47: "1"], "gehängt, nie gezeigt")
    }

    func test_beenden_hauptrolleAufEinemBereich() {
        let w: [UInt32: Wunsch] = [5715: .init(bereich: 36, vorn: true), 5692: .init(bereich: 37, vorn: false)]
        let innen = teile(messung11, macbook11, w, dann: 36).nachher
        XCTAssertEqual(orte(innen), [357: "36 vorn", 353: "37", 348: "36", 289: "5"])
        let r = beende(innen, macbook11, jetzt: 36, dann: 1)
        XCTAssertEqual(r.griffe, [Griff(schreibtisch: 353, liegt: 37, muss: 36, soll: 1, zeigen: false)])
        XCTAssertEqual(orte(r.nachher), [357: "1 vorn", 353: "1", 348: "1", 289: "5"], "im Hauptbereich zu sehen: bleibt zu sehen")
    }

    /// 25.12.2026, 00:38:41: Deckel zu, die Rolle lag auf dem Bereich 92 des rechten Studios; Deckel auf, sie geht aufs MacBook zurück.
    /// Dort liegt hier noch ein eigenes Vollbild (348).
    func test_beenden_rolleGehtAufEinenAnderenMonitor() {
        let teile = [S.Teil(monitor: 5, bereiche: [88, 89], hauptBereich: 88), S.Teil(monitor: 2, bereiche: [92, 93], hauptBereich: 93)]
        let lage: Schreibtischlage = [1: [n(640), v(348, 90)], 2: [n(635)], 5: [n(610)], 88: [n(620, [5562, 2780])], 89: [n(623, [5516])],
                                      92: [n(6, [9856, 9853, 5476], vorn: false), v(555, 9852, vorn: true, fremd: [5476]), v(565, 9857, fremd: [5476])],
                                      93: [n(619, vorn: false), v(560, 9855, vorn: true)]]
        let r = beende(lage, teile, jetzt: 92, dann: 1)
        XCTAssertEqual(r.griffe, [Griff(schreibtisch: 560, liegt: 93, muss: 2, soll: 2, zeigen: false),
                                  Griff(schreibtisch: 565, liegt: 92, muss: 2, soll: 2, zeigen: false),
                                  Griff(schreibtisch: 555, liegt: 92, muss: 2, soll: 2, zeigen: false),
                                  Griff(schreibtisch: 348, liegt: 1, muss: 92, soll: 1, zeigen: false)])
        XCTAssertEqual(schirme(r.nachher), [555: 2, 565: 2, 560: 2, 348: 1])
        XCTAssertEqual(r.nachher[1]?.first?.id, 6, "der gewöhnliche Schreibtisch des MacBooks ist zurück")
    }

    func test_beenden_monitorFehlt() {
        var innen = teile(messung9, studios, wuensche9).nachher
        innen[5] = nil
        XCTAssertEqual(S.plaetzeBeimBeenden(innen, monitorVon: monitorVon(studios)), [297: 2, 293: 2, 47: 1])
        XCTAssertEqual(schirme(beende(innen, studios).nachher), [297: 2, 293: 2, 47: 1, 289: 22])
        // Fehlt der Monitor des Bereichs mit der Hauptrolle, geht das Vollbild mit ihr mit.
        var mac = teile(messung11, macbook11, [5715: .init(bereich: 36, vorn: true)], dann: 36).nachher
        mac[1] = nil
        XCTAssertEqual(schirme(beende(mac, macbook11, jetzt: 36, dann: 2).nachher)[357], 2)
    }

    /// Ruhezustand: freigeben ohne Umstellung, `jetzt` gleich `dann`.
    func test_beenden_ohneUmstellung() {
        let w: [UInt32: Wunsch] = [5715: .init(bereich: 37, vorn: true), 5692: .init(bereich: 36, vorn: false)]
        let innen = teile(messung11, macbook11, w, dann: 36).nachher
        let r = beende(innen, macbook11, jetzt: 36, dann: 36)
        XCTAssertEqual(r.griffe.map(\.muss), [1, 1, 1])
        XCTAssertEqual(schirme(r.nachher), [357: 1, 353: 1, 348: 1, 289: 5])
    }

    // MARK: Hin und zurück

    func test_hinUndZurueck_jedesAufSeinemMonitor() {
        let faelle: [(was: String, lage: Schreibtischlage, teile: [S.Teil], dann: UInt32, wuensche: [UInt32: Wunsch], erwartet: [UInt64: UInt32])] = [
            ("Studios mit Buch", messung9, studios, 1, wuensche9, schirme(messung9)),
            ("Studios ohne Buch", messung9, studios, 1, [:], schirme(messung9)),
            // 327 und 353 gehören dem MacBook, macOS hatte sie nur schon in den Bereich geholt.
            ("MacBook mit Buch", messung10, macbook10, 32, [5282: .init(bereich: 33, vorn: true)], [331: 1, 327: 1, 47: 1, 289: 5]),
            ("MacBook ohne Buch", messung11, macbook11, 36, [:], [357: 1, 353: 1, 348: 1, 289: 5]),
            ("Wiederaufbau mit Buch", rueckkehr, alleDrei, 96,
             [9852: .init(bereich: 94, vorn: true), 9857: .init(bereich: 96, vorn: true), 9855: .init(bereich: 98, vorn: true)], [555: 5, 565: 1, 560: 2]),
            // Ohne auflösbaren Wunsch gehört 560 zum Monitor des Bereichs, in den es kam.
            ("Wiederaufbau, einer fehlt im Buch", rueckkehr, alleDrei, 96,
             [9852: .init(bereich: 94, vorn: true), 9857: .init(bereich: 97, vorn: true)], [555: 5, 565: 1, 560: 1]),
        ]
        for f in faelle {
            let innen = teile(f.lage, f.teile, f.wuensche, dann: f.dann).nachher
            XCTAssertEqual(S.vollbilder(innen, auf: f.teile.map(\.monitor)), 0, f.was)
            let heim = beende(innen, f.teile, jetzt: f.dann, dann: 1).nachher
            XCTAssertEqual(schirme(heim), f.erwartet, f.was)
            XCTAssertEqual(Set(heim.values.flatMap { $0.map(\.id) }), Set(f.lage.values.flatMap { $0.map(\.id) }), "nichts verloren: " + f.was)
        }
    }

    /// Kommt ein Griff beim Beenden nicht an, bringt ihn das Netz nach der Umstellung mit demselben Soll heim.
    func test_beenden_netzNachAusgefallenemGriff() {
        let w: [UInt32: Wunsch] = [5715: .init(bereich: 37, vorn: true), 5692: .init(bereich: 36, vorn: false)]
        let innen = teile(messung11, macbook11, w, dann: 36).nachher
        let soll = S.plaetzeBeimBeenden(innen, monitorVon: monitorVon(macbook11))
        let geplant = S.griffe(innen, soll: soll, vorn: [], jetzt: 36, dann: 1, bewegt: [])
        XCTAssertEqual(geplant.map(\.schreibtisch), [357])
        let danach = wirke(innen, [], jetzt: 36, dann: 1)
        XCTAssertEqual(schirme(danach)[357], 37, "liegengeblieben")
        let netz = S.griffe(danach, soll: soll, vorn: [], jetzt: 1, dann: 1, bewegt: [])
        XCTAssertEqual(netz, [Griff(schreibtisch: 357, liegt: 37, muss: 1, soll: 1, zeigen: false)])
        XCTAssertEqual(schirme(wirke(danach, netz, jetzt: 1, dann: 1)), [357: 1, 353: 1, 348: 1, 289: 5])
    }
}
