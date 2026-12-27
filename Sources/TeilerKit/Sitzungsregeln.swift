// Sitzungsregeln.swift — reine Regeln der Sitzung auf Teilform (plaene/ausbau-freie-aufteilung.md, Teile R und S):
// welcher Monitor beim „Teilen“ startet, ob ein Speicherplatz startbar ist, die Übernahme der alten Einstellung und eine
// kurze Beschreibung der Form fürs Protokoll. Die App-Schicht (Sitzung.swift) ruft sie; hier sind sie testbar.

import Foundation

extension Teilform {
    /// Kurzform fürs Protokoll, je Spalte links → rechts: glatt „6/2“ (Zwölftel/Bereiche), sonst „7441/5000+7000“ (Breite/Höhen).
    public var kurz: String {
        spalten.map { s in
            s.zwoelftel.map { "\($0)/\(s.bereiche)" } ?? "\(s.breite)/" + s.hoehen.map(String.init).joined(separator: "+")
        }.joined(separator: ",")
    }

    /// Protokolltext: der Name der Vorlage wie bisher (z. B. „vier“), sonst „Form 6/1,6/2“.
    public var beschreibung: String { Teilung(form: self).map { "\($0)" } ?? "Form \(kurz)" }

    /// Für Protokollzeilen, die bisher den Rohwert der Teilung nannten („Teilung 4“): bei Vorlagen unverändert, sonst „Form …“.
    public var protokollWert: String { Teilung(form: self).map { "Teilung \($0.rawValue)" } ?? "Form \(kurz)" }
}

/// Was „Teilen“ startet (Abschnitt 1: höchstens EIN geteilter Monitor).
public enum Startwahl: Equatable, Sendable {
    case keiner                                   // kein angeschlossener Monitor hat eine Form → nichts tun
    case einer(uuid: String, form: Teilform)
    case mehrere                                  // mehr als ein Monitor mit Form (Abschnitt 1 kann das nicht)
    case zuVieleBereiche                          // zusammen mehr als `Teilform.hoechstensGesamt`

    /// Nur Monitore der Liste zählen (gemerkte Formen für nicht angeschlossene Monitore bleiben stehen, starten aber nicht);
    /// ungültige Formen zählen nicht.
    public static func waehle(formen: [String: Teilform], monitore: [Monitor]) -> Startwahl {
        let online = Set(monitore.map(\.uuid))
        let geteilt = formen.filter { online.contains($0.key) && $0.value.istGueltig }.sorted { $0.key < $1.key }
        guard let erster = geteilt.first else { return .keiner }
        if geteilt.reduce(0, { $0 + $1.value.anzahl }) > Teilform.hoechstensGesamt { return .zuVieleBereiche }
        if geteilt.count > 1 { return .mehrere }
        return .einer(uuid: erster.key, form: erster.value)
    }
}

/// Was „Teilen“ startet, wenn mehrere Monitore zugleich geteilt werden dürfen (Teil B).
public enum Gesamtstart: Equatable, Sendable {
    case keiner                                   // kein angeschlossener Monitor hat eine Form → nichts tun
    case teile([Teilwahl])                        // sortiert nach alter Lage (links → rechts, oben → unten, dann uuid)
    case zuVieleBereiche                          // zusammen mehr als `Teilform.hoechstensGesamt`

    /// Wie `Startwahl.waehle`: nur Monitore der Liste, nur gültige Formen; fehlende Stufe → `.wieHeute`.
    public static func waehle(formen: [String: Teilform], stufen: [String: Stufe], monitore: [Monitor]) -> Gesamtstart {
        let online = Set(monitore.map(\.uuid))
        let geteilt = formen.filter { online.contains($0.key) && $0.value.istGueltig }
        guard !geteilt.isEmpty else { return .keiner }
        if geteilt.reduce(0, { $0 + $1.value.anzahl }) > Teilform.hoechstensGesamt { return .zuVieleBereiche }
        let wahl = geteilt.map { Teilwahl(uuid: $0.key, form: $0.value, stufe: stufen[$0.key] ?? .wieHeute) }
        return .teile(nachLage(wahl, monitore: monitore))
    }
}

/// Sortiert nach alter Lage: `rahmen.minX`, dann `minY`, dann uuid (Monitor nicht in der Liste: ganz hinten, nach uuid).
fileprivate func nachLage(_ wahl: [Teilwahl], monitore: [Monitor]) -> [Teilwahl] {
    func lage(_ w: Teilwahl) -> (CGFloat, CGFloat) {
        guard let r = monitore.first(where: { $0.uuid == w.uuid })?.rahmen else { return (.infinity, .infinity) }
        return (r.minX, r.minY)
    }
    return wahl.sorted { l, r in
        let (a, b) = (lage(l), lage(r))
        return a != b ? a < b : l.uuid < r.uuid
    }
}

