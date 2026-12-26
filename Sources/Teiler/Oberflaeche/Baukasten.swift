// Baukasten.swift — Rechnung und Bauteile des Fensters nach Entwurf 2b „Baukasten“
// (outputs/entwuerfe/aufteilung/2b-baukasten.html + basis.css/basis.js; Maße und Farben von dort übernommen).
// Rechnet nur mit `Teilform` (TeilerKit); ob eine Form an einem Monitor geht, entscheidet die Sitzung (`pruefe`).
import AppKit
import SwiftUI
import TeilerKit

// MARK: - Rechnung

enum Baukasten {
    /// Rastpunkte der Breiten-Griffe in Zwölfteln: ¼ ⅓ ½ ⅔ ¾.
    static let rast = [3, 4, 6, 8, 9]

    /// Gleich breite Spalten: 1 → [12], 2 → [6, 6], 3 → [4, 4, 4].
    static func gleichBreit(_ k: Int) -> [Int] { Array(repeating: 12 / max(k, 1), count: max(k, 1)) }

    static func istGleichBreit(_ f: Teilform) -> Bool { f.spalten.allSatisfy { $0.zwoelftel * f.spalten.count == 12 } }

    /// Innere Spaltengrenzen in Zwölfteln (bei 3 Spalten zwei Werte).
    static func grenzen(_ f: Teilform) -> [Int] {
        var summe = 0
        return f.spalten.dropLast().map { summe += $0.zwoelftel; return summe }
    }

    /// Die Form mit Griff `j` auf `zwoelftel` gesetzt.
    static func mitGrenze(_ f: Teilform, griff j: Int, zwoelftel z: Int) -> Teilform {
        var g = grenzen(f)
        guard g.indices.contains(j) else { return f }
        g[j] = z
        let kanten = [0] + g + [12]
        var neu = f
        for i in neu.spalten.indices { neu.spalten[i].zwoelftel = kanten[i + 1] - kanten[i] }
        return neu
    }

    /// Nächster erlaubter Rastpunkt für Griff `j` an der Stelle `anteil` (0…1 der Monitorbreite); jede Spalte bleibt ≥ ¼.
    static func einrasten(_ f: Teilform, griff j: Int, anteil: CGFloat) -> Int? {
        let g = grenzen(f)
        guard g.indices.contains(j) else { return nil }
        let unten = (j > 0 ? g[j - 1] : 0) + Teilform.mindestZwoelftel
        let oben = (j < g.count - 1 ? g[j + 1] : 12) - Teilform.mindestZwoelftel
        let ziel = anteil * 12
        return rast.filter { $0 >= unten && $0 <= oben }.min { abs(CGFloat($0) - ziel) < abs(CGFloat($1) - ziel) }
    }

    /// Neue Spaltenzahl (0 = ungeteilt). Bereiche je Spalte bleiben, soweit es sie gab; eine einzelne Spalte hat mindestens
    /// zwei Bereiche (sonst wäre sie „ungeteilt“); über 9 je Monitor bzw. 12 insgesamt (`andere` = Bereiche der anderen
    /// Monitore) wird bei der vollsten Spalte gekürzt. Breiten bleiben bei gleicher Spaltenzahl, sonst gleich breit.
    static func mitSpalten(_ k: Int, alt: Teilform?, andere: Int) -> Teilform? {
        guard (1...3).contains(k) else { return nil }
        var n = (0..<k).map { i -> Int in
            guard let alt, alt.spalten.indices.contains(i) else { return 1 }
            return alt.spalten[i].bereiche
        }
        if k == 1 && n[0] < 2 { n[0] = 2 }
        let grenze = min(Teilform.hoechstensJeMonitor, Teilform.hoechstensGesamt - andere), unten = k == 1 ? 2 : k
        while n.reduce(0, +) > max(grenze, unten), let gross = n.max(), let i = n.firstIndex(of: gross) { n[i] -= 1 }
        let breiten = alt?.spalten.count == k ? alt!.spalten.map(\.zwoelftel) : gleichBreit(k)
        return Teilform(zip(breiten, n).map { Teilform.Spalte(zwoelftel: $0, bereiche: $1) })
    }

