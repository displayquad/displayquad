// Bildschirm-Anordnung messen, umstellen und prüfen — Schritt 0b1. Ohne AppKit.
// Koordinaten: CoreGraphics-Weltkoordinaten in Punkten. Warten immer über CFRunLoopRunInMode (nicht usleep),
// damit die Meldungen von CoreGraphics ankommen.

import ColorSync      // CGDisplayCreateUUIDFromDisplayID
import CoreGraphics
import Foundation
import TeilerKit

public enum AnordnungsFehler: Error, Equatable, CustomStringConvertible {
    case ungueltigerUrsprung(id: CGDirectDisplayID, ursprung: CGPoint)
    case beginnFehlgeschlagen(Int32)
    case modusFehlgeschlagen(id: CGDirectDisplayID, fehler: Int32)
    case ursprungFehlgeschlagen(id: CGDirectDisplayID, fehler: Int32)
    case spiegelnFehlgeschlagen(id: CGDirectDisplayID, fehler: Int32)
    case abschlussFehlgeschlagen(Int32)

    public var description: String {
        switch self {
        case .ungueltigerUrsprung(let id, let p):
            return "Ursprung für Bildschirm \(id) nicht ganzzahlig oder außerhalb des Bereichs: \(p)"
        case .beginnFehlgeschlagen(let f):
            return "CGBeginDisplayConfiguration: Fehler \(f)"
        case .modusFehlgeschlagen(let id, let f):
            return "CGConfigureDisplayWithDisplayMode (Bildschirm \(id)): Fehler \(f)"
        case .ursprungFehlgeschlagen(let id, let f):
            return "CGConfigureDisplayOrigin (Bildschirm \(id)): Fehler \(f)"
        case .spiegelnFehlgeschlagen(let id, let f):
            return "CGConfigureDisplayMirrorOfDisplay (Bildschirm \(id)): Fehler \(f)"
        case .abschlussFehlgeschlagen(let f):
            return "CGCompleteDisplayConfiguration: Fehler \(f)"
        }
    }
}

public enum Anordnung {

    // MARK: - Messen

    /// Aktive Bildschirme (CGGetActiveDisplayList) in der Reihenfolge von CoreGraphics; name = "" (kein AppKit).
    /// Bei einem CG-Fehler: leere Liste (und Protokoll).
    public static func messen() -> [Monitor] {
        guard let ids = aktiveIDs() else { return [] }
        return ids.map { id in
            let modus = CGDisplayCopyDisplayMode(id)
            var faktor = 0                   // ohne lesbaren Modus: 0 → die Aufteilung lehnt ab (unbekannterFaktor)
            var bildrate = 60.0
            if let modus, modus.width > 0 {
                faktor = Int((Double(modus.pixelWidth) / Double(modus.width)).rounded())
                let rate = modus.refreshRate
                bildrate = rate > 0 ? rate : 60
            }
            return Monitor(id: id, uuid: uuidText(id), name: "", rahmen: CGDisplayBounds(id).integral, faktor: faktor,
                           istHaupt: CGDisplayIsMain(id) != 0, istEingebaut: CGDisplayIsBuiltin(id) != 0,
                           istGespiegelt: CGDisplayIsInMirrorSet(id) != 0, bildrate: bildrate)
        }
    }

    /// Wartet, bis alle `ids` in der Liste der aktiven Bildschirme stehen. true = erreicht. `warte`: wie bei `warteWeg`.
    public static func warteAktiv(_ ids: [CGDirectDisplayID], hoechstens: TimeInterval = 4,
                                  warte: ((TimeInterval) -> Void)? = nil) -> Bool {
        let gesucht = Set(ids)
        let frist = ProcessInfo.processInfo.systemUptime + hoechstens
        while true {
            if let aktiv = aktiveIDs(), gesucht.isSubset(of: Set(aktiv)) { return true }
            if ProcessInfo.processInfo.systemUptime >= frist { return false }
            if let warte { warte(0.1) } else { warteKurz() }
        }
    }

    /// Ergebnis von `warteWeg`: der Stand bei der letzten Abfrage.
    public enum Wegergebnis: Equatable, Sendable, CustomStringConvertible {
        case weg                          // keine der IDs steht mehr in der (nicht leeren) Liste der aktiven Bildschirme
        case nochDa([CGDirectDisplayID])  // Frist um, diese sind noch aktiv
        case abfrageFehlgeschlagen        // CGGetActiveDisplayList meldete einen Fehler
        case listeLeer                    // die aktive Liste war leer (alle schlafen) — gilt NIE als „verschwunden“

