// Baukasten.swift — Rechnung und Bauteile des Fensters nach Entwurf 2b „Baukasten“
// (outputs/entwuerfe/aufteilung/2b-baukasten.html + basis.css/basis.js; Maße und Farben von dort übernommen).
// Rechnet nur mit `Teilform` (TeilerKit); ob eine Form an einem Monitor geht, entscheidet die Sitzung (`pruefe`).
import AppKit
import SwiftUI
import TeilerKit

// MARK: - Rechnung

enum Baukasten {
    static func istGleichBreit(_ f: Teilform) -> Bool { f.spalten.map(\.breite) == Teilform.gleich(f.spalten.count) }
    static func istGleichHoch(_ f: Teilform) -> Bool { f.spalten.allSatisfy { $0.hoehen == Teilform.gleich($0.bereiche) } }

    /// Neue Spaltenzahl (0 = ungeteilt; dieselbe Zahl ändert nichts). Alle Spalten werden gleich breit, die Höhen bleiben, soweit es
    /// die Spalte gab; eine einzelne Spalte hat mindestens zwei Bereiche (sonst wäre sie „ungeteilt“); über 9 je Monitor bzw. 12
    /// insgesamt (`andere` = Bereiche der anderen Monitore) wird bei der vollsten Spalte gekürzt, sie ist danach gleich hoch.
    static func mitSpalten(_ k: Int, alt: Teilform?, andere: Int) -> Teilform? {
        guard (1...3).contains(k) else { return nil }
        if let alt, alt.spalten.count == k { return alt }
        var hoehen = (0..<k).map { i -> [Int] in
            guard let alt, alt.spalten.indices.contains(i) else { return Teilform.gleich(1) }
            return alt.spalten[i].hoehen
        }
        if k == 1 && hoehen[0].count < 2 { hoehen[0] = Teilform.gleich(2) }
        let grenze = min(Teilform.hoechstensJeMonitor, Teilform.hoechstensGesamt - andere), unten = k == 1 ? 2 : k
        while hoehen.joined().count > max(grenze, unten), let gross = hoehen.map(\.count).max(),
              let i = hoehen.firstIndex(where: { $0.count == gross }) { hoehen[i] = Teilform.gleich(gross - 1) }
        return Teilform(zip(Teilform.gleich(k), hoehen).map { Teilform.Spalte(breite: $0, hoehen: $1) })
    }

    /// Bereiche als Anteile des Monitors (0…1, y von oben), mit Spalte und Zeile. Ungeteilt = ein ganzes Feld (Spalte 0, Zeile 0).
    static func rechtecke(_ f: Teilform?) -> [(spalte: Int, zeile: Int, rahmen: CGRect)] {
        guard let f else { return [(0, 0, CGRect(x: 0, y: 0, width: 1, height: 1))] }
        let ganz = CGFloat(Teilform.ganz)
        var x = 0, ergebnis: [(Int, Int, CGRect)] = []
        for (i, sp) in f.spalten.enumerated() {
            var y = 0
            for (z, h) in sp.hoehen.enumerated() {
                ergebnis.append((i, z, CGRect(x: CGFloat(x) / ganz, y: CGFloat(y) / ganz,
                                              width: CGFloat(sp.breite) / ganz, height: CGFloat(h) / ganz)))
                y += h
            }
            x += sp.breite
        }
        return ergebnis
    }

