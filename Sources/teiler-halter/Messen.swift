// Messbefehle (`anordnung`, `vergleiche`, `fenster`, `zurueck`, `plane`) und gemeinsame Hilfen des Halter-Programms —
// Schritt 0b2. Ohne AppKit. Koordinaten: CoreGraphics-Weltkoordinaten in Punkten.
//
// Ausgaben gehen ungepuffert per write(2) hinaus (auch umgeleitet in eine Datei oder im Hintergrund sofort sichtbar);
// Schreibfehler werden nicht weiter behandelt (SIGPIPE ist ignoriert).

import CoreGraphics
import Foundation
import TeilerKit
import TeilerSystem

// MARK: - Ausgabe und Zeit

/// Schreibt alle Bytes (wiederholt bei EINTR und Teil-Schreiben). false = Schreibfehler (z. B. Leser weg).
@discardableResult
func schreibeAlles(_ fd: Int32, _ daten: [UInt8]) -> Bool {
    guard !daten.isEmpty else { return true }
    var versatz = 0
    while versatz < daten.count {
        let n = daten.withUnsafeBytes { zeiger in
            write(fd, zeiger.baseAddress! + versatz, daten.count - versatz)
        }
        if n < 0 {
            if errno == EINTR { continue }
            return false
        }
        if n == 0 { return false }
        versatz += n
    }
    return true
}

func ausgabe(_ text: String) { schreibeAlles(1, Array((text + "\n").utf8)) }
func meldeFehler(_ text: String) { schreibeAlles(2, Array((text + "\n").utf8)) }

func abbruch(_ text: String, code: Int32 = 2) -> Never {
    meldeFehler("teiler-halter: " + text)
    exit(code)
}

func jetzt() -> Double { ProcessInfo.processInfo.systemUptime }
func sek(_ wert: Double) -> String { String(format: "%.2f s", wert) }

/// Kurz warten (poll ohne Deskriptoren), danach anstehende CoreGraphics-Meldungen abarbeiten.
func warteKurz(_ sekunden: Double) {
    _ = poll(nil, 0, Int32(max(0, sekunden) * 1000))
    _ = CFRunLoopRunInMode(CFRunLoopMode.defaultMode, 0, true)
}

let gebrauch = """
teiler-halter — Halter und Messwerkzeug des Prototyps „Teiler“
  dienst                    (nur für die App) Plan als erste Zeile auf stdin, Meldungen auf stdout
  stoss <ID des Hauptbildschirms>   (für die App, nach dem Beenden) ein Platzhalter spiegelt ihn kurz und verschwindet
  treiber --plan <datei> [--dauer s | --kill-nach s] [--gesamtfrist s ≤ 1200] [--ohne-puls] [--ohne-behalten]
          [--ohne-bildpruefung] [--befehle <datei>]
          Befehle nach „bereit“, zeilenweise: lage <datei> · leihen · pruefe · ende · warte <s> · taste (wartet auf die
          Datei <befehlsdatei>.weiter); Ende der Eingabe = ende, außer mit --dauer, --kill-nach, --ohne-…
  plane --monitor <links|rechts|eingebaut|uuid> --teilung 2|3|4|31|32 [--monitor … --teilung …] [--stufe -1…3]
        [--park auto|aussen] [--frist-bereit s] [--lagen <datei>]
        (--lagen: <datei> = „MacBook fehlt“, daneben <datei>-start.json und <datei>-hin.json mit allen Bildschirmen)
  plane --frei <BxH@f> --anzahl n [--frist-bereit s]
  halte --punkte <BxH@f> --dauer <s ≤ 300> [--ohne-bildpruefung]
  anordnung [--json]
  vergleiche <a.json> <b.json>    (zwei Dateien aus „anordnung --json“ oder „fenster --json“)
  fenster [--json]
  zurueck                   zurück auf die Dauer-Einstellung (vorher: pkill -9 -x teiler-halter)
  --ohne-bildpruefung       (treiber, halte) schaltet nur die Bildprüfung „während“ ab (kein Blinkfeld im Augenblick
                            der Teilung); die Prüfung „danach“ läuft immer. Ausgang 12 = Bild eingefroren (Prüfer neben
                            teiler-halter: bildpruefer)
"""

// MARK: - Argumente

