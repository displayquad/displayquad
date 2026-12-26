// Lage-Datei für die Halterprobe (plaene/ohne-warnseite.md §5): `plane --lagen` schreibt sie, der Treiber-Befehl
// `lage <Datei>` liest sie. Bereiche stehen nach Nummer darin (ihre Bildschirm-IDs kennt erst der laufende Halter),
// echte Bildschirme nach ID.

import CoreGraphics
import Foundation
import TeilerKit

struct Lagedatei: Codable {
    /// Genau eines von `bereich` und `id` ist gesetzt.
    struct Ziel: Codable {
        var bereich: Int?
        var id: UInt32?
        var ursprung: CGPoint
        var groesse: CGSize
    }
    /// Gilt, wenn beim Befehl dieser Bildschirm Hauptbildschirm ist (`hauptBereich` oder `hauptID`).
    struct Eintrag: Codable {
        var hauptBereich: Int?
        var hauptID: UInt32?
        var soll: [Ziel]
        var rueckweg: [Halterplan.Lage]
    }
    var lagen: [Eintrag]

    static func ziele(_ g: Gesamtaufteilung) -> [Ziel] {
        g.teile.flatMap(\.bereiche).map { Ziel(bereich: $0.nummer, ursprung: $0.rahmen.origin, groesse: $0.rahmen.size) }
            + g.ungeteilte.map { Ziel(id: $0.id, ursprung: $0.ursprung, groesse: $0.vorher.size) }
            + g.teile.map { Ziel(id: $0.monitor.id, ursprung: $0.parkRahmen.origin, groesse: $0.monitor.rahmen.size) }
    }

    /// Dieselbe Lage, egal wer gerade Hauptbildschirm ist.
    static func ueberall(_ g: Gesamtaufteilung, rueckweg: [Halterplan.Lage]) -> Lagedatei {
        let soll = ziele(g)
        return Lagedatei(lagen: soll.map { Eintrag(hauptBereich: $0.bereich, hauptID: $0.id, soll: soll, rueckweg: rueckweg) })
    }

    /// „MacBook fehlt“: ohne den eingebauten Bildschirm gerechnet, je Bereich als Hauptbildschirm eine Lage.
    static func ohne(_ fehlt: UInt32, monitore: [Monitor], wahl: [Teilwahl], park: Parkwahl,
                     rueckweg: [Halterplan.Lage]) throws -> Lagedatei {
        let rest = restlage(rueckweg: rueckweg, vorhandene: Set(monitore.map(\.id)).subtracting([fehlt]))
        let uebrige = monitore.compactMap { m -> Monitor? in
            guard let lage = rest.first(where: { $0.id == m.id }) else { return nil }
            var neu = m
            neu.rahmen.origin = lage.ursprung
            neu.istHaupt = lage.ursprung == .zero
            return neu
        }
        let g = try berechneGesamtaufteilung(monitore: uebrige, wahl: wahl, park: park)
        return Lagedatei(lagen: g.teile.flatMap(\.bereiche).map { bereich in
            Eintrag(hauptBereich: bereich.nummer, soll: ziele(g.mitHauptbereich(bereich.nummer)), rueckweg: rest)
        })
    }
}
