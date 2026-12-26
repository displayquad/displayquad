// `teiler-halter dienst` (für die App) und `teiler-halter halte` (nur Proben) — Schritt 0b2. Ohne AppKit, bis auf die
// Ereignispumpe (Ereignispumpe.swift): Sie wird erst nach dem Anlegen gebraucht, beim Räumen und bei `lage`.
//
// WICHTIGSTE FALLE (go-macos): Fragt ein Prozess VOR dem Anlegen irgendetwas über Bildschirme ab, bleiben die
// Moduslisten der neuen Bildschirme in diesem Prozess dauerhaft leer. Deshalb rufen `dienst` und `halte` vor
// `GedachteBildschirme.anlegen` KEINE Bildschirmfunktion — auch nicht fürs Protokoll.
//
// EIN Ende (plaene/ohne-warnseite.md A): Endet der Prozess, solange eigene Bereiche leben, stehen alle Bildschirme still
// (5–7 Bereiche: Median 5 s). Deshalb geht jedes Ende durch `ende`: erst melden, dann — sobald ein Bereich angelegt ist —
// `raeumen`: Vollbilder auf ihren Monitor hängen, echte Bildschirme in EINER Umstellung zurück, Bereiche freigeben (ab 3
// einzeln), warten, bis sie weg sind, 1 s ruhen, exit(0). Mit `nurFreigeben`, ohne Rückweg oder ohne wachen echten Bildschirm
// entfällt die Umstellung.
// Ausnahmen sind nur SIGALRM (Wächter gegen hängende CG-Aufrufe: Startfrist, 20 s in der Halteschleife, eigene Fristen
// beim Räumen) und SIGTERM/SIGKILL der App; beide Signale haben ihre Standardwirkung, kein Handler.
//
// `lage` (L) stellt die lebende Teilung um und prüft; der Halter lebt danach in jedem Fall weiter. Eigene Bereiche, die die
// Soll-Lage nicht nennt (ihr Monitor ist weg), weichen: Die Halteschleife gibt sie danach einzeln frei (`Weichfolge`).

import CoreGraphics
import Foundation
import TeilerKit
import TeilerSystem

enum Dienst {

    /// Die angelegten Bereiche. Schon VOR dem Anlegen gesetzt, damit ein Fehler mittendrin die fertigen freigeben kann.
    private static var festgehalten: GedachteBildschirme?
    /// Alle je angelegten Bereiche: Ein freigegebener ist noch rund 0,5 s aktiv und darf nie als Monitor gelten.
    private static var eigene: Set<CGDirectDisplayID> = []
    /// Lage der echten Bildschirme nach dem Räumen: aus dem Plan, nach einem gelungenen `lage` aus dem Befehl.
    private static var rueckweg: [Halterplan.Lage]?
    /// Ruhezustand, Sperre oder Standbild (Befehl der App): ohne Umstellung, alle zugleich.
    private static var nurFreigeben = false
    /// Vollbilder beim Räumen auf ihren Monitor hängen. false nur mit `nurFreigeben(heim: false)`.
    private static var heim = true
    /// Bereich → sein Monitor und Bildschirm → Kennung, vor der ersten Umstellung festgehalten: Im Schlaf löst macOS sie nicht auf.
    private static var monitorVon: [CGDirectDisplayID: CGDirectDisplayID] = [:]
    private static var kennungen: [CGDirectDisplayID: String] = [:]

    // MARK: Ende

    /// Der einzige Ausgang des Dienstes: erst melden (Schreibfehler egal), dann räumen, falls ein Bereich lebt.
    /// Der neue Alarm steht vor allem anderen: Der bisherige (Startfrist, 20 s) könnte mitten im Räumen ablaufen.
    static func ende(_ meldung: Haltermeldung?, _ protokoll: String) -> Never {
        alarm(UInt32(Startfristen.umstellenBeimAbbau))
        Protokoll.schreibe("dienst: Ende — \(protokoll)")
        if let meldung, !schreibeMeldung(meldung) { Protokoll.schreibe("dienst: Meldung nicht zustellbar") }
        if let bereiche = festgehalten?.ids, !bereiche.isEmpty { raeumen(bereiche) }
        exit(0)
    }

    static func fehler(_ text: String) -> Never { ende(.fehler(text), "Fehler: \(text)") }

    /// Eine Meldungszeile ungepuffert auf stdout. false = Schreibfehler (App weg oder Leitung voll; sie blockiert nie, siehe `laufen`).
    static func schreibeMeldung(_ meldung: Haltermeldung) -> Bool {
        guard let daten = try? JSONEncoder().encode(meldung) else { return false }
        return schreibeAlles(1, Array(daten) + [10])
    }

    /// Diagnose (Moduslisten, aktive Modi): ins Protokoll und auf stderr — der Treiber zeigt stderr an.
    static func diagnose(_ text: String) {
        Protokoll.schreibe("dienst: " + text)
        meldeFehler(text)
    }

    // MARK: Ablauf

