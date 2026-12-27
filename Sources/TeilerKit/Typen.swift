// Gemeinsame Typen des Prototyps „Teiler“ (Arbeitsname) — Vertrag für alle Bau-Helfer.
// Übernommen aus plaene/prototyp-typen.swift (Fassung 3.4, 05.12.2026); maßgeblich ist seit dem Baustart DIESE Datei.
// Ändern NUR über den Hauptbau; braucht ein Helfer eine Änderung, meldet er sie, statt sie selbst vorzunehmen.
//
// Koordinaten: immer CoreGraphics-Weltkoordinaten in PUNKTEN (Ursprung oben links am Hauptbildschirm,
// y wächst nach unten) — so liefern es CGDisplayBounds, CGEvent.location und die Bedienungshilfen (AX).
// „Alte Welt“ = Lage vor der Umstellung, „neue Welt“ = Lage während der Teilung. Beide sind gleich, außer
// (a) bei einer Stufe ≠ .wieHeute (der Block ist größer/kleiner als der Monitor) und (b) wenn der geteilte
// Monitor der Hauptbildschirm war (dann liegt der Ursprung (0,0) an einem Bereich). Umrechnen NUR über `Abbildung`.
// Pixel kommen nur in `Bereich.pixel` und `Halterplan.Neu.pixel` vor.

import CoreGraphics
import Foundation

// MARK: - Eingaben

/// In wie viele Bereiche geteilt wird. 2 und 3 = Spalten nebeneinander, 4 = 2 × 2.
/// 31/32 = drei Bereiche, groß links/rechts: Maße der Vierer-Teilung (2 × 2), die zwei Felder der großen Seite bilden
/// EINEN Bereich. Die Reihenfolge der Fälle bestimmt die Knöpfe; der Rohwert steht in UserDefaults, `--teilen … <n>`
/// und `plane --teilung <n>`.
public enum Teilung: Int, CaseIterable, Codable, Sendable {
    case zwei = 2, drei = 3, dreiGrossLinks = 31, dreiGrossRechts = 32, vier = 4
    /// Zahl der Bereiche.
    public var anzahl: Int {
        switch self {
        case .zwei: 2
        case .drei, .dreiGrossLinks, .dreiGrossRechts: 3
        case .vier: 4
        }
    }
    /// Gitter, nach dem gerechnet wird (Kachelmaße, Mindestmaß, Block).
    public var spalten: Int {
        switch self {
        case .zwei: 2
        case .drei: 3
        case .dreiGrossLinks, .dreiGrossRechts, .vier: 2
        }
    }
    public var zeilen: Int {
        switch self {
        case .zwei, .drei: 1
        case .dreiGrossLinks, .dreiGrossRechts, .vier: 2
        }
    }
}

/// Wie viel auf einen Bereich passt — eine Wahl für alle Bereiche, relativ zur heutigen Einstellung des Monitors.
/// Punkte je Bereich = Kachel × (9 + rawValue) / 9, gerundet. Studio „mehr Platz“, Viertel 1440 × 810:
/// 1280 × 720 · 1440 × 810 · 1600 × 900 · 1760 × 990 · 1920 × 1080.
public enum Stufe: Int, CaseIterable, Codable, Sendable {
    case groesser = -1, wieHeute = 0, mehr = 1, nochMehr = 2, amMeisten = 3
    public func punkte(_ kachel: CGFloat) -> CGFloat { (kachel * CGFloat(9 + rawValue) / 9).rounded() }
}

// MARK: - Ausbau „Baukasten“ (plaene/ausbau-freie-aufteilung.md, Fassung 3.1; Akte 017)

