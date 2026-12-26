// Zeigerfang — ein Zaun um alle geparkten Monitore einer Sitzung.
// Ein eigener Thread liest die Zeigerlage 120-mal je Sekunde. Außerhalb der Parks merkt er sich die Stelle.
// Im Park liefert Zeigerregeln ohne Bewegungsdaten die letzte gültige Stelle oder die Mitte von Bereich 1.
// Nach jedem Versetzen werden Maus und Zeiger sofort wieder gekoppelt. Die Schwelle hat ohne Abgriff keine Wirkung.

import CoreGraphics
import Foundation
import Synchronization
import TeilerKit

enum Zeigerfangfehler: Error, Equatable {
    case beendet            // `stoppe()` kam vor oder während `starte()` — ein Zeigerfang läuft nur einmal
    case threadStartetNicht // der Takt-Thread meldete sich nicht binnen 1 s
}

final class Zeigerfang: @unchecked Sendable {
    private let regeln: Zeigerregeln
    private let parks: [CGRect]
    private let rueckfall: CGPoint

    private let sperre = NSLock()
    private var lauf: Lauf?
    private var beendet = false

    init(gesamt: Gesamtaufteilung, einstellung: SchwellenEinstellung) {
        let erster = gesamt.teile.first
        let r = erster?.bereiche.first?.rahmen ?? erster?.block ?? .zero
        let mitte = CGPoint(x: r.midX, y: r.midY)      // Mitte von Bereich 1 (liegt nie in einem Park-Rahmen)
        // Erlaubte Stellen für die Regeln: alle Bereiche und die ungeteilten Bildschirme in ihrer neuen Lage.
        let erlaubt = gesamt.teile.flatMap { $0.bereiche.map(\.rahmen) } + gesamt.ungeteilte.map(\.rahmen)
        if gesamt.teile.count == 1, let a = erster {
            regeln = Zeigerregeln(aufteilung: a, einstellung: einstellung, erlaubt: erlaubt)
        } else {
            regeln = Zeigerregeln(parks: gesamt.parkplaetze, rueckfall: mitte, einstellung: einstellung, erlaubt: erlaubt)
        }
        parks = gesamt.parkplaetze
        rueckfall = mitte
    }

    deinit { stoppe() }

    /// Auch bei gleichzeitigem Start warten alle Aufrufer, bis der Takt an der RunLoop hängt.
    func starte() throws {
        sperre.lock()
        if beendet { sperre.unlock(); throw Zeigerfangfehler.beendet }
        let neu = lauf == nil
        let l = lauf ?? Lauf(regeln: regeln, parks: parks, rueckfall: rueckfall)
        if neu {
            lauf = l
            l.starteThread()
        }
        sperre.unlock()

        let gemeldet = l.bereit.wait(timeout: .now() + 1.0) == .success
        sperre.lock()
        let wurdeBeendet = beendet
        sperre.unlock()
        if wurdeBeendet { throw Zeigerfangfehler.beendet }
        if !gemeldet || !l.scharf {
            Protokoll.schreibe("Zeigerfang: Takt-Thread meldet sich nicht oder ohne Takt — Abbruch")
            stoppe()
            throw Zeigerfangfehler.threadStartetNicht
        }
        if neu {
            Protokoll.schreibe("Zeigerfang: Zaun an (120 Hz), Park " + parks.map { "\($0)" }.joined(separator: ", "))
        }
    }

    /// Die Sitzung ruft dies weiterhin auf. Der Takt prüft nur den Zaun.
    func schwelleAn() {}

    /// Stoppt den Takt und koppelt Maus und Zeiger auch dann, wenn der Thread nach 0,5 s noch läuft.
    /// Aus jedem Thread mehrfach aufrufbar. Danach startet dieser Zeigerfang nie wieder.
    func stoppe() {
        sperre.lock()
        beendet = true
        let l = lauf
        lauf = nil
        l?.halte()
        sperre.unlock()

        if let l, Thread.current !== l.thread, l.fertig.wait(timeout: .now() + 0.5) != .success {
            Protokoll.schreibe("Zeigerfang: Thread nach 0,5 s noch nicht beendet")
        }
        // Immer, auch ohne Lauf: Maus und Zeiger wieder koppeln.
        let fehler = CGAssociateMouseAndMouseCursorPosition(1)
        if fehler != .success { Protokoll.schreibe("Zeigerfang: Kopplung beim Stoppen: CGError \(fehler.rawValue)") }
        if l != nil { Protokoll.schreibe("Zeigerfang: gestoppt") }
    }
}

// MARK: - Ein Lauf mit eigenem Takt-Thread

private final class Lauf: @unchecked Sendable {
    private let gestoppt = Atomic<Bool>(false)
    private(set) var thread: Thread?
    let bereit = DispatchGroup()
    let fertig = DispatchSemaphore(value: 0)
    private(set) var scharf = false   // vor bereit.leave() gesetzt

    private let schleifenSperre = NSLock()
    private var schleife: CFRunLoop?

    // Nur auf dem Takt-Thread
    private var regeln: Zeigerregeln
    private let parks: [CGRect]
    private var vorher: CGPoint
    private var letzterTakt: TimeInterval = 0
    private var letztePruefung: TimeInterval = 0
    private var zaehler = Zaehler()

