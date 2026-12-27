// AppSteuerung.swift — Menüleisten-Symbol, Menü, Fenster und Rückfrage. Spricht nur über `SitzungSteuerung`.
// Einstieg (Aufgabe G, main.swift): `AppSteuerung(sitzung:).starten(probe:)`, danach die Hauptschleife der App laufen lassen.
import AppKit
import CoreGraphics
import SwiftUI
import TeilerKit

@MainActor final class AppSteuerung: NSObject, NSMenuDelegate {
    private let sitzung: SitzungSteuerung
    private let ansicht: Ansicht
    private let rueckfrage: Rueckfrage
    private let hinweisfenster: Hinweisfenster
    private var statusItem: NSStatusItem?
    private var beendenItem: NSMenuItem?
    private var oeffnenItem: NSMenuItem?
    private var endeItem: NSMenuItem?
    private var fenster: NSWindow?
    private var nachfrage: Timer?              // nur bei sichtbarem Fenster, solange zur Einrichtung etwas fehlt
    private var letzterHinweis: String?
    /// Ein Hinweis hat das geschlossene Fenster geöffnet, und der Nutzer hat es seither nicht angefasst: Fällt der Hinweis weg, geht
    /// es wieder zu.
    private var vomHinweisGeoeffnet = false
    private var klickBeobachter: Any?
    private var letzteErlaubnisse: String?
    private var probeGelaufen = false
    private var aktivBeobachter: NSObjectProtocol?
    private var trennerPlaetze: NSMenuItem?
    private var platzItems: [NSMenuItem] = []
    private var platzSignatur = ""

    init(sitzung: SitzungSteuerung) {
        self.sitzung = sitzung
        self.ansicht = Ansicht(sitzung: sitzung)
        self.rueckfrage = Rueckfrage(ansicht: ansicht)
        self.hinweisfenster = Hinweisfenster(sitzung: sitzung)
        super.init()
    }

