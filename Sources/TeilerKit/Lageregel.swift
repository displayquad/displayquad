// Lageregel.swift — „Stehen lassen“ (plaene/ohne-warnseite.md, Baustein L): EINE reine Regel, was nach einem Signal mit der
// laufenden Teilung geschieht. Die App misst den Bestand frisch, fragt die Regel und führt die Tat aus. Gilt nur im Zustand
// „läuft“; davor gelten die heutigen Wege.

import CoreGraphics

/// Die Signale, die die Sitzung von außen bekommt (Systemereignisse und Abgriff). Ohne zugeordnete Werte — den
/// Fehlertext eines Aufnahmefehlers hält die App.
public enum Systemsignal: String, Sendable, CaseIterable {
    case gesperrt              // com.apple.screenIsLocked
    case entsperrt             // com.apple.screenIsUnlocked
    case bildschirmeSchlafen   // NSWorkspace.screensDidSleepNotification
    case bildschirmeWach       // NSWorkspace.screensDidWakeNotification
    case ruhezustand           // NSWorkspace.willSleepNotification
    case sitzungInaktiv        // NSWorkspace.sessionDidResignActiveNotification
    case bildschirmmeldung     // NSApplication.didChangeScreenParametersNotification, jede
    case aufnahmeFehler        // Rückruf `fehler` des Abgriffs
}

/// Was die Sitzung über die Teilung weiß („bestätigt“ = Lage der letzten gelungenen Umstellung oder des Starts).
public struct Lagewissen: Equatable, Sendable {
    /// Die Hauptrolle ist unter der Sperre an einen echten Monitor verliehen.
    public struct Leihe: Equatable, Sendable {
        public var bestand: Set<UInt32>    // alle aktiven Bildschirme beim Leihen
        public var monitor: UInt32         // der echte Monitor, der die Rolle trägt
        public init(bestand: Set<UInt32>, monitor: UInt32) { self.bestand = bestand; self.monitor = monitor }
    }
    public var bereiche: Set<UInt32>             // Bildschirm-IDs der eigenen Bereiche
    public var geteilte: Set<UInt32>             // die geteilten (geparkten) Monitore
    public var bestaetigt: [UInt32: CGRect]      // bestätigte Rahmen ALLER Bildschirme (Bereiche, Parks, ungeteilte)
    public var bestaetigtHaupt: UInt32           // Hauptbildschirm der bestätigten Lage
    /// Seit der bestätigten Lage kam oder ging ein UNGETEILTER Bildschirm — auch wenn er schon wieder da ist.
    public var ungeteilteGeaendert: Bool
    public var leihe: Leihe?
    /// Eigene Bereiche eines weggefallenen Monitors, die der Halter noch entfernt: Sie zählen nirgends als aktiv oder als Rahmen.
    public var weichende: Set<UInt32>
    public init(bereiche: Set<UInt32>, geteilte: Set<UInt32>, bestaetigt: [UInt32: CGRect], bestaetigtHaupt: UInt32,
                ungeteilteGeaendert: Bool = false, leihe: Leihe? = nil, weichende: Set<UInt32> = []) {
        self.bereiche = bereiche; self.geteilte = geteilte; self.bestaetigt = bestaetigt
        self.bestaetigtHaupt = bestaetigtHaupt; self.ungeteilteGeaendert = ungeteilteGeaendert; self.leihe = leihe
        self.weichende = weichende
    }
}

