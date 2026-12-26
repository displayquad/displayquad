// `teiler-halter treiber` — Testtreiber für die Proben M0, M1, M2 und die Halterprobe — Schritt 0b2. Ohne AppKit.
//
// Misst die Ausgangslage, startet `dienst` als EIGENEN Kind-Prozess (dasselbe Programm; der Treiber selbst hat Bildschirme
// schon abgefragt und dürfte deshalb nie selbst anlegen), schreibt den Plan, wartet auf „bereit“, schickt „behalten“ und je
// 0,5 s „puls“. Nach „bereit“ nimmt er zeilenweise Befehle von der eigenen Eingabe oder aus --befehle: `lage <Datei>` ·
// `leihen` · `pruefe` · `ende` · `warte <s>` · `taste` (wartet, bis es <Befehlsdatei>.weiter gibt). Ende der Eingabe oder
// der Datei = `ende`, außer ein Endweg ist als Angabe verlangt. <Befehlsdatei>.ende beendet von außen, <Befehlsdatei>.halt
// verhindert jedes Ende von selbst (Bild eingefroren).
// Niemand soll vor einem unsichtbaren Kennwortfeld oder Fenster sitzen: Scheitert das Leihen oder wird ohne Leihe gesperrt,
// während die Hauptrolle 4 s auf einem Bereich bleibt, gibt er alle Bereiche frei; liegt sie dort 90 s ohne Befehl, endet er.
// Ende = dem Halter die Eingabe schließen (er räumt selbst ab; `ende` oder --dauer), erst nach
// passivem Warten SIGTERM, dann SIGKILL; --kill-nach (ab „bereit“ gezählt) bleibt der ausdrückliche Hart-Fall.
// Danach prüft er, ob Rahmen, aktive ID-Menge und Hauptbildschirm wieder wie vorher sind — fehlt ein echter Bildschirm
// oder kam einer dazu: wie `restlage`.
// BESTANDEN nur, wenn (1) „bereit“ kam, (2) der angeforderte Endweg eintrat und (3) diese Lage erreicht ist.
// Gesamtfrist --gesamtfrist (Vorgabe 60 s, höchstens 1200 s); danach derselbe sanfte Weg.

import CoreGraphics
import Foundation
import TeilerKit
import TeilerSystem

enum Treiber {

    enum Endweg: Equatable, CustomStringConvertible {
        case signal(Int32)
        case meldung(Endgrund)
        case eingabeZu           // Eingabe geschlossen, Halter endet von selbst (ohne Meldung, ohne Signal)
        var description: String {
            switch self {
            case .signal(let s): return signalName(s)
            case .meldung(let g): return "Meldung ende(\(g))"
            case .eingabeZu: return "Eingabe geschlossen"
            }
        }
    }

    static func signalName(_ s: Int32) -> String {
        switch s {
        case SIGTERM: return "SIGTERM"
        case SIGKILL: return "SIGKILL"
        case SIGALRM: return "SIGALRM"
        case SIGINT: return "SIGINT"
        default: return "Signal \(s)"
        }
    }

    static let gesamtfristVorgabe = 60.0
    static let gesamtfristHoechstens = 1200.0
    static let pulsAbstand = 0.5

    static func laufen(_ argumente: [String]) -> Never {
        let optionen = leseOptionen(argumente, werte: ["--plan", "--dauer", "--kill-nach", "--gesamtfrist", "--befehle"],
                                    schalter: ["--ohne-puls", "--ohne-behalten", "--ohne-bildpruefung"])
        guard let pfad = optionen.werte["--plan"] else { abbruch("--plan fehlt\n\n\(gebrauch)") }
        var dauer: Double?
        var killNach: Double?
        var gesamtfrist = gesamtfristVorgabe
        if let text = optionen.werte["--gesamtfrist"] {
            guard let wert = leseSekunden(text, bis: gesamtfristHoechstens) else { abbruch("--gesamtfrist: Sekunden > 0 und ≤ 1200") }
            gesamtfrist = wert
        }
        if let text = optionen.werte["--dauer"] {
            guard let wert = leseSekunden(text, bis: gesamtfrist) else { abbruch("--dauer: Sekunden > 0 und ≤ Gesamtfrist") }
            dauer = wert
        }
        if let text = optionen.werte["--kill-nach"] {
            guard let wert = leseSekunden(text, bis: gesamtfrist) else { abbruch("--kill-nach: Sekunden > 0 und ≤ Gesamtfrist") }
            killNach = wert
        }
        guard dauer == nil || killNach == nil else { abbruch("--dauer und --kill-nach nicht zusammen") }
        let ohnePuls = optionen.schalter.contains("--ohne-puls")
        let ohneBehalten = optionen.schalter.contains("--ohne-behalten")
        let ohneBildpruefung = optionen.schalter.contains("--ohne-bildpruefung")

        guard let daten = FileManager.default.contents(atPath: pfad) else { abbruch("Plan nicht lesbar: \(pfad)") }
        let plan: Halterplan
        do {
            plan = try JSONDecoder().decode(Halterplan.self, from: daten)
        } catch {
            abbruch("Plan ist kein Halterplan: \(error)")
        }

        // Angeforderter Endweg = was zuerst eintreten soll (ab „bereit“ gezählt); ohne Angabe beendet die Eingabe (`ende`).
        var kandidaten: [(zeit: Double, weg: Endweg)] = []
        if let dauer { kandidaten.append((dauer, .eingabeZu)) }
        if let killNach { kandidaten.append((killNach, .signal(SIGKILL))) }
        if ohnePuls { kandidaten.append((plan.pulsGrenze, .meldung(.haenger))) }
        if ohneBehalten { kandidaten.append((plan.fristBehalten, .meldung(.nichtBestaetigt))) }
        kandidaten.sort { $0.zeit < $1.zeit }
        let erwartet = kandidaten.first ?? (zeit: gesamtfrist, weg: Endweg.eingabeZu)
        if kandidaten.count > 1 && kandidaten[1].zeit - erwartet.zeit < 1 {
            ausgabe("WARNUNG: \(kandidaten[1].weg) liegt weniger als 1 s nach \(erwartet.weg) — Wettlauf, Ergebnis unsicher")
        }
        if !kandidaten.isEmpty && plan.fristBereit + erwartet.zeit + 3 > gesamtfrist {
            ausgabe("WARNUNG: Frist bereit + Endweg + Rückweg überschreitet die Gesamtfrist von \(sek(gesamtfrist))")
        }

        var folge: [String]?
        if let datei = optionen.werte["--befehle"] {
            guard let text = try? String(contentsOfFile: datei, encoding: .utf8) else { abbruch("--befehle nicht lesbar: \(datei)") }
            folge = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }

        let lauf = Treiberlauf(plan: plan, dauer: dauer, killNach: killNach, gesamtfrist: gesamtfrist, ohnePuls: ohnePuls,
                               ohneBehalten: ohneBehalten, ohneBildpruefung: ohneBildpruefung,
                               erwartet: erwartet.weg, erwartetNach: erwartet.zeit)
        if let folge { lauf.ausDatei(folge, pfad: optionen.werte["--befehle"]!) }
        exit(lauf.fahren())
    }
}

