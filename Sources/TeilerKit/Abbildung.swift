// Abbildung zwischen „alter“ Welt (vor der Umstellung) und „neuer“ Welt (während der Teilung).
// Reine Rechnung, kein AppKit. Alle Rahmen sind halboffen (CGRect.contains).

import CoreGraphics
import Foundation

public struct Abbildung: Sendable {
    private let a: Aufteilung

    public init(_ a: Aufteilung) { self.a = a }

    /// Alte Welt → neue Welt.
    /// Punkt im geteilten Monitor: in die Kachel, die ihn enthält, dann auf den Bereich dieser Kachel (skaliert).
    /// Punkt im alten Rahmen eines anderen Bildschirms: um dessen Verschiebung versetzt. Sonst unverändert.
    public func neueWelt(_ alt: CGPoint) -> CGPoint {
        let r = a.monitor.rahmen
        if r.contains(alt) {
            let rel = CGPoint(x: alt.x - r.minX, y: alt.y - r.minY)
            if let b = a.bereiche.first(where: { $0.kachel.contains(rel) }) {
                let k = b.kachel
                return CGPoint(x: b.rahmen.minX + (rel.x - k.minX) * (b.rahmen.width / k.width),
                               y: b.rahmen.minY + (rel.y - k.minY) * (b.rahmen.height / k.height))
            }
        }
        if let n = a.andere.first(where: { $0.vorher.contains(alt) }) {
            return CGPoint(x: alt.x + (n.ursprung.x - n.vorher.minX), y: alt.y + (n.ursprung.y - n.vorher.minY))
        }
        return alt
    }

    /// Stelle in einem Bereich (neue Welt) → Punkte relativ zum Monitor-Ursprung; außerhalb aller Bereiche nil.
    public func aufMonitor(_ neu: CGPoint) -> CGPoint? {
        guard let b = a.bereiche.first(where: { $0.rahmen.contains(neu) }) else { return nil }
        return CGPoint(x: b.kachel.minX + (neu.x - b.rahmen.minX) * (b.kachel.width / b.rahmen.width),
                       y: b.kachel.minY + (neu.y - b.rahmen.minY) * (b.kachel.height / b.rahmen.height))
    }

    /// kachel.size ÷ rahmen.size von Bereich 1; (1, 1) bei „wie heute“ (und ohne Bereiche).
    public var massstab: CGSize {
        guard let b = a.bereiche.first, b.rahmen.width > 0, b.rahmen.height > 0 else { return CGSize(width: 1, height: 1) }
        return CGSize(width: b.kachel.width / b.rahmen.width, height: b.kachel.height / b.rahmen.height)
    }

    /// Fenster vom Monitor (alte Welt) in den Block: Mittelpunkt über `neueWelt`, Größe bleibt.
    public func fensterNeu(_ alt: CGRect) -> CGRect {
        let m = neueWelt(CGPoint(x: alt.midX, y: alt.midY))
        return CGRect(x: m.x - alt.width / 2, y: m.y - alt.height / 2, width: alt.width, height: alt.height)
    }

    /// Fenster aus dem Block auf den geparkten Monitor: Mittelpunkt über `aufMonitor` + `parkRahmen.origin`,
    /// Größe bleibt, danach auf die Nutzfläche (den Park-Rahmen) gezogen. Mittelpunkt nicht im Block → nil.
    public func fensterAufPark(_ neu: CGRect) -> CGRect? {
        guard let m = aufMonitor(CGPoint(x: neu.midX, y: neu.midY)) else { return nil }
        let p = a.parkRahmen.origin
        let roh = CGRect(x: p.x + m.x - neu.width / 2, y: p.y + m.y - neu.height / 2, width: neu.width, height: neu.height)
        return zielRahmen(fenster: roh, nutzflaechen: [a.parkRahmen])
    }

    /// Startrahmen (alte Welt, auf dem Monitor) → dieselbe Stelle auf dem geparkten Monitor; Größe bleibt.
    public func startAufPark(_ alt: CGRect) -> CGRect {
        let r = a.monitor.rahmen.origin, p = a.parkRahmen.origin
        return CGRect(x: alt.minX - r.x + p.x, y: alt.minY - r.y + p.y, width: alt.width, height: alt.height)
    }
}

extension Gesamtaufteilung {
    /// Alte Welt → neue Welt über alle Monitore: Punkt im alten Rahmen eines geteilten Monitors → `Abbildung(teil).neueWelt`,
    /// im alten Rahmen eines ungeteilten → um dessen Versatz verschoben, sonst unverändert.
    public func neueWelt(_ alt: CGPoint) -> CGPoint {
        if let teil = teile.first(where: { $0.monitor.rahmen.contains(alt) }) {
            return Abbildung(teil).neueWelt(alt)
        }
        if let n = ungeteilte.first(where: { $0.vorher.contains(alt) }) {
            return CGPoint(x: alt.x + (n.ursprung.x - n.vorher.minX), y: alt.y + (n.ursprung.y - n.vorher.minY))
        }
        return alt
    }

    /// Fenster in der neuen Welt → Monitor, Bereich und Stelle fürs Fensterbuch; auf keinem Bereich nil.
    public func buchplatz(fenster: CGRect) -> (monitor: String, bereich: Int, kachelpunkt: CGPoint)? {
        for teil in teile {
            if let (bereich, punkt) = Abbildung(teil).buchpunkt(fenster: fenster) { return (teil.monitor.uuid, bereich, punkt) }
        }
        return nil
    }

