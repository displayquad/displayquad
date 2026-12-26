// Vorhang.swift — beim Teilen steht ein Foto, beim Beenden das letzte Bild der Ausgabe.
import AppKit
import CoreGraphics
import QuartzCore
import ScreenCaptureKit
import TeilerKit

/// Schluckt Klicks auf das Foto, ohne die App zu aktivieren oder beim Umstellen den Monitor zu wechseln.
private final class Vorhangpanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

@MainActor final class Vorhang {
    /// Die Frist für alle Fotos zusammen setzt die Sitzung.
    static func foto(von id: CGDirectDisplayID) async -> CGImage? {
        do {
            let inhalt = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let anzeige = inhalt.displays.first(where: { $0.displayID == id }),
                  let modus = CGDisplayCopyDisplayMode(id) else {
                Protokoll.schreibe("Vorhang: kein Foto von Monitor \(id) — Monitor oder Modus fehlt")
                return nil
            }
            let pid = ProcessInfo.processInfo.processIdentifier
            let eigene = inhalt.windows.filter { $0.windowLayer > 0 && $0.owningApplication?.processID == pid }
            let filter = SCContentFilter(display: anzeige, excludingWindows: eigene)
            let einstellung = SCStreamConfiguration()
            einstellung.width = modus.pixelWidth
            einstellung.height = modus.pixelHeight
            einstellung.showsCursor = false
            einstellung.colorSpaceName = CGColorSpace.displayP3
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: einstellung)
        } catch {
            Protokoll.schreibe("Vorhang: kein Foto von Monitor \(id) — \(error.localizedDescription)")
            return nil
        }
    }

    private static let taktabstand: TimeInterval = 0.008
    private let monitorID: CGDirectDisplayID
    private let beginn = ProcessInfo.processInfo.systemUptime
    private let beimSchliessen: CGRect
    private var zuletzt: CGRect
    private var unveraendertSeit: TimeInterval
    private var fenster: NSWindow?
    private var danach: (@MainActor () -> Void)?
    private var bedingung: (@MainActor () -> Bool)?
    private var blendet = false
    private var takt: Timer?
    private var beobachter: NSObjectProtocol?

    convenience init?(monitorID: CGDirectDisplayID, foto: CGImage) {
        let rahmen = CGDisplayBounds(monitorID)
        guard !rahmen.isEmpty else { return nil }
        let ziel = Self.zielrahmen(rahmen)
        let f = Vorhangpanel(contentRect: ziel, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        f.isReleasedWhenClosed = false
        f.backgroundColor = .black
        f.isOpaque = true
        f.hasShadow = false
        f.ignoresMouseEvents = false
        f.hidesOnDeactivate = false
        f.isMovable = false
        f.isExcludedFromWindowsMenu = true
        f.animationBehavior = .none
        f.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        let ansicht = NSView(frame: NSRect(origin: .zero, size: ziel.size))
        let ebene = CALayer()
        ebene.contents = foto
        ebene.contentsGravity = .resize
        ansicht.layer = ebene
        ansicht.wantsLayer = true
        f.contentView = ansicht
        f.setFrame(ziel, display: true)
        self.init(monitorID: monitorID, rahmen: rahmen, fenster: f, danach: nil)
    }

    convenience init(monitorID: CGDirectDisplayID, fenster: NSWindow, danach: @escaping @MainActor () -> Void) {
        self.init(monitorID: monitorID, rahmen: CGDisplayBounds(monitorID), fenster: fenster, danach: danach)
    }

    private init(monitorID: CGDirectDisplayID, rahmen: CGRect, fenster: NSWindow, danach: (@MainActor () -> Void)?) {
        self.monitorID = monitorID
        self.fenster = fenster
        self.danach = danach
        beimSchliessen = rahmen
        zuletzt = rahmen
        unveraendertSeit = beginn
        guard !rahmen.isEmpty else { sofortWeg("Monitor fehlt"); return }
        guard danach == nil || fenster.isVisible else { sofortWeg("Fenster geschlossen"); return }
        fenster.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        if danach == nil { fenster.orderFrontRegardless() }   // die Ausgabe ist schon zu sehen

        beobachter = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.pruefe() } }
        // Auch bei offenem Menü und während der Blende. Der Takt hält den Vorhang bis zu seinem Ende fest.
        let t = Timer(timeInterval: Self.taktabstand, repeats: true) { [self] _ in MainActor.assumeIsolated { pruefe() } }
        takt = t
        RunLoop.main.add(t, forMode: .common)
    }

    func oeffne(wenn: @escaping @MainActor () -> Bool) {
        guard fenster != nil, !blendet else { return }
        bedingung = wenn
    }

    func oeffneWennZurueck() {
        oeffne { [weak self] in
            guard let self else { return false }
            return zuletzt != beimSchliessen && ProcessInfo.processInfo.systemUptime - unveraendertSeit >= 0.3
        }
    }

    /// Nur die Fensterlage hängt von der Haupthöhe ab. Für die Heimkehr zählt der Rahmen in CoreGraphics.
    private static func zielrahmen(_ cg: CGRect) -> NSRect {
        NSRect(x: cg.minX, y: CGDisplayBounds(CGMainDisplayID()).height - cg.maxY, width: cg.width, height: cg.height)
    }

    private func pruefe() {
        guard let fenster else { return }
        let jetzt = ProcessInfo.processInfo.systemUptime
        // Der nächste Takt läge schon jenseits der Frist, auch mitten in der Blende.
        guard jetzt - beginn + Self.taktabstand < 6 else { return sofortWeg("Frist") }
        guard fenster.isVisible else { return sofortWeg("Fenster geschlossen") }
        let rahmen = CGDisplayBounds(monitorID)
        guard rahmen.width > 1 else { return sofortWeg("Monitor fehlt") }     // abgezogen: erst 1×1, dann leer (gemessen)
        if rahmen != zuletzt {
            zuletzt = rahmen
            unveraendertSeit = jetzt
        }
        let ziel = Self.zielrahmen(rahmen)
        if fenster.frame != ziel {
            fenster.setFrame(ziel, display: true)
            fenster.orderFrontRegardless()       // so gemessen; hier ist es sicher noch offen
        }
        guard !blendet, bedingung?() == true else { return }
        blendet = true
        bedingung = nil
        let u = Uebergang(seitBeginn: jetzt - beginn)
        // Nur den Inhalt ausblenden: Das Fenster dahinter ist schwarz und verdeckt das neue Bild, bis es an der Reihe ist.
        blende(u.aus, { fenster.contentView?.animator().alphaValue = 0 }) { [weak self] in
            DispatchQueue.main.asyncAfter(deadline: .now() + u.dunkel) {
                MainActor.assumeIsolated {
                    guard let self, let fenster = self.fenster else { return }      // Notaus oder Frist im Dunkeln
                    self.blende(u.ein, { fenster.animator().alphaValue = 0 }) { [weak self] in self?.sofortWeg("ausgeblendet") }
                }
            }
        }
    }

    private func blende(_ dauer: TimeInterval, _ was: () -> Void, danach: @escaping @MainActor () -> Void) {
        NSAnimationContext.runAnimationGroup({ k in
            k.duration = dauer
            k.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            was()
        }, completionHandler: { MainActor.assumeIsolated { danach() } })
    }

    /// Auch ein später Abschluss der Blende darf die Ausgabe kein zweites Mal schließen.
    func sofortWeg(_ grund: String) {
        guard let fenster else { return }
        self.fenster = nil
        takt?.invalidate()
        takt = nil
        if let beobachter { NotificationCenter.default.removeObserver(beobachter) }
        beobachter = nil
        bedingung = nil
        if let danach {
            self.danach = nil
            danach()
        } else {
            fenster.orderOut(nil)
            fenster.close()
        }
        let dauer = Int(((ProcessInfo.processInfo.systemUptime - beginn) * 1000).rounded())
        Protokoll.schreibe("Vorhang: auf Monitor \(monitorID) nach \(dauer) ms weg — \(grund)")
    }
}
