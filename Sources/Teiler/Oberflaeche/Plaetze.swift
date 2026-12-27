// Plaetze.swift — Speicherplätze nach Entwurf 2b („Gespeichert für dieses Monitorset“ und Menü): Anordnungsbild aller Monitore
// eines Platzes, Namen („5 + 4 Bereiche“), Beschreibung des Monitorsets und die Zeilenbilder fürs Menü.
import AppKit
import SwiftUI
import TeilerKit

/// Alle Monitore eines Platzes in ihrer gespeicherten Lage, auf eine feste Größe eingepasst. Geteilte Monitore zeigen ihre
/// Bereiche (Kachelblau), ungeteilte ein ganzes blaues Feld; im Dunkeln mit feinem hellem Rand.
struct AnordnungsBild: View {
    let monitore: [Platz.Eintrag]
    let groesse: CGSize
    @Environment(\.colorScheme) private var schema

    var body: some View {
        Canvas { ctx, size in
            guard let erster = monitore.first else { return }
            let box = monitore.dropFirst().reduce(erster.rahmen) { $0.union($1.rahmen) }
            guard box.width > 0, box.height > 0 else { return }
            let f = min(size.width / box.width, size.height / box.height)
            let ox = (size.width - box.width * f) / 2, oy = (size.height - box.height * f) / 2
            let klein = min(size.width, size.height) < 30            // Menü: etwas feinere Ränder
            let rand: Color? = Toene(schema).monitorRand
            for e in monitore {
                let r = CGRect(x: ox + (e.rahmen.minX - box.minX) * f, y: oy + (e.rahmen.minY - box.minY) * f,
                               width: e.rahmen.width * f, height: e.rahmen.height * f).insetBy(dx: 1.2, dy: 1.2)
                let koerper = Path(roundedRect: r, cornerRadius: klein ? 2.2 : 2.6)
                ctx.fill(koerper, with: .color(.nachtblau))
                if let rand { ctx.stroke(koerper, with: .color(rand), lineWidth: 0.8) }
                let innen = r.insetBy(dx: klein ? 1.5 : 1.8, dy: klein ? 1.5 : 1.8)
                for (_, _, t) in Baukasten.rechtecke(e.form) {
                    ctx.fill(Path(roundedRect: teilFlaeche(t, in: innen, luecke: klein ? 1.1 : 1.4), cornerRadius: 0.8),
                             with: .color(.kachelblau))
                }
            }
        }
        .frame(width: groesse.width, height: groesse.height)
        .accessibilityHidden(true)
    }
}

enum Plaetze {
    /// Bildgröße im Fenster und im Menü (fest, damit nichts springt).
    static let bildFenster = CGSize(width: 100, height: 46)
    static let bildMenue = CGSize(width: 74, height: 34)
    /// Feste Menübreite: alle Zeilen bleiben darunter (Namen gekürzt), sonst springt das Menü (Befund 09.12.).
    static let menueBreite: CGFloat = 340
    static let menueZeichen = 44

    /// „5 + 4 Bereiche“ / „5 Bereiche“; nichts geteilt: „ungeteilt“.
    static func name(_ p: Platz) -> String {
        let z = p.bereichszahlen
        return z.isEmpty ? T.ungeteilt : T.bereicheAnzahl(z.map(String.init).joined(separator: " + "))
    }

    /// Beschreibung des Monitorsets aus den Monitornamen, gleiche zusammengefasst:
    /// „2 Studio Displays + MacBook-Bildschirm“. Reihenfolge wie die Monitorliste.
    @MainActor static func setBeschreibung(_ monitore: [Monitor]) -> String {
        var namen: [String] = [], zahl: [String: Int] = [:]
        for m in monitore {
            let n = Monitornamen.rohName(m)
            if zahl[n] == nil { namen.append(n) }
            zahl[n, default: 0] += 1
        }
        return namen.map { n in
            guard let k = zahl[n], k > 1 else { return n }
            let mehrzahl = ["Display", "display", "Monitor", "monitor"].contains { n.hasSuffix($0) }
            return mehrzahl ? "\(k) \(n)s" : "\(k) × \(n)"
        }.joined(separator: " + ")
    }

    static func gekuerzt(_ text: String, _ hoechstens: Int = menueZeichen) -> String {
        text.count <= hoechstens ? text : String(text.prefix(hoechstens - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// Zeilenbild fürs Menü: das Anordnungsbild, gerendert in der Erscheinung des Menüs.
    @MainActor static func menueBild(_ p: Platz, dunkel: Bool) -> NSImage? {
        let r = ImageRenderer(content: AnordnungsBild(monitore: p.monitore, groesse: bildMenue)
            .environment(\.colorScheme, dunkel ? .dark : .light))
        r.scale = 2
        let bild = r.nsImage
        bild?.size = bildMenue
        return bild
    }
}