struct Optionen {
    var werte: [String: String] = [:]
    var schalter: Set<String> = []
    var listen: [String: [String]] = [:]   // Werte, die mehrfach kommen dürfen, in der Reihenfolge der Angabe
    var frei: [String] = []
}

/// Liest `--name wert` und `--schalter`; alles andere ist ein Fehler (außer bis zu `frei` freie Argumente).
func leseOptionen(_ argumente: [String], werte: Set<String>, schalter: Set<String>, frei: Int = 0,
                  mehrfach: Set<String> = []) -> Optionen {
    var optionen = Optionen()
    var index = 0
    while index < argumente.count {
        let argument = argumente[index]
        if mehrfach.contains(argument) {
            guard index + 1 < argumente.count else { abbruch("\(argument) braucht einen Wert\n\n\(gebrauch)") }
            optionen.listen[argument, default: []].append(argumente[index + 1])
            index += 2
        } else if werte.contains(argument) {
            guard index + 1 < argumente.count else { abbruch("\(argument) braucht einen Wert\n\n\(gebrauch)") }
            guard optionen.werte[argument] == nil else { abbruch("\(argument) doppelt angegeben") }
            optionen.werte[argument] = argumente[index + 1]
            index += 2
        } else if schalter.contains(argument) {
            optionen.schalter.insert(argument)
            index += 1
        } else if !argument.hasPrefix("--") && optionen.frei.count < frei {
            optionen.frei.append(argument)
            index += 1
        } else {
            abbruch("unbekanntes Argument „\(argument)“\n\n\(gebrauch)")
        }
    }
    return optionen
}

/// „1440x810@2“ → Punkte 1440 × 810, Faktor 2. Faktor nur 1 oder 2.
func leseGroesse(_ text: String) -> (punkte: CGSize, faktor: Int)? {
    let teile = text.lowercased().split(separator: "@")
    guard teile.count == 2, let faktor = Int(teile[1]), faktor == 1 || faktor == 2 else { return nil }
    let masse = teile[0].split(separator: "x")
    guard masse.count == 2, let breite = Int(masse[0]), let hoehe = Int(masse[1]),
          (1...8192).contains(breite), (1...8192).contains(hoehe) else { return nil }
    return (CGSize(width: breite, height: hoehe), faktor)
}

/// Sekundenwert: endlich, > 0, ≤ `bis`.
func leseSekunden(_ text: String, bis: Double) -> Double? {
    guard let wert = Double(text.replacingOccurrences(of: ",", with: ".")), wert.isFinite, wert > 0, wert <= bis else {
        return nil
    }
    return wert
}

// MARK: - Zeilen lesen

/// Zerlegt einen Bytestrom in Zeilen (ohne Zeilenende). Unvollständige Reste bleiben im Puffer.
struct Zeilenleser {
    private var puffer: [UInt8] = []
    private let grenze = 1 << 20

    mutating func hinzu(_ bytes: ArraySlice<UInt8>) {
        puffer.append(contentsOf: bytes)
    }

    mutating func naechste() -> String? {
        guard let ende = puffer.firstIndex(of: 10) else {
            if puffer.count > grenze {
                Protokoll.schreibe("Zeile länger als \(grenze) Bytes ohne Zeilenende — verworfen")
                puffer.removeAll()
            }
            return nil
        }
        var zeile = String(decoding: puffer[..<ende], as: UTF8.self)
        puffer.removeSubrange(...ende)
        if zeile.hasSuffix("\r") { zeile.removeLast() }
        return zeile
    }
}

/// Ein read(2) in den Zeilenleser. Rückgabe wie read: > 0 gelesen, 0 = EOF, < 0 = Fehler (errno).
func lies(fd: Int32, in leser: inout Zeilenleser) -> Int {
    var block = [UInt8](repeating: 0, count: 65_536)
    let n = block.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
    if n > 0 { leser.hinzu(block[0..<n]) }
    return n
}

// MARK: - Bildschirm-Hilfen (nur nach dem Anlegen bzw. in Mess-Prozessen benutzen)