/// Warum ein Speicherplatz nicht startet.
public enum Platzfehler: Equatable, Sendable {
    case ungueltigeForm                           // eine gespeicherte Form ist ungültig (kaputter Speicher)
    case monitorFehlt                             // ein Monitor des Platzes ist nicht (mehr) da
    case mehrereGeteilt                           // mehr als ein Monitor mit Form, die Sitzung kann nur einen
    case zuVieleBereiche                          // zusammen mehr als `Teilform.hoechstensGesamt`
    case aufteilung(Aufteilungsfehler)            // die Rechnung sagt nein (vorhandener Fehlertext)
}

/// Prüft einen Speicherplatz gegen die Monitorliste (während einer Teilung: die Liste von vor der Teilung), bevor eine laufende
/// Teilung beendet wird. `pruefe` ist die Rechnung der Sitzung (nil = möglich). Ein Platz ganz ohne Form ist gültig (alles
/// ungeteilt). Reihenfolge: Formen gültig → Monitore da → Anzahl → Rechnung je geteiltem Monitor (links → rechts).
public func pruefePlatz(_ platz: Platz, monitore: [Monitor], mehrereMonitore: Bool,
                        pruefe: (Teilform, Stufe, Monitor) -> Aufteilungsfehler?) -> Platzfehler? {
    let geteilt = platz.monitore.filter { $0.form != nil }
    guard geteilt.allSatisfy({ $0.form?.istGueltig == true }) else { return .ungueltigeForm }
    var zuordnung: [(eintrag: Platz.Eintrag, monitor: Monitor)] = []
    for e in platz.monitore {
        guard let m = monitore.first(where: { $0.uuid == e.uuid }) else { return .monitorFehlt }
        zuordnung.append((e, m))
    }
    if geteilt.reduce(0, { $0 + ($1.form?.anzahl ?? 0) }) > Teilform.hoechstensGesamt { return .zuVieleBereiche }
    if !mehrereMonitore, geteilt.count > 1 { return .mehrereGeteilt }
    for z in zuordnung.sorted(by: { ($0.monitor.rahmen.minX, $0.monitor.rahmen.minY) < ($1.monitor.rahmen.minX, $1.monitor.rahmen.minY) }) {
        guard let f = z.eintrag.form else { continue }
        if let fehler = pruefe(f, z.eintrag.stufe, z.monitor) { return .aufteilung(fehler) }
    }
    return nil
}

/// Teil B: wie oben, aber mehrere geteilte Monitore sind erlaubt (kein `.mehrereGeteilt`) und statt der Rechnung je Monitor
/// prüft am Schluss EINE Gesamtrechnung `gesamt` alle geteilten Einträge zusammen (als `Teilwahl`, sortiert nach alter Lage
/// wie `Gesamtstart`). Reihenfolge: Formen gültig → Monitore da → Anzahl → (nur wenn ein Monitor eine Form hat) Gesamtrechnung.
public func pruefePlatz(_ platz: Platz, monitore: [Monitor],
                        gesamt: ([Teilwahl]) -> Aufteilungsfehler?) -> Platzfehler? {
    let geteilt = platz.monitore.filter { $0.form != nil }
    guard geteilt.allSatisfy({ $0.form?.istGueltig == true }) else { return .ungueltigeForm }
    guard platz.monitore.allSatisfy({ e in monitore.contains { $0.uuid == e.uuid } }) else { return .monitorFehlt }
    if geteilt.reduce(0, { $0 + ($1.form?.anzahl ?? 0) }) > Teilform.hoechstensGesamt { return .zuVieleBereiche }
    guard !geteilt.isEmpty else { return nil }
    let wahl = nachLage(geteilt.compactMap { e in e.form.map { Teilwahl(uuid: e.uuid, form: $0, stufe: e.stufe) } },
                        monitore: monitore)
    return gesamt(wahl).map { .aufteilung($0) }
}

