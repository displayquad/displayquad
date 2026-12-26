// Vollbildplatz.swift — reine Rechnung: Wohin gehört jedes Vollbild beim Teilen und beim Beenden, und wohin muss es dafür vor der
// Umstellung gehängt werden (plaene/vollbild-platz-stufe1.md). Gehängt wird im Halter.

import CoreGraphics

extension Schreibtische {

    /// Platz eines Vollbilds aus dem Fensterbuch, aufgelöst auf die Bildschirm-ID des Bereichs.
    public struct Wunsch: Equatable, Sendable {
        public var bereich: UInt32
        public var vorn: Bool          // war zuletzt zu sehen
        public init(bereich: UInt32, vorn: Bool) { self.bereich = bereich; self.vorn = vorn }
    }

    /// Ein Handgriff vor der Umstellung: den Schreibtisch von `liegt` nach `muss` hängen, damit er danach auf `soll` liegt.
    public struct Griff: Equatable, Sendable {
        public var schreibtisch: UInt64
        public var liegt: UInt32
        public var muss: UInt32
        public var soll: UInt32
        public var zeigen: Bool
        public init(schreibtisch: UInt64, liegt: UInt32, muss: UInt32, soll: UInt32, zeigen: Bool) {
            self.schreibtisch = schreibtisch; self.liegt = liegt; self.muss = muss; self.soll = soll; self.zeigen = zeigen
        }
    }

    /// Wo ein Schreibtisch VOR der Umstellung liegen muss, damit er danach auf `soll` liegt: Wechselt die Hauptrolle von `jetzt` nach
    /// `dann`, tauschen die beiden ihren ganzen Satz. Ihre eigene Umkehrung, also gilt sie auch für „wohin gerät er von hier aus“.
    public static func vorort(_ soll: UInt32, jetzt: UInt32, dann: UInt32) -> UInt32 {
        soll == jetzt ? dann : soll == dann ? jetzt : soll
    }

    /// Soll-Bereich je Vollbild und die, die danach zu sehen sein sollen (je Platz höchstens eines).
    /// - Parameters:
    ///   - wuensche: Fensternummer → Platz aus dem Buch; nur Bereiche, die es gibt
    ///   - jetzt, dann: Hauptbildschirm vor und nach der Umstellung
    public static func plaetzeBeimTeilen(_ lage: Schreibtischlage, teile: [Teil], wuensche: [UInt32: Wunsch], jetzt: UInt32, dann: UInt32,
                                         rahmen: [UInt32: CGRect]) -> (soll: [UInt64: UInt32], vorn: Set<UInt64>) {
        let bereiche = Set(teile.flatMap(\.bereiche))
        var soll: [UInt64: UInt32] = [:]
        var anwaerter: [UInt32: [(id: UInt64, imBuchVorn: Bool, sichtbar: Bool)]] = [:]      // Platz → wer dort zu sehen sein könnte
        for (id, satz) in lage {
            let nachher = vorort(id, jetzt: jetzt, dann: dann)
            for s in satz where s.istVollbild {
                let ausBuch = s.inhaber.compactMap { wuensche[$0] }
                let wunsch = ausBuch.first(where: \.vorn) ?? ausBuch.first
                if let wunsch {
                    soll[s.id] = wunsch.bereich
                } else if bereiche.contains(id), id != jetzt {        // macOS hat es schon heimgeholt
                    soll[s.id] = id
                } else if let teil = teile.first(where: { $0.monitor == nachher }) {      // sonst läge es auf dem geparkten Monitor
                    soll[s.id] = leererBereich(teil, lage: lage, rahmen: rahmen, bevorzugt: nil, ausser: [jetzt, dann]) ?? teil.hauptBereich
                }
                let imBuchVorn = wunsch?.vorn ?? false
                if imBuchVorn || s.istSichtbar { anwaerter[soll[s.id] ?? nachher, default: []].append((s.id, imBuchVorn, s.istSichtbar)) }
            }
        }
        // Das Buch geht vor, dann das jetzt sichtbare, dann die kleinere Nummer.
        let vorn = anwaerter.values.compactMap { alle in
            alle.min { a, b in
                if a.imBuchVorn != b.imBuchVorn { return a.imBuchVorn }
                if a.sichtbar != b.sichtbar { return a.sichtbar }
                return a.id < b.id
            }?.id
        }
        return (soll, Set(vorn))
    }

    /// Jedes Vollbild auf den Monitor, zu dem sein Bereich gehört; auf einem echten Bildschirm bleibt es. Fehlt der Monitor: kein Soll.
    public static func plaetzeBeimBeenden(_ lage: Schreibtischlage, monitorVon: [UInt32: UInt32]) -> [UInt64: UInt32] {
        var soll: [UInt64: UInt32] = [:]
        for (id, satz) in lage {
            let monitor = monitorVon[id] ?? id
            guard lage[monitor] != nil else { continue }
            for s in satz where s.istVollbild { soll[s.id] = monitor }
        }
        return soll
    }

    /// Was vor der Umstellung zu tun ist. Gezeigt wird nur auf einem Bildschirm, den sie bewegt: Nur dort räumt sie den alten
    /// Schreibtisch weg, sonst bliebe er darüber stehen. Von hinten nach vorn, weil Umgehängtes am Ziel jeweils vorn einsortiert wird.
    /// - Parameter bewegt: Bildschirme, deren Rahmen die Umstellung ändert (heutige IDs, auch Bereiche)
    public static func griffe(_ lage: Schreibtischlage, soll: [UInt64: UInt32], vorn: Set<UInt64>, jetzt: UInt32, dann: UInt32,
                              bewegt: Set<UInt32>) -> [Griff] {
        lage.sorted { $0.key > $1.key }.flatMap { id, satz in
            satz.reversed().compactMap { s -> Griff? in
                guard let ziel = soll[s.id] else { return nil }
                let muss = vorort(ziel, jetzt: jetzt, dann: dann)
                let zeigen = vorn.contains(s.id) && bewegt.contains(muss) && !(id == muss && s.istSichtbar)
                guard muss != id || zeigen else { return nil }
                return Griff(schreibtisch: s.id, liegt: id, muss: muss, soll: ziel, zeigen: zeigen)
            }
        }
    }
}
