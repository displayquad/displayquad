// Fensterbild.swift — Abnahmebild des Fensters mit der Attrappe (nur Debug-Bauart), ohne Sitzung, ohne Menüleiste:
//   Teiler --fensterbild <png> de|en [--dunkel] [--szene start|baukasten|zuklein|laeuft|grund|plaetze|ueberschreiben|menue|klein|schmal|abschnitt2|abbau|macbook|frei]
//                               [--ohne-aufnahme] [--ohne-kurzbefehl]
// Alle Szenen zeigen Abschnitt 1 (höchstens ein Monitor geteilt); „abschnitt2“ zwei geteilte Monitore wie Entwurf 2b; „macbook“ dazu der MacBook-Bildschirm;
// „frei“ krumme Linien, die senkrechte gerade gezogen (Schalter auf „Frei“); alle anderen Szenen stehen auf „Raster“, ohne die gespeicherte Einstellung zu lesen;
// „grund“ das Fenster mit rotem Grund-Kasten oben rechts (Hinweis nach „Teilung beendet: Bildschirme wurden geändert“); „klein“ das Fenster mit Höchsthöhe 700 (rollt), „schmal“ mit Höchstbreite 837 (Bereich 853 × 1440, rollt waagerecht). „menue“ zeigt die Menüzeilen der Speicherplätze (dieselben Zeilenbilder und Titel wie im echten Menü) in Menü-Optik.
// „abbau“ zeigt statt des Fensters das Hinweisfenster beim Abbau.
// Das Fenster wird unsichtbar aufgebaut, in die PNG-Datei gezeichnet (doppelte Auflösung), dann endet das Programm.
// Rührt keinen Bildschirm an; die Spracheinstellung wird danach wieder auf den alten Stand gesetzt.
#if DEBUG
import AppKit
import SwiftUI
import TeilerKit

enum Fensterbild {
    static let szenen = ["start", "baukasten", "zuklein", "laeuft", "grund", "plaetze", "ueberschreiben", "menue", "klein", "schmal", "abschnitt2", "abbau", "macbook", "frei"]

    /// Liefert den Ausgangscode: 0 = Bild geschrieben, 1 = Schreiben ging nicht, 2 = falsche Argumente.
    @MainActor static func ausfuehren(_ argumente: [String]) -> Int32 {
        guard let i = argumente.firstIndex(of: "--fensterbild"), i + 2 < argumente.count,
              let sprache = Sprache(rawValue: argumente[i + 2]) else { return falsch() }
        let ziel = argumente[i + 1]
        var dunkel = false, ohneAufnahme = false, ohneKurzbefehl = false, szene = "baukasten", rest = Array(argumente[(i + 3)...])
        while let a = rest.first {
            rest.removeFirst()
            switch a {
            case "--dunkel": dunkel = true
            case "--ohne-aufnahme": ohneAufnahme = true
            case "--ohne-kurzbefehl": ohneKurzbefehl = true
            case "--szene":
                guard let s = rest.first, szenen.contains(s) else { return falsch() }
                szene = s
                rest.removeFirst()
            default: return falsch()
            }
        }

        let alteSprache = UserDefaults.standard.string(forKey: Sprache.schluessel)
        Sprache.aktuell = sprache
        defer {
            if let alteSprache { UserDefaults.standard.set(alteSprache, forKey: Sprache.schluessel) }
            else { UserDefaults.standard.removeObject(forKey: Sprache.schluessel) }
        }

        _ = NSApplication.shared
        let aussehen = NSAppearance(named: dunkel ? .darkAqua : .aqua)
        NSApp.appearance = aussehen
        let att = AttrappenSitzung(abschnitt2: ["abschnitt2", "macbook", "frei"].contains(szene))
        att.kurzbefehlDa = !ohneKurzbefehl
        att.bildschirmaufnahmeErlaubt = !ohneAufnahme
        switch szene {
        case "start":                                    // frisch: nichts geteilt, linkes Studio Display gewählt
            att.formen = [:]
        case "zuklein":                                  // MacBook mit zwei Bereichen übereinander: 491 Punkte hoch
            att.formen = ["ATTRAPPE-MACBOOK": Teilform([.init(zwoelftel: 12, bereiche: 2)])]
            att.gewaehlteUUID = "ATTRAPPE-MACBOOK"
        case "macbook":                                  // Empfehlung unter dem MacBook-Bildschirm (Akte 047)
            att.formen["ATTRAPPE-MACBOOK"] = Teilung.zwei.form
            att.gewaehlteUUID = "ATTRAPPE-MACBOOK"
        case "frei":
            att.formen["ATTRAPPE-LINKS"] = AttrappenSitzung.krumm
        case "laeuft", "menue":                          // menue: Teilung läuft → ✓ am laufenden Platz, „Teilung beenden“ aktiv
            att.zustand = .laeuft
        case "grund":                                    // nach dem Zuklappen: Teilung beendet (Bildschirme geändert), Grund oben rot
            att.hinweis = [T.teilungBeendet(T.endgrund(.bildschirmGeaendert)), T.ausgangslageWeichtAb].joined(separator: " ")
        default: break                                   // baukasten/plaetze: Ausgangslage wie Entwurf 2b (3 Plätze belegt)
        }
        let frage = szene == "ueberschreiben" ? PlatzFrage(art: .ueberschreiben, platz: 1) : nil
        let ansicht = Ansicht(sitzung: att)
        if szene == "klein" { ansicht.hoechsteHoehe = 700 }
        if szene == "schmal" { ansicht.hoechsteBreite = 837 }
        let linien = szene == "frei" ? Linienvorschau(frei: true, auswahl: .senkrecht(0), gezogen: true) : Linienvorschau()
        let fenster = Fenster(ansicht: ansicht, teilenGeklickt: {}, vorschauFrage: frage, vorschauLinien: linien)
        let abbau = Warteverlauf(art: .abbau, vorlauf: [], schritte: [.bereicheSchliessen, .macOrdnet, .fensterZurueck],
                                 aktuell: 1)
        let inhalt: AnyView = szene == "menue" ? AnyView(menueVorschau(att, dunkel: dunkel))
            : szene == "abbau" ? AnyView(HinweisAnsicht(verlauf: abbau)) : AnyView(fenster)
        let wurzel = inhalt
            .environment(\.colorScheme, dunkel ? .dark : .light)
            .background(Color(nsColor: .windowBackgroundColor))
        let v = NSHostingView(rootView: wurzel)
        v.appearance = aussehen
        v.frame.size = v.fittingSize
        let traeger = NSWindow(contentRect: v.frame, styleMask: [.titled], backing: .buffered, defer: false)
        traeger.appearance = aussehen
        traeger.contentView = v
        // Zweimal: die Inhaltshöhe wird beim ersten Aufbau gemessen und setzt danach die Fensterhöhe.
        for _ in 0..<2 {
            v.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            v.frame.size = v.fittingSize
        }
        v.layoutSubtreeIfNeeded()
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(v.bounds.width * 2),
                                         pixelsHigh: Int(v.bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return 1 }
        rep.size = v.bounds.size
        v.cacheDisplay(in: v.bounds, to: rep)
        guard let daten = rep.representation(using: .png, properties: [:]) else { return 1 }
        do { try daten.write(to: URL(fileURLWithPath: ziel)) } catch {
            FileHandle.standardError.write(Data("Fensterbild: \(error.localizedDescription)\n".utf8))
            return 1
        }
        return 0
    }