/// Übernahme der Einstellung von vor dem Baukasten (Schlüssel `gewaehlteUUID`, `teilung`, `stufe`), solange die neuen
/// Schlüssel fehlen: der gewählte Monitor mit der gewählten Teilung als Form (unbekannter Rohwert → wie bisher „zwei“) und
/// Stufe. Ohne gewählten Monitor: nichts.
public enum Einstellungsuebernahme {
    public static func formen(uuid: String?, teilungRoh: Int) -> [String: Teilform] {
        guard let uuid, !uuid.isEmpty else { return [:] }
        return [uuid: (Teilung(rawValue: teilungRoh) ?? .zwei).form]
    }
    public static func stufen(uuid: String?, stufeRoh: Int?) -> [String: Stufe] {
        guard let uuid, !uuid.isEmpty, let s = stufeRoh.flatMap(Stufe.init(rawValue:)) else { return [:] }
        return [uuid: s]
    }
}

/// Fristen des Starts nach Zahl der Bereiche (Nachbesserung FS). Gemessen 10.12.2026 am Halter: Anlegen 4 Bereiche 2,7 s,
/// 8 Bereiche 6,2 s, 12 Bereiche 9,9 s; „bereit nach“ bei 4 Bereichen bis 3,9 s. Bis 4 Bereiche sind die Fristen des Starts fest.
/// Ab 5 Bereichen legt der Halter die Bereiche einzeln mit Pause an (Teil Z1, Pause 0,5 s seit Z4); die Pausen stehen in `bereit`.
public enum Startfristen {
    /// Ab so vielen Bereichen werden die gedachten Bildschirme einzeln mit Pause angelegt (bei 2 und 4 nie ein Stocken
    /// gemessen; bei 12 auf einmal ~3 s Standbild am MacBook-Bildschirm). EINE Quelle für App, Halter und `plane`.
    public static let einzelnAb = 5
    /// Ab so vielen Bereichen gibt der Halter sie beim Abbau einzeln frei. Bildstillstand ≥ 2 s ohne Einzelabbau: 2 Bereiche
    /// 0 von 38, 3 Bereiche 2 von 14, 4 Bereiche 10 von 25 (recherche/auf-und-abbau).
    public static let einzelnAbbauAb = 3
    /// Aufbau: Pause in Sekunden vor jedem Bereich außer dem ersten: 0,5 ab `einzelnAb` Bereichen, sonst 0. Messung 10.12.2026
    /// abends (Messbank, 9 Bereiche): Aufbau mit 0,5 s Pause 9,9 s ohne Stillstand (mit 1,0 s: 13,8 s, ebenfalls ohne).
    public static func aufbauPause(bereiche n: Int) -> Double { n >= einzelnAb ? 0.5 : 0 }
    /// Abbau (Staffel): Pause zwischen zwei Bereichen, 1,0 ab `einzelnAbbauAb` Bereichen, sonst 0. Messung 10.12.2026 abends
    /// (9 Bereiche): Abbau mit 0,5 s Pause 9,1 s mit 1 s Stillstand, mit 1,0 s 12,0 s ohne Stillstand (macOS braucht ~0,4 s je Bereich).
    public static func abbauPause(bereiche n: Int) -> Double { n >= einzelnAbbauAb ? 1.0 : 0 }
    /// Halter: Gesamtzeit bis „bereit“ — bisher `max(10, 4 + 1,5 × n)` (12 Bereiche → 22 s, gemessen 9,9 s), dazu die
    /// Pausen des einzelnen Aufbaus, nur ZWISCHEN den Bereichen: (n − 1) × Pause. 4 → 10 · 5 → 13,5 · 8 → 19,5 · 9 → 21,5 · 12 → 27,5.
    /// `nebenmonitore` = geteilte Monitore, die nicht Hauptbildschirm sind; nil = Plan ohne Zuordnung (kein Umzug). Mit
    /// Zuordnung dazu: 1 s Schreibtische lesen + 2 s je möglicher Verschiebung (2 je Nebenmonitor + 1).
    public static func bereit(bereiche n: Int, nebenmonitore: Int? = nil) -> Double {
        max(10, 4 + 1.5 * Double(n)) + Double(max(0, n - 1)) * aufbauPause(bereiche: n)
            + (nebenmonitore.map { 1 + 2 * Double(2 * $0 + 1) } ?? 0)
    }
    /// So lange wartet der Halter höchstens je Bereich, bis er aus der Liste der aktiven Bildschirme verschwunden ist
    /// (gemessen 10.12.2026: meist 0,4 s, bei 12 Bereichen bis 2,5 s).
    public static let abbauWartenHoechstens = 3.0
    /// Halter-Alarm für Melden, Umstellen und Prüfen vor dem Entfernen. Länger als der gemessene Hänger, wenn die Bildschirme genau
    /// dann einschlafen (10 s, 09.12.2026), samt Umhängen der Vollbilder davor und danach — sonst fielen die Bereiche hart weg.
    /// Mit diesem Hänger gerechnet 11,3 s bis zum Setzen, dazu bis 2,7 s Prüfen, Tausch und Netz. Die App wartet 2 s länger.
    public static let umstellenBeimAbbau = 15.0
    /// So lange wartet die App auf das Halter-Ende, bevor sie ihn hart beendet.
    public static func abbauWartenApp(bereiche n: Int) -> Double { umstellenBeimAbbau + 2 + abbauStaffel(bereiche: n) }
    /// Halter-Alarm für das Entfernen, bei jeder Bereichszahl: n × 3 s Warten + n × 1 s (Pausen und Schlussruhe) + 2 s Rand.
    /// 2 → 10 · 4 → 18 · 7 → 30 · 12 → 50.
    public static func abbauStaffel(bereiche n: Int) -> Double { Double(n) * (abbauWartenHoechstens + 1) + 2 }
    /// App: bis AppKit (NSScreen) alle Bereiche kennt — bisher fest 2 s (12 Bereiche → 6 s). Nicht gemessen; gestaffelt,
    /// weil macOS die neuen Bildschirme nacheinander einträgt und ein Überschreiten den Start abbricht.
    public static func sichtbar(bereiche n: Int) -> Double { max(2, 0.5 * Double(n)) }
    /// App: ab „bereit“ bis zur Rückfrage — 12 s, ab 5 Bereichen
    /// 8 + n (12 → 20 s). Enthält `sichtbar`, das Starten der Aufnahme je Bereich und bis zu 3 s Fenster verteilen.
    public static func nachBereit(bereiche n: Int) -> Double { max(12, 8 + Double(n)) }
    /// Halter: ab „bereit“ bis „behalten“ — Rückhalt hinter App-Start und 15 s Rückfrage, Abstand 7 s (12 + 15 + 7 = 34). Hängt oder
    /// endet die App, endet der Halter viel früher (Puls, geschlossene Eingabe).
    public static func behalten(bereiche n: Int) -> Double { nachBereit(bereiche: n) + 22 }
    /// Teil Z3b — App, Prüfung „Ausgangslage“ nach dem Halter-Ende: so lange darf es dauern, bis die Anordnung wie vorher ist
    /// (bisher fest 3 s). Gemessen 10.12.2026: Das Prozess-Ende entfernt die gedachten Bildschirme etwa einen je Sekunde — nach 3 s
    /// waren bei 6 bzw. 9 Bereichen noch 2 bzw. 6 da (Fehlalarm „nicht ganz wie vorher“). n + 3: 2 → 5 · 6 → 9 · 9 → 12 · 12 → 15.
    /// Die Prüfung endet, sobald die Lage stimmt; länger dauert sie nur bei echter Abweichung oder ohne aktiven Bildschirm.
    public static func ausgangslage(bereiche n: Int) -> Double { Double(max(0, n)) + 3 }
}

