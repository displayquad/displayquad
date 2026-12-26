// bildpruefer — beantwortet ohne root: "Nimmt der eingebaute Bildschirm gerade neue Bilder an?"
//
// Zähler: IOReport (private Bibliothek libIOReport), Gruppe "DCP" (= Bildschirm-Baustein des
// EINGEBAUTEN Bildschirms; externe heißen "DCPEXT0".."DCPEXT3"), Untergruppe "swap",
// Kanäle "subframes(0)".."subframes(24)". Summe der Deltas = übernommene Bilder im Messfenster.
// Gegenprobe: Untergruppe "scanout" (Ausgaben an das Panel) und "display stats"/"frame_count".
// Am Gerät gemessen 05.12.2026 (MacBook Pro M5 Max, macOS 27.2.1): Gruppe "DCP" hängt im
// Geräte-Baum unter dcp@8AE00000 (nicht dcpext*).
// Rohwerte idle/hell: IdleState/IOMFBBrightnessLevel des Gerätebaum-Eintrags IOMobileFramebufferShim mit
// IONameMatched "disp0,…" (eingebauter Bildschirm) — nur gelesen, gehen in kein Urteil ein.
//
// Einzelmessung: eingebauten Bildschirm finden → kleines randloses Blinkfenster (über der Bildschirmschoner-Ebene,
// kein Fokus) für --sekunden N zeigen → Zähler vorher/nachher → Urteil über TeilerKit.bildurteil → genau eine
// Ergebniszeile. Exit: 0 LEBT · 2 EINGEFROREN · 3 UNBESTIMMT (64 = falscher Aufruf).
// Ohne aktiven eingebauten Bildschirm (Deckel zu) misst die Einzelmessung einen echten externen Monitor
// (DCPEXT0…3, TeilerKit.bildurteilExtern), Zeile mit ` extern=<ID>`, nie EINGEFROREN.
// Fahrtenschreiber (--schreiber DATEI): je Sekunde eine angehängte Zeile mit den Rohwerten, Standbild-Wächter,
// Ende bei SIGTERM, SIGINT oder nach --minuten M, letzte Zeile ENDE.
// Ändert nichts an Auflösung, Anordnung, Helligkeit oder Farbe; legt keine Bildschirme an.

import AppKit
import CoreGraphics
import Darwin
import Foundation
import IOKit
import TeilerKit

// MARK: - IOReport über dlopen (private Bibliothek, liegt im System-Cache)

typealias FnCopyGroup = @convention(c) (CFString?, CFString?, UInt64, UInt64, UInt64) -> Unmanaged<CFDictionary>?
typealias FnCopyAll = @convention(c) (UInt64, UInt64) -> Unmanaged<CFDictionary>?
typealias FnMerge = @convention(c) (CFDictionary, CFDictionary, CFTypeRef?) -> Void
typealias FnCreateSub = @convention(c) (UnsafeMutableRawPointer?, CFMutableDictionary,
    UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>?, UInt64, CFTypeRef?) -> OpaquePointer?