        public var description: String {
            switch self {
            case .weg: return "weg"
            case .nochDa(let ids): return "noch da: \(ids)"
            case .abfrageFehlgeschlagen: return "aktive Bildschirme nicht lesbar"
            case .listeLeer: return "aktive Liste leer"
            }
        }
    }

    /// Wartet MIT Ereignisschleife, bis alle `ids` aus der Liste der aktiven Bildschirme verschwunden sind. Abfragefehler und
    /// leere Liste sagen nichts über sie aus: weiter warten bis zur Frist.
    /// `warte`: wie lange der Aufrufer je Schritt warten soll (Teil Z4: der Halter reicht seine AppKit-Pumpe hinein; TeilerSystem
    /// bleibt ohne AppKit). nil = `warteKurz()` wie bisher, sonst `warte(0.1)` je Schritt.
    public static func warteWeg(_ ids: Set<CGDirectDisplayID>, hoechstens: TimeInterval,
                                warte: ((TimeInterval) -> Void)? = nil) -> Wegergebnis {
        let frist = ProcessInfo.processInfo.systemUptime + hoechstens
        while true {
            let stand: Wegergebnis
            if let aktiv = aktiveIDs() {
                let da = aktiv.filter(ids.contains)
                stand = aktiv.isEmpty ? .listeLeer : da.isEmpty ? .weg : .nochDa(da)
            } else {
                stand = .abfrageFehlgeschlagen
            }
            if stand == .weg || ProcessInfo.processInfo.systemUptime >= frist { return stand }
            if let warte { warte(0.1) } else { warteKurz() }
        }
    }

    /// Pause mit laufender Ereignisschleife (in 0,1-s-Stücken), bis `sekunden` um sind — so lief die Probe zum Abbau einzeln.
    /// `warte`: wie bei `warteWeg` (nil = `warteKurz()`, sonst `warte(0.1)` je Schritt; Teil Z4).
    public static func pause(_ sekunden: TimeInterval, warte: ((TimeInterval) -> Void)? = nil) {
        let frist = ProcessInfo.processInfo.systemUptime + max(0, sekunden)
        while ProcessInfo.processInfo.systemUptime < frist { if let warte { warte(0.1) } else { warteKurz() } }
    }

    /// Sucht den Modus mit genau `punkte` (Breite/Höhe) und `pixel` (PixelWidth/PixelHeight).
    /// Modusliste mit kCGDisplayShowDuplicateLowResolutionModes; wiederholt, bis die Liste nicht leer ist
    /// und der Modus darin steht — höchstens `hoechstens` Sekunden. Nicht gefunden: nil.
    public static func retinaModus(_ id: CGDirectDisplayID, punkte: CGSize, pixel: CGSize,
                                   hoechstens: TimeInterval = 2) -> CGDisplayMode? {
        let frist = ProcessInfo.processInfo.systemUptime + hoechstens
        while true {
            let passend = alleModi(id).filter {
                CGFloat($0.width) == punkte.width && CGFloat($0.height) == punkte.height
                    && CGFloat($0.pixelWidth) == pixel.width && CGFloat($0.pixelHeight) == pixel.height
            }
            if let modus = passend.first(where: { $0.isUsableForDesktopGUI() }) ?? passend.first { return modus }
            if ProcessInfo.processInfo.systemUptime >= frist { return nil }
            warteKurz()
        }
    }

    /// Alle Modi eines Bildschirms als Text fürs Protokoll, z. B. „1440×810 Pt / 2880×1620 Px“.
    public static func modusListe(_ id: CGDirectDisplayID) -> [String] {
        alleModi(id).map { "\($0.width)×\($0.height) Pt / \($0.pixelWidth)×\($0.pixelHeight) Px" }
    }

    // MARK: - Umstellen

