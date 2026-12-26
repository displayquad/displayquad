// Ausgabe.swift — zeigt die Bilder der Bereiche in einem randlosen Fenster auf dem geparkten Monitor (Aufgabe C).
// Je Bereich eine Bildebene (CALayer) mit der IOSurface des jüngsten Bilds als Inhalt — kein Metal.
// Vorgehen für das Fenster angelehnt an Refract (OutputWindowController), eigener Code.
//
// Festlegungen:
// - `neuesBild` darf aus jedem Thread gerufen werden (Fach „jüngstes Bild“ je Bereich, mit Sperre);
//   alles andere läuft auf dem Hauptthread.
// - Ein Takt (Display-Link des Monitors, RunLoop-Modus `.common` — läuft auch bei offenem Menü) übernimmt die Fächer,
//   setzt die Zeigerebene und zählt je Sekunde die Bilder aller Bereiche. Die Protokollzeile dazu (EINE für alle Bereiche)
//   kommt nur in den ersten 10 s, bei einer Takt-Lücke und sonst einmal je Minute (dann für die letzte Sekunde).
// - `alleBereicheHabenBild` wird true, sobald jeder Bereich mindestens ein gültiges Bild GEZEIGT hat, und bleibt dann true.
// - Gültig = Oberflächengröße == Bereichspixel, contentRect == volle Fläche (Punkte), scaleFactor == Faktor.
//   Ungültige Bilder werden gezeigt und protokolliert (bei jedem Wechsel des Grundes), zählen aber nicht.
import AppKit
import CoreGraphics
import CoreMedia
import CoreVideo
import QuartzCore
import ScreenCaptureKit
import TeilerKit

enum Ausgabefehler: LocalizedError {
    case monitorFehlt(CGDirectDisplayID)
    case fensterFalsch(String)
    case ebeneRechnetVonUnten

    // Technische Fehlertexte: nur fürs Protokoll — im Fenster steht `T.bilduebertragungGescheitert`.
    var errorDescription: String? {
        switch self {
        case let .monitorFehlt(id): return "Bildausgabe: Monitor \(id) nicht gefunden"
        case let .fensterFalsch(text): return "Bildausgabe: Fenster liegt nicht exakt auf dem Monitor (\(text))"
        case .ebeneRechnetVonUnten: return "Bildausgabe: Die Bild-Ebene rechnet von unten statt von oben"
        }
    }
}

/// Ansicht, deren Ebene von oben rechnet (y wächst nach unten). AppKit verwaltet `isGeometryFlipped` der Ebene einer
/// Ansicht selbst und richtet es nach `isFlipped`; ein an der Ebene vorab gesetztes `true` stellt AppKit bei einer
/// gewöhnlichen NSView auf false zurück. Gemessen 07.12.2026 (macOS 27.2.1): Kacheln und eigener Zeiger lagen dadurch
/// senkrecht gespiegelt — der gezeichnete Zeiger lief „verkehrt herum“, der Klick ging daneben.
private final class AnsichtVonOben: NSView {
    override var isFlipped: Bool { true }
}

/// Randloses Fenster, das nie Fokus nimmt und dessen Rahmen AppKit nicht auf einen anderen Bildschirm schiebt.
private final class Ausgabefenster: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Ziel des Display-Links (braucht ein NSObject mit @objc-Methode); leitet an die Ausgabe weiter, ohne sie festzuhalten.
@MainActor private final class Taktziel: NSObject {
    weak var ausgabe: Ausgabe?
    @objc func takt(_ link: CADisplayLink) { ausgabe?.takt() }
}

@MainActor final class Ausgabe {
    private let monitorID: CGDirectDisplayID
    private var aufteilung: Aufteilung
    private var abbildung: Abbildung
    private let faktor: Int
    nonisolated private let faecher: Faecher

