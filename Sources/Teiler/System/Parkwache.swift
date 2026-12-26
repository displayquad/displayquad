// Parkwache.swift — Plan „Fenster“ F1 (plaene/fenster.md): Park-Wächter. Ab Schritt 8 bis zum Ende-Beginn einmal je
// Sekunde die sichtbaren Fenster lesen (Fensterliste); liegen Fenster normaler Apps (Ebene 0) mit ihrem Mittelpunkt auf
// einem Parkplatz, stellt der Fensterwächter sie in einem Auftrag in ihre Bereiche (`Abbildung.fensterAusPark`, eingepasst
// in die Nutzfläche des Bereichs). Läuft nie auf dem Hauptthread und ruft ihn nie; alle Werte kommen beim Start als Wert
// herein. Höchstens ein Durchlauf gleichzeitig, das Holen darin höchstens 3 s: Zwei Aufrufe an einem unbeweglichen Fenster
// dauern 2,1 s (plaene/ohne-warnseite.md, Baustein P).
// Plan „Fensterbuch“ B1: Aus DERSELBEN Fensterliste entsteht je Durchlauf das Foto fürs Fensterbuch (Fenster mit Mittelpunkt
// in einem Bereich → Kachelpunkt, Größe, Vollbild); alle 60 s fallen geschlossene Fenster aus dem Buch (`.optionAll`).
// Nachtrag §7: Fenster unter 100 pt Höhe (Titelleisten-Streifen) kommen nicht ins Foto (A2); solange die Fensterübersicht
// offen ist und 2 s danach fällt das Foto ganz weg (A1). Das Holen vom Parkplatz bleibt davon unberührt.
// Plan „Fensterbuch Teil 2“: L — jeder Durchlauf prüft direkt nach dem Lesen der Liste die Bildschirmlage (wie Schritt 7);
// weicht sie ab, entfallen Foto und Holen. R17 — bereichsgroße Fenster abseits der Bereiche (Wisch-Bewegung) nicht ins Foto.
// M — Fenster auf ungeteilten Bildschirmen kommen als „außen“ ins Foto; Fenster, die laut Buch auf einen fehlenden Monitor
// gehören (Deckel zu, Kabel ab), nicht. P — Holen vom Parkplatz zuerst an den Platz laut Buch.

import AppKit
import CoreGraphics
import Foundation
import TeilerKit
import TeilerSystem

/// Schalter „Wache darf“ (F1) — threadsicher, je Lauf. Startwert an.
final class Wachschalter: @unchecked Sendable {
    private let sperre = NSLock()
    private var wert = true

    var darf: Bool {
        sperre.lock()
        defer { sperre.unlock() }
        return wert
    }

    func setze(_ an: Bool) {
        sperre.lock()
        wert = an
        sperre.unlock()
    }
}

final class Parkwache: @unchecked Sendable {
    /// Ein geteilter Monitor: sein Parkplatz (geplant), seine Rechnung, die Nutzflächen seiner Bereiche (Nummer → Rahmen),
    /// seine Monitor-UUID und die (geplanten) Bereichsrahmen (Nummer → Rahmen) — für das Foto (B1) und das Buch-Ziel (Teil 2 P).
    struct Teil: Sendable {
        let park: CGRect
        let abbildung: Abbildung
        let nutzflaechen: [Int: CGRect]
        let monitor: String
        let bereiche: [Int: CGRect]
    }

    /// Teil 2 M: ein beim Start gemessener Bildschirm, der nicht zur Teilung gehört (Rahmen aus `pruefwerte.erwartet`).
    struct Ungeteilt: Sendable {
        let uuid: String
        let id: CGDirectDisplayID
    }

    /// Teil 2 L: dieselben Werte wie Schritt 7 der Sitzung (`Anordnung.abweichungen`).
    typealias Pruefwerte = (erwartet: [CGDirectDisplayID: CGRect], alleIDs: Set<CGDirectDisplayID>, hauptID: CGDirectDisplayID)

