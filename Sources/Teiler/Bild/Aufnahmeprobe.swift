// Aufnahmeprobe.swift — kurzer Bildzugriff auf einen echten Bildschirm, BEVOR geteilt wird.
//
// Warum: Beim ersten echten Bildzugriff stellt macOS nebenher eine weitere Frage („… möchte die Systemauswahl für private
// Fenster umgehen …“), obwohl die Erlaubnis Bildschirmaufnahme schon da ist; laut Recherche später in Abständen erneut.
// ScreenCaptureKit wartet nicht darauf und meldet keinen Fehler (gemessen 23.12.2026, MacBook Air M2, macOS 27.2.1). Kommt
// sie erst während der Teilung, liegt sie auf dem geparkten Monitor und ist nicht erreichbar. Die Probe löst sie vorher aus.
//
// Festlegungen:
// - Derselbe Weg wie `Abgriff` (SCShareableContent → SCStream), winzig, bis zur ersten Probe; Fehler nur ins Protokoll.
// - Der Bildzugriff dauert höchstens `hoechstens` s; angehalten wird der Strom auf jedem Weg — auch wenn er erst nach der
//   Frist fertig startet.
// - Es läuft nie mehr als eine Probe: Wer währenddessen ruft, wartet auf dieselbe.
// - Ohne Erlaubnis Bildschirmaufnahme geschieht nichts (sonst käme eine andere Nachfrage).
import CoreGraphics
import CoreMedia
import Foundation
import ScreenCaptureKit
import TeilerKit

@MainActor final class Aufnahmeprobe {
    static let gemeinsam = Aufnahmeprobe()

    /// Bildzugriff samt Anhalten.
    private static let hoechstens: TimeInterval = 2
    /// So lange auf ein Fragefenster warten, bis eine Probe des Programmlaufs ein Bild bekam; danach nur einmal nachsehen.
    private static let warteErste: TimeInterval = 1

    private var laufende: Task<Bool, Never>?
    private var schonGelaufen = false

    /// Probe ausführen, dann nachsehen: true = macOS zeigt gerade eine Frage.
    func ausfuehren(_ anlass: String) async -> Bool {
        if let laufende { return await laufende.value }
        guard CGPreflightScreenCaptureAccess() else { return false }
        let warten = schonGelaufen ? 0 : Self.warteErste
        let t = Task {
            defer { laufende = nil }
            let (offen, mitBild) = await Self.probe(anlass, warten: warten)
            if mitBild { schonGelaufen = true }   // ohne Bild (Schlaf, Sperre) wurde auch keine Frage ausgelöst
            return offen
        }
        laufende = t
        return await t.value
    }

    /// Nur nachsehen, ohne Bildzugriff.
    nonisolated static func frageOffen() -> Bool { fensterliste().contains(where: \.istFrage) }