/// Der frisch gemessene Bestand.
public struct Lagebestand: Equatable, Sendable {
    public var rahmen: [UInt32: CGRect]          // aktive Bildschirme mit Rahmen (im Schlaf leer)
    public var haupt: UInt32
    public var echteWach: Set<UInt32>            // echte Bildschirme, aktiv UND wach
    public var gesperrt: Bool
    public var ruhezustand: Bool                 // „willSleep“ gemeldet
    public var benutzerwechsel: Bool
    public var halterLebt: Bool
    public var sekundenSeitWach: Double?         // seit „Bildschirme wach“; nil = schlafen oder nie geschlafen
    public var sekundenSeitOffen: Double?        // seit „entsperrt“ oder „wach“, je nachdem, was später kam
    public var sekundenSeitSperre: Double?       // seit der Sperrmeldung; nil = nicht gesperrt
    public var dunkelSeitBild: Bool              // seit dem letzten Bild gesperrt oder dunkel
    public var aufnahmeAbgebrochen: Bool
    public var sollRechenbar: Bool               // die Lage der Teilung mit den jetzt vorhandenen Bildschirmen (`solllage`)
    public init(rahmen: [UInt32: CGRect], haupt: UInt32, echteWach: Set<UInt32>, gesperrt: Bool = false,
                ruhezustand: Bool = false, benutzerwechsel: Bool = false, halterLebt: Bool = true,
                sekundenSeitWach: Double? = nil, sekundenSeitOffen: Double? = nil, sekundenSeitSperre: Double? = nil, dunkelSeitBild: Bool = false, aufnahmeAbgebrochen: Bool = false,
                sollRechenbar: Bool = false) {
        self.rahmen = rahmen; self.haupt = haupt; self.echteWach = echteWach; self.gesperrt = gesperrt
        self.ruhezustand = ruhezustand; self.benutzerwechsel = benutzerwechsel; self.halterLebt = halterLebt
        self.sekundenSeitWach = sekundenSeitWach; self.sekundenSeitOffen = sekundenSeitOffen; self.sekundenSeitSperre = sekundenSeitSperre; self.dunkelSeitBild = dunkelSeitBild
        self.aufnahmeAbgebrochen = aufnahmeAbgebrochen; self.sollRechenbar = sollRechenbar
    }
}

/// Was eingeschaltet ist. Vorgabe = nur, was am Gerät bestanden hat.
public struct Lageschalter: Equatable, Sendable {
    public var sperreHalten: Bool                // `sperreHalten`; aus: Zeilen 5 und 6 werden Abbau
    public var leihen: Bool                      // Vorprobe V5 und Halterprobe c, d bestanden (24.12.2026)
    public var umstellen: Bool                   // Deckel zu/auf: Teilung stehen lassen (Halterprobe c, d bestanden, 24.12.2026)
    public var ruhezustandHalten: Bool           // Halterprobe e (24.12.2026): Fenster lagen danach im Park; bleibt aus
    public var verkleinern: Bool                 // ein geteilter Monitor fällt weg: die übrigen bleiben geteilt
    public init(sperreHalten: Bool = true, leihen: Bool = true, umstellen: Bool = true, ruhezustandHalten: Bool = false,
                verkleinern: Bool = true) {
        self.sperreHalten = sperreHalten; self.leihen = leihen; self.umstellen = umstellen
        self.ruhezustandHalten = ruhezustandHalten; self.verkleinern = verkleinern
    }
}

public enum Lagetat: Equatable, Sendable {
    case nichts                                  // Teilung steht richtig; das Fensterbuch schreibt weiter
    case halten                                  // gesperrt: stehen lassen, nichts anfassen
    case warten(Double)                          // Sekunden, dann neu messen und neu fragen
    case nachlauf                                // Lage stimmt, Aufnahme neu starten
    case leihen                                  // Hauptrolle an den Park des Monitors mit dem Hauptbereich
    case zurueckgeben                            // geliehene Rolle zurück, danach neu fragen
    case leiheVergessen                          // Leihe löschen, danach neu fragen (Bestand oder Rolle anders als beim Leihen)
    case verkleinern                             // weggefallene Monitore aus der Teilung nehmen, danach neu fragen
    case umstellen(nachlauf: Bool)               // in die neue Soll-Lage; `nachlauf`: danach die Aufnahme neu starten
    case aufnahmeEnde                            // Ende wie heute bei abgebrochener Aufnahme (den Text hält die App)
    case abbau(Endgrund)
}

public enum Lageregel {
    /// So lange nach „Bildschirme wach“ darf ein geteilter Monitor noch fehlen (gemessen 11.12.: 2,2 s).
    public static let monitorFrist = 4.0
    /// Abstand der Nachfragen, solange macOS nach dem Aufwachen oder Entsperren noch ordnet.
    public static let nachfrage = 0.3
    /// Erst so lange nach der Sperrmeldung den Halter umstellen lassen; er liest vorher noch 0,2 s die Bildschirme, zusammen also 0,8 s.
    /// Mitten im Aufbau des Sperrbildschirms umgestellt, stand dieser erst nach 1,75 s, mit 0,8 s Abstand nach 0,33 s (Vorprobe V5,
    /// 24.12.2026).
    public static let sperrbildschirmAufbau = 0.6

