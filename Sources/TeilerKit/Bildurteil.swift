// Bildurteil — reine Rechnung: „Nimmt der eingebaute Bildschirm neue Bilder an?“
// Eingabe sind die Zähler-Deltas des Bildschirm-Bausteins DCP (IOReport) in einem Messfenster; gelesen werden sie
// vom Prüfer `bildpruefer`. Halter, App und Skripte werten seinen Ausgang über `Bildbefund.ausProzess` aus.
// Kein AppKit, keine Systemaufrufe.

import Foundation

/// Zähler-Deltas eines Messfensters (Gruppe DCP = eingebauter Bildschirm).
public struct Bildzaehler: Equatable, Sendable {
    public var swap: Int64?; public var scanout: Int64; public var updates: Int64   // swap nil = Kanal DCP/swap fehlt
    public init(swap: Int64?, scanout: Int64, updates: Int64) {
        self.swap = swap; self.scanout = scanout; self.updates = updates
    }
}

/// Urteil des Prüfers. Vertrag: Ausgang 0 + Zeile `LEBT…` · Ausgang 2 + Zeile `EINGEFROREN…` · alles andere UNBESTIMMT.
public enum Bildbefund: Equatable, Sendable {
    case lebt, eingefroren, unbestimmt(String)

    public var exitcode: Int32 {
        switch self {
        case .lebt: return 0
        case .eingefroren: return 2
        case .unbestimmt: return 3
        }
    }

    public var wort: String {
        switch self {
        case .lebt: return "LEBT"
        case .eingefroren: return "EINGEFROREN"
        case .unbestimmt: return "UNBESTIMMT"
        }
    }

    /// Befund aus einem beendeten Prüfer. `exitcode` nil = Signal, Frist oder nicht startbar.
    public static func ausProzess(exitcode: Int32?, zeile: String) -> Bildbefund {
        guard let code = exitcode else {
            return .unbestimmt("Pruefer ohne Ausgang (Signal, Frist oder nicht startbar), Zeile: \"\(zeile)\"")
        }
        if code == 0 && zeile.hasPrefix("LEBT") { return .lebt }
        if code == 2 && zeile.hasPrefix("EINGEFROREN") { return .eingefroren }
        return .unbestimmt("Pruefer-Ausgang \(code), Zeile: \"\(zeile)\"")
    }
}

/// Urteil über ein Messfenster — Reihenfolge wie im Prüfer seit dem 05.12.
public func bildurteil(_ z: Bildzaehler, bildwechselErzwungen: Bool) -> Bildbefund {
    guard let swap = z.swap else { return .unbestimmt("Kanal-DCP/swap-fehlt") }
    if swap > 0 { return .lebt }
    // Bericht des Bildschirm-Bausteins im Messfenster gar nicht aufgefrischt → Nullen sagen nichts.
    if z.updates == 0 { return .unbestimmt("DCP-Bericht nicht aufgefrischt") }
    if z.scanout == 0 { return .unbestimmt("Bildschirm aus oder Zaehler steht") }
    if !bildwechselErzwungen { return .unbestimmt("ohne Fenster: kein Bildwechsel erzwungen") }
    return .eingefroren
}

/// Urteil des Ersatzwegs ohne eingebauten Bildschirm (Deckel zu): Summe der swap-Deltas der externen Gruppen
/// DCPEXT0…3. Nie EINGEFROREN — ein externes Standbild ist an diesen Zählern nicht gemessen (Plan zuklappen 1.2 §2.4).
public func bildurteilExtern(_ swaps: [Int64?]) -> Bildbefund {
    let werte = swaps.compactMap { $0 }
    if werte.isEmpty { return .unbestimmt("Kanal-EXT/swap-fehlt") }
    if werte.reduce(0, +) > 0 { return .lebt }
    return .unbestimmt("extern: keine Uebernahme")
}

/// Ereignis des Standbild-Wächters im Fahrtenschreiber.
public enum Standereignis: Equatable, Sendable { case verdacht, wiederLebt }

/// Zählt Sekunden ohne Übernahme bei laufender Ausgabe. Wird nur in Sekunden gefüttert, in denen das Blinkfeld
/// des Schreibers auf einem aktiven eingebauten Bildschirm liegt.
public struct Standwaechter: Sendable {
    private let schwelle: Int
    private var nullen = 0
    private var verdachtLaeuft = false

    public init(schwelle: Int = 3) { self.schwelle = schwelle }

    public mutating func sekunde(_ z: Bildzaehler) -> Standereignis? {
        // Sekunde ohne Auffrischung des Berichts: sagt nichts, Zustand bleibt.
        if z.updates == 0 { return nil }
        if let swap = z.swap, swap == 0, z.scanout > 0 {
            nullen += 1
            if nullen >= schwelle && !verdachtLaeuft {
                verdachtLaeuft = true
                return .verdacht
            }
            return nil
        }
        if let swap = z.swap, swap > 0 {
            nullen = 0
            if verdachtLaeuft {
                verdachtLaeuft = false
                return .wiederLebt
            }
            return nil
        }
        // scanout == 0 oder swap == nil: Zähler 0, ein laufender Verdacht bleibt bestehen.
        nullen = 0
        return nil
    }
}
