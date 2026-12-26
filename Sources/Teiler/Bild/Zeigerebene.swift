// Zeigerebene.swift — zeichnet den Mauszeiger selbst über die Bilder der Bereiche (Aufgabe C).
// Nur in Gebrauch, wenn `NSCursor.currentSystem` etwas liefert (entscheidet die Sitzung vor dem Start der Ströme);
// sonst nimmt der Abgriff den Systemzeiger mit ins Bild (`mitZeiger = true`) und diese Ebene bleibt verborgen.
//
// Lage: Zeigerlage (CG-Weltkoordinaten, neue Welt) → `abbildung.aufMonitor` (Punkte relativ zum Monitor-Ursprung)
// − hotSpot. Größe = Zeigerbild in Punkten des Monitors, also so groß wie auf einem gewöhnlichen Bildschirm
// (bis 08.12. × Maßstab Kachel÷Bereich — wirkte bei „Am meisten“ kleiner), mal der Zeigergröße aus Bedienungshilfen →
// Zeiger (`vergroesserung`; macOS vergrößert den echten Zeiger selbst, `NSCursor.image` liefert nur die Grundgröße). Die Wurzelebene der Ausgabe ist gespiegelt (y wächst nach unten) — passt zu `aufMonitor`
// und zum hotSpot von NSCursor (gemessen von oben links).
import AppKit
import CoreGraphics
import QuartzCore
import TeilerKit

@MainActor final class Zeigerebene {
    let ebene = CALayer()
    var abbildung: Abbildung                      // neu beim Umstellen (`Ausgabe.setze`)
    private let faktor: CGFloat
    private let vergroesserung: CGFloat           // Bedienungshilfen → Zeiger → Zeigergröße (1 = normal)

    private var bildGeholtUm: TimeInterval = -1
    private var groesse: CGSize = .zero           // Zeigerbild in Punkten (unskaliert)
    private var hotSpot: CGPoint = .zero
    private var hatBild = false

    /// Wie oft das Zeigerbild (Form) höchstens neu geholt wird; die Lage folgt jedem Takt.
    private static let bildAbstand: TimeInterval = 1.0 / 30

    init(abbildung: Abbildung, faktor: Int, gefiltert: Bool) {
        self.abbildung = abbildung
        self.faktor = CGFloat(max(1, faktor))
        self.vergroesserung = Self.zeigergroesse()
        Protokoll.schreibe("Zeiger: Größe aus Bedienungshilfen \(String(format: "%.2f", vergroesserung))")
        ebene.isHidden = true
        ebene.contentsGravity = .resize
        // Zeigerbild in Originalgröße auf dem Pixelraster (s. `aktualisiere`) → auch `.linear` mittelt nichts, bleibt scharf;
        // `.linear` glättet nur Zeiger, die eine App bloß in 1× liefert.
        let glaetten = gefiltert || vergroesserung != 1
        ebene.magnificationFilter = glaetten ? .linear : .nearest
        ebene.minificationFilter = glaetten ? .linear : .nearest
        ebene.zPosition = 1000                    // über allen Bereichen
        // Keine eingebauten Übergänge (sonst gleitet der Zeiger hinterher).
        ebene.actions = ["position": NSNull(), "bounds": NSNull(), "frame": NSNull(),
                         "contents": NSNull(), "hidden": NSNull(), "contentsScale": NSNull()]
    }

    /// Je Takt gerufen (innerhalb des `CATransaction`-Blocks der Ausgabe).
    func aktualisiere() {
        guard let lage = CGEvent(source: nil)?.location,
              let aufMonitor = abbildung.aufMonitor(lage) else {
            ebene.isHidden = true                 // Zeiger nicht im Block (z. B. auf einem anderen Bildschirm)
            return
        }
        let jetzt = ProcessInfo.processInfo.systemUptime
        if !hatBild || jetzt - bildGeholtUm >= Self.bildAbstand {
            bildGeholtUm = jetzt
            holeBild()
        }
        guard hatBild else { ebene.isHidden = true; return }
        func raster(_ wert: CGFloat) -> CGFloat { (wert * faktor).rounded() / faktor }
        let v = vergroesserung
        ebene.frame = CGRect(x: raster(aufMonitor.x - hotSpot.x * v), y: raster(aufMonitor.y - hotSpot.y * v),
                             width: groesse.width * v, height: groesse.height * v)
        ebene.isHidden = false
    }

    func verstecke() { ebene.isHidden = true }

    /// Systemeinstellungen → Bedienungshilfen → Zeiger → Zeigergröße (1 … 4); fehlt der Wert: 1.
    private static func zeigergroesse() -> CGFloat {
        let wert = CFPreferencesCopyAppValue("mouseDriverCursorSize" as CFString, "com.apple.universalaccess" as CFString)
        guard let zahl = (wert as? NSNumber)?.doubleValue, zahl >= 1, zahl <= 4 else { return 1 }
        return CGFloat(zahl)
    }

    /// Aktuelles Zeigerbild des Systems (auch fremder Apps); Darstellung passend zum Faktor des Monitors.
    private func holeBild() {
        guard let zeiger = NSCursor.currentSystem else { hatBild = false; return }
        let bild = zeiger.image
        guard bild.size.width > 0, bild.size.height > 0 else { hatBild = false; return }
        // In der Auflösung holen, in der er gezeigt wird (Systemzeiger sind meist Vektorbilder → bleibt scharf).
        let skala = bild.recommendedLayerContentsScale(faktor * vergroesserung)
        ebene.contents = bild.layerContents(forContentsScale: skala)
        ebene.contentsScale = skala / vergroesserung
        groesse = bild.size
        hotSpot = zeiger.hotSpot
        hatBild = true
    }
}
