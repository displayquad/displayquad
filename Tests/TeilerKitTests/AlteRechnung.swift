// Regressionswache (Plan Teil A, Akte 017): die Rechnung von vor dem Baukasten, wortgleich aus
// Sources/TeilerKit/Aufteilung.swift (Stand f716316) — nur umbenannt (Präfix „alte“). NICHT anpassen: Sie ist der
// Vergleich, an dem die neue Rechnung (`berechneAufteilung(monitor:form:…)`) für die fünf Vorlagen gemessen wird.

import CoreGraphics
import TeilerKit

func alteBerechneAufteilung(
    monitor: Monitor, teilung: Teilung, stufe: Stufe = .wieHeute, andere: [Monitor],
    park: Parkwahl = .auto, ueberlapp: CGFloat = 0
) throws -> Aufteilung {
    guard !monitor.istGespiegelt else { throw Aufteilungsfehler.istGespiegelt }
    guard monitor.faktor == 1 || monitor.faktor == 2 else { throw Aufteilungsfehler.unbekannterFaktor }
    guard monitor.faktor == 2 || stufe == .wieHeute else { throw Aufteilungsfehler.stufeNurRetina }

    let vorher = monitor.rahmen
    let kachelbreiten = alteKachelmasse(vorher.width, anzahl: teilung.spalten)
    let kachelhoehen = alteKachelmasse(vorher.height, anzahl: teilung.zeilen)
    var breiten = kachelbreiten.map(stufe.punkte)
    let hoehen = kachelhoehen.map(stufe.punkte)
    // Gemessen am 05.12.2026 (M0, macOS 27.2.1): Der Retina-Modus eines gedachten Bildschirms lässt sich unter etwa
    // 540 Punkten Höhe nicht einschalten (520 nein, 540 ja; die Breite ist unkritisch, 756 × 982 geht).
    let mindesthoehe: CGFloat = monitor.faktor == 2 ? 540 : 480
    guard breiten.allSatisfy({ $0 >= 640 }), hoehen.allSatisfy({ $0 >= mindesthoehe }) else {
        throw Aufteilungsfehler.zuKlein
    }
    // Ebenfalls gemessen: Gedachte Bildschirme mit genau 3840 oder 4096 Pixeln Breite werden nicht aktiv (3836 und 3844
    // gehen). Bei einer Stufe ≠ „wie heute“ wird ein solcher Bereich 2 Punkte schmaler; bei „wie heute“ muss er genau
    // auf seine Kachel passen — dann ist diese Teilung an diesem Monitor nicht möglich.
    let pixelJePunkt = CGFloat(monitor.faktor)
    let gesperrteBreiten: Set<CGFloat> = [3840, 4096]
    if breiten.contains(where: { gesperrteBreiten.contains($0 * pixelJePunkt) }) {
        guard stufe != .wieHeute else { throw Aufteilungsfehler.stufeNichtMoeglich }
        breiten = breiten.map { gesperrteBreiten.contains($0 * pixelJePunkt) ? $0 - 2 : $0 }
    }

    let blockbreite = breiten.reduce(0, +)
    let blockhoehe = hoehen.reduce(0, +)
    let dw = blockbreite - vorher.width
    let dh = blockhoehe - vorher.height
    let haupt = monitor.istHaupt ? nil : andere.first(where: \.istHaupt)
    let rechts = alteAnkerAmMaximum(vorher, haupt: haupt, andere: andere) { $0.minX...$0.maxX }
    let unten = alteAnkerAmMaximum(vorher, haupt: haupt, andere: andere) { $0.minY...$0.maxY }
    var block = CGRect(
        x: rechts ? vorher.maxX - blockbreite : vorher.minX,
        y: unten ? vorher.maxY - blockhoehe : vorher.minY,
        width: blockbreite, height: blockhoehe
    )

    let sortierteAndere = andere.sorted { $0.id < $1.id }
    var nachbarn = sortierteAndere.map { Nachbar(id: $0.id, vorher: $0.rahmen, ursprung: $0.rahmen.origin) }
    if !alteGueltigeLage(block: block, andere: nachbarn) {
        for (index, anderer) in sortierteAndere.enumerated() where !anderer.istHaupt {
            let rahmen = anderer.rahmen
            if rechts && rahmen.maxX <= vorher.minX {
                nachbarn[index].ursprung.x -= dw
            } else if !rechts && rahmen.minX >= vorher.maxX {
                nachbarn[index].ursprung.x += dw
            }
            if unten && rahmen.maxY <= vorher.minY {
                nachbarn[index].ursprung.y -= dh
            } else if !unten && rahmen.minY >= vorher.maxY {
                nachbarn[index].ursprung.y += dh
            }
        }
        guard alteGueltigeLage(block: block, andere: nachbarn) else {
            throw Aufteilungsfehler.stufeNichtMoeglich
        }
    }

    // Hauptbildschirm während der Teilung: im Gitter der erste Bereich der untersten Zeile; bei groß links/rechts der
    // große (Menüleiste und Dock dort). Die Welt rückt so, dass er bei (0,0) liegt — der Halter erkennt den
    // Hauptbildschirm am Eintrag bei (0,0), die App an `hauptBereich`.
    var hauptBereich: Int?
    if monitor.istHaupt {
        let dx: CGFloat, dy: CGFloat
        switch teilung {
        case .dreiGrossLinks:
            hauptBereich = 1
            dx = -block.minX
            dy = -block.minY
        case .dreiGrossRechts:
            hauptBereich = 3
            dx = -(block.minX + breiten[0])
            dy = -block.minY
        case .zwei, .drei, .vier:
            hauptBereich = (teilung.zeilen - 1) * teilung.spalten + 1
            dx = -block.minX
            dy = -(block.minY + hoehen.dropLast().reduce(0, +))
        }
        block = block.offsetBy(dx: dx, dy: dy)
        for index in nachbarn.indices {
            nachbarn[index].ursprung.x += dx
            nachbarn[index].ursprung.y += dy
        }
    }

    // Felder des Gitters (Zeile für Zeile): Rahmen in der neuen Welt und Kachel auf dem Monitor.
    var felder: [[(rahmen: CGRect, kachel: CGRect)]] = []
    var y = block.minY
    var kachelY: CGFloat = 0
    for zeile in hoehen.indices {
        var x = block.minX
        var kachelX: CGFloat = 0
        var reihe: [(rahmen: CGRect, kachel: CGRect)] = []
        for spalte in breiten.indices {
            reihe.append((
                rahmen: CGRect(x: x, y: y, width: breiten[spalte], height: hoehen[zeile]),
                kachel: CGRect(x: kachelX, y: kachelY, width: kachelbreiten[spalte], height: kachelhoehen[zeile])
            ))
            x += breiten[spalte]
            kachelX += kachelbreiten[spalte]
        }
        felder.append(reihe)
        y += hoehen[zeile]
        kachelY += kachelhoehen[zeile]
    }
    // Bei groß links/rechts werden die zwei Felder der großen Seite (übereinander) EIN Bereich.
    func vereint(_ spalte: Int) -> (rahmen: CGRect, kachel: CGRect) {
        (rahmen: felder[0][spalte].rahmen.union(felder[1][spalte].rahmen),
         kachel: felder[0][spalte].kachel.union(felder[1][spalte].kachel))
    }
    let nummeriert: [(nummer: Int, feld: (rahmen: CGRect, kachel: CGRect))]
    switch teilung {
    case .dreiGrossLinks:
        nummeriert = [(1, vereint(0)), (2, felder[0][1]), (3, felder[1][1])]
    case .dreiGrossRechts:
        nummeriert = [(1, felder[0][0]), (2, felder[1][0]), (3, vereint(1))]
    case .zwei, .drei, .vier:
        nummeriert = felder.joined().enumerated().map { ($0.offset + 1, $0.element) }
    }
    let faktor = CGFloat(monitor.faktor)
    let bereiche = nummeriert.sorted { $0.nummer < $1.nummer }.map { eintrag in
        Bereich(
            nummer: eintrag.nummer, rahmen: eintrag.feld.rahmen,
            pixel: CGSize(width: eintrag.feld.rahmen.width * faktor, height: eintrag.feld.rahmen.height * faktor),
            kachel: eintrag.feld.kachel
        )
    }

    guard let parkplatz = alteParkRahmen(
        groesse: vorher.size, block: block, andere: nachbarn, park: park, ueberlapp: ueberlapp
    ) else {
        throw Aufteilungsfehler.keinParkplatz
    }

    var kanten: [Kante] = []
    if teilung == .vier {
        kanten.append(Kante(y: block.minY + hoehen[0], xVon: block.minX, xBis: block.maxX))
    }
    for nachbar in nachbarn where nachbar.rahmen.minY == block.maxY {
        let xVon = max(block.minX, nachbar.rahmen.minX)
        let xBis = min(block.maxX, nachbar.rahmen.maxX)
        if xVon < xBis {
            kanten.append(Kante(y: block.maxY, xVon: xVon, xBis: xBis, nurAbwaerts: true))
        }
    }
    kanten.sort { ($0.y, $0.xVon) < ($1.y, $1.xVon) }

    return Aufteilung(
        monitor: monitor, teilung: teilung, stufe: stufe, bereiche: bereiche,
        block: block, parkRahmen: parkplatz, kanten: kanten, andere: nachbarn, hauptBereich: hauptBereich
    )
}

