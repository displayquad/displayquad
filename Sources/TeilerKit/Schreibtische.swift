// Schreibtische.swift — reine Rechnung zum Umzug der Schreibtische beim Start (plaene/ohne-warnseite.md, Baustein H).
// Gelesen wird in `TeilerSystem/Schreibtischliste.swift`, umgestellt im Halter zwischen „angelegt“ und „bereit“.

import CoreGraphics

/// Ein Schreibtisch (Space) eines Bildschirms mit den Nummern der Fenster, die darauf liegen.
public struct Schreibtisch: Equatable, Codable, Sendable {
    public var id: UInt64
    public var istVollbild: Bool       // Art 4; alles andere zählt als gewöhnlich
    public var istSichtbar: Bool       // der gerade gezeigte Schreibtisch dieses Bildschirms
    public var fenster: [UInt32]
    /// Nur bei Vollbild: seine Fenster der Ebene 0, deren Programm der Schreibtisch gehört. In 14 von 58 gemessenen Lagen lag ein
    /// fremdes Fenster mit darauf, `fenster` allein sagt also nicht, wessen Vollbild es ist.
    public var inhaber: [UInt32]
    public init(id: UInt64, istVollbild: Bool, istSichtbar: Bool, fenster: [UInt32], inhaber: [UInt32] = []) {
        self.id = id; self.istVollbild = istVollbild; self.istSichtbar = istSichtbar; self.fenster = fenster; self.inhaber = inhaber
    }
}

/// Bildschirm-ID → seine Schreibtische in der Reihenfolge von macOS.
public typealias Schreibtischlage = [UInt32: [Schreibtisch]]

/// Grundlage (gemessen 24.12.2026, 6 von 6 Wechseln): Wechselt der Hauptbildschirm, tauschen alter und neuer ihren ganzen
/// Schreibtisch-Satz. H → V → P → H legt deshalb den Satz von P auf V und lässt H unverändert.
public enum Schreibtische {

    /// Ein geteilter Monitor, alles als Bildschirm-IDs.
    public struct Teil: Equatable, Sendable {
        public var monitor: UInt32
        public var bereiche: [UInt32]       // in der Reihenfolge der Bereichsnummern
        public var hauptBereich: UInt32     // sein heutiger Hauptbereich
        public var vollbildBereich: UInt32? // Rückkehr: hier lag vor dem Abbau sein Vollbild
        public init(monitor: UInt32, bereiche: [UInt32], hauptBereich: UInt32, vollbildBereich: UInt32? = nil) {
            self.monitor = monitor; self.bereiche = bereiche; self.hauptBereich = hauptBereich; self.vollbildBereich = vollbildBereich
        }
    }

    /// Ein Umzug: der Satz von `monitor` soll nach `ziel` (Bereich desselben Monitors).
    public struct Fall: Equatable, Sendable {
        public var monitor: UInt32
        public var ziel: UInt32
        public init(monitor: UInt32, ziel: UInt32) { self.monitor = monitor; self.ziel = ziel }
    }

    public struct Umzugsplan: Equatable, Sendable {
        public var ende: UInt32         // künftiger Hauptbildschirm E
        public var faelle: [Fall]
        public var weg: [UInt32]        // Folge der Hauptbildschirme nach dem jetzigen; leer = die Rolle bleibt
    }

    // MARK: Entscheiden

    /// - Parameters:
    ///   - start: Hauptbildschirm in diesem Augenblick (macOS vergibt die Rolle manchmal schon beim Anlegen)
    ///   - planHaupt: Hauptbildschirm laut Plan — ein ungeteilter bleibt es, bei einem geteilten sucht sein Teil einen leeren Bereich
    public static func plane(lage: Schreibtischlage, start: UInt32, planHaupt: UInt32, teile: [Teil], rahmen: [UInt32: CGRect]) -> Umzugsplan {
        var ende = planHaupt
        // Hat der heutige Hauptbereich die Rolle schon, bleibt sie dort: Es müsste nichts mehr tauschen.
        if start != planHaupt, let teil = teile.first(where: { $0.bereiche.contains(planHaupt) }) {
            ende = leererBereich(teil, lage: lage, rahmen: rahmen, bevorzugt: planHaupt) ?? planHaupt
        }
        let faelle = teile.compactMap { teil -> Fall? in
            guard teil.monitor != start, (lage[teil.monitor]?.count ?? 0) > 1 else { return nil }
            return (vollbildZiel(teil, lage: lage, ausser: [start, ende])
                    ?? leererBereich(teil, lage: lage, rahmen: rahmen, bevorzugt: nil, ausser: [start, ende]))
                .map { Fall(monitor: teil.monitor, ziel: $0) }
        }
        return Umzugsplan(ende: ende, faelle: faelle, weg: rollenweg(start: start, faelle: faelle, ende: ende))
    }

