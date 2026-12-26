// Halterverbindung.swift — startet `teiler-halter dienst`, schreibt Plan und Befehle, liest Meldungen (Aufgabe G).
//
// Rückweg: Nach „bereit“ räumt der Halter bei jedem Ende selbst auf (plaene/ohne-warnseite.md A); sein Prozess-Ende stellt nur noch
// im Notfall die Anordnung zurück.
// - Start: `Contents/MacOS/teiler-halter dienst` (beim Entwickeln `.build/debug/`), Pipes für stdin/stdout, stderr → /dev/null
//   (keine Pipe, die niemand liest). Erste Zeile auf stdin = der Halterplan als EINE JSON-Zeile.
// - Lesen: eigener Puffer auf einer Hintergrund-Warteschlange (`read(2)`), Zeilen selbst getrennt; jede Meldung geht mit der
//   Sitzungsnummer an den Hauptthread (dort werden Meldungen einer alten Sitzung verworfen).
// - Puls je 0,5 s ab „bereit“ (DispatchSourceTimer auf der Hauptwarteschlange); derselbe Takt setzt den Selbstwächter-Stempel.
//   Schreibfehler = Halter weg.
// - Prozess-Ende (`terminationHandler`, Hintergrund): SOFORT `Zeigerfang.stoppe()` dieser Sitzung, dann auf dem Hauptthread
//   melden. Beenden durch die App:
//   · nach „bereit“ (`abraeumenAnfordern`): Takt aus, Eingabe schließen (EOF), KEIN Signal — der Halter räumt auf und endet; die
//     Sitzung wartet passiv (`warteAufEnde(hoechstens:)`), danach notfalls der zweite Weg;
//   · vor „bereit“ oder als Rückfall (`endeAnfordern`): SIGTERM, Eingabe schließen (EOF), nach 3 s SIGKILL (`warteAufEnde()`).

import Foundation
import TeilerKit

enum Halterfehler: Error {
    case planNichtZustellbar
}

final class Halterverbindung: @unchecked Sendable {
    let nummer: Int
    private let pfad: URL
    private let meldung: @MainActor @Sendable (Int, Haltermeldung) -> Void
    private let prozessEnde: @MainActor @Sendable (Int, Int32, Bool) -> Void

    private let prozess = Process()
    private let zumHalter = Pipe()
    private let vomHalter = Pipe()
    private let leseWarteschlange = DispatchQueue(label: "Teiler.Halter.lesen", qos: .userInitiated)
    private let leserFertig = DispatchSemaphore(value: 0)

    // Gemeinsamer Zustand (Sperre)
    private let sperre = NSLock()
    private var gestartet = false
    private var beendet = false
    private var endeAngefordert = false
    private var abraeumenAngefordert = false   // nur für Protokoll/Meldung in `prozessBeendet` (nicht „unerwartet“)
    private var eingabeZu = false
    private var zeigerfang: Zeigerfang?        // ab `uebergib`; das Prozess-Ende stoppt ihn
    private var prozessWeg = false             // gleich zu Beginn des terminationHandler
    private var wartende: [UUID: CheckedContinuation<Bool, Never>] = [:]

    // Nur Hauptthread
    private var takt: DispatchSourceTimer?

    /// `meldung` und `prozessEnde` kommen auf dem Hauptthread, jeweils mit der Sitzungsnummer.
    /// `prozessEnde(nummer, status, angefordert)`: angefordert = die App hatte das Ende selbst verlangt.
    init(nummer: Int, pfad: URL,
         meldung: @escaping @MainActor @Sendable (Int, Haltermeldung) -> Void,
         prozessEnde: @escaping @MainActor @Sendable (Int, Int32, Bool) -> Void) {
        self.nummer = nummer
        self.pfad = pfad
        self.meldung = meldung
        self.prozessEnde = prozessEnde
    }

    /// Lebt der Halter-Prozess (gestartet und noch nicht beendet)?
    var lebt: Bool {
        sperre.lock(); defer { sperre.unlock() }
        return gestartet && !beendet
    }

    /// Der Zaun entsteht erst nach „bereit“. Ist der Halter dann schon weg, wird er sofort gestoppt.
    func uebergib(_ zaun: Zeigerfang) {
        sperre.lock()
        let weg = prozessWeg
        if !weg { zeigerfang = zaun }
        sperre.unlock()
        if weg { zaun.stoppe() }
    }

    // MARK: - Start