/// Die Form einer Teilung an EINEM Monitor („Baukasten“): 1–3 Spalten nebeneinander, jede mit 1–3 Bereichen übereinander;
/// Breiten und Höhen in 12 000steln des Monitors (¼ ⅓ ½ ⅔ ¾ bleiben so ganze Zahlen). Ungeteilt = keine Teilform (nil).
/// Name nicht „Form“: SwiftUI hat einen gleichnamigen Typ (Mehrdeutigkeit im App-Modul).
public struct Teilform: Hashable, Codable, Sendable {
    public struct Spalte: Hashable, Codable, Sendable {
        public var breite: Int         // Anteil an der Monitorbreite
        public var hoehen: [Int]       // Anteile an der Monitorhöhe, oben → unten (1 … 3)
        public var bereiche: Int { hoehen.count }
        public init(breite: Int, hoehen: [Int]) { self.breite = breite; self.hoehen = hoehen }
        /// Eine glatte Spalte: Breite in Zwölfteln, gleich hohe Bereiche.
        public init(zwoelftel: Int, bereiche: Int) {
            self.init(breite: zwoelftel * 1000, hoehen: Teilform.gleich(bereiche))
        }
        /// Breite in Zwölfteln, nur bei einer glatten Spalte (ganze Zwölftel, gleich hohe Bereiche).
        public var zwoelftel: Int? { breite % 1000 == 0 && hoehen == Teilform.gleich(bereiche) ? breite / 1000 : nil }

        /// Glatte Spalten stehen im Speicher wie in Fassung 1.0 (`zwoelftel`, `bereiche`), alle anderen mit `breite` und `hoehen`.
        private enum CodingKeys: String, CodingKey { case zwoelftel, bereiche, breite, hoehen }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            if let breite = try c.decodeIfPresent(Int.self, forKey: .breite) {
                self.init(breite: breite, hoehen: try c.decode([Int].self, forKey: .hoehen))
            } else {
                self.init(zwoelftel: try c.decode(Int.self, forKey: .zwoelftel), bereiche: try c.decode(Int.self, forKey: .bereiche))
            }
        }
        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            if let zwoelftel {
                try c.encode(zwoelftel, forKey: .zwoelftel)
                try c.encode(bereiche, forKey: .bereiche)
            } else {
                try c.encode(breite, forKey: .breite)
                try c.encode(hoehen, forKey: .hoehen)
            }
        }
    }
    public var spalten: [Spalte]       // links → rechts
    public init(_ spalten: [Spalte]) { self.spalten = spalten }

    public static let hoechstensJeMonitor = 9
    public static let hoechstensGesamt = 12          // über alle Monitore eines Sets
    /// Das Ganze, in dem Breiten und Höhen gezählt werden.
    public static let ganz = 12_000
    /// `n` gleiche Anteile (1 … 3); bei jeder anderen Zahl Nullen, damit die Form ungültig ist.
    public static func gleich(_ n: Int) -> [Int] {
        (1...3).contains(n) ? Array(repeating: ganz / n, count: n) : Array(repeating: 0, count: max(0, min(n, 99)))
    }

    public var anzahl: Int { spalten.reduce(0) { $0 + $1.bereiche } }
    /// 1–3 Spalten mit je 1–3 Bereichen, Breiten und Höhen je zusammen genau `ganz`, kein Anteil leer, mindestens 2 Bereiche.
    /// (Mindestgröße und Sperrbreiten prüft erst die Rechnung am Monitor.)
    public var istGueltig: Bool {
        (1...3).contains(spalten.count)
            && spalten.allSatisfy { s in
                s.breite > 0 && (1...3).contains(s.bereiche) && s.hoehen.allSatisfy { $0 > 0 } && s.hoehen.reduce(0, +) == Self.ganz
            }
            && spalten.reduce(0) { $0 + $1.breite } == Self.ganz
            && anzahl >= 2
    }
}

extension Teilung {
    /// Die heutige Teilung als benannte Vorlage im Baukasten (Plan Teil A): 2 = [½|½] · 3 = [⅓|⅓|⅓] ·
    /// groß links = [½ | ½ mit 2] · groß rechts = [½ mit 2 | ½] · 4 = [½ mit 2 | ½ mit 2].
    public var form: Teilform {
        func s(_ z: Int, _ b: Int) -> Teilform.Spalte { Teilform.Spalte(zwoelftel: z, bereiche: b) }
        switch self {
        case .zwei: return Teilform([s(6, 1), s(6, 1)])
        case .drei: return Teilform([s(4, 1), s(4, 1), s(4, 1)])
        case .dreiGrossLinks: return Teilform([s(6, 1), s(6, 2)])
        case .dreiGrossRechts: return Teilform([s(6, 2), s(6, 1)])
        case .vier: return Teilform([s(6, 2), s(6, 2)])
        }
    }
    /// Die Vorlage zu einer Teilform — nil, wenn die Form keine der fünf heutigen Teilungen ist.
    public init?(form: Teilform) {
        guard let t = Teilung.allCases.first(where: { $0.form == form }) else { return nil }
        self = t
    }
}

