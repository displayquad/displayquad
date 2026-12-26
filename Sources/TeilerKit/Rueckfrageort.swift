// Rueckfrageort.swift — wo die Rückfrage „Aufteilung behalten?“ steht: auf jedem Monitor einmal, damit sie niemand übersieht. Rein, ohne AppKit.
import CoreGraphics

public enum Rueckfrageort {
    /// `monitore`: je Monitor die Flächen, auf denen die Rückfrage stehen kann — ein geteilter hat seine Bereiche (sein eigener Rahmen
    /// liegt unerreichbar am Parkplatz), ein ungeteilter seinen Rahmen. Gewählt wird je Monitor die Fläche unter dem Zeiger, sonst
    /// die größte (bei gleicher Größe die erste). `mitZeiger`: Diese Rückfrage bekommt die Tastatur; steht der Zeiger nirgends, die erste.
    public static func waehle(monitore: [[CGRect]], zeiger: CGPoint?) -> (orte: [CGRect], mitZeiger: Int) {
        var orte: [CGRect] = []
        var mitZeiger = 0
        for flaechen in monitore {
            if let z = zeiger, let treffer = flaechen.first(where: { $0.contains(z) }) {
                mitZeiger = orte.count
                orte.append(treffer)
            } else if var groesste = flaechen.first {
                for f in flaechen where f.width * f.height > groesste.width * groesste.height { groesste = f }
                orte.append(groesste)
            }
        }
        return (orte, mitZeiger)
    }
}