private func alteParkRahmen(
    groesse: CGSize, block: CGRect, andere: [Nachbar], park: Parkwahl, ueberlapp: CGFloat
) -> CGRect? {
    let nachAbstand = andere.map { nachbar in
        let rahmen = nachbar.rahmen
        let dx = rahmen.midX - block.midX
        let dy = rahmen.midY - block.midY
        return (abstandQuadrat: dx * dx + dy * dy, id: nachbar.id, rahmen: rahmen)
    }.sorted { ($0.abstandQuadrat, $0.id) < ($1.abstandQuadrat, $1.id) }
    let rahmen = [block] + nachAbstand.map(\.rahmen)

    for index in rahmen.indices.dropFirst(park == .aussen ? 1 : 0) {
        let anker = rahmen[index]
        let rechts = anker.maxX - ueberlapp
        let links = anker.minX + ueberlapp - groesse.width
        let oben = anker.minY - groesse.height
        let unten = anker.maxY
        let ecken = [
            CGPoint(x: rechts, y: oben), CGPoint(x: links, y: oben),
            CGPoint(x: rechts, y: unten), CGPoint(x: links, y: unten),
        ]
        for ecke in ecken {
            let kandidat = CGRect(origin: ecke, size: groesse)
            let mitAbstand = kandidat.insetBy(dx: -1, dy: -1)
            if rahmen.indices.allSatisfy({ andererIndex in
                let pruefrahmen = andererIndex == index ? kandidat : mitAbstand
                return pruefrahmen.intersection(rahmen[andererIndex]).isEmpty
            }) {
                return kandidat
            }
        }
    }
    return nil
}