/// Aktive Bildschirm-IDs; nil bei CG-Fehler.
func aktiveIDs() -> [CGDirectDisplayID]? {
    var anzahl: UInt32 = 0
    var fehler = CGGetActiveDisplayList(0, nil, &anzahl)
    guard fehler == .success else {
        Protokoll.schreibe("CGGetActiveDisplayList (Anzahl): Fehler \(fehler.rawValue)")
        return nil
    }
    guard anzahl > 0 else { return [] }
    var ids = [CGDirectDisplayID](repeating: 0, count: Int(anzahl))
    fehler = CGGetActiveDisplayList(anzahl, &ids, &anzahl)
    guard fehler == .success else {
        Protokoll.schreibe("CGGetActiveDisplayList: Fehler \(fehler.rawValue)")
        return nil
    }
    return Array(ids.prefix(Int(anzahl)))
}

func rahmenText(_ r: CGRect) -> String {
    "(\(Int(r.minX.rounded())), \(Int(r.minY.rounded())), \(Int(r.width.rounded()))×\(Int(r.height.rounded())))"
}

func punktText(_ p: CGPoint) -> String { "(\(Int(p.x.rounded())), \(Int(p.y.rounded())))" }

/// Aktiver Modus in der Sicht DIESES Prozesses, z. B. „1440×810 Pt / 2880×1620 Px, 60 Hz“.
func modusText(_ id: CGDirectDisplayID) -> String {
    guard let modus = CGDisplayCopyDisplayMode(id) else { return "Modus nicht lesbar" }
    return "\(modus.width)×\(modus.height) Pt / \(modus.pixelWidth)×\(modus.pixelHeight) Px, \(Int(modus.refreshRate.rounded())) Hz"
}

func monitorZeile(_ m: Monitor) -> String {
    var merkmale: [String] = []
    if m.istHaupt { merkmale.append("HAUPT") }
    if m.istEingebaut { merkmale.append("eingebaut") }
    if m.istGespiegelt { merkmale.append("gespiegelt") }
    let merk = merkmale.isEmpty ? "" : " [" + merkmale.joined(separator: ", ") + "]"
    return "ID \(m.id)\(merk) \(rahmenText(m.rahmen)) Faktor \(m.faktor) · \(modusText(m.id)) · UUID \(m.uuid)"
}

// MARK: - Fenster

struct Fenster: Codable, Equatable {
    var nummer: Int
    var app: String
    var pid: Int
    var titel: String?      // nur mit Bildschirmaufnahme-Erlaubnis gefüllt; sonst fehlt er
    var rahmen: CGRect
}

/// Sichtbare normale Fenster (Ebene 0) per CGWindowListCopyWindowInfo — ohne Erlaubnis lesbar (Titel ggf. leer).
func fensterListe() -> [Fenster]? {
    guard let liste = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] else { return nil }
    return liste.compactMap { eintrag -> Fenster? in
        guard let nummer = (eintrag[kCGWindowNumber as String] as? NSNumber)?.intValue,
              let ebene = (eintrag[kCGWindowLayer as String] as? NSNumber)?.intValue, ebene == 0,
              let grenzen = eintrag[kCGWindowBounds as String] as? NSDictionary,
              let rahmen = CGRect(dictionaryRepresentation: grenzen as CFDictionary) else { return nil }
        return Fenster(nummer: nummer,
                       app: eintrag[kCGWindowOwnerName as String] as? String ?? "",
                       pid: (eintrag[kCGWindowOwnerPID as String] as? NSNumber)?.intValue ?? 0,
                       titel: eintrag[kCGWindowName as String] as? String,
                       rahmen: rahmen)
    }
}

func jsonText<Wert: Encodable>(_ wert: Wert, huebsch: Bool) -> String {
    let kodierer = JSONEncoder()
    kodierer.outputFormatting = huebsch ? [.sortedKeys, .prettyPrinted] : [.sortedKeys]
    guard let daten = try? kodierer.encode(wert) else { abbruch("JSON nicht erzeugbar", code: 1) }
    return String(decoding: daten, as: UTF8.self)
}

// MARK: - Messbefehle

enum Messbefehle {

    static func anordnung(_ argumente: [String]) -> Never {
        let optionen = leseOptionen(argumente, werte: [], schalter: ["--json"])
        let monitore = Anordnung.messen()
        guard !monitore.isEmpty else { abbruch("Bildschirme nicht messbar", code: 1) }
        if optionen.schalter.contains("--json") {
            ausgabe(jsonText(monitore, huebsch: true))
        } else {
            ausgabe("Hauptbildschirm: ID \(CGMainDisplayID()) · \(monitore.count) aktive Bildschirme")
            for monitor in monitore { ausgabe("  " + monitorZeile(monitor)) }
        }
        exit(0)
    }