    private var fenster: Ausgabefenster?
    private var bildebenen: [CALayer] = []        // gleiche Reihenfolge wie `aufteilung.bereiche`
    private var gezeigt: [CMSampleBuffer?] = []   // hält die gezeigte Probe (und damit ihre IOSurface), bis sie ersetzt ist
    private var hatGueltigesGezeigt: [Bool] = []
    private var gezeigtZaehler: [Int] = []
    private var zeiger: Zeigerebene?
    private var link: CADisplayLink?
    private let taktziel = Taktziel()
    private var letzteZaehlung: TimeInterval = 0      // jede Sekunde: Zähler abgeholt und auf 0
    private var letzteZaehlerzeile: TimeInterval = 0  // zuletzt ins Protokoll geschrieben
    private var geoeffnet: TimeInterval = 0
    // Takt-Lücken (Stocken messen, plaene/feinschliff-und-dreier.md (4)): Abstand zweier Takte > `luckenGrenze`.
    private var letzterTakt: TimeInterval = -1
    private var lueckenAnzahl = 0
    private var laengsteLuecke: TimeInterval = 0
    private static let lueckenGrenze: TimeInterval = 0.05
    private var geschlossen = false

    private(set) var alleBereicheHabenBild = false
    var bereitschaft: (() -> Void)?               // ruft G, sobald alleBereicheHabenBild true wird
    var eigenerZeiger = false {
        didSet { if !eigenerZeiger { zeiger?.verstecke() } }
    }

    init(monitorID: CGDirectDisplayID, aufteilung: Aufteilung) {
        self.monitorID = monitorID
        self.aufteilung = aufteilung
        self.abbildung = Abbildung(aufteilung)
        self.faktor = max(1, aufteilung.monitor.faktor)
        self.faecher = Faecher(aufteilung.bereiche.map {
            Faecher.Erwartung(nummer: $0.nummer, pixel: $0.pixel, punkte: $0.rahmen.size, faktor: max(1, aufteilung.monitor.faktor))
        })
        let n = aufteilung.bereiche.count
        gezeigt = Array(repeating: nil, count: n)
        hatGueltigesGezeigt = Array(repeating: false, count: n)
        gezeigtZaehler = Array(repeating: 0, count: n)
    }

    /// Der Rahmen des Monitors, frisch aus CoreGraphics (Weltkoordinaten) → AppKit: y = Haupthöhe − CG-maxY.
    private func zielrahmen() throws -> NSRect {
        let cg = CGDisplayBounds(monitorID)
        guard cg.width > 0, cg.height > 0 else { throw Ausgabefehler.monitorFehlt(monitorID) }
        return NSRect(x: cg.minX, y: CGDisplayBounds(CGMainDisplayID()).height - cg.maxY, width: cg.width, height: cg.height)
    }

    /// Dieselben Bereiche in neuer Lage (Deckel, Leihe): Zeiger und Fenster rücken nach; Kacheln, Bilder und Takt laufen weiter.
    func setze(_ neu: Aufteilung) throws {
        aufteilung = neu
        abbildung = Abbildung(neu)
        zeiger?.abbildung = abbildung
        try setze()
    }

    /// Legt das offene Fenster genau auf seinen Monitor und prüft es. Wirft (und schließt), wenn es dort nicht liegt.
    private func setze() throws {
        guard let f = fenster, !geschlossen else { return }
        let ziel = try zielrahmen()
        f.setFrame(ziel, display: true)
        f.orderFrontRegardless()
        let istID = f.screen.flatMap { Self.anzeigeID($0) }
        let rahmen = f.frame
        let passt = abs(rahmen.minX - ziel.minX) < 0.5 && abs(rahmen.minY - ziel.minY) < 0.5
            && abs(rahmen.width - ziel.width) < 0.5 && abs(rahmen.height - ziel.height) < 0.5
        guard istID == monitorID, passt else {
            let text = "Soll Monitor \(monitorID) \(NSStringFromRect(ziel)), ist Monitor \(istID.map { "\($0)" } ?? "keiner") "
                + NSStringFromRect(rahmen)
            Protokoll.schreibe("Ausgabe: \(text)")
            schliesse()
            throw Ausgabefehler.fensterFalsch(text)
        }
    }

    /// Öffnet das Fenster auf dem Monitor und startet den Takt. Wirft, wenn das Fenster nicht exakt auf dem Monitor liegt.
    func zeige() throws {
        guard fenster == nil, !geschlossen else { return }
        guard let bildschirm = Self.bildschirm(monitorID) else { throw Ausgabefehler.monitorFehlt(monitorID) }

        let ziel = try zielrahmen()
        let f = Ausgabefenster(contentRect: ziel, styleMask: [.borderless], backing: .buffered, defer: false)
        f.isReleasedWhenClosed = false
        f.backgroundColor = .black
        f.isOpaque = true
        f.hasShadow = false
        f.ignoresMouseEvents = true
        f.hidesOnDeactivate = false
        f.isMovable = false
        f.isExcludedFromWindowsMenu = true
        f.animationBehavior = .none
        f.level = .screenSaver
        f.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]