    /// Bereiche als Anteile des Monitors (0…1, y von oben), mit Spaltennummer. Ungeteilt = ein ganzes Feld (Spalte 0).
    static func rechtecke(_ f: Teilform?) -> [(spalte: Int, rahmen: CGRect)] {
        guard let f else { return [(0, CGRect(x: 0, y: 0, width: 1, height: 1))] }
        var x = 0, ergebnis: [(Int, CGRect)] = []
        for (i, sp) in f.spalten.enumerated() {
            let b = max(sp.bereiche, 1)
            for k in 0..<b {
                ergebnis.append((i, CGRect(x: CGFloat(x) / 12, y: CGFloat(k) / CGFloat(b),
                                           width: CGFloat(sp.zwoelftel) / 12, height: 1 / CGFloat(b))))
            }
            x += sp.zwoelftel
        }
        return ergebnis
    }

    /// Maße wie die echte Rechnung (`berechneAufteilung`, TeilerKit/Aufteilung.swift): Spaltenbreite = abgerundet
    /// (Monitorbreite × Zwölftel / 12), der Rest punktweise an die ersten Spalten; Zeilenhöhen = Monitorhöhe / Bereiche,
    /// Rest an die ersten, je mit der Stufe umgerechnet; Spalten mit weniger Bereichen teilen die Blockhöhe der vollsten.
    /// Je Spalte: Breite und die Höhen ihrer Bereiche (oben → unten).
    static func masse(_ m: Monitor, _ f: Teilform, _ st: Stufe) -> [(breite: CGFloat, hoehen: [CGFloat])] {
        let spalten = f.spalten
        let breiten = verteilt(m.rahmen.width, anteile: spalten.map(\.zwoelftel), teiler: 12).map(st.punkte)
        let meiste = spalten.map(\.bereiche).max() ?? 1
        let zeilen = verteilt(m.rahmen.height, anteile: Array(repeating: 1, count: meiste), teiler: meiste).map(st.punkte)
        let block = zeilen.reduce(0, +)
        // Gesperrte Breiten (gemessen, siehe Aufteilung.swift): bei Stufe ≠ „wie heute“ 2 Punkte schmaler.
        let pixel = CGFloat(m.faktor)
        let sperr = breiten.contains { [3840, 4096].contains($0 * pixel) }
        return spalten.indices.map { i in
            let n = max(spalten[i].bereiche, 1)
            let b = sperr && [3840, 4096].contains(breiten[i] * pixel) && st != .wieHeute ? breiten[i] - 2 : breiten[i]
            let h = n == meiste ? zeilen
                : verteilt(block, anteile: Array(repeating: 1, count: n), teiler: n)
            return (b, h)
        }
    }

    /// `gesamt × anteil / teiler`, abgerundet; der Rest geht punktweise an die ersten (wie `spaltenmasse`/`kachelmasse`).
    private static func verteilt(_ gesamt: CGFloat, anteile: [Int], teiler: Int) -> [CGFloat] {
        let basis = anteile.map { (gesamt * CGFloat($0) / CGFloat(teiler)).rounded(.down) }
        let rest = gesamt - basis.reduce(0, +)
        return basis.enumerated().map { CGFloat($0.offset) < rest ? $0.element + 1 : $0.element }
    }

    /// Größe eines Bereichs dieser Spalte in Punkten (Anzeige „wirkt wie …“): wie die echte Rechnung, bei Rest-Punkten
    /// die größere (oberste) Kachel.
    static func groesse(_ m: Monitor, _ f: Teilform, spalte i: Int, _ st: Stufe) -> CGSize {
        guard f.spalten.indices.contains(i) else { return .zero }
        let x = masse(m, f, st)[i]
        return CGSize(width: x.breite, height: x.hoehen.first ?? 0)
    }