    private let sitzung: Int
    private let teile: [Teil]
    private let fw: Fensterwaechter
    private let schalter: Wachschalter
    private let buch: Fensterbuch
    private let pruefwerte: Pruefwerte
    private let ungeteilte: [Ungeteilt]
    private let vollbildAufPark: @Sendable (String) -> Void   // App-Name; höchstens einmal je Fenster
    private let warteschlange = DispatchQueue(label: "Teiler.Parkwache", qos: .utility)
    private let sperre = NSLock()
    private var takt: DispatchSourceTimer?
    private var laeuft = false                 // ein Durchlauf ist unterwegs
    private var gestoppt = false
    // Fensternummern; nur im Durchlauf (davon läuft höchstens einer):
    private var versuche: [Int: Int] = [:]     // so oft hintereinander geholt und danach immer noch auf dem Park
    private var ruhend = Set<Int>()            // dreimal vergeblich oder ohne Ziel: für den Rest des Laufs kein Holen
    private var vollbildGemeldet = Set<Int>()
    private var fotoAusgesetztBis: TimeInterval?   // §7 A1: Fensterübersicht gesehen → kein Foto bis zu dieser Zeit (nil = an)
    private var lageAbweichend = false             // Teil 2 L: letzter Durchlauf sah eine abweichende Bildschirmlage
    private var letzteBereinigung = ProcessInfo.processInfo.systemUptime   // nur auf `warteschlange` (B1, alle 60 s)

    init(sitzung: Int, teile: [Teil], fensterwaechter: Fensterwaechter, schalter: Wachschalter, buch: Fensterbuch,
         pruefwerte: Pruefwerte, ungeteilte: [Ungeteilt], vollbildAufPark: @escaping @Sendable (String) -> Void) {
        self.sitzung = sitzung
        self.teile = teile
        self.fw = fensterwaechter
        self.schalter = schalter
        self.buch = buch
        self.pruefwerte = pruefwerte
        self.ungeteilte = ungeteilte
        self.vollbildAufPark = vollbildAufPark
    }

