// Umzug.swift — Schritt 6 und 7 des Halters: Lage setzen und prüfen, dabei die Schreibtische (Vollbilder, Fenster dahinter)
// geteilter Monitore in einen ihrer Bereiche umziehen (plaene/ohne-warnseite.md, Baustein H). Läuft zwischen „angelegt“ und
// „bereit“; wirft, wenn die Lage nicht stimmt — aufgeräumt wird dann im Dienst.
// Regelweg (plaene/vollbild-platz-stufe1.md): jedes Vollbild umhängen, dann EINE Umstellung. Wechselt dabei der Hauptbildschirm,
// tauschen alter und neuer ihren ganzen Schreibtisch-Satz; die Rechnung (`Schreibtische`) hat das schon berücksichtigt.
// Ersatzweg, wenn das Umhängen fehlt oder nicht wirkt: der Kreis, der nur diesen Tausch nutzt, mit einer Umstellung je Wechsel.

import CoreGraphics
import Foundation
import TeilerKit
import TeilerSystem

enum Umzug {

    struct Ergebnis {
        var hauptID: CGDirectDisplayID
        var hauptBereich: Int?                       // nil = ein ungeteilter Monitor ist Hauptbildschirm
        var umgezogen: [CGDirectDisplayID] = []      // geteilte Monitore, deren Vollbilder (im Kreis: Schreibtische) umgezogen sind
        var vollbildImPark = 0
    }

    struct Fehler: Error, CustomStringConvertible {
        var description: String
        init(_ text: String) { description = text }
    }

