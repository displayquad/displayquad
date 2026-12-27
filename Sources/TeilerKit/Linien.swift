// Linien.swift — die ziehbaren Linien einer Teilform und alle Züge an ihnen: frei, im Raster, mit den Pfeiltasten.
// Ob ein Zug geht, entscheidet immer die echte Rechnung (`roheBereichsmasse`), nie eine Schätzung.

import CoreGraphics

/// Eine ziehbare Linie: zwischen Spalte j und j + 1, oder in einer Spalte zwischen Bereich j und j + 1 (gezählt ab 0).
public enum Linie: Hashable, Sendable {
    case senkrecht(Int)
    case waagerecht(spalte: Int, Int)
}

extension Teilform {
    /// Rastpunkte ¼ ⅓ ½ ⅔ ¾.
    public static let raster = [3_000, 4_000, 6_000, 8_000, 9_000]

    /// Alle Linien: erst die senkrechten, dann Spalte für Spalte die waagerechten.
    public var linien: [Linie] {
        spalten.indices.dropLast().map { .senkrecht($0) }
            + spalten.indices.flatMap { i in spalten[i].hoehen.indices.dropLast().map { .waagerecht(spalte: i, $0) } }
    }

    /// Lage der Linie als Anteil (0 … `ganz`) von links bzw. oben; nil = diese Linie gibt es hier nicht.
    public func lage(_ l: Linie) -> Int? { anteile(l).map { a, j in a[...j].reduce(0, +) } }

    /// Dieselbe Form mit der Linie auf `lage`: Nur die zwei Nachbarn ändern sich. nil, wenn einer davon nichts übrig behielte.
    public func mit(_ l: Linie, lage: Int) -> Teilform? {
        guard case (var a, let j)? = anteile(l), let jetzt = self.lage(l) else { return nil }
        a[j] += lage - jetzt
        a[j + 1] -= lage - jetzt
        var neu = self
        switch l {
        case .senkrecht: for i in a.indices { neu.spalten[i].breite = a[i] }
        case .waagerecht(let i, _): neu.spalten[i].hoehen = a
        }
        return neu.istGueltig ? neu : nil
    }

    /// Die Anteile entlang der Achse der Linie und der Index des Nachbarn davor.
    private func anteile(_ l: Linie) -> ([Int], Int)? {
        switch l {
        case .senkrecht(let j):
            return j >= 0 && j < spalten.count - 1 ? (spalten.map(\.breite), j) : nil
        case .waagerecht(let i, let j):
            return spalten.indices.contains(i) && j >= 0 && j < spalten[i].hoehen.count - 1 ? (spalten[i].hoehen, j) : nil
        }
    }
}

/// Die Züge an EINEM Monitor bei EINER Stufe. Jeder Zug klemmt an den Mindestgrößen und liefert die Form unverändert, wenn nichts
/// passt oder es die Linie nicht gibt.
public struct Linienzug: Sendable {
    let monitor: Monitor
    let stufe: Stufe
    public init(monitor: Monitor, stufe: Stufe) { self.monitor = monitor; self.stufe = stufe }

    // MARK: Züge

    /// Frei: auf den Punkt genau nach `ziel` (Anteil 0…1). Eine waagerechte Linie fängt sich im Abstand `fang` (Anteil) auf der Höhe
    /// einer Linie der anderen Spalten; von mehreren nimmt sie die nächste zulässige.
    public func frei(_ f: Teilform, _ l: Linie, nach ziel: Double, fang: Double) -> Teilform {
        guard let r = spielraum(f, l) else { return f }
        let ganz = Double(Teilform.ganz)
        if fang > 0, case .waagerecht(let i, _) = l {
            let fremde = f.linien.compactMap { q -> Int? in
                if case .waagerecht(let s, _) = q, s != i { return f.lage(q) } else { return nil }
            }
            let nahe = nachAbstand(fremde, zu: ziel).filter { abs(Double($0) / ganz - ziel) <= fang }
            if let gefangen = nahe.lazy.compactMap({ f.mit(l, lage: $0) }).first(where: { passt($0, l) }) { return gefangen }
        }
        let p = min(r.upperBound, max(r.lowerBound, Int((max(-1, min(2, ziel)) * Double(laenge(l))).rounded())))
        if p == punkt(f, l) { return f }
        return [p, p - 1, p + 1, p - 2, p + 2].lazy.compactMap { auf($0, f, l) }.first ?? f     // Sperrbreite: knapp daneben
    }

    /// Raster: auf den nächsten zulässigen Rastpunkt.
    public func raster(_ f: Teilform, _ l: Linie, nach ziel: Double) -> Teilform {
        nachAbstand(Teilform.raster, zu: ziel).lazy.compactMap { f.mit(l, lage: $0) }.first { passt($0, l) } ?? f
    }

    /// Um `punkte` weiter (negativ = nach links bzw. oben), vom wirklichen Ort der Linie aus; über eine Sperrbreite hinweg.
    public func schritt(_ f: Teilform, _ l: Linie, _ punkte: Int) -> Teilform {
        guard punkte != 0, let r = spielraum(f, l) else { return f }
        let alt = punkt(f, l), richtung = punkte.signum(), p = min(r.upperBound, max(r.lowerBound, alt + punkte))
        return (0...8).lazy.map { p + $0 * richtung }.filter { ($0 - alt) * richtung > 0 }
            .compactMap { auf($0, f, l) }.first ?? f
    }