    /// Startet den Halter und schreibt den Plan. Wirft, wenn der Prozess nicht startet oder der Plan nicht zustellbar ist
    /// (dann muss der Aufrufer `endeAnfordern()` + `warteAufEnde()` — das tut `beenden` der Sitzung).
    func starte(plan: Halterplan) throws {
        prozess.executableURL = pfad
        prozess.arguments = ["dienst"]
        prozess.standardInput = zumHalter
        prozess.standardOutput = vomHalter
        prozess.standardError = FileHandle.nullDevice
        // Stark gehalten bis zum Prozess-Ende; der Handler löst sich danach selbst.
        prozess.terminationHandler = { p in self.prozessBeendet(p) }
        do {
            try prozess.run()
        } catch {
            prozess.terminationHandler = nil
            throw error
        }
        sperre.lock()
        gestartet = true
        sperre.unlock()
        Protokoll.schreibe("Halter (Sitzung \(nummer)): gestartet, pid \(prozess.processIdentifier)")

        let lesen = vomHalter.fileHandleForReading
        leseWarteschlange.async { self.lies(lesen) }

        var daten = try JSONEncoder().encode(plan)
        daten.append(10)
        guard schreibe(daten) else { throw Halterfehler.planNichtZustellbar }
    }

    // MARK: - Befehle

    /// Schreibt einen Befehl als eine Zeile. false = Halter weg (Schreibfehler oder Eingabe schon geschlossen).
    @discardableResult
    func sende(_ befehl: Halterbefehl) -> Bool {
        guard var daten = try? JSONEncoder().encode(befehl) else { return false }
        daten.append(10)
        return schreibe(daten)
    }

    /// Schreiben nur vom Hauptthread (Plan, Puls, „behalten“); Schließen der Eingabe ebenso — daher kein Wettlauf.
    private func schreibe(_ daten: Data) -> Bool {
        sperre.lock()
        let zu = eingabeZu
        sperre.unlock()
        guard !zu else { return false }
        do {
            try zumHalter.fileHandleForWriting.write(contentsOf: daten)
            return true
        } catch {
            Protokoll.schreibe("Halter (Sitzung \(nummer)): Schreibfehler — \(error.localizedDescription)")
            return false
        }
    }

    // MARK: - Puls

