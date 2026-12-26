// Hinweisfenster.swift — Z3c: „Bildschirme werden aufgebaut/abgebaut“. Zustandsgetrieben wie die Rückfrage
// (`sitzung.wartehinweis`), aber ohne Tastatur und Maus: randloses Feld, das nie Schlüsselfenster wird, gezeigt ohne
// `NSApp.activate`. Plan „Hinweisfenster“ 1.3: steht bis zum Schluss (H1), zeigt die Teilschritte mit Haken, Kreisel am
// laufenden Schritt und Vorlauf (H2, `Warteverlauf`), 520 pt breit, Höhe nach Inhalt (H3), am Ende 5 s grün „Fertig“ (F).
// Der Bildschirm wird bei jeder Aktualisierung und jeder Bildschirmänderung neu gewählt — mit dem bisherigen als Vorrang
// (`Hinweisort.waehle(…, bisher:)`): kein Springen, aber Wechsel, sobald die Regel es verlangt. Schließen erst im nächsten
// Durchlauf der Hauptschleife (dort frisch ausgewertet) — außer die Rückfrage erscheint: dann sofort.
import AppKit
import CoreGraphics
import SwiftUI
import TeilerKit

/// Nimmt weder Tastatur noch Maus an und wird nie Schlüssel- oder Hauptfenster.
final class HinweisPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor final class Hinweisfenster {
    static let breite: CGFloat = 520

    private let sitzung: SitzungSteuerung
    private var panel: HinweisPanel?
    private var hosting: NSHostingController<HinweisAnsicht>?
    /// Hinweis, der zuletzt behandelt wurde (gezeigt oder „kein Bildschirm frei“).
    private var hinweis: Wartehinweis?
    /// Was das Fenster zeigt: Schritte der laufenden Phase und Vorlauf. Geleert, wenn das Fenster schließt.
    private var verlauf: Warteverlauf?
    /// Inhalt, der zuletzt in `hosting.rootView` gesetzt wurde — nur bei Änderung neu (`.probe` meldet jede Sekunde; sonst
    /// spränge der Kreisel neu an).
    private var gezeigt: (verlauf: Warteverlauf, sprache: Sprache)?
    private var bildschirmKennung: UInt32?
    /// Rahmen des Bildschirms beim letzten Zentrieren — ändert macOS ihn (Wiederaufbau legt ein Studio um), wird neu
    /// zentriert wie vor Plan 1.3 bei jeder Bildschirmänderung.
    private var zentriertAuf: NSRect?
    private var sichtbar = false
    private var gemeldeteArt: Wartehinweis.Art?
    private var keinFreiGemeldet = false
    private var schliessenGeplant = false
    private var beobachter: NSObjectProtocol?

    init(sitzung: SitzungSteuerung) { self.sitzung = sitzung }

    /// Bei jeder Änderung der Sitzung und nach einem Sprachwechsel aufrufen.
    func aktualisieren() {
        guard let w = sitzung.wartehinweis else {
            // Die Rückfrage erscheint (Start von Hand): sofort weg, sie bleibt sichtbar und bedienbar. `rueckfrageZeigen` allein
            // ist ohne Lauf auch wahr — nur zusammen mit `.probe`.
            if case .probe = sitzung.zustand, sitzung.rueckfrageZeigen {
                schliessen()
            } else {
                schliessenPlanen()
            }
            return
        }
        anzeigen(w)
    }

    // MARK: Zeigen

    private func anzeigen(_ w: Wartehinweis) {
        let vorher = verlauf
        let neu = Warteverlauf.weiter(bisher: vorher, neu: w)
        if neu.art == .fertig, !sichtbar {
            // F: Ist kein Fenster offen (kein Bildschirm frei), erscheint auch kein Grün.
            if vorher?.art != .fertig, hinweis != nil {
                Protokoll.schreibe("Hinweisfenster: fertig — kein Fenster offen, kein Grün")
            }
            hinweis = w
            verlauf = neu
            return
        }
        if let s = neu.laufend, s != vorher?.laufend || vorher?.art == .fertig {
            Protokoll.schreibe("Hinweisfenster: Schritt \(s.rawValue)")
        }
        if neu.art == .fertig, vorher?.art != .fertig { Protokoll.schreibe("Hinweisfenster: fertig") }
        if hinweis == nil { beobachten() }
        hinweis = w
        verlauf = neu
        darstellen()
    }