/// Die gerade angeschlossenen ECHTEN Monitore. Gedachte Bildschirme (Herstellerkennung `Kennung.hersteller`) filtert der
/// Aufrufer vorher heraus; während einer Teilung gilt die Liste von vor der Teilung. Gleiche Monitore = gleiches Set,
/// egal in welcher Reihenfolge oder Lage.
public struct Monitorset: Hashable, Codable, Sendable {
    public let uuids: [String]         // sortiert, ohne Doppel, ohne leere
    public init(uuids: [String]) { self.uuids = Array(Set(uuids.filter { !$0.isEmpty })).sorted() }
    public init(monitore: [Monitor]) { self.init(uuids: monitore.map(\.uuid)) }
    /// Schlüssel für den Speicher: die UUIDs mit „+“ verbunden.
    public var schluessel: String { uuids.joined(separator: "+") }
}

/// Ein gespeicherter Platz (einer von `Platz.anzahlJeSet` je Monitorset): je Monitor des Sets Teilform und Stufe, dazu die
/// Lage beim Speichern für das kleine Anordnungsbild. Kein gespeicherter Name: die Anzeige („5 + 4 Bereiche“) entsteht
/// zweisprachig aus `bereichszahlen`; Umbenennen kommt erst, wenn gewünscht.
public struct Platz: Equatable, Codable, Sendable {
    public static let anzahlJeSet = 5
    public struct Eintrag: Equatable, Codable, Sendable {
        public var uuid: String
        public var rahmen: CGRect      // Lage beim Speichern (alte Welt, Punkte) — nur fürs Anordnungsbild
        public var form: Teilform?     // nil = ungeteilt
        public var stufe: Stufe
        public init(uuid: String, rahmen: CGRect, form: Teilform?, stufe: Stufe) {
            self.uuid = uuid; self.rahmen = rahmen; self.form = form; self.stufe = stufe
        }
    }
    public var monitore: [Eintrag]     // alle Monitore des Sets
    public var zeit: Date              // wann gespeichert
    public init(monitore: [Eintrag], zeit: Date) { self.monitore = monitore; self.zeit = zeit }
    /// Bereichszahlen der geteilten Monitore von links nach rechts (bei gleichem x oben zuerst) — für den Namen.
    public var bereichszahlen: [Int] {
        monitore.filter { $0.form != nil }
            .sorted { ($0.rahmen.minX, $0.rahmen.minY) < ($1.rahmen.minX, $1.rahmen.minY) }
            .map { $0.form?.anzahl ?? 0 }
    }
    public var anzahl: Int { bereichszahlen.reduce(0, +) }
}

/// Ein echter Bildschirm, wie er beim Start gemessen wurde (alte Welt).
public struct Monitor: Equatable, Codable, Sendable {
    public var id: UInt32          // CGDirectDisplayID (kann sich nach Ab-/Anstecken ändern)
    public var uuid: String        // CGDisplayCreateUUIDFromDisplayID — damit wird der gewählte Monitor gemerkt
    public var name: String        // TeilerSystem setzt "" (kein AppKit im Halter); die App füllt NSScreen.localizedName nach
    public var rahmen: CGRect      // CGDisplayBounds, ganzzahlige Punkte
    public var faktor: Int         // Pixel je Punkt der aktuellen Einstellung: PixelWidth/Width des Modus, 1 oder 2
    public var istHaupt: Bool
    public var istEingebaut: Bool
    public var istGespiegelt: Bool // CGDisplayIsInMirrorSet
    public var bildrate: Double    // CGDisplayModeGetRefreshRate, 0 → 60
    public init(id: UInt32, uuid: String, name: String, rahmen: CGRect, faktor: Int,
                istHaupt: Bool, istEingebaut: Bool, istGespiegelt: Bool, bildrate: Double) {
        self.id = id; self.uuid = uuid; self.name = name; self.rahmen = rahmen; self.faktor = faktor
        self.istHaupt = istHaupt; self.istEingebaut = istEingebaut; self.istGespiegelt = istGespiegelt
        self.bildrate = bildrate
    }
}

// MARK: - Ergebnis der Aufteilung (reine Rechnung, TeilerKit)