    static func fenster(_ argumente: [String]) -> Never {
        let optionen = leseOptionen(argumente, werte: [], schalter: ["--json"])
        guard let liste = fensterListe() else { abbruch("Fensterliste nicht lesbar", code: 1) }
        if optionen.schalter.contains("--json") {
            ausgabe(jsonText(liste, huebsch: true))
        } else {
            ausgabe("\(liste.count) sichtbare Fenster (Ebene 0)")
            for f in liste {
                ausgabe("  #\(f.nummer) \(f.app)\(f.titel.map { " „\($0)“" } ?? "") \(rahmenText(f.rahmen))")
            }
        }
        exit(0)
    }

    /// Vergleicht zwei Dateien aus `anordnung --json` (nach UUID) oder `fenster --json` (nach Fensternummer).
    /// Ausgang 0 = gleich, 1 = verschieden, 2 = nicht lesbar.
    static func vergleiche(_ argumente: [String]) -> Never {
        let optionen = leseOptionen(argumente, werte: [], schalter: [], frei: 2)
        guard optionen.frei.count == 2 else { abbruch("vergleiche braucht zwei Dateien\n\n\(gebrauch)") }
        guard let a = FileManager.default.contents(atPath: optionen.frei[0]) else { abbruch("nicht lesbar: \(optionen.frei[0])") }
        guard let b = FileManager.default.contents(atPath: optionen.frei[1]) else { abbruch("nicht lesbar: \(optionen.frei[1])") }
        let leser = JSONDecoder()
        var unterschiede: [String] = []
        if let ma = try? leser.decode([Monitor].self, from: a), let mb = try? leser.decode([Monitor].self, from: b) {
            func schluessel(_ m: Monitor) -> String { m.uuid.isEmpty ? "ID \(m.id)" : m.uuid }
            let nachB = Dictionary(mb.map { (schluessel($0), $0) }, uniquingKeysWith: { erster, _ in erster })
            for x in ma {
                guard let y = nachB[schluessel(x)] else { unterschiede.append("fehlt in b: " + monitorKurz(x)); continue }
                if x.id != y.id { unterschiede.append("\(schluessel(x)): ID \(x.id) → \(y.id)") }
                if x.rahmen != y.rahmen { unterschiede.append("ID \(x.id): Rahmen \(rahmenText(x.rahmen)) → \(rahmenText(y.rahmen))") }
                if x.faktor != y.faktor { unterschiede.append("ID \(x.id): Faktor \(x.faktor) → \(y.faktor)") }
                if x.istHaupt != y.istHaupt { unterschiede.append("ID \(x.id): Hauptbildschirm \(x.istHaupt) → \(y.istHaupt)") }
                if x.istGespiegelt != y.istGespiegelt { unterschiede.append("ID \(x.id): gespiegelt \(x.istGespiegelt) → \(y.istGespiegelt)") }
            }
            let schluesselA = Set(ma.map(schluessel))
            for y in mb where !schluesselA.contains(schluessel(y)) { unterschiede.append("neu in b: " + monitorKurz(y)) }
            ausgabe("Bildschirme: a \(ma.count), b \(mb.count)")
        } else if let fa = try? leser.decode([Fenster].self, from: a), let fb = try? leser.decode([Fenster].self, from: b) {
            let nachB = Dictionary(fb.map { ($0.nummer, $0) }, uniquingKeysWith: { erster, _ in erster })
            for x in fa {
                let name = "#\(x.nummer) \(x.app)\(x.titel.map { " „\($0)“" } ?? "")"
                guard let y = nachB[x.nummer] else { unterschiede.append("fehlt in b: \(name)"); continue }
                if x.rahmen != y.rahmen { unterschiede.append("\(name): \(rahmenText(x.rahmen)) → \(rahmenText(y.rahmen))") }
            }
            let nummernA = Set(fa.map(\.nummer))
            for y in fb where !nummernA.contains(y.nummer) { unterschiede.append("neu in b: #\(y.nummer) \(y.app)") }
            ausgabe("Fenster: a \(fa.count), b \(fb.count)")
        } else {
            abbruch("beide Dateien müssen aus „anordnung --json“ oder beide aus „fenster --json“ stammen")
        }
        if unterschiede.isEmpty {
            ausgabe("GLEICH")
            exit(0)
        }
        for zeile in unterschiede { ausgabe("  " + zeile) }
        ausgabe("VERSCHIEDEN: \(unterschiede.count) Unterschied(e)")
        exit(1)
    }