    /// `bevorzugt`, wenn leer; sonst der größte leere; ist keiner leer, der größte ohne Vollbild (seine normalen Fenster kommen
    /// auf den Park, dort holt sie der Park-Wächter); sonst nil. Gleich groß: der erste. Fehlt ein Bereich in `lage`, scheidet er aus.
    public static func leererBereich(_ teil: Teil, lage: Schreibtischlage, rahmen: [UInt32: CGRect], bevorzugt: UInt32?,
                                     ausser: Set<UInt32> = []) -> UInt32? {
        func groesster(_ ids: [UInt32]) -> UInt32? {
            func flaeche(_ id: UInt32) -> CGFloat { rahmen[id].map { $0.width * $0.height } ?? 0 }
            return ids.reduce(nil) { bester, id in bester.map { flaeche(id) > flaeche($0) ? id : $0 } ?? id }
        }
        let moeglich = teil.bereiche.filter { !ausser.contains($0) && lage[$0]?.isEmpty == false }
        let leere = moeglich.filter { istLeer(lage[$0]) }
        if let bevorzugt, leere.contains(bevorzugt) { return bevorzugt }
        return groesster(leere) ?? groesster(moeglich.filter { !hatVollbild(lage[$0]) })
    }

    /// Rückkehr: der Bereich, in dem das Vollbild vor dem Abbau lag, auch wenn dort schon Fenster heimgekehrt sind (24.12.2026: Der leere
    /// Nachbar gewann). Sie kommen auf einen Park und von dort mit dem Fensterbuch zurück. Nur, solange der Monitor noch ein Vollbild
    /// hat und in dem Bereich ein einziger, gewöhnlicher Schreibtisch liegt: Fenster auf einem verdeckten holte niemand vom Park.
    /// Gilt nicht für den Bildschirm mit der Hauptrolle: Dessen Satz wandert mit ihr nach `ende`.
    private static func vollbildZiel(_ teil: Teil, lage: Schreibtischlage, ausser: Set<UInt32>) -> UInt32? {
        guard let ziel = teil.vollbildBereich, teil.bereiche.contains(ziel), !ausser.contains(ziel),
              hatVollbild(lage[teil.monitor]), lage[ziel]?.count == 1, !hatVollbild(lage[ziel]) else { return nil }
        return ziel
    }

    /// Je Umzugsfall erst der gewählte Bereich, dann der Monitor; am Schluss E.
    public static func rollenweg(start: UInt32, faelle: [Fall], ende: UInt32) -> [UInt32] {
        let weg = faelle.flatMap { [$0.ziel, $0.monitor] }
        return (weg.last ?? start) == ende ? weg : weg + [ende]
    }

    /// Alle Rahmen um denselben Betrag verschoben, sodass `haupt` bei (0,0) liegt. nil = `haupt` unbekannt.
    public static func verschoben(_ rahmen: [UInt32: CGRect], haupt: UInt32) -> [UInt32: CGRect]? {
        guard let o = rahmen[haupt]?.origin else { return nil }
        return rahmen.mapValues { $0.offsetBy(dx: -o.x, dy: -o.y) }
    }

    // MARK: Nachsehen

    /// Der Tausch beim Rollenwechsel von `a` nach `b` (oder zurück).
    public static func getauscht(_ lage: Schreibtischlage, _ a: UInt32, _ b: UInt32) -> Schreibtischlage {
        var neu = lage
        neu[a] = lage[b]; neu[b] = lage[a]
        return neu
    }

    /// Liegen die Schreibtische der beiden Bildschirme schon so wie nach dem Tausch? (Nur ihre Nummern; Fenster kommen und gehen.)
    public static func istGetauscht(_ a: UInt32, _ b: UInt32, vorher: Schreibtischlage, jetzt: Schreibtischlage) -> Bool {
        nummern(jetzt[a]) == nummern(vorher[b]) && nummern(jetzt[b]) == nummern(vorher[a])
    }

    /// Monitore, deren ganzer Satz im Ziel angekommen ist.
    public static func umgezogen(_ faelle: [Fall], vorher: Schreibtischlage, nachher: Schreibtischlage) -> [UInt32] {
        faelle.filter { nummern(nachher[$0.ziel]).isSuperset(of: nummern(vorher[$0.monitor])) }.map(\.monitor)
    }