/// Ein Bereich = ein gedachter Bildschirm.
public struct Bereich: Equatable, Sendable {
    public var nummer: Int         // 1…n: zeilenweise links → rechts, wenn alle Spalten gleich viele Bereiche haben, sonst
                                   // spaltenweise (je Spalte oben → unten) — groß links: 1 groß, 2 rechts oben, 3 rechts unten ·
                                   // groß rechts: 1 links oben, 2 links unten, 3 groß (im Ausbau B über alle Monitore fortlaufend)
    public var rahmen: CGRect      // Lage des gedachten Bildschirms in der NEUEN Welt (Punkte, ganzzahlig)
    public var pixel: CGSize       // rahmen.size × faktor — Größe des Aufnahmebilds
    public var kachel: CGRect      // wo das Bild auf dem echten Monitor liegt: Punkte relativ zum Monitor-Ursprung,
                                   // Breite und Höhe aus den Anteilen der Teilform (`roheBereichsmasse`).
                                   // Bei .wieHeute ist kachel.size == rahmen.size (Bild 1:1).
    public init(nummer: Int, rahmen: CGRect, pixel: CGSize, kachel: CGRect) {
        self.nummer = nummer; self.rahmen = rahmen; self.pixel = pixel; self.kachel = kachel
    }
}

/// Eine waagerechte Grenze, an der die „Schwelle“ wirkt (neue Welt):
/// innere Grenzen dort, wo eine Zeilengrenze über alle Spalten läuft (z. B. 2 × 2), und die Abschnitte der Block-Unterkante, unter denen ein anderer
/// Bildschirm liegt (nurAbwaerts — dort wäre das Dock sonst unerreichbar, z. B. Studio über dem MacBook).
public struct Kante: Equatable, Sendable {
    public var y: CGFloat          // erste Zeile UNTER der Kante (innere Kante: Oberkante der unteren Zeile; Unterkante: block.maxY)
    public var xVon: CGFloat       // Bereich der Kante in x (Punkte), halboffen [xVon, xBis)
    public var xBis: CGFloat
    public var nurAbwaerts: Bool   // true = nur beim Weg nach unten halten
    public init(y: CGFloat, xVon: CGFloat, xBis: CGFloat, nurAbwaerts: Bool = false) {
        self.y = y; self.xVon = xVon; self.xBis = xBis; self.nurAbwaerts = nurAbwaerts
    }
}

/// Ein anderer Bildschirm (nicht der geteilte): wo er vorher lag und wohin er während der Teilung gehört.
/// Meist ist `ursprung == vorher.origin`. Er rückt nur, wenn die Lage sonst ungültig wäre und er ganz auf der Seite liegt,
/// zu der der Block wächst oder schrumpft — oder wenn der Ursprung der Welt wandert (geteilter Monitor war Hauptbildschirm).
public struct Nachbar: Equatable, Sendable {
    public var id: UInt32
    public var vorher: CGRect      // alte Welt
    public var ursprung: CGPoint   // neue Welt; Größe bleibt
    public var rahmen: CGRect { CGRect(origin: ursprung, size: vorher.size) }
    public init(id: UInt32, vorher: CGRect, ursprung: CGPoint) { self.id = id; self.vorher = vorher; self.ursprung = ursprung }
}

public struct Aufteilung: Equatable, Sendable {
    public var monitor: Monitor    // der geteilte Monitor, wie vorher gemessen (alte Welt)
    public var form: Teilform
    /// Die benannte Vorlage, wenn die Form eine der fünf heutigen Teilungen ist (sonst nil).
    public var teilung: Teilung? { Teilung(form: form) }
    public var stufe: Stufe
    public var bereiche: [Bereich]
    public var block: CGRect       // Vereinigung der Bereiche (neue Welt)
    public var parkRahmen: CGRect  // Lage des echten Monitors während der Teilung (neue Welt, außer Sicht- und Mausweite)
    public var kanten: [Kante]     // Schwellen-Kanten, sortiert nach y, dann xVon
    public var andere: [Nachbar]   // ALLE anderen Bildschirme, sortiert nach id
    public var hauptBereich: Int?  // Nummer des Bereichs, der Hauptbildschirm wird (Ursprung (0,0)); nil, wenn der Monitor es nicht war
    public init(monitor: Monitor, form: Teilform, stufe: Stufe, bereiche: [Bereich], block: CGRect, parkRahmen: CGRect,
                kanten: [Kante], andere: [Nachbar], hauptBereich: Int?) {
        self.monitor = monitor; self.form = form; self.stufe = stufe; self.bereiche = bereiche; self.block = block
        self.parkRahmen = parkRahmen; self.kanten = kanten; self.andere = andere; self.hauptBereich = hauptBereich
    }
    /// Hülle für Aufrufer mit einer heutigen Teilung (Vorlage → Teilform).
    public init(monitor: Monitor, teilung: Teilung, stufe: Stufe, bereiche: [Bereich], block: CGRect, parkRahmen: CGRect,
                kanten: [Kante], andere: [Nachbar], hauptBereich: Int?) {
        self.init(monitor: monitor, form: teilung.form, stufe: stufe, bereiche: bereiche, block: block, parkRahmen: parkRahmen,
                  kanten: kanten, andere: andere, hauptBereich: hauptBereich)
    }
}

