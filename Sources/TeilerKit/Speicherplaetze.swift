// Speicherplaetze.swift — je Monitorset fünf Speicherplätze (plaene/ausbau-freie-aufteilung.md, Teil S).
// Reiner Typ über ein injizierbares UserDefaults (Muster: Gedaechtnis.swift; Tests mit eigener Suite).
//
// Schlüssel in UserDefaults:
//   speicherplaetze   Data (JSON): Wörterbuch Monitorset-Schlüssel (`Monitorset.schluessel`) → Liste von genau
//                     `Platz.anzahlJeSet` Einträgen, je ein `Platz` oder null (frei). Andere Sets bleiben beim Schreiben unberührt.
//                     Fehlt der Schlüssel oder ist er unlesbar, sind alle Plätze frei — nie ein Absturz.

import Foundation
import CoreGraphics

public struct Speicherplaetze: @unchecked Sendable {
    public enum Schluessel {
        public static let plaetze = "speicherplaetze"
    }

    public let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    /// Genau `Platz.anzahlJeSet` Einträge; freie, fehlende oder kaputte Plätze sind nil.
    public func plaetze(fuer set: Monitorset) -> [Platz?] {
        let liste = alle()[set.schluessel] ?? []
        return (0..<Platz.anzahlJeSet).map { $0 < liste.count ? liste[$0] : nil }
    }

    /// Überschreibt den Platz `index` (0 … 4) des Sets. Index außerhalb: nichts. Leeres Set: nichts.
    public func speichere(_ platz: Platz, an index: Int, fuer set: Monitorset) {
        schreibe(platz, an: index, fuer: set)
    }

    /// Macht den Platz `index` des Sets wieder frei. Index außerhalb: nichts.
    public func loesche(an index: Int, fuer set: Monitorset) {
        schreibe(nil, an: index, fuer: set)
    }

    /// Ein Platz aus dem, was gerade läuft: ein Eintrag je Monitor (Kennung, Lage, Form, Stufe). Monitor ohne Form = ungeteilt;
    /// ohne Stufe = „wie heute“.
    public static func platz(monitore: [Monitor], formen: [String: Teilform], stufen: [String: Stufe], zeit: Date) -> Platz {
        Platz(monitore: monitore.map {
            Platz.Eintrag(uuid: $0.uuid, rahmen: $0.rahmen, form: formen[$0.uuid], stufe: stufen[$0.uuid] ?? .wieHeute)
        }, zeit: zeit)
    }

    // MARK: Ablage

    private func schreibe(_ platz: Platz?, an index: Int, fuer set: Monitorset) {
        guard (0..<Platz.anzahlJeSet).contains(index), !set.uuids.isEmpty else { return }
        var alles = alle()
        var liste = plaetze(fuer: set)
        liste[index] = platz
        alles[set.schluessel] = liste
        guard let daten = try? JSONEncoder().encode(alles) else { return }
        defaults.set(daten, forKey: Schluessel.plaetze)
    }

    /// Alles Lesbare. Ein kaputter Platz zählt als frei, die übrigen Plätze und Sets bleiben erhalten; ganz unlesbare
    /// Daten ergeben ein leeres Wörterbuch.
    private func alle() -> [String: [Platz?]] {
        guard let daten = defaults.data(forKey: Schluessel.plaetze),
              let roh = try? JSONDecoder().decode([String: [Gelesen]].self, from: daten) else { return [:] }
        return roh.mapValues { $0.map(\.platz) }
    }

    /// Liest einen Platz, ohne bei einem kaputten Eintrag die ganze Liste zu verwerfen.
    private struct Gelesen: Decodable {
        let platz: Platz?
        init(from decoder: Decoder) throws {
            platz = try? decoder.singleValueContainer().decode(Platz.self)
        }
    }
}