    private static func monitorKurz(_ m: Monitor) -> String {
        "ID \(m.id) \(rahmenText(m.rahmen)) Faktor \(m.faktor)\(m.istHaupt ? " HAUPT" : "")"
    }

    /// Zurück auf die DAUER-Einstellung. Entfernt keine gedachten Bildschirme (dafür vorher pkill -9 -x teiler-halter).
    static func zurueck(_ argumente: [String]) -> Never {
        _ = leseOptionen(argumente, werte: [], schalter: [])
        CGRestorePermanentDisplayConfiguration()   // liefert keinen Fehlercode (void)
        ausgabe("Dauer-Einstellung wiederhergestellt (CGRestorePermanentDisplayConfiguration).")
        ausgabe("Hinweis: gedachte Bildschirme entfernt das nicht — dafür vorher: pkill -9 -x teiler-halter")
        ausgabe("Weicht die Lage danach von der Ausgangslage ab: von Hand in Systemeinstellungen → Displays.")
        let ende = jetzt() + 1
        while jetzt() < ende { warteKurz(0.1) }
        ausgabe("Hauptbildschirm: ID \(CGMainDisplayID())")
        for monitor in Anordnung.messen() { ausgabe("  " + monitorZeile(monitor)) }
        exit(0)
    }
}

// MARK: - plane

enum Plane {

    static func laufen(_ argumente: [String]) -> Never {
        let optionen = leseOptionen(argumente,
                                    werte: ["--stufe", "--park", "--frei", "--anzahl", "--frist-bereit", "--lagen"],
                                    schalter: [], mehrfach: ["--monitor", "--teilung"])
        var fristBereit: Double? = nil   // ohne --frist-bereit: Startfristen.bereit je nach Zahl der Bereiche
        if let text = optionen.werte["--frist-bereit"] {
            guard let wert = leseSekunden(text, bis: 120) else { abbruch("--frist-bereit: Sekunden > 0 und ≤ 120") }
            fristBereit = wert
        }
        if optionen.werte["--frei"] != nil {
            for name in ["--monitor", "--teilung", "--stufe", "--park", "--lagen"]
            where optionen.werte[name] != nil || optionen.listen[name] != nil {
                abbruch("\(name) passt nicht zu --frei")
            }
            frei(optionen, fristBereit: fristBereit)
        }
        if optionen.werte["--anzahl"] != nil { abbruch("--anzahl gehört zu --frei") }
        monitor(optionen, fristBereit: fristBereit)
    }