final class Treiberlauf {
    let plan: Halterplan
    let dauer: Double?
    let killNach: Double?
    let gesamtfrist: Double
    let ohnePuls: Bool
    let ohneBehalten: Bool
    let ohneBildpruefung: Bool       // schaltet NUR die Prüfung „während“ ab; „danach“ läuft immer
    let erwartet: Treiber.Endweg
    let erwartetNach: Double

    // Zustand
    var kindPid: pid_t = 0
    var kindEin: Int32 = -1
    var startZeit = 0.0
    var bereitZeit: Double?
    var teilungGesehen = false   // die Lage während der Teilung war in der Sicht des Treibers wie geplant
    var bereitDauerMs: Int?
    var ids: [Int: UInt32] = [:]
    var naechsterPuls: Double?
    var signalGesendet: Int32?
    var signalZeit: Double?
    var killGesendet = false
    var zuZeit: Double?          // seit wann dem Halter die Eingabe geschlossen ist
    var gesamtfristUeberschritten = false
    var endeMeldung: Endgrund?
    var fehlerMeldung: String?
    var meldungsZeit: Double?
    var kindStatus: Int32?
    var kindEndeZeit: Double?
    // Bildprüfung „während“: Merker aus `verarbeite`, gestartet wird in der Schleife; einmal je Lauf.
    var bildMerker = false
    var bildGestartet = false
    var bildLauf: Prueflauf?
    var bildWaehrend: Bildbefund?
    // Befehle von der Tastatur
    var tastatur = Zeilenleser()
    var tastaturOffen = true
    var befehle: [String] = []
    var weiterDatei: String?     // mit --befehle: <Datei>.weiter, darauf wartet `taste`
    var endeDatei: String?       // <Datei>.ende = `ende` von außen, sofort
    var haltDatei: String?       // <Datei>.halt = Bild eingefroren: nichts von selbst beenden (kein Wächter, keine Gesamtfrist)
    var angehalten: Bool { haltDatei.map { FileManager.default.fileExists(atPath: $0) } ?? false }
    var ohneLeiheSeit: Double?   // gesperrt, Hauptrolle auf einem Bereich, nicht vorgemerkt
    var wartetAufDatei = false
    var warteBis = 0.0
    var runde = 0
    var offen: (runde: Int, seit: Double, rueckweg: [Halterplan.Lage], art: Art)?   // höchstens ein `lage` unterwegs
    var waechterSeit: Double?    // seit wann die Hauptrolle ohne neuen Befehl auf einem Bereich liegt
    var gewarnt = false
    // Fürs Urteil
    var abbrueche: [String] = []
    var stehtNichtZahl = 0
    var hauptBereich: Int?
    var vollbildImPark = 0
    var rueckweg: [Halterplan.Lage]                                       // was der Halter zuletzt übernommen hat
    var leihe = Leihe.aus
    var gesperrtSeit: Double?                    // nur zwischen Vormerken und Leihen
    var gesperrt = false

    enum Art { case datei, leihen, zurueck }

    enum Leihe {
        case aus, vorgemerkt
        case geliehen(vorher: [Halterplan.Lage])
    }

    init(plan: Halterplan, dauer: Double?, killNach: Double?, gesamtfrist: Double, ohnePuls: Bool, ohneBehalten: Bool,
         ohneBildpruefung: Bool, erwartet: Treiber.Endweg, erwartetNach: Double) {
        self.plan = plan; self.dauer = dauer; self.killNach = killNach; self.ohnePuls = ohnePuls
        self.gesamtfrist = gesamtfrist; rueckweg = plan.rueckweg ?? []
        self.ohneBehalten = ohneBehalten; self.ohneBildpruefung = ohneBildpruefung; self.erwartet = erwartet; self.erwartetNach = erwartetNach
    }

    /// Befehle aus einer Datei statt von der Eingabe.
    func ausDatei(_ folge: [String], pfad: String) {
        befehle = folge
        tastaturOffen = false
        weiterDatei = pfad + ".weiter"
        endeDatei = pfad + ".ende"
        haltDatei = pfad + ".halt"
        for rest in [weiterDatei, endeDatei, haltDatei] { unlink(rest!) }   // Reste eines früheren Laufs
        if eingabeBeendet { befehle.append("ende") }
    }

    /// Endet die Eingabe (oder die Befehlsfolge), gilt `ende` — außer ein Endweg ist ausdrücklich verlangt.
    var eingabeBeendet: Bool { dauer == nil && killNach == nil && !ohnePuls && !ohneBehalten }

    // MARK: Ablauf