    /// Zum nächsten zulässigen Rastpunkt in dieser Richtung (> 0 = nach rechts bzw. unten).
    public func rasterschritt(_ f: Teilform, _ l: Linie, _ richtung: Int) -> Teilform {
        guard f.lage(l) != nil else { return f }
        let alt = punkt(f, l)
        return (richtung > 0 ? Teilform.raster : Teilform.raster.reversed()).lazy.compactMap { f.mit(l, lage: $0) }
            .first { passt($0, l) && (punkt($0, l) - alt) * richtung > 0 } ?? f
    }

    /// Wo die Linie wirklich liegt (nach Rundung und Ausweichen), in Punkten des Monitors; nil = diese Linie gibt es hier nicht.
    public func ort(_ f: Teilform, _ l: Linie) -> Int? { f.lage(l) == nil ? nil : punkt(f, l) }

    /// Gibt es im Raster bzw. frei eine andere Lage?
    public func beweglich(_ f: Teilform, _ l: Linie, raster nurRaster: Bool) -> Bool {
        nurRaster ? rasterschritt(f, l, 1) != f || rasterschritt(f, l, -1) != f : (spielraum(f, l)?.count ?? 0) > 1
    }

    // MARK: Rechnung

    /// Wie `ort`, ungeprüft: `l` muss es in `f` geben.
    private func punkt(_ f: Teilform, _ l: Linie) -> Int {
        let m = roheBereichsmasse(monitor: monitor, form: f, stufe: stufe)
        switch l {
        case .senkrecht(let j): return Int(m.kachelbreiten[...j].reduce(0, +))
        case .waagerecht(let i, let j): return Int(m.kachelhoehen[i][...j].reduce(0, +))
        }
    }

    /// Die Form, deren Linie wirklich auf Punkt `p` liegt; ein Rastwert geht vor (dieselbe Form wie im Raster). nil = geht nicht.
    func auf(_ p: Int, _ f: Teilform, _ l: Linie) -> Teilform? {
        let g = laenge(l), n = Teilform.ganz
        guard g > 0 else { return nil }
        let rastwerte = Teilform.raster.filter { abs($0 * g - p * n) <= 4 * n }     // Rundung und Ausweichen: höchstens 4 Punkte
        let anteil = (2 * p * n + g) / (2 * g)
        // Die Nachbarn: Ergibt `anteil` glatte Zwölftel, schiebt deren Rest-Punkt die Linie womöglich auf p + 1.
        return (rastwerte + [anteil, anteil - 1, anteil + 1]).lazy.compactMap { f.mit(l, lage: $0) }
            .first { punkt($0, l) == p && passt($0, l) }
    }

    /// Erreichbare Punkte bei dieser Stufe, am Rand mit der echten Rechnung nachgezogen; nil = keiner.
    func spielraum(_ f: Teilform, _ l: Linie) -> ClosedRange<Int>? {
        let g = laenge(l), n = Teilform.ganz
        guard g > 0, let jetzt = f.lage(l) else { return nil }
        let davor: Int, danach: Int, mindest: CGFloat
        switch l {
        case .senkrecht(let j):
            (davor, danach, mindest) = (f.spalten[j].breite, f.spalten[j + 1].breite, mindestbreite)
        case .waagerecht(let i, let j):
            (davor, danach, mindest) = (f.spalten[i].hoehen[j], f.spalten[i].hoehen[j + 1], mindesthoehe(faktor: monitor.faktor))
        }
        let kachel = Int((mindest * 9 / CGFloat(9 + stufe.rawValue)).rounded())     // Umkehrung von `Stufe.punkte`
        let von = (jetzt - davor) * g / n + kachel, bis = (jetzt + danach) * g / n - kachel
        guard let unten = (von - 3 ... von + 3).first(where: { auf($0, f, l) != nil }),
              let oben = (bis - 3 ... bis + 3).last(where: { auf($0, f, l) != nil }), unten <= oben else { return nil }
        return unten...oben
    }

    /// Sind die zwei Nachbarn der Linie groß genug?
    private func passt(_ f: Teilform, _ l: Linie) -> Bool {
        let m = roheBereichsmasse(monitor: monitor, form: f, stufe: stufe)
        switch l {
        case .senkrecht(let j): return min(m.breiten[j], m.breiten[j + 1]) >= mindestbreite
        case .waagerecht(let i, let j): return min(m.hoehen[i][j], m.hoehen[i][j + 1]) >= mindesthoehe(faktor: monitor.faktor)
        }
    }

    /// Länge der Achse, auf der die Linie wandert, in Punkten.
    private func laenge(_ l: Linie) -> Int {
        if case .senkrecht = l { return Int(monitor.rahmen.width) } else { return Int(monitor.rahmen.height) }
    }

    private func nachAbstand(_ lagen: [Int], zu ziel: Double) -> [Int] {
        let z = ziel * Double(Teilform.ganz)
        return lagen.sorted { abs(Double($0) - z) < abs(Double($1) - z) }
    }
}