    /// `plane --monitor … --teilung …` (auch mehrfach, paarweise): Aufteilung der gewählten Monitore (TeilerKit) als
    /// Halterplan; eine einzige --teilung gilt für alle.
    private static func monitor(_ optionen: Optionen, fristBereit: Double?) -> Never {
        let wahlen = optionen.listen["--monitor"] ?? []
        guard !wahlen.isEmpty else { abbruch("--monitor fehlt\n\n\(gebrauch)") }
        let teilungen = (optionen.listen["--teilung"] ?? []).map { text -> Teilung in
            guard let t = Int(text).flatMap({ Teilung(rawValue: $0) }) else {
                abbruch("--teilung: 2, 3, 4, 31 (drei, groß links) oder 32 (drei, groß rechts)")
            }
            return t
        }
        guard teilungen.count == 1 || teilungen.count == wahlen.count else {
            abbruch("--teilung: einmal für alle oder je --monitor einmal")
        }
        guard let stufe = Int(optionen.werte["--stufe"] ?? "0").flatMap({ Stufe(rawValue: $0) }) else {
            abbruch("--stufe: -1, 0, 1, 2 oder 3")
        }
        guard let park = Parkwahl(rawValue: optionen.werte["--park"] ?? "auto") else { abbruch("--park: auto oder aussen") }

        let monitore = Anordnung.messen()
        guard !monitore.isEmpty else { abbruch("Bildschirme nicht messbar", code: 1) }
        let wahl = wahlen.enumerated().map { index, name in
            Teilwahl(uuid: suche(name, in: monitore).uuid, form: teilungen[teilungen.count == 1 ? 0 : index].form, stufe: stufe)
        }

        let gesamt: Gesamtaufteilung
        do {
            gesamt = try berechneGesamtaufteilung(monitore: monitore, wahl: wahl, park: park)
        } catch {
            abbruch("Aufteilung nicht möglich: \(error)", code: 1)
        }

        var millimeter: [UInt32: CGSize] = [:]
        for teil in gesamt.teile {
            let mm = CGDisplayScreenSize(teil.monitor.id)
            millimeter[teil.monitor.id] = mm
            if !(mm.width > 0 && mm.height > 0) {
                meldeFehler("Hinweis: CGDisplayScreenSize liefert keine Größe — ersatzweise 0,2646 mm je Pixel")
            }
        }
        var plan = halterplan(gesamt, millimeter: millimeter)
        plan.fristBereit = fristBereit ?? Startfristen.bereit(bereiche: plan.neu.count, nebenmonitore: plan.nebenmonitore)
        plan.fristBehalten = Startfristen.behalten(bereiche: plan.neu.count)

        for teil in gesamt.teile {
            meldeFehler("Plan: Monitor ID \(teil.monitor.id) \(rahmenText(teil.monitor.rahmen)) Faktor \(teil.monitor.faktor)"
                        + "\(teil.monitor.istHaupt ? " HAUPT" : "") · \(teil.form.protokollWert) · Stufe \(stufe.rawValue) · Park \(park.rawValue)")
            for bereich in teil.bereiche {
                meldeFehler("  Bereich \(bereich.nummer): \(rahmenText(bereich.rahmen)) · \(Int(bereich.pixel.width))×\(Int(bereich.pixel.height)) Px"
                            + "\(gesamt.hauptBereich == bereich.nummer ? " · wird Hauptbildschirm" : "")")
            }
            meldeFehler("  geparkt: ID \(teil.monitor.id) → \(rahmenText(teil.parkRahmen))")
        }
        for nachbar in gesamt.ungeteilte {
            meldeFehler("  bestehend: ID \(nachbar.id) \(rahmenText(nachbar.vorher)) → Ursprung \(punktText(nachbar.ursprung))")
        }
        if let pfad = optionen.werte["--lagen"] {
            schreibeLagen(pfad, gesamt: gesamt, plan: plan, monitore: monitore, wahl: wahl, park: park)
        }
        ausgabe(jsonText(plan, huebsch: false))
        exit(0)
    }

    private static func suche(_ wahl: String, in monitore: [Monitor]) -> Monitor {
        switch wahl {
        case "eingebaut":
            guard let m = monitore.first(where: \.istEingebaut) else { abbruch("kein eingebauter Bildschirm aktiv", code: 1) }
            return m
        case "links", "rechts":
            let externe = monitore.filter { !$0.istEingebaut }
            guard !externe.isEmpty else { abbruch("kein externer Bildschirm aktiv", code: 1) }
            if externe.count == 1 { meldeFehler("Hinweis: nur ein externer Bildschirm — „\(wahl)“ ist ID \(externe[0].id)") }
            return wahl == "links"
                ? externe.min { ($0.rahmen.minX, $0.id) < ($1.rahmen.minX, $1.id) }!
                : externe.max { ($0.rahmen.maxX, $1.id) < ($1.rahmen.maxX, $0.id) }!
        default:
            guard let m = monitore.first(where: { $0.uuid.caseInsensitiveCompare(wahl) == .orderedSame }) else {
                abbruch("kein aktiver Bildschirm mit UUID \(wahl)", code: 1)
            }
            return m
        }
    }