    static func laufen(_ argumente: [String]) -> Never {
        guard argumente.isEmpty else { abbruch("dienst kennt keine Argumente") }
        signal(SIGTERM, SIG_DFL)   // Standardwirkung, auch falls geerbt ignoriert
        signal(SIGALRM, SIG_DFL)
        signaleFreigeben()
        // Volle Leitung (App steht) = Schreibfehler statt Warten: Im Warten liefe der Alarm ab, und die Bereiche fielen hart weg.
        _ = fcntl(1, F_SETFL, fcntl(1, F_GETFL) | O_NONBLOCK)
        // Eigene Sitzung, damit der Halter einen Absturz der App überlebt und noch räumen kann.
        if setsid() < 0 {
            let fehler = errno
            Protokoll.schreibe("dienst: setsid fehlgeschlagen (errno \(fehler))" + (getpgrp() == getpid() ? " — führt schon eine eigene Gruppe" : ""))
        }
        // Rückhalt, solange der Plan noch nicht da ist (es ist noch nichts angelegt).
        alarm(30)

        // 1. Erste Zeile = Halterplan. Vorher KEINE Bildschirmabfrage.
        var leser = Zeilenleser()
        var planZeile: String?
        while planZeile == nil {
            if let zeile = leser.naechste() {
                if !zeile.trimmingCharacters(in: .whitespaces).isEmpty { planZeile = zeile }
                continue
            }
            let n = lies(fd: 0, in: &leser)
            if n == 0 { ende(nil, "EOF vor dem Plan") }
            if n < 0 && errno != EINTR && errno != EAGAIN { ende(nil, "stdin nicht lesbar (errno \(errno))") }
        }
        let start = jetzt()
        let plan: Halterplan
        do {
            plan = try JSONDecoder().decode(Halterplan.self, from: Data(planZeile!.utf8))
        } catch {
            fehler("Plan nicht lesbar: \(error)")
        }
        guard plan.fristBereit.isFinite, plan.fristBereit > 0, plan.fristBereit <= 120 else {
            fehler("Plan: fristBereit \(plan.fristBereit) außerhalb (0, 120] s")
        }
        // Alle Aufbauschritte teilen sich diese eine Frist (ersetzt den Rückhalt von 30 s).
        alarm(UInt32(plan.fristBereit.rounded(.up)))
        let fristEnde = start + plan.fristBereit
        /// Restzeit für Warteschritte; 0,3 s Abstand, damit „fehler“ noch vor dem alarm geschrieben wird.
        func rest() -> Double { max(0, fristEnde - jetzt() - 0.3) }

        // 2. Plan prüfen — reine Rechnung, keine Bildschirmabfrage.
        guard plan.fristBehalten.isFinite, plan.fristBehalten > 0, plan.fristBehalten <= 600 else {
            fehler("Plan: fristBehalten \(plan.fristBehalten) außerhalb (0, 600] s")
        }
        guard plan.pulsGrenze.isFinite, plan.pulsGrenze > 0, plan.pulsGrenze <= 60 else {
            fehler("Plan: pulsGrenze \(plan.pulsGrenze) außerhalb (0, 60] s")
        }
        guard Set(plan.bestehende.map(\.id)).count == plan.bestehende.count else { fehler("Plan: bestehende IDs doppelt") }
        let hauptNeu = plan.neu.filter { $0.ursprung == .zero }
        let hauptBestehend = plan.bestehende.filter { $0.ursprung == .zero }
        guard hauptNeu.count + hauptBestehend.count == 1 else {
            fehler("Plan: genau ein Eintrag muss am Ursprung (0,0) liegen (Hauptbildschirm), es sind \(hauptNeu.count + hauptBestehend.count)")
        }
        let aufbauPause = Startfristen.aufbauPause(bereiche: plan.neu.count)
        Protokoll.schreibe("dienst: Plan erhalten — \(plan.neu.count) neu, \(plan.bestehende.count) bestehend, "
                           + "Fristen bereit \(plan.fristBereit) s, behalten \(plan.fristBehalten) s, Puls \(plan.pulsGrenze) s"
                           + (aufbauPause > 0 ? " — Aufbau einzeln, Pause \(String(format: "%g", aufbauPause)) s" : ""))

        // 3. Anlegen (alle). Erst ab hier dürfen Bildschirme abgefragt werden.
        let gedachte = GedachteBildschirme()
        festgehalten = gedachte
        rueckweg = plan.rueckweg
        let ids: [Int: CGDirectDisplayID]
        do {
            ids = try gedachte.anlegen(plan.neu, produkt: Kennung.produktBereich, name: "DisplayQuad", pause: aufbauPause)
        } catch {
            eigene = Set(gedachte.ids.values)
            fehler("\(error)")
        }
        eigene = Set(ids.values)

        // 4. Warten, bis die neuen aktiv sind; aktive ID-Menge muss genau dem Plan entsprechen.
        guard Anordnung.warteAktiv(Array(ids.values), hoechstens: rest()) else {
            fehler("die neuen Bildschirme wurden nicht aktiv (\(ids.values.sorted()))")
        }
        let sollIDs = Set(plan.bestehende.map(\.id)).union(ids.values)
        monitorVon = Dictionary((plan.geteilte ?? []).flatMap { g in g.bereiche.compactMap { n in ids[n].map { ($0, g.monitor) } } },
                                uniquingKeysWith: { a, _ in a })
        kennungen = Dictionary(uniqueKeysWithValues: sollIDs.compactMap { id in Schreibtischliste.kennung(id).map { (id, $0) } })
        guard let aktiv = aktiveIDs() else { fehler("aktive Bildschirme nicht lesbar") }
        guard Set(aktiv) == sollIDs else {
            fehler("aktive Bildschirme weichen vom Plan ab: fehlen \(sollIDs.subtracting(aktiv).sorted()), "
                   + "zusätzlich \(Set(aktiv).subtracting(sollIDs).sorted())")
        }

        // 5. Je neuem Bildschirm: Modusliste protokollieren; bei Faktor 2 den Retina-Modus suchen.
        var modi: [CGDirectDisplayID: CGDisplayMode] = [:]
        for eintrag in plan.neu.sorted(by: { $0.nummer < $1.nummer }) {
            let id = ids[eintrag.nummer]!
            var modus: CGDisplayMode?
            if eintrag.faktor == 2 {
                modus = Anordnung.retinaModus(id, punkte: eintrag.punkte, pixel: eintrag.pixel, hoechstens: rest())
            }
            let liste = Anordnung.modusListe(id)
            diagnose("Modusliste Bereich \(eintrag.nummer) (ID \(id)): "
                     + (liste.isEmpty ? "LEER" : "\(liste.count) Modi: " + liste.joined(separator: "; ")))
            if eintrag.faktor == 2 {
                guard let modus else {
                    fehler("kein Retina-Modus \(Int(eintrag.punkte.width))×\(Int(eintrag.punkte.height)) Pt / "
                           + "\(Int(eintrag.pixel.width))×\(Int(eintrag.pixel.height)) Px für Bereich \(eintrag.nummer) (ID \(id))")
                }
                modi[id] = modus
            }
        }

        let angelegtZeit = jetzt()
        // Nicht zustellbar heißt App weg: Das merkt „bereit“.
        if !schreibeMeldung(.angelegt) { Protokoll.schreibe("dienst: „angelegt“ nicht zustellbar") }

        // 6./7. Lage setzen und prüfen, dabei die Schreibtische umziehen (Umzug.swift).
        let lage: Umzug.Ergebnis
        do {
            lage = try Umzug.umstellen(plan: plan, ids: ids, modi: modi, alleIDs: sollIDs, kennungen: kennungen, ab: angelegtZeit, rest: rest)
        } catch {
            fehler("\(error)")
        }
        for eintrag in plan.neu.sorted(by: { $0.nummer < $1.nummer }) {
            let id = ids[eintrag.nummer]!
            diagnose("aktiv Bereich \(eintrag.nummer) (ID \(id)): \(modusText(id)) bei \(rahmenText(CGDisplayBounds(id)))"
                     + (id == lage.hauptID ? " · Hauptbildschirm" : ""))
        }

        // 8. „bereit“ schreiben, DANACH den Aufbau-Alarm abschalten.
        let dauerMs = Int(((jetzt() - start) * 1000).rounded())
        guard schreibeMeldung(.bereit(ids: ids, dauerMs: dauerMs, hauptBereich: lage.hauptBereich, umgezogen: lage.umgezogen,
                                      vollbildImPark: lage.vollbildImPark)) else { ende(nil, "„bereit“ nicht zustellbar (App weg)") }
        alarm(0)
        Protokoll.schreibe("dienst: bereit nach \(dauerMs) ms — \(ids.keys.sorted().map { "\($0)→\(ids[$0]!)" }.joined(separator: ", "))")

        // 9. Halten: stdin lesen (poll 100 ms), erst alle vollständigen Zeilen, dann die Fristen (ab „bereit“).
        let bereitZeit = jetzt()
        var letzterPuls = bereitZeit
        var behalten = false
        var weichfolge = Weichfolge()
        let dekodierer = JSONDecoder()
        /// Alle vollständigen Zeilen im Puffer der Reihe nach auswerten — in jeder Runde UND im EOF-Zweig vor dem Abzweigen
        /// (die App schreibt `nurFreigeben` und schließt die Eingabe unmittelbar danach; beides kommt oft im selben Durchgang).
        func verarbeiteZeilen() {
            while let zeile = leser.naechste() {
                if zeile.trimmingCharacters(in: .whitespaces).isEmpty { continue }
                guard let befehl = try? dekodierer.decode(Halterbefehl.self, from: Data(zeile.utf8)) else {
                    Protokoll.schreibe("dienst: unlesbare Zeile ignoriert: \(zeile.prefix(200))")
                    continue
                }
                switch befehl {
                case .puls: letzterPuls = jetzt()
                case .behalten:
                    if !behalten { Protokoll.schreibe("dienst: behalten nach \(sek(jetzt() - bereitZeit))") }
                    behalten = true
                case .nurFreigeben(let mitHeim):
                    nurFreigeben = true
                    heim = mitHeim
                    Protokoll.schreibe("dienst: nurFreigeben gemerkt, Vollbilder \(mitHeim ? "heim" : "bleiben")")
                case .lage(let runde, let soll, let neuerRueckweg):
                    // Der Rückweg muss jeden echten Bildschirm der Soll-Lage genau einmal nennen, sonst bliebe er beim Räumen liegen.
                    let rueckIDs = Set(neuerRueckweg.map(\.id))
                    let brauchbar = neuerRueckweg.filter { $0.ursprung == .zero }.count == 1 && rueckIDs.count == neuerRueckweg.count
                        && Set(echte(soll.map(\.id))).isSubset(of: rueckIDs)
                    let grund = brauchbar ? stelleUm(runde: runde, soll: soll) : "Rückweg unbrauchbar"
                    if grund == nil { rueckweg = neuerRueckweg }
                    if !schreibeMeldung(grund.map { .stehtNicht(runde: runde, grund: $0) } ?? .steht(runde: runde)) {
                        Protokoll.schreibe("dienst: lage \(runde): Antwort nicht zustellbar")
                    }
                    if grund == nil {
                        let sollIDs = Set(soll.map(\.id))
                        weichfolge.merke(gedachte.ids.filter { !sollIDs.contains($0.value) }, ab: jetzt())
                    }
                    letzterPuls = jetzt()   // sonst hielte er die eigene Wartezeit für einen Hänger der App
                }
            }
        }
        while true {
            alarm(20)   // Wächter auch nach „bereit“: Steht diese Schleife länger als 20 s, beendet SIGALRM den Halter (Gegenlese 0b2)
            var pfd = pollfd(fd: 0, events: Int16(POLLIN), revents: 0)
            let bereit = poll(&pfd, 1, 100)
            if bereit < 0 && errno != EINTR { ende(nil, "poll auf stdin: errno \(errno)") }
            if bereit > 0 {
                // POLLNVAL = der Deskriptor selbst ist ungültig (nicht: die App hat die Eingabe geschlossen).
                if pfd.revents & Int16(POLLNVAL) != 0 { ende(nil, "stdin ungültig (POLLNVAL)") }
                // Alles lesen, was gerade ansteht (höchstens 16 Blöcke je Runde). Eine geschlossene Eingabe meldet poll
                // als POLLHUP (ggf. mit POLLIN); auch dann wird hier gelesen, und read() liefert 0 → EOF-Zweig.
                var runden = 0
                repeat {
                    let n = lies(fd: 0, in: &leser)
                    if n == 0 {
                        // Zuerst die schon mitgelesenen Zeilen auswerten (z. B. `nurFreigeben` direkt vor dem Schließen).
                        verarbeiteZeilen()
                        ende(nil, "EOF auf stdin (Eingabe geschlossen\(behalten ? "" : ", ohne „behalten“"))")
                    }
                    if n < 0 {
                        if errno == EINTR || errno == EAGAIN { break }
                        ende(nil, "stdin nicht lesbar (errno \(errno))")
                    }
                    runden += 1
                    var noch = pollfd(fd: 0, events: Int16(POLLIN), revents: 0)
                    if poll(&noch, 1, 0) <= 0 { break }
                } while runden < 16
                verarbeiteZeilen()
            }
            _ = CFRunLoopRunInMode(CFRunLoopMode.defaultMode, 0, true)   // anstehende CG-Meldungen abarbeiten
            if weichfolge.beschaeftigt { weiche(&weichfolge) }
            let t = jetzt()
            if t - letzterPuls > plan.pulsGrenze {
                ende(.ende(.haenger), "kein Puls seit \(sek(t - letzterPuls))")
            }
            if !behalten && t - bereitZeit > plan.fristBehalten {
                ende(.ende(.nichtBestaetigt), "kein „behalten“ binnen \(sek(plan.fristBehalten))")
            }
        }
    }

