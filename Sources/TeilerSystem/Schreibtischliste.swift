// Schreibtischliste.swift — liest je Bildschirm die Schreibtische samt Vollbild-Art und Fensternummern
// (plaene/ohne-warnseite.md, Baustein H) und hängt Vollbilder auf einen anderen Bildschirm um (plaene/vollbild-platz-stufe1.md).
// Ohne Erlaubnis, private Funktionen per `dlsym`.
// Im Halter erst nach dem Anlegen rufen (fragt Bildschirme ab, siehe Dienst.swift).

import ColorSync      // CGDisplayGetDisplayIDFromUUID, CGDisplayCreateUUIDFromDisplayID
import CoreGraphics
import Foundation
import TeilerKit

public enum Schreibtischliste {
    private typealias Verbindung = @convention(c) () -> Int32
    private typealias JeBildschirm = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias JeFenster = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias Haengen = @convention(c) (Int32, UInt64, CFString, UInt32) -> Int32
    private typealias Zeigen = @convention(c) (Int32, CFString, UInt64) -> Int32

    private static let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
    private static let funktionen: (verbindung: Verbindung, bildschirme: JeBildschirm, fenster: JeFenster)? = {
        guard let h = skyLight, let v = dlsym(h, "SLSMainConnectionID"), let b = dlsym(h, "SLSCopyManagedDisplaySpaces"),
              let f = dlsym(h, "SLSCopySpacesForWindows") else { return nil }
        return (unsafeBitCast(v, to: Verbindung.self), unsafeBitCast(b, to: JeBildschirm.self), unsafeBitCast(f, to: JeFenster.self))
    }()

    // Einzeln gesucht: Fehlt eine, bleibt das Lesen heil.
    private static let haengen = skyLight.flatMap { dlsym($0, "SLSMoveManagedSpaceToDisplayIndex") }.map { unsafeBitCast($0, to: Haengen.self) }
    private static let zeigen = skyLight.flatMap { dlsym($0, "SLSManagedDisplaySetCurrentSpace") }.map { unsafeBitCast($0, to: Zeigen.self) }

    // MARK: Lesen

    /// nil = eine der Funktionen fehlt oder die Antwort ist leer: kein Umzug.
    /// - Parameters:
    ///   - mitFenstern: false = nur der eine Aufruf für alle Bildschirme (schnell genug zum Nachsehen in kleinen Schritten); `fenster` und
    ///     `inhaber` bleiben leer
    ///   - namen: Kennung → Bildschirm-ID, zuerst gefragt: Schlafende Bildschirme löst macOS nicht auf
    public static func lies(mitFenstern: Bool = true, namen: [String: UInt32] = [:]) -> Schreibtischlage? {
        guard let f = funktionen else { return nil }
        let verbindung = f.verbindung()
        guard let antwort = f.bildschirme(verbindung)?.takeRetainedValue() as? [[String: Any]], !antwort.isEmpty else { return nil }

        let alle = mitFenstern ? fenster() : []
        guard !mitFenstern || !alle.isEmpty else { return nil }      // Abfrage gescheitert: Sonst hielte der Umzug volle Bereiche für leer
        var fensterAuf: [UInt64: [Schreibtische.Fensterzeile]] = [:]
        for zeile in alle {
            let orte = f.fenster(verbindung, 7, [zeile.nummer] as CFArray)?.takeRetainedValue() as? [UInt64] ?? []   // 7 = alle Arten
            for ort in orte { fensterAuf[ort, default: []].append(zeile) }
        }
        var lage: Schreibtischlage = [:]
        for eintrag in antwort {
            guard let kennung = eintrag["Display Identifier"] as? String, let id = namen[kennung] ?? bildschirm(kennung) else { continue }
            let sichtbar = ((eintrag["Current Space"] as? [String: Any])?["ManagedSpaceID"] as? NSNumber)?.uint64Value
            lage[id] = (eintrag["Spaces"] as? [[String: Any]] ?? []).compactMap { s in
                guard let nummer = (s["ManagedSpaceID"] as? NSNumber)?.uint64Value else { return nil }
                let istVollbild = (s["type"] as? NSNumber)?.intValue == 4
                // Wem ein Vollbild gehört, sagt macOS selbst (`pid`, Zahl oder Liste); auf ihm können auch Fenster fremder Programme liegen.
                let besitzer = !istVollbild ? [] : (s["pid"] as? [NSNumber]) ?? (s["pid"] as? NSNumber).map { [$0] } ?? []
                let pids = Set(besitzer.map(\.int32Value)), zeilen = fensterAuf[nummer] ?? []
                return Schreibtisch(id: nummer, istVollbild: istVollbild, istSichtbar: nummer == sichtbar, fenster: zeilen.map(\.nummer),
                                    inhaber: zeilen.filter { $0.ebene == 0 && pids.contains($0.pid) }.map(\.nummer))
            }
        }
        return lage.isEmpty ? nil : lage
    }

