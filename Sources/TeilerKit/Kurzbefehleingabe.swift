// Kurzbefehleingabe.swift — welcher Eintrag trifft im Kurzbefehl „DisplayQuad“ welches Fenster? (plaene/ohne-warnseite.md, Baustein K)
// Der Kurzbefehl schlägt jedes sichtbare Fenster zuerst unter „x_y_b_h“ nach, nur ohne Treffer unter „x_y_b_h_Titel“.
// Reine Rechnung, kein Fensterzugriff. Die Schlüssel enthalten Fenstertitel: nie ins Protokoll.

import CoreGraphics
import Foundation

public enum Kurzbefehleingabe {
    /// Ein sichtbares Fenster aus der Fensterliste.
    public typealias Fenster = (rahmen: CGRect, titel: String)

    /// Neue Lage, dazu die Größe nur, wenn sie sich ändert: Beim Setzen derselben Größe rastet die Bildschirmfreigabe auf ihr
    /// Seitenverhältnis ein und wird kleiner (gemessen 24.12.2026).
    public struct Eintrag: Equatable, Sendable {
        public let x: Int, y: Int
        public let w: Int?, h: Int?

        /// Ganze Punkte: Ein Fenster mit Bruch im Rahmen fände der Kurzbefehl danach nur noch über den Titel. Lage gerundet, Größe
        /// abgerundet: So bleibt es in einer Nutzfläche mit ganzen Grenzen.
        public init(von: CGRect, nach: CGRect) {
            x = Int(nach.minX.rounded())
            y = Int(nach.minY.rounded())
            let b = nach.width.rounded(.down), t = nach.height.rounded(.down)
            let neueGroesse = abs(b - von.width) >= 1 || abs(t - von.height) >= 1
            w = neueGroesse ? Int(b) : nil
            h = neueGroesse ? Int(t) : nil
        }

        public var json: [String: Int] {
            var aus = ["x": x, "y": y]
            if let w, let h { aus["w"] = w; aus["h"] = h }
            return aus
        }
    }

    /// nil = Bruch im Rahmen: Kurzbefehle schreibt ihn in der Schreibweise des Landes („33,5“), dann gilt nur der Titel-Schlüssel.
    public static func lageSchluessel(_ r: CGRect) -> String? {
        let zahlen = [r.minX, r.minY, r.width, r.height]
        return zahlen.allSatisfy { $0 == $0.rounded() } ? zahlen.map { String(Int($0)) }.joined(separator: "_") : nil
    }

    /// Punkte werden zu Leerzeichen, im Kurzbefehl ebenso: Er liest einen Punkt im Schlüssel als Pfad.
    public static func titelSchluessel(_ f: Fenster, dezimalzeichen: String = Locale.current.decimalSeparator ?? ".") -> String {
        let lage = [f.rahmen.minX, f.rahmen.minY, f.rahmen.width, f.rahmen.height].map {
            $0 == $0.rounded() ? String(Int($0)) : String(Double($0)).replacingOccurrences(of: ".", with: dezimalzeichen)
        }
        return (lage + [f.titel]).joined(separator: "_").replacingOccurrences(of: ".", with: " ")
    }

    /// Einträge für einen Aufruf.
    /// - Parameters:
    ///   - liste: alle sichtbaren Fenster, auch solche ohne Ziel
    ///   - ziele: Stelle in `liste` → Ziel, auch für Fenster, die schon richtig stehen
    ///   - offen: die Stellen, die bewegt werden sollen
    /// Danach wird nachgespielt, was der Kurzbefehl mit JEDEM Fenster täte. Träfe ein Eintrag eines, das dort nicht hinsoll, fällt
    /// er weg: Lieber bleibt eines stehen.
    public static func eintraege(_ liste: [Fenster], ziele: [Int: CGRect], offen: Set<Int>) -> [String: Eintrag] {
        let soll = liste.enumerated().map { i, f in Eintrag(von: f.rahmen, nach: ziele[i] ?? f.rahmen) }
        var aus: [String: Eintrag] = [:], strittig = Set<String>()
        for i in offen {
            let allein = !liste.indices.contains { $0 != i && liste[$0].rahmen == liste[i].rahmen }
            let schluessel = (allein ? lageSchluessel(liste[i].rahmen) : nil) ?? titelSchluessel(liste[i])
            if let da = aus[schluessel], da != soll[i] { strittig.insert(schluessel) }
            aus[schluessel] = soll[i]
        }
        repeat {
            for schluessel in strittig { aus[schluessel] = nil }
            strittig = []
            for (i, f) in liste.enumerated() {
                let treffer = [lageSchluessel(f.rahmen), titelSchluessel(f)].compactMap { $0 }.first { aus[$0] != nil }
                if let treffer, aus[treffer] != soll[i] { strittig.insert(treffer) }
            }
        } while !strittig.isEmpty
        return aus
    }
}