    /// Einfache Mindestregel (Anzeige in Rot, Attrappe): schmaler als 640 oder niedriger als 540 (Retina) bzw. 480 Punkte —
    /// geprüft an der kleinsten Kachel der Spalte, wie die echte Rechnung. `spalte` = Index in `f`.
    static func zuKlein(_ m: Monitor, _ f: Teilform, spalte i: Int, _ st: Stufe) -> Bool {
        guard f.spalten.indices.contains(i) else { return true }
        let x = masse(m, f, st)[i]
        return x.breite < 640 || (x.hoehen.min() ?? 0) < (m.faktor == 2 ? 540 : 480)
    }
}

/// Ein Bereich (Anteile 0…1) in einem Innenrechteck, mit halber Lücke zu jedem Nachbarn (wie `schirm()` im Entwurf).
func teilFlaeche(_ r: CGRect, in innen: CGRect, luecke lu: CGFloat) -> CGRect {
    let links = r.minX > 0.001, rechts = r.maxX < 0.999, oben = r.minY > 0.001, unten = r.maxY < 0.999
    return CGRect(x: innen.minX + r.minX * innen.width + (links ? lu / 2 : 0),
                  y: innen.minY + r.minY * innen.height + (oben ? lu / 2 : 0),
                  width: r.width * innen.width - (links ? lu / 2 : 0) - (rechts ? lu / 2 : 0),
                  height: r.height * innen.height - (oben ? lu / 2 : 0) - (unten ? lu / 2 : 0))
}

// MARK: - Farben

/// Farben aus dem Logo: Nachtblau (Monitor), Kachelblau (Bereiche), Tiefblau (Handlung, weiße Schrift lesbar).
extension Color {
    static let nachtblau = Color(red: 0x1E / 255, green: 0x24 / 255, blue: 0x33 / 255)
    static let kachelblau = Color(red: 0x8F / 255, green: 0xB8 / 255, blue: 0xFF / 255)
    static let tiefblau = Color(red: 0x3A / 255, green: 0x6B / 255, blue: 0xDF / 255)
    static let warnrot = Color(red: 0xD9 / 255, green: 0x3A / 255, blue: 0x2B / 255)
    static let zuKleinRot = Color(red: 0xF2 / 255, green: 0xA4 / 255, blue: 0x9B / 255)
}

/// Töne aus basis.css, je nach Hell/Dunkel.
struct Toene {
    let dunkel: Bool
    init(_ schema: ColorScheme) { dunkel = schema == .dark }
    var knopf: Color { dunkel ? .white.opacity(0.06) : .black.opacity(0.045) }
    var knopfRand: Color { dunkel ? .white.opacity(0.18) : .black.opacity(0.16) }
    var linie: Color { dunkel ? .white.opacity(0.13) : .black.opacity(0.12) }
    var wahl: Color { dunkel ? Color(red: 98 / 255, green: 140 / 255, blue: 240 / 255).opacity(0.25) : .tiefblau.opacity(0.13) }
    var zeileWahl: Color { dunkel ? .white.opacity(0.10) : .tiefblau.opacity(0.11) }
    /// Im Dunkeln heben sich die Monitore mit einem feinen hellen Rand vom Grau ab.
    var monitorRand: Color? { dunkel ? .white.opacity(0.30) : nil }
}

// MARK: - Bühne (großes Bild des gewählten Monitors mit Breiten-Griffen)

/// Maße der Bühne wie `DQ.buehne` (300 breit; Studio 80 %, MacBook 74 % der Breite; Rand 7).
struct BuehnenMass {
    static let breite: CGFloat = 300
    static let hoehe: CGFloat = 173
    let schirm: CGRect
    let innen: CGRect
    let eingebaut: Bool
    init(monitor: Monitor?) {
        let b = max(monitor?.rahmen.width ?? 16, 1), h = max(monitor?.rahmen.height ?? 9, 1)
        eingebaut = monitor?.istEingebaut ?? false
        var sw = Self.breite * (eingebaut ? 0.74 : 0.8), sh = sw * h / b
        if sh > 150 { sh = 150; sw = sh * b / h }           // hochkant: nicht höher als die Bühne
        schirm = CGRect(x: (Self.breite - sw) / 2, y: 8, width: sw, height: sh)
        innen = schirm.insetBy(dx: 7, dy: 7)
    }
    func x(_ zwoelftel: Int) -> CGFloat { innen.minX + CGFloat(zwoelftel) / 12 * innen.width }
}