    public static func vollbilder(_ lage: Schreibtischlage, auf ids: [UInt32]) -> Int {
        ids.reduce(0) { $0 + (lage[$1] ?? []).filter(\.istVollbild).count }
    }

    // MARK: Schwarze Unterlage (plaene/schwarzer-kasten.md)

    /// Ein Fenster aus der Fensterliste von macOS.
    public struct Fensterzeile: Equatable, Sendable {
        public var nummer: UInt32
        public var pid: Int32
        public var ebene: Int
        public var rahmen: CGRect
        public var sichtbar: Bool          // `kCGWindowIsOnscreen`; fehlt das Feld: false
        public init(nummer: UInt32, pid: Int32, ebene: Int, rahmen: CGRect, sichtbar: Bool = true) {
            self.nummer = nummer; self.pid = pid; self.ebene = ebene; self.rahmen = rahmen; self.sichtbar = sichtbar
        }
    }

    /// Die App „Bildschirmfreigabe“ legt hinter ihr Vollbild ein schwarzes Fenster (Ebene −1), so groß wie dessen Bildschirm. Beim
    /// Umstellen zieht macOS nur das Vollbild um. Gemeldet wird jede sichtbare Unterlage, die zu keinem Bildschirm mit einem Vollbild
    /// derselben App passt (±2 Punkte; gemessen 25.12.2026: 8 von 8 vorher passend, 68 von 68 nachher versetzt). Eine unsichtbare
    /// verdeckt nichts.
    public static func versetzteUnterlagen(_ lage: Schreibtischlage, fenster: [Fensterzeile], rahmen: [UInt32: CGRect]) -> [UInt32] {
        var schirme: [Int32: [CGRect]] = [:]       // pid → Rahmen der Bildschirme, auf denen sie ein Vollbild hat
        for (id, satz) in lage {
            guard let schirm = rahmen[id] else { continue }
            let voll = Set(satz.filter(\.istVollbild).flatMap(\.fenster))
            for f in fenster where f.ebene == 0 && voll.contains(f.nummer) { schirme[f.pid, default: []].append(schirm) }
        }
        func passt(_ a: CGRect, _ b: CGRect) -> Bool {
            abs(a.minX - b.minX) <= 2 && abs(a.minY - b.minY) <= 2 && abs(a.width - b.width) <= 2 && abs(a.height - b.height) <= 2
        }
        return fenster.filter { f in f.ebene == -1 && f.sichtbar && schirme[f.pid].map { !$0.contains { passt(f.rahmen, $0) } } == true }.map(\.nummer)
    }

    /// Auf welchen Bildschirmen die Schreibtische eines Fensters liegen (mehrere, wenn es auf allen steht), und ob ein Vollbild dabei ist.
    public struct Fensterort: Equatable, Sendable {
        public var schirme: Set<UInt32> = []
        public var vollbild = false
    }

    public static func fensterorte(_ lage: Schreibtischlage) -> [Int: Fensterort] {
        var orte: [Int: Fensterort] = [:]
        for (id, satz) in lage {
            for tisch in satz {
                for nummer in tisch.fenster {
                    orte[Int(nummer), default: .init()].schirme.insert(id)
                    if tisch.istVollbild { orte[Int(nummer)]?.vollbild = true }
                }
            }
        }
        return orte
    }

    /// Liegt die Fenstermitte auf einem Bildschirm seiner Schreibtische? Beim Wischen fahren alle Fenster des Schreibtischs über fremde
    /// Bereiche und Bildschirme (26.12.2026: Bildschirmfreigabe aus Bereich 1 stand deshalb mit Bereich 3 im Buch). Ohne Rahmen: ja.
    public static func istDaheim(mitte: CGPoint, schirme: Set<UInt32>, rahmen: [UInt32: CGRect]) -> Bool {
        schirme.contains { rahmen[$0]?.contains(mitte) ?? true }
    }

    /// Kein Vollbild und kein Fenster auf irgendeinem seiner Schreibtische. Ohne Auskunft (leere Liste) gilt er nicht als leer.
    public static func istLeer(_ satz: [Schreibtisch]?) -> Bool {
        satz.map { !$0.isEmpty && $0.allSatisfy { !$0.istVollbild && $0.fenster.isEmpty } } ?? false
    }

    private static func hatVollbild(_ satz: [Schreibtisch]?) -> Bool { satz?.contains(where: \.istVollbild) ?? false }
    private static func nummern(_ satz: [Schreibtisch]?) -> Set<UInt64> { Set((satz ?? []).map(\.id)) }
}