private func alteKachelmasse(_ gesamt: CGFloat, anzahl: Int) -> [CGFloat] {
    let basis = (gesamt / CGFloat(anzahl)).rounded(.down)
    let rest = gesamt - basis * CGFloat(anzahl)
    return (0..<anzahl).map { CGFloat($0) < rest ? basis + 1 : basis }
}

private func alteAnkerAmMaximum(
    _ vorher: CGRect, haupt: Monitor?, andere: [Monitor], achse: (CGRect) -> ClosedRange<CGFloat>
) -> Bool {
    let lage = achse(vorher)
    if let haupt {
        let hauptlage = achse(haupt.rahmen)
        if hauptlage.lowerBound >= lage.upperBound { return true }
        if hauptlage.upperBound <= lage.lowerBound { return false }
    }
    guard !andere.isEmpty else { return false }

    let summe = andere.reduce(CGFloat.zero) { summe, monitor in
        let intervall = achse(monitor.rahmen)
        return summe + (intervall.lowerBound + intervall.upperBound) / 2
    }
    return summe / CGFloat(andere.count) > (lage.lowerBound + lage.upperBound) / 2
}

private func alteGueltigeLage(block: CGRect, andere: [Nachbar]) -> Bool {
    // Der Block ist vollständig gekachelt und kann deshalb als ein Rahmen geprüft werden.
    let rahmen = [block] + andere.map(\.rahmen)
    var verbindungen = Array(repeating: [Int](), count: rahmen.count)
    for (index, erster) in rahmen.enumerated() {
        for andererIndex in rahmen.indices.dropFirst(index + 1) {
            let zweiter = rahmen[andererIndex]
            guard erster.intersection(zweiter).isEmpty else { return false }
            if alteBeruehren(erster, zweiter) {
                verbindungen[index].append(andererIndex)
                verbindungen[andererIndex].append(index)
            }
        }
    }

    var erreicht: Set<Int> = [0]
    var offen = [0]
    while let index = offen.popLast() {
        for nachbar in verbindungen[index] where erreicht.insert(nachbar).inserted {
            offen.append(nachbar)
        }
    }
    return erreicht.count == rahmen.count
}

private func alteBeruehren(_ a: CGRect, _ b: CGRect) -> Bool {
    let nebeneinander = a.maxX == b.minX || b.maxX == a.minX
    let uebereinander = a.maxY == b.minY || b.maxY == a.minY
    let gemeinsameHoehe = min(a.maxY, b.maxY) - max(a.minY, b.minY)
    let gemeinsameBreite = min(a.maxX, b.maxX) - max(a.minX, b.minX)
    return (nebeneinander && gemeinsameHoehe >= 1) || (uebereinander && gemeinsameBreite >= 1)
}