    /// Ausgang des Treibers: 0 bestanden · 1 nicht bestanden · 12 Bild eingefroren (während oder danach).
    func fahren() -> Int32 {
        // 1. Ausgangslage messen (in DIESEM Prozess — deshalb legt der Treiber nie selbst an).
        let vorher = Anordnung.messen()
        guard !vorher.isEmpty else { ausgabe("FEHLER: Bildschirme nicht messbar — nichts gestartet"); return 1 }
        let vorherHaupt = CGMainDisplayID()
        let vorherRahmen = Dictionary(uniqueKeysWithValues: vorher.map { ($0.id, $0.rahmen) })
        let vorherIDs = Set(vorherRahmen.keys)
        ausgabe("Ausgangslage: Hauptbildschirm ID \(vorherHaupt)")
        for m in vorher { ausgabe("  " + monitorZeile(m)) }
        // Ein veralteter Plan ließe den Halter anlegen, scheitern und wieder entfernen (Standbild-Risiko) — gar nicht erst starten.
        let planIDs = Set(plan.bestehende.map(\.id))
        let andereLage = plan.rueckweg.map { rw in
            Set(rw.map(\.id)) != vorherIDs || rw.contains { vorherRahmen[$0.id] != CGRect(origin: $0.ursprung, size: $0.groesse) }
        } ?? false
        if planIDs != vorherIDs || andereLage {
            ausgabe("ABBRUCH: Plan veraltet (Plan-IDs \(planIDs.sorted()), aktiv \(vorherIDs.sorted())"
                    + "\(andereLage ? ", Lage anders" : "")) — nichts gestartet, neu mit `plane` rechnen")
            return 1
        }
        ausgabe("Angefordert: Endweg \(erwartet) nach \(sek(erwartetNach)) ab „bereit“"
                + (ohnePuls ? " · ohne Puls" : "") + (ohneBehalten ? " · ohne „behalten“" : "")
                + (ohneBildpruefung ? " · ohne Bildprüfung (während)" : ""))

        // 2. Halter als Kind starten und den Plan als eine Zeile schreiben.
        startZeit = jetzt()
        guard let kind = starteDienst() else { ausgabe("FEHLER: Halter nicht startbar — nichts verändert"); return 1 }
        kindPid = kind.pid
        kindEin = kind.ein
        ausgabe("Halter gestartet: PID \(kind.pid)")
        if !schreibeAlles(kind.ein, Array(jsonText(plan, huebsch: false).utf8) + [10]) {
            ausgabe("WARNUNG: Plan nicht zustellbar (Halter schon weg?)")
        }

        // 3. Schleife bis zum Ende des Kindes.
        var ausLeser = Zeilenleser()
        var errLeser = Zeilenleser()
        var ausOffen = true
        var errOffen = true
        while kindStatus == nil {
            let t = jetzt()
            if t - startZeit > gesamtfrist && !gesamtfristUeberschritten && !angehalten {
                gesamtfristUeberschritten = true
                ausgabe("GESAMTFRIST \(sek(gesamtfrist)) überschritten")
                schliesseEingabe()
            }
            // Sanfter Weg: erst passiv warten (der Halter gibt die Bereiche einzeln frei), dann SIGTERM, dann SIGKILL.
            if let z = zuZeit, signalGesendet == nil, t >= z + Startfristen.abbauWartenApp(bereiche: plan.neu.count) {
                ausgabe("Halter nach \(sek(t - z)) noch da")
                sende(SIGTERM)
            }
            if let s = signalZeit, !killGesendet, t >= s + 5 { sende(SIGKILL) }
            if let s = signalZeit, t >= s + 10 {
                ausgabe("FEHLER: Halter (PID \(kindPid)) endet auch nach SIGKILL nicht")
                break
            }
            if let b = bereitZeit, zuZeit == nil, signalGesendet == nil, endeMeldung == nil, fehlerMeldung == nil {
                if let dauer, t >= b + dauer {
                    schliesseEingabe()
                } else if let killNach, t >= b + killNach {
                    sende(SIGKILL)
                } else if let p = naechsterPuls, t >= p {
                    schreibeBefehl(.puls)
                    naechsterPuls = max(p + Treiber.pulsAbstand, t)
                }
            }

            pruefeBildWaehrend()

            // Auf Ausgaben des Halters warten (höchstens 50 ms).
            var fds: [pollfd] = []
            if ausOffen { fds.append(pollfd(fd: kind.aus, events: Int16(POLLIN), revents: 0)) }
            if errOffen { fds.append(pollfd(fd: kind.err, events: Int16(POLLIN), revents: 0)) }
            // Befehle erst nach „bereit“ lesen — was vorher getippt oder hineingeleitet ist, bleibt bis dahin liegen.
            if tastaturOffen && bereitZeit != nil && zuZeit == nil { fds.append(pollfd(fd: 0, events: Int16(POLLIN), revents: 0)) }
            if fds.isEmpty {
                _ = poll(nil, 0, 50)
            } else {
                _ = poll(&fds, nfds_t(fds.count), 50)
            }
            for pfd in fds where pfd.revents != 0 {
                if pfd.fd == 0 {
                    if !kanalNochOffen(lies(fd: 0, in: &tastatur)) {
                        tastaturOffen = false
                        // Mit ausdrücklichem Endweg (--dauer, --kill-nach, --ohne-…) läuft der Treiber auch ohne Tastatur
                        // (z. B. `< /dev/null`) bis dahin — sonst nähme ihm das Ende der Eingabe die Probe weg.
                        if eingabeBeendet { befehle.append("ende") }
                    }
                } else if pfd.fd == kind.aus {
                    if !kanalNochOffen(lies(fd: kind.aus, in: &ausLeser)) { ausOffen = false }
                } else {
                    if !kanalNochOffen(lies(fd: kind.err, in: &errLeser)) { errOffen = false }
                }
            }
            while let zeile = errLeser.naechste() { ausgabe("  Halter: " + zeile) }
            while let zeile = ausLeser.naechste() { verarbeite(zeile) }
            while let zeile = tastatur.naechste() { befehle.append(zeile.trimmingCharacters(in: .whitespaces)) }
            // Sperre abfragen statt auf die Meldung warten: Ob sie hier ankäme, ist ungeprüft, der Sitzungswert ist erprobt.
            // Ohne Sitzungswerte bleibt der letzte Stand (sonst gälte ein Lesefehler als Entsperren).
            if let sitzung = CGSessionCopyCurrentDictionary() as? [String: Any] {
                let zu = (sitzung["CGSSessionScreenIsLocked"] as? NSNumber)?.boolValue ?? false
                if zu != gesperrt { gesperrt = zu; ausgabe(zu ? "Sperre: an" : "Sperre: aus") }
            }
            // Die 3 s beim Leihen gelten auch, wenn die Eingabe inzwischen geschlossen ist (--dauer, Gesamtfrist).
            if zuZeit != nil, signalGesendet == nil, let o = offen, o.art == .leihen, jetzt() - o.seit > 3 {
                offen = nil
                abbrueche.append("Leihen: 3 s ohne Antwort")
                sende(SIGTERM)
            }
            // Erst nach den Antworten: eine rechtzeitige darf nicht als ausgeblieben gelten.
            if bereitZeit != nil, zuZeit == nil, signalGesendet == nil, endeMeldung == nil, fehlerMeldung == nil { bearbeiteBefehle() }
            starteBildWaehrend()
            _ = CFRunLoopRunInMode(CFRunLoopMode.defaultMode, 0, true)

            var status: Int32 = 0
            let r = waitpid(kind.pid, &status, WNOHANG)
            if r == kind.pid {
                kindStatus = status
                kindEndeZeit = jetzt()
            } else if r < 0 && errno != EINTR {
                ausgabe("FEHLER: waitpid errno \(errno)")
                break
            }
        }

        beendeBildWaehrend()

        // 4. Restliche Ausgaben in DENSELBEN Lesern zu Ende lesen (das Kind ist weg; höchstens 0,5 s Stille je Kanal).
        if errOffen { leseRest(kind.err, &errLeser) }
        while let zeile = errLeser.naechste() { ausgabe("  Halter: " + zeile) }
        if ausOffen { leseRest(kind.aus, &ausLeser) }
        while let zeile = ausLeser.naechste() { verarbeite(zeile) }
        if kindEin >= 0 { close(kindEin); kindEin = -1 }
        close(kind.aus); close(kind.err)

        let eingetreten = berichteEnde()

        // 5. Lage: Rahmen, aktive ID-Menge und Hauptbildschirm wie vorher (≤ n + 3 s: ein hartes Ende entfernt ≈ 1 je s). Fehlt ein echter Bildschirm oder kam
        //    einer dazu, gilt statt der Ausgangslage die `restlage` der jetzt vorhandenen.
        let bezug = zuZeit ?? signalZeit ?? meldungsZeit ?? kindEndeZeit ?? jetzt()
        let ausgangslage = vorher.map { Halterplan.Lage(id: $0.id, ursprung: $0.rahmen.origin, groesse: $0.rahmen.size) }
        let lageFrist = jetzt() + Startfristen.ausgangslage(bereiche: plan.neu.count)
        var sollRahmen = vorherRahmen
        var istRest = false
        var abweichungen: [String] = []
        repeat {
            let echte = Anordnung.messen().filter {
                !ids.values.contains($0.id) && CGDisplayVendorNumber($0.id) != Kennung.hersteller
            }
            istRest = Set(echte.map(\.id)) != vorherIDs
            var haupt = vorherHaupt
            sollRahmen = vorherRahmen
            if istRest {
                let neue = echte.filter { !vorherIDs.contains($0.id) }
                    .map { Halterplan.Lage(id: $0.id, ursprung: $0.rahmen.origin, groesse: $0.rahmen.size) }
                let soll = restlage(rueckweg: ausgangslage, vorhandene: Set(echte.map(\.id)), neue: neue)
                sollRahmen = Dictionary(uniqueKeysWithValues: soll.map { ($0.id, CGRect(origin: $0.ursprung, size: $0.groesse)) })
                haupt = soll.first { $0.ursprung == .zero }?.id ?? 0
            }
            abweichungen = Anordnung.warteBisGleich(erwartet: sollRahmen, pixel: [:], alleIDs: Set(sollRahmen.keys),
                                                    hauptID: haupt, hoechstens: 0.2)
        } while !abweichungen.isEmpty && jetzt() < lageFrist
        let lageName = istRest ? "Restlage (echte Bildschirme \(sollRahmen.keys.sorted()))" : "Ausgangslage"
        if abweichungen.isEmpty {
            ausgabe("\(lageName) erreicht: \(sek(jetzt() - bezug)) ab \(zuZeit != nil ? "Schließen der Eingabe" : signalZeit != nil ? "Signal" : "Meldung/Ende")")
        } else {
            ausgabe("\(lageName) NICHT erreicht (nach \(sek(jetzt() - bezug))):")
            for zeile in abweichungen { ausgabe("  " + zeile) }
        }
        ausgabe("Lage danach: Hauptbildschirm ID \(CGMainDisplayID())")
        for m in Anordnung.messen() {
            let merk = sollRahmen[m.id] == m.rahmen ? "wie erwartet" : "ABWEICHEND"
            ausgabe("  \(merk): " + monitorZeile(m))
        }
        let bildDanach = pruefeBildDanach()

        // 6. Urteil.
        var gruende: [String] = []
        if bereitZeit == nil { gruende.append("kein „bereit“" + (fehlerMeldung.map { " (Halter: \($0))" } ?? "")) }
        if gesamtfristUeberschritten { gruende.append("Gesamtfrist überschritten") }
        // Ohne diesen Beleg wäre „Ausgangslage zurück“ auch dann erfüllt, wenn der Treiber die Umstellung nie gesehen hat.
        if bereitZeit != nil && !teilungGesehen { gruende.append("Lage während der Teilung in der Sicht des Treibers nicht wie geplant") }
        switch erwartet {
        case .eingabeZu:
            if !(eingetreten == erwartet && signalGesendet == nil && fehlerMeldung == nil) {
                gruende.append("Endweg \(eingetreten.map(\.description) ?? "unbekannt") statt \(erwartet)")
            }
        case .signal(let s):
            if !(eingetreten == erwartet && signalGesendet == s && endeMeldung == nil && fehlerMeldung == nil) {
                gruende.append("Endweg \(eingetreten.map(\.description) ?? "unbekannt") statt \(erwartet)")
            }
        case .meldung:
            if !(eingetreten == erwartet && signalGesendet == nil) {
                gruende.append("Endweg \(eingetreten.map(\.description) ?? "unbekannt") statt \(erwartet)")
            }
        }
        gruende += abbrueche
        if stehtNichtZahl > 0 { gruende.append("\(stehtNichtZahl) × „steht nicht“") }
        if let status = kindStatus {
            let s = status & 0x7f
            if s != 0 && s != 0x7f && !(erwartet == .signal(s) && signalGesendet == s) {
                gruende.append("Halter durch \(Treiber.signalName(s)) beendet")
            }
        }
        let reste = Anordnung.messen().map(\.id).filter { ids.values.contains($0) || CGDisplayVendorNumber($0) == Kennung.hersteller }
        if !reste.isEmpty { gruende.append("eigene Bereiche noch aktiv: \(reste.sorted())") }
        if vollbildImPark > 0 { gruende.append("\(vollbildImPark) Vollbild im Park") }
        if !abweichungen.isEmpty { gruende.append("\(istRest ? "Restlage" : "Ausgangslage") nicht erreicht") }
        // Nur EINGEFROREN ist ein Befund; UNBESTIMMT und „Prüfer fehlt“ haben oben schon ihre WARNUNG und ändern nichts.
        if bildWaehrend == .eingefroren { gruende.append("Bild eingefroren (während)") }
        if bildDanach == .eingefroren { gruende.append("Bild eingefroren (danach)") }
        let beimAbraeumen = kindStatus.map { $0 & 0x7f == 0 && ($0 >> 8) & 0xff == 12 } ?? false
        if beimAbraeumen { gruende.append("Bild eingefroren (abräumen)") }
        let eingefroren = bildWaehrend == .eingefroren || bildDanach == .eingefroren || beimAbraeumen

        if gruende.isEmpty {
            ausgabe("ERGEBNIS: BESTANDEN")
            return 0
        }
        ausgabe("ERGEBNIS: NICHT BESTANDEN — " + gruende.joined(separator: "; "))
        return eingefroren ? 12 : 1
    }