    /// Bildschirm wählen (mit dem bisherigen als Vorrang), Inhalt nur bei Änderung neu setzen, zentrieren, zeigen.
    private func darstellen() {
        guard let w = hinweis, let v = verlauf else { return }
        let bisher = bildschirmKennung
        guard let kennung = Self.waehleBildschirm(geteilte: w.geteilte, bisher: bisher),
              let schirm = Self.bildschirm(kennung) else {
            ausblenden(bisher)
            return
        }
        if v.art == .fertig, !sichtbar { return }        // F: kein Grün in einem nicht offenen Fenster
        keinFreiGemeldet = false
        let p = panel ?? neuesPanel()
        var zentrieren = kennung != bisher || !sichtbar || zentriertAuf != schirm.frame
        if gezeigt?.verlauf != v || gezeigt?.sprache != Sprache.aktuell {
            hosting?.rootView = HinweisAnsicht(verlauf: v)
            gezeigt = (v, Sprache.aktuell)
            zentrieren = true
        }
        bildschirmKennung = kennung
        if zentrieren {
            Self.zentrieren(p, auf: schirm)
            zentriertAuf = schirm.frame
        }
        let warSichtbar = sichtbar
        if !sichtbar {
            p.orderFrontRegardless()                     // kein NSApp.activate, kein makeKey: nimmt keine Tastatur
            sichtbar = true
        }
        if !warSichtbar || kennung != bisher || (gemeldeteArt != w.art && w.art != .fertig) {
            let text: String
            switch w.art {
            case .aufbau: text = "werden aufgebaut"
            case .abbau: text = "werden abgebaut"
            case .fertig: text = "fertig"
            }
            Protokoll.schreibe("Hinweisfenster: „\(text)“ gezeigt auf Bildschirm \(kennung)")
        }
        gemeldeteArt = w.art
    }

    private func neuesPanel() -> HinweisPanel {
        let h = NSHostingController(rootView: HinweisAnsicht(verlauf: verlauf ?? Warteverlauf(art: .aufbau, vorlauf: [],
                                                                                               schritte: [], aktuell: nil)))
        let p = HinweisPanel(contentRect: NSRect(x: 0, y: 0, width: Self.breite, height: 200),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.contentViewController = h
        p.isReleasedWhenClosed = false
        p.ignoresMouseEvents = true
        // Sind alle Monitore geteilt, muss der Hinweis auch über dem Vorhang (.screenSaver + 1) zu sehen sein.
        p.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 2)
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hosting = h
        panel = p
        gezeigt = nil
        return p
    }

    /// Kein echter Bildschirm frei (oder der gewählte nicht mehr da): ausblenden, der Hinweis bleibt gemerkt.
    private func ausblenden(_ bisher: UInt32?) {
        if sichtbar {
            panel?.orderOut(nil)
            sichtbar = false
            Protokoll.schreibe("Hinweisfenster: Bildschirm \(bisher.map { String($0) } ?? "?") nicht mehr da — ausgeblendet")
        } else if !keinFreiGemeldet {
            Protokoll.schreibe("Hinweisfenster: kein echter Bildschirm frei — nicht gezeigt")
        }
        keinFreiGemeldet = true
        bildschirmKennung = nil
    }

