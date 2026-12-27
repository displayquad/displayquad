// Fenster.swift — das Fenster „Bildschirm teilen“ nach Entwurf 2b „Baukasten“ (outputs/entwuerfe/aufteilung/2b-baukasten.html):
// großes Bild mit ziehbaren Linien (Raster oder frei), Monitorliste mit Mini-Bildern, Spalten 1–3 mit „− n +“, Stufe je Monitor, Zähler,
// „n Bereiche teilen“. Bauteile und Rechnung: `Baukasten.swift`. Spricht nur über `SitzungSteuerung` (formen, stufen,
// pruefe); gezeichnet wird bei jedem Aufruf von `sitzung.aenderung` neu (über `Ansicht`).
import AppKit
import SwiftUI
import TeilerKit

// MARK: - Zeichen-Auslöser und Monitor-Zeilen

/// Brücke zwischen Sitzung und SwiftUI: `neuZeichnen()` lässt jede Ansicht, die diese Klasse beobachtet, neu aufbauen.
@MainActor final class Ansicht: ObservableObject {
    let sitzung: SitzungSteuerung
    @Published private(set) var stand = 0
    /// Höchste Inhaltshöhe des Fensters (setzt `AppSteuerung` vor dem Zeigen nach dem Bildschirm); darüber wird gescrollt.
    @Published var hoechsteHoehe: CGFloat = .infinity
    /// Ebenso die Breite; ist sie kleiner als `Fenster.fensterBreite`, rollt der Inhalt auch waagerecht.
    @Published var hoechsteBreite: CGFloat = .infinity
    /// Gemessene volle Inhaltshöhe (schreibt das Fenster) — damit die Platzierung die Höhe vorab kennt.
    var inhaltHoehe: CGFloat = 0
    init(sitzung: SitzungSteuerung) { self.sitzung = sitzung }
    func neuZeichnen() { stand &+= 1 }
}

struct MonitorZeile: Identifiable {
    let monitor: Monitor
    let titel: String
    var id: String { monitor.uuid }
    var groesse: String { T.groesse(Int(monitor.rahmen.width.rounded()), Int(monitor.rahmen.height.rounded())) }
}

enum Monitornamen {
    /// Name aus macOS (NSScreen, nur für den Namen — nie für Lagen): erst `Monitor.name`, sonst über die Bildschirmnummer.
    @MainActor static func rohName(_ m: Monitor) -> String {
        if m.istEingebaut { return T.eingebaut }
        if !m.name.isEmpty { return ohneNummer(m.name) }
        let schluessel = NSDeviceDescriptionKey("NSScreenNumber")
        for screen in NSScreen.screens {
            if let nummer = screen.deviceDescription[schluessel] as? NSNumber, nummer.uint32Value == m.id {
                return ohneNummer(screen.localizedName)
            }
        }
        return T.bildschirm
    }

    /// macOS hängt gleichen Monitoren eine Nummer an („Studio Display (1)“, gemessen 10.12.2026) — weg damit, damit die
    /// Lage-Wörter (links/rechts) greifen.
    static func ohneNummer(_ name: String) -> String {
        name.replacingOccurrences(of: #"\s\(\d+\)$"#, with: "", options: .regularExpression)
    }

    /// Lage-Wort nur bei gleichnamigen Monitoren, aus den Rahmen relativ zueinander (CG-Weltkoordinaten).
    static func lagewoerter(_ monitore: [Monitor], namen: [String]) -> [String: String] {
        var ergebnis: [String: String] = [:]
        for name in Set(namen) {
            let gruppe = zip(monitore, namen).filter { $0.1 == name }.map { $0.0 }
            guard gruppe.count > 1 else { continue }
            let xs = gruppe.map { $0.rahmen.midX }, ys = gruppe.map { $0.rahmen.midY }
            let waagerecht = (xs.max()! - xs.min()!) >= (ys.max()! - ys.min()!)
            let sortiert = gruppe.sorted { waagerecht ? $0.rahmen.midX < $1.rahmen.midX : $0.rahmen.midY < $1.rahmen.midY }
            let woerter: [String]
            switch (gruppe.count, waagerecht) {
            case (2, true): woerter = [T.links, T.rechts]
            case (2, false): woerter = [T.oben, T.unten]
            case (3, true): woerter = [T.links, T.mitte, T.rechts]
            case (3, false): woerter = [T.oben, T.mitte, T.unten]
            default: woerter = (1...gruppe.count).map { T.nummer($0) }
            }
            for (m, w) in zip(sortiert, woerter) { ergebnis[m.uuid] = w }
        }
        return ergebnis
    }

    @MainActor static func zeilen(_ monitore: [Monitor]) -> [MonitorZeile] {
        let namen = monitore.map(rohName)
        let lagen = lagewoerter(monitore, namen: namen)
        return zip(monitore, namen).map { m, name in
            MonitorZeile(monitor: m, titel: lagen[m.uuid].map { "\(name) — \($0)" } ?? name)
        }
    }
}

// MARK: - Fenster

struct Fenster: View {
    @ObservedObject var ansicht: Ansicht
    var teilenGeklickt: () -> Void
    /// Nach einem Klick auf ein Fähnchen: `Sprache.aktuell` ist schon gesetzt; die App beschriftet Titel und Menü neu.
    var spracheGewechselt: () -> Void = {}

