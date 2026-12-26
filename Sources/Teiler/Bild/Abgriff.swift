// Abgriff.swift — nimmt das Bild jedes gedachten Bildschirms mit ScreenCaptureKit auf (ein Strom je Bereich).
// Aufgabe C (Bauplan Fassung 3.4). Vorgehen angelehnt an Refract (ScreenCaptureManager), eigener Code.
//
// Festlegungen:
// - Der Abgriff hält seine Ströme selbst; nach `stoppe()` lässt er sich erneut starten.
// - `stoppe()` ist mehrfach und aus jedem Thread aufrufbar (Sperre, kein Warten); `stoppeUndWarte` wartet zusätzlich
//   höchstens eine Frist auf die Bestätigung des Anhaltens (schonendes Abräumen).
// - Die Rückrufe `bild` und `fehler` kommen auf der eigenen Hintergrund-Warteschlange des Abgriffs.
// - `bild` kommt nur für Bilder mit Status `.complete` oder `.started` (neues Bild); `.idle` heißt „unverändert“.
// - `.blank`/`.suspended` länger als 2 s ohne neues Bild dazwischen → `fehler` (je Strom höchstens einmal).
// - `didStopWithError` oder ein Bild mit Status `.stopped` → `fehler` (nicht, wenn wir selbst angehalten haben).
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import ScreenCaptureKit
import TeilerKit

enum Abgriffsfehler: LocalizedError {
    case bereicheFehlen(nummern: [Int], letzterFehler: String?)
    case angehalten
    case stromStartFehlgeschlagen(nummer: Int, grund: String)

    // Technische Fehlertexte: nur fürs Protokoll — im Fenster steht `T.bilduebertragungGescheitert`.
    var errorDescription: String? {
        switch self {
        case let .bereicheFehlen(nummern, letzter):
            let liste = nummern.map { "\($0)" }.joined(separator: ", ")
            let zusatz = letzter.map { " (\($0))" } ?? ""
            return "Bildaufnahme: Bereich \(liste) nach 3 s nicht verfügbar\(zusatz)"
        case .angehalten:
            return "Bildaufnahme: während des Starts angehalten"
        case let .stromStartFehlgeschlagen(nummer, grund):
            return "Bildaufnahme: Bereich \(nummer) startet nicht (\(grund))"
        }
    }
}

final class Abgriff: @unchecked Sendable {
    private let sperre = NSLock()
    private var lauf = 0                          // jede Start-/Stopp-Runde zählt hoch; alte Runden verlieren ihre Gültigkeit
    private var stroeme: [(strom: SCStream, empfaenger: Stromempfaenger)] = []
    private var waechter: DispatchSourceTimer?
    private let warteschlange = DispatchQueue(label: "teiler.abgriff", qos: .userInteractive)

    /// Wie lange ein leeres oder ausgesetztes Bild höchstens bleiben darf.
    static let schlechtGrenze: TimeInterval = 2
    /// Wie lange die Bereiche höchstens auf sich warten lassen dürfen (SCShareableContent).
    static let suchGrenze: TimeInterval = 3