    /// - Parameters:
    ///   - ids: Bereichsnummer → Bildschirm-ID · `modi`: Retina-Modi der neuen (nur für die erste Umstellung)
    ///   - alleIDs: alle Bildschirme, die aktiv sein müssen · `kennungen`: ihre Kennungen
    ///   - ab: Zeitpunkt, zu dem „angelegt“ gemeldet wurde · `rest`: Restzeit bis zur Startfrist
    /// Ohne `plan.geteilte` oder ohne lesbare Schreibtische: eine Umstellung auf die Lage des Plans, sonst nichts.
    static func umstellen(plan: Halterplan, ids: [Int: CGDirectDisplayID], modi: [CGDirectDisplayID: CGDisplayMode],
                          alleIDs: Set<CGDirectDisplayID>, kennungen: [CGDirectDisplayID: String], ab: Double,
                          rest: () -> Double) throws -> Ergebnis {
        // Lage des Plans: neue Bereiche UND alle bestehenden ausdrücklich auf ihrem Ursprung.
        var rahmen: [CGDirectDisplayID: CGRect] = [:]
        var pixel: [CGDirectDisplayID: CGSize] = [:]
        for eintrag in plan.neu {
            let id = ids[eintrag.nummer]!
            rahmen[id] = CGRect(origin: eintrag.ursprung, size: eintrag.punkte)
            pixel[id] = eintrag.pixel
        }
        for lage in plan.bestehende { rahmen[lage.id] = CGRect(origin: lage.ursprung, size: lage.groesse) }
        let hauptNeu = plan.neu.first { $0.ursprung == .zero }
        guard let planHaupt = hauptNeu.flatMap({ ids[$0.nummer] }) ?? plan.bestehende.first(where: { $0.ursprung == .zero })?.id else {
            throw Fehler("Plan ohne Hauptbildschirm")
        }

        /// EINE Umstellung: alles um denselben Betrag, sodass `haupt` bei (0,0) liegt; danach geprüft (Rahmen, Pixel der neuen,
        /// aktive Menge, Hauptbildschirm, keine Spiegelung).
        func stelle(haupt: CGDirectDisplayID, modi: [CGDirectDisplayID: CGDisplayMode] = [:]) throws {
            guard let ziel = Schreibtische.verschoben(rahmen, haupt: haupt) else { throw Fehler("Hauptbildschirm \(haupt) steht nicht im Plan") }
            // Träfe der Startalarm mitten in die Umstellung, fielen die Bereiche hart weg; ein Fehler räumt geordnet.
            guard rest() > 1.5 else { throw Fehler("Startfrist fast abgelaufen") }
            do {
                try Anordnung.setzen(ursprung: ziel.mapValues(\.origin), modi: modi)
            } catch {
                throw Fehler("Umstellung fehlgeschlagen: \(error)")
            }
            let abweichungen = Anordnung.warteBisGleich(erwartet: ziel, pixel: pixel, alleIDs: alleIDs, hauptID: haupt, hoechstens: rest())
            guard abweichungen.isEmpty else { throw Fehler("Anordnung weicht vom Plan ab: " + abweichungen.joined(separator: "; ")) }
        }

        // Das ruhige Lesen braucht meist 0,6 bis 1,3 s (unter Last gemessen bis 4,2 s), danach muss noch umgestellt werden: Lieber hier
        // geordnet räumen als mitten darin vom Startalarm getroffen.
        guard rest() > 2.5 else { throw Fehler("Startfrist fast abgelaufen") }
        guard let geteilte = plan.geteilte, let ersteLage = liesRuhig(ab: ab) else {
            Protokoll.schreibe("umzug: keiner (\(plan.geteilte == nil ? "Plan ohne Zuordnung" : "Schreibtische nicht lesbar"))")
            try stelle(haupt: planHaupt, modi: modi)
            return Ergebnis(hauptID: planHaupt, hauptBereich: hauptNeu?.nummer)
        }

        let nummern = Dictionary(uniqueKeysWithValues: ids.map { ($1, $0) })
        func name(_ id: CGDirectDisplayID) -> String { nummern[id].map { "B\($0)" } ?? "M\(id)" }
        /// Je Bildschirm seine Schreibtische: `V` = Vollbild, `*` = sichtbar, in Klammern die Fensternummern.
        func text(_ lage: Schreibtischlage?) -> String {
            guard let lage else { return "nicht lesbar" }
            return lage.sorted { $0.key < $1.key }.map { id, satz in
                name(id) + ": " + satz.map { s in
                    "\(s.id)\(s.istVollbild ? "V" : "")\(s.istSichtbar ? "*" : "")"
                        + (s.fenster.isEmpty ? "" : "(\(s.fenster.map(String.init).joined(separator: ",")))")
                }.joined(separator: " ")
            }.joined(separator: " · ")
        }

        let teile = geteilte.map { g in
            Schreibtische.Teil(monitor: g.monitor, bereiche: g.bereiche.compactMap { ids[$0] }, hauptBereich: ids[g.hauptBereich] ?? 0,
                               vollbildBereich: g.vollbildBereich.flatMap { ids[$0] })
        }
        // Frisch gelesen: macOS vergibt die Rolle manchmal schon beim Anlegen (12.12.2026).
        let start = CGMainDisplayID()

        /// Der Regelweg. nil = umhängen geht nicht oder keines kam an; gezeigt und umgestellt ist dann noch nichts.
        func direkt() throws -> Ergebnis? {
            let wuensche = Dictionary((plan.vollbilder ?? []).compactMap { v in
                ids[v.bereich].map { (v.fenster, Schreibtische.Wunsch(bereich: $0, vorn: v.vorn)) }
            }, uniquingKeysWith: { a, _ in a })
            // `planHaupt` liegt im Plan bei (0,0): `rahmen` ist schon das Ziel der Umstellung.
            let bewegt = Set(rahmen.filter { CGDisplayBounds($0.key) != $0.value }.keys)
            let (soll, vorn) = Schreibtische.plaetzeBeimTeilen(ersteLage, teile: teile, wuensche: wuensche, jetzt: start, dann: planHaupt,
                                                               rahmen: rahmen)
            let griffe = Schreibtische.griffe(ersteLage, soll: soll, vorn: vorn, jetzt: start, dann: planHaupt, bewegt: bewegt)
            Protokoll.schreibe("umzug: gelesen — \(text(ersteLage))")
            Protokoll.schreibe("umzug: Hauptbildschirm \(name(start)) → \(name(planHaupt)), Soll "
                               + "\(soll.sorted { $0.key < $1.key }.map { "\($0.key) \(name($0.value))\(vorn.contains($0.key) ? " vorn" : "")" }), "
                               + "\(griffe.count) Griffe")
            if !griffe.isEmpty {
                // Solange nichts umgehängt ist, räumt ein Fehler ohne Umwege.
                guard rest() > 2 else { throw Fehler("Startfrist fast abgelaufen") }
                guard Schreibtischliste.kannHaengen else {
                    Protokoll.schreibe("umzug: Umhängen fehlt in diesem macOS — weiter im Kreis")
                    return nil
                }
                guard fuehreAus(griffe, kennungen: kennungen, hoechstens: min(2, rest() - 2)) else {
                    Protokoll.schreibe("umzug: kein Vollbild kam an — weiter im Kreis")
                    return nil
                }
            }
            // Vergleichsstand für den Tausch erst jetzt: Die Griffe haben die Sätze verändert.
            let vorTausch = Schreibtischliste.lies(mitFenstern: false) ?? ersteLage
            try stelle(haupt: planHaupt, modi: modi)
            if start != planHaupt {
                let (getauscht, _) = warteAufTausch(start, planHaupt, vorher: vorTausch, hoechstens: min(1, rest()))
                if !getauscht { Protokoll.schreibe("umzug: \(name(start)) → \(name(planHaupt)) NICHT GETAUSCHT") }
            }

            guard let danach = Schreibtischliste.lies(mitFenstern: false) else {
                Protokoll.schreibe("umzug: fertig — Hauptbildschirm \(name(planHaupt)), Schreibtische danach nicht lesbar")
                return Ergebnis(hauptID: planHaupt, hauptBereich: nummern[planHaupt])
            }
            for (id, ziel) in soll.sorted(by: { $0.key < $1.key }) {
                let ort = danach.first { $0.value.contains { $0.id == id } }
                let zuSehen = ort?.value.contains { $0.id == id && $0.istSichtbar } ?? false
                if ort?.key != ziel || (vorn.contains(id) && !zuSehen) {
                    Protokoll.schreibe("umzug: ABWEICHUNG Vollbild \(id): liegt auf \(ort.map { name($0.key) } ?? "keinem Bildschirm")"
                                       + "\(zuSehen ? "" : ", nicht zu sehen"), soll \(name(ziel))\(vorn.contains(id) ? " vorn" : "")")
                }
            }
            let ergebnis = Ergebnis(hauptID: planHaupt, hauptBereich: nummern[planHaupt],
                                    umgezogen: teile.map(\.monitor).filter {
                                        Schreibtische.vollbilder(ersteLage, auf: [$0]) > 0 && Schreibtische.vollbilder(danach, auf: [$0]) == 0
                                    },
                                    vollbildImPark: Schreibtische.vollbilder(danach, auf: teile.map(\.monitor)))
            Protokoll.schreibe("umzug: fertig — Hauptbildschirm \(name(planHaupt)), umgezogen \(ergebnis.umgezogen.map(name)), "
                               + "Vollbild im Park \(ergebnis.vollbildImPark) — \(text(danach))")
            return ergebnis
        }
        if let ergebnis = try direkt() { return ergebnis }

        // Ersatzweg: der Kreis über den Wechsel des Hauptbildschirms.
        let gelesen = Schreibtischliste.lies() ?? ersteLage
        var umzugsplan = Schreibtische.plane(lage: gelesen, start: start, planHaupt: planHaupt, teile: teile, rahmen: rahmen)
        Protokoll.schreibe("umzug: gelesen — \(text(gelesen))")
        Protokoll.schreibe("umzug: Hauptbildschirm \(name(start)), Plan \(name(planHaupt)), Weg "
                           + ([start] + umzugsplan.weg).map(name).joined(separator: " → ")
                           + ", Fälle \(umzugsplan.faelle.map { "\(name($0.monitor)) nach \(name($0.ziel))" })")

        // Mit Umzugsfall erst Modi und Endlage bei gleichem Hauptbildschirm, dann nur noch verschieben; ohne: eine Umstellung.
        var haupt = start
        var lage = gelesen, vorher = gelesen
        if !umzugsplan.faelle.isEmpty || umzugsplan.weg.isEmpty {
            try stelle(haupt: start, modi: modi)
            let frisch = Schreibtischliste.lies()
            lage = frisch ?? lage
            vorher = lage
            // Das Setzen der Modi kann Fenster und Vollbilder noch einmal bewegt haben: mit der frischen Belegung neu rechnen.
            // Ohne frische Auskunft kein Umzug, nur noch der geplante Hauptbildschirm.
            if !umzugsplan.faelle.isEmpty {
                umzugsplan = Schreibtische.plane(lage: lage, start: start, planHaupt: planHaupt, teile: frisch == nil ? [] : teile, rahmen: rahmen)
            }
            Protokoll.schreibe("umzug: Endlage gesetzt, Hauptbildschirm bleibt \(name(start)), Weg \(umzugsplan.weg.map(name)) — \(text(lage))")
        }
        for ziel in umzugsplan.weg {
            try stelle(haupt: ziel, modi: umzugsplan.faelle.isEmpty ? modi : [:])
            let (getauscht, jetzt) = warteAufTausch(haupt, ziel, vorher: lage, hoechstens: min(1, rest()))
            // Ohne Tausch trotzdem weiter bis E: mitten im Weg wäre ein Park Hauptbildschirm.
            Protokoll.schreibe("umzug: \(name(haupt)) → \(name(ziel)) \(getauscht ? "getauscht" : "NICHT GETAUSCHT") — \(text(jetzt))")
            haupt = ziel
            lage = jetzt ?? lage
        }

        let ergebnis = Ergebnis(hauptID: haupt, hauptBereich: nummern[haupt],
                                umgezogen: Schreibtische.umgezogen(umzugsplan.faelle, vorher: vorher, nachher: lage),
                                vollbildImPark: Schreibtische.vollbilder(lage, auf: teile.map(\.monitor)))
        Protokoll.schreibe("umzug: fertig — Hauptbildschirm \(name(haupt)), umgezogen \(ergebnis.umgezogen.map(name)), "
                           + "Vollbild im Park \(ergebnis.vollbildImPark)")
        return ergebnis
    }