    nonisolated private static func probe(_ anlass: String, warten: TimeInterval) async -> (offen: Bool, mitBild: Bool) {
        let beginn = ProcessInfo.processInfo.systemUptime
        let vorher = Set(fensterliste().map(\.nummer))
        let ergebnis = await Bildzugriff().ausfuehren(hoechstens: hoechstens)
        let bild = ProcessInfo.processInfo.systemUptime - beginn

        let frist = ProcessInfo.processInfo.systemUptime + warten
        var gemeldet = Set<Int>()
        var offen = false
        while true {
            let liste = fensterliste()
            for f in liste where !vorher.contains(f.nummer) && (f.ebene > 0 || f.istFrage) && gemeldet.insert(f.nummer).inserted {
                Protokoll.schreibe("Aufnahmeprobe: neues Fenster — Besitzer \(f.besitzer), Ebene \(f.ebene), "
                                   + "(\(Int(f.rahmen.minX)), \(Int(f.rahmen.minY)), \(Int(f.rahmen.width))×\(Int(f.rahmen.height)))")
            }
            offen = liste.contains(where: \.istFrage)
            if offen || ProcessInfo.processInfo.systemUptime >= frist { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        let gesamt = ProcessInfo.processInfo.systemUptime - beginn
        Protokoll.schreibe("Aufnahmeprobe (\(anlass)): \(ergebnis) nach \(Int((bild * 1000).rounded())) ms, "
                           + "gesamt \(Int((gesamt * 1000).rounded())) ms — Frage von macOS \(offen ? "offen" : "nicht zu sehen")")
        return (offen, ergebnis == Bildzugriff.bildDa)
    }

    private struct Fremdfenster {
        let nummer: Int, besitzer: String, ebene: Int, rahmen: CGRect
        var istFrage: Bool { Fragefenster.istFrage(besitzer: besitzer, ebene: ebene, groesse: rahmen.size) }
    }

    /// Sichtbare Fenster fremder Prozesse — ohne Titel.
    nonisolated private static func fensterliste() -> [Fremdfenster] {
        guard let liste = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] else { return [] }
        let eigene = ProcessInfo.processInfo.processIdentifier
        return liste.compactMap { e in
            guard let nummer = (e[kCGWindowNumber as String] as? NSNumber)?.intValue,
                  let pid = (e[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value, pid != eigene,
                  let ebene = (e[kCGWindowLayer as String] as? NSNumber)?.intValue,
                  let grenzen = e[kCGWindowBounds as String] as? NSDictionary,
                  let rahmen = CGRect(dictionaryRepresentation: grenzen as CFDictionary) else { return nil }
            return Fremdfenster(nummer: nummer, besitzer: e[kCGWindowOwnerName as String] as? String ?? "?", ebene: ebene, rahmen: rahmen)
        }
    }
}

/// EIN kurzer Strom. Aller Zustand liegt auf der seriellen `schlange`; die Rückrufe halten das Objekt bis zum Anhalten fest.
private final class Bildzugriff: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    static let bildDa = "Bild da"
    private let schlange = DispatchQueue(label: "teiler.aufnahmeprobe", qos: .userInitiated)
    private var fortsetzung: CheckedContinuation<String, Never>?
    private var strom: SCStream?
    private var gestartet = false                 // Start bestätigt
    private var ergebnis: String?                 // gesetzt = es wird angehalten, nichts Neues mehr beginnen

    /// Liefert einen Protokolltext, spätestens nach `hoechstens` s; die letzten 0,3 s bleiben fürs Anhalten.
    func ausfuehren(hoechstens: TimeInterval) async -> String {
        await withCheckedContinuation { k in
            schlange.async { [self] in
                fortsetzung = k
                SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { [self] inhalt, fehler in
                    schlange.async { [self] in starte(inhalt, fehler) }
                }
            }
            schlange.asyncAfter(deadline: .now() + hoechstens - 0.3) { [self] in beende("Frist, kein Bild") }
            schlange.asyncAfter(deadline: .now() + hoechstens) { [self] in
                // Start immer noch nicht bestätigt: trotzdem anhalten (kommt die Bestätigung doch, hält sie noch einmal an).
                if !gestartet { strom?.stopCapture { _ in } }
                melde()
            }
        }
    }

    private func starte(_ inhalt: SCShareableContent?, _ fehler: Error?) {
        guard ergebnis == nil else { return }     // Frist vorbei: gar nicht erst starten
        // Nur echte Bildschirme (nie ein Bereich), bevorzugt der Hauptbildschirm.
        let echte = (inhalt?.displays ?? []).filter { CGDisplayVendorNumber($0.displayID) != Kennung.hersteller }
        guard let anzeige = echte.first(where: { $0.displayID == CGMainDisplayID() }) ?? echte.first else {
            return beende("kein Bildschirm" + (fehler.map { " (\(Self.text($0)))" } ?? ""))
        }
        let einstellung = SCStreamConfiguration()
        einstellung.width = 64
        einstellung.height = 64
        einstellung.showsCursor = false
        let s = SCStream(filter: SCContentFilter(display: anzeige, excludingWindows: []), configuration: einstellung, delegate: self)
        do {
            try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: schlange)
        } catch {
            return beende("Ausgang fehlt (\(Self.text(error)))")
        }
        strom = s
        s.startCapture { [self] fehler in
            schlange.async { [self] in
                if let fehler {
                    strom = nil                   // nicht gestartet: nichts anzuhalten
                    if ergebnis == nil { ergebnis = "Start gescheitert (\(Self.text(fehler)))" }
                    return melde()
                }
                gestartet = true
                if ergebnis != nil { halteAn() }  // Bild oder Frist kam vor der Start-Bestätigung
            }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer probe: CMSampleBuffer, of type: SCStreamOutputType) {
        beende(Self.bildDa)                       // läuft auf `schlange`
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        let text = Self.text(error)
        schlange.async { [self] in beende("vom System beendet (\(text))") }
    }

    /// Erstes Ergebnis gewinnt; danach anhalten. Vor der Start-Bestätigung hält deren Rückruf an (ein früheres Anhalten
    /// könnte der Strom verpassen).
    private func beende(_ text: String) {
        guard ergebnis == nil else { return }
        ergebnis = text
        if strom == nil { melde() } else if gestartet { halteAn() }
    }

    private func halteAn() {
        guard let s = strom else { return }
        strom = nil
        s.stopCapture { [self] fehler in
            if let fehler { Protokoll.schreibe("Aufnahmeprobe: Anhalten meldet: \(Self.text(fehler))") }
            schlange.async { [self] in
                _ = s                             // bis zur Bestätigung festhalten
                melde()
            }
        }
    }

    /// Setzt das Warten genau einmal fort.
    private func melde() {
        fortsetzung?.resume(returning: ergebnis ?? "Frist")
        fortsetzung = nil
    }

    private static func text(_ fehler: Error) -> String {
        let ns = fehler as NSError
        return "\(ns.domain) \(ns.code)"
    }
}