    /// Legt Menüleisten-Symbol an (kein Dock-Symbol), meldet sich bei der Sitzung an und öffnet das Fenster, wenn ein Hinweis da
    /// ist oder (nicht bei Proben) noch nichts eingerichtet bzw. gewählt ist.
    func starten(probe: Bool) {
        NSApplication.shared.setActivationPolicy(.accessory)

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let knopf = item.button {
            knopf.image = Menuesymbol.bild(beschreibung: T.menueSymbolBeschreibung)
        }
        let menue = NSMenu()
        menue.delegate = self
        menue.autoenablesItems = false          // „Teilung beenden“ wird über menueAbgleichen grau/aktiv geschaltet
        let beenden = NSMenuItem(title: T.menueTeilungBeenden, action: #selector(teilungBeenden), keyEquivalent: "")
        beenden.target = self
        menue.addItem(beenden)
        // Speicherplätze des aktuellen Monitorsets (Entwurf 2b): zwischen den Trennern, feste Breite (`plaetzeAbgleichen`).
        menue.minimumWidth = Plaetze.menueBreite
        let trenner = NSMenuItem.separator()
        menue.addItem(trenner)
        trennerPlaetze = trenner
        menue.addItem(.separator())
        let oeffnen = NSMenuItem(title: T.menueFensterOeffnen, action: #selector(fensterOeffnen), keyEquivalent: "")
        oeffnen.target = self
        menue.addItem(oeffnen)
        let ende = NSMenuItem(title: T.menueAppBeenden, action: #selector(appBeenden), keyEquivalent: "")
        ende.target = self
        menue.addItem(ende)
        item.menu = menue
        statusItem = item
        beendenItem = beenden
        oeffnenItem = oeffnen
        endeItem = ende

        sitzung.aenderung = { [weak self] in self?.aktualisieren() }
        // Erlaubnisse werden außerhalb der App erteilt (Systemeinstellungen): beim Zurückkommen neu zeichnen.
        aktivBeobachter = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.ansicht.neuZeichnen()
                self?.erlaubnisseFesthalten()
            }
        }
        erlaubnisseFesthalten()
        plaetzeAbgleichen()
        letzterHinweis = sitzung.hinweis
        aktualisieren()
        if let h = sitzung.hinweis, !h.isEmpty { hinweisZeigen() }
        // Erst im ersten Durchlauf der Hauptschleife: dann läuft die App, und `nachDemStart` hat das Gedächtnis gelesen.
        if !probe {
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.beimStartZeigen() }
            }
        }
        Farbwaechter.gemeinsam.starten(istAus: { [weak self] in self?.sitzung.zustand == .aus })
    }

    // MARK: Neu zeichnen

    private func aktualisieren() {
        Farbwaechter.gemeinsam.sitzungGeaendert()
        ansicht.neuZeichnen()
        menueAbgleichen()
        hinweisfenster.aktualisieren()
        rueckfrage.aktualisieren()
        // Ein neuer Hinweis (z. B. nach einem unerwarteten Ende) soll nicht im geschlossenen Fenster verschwinden.
        if let h = sitzung.hinweis, !h.isEmpty {
            if h != letzterHinweis { hinweisZeigen() }
        } else if vomHinweisGeoeffnet {
            vomHinweisGeoeffnet = false
            fenster?.close()
        }
        letzterHinweis = sitzung.hinweis
        nachfrageAbgleichen()
    }

    // MARK: Einrichtung

    private var einrichtungFehlt: Bool { !sitzung.bildschirmaufnahmeErlaubt || !sitzung.kurzbefehlDa }

    /// Sonst passiert beim ersten Doppelklick sichtbar nichts. Eine gemerkte Teilung, die von selbst wiederkommt, braucht kein Fenster.
    private func beimStartZeigen() {
        if einrichtungFehlt || (sitzung.formen.isEmpty && !sitzung.rueckkehrFaellig) { fensterZeigen() }
    }

    /// Erlaubnis und Kurzbefehl entstehen außerhalb der App, ohne Meldung: bei sichtbarem Fenster alle 1,5 s neu zeichnen
    /// (die Sitzung misst dabei selbst neu), damit das Häkchen ohne Klick umspringt.
    private func nachfrageAbgleichen() {
        guard fenster?.isVisible == true, einrichtungFehlt else {
            nachfrage?.invalidate()
            nachfrage = nil
            return
        }
        guard nachfrage == nil else { return }
        nachfrage = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.ansicht.neuZeichnen()
                self.erlaubnisseFesthalten()
                self.nachfrageAbgleichen()
            }
        }
    }

    /// „Teilung beenden“ (Menüpunkt und Fensterknopf): aktiv, beim Abbau oder wenn eine Rückkehr fällig ist — Bedingung: `teilungBeendenSichtbar`.
    /// Nur grau statt ausgeblendet: Ein- und Ausblenden ändert die Menübreite, und macOS setzt das Menü beim ersten Öffnen
    /// danach mit der alten Breite versetzt (sein Befund 09.12.: „mal rechts, mal links, beim zweiten Klick darunter“).
    private func menueAbgleichen() {
        beendenItem?.isEnabled = sitzung.teilungBeendenSichtbar
    }

    /// Nach einem Sprachwechsel (Fähnchen im Fenster): alles Sichtbare außerhalb der SwiftUI-Ansicht neu beschriften.
    private func spracheAnwenden() {
        fenster?.title = T.fensterTitel
        statusItem?.button?.image?.accessibilityDescription = T.menueSymbolBeschreibung
        beendenItem?.title = T.menueTeilungBeenden
        oeffnenItem?.title = T.menueFensterOeffnen
        endeItem?.title = T.menueAppBeenden
        plaetzeAbgleichen()
        ansicht.neuZeichnen()          // Fenster und offene Rückfrage (.id(Sprache.aktuell)) bauen sich neu auf
        hinweisfenster.aktualisieren()
        rueckfrage.aktualisieren()
    }

    /// Titel werden bei jedem Öffnen des Menüs in der gewählten Sprache neu gesetzt.
    func menuNeedsUpdate(_ menu: NSMenu) {
        letzterKlick = (NSEvent.mouseLocation, Date())   // hier wurde das Symbol angeklickt (Bildschirm + Lage)
        // Titel nur bei Änderung setzen (Sprachwechsel) — sonst bleibt das Menü beim Öffnen unverändert.
        for (eintrag, titel) in [(beendenItem, T.menueTeilungBeenden), (oeffnenItem, T.menueFensterOeffnen),
                                 (endeItem, T.menueAppBeenden)] where eintrag?.title != titel {
            eintrag?.title = titel
        }
        menueAbgleichen()
        plaetzeAbgleichen()
    }

    /// Die Zeilen der Speicherplätze: graue Überschrift (Monitorset) und je belegtem Platz Bild + Name (✓ am laufenden); ohne belegten Platz
    /// eine graue Zeile. Alle Titel gekürzt, Bilder fest groß, Menü mit fester Mindestbreite — so bleibt die Breite gleich
    /// und das Menü springt nicht. Neu gesetzt nur, wenn sich Plätze, Sprache oder Hell/Dunkel geändert haben.
    private func plaetzeAbgleichen() {
        guard let menue = statusItem?.menu, let trenner = trennerPlaetze else { return }
        let dunkel = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let belegt = sitzung.plaetze.enumerated().compactMap { i, p in p.map { (i, $0) } }
        let kopf = Plaetze.gekuerzt(Plaetze.setBeschreibung(sitzung.monitore))
        let laufend = sitzung.laufenderPlatz
        let signatur = "\(Sprache.aktuell.rawValue)|\(dunkel)|\(kopf)|\(laufend.map(String.init) ?? "-")|" + belegt.map { "\($0.0):\($0.1)" }.joined(separator: "|")
        guard signatur != platzSignatur else { return }
        platzSignatur = signatur
        platzItems.forEach { menue.removeItem($0) }
        platzItems = AppSteuerung.platzZeilen(belegt: belegt, kopf: kopf, dunkel: dunkel, laufend: laufend, ziel: self,
                                              aktion: #selector(platzStarten(_:)))
        var stelle = menue.index(of: trenner) + 1
        for item in platzItems { menue.insertItem(item, at: stelle); stelle += 1 }
    }

    /// Menüzeilen der Plätze (auch fürs Fensterbild der Menüzeilen benutzt); der laufende Platz bekommt den Haken (Entwurf 2b).
    static func platzZeilen(belegt: [(Int, Platz)], kopf: String, dunkel: Bool, laufend: Int?, ziel: AnyObject?,
                            aktion: Selector?) -> [NSMenuItem] {
        guard !belegt.isEmpty else {
            let leer = NSMenuItem(title: T.nochNichtsGespeichert, action: nil, keyEquivalent: "")
            leer.isEnabled = false
            return [leer]
        }
        return [NSMenuItem.sectionHeader(title: kopf)] + belegt.map { i, p in
            let item = NSMenuItem(title: Plaetze.gekuerzt(Plaetze.name(p), 24), action: aktion, keyEquivalent: "")
            item.target = ziel
            item.tag = i
            item.image = Plaetze.menueBild(p, dunkel: dunkel)
            item.state = i == laufend ? .on : .off
            return item
        }
    }

    /// Protokollzeile beim Start und immer, wenn sich Aufnahme-Erlaubnis oder Kurzbefehl geändert haben.
    private func erlaubnisseFesthalten() {
        aufnahmeProben()
        let stand = "Bildschirmaufnahme \(sitzung.bildschirmaufnahmeErlaubt ? "ja" : "nein")"
            + " · Kurzbefehl \(sitzung.kurzbefehlDa ? "ja" : "nein")"
        guard stand != letzteErlaubnisse else { return }
        letzteErlaubnisse = stand
        Protokoll.schreibe("Erlaubnisse: \(stand)")
    }

    /// Einmal je Programmlauf, sobald die Erlaubnis Bildschirmaufnahme da ist und keine Teilung läuft oder startet: löst die
    /// weitere Frage von macOS jetzt aus, wo sie noch anklickbar ist (Aufnahmeprobe.swift).
    private func aufnahmeProben() {
        guard !probeGelaufen, sitzung.zustand == .aus, sitzung.bildschirmaufnahmeErlaubt else { return }
        probeGelaufen = true
        Task { _ = await Aufnahmeprobe.gemeinsam.ausfuehren("App-Start") }
    }

    // MARK: Fenster

    /// Öffnen, weil ein Hinweis da ist. War das Fenster schon offen, bleibt der Merker, wie er ist.
    private func hinweisZeigen() {
        let merker = vomHinweisGeoeffnet || fenster?.isVisible != true
        fensterZeigen()
        vomHinweisGeoeffnet = merker
    }

    /// Ein Klick in das Fenster: Der Nutzer arbeitet darin, es bleibt offen.
    private func klickeBeobachten() {
        guard klickBeobachter == nil else { return }
        klickBeobachter = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] ereignis in
            let nummer = ereignis.windowNumber
            MainActor.assumeIsolated {
                if let self, nummer == self.fenster?.windowNumber { self.vomHinweisGeoeffnet = false }
            }
            return ereignis
        }
    }

    /// Auch über Menü und Doppelklick: Dann gehört das Fenster dem Nutzer.
    func fensterZeigen() {
        vomHinweisGeoeffnet = false
        if fenster == nil {
            let hosting = NSHostingController(rootView: Fenster(ansicht: ansicht, teilenGeklickt: { [weak self] in
                self?.fenster?.close()
            }, spracheGewechselt: { [weak self] in
                self?.spracheAnwenden()
            }))
            let f = NSWindow(contentViewController: hosting)
            f.styleMask = [.titled, .closable]
            f.isReleasedWhenClosed = false
            f.center()
            fenster = f
            klickeBeobachten()
        }
        // Ein offenes (evtl. verschobenes) Fenster springt nicht, außer es liegt unerreichbar auf dem beiseitegestellten Monitor.
        if let f = fenster, !f.isVisible || !erlaubteBildschirme().contains(where: { $0.frame.contains(NSPoint(x: f.frame.midX, y: f.frame.midY)) }) {
            unterDasSymbol(f)
        }
        fenster?.title = T.fensterTitel
        NSApp.activate()
        fenster?.makeKeyAndOrderFront(nil)
        nachfrageAbgleichen()
    }

    /// Wo zuletzt das Menü geöffnet wurde (Mausposition beim Klick aufs Symbol) — jede Menüleiste, auch die eines Bereichs.
    private var letzterKlick: (punkt: NSPoint, zeit: Date)?

    /// Fenster bei jedem Öffnen direkt unter die Menüleiste des Bildschirms setzen, auf dem das Symbol angeklickt wurde,
    /// waagerecht an der Klickstelle (in den sichtbaren Bereich geklemmt). Ohne frischen Klick (Hinweis öffnet das Fenster):
    /// unter das Symbol selbst. Passt es dort nicht oder geht beides nicht, wählt `Fensterort` einen anderen Bildschirm.
    private func unterDasSymbol(_ f: NSWindow) {
        let schirme = erlaubteBildschirme()
        func schirm(_ p: NSPoint) -> Int? { schirme.firstIndex { $0.frame.insetBy(dx: -1, dy: -1).contains(p) } }
        var kandidaten: [NSPoint] = []
        if let k = letzterKlick, Date().timeIntervalSince(k.zeit) < 30 { kandidaten.append(k.punkt) }
        if let r = statusItem?.button?.window?.frame { kandidaten.append(NSPoint(x: r.midX, y: r.midY)) }
        // Erster Anker, dessen Bildschirm es noch gibt (ein Bereich kann nach dem Ende verschwunden sein).
        let anker = kandidaten.first { schirm($0) != nil }
        // Volle Höhe aus der gemessenen Inhaltshöhe (das Fenster kann vom letzten Mal noch gekürzt sein).
        let titel = f.frame.height - f.contentRect(forFrameRect: f.frame).height
        let voll = ansicht.inhaltHoehe > 0 ? ansicht.inhaltHoehe + titel : f.frame.height
        guard let wahl = Fensterort.waehle(flaechen: schirme.map(\.visibleFrame.size), angeklickt: anker.flatMap(schirm),
                                           gewuenscht: CGSize(width: Fenster.fensterBreite, height: voll),
                                           rand: CGSize(width: 16, height: 20)) else { return }
        let sichtbar = schirme[wahl.stelle].visibleFrame
        var groesse = NSSize(width: wahl.breite, height: voll)
        ansicht.hoechsteBreite = wahl.breite
        // Passt es auch dort nicht (MacBook allein, Full-HD im Büro): Inhalt rollt, Fenster endet 20 Punkte über dem Rand.
        ansicht.hoechsteHoehe = sichtbar.height - 20 - titel
        groesse.height = min(groesse.height, sichtbar.height - 20)
        let mitte = wahl.amKlick ? anker?.x ?? sichtbar.midX : sichtbar.midX
        let x = min(max(mitte - groesse.width / 2, sichtbar.minX + 8), sichtbar.maxX - groesse.width - 8)
        let y = max(sichtbar.maxY - groesse.height - 6, sichtbar.minY)
        f.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: groesse), display: false)
    }

    /// Bei einer Teilung nur Bereiche und ungeteilte Bildschirme: Über dem beiseitegestellten echten Monitor liegt die Bildausgabe, schon
    /// im Aufbau. Sonst, und wenn keiner übrig bleibt (früh im Aufbau gibt es noch keine Flächen), alle. Verglichen wird in
    /// CoreGraphics-Koordinaten (y nach unten), wie `rueckfrageflaechen`.
    private func erlaubteBildschirme() -> [NSScreen] {
        let alle = NSScreen.screens
        switch sitzung.zustand {
        case .startet, .probe, .laeuft: break
        case .aus, .endet: return alle
        }
        let flaechen = sitzung.rueckfrageflaechen.flatMap { $0 }
        let erlaubt = alle.filter { s in
            guard let id = (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value else { return false }
            return flaechen.contains(CGDisplayBounds(id).integral)
        }
        return erlaubt.isEmpty ? alle : erlaubt
    }

    // MARK: Menü-Aktionen

    @objc private func teilungBeenden() { sitzung.teilungVomNutzerBeenden() }
    @objc private func fensterOeffnen() { fensterZeigen() }
    @objc private func appBeenden() { sitzung.appBeenden() }
    @objc private func platzStarten(_ item: NSMenuItem) { sitzung.starte(platz: item.tag) }
}