    /// Unterlagen, die nicht hinter ihrem Vollbild liegen (`Schreibtische.versetzteUnterlagen`). nil = nicht lesbar: Das heißt weder
    /// „versetzt“ noch „passt“.
    public static func versetzteUnterlagen() -> [UInt32]? {
        let alle = fenster()
        guard !alle.isEmpty else { return nil }
        guard alle.contains(where: { $0.ebene == -1 }) else { return [] }      // der Normalfall: nichts weiter zu lesen
        guard let lage = lies() else { return nil }
        return Schreibtische.versetzteUnterlagen(lage, fenster: alle, rahmen: Dictionary(uniqueKeysWithValues: lage.keys.map { ($0, CGDisplayBounds($0)) }))
    }

    /// Fenster, die zählen: Ebene 0 ab 100 Punkt Höhe (darunter Titelstreifen, wie im Fensterbuch) und Ebene −1
    /// (schwarze Unterlage eines Vollbilds).
    /// Alle Schreibtische, auch verdeckte.
    private static func fenster() -> [Schreibtische.Fensterzeile] {
        (CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { e in
            guard let nummer = (e[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  let pid = (e[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  let ebene = (e[kCGWindowLayer as String] as? NSNumber)?.intValue, ebene == 0 || ebene == -1,
                  let besitzer = e[kCGWindowOwnerName as String] as? String, !system.contains(besitzer),
                  !(ebene == -1 && besitzer == "Finder"),
                  let grenzen = e[kCGWindowBounds as String] as? NSDictionary,
                  let rahmen = CGRect(dictionaryRepresentation: grenzen as CFDictionary), rahmen.height >= 100 else { return nil }
            return .init(nummer: nummer, pid: pid, ebene: ebene, rahmen: rahmen,
                         sichtbar: (e[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue ?? false)
        }
    }

    /// Flächen von macOS selbst: Sie liegen auf jedem Bildschirm und machen keinen Bereich „belegt“.
    private static let system: Set<String> = ["Window Server", "WindowManager", "Dock"]

    // MARK: Umhängen

    public static var kannHaengen: Bool { funktionen != nil && haengen != nil && zeigen != nil }

    /// Hängt einen Vollbild-Schreibtisch auf den Bildschirm mit dieser Kennung. true = Aufruf angenommen; ob er angekommen ist
    /// (gemessen nach 11 bis 153 ms), sagt erst `lies`.
    public static func haenge(_ schreibtisch: UInt64, auf kennung: String) -> Bool {
        guard let f = funktionen, let haengen else { return false }
        return haengen(f.verbindung(), schreibtisch, kennung as CFString, 1) == 0
    }

    /// Macht einen Schreibtisch auf seinem Bildschirm zum gezeigten. Räumt den bisher gezeigten nicht weg: Das tut erst eine
    /// Umstellung, die diesen Bildschirm bewegt.
    public static func zeige(_ schreibtisch: UInt64, auf kennung: String) -> Bool {
        guard let f = funktionen, let zeigen else { return false }
        return zeigen(f.verbindung(), kennung as CFString, schreibtisch) == 0
    }

    /// Bildschirm-ID → Kennung, wie sie in der Liste der Schreibtische steht.
    public static func kennung(_ id: UInt32) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }

    /// Kennung → Bildschirm-ID. „Main“ steht dort, wenn „Monitore verwenden verschiedene Spaces“ aus ist (ein Satz für alle).
    private static func bildschirm(_ kennung: String) -> CGDirectDisplayID? {
        if kennung == "Main" { return CGMainDisplayID() }
        guard let uuid = CFUUIDCreateFromString(nil, kennung as CFString) else { return nil }
        let id = CGDisplayGetDisplayIDFromUUID(uuid)
        return id == kCGNullDirectDisplay ? nil : id
    }
}