    func starte(bereiche: [(nummer: Int, id: CGDirectDisplayID, pixel: CGSize, punkte: CGSize, faktor: Int)], bildrate: Double, mitZeiger: Bool,
                bild: @escaping @Sendable (Int, CMSampleBuffer) -> Void,
                fehler: @escaping @Sendable (String) -> Void) async throws {
        stoppe()
        let meinLauf = mitSperre { () -> Int in lauf += 1; return lauf }

        // 1. Die gedachten Bildschirme in ScreenCaptureKit finden (sie tauchen dort etwas später auf als in CoreGraphics).
        let frist = ProcessInfo.processInfo.systemUptime + Self.suchGrenze
        var gefunden: [CGDirectDisplayID: SCDisplay] = [:]
        var letzterFehler: String?
        while true {
            do {
                let inhalt = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                gefunden = Dictionary(inhalt.displays.map { ($0.displayID, $0) }, uniquingKeysWith: { erster, _ in erster })
                letzterFehler = nil
            } catch {
                letzterFehler = error.localizedDescription
            }
            guard gilt(meinLauf) else { throw Abgriffsfehler.angehalten }
            let fehlend = bereiche.filter { gefunden[$0.id] == nil }.map(\.nummer)
            if fehlend.isEmpty { break }
            if ProcessInfo.processInfo.systemUptime >= frist {
                Protokoll.schreibe("Abgriff: Bereiche \(fehlend) nicht in SCShareableContent nach \(Self.suchGrenze) s"
                                   + (letzterFehler.map { " — letzter Fehler: \($0)" } ?? ""))
                throw Abgriffsfehler.bereicheFehlen(nummern: fehlend, letzterFehler: letzterFehler)
            }
            try await Task.sleep(nanoseconds: 200_000_000)
        }

        // 2. Je Bereich ein Strom.
        let rate = bildrate > 0 ? bildrate : 60
        for b in bereiche {
            guard let anzeige = gefunden[b.id] else { continue }   // oben geprüft
            let filter = SCContentFilter(display: anzeige, excludingWindows: [])   // keine Fenster ausschließen
            let einstellung = SCStreamConfiguration()
            einstellung.width = Int(b.pixel.width)
            einstellung.height = Int(b.pixel.height)
            einstellung.captureResolution = .best
            einstellung.pixelFormat = kCVPixelFormatType_32BGRA
            einstellung.colorSpaceName = CGColorSpace.displayP3
            einstellung.queueDepth = 3
            einstellung.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(max(1, (2 * rate).rounded())))
            einstellung.showsCursor = mitZeiger

            let empfaenger = Stromempfaenger(nummer: b.nummer, warteschlange: warteschlange, bild: bild, fehler: fehler)
            let strom = SCStream(filter: filter, configuration: einstellung, delegate: empfaenger)
            do {
                try strom.addStreamOutput(empfaenger, type: .screen, sampleHandlerQueue: warteschlange)
            } catch {
                stoppe()
                throw Abgriffsfehler.stromStartFehlgeschlagen(nummer: b.nummer, grund: error.localizedDescription)
            }
            // Vor dem Start eintragen, damit ein gleichzeitiges `stoppe()` auch diesen Strom erfasst.
            let eingetragen = mitSperre { () -> Bool in
                guard lauf == meinLauf else { return false }
                stroeme.append((strom, empfaenger))
                return true
            }
            guard eingetragen else { throw Abgriffsfehler.angehalten }
            do {
                try await strom.startCapture()
            } catch {
                Protokoll.schreibe("Abgriff: Bereich \(b.nummer) startet nicht: \(error.localizedDescription)")
                stoppe()
                throw Abgriffsfehler.stromStartFehlgeschlagen(nummer: b.nummer, grund: error.localizedDescription)
            }
            guard gilt(meinLauf) else {
                // `stoppe()` kam während des Starts — der Strom könnte das Anhalten verpasst haben.
                empfaenger.abschalten()
                try? await strom.stopCapture()
                throw Abgriffsfehler.angehalten
            }
            Protokoll.schreibe("Abgriff: Bereich \(b.nummer) läuft — Bildschirm \(b.id), \(Int(b.pixel.width))×\(Int(b.pixel.height)) px, "
                               + "\(Int(b.punkte.width))×\(Int(b.punkte.height)) pt, Faktor \(b.faktor), "
                               + "höchstens \(Int((2 * rate).rounded())) Bilder/s, Systemzeiger \(mitZeiger ? "im Bild" : "nicht im Bild")")
        }