/// Gemeinsame Bedingung und gemeinsamer Weg für „Teilung beenden“: Menüpunkt (`AppSteuerung`) und Fensterknopf (`Fenster`)
/// nutzen beide genau diese zwei Stellen — wer die Bedingung ändert, ändert beide.
extension SitzungSteuerung {
    /// Sichtbar/aktiv, solange eine Teilung startet, in der Rückfrage steht oder läuft.
    var teilungBeendenSichtbar: Bool {
        switch zustand {
        case .startet, .probe, .laeuft, .endet: true      // auch während des Abbaus (Teil C)
        case .aus: rueckkehrFaellig || pausiertMitGemerkter // dann löscht es nur das Gedächtnis
        }
    }

    func teilungVomNutzerBeenden() { beenden(.nutzer) }
}

#if DEBUG
/// Feste Beispielwerte ohne echte Sitzung, wie bei ihm zu Hause: zwei Studio Displays (2880 × 1620) nebeneinander, der
/// MacBook-Bildschirm (1512 × 982, Hauptbildschirm) mittig darunter. Ausgangslage: links 2 | 1 | 2 in Dritteln (Abschnitt 2
/// wie Entwurf 2b zusätzlich rechts 2 × 2). Nur für Vorschauen und Fensterbilder; tut nichts an echten Bildschirmen.
@MainActor final class AttrappenSitzung: SitzungSteuerung {
    var zustand: SitzungsZustand = .aus { didSet { aenderung?() } }
    let monitore: [Monitor] = [
        Monitor(id: 1, uuid: "ATTRAPPE-LINKS", name: "Studio Display",
                rahmen: CGRect(x: -2124, y: -1620, width: 2880, height: 1620), faktor: 2,
                istHaupt: false, istEingebaut: false, istGespiegelt: false, bildrate: 60),
        Monitor(id: 2, uuid: "ATTRAPPE-RECHTS", name: "Studio Display",
                rahmen: CGRect(x: 756, y: -1620, width: 2880, height: 1620), faktor: 2,
                istHaupt: false, istEingebaut: false, istGespiegelt: false, bildrate: 60),
        Monitor(id: 3, uuid: "ATTRAPPE-MACBOOK", name: "",
                rahmen: CGRect(x: 0, y: 0, width: 1512, height: 982), faktor: 2,
                istHaupt: true, istEingebaut: true, istGespiegelt: false, bildrate: 120),
    ]
    var gewaehlteUUID: String? = "ATTRAPPE-LINKS" { didSet { aenderung?() } }
    static let links212 = Teilform([.init(zwoelftel: 4, bereiche: 2), .init(zwoelftel: 4, bereiche: 1),
                                    .init(zwoelftel: 4, bereiche: 2)])
    /// Krumme Linien wie im Entwurf „Linien frei ziehen“ (Szene „frei“): 1786 | 1094 breit, Höhen je Spalte anders.
    static let krumm = Teilform([.init(breite: 7_440, hoehen: [7_200, 4_800]), .init(breite: 4_560, hoehen: [4_600, 7_400])])
    static let drei = Teilform([.init(zwoelftel: 4, bereiche: 1), .init(zwoelftel: 4, bereiche: 1), .init(zwoelftel: 4, bereiche: 1)])
    var formen: [String: Teilform] = ["ATTRAPPE-LINKS": links212] { didSet { aenderung?() } }
    var stufen: [String: Stufe] = [:] { didSet { aenderung?() } }
    /// false = Abschnitt 1 wie die echte Sitzung (höchstens EIN Monitor geteilt); `abschnitt2` = so, wie es nach Teil R sein wird.
    let mehrereMonitore: Bool