    /// Die erste zutreffende Zeile der Tabelle gilt.
    public static func tat(wissen: Lagewissen, bestand: Lagebestand, schalter: Lageschalter) -> Lagetat {
        if !bestand.halterLebt { return .abbau(.halterBeendet) }
        if bestand.benutzerwechsel || (bestand.ruhezustand && !schalter.ruhezustandHalten) {
            return .abbau(.ruhezustandOderSperre)
        }
        if bestand.echteWach.isEmpty {
            // Kurz nach „wach“ ist die Liste noch leer (0,06 s vorher leer, 0,34 s danach voll, 2 von 2): gleich noch einmal fragen,
            // sonst fehlte unter der Sperre das Kennwortfeld, wenn die Hauptrolle auf einem Bereich liegt.
            return (bestand.sekundenSeitWach ?? monitorFrist) < monitorFrist ? .warten(nachfrage) : .nichts
        }

        let rahmen = bestand.rahmen.filter { !wissen.weichende.contains($0.key) }
        let aktive = Set(rahmen.keys)
        // Der Bereich mit dem Kennwortfeld verschwindet gleich: nicht erst umstellen.
        if bestand.gesperrt && wissen.weichende.contains(bestand.haupt) { return .abbau(.ruhezustandOderSperre) }
        guard wissen.bereiche.isSubset(of: aktive) else { return .abbau(.bildschirmGeaendert) }
        if !wissen.geteilte.isSubset(of: aktive) {
            if let seitWach = bestand.sekundenSeitWach, seitWach < monitorFrist {
                return .warten(monitorFrist - seitWach)
            }
            let einerDa = !wissen.geteilte.isDisjoint(with: aktive)
            return einerDa && !bestand.gesperrt && wissen.leihe == nil && schalter.verkleinern ? .verkleinern : .abbau(.bildschirmGeaendert)
        }

        if bestand.gesperrt {
            guard schalter.sperreHalten else { return .abbau(.ruhezustandOderSperre) }
            if wissen.bereiche.contains(bestand.haupt) {
                guard schalter.leihen else { return .abbau(.ruhezustandOderSperre) }
                let seit = bestand.sekundenSeitSperre ?? sperrbildschirmAufbau
                return seit < sperrbildschirmAufbau ? .warten(sperrbildschirmAufbau - seit) : .leihen
            }
            return .halten
        }
        if let leihe = wissen.leihe {
            guard aktive == leihe.bestand, bestand.haupt == leihe.monitor else { return .leiheVergessen }
            guard wissen.ungeteilteGeaendert else { return .zurueckgeben }
            // Die Lage vor der Leihe gibt es nicht mehr: gleich in die neue, mit dem Hauptbereich von vor der Leihe.
            return schalter.umstellen && bestand.sollRechenbar ? .umstellen(nachlauf: true) : .abbau(.bildschirmGeaendert)
        }

        if !wissen.ungeteilteGeaendert && rahmen == wissen.bestaetigt && bestand.haupt == wissen.bestaetigtHaupt {
            if bestand.dunkelSeitBild { return .nachlauf }
            return bestand.aufnahmeAbgebrochen ? .aufnahmeEnde : .nichts
        }
        // Nach Dunkel oder Sperre braucht macOS einen Augenblick, bis alles wieder steht (58 von 58 kamen so zurück).
        if !wissen.ungeteilteGeaendert && bestand.dunkelSeitBild && (bestand.sekundenSeitOffen ?? monitorFrist) < monitorFrist {
            return .warten(nachfrage)
        }
        if wissen.ungeteilteGeaendert && schalter.umstellen && bestand.sollRechenbar {
            return .umstellen(nachlauf: bestand.dunkelSeitBild || bestand.aufnahmeAbgebrochen)
        }
        return .abbau(.bildschirmGeaendert)
    }
}