    // MARK: Bildprüfung

    /// Setzt in `verarbeite` bei „bereit“ nur den Merker; gestartet wird erst in der Schleife, nach `zeigeTeilung`.
    func starteBildWaehrend() {
        guard bildMerker, !bildGestartet, !ohneBildpruefung, let b = bereitZeit else { return }
        bildGestartet = true
        let t = jetzt()
        let restEndweg = b + erwartetNach - t
        let restFrist = startZeit + gesamtfrist - t
        guard min(restEndweg, restFrist) >= 3.5 else {
            ausgabe("BILD (während): übersprungen (Restzeit unter 3,5 s)")
            return
        }
        guard let lauf = Prueflauf.starte(sekunden: 2) else {
            ausgabe("WARNUNG: BILD (während): Prüfer fehlt")
            return
        }
        bildLauf = lauf
    }

    /// Holt das Ergebnis des laufenden Prüfers ab, sobald er fertig ist.
    func pruefeBildWaehrend() {
        guard let lauf = bildLauf, let e = lauf.fertig() else { return }
        bildLauf = nil
        bildWaehrend = e.befund
        meldeBildbefund(phase: "während", e)
    }

    /// Nach der Schleife, auf jedem Ausgang: noch einmal abholen, sonst abbrechen und einsammeln.
    func beendeBildWaehrend() {
        pruefeBildWaehrend()
        if let lauf = bildLauf {
            lauf.abbrechen()
            bildLauf = nil
            ausgabe("WARNUNG: BILD (während): abgebrochen")
        }
    }

