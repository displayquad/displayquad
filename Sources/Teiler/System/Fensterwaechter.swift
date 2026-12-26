// Fensterwaechter.swift — liest Fenster aus der Fensterliste und stellt sie über den Kurzbefehl (plaene/ohne-warnseite.md, Baustein F).
// Keine Bedienungshilfen. Fenstertitel kommen nie ins Protokoll.
import AppKit
import CoreGraphics
import Foundation
import TeilerKit
import TeilerSystem

final class Fensterwaechter: @unchecked Sendable {
    /// Ein Fenster aus der Fensterliste.
    struct Merk: Sendable, Equatable {
        let nummer: Int
        let pid: pid_t
        let app: String
        let rahmen: CGRect
        let titel: String
    }

    /// Ein Fenster mit seinem Ziel (in der Nutzfläche).
    struct Buchziel: Sendable, Equatable {
        let nummer: Int
        let pid: pid_t
        let app: String
        let ziel: CGRect
    }

    struct Bilanz: Sendable {
        var gestellt: [String] = []      // App-Namen
        var schonRichtig = 0, geschlossen = 0, nichtGefunden = 0, frist = 0
        /// Fensternummern der Ziele, die nicht an ihrem Platz stehen (zweiter Versuch nach dem „Behalten“).
        var nichtGefundenNummern: [Int] = []

        var zeile: String {
            let apps = gestellt.isEmpty ? "" : " (\(gestellt.joined(separator: ", ")))"
            return "gestellt \(gestellt.count)\(apps) · schon richtig \(schonRichtig) · geschlossen \(geschlossen) · "
                + "nicht gefunden \(nichtGefunden) · Frist \(frist)"
        }
    }

    /// Fenster normaler Apps auf diesem Bildschirm (Ebene 0, Höhe ≥ 100, nicht DisplayQuad, nicht auf einem Vollbild-Schreibtisch): die
    /// sichtbaren mit Mittelpunkt im Rahmen, dazu die auf seinen gerade verdeckten gewöhnlichen Schreibtischen. Hinter einem Vollbild
    /// derselben App legt macOS sie beim Umzug auf den Hauptbildschirm, beim Ende alle (Abnahme 24.12.2026).
    func fenster(in rahmen: CGRect, auf id: CGDirectDisplayID) async -> [Merk] {
        let alle = (Self.liste() ?? [:]).values.filter { $0.ebene == 0 && $0.merk.rahmen.height >= 100 }
        let lage = Schreibtischliste.lies()
        let vollbild = lage.map { Set(Schreibtische.fensterorte($0).filter(\.value.vollbild).keys) }
        let verdeckt = Set((lage?[id] ?? []).filter { !$0.istVollbild && !$0.istSichtbar }.flatMap(\.fenster).map(Int.init))
        return alle.filter { z in
            let r = z.merk.rahmen
            let hier = z.erreichbar ? rahmen.contains(CGPoint(x: r.midX, y: r.midY)) && !(vollbild?.contains(z.merk.nummer) ?? (r == rahmen))
                                    : verdeckt.contains(z.merk.nummer)
            return hier && Self.istNormaleApp(z.merk.pid)
        }.map(\.merk).sorted { $0.nummer < $1.nummer }
    }

    /// Dieselben Fenster mit ihrem jetzigen Rahmen, auch die hinter einem Vollbild; geschlossene fehlen.
    func jetzt(_ merke: [Merk]) async -> [Merk] {
        let fenster = Self.liste() ?? [:]
        return merke.compactMap { m in fenster[m.nummer].flatMap { $0.merk.pid == m.pid ? $0.merk : nil } }
    }

    /// Diese Fenster mit Programm und Rahmen, auch verdeckte; geschlossene fehlen.
    func fenster(nummern: [Int]) async -> [Merk] {
        guard !nummern.isEmpty, let fenster = Self.liste() else { return [] }
        return nummern.compactMap { fenster[$0]?.merk }
    }

    /// Nur die Ziele, deren Fenster der Kurzbefehl jetzt erreicht. Was hinter einem Vollbild liegt, ist dort richtig.
    func erreichbare(_ ziele: [Buchziel]) async -> [Buchziel] {
        let fenster = Self.liste() ?? [:]
        return ziele.filter { fenster[$0.nummer]?.erreichbar == true }
    }

