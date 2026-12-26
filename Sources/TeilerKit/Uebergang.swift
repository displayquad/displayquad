import Foundation

/// Übergang vom stehenden zum echten Bild: altes Bild aus, kurz dunkel, neues Bild ein.
/// Nacheinander statt überblendet (Wunsch nach der Abnahme vom 26.12.2026): So sieht man beides, und das neue Bild hat im
/// Dunkeln Zeit, fertig zu werden. In den Bereichen änderte es sich noch rund 1 s nach dem Öffnen des Vorhangs.
public struct Uebergang: Equatable, Sendable {
    public let aus: TimeInterval
    public let dunkel: TimeInterval
    public let ein: TimeInterval

    /// Der Vorhang fällt nach 6 s hart. Spät dran werden alle drei Teile gleichmäßig kürzer.
    public init(seitBeginn: TimeInterval) {
        let voll = (aus: 0.6, dunkel: 0.4, ein: 0.8)
        let anteil = min(1, max(0, 5.9 - seitBeginn) / (voll.aus + voll.dunkel + voll.ein))
        aus = voll.aus * anteil
        dunkel = voll.dunkel * anteil
        ein = voll.ein * anteil
    }
}