    /// Abschnitt 1: links 2 | 1 | 2 geteilt; Plätze „5“, „4“, „3“. Abschnitt 2 (Entwurf 2b): dazu rechts 2 × 2; Plätze
    /// „5 + 4“, „4“, „3 + 3“.
    init(abschnitt2: Bool = false) {
        mehrereMonitore = abschnitt2
        if abschnitt2 { formen["ATTRAPPE-RECHTS"] = Teilung.vier.form }
    }

    /// Drei Beispielplätze auf seinen Monitoren: „5 + 4“ (wie Entwurf 2b), „4“ (rechts 2 × 2), „3 + 3“ (je drei Spalten).
    lazy var plaetze: [Platz?] = mehrereMonitore
        ? [platz(["ATTRAPPE-LINKS": Self.links212, "ATTRAPPE-RECHTS": Teilung.vier.form]),
           platz(["ATTRAPPE-RECHTS": Teilung.vier.form]),
           platz(["ATTRAPPE-LINKS": Self.drei, "ATTRAPPE-RECHTS": Self.drei]), nil, nil]
        : [platz(["ATTRAPPE-LINKS": Self.links212]), platz(["ATTRAPPE-RECHTS": Teilung.vier.form]),
           platz(["ATTRAPPE-LINKS": Self.drei]), nil, nil] { didSet { aenderung?() } }

