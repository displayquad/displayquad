// Zeigerregeln — reine Regeln: lässt eine Mausbewegung durch oder setzt den Zeiger zurück.
// (1) Zaun um den geparkten Monitor (gilt immer), (2) „Schwelle“ an den Kanten der Aufteilung.
// Wird bei JEDER Mausbewegung im Ereignis-Rückruf gerufen: keine Speicherzuteilung, kein Protokoll, keine Sperren —
// nur Rechnen mit Zahlen. Kein AppKit.

import CoreGraphics
import Foundation

public struct Zeigerregeln {
    public var schwelleAn: Bool            // G schaltet sie nach „Behalten“ an; der Zaun gilt immer

    // Feste Werte aus der Aufteilung (einmal im init gelesen, danach nur noch Zahlen)
    private let kanten: [Kante]
    private let parks: [CGRect]          // Zaun: alle geparkten Monitore (Teil B: mehrere)
    private let erlaubt: [CGRect]        // wohin der Zaun der Handbewegung folgen darf: Bereiche und ungeteilte Bildschirme
    private let mitteBereich1: CGPoint
    private let einstellung: SchwellenEinstellung

    // Zustand der Schwelle: angesammelter Schub an GENAU einer Kante in genau einer Richtung
    private var schub: CGFloat = 0
    private var schubKante: Int = -1       // Index in `kanten`, -1 = keiner
    private var schubAbwaerts: Bool = true
    private var letzterSchub: TimeInterval = 0

    public init(aufteilung: Aufteilung, einstellung: SchwellenEinstellung, erlaubt: [CGRect] = []) {
        self.kanten = aufteilung.kanten
        self.parks = [aufteilung.parkRahmen]
        self.erlaubt = erlaubt
        self.einstellung = einstellung
        let r = aufteilung.bereiche.first?.rahmen ?? aufteilung.block
        self.mitteBereich1 = CGPoint(x: r.midX, y: r.midY)
        self.schwelleAn = false
    }

    /// Teil B (mehrere Monitore): Zaun um alle Parkplätze, ohne Schwellen-Kanten. `rueckfall` = Mitte von Bereich 1
    /// (gibt der Aufrufer mit) — dorthin, wenn die Bewegung schon in einem Park beginnt.
    public init(parks: [CGRect], rueckfall: CGPoint, einstellung: SchwellenEinstellung, erlaubt: [CGRect] = []) {
        self.kanten = []
        self.parks = parks
        self.erlaubt = erlaubt
        self.einstellung = einstellung
        self.mitteBereich1 = rueckfall
        self.schwelleAn = false
    }

    /// `vorher` = zuletzt durchgelassene oder gesetzte Stelle; `zeit` = `ProcessInfo.systemUptime`.
    /// `bewegung` = Handbewegung des Ereignisses (Punkte); nur der Zaun wertet sie aus, der Takt gibt keine mit.
    public mutating func pruefe(vorher: CGPoint, nachher: CGPoint, zeit: TimeInterval,
                                bewegung: CGVector = .zero) -> ZeigerEntscheid {
        // (1) Zaun zuerst — wirkt auch bei ausgeschalteter Schwelle.
        if imPark(nachher) {
            if imPark(vorher) { return .setzen(mitteBereich1) }
            // Der Handbewegung ab der letzten gültigen Stelle folgen, wenn sie auf einen Bildschirm führt. Sonst säße der
            // Zeiger in der Ecke fest, falls die Ereignislage trotz Zurücksetzen im Park bleibt (Vermutung, 22.12.2026).
            let ziel = CGPoint(x: vorher.x + bewegung.dx, y: vorher.y + bewegung.dy)
            return .setzen(istErlaubt(ziel) && !imPark(ziel) ? ziel : vorher)
        }

        // (2) Schwelle
        guard schwelleAn, einstellung.aktiv else { return .lassen }

        // Länger als `ruhe` kein Schub → zählt wieder von 0.
        if schub > 0, zeit - letzterSchub > einstellung.ruhe { zuruecksetzen() }

        // „Weg“: Bewegung von der Kante fort (abwärts gehalten: nachher.y < vorher.y; aufwärts gehalten umgekehrt).
        // Seitwärts ändert den Schub nicht.
        if schub > 0 {
            if schubAbwaerts ? (nachher.y < vorher.y) : (nachher.y > vorher.y) {
                zuruecksetzen()
                return .lassen
            }
        }

        let dy = nachher.y - vorher.y
        if dy == 0 { return .lassen }

        // Die erste überquerte Kante in Bewegungsrichtung suchen (`kanten` ist nach y sortiert).
        var treffer = -1
        let abwaerts = dy > 0
        if abwaerts {
            var i = 0
            while i < kanten.count {
                let k = kanten[i]
                if vorher.y < k.y && k.y <= nachher.y && liegtImBereich(k, vorher: vorher, nachher: nachher) { treffer = i; break }
                i += 1
            }
        } else {
            var i = kanten.count - 1
            while i >= 0 {
                let k = kanten[i]
                if !k.nurAbwaerts && vorher.y >= k.y && k.y > nachher.y && liegtImBereich(k, vorher: vorher, nachher: nachher) { treffer = i; break }
                i -= 1
            }
        }
        if treffer < 0 { return .lassen }

        let k = kanten[treffer]
        // Schub gilt je Kante und Richtung; Wechsel → 0.
        if treffer != schubKante || abwaerts != schubAbwaerts { schub = 0 }
        schubKante = treffer
        schubAbwaerts = abwaerts
        letzterSchub = zeit
        schub += abwaerts ? (nachher.y - (k.y - 1)) : (k.y - nachher.y)

        if schub < einstellung.weg {
            let xh = min(max(nachher.x, k.xVon), k.xBis - 1)
            return .setzen(CGPoint(x: xh, y: abwaerts ? k.y - 1 : k.y))
        }
        zuruecksetzen()
        return .lassen
    }

    // Schnittpunkt der Bewegung mit der Kante liegt in [xVon, xBis)?
    @inline(__always)
    private func liegtImBereich(_ k: Kante, vorher: CGPoint, nachher: CGPoint) -> Bool {
        let xs = vorher.x + (nachher.x - vorher.x) * (k.y - vorher.y) / (nachher.y - vorher.y)
        return xs >= k.xVon && xs < k.xBis
    }

    // Liegt p in irgendeinem Park? (Schleife über das feste Feld — keine Speicherzuteilung.)
    @inline(__always)
    private func imPark(_ p: CGPoint) -> Bool {
        var i = 0
        while i < parks.count {
            if parks[i].contains(p) { return true }
            i += 1
        }
        return false
    }

    // Liegt p in irgendeinem erlaubten Rahmen? (ebenso ohne Speicherzuteilung)
    @inline(__always)
    private func istErlaubt(_ p: CGPoint) -> Bool {
        var i = 0
        while i < erlaubt.count {
            if erlaubt[i].contains(p) { return true }
            i += 1
        }
        return false
    }

    @inline(__always)
    private mutating func zuruecksetzen() {
        schub = 0
        schubKante = -1
    }
}