    /// `--lagen`: `pfad` für „MacBook fehlt“; daneben mit allen Bildschirmen `-start` (zurück zur Startlage) und `-hin`
    /// (ein anderer Bereich wird Hauptbildschirm) für die Fahrten hin und zurück.
    private static func schreibeLagen(_ pfad: String, gesamt: Gesamtaufteilung, plan: Halterplan, monitore: [Monitor],
                                      wahl: [Teilwahl], park: Parkwahl) {
        guard let eingebaut = monitore.first(where: \.istEingebaut), !wahl.contains(where: { $0.uuid == eingebaut.uuid }) else {
            abbruch("--lagen braucht den eingebauten Bildschirm aktiv und ungeteilt", code: 1)
        }
        let rueckweg = plan.rueckweg ?? []
        let stamm = (pfad as NSString).deletingPathExtension
        let andererBereich = gesamt.teile.flatMap(\.bereiche).map(\.nummer).first { $0 != gesamt.hauptBereich } ?? 1
        do {
            let fehlt = try Lagedatei.ohne(eingebaut.id, monitore: monitore, wahl: wahl, park: park, rueckweg: rueckweg)
            let dateien = [
                (pfad, fehlt),
                (stamm + "-start.json", Lagedatei.ueberall(gesamt, rueckweg: rueckweg)),
                (stamm + "-hin.json", Lagedatei.ueberall(gesamt.mitHauptbereich(andererBereich), rueckweg: rueckweg)),
            ]
            for (ziel, datei) in dateien {
                try jsonText(datei, huebsch: true).write(toFile: ziel, atomically: true, encoding: .utf8)
                meldeFehler("Lage-Datei: \(ziel) (\(datei.lagen.count) Lagen)")
            }
        } catch {
            abbruch("Lage-Dateien nicht erzeugt: \(error)", code: 1)
        }
    }

    /// `plane --frei BxH@f --anzahl n`: n Bereiche nebeneinander direkt über dem Hauptbildschirm (nur M0).
    private static func frei(_ optionen: Optionen, fristBereit: Double?) -> Never {
        guard let groesse = leseGroesse(optionen.werte["--frei"]!) else { abbruch("--frei: Form BxH@f, f = 1 oder 2") }
        guard let anzahl = optionen.werte["--anzahl"].flatMap({ Int($0) }), (1...16).contains(anzahl) else {
            abbruch("--anzahl: 1 bis 16")
        }
        let monitore = Anordnung.messen()
        guard !monitore.isEmpty else { abbruch("Bildschirme nicht messbar", code: 1) }
        guard let haupt = monitore.first(where: \.istHaupt) else { abbruch("kein Hauptbildschirm gefunden", code: 1) }

        let punkte = groesse.punkte
        let pixel = CGSize(width: punkte.width * CGFloat(groesse.faktor), height: punkte.height * CGFloat(groesse.faktor))
        let neu = (1...anzahl).map { nummer in
            Halterplan.Neu(
                nummer: nummer, punkte: punkte, pixel: pixel, faktor: groesse.faktor, bildrate: 60,
                millimeter: CGSize(width: pixel.width * 0.2646, height: pixel.height * 0.2646),
                ursprung: CGPoint(x: haupt.rahmen.minX + CGFloat(nummer - 1) * punkte.width, y: haupt.rahmen.minY - punkte.height))
        }
        // Darf keinen vorhandenen Bildschirm überdecken — sonst schöbe macOS die Lage um.
        for eintrag in neu {
            let rahmen = CGRect(origin: eintrag.ursprung, size: eintrag.punkte)
            for m in monitore where !rahmen.intersection(m.rahmen).isEmpty {
                abbruch("Bereich \(eintrag.nummer) \(rahmenText(rahmen)) überdeckt Bildschirm ID \(m.id) \(rahmenText(m.rahmen))", code: 1)
            }
        }
        let bestehende = monitore.map { m in
            Halterplan.Lage(id: m.id, ursprung: m.istHaupt ? .zero : m.rahmen.origin, groesse: m.rahmen.size)
        }
        var plan = Halterplan(neu: neu, bestehende: bestehende, rueckweg: bestehende)
        plan.fristBehalten = Startfristen.behalten(bereiche: plan.neu.count)
        plan.fristBereit = fristBereit ?? Startfristen.bereit(bereiche: plan.neu.count, nebenmonitore: plan.nebenmonitore)

        meldeFehler("Plan (frei): \(anzahl) Bereiche je \(Int(punkte.width))×\(Int(punkte.height)) Pt / "
                    + "\(Int(pixel.width))×\(Int(pixel.height)) Px über dem Hauptbildschirm ID \(haupt.id) · Frist bereit \(sek(plan.fristBereit))")
        for eintrag in neu {
            meldeFehler("  Bereich \(eintrag.nummer): \(rahmenText(CGRect(origin: eintrag.ursprung, size: eintrag.punkte)))")
        }
        for lage in bestehende { meldeFehler("  bestehend: ID \(lage.id) bleibt bei \(punktText(lage.ursprung))") }
        ausgabe(jsonText(plan, huebsch: false))
        exit(0)
    }
}