    /// Breiten der Zellen „− n +“: wie ihre Spalten, mindestens 64 (so viel brauchen die Knöpfe); die breiteste gibt ab.
    static func zellbreiten(_ f: Teilform, platz: CGFloat) -> [CGFloat] {
        var breiten = f.spalten.map { platz * CGFloat($0.breite) / CGFloat(Teilform.ganz) }
        for i in breiten.indices where breiten[i] < 64 {
            if let breiteste = breiten.indices.max(by: { breiten[$0] < breiten[$1] }) { breiten[breiteste] -= 64 - breiten[i] }
            breiten[i] = 64
        }
        return breiten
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

// MARK: - Bühne (großes Bild des gewählten Monitors mit ziehbaren Linien)

/// Maße der Bühne nach dem Entwurf „Linien frei ziehen“ (480 breit; Studio 460, MacBook 404; Rahmen 10).
struct BuehnenMass {
    static let breite: CGFloat = 480
    static let hoehe: CGFloat = 300
    let schirm: CGRect
    let innen: CGRect
    let eingebaut: Bool
    init(monitor: Monitor?) {
        let b = max(monitor?.rahmen.width ?? 16, 1), h = max(monitor?.rahmen.height ?? 9, 1)
        eingebaut = monitor?.istEingebaut ?? false
        var sw: CGFloat = eingebaut ? 404 : 460, sh = sw * h / b
        if sh > 268 { sh = 268; sw = sh * b / h }           // 16:10, hochkant: Fuß und Bühne bleiben gleich hoch
        schirm = CGRect(x: (Self.breite - sw) / 2, y: 10, width: sw, height: sh)
        innen = schirm.insetBy(dx: 10, dy: 10)
    }
    func x(_ anteil: Int) -> CGFloat { innen.minX + CGFloat(anteil) / CGFloat(Teilform.ganz) * innen.width }
    func y(_ anteil: Int) -> CGFloat { innen.minY + CGFloat(anteil) / CGFloat(Teilform.ganz) * innen.height }

    /// Mitte der Linie und ihre Ausdehnung quer zur Zugrichtung (senkrecht: die ganze Höhe · waagerecht: ihre Spalte).
    func linie(_ l: Linie, in f: Teilform) -> (mitte: CGPoint, von: CGFloat, bis: CGFloat)? {
        guard let lage = f.lage(l) else { return nil }
        switch l {
        case .senkrecht: return (CGPoint(x: x(lage), y: innen.midY), innen.minY, innen.maxY)
        case .waagerecht(let i, _):
            let von = x(f.lage(.senkrecht(i - 1)) ?? 0), bis = x(f.lage(.senkrecht(i)) ?? Teilform.ganz)
            return (CGPoint(x: (von + bis) / 2, y: y(lage)), von, bis)
        }
    }
}

/// Zeichnet den Monitor und meldet das Ziehen; gerechnet und gespeichert wird im `Fenster`.
struct BuehnenBild: View {
    let monitor: Monitor?
    let form: Teilform?
    let stufe: Stufe
    var rot: Set<Int> = []
    var hervorgehoben: Int?
    var griffeAktiv = true
    var raster = true
    var auswahl: Linie?             // angefasste Linie: weiß, für die Pfeiltasten
    var gezogen: Linie?             // Linie unter der gedrückten Maus: blauer Griff, Schild, Rastpunkte
    var ziehen: (Linie, DragGesture.Value, CGRect) -> Void = { _, _, _ in }
    var loslassen: (Linie, DragGesture.Value, CGRect) -> Void = { _, _, _ in }
    @Environment(\.colorScheme) private var schema

    var body: some View {
        let mass = BuehnenMass(monitor: monitor)
        ZStack(alignment: .topLeading) {
            Canvas { ctx, _ in zeichnen(&ctx, mass) }
            if griffeAktiv, let form {
                ForEach(form.linien, id: \.self) { l in
                    if let o = mass.linie(l, in: form) {
                        greifzone(l, o.bis - o.von)
                            .contentShape(Rectangle())
                            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("buehne"))
                                .onChanged { ziehen(l, $0, mass.innen) }
                                .onEnded { loslassen(l, $0, mass.innen) })
                            .position(o.mitte)
                    }
                }
            }
        }
        .frame(width: BuehnenMass.breite, height: BuehnenMass.hoehe)
        .coordinateSpace(.named("buehne"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(groessen.joined(separator: ", "))
        .accessibilityHidden(groessen.isEmpty)
    }

    /// Größe je Bereich in der Reihenfolge von `Baukasten.rechtecke`, im Bild und für Bedienungshilfen; ungeteilt leer.
    private var groessen: [String] {
        guard let form, let monitor else { return [] }
        let masse = roheBereichsmasse(monitor: monitor, form: form, stufe: stufe)
        return zip(masse.breiten, masse.hoehen).flatMap { b, hoehen in hoehen.map { T.groesse(Int(b), Int($0)) } }
    }

    /// 22 Punkte breit; eine waagerechte lässt links und rechts Platz für die senkrechten Nachbarn.
    @ViewBuilder private func greifzone(_ l: Linie, _ laenge: CGFloat) -> some View {
        switch l {
        case .senkrecht: Color.clear.frame(width: 22, height: laenge).pointerStyle(.columnResize)
        case .waagerecht: Color.clear.frame(width: max(laenge - 26, 0), height: 22).pointerStyle(.rowResize)
        }
    }

    private func zeichnen(_ ctx: inout GraphicsContext, _ m: BuehnenMass) {
        let toene = Toene(schema), s = m.schirm
        func flaeche(_ p: Path) {
            ctx.fill(p, with: .color(.nachtblau))
            if let r = toene.monitorRand { ctx.stroke(p, with: .color(r), lineWidth: 1) }
        }
        // Fuß (Studio: Stiel und Balken · MacBook: Unterteil), dann der Monitor
        if m.eingebaut {
            var p = Path()
            p.move(to: CGPoint(x: s.minX - 26, y: s.maxY))
            p.addLine(to: CGPoint(x: s.maxX + 26, y: s.maxY))
            p.addLine(to: CGPoint(x: s.maxX + 14, y: s.maxY + 12))
            p.addLine(to: CGPoint(x: s.minX - 14, y: s.maxY + 12))
            p.closeSubpath()
            flaeche(p)
        } else {
            flaeche(Path(CGRect(x: s.midX - 24, y: s.maxY, width: 48, height: 16)))
            flaeche(Path(roundedRect: CGRect(x: s.midX - 80, y: s.maxY + 14, width: 160, height: 8), cornerRadius: 4))
        }
        flaeche(Path(roundedRect: s, cornerRadius: 15))
        // Bereiche mit angedeuteten Zeilen (mehr Zeilen = mehr Inhalt je Stufe) und ihrer Größe
        let groessen = groessen
        let zeilen = 4 + stufe.rawValue
        let breiten: [CGFloat] = [0.85, 0.6, 0.78, 0.5, 0.7, 0.62, 0.8]
        for (i, (spalte, _, r)) in Baukasten.rechtecke(form).enumerated() {
            let k = teilFlaeche(r, in: m.innen, luecke: 6)
            ctx.fill(Path(roundedRect: k, cornerRadius: 6), with: .color(rot.contains(spalte) ? .zuKleinRot : .kachelblau))
            let anzahl = min(zeilen, max(0, Int((k.height - 34) / 8)))
            for z in 0..<anzahl {
                let erste = z == 0
                let w = max(5, (erste ? 0.7 : breiten[z % 7]) * min(k.width - 18, 150))
                let zeile = CGRect(x: k.minX + 9, y: k.minY + 9 + CGFloat(z) * 8, width: w, height: erste ? 3.4 : 2.2)
                let farbe = erste ? Color(red: 0x4B / 255, green: 0x5F / 255, blue: 0x8A / 255).opacity(0.9)
                                  : Color(red: 0x6F / 255, green: 0x83 / 255, blue: 0xAD / 255).opacity(0.75)
                ctx.fill(Path(roundedRect: zeile, cornerRadius: 1.1), with: .color(farbe))
            }
            if groessen.indices.contains(i) {
                schrift(&ctx, groessen[i], 12.5, .nachtblau, mitte: k.midX, grundlinie: k.maxY - 11, hoechstens: k.width - 8)
            }
        }
        guard let form else { return }
        // Spalte unter dem Zeiger (Stapel-Zelle) weiß umrandet
        if let h = hervorgehoben, form.spalten.indices.contains(h) {
            let von = m.x(form.lage(.senkrecht(h - 1)) ?? 0), bis = m.x(form.lage(.senkrecht(h)) ?? Teilform.ganz)
            let r = CGRect(x: von - 1.5, y: m.innen.minY - 1.5, width: bis - von + 3, height: m.innen.height + 3)
            ctx.stroke(Path(roundedRect: r, cornerRadius: 7), with: .color(.white), lineWidth: 2)
        }
        guard griffeAktiv else { return }
        if let l = gezogen, let lage = form.lage(l) { zugzeichen(&ctx, m, form, l, lage) }
        for l in form.linien { griff(&ctx, m, form, l) }
        if let l = gezogen { schild(&ctx, m, form, l) }
    }

    /// Raster: die Rastpunkte im Rahmen des Monitors. Frei: gestrichelt, wo eine waagerechte Linie auf der Höhe einer anderen Spalte liegt.
    private func zugzeichen(_ ctx: inout GraphicsContext, _ m: BuehnenMass, _ f: Teilform, _ l: Linie, _ lage: Int) {
        if raster {
            for p in Teilform.raster {
                let an = p == lage, rad: CGFloat = an ? 3 : 2
                let mitte = if case .senkrecht = l { CGPoint(x: m.x(p), y: m.schirm.maxY - 5) }
                    else { CGPoint(x: m.schirm.minX + 5, y: m.y(p)) }
                ctx.fill(Path(ellipseIn: CGRect(x: mitte.x - rad, y: mitte.y - rad, width: rad * 2, height: rad * 2)),
                         with: .color(an ? .white : Color(red: 0x8B / 255, green: 0x93 / 255, blue: 0xA7 / 255)))
            }
        } else if case .waagerecht = l, f.linien.contains(where: { q in
            if case .waagerecht = q { return q != l && f.lage(q) == lage } else { return false }
        }) {
            let p = Path { $0.move(to: CGPoint(x: m.innen.minX, y: m.y(lage))); $0.addLine(to: CGPoint(x: m.innen.maxX, y: m.y(lage))) }
            ctx.stroke(p, with: .color(.white), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
        }
    }

    /// Weiße Pille in der Mitte der Linie, beim Ziehen blau; eine angefasste Linie ist auf ganzer Länge weiß.
    private func griff(_ ctx: inout GraphicsContext, _ m: BuehnenMass, _ f: Teilform, _ l: Linie) {
        guard let o = m.linie(l, in: f) else { return }
        let senkrecht = if case .senkrecht = l { true } else { false }
        if l == auswahl || l == gezogen {
            let p = Path {
                $0.move(to: senkrecht ? CGPoint(x: o.mitte.x, y: o.von) : CGPoint(x: o.von + 3, y: o.mitte.y))
                $0.addLine(to: senkrecht ? CGPoint(x: o.mitte.x, y: o.bis) : CGPoint(x: o.bis - 3, y: o.mitte.y))
            }
            ctx.stroke(p, with: .color(.white), lineWidth: 2)
        }
        let b: CGFloat = senkrecht ? 10 : 42, h: CGFloat = senkrecht ? 42 : 10
        let pille = Path(roundedRect: CGRect(x: o.mitte.x - b / 2, y: o.mitte.y - h / 2, width: b, height: h), cornerRadius: 5)
        ctx.fill(pille, with: .color(l == gezogen ? .kachelblau : .white))
        ctx.stroke(pille, with: .color(.nachtblau), lineWidth: 2)
    }

    /// Schild an der gezogenen Linie: die Anteile der zwei Nachbarn.
    private func schild(_ ctx: inout GraphicsContext, _ m: BuehnenMass, _ f: Teilform, _ l: Linie) {
        guard let o = m.linie(l, in: f) else { return }
        let text: String, y: CGFloat
        switch l {
        case .senkrecht(let j):
            (text, y) = (T.linienschild(f.spalten[j].breite, f.spalten[j + 1].breite, uebereinander: false, raster: raster), o.mitte.y - 46)
        case .waagerecht(let i, let j):
            let h = f.spalten[i].hoehen
            (text, y) = (T.linienschild(h[j], h[j + 1], uebereinander: true, raster: raster), o.mitte.y + 27)
        }
        let b = ctx.resolve(schriftzug(text, 13, .white)).measure(in: Self.viel).width + 32
        let x = min(BuehnenMass.breite - b / 2 - 2, max(b / 2 + 2, o.mitte.x))
        let p = Path(roundedRect: CGRect(x: x - b / 2, y: y - 12, width: b, height: 24), cornerRadius: 6)
        ctx.fill(p, with: .color(.nachtblau))
        ctx.stroke(p, with: .color(.white), lineWidth: 1)
        schrift(&ctx, text, 13, .white, mitte: x, grundlinie: y + 4.5, hoechstens: b)
    }

    private static let viel = CGSize(width: 1000, height: 100)      // zum Messen: So breit ist kein Text

    private func schriftzug(_ t: String, _ groesse: CGFloat, _ farbe: Color) -> Text {
        Text(t).font(.system(size: groesse, weight: .semibold)).monospacedDigit().foregroundStyle(farbe)
    }

    /// Mittig auf der Grundlinie; kleiner, wenn der Text breiter als `hoechstens` wäre.
    private func schrift(_ ctx: inout GraphicsContext, _ t: String, _ groesse: CGFloat, _ farbe: Color,
                         mitte: CGFloat, grundlinie: CGFloat, hoechstens: CGFloat) {
        var text = ctx.resolve(schriftzug(t, groesse, farbe))
        let b = text.measure(in: Self.viel).width
        if b > hoechstens { text = ctx.resolve(schriftzug(t, groesse * max(hoechstens, 1) / b, farbe)) }
        ctx.draw(text, at: CGPoint(x: mitte, y: grundlinie - text.firstBaseline(in: Self.viel)), anchor: .top)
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
            for (spalte, _, r) in Baukasten.rechtecke(form) {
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

/// Schalter „Raster | Frei“ über dem Bild (`.seg` im Entwurf „Linien frei ziehen“).
struct LinienSchalter: View {
    let frei: Bool
    let setzen: (Bool) -> Void
    @Environment(\.isEnabled) private var aktiv
    @Environment(\.colorScheme) private var schema

    var body: some View {
        let t = Toene(schema)
        HStack(spacing: 0) {
            teil(T.linienRaster, false)
            teil(T.linienFrei, true)
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 7).fill(t.knopf))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(t.knopfRand, lineWidth: 1))
        .opacity(aktiv ? 1 : 0.35)
    }

    private func teil(_ text: String, _ wert: Bool) -> some View {
        let an = frei == wert
        return Button { setzen(wert) } label: {
            Text(text).font(.system(size: 12.5, weight: an ? .semibold : .regular))
                .foregroundStyle(an && aktiv ? Color.white : Color.primary)       // gesperrt: Weiß wäre auf dem blassen Grund unlesbar
                .padding(.horizontal, 16).frame(height: 20)
                .background(RoundedRectangle(cornerRadius: 5).fill(!an ? Color.clear : aktiv ? Color.tiefblau : Toene(schema).wahl))
                .contentShape(Rectangle())
        }
        .buttonStyle(Schlicht())
        .accessibilityAddTraits(an ? .isSelected : [])
    }

    /// Wie `.plain`, aber ohne dessen eigenes Abblenden im gesperrten Zustand: Der Schalter blendet schon als Ganzes ab.
    private struct Schlicht: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View { configuration.label.opacity(configuration.isPressed ? 0.75 : 1) }
    }
}

/// Kleiner Knopf (`.knopf-klein`): „Gleich breit“, „Gleich hoch“, „−“, „+“, „Speichern“; mit `farbe` gefüllt und weiß beschriftet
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