    @State private var hover: Int?          // Spalte unter dem Zeiger (Stapel-Zelle) → im großen Bild umrandet
    @State private var linienFrei: Bool     // Schalter „Raster | Frei“
    @State private var auswahl: Linie?      // zuletzt angefasste Linie, für die Pfeiltasten
    @State private var griff: Griff?        // Linie unter der gedrückten Maus, samt Zwischenstand
    @FocusState private var bildFokus: Bool
    @State private var frage: PlatzFrage?   // offene Rückfrage an einem Speicherplatz (Überschreiben / Löschen)
    @State private var hoverPlatz: Int?
    @State private var inhaltHoehe: CGFloat = 0
    @State private var beimEnde = FensterBeimEnde.aktuell   // Schalter „Beim Beenden kommen die Fenster“
    @Environment(\.colorScheme) private var schema

    static let linienFreiSchluessel = "linienFrei"      // UserDefaults; fehlt der Wert, gilt Raster
    private let vorschauLinien: Linienvorschau?

    /// `vorschauFrage`, `vorschauLinien`: nur für Fensterbilder — Rückfrage schon offen, Schalter und Linie vorgegeben.
    init(ansicht: Ansicht, teilenGeklickt: @escaping () -> Void, spracheGewechselt: @escaping () -> Void = {},
         vorschauFrage: PlatzFrage? = nil, vorschauLinien: Linienvorschau? = nil) {
        self.ansicht = ansicht
        self.teilenGeklickt = teilenGeklickt
        self.spracheGewechselt = spracheGewechselt
        self.vorschauLinien = vorschauLinien
        _frage = State(initialValue: vorschauFrage)
        _linienFrei = State(initialValue: vorschauLinien?.frei ?? UserDefaults.standard.bool(forKey: Self.linienFreiSchluessel))
        _auswahl = State(initialValue: vorschauLinien?.auswahl)
    }

    private var s: SitzungSteuerung { ansicht.sitzung }
    private var bedienbar: Bool { s.zustand == .aus }     // Wahl nur, solange keine Teilung läuft
    private var gewaehlt: Monitor? { s.monitore.first { $0.uuid == s.gewaehlteUUID } ?? s.monitore.first }
    private var toene: Toene { Toene(schema) }

    // MARK: Zustand je Monitor (aus der Sitzung)

    private func form(_ m: Monitor) -> Teilform? {
        if let g = griff, g.uuid == m.uuid, let zug = g.zug { return zug }
        return s.formen[m.uuid]
    }
    private func stufe(_ m: Monitor) -> Stufe { s.stufen[m.uuid] ?? .wieHeute }
    private func fehler(_ m: Monitor) -> Aufteilungsfehler? {
        form(m).flatMap { s.pruefe(form: $0, stufe: stufe(m), uuid: m.uuid) }
    }
    private var summe: Int { s.monitore.reduce(0) { $0 + (form($1)?.anzahl ?? 0) } }
    private func andere(_ m: Monitor) -> Int {
        s.mehrereMonitore ? s.monitore.filter { $0.uuid != m.uuid }.reduce(0) { $0 + (form($1)?.anzahl ?? 0) } : 0
    }
    /// Spalten mit zu kleinen Bereichen (Rot in Bild, Liste und Stapel). Meldet die Sitzung „zu klein“, ohne dass eine
    /// Spalte nach der einfachen Regel zu klein ist, gelten alle Spalten als betroffen.
    private func roteSpalten(_ m: Monitor) -> Set<Int> {
        guard let f = form(m), fehler(m) == .zuKlein else { return [] }
        let masse = roheBereichsmasse(monitor: m, form: f, stufe: stufe(m))
        let lokal = Set(f.spalten.indices.filter { masse.zuKlein(spalte: $0, faktor: m.faktor) })
        return lokal.isEmpty ? Set(f.spalten.indices) : lokal
    }
    private var kannTeilen: Bool {
        bedienbar && summe > 0 && summe <= Teilform.hoechstensGesamt && s.monitore.allSatisfy { fehler($0) == nil }
    }

    // MARK: Ändern

    /// Neue Form aus den Knöpfen: Die Auswahl einer Linie endet, die Stufe passt sich an.
    private func setzeForm(_ f: Teilform?, _ m: Monitor) {
        zugBeenden()
        merkeForm(f, m)
        if let f { stufeAnpassen(f, m) }
    }

    private func merkeForm(_ f: Teilform?, _ m: Monitor) {
        // Nur EIN Monitor geteilt (Abschnitt 1): wer einen Monitor teilt, macht die anderen ungeteilt. „Ungeteilt“ betrifft
        // nur den eigenen Eintrag.
        var neu = s.mehrereMonitore || f == nil ? s.formen : s.formen.filter { $0.key == m.uuid }
        neu[m.uuid] = f
        s.formen = neu
        ansicht.neuZeichnen()
    }

    /// Passt die bisherige Stufe des Monitors nicht zur neuen Form, wird die nächstgelegene mögliche Stufe gesetzt
    /// (nächster Rohwert) — statt „Teilen“ zu sperren. Gibt es gar keine mögliche, bleibt die Stufe (die Sitzung nennt den Grund).
    private func stufeAnpassen(_ f: Teilform, _ m: Monitor) {
        let moeglich = s.moeglicheStufen(form: f, uuid: m.uuid), jetzt = stufe(m)
        guard !moeglich.contains(jetzt),
              let naechste = moeglich.min(by: { abs($0.rawValue - jetzt.rawValue) < abs($1.rawValue - jetzt.rawValue) })
        else { return }
        setzeStufe(naechste, m)
    }
    private func setzeStufe(_ st: Stufe, _ m: Monitor) {
        var neu = s.stufen
        neu[m.uuid] = st
        s.stufen = neu
        ansicht.neuZeichnen()
    }

    // MARK: Linien ziehen