    // MARK: Umstellen am lebenden Halter

    /// Befehl `lage`: EINE Umstellung ohne Modi, geprüft gegen `soll`. nil = steht, sonst der Grund. Räumt nie, endet nie.
    /// Weichende (eigene, die `soll` nicht nennt) stehen danach rechts daneben, damit die Hauptrolle auf einen wechselt, der bleibt.
    private static func stelleUm(runde: Int, soll: [Halterplan.Lage]) -> String? {
        let beginn = jetzt()
        func nicht(_ grund: String) -> String {
            Protokoll.schreibe("dienst: lage \(runde): steht nicht nach \(sek(jetzt() - beginn)): \(grund)")
            return grund
        }
        let sollIDs = Set(soll.map(\.id))
        let amUrsprung = soll.filter { $0.ursprung == .zero }
        guard sollIDs.count == soll.count, amUrsprung.count == 1 else { return nicht("Soll-Lage unbrauchbar (IDs doppelt oder nicht genau einer bei (0,0))") }
        guard let aktiv = frischAktive() else { return nicht("aktive Bildschirme nicht lesbar") }
        let weichende = eigene.subtracting(sollIDs)
        let uebrige = Set(aktiv).subtracting(weichende)
        guard uebrige == sollIDs else {
            return nicht("andere Bildschirme aktiv: fehlen \(sollIDs.subtracting(uebrige).sorted()), zusätzlich \(uebrige.subtracting(sollIDs).sorted())")
        }
        // Schlafen alle, hängt die Umstellung 10 s und scheitert (09.12.2026, Fehler 1014).
        guard !wache(echte(aktiv)).isEmpty else { return nicht("kein echter Bildschirm wach") }
        // Nur noch gehaltene und aktive: Eine verschwundene Nummer ließe die ganze Umstellung scheitern.
        let daneben = (festgehalten?.ids ?? [:]).sorted { $0.key < $1.key }.map(\.value).filter { weichende.contains($0) && aktiv.contains($0) }
        do {
            try Anordnung.setzen(ursprung: abraeumLage(rueckweg: soll, gedachte: daneben.map { (id: $0, groesse: CGDisplayBounds($0).size) }),
                                 modi: [:])
        } catch {
            return nicht("Umstellung fehlgeschlagen: \(error)")
        }
        let abweichungen = Anordnung.warteBisGleich(erwartet: rahmen(soll), pixel: [:], alleIDs: sollIDs, egal: weichende,
                                                    hauptID: amUrsprung[0].id,
                                                    hoechstens: gesperrt() ? 1 : 2, warte: Ereignispumpe.warte)
        // In der stehenden Teilung wird nichts umgehängt, nur festgehalten.
        Protokoll.schreibe("dienst: lage \(runde): Vollbilder \(vollbildText(liesLage()))")
        guard abweichungen.isEmpty else { return nicht("Abweichungen: " + abweichungen.joined(separator: "; ")) }
        Protokoll.schreibe("dienst: lage \(runde): steht nach \(sek(jetzt() - beginn)), Hauptbildschirm \(amUrsprung[0].id)"
                           + (daneben.isEmpty ? "" : ", weichen: \(daneben)"))
        return nil
    }