/// Teil B (`plaene/teil-b-mehrere-monitore.md`): die Wahl für EINEN Monitor einer Teilung über mehrere Monitore —
/// welcher Monitor (uuid), mit welcher Form und welcher Stufe. Gemeinsamer Baustein für Gesamtrechnung, Startwahl,
/// Speicherplatz-Prüfung und Gedächtnis-Gruppen.
public struct Teilwahl: Hashable, Codable, Sendable {
    public var uuid: String
    public var form: Teilform
    public var stufe: Stufe
    public init(uuid: String, form: Teilform, stufe: Stufe) { self.uuid = uuid; self.form = form; self.stufe = stufe }
}

/// Teil B: eine Teilung über mehrere Monitore (`berechneGesamtaufteilung`). Jedes `teile[i]` ist eine gewöhnliche
/// `Aufteilung`: `monitor` wie gemessen (alte Welt); Bereiche, Block und Park in der Endlage (neue Welt), Bereichsnummern
/// über alle Teile fortlaufend (Teile nach alter Lage: x, dann y); `andere` = alle übrigen echten Bildschirme in der Endlage
/// (ungeteilte an ihrem neuen Ursprung, andere geteilte an ihrem Parkplatz, nach id); `kanten` leer (bei einem einzigen
/// Teil genau die heutige Aufteilung samt Kanten). So arbeiten `Abbildung` & Co. je Teil unverändert.
public struct Gesamtaufteilung: Equatable, Sendable {
    public var teile: [Aufteilung]     // nach alter Lage (minX, minY, uuid)
    public var ungeteilte: [Nachbar]   // die nicht geteilten echten Bildschirme, nach id (neue Welt in `ursprung`)
    public var hauptBereich: Int?      // globale Nummer des Bereichs bei (0,0); nil, wenn der Hauptbildschirm ungeteilt ist
    public init(teile: [Aufteilung], ungeteilte: [Nachbar], hauptBereich: Int?) {
        self.teile = teile; self.ungeteilte = ungeteilte; self.hauptBereich = hauptBereich
    }
    /// Zahl aller Bereiche über alle Teile.
    public var anzahl: Int { teile.reduce(0) { $0 + $1.bereiche.count } }
    /// Parkplätze der geteilten Monitore, in Teil-Reihenfolge.
    public var parkplaetze: [CGRect] { teile.map(\.parkRahmen) }
    /// Die Wahl je Teil (uuid, Form, Stufe), in Teil-Reihenfolge.
    public var wahl: [Teilwahl] { teile.map { Teilwahl(uuid: $0.monitor.uuid, form: $0.form, stufe: $0.stufe) } }
}

public enum Aufteilungsfehler: Error, Equatable, Sendable {
    case istGespiegelt
    case unbekannterFaktor         // faktor ist weder 1 noch 2
    case stufeNurRetina            // Stufe ≠ .wieHeute an einem Monitor mit Faktor 1 (Ausbau)
    case zuKlein                   // ein Bereich wäre schmaler als 640 oder niedriger als 480 Punkte (Retina: niedriger als 540 — gemessen);
                                   // auch bei einer ungültigen Teilform (die Oberfläche erzeugt keine)
    case stufeNichtMoeglich        // mit dieser Stufe entstünde eine Überlappung oder eine Lücke zu einem anderen Bildschirm —
                                   // oder ein Bereich hätte bei „wie heute“ genau 3840/4096 Pixel Breite (nimmt macOS nicht an)
    case keinParkplatz             // keine freie Ecke — weder am Block noch außen an einem anderen Bildschirm
}