struct BuehnenBild: View {
    let monitor: Monitor?
    let form: Teilform?
    let stufe: Stufe
    var rot: Set<Int> = []
    var hervorgehoben: Int?
    var griffeAktiv = true
    @Binding var ziehen: Int?
    var grenzeSetzen: (Int, Int) -> Void = { _, _ in }
    @Environment(\.colorScheme) private var schema

    var body: some View {
        let mass = BuehnenMass(monitor: monitor)
        ZStack(alignment: .topLeading) {
            Canvas { ctx, _ in zeichnen(&ctx, mass) }
            if griffeAktiv, let form, form.spalten.count >= 2 {
                ForEach(Array(Baukasten.grenzen(form).enumerated()), id: \.offset) { j, g in
                    Color.clear
                        .frame(width: 18, height: mass.innen.height)
                        .contentShape(Rectangle())
                        .pointerStyle(.columnResize)
                        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("buehne"))
                            .onChanged { w in
                                ziehen = j
                                let anteil = (w.location.x - mass.innen.minX) / max(mass.innen.width, 1)
                                if let z = Baukasten.einrasten(form, griff: j, anteil: anteil), z != g { grenzeSetzen(j, z) }
                            }
                            .onEnded { _ in ziehen = nil })
                        .position(x: mass.x(g), y: mass.innen.midY)
                }
            }
        }
        .frame(width: BuehnenMass.breite, height: BuehnenMass.hoehe)
        .coordinateSpace(.named("buehne"))
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    private func zeichnen(_ ctx: inout GraphicsContext, _ m: BuehnenMass) {
        let toene = Toene(schema), s = m.schirm
        func flaeche(_ p: Path) {
            ctx.fill(p, with: .color(.nachtblau))
            if let r = toene.monitorRand { ctx.stroke(p, with: .color(r), lineWidth: 1) }
        }
        // Monitor, dann Fuß (Studio: Stiel und Balken · MacBook: Unterteil)
        flaeche(Path(roundedRect: s, cornerRadius: 10))
        if m.eingebaut {
            var p = Path()
            p.move(to: CGPoint(x: s.minX - 18, y: s.maxY))
            p.addLine(to: CGPoint(x: s.maxX + 18, y: s.maxY))
            p.addLine(to: CGPoint(x: s.maxX + 10, y: s.maxY + 9))
            p.addLine(to: CGPoint(x: s.minX - 10, y: s.maxY + 9))
            p.closeSubpath()
            flaeche(p)
        } else {
            flaeche(Path(CGRect(x: s.midX - 14, y: s.maxY, width: 28, height: 13)))
            flaeche(Path(roundedRect: CGRect(x: s.midX - 48, y: s.maxY + 12, width: 96, height: 6), cornerRadius: 3))
        }
        // Bereiche mit angedeuteten Zeilen (mehr Zeilen = mehr Inhalt je Stufe)
        let zeilen = 4 + stufe.rawValue
        let breiten: [CGFloat] = [0.85, 0.6, 0.78, 0.5, 0.7, 0.62, 0.8]
        for (spalte, r) in Baukasten.rechtecke(form) {
            let k = teilFlaeche(r, in: m.innen, luecke: 4)
            ctx.fill(Path(roundedRect: k, cornerRadius: 4), with: .color(rot.contains(spalte) ? .zuKleinRot : .kachelblau))
            let anzahl = min(zeilen, max(0, Int((k.height - 8) / 6)))
            for z in 0..<anzahl {
                let erste = z == 0
                let w = max(4, (erste ? 0.7 : breiten[z % 7]) * (k.width - 12))
                let zeile = CGRect(x: k.minX + 6, y: k.minY + 6 + CGFloat(z) * 6, width: w, height: erste ? 2.6 : 1.8)
                let farbe = erste ? Color(red: 0x4B / 255, green: 0x5F / 255, blue: 0x8A / 255).opacity(0.9)
                                  : Color(red: 0x6F / 255, green: 0x83 / 255, blue: 0xAD / 255).opacity(0.75)
                ctx.fill(Path(roundedRect: zeile, cornerRadius: 1), with: .color(farbe))
            }
        }
        guard let form, form.spalten.count >= 1 else { return }
        let kanten = [0] + Baukasten.grenzen(form) + [12]
        // Spalte unter dem Zeiger (Stapel-Zelle) weiß umrandet
        if let h = hervorgehoben, form.spalten.indices.contains(h) {
            let r = CGRect(x: m.x(kanten[h]) - 1.5, y: m.innen.minY - 1.5,
                           width: m.x(kanten[h + 1]) - m.x(kanten[h]) + 3, height: m.innen.height + 3)
            ctx.stroke(Path(roundedRect: r, cornerRadius: 5), with: .color(.white), lineWidth: 2)
        }
        guard griffeAktiv, form.spalten.count >= 2 else { return }
        // Rastpunkte beim Ziehen, am unteren Rand des Monitors
        if let j = ziehen, kanten.indices.contains(j + 1) {
            for p in Baukasten.rast {
                let an = p == kanten[j + 1], rad: CGFloat = an ? 2.2 : 1.5
                let mitte = CGPoint(x: m.x(p), y: s.maxY - 3.5)
                ctx.fill(Path(ellipseIn: CGRect(x: mitte.x - rad, y: mitte.y - rad, width: rad * 2, height: rad * 2)),
                         with: .color(an ? .white : Color(red: 0x8B / 255, green: 0x93 / 255, blue: 0xA7 / 255)))
            }
        }
        // Griffe: weiße Pillen auf den Spaltengrenzen
        for (j, g) in Baukasten.grenzen(form).enumerated() {
            let griff = Path(roundedRect: CGRect(x: m.x(g) - 3.5, y: m.innen.midY - 14, width: 7, height: 28), cornerRadius: 3.5)
            ctx.fill(griff, with: .color(ziehen == j ? .kachelblau : .white))
            ctx.stroke(griff, with: .color(.nachtblau), lineWidth: 1.5)
        }
    }
}

