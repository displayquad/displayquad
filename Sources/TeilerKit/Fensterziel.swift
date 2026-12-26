// Fensterziel: wohin ein Fenster gehört, damit es ganz auf einer Nutzfläche liegt (reine Rechnung, kein AppKit).

import CoreGraphics
import Foundation

/// Rahmen, in den ein Fenster verschoben (und wenn nötig verkleinert) wird.
/// - Nutzfläche: die mit dem Fenstermittelpunkt, sonst die nächstgelegene (euklidischer Abstand des Mittelpunkts
///   zum Rahmen); bei Gleichstand die erste der Liste.
/// - Größe wird auf die Nutzfläche begrenzt, dann so verschoben, dass das Fenster ganz darin liegt.
/// - Ohne Nutzflächen bleibt das Fenster unverändert.
public func zielRahmen(fenster: CGRect, nutzflaechen: [CGRect]) -> CGRect {
    guard !nutzflaechen.isEmpty else { return fenster }
    let mitte = CGPoint(x: fenster.midX, y: fenster.midY)

    var ziel = nutzflaechen[0]
    if let drin = nutzflaechen.first(where: { $0.contains(mitte) }) {
        ziel = drin
    } else {
        var bester = abstand(mitte, zu: nutzflaechen[0])
        for n in nutzflaechen.dropFirst() {
            let d = abstand(mitte, zu: n)
            if d < bester { bester = d; ziel = n }   // strikt: bei Gleichstand bleibt die frühere
        }
    }

    let b = min(fenster.width, ziel.width)
    let h = min(fenster.height, ziel.height)
    let x = min(max(fenster.minX, ziel.minX), ziel.maxX - b)
    let y = min(max(fenster.minY, ziel.minY), ziel.maxY - h)
    return CGRect(x: x, y: y, width: b, height: h)
}

/// Euklidischer Abstand eines Punkts zu einem Rahmen (0, wenn der Punkt darauf oder darin liegt).
private func abstand(_ p: CGPoint, zu r: CGRect) -> CGFloat {
    let dx = max(r.minX - p.x, 0, p.x - r.maxX)
    let dy = max(r.minY - p.y, 0, p.y - r.maxY)
    return (dx * dx + dy * dy).squareRoot()
}