/// Wo der echte Monitor geparkt wird. `.aussen` überspringt die Ecken des Blocks (nur Probe M0d3).
public enum Parkwahl: String, Codable, Sendable { case auto, aussen }

// MARK: - Zeiger (reine Regeln, TeilerKit)

/// Bremse an Bereichskanten (für das Dock gedacht). App-Vorgabe aus seit 08.12.2026: Das Dock erscheint in oberen
/// Bereichen trotzdem nicht, die Schwelle hielt nur die Maus an der Kante fest. Code und Tests bleiben.
public struct SchwellenEinstellung: Equatable, Codable, Sendable {
    public var aktiv: Bool = true
    public var weg: CGFloat = 120              // so viele Punkte Weiterschieben, bis der Zeiger durchgelassen wird
    public var ruhe: TimeInterval = 0.5        // längere Pause → angesammelter Schub zählt wieder von 0
    public init(aktiv: Bool = true, weg: CGFloat = 120, ruhe: TimeInterval = 0.5) {
        self.aktiv = aktiv; self.weg = weg; self.ruhe = ruhe
    }
}

public enum ZeigerEntscheid: Equatable, Sendable {
    case lassen                    // Bewegung unverändert durchlassen
    case setzen(CGPoint)           // Zeiger an diese Stelle setzen (Warp)
}

// MARK: - Sitzung (App-Schicht; hier nur, damit Oberfläche und Sitzung parallel gebaut werden können)

public enum Endgrund: Equatable, Codable, Sendable {
    case nutzer                    // Menü „Teilung beenden“ oder Knopf „Zurück“
    case nichtBestaetigt           // App: 15 s ohne „Behalten“ · Halter: Frist „behalten“ abgelaufen
    case notaus                    // Tastenkürzel ⌃⌥⌘Esc
    case haenger                   // Halter: kein Puls für `pulsGrenze` s (App-Prozess steht) → Halter endet
    case zeitlimit                 // App-Zeitgeber --zeitlimit (nur Proben)
    case ruhezustandOderSperre
    case bildschirmGeaendert       // fremde Änderung an Bildschirmen (Abstecken, Auflösung, Anordnung)
    case halterBeendet             // App: der Halter ist unerwartet beendet worden
    case fehler(String)
}

/// Jedes Ende einer Teilung beendet den HALTER-Prozess; macOS stellt Anordnung, Modi und Hauptbildschirm selbst zurück
/// (.forAppOnly) und entfernt die gedachten Bildschirme. Bei einer vollständig gestarteten Teilung holt der Halter vorher
/// die echten Bildschirme in einer eigenen Umstellung zurück („schonend abräumen“, plaene/schonend-abraeumen.md).
/// Die App läuft weiter.
public enum SitzungsZustand: Equatable, Sendable {
    case aus
    case startet
    case probe(restSekunden: Int)  // „Aufteilung behalten?“ läuft
    case laeuft
    case endet                     // Fenster zurück, Ausgabe zu, Halter beenden
}

// MARK: - Halter-Programm (teiler-halter dienst): Plan und Zeilen-Protokoll über stdin/stdout, je Zeile ein JSON-Objekt