typealias FnSamples = @convention(c) (OpaquePointer, CFMutableDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
typealias FnDelta = @convention(c) (CFDictionary, CFDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
typealias FnGetStr = @convention(c) (CFDictionary) -> Unmanaged<CFString>?
typealias FnSimple = @convention(c) (CFDictionary, Int32) -> Int64
typealias FnFormat = @convention(c) (CFDictionary) -> UInt8

struct IOReport {
    let copyGroup: FnCopyGroup, copyAll: FnCopyAll, merge: FnMerge, createSub: FnCreateSub
    let samples: FnSamples, delta: FnDelta
    let group: FnGetStr, subGroup: FnGetStr, name: FnGetStr
    let simple: FnSimple, format: FnFormat

    static func laden() -> IOReport? {
        guard let h = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW) else { return nil }
        func f<T>(_ n: String, _: T.Type) -> T? {
            guard let p = dlsym(h, n) else { return nil }
            return unsafeBitCast(p, to: T.self)
        }
        guard let a = f("IOReportCopyChannelsInGroup", FnCopyGroup.self),
              let b = f("IOReportCopyAllChannels", FnCopyAll.self),
              let c = f("IOReportMergeChannels", FnMerge.self),
              let d = f("IOReportCreateSubscription", FnCreateSub.self),
              let e = f("IOReportCreateSamples", FnSamples.self),
              let g = f("IOReportCreateSamplesDelta", FnDelta.self),
              let h1 = f("IOReportChannelGetGroup", FnGetStr.self),
              let h2 = f("IOReportChannelGetSubGroup", FnGetStr.self),
              let h3 = f("IOReportChannelGetChannelName", FnGetStr.self),
              let i = f("IOReportSimpleGetIntegerValue", FnSimple.self),
              let j = f("IOReportChannelGetFormat", FnFormat.self)
        else { return nil }
        return IOReport(copyGroup: a, copyAll: b, merge: c, createSub: d, samples: e, delta: g,
                        group: h1, subGroup: h2, name: h3, simple: i, format: j)
    }

    /// Kanäle eines Deltas/Samples als (Gruppe, Untergruppe, Name, Wert) — nur einfache Zähler (Format 1).
    func werte(_ dict: CFDictionary) -> [(String, String, String, Int64)] {
        guard let arr = (dict as NSDictionary)["IOReportChannels"] as? [NSDictionary] else { return [] }
        return arr.map { ch -> (String, String, String, Int64) in
            let cf = ch as CFDictionary
            let g = group(cf)?.takeUnretainedValue() as String? ?? ""
            let s = subGroup(cf)?.takeUnretainedValue() as String? ?? ""
            let n = name(cf)?.takeUnretainedValue() as String? ?? ""
            let v = format(cf) == 1 ? simple(cf, 0) : 0
            return (g, s, n, v)
        }
    }
}

/// Abo auf die DCP-Gruppen (eingebaut + extern). Rückgabe nil = ohne root/überhaupt nicht lesbar.
final class DCPAbo {
    let io: IOReport
    let sub: OpaquePointer
    let kanaele: CFMutableDictionary

    init?(io: IOReport, gruppen: [String]) {
        self.io = io
        var gesamt: CFMutableDictionary?
        for g in gruppen {
            guard let d = io.copyGroup(g as CFString, nil, 0, 0, 0)?.takeRetainedValue() else { continue }
            if let m = gesamt { io.merge(m, d, nil) }
            else { gesamt = CFDictionaryCreateMutableCopy(kCFAllocatorDefault, 0, d) }
        }
        guard let wunsch = gesamt else { return nil }
        var abonniert: Unmanaged<CFMutableDictionary>?
        guard let s = io.createSub(nil, wunsch, &abonniert, 0, nil), let ab = abonniert?.takeRetainedValue()
        else { return nil }
        sub = s
        kanaele = ab
    }

    func probe() -> CFDictionary? { io.samples(sub, kanaele, nil)?.takeRetainedValue() }
}

// MARK: - Auswertung eines Deltas

struct Zaehlung {
    var swap = [String: Int64]()        // je Gruppe: Summe subframes(*) der Untergruppe "swap"
    var scanout = [String: Int64]()     // je Gruppe: Summe der Untergruppe "scanout"
    var frames = [String: Int64]()      // je Gruppe: "display stats"/"frame_count"
    var updates = [String: Int64]()     // je Gruppe: "IO Reporting statistics"/"update count"

    /// Zähler der Gruppe in der Form der Urteilsregel (TeilerKit).
    func bildzaehler(_ g: String) -> Bildzaehler {
        Bildzaehler(swap: swap[g], scanout: scanout[g] ?? 0, updates: updates[g] ?? 0)
    }
}

func zaehle(_ io: IOReport, _ delta: CFDictionary) -> Zaehlung {
    var z = Zaehlung()
    for (g, s, n, v) in io.werte(delta) {
        switch (s, n) {
        case ("swap", _) where n.hasPrefix("subframes"): z.swap[g, default: 0] += v
        case ("scanout", _) where n.hasPrefix("subframes"): z.scanout[g, default: 0] += v
        case ("display stats", "frame_count"): z.frames[g, default: 0] += v
        case ("IO Reporting statistics", "update count"): z.updates[g, default: 0] += v
        default: break
        }
    }
    return z
}

// MARK: - Rohwerte des eingebauten Bildschirms aus dem Gerätebaum (nur gelesen)

/// IdleState und IOMFBBrightnessLevel des `IOMobileFramebufferShim` mit `IONameMatched` = "disp0…". Nicht lesbar → "?".
func panelWerte() -> (idle: String, hell: String) {
    func text(_ wert: CFTypeRef?) -> String? {
        switch wert {
        case let s as String: return s
        case let d as Data: return String(decoding: d.prefix(while: { $0 != 0 }), as: UTF8.self)
        case let a as [Any]: return a.lazy.compactMap { text($0 as CFTypeRef) }.first
        default: return nil
        }
    }
    func zahl(_ e: io_registry_entry_t, _ schluessel: String) -> String {
        guard let w = IORegistryEntryCreateCFProperty(e, schluessel as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? NSNumber else { return "?" }
        return "\(w.int64Value)"
    }
    var iter: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOMobileFramebufferShim"), &iter)
            == KERN_SUCCESS else { return ("?", "?") }
    defer { IOObjectRelease(iter) }
    while case let e = IOIteratorNext(iter), e != 0 {
        let name = text(IORegistryEntryCreateCFProperty(e, "IONameMatched" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue())
        if let name, name.hasPrefix("disp0") {
            let werte = (zahl(e, "IdleState"), zahl(e, "IOMFBBrightnessLevel"))
            IOObjectRelease(e)
            return werte
        }
        IOObjectRelease(e)
    }
    return ("?", "?")
}

/// Angehängte Rohwerte der Ergebniszeile: frames (DCP display stats/frame_count) · idle · hell.
func rohwerte(_ z: Zaehlung) -> String {
    let p = panelWerte()
    return "frames=\(z.frames["DCP"].map { "\($0)" } ?? "?") idle=\(p.idle) hell=\(p.hell)"
}

// MARK: - Bildschirme

func aktiveBildschirme() -> [CGDirectDisplayID] {
    var anzahl: UInt32 = 0
    var ids = [CGDirectDisplayID](repeating: 0, count: 16)
    guard CGGetActiveDisplayList(16, &ids, &anzahl) == .success else { return [] }
    return Array(ids.prefix(Int(anzahl)))
}

func eingebauterBildschirm() -> CGDirectDisplayID? {
    aktiveBildschirme().first(where: { CGDisplayIsBuiltin($0) != 0 })
}

/// Ersatzziel ohne aktiven eingebauten Bildschirm (Deckel zu): erster echter externer Monitor, keine gedachten Bereiche.
func externerBildschirm() -> CGDirectDisplayID? {
    aktiveBildschirme().first(where: { CGDisplayIsBuiltin($0) == 0 && CGDisplayVendorNumber($0) != Kennung.hersteller })
}

func nsScreen(_ id: CGDirectDisplayID) -> NSScreen? {
    NSScreen.screens.first(where: {
        ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
    })
}

/// Randloses Blinkfeld: über den Bild-Fenstern der App und der Rückfrage (`.screenSaver`), auf der Ebene des Vorhangs
/// (`.screenSaver + 1`), unter dem Hinweisfenster (+ 2; es sitzt oben rechts, der Hinweis in der Mitte), kein Fokus. Vorgabe 16 Punkte (`--groesse`).
func blinkfeld(_ rahmen: NSRect) -> NSWindow {
    let w = NSWindow(contentRect: rahmen, styleMask: .borderless, backing: .buffered, defer: false)
    w.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
    w.ignoresMouseEvents = true
    w.hasShadow = false
    w.isReleasedWhenClosed = false
    w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
    w.backgroundColor = .systemRed
    return w
}

// MARK: - Aufrufparameter

func falscherAufruf(_ text: String) -> Never {
    FileHandle.standardError.write((text + "\n").data(using: .utf8)!)
    exit(64)
}

var sekunden = 3.0
var mitFenster = true
var nurKanaele = false
var ausfuehrlich = false
var groesse = 16
var schreiberDatei: String?
var minuten: Double?
var args = Array(CommandLine.arguments.dropFirst())
while !args.isEmpty {
    let a = args.removeFirst()
    switch a {
    case "--sekunden":
        guard let v = args.first.flatMap(Double.init), v > 0, v <= 60 else {
            falscherAufruf("--sekunden braucht eine Zahl zwischen 0 und 60")
        }
        sekunden = v; args.removeFirst()
    case "--groesse":
        guard let v = args.first.flatMap(Int.init), v >= 4, v <= 200 else {
            falscherAufruf("--groesse braucht eine ganze Zahl von 4 bis 200 (Kantenlaenge in Punkten)")
        }
        groesse = v; args.removeFirst()
    case "--schreiber":
        guard let v = args.first, !v.isEmpty, !v.hasPrefix("-") else {
            falscherAufruf("--schreiber braucht einen Dateinamen")
        }
        schreiberDatei = v; args.removeFirst()
    case "--minuten":
        guard let v = args.first.flatMap(Double.init), v > 0, v <= 120 else {
            falscherAufruf("--minuten braucht eine Zahl groesser 0 bis hoechstens 120")
        }
        minuten = v; args.removeFirst()
    case "--ohne-fenster": mitFenster = false
    case "--kanaele": nurKanaele = true
    case "-v", "--ausfuehrlich": ausfuehrlich = true
    case "-h", "--hilfe", "--help":
        print("""
        bildpruefer [--sekunden N] [--ohne-fenster] [--kanaele] [-v]
          prüft, ob der eingebaute Bildschirm neue Bilder übernimmt (IOReport DCP/swap).
          Ohne aktiven eingebauten Bildschirm misst sie einen echten externen Monitor (DCPEXT0…3), Zeile mit extern=<ID>, nie EINGEFROREN.
          Ergebnis: LEBT (0) · EINGEFROREN (2) · UNBESTIMMT (3)
          -v  zusätzlich je Bildschirm-Baustein die Zählerstände auf stderr
          --groesse N  Kantenlänge des Blinkfelds in Punkten (4…200, Vorgabe 16)
        bildpruefer --schreiber DATEI [--minuten M]
          Fahrtenschreiber: je Sekunde eine Zeile an DATEI anhängen (Vorgabe 45, höchstens 120 Minuten);
          Ende bei SIGTERM, SIGINT oder nach M Minuten, letzte Zeile ENDE.
        """)
        exit(0)
    default:
        print("UNBESTIMMT unbekannter-Schalter \(a)"); exit(3)
    }
}
if minuten != nil && schreiberDatei == nil { falscherAufruf("--minuten gilt nur mit --schreiber") }

// Harte Höchstzeit, unabhängig vom AppKit-Zeitgeber: SIGALRM beendet den Prozess (Auswerter sehen dann UNBESTIMMT).
let schreiberMinuten = minuten ?? 45
if schreiberDatei != nil {
    alarm(UInt32((schreiberMinuten * 60).rounded(.up)) + 30)
} else {
    alarm(UInt32(sekunden.rounded(.up)) + 10)
}

func ende(_ zeile: String, _ code: Int32) -> Never {
    print(zeile)
    fflush(stdout)
    exit(code)
}

guard let io = IOReport.laden() else { ende("UNBESTIMMT libIOReport-nicht-ladbar", 3) }

// MARK: --kanaele: alle Bildschirm-bezogenen Kanäle auflisten (zum Nachvollziehen)

if nurKanaele {
    guard let all = io.copyAll(0, 0)?.takeRetainedValue(),
          let arr = (all as NSDictionary)["IOReportChannels"] as? [NSDictionary] else {
        ende("UNBESTIMMT Kanalliste-leer", 3)
    }
    var zeilen = [String: Int]()
    for ch in arr {
        let cf = ch as CFDictionary
        let g = io.group(cf)?.takeUnretainedValue() as String? ?? ""
        let s = io.subGroup(cf)?.takeUnretainedValue() as String? ?? ""
        let n = io.name(cf)?.takeUnretainedValue() as String? ?? ""
        let t = (g + " " + s).lowercased()
        guard g.hasPrefix("DCP") || t.contains("swap") || t.contains("scanout") else { continue }
        guard ["swap", "scanout", "display stats", "IO Reporting statistics"].contains(s) else { continue }
        let n2 = n.hasPrefix("subframes(") ? "subframes(0..24)" : n
        zeilen["\(g) | \(s) | \(n2)", default: 0] += 1
    }
    let treiber = "Gruppe DCP = eingebauter Bildschirm (dcp), DCPEXT0..3 = externe Anschlüsse (dcpext0..3)"
    for k in zeilen.keys.sorted() { print("\(k)  [\(zeilen[k]!) Kanal/Kanäle]") }
    print("# \(treiber)")
    exit(0)
}

let gruppen = ["DCP", "DCPEXT0", "DCPEXT1", "DCPEXT2", "DCPEXT3"]
let app = NSApplication.shared
app.setActivationPolicy(.accessory)   // kein Dock-Symbol, nimmt keinen Fokus
let farben: [NSColor] = [.systemRed, .systemBlue, .systemGreen, .systemYellow]

// MARK: - Betriebsart Fahrtenschreiber

/// Je Sekunde eine Zeile; Wächter nur, solange das eigene Blinkfeld auf einem aktiven eingebauten Bildschirm lag.
final class Fahrtenschreiber {
    let io: IOReport
    let abo: DCPAbo
    let fd: Int32
    let mitFeld: Bool
    var vorher: CFDictionary
    var waechter = Standwaechter()
    var feld: NSWindow?
    var feldLagAufEingebautem = false
    var schritt = 0
    var timer: [Timer] = []
    var signale: [DispatchSourceSignal] = []
    let uhr: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    init(io: IOReport, abo: DCPAbo, fd: Int32, mitFeld: Bool, vorher: CFDictionary) {
        self.io = io; self.abo = abo; self.fd = fd; self.mitFeld = mitFeld; self.vorher = vorher
    }

    func schreibe(_ text: String) {
        let zeile = "\(uhr.string(from: Date())) \(text)\n"
        zeile.utf8CString.withUnsafeBufferPointer { p in
            _ = Darwin.write(fd, p.baseAddress, p.count - 1)   // ohne die abschließende Null
        }
        fsync(fd)   // bei einem Absturz soll jede Sekunde auf der Platte stehen
    }

    func beenden(_ grund: String) -> Never {
        timer.forEach { $0.invalidate() }
        feld?.orderOut(nil)
        schreibe("ENDE \(grund)")
        close(fd)
        exit(0)
    }

    /// Legt das Blinkfeld (6 Punkte) für die nächste Sekunde auf den eingebauten Bildschirm — oder nimmt es weg.
    func feldLegen() {
        guard mitFeld, let id = eingebauterBildschirm(), let screen = nsScreen(id) else {
            feld?.orderOut(nil)
            feldLagAufEingebautem = false
            return
        }
        let k: CGFloat = 6
        let vf = screen.visibleFrame
        let rahmen = NSRect(x: vf.maxX - k - 2, y: vf.minY + 2, width: k, height: k)
        if feld == nil { feld = blinkfeld(rahmen) }
        feld?.setFrame(rahmen, display: true)
        feld?.orderFrontRegardless()
        feldLagAufEingebautem = true
    }

    func sekunde() {
        guard let jetzt = abo.probe() else { schreibe("FEHLER IOReport-Probe-leer"); feldLegen(); return }
        defer { vorher = jetzt }
        guard let d = io.delta(vorher, jetzt, nil)?.takeRetainedValue() else {
            schreibe("FEHLER IOReport-Delta-leer"); feldLegen(); return
        }
        let z = zaehle(io, d)
        let dcp = z.bildzaehler("DCP")
        let p = panelWerte()
        var teile = ["DCP swap=\(dcp.swap.map { "\($0)" } ?? "?") scanout=\(dcp.scanout) upd=\(dcp.updates) "
                     + "frames=\(z.frames["DCP"].map { "\($0)" } ?? "?") idle=\(p.idle) hell=\(p.hell)"]
        for (nr, g) in gruppen.dropFirst().enumerated() where (z.updates[g] ?? 0) > 0 {
            teile.append("EXT\(nr) swap=\(z.swap[g].map { "\($0)" } ?? "?") scanout=\(z.scanout[g] ?? 0)")
        }
        teile.append("bildschirme=\(aktiveBildschirme().count)")
        schreibe(teile.joined(separator: " | "))

        if feldLagAufEingebautem && eingebauterBildschirm() != nil {
            switch waechter.sekunde(dcp) {
            case .verdacht?:
                schreibe("VERDACHT-STANDBILD")
                NSSound.beep()
            case .wiederLebt?:
                schreibe("WIEDER-LEBT")
            case nil:
                break
            }
        } else {
            // Blinkfeld verloren: Zähler auf 0, ein gemeldeter Verdacht bleibt offen
            // (Regel des Wächters für swap == nil: Zähler 0, laufender Verdacht bleibt bestehen).
            _ = waechter.sekunde(Bildzaehler(swap: nil, scanout: 0, updates: 1))
        }
        feldLegen()
    }

    func starten(minuten: Double) {
        for s in [SIGTERM, SIGINT] {
            signal(s, SIG_IGN)
            let q = DispatchSource.makeSignalSource(signal: s, queue: .main)
            q.setEventHandler { [unowned self] in self.beenden(s == SIGTERM ? "SIGTERM" : "SIGINT") }
            q.resume()
            signale.append(q)
        }
        feldLegen()
        timer.append(Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [unowned self] _ in
            self.schritt += 1
            self.feld?.backgroundColor = farben[self.schritt % farben.count]
            self.feld?.displayIfNeeded()
        })
        timer.append(Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [unowned self] _ in
            self.sekunde()
        })
        timer.append(Timer.scheduledTimer(withTimeInterval: minuten * 60, repeats: false) { [unowned self] _ in
            self.beenden("nach \(minuten) min")
        })
    }
}

if let datei = schreiberDatei {
    let fd = open(datei, O_WRONLY | O_APPEND | O_CREAT, 0o644)
    if fd < 0 { falscherAufruf("--schreiber: Datei nicht schreibbar: \(datei)") }
    guard let abo = DCPAbo(io: io, gruppen: gruppen), let vorher = abo.probe() else {
        FileHandle.standardError.write("IOReport-DCP-nicht-abonnierbar\n".data(using: .utf8)!)
        exit(3)
    }
    let schreiber = Fahrtenschreiber(io: io, abo: abo, fd: fd, mitFeld: mitFenster, vorher: vorher)
    schreiber.starten(minuten: schreiberMinuten)
    app.run()
    exit(0)
}

// MARK: - Einzelmessung: eingebauten Bildschirm finden

// Ersatzweg: ohne eingebauten Bildschirm ein echter externer Monitor als Ziel. Eine einzige Abfrage für Ziel und
// Messpfad — sonst könnte ein Zuklappen zwischen zwei Abfragen Blinkfeld und Urteil auseinanderlaufen lassen.
let eingebaut = eingebauterBildschirm()
let extern = eingebaut == nil
guard let ziel = eingebaut ?? externerBildschirm() else {
    ende("UNBESTIMMT kein-aktiver-eingebauter-Bildschirm (Deckel zu oder Bildschirm aus?)", 3)
}

// MARK: Zähler abonnieren

guard let abo = DCPAbo(io: io, gruppen: gruppen) else {
    ende("UNBESTIMMT IOReport-DCP-nicht-abonnierbar", 3)
}

// MARK: Blinkfenster + Messung

var fenster: NSWindow?
var takt: Timer?
if mitFenster {
    guard let screen = nsScreen(ziel) else {
        ende(extern ? "UNBESTIMMT extern-ohne-NSScreen extern=\(ziel)" : "UNBESTIMMT eingebauter-Bildschirm-ohne-NSScreen", 3)
    }
    let k = CGFloat(groesse)
    let vf = screen.visibleFrame
    fenster = blinkfeld(NSRect(x: vf.maxX - k - 8, y: vf.maxY - k - 8, width: k, height: k))
}

var schritt = 0

guard let vorher = abo.probe() else { ende("UNBESTIMMT IOReport-Probe-vorher-leer", 3) }
let start = Date()
fenster?.orderFrontRegardless()
if let w = fenster {
    takt = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
        schritt += 1
        w.backgroundColor = farben[schritt % farben.count]
        w.displayIfNeeded()
    }
}

