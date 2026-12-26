import AppKit

/// Das Menüleisten-Symbol: Umriss des DisplayQuad-Zeichens (vier Kacheln, Stiel, Fuß), zur Laufzeit gezeichnet.
/// Dieselbe Form wie `werkzeuge/symbol-zeichnen.swift` (`umrissForm`) — Änderungen an beiden Stellen vornehmen.
/// Vorlagenbild (Template): macOS färbt es im hellen Modus schwarz, im dunklen weiß.
enum Menuesymbol {
    static func bild(beschreibung: String) -> NSImage {
        let p: CGFloat = 18
        let bild = NSImage(size: NSSize(width: p, height: p), flipped: true) { _ in
            NSColor.black.setStroke()
            for pfad in umrissForm(in: CGRect(x: p * 0.08, y: p * 0.06, width: p * 0.84, height: p * 0.84), linie: p * 1.3 / 18) {
                pfad.stroke()
            }
            return true
        }
        bild.isTemplate = true
        bild.accessibilityDescription = beschreibung
        return bild
    }

    /// Vier Kachel-Umrisse, Stiel und Fuß als Linien; `linie` = Strichstärke. Achse oben → unten (`flipped: true`).
    static func umrissForm(in feld: CGRect, linie: CGFloat) -> [NSBezierPath] {
        let s = feld.width, o = feld.origin, h2 = linie / 2
        let unten = 0.80, luecke = 0.07
        let b = (1 - luecke) / 2, h = (unten - luecke) / 2
        var pfade: [NSBezierPath] = []
        for (x, y) in [(0.0, 0.0), (b + luecke, 0.0), (0.0, h + luecke), (b + luecke, h + luecke)] {
            let r = CGRect(x: o.x + x * s + h2, y: o.y + y * s + h2, width: b * s - linie, height: h * s - linie)
            pfade.append(NSBezierPath(roundedRect: r, xRadius: 0.06 * s, yRadius: 0.06 * s))
        }
        let stiel = NSBezierPath()
        stiel.move(to: CGPoint(x: o.x + 0.5 * s, y: o.y + unten * s))
        stiel.line(to: CGPoint(x: o.x + 0.5 * s, y: o.y + (unten + 0.13) * s))
        let fuss = NSBezierPath()
        fuss.move(to: CGPoint(x: o.x + 0.30 * s, y: o.y + (unten + 0.14) * s))
        fuss.line(to: CGPoint(x: o.x + 0.70 * s, y: o.y + (unten + 0.14) * s))
        pfade += [stiel, fuss]
        for pfad in pfade { pfad.lineWidth = linie; pfad.lineCapStyle = .round; pfad.lineJoinStyle = .round }
        return pfade
    }
}
