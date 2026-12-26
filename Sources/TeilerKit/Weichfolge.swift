// Weichfolge — welcher überzählige Bereich wann freigegeben wird (plaene/monitor-faellt-weg.md §4, 28). Reine Regel ohne
// Bildschirmfunktion: Der Halter fragt sie in jeder Runde seiner Halteschleife und führt die eine Tat aus.
// Einzeln und mit Ruhe dazwischen, weil mehrere zugleich das Bild anhalten (recherche/auf-und-abbau).

public struct Weichfolge {

    public enum Tat: Equatable {
        case nichts
        case freigeben(nummer: Int, id: UInt32)
        case weg(nummer: Int, id: UInt32, nach: Double)
        case haengt(nummer: Int, id: UInt32)          // einmal je Bereich; danach wird weiter gewartet
    }

    /// Ruhe nach jedem `steht` und nach jedem Verschwinden.
    public static let ruhe = 1.0
    /// Gemessen verschwindet ein Bereich nach 0,41–0,71 s.
    public static let haengerAb = 3.0

    private var vorgemerkt: [Int: UInt32] = [:]
    private var unterwegs: (nummer: Int, id: UInt32, seit: Double, gemeldet: Bool)?
    private var fruehestens = 0.0

    public init() {}

    /// Solange `true`, muss der Halter `schritt` fragen und dafür Ereignisse abarbeiten.
    public var beschaeftigt: Bool { !vorgemerkt.isEmpty || unterwegs != nil }

    /// Nach jedem gelungenen `steht`: ALLE noch gehaltenen Bereiche, die die Soll-Lage nicht nennt (ersetzt die alte Liste).
    public mutating func merke(_ bereiche: [Int: UInt32], ab: Double) {
        vorgemerkt = bereiche
        fruehestens = ab + Self.ruhe
    }

    /// `aktive`: Liste der aktiven Bildschirme; nil oder leer (alle schlafen) sagt nichts über das Verschwinden.
    /// `wach`: Ein echter Bildschirm ist aktiv und wach. Im Schlaf merkt macOS das Entfernen nur vor.
    public mutating func schritt(jetzt: Double, aktive: [UInt32]?, wach: Bool) -> Tat {
        if let u = unterwegs {
            guard let aktive, !aktive.isEmpty else { return .nichts }
            if !aktive.contains(u.id) {
                unterwegs = nil
                fruehestens = jetzt + Self.ruhe
                return .weg(nummer: u.nummer, id: u.id, nach: jetzt - u.seit)
            }
            guard !u.gemeldet, jetzt - u.seit >= Self.haengerAb else { return .nichts }
            unterwegs?.gemeldet = true
            return .haengt(nummer: u.nummer, id: u.id)
        }
        guard wach, jetzt >= fruehestens, let (nummer, id) = vorgemerkt.max(by: { $0.key < $1.key }) else { return .nichts }
        vorgemerkt[nummer] = nil
        unterwegs = (nummer, id, jetzt, false)
        return .freigeben(nummer: nummer, id: id)
    }
}