        // 3. Wächter für „leer/ausgesetzt länger als 2 s“ — auch wenn danach gar kein Bild mehr kommt.
        let w = DispatchSource.makeTimerSource(queue: warteschlange)
        w.schedule(deadline: .now() + 0.5, repeating: 0.5)
        w.setEventHandler { [weak self] in
            guard let self else { return }
            let jetzt = ProcessInfo.processInfo.systemUptime
            let liste = self.mitSperre { self.lauf == meinLauf ? self.stroeme.map(\.empfaenger) : [] }
            for e in liste { e.pruefeDauer(jetzt) }
        }
        let gesetzt = mitSperre { () -> Bool in
            guard lauf == meinLauf else { return false }
            waechter = w
            return true
        }
        guard gesetzt else { throw Abgriffsfehler.angehalten }
        w.resume()
    }

    /// Hält alle Ströme an. Mehrfach und aus jedem Thread aufrufbar; wartet nicht auf das Ende der Ströme.
    func stoppe() {
        let alte = abholen()
        for (strom, empfaenger) in alte {
            empfaenger.abschalten()
            strom.stopCapture { fehler in
                _ = empfaenger   // bis zum Ende des Anhaltens festhalten
                if let fehler { Protokoll.schreibe("Abgriff: Anhalten Bereich \(empfaenger.nummer) meldet: \(fehler.localizedDescription)") }
            }
        }
        if !alte.isEmpty { Protokoll.schreibe("Abgriff: \(alte.count) Ströme angehalten") }
    }

    enum Anhalteergebnis: String {
        case bestaetigt = "Anhalten bestätigt"
        case frist = "Frist"
        case keineStroeme = "keine Ströme"
    }

    /// Wie `stoppe()`, wartet aber höchstens `hoechstens` s, bis jeder Strom sein Anhalten bestätigt hat
    /// (schonendes Abräumen, plaene/schonend-abraeumen.md Schritt 2). Holt die Ströme selbst ab; mehrfach aufrufbar.
    func stoppeUndWarte(hoechstens: TimeInterval) async -> Anhalteergebnis {
        let alte = abholen()
        guard !alte.isEmpty else {
            Protokoll.schreibe("Abgriff: Anhalten — keine Ströme")
            return .keineStroeme
        }
        let start = ProcessInfo.processInfo.systemUptime
        let ergebnis = await withCheckedContinuation { (fortsetzung: CheckedContinuation<Anhalteergebnis, Never>) in
            // Beide Ausgänge laufen auf der seriellen `warteschlange` — der Merker braucht deshalb keine Sperre.
            let einmal = Einmal(fortsetzung)
            let gruppe = DispatchGroup()
            for (strom, empfaenger) in alte {
                empfaenger.abschalten()
                gruppe.enter()
                strom.stopCapture { fehler in
                    _ = empfaenger
                    if let fehler { Protokoll.schreibe("Abgriff: Anhalten Bereich \(empfaenger.nummer) meldet: \(fehler.localizedDescription)") }
                    gruppe.leave()
                }
            }
            gruppe.notify(queue: warteschlange) { einmal.fortsetzen(.bestaetigt) }
            warteschlange.asyncAfter(deadline: .now() + hoechstens) { einmal.fortsetzen(.frist) }
        }
        let dauer = Int(((ProcessInfo.processInfo.systemUptime - start) * 1000).rounded())
        Protokoll.schreibe("Abgriff: \(alte.count) Ströme angehalten — \(ergebnis.rawValue) nach \(dauer) ms")
        return ergebnis
    }

    /// Nimmt alle Ströme und den Wächter unter der Sperre heraus (alte Runde ungültig) und hält den Wächter an.
    private func abholen() -> [(strom: SCStream, empfaenger: Stromempfaenger)] {
        let (alte, w) = mitSperre { () -> ([(strom: SCStream, empfaenger: Stromempfaenger)], DispatchSourceTimer?) in
            lauf += 1
            let alte = stroeme, w = waechter
            stroeme = []
            waechter = nil
            return (alte, w)
        }
        w?.cancel()
        return alte
    }

    private func gilt(_ meinLauf: Int) -> Bool { mitSperre { lauf == meinLauf } }

    /// Sperre (plaene/dauerfassung-sperre.md): je Bereich (laufende Ströme) Alter und Status der letzten Probe sowie Alter des letzten neuen Bildes
    /// (`complete`/`started`). Bereiche ohne Probe fehlen. Aus jedem Thread; nimmt nur kurz die Schlösser.
    func letzteProben() -> [Int: (alter: TimeInterval, status: String, bildAlter: TimeInterval?)] {
        let jetzt = ProcessInfo.processInfo.systemUptime
        let liste = mitSperre { stroeme.map(\.empfaenger) }
        var ergebnis: [Int: (alter: TimeInterval, status: String, bildAlter: TimeInterval?)] = [:]
        for e in liste {
            let p = e.letzteProbe()
            guard let zeit = p.zeit else { continue }
            ergebnis[e.nummer] = (jetzt - zeit, p.status, p.bild.map { jetzt - $0 })
        }
        return ergebnis
    }

    private func mitSperre<T>(_ arbeit: () -> T) -> T {
        sperre.lock()
        defer { sperre.unlock() }
        return arbeit()
    }
}