    /// „danach“: immer, nach der Prüfung der Ausgangslage; außerhalb der Gesamtfrist (das Kind ist schon weg).
    func pruefeBildDanach() -> Bildbefund? {
        guard let lauf = Prueflauf.starte(sekunden: 3) else {
            ausgabe("WARNUNG: BILD (danach): Prüfer fehlt")
            return nil
        }
        let e = lauf.warte(hoechstens: 8)
        meldeBildbefund(phase: "danach", e)
        return e.befund
    }

    /// Ergebnis von `lies`: > 0 gelesen; 0 = EOF; < 0 nur bei EINTR/EAGAIN noch offen.
    func kanalNochOffen(_ n: Int) -> Bool {
        if n > 0 { return true }
        if n == 0 { return false }
        return errno == EINTR || errno == EAGAIN
    }

    func leseRest(_ fd: Int32, _ leser: inout Zeilenleser) {
        while true {
            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let r = poll(&pfd, 1, 500)
            if r < 0 && errno == EINTR { continue }
            if r <= 0 { return }
            if !kanalNochOffen(lies(fd: fd, in: &leser)) { return }
        }
    }

    // MARK: Meldungen des Halters

    func verarbeite(_ zeile: String) {
        guard !zeile.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        guard let meldung = try? JSONDecoder().decode(Haltermeldung.self, from: Data(zeile.utf8)) else {
            ausgabe("  Halter (unlesbare Zeile): \(zeile.prefix(300))")
            return
        }
        let t = jetzt()
        switch meldung {
        case .angelegt: ausgabe("  Bereiche angelegt, der Umbau der Anordnung folgt")
        case .bereit(let ids, let dauerMs, let haupt, let umzug, let imPark):
            hauptBereich = haupt
            vollbildImPark = imPark
            bereitZeit = t
            bereitDauerMs = dauerMs
            bildMerker = true
            self.ids = ids
            if !ohneBehalten { schreibeBefehl(.behalten) }
            if !ohnePuls {
                schreibeBefehl(.puls)
                naechsterPuls = t + Treiber.pulsAbstand
            }
            ausgabe("BEREIT nach \(sek(t - startZeit)) ab Start des Halters (Halter misst \(dauerMs) ms)")
            ausgabe("  Bereiche: " + ids.keys.sorted().map { "\($0) → ID \(ids[$0]!)" }.joined(separator: ", "))
            ausgabe("  Hauptbereich: \(haupt.map(String.init) ?? "keiner (echter Bildschirm)") · umgezogen: \(umzug) · Vollbild im Park: \(imPark)")
            zeigeTeilung()
            if let p = naechsterPuls, jetzt() > p { naechsterPuls = jetzt() }
        case .steht(let runde):
            var nach = ""
            if let o = offen, o.runde == runde {
                nach = " nach \(sek(t - o.seit))"
                rueckweg = o.rueckweg
                offen = nil
            }
            ausgabe("Halter: Lage \(runde) steht\(nach) · Hauptbildschirm ID \(CGMainDisplayID())")
        case .stehtNicht(let runde, let grund):
            stehtNichtZahl += 1
            ausgabe("Halter: Lage \(runde) steht NICHT: \(grund)")
            if let o = offen, o.runde == runde {
                offen = nil
                switch o.art {
                case .datei: break
                case .leihen: notausstieg("Leihen: steht nicht")
                case .zurueck: aufgeben("Zurückgeben: steht nicht")
                }
            }
        case .fehler(let text):
            fehlerMeldung = text
            meldungsZeit = t
            ausgabe("Halter meldet FEHLER: \(text)")
        case .ende(let grund):
            endeMeldung = grund
            meldungsZeit = t
            let ab = bereitZeit.map { " nach \(sek(t - $0)) ab „bereit“" } ?? ""
            ausgabe("Halter meldet ENDE: \(grund)\(ab)")
        }
    }