    /// Eingaben aus CoreGraphics, Entscheidung in `Hinweisort.waehle` (rein, getestet).
    private static func waehleBildschirm(geteilte: [UInt32], bisher: UInt32?) -> UInt32? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        var anzahl: UInt32 = 0
        guard CGGetActiveDisplayList(UInt32(ids.count), &ids, &anzahl) == .success else { return nil }
        let bildschirme = ids.prefix(Int(anzahl)).map { id in
            (id: UInt32(id), rahmen: CGDisplayBounds(id), gedacht: CGDisplayVendorNumber(id) == Kennung.hersteller)
        }
        return Hinweisort.waehle(zeiger: CGEvent(source: nil)?.location, bildschirme: bildschirme,
                                 geteilte: geteilte, haupt: CGMainDisplayID(), bisher: bisher)
    }

    // MARK: Lage

    /// Mitte des Bildschirms, Rahmen frisch aus `NSScreen` (AppKit-Koordinaten), Höhe nach Inhalt.
    private static func zentrieren(_ p: HinweisPanel, auf schirm: NSScreen) {
        p.contentView?.layoutSubtreeIfNeeded()
        let groesse = p.contentView?.fittingSize ?? CGSize(width: breite, height: 200)
        let rahmen = schirm.frame
        p.setFrame(NSRect(x: rahmen.midX - groesse.width / 2, y: rahmen.midY - groesse.height / 2,
                          width: groesse.width, height: groesse.height), display: true)
    }

    private static func bildschirm(_ kennung: UInt32) -> NSScreen? {
        NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == kennung
        }
    }

    private func beobachten() {
        guard beobachter == nil else { return }
        beobachter = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.darstellen() } }
    }

    // MARK: Schließen

    /// Erst im nächsten Durchlauf der Hauptschleife — dort frisch ausgewertet: noch nil → zu, sonst weiter zeigen (auch Grün).
    /// Beseitigt das Zu-und-Auf beim Platzwechsel; Vorlauf und Bildschirm bleiben.
    private func schliessenPlanen() {
        guard hinweis != nil || panel != nil, !schliessenGeplant else { return }
        schliessenGeplant = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.schliessenGeplant = false
                if let w = self.sitzung.wartehinweis {
                    self.anzeigen(w)
                } else {
                    self.schliessen()
                }
            }
        }
    }

    private func schliessen() {
        if let b = beobachter { NotificationCenter.default.removeObserver(b); beobachter = nil }
        if sichtbar { Protokoll.schreibe("Hinweisfenster: zu") }
        hinweis = nil
        verlauf = nil
        gezeigt = nil
        bildschirmKennung = nil
        zentriertAuf = nil
        sichtbar = false
        gemeldeteArt = nil
        keinFreiGemeldet = false
        guard let p = panel else { return }
        p.orderOut(nil)
        p.contentViewController = nil
        panel = nil
        hosting = nil
    }
}

/// Plan „Hinweisfenster“ H3 (Entwurf `outputs/entwuerfe/hinweisfenster/`): roter (fertig: grüner) Kopfbalken, je Schritt eine
/// Zeile — erledigt ✓ grün + grau, laufend Kreisel + halbfett, kommend ○ + hellgrau —, Fuß grau (fertig: halbfett), Rand 3 pt, Fensterhintergrund
/// des Systems, keine runden Ecken, keine Bildchen, keine Prozentzahl.
struct HinweisAnsicht: View {
    let verlauf: Warteverlauf

    private var farbe: Color { Color(nsColor: verlauf.art == .fertig ? .systemGreen : .systemRed) }

    private var titel: String {
        switch verlauf.art {
        case .aufbau: return T.wartenAufbau
        case .abbau: return T.wartenAbbau
        case .fertig: return T.wartenFertig
        }
    }

    /// Bei „fertig“ steht hier der Zusatz (falls es einen gibt).
    private var fuss: String? {
        switch verlauf.art {
        case .aufbau: return T.wartenFuss
        case .abbau: return T.wartenFussAbbau
        case .fertig: return verlauf.zusatz
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(titel)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 22)
                .padding(.vertical, 14)
                .background(farbe)
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(verlauf.zeilen.enumerated()), id: \.offset) { _, zeile in
                    HStack(spacing: 12) {
                        zeichen(zeile.stand)
                            .frame(width: 20, height: 20)
                        Text(T.warteschritt(zeile.schritt))
                            .font(.system(size: 17, weight: zeile.stand == .laufend ? .semibold : .regular))
                            .foregroundStyle(zeile.stand == .laufend ? Color.primary
                                             : zeile.stand == .erledigt ? Color.secondary : Color.secondary.opacity(0.6))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let fuss {
                    // Nach dem Beenden steht hier, wo das Vollbild jetzt liegt: gleiche Größe wie die Zeilen, sonst fällt es nicht auf (25.12.2026).
                    Text(fuss)
                        .font(.system(size: verlauf.art == .fertig ? 17 : 13, weight: verlauf.art == .fertig ? .semibold : .regular))
                        .foregroundStyle(verlauf.art == .fertig ? Color.primary : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, verlauf.art == .fertig ? 8 : 4)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 18)
        }
        .frame(width: Hinweisfenster.breite)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(Rectangle().strokeBorder(farbe, lineWidth: 3))
        .fixedSize(horizontal: false, vertical: true)
        .id(Sprache.aktuell)          // Sprachwechsel baut die Ansicht neu auf
    }

    @ViewBuilder private func zeichen(_ stand: Warteverlauf.Stand) -> some View {
        switch stand {
        case .erledigt:
            Text("✓").font(.system(size: 18, weight: .bold)).foregroundStyle(Color(nsColor: .systemGreen))
        case .laufend:
            ProgressView().controlSize(.small)
        case .kommend:
            Text("○").font(.system(size: 15)).foregroundStyle(Color.secondary.opacity(0.6))
        }
    }
}
