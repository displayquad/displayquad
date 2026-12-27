// Fensterort.swift — auf welchem Bildschirm und wie breit sich das Fenster „Bildschirm teilen“ öffnet. Rein, ohne AppKit.
import CoreGraphics

public enum Fensterort {
    /// `flaechen`: sichtbare Flächen der erlaubten Bildschirme; `angeklickt`: Stelle darin, nil, wenn keiner davon angeklickt ist.
    /// `gewuenscht`: volle Größe des Fensters samt Titelleiste; `rand`: Luft, die daneben und darunter frei bleiben muss (beide Seiten
    /// zusammen). Reihenfolge: der angeklickte, wenn Breite und Höhe passen; der höchste, auf den die Breite passt (bei gleicher Höhe
    /// lieber der angeklickte); sonst der angeklickte, Fenster so breit wie er. `amKlick`: an der Klickstelle, sonst oben mittig.
    public static func waehle(flaechen: [CGSize], angeklickt: Int?, gewuenscht: CGSize,
                              rand: CGSize) -> (stelle: Int, breite: CGFloat, amKlick: Bool)? {
        func hoechster(_ stellen: [Int]) -> Int? {
            guard let h = stellen.map({ flaechen[$0].height }).max() else { return nil }
            if let a = angeklickt, stellen.contains(a), flaechen[a].height == h { return a }
            return stellen.first { flaechen[$0].height == h }
        }
        let breitGenug = flaechen.indices.filter { gewuenscht.width + rand.width <= flaechen[$0].width }
        if let a = angeklickt, breitGenug.contains(a), gewuenscht.height + rand.height <= flaechen[a].height {
            return (a, gewuenscht.width, true)
        }
        if let h = hoechster(breitGenug) { return (h, gewuenscht.width, h == angeklickt) }
        guard let ziel = angeklickt ?? hoechster(Array(flaechen.indices)) else { return nil }
        return (ziel, flaechen[ziel].width - rand.width, ziel == angeklickt)
    }
}