    /// EINE Umstellung mit .forAppOnly (gilt nur, solange dieser Prozess lebt): je Bildschirm Ursprung und ggf. Modus.
    /// Jeder Fehler vor dem Abschluss bricht die ganze Umstellung ab (CGCancelDisplayConfiguration) und wirft —
    /// es bleibt keine halbe Umstellung stehen.
    public static func setzen(ursprung: [CGDirectDisplayID: CGPoint], modi: [CGDirectDisplayID: CGDisplayMode]) throws {
        // Ursprünge vorab prüfen (ganzzahlig, im Int32-Bereich) — noch bevor eine Umstellung beginnt.
        var ziele: [(CGDirectDisplayID, Int32, Int32)] = []
        for id in ursprung.keys.sorted() {
            let p = ursprung[id]!
            guard let x = int32(p.x), let y = int32(p.y) else {
                throw AnordnungsFehler.ungueltigerUrsprung(id: id, ursprung: p)
            }
            ziele.append((id, x, y))
        }
        guard !ziele.isEmpty || !modi.isEmpty else { return }

        var konfiguration: CGDisplayConfigRef?
        let beginn = CGBeginDisplayConfiguration(&konfiguration)
        guard beginn == .success, let konfiguration else {
            if let konfiguration { _ = CGCancelDisplayConfiguration(konfiguration) }
            throw AnordnungsFehler.beginnFehlgeschlagen(beginn.rawValue)
        }
        for id in modi.keys.sorted() {
            let fehler = CGConfigureDisplayWithDisplayMode(konfiguration, id, modi[id]!, nil)
            guard fehler == .success else {
                _ = CGCancelDisplayConfiguration(konfiguration)
                throw AnordnungsFehler.modusFehlgeschlagen(id: id, fehler: fehler.rawValue)
            }
        }
        for (id, x, y) in ziele {
            let fehler = CGConfigureDisplayOrigin(konfiguration, id, x, y)
            guard fehler == .success else {
                _ = CGCancelDisplayConfiguration(konfiguration)
                throw AnordnungsFehler.ursprungFehlgeschlagen(id: id, fehler: fehler.rawValue)
            }
        }
        // Nach Complete ist die Konfiguration laut Header ungültig — kein Cancel mehr.
        let abschluss = CGCompleteDisplayConfiguration(konfiguration, .forAppOnly)
        guard abschluss == .success else { throw AnordnungsFehler.abschlussFehlgeschlagen(abschluss.rawValue) }
    }

    /// EINE Umstellung mit .forAppOnly: `id` zeigt das Bild von `quelle`. Bildschirme, die nur über `id` zusammenhingen, schiebt macOS
    /// dabei zusammen (CGDisplayConfiguration.h: ohne ausdrücklichen Ursprung bleibt keine Lücke; so gemessen 25.12.2026).
    public static func spiegeln(_ id: CGDirectDisplayID, von quelle: CGDirectDisplayID) throws {
        var konfiguration: CGDisplayConfigRef?
        let beginn = CGBeginDisplayConfiguration(&konfiguration)
        guard beginn == .success, let konfiguration else { throw AnordnungsFehler.beginnFehlgeschlagen(beginn.rawValue) }
        let fehler = CGConfigureDisplayMirrorOfDisplay(konfiguration, id, quelle)
        guard fehler == .success else {
            _ = CGCancelDisplayConfiguration(konfiguration)
            throw AnordnungsFehler.spiegelnFehlgeschlagen(id: id, fehler: fehler.rawValue)
        }
        let abschluss = CGCompleteDisplayConfiguration(konfiguration, .forAppOnly)
        guard abschluss == .success else { throw AnordnungsFehler.abschlussFehlgeschlagen(abschluss.rawValue) }
    }

    // MARK: - Prüfen

    /// Leere Liste = alles wie erwartet. Geprüft werden: Rahmen je erwarteter ID; Pixel des aktiven Modus nur für die IDs
    /// in `pixel`; aktive ID-Menge == `alleIDs`; Hauptbildschirm == `hauptID`; keine Spiegelung.
    /// `egal`: Diese dürfen aktiv sein oder fehlen (Bereiche, die gerade weichen, können mitten im Warten verschwinden).
    public static func abweichungen(erwartet: [CGDirectDisplayID: CGRect], pixel: [CGDirectDisplayID: CGSize],
                                    alleIDs: Set<CGDirectDisplayID>, egal: Set<CGDirectDisplayID> = [],
                                    hauptID: CGDirectDisplayID) -> [String] {
        var liste: [String] = []
        guard let aktivListe = aktiveIDs() else { return ["aktive Bildschirme nicht lesbar"] }
        let aktiv = Set(aktivListe).subtracting(egal)
        if aktiv != alleIDs {
            let fehlen = alleIDs.subtracting(aktiv).sorted()
            let zuviel = aktiv.subtracting(alleIDs).sorted()
            liste.append("aktive Bildschirme weichen ab: fehlen \(fehlen), zusätzlich \(zuviel)")
        }
        for id in erwartet.keys.sorted() {
            let soll = erwartet[id]!
            let ist = CGDisplayBounds(id)
            if !gleich(ist, soll) {
                liste.append("Bildschirm \(id): Rahmen \(text(ist)), erwartet \(text(soll))")
            }
        }
        for id in pixel.keys.sorted() {
            let soll = pixel[id]!
            guard let modus = CGDisplayCopyDisplayMode(id) else {
                liste.append("Bildschirm \(id): aktiver Modus nicht lesbar")
                continue
            }
            if CGFloat(modus.pixelWidth) != soll.width || CGFloat(modus.pixelHeight) != soll.height {
                liste.append("Bildschirm \(id): \(modus.pixelWidth)×\(modus.pixelHeight) Px, erwartet \(Int(soll.width))×\(Int(soll.height)) Px")
            }
        }
        let haupt = CGMainDisplayID()
        if haupt != hauptID {
            liste.append("Hauptbildschirm ist \(haupt), erwartet \(hauptID)")
        }
        for id in aktivListe.sorted() where CGDisplayIsInMirrorSet(id) != 0 {
            liste.append("Bildschirm \(id) ist gespiegelt")
        }
        return liste
    }