    /// Eine Runde der Halteschleife, solange ein Bereich weichen soll: kurz pumpen (sonst sieht der Prozess das Verschwinden
    /// nie), dann höchstens eine Tat. Wartet nie auf das Verschwinden, damit Befehle und Eingabe-Ende sofort durchkommen.
    /// Unter der Sperre keine neue Freigabe: Jede Bildschirmänderung beim Aufbau des Sperrbildschirms verzögert das Kennwortfeld (V5).
    private static func weiche(_ folge: inout Weichfolge) {
        Ereignispumpe.einschalten()
        Ereignispumpe.warte(0.05)
        let aktiv = aktiveIDs()
        switch folge.schritt(jetzt: jetzt(), aktive: aktiv, wach: !gesperrt() && !wache(echte(aktiv ?? [])).isEmpty) {
        case .nichts: break
        case .freigeben(let nummer, let id):
            festgehalten?.freigeben(nummer: nummer)
            Protokoll.schreibe("dienst: weicht: Bereich \(nummer) (ID \(id)) freigegeben")
        case .weg(let nummer, let id, let nach):
            Protokoll.schreibe("dienst: weicht: Bereich \(nummer) (ID \(id)) weg nach \(sek(nach))")
        case .haengt(let nummer, let id):
            Protokoll.schreibe("dienst: weicht: Bereich \(nummer) (ID \(id)) nach \(Int(Weichfolge.haengerAb)) s noch da")
        }
    }