        // Wurzelebene mit y nach unten — so gelten `bereich.kachel` und `aufMonitor` unverändert. Die Spiegelung setzt
        // AppKit, weil die Ansicht `AnsichtVonOben` ist (siehe dort); unten wird nachgeprüft, dass sie wirklich gilt.
        let wurzel = CALayer()
        wurzel.backgroundColor = CGColor(gray: 0, alpha: 1)
        wurzel.contentsScale = CGFloat(faktor)
        let gefiltert = aufteilung.stufe != .wieHeute     // wie heute: Bild und Kachel pixelgleich → ohne Glätten
        let filter: CALayerContentsFilter = gefiltert ? .linear : .nearest
        bildebenen = aufteilung.bereiche.map { b in
            let e = CALayer()
            e.frame = b.kachel
            e.contentsScale = CGFloat(faktor)
            e.contentsGravity = .resize
            e.magnificationFilter = filter
            e.minificationFilter = filter
            e.backgroundColor = CGColor(gray: 0, alpha: 1)
            e.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "frame": NSNull()]
            wurzel.addSublayer(e)
            return e
        }
        let z = Zeigerebene(abbildung: abbildung, faktor: faktor, gefiltert: gefiltert)
        wurzel.addSublayer(z.ebene)
        zeiger = z

        let ansicht = AnsichtVonOben(frame: NSRect(origin: .zero, size: ziel.size))
        ansicht.layer = wurzel                    // Ebene zuerst setzen, dann wantsLayer: die Ansicht hostet unsere Ebene
        ansicht.wantsLayer = true
        f.contentView = ansicht
        fenster = f

        try setze()
        // Prüfen: Die Ebene rechnet wirklich von oben — sonst lägen Kacheln und Zeiger senkrecht gespiegelt.
        guard wurzel.isGeometryFlipped else {
            Protokoll.schreibe("Ausgabe: Bild-Ebene rechnet von unten (isGeometryFlipped = false) — keine Teilung")
            schliesse()
            throw Ausgabefehler.ebeneRechnetVonUnten
        }

        // Ein Takt im Rhythmus des Monitors; `.common` → läuft auch bei offenem Menü.
        taktziel.ausgabe = self
        let l = bildschirm.displayLink(target: taktziel, selector: #selector(Taktziel.takt(_:)))
        l.add(to: .main, forMode: .common)
        link = l
        geoeffnet = ProcessInfo.processInfo.systemUptime
        letzteZaehlung = geoeffnet
        letzteZaehlerzeile = geoeffnet
        Protokoll.schreibe("Ausgabe: Fenster auf Monitor \(monitorID) \(NSStringFromRect(ziel)), \(bildebenen.count) Bereiche, "
                           + "Filter \(gefiltert ? "linear" : "nearest"), eigener Zeiger \(eigenerZeiger ? "an" : "aus")")
    }

    /// Legt ein Bild ins Fach „jüngstes Bild“ des Bereichs. Aus jedem Thread.
    nonisolated func neuesBild(bereich: Int, _ probe: CMSampleBuffer) {
        if let meldung = faecher.lege(nummer: bereich, probe) { Protokoll.schreibe("Ausgabe: \(meldung)") }
    }

    /// Für den Vorhang bleiben das Fenster und die zuletzt gezeigten Proben bis zum Schließen erhalten.
    func friere() -> NSWindow? {
        guard !geschlossen, alleBereicheHabenBild, let fenster else { return nil }
        halteAn()
        return fenster
    }

    private func halteAn() {
        guard !geschlossen else { return }
        if letzterTakt >= 0 {
            let seitTakt = ProcessInfo.processInfo.systemUptime - letzterTakt   // Hänger unmittelbar vor dem Anhalten
            if seitTakt > Self.lueckenGrenze { lueckenAnzahl += 1; laengsteLuecke = max(laengsteLuecke, seitTakt) }
            if lueckenAnzahl > 0 { Protokoll.schreibe("Ausgabe: zuletzt " + lueckenText) }
        }
        lueckenAnzahl = 0
        geschlossen = true
        faecher.schliesse()
        link?.invalidate()
        link = nil
        taktziel.ausgabe = nil
        zeiger?.verstecke()
    }

    /// Schließt auch nach dem Einfrieren das Fenster und gibt die Bilder frei. Mehrfach aufrufbar.
    func schliesse() {
        halteAn()
        if let f = fenster {
            f.orderOut(nil)
            f.close()
            fenster = nil
            Protokoll.schreibe("Ausgabe: Fenster auf Monitor \(monitorID) geschlossen")
        }
        bildebenen.forEach { $0.contents = nil }
        gezeigt = gezeigt.map { _ in nil }
    }

    // MARK: Takt

    fileprivate func takt() {
        guard !geschlossen, fenster != nil else { return }
        let eintritt = ProcessInfo.processInfo.systemUptime   // monoton
        if letzterTakt >= 0, eintritt - letzterTakt > Self.lueckenGrenze {
            lueckenAnzahl += 1
            laengsteLuecke = max(laengsteLuecke, eintritt - letzterTakt)
        }
        letzterTakt = eintritt
        let neue = faecher.nimm()

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for n in neue where n.index < bildebenen.count {
            if let puffer = CMSampleBufferGetImageBuffer(n.probe),
               let flaeche = CVPixelBufferGetIOSurface(puffer)?.takeUnretainedValue() {
                bildebenen[n.index].contents = flaeche
                gezeigt[n.index] = n.probe           // alte Probe erst jetzt freigeben
                gezeigtZaehler[n.index] += 1
                if n.gueltig { hatGueltigesGezeigt[n.index] = true }
            }
        }
        if eigenerZeiger { zeiger?.aktualisiere() } else { zeiger?.verstecke() }
        CATransaction.commit()

        if !alleBereicheHabenBild, !hatGueltigesGezeigt.isEmpty, hatGueltigesGezeigt.allSatisfy({ $0 }) {
            alleBereicheHabenBild = true
            Protokoll.schreibe("Ausgabe: alle \(hatGueltigesGezeigt.count) Bereiche haben ein gültiges Bild")
            bereitschaft?()
        }

        let jetzt = ProcessInfo.processInfo.systemUptime
        if jetzt - letzteZaehlung >= 1 {
            let dauer = jetzt - letzteZaehlung
            letzteZaehlung = jetzt
            let empfangen = faecher.holeZaehler()
            let gezeigtJetzt = gezeigtZaehler
            gezeigtZaehler = gezeigtZaehler.map { _ in 0 }
            guard jetzt - geoeffnet <= 10 || lueckenAnzahl > 0 || jetzt - letzteZaehlerzeile >= 60 else { return }
            letzteZaehlerzeile = jetzt
            let teile = aufteilung.bereiche.indices.map { i -> String in
                let e = i < empfangen.count ? empfangen[i] : (bilder: 0, ungueltig: 0)
                var t = "B\(aufteilung.bereiche[i].nummer) \(e.bilder) (gezeigt \(gezeigtJetzt[i]))"
                if e.ungueltig > 0 { t += " ungültig \(e.ungueltig)" }
                return t
            }
            var zeile = "Bildzähler in \(String(format: "%.2f", dauer)) s: " + teile.joined(separator: " · ")
            if lueckenAnzahl > 0 { zeile += " · " + lueckenText; lueckenAnzahl = 0; laengsteLuecke = 0 }
            Protokoll.schreibe(zeile)
        }
    }

    // MARK: Hilfen

    private var lueckenText: String {
        "Takt-Lücken \(lueckenAnzahl) (längste \(Int((laengsteLuecke * 1000).rounded())) ms)"
    }

    private static func anzeigeID(_ s: NSScreen) -> CGDirectDisplayID? {
        (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    private static func bildschirm(_ id: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first { anzeigeID($0) == id }
    }
}

/// Die Fächer „jüngstes Bild“ aller Bereiche — aus jedem Thread beschreibbar, vom Takt geleert.
private final class Faecher: @unchecked Sendable {
    struct Erwartung { let nummer: Int; let pixel: CGSize; let punkte: CGSize; let faktor: Int }

    private struct Fach {
        let erwartung: Erwartung
        var juengstes: CMSampleBuffer?
        var gueltig = false
        var bilder = 0                            // empfangen seit der letzten Zählung
        var ungueltig = 0
        var letzterGrund: String?                 // zuletzt protokollierter Grund (nil = gültig)
    }

    private let sperre = NSLock()
    private var faecher: [Fach]
    private let index: [Int: Int]                 // Bereichsnummer → Fach
    private var zu = false

    init(_ erwartungen: [Erwartung]) {
        faecher = erwartungen.map { Fach(erwartung: $0) }
        index = Dictionary(erwartungen.enumerated().map { ($1.nummer, $0) }, uniquingKeysWith: { erster, _ in erster })
    }

    /// Legt das Bild ab; liefert eine Protokollzeile, wenn sich die Gültigkeit (bzw. ihr Grund) geändert hat.
    func lege(nummer: Int, _ probe: CMSampleBuffer) -> String? {
        guard let i = index[nummer] else { return "Bild für unbekannten Bereich \(nummer) übergangen" }
        sperre.lock()
        let erwartung = faecher[i].erwartung
        sperre.unlock()
        let grund = Self.abweichung(probe, erwartung)   // außerhalb der Sperre rechnen
        sperre.lock()
        defer { sperre.unlock() }
        guard !zu else { return nil }
        faecher[i].juengstes = probe
        faecher[i].gueltig = grund == nil
        faecher[i].bilder += 1
        if grund != nil { faecher[i].ungueltig += 1 }
        guard grund != faecher[i].letzterGrund else { return nil }
        faecher[i].letzterGrund = grund
        return grund.map { "Bereich \(nummer): ungültiges Bild — \($0)" } ?? "Bereich \(nummer): Bild gültig"
    }

    /// Nimmt alle neuen Bilder heraus (das Fach wird leer; der Takt hält die Probe, bis sie ersetzt ist).
    func nimm() -> [(index: Int, probe: CMSampleBuffer, gueltig: Bool)] {
        sperre.lock()
        defer { sperre.unlock() }
        var neue: [(index: Int, probe: CMSampleBuffer, gueltig: Bool)] = []
        for i in faecher.indices {
            if let p = faecher[i].juengstes {
                neue.append((i, p, faecher[i].gueltig))
                faecher[i].juengstes = nil
            }
        }
        return neue
    }

    /// Bilder je Bereich seit dem letzten Abholen (gleiche Reihenfolge wie die Bereiche); setzt zurück.
    func holeZaehler() -> [(bilder: Int, ungueltig: Int)] {
        sperre.lock()
        defer { sperre.unlock() }
        let werte = faecher.map { (bilder: $0.bilder, ungueltig: $0.ungueltig) }
        for i in faecher.indices { faecher[i].bilder = 0; faecher[i].ungueltig = 0 }
        return werte
    }

    func schliesse() {
        sperre.lock()
        zu = true
        for i in faecher.indices { faecher[i].juengstes = nil }
        sperre.unlock()
    }

    /// nil = gültig; sonst der Grund mit den gemessenen Werten.
    private static func abweichung(_ probe: CMSampleBuffer, _ e: Erwartung) -> String? {
        guard let puffer = CMSampleBufferGetImageBuffer(probe) else { return "kein Bildpuffer" }
        let breite = CVPixelBufferGetWidth(puffer), hoehe = CVPixelBufferGetHeight(puffer)
        if breite != Int(e.pixel.width) || hoehe != Int(e.pixel.height) {
            return "Oberfläche \(breite)×\(hoehe) statt \(Int(e.pixel.width))×\(Int(e.pixel.height)) px"
        }
        guard let anhaenge = CMSampleBufferGetSampleAttachmentsArray(probe, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let erster = anhaenge.first else { return "keine Bildangaben" }
        guard let roh = erster[.contentRect], CFGetTypeID(roh as CFTypeRef) == CFDictionaryGetTypeID(),
              let inhalt = CGRect(dictionaryRepresentation: roh as! CFDictionary) else { return "contentRect fehlt" }
        let voll = CGRect(origin: .zero, size: e.punkte)
        if abs(inhalt.minX - voll.minX) > 0.5 || abs(inhalt.minY - voll.minY) > 0.5
            || abs(inhalt.width - voll.width) > 0.5 || abs(inhalt.height - voll.height) > 0.5 {
            return "contentRect \(NSStringFromRect(inhalt)) statt \(NSStringFromRect(voll))"
        }
        guard let skala = (erster[.scaleFactor] as? NSNumber)?.doubleValue else { return "scaleFactor fehlt" }
        if abs(skala - Double(e.faktor)) > 0.01 {
            return "scaleFactor \(skala) statt \(e.faktor)"
        }
        return nil
    }
}