    /// Zeigt die Lage während der Teilung (Sicht des Treibers; Moduslisten und aktive Modi zeigt der Halter selbst).
    func zeigeTeilung() {
        var erwartetRahmen: [CGDirectDisplayID: CGRect] = [:]
        var rolle: [CGDirectDisplayID: String] = [:]
        for eintrag in plan.neu {
            guard let id = ids[eintrag.nummer] else { continue }
            erwartetRahmen[id] = CGRect(origin: eintrag.ursprung, size: eintrag.punkte)
            rolle[id] = "Bereich \(eintrag.nummer)"
        }
        for lage in plan.bestehende {
            erwartetRahmen[lage.id] = CGRect(origin: lage.ursprung, size: lage.groesse)
            rolle[lage.id] = "bestehend"
        }
        // Der Halter darf einen anderen Hauptbereich wählen als der Plan; dann liegt alles um denselben Betrag verschoben.
        let hauptSoll = hauptBereich.flatMap { ids[$0] } ?? plan.bestehende.first { $0.ursprung == .zero }?.id ?? 0
        if let o = erwartetRahmen[hauptSoll]?.origin {
            erwartetRahmen = erwartetRahmen.mapValues { $0.offsetBy(dx: -o.x, dy: -o.y) }
        }
        let abweichungen = Anordnung.warteBisGleich(erwartet: erwartetRahmen, pixel: [:], alleIDs: Set(erwartetRahmen.keys),
                                                    hauptID: hauptSoll, hoechstens: 2)
        teilungGesehen = abweichungen.isEmpty
        if abweichungen.isEmpty {
            ausgabe("  Lage während der Teilung: wie geplant (alle Ursprünge exakt, Hauptbildschirm wie geplant)")
        } else {
            ausgabe("  Lage während der Teilung weicht in der Sicht des Treibers ab:")
            for zeile in abweichungen { ausgabe("    " + zeile) }
        }
        for m in Anordnung.messen() {
            let soll = erwartetRahmen[m.id].map { " Soll \(rahmenText($0))" } ?? ""
            ausgabe("    \(rolle[m.id] ?? "unbekannt"): " + monitorZeile(m) + soll)
        }
        let haupt = CGMainDisplayID()
        ausgabe("  Hauptbildschirm während der Teilung: ID \(haupt) (\(rolle[haupt] ?? "unbekannt"))")
    }

    // MARK: Ende auswerten

    /// Druckt den Endweg und liefert ihn (Meldung hat Vorrang vor dem Prozess-Status).
    func berichteEnde() -> Treiber.Endweg? {
        guard let status = kindStatus else {
            ausgabe("Endweg: unbekannt (Halter-Status nicht ermittelt)")
            return endeMeldung.map { .meldung($0) }
        }
        let signal = status & 0x7f
        let wurdeBeendet = signal != 0 && signal != 0x7f
        let code = (status >> 8) & 0xff
        let prozess = wurdeBeendet ? "durch \(Treiber.signalName(signal)) beendet" : "beendet mit Code \(code)"
        var zeit = ""
        if let s = signalZeit, let e = kindEndeZeit { zeit = ", \(sek(e - s)) nach dem Signal" }
        ausgabe("Halter \(prozess)\(zeit)")
        if let gesendet = signalGesendet, let s = signalZeit, let b = bereitZeit {
            ausgabe("Signal gesendet: \(Treiber.signalName(gesendet)) nach \(sek(s - b)) ab „bereit“")
        }
        let weg: Treiber.Endweg?
        if let grund = endeMeldung {
            weg = .meldung(grund)
        } else if wurdeBeendet {
            weg = .signal(signal)
        } else if zuZeit != nil && (code == 0 || code == 12) {
            weg = .eingabeZu
        } else {
            weg = nil
        }
        ausgabe("ENDWEG: \(weg.map(\.description) ?? "ohne Meldung, \(prozess)")"
                + (fehlerMeldung.map { " (nach Fehlermeldung: \($0))" } ?? ""))
        return weg
    }

    // MARK: Befehle