    /// Führt die Griffe aus: erst alle umhängen, dann die mit `zeigen` zeigen, zusammen höchstens `hoechstens` Sekunden. Gezeigt wird
    /// nur, was auf `muss` liegt. false = kein umzuhängendes kam an, dann ist auch nichts gezeigt; ein Zeigen ohne Wirkung steht nur im
    /// Protokoll. Wirft und endet nie (läuft auch beim Räumen).
    @discardableResult
    static func fuehreAus(_ griffe: [Schreibtische.Griff], kennungen: [UInt32: String], hoechstens: Double) -> Bool {
        let frist = jetzt() + hoechstens
        let namen = namen(kennungen)
        func lies() -> Schreibtischlage? { Schreibtischliste.lies(mitFenstern: false, namen: namen) }
        /// Nachlesen alle 10 ms: Das Umhängen wirkt nach 11 bis 153 ms, das Zeigen nach 12 bis 46 ms (gemessen).
        func erreicht(_ sekunden: Double, _ bedingung: (Schreibtischlage) -> Bool) -> Bool {
            let bis = min(frist, jetzt() + sekunden)
            while true {
                if let lage = lies(), bedingung(lage) { return true }
                if jetzt() >= bis { return false }
                warteKurz(0.01)
            }
        }
        func ms(_ seit: Double) -> String { "\(Int(((jetzt() - seit) * 1000).rounded())) ms" }

        var da: Set<UInt64> = []
        var texte: [String] = []
        for g in griffe {
            // Je Griff frisch gelesen: Monitor oder Vollbild können inzwischen weg sein.
            guard let kennung = kennungen[g.muss], let lage = lies(), lage[g.muss] != nil,
                  let ort = lage.first(where: { $0.value.contains { $0.id == g.schreibtisch && $0.istVollbild } })?.key else {
                texte.append("NICHT UMGEHÄNGT, Vollbild oder Ziel fehlt")
                continue
            }
            if ort == g.muss {
                da.insert(g.schreibtisch)
                texte.append("liegt schon dort")
                continue
            }
            let beginn = jetzt()
            guard beginn < frist else { texte.append("NICHT UMGEHÄNGT, keine Zeit mehr"); continue }
            let angenommen = Schreibtischliste.haenge(g.schreibtisch, auf: kennung)
            if erreicht(0.5, { $0[g.muss]?.contains { $0.id == g.schreibtisch } ?? false }) {
                da.insert(g.schreibtisch)
                texte.append("angekommen nach \(ms(beginn))")
            } else {
                texte.append("NICHT ANGEKOMMEN nach \(ms(beginn))\(angenommen ? "" : ", Aufruf abgelehnt")")
            }
        }
        let wechsler = griffe.filter { $0.liegt != $0.muss }
        let gut = wechsler.isEmpty || wechsler.contains { da.contains($0.schreibtisch) }
        for (g, text) in zip(griffe, texte) {
            var gezeigt = ""
            if g.zeigen {
                let beginn = jetzt()
                if gut, beginn < frist, let kennung = kennungen[g.muss], lies()?[g.muss]?.contains(where: { $0.id == g.schreibtisch }) == true {
                    _ = Schreibtischliste.zeige(g.schreibtisch, auf: kennung)
                    let zuSehen = erreicht(0.3) { $0[g.muss]?.contains { $0.id == g.schreibtisch && $0.istSichtbar } ?? false }
                    gezeigt = zuSehen ? ", gezeigt nach \(ms(beginn))" : ", NICHT GEZEIGT nach \(ms(beginn))"
                } else {
                    gezeigt = ", nicht gezeigt"
                }
            }
            Protokoll.schreibe("umhängen: \(g.schreibtisch) von \(g.liegt) nach \(g.muss) (Soll \(g.soll)): \(text)\(gezeigt)")
        }
        return gut
    }