    /// Nur die Ziele, deren Fenster der Kurzbefehl erreicht und das nicht mehr auf seinem Bildschirm (`heim`) liegt.
    func verrutschte(_ ziele: [(ziel: Buchziel, heim: CGRect)]) async -> [Buchziel] {
        let fenster = Self.liste() ?? [:]
        return ziele.filter { z, heim in
            guard let f = fenster[z.nummer], f.merk.pid == z.pid, f.erreichbar else { return false }
            return !heim.contains(CGPoint(x: f.merk.rahmen.midX, y: f.merk.rahmen.midY))
        }.map(\.ziel)
    }

    /// Der einzige Schreibweg. `bis` = fester Zeitpunkt (`systemUptime`); `darf` und `bis` gelten bis zuletzt: Danach bewegt sich nichts mehr.
    func ordne(_ ziele: [Buchziel], darf: @escaping @Sendable () -> Bool, bis: TimeInterval) async -> Bilanz {
        await withCheckedContinuation { fortsetzung in
            Kurzbefehl.warteschlange.async { fortsetzung.resume(returning: Self.ordneJetzt(ziele, darf: darf, bis: bis)) }
        }
    }

    /// Rückfall, wenn `Schreibtischliste.lies()` nichts liefert: Apps mit einem Fenster genau so groß wie der Bildschirm.
    static func vollbilderAmRahmen(in rahmen: CGRect) -> [String] {
        var namen: [String] = []
        for f in sichtbareNormale() where f.rahmen == rahmen && !namen.contains(f.app) { namen.append(f.app) }
        return namen
    }

    // MARK: - Lesen (auch für den Park-Wächter)

    static func istNormaleApp(_ pid: pid_t) -> Bool {
        pid != getpid() && NSRunningApplication(processIdentifier: pid)?.activationPolicy == .regular
    }

    /// macOS liefert manche Namen mit weichem Trennzeichen („System\u{ad}einstellungen“).
    static func appName(_ e: [String: Any]) -> String {
        (e[kCGWindowOwnerName as String] as? String ?? "?").replacingOccurrences(of: "\u{ad}", with: "")
    }

    private struct Zeile {
        let merk: Merk
        let ebene: Int?
        let sichtbar: Bool
        var erreichbar: Bool { sichtbar && ebene == 0 }      // nur solche Fenster findet der Kurzbefehl
    }