    /// Je Schleifenrunde höchstens ein Schritt. Die Sicherungen und das Leihen gehen vor: unter der Sperre kann niemand tippen.
    func bearbeiteBefehle() {
        let t = jetzt()
        let aufBereich = ids.values.contains(CGMainDisplayID())
        if let o = offen {
            if o.art == .leihen && t - o.seit > 3 {
                // Ein hängender Aufruf liest weder Befehl noch Eingabe-Ende, und das Kennwortfeld geht vor.
                offen = nil
                abbrueche.append("Leihen: 3 s ohne Antwort")
                ausgabe("ABBRUCH: Leihen ohne Antwort")
                sende(SIGTERM)
                return
            }
            if o.art == .zurueck && t - o.seit > 4 { return aufgeben("Zurückgeben: 4 s ohne Antwort") }
        }
        if let datei = endeDatei, FileManager.default.fileExists(atPath: datei), offen?.art != .leihen {
            unlink(datei)
            ausgabe("ende: von außen")
            schliesseEingabe()
            return
        }
        var vorgemerkt = false
        if case .vorgemerkt = leihe, offen == nil { vorgemerkt = true }
        if gesperrt && aufBereich && offen?.art != .leihen && !vorgemerkt {
            // Nach dem Aufwachen ordnet macOS noch; erst was bleibt, verdeckt das Kennwortfeld.
            let seit = ohneLeiheSeit ?? t
            ohneLeiheSeit = seit
            if t - seit >= Lageregel.monitorFrist { return notausstieg("gesperrt, Hauptrolle auf einem Bereich, ohne (oder trotz) Leihe") }
        } else {
            ohneLeiheSeit = nil
        }

        if gesperrt || !aufBereich {
            waechterSeit = nil
            gewarnt = false
        } else if let seit = waechterSeit {
            if t - seit >= 90 && !angehalten { return aufgeben("Wächter: 90 s ohne Befehl, Hauptrolle auf einem Bereich") }
            if t - seit >= 60 && !gewarnt {
                gewarnt = true
                ausgabe("WÄCHTER: Hauptrolle auf einem Bereich — ohne neuen Befehl endet die Teilung in 30 s")
            }
        } else {
            waechterSeit = t
        }

        switch leihe {
        case .vorgemerkt where gesperrt && offen == nil:
            // Wie in der App: Der Sperrbildschirm soll stehen, bevor die Hauptrolle wechselt.
            let seit = gesperrtSeit ?? t
            gesperrtSeit = seit
            if t - seit >= Lageregel.sperrbildschirmAufbau { leihen() }
            return
        case .geliehen(let vorher) where !gesperrt && offen == nil:
            leihe = .aus
            ausgabe("Zurückgeben")
            if !sendeLage(soll: vorher, rueckweg: rueckweg, art: .zurueck) { aufgeben("Zurückgeben: nicht zustellbar") }
            return
        default: break
        }

        // `ende` wirkt auch, während etwas aussteht: getippt sofort, aus der Datei, sobald es dran ist. Beim Leihen geht
        // die 3-s-Regel vor.
        if offen != nil || t < warteBis || wartetAufDatei {
            let dran = weiterDatei == nil ? befehle.contains("ende") : offen != nil && befehle.first == "ende"
            if dran && offen?.art != .leihen { schliesseEingabe() }
        }
        if offen != nil || t < warteBis || zuZeit != nil { return }
        if wartetAufDatei {
            guard let datei = weiterDatei, FileManager.default.fileExists(atPath: datei) else { return }
            unlink(datei)
            wartetAufDatei = false
            ausgabe("taste: weiter")
        }
        guard !befehle.isEmpty else { return }
        waechterSeit = nil
        gewarnt = false
        befehl(befehle.removeFirst())
    }

    /// Die Eingabe schließen, weil etwas schiefging: der Halter räumt ab, die Probe ist nicht bestanden.
    func aufgeben(_ grund: String) {
        guard kindStatus == nil, zuZeit == nil else { return }
        abbrueche.append(grund)
        ausgabe("ABBRUCH: \(grund)")
        schliesseEingabe()
    }

    /// Das Kennwortfeld liegt womöglich auf einem Bereich, den niemand sieht: alle Bereiche sofort und zugleich weg.
    func notausstieg(_ grund: String) {
        guard kindStatus == nil, zuZeit == nil else { return }
        schreibeBefehl(.nurFreigeben(heim: false))
        aufgeben(grund)
    }