    private struct Griff {
        let uuid: String            // Monitor, an dem angefasst wurde
        let linie: Linie
        let start: CGPoint
        let versatz: Double         // Abstand der Maus vom wirklichen Ort der Linie (Anteil), damit sie beim Anfassen nicht springt
        let form: Teilform          // Form beim Anfassen; jeder Schritt rechnet von ihr aus
        var zug: Teilform?          // Zwischenstand; nil = noch nicht gezogen. In die Einstellungen kommt er erst beim Loslassen.
    }
    /// Ändert sich hier etwas, enden Zug und Auswahl.
    private struct Lage: Equatable {
        let bedienbar: Bool
        let gewaehlt: String?
        let uuids: [String]
        let rahmen: [CGRect]
    }
    private var lage: Lage {
        Lage(bedienbar: bedienbar, gewaehlt: gewaehlt?.uuid, uuids: s.monitore.map(\.uuid), rahmen: s.monitore.map(\.rahmen))
    }
    private var gezogen: Linie? { vorschauLinien?.gezogen == true ? auswahl : griff?.linie }

    /// Anteil (0…1) der Mausstelle entlang der Richtung, in der die Linie wandert.
    private func anteil(_ p: CGPoint, _ l: Linie, _ innen: CGRect) -> Double {
        if case .senkrecht = l { (p.x - innen.minX) / innen.width } else { (p.y - innen.minY) / innen.height }
    }

    /// Jede Bewegung der gedrückten Maus. Drücken (Verschiebung 0) fasst die Linie an; ein abgebrochener Zug bleibt danach liegen.
    private func ziehen(_ l: Linie, _ w: DragGesture.Value, _ innen: CGRect) {
        if w.translation == .zero, griff?.linie != l || griff?.start != w.startLocation {
            guard bedienbar, let m = gewaehlt, let f = s.formen[m.uuid],
                  let ort = Linienzug(monitor: m, stufe: stufe(m)).ort(f, l) else { return }
            let laenge = if case .senkrecht = l { m.rahmen.width } else { m.rahmen.height }
            griff = Griff(uuid: m.uuid, linie: l, start: w.startLocation,
                          versatz: anteil(w.startLocation, l, innen) - Double(ort) / laenge, form: f)
            auswahl = l
            bildFokus = true
        } else if let neu = gezogeneForm(l, w, innen), neu != griff?.zug {
            griff?.zug = neu
        }
    }

    /// Die Form an dieser Mausstelle; nil = es wird (noch) nicht gezogen. Es zählt nur der Weg in der Richtung der Linie, und erst ab
    /// 3 Bildpunkten: Anfassen verschiebt nie. Danach gilt jede Stelle, genau am Anfang wieder die Form beim Anfassen.
    private func gezogeneForm(_ l: Linie, _ w: DragGesture.Value, _ innen: CGRect) -> Teilform? {
        guard bedienbar, let g = griff, g.linie == l, let m = gewaehlt, m.uuid == g.uuid else { return nil }
        let weg = if case .senkrecht = l { w.translation.width } else { w.translation.height }
        guard g.zug != nil || abs(weg) >= 3 else { return nil }
        if weg == 0 { return g.form }
        let rechnung = Linienzug(monitor: m, stufe: stufe(m)), ziel = anteil(w.location, l, innen) - g.versatz
        return linienFrei ? rechnung.frei(g.form, l, nach: ziel, fang: 5 / innen.height) : rechnung.raster(g.form, l, nach: ziel)
    }

    /// Speichert einmal, und nur eine geänderte Form. Die Stufe bleibt.
    private func loslassen(_ l: Linie, _ w: DragGesture.Value, _ innen: CGRect) {
        let fertig = gezogeneForm(l, w, innen)
        griff = nil
        if let fertig, let m = gewaehlt, fertig != s.formen[m.uuid] { merkeForm(fertig, m) }
    }

    private func zugBeenden() { (griff, auswahl) = (nil, nil) }

    /// Pfeiltasten an der gewählten Linie: frei um 1 Punkt (⇧ um 10), im Raster zum nächsten Rastpunkt.
    private func taste(_ t: KeyPress) -> KeyPress.Result {
        guard bedienbar, let m = gewaehlt, let f = form(m), let l = auswahl, f.lage(l) != nil else { return .ignored }
        guard griff == nil else { return .handled }         // beim Ziehen ruhen die Tasten, auch die Rolle bleibt stehen
        let richtung: Int
        switch (l, t.key) {
        case (.senkrecht, .leftArrow), (.waagerecht, .upArrow): richtung = -1
        case (.senkrecht, .rightArrow), (.waagerecht, .downArrow): richtung = 1
        default: return .ignored
        }
        let rechnung = Linienzug(monitor: m, stufe: stufe(m))
        // Pfeile tragen immer Zusatzkennungen: nie `modifiers` als Ganzes vergleichen.
        let neu = linienFrei ? rechnung.schritt(f, l, richtung * (t.modifiers.contains(.shift) ? 10 : 1))
                             : rechnung.rasterschritt(f, l, richtung)
        if neu != f { merkeForm(neu, m) }
        return .handled
    }

    /// Inhalt in einer Rolle: so hoch wie der Inhalt, höchstens `ansicht.hoechsteHoehe` (kleiner Bildschirm); waagerecht nur, wenn
    /// der Bildschirm schmaler ist als das Fenster.
    var body: some View {
        ScrollView(ansicht.hoechsteBreite < Self.fensterBreite ? [.vertical, .horizontal] : .vertical) {
            inhalt
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in
                    inhaltHoehe = h
                    ansicht.inhaltHoehe = h
                }
        }
        .scrollBounceBehavior(.basedOnSize, axes: [.vertical, .horizontal])
        .frame(width: min(Self.fensterBreite, ansicht.hoechsteBreite), height: min(inhaltHoehe > 0 ? inhaltHoehe : 800, ansicht.hoechsteHoehe))
    }