Timer.scheduledTimer(withTimeInterval: sekunden, repeats: false) { _ in
    takt?.invalidate()
    guard let nachher = abo.probe() else { ende("UNBESTIMMT IOReport-Probe-nachher-leer", 3) }
    let dauer = Date().timeIntervalSince(start)
    fenster?.orderOut(nil)
    guard let d = io.delta(vorher, nachher, nil)?.takeRetainedValue() else {
        ende("UNBESTIMMT IOReport-Delta-leer", 3)
    }
    let z = zaehle(io, d)
    let s = String(format: "%.1f", dauer)
    if ausfuehrlich {
        for g in gruppen where z.swap[g] != nil || z.scanout[g] != nil {
            FileHandle.standardError.write(
                "\(g): swap=\(z.swap[g] ?? 0) scanout=\(z.scanout[g] ?? 0) frame_count=\(z.frames[g] ?? 0) update_count=\(z.updates[g] ?? 0)\n"
                    .data(using: .utf8)!)
        }
    }
    if extern {
        let swaps = ["DCPEXT0", "DCPEXT1", "DCPEXT2", "DCPEXT3"].map { z.swap[$0] }
        let summe = swaps.compactMap { $0 }.reduce(0, +)
        let eb = bildurteilExtern(swaps)
        let zeile: String
        switch eb {
        case .lebt: zeile = "LEBT uebernommen=\(summe) in \(s) s extern=\(ziel)"
        case .unbestimmt("Kanal-EXT/swap-fehlt"): zeile = "UNBESTIMMT Kanal-EXT/swap-fehlt extern=\(ziel)"
        default: zeile = "UNBESTIMMT uebernommen=0 in \(s) s (extern: keine Uebernahme) extern=\(ziel)"
        }
        ende(zeile, eb.exitcode)
    }
    let bz = z.bildzaehler("DCP")
    let befund = bildurteil(bz, bildwechselErzwungen: mitFenster)
    let zusatz = "scanout=\(bz.scanout)"
    // Vorderteil der Zeile wie bisher; das Urteil (und damit der Ausgang) kommt allein aus bildurteil.
    let vorn: String
    switch befund {
    case .lebt:
        vorn = "LEBT uebernommen=\(bz.swap ?? 0) in \(s) s \(zusatz)"
    case .eingefroren:
        vorn = "EINGEFROREN uebernommen=0 in \(s) s \(zusatz)"
    case .unbestimmt(let grund):
        if bz.swap == nil {
            vorn = "UNBESTIMMT Kanal-DCP/swap-fehlt"
        } else if bz.updates == 0 {
            vorn = "UNBESTIMMT uebernommen=0 in \(s) s (DCP-Bericht nicht aufgefrischt)"
        } else if bz.scanout == 0 {
            vorn = "UNBESTIMMT uebernommen=0 scanout=0 in \(s) s (Bildschirm aus oder Zaehler steht)"
        } else if !mitFenster {
            vorn = "UNBESTIMMT uebernommen=0 in \(s) s \(zusatz) (ohne Fenster: kein Bildwechsel erzwungen)"
        } else {
            vorn = "UNBESTIMMT uebernommen=0 in \(s) s \(zusatz) (\(grund))"
        }
    }
    ende("\(vorn) \(rohwerte(z))", befund.exitcode)
}

app.run()