    /// Kennung → Bildschirm-ID, wie `Schreibtischliste.lies` sie nimmt.
    static func namen(_ kennungen: [UInt32: String]) -> [String: UInt32] {
        Dictionary(kennungen.map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// Zwei gleiche Listen im Abstand von 0,3 s, höchstens 1 s, die erste frühestens 0,3 s nach „angelegt“ (`ab`): macOS holt Vollbilder
    /// und Fenster erst nach dem Erscheinen ihrer Bereiche heim, gemessen bis 357 ms danach. nil = nicht lesbar.
    private static func liesRuhig(ab: Double) -> Schreibtischlage? {
        while jetzt() < ab + 0.3 { warteKurz(min(0.05, ab + 0.3 - jetzt())) }
        guard var letzte = Schreibtischliste.lies() else { return nil }
        for _ in 0..<3 {
            Anordnung.pause(0.3)
            guard let neu = Schreibtischliste.lies() else { return nil }
            if neu == letzte { return neu }
            letzte = neu
        }
        return letzte
    }

    /// Wartet, bis die Sätze von `a` und `b` getauscht sind; liefert die zuletzt gelesene Lage (ohne Fenster).
    /// `namen`: beim Räumen die gemerkten Kennungen.
    static func warteAufTausch(_ a: CGDirectDisplayID, _ b: CGDirectDisplayID, vorher: Schreibtischlage, hoechstens: Double,
                               namen: [String: UInt32] = [:]) -> (Bool, Schreibtischlage?) {
        let frist = jetzt() + hoechstens
        while true {
            let lage = Schreibtischliste.lies(mitFenstern: false, namen: namen)
            if let lage, Schreibtische.istGetauscht(a, b, vorher: vorher, jetzt: lage) { return (true, lage) }
            if jetzt() >= frist { return (false, lage) }
            warteKurz(0.01)
        }
    }
}