    // MARK: Räumen

    /// Der EINE Abbau, nur aus `ende` (dort steht schon der Alarm für Umstellen und Prüfen; die Meldung ist raus).
    /// Hier NIE `fehler()`/`ende()` rufen und NICHTS auf stdout schreiben (JSON-Leitung zur App) — nur ins Protokoll.
    private static func raeumen(_ bereiche: [Int: CGDirectDisplayID]) -> Never {
        let beginn = jetzt()
        Protokoll.schreibe("dienst: abräumen beginnt — \(bereiche.count) Bereiche" + (nurFreigeben ? ", nur freigeben" : ""))
        // EIN Soll für Umstellung und Netz: Nach den ersten Griffen liegen die Vollbilder absichtlich anders.
        var soll: [UInt64: UInt32] = [:]
        if heim, !monitorVon.isEmpty, Schreibtischliste.kannHaengen {
            let lage = liesLage()
            if let lage { soll = Schreibtische.plaetzeBeimBeenden(lage, monitorVon: monitorVon) }
            Protokoll.schreibe("dienst: abräumen: Vollbilder \(vollbildText(lage)), Soll "
                               + "\(soll.sorted { $0.key < $1.key }.map { "\($0.key) nach \($0.value)" })")
        }
        let (einzeln, tauschOffen) = nurFreigeben ? (false, false) : echteZurueck(bereiche, beginn: beginn, soll: soll)
        // Käme der Tausch noch, machte er das Umhängen rückgängig.
        if tauschOffen { Protokoll.schreibe("dienst: abräumen: Tausch nicht gesehen — Vollbilder bleiben, wo sie sind") } else { netz(soll) }

        let grenze = Startfristen.abbauStaffel(bereiche: bereiche.count)
        alarm(UInt32(grenze.rounded(.up)))
        let ergebnis = freigeben(bereiche, einzeln: einzeln, alarmEnde: jetzt() + grenze)
        // Der Fensterdienst räumt nach dem Verschwinden noch bis 0,4 s; endet der Halter vorher, steht das Bild.
        Anordnung.pause(1, warte: Ereignispumpe.warte)
        Protokoll.schreibe("dienst: abräumen fertig nach \(sek(jetzt() - beginn)) — \(ergebnis)")
        exit(0)
    }

    /// Was nicht auf seinem Soll liegt, ohne Umstellung direkt dorthin hängen, nie zeigen. Im Ruhezustand der einzige Weg, sonst das
    /// Netz für alles, was `echteZurueck` nicht oder nur halb geschafft hat.
    private static func netz(_ soll: [UInt64: UInt32]) {
        guard !soll.isEmpty else { return }
        guard let lage = liesLage() else {
            Protokoll.schreibe("dienst: abräumen: Schreibtische nicht lesbar — nichts umgehängt")
            return
        }
        let haupt = CGMainDisplayID()
        haenge(Schreibtische.griffe(lage, soll: soll, vorn: [], jetzt: haupt, dann: haupt, bewegt: []))
    }

    private static func haenge(_ griffe: [Schreibtische.Griff]) {
        guard !griffe.isEmpty else { return }
        // Ohne die Ereignispumpe: Die Liste der Schreibtische braucht sie nicht, und ihr Start dauerte unter Last bis 1,8 s.
        Umzug.fuehreAus(griffe, kennungen: kennungen, hoechstens: 1)
    }