    /// Links Bild und Aufteilung, rechts der Rest: 16 Rand + 480 + 64 Luft + 308 + 16 Rand.
    static let linkeBreite: CGFloat = 480
    static let rechteBreite: CGFloat = 308
    static let fensterBreite: CGFloat = 884

    /// Links: Bild und Aufteilung. Rechts: Grund (nur mit Hinweis), Stufen, Speicherplätze, großer Knopf. Fuß unter beiden.
    private var inhalt: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) { linienwahl; Spacer(); fahnen }.frame(height: 24)
            HStack(alignment: .top, spacing: 64) {
                linkeSpalte.frame(width: Self.linkeBreite, alignment: .topLeading)
                rechteSpalte.frame(width: Self.rechteBreite, alignment: .topLeading)
            }
            Fuss(ansicht: ansicht)
        }
        .font(.system(size: 13))
        .monospacedDigit()
        .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 12)
        .frame(width: Self.fensterBreite)
        .id(Sprache.aktuell)          // Sprachwechsel baut die Ansicht neu auf (ansicht.neuZeichnen())
        .onChange(of: lage) { zugBeenden() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { n in
            // Das Fenster wird nur versteckt und behält seinen Zustand: Beim nächsten Öffnen ist keine Linie mehr gewählt.
            if (n.object as? NSWindow)?.contentViewController is NSHostingController<Fenster> { zugBeenden() }
        }
    }

    /// „Linien ziehen: Raster | Frei“ und was der Schalter gerade bedeutet.
    @ViewBuilder private var linienwahl: some View {
        Text(T.linienZiehen)
        LinienSchalter(frei: linienFrei) { neu in
            linienFrei = neu
            UserDefaults.standard.set(neu, forKey: Self.linienFreiSchluessel)
        }
        .disabled(!bedienbar)
        Text(linienFrei ? T.jedeStelle : T.rastetEin).font(.system(size: 11.5)).foregroundStyle(.secondary)
    }

    private var linkeSpalte: some View {
        let m = gewaehlt
        return VStack(alignment: .leading, spacing: 0) {
            BuehnenBild(monitor: m, form: m.flatMap(form), stufe: m.map(stufe) ?? .wieHeute,
                        rot: m.map(roteSpalten) ?? [], hervorgehoben: hover, griffeAktiv: bedienbar, raster: !linienFrei,
                        auswahl: auswahl, gezogen: gezogen, ziehen: ziehen, loslassen: loslassen)
                .focusable(bedienbar)
                .focused($bildFokus)
                .focusEffectDisabled()
                .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow], phases: [.down, .repeat], action: taste)
            unterschrift(m).padding(.top, 4)

            kopf(T.welcheMonitore, rechts: T.vonInsgesamt(summe), rot: summe > Teilform.hoechstensGesamt)
            VStack(spacing: 0) {
                ForEach(Monitornamen.zeilen(s.monitore)) { monitorZeile($0) }
            }
            .disabled(!bedienbar)
            // Akte 047: nur eine Empfehlung. Der eingebaute Bildschirm steht zuletzt in der Liste, der Satz also direkt darunter.
            if s.monitore.count > 1, s.monitore.contains(where: { $0.istEingebaut && form($0) != nil }) {
                Text(T.macbookBesserNicht).font(.system(size: 11.5)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            }

            if let m { baukasten(m).disabled(!bedienbar) }
        }
    }

    private var rechteSpalte: some View {
        let m = gewaehlt
        return VStack(alignment: .leading, spacing: 0) {
            grundKasten

            kopf(T.wieVielPasst)
            stufenReihe(m).disabled(!bedienbar)

            speicherteil                       // auch während einer Teilung bedienbar

            // Während einer Teilung wird der große Knopf zu „Teilung beenden“ (sein Wunsch 09.12.).
            Group {
                if bedienbar {
                    Button(summe > 0 ? T.bereicheTeilen(summe) : T.teilen) {
                        s.teilen()
                        if s.zustand != .aus { teilenGeklickt() }   // startet nichts, bleibt das Fenster mit dem Grund stehen
                    }
                    .disabled(!kannTeilen)
                } else {
                    // Während des Abbaus gesperrt: sonst stünde unter dem Zeiger gleich wieder „Teilen“.
                    Button(s.zustand == .endet ? T.wirdBeendet : T.teilungBeendenFenster) {
                        s.teilungVomNutzerBeenden()
                        ansicht.neuZeichnen()
                    }
                    .disabled(s.zustand == .endet)
                }
            }
            .buttonStyle(TeilenKnopf())
            .padding(.top, 14)

            if !bedienbar {
                Text(T.teilungLaeuft).font(.system(size: 11.5)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            }
            Text(T.zurueckJederzeit).font(.system(size: 11.5)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 6)

            kopf(T.fensterBeimEndeTitel)
            VStack(spacing: 4) {
                beimEndeKnopf(.teilung, T.fensterBeimEndeTeilung)
                beimEndeKnopf(.start, T.fensterBeimEndeStart)
            }
            Text(T.fensterBeimEndeErklaerung).font(.system(size: 11)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
        }
    }

    private func beimEndeKnopf(_ wahl: FensterBeimEnde, _ text: String) -> some View {
        Button {
            beimEnde = wahl
            FensterBeimEnde.aktuell = wahl
        } label: {
            Text(text).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .buttonStyle(WahlKnopf(gewaehlt: beimEnde == wahl, hoehe: 28))
    }

    /// Der Grund, warum sich das Fenster geöffnet hat (`sitzung.hinweis`): roter Kasten oben rechts, weiße Schrift wie die
    /// rote Rückfrage. Ohne Hinweis fehlt er ganz.
    @ViewBuilder private var grundKasten: some View {
        if let h = s.hinweis, !h.isEmpty {
            Text(h)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.white)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14).padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(nsColor: .systemRed), in: RoundedRectangle(cornerRadius: 8))
                .padding(.top, 6)
        }
    }

    // MARK: Teile

    /// Fähnchen wie ChargeLimit/LocDict: aktive Sprache voll, andere blass.
    private var fahnen: some View {
        HStack(spacing: 10) {
            fahne("🇩🇪", .de)
            fahne("🇬🇧", .en)
        }
    }

    private func fahne(_ symbol: String, _ ziel: Sprache) -> some View {
        Button {
            Sprache.aktuell = ziel
            zugBeenden()            // die neu aufgebaute Ansicht hat den Tastatur-Fokus nicht mehr
            ansicht.neuZeichnen()
            spracheGewechselt()
        } label: {
            Text(symbol).font(.system(size: 17)).opacity(Sprache.aktuell == ziel ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .help(ziel == .de ? "Deutsch" : "English")
    }

    /// Abschnittskopf (`h3`): links fett, rechts leise (Zähler oder Hinweis).
    private func kopf(_ text: String, rechts: String? = nil, rot: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text).font(.system(size: 13, weight: .semibold))
            Spacer(minLength: 8)
            if let rechts {
                Text(rechts).font(.system(size: 11.5)).foregroundStyle(rot ? Color.warnrot : .secondary)
            }
        }
        .padding(.top, 14).padding(.bottom, 6)
    }

    /// Unter dem Bild steht immer nur ein Satz, der wichtigste: unmöglich (rot), Linie fest, Pfeiltasten, sonst die Zahlen.
    @ViewBuilder private func unterschrift(_ m: Monitor?) -> some View {
        Group {
            if let m, let f = form(m) {
                if let fe = fehler(m) {
                    Text(T.aufteilungsfehler(fe)).foregroundStyle(Color.warnrot)
                } else {
                    Text(liniensatz(m, f)).foregroundStyle(.secondary)
                }
            } else {
                Text(T.nichtGeteilt).foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 12))
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, minHeight: 17)
    }

    private func liniensatz(_ m: Monitor, _ f: Teilform) -> String {
        guard let l = auswahl, f.lage(l) != nil else { return T.zahlenZeigen }
        let rechnung = Linienzug(monitor: m, stufe: stufe(m))
        if !rechnung.beweglich(f, l, raster: false) { return T.linieFest }
        if linienFrei { return T.pfeiltasten }
        return rechnung.beweglich(f, l, raster: true) ? T.zahlenZeigen : T.imRasterFest
    }

    private func monitorZeile(_ z: MonitorZeile) -> some View {
        let m = z.monitor, istGewaehlt = gewaehlt?.uuid == m.uuid
        let f = form(m)
        let zusatz = (m.istHaupt ? T.hauptbildschirm + " · " : "") + (f.map { T.bereicheAnzahl($0.anzahl) } ?? T.ungeteilt)
        return Button {
            s.gewaehlteUUID = m.uuid
            hover = nil
            ansicht.neuZeichnen()
        } label: {
            HStack(spacing: 10) {
                MiniMonitor(monitor: m, form: f, rot: roteSpalten(m))
                VStack(alignment: .leading, spacing: 1) {
                    Text(z.titel).font(.system(size: 13.5)).lineLimit(1).truncationMode(.tail)
                    Text(zusatz).font(.system(size: 11.5)).foregroundStyle(fehler(m) != nil ? Color.warnrot : .secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 5).padding(.horizontal, 8)
            .background(RoundedRectangle(cornerRadius: 7).fill(istGewaehlt ? toene.zeileWahl : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Baukasten

    @ViewBuilder private func baukasten(_ m: Monitor) -> some View {
        let f = form(m), k = f?.spalten.count ?? 0
        kopf(T.wieAufteilen, rechts: (f?.anzahl ?? 0) >= 2 && bedienbar ? T.linienHinweis : nil)
        HStack {
            Text(T.spaltenNebeneinander).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            if let f, k >= 2, !Baukasten.istGleichBreit(f) {
                Button(T.gleichBreit) {
                    var neu = f
                    for (i, b) in Teilform.gleich(k).enumerated() { neu.spalten[i].breite = b }
                    setzeForm(neu, m)
                }
                .buttonStyle(KleinKnopf())
            }
        }
        .font(.system(size: 11.5))
        .frame(height: 24)
        .padding(.bottom, 4)
        HStack(spacing: 6) {
            ForEach(0...3, id: \.self) { n in
                Button {
                    hover = nil
                    setzeForm(Baukasten.mitSpalten(n, alt: f, andere: andere(m)), m)
                } label: {
                    HStack(spacing: 5) {
                        if n > 0 { SpaltenSymbol(anzahl: n) }
                        Text(n == 0 ? T.ungeteilt : "\(n)")
                    }
                }
                .buttonStyle(WahlKnopf(gewaehlt: n == k))
            }
        }
        if let f {
            let voll = f.anzahl >= Teilform.hoechstensJeMonitor
            HStack {
                Text(T.bereicheUebereinander).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text(T.vonAufMonitor(f.anzahl)).foregroundStyle(voll ? Color.warnrot : .secondary)
                if !Baukasten.istGleichHoch(f) {
                    Button(T.gleichHoch) {
                        var neu = f
                        for i in neu.spalten.indices { neu.spalten[i].hoehen = Teilform.gleich(neu.spalten[i].bereiche) }
                        setzeForm(neu, m)
                    }
                    .buttonStyle(KleinKnopf())
                }
            }
            .font(.system(size: 11.5))
            .frame(height: 24)
            .padding(.top, 10).padding(.bottom, 4)
            stapel(m, f)
        }
        Text(warnung(m) ?? "")
            .font(.system(size: 11.5)).foregroundStyle(Color.warnrot)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 15, alignment: .topLeading)
            .padding(.top, 5)
    }

    /// Zeile „− n +“ je Spalte.
    private func stapel(_ m: Monitor, _ f: Teilform) -> some View {
        let k = f.spalten.count, breiten = Baukasten.zellbreiten(f, platz: Self.linkeBreite - 6 * CGFloat(k - 1))
        let rot = roteSpalten(m), unten = k == 1 ? 2 : 1
        let monVoll = f.anzahl >= Teilform.hoechstensJeMonitor
        let gesamtVoll = andere(m) + f.anzahl >= Teilform.hoechstensGesamt
        return HStack(spacing: 6) {
            ForEach(f.spalten.indices, id: \.self) { i in
                let n = f.spalten[i].bereiche, hell = hover == i
                let plusAus = n >= 3 || monVoll || gesamtVoll
                let plusTipp = n >= 3 ? T.hoechstensUebereinander
                    : monVoll ? T.hoechstensJeMonitor : gesamtVoll ? T.hoechstensGesamt : T.einBereichMehr
                HStack(spacing: 0) {
                    Button("−") { aendere(f, i, -1, m) }
                        .buttonStyle(KleinKnopf(breite: 22, hoehe: 22, schrift: 15))
                        .disabled(n <= unten)
                        .help(T.einBereichWeniger)
                    Spacer(minLength: 0)
                    Text("\(n)").font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(rot.contains(i) ? Color.warnrot : .primary)
                    Spacer(minLength: 0)
                    Button("+") { aendere(f, i, 1, m) }
                        .buttonStyle(KleinKnopf(breite: 22, hoehe: 22, schrift: 15))
                        .disabled(plusAus)
                        .help(plusTipp)
                }
                .padding(.horizontal, 4)
                .frame(width: breiten[i], height: 32)
                .background(RoundedRectangle(cornerRadius: 6).fill(hell ? toene.wahl : toene.knopf))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(
                    rot.contains(i) ? Color.warnrot : hell ? Color.tiefblau : toene.linie, lineWidth: 1))
                .onHover { drin in
                    if drin { hover = i } else if hover == i { hover = nil }
                }
            }
        }
    }

    private func aendere(_ f: Teilform, _ i: Int, _ d: Int, _ m: Monitor) {
        var neu = f
        neu.spalten[i].hoehen = Teilform.gleich(min(3, max(1, f.spalten[i].bereiche + d)))
        setzeForm(neu, m)
    }

    /// Rote Zeile unter dem Baukasten: zu viele insgesamt, Tipp bei „zu klein“ oder ein anderer Monitor geht so nicht.
    private func warnung(_ m: Monitor) -> String? {
        if summe > Teilform.hoechstensGesamt { return T.hoechstensGesamtBitte }
        if fehler(m) == .zuKlein { return T.zuKleinTipp }
        if let anderer = Monitornamen.zeilen(s.monitore).first(where: { $0.monitor.uuid != m.uuid && fehler($0.monitor) != nil }) {
            return T.andererMonitorGehtNicht(anderer.titel)
        }
        return nil
    }

    /// Stufe je Monitor: nur mögliche Stufen wählbar; ungeteilt ist keine wählbar.
    private func stufenReihe(_ m: Monitor?) -> some View {
        let moeglich: [Stufe] = m.flatMap { m in form(m).map { s.moeglicheStufen(form: $0, uuid: m.uuid) } } ?? []
        return HStack(spacing: 6) {
            ForEach(Stufe.allCases, id: \.self) { st in
                Button {
                    if let m { setzeStufe(st, m) }
                } label: {
                    Text(T.stufe(st).replacingOccurrences(of: " ", with: "\n"))
                        .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.85)
                        .padding(.horizontal, 3).padding(.vertical, 2)
                }
                .buttonStyle(WahlKnopf(gewaehlt: m.map(stufe) == st))
                .disabled(!moeglich.contains(st))
                .help(moeglich.contains(st) ? "" : T.nichtMoeglich)
            }
        }
    }

    // MARK: Speicherplätze

    /// Entspricht der Platz genau der Einstellung im Fenster (Form und Stufe je Monitor)?
    private func passt(_ p: Platz) -> Bool {
        s.monitore.allSatisfy { m in
            let e = p.monitore.first { $0.uuid == m.uuid }, f = form(m)
            return e?.form == f && (f == nil || e?.stufe == stufe(m))
        }
    }
    private var passenderPlatz: Int? { s.plaetze.firstIndex { $0.map(passt) ?? false } }
    private var ersterFreier: Int? { s.plaetze.firstIndex { $0 == nil } }
    /// Gibt es etwas zu speichern? Während einer Teilung immer (die laufende), sonst mindestens ein geteilter Monitor.
    /// Gibt es etwas zu speichern? Während einer Teilung die laufende, sonst nur eine Einstellung, die sich teilen ließe.
    private var etwasZuSpeichern: Bool { !bedienbar || kannTeilen }

    /// Klick auf einen Platz im Fenster: holt ihn in den Baukasten (gestartet wird mit „Teilen“, Entwurf 2b); während
    /// einer Teilung ist der Baukasten gesperrt — dann geschieht nichts.
    private func laden(_ p: Platz) {
        guard bedienbar else { return }
        zugBeenden()
        frage = nil
        hover = nil
        let bekannt = Set(s.monitore.map(\.uuid))
        let eintraege = p.monitore.filter { bekannt.contains($0.uuid) }
        s.formen = Dictionary(uniqueKeysWithValues: eintraege.compactMap { e in e.form.map { (e.uuid, $0) } })
        // Stufen der Monitore des Platzes übernehmen, die anderer (gerade abwesender) Monitore behalten.
        var stufen = s.stufen
        for e in eintraege { stufen[e.uuid] = e.stufe }
        s.stufen = stufen
        if let erster = s.monitore.first(where: { m in eintraege.contains { $0.uuid == m.uuid && $0.form != nil } }) {
            s.gewaehlteUUID = erster.uuid
        }
        ansicht.neuZeichnen()
    }

    private func speichern(_ i: Int) {
        frage = nil
        s.speichere(platz: i)
        ansicht.neuZeichnen()
    }

    private var speicherteil: some View {
        let plaetze = s.plaetze, passend = passenderPlatz
        // Sichtbar nur „alle belegt“; „liegt schon auf Platz n“ zeigt die Zeile selbst („gerade im Fenster“), hier nur als Tipp.
        let hinweis: String? = etwasZuSpeichern && passend == nil && ersterFreier == nil ? T.alleBelegt : nil
        let tipp = !etwasZuSpeichern ? T.nichtsZuSpeichern : passend.map { T.schonGespeichert($0 + 1) } ?? hinweis ?? ""
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                Text(T.gespeichertFuerSet).font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 8)
                Button(T.speichern) { if let i = ersterFreier { speichern(i) } }
                    .buttonStyle(KleinKnopf())
                    .disabled(ersterFreier == nil || passend != nil || !etwasZuSpeichern)
                    .help(tipp)
            }
            .padding(.top, 14).padding(.bottom, 4)
            Text(Plaetze.setBeschreibung(s.monitore))
                .font(.system(size: 11.5)).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.tail)
                .padding(.bottom, 6)
            VStack(spacing: 0) {
                ForEach(plaetze.indices, id: \.self) { i in
                    if i > 0 { Rectangle().fill(toene.linie).frame(height: 1) }
                    platzZeile(i, plaetze[i], an: passend == i)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(toene.linie, lineWidth: 1))
            if let hinweis {
                Text(hinweis).font(.system(size: 11.5)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 5)
            }
        }
    }

    @ViewBuilder private func platzZeile(_ i: Int, _ p: Platz?, an: Bool) -> some View {
        if let f = frage, f.platz == i, let p {
            rueckfrageZeile(f, p)
        } else if let p {
            HStack(spacing: 10) {
                Text("\(i + 1)").font(.system(size: 11.5)).foregroundStyle(.secondary).frame(width: 10)
                AnordnungsBild(monitore: p.monitore, groesse: Plaetze.bildFenster)
                VStack(alignment: .leading, spacing: 1) {
                    Text(Plaetze.name(p)).lineLimit(1).truncationMode(.tail)
                    if an {
                        Text(T.geradeImFenster).font(.system(size: 11))
                            .foregroundStyle(toene.dunkel ? Color.kachelblau : Color.tiefblau)
                    }
                }
                Spacer(minLength: 4)
                Menu {
                    Button(T.ueberschreibenMenue) { frage = PlatzFrage(art: .ueberschreiben, platz: i) }
                        .disabled(!etwasZuSpeichern)
                    Divider()
                    Button(T.loeschenMenue) { frage = PlatzFrage(art: .loeschen, platz: i) }
                } label: {
                    Text("⋯").font(.system(size: 14))
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden)
                .frame(width: 24, height: 22)
                .background(RoundedRectangle(cornerRadius: 5).fill(toene.knopf))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(toene.knopfRand, lineWidth: 1))
                .help(T.mehrTipp)
            }
            .padding(.leading, 8).padding(.trailing, 5).padding(.vertical, 5)
            .background(an ? toene.zeileWahl : hoverPlatz == i ? toene.knopf : Color.clear)
            .contentShape(Rectangle())
            .onTapGesture { laden(p) }
            .onHover { drin in if drin { hoverPlatz = i } else if hoverPlatz == i { hoverPlatz = nil } }
            .help(bedienbar ? T.platzLadenTipp : T.platzLadenGesperrt)
        } else {
            let kann = etwasZuSpeichern && passenderPlatz == nil
            HStack(spacing: 10) {
                Text("\(i + 1)").font(.system(size: 11.5)).foregroundStyle(.secondary).frame(width: 10)
                Text(hoverPlatz == i && kann ? T.hierSpeichern : T.frei).font(.system(size: 12))
                    .foregroundStyle(hoverPlatz == i && kann ? (toene.dunkel ? Color.kachelblau : Color.tiefblau) : .secondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).frame(minHeight: 32)
            .background(hoverPlatz == i && kann ? toene.knopf : Color.clear)
            .contentShape(Rectangle())
            .onTapGesture { if kann { speichern(i) } }
            .onHover { drin in if drin { hoverPlatz = i } else if hoverPlatz == i { hoverPlatz = nil } }
        }
    }

    private func rueckfrageZeile(_ f: PlatzFrage, _ p: Platz) -> some View {
        let name = Plaetze.name(p)
        return VStack(alignment: .leading, spacing: 6) {
            Text(f.art == .loeschen ? T.frageLoeschen(f.platz + 1, name) : T.frageUeberschreiben(f.platz + 1, name))
                .font(.system(size: 12.5)).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Spacer(minLength: 0)
                Button(T.abbrechen) { frage = nil }
                    .buttonStyle(KleinKnopf(hoehe: 22))
                    .keyboardShortcut(.cancelAction)
                if f.art == .loeschen {
                    Button(T.loeschen) {
                        frage = nil
                        s.loesche(platz: f.platz)
                        ansicht.neuZeichnen()
                    }
                    .buttonStyle(KleinKnopf(hoehe: 22, farbe: .warnrot))
                } else {
                    Button(T.ueberschreiben) { speichern(f.platz) }
                        .buttonStyle(KleinKnopf(hoehe: 22, farbe: .tiefblau))
                }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 7)
        .background(toene.wahl)
    }
}

