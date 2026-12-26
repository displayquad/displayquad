// Warteverlauf.swift — Plan „Hinweisfenster“ 1.3 H2: was das Hinweisfenster zeigt — die Schritte der laufenden Phase und davor
// der Vorlauf (erledigte Schritte früherer Phasen, mit Haken). Rein, ohne AppKit, getestet (WarteverlaufTests).

public struct Warteverlauf: Equatable, Sendable {
    public enum Stand: Equatable, Sendable { case erledigt, laufend, kommend }
    public struct Zeile: Equatable, Sendable {
        public let schritt: Warteschritt
        public let stand: Stand
    }

    public let art: Wartehinweis.Art
    /// Erledigte Schritte früherer Phasen (oben, mit Haken).
    public let vorlauf: [Warteschritt]
    /// Schritte der laufenden Phase (aus der Sitzung).
    public let schritte: [Warteschritt]
    /// Laufender Schritt (Index in `schritte`); erledigt = alles davor.
    public let aktuell: Int?
    /// Satz unter den Schritten, nur bei „fertig“.
    public let zusatz: String?

    public init(art: Wartehinweis.Art, vorlauf: [Warteschritt], schritte: [Warteschritt], aktuell: Int?, zusatz: String? = nil) {
        self.art = art
        self.vorlauf = vorlauf
        self.schritte = schritte
        self.aktuell = aktuell
        self.zusatz = zusatz
    }

    /// Der laufende Schritt (nil bei „fertig“ oder ohne laufenden Schritt).
    public var laufend: Warteschritt? {
        guard art != .fertig, let a = aktuell, schritte.indices.contains(a) else { return nil }
        return schritte[a]
    }

    /// Alle Zeilen von oben nach unten. „fertig“ hakt alles ab.
    public var zeilen: [Zeile] {
        let vor = vorlauf.map { Zeile(schritt: $0, stand: .erledigt) }
        let jetzt = schritte.enumerated().map { (i, s) -> Zeile in
            if art == .fertig { return Zeile(schritt: s, stand: .erledigt) }
            guard let a = aktuell else { return Zeile(schritt: s, stand: .kommend) }
            return Zeile(schritt: s, stand: i < a ? .erledigt : (i == a ? .laufend : .kommend))
        }
        return vor + jetzt
    }

    private static let abbauSchritte: Set<Warteschritt> = [.bereicheSchliessen, .macOrdnet, .fensterZurueck]

    /// Nächster Stand aus dem bisherigen (nil = Fenster war zu) und dem neuen Hinweis der Sitzung.
    /// - „fertig“ hakt alle Zeilen ab (Vorlauf + laufende Phase); ein zweites „fertig“ ändert höchstens den Zusatz.
    /// - Nach „fertig“ (oder ohne bisherigen Stand) beginnt jede neue Liste neu.
    /// - Gleicher erster Schritt = gleiche Phase (auch wenn die Liste gewachsen ist): der Vorlauf bleibt.
    /// - Haken wandern nur bei den zwei regulären Übergängen: Abbau (laufend: schließen, macOrdnet oder fensterZurueck) →
    ///   Lücke (nur ruhigWarten), Lücke (laufend: ruhigWarten) → Aufbau (beginnt mit bereicheAnlegen). Dann kommen alle
    ///   Schritte der alten Liste erledigt in den Vorlauf.
    /// - Jeder andere Wechsel (Abbruch mitten im Aufbau, Abbruch vor dem Halter …) beginnt neu.
    public static func weiter(bisher: Warteverlauf?, neu: Wartehinweis) -> Warteverlauf {
        if neu.art == .fertig {
            guard let b = bisher else {
                return Warteverlauf(art: .fertig, vorlauf: [], schritte: neu.schritte, aktuell: nil, zusatz: neu.zusatz)
            }
            if b.art == .fertig {
                return Warteverlauf(art: .fertig, vorlauf: b.vorlauf, schritte: b.schritte, aktuell: nil, zusatz: neu.zusatz)
            }
            return Warteverlauf(art: .fertig, vorlauf: b.vorlauf + b.schritte, schritte: [], aktuell: nil, zusatz: neu.zusatz)
        }
        guard let b = bisher, b.art != .fertig else {
            return Warteverlauf(art: neu.art, vorlauf: [], schritte: neu.schritte, aktuell: neu.aktuell)
        }
        if b.schritte.first == neu.schritte.first {
            return Warteverlauf(art: neu.art, vorlauf: b.vorlauf, schritte: neu.schritte, aktuell: neu.aktuell)
        }
        let ausAbbau = b.schritte.first == .bereicheSchliessen && b.laufend.map { abbauSchritte.contains($0) } == true
            && neu.schritte == [.ruhigWarten]
        let ausLuecke = b.schritte == [.ruhigWarten] && b.laufend == .ruhigWarten && neu.schritte.first == .bereicheAnlegen
        if ausAbbau || ausLuecke {
            return Warteverlauf(art: neu.art, vorlauf: b.vorlauf + b.schritte, schritte: neu.schritte, aktuell: neu.aktuell)
        }
        return Warteverlauf(art: neu.art, vorlauf: [], schritte: neu.schritte, aktuell: neu.aktuell)
    }
}