    /// Die Menüzeilen der Plätze, wie `AppSteuerung.platzZeilen` sie baut, in Menü-Optik (nur zum Ansehen).
    @MainActor private static func menueVorschau(_ att: AttrappenSitzung, dunkel: Bool) -> some View {
        let belegt = att.plaetze.enumerated().compactMap { i, p in p.map { (i, $0) } }
        let kopf = Plaetze.gekuerzt(Plaetze.setBeschreibung(att.monitore))
        let zeilen = AppSteuerung.platzZeilen(belegt: belegt, kopf: kopf, dunkel: dunkel, laufend: att.laufenderPlatz,
                                              ziel: nil, aktion: nil)
        let leise = Color.primary.opacity(0.35)
        return VStack(alignment: .leading, spacing: 0) {
            Text(T.menueTeilungBeenden).foregroundStyle(att.laufenderPlatz == nil ? leise : Color.primary)
                .frame(height: 22).padding(.leading, 22)
            Divider().padding(.vertical, 5).padding(.horizontal, 10)
            ForEach(zeilen.indices, id: \.self) { i in
                let item = zeilen[i]
                if item.isSectionHeader {
                    Text(item.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                        .frame(height: 20).padding(.leading, 22)
                } else {
                    HStack(spacing: 8) {
                        if let bild = item.image { Image(nsImage: bild) }
                        Text(item.title).foregroundStyle(item.isEnabled ? Color.primary : leise)
                    }
                    .frame(minHeight: 22).padding(.vertical, item.image == nil ? 0 : 3).padding(.leading, 22)
                    .overlay(alignment: .leading) {
                        if item.state == .on { Text("✓").font(.system(size: 12, weight: .medium)).padding(.leading, 7) }
                    }
                }
            }
            Divider().padding(.vertical, 5).padding(.horizontal, 10)
            Text(T.menueFensterOeffnen).frame(height: 22).padding(.leading, 22)
            Text(T.menueAppBeenden).frame(height: 22).padding(.leading, 22)
        }
        .font(.system(size: 13))
        .padding(.vertical, 5)
        .frame(width: Plaetze.menueBreite, alignment: .leading)
    }

    private static func falsch() -> Int32 {
        FileHandle.standardError.write(Data(
            "Aufruf: Teiler --fensterbild <png> de|en [--dunkel] [--ohne-aufnahme] [--ohne-kurzbefehl] [--szene \(szenen.joined(separator: "|"))]\n".utf8))
        return 2
    }
}
#endif