    /// Wie die echte Sitzung: nur während einer Teilung, und zwar der Platz mit genau den Formen/Stufen, die laufen.
    var laufenderPlatz: Int? {
        switch zustand {
        case .aus, .endet: return nil
        case .startet, .probe, .laeuft:
            return plaetze.firstIndex { p in
                p.map { p in monitore.allSatisfy { m in
                    let e = p.monitore.first { $0.uuid == m.uuid }, f = formen[m.uuid]
                    return e?.form == f && (f == nil || e?.stufe == (stufen[m.uuid] ?? .wieHeute))
                } } ?? false
            }
        }
    }

    private func platz(_ f: [String: Teilform], _ s: [String: Stufe] = [:]) -> Platz {
        Platz(monitore: monitore.map { Platz.Eintrag(uuid: $0.uuid, rahmen: $0.rahmen, form: f[$0.uuid], stufe: s[$0.uuid] ?? .wieHeute) },
              zeit: Date(timeIntervalSince1970: 1_796_000_000))
    }
    func speichere(platz i: Int) {
        guard plaetze.indices.contains(i) else { return }
        plaetze[i] = platz(formen, stufen)
    }
    func loesche(platz i: Int) {
        guard plaetze.indices.contains(i) else { return }
        plaetze[i] = nil
    }
    func starte(platz i: Int) {
        guard plaetze.indices.contains(i), let p = plaetze[i] else { return }
        formen = Dictionary(uniqueKeysWithValues: p.monitore.compactMap { e in e.form.map { (e.uuid, $0) } })
        stufen = Dictionary(uniqueKeysWithValues: p.monitore.map { ($0.uuid, $0.stufe) })
    }