    /// Die ganze Fensterliste (auch minimierte, ausgeblendete, andere Schreibtische) nach Nummer; nil = nicht lesbar.
    private static func liste() -> [Int: Zeile]? {
        guard let roh = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]], !roh.isEmpty else { return nil }
        var aus: [Int: Zeile] = [:]
        for e in roh {
            guard let nummer = (e[kCGWindowNumber as String] as? NSNumber)?.intValue,
                  let pid = (e[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  let grenzen = e[kCGWindowBounds as String] as? NSDictionary,
                  let rahmen = CGRect(dictionaryRepresentation: grenzen as CFDictionary) else { continue }
            let sichtbar = (e[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue ?? false
            let ebene = (e[kCGWindowLayer as String] as? NSNumber)?.intValue
            aus[nummer] = Zeile(merk: Merk(nummer: nummer, pid: pid, app: appName(e), rahmen: rahmen,
                                           titel: e[kCGWindowName as String] as? String ?? ""),
                                ebene: ebene, sichtbar: sichtbar)
        }
        return aus
    }

    private static func sichtbareNormale() -> [Merk] {
        (liste() ?? [:]).values.filter { $0.erreichbar && istNormaleApp($0.merk.pid) }.map(\.merk).sorted { $0.nummer < $1.nummer }
    }

    // MARK: - Stellen (nur auf `Kurzbefehl.warteschlange`)

    /// Ein Aufruf für alle, nachmessen, Abweichende genau einmal wiederholen — die Schlüssel jedes Mal aus der frischen Liste.
    private static func ordneJetzt(_ ziele: [Buchziel], darf: () -> Bool, bis: TimeInterval) -> Bilanz {
        func jetzt() -> TimeInterval { ProcessInfo.processInfo.systemUptime }
        func offen() -> Bool { darf() && jetzt() < bis }
        var b = Bilanz()
        guard !ziele.isEmpty else { return b }
        guard offen() else { b.frist = ziele.count; b.nichtGefundenNummern = ziele.map(\.nummer); return b }

        guard var fenster = liste() else {
            Protokoll.schreibe("Fenster: Liste nicht lesbar, \(ziele.count) Fenster bleiben stehen")
            b.nichtGefunden = ziele.count
            b.nichtGefundenNummern = ziele.map(\.nummer)
            return b
        }
        /// nil = geschlossen (die Nummer allein könnte inzwischen einer anderen App gehören)
        func zeile(_ z: Buchziel) -> Zeile? { fenster[z.nummer].flatMap { $0.merk.pid == z.pid ? $0 : nil } }
        func amZiel(_ z: Buchziel) -> Bool { zeile(z).map { gleich($0.merk.rahmen, z.ziel) } ?? false }

        let vorher = Set(ziele.filter(amZiel).map(\.nummer))
        var abgebrochen = false
        for _ in 1...2 {
            let offene = ziele.filter { zeile($0)?.erreichbar == true && !amZiel($0) }
            let eintraege = eingabe(offene, alle: ziele, fenster: fenster)
            if eintraege.isEmpty { break }
            Kurzbefehl.laufe(eintraege, darf: darf, bis: bis)
            // Programme melden die neue Lage bis zu einer halben Sekunde später.
            let messende = jetzt() + 0.6
            while true {
                if let neu = liste() { fenster = neu }
                if offene.allSatisfy({ zeile($0) == nil || amZiel($0) }) || !offen() || jetzt() >= messende { break }
                usleep(50_000)
            }
            if !offen() { abgebrochen = true; break }
        }

        for z in ziele {
            guard let f = zeile(z) else { b.geschlossen += 1; continue }
            let r = f.merk.rahmen
            if amZiel(z) {
                if vorher.contains(z.nummer) { b.schonRichtig += 1 } else { b.gestellt.append(z.app) }
            } else if f.erreichbar && abgebrochen {
                b.frist += 1
                b.nichtGefundenNummern.append(z.nummer)
            } else if f.erreichbar && gleich(r.origin, z.ziel.origin) {
                b.gestellt.append(z.app)
                Protokoll.schreibe("Fenster: \(z.app) #\(z.nummer) — App begrenzt die Größe: \(text(r)) statt \(text(z.ziel))")
            } else {
                b.nichtGefunden += 1
                b.nichtGefundenNummern.append(z.nummer)
                Protokoll.schreibe("Fenster: \(z.app) #\(z.nummer) — nicht gefunden (\(f.erreichbar ? "" : "nicht sichtbar, ")steht bei "
                                   + "\(text(r)) statt \(text(z.ziel)))")
            }
        }
        return b
    }

    private static func eingabe(_ offene: [Buchziel], alle: [Buchziel], fenster: [Int: Zeile]) -> [String: Kurzbefehleingabe.Eintrag] {
        let sichtbare = fenster.values.filter(\.erreichbar).map(\.merk)
        var ziele: [Int: CGRect] = [:], offen = Set<Int>()
        for (i, f) in sichtbare.enumerated() {
            guard let z = alle.first(where: { $0.nummer == f.nummer && $0.pid == f.pid }) else { continue }
            ziele[i] = z.ziel
            if offene.contains(z) { offen.insert(i) }
        }
        return Kurzbefehleingabe.eintraege(sichtbare.map { ($0.rahmen, $0.titel) }, ziele: ziele, offen: offen)
    }

    private static func gleich(_ a: CGPoint, _ b: CGPoint) -> Bool { abs(a.x - b.x) <= 2 && abs(a.y - b.y) <= 2 }
    private static func gleich(_ a: CGRect, _ b: CGRect) -> Bool {
        gleich(a.origin, b.origin) && abs(a.width - b.width) <= 2 && abs(a.height - b.height) <= 2
    }

    private static func text(_ r: CGRect) -> String { "(\(Int(r.minX)), \(Int(r.minY)), \(Int(r.width))×\(Int(r.height)))" }
}