    private struct Zaehler {
        var gesetzt = 0
        var warpFehler = 0
        var laengsterAbstand: TimeInterval = 0
        var treffer: Treffer?
    }

    private struct Treffer { let vorher: CGPoint; let ort: CGPoint; let ziel: CGPoint }

    init(regeln: Zeigerregeln, parks: [CGRect], rueckfall: CGPoint) {
        self.regeln = regeln
        self.parks = parks
        // Startstelle: aktuelle Zeigerlage; fehlt sie, die Mitte von Bereich 1 (liegt nie in einem Park-Rahmen).
        vorher = CGEvent(source: nil)?.location ?? rueckfall
    }

    func starteThread() {
        bereit.enter()
        let t = Thread { [self] in self.laufe() }
        t.name = "Teiler.Zeigerfang"
        t.qualityOfService = .userInteractive
        thread = t
        t.start()
    }

    func halte() {
        gestoppt.store(true, ordering: .sequentiallyConsistent)
        schleifenSperre.lock()
        let rl = schleife
        schleifenSperre.unlock()
        if let rl {
            CFRunLoopStop(rl)
            CFRunLoopWakeUp(rl)
        }
    }

    // MARK: Thread

    private func laufe() {
        let rl = CFRunLoopGetCurrent()!
        schleifenSperre.lock()
        schleife = rl
        schleifenSperre.unlock()

        defer {
            _ = CGAssociateMouseAndMouseCursorPosition(1)
            schleifenSperre.lock()
            schleife = nil
            schleifenSperre.unlock()
            fertig.signal()
        }

        // Quelle bis zum Ende halten, damit macOS nach dem Versetzen keine Handbewegung unterdrückt.
        let quelle = CGEventSource(stateID: .combinedSessionState)
        quelle?.localEventsSuppressionInterval = 0
        defer { withExtendedLifetime(quelle) {} }

        guard !gestoppt.load(ordering: .sequentiallyConsistent),
              let takt = CFRunLoopTimerCreateWithHandler(kCFAllocatorDefault, CFAbsoluteTimeGetCurrent(), 1.0 / 120, 0, 0, {
                  [unowned self] _ in self.tick()
              }) else {
            bereit.leave()
            return
        }
        CFRunLoopAddTimer(rl, takt, .commonModes)
        letztePruefung = ProcessInfo.processInfo.systemUptime
        scharf = true
        bereit.leave()

        // In Scheiben laufen, damit ein verpasstes CFRunLoopStop höchstens 0,25 s Verzug bringt.
        while !gestoppt.load(ordering: .sequentiallyConsistent) {
            _ = CFRunLoopRunInMode(.defaultMode, 0.25, false)
        }
        CFRunLoopTimerInvalidate(takt)
    }

    private func tick() {
        guard !gestoppt.load(ordering: .relaxed) else { return }
        let jetzt = ProcessInfo.processInfo.systemUptime
        if letzterTakt > 0 {
            zaehler.laengsterAbstand = max(zaehler.laengsterAbstand, jetzt - letzterTakt)
        }
        letzterTakt = jetzt

        if let ort = CGEvent(source: nil)?.location { pruefeLage(ort, zeit: jetzt) }

        if jetzt - letztePruefung >= 1 {
            schreibeMit()
            letztePruefung = jetzt
            zaehler = Zaehler()
        }
    }

    private func pruefeLage(_ ort: CGPoint, zeit: TimeInterval) {
        guard imPark(ort) else {
            vorher = ort
            return
        }
        guard case .setzen(let ziel) = regeln.pruefe(vorher: vorher, nachher: ort, zeit: zeit),
              !gestoppt.load(ordering: .relaxed) else { return }

        zaehler.treffer = Treffer(vorher: vorher, ort: ort, ziel: ziel)
        let fehler = CGWarpMouseCursorPosition(ziel)
        _ = CGAssociateMouseAndMouseCursorPosition(1)
        if fehler == .success {
            vorher = ziel
            zaehler.gesetzt += 1
        } else {
            zaehler.warpFehler += 1
        }
    }

    private func schreibeMit() {
        let z = zaehler
        // Jeder Warp-Versuch hinterlegt einen Treffer, auch wenn er fehlschlägt.
        guard let t = z.treffer else { return }
        func text(_ p: CGPoint) -> String { String(format: "(%.1f, %.1f)", p.x, p.y) }
        let abstand = String(format: "%.1f ms", z.laengsterAbstand * 1000)
        Protokoll.schreibe("Zeigerfang: zurückgesetzt \(z.gesetzt), Warp-Fehler \(z.warpFehler) — "
                           + "zuletzt vorher \(text(t.vorher)), Ort \(text(t.ort)), Ziel \(text(t.ziel)), "
                           + "längster Takt-Abstand \(abstand)")
    }

    /// Liegt der Punkt in irgendeinem Park-Rahmen?
    @inline(__always)
    private func imPark(_ p: CGPoint) -> Bool {
        var i = 0
        while i < parks.count {
            if parks[i].contains(p) { return true }
            i += 1
        }
        return false
    }
}