    /// Echte Bildschirme in EINER Umstellung auf den Rückweg, die lebenden Bereiche daneben; davor die Vollbilder so hängen, dass sie
    /// danach auf `soll` liegen. Ein Fehlschlag hält das Räumen nicht auf.
    /// `einzeln` false = alle Bereiche zugleich freigeben (kein Rückweg, niemand wach, Kennwortfeld auf einem Bereich).
    /// `tauschOffen` = die Hauptrolle hat gewechselt, der Tausch der Schreibtische war aber nicht zu sehen.
    private static func echteZurueck(_ bereiche: [Int: CGDirectDisplayID], beginn: Double,
                                     soll: [UInt64: UInt32]) -> (einzeln: Bool, tauschOffen: Bool) {
        guard let rueckweg, !rueckweg.isEmpty else {
            Protokoll.schreibe("dienst: abräumen: kein Rückweg im Plan — nur freigeben")
            return (false, false)
        }
        guard let aktiv = frischAktive() else {
            Protokoll.schreibe("dienst: abräumen: aktive Bildschirme nicht lesbar — nur freigeben")
            return (false, false)
        }
        // Im Schlaf hängt eine Umstellung 10 s, und macOS merkt das Entfernen nur vor (gemessen 09. und 11.12.2026).
        let echte = echte(aktiv)
        guard !wache(echte).isEmpty else {
            Protokoll.schreibe("dienst: abräumen: kein echter Bildschirm aktiv und wach — nur freigeben")
            return (false, false)
        }
        let bekannt = Set(rueckweg.map(\.id))
        let neue = echte.filter { !bekannt.contains($0) }.map { id in
            Halterplan.Lage(id: id, ursprung: CGDisplayBounds(id).origin, groesse: CGDisplayBounds(id).size)
        }
        if !neue.isEmpty, echte.contains(CGMainDisplayID()) {
            Protokoll.schreibe("dienst: abräumen: Bildschirm dazugekommen \(neue.map(\.id)), Hauptbildschirm ist ein echter — Umstellung entfällt")
            return (true, false)
        }

        let ziel = restlage(rueckweg: rueckweg, vorhandene: Set(echte).intersection(bekannt), neue: neue)
        var tauschOffen = false
        if let haupt = ziel.first(where: { $0.ursprung == .zero }) {
            let bisher = CGMainDisplayID()
            var lage = soll.isEmpty ? nil : liesLage()
            let griffe = lage.map { Schreibtische.griffe($0, soll: soll, vorn: [], jetzt: bisher, dann: haupt.id, bewegt: []) } ?? []
            if !griffe.isEmpty {
                haenge(griffe)
                lage = liesLage()        // Vergleichsstand für den Tausch
            }
            // Nur aktive Bereiche: Mitten im Anlegen kann einer noch fehlen, seine Nummer ließe die ganze Umstellung scheitern.
            let lebende = bereiche.sorted { $0.key < $1.key }.map(\.value).filter(aktiv.contains)
            do {
                try Anordnung.setzen(ursprung: abraeumLage(rueckweg: ziel, gedachte: lebende.map { (id: $0, groesse: CGDisplayBounds($0).size) }),
                                     modi: [:])
                Protokoll.schreibe("dienst: abräumen: Umstellung gesetzt nach \(sek(jetzt() - beginn))")
                let abweichungen = Anordnung.warteBisGleich(erwartet: rahmen(ziel), pixel: [:], alleIDs: Set(ziel.map(\.id)).union(lebende),
                                                            egal: eigene.subtracting(bereiche.values),   // schon freigegeben, vielleicht noch zu sehen
                                                            hauptID: haupt.id,
                                                            // Tausch und Netz (je 1 s) müssen danach noch in den Alarm passen.
                                                            hoechstens: min(3, max(0.2, Startfristen.umstellenBeimAbbau - 3 - (jetzt() - beginn))),
                                                            warte: Ereignispumpe.warte)
                Protokoll.schreibe(abweichungen.isEmpty
                    ? "dienst: abräumen: echte Bildschirme gleich nach \(sek(jetzt() - beginn))"
                    : "dienst: abräumen: Abweichungen nach \(sek(jetzt() - beginn)): " + abweichungen.joined(separator: "; "))
            } catch {
                Protokoll.schreibe("dienst: abräumen: Umstellung fehlgeschlagen nach \(sek(jetzt() - beginn)): \(error)")
            }
            // Gefragt ist die wirkliche Rolle: Auch eine Umstellung mit Abweichungen kann sie vergeben haben.
            let jetziger = CGMainDisplayID()
            if !soll.isEmpty, jetziger != bisher {
                tauschOffen = !(lage.map { Umzug.warteAufTausch(bisher, jetziger, vorher: $0, hoechstens: 1,
                                                                namen: Umzug.namen(kennungen)).0 } ?? false)
                Protokoll.schreibe("dienst: abräumen: Hauptbildschirm \(bisher) → \(jetziger), Schreibtische "
                                   + "\(tauschOffen ? "NICHT GETAUSCHT" : "getauscht") nach \(sek(jetzt() - beginn))")
            }
        } else {
            Protokoll.schreibe("dienst: abräumen: keine Lage mit Hauptbildschirm für \(echte) — ohne Umstellung")
        }

        // Unter der Sperre liegt das Kennwortfeld auf dem Hauptbildschirm: Ist der noch ein Bereich, muss er sofort weg.
        if !echte.contains(CGMainDisplayID()), gesperrt() {
            Protokoll.schreibe("dienst: abräumen: gesperrt, Hauptbildschirm ist noch ein Bereich — alle zugleich")
            return (false, tauschOffen)
        }
        return (true, tauschOffen)
    }