// MARK: - Fuß

/// Eigene Ansicht, damit der Fuß beim Ziehen einer Linie nicht mitrechnet: Er fragt macOS nach der Aufnahme-Erlaubnis, und jede
/// Frage kostet rund 9 ms (gemessen; ein Bild hat 16,7).
private struct Fuss: View {
    @ObservedObject var ansicht: Ansicht
    private var s: SitzungSteuerung { ansicht.sitzung }

    var body: some View {
        let aufnahme = s.bildschirmaufnahmeErlaubt, kurzbefehl = s.kurzbefehlDa      // je Aufbau nur einmal fragen
        VStack(alignment: .leading, spacing: 0) {
            Divider().padding(.horizontal, -16).padding(.top, 12)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                HStack(spacing: 0) {
                    haken(T.aufnahmeKurz, ok: aufnahme)
                    Text(" · ")
                    haken(T.kurzbefehlKurz, ok: kurzbefehl)
                }
                .fixedSize()
                Spacer(minLength: 0)
                if s.zustand == .aus && s.teilungBeendenSichtbar {      // ohne laufende Teilung: gemerkte Rückkehr löschen
                    Button(T.teilungBeendenFenster) {
                        s.teilungVomNutzerBeenden()
                        ansicht.neuZeichnen()
                    }
                    .buttonStyle(.plain)
                }
                Button(T.appBeendenFenster) { s.appBeenden() }
                    .buttonStyle(.plain).fixedSize()
            }
            .font(.system(size: 12)).foregroundStyle(.secondary)
            .padding(.top, 10)
            // Immer nur ein Schritt: erst die Aufnahme, dann der Kurzbefehl.
            if !aufnahme {
                nachholZeile(T.erlaubnisHinweis, knopf: T.erlauben) { Erlaubnisse.aufnahmeErlauben() }
            } else if !kurzbefehl {
                nachholZeile(T.kurzbefehlErklaerung, knopf: T.kurzbefehlHinzufuegen) { Erlaubnisse.kurzbefehlHinzufuegen() }
            }
            autostartZeile.padding(.top, 8)
        }
    }

    private func nachholZeile(_ text: String, knopf: String, aktion: @escaping @MainActor () -> Void) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            Button(knopf) {
                aktion()
                ansicht.neuZeichnen()
            }
            .buttonStyle(.link).fixedSize()
        }
        .font(.system(size: 11)).padding(.top, 4)
    }

    private func haken(_ text: String, ok: Bool) -> some View {
        HStack(spacing: 3) {
            Text(ok ? "✓" : "✗").foregroundStyle(ok ? Color.secondary : Color.warnrot).fontWeight(ok ? .regular : .bold)
            Text(text)
        }
    }

    /// Autostart wie bei ChargeLimit: grüner Haken = eingeschaltet, sonst rotes Kreuz; „wartet auf Erlaubnis“ → Link
    /// zu den Systemeinstellungen. Angelegt wird nur auf Klick (`Autostart.umschalten`).
    private var autostartZeile: some View {
        let status = Autostart.status
        return HStack {
            Button {
                Autostart.umschalten()
                ansicht.neuZeichnen()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: status == .enabled ? "checkmark" : "xmark")
                        .font(.system(size: 8, weight: .heavy)).foregroundStyle(.white)
                        .frame(width: 14, height: 14)
                        .background(Circle().fill(status == .enabled ? Color.green : Color.red))
                    Text(T.autostart).font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Spacer(minLength: 8)
            if status == .requiresApproval {
                Button(T.erlauben) { Autostart.erlaubenOeffnen() }
                    .buttonStyle(.link).font(.system(size: 11.5)).help(T.autostartWartet)
            }
        }
    }
}

/// Vorgaben für Fensterbilder: Schalter, gewählte Linie, und ob sie gerade gezogen wird.
struct Linienvorschau {
    var frei = false
    var auswahl: Linie?
    var gezogen = false
}

/// Offene Rückfrage an einem Speicherplatz.
struct PlatzFrage: Equatable {
    enum Art { case ueberschreiben, loeschen }
    let art: Art
    let platz: Int          // 0 … 4
}

#if DEBUG
/// Vorschau ohne Sitzung (Xcode-Vorschau-Fenster), mit der Attrappe.
struct Fenster_Previews: PreviewProvider {
    @MainActor static var previews: some View {
        Fenster(ansicht: Ansicht(sitzung: AttrappenSitzung()), teilenGeklickt: {})
    }
}
#endif