    /// Vereinfachte Rechnung: zu klein, wenn ein Bereich schmaler als 640 oder niedriger als 540 (Retina) bzw. 480 Punkte
    /// würde; ob die Lage zu den Nachbarn passt, prüft nur die echte Sitzung.
    func pruefe(form: Teilform, stufe: Stufe, uuid: String) -> Aufteilungsfehler? {
        guard form.istGueltig, let m = monitore.first(where: { $0.uuid == uuid }) else { return .zuKlein }
        let masse = roheBereichsmasse(monitor: m, form: form, stufe: stufe)
        return form.spalten.indices.contains { masse.zuKlein(spalte: $0, faktor: m.faktor) } ? .zuKlein : nil
    }

    // Alte Einzel-Schnittstelle, abgeleitet aus formen/stufen am gewählten Monitor.
    private var g: String { gewaehlteUUID ?? "" }
    var teilung: Teilung {
        get { formen[g].flatMap { Teilung(form: $0) } ?? .zwei }
        set { formen[g] = newValue.form }
    }
    var stufe: Stufe {
        get { stufen[g] ?? .wieHeute }
        set { stufen[g] = newValue }
    }
    var moeglicheTeilungen: [Teilung] { Teilung.allCases.filter { !moeglicheStufen(form: $0.form, uuid: g).isEmpty } }
    var moeglicheStufen: [Stufe] { moeglicheStufen(form: formen[g] ?? teilung.form, uuid: g) }
    var rueckfrageflaechen: [[CGRect]] = []
    var alleBereicheHabenBild: Bool = true
    var bildschirmaufnahmeErlaubt: Bool = true
    var kurzbefehlDa: Bool = false
    var hinweis: String? = nil
    var rueckfrageZeigen: Bool = true
    var rueckkehrFaellig: Bool = false
    var aenderung: (() -> Void)?

    func teilen() { zustand = .probe(restSekunden: 15) }
    func behalten() { zustand = .laeuft }
    func beenden(_ grund: Endgrund) { zustand = .aus }
    func appBeenden() { NSApp.terminate(nil) }
}
#endif