extension Platz {
    /// Das Monitorset, für das der Platz gespeichert wurde (seine Monitore).
    public var monitorset: Monitorset { Monitorset(uuids: monitore.map(\.uuid)) }
}

/// Der erste Platz, dessen geteilte Monitore genau der laufenden Teilung entsprechen (genau ein geteilter Monitor, gleiche
/// UUID, Form und Stufe). Ungeteilte Monitore zählen nicht. Kein solcher Platz: nil.
public func laufenderPlatz(_ plaetze: [Platz?], uuid: String, form: Teilform, stufe: Stufe) -> Int? {
    plaetze.firstIndex { p in
        guard let geteilt = p?.monitore.filter({ $0.form != nil }), geteilt.count == 1 else { return false }
        return geteilt[0].uuid == uuid && geteilt[0].form == form && geteilt[0].stufe == stufe
    }
}

/// Teil B: der erste Platz, dessen geteilte Einträge (Form ≠ nil) als Menge genau der laufenden Wahl entsprechen (uuid, Form
/// und Stufe gleich). Ungeteilte Einträge zählen nicht. Leere Wahl oder kein solcher Platz: nil.
public func laufenderPlatz(_ plaetze: [Platz?], wahl: [Teilwahl]) -> Int? {
    guard !wahl.isEmpty else { return nil }
    let ziel = Set(wahl)
    return plaetze.firstIndex { p in
        guard let p else { return false }
        return Set(p.monitore.compactMap { e in e.form.map { Teilwahl(uuid: e.uuid, form: $0, stufe: e.stufe) } }) == ziel
    }
}