/// Was der Halter tun soll. Die App (oder `teiler-halter plane`) rechnet ihn aus; der Halter fragt VOR dem Anlegen
/// nichts über Bildschirme ab (go-macos: sonst bleiben die Modus-Listen im Erzeuger-Prozess dauerhaft leer).
/// Der Plan kennt keine Monitore, nur Listen — er trägt deshalb auch mehrere geteilte Monitore (Ausbau).
/// Hauptbildschirm während der Teilung = der Eintrag (neu oder bestehend) mit Ursprung (0,0); genau einer.
public struct Halterplan: Codable, Equatable, Sendable {
    public struct Neu: Codable, Equatable, Sendable {
        public var nummer: Int         // in einem Plan eindeutig
        public var punkte: CGSize      // Modusgröße in Punkten (Bereich in seiner Stufe)
        public var pixel: CGSize       // = punkte × faktor
        public var faktor: Int
        public var bildrate: Double
        public var millimeter: CGSize
        public var ursprung: CGPoint   // Ziel-Lage in der neuen Welt
        public init(nummer: Int, punkte: CGSize, pixel: CGSize, faktor: Int, bildrate: Double, millimeter: CGSize, ursprung: CGPoint) {
            self.nummer = nummer; self.punkte = punkte; self.pixel = pixel; self.faktor = faktor
            self.bildrate = bildrate; self.millimeter = millimeter; self.ursprung = ursprung
        }
    }
    public struct Lage: Codable, Equatable, Sendable {
        public var id: UInt32          // bestehender Bildschirm (auch der geparkte Monitor)
        public var ursprung: CGPoint   // Ziel-Ursprung; alle bestehenden Bildschirme stehen AUSDRÜCKLICH hier
        public var groesse: CGSize     // erwartete Größe in Punkten (zur Prüfung)
        public init(id: UInt32, ursprung: CGPoint, groesse: CGSize) { self.id = id; self.ursprung = ursprung; self.groesse = groesse }
    }
    /// Zuordnung je geteiltem Monitor (Umzug der Schreibtische, plaene/ohne-warnseite.md H).
    public struct Geteilt: Codable, Equatable, Sendable {
        public var monitor: UInt32     // steht auch in `bestehende` (am Park)
        public var bereiche: [Int]     // seine Bereichsnummern, aufsteigend
        public var hauptBereich: Int   // sein heutiger Hauptbereich (`Teilform.hauptBereich`), auch wenn er nicht Hauptbildschirm ist
        /// Rückkehr: der Bereich, in dem vor dem Abbau sein Vollbild lag. Nur für den Ersatzweg (Kreis), sonst gilt `vollbilder`.
        public var vollbildBereich: Int?
        public init(monitor: UInt32, bereiche: [Int], hauptBereich: Int, vollbildBereich: Int? = nil) {
            self.monitor = monitor; self.bereiche = bereiche; self.hauptBereich = hauptBereich; self.vollbildBereich = vollbildBereich
        }
    }
    /// Ein Vollbild und der Bereich, in den es gehört (Fensterbuch). Der Halter erkennt es an der Fensternummer.
    public struct Vollbild: Codable, Equatable, Sendable {
        public var fenster: UInt32
        public var bereich: Int
        public var vorn: Bool          // war zuletzt zu sehen
        public init(fenster: UInt32, bereich: Int, vorn: Bool) { self.fenster = fenster; self.bereich = bereich; self.vorn = vorn }
    }
    public var neu: [Neu]
    public var bestehende: [Lage]
    /// Alte Welt: Ursprung und Größe jedes ECHTEN Bildschirms vor der Teilung (genau einer bei (0,0)). Der Halter stellt
    /// sie beim schonenden Abräumen wieder her. Optional, damit Pläne ohne das Feld lesbar bleiben (dann: Ende wie bisher).
    public var rueckweg: [Lage]?
    /// Welche Bereiche zu welchem Monitor gehören. Optional wie `rueckweg`; ohne das Feld: kein Umzug.
    public var geteilte: [Geteilt]?
    /// Vollbilder mit bekanntem Platz. Optional wie `rueckweg`; ohne das Feld wählt der Halter die Bereiche.
    public var vollbilder: [Vollbild]?
    public var fristBereit: Double = 10      // Gesamtzeit bis „bereit“ geschrieben ist; als alarm(fristBereit) gesetzt (greift auch bei hängendem CG-Aufruf)
    public var fristBehalten: Double = 30    // ab „bereit“ bis „behalten“; App und `plane` setzen `Startfristen.behalten`
    public var pulsGrenze: Double = 5        // längste Pause zwischen zwei „puls“, gezählt ab „bereit“ (systemUptime)
    public init(neu: [Neu], bestehende: [Lage], rueckweg: [Lage]? = nil, geteilte: [Geteilt]? = nil, vollbilder: [Vollbild]? = nil) {
        self.neu = neu; self.bestehende = bestehende; self.rueckweg = rueckweg; self.geteilte = geteilte; self.vollbilder = vollbilder
    }
    /// Zahl der geteilten Monitore, die vor der Teilung NICHT Hauptbildschirm waren; nil ohne Zuordnung.
    public var nebenmonitore: Int? {
        geteilte.map { g in g.filter { t in rueckweg?.first { $0.id == t.monitor }?.ursprung != .zero }.count }
    }
}