    func starte() {
        let t = DispatchSource.makeTimerSource(queue: warteschlange)
        t.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(50))
        t.setEventHandler { [weak self] in self?.tick() }
        sperre.lock()
        takt = t
        sperre.unlock()
        t.resume()
    }

    /// Takt abbrechen; ein laufender Durchlauf endet am Schalter (der ist dann schon aus).
    func stoppe() {
        sperre.lock()
        gestoppt = true
        let t = takt
        takt = nil
        sperre.unlock()
        t?.cancel()
    }

    private func tick() {
        sperre.lock()
        guard !gestoppt, !laeuft else { sperre.unlock(); return }   // läuft noch einer → Takt überspringen
        laeuft = true
        sperre.unlock()
        bereinigeAlle60s()
        Task.detached { [self] in
            await self.durchlauf()
            self.durchlaufFertig()
        }
    }

    private func durchlaufFertig() {
        sperre.lock()
        laeuft = false
        sperre.unlock()
    }

    private func zeile(_ text: String) { Protokoll.schreibe("Sitzung \(sitzung): Park-Wächter: \(text)") }

    private func durchlauf() async {
        guard schalter.darf else { return }
        guard let liste = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return }
        let listenZeit = ProcessInfo.processInfo.systemUptime   // B1: Zeitstempel des Fotos = direkt nach dem Lesen
        guard lageRichtig() else { return }                     // Teil 2 L: Bildschirme nicht an ihrem Platz → weder Foto noch Holen
        let eigene = Int(ProcessInfo.processInfo.processIdentifier)
        let vollbild = Vollbildfrage()
        if !fotoAusgesetzt(offen: Fensteruebersicht.offen(liste), zeit: listenZeit) {   // §7 A1: nur das Foto, Holen läuft
            foto(liste, zeit: listenZeit, eigene: eigene, vollbild: vollbild)
        }
        await holeVomPark(liste, vollbild: vollbild)
    }

    /// Schreibtische der Fenster: erst gelesen, wenn eine Regel sie braucht, dann einmal je Durchlauf.
    private final class Vollbildfrage {
        private(set) lazy var orte = Schreibtischliste.lies().map(Schreibtische.fensterorte)   // nil = nicht feststellbar
    }

    /// Alle sichtbaren Fenster normaler Apps auf einem Parkplatz (auch niedrige) in EINEM Auftrag an ihren Platz laut Buch, sonst in
    /// den passenden Bereich. Zeigt ein Parkplatz ein Vollbild, bleibt dort alles, wie es ist; gemeldet wird es einmal je Fenster.
    private func holeVomPark(_ liste: [[String: Any]], vollbild: Vollbildfrage) async {
        typealias Parkfenster = (nummer: Int, pid: pid_t, app: String, rahmen: CGRect)
        var ziele: [Fensterwaechter.Buchziel] = [], texte: [String] = [], aufPark = Set<Int>()
        for teil in teile {
            let fenster = liste.compactMap { e -> Parkfenster? in
                guard (e[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                      let pid = (e[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                      let nummer = (e[kCGWindowNumber as String] as? NSNumber)?.intValue,
                      let grenzen = e[kCGWindowBounds as String] as? NSDictionary,
                      let rahmen = CGRect(dictionaryRepresentation: grenzen as CFDictionary),
                      teil.park.contains(CGPoint(x: rahmen.midX, y: rahmen.midY)), Fensterwaechter.istNormaleApp(pid) else { return nil }
                return (nummer, pid, Fensterwaechter.appName(e), rahmen)
            }
            aufPark.formUnion(fenster.map(\.nummer))
            guard fenster.contains(where: { !ruhend.contains($0.nummer) }) else { continue }
            // Ein sichtbares Vollbild heißt: Der Parkplatz zeigt dessen Schreibtisch, auch niedrige Fenster dort gehören dazu.
            let imVollbild = fenster.filter { f in vollbild.orte.map { $0[f.nummer]?.vollbild == true } ?? (f.rahmen == teil.park) }
            guard imVollbild.isEmpty else {
                for f in imVollbild where schalter.darf && vollbildGemeldet.insert(f.nummer).inserted {
                    zeile("\(f.app)#\(f.nummer) liegt im Vollbild auf dem Parkplatz — bleibt")
                    vollbildAufPark(f.app)
                }
                continue
            }
            for f in fenster where !ruhend.contains(f.nummer) {
                guard versuche[f.nummer, default: 0] < 3 else {
                    ruhend.insert(f.nummer)
                    zeile("\(f.app)#\(f.nummer) dreimal vergeblich geholt — bleibt auf dem Parkplatz")
                    continue
                }
                let laut = buchZiel(nummer: f.nummer, pid: Int(f.pid))      // Teil 2 P: zuerst der Platz laut Buch
                guard let (bereich, ziel) = laut ?? parkZiel(f.rahmen, in: teil) else {
                    ruhend.insert(f.nummer)
                    zeile("\(f.app)#\(f.nummer) nicht holbar (kein Ziel)")
                    continue
                }
                ziele.append(Fensterwaechter.Buchziel(nummer: f.nummer, pid: f.pid, app: f.app, ziel: ziel))
                texte.append("\(f.app)#\(f.nummer) von \(Self.text(f.rahmen)) in Bereich \(bereich)" + (laut != nil ? " (laut Buch)" : ""))
            }
        }
        versuche = versuche.filter { aufPark.contains($0.key) }   // nicht mehr auf dem Park = geholt: Zählung von vorn
        guard !ziele.isEmpty, schalter.darf else { return }
        let bilanz = await fw.ordne(ziele, darf: { [schalter] in schalter.darf }, bis: ProcessInfo.processInfo.systemUptime + 3)
        guard schalter.darf else { return }   // Ende hat begonnen: keine Zeile mehr
        // Eine abgelaufene Frist sagt nichts über das Fenster, dann hing der Kurzbefehl.
        if bilanz.frist == 0 { for z in ziele { versuche[z.nummer, default: 0] += 1 } }
        zeile("holt \(texte.joined(separator: ", ")): \(bilanz.zeile)")
    }

    /// Der Bereich, der an der Stelle des Parkplatzes liegt, eingepasst in seine Nutzfläche.
    private func parkZiel(_ rahmen: CGRect, in teil: Teil) -> (bereich: Int, ziel: CGRect)? {
        guard let (n, r) = teil.abbildung.fensterAusPark(rahmen), let flaeche = teil.nutzflaechen[n] else { return nil }
        return (n, zielRahmen(fenster: r, nutzflaechen: [flaeche]))
    }

    /// B1 Foto: je Fenster (Ebene 0, nicht DisplayQuad) mit Mittelpunkt in einem Bereichsrahmen ein Wert fürs Buch.
    /// Vollbild: Merker des Buchs (je Nummer + Rahmen); fehlt er, entscheidet die Art des Schreibtischs, auf dem das Fenster liegt.
    /// Geschrieben wird unter der Sperre des Buchs mit „Wache darf“ (im Ruhen fällt das Foto weg).
    /// Teil 2: R17 (bereichsgroß, aber auf keinem Bereich → nicht ins Foto); M (Mittelpunkt auf einem ungeteilten Bildschirm
    /// → „außen“; ein Fenster, dessen Monitor in diesem Lauf fehlt → nicht ins Foto, wo immer es gerade liegt).
    private func foto(_ liste: [[String: Any]], zeit: TimeInterval, eigene: Int, vollbild frage: Vollbildfrage) {
        guard !buch.ruht else { return }   // spart die Arbeit; das Buch prüft beim Schreiben ohnehin selbst
        let bekannteMonitore = Set(teile.map(\.monitor)).union(ungeteilte.map(\.uuid))
        var fotos: [Buchfoto] = []
        for e in liste {
            guard (e[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let pid = (e[kCGWindowOwnerPID as String] as? NSNumber)?.intValue, pid != eigene,
                  let nummer = (e[kCGWindowNumber as String] as? NSNumber)?.intValue,
                  let grenzen = e[kCGWindowBounds as String] as? NSDictionary,
                  let rahmen = CGRect(dictionaryRepresentation: grenzen as CFDictionary),
                  rahmen.height >= 100 else { continue }   // §7 A2: Titelleisten-Streifen (gemessen 32–91 pt) nicht ins Foto
            guard !wischend(rahmen) else { continue }      // Teil 2 R17: Vollbild in Wisch-Bewegung
            // Sein Monitor fehlt, es liegt nur vorübergehend hier: Der alte Platz bleibt stehen, bis der Monitor wieder da ist.
            guard !buch.wartet(nummer: nummer, pid: Int32(pid), bekannte: bekannteMonitore) else { continue }
            let mitte = CGPoint(x: rahmen.midX, y: rahmen.midY)
            // Auf keinem Bildschirm (gemessen: ein Fenster neben allen): kein Foto, also auch jede Sekunde keine Frage nach dem Schreibtisch.
            guard pruefwerte.erwartet.values.contains(where: { $0.contains(mitte) }) else { continue }
            let app = e[kCGWindowOwnerName as String] as? String ?? "?"
            // Ohne Merker entscheidet die Art des Schreibtischs, nicht die Größe: Die Bildschirmfreigabe hält im Vollbild ihr
            // Seitenverhältnis und ist dann kleiner als der Bereich (24.12.: 774 statt 1 620 hoch).
            var vollbild = buch.vollbildWert(nummer: nummer, rahmen: nil) ?? false
            if let gemerkt = buch.vollbildWert(nummer: nummer, rahmen: rahmen) {
                vollbild = gemerkt
            } else if schalter.darf, let orte = frage.orte {   // Ende begonnen → nichts mehr merken
                let ort = orte[nummer]
                // Beim Wischen unterwegs: weder Foto noch Merker, der letzte Platz im Buch bleibt.
                if let ort, !Schreibtische.istDaheim(mitte: mitte, schirme: ort.schirme, rahmen: pruefwerte.erwartet) { continue }
                vollbild = ort?.vollbild == true
                buch.merkeVollbild(nummer: nummer, rahmen: rahmen, wert: vollbild)
            }
            guard let teil = teile.first(where: { t in t.bereiche.values.contains { $0.contains(mitte) } }) else {
                // Teil 2 M: Mittelpunkt auf einem ungeteilten Bildschirm → „außen“.
                if let u = ungeteilte.first(where: { pruefwerte.erwartet[$0.id]?.contains(mitte) == true }),
                   let schirm = pruefwerte.erwartet[u.id] {
                    fotos.append(Buchfoto(nummer: nummer, pid: Int32(pid), app: app,
                                          wert: .aussen(zeit: zeit, monitor: u.uuid, schirm: schirm, fenster: rahmen)))
                }
                continue
            }
            guard let (bereich, kachelpunkt) = teil.abbildung.buchpunkt(fenster: rahmen) else { continue }
            fotos.append(Buchfoto(nummer: nummer, pid: Int32(pid), app: app,
                                  wert: Buchwert(zeit: zeit, monitor: teil.monitor, bereich: bereich, kachelpunkt: kachelpunkt,
                                                 groesse: rahmen.size, vollbild: vollbild)))
        }
        guard !fotos.isEmpty else { return }
        let schalter = self.schalter
        buch.schreibe(fotos, darf: { schalter.darf })
    }

    /// Teil 2 P: Ziel laut Buch für ein Fenster auf dem Parkplatz — gültiger Eintrag (auch im Ruhen) mit gleicher pid, nicht
    /// Vollbild, nicht „außen“, Monitor gehört zu einem Teil → wie `Sitzung.buchziel` (`zielInBereich` + Nutzfläche). Sonst nil.
    private func buchZiel(nummer: Int, pid: Int) -> (bereich: Int, ziel: CGRect)? {
        guard let e = buch.eintrag(nummer: nummer), e.pid == Int32(pid), !e.wert.vollbild, !e.wert.aussen,
              let t = teile.first(where: { $0.monitor == e.wert.monitor }),
              let (n, roh) = t.abbildung.zielInBereich(kachelpunkt: e.wert.kachelpunkt, groesse: e.wert.groesse),
              let rahmen = t.bereiche[n] else { return nil }
        return (n, zielRahmen(fenster: roh, nutzflaechen: [t.nutzflaechen[n] ?? rahmen]))
    }

    /// Teil 2 R17: so groß wie ein Bereich (±1), aber auf keinem Bereich (±1) → Vollbild in Wisch-Bewegung.
    private func wischend(_ rahmen: CGRect) -> Bool {
        let alle = teile.flatMap(\.bereiche.values)
        let bereichsgross = alle.contains {
            abs($0.width - rahmen.width) <= 1 && abs($0.height - rahmen.height) <= 1
        }
        return bereichsgross && !alle.contains { Self.gleich($0, rahmen, toleranz: 1) }
    }

    /// Teil 2 L: Bildschirmlage wie Schritt 7 der Sitzung (nur CG-Aufrufe, im Faden der Wache). Beim Wechsel eine Zeile.
    /// Rückgabe: Lage richtig (dann Foto und Holen).
    private func lageRichtig() -> Bool {
        let abweichend = !Anordnung.abweichungen(erwartet: pruefwerte.erwartet, pixel: [:], alleIDs: pruefwerte.alleIDs,
                                                 hauptID: pruefwerte.hauptID).isEmpty
        sperre.lock()
        let vorher = lageAbweichend
        lageAbweichend = abweichend
        sperre.unlock()
        if abweichend != vorher, schalter.darf {   // Ende begonnen (Abbau): keine Zeile
            zeile(abweichend ? "Bildschirme nicht an ihrem Platz — Foto und Holen ausgesetzt" : "Bildschirme wieder an ihrem Platz")
        }
        return !abweichend
    }

    /// B1: alle 60 s (auf `warteschlange`, nur wenn das Buch nicht ruht) Einträge geschlossener Fenster löschen.
    /// Liefert die Liste nichts oder eine leere Liste, fällt nichts weg (`behalteNur` übergeht die leere Menge).
    private func bereinigeAlle60s() {
        let jetzt = ProcessInfo.processInfo.systemUptime
        guard jetzt - letzteBereinigung >= 60 else { return }
        letzteBereinigung = jetzt
        guard !buch.ruht,
              let alle = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else { return }
        let nummern = Set(alle.compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.intValue })
        buch.behalteNur(nummern)
    }

    private static func gleich(_ a: CGRect, _ b: CGRect, toleranz t: CGFloat) -> Bool {
        abs(a.minX - b.minX) <= t && abs(a.minY - b.minY) <= t && abs(a.width - b.width) <= t && abs(a.height - b.height) <= t
    }

    /// §7 A1: Steht das Zeichen der Fensterübersicht in der Liste, ist das Foto bis `zeit + 2` ausgesetzt (jede weitere Liste
    /// mit Zeichen schiebt das Ende nach). Beim Wechsel genau eine Zeile. Rückgabe: ausgesetzt (dann kein Foto).
    private func fotoAusgesetzt(offen: Bool, zeit: TimeInterval) -> Bool {
        sperre.lock()
        let vorher = fotoAusgesetztBis != nil
        if offen {
            fotoAusgesetztBis = zeit + 2
        } else if let bis = fotoAusgesetztBis, zeit >= bis {
            fotoAusgesetztBis = nil
        }
        let jetzt = fotoAusgesetztBis != nil
        sperre.unlock()
        if jetzt != vorher { zeile(jetzt ? "Fensterübersicht offen — Foto ausgesetzt" : "Fensterübersicht zu — Foto wieder an") }
        return jetzt
    }

    private static func text(_ r: CGRect) -> String {
        "(\(Int(r.minX)), \(Int(r.minY)), \(Int(r.width))×\(Int(r.height)))"
    }
}