    /// Wiederholt `abweichungen`, bis die Liste leer ist oder `hoechstens` Sekunden vergangen sind; liefert die letzte Liste.
    /// `warte`: wie bei `warteWeg`.
    public static func warteBisGleich(erwartet: [CGDirectDisplayID: CGRect], pixel: [CGDirectDisplayID: CGSize],
                                      alleIDs: Set<CGDirectDisplayID>, egal: Set<CGDirectDisplayID> = [],
                                      hauptID: CGDirectDisplayID,
                                      hoechstens: TimeInterval = 1, warte: ((TimeInterval) -> Void)? = nil) -> [String] {
        let frist = ProcessInfo.processInfo.systemUptime + hoechstens
        while true {
            let liste = abweichungen(erwartet: erwartet, pixel: pixel, alleIDs: alleIDs, egal: egal, hauptID: hauptID)
            if liste.isEmpty || ProcessInfo.processInfo.systemUptime >= frist { return liste }
            if let warte { warte(0.1) } else { warteKurz() }
        }
    }

    // MARK: - Helfer

    /// Aktive Bildschirm-IDs; nil bei CG-Fehler (wird protokolliert).
    private static func aktiveIDs() -> [CGDirectDisplayID]? {
        var anzahl: UInt32 = 0
        var fehler = CGGetActiveDisplayList(0, nil, &anzahl)
        guard fehler == .success else {
            Protokoll.schreibe("CGGetActiveDisplayList (Anzahl): Fehler \(fehler.rawValue)")
            return nil
        }
        guard anzahl > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(anzahl))
        fehler = CGGetActiveDisplayList(anzahl, &ids, &anzahl)
        guard fehler == .success else {
            Protokoll.schreibe("CGGetActiveDisplayList: Fehler \(fehler.rawValue)")
            return nil
        }
        return Array(ids.prefix(Int(anzahl)))
    }

    private static func alleModi(_ id: CGDirectDisplayID) -> [CGDisplayMode] {
        let optionen = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        return (CGDisplayCopyAllDisplayModes(id, optionen) as? [CGDisplayMode]) ?? []
    }

    private static func uuidText(_ id: CGDirectDisplayID) -> String {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue(),
              let text = CFUUIDCreateString(nil, uuid) else { return "" }
        return text as String
    }

    /// Einmal 0,1 s die Run-Loop laufen lassen, damit CG-Meldungen ankommen.
    private static func warteKurz() {
        // Ohne Quellen kehrt die Run-Loop sofort zurück (.finished) — dann schlafen, damit die Warteschleifen nicht unter Volllast drehen.
        if CFRunLoopRunInMode(CFRunLoopMode.defaultMode, 0.1, false) == .finished { usleep(100_000) }
    }

    private static func int32(_ wert: CGFloat) -> Int32? {
        guard wert.isFinite, wert == wert.rounded(), wert >= CGFloat(Int32.min), wert <= CGFloat(Int32.max) else { return nil }
        return Int32(wert)
    }

    /// Vergleich auf ganze Punkte (CGDisplayBounds liefert ganzzahlige Werte; Toleranz nur gegen Rundungsrauschen).
    private static func gleich(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 0.5 && abs(a.minY - b.minY) < 0.5
            && abs(a.width - b.width) < 0.5 && abs(a.height - b.height) < 0.5
    }

    private static func text(_ r: CGRect) -> String {
        "(\(Int(r.minX.rounded())), \(Int(r.minY.rounded())), \(Int(r.width.rounded()))×\(Int(r.height.rounded())))"
    }
}