// MARK: - Kleine Bilder

/// Mini-Monitor der Monitorliste (68 × 42 wie im Entwurf): Seitenverhältnis des Geräts, ungeteilt = ein ganzes blaues Feld.
struct MiniMonitor: View {
    let monitor: Monitor
    let form: Teilform?
    var rot: Set<Int> = []
    @Environment(\.colorScheme) private var schema

    var body: some View {
        Canvas { ctx, size in
            let b = max(monitor.rahmen.width, 1), h = max(monitor.rahmen.height, 1)
            let sh = min(size.height, size.width * h / b), sw = sh * b / h
            let koerper = CGRect(x: (size.width - sw) / 2, y: (size.height - sh) / 2, width: sw, height: sh)
            let p = Path(roundedRect: koerper, cornerRadius: 4)
            ctx.fill(p, with: .color(.nachtblau))
            if let r = Toene(schema).monitorRand { ctx.stroke(p, with: .color(r), lineWidth: 1) }
            let innen = koerper.insetBy(dx: 3, dy: 3)
            for (spalte, r) in Baukasten.rechtecke(form) {
                ctx.fill(Path(roundedRect: teilFlaeche(r, in: innen, luecke: 2), cornerRadius: 1.5),
                         with: .color(rot.contains(spalte) ? .zuKleinRot : .kachelblau))
            }
        }
        .frame(width: 68, height: 42)
        .accessibilityHidden(true)
    }
}