    /// Geteilter Monitor (ID) → Bereich, in dem laut Buch sein Vollbild lag. Mehrere: das zuletzt sichtbare (beim Umzug kommen alle in
    /// denselben Bereich).
    public func vollbildbereiche(_ eintraege: [Bucheintrag]) -> [UInt32: Int] {
        var aus: [UInt32: Int] = [:]
        for teil in teile {
            let hier = eintraege.filter { $0.wert.vollbild && $0.wert.monitor == teil.monitor.uuid }.compactMap { e in
                Abbildung(teil).zielInBereich(kachelpunkt: e.wert.kachelpunkt, groesse: e.wert.groesse).map { (zeit: e.wert.zeit, bereich: $0.bereich) }
            }
            aus[teil.monitor.id] = hier.min { ($1.zeit, $0.bereich) < ($0.zeit, $1.bereich) }?.bereich
        }
        return aus
    }

    /// Jedes Vollbild aus dem Buch, dessen Monitor geteilt wird, mit seinem Bereich.
    public func vollbildwuensche(_ eintraege: [Bucheintrag]) -> [Halterplan.Vollbild] {
        eintraege.compactMap { e in
            guard e.wert.vollbild, let teil = teile.first(where: { $0.monitor.uuid == e.wert.monitor }),
                  let ziel = Abbildung(teil).zielInBereich(kachelpunkt: e.wert.kachelpunkt, groesse: e.wert.groesse),
                  let fenster = UInt32(exactly: e.nummer) else { return nil }
            return Halterplan.Vollbild(fenster: fenster, bereich: ziel.bereich, vorn: e.vorn)
        }
    }
}

extension Abbildung {
    /// Fenster, das versehentlich auf dem Parkplatz liegt (neue Welt), → Nummer des Bereichs und Rahmen dort (neue Welt).
    /// Mittelpunkt relativ zum Park-Ursprung → Kachel, die ihn enthält → auf deren Bereich skaliert; Größe bleibt.
    /// Mittelpunkt nicht im Park oder in keiner Kachel → nil. Kein `zielRahmen` — die Nutzfläche kennt der Aufrufer.
    public func fensterAusPark(_ fenster: CGRect) -> (nummer: Int, rahmen: CGRect)? {
        let m = CGPoint(x: fenster.midX, y: fenster.midY)
        let p = a.parkRahmen
        guard p.contains(m) else { return nil }
        let rel = CGPoint(x: m.x - p.minX, y: m.y - p.minY)
        guard let b = a.bereiche.first(where: { $0.kachel.contains(rel) }) else { return nil }
        let n = CGPoint(x: b.rahmen.minX + (rel.x - b.kachel.minX) * (b.rahmen.width / b.kachel.width),
                        y: b.rahmen.minY + (rel.y - b.kachel.minY) * (b.rahmen.height / b.kachel.height))
        return (b.nummer, CGRect(x: n.x - fenster.width / 2, y: n.y - fenster.height / 2,
                                 width: fenster.width, height: fenster.height))
    }

    /// Fenstermitte in der neuen Welt → Bereich und Punkt relativ zum Monitor-Ursprung.
    public func buchpunkt(fenster: CGRect) -> (bereich: Int, kachelpunkt: CGPoint)? {
        let mitte = CGPoint(x: fenster.midX, y: fenster.midY)
        guard let b = a.bereiche.first(where: { $0.rahmen.contains(mitte) }),
              let kachelpunkt = aufMonitor(mitte) else { return nil }
        return (b.nummer, kachelpunkt)
    }

    /// Kachelpunkt → Bereich an dieser Stelle und roher Fensterrahmen in der neuen Welt.
    public func zielInBereich(kachelpunkt: CGPoint, groesse: CGSize) -> (bereich: Int, rahmen: CGRect)? {
        guard let b = a.bereiche.first(where: { $0.kachel.contains(kachelpunkt) }) else { return nil }
        let k = b.kachel
        let x = b.rahmen.minX + (kachelpunkt.x - k.minX) * (b.rahmen.width / k.width)
        let y = b.rahmen.minY + (kachelpunkt.y - k.minY) * (b.rahmen.height / k.height)
        return (b.nummer, CGRect(x: x - groesse.width / 2, y: y - groesse.height / 2,
                                 width: groesse.width, height: groesse.height))
    }

    /// Kachelpunkt → Fensterrahmen im sichtbaren Teil der Kachel auf dem wieder ungeteilten Monitor.
    public func zielAufMonitor(kachelpunkt: CGPoint, groesse: CGSize, bereich: Int,
                               monitorUrsprung: CGPoint, sichtbar: CGRect) -> CGRect {
        let roh = CGRect(x: monitorUrsprung.x + kachelpunkt.x - groesse.width / 2,
                         y: monitorUrsprung.y + kachelpunkt.y - groesse.height / 2,
                         width: groesse.width, height: groesse.height)
        var flaeche = sichtbar
        if let b = a.bereiche.first(where: { $0.nummer == bereich }) {
            let schnitt = b.kachel.offsetBy(dx: monitorUrsprung.x, dy: monitorUrsprung.y).intersection(sichtbar)
            if !schnitt.isNull, !schnitt.isEmpty {
                flaeche = schnitt
            }
        }
        return zielRahmen(fenster: roh, nutzflaechen: [flaeche])
    }
}