/// Empfängt die Bilder EINES Stroms und wertet deren Status aus.
private final class Stromempfaenger: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let nummer: Int
    private let warteschlange: DispatchQueue
    private let bild: @Sendable (Int, CMSampleBuffer) -> Void
    private let fehler: @Sendable (String) -> Void

    private let sperre = NSLock()
    private var aus = false                       // nach `abschalten()` kein Rückruf mehr
    private var gemeldet = false                  // je Strom höchstens ein Fehler
    private var schlechtSeit: TimeInterval?       // seit wann nur leere/ausgesetzte Bilder kommen
    private var schlechtArt = ""
    private var ohneStatusGemeldet = false
    private var probeZeit: TimeInterval?          // Sperre: letzte Probe (jeder Status)
    private var probeStatus = ""
    private var bildZeit: TimeInterval?           // letzte Probe mit neuem Bild

    init(nummer: Int, warteschlange: DispatchQueue,
         bild: @escaping @Sendable (Int, CMSampleBuffer) -> Void, fehler: @escaping @Sendable (String) -> Void) {
        self.nummer = nummer; self.warteschlange = warteschlange; self.bild = bild; self.fehler = fehler
    }

    func abschalten() { sperre.lock(); aus = true; sperre.unlock() }

    func letzteProbe() -> (zeit: TimeInterval?, status: String, bild: TimeInterval?) {
        sperre.lock(); defer { sperre.unlock() }
        return (probeZeit, probeStatus, bildZeit)
    }

    private static func statusname(_ s: SCFrameStatus) -> String {
        switch s {
        case .complete: "complete"
        case .idle: "idle"
        case .blank: "blank"
        case .suspended: "suspended"
        case .started: "started"
        case .stopped: "stopped"
        @unknown default: "unbekannt(\(s.rawValue))"
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer probe: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, probe.isValid else { return }
        guard let anhaenge = CMSampleBufferGetSampleAttachmentsArray(probe, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let erster = anhaenge.first,
              let roh = erster[.status] as? Int,
              let status = SCFrameStatus(rawValue: roh) else {
            sperre.lock(); let schonGemeldet = ohneStatusGemeldet; ohneStatusGemeldet = true; sperre.unlock()
            if !schonGemeldet { Protokoll.schreibe("Abgriff: Bereich \(nummer) liefert Bilder ohne Status — übergangen") }
            return
        }
        let jetzt = ProcessInfo.processInfo.systemUptime
        let name = Self.statusname(status)
        sperre.lock(); probeZeit = jetzt; probeStatus = name; sperre.unlock()
        switch status {
        case .complete, .started:
            sperre.lock(); let istAus = aus; schlechtSeit = nil; sperre.unlock()
            guard !istAus, CMSampleBufferGetImageBuffer(probe) != nil else { return }
            sperre.lock(); bildZeit = jetzt; sperre.unlock()      // Sperre: nur echte, weitergegebene Bilder zählen
            bild(nummer, probe)
        case .idle:
            break                                 // unverändert — das letzte Bild bleibt stehen
        case .blank, .suspended:
            sperre.lock()
            if schlechtSeit == nil { schlechtSeit = jetzt; schlechtArt = status == .blank ? "leer" : "ausgesetzt" }
            sperre.unlock()
            pruefeDauer(jetzt)
        case .stopped:
            // „the stream was stopped“ (SCStream.h). Haben wir nicht selbst angehalten, ist das ein Ende wie
            // `didStopWithError` — sonst bliebe das letzte Bild stehen, während die Bereiche weiterlaufen.
            melde("Bildaufnahme: Bereich \(nummer) wurde vom System beendet")
        @unknown default:
            break
        }
    }

    /// Vom Wächter (alle 0,5 s) und bei jedem leeren/ausgesetzten Bild gerufen.
    func pruefeDauer(_ jetzt: TimeInterval) {
        sperre.lock()
        let seit = schlechtSeit, art = schlechtArt
        sperre.unlock()
        guard let seit, jetzt - seit > Abgriff.schlechtGrenze else { return }
        melde("Bildaufnahme: Bereich \(nummer) liefert seit \(String(format: "%.1f", jetzt - seit)) s nur \(art)e Bilder")
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        let ns = error as NSError
        Protokoll.schreibe("Abgriff: Bereich \(nummer) angehalten — Domäne \(ns.domain) Code \(ns.code)")   // Sperre: Protokollzeile mit Domäne/Code
        let text = "Bildaufnahme: Bereich \(nummer) angehalten — \(error.localizedDescription)"
        warteschlange.async { [self] in melde(text) }
    }

    private func melde(_ text: String) {
        sperre.lock()
        let still = aus || gemeldet
        gemeldet = true
        sperre.unlock()
        guard !still else { return }
        Protokoll.schreibe("Abgriff: \(text)")
        fehler(text)
    }
}

/// Setzt eine Fortsetzung genau einmal fort. Nur von EINER seriellen Warteschlange aus benutzen.
private final class Einmal<Wert>: @unchecked Sendable {
    private var fortsetzung: CheckedContinuation<Wert, Never>?
    init(_ fortsetzung: CheckedContinuation<Wert, Never>) { self.fortsetzung = fortsetzung }
    func fortsetzen(_ wert: Wert) {
        fortsetzung?.resume(returning: wert)
        fortsetzung = nil
    }
}