    func befehl(_ zeile: String) {
        if zeile.isEmpty { return }
        ausgabe("> \(zeile)")
        if zeile == "ende" {
            schliesseEingabe()
        } else if zeile == "pruefe" {
            pruefe()
        } else if zeile == "leihen" {
            if case .aus = leihe { leihe = .vorgemerkt; gesperrtSeit = nil }
            ausgabe("Vorgemerkt: bei der nächsten Sperre leihen, nach dem Entsperren zurück")
        } else if zeile == "taste", let datei = weiterDatei {
            wartetAufDatei = true
            ausgabe("taste: warte auf \(datei)")
        } else if zeile.hasPrefix("warte "), let s = leseSekunden(String(zeile.dropFirst(6)), bis: gesamtfrist) {
            warteBis = jetzt() + s
        } else if zeile.hasPrefix("lage ") {
            lage((zeile.dropFirst(5).trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath)
        } else {
            abbrueche.append("unbekannter Befehl „\(zeile)“")
            ausgabe("Unbekannt: „\(zeile)“ — lage <Datei> · leihen · pruefe · ende · warte <s> · taste (nur mit --befehle)")
        }
    }

    /// Ein ausgefallener Schritt darf am Ende nicht als bestanden durchgehen (die Folge aus einer Datei läuft weiter).
    func nichtGetan(_ grund: String) {
        abbrueche.append(grund)
        ausgabe("\(grund) — nichts getan")
    }

    func lage(_ pfad: String) {
        guard let daten = FileManager.default.contents(atPath: pfad),
              let datei = try? JSONDecoder().decode(Lagedatei.self, from: daten) else {
            nichtGetan("lage: \(pfad) nicht lesbar oder keine Lage-Datei")
            return
        }
        let haupt = CGMainDisplayID()
        let nummer = ids.first { $0.value == haupt }?.key
        let name = nummer.map { "Bereich \($0)" } ?? "ID \(haupt)"
        guard let eintrag = datei.lagen.first(where: { nummer != nil ? $0.hauptBereich == nummer : $0.hauptID == haupt }) else {
            nichtGetan("lage: keine Lage für den Hauptbildschirm \(name) in der Datei")
            return
        }
        let soll = eintrag.soll.compactMap { ziel -> Halterplan.Lage? in
            guard let id = ziel.id ?? ziel.bereich.flatMap({ ids[$0] }) else { return nil }
            return Halterplan.Lage(id: id, ursprung: ziel.ursprung, groesse: ziel.groesse)
        }
        guard soll.count == eintrag.soll.count else {
            nichtGetan("lage: die Datei nennt Bereiche, die es nicht gibt")
            return
        }
        ausgabe("lage: die zum Hauptbildschirm \(name)")
        if !sendeLage(soll: soll, rueckweg: eintrag.rueckweg, art: .datei) { nichtGetan("lage: nicht zustellbar") }
    }

    /// Die Hauptrolle wandert an den Park des Monitors, zu dem der Hauptbereich gehört: alle gemessenen Rahmen um dessen
    /// Ursprung verschoben. Der Rückweg bleibt.
    func leihen() {
        let monitore = Anordnung.messen()
        let haupt = CGMainDisplayID()
        guard let nummer = ids.first(where: { $0.value == haupt })?.key,
              let geteilt = plan.geteilte?.first(where: { $0.bereiche.contains(nummer) }),
              let park = monitore.first(where: { $0.id == geteilt.monitor })?.rahmen else {
            leihe = .aus
            if ids.values.contains(haupt) { return notausstieg("Leihen: kein Park zum Hauptbereich") }
            ausgabe("Leihen: Hauptbildschirm ID \(haupt) ist kein Bereich — nichts getan")
            return
        }
        let vorher = monitore.map { Halterplan.Lage(id: $0.id, ursprung: $0.rahmen.origin, groesse: $0.rahmen.size) }
        let soll = vorher.map {
            Halterplan.Lage(id: $0.id, ursprung: CGPoint(x: $0.ursprung.x - park.minX, y: $0.ursprung.y - park.minY), groesse: $0.groesse)
        }
        CGWarpMouseCursorPosition(CGPoint(x: park.midX, y: park.midY))
        leihe = .geliehen(vorher: vorher)
        ausgabe("Leihen: Hauptrolle von Bereich \(nummer) an ID \(geteilt.monitor)")
        if !sendeLage(soll: soll, rueckweg: rueckweg, art: .leihen) { notausstieg("Leihen: nicht zustellbar") }
    }

    /// false = nicht zustellbar (dann ist auch keine Antwort offen).
    func sendeLage(soll: [Halterplan.Lage], rueckweg: [Halterplan.Lage], art: Art) -> Bool {
        runde += 1
        guard schreibeBefehl(.lage(runde: runde, soll: soll, rueckweg: rueckweg)) else { return false }
        offen = (runde, jetzt(), rueckweg, art)
        return true
    }

    /// Lage, Hauptbildschirm und Schreibtische, wie der Treiber sie sieht.
    func pruefe() {
        let haupt = CGMainDisplayID()
        func rolle(_ id: UInt32) -> String { ids.first { $0.value == id }.map { "Bereich \($0.key)" } ?? "echt" }
        ausgabe("Hauptbildschirm: ID \(haupt) (\(rolle(haupt)))")
        for m in Anordnung.messen() { ausgabe("  \(rolle(m.id)): " + monitorZeile(m)) }
        guard let schreibtische = Schreibtischliste.lies() else {
            ausgabe("Schreibtische: nicht lesbar")
            return
        }
        for (id, liste) in schreibtische.sorted(by: { $0.key < $1.key }) {
            ausgabe("Schreibtische ID \(id) (\(rolle(id))):")
            for s in liste {
                ausgabe("  \(s.id)\(s.istVollbild ? " Vollbild" : "")\(s.istSichtbar ? " sichtbar" : "") · Fenster \(s.fenster)")
            }
        }
    }

    // MARK: Kind-Prozess

    func schliesseEingabe() {
        guard kindEin >= 0 else { return }
        close(kindEin)
        kindEin = -1
        zuZeit = jetzt()
        ausgabe("Eingabe des Halters geschlossen — er räumt selbst ab")
    }

    func sende(_ s: Int32) {
        if s == SIGKILL { killGesendet = true }
        if signalGesendet == nil {
            signalGesendet = s
            signalZeit = jetzt()
        }
        if kill(kindPid, s) != 0 {
            ausgabe("WARNUNG: kill(\(kindPid), \(Treiber.signalName(s))) errno \(errno)")
        } else {
            ausgabe("\(Treiber.signalName(s)) an den Halter gesendet")
        }
    }

    @discardableResult
    func schreibeBefehl(_ befehl: Halterbefehl) -> Bool {
        guard kindEin >= 0, let daten = try? JSONEncoder().encode(befehl) else { return false }
        if schreibeAlles(kindEin, Array(daten) + [10]) { return true }
        ausgabe("WARNUNG: \(befehl) nicht zustellbar (Halter weg?)")
        return false
    }

    /// Startet `<dieses Programm> dienst` mit drei Pipes. Das Kind erbt nur 0, 1, 2; SIGTERM/SIGALRM/SIGINT/SIGHUP
    /// stehen im Kind auf Standardwirkung, keine Signale blockiert.
    func starteDienst() -> (pid: pid_t, ein: Int32, aus: Int32, err: Int32)? {
        var ein: [Int32] = [0, 0]
        var aus: [Int32] = [0, 0]
        var err: [Int32] = [0, 0]
        guard pipe(&ein) == 0 else { return nil }
        guard pipe(&aus) == 0 else { close(ein[0]); close(ein[1]); return nil }
        guard pipe(&err) == 0 else { close(ein[0]); close(ein[1]); close(aus[0]); close(aus[1]); return nil }

        var aktionen: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&aktionen)
        defer { posix_spawn_file_actions_destroy(&aktionen) }
        posix_spawn_file_actions_adddup2(&aktionen, ein[0], 0)
        posix_spawn_file_actions_adddup2(&aktionen, aus[1], 1)
        posix_spawn_file_actions_adddup2(&aktionen, err[1], 2)

        var attribute: posix_spawnattr_t?
        posix_spawnattr_init(&attribute)
        defer { posix_spawnattr_destroy(&attribute) }
        var standard = sigset_t()
        sigemptyset(&standard)
        for s in [SIGTERM, SIGALRM, SIGINT, SIGHUP] { sigaddset(&standard, s) }
        posix_spawnattr_setsigdefault(&attribute, &standard)
        var maske = sigset_t()
        sigemptyset(&maske)
        posix_spawnattr_setsigmask(&attribute, &maske)
        posix_spawnattr_setflags(&attribute, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK))

        let pfad = Bundle.main.executablePath ?? CommandLine.arguments[0]
        let argv: [UnsafeMutablePointer<CChar>?] = [strdup(pfad), strdup("dienst"), nil]
        defer { for zeiger in argv { free(zeiger) } }
        var pid: pid_t = 0
        let ergebnis = posix_spawn(&pid, pfad, &aktionen, &attribute, argv, environ)
        close(ein[0]); close(aus[1]); close(err[1])
        guard ergebnis == 0 else {
            ausgabe("posix_spawn(\(pfad)) Fehler \(ergebnis)")
            close(ein[1]); close(aus[0]); close(err[0])
            return nil
        }
        return (pid, ein[1], aus[0], err[0])
    }
}