    /// Gibt alle Bereiche frei und wartet, bis sie weg sind: ab `einzelnAbbauAb` einzeln, höchste Nummer zuerst, sonst (und
    /// nach einem Hänger der Rest) zugleich. Liefert den Text für die Schlusszeile.
    private static func freigeben(_ bereiche: [Int: CGDirectDisplayID], einzeln: Bool, alarmEnde: Double) -> String {
        let n = bereiche.count
        var offen = bereiche                     // noch nicht als verschwunden gesehen
        Ereignispumpe.einschalten()              // sonst sieht der Prozess das Verschwinden nie (gemessen 10.12.2026)

        if einzeln, n >= Startfristen.einzelnAbbauAb {
            let beginn = jetzt()
            let pause = Startfristen.abbauPause(bereiche: n)
            Protokoll.schreibe("dienst: Staffel beginnt — \(n) Bereiche, Alarm \(Int((alarmEnde - beginn).rounded())) s, Pause \(String(format: "%g", pause)) s")
            for (nummer, id) in bereiche.sorted(by: { $0.key > $1.key }) {
                festgehalten?.freigeben(nummer: nummer)
                let frei = jetzt()
                Protokoll.schreibe("dienst: Staffel: Bereich \(nummer) (ID \(id)) freigegeben")
                let stand = Anordnung.warteWeg([id], hoechstens: Startfristen.abbauWartenHoechstens, warte: Ereignispumpe.warte)
                guard stand == .weg else {
                    Protokoll.schreibe("dienst: Staffel abgebrochen: Bereich \(nummer) (ID \(id)) nach \(sek(jetzt() - frei)): \(stand)")
                    break
                }
                offen[nummer] = nil
                Protokoll.schreibe("dienst: Staffel: Bereich \(nummer) (ID \(id)) weg nach \(sek(jetzt() - frei))")
                if !offen.isEmpty { Anordnung.pause(pause, warte: Ereignispumpe.warte) }
            }
            Protokoll.schreibe("dienst: Staffel fertig nach \(sek(jetzt() - beginn)) (\(n - offen.count) von \(n))")
            if offen.isEmpty { return "Staffel \(n) von \(n) — alle einzeln weg" }
        }

        let beginn = jetzt()
        for nummer in offen.keys { festgehalten?.freigeben(nummer: nummer) }   // ein Hänger ist schon freigegeben: harmlos
        // Der Alarm muss Schlussruhe (1 s) und Reserve (1 s) noch hergeben.
        let hoechstens = max(0, min(Startfristen.abbauWartenHoechstens + Double(offen.count), alarmEnde - beginn - 2))
        Protokoll.schreibe("dienst: abräumen: \(offen.count) Bereiche zugleich freigegeben, warte höchstens \(sek(hoechstens))")
        let stand = Anordnung.warteWeg(Set(offen.values), hoechstens: hoechstens, warte: Ereignispumpe.warte)
        return stand == .weg ? "alle weg nach \(sek(jetzt() - beginn))"
                             : "nach \(sek(jetzt() - beginn)) \(stand); Prozess-Ende entfernt den Rest"
    }

    // MARK: Helfer (nur nach dem Anlegen)

    /// Aktive Bildschirme, nachdem anstehende Meldungen abgearbeitet sind: Ohne Pumpe bleibt die Liste im Halter auf dem alten
    /// Stand, wenn Bildschirme verschwinden (gemessen 10.12.2026 an eigenen Bereichen; bei Deckel und Kabel ebenso zu erwarten).
    private static func frischAktive() -> [CGDirectDisplayID]? {
        Ereignispumpe.einschalten()
        Ereignispumpe.warte(0.2)
        return aktiveIDs()
    }

    /// Ohne alle gedachten, auch ohne den Platzhalter aus `stoss` (eigener Prozess): Er gälte beim Räumen sonst als neuer Monitor.
    private static func echte(_ aktiv: [CGDirectDisplayID]) -> [CGDirectDisplayID] {
        aktiv.filter { !eigene.contains($0) && CGDisplayVendorNumber($0) != Kennung.hersteller }
    }

    /// `== 0`, nicht „ungleich wahr“: Verschwundene Nummern können −1 liefern.
    private static func wache(_ ids: [CGDirectDisplayID]) -> [CGDirectDisplayID] { ids.filter { CGDisplayIsAsleep($0) == 0 } }

    /// Nur die Schreibtische, ohne Fenster; mit den gemerkten Kennungen, damit es auch im Schlaf geht.
    private static func liesLage() -> Schreibtischlage? { Schreibtischliste.lies(mitFenstern: false, namen: Umzug.namen(kennungen)) }

    private static func vollbildText(_ lage: Schreibtischlage?) -> String {
        guard let lage else { return "nicht lesbar" }
        let texte = lage.sorted { $0.key < $1.key }.flatMap { id, satz in
            satz.filter(\.istVollbild).map { "\($0.id)\($0.istSichtbar ? "*" : "") auf \(id)" }
        }
        return texte.isEmpty ? "keine" : texte.joined(separator: ", ")
    }

    private static func rahmen(_ lagen: [Halterplan.Lage]) -> [CGDirectDisplayID: CGRect] {
        Dictionary(lagen.map { ($0.id, CGRect(origin: $0.ursprung, size: $0.groesse)) }, uniquingKeysWith: { a, _ in a })
    }

    static func gesperrt() -> Bool {
        let d = CGSessionCopyCurrentDictionary() as? [String: Any]
        return (d?["CGSSessionScreenIsLocked"] as? NSNumber)?.boolValue ?? false
    }
}

// MARK: - halte (nur Proben)

/// EIN gedachter Platzhalter-Monitor (Produkt `Kennung.produktPlatzhalter`, Nummer 9, Name „Platzhalter“,
/// Millimeter 0,2646 × Pixel, 60 Hz), Retina wie `dienst`; druckt UUID und Ursprung, hält ihn, endet nach s Sekunden.
enum Halte {