    /// Puls je 0,5 s auf der Hauptwarteschlange (läuft auch bei offenem Menü). `jeTakt` kommt vor dem Schreiben
    /// (Selbstwächter-Stempel); `schreibfehler` einmal, wenn der Puls nicht mehr zustellbar ist (Takt ist dann aus).
    @MainActor func starteTakt(jeTakt: @escaping @MainActor () -> Void, schreibfehler: @escaping @MainActor () -> Void) {
        guard takt == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now(), repeating: 0.5, leeway: .milliseconds(50))
        t.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                jeTakt()
                guard let self, self.takt != nil else { return }
                if !self.sende(.puls) {
                    self.stoppeTakt()
                    schreibfehler()
                }
            }
        }
        takt = t
        t.resume()
        Protokoll.schreibe("Halter (Sitzung \(nummer)): Puls an")
    }

    @MainActor func stoppeTakt() {
        guard let t = takt else { return }
        takt = nil
        t.cancel()
    }

    // MARK: - Ende

    /// Schonendes Abräumen anstoßen: Takt aus, Eingabe schließen (EOF), KEIN Signal. Der Halter räumt dann selbst ab und
    /// endet mit exit(0). Setzt `endeAngefordert` bewusst NICHT — ein späteres `endeAnfordern()` sendet so noch SIGTERM.
    @MainActor func abraeumenAnfordern() {
        stoppeTakt()
        sperre.lock()
        let lebend = gestartet && !beendet
        abraeumenAngefordert = true
        let schliessen = !eingabeZu
        eingabeZu = true
        sperre.unlock()
        if schliessen { try? zumHalter.fileHandleForWriting.close() }
        Protokoll.schreibe("Halter (Sitzung \(nummer)): Eingabe geschlossen — Halter räumt selbst ab (kein SIGTERM)"
                           + (lebend ? "" : ", Prozess war schon beendet"))
    }

    /// SIGTERM an den Halter und Eingabe schließen (EOF). Mehrfach aufrufbar; wirkt nur einmal. Auch nach
    /// `abraeumenAnfordern()` (Eingabe dann schon zu): SIGTERM, solange der Prozess noch lebt.
    @MainActor func endeAnfordern() {
        stoppeTakt()
        sperre.lock()
        let signal = gestartet && !beendet && !endeAngefordert
        endeAngefordert = true
        let schliessen = !eingabeZu
        eingabeZu = true
        sperre.unlock()
        if signal {
            prozess.terminate()   // SIGTERM — der Halter hat keinen Handler (Standardwirkung)
            Protokoll.schreibe("Halter (Sitzung \(nummer)): SIGTERM gesendet")
        }
        if schliessen { try? zumHalter.fileHandleForWriting.close() }
    }

    /// Wartet auf das Prozess-Ende (geerntet = terminationHandler gelaufen): ≤ 3 s, dann SIGKILL und noch ≤ 2 s.
    /// Blockiert den Hauptthread nicht.
    func warteAufEnde() async {
        if await warte(hoechstens: 3) { return }
        if lebt {
            Protokoll.schreibe("Halter (Sitzung \(nummer)): nach 3 s noch da — SIGKILL")
            kill(prozess.processIdentifier, SIGKILL)
        }
        if !(await warte(hoechstens: 2)) {
            Protokoll.schreibe("Halter (Sitzung \(nummer)): auch nach SIGKILL kein Prozess-Ende gemeldet")
        }
    }

    /// Passives Warten auf das Prozess-Ende (schonendes Abräumen): kein Signal, kein SIGKILL.
    /// true = beendet (oder nie gestartet); false = Frist abgelaufen, der Prozess läuft noch.
    func warteAufEnde(hoechstens sekunden: TimeInterval) async -> Bool {
        await warte(hoechstens: sekunden)
    }

    /// true = beendet (oder nie gestartet); false = Frist abgelaufen.
    private func warte(hoechstens sekunden: TimeInterval) async -> Bool {
        await withCheckedContinuation { (k: CheckedContinuation<Bool, Never>) in
            sperre.lock()
            if beendet || !gestartet {
                sperre.unlock()
                k.resume(returning: true)
                return
            }
            let schluessel = UUID()
            wartende[schluessel] = k
            sperre.unlock()
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + sekunden) { [self] in
                sperre.lock()
                let offen = wartende.removeValue(forKey: schluessel)
                sperre.unlock()
                offen?.resume(returning: false)
            }
        }
    }

    /// terminationHandler (Hintergrund). Erst den Zeiger freigeben, dann die letzten Meldungen zustellen lassen, dann melden.
    private func prozessBeendet(_ p: Process) {
        sperre.lock()
        prozessWeg = true
        let zaun = zeigerfang
        sperre.unlock()
        zaun?.stoppe()
        // Meldungen, die der Halter vor seinem Ende geschrieben hat (z. B. „fehler“), sollen VOR der Ende-Nachricht
        // auf dem Hauptthread ankommen: der Leser stellt sie per main.async zu, bevor er „fertig“ meldet.
        _ = leserFertig.wait(timeout: .now() + 0.5)
        let status = p.terminationStatus
        sperre.lock()
        beendet = true
        let angefordert = endeAngefordert || abraeumenAngefordert
        let nurEingabeZu = abraeumenAngefordert && !endeAngefordert
        let offen = wartende
        wartende.removeAll()
        sperre.unlock()
        let art = p.terminationReason == .uncaughtSignal ? "Signal" : "Status"
        // „schonend abgeräumt“ nur bei regulärem exit(0) des Halters; ein Signal (z. B. alarm(10)) heißt: abgebrochen.
        let zusatz = nurEingabeZu
            ? (p.terminationReason == .exit && status == 0 ? " — nach dem Abräumen"
                                                           : " — nach Eingabe-Schließen, Abräumen nicht regulär beendet")
            : angefordert ? "" : " — unerwartet"
        Protokoll.schreibe("Halter (Sitzung \(nummer)): beendet (\(art) \(status))" + zusatz)
        for k in offen.values { k.resume(returning: true) }
        let nr = nummer
        let melde = prozessEnde
        DispatchQueue.main.async { MainActor.assumeIsolated { melde(nr, status, angefordert) } }
        p.terminationHandler = nil
    }

    // MARK: - Lesen (Hintergrund)

    private func lies(_ handle: FileHandle) {
        let fd = handle.fileDescriptor
        var puffer: [UInt8] = []
        var block = [UInt8](repeating: 0, count: 4096)
        lesen: while true {
            let n = block.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
            if n > 0 {
                puffer.append(contentsOf: block[0..<n])
                while let i = puffer.firstIndex(of: 10) {
                    let zeile = Array(puffer[..<i])
                    puffer.removeSubrange(...i)
                    verarbeite(zeile)
                }
            } else if n == 0 {
                break lesen
            } else if errno == EINTR {
                continue
            } else {
                Protokoll.schreibe("Halter (Sitzung \(nummer)): Lesefehler errno \(errno)")
                break lesen
            }
        }
        try? handle.close()
        leserFertig.signal()
    }

    private func verarbeite(_ zeile: [UInt8]) {
        guard zeile.contains(where: { $0 != 32 && $0 != 9 && $0 != 13 }) else { return }
        guard let m = try? JSONDecoder().decode(Haltermeldung.self, from: Data(zeile)) else {
            Protokoll.schreibe("Halter (Sitzung \(nummer)): unlesbare Zeile ignoriert — \(String(decoding: zeile.prefix(200), as: UTF8.self))")
            return
        }
        let nr = nummer
        let melde = meldung
        DispatchQueue.main.async { MainActor.assumeIsolated { melde(nr, m) } }
    }
}