/// Symbol der Spaltenknöpfe: Rahmen mit k − 1 senkrechten Linien (20 × 13).
struct SpaltenSymbol: View {
    let anzahl: Int
    var body: some View {
        Canvas { ctx, _ in
            let r = CGRect(x: 0.75, y: 0.75, width: 18.5, height: 11.5)
            ctx.stroke(Path(roundedRect: r, cornerRadius: 2), with: .foreground, lineWidth: 1.3)
            for i in 1..<max(anzahl, 1) {
                let x = r.minX + r.width * CGFloat(i) / CGFloat(anzahl)
                var p = Path()
                p.move(to: CGPoint(x: x, y: 1))
                p.addLine(to: CGPoint(x: x, y: 12))
                ctx.stroke(p, with: .foreground, lineWidth: 1.3)
            }
        }
        .frame(width: 20, height: 13)
    }
}

// MARK: - Knöpfe (flach, ohne Schatten; basis.css)

/// Wahlfeld (`.wahl`): dünner Rand, gewählt = 2 Punkte Tiefblau und leichte Tönung; ausgegraut, wenn nicht möglich.
struct WahlKnopf: ButtonStyle {
    let gewaehlt: Bool
    var hoehe: CGFloat = 34
    @Environment(\.isEnabled) private var aktiv
    @Environment(\.colorScheme) private var schema

    func makeBody(configuration: Configuration) -> some View {
        let t = Toene(schema)
        return configuration.label
            .font(.system(size: 12.5))
            .frame(maxWidth: .infinity).frame(minHeight: hoehe)
            .background(RoundedRectangle(cornerRadius: 6).fill(gewaehlt || configuration.isPressed ? t.wahl : t.knopf))
            .overlay(RoundedRectangle(cornerRadius: 6)
                .strokeBorder(gewaehlt ? Color.tiefblau : t.knopfRand, lineWidth: gewaehlt ? 2 : 1))
            .opacity(aktiv ? 1 : 0.35)
            .contentShape(Rectangle())
    }
}

/// Kleiner Knopf (`.knopf-klein`): „Gleich breit“, „−“, „+“, „Speichern“; mit `farbe` gefüllt und weiß beschriftet
/// (`.haupt` Tiefblau für „Überschreiben“, `.loesch` Rot für „Löschen“).
struct KleinKnopf: ButtonStyle {
    var breite: CGFloat?
    var hoehe: CGFloat?
    var schrift: CGFloat = 12
    var farbe: Color?
    @Environment(\.isEnabled) private var aktiv
    @Environment(\.colorScheme) private var schema

    func makeBody(configuration: Configuration) -> some View {
        let t = Toene(schema)
        return configuration.label
            .font(.system(size: schrift))
            .padding(.horizontal, breite == nil ? 8 : 0).padding(.vertical, hoehe == nil ? 2 : 0)
            .frame(width: breite, height: hoehe)
            .foregroundStyle(farbe == nil ? Color.primary : Color.white)
            .background(RoundedRectangle(cornerRadius: 5)
                .fill(farbe.map { AnyShapeStyle($0) } ?? AnyShapeStyle(configuration.isPressed ? t.wahl : t.knopf)))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(farbe ?? t.knopfRand, lineWidth: 1))
            .opacity(aktiv ? (farbe != nil && configuration.isPressed ? 0.8 : 1) : 0.35)
            .contentShape(Rectangle())
    }
}

/// „n Bereiche teilen“ (`.teilen`): volle Breite, 42 hoch, Tiefblau; grau, wenn nicht möglich.
struct TeilenKnopf: ButtonStyle {
    @Environment(\.isEnabled) private var aktiv
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .frame(maxWidth: .infinity).frame(height: 42)
            .foregroundStyle(Color.white)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.tiefblau))
            .opacity(aktiv ? (configuration.isPressed ? 0.75 : 1) : 0.45)
            .contentShape(Rectangle())
    }
}