/// App → Halter, je Zeile ein JSON-Objekt im Format der Swift-Codable-Synthese (JSONEncoder): {"puls":{}} · {"behalten":{}}.
/// Erste Zeile davor: der Halterplan. EOF nach „bereit“ (App schließt die Eingabe oder ist weg) = schonend abräumen,
/// dann Ende; EOF davor bemerkt der Halter erst, wenn er „bereit“ meldet. Sofort beenden durch die App: SIGTERM (Standardwirkung, kein Handler).
public enum Halterbefehl: Codable, Equatable, Sendable {
    case puls, behalten
    /// Unmittelbar vor dem Schließen der Eingabe (Ruhezustand, Sperre, erkanntes Standbild): alle Bereiche zugleich
    /// freigeben, ohne vorher umzustellen. Gilt auch ohne `behalten`. `heim`: vorher jedes Vollbild auf seinen Monitor hängen.
    case nurFreigeben(heim: Bool)
    /// EINE Umstellung am lebenden Halter, ohne Modi (plaene/ohne-warnseite.md L). `soll` nennt ALLE aktiven Bildschirme
    /// (Bereiche und echte, nach ID), `rueckweg` ersetzt danach den aus dem Plan. Antwort: `steht` oder `stehtNicht`.
    case lage(runde: Int, soll: [Halterplan.Lage], rueckweg: [Halterplan.Lage])
}

/// Halter → App (je Zeile, ungepuffert geschrieben; Format der Codable-Synthese, z. B. {"bereit":{"ids":{…},"dauerMs":812}}).
/// Nach `.fehler`/`.ende` beendet sich der Halter; macOS räumt zurück.
public enum Haltermeldung: Codable, Equatable, Sendable {
    /// Alle Bereiche sind da; gleich danach (mit Zuordnung frühestens nach 0,3 s) beginnt der Umbau der Anordnung.
    case angelegt
    /// `ids`: Bereichsnummer → Bildschirm-ID; Anordnung, Modi und Hauptbildschirm geprüft. `hauptBereich`: Bereich, der
    /// Hauptbildschirm wurde (nil = ein ungeteilter Monitor), kann vom Plan abweichen. `umgezogen`: Monitore, deren
    /// Vollbilder in einen Bereich gewandert sind. `vollbildImPark`: Vollbilder, die auf einem geparkten Monitor blieben.
    case bereit(ids: [Int: UInt32], dauerMs: Int, hauptBereich: Int?, umgezogen: [UInt32], vollbildImPark: Int)
    case steht(runde: Int)                           // Antwort auf `lage`: umgestellt und geprüft
    case stehtNicht(runde: Int, grund: String)       // Antwort auf `lage`: nicht (richtig) umgestellt; der Halter lebt weiter
    case fehler(String)                              // gefolgt von Prozess-Ende
    case ende(Endgrund)
}

// MARK: - Kennung der gedachten Bildschirme
// macOS legt je neuer Kennung (Hersteller/Produkt/Seriennummer) ein Farbprofil an und merkt sich Modi. Bis 09.12. steckte die
// Pixelgröße in der Seriennummer → jede Größe ein neues Gerät (79 Profile aus Versuchen; Farbdienste liefen nach vielen Läufen
// fest). Seither nur die Bereichsnummer → höchstens 41 Geräte; den Modus setzt der Halter ohnehin selbst (Dienst, Schritt 5).

public enum Kennung {
    public static let hersteller: UInt32 = 0x5445          // „TE“ — steht ebenso fest in TeilerBruecke.m; nur gemeinsam ändern
    /// Neu mit dem Namen „DisplayQuad 1“ …: Unter 0x0001 kennt macOS die Bereiche noch als „Teiler-Bereich“ (nicht wieder verwenden).
    public static let produktBereich: UInt32 = 0x0003
    public static let produktPlatzhalter: UInt32 = 0x0002   // `teiler-halter stoss` und `halte` (Proben)
    /// = Bereichsnummer (1 … 41) — gleiche Nummer, gleiches Gerät, egal wie groß; nie 0.
    public static func seriennummer(nummer: Int) -> UInt32 { UInt32(nummer) }
}