    static func laufen(_ argumente: [String]) -> Never {
        let optionen = leseOptionen(argumente, werte: ["--punkte", "--dauer"], schalter: ["--ohne-bildpruefung"])
        guard let groesse = optionen.werte["--punkte"].flatMap(leseGroesse) else { abbruch("--punkte: Form BxH@f, f = 1 oder 2") }
        guard let dauer = optionen.werte["--dauer"].flatMap({ leseSekunden($0, bis: 300) }) else {
            abbruch("--dauer: Sekunden > 0 und ≤ 300")
        }
        signal(SIGTERM, SIG_DFL)
        signal(SIGALRM, SIG_DFL)
        signaleFreigeben()
        // Rückhalt: spätestens 15 s nach der Haltezeit ist der Prozess weg, auch wenn ein Systemaufruf hängt.
        alarm(UInt32(dauer.rounded(.up)) + 15)
        let start = jetzt()

        let punkte = groesse.punkte
        let pixel = CGSize(width: punkte.width * CGFloat(groesse.faktor), height: punkte.height * CGFloat(groesse.faktor))
        let eintrag = Halterplan.Neu(
            nummer: 9, punkte: punkte, pixel: pixel, faktor: groesse.faktor, bildrate: 60,
            millimeter: CGSize(width: pixel.width * 0.2646, height: pixel.height * 0.2646), ursprung: .zero)

        // Vor dem Anlegen KEINE Bildschirmabfrage.
        let gedachte = GedachteBildschirme()
        let id: CGDirectDisplayID
        do {
            guard let angelegt = try gedachte.anlegen([eintrag], produkt: Kennung.produktPlatzhalter, name: "Platzhalter")[9] else {
                abbruch("Platzhalter nicht angelegt", code: 1)
            }
            id = angelegt
        } catch {
            abbruch("\(error)", code: 1)
        }
        guard Anordnung.warteAktiv([id], hoechstens: 4) else { abbruch("Platzhalter (ID \(id)) wurde nicht aktiv", code: 1) }

        if groesse.faktor == 2 {
            let modus = Anordnung.retinaModus(id, punkte: punkte, pixel: pixel)
            let liste = Anordnung.modusListe(id)
            ausgabe("Modusliste: " + (liste.isEmpty ? "LEER" : "\(liste.count) Modi: " + liste.joined(separator: "; ")))
            guard let modus else {
                abbruch("kein Retina-Modus \(Int(punkte.width))×\(Int(punkte.height)) Pt / \(Int(pixel.width))×\(Int(pixel.height)) Px", code: 1)
            }
            do {
                try Anordnung.setzen(ursprung: [:], modi: [id: modus])
            } catch {
                abbruch("Retina-Modus nicht setzbar: \(error)", code: 1)
            }
            let frist = jetzt() + 3
            while CGDisplayBounds(id).size != punkte && jetzt() < frist { warteKurz(0.1) }
            if CGDisplayBounds(id).size != punkte {
                ausgabe("WARNUNG: Größe \(rahmenText(CGDisplayBounds(id))) statt \(Int(punkte.width))×\(Int(punkte.height)) Pt")
            }
        }

        let uuid = Anordnung.messen().first { $0.id == id }?.uuid ?? ""
        let rahmen = CGDisplayBounds(id)
        ausgabe("UUID=\(uuid)")
        ausgabe("ID=\(id)")
        ausgabe("Ursprung=\(punktText(rahmen.origin))")
        ausgabe("Rahmen=\(rahmenText(rahmen)) · \(modusText(id))")
        ausgabe("halte den Platzhalter bis \(sek(dauer)) nach dem Start (PID \(getpid()))")
        Protokoll.schreibe("halte: Platzhalter ID \(id) UUID \(uuid) \(rahmenText(rahmen))")

        // Bildprüfung „während“: nur wenn bis --dauer noch ≥ 3,5 s bleiben. `halte` hält IMMER bis --dauer; die
        // Prüfung „danach“ macht der Aufrufer (das Ende von `halte` ist sein Prozess-Ende).
        var pruefer: Prueflauf?
        var bild: Bildbefund?
        if !optionen.schalter.contains("--ohne-bildpruefung") {
            if start + dauer - jetzt() >= 3.5 {
                pruefer = Prueflauf.starte(sekunden: 2)
                if pruefer == nil { ausgabe("WARNUNG: BILD (während): Prüfer fehlt") }
            } else {
                ausgabe("BILD (während): übersprungen (Restzeit unter 3,5 s)")
            }
        }

        while jetzt() < start + dauer {
            if let lauf = pruefer, let e = lauf.fertig() {
                pruefer = nil
                bild = e.befund
                meldeBildbefund(phase: "während", e)
            }
            warteKurz(0.2)
        }
        if let lauf = pruefer {
            if let e = lauf.fertig() {
                bild = e.befund
                meldeBildbefund(phase: "während", e)
            } else {
                lauf.abbrechen()
                ausgabe("WARNUNG: BILD (während): abgebrochen")
            }
            pruefer = nil
        }
        withExtendedLifetime(gedachte) {}
        ausgabe("halte: Ende nach \(sek(jetzt() - start)) — macOS entfernt den Platzhalter")
        Protokoll.schreibe("halte: Ende")
        exit(bild == .eingefroren ? 12 : 0)
    }
}

/// SIGTERM und SIGALRM dürfen nicht blockiert sein — eine vom Elternprozess geerbte Signal-Maske würde sonst
/// `alarm()` und das Beenden durch die App wirkungslos machen (Gegenlese 0b2).
func signaleFreigeben() {
    var maske = sigset_t()
    sigemptyset(&maske)
    sigaddset(&maske, SIGTERM)
    sigaddset(&maske, SIGALRM)
    sigprocmask(SIG_UNBLOCK, &maske, nil)
}
