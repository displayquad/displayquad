import CoreGraphics

/// Hülle für die fünf heutigen Teilungen (Vorlage → Teilform), damit App und Halter unverändert bauen.
public func berechneAufteilung(
    monitor: Monitor, teilung: Teilung, stufe: Stufe = .wieHeute, andere: [Monitor],
    park: Parkwahl = .auto, ueberlapp: CGFloat = 0
) throws -> Aufteilung {
    try berechneAufteilung(
        monitor: monitor, form: teilung.form, stufe: stufe, andere: andere, park: park, ueberlapp: ueberlapp
    )
}

/// Die Rechnung „Baukasten“ (plaene/ausbau-freie-aufteilung.md, Teil A): 1–3 Spalten, je Spalte 1–3 Bereiche, Breiten und Höhen
/// als Anteile (`bereichsmasse`). Für die fünf Vorlagen liefert sie exakt die Rechnung von vor dem Baukasten (Regressionswache
/// in den Tests, `AlteRechnung.swift`).
public func berechneAufteilung(
    monitor: Monitor, form: Teilform, stufe: Stufe = .wieHeute, andere: [Monitor],
    park: Parkwahl = .auto, ueberlapp: CGFloat = 0
) throws -> Aufteilung {
    guard !monitor.istGespiegelt else { throw Aufteilungsfehler.istGespiegelt }
    guard monitor.faktor == 1 || monitor.faktor == 2 else { throw Aufteilungsfehler.unbekannterFaktor }
    guard monitor.faktor == 2 || stufe == .wieHeute else { throw Aufteilungsfehler.stufeNurRetina }
    // Die Oberfläche erzeugt keine ungültigen Formen; kommt doch eine an, ist sie „zu klein“ (kein eigener Fehlerfall).
    guard form.istGueltig else { throw Aufteilungsfehler.zuKlein }

    let vorher = monitor.rahmen
    let spalten = form.spalten
    let masse = try bereichsmasse(monitor: monitor, form: form, stufe: stufe)
    let (breiten, hoehen) = (masse.breiten, masse.hoehen)
    let (kachelbreiten, kachelhoehen) = (masse.kachelbreiten, masse.kachelhoehen)
    let blockhoehe = hoehen[0].reduce(0, +)      // in jeder Spalte dieselbe

    let blockbreite = breiten.reduce(0, +)
    let dw = blockbreite - vorher.width
    let dh = blockhoehe - vorher.height
    let haupt = monitor.istHaupt ? nil : andere.first(where: \.istHaupt)
    let rechts = ankerAmMaximum(vorher, haupt: haupt, andere: andere) { $0.minX...$0.maxX }
    let unten = ankerAmMaximum(vorher, haupt: haupt, andere: andere) { $0.minY...$0.maxY }
    var block = CGRect(
        x: rechts ? vorher.maxX - blockbreite : vorher.minX,
        y: unten ? vorher.maxY - blockhoehe : vorher.minY,
        width: blockbreite, height: blockhoehe
    )

    let sortierteAndere = andere.sorted { $0.id < $1.id }
    var nachbarn = sortierteAndere.map { Nachbar(id: $0.id, vorher: $0.rahmen, ursprung: $0.rahmen.origin) }
    if !gueltigeLage(block: block, andere: nachbarn) {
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
        guard gueltigeLage(block: block, andere: nachbarn) else {
            throw Aufteilungsfehler.stufeNichtMoeglich
        }
    }

    // Nummern: zeilenweise (links → rechts, Zeile für Zeile), wenn alle Spalten gleich viele Bereiche haben, sonst
    // spaltenweise (Spalte für Spalte, oben → unten). So bleiben 2/3/4 und groß links/rechts wie heute.
    func nummer(spalte: Int, zeile: Int) -> Int { form.nummer(spalte: spalte, zeile: zeile) }

    // Hauptbildschirm während der Teilung: in der Spalte mit den wenigsten Bereichen der unterste, bei Gleichstand in der
    // am weitesten links stehenden (Menüleiste und Dock dort; bei groß links/rechts der große). Die Welt rückt so, dass
    // er bei (0,0) liegt — der Halter erkennt den Hauptbildschirm am Eintrag bei (0,0), die App an `hauptBereich`.
    var hauptBereich: Int?
    if monitor.istHaupt {
        let spalte = form.hauptSpalte
        hauptBereich = form.hauptBereich
        let dx = -(block.minX + breiten[..<spalte].reduce(0, +))
        let dy = -(block.minY + hoehen[spalte].dropLast().reduce(0, +))
        block = block.offsetBy(dx: dx, dy: dy)
        for index in nachbarn.indices {
            nachbarn[index].ursprung.x += dx
            nachbarn[index].ursprung.y += dy
        }
    }

    // Bereiche: Rahmen in der neuen Welt und Kachel auf dem Monitor, Spalte für Spalte.
    let faktor = CGFloat(monitor.faktor)
    var bereiche: [Bereich] = []
    var x = block.minX
    var kachelX: CGFloat = 0
    for (s, spalte) in spalten.enumerated() {
        var y = block.minY
        var kachelY: CGFloat = 0
        for z in 0..<spalte.bereiche {
            let rahmen = CGRect(x: x, y: y, width: breiten[s], height: hoehen[s][z])
            bereiche.append(Bereich(
                nummer: nummer(spalte: s, zeile: z), rahmen: rahmen,
                pixel: CGSize(width: rahmen.width * faktor, height: rahmen.height * faktor),
                kachel: CGRect(x: kachelX, y: kachelY, width: kachelbreiten[s], height: kachelhoehen[s][z])
            ))
            y += hoehen[s][z]
            kachelY += kachelhoehen[s][z]
        }
        x += breiten[s]
        kachelX += kachelbreiten[s]
    }
    bereiche.sort { $0.nummer < $1.nummer }

    guard let parkplatz = parkRahmen(
        groesse: vorher.size, block: block, andere: nachbarn, park: park, ueberlapp: ueberlapp
    ) else {
        throw Aufteilungsfehler.keinParkplatz
    }

    // Innere Kante nur, wo eine Zeilengrenze über alle Spalten läuft (heute nur bei 2 × 2).
    let grenzen = spalten.indices.map { s in
        Set(hoehen[s].dropLast().reduce(into: [CGFloat]()) { $0.append(($0.last ?? block.minY) + $1) })
    }
    let durchgehend = grenzen.dropFirst().reduce(grenzen.first ?? []) { $0.intersection($1) }
    var kanten = durchgehend.map { Kante(y: $0, xVon: block.minX, xBis: block.maxX) }
    for nachbar in nachbarn where nachbar.rahmen.minY == block.maxY {
        let xVon = max(block.minX, nachbar.rahmen.minX)
        let xBis = min(block.maxX, nachbar.rahmen.maxX)
        if xVon < xBis {
            kanten.append(Kante(y: block.maxY, xVon: xVon, xBis: xBis, nurAbwaerts: true))
        }
    }
    kanten.sort { ($0.y, $0.xVon) < ($1.y, $1.xVon) }

    return Aufteilung(
        monitor: monitor, form: form, stufe: stufe, bereiche: bereiche,
        block: block, parkRahmen: parkplatz, kanten: kanten, andere: nachbarn, hauptBereich: hauptBereich
    )
}

// MARK: - Maße der Bereiche

/// Die Maße aller Bereiche einer Teilform an einem Monitor, in Punkten; Spalten links → rechts, Höhen oben → unten.
public struct Bereichsmasse: Sendable {
    public let breiten: [CGFloat]            // Bereiche: so groß wirken sie
    public let hoehen: [[CGFloat]]
    let kachelbreiten: [CGFloat]             // Kacheln: so viel Platz nehmen sie auf dem Monitor ein
    let kachelhoehen: [[CGFloat]]
    /// Ist ein Bereich dieser Spalte schmaler oder niedriger, als ein gedachter Bildschirm sein darf?
    public func zuKlein(spalte i: Int, faktor: Int) -> Bool {
        breiten[i] < mindestbreite || hoehen[i].contains { $0 < mindesthoehe(faktor: faktor) }
    }
}

let mindestbreite: CGFloat = 640

/// Gemessen am 05.12.2026 (M0, macOS 27.2.1): Der Retina-Modus eines gedachten Bildschirms lässt sich unter etwa 540 Punkten Höhe
/// nicht einschalten (520 nein, 540 ja; die Breite ist unkritisch, 756 × 982 geht).
func mindesthoehe(faktor: Int) -> CGFloat { faktor == 2 ? 540 : 480 }

/// Ebenfalls gemessen: Gedachte Bildschirme mit genau 3840 oder 4096 Pixeln Breite werden nicht aktiv (3836 und 3844 gehen).
private func istSperrbreite(_ punkte: CGFloat, faktor: Int) -> Bool { [3840, 4096].contains(punkte * CGFloat(faktor)) }

/// Die Maße ohne jede Prüfung, für Anzeige und Ziehen.
/// Höhen: Die Spalten mit den meisten Bereichen bestimmen bei gleichen Zeilen die Blockhöhe (Summe ihrer einzeln skalierten Zeilen);
/// Spalten mit anderen Höhen teilen genau diese Höhe nach ihren Anteilen.
public func roheBereichsmasse(monitor: Monitor, form: Teilform, stufe: Stufe) -> Bereichsmasse {
    let rahmen = monitor.rahmen, spalten = form.spalten
    var kachelbreiten = verteilt(rahmen.width, spalten.map(\.breite))
    let breiten: [CGFloat]
    if stufe == .wieHeute {
        // Hier muss der Bereich genau auf seine Kachel passen: Eine Sperrbreite gibt 4 Pixel an die nächste Spalte ab, die letzte an
        // die vorige. Eine einzelne Spalte kann nicht ausweichen (`bereichsmasse` meldet sie).
        let vierPixel: CGFloat = monitor.faktor == 1 ? 4 : 2
        if kachelbreiten.count > 1 {
            for i in kachelbreiten.indices where istSperrbreite(kachelbreiten[i], faktor: monitor.faktor) {
                kachelbreiten[i] -= vierPixel
                kachelbreiten[i + 1 < kachelbreiten.count ? i + 1 : i - 1] += vierPixel
            }
        }
        breiten = kachelbreiten
    } else {
        breiten = kachelbreiten.map(stufe.punkte).map { istSperrbreite($0, faktor: monitor.faktor) ? $0 - 2 : $0 }
    }
    let gleicheZeilen = Teilform.gleich(spalten.map(\.bereiche).max() ?? 1)
    let zeilen = verteilt(rahmen.height, gleicheZeilen).map(stufe.punkte), blockhoehe = zeilen.reduce(0, +)
    return Bereichsmasse(
        breiten: breiten, hoehen: spalten.map { $0.hoehen == gleicheZeilen ? zeilen : verteilt(blockhoehe, $0.hoehen) },
        kachelbreiten: kachelbreiten, kachelhoehen: spalten.map { verteilt(rahmen.height, $0.hoehen) }
    )
}

/// Die Maße mit Prüfung: `zuKlein` unter der Mindestgröße, `stufeNichtMoeglich` bei einer Sperrbreite, die nicht ausweichen kann.
func bereichsmasse(monitor: Monitor, form: Teilform, stufe: Stufe) throws -> Bereichsmasse {
    let masse = roheBereichsmasse(monitor: monitor, form: form, stufe: stufe)
    guard !form.spalten.indices.contains(where: { masse.zuKlein(spalte: $0, faktor: monitor.faktor) }) else {
        throw Aufteilungsfehler.zuKlein
    }
    guard !masse.breiten.contains(where: { istSperrbreite($0, faktor: monitor.faktor) }) else {
        throw Aufteilungsfehler.stufeNichtMoeglich
    }
    return masse
}

/// Teilt `gesamt` Punkte nach Anteilen in ganze Punkte. Glatte Zwölftel wie in Fassung 1.0: abgerundet, der Rest punktweise an die
/// ersten. Ist ein Anteil krumm, rundet jede Linie für sich; so schiebt keine eine andere.
private func verteilt(_ gesamt: CGFloat, _ anteile: [Int]) -> [CGFloat] {
    let g = Int(gesamt), n = Teilform.ganz
    if anteile.allSatisfy({ $0 % 1000 == 0 }) {
        let teile = anteile.map { g * $0 / n }, rest = g - teile.reduce(0, +)
        return teile.enumerated().map { CGFloat($0.offset < rest ? $0.element + 1 : $0.element) }
    }
    var summe = 0, vorige = 0
    return anteile.map { anteil in
        summe += anteil
        let linie = (2 * g * summe + n) / (2 * n)      // kaufmännisch gerundet
        defer { vorige = linie }
        return CGFloat(linie - vorige)
    }
}

extension Teilform {
    /// Nummer des Bereichs in seiner Teilung (1…n): zeilenweise, wenn alle Spalten gleich viele Bereiche haben, sonst spaltenweise.
    public func nummer(spalte: Int, zeile: Int) -> Int {
        let zeilenweise = spalten.allSatisfy { $0.bereiche == spalten[0].bereiche }
        return zeilenweise
            ? zeile * spalten.count + spalte + 1
            : spalten[..<spalte].reduce(0) { $0 + $1.bereiche } + zeile + 1
    }
    /// Die am weitesten links stehende Spalte mit den wenigsten Bereichen.
    var hauptSpalte: Int {
        let wenigste = spalten.map(\.bereiche).min() ?? 1
        return spalten.firstIndex { $0.bereiche == wenigste } ?? 0
    }
    /// Der Bereich, der Hauptbildschirm wird, wenn der Monitor es ist: der unterste der `hauptSpalte`.
    public var hauptBereich: Int { nummer(spalte: hauptSpalte, zeile: spalten[hauptSpalte].bereiche - 1) }
}

extension Aufteilung {
    /// Zuordnung für den Halterplan (Nummern dürfen über mehrere Monitore fortlaufen).
    var geteilt: Halterplan.Geteilt {
        let nummern = bereiche.map(\.nummer).sorted()
        return Halterplan.Geteilt(monitor: monitor.id, bereiche: nummern, hauptBereich: (nummern.first ?? 1) - 1 + form.hauptBereich)
    }
}

extension Gesamtaufteilung {
    /// Dieselbe Teilung mit Bereich `n` als Hauptbildschirm: alles um denselben Betrag verschoben, sodass er bei (0,0) liegt.
    /// Mehr hängt am Hauptbereich nicht. Unbekannte Nummer: unverändert.
    public func mitHauptbereich(_ n: Int) -> Gesamtaufteilung {
        guard let ziel = teile.lazy.flatMap(\.bereiche).first(where: { $0.nummer == n })?.rahmen else { return self }
        return verschoben(ziel.origin, hauptBereich: n)
    }

    /// Dasselbe mit einem ungeteilten Bildschirm als Hauptbildschirm; nil, wenn es ihn hier nicht gibt.
    public func mitHauptbildschirm(ungeteilt id: UInt32) -> Gesamtaufteilung? {
        ungeteilte.first { $0.id == id }.map { verschoben($0.ursprung, hauptBereich: nil) }
    }

    /// Dieselbe Teilung ohne die weggefallenen Monitore: Nur ihre Teile (und damit ihre `wahl`) gehen, Nummern und Rahmen der übrigen
    /// bleiben. Eine gültige Lage ist das erst wieder nach `solllage`.
    public func ohne(_ monitore: Set<UInt32>) -> Gesamtaufteilung {
        var g = self
        g.teile.removeAll { monitore.contains($0.monitor.id) }
        if !g.teile.contains(where: { $0.hauptBereich != nil }) { g.hauptBereich = nil }
        return g
    }

    /// Dieselbe Lage mit den Bereichsnummern von `gebaut` (Platz für Platz); nil, wenn Monitore oder Bereichszahlen nicht passen.
    fileprivate func mitNummern(von gebaut: Gesamtaufteilung) -> Gesamtaufteilung? {
        guard teile.map(\.monitor.id) == gebaut.teile.map(\.monitor.id),
              zip(teile, gebaut.teile).allSatisfy({ $0.bereiche.count == $1.bereiche.count }) else { return nil }
        let alte = zip(teile, gebaut.teile).flatMap { zip($0.bereiche.map(\.nummer), $1.bereiche.map(\.nummer)) }
        let neu = Dictionary(uniqueKeysWithValues: alte)
        var g = self
        g.hauptBereich = hauptBereich.flatMap { neu[$0] }
        for i in g.teile.indices {
            g.teile[i].hauptBereich = teile[i].hauptBereich.flatMap { neu[$0] }
            for b in g.teile[i].bereiche.indices { g.teile[i].bereiche[b].nummer = gebaut.teile[i].bereiche[b].nummer }
        }
        return g
    }

    /// Alles um denselben Betrag verschoben, sodass `ziel` bei (0,0) liegt.
    private func verschoben(_ ziel: CGPoint, hauptBereich n: Int?) -> Gesamtaufteilung {
        let (dx, dy) = (-ziel.x, -ziel.y)
        func ruecke(_ nachbarn: [Nachbar]) -> [Nachbar] {
            nachbarn.map { Nachbar(id: $0.id, vorher: $0.vorher, ursprung: CGPoint(x: $0.ursprung.x + dx, y: $0.ursprung.y + dy)) }
        }
        var g = self
        g.hauptBereich = n
        g.ungeteilte = ruecke(ungeteilte)
        for i in g.teile.indices {
            g.teile[i].block = g.teile[i].block.offsetBy(dx: dx, dy: dy)
            g.teile[i].parkRahmen = g.teile[i].parkRahmen.offsetBy(dx: dx, dy: dy)
            for b in g.teile[i].bereiche.indices {
                g.teile[i].bereiche[b].rahmen = g.teile[i].bereiche[b].rahmen.offsetBy(dx: dx, dy: dy)
            }
            g.teile[i].kanten = g.teile[i].kanten.map {
                Kante(y: $0.y + dy, xVon: $0.xVon + dx, xBis: $0.xBis + dx, nurAbwaerts: $0.nurAbwaerts)
            }
            g.teile[i].andere = ruecke(g.teile[i].andere)
            g.teile[i].hauptBereich = g.teile[i].bereiche.contains { $0.nummer == n } ? n : nil
        }
        return g
    }
}

/// Wer nach dem Zu- oder Aufklappen Hauptbildschirm ist — macOS wählt ihn, und die Wahl wird angenommen: Sie umzulegen tauschte
/// die Schreibtische.
public enum Hauptwahl: Equatable, Sendable {
    case bereich(Int)
    case ungeteilt(UInt32)
}

/// Lage einer laufenden Teilung, nachdem ein Bildschirm ging oder ein ungeteilter zurückkam (plaene/ohne-warnseite.md L, „Umstellen“):
/// `monitore` = die vorhandenen Monitore, wie sie ohne Teilung stünden (Rückweg), `gesamt` = die Teilung darin.
public struct Solllage: Equatable, Sendable {
    public var monitore: [Monitor]
    public var gesamt: Gesamtaufteilung
    public var rueckweg: [Halterplan.Lage] {
        monitore.map { Halterplan.Lage(id: $0.id, ursprung: $0.rahmen.origin, groesse: $0.rahmen.size) }
    }
}

/// nil = nicht rechenbar oder keine Fortsetzung der laufenden Teilung: ein Bildschirm, den der Start nicht kannte, eine Stufe, die in
/// der neuen Lage nicht geht, oder Bereiche mit anderer Größe oder Kachel (Aufnahme und Ausgabe laufen beim Umstellen weiter).
/// Die Bereiche behalten ihre Nummern aus `gebaut`, auch wenn ein Teil fehlt (`ohne`); `haupt` meint diese Nummern. `haupt` nil: Der
/// bisherige Hauptbildschirm ist weg, es gilt der der gerechneten Lage.
public func solllage(startlage: [Monitor], vorhandene: Set<UInt32>, gebaut: Gesamtaufteilung, haupt: Hauptwahl?) -> Solllage? {
    guard vorhandene.isSubset(of: startlage.map(\.id)) else { return nil }
    let rest = restlage(rueckweg: startlage.map { Halterplan.Lage(id: $0.id, ursprung: $0.rahmen.origin, groesse: $0.rahmen.size) },
                        vorhandene: vorhandene)
    let monitore = startlage.compactMap { m -> Monitor? in
        guard let ort = rest.first(where: { $0.id == m.id })?.ursprung else { return nil }
        var neu = m
        neu.rahmen.origin = ort
        neu.istHaupt = ort == .zero
        return neu
    }
    guard let gerechnet = (try? berechneGesamtaufteilung(monitore: monitore, wahl: gebaut.wahl))?.mitNummern(von: gebaut) else { return nil }
    let gesamt: Gesamtaufteilung
    switch haupt {
    case .bereich(let n):
        gesamt = gerechnet.mitHauptbereich(n)
        guard gesamt.hauptBereich == n else { return nil }
    case .ungeteilt(let id):
        guard let g = gerechnet.mitHauptbildschirm(ungeteilt: id) else { return nil }
        gesamt = g
    case nil:
        gesamt = gerechnet
    }
    func gleich(_ a: Bereich, _ b: Bereich) -> Bool {
        a.nummer == b.nummer && a.rahmen.size == b.rahmen.size && a.pixel == b.pixel && a.kachel == b.kachel
    }
    guard zip(gesamt.teile, gebaut.teile).allSatisfy({ $0.bereiche.elementsEqual($1.bereiche, by: gleich) }) else { return nil }
    return Solllage(monitore: monitore, gesamt: gesamt)
}

/// Die alte Lage ohne fehlende Monitore, lückenlos, genau einer bei (0,0); `neue` (dazugekommene, mit
/// gemessener Größe) stehen rechts daneben (plaene/ohne-warnseite.md A, Halter Schritt 2).
public func restlage(rueckweg: [Halterplan.Lage], vorhandene: Set<UInt32>, neue: [Halterplan.Lage] = []) -> [Halterplan.Lage] {
    var lage = rueckweg.filter { vorhandene.contains($0.id) }
    var rahmen = lage.map { CGRect(origin: $0.ursprung, size: $0.groesse) }

    // Für die Wahl des Nachfolgers zählen die alten Mitten, noch vor dem Schließen der Lücken.
    let alt = rueckweg.first { $0.ursprung == .zero }
    func abstand(_ i: Int) -> (CGFloat, UInt32) {
        let dx = rahmen[i].midX - (alt?.groesse.width ?? 0) / 2
        let dy = rahmen[i].midY - (alt?.groesse.height ?? 0) / 2
        return (dx * dx + dy * dy, lage[i].id)
    }
    let haupt = lage.indices.min { abstand($0) < abstand($1) }

    func kleiner(_ a: [Int], _ b: [Int]) -> Bool {
        func flaeche(_ stueck: [Int]) -> CGFloat {
            stueck.reduce(0) { $0 + rahmen[$1].width * rahmen[$1].height }
        }
        let (fa, fb) = (flaeche(a), flaeche(b))
        if fa != fb { return fa < fb }
        return a.map { lage[$0].id }.min()! > b.map { lage[$0].id }.min()!
    }

    // Abstand null fasst zuerst alle schon verbundenen Rahmen zu starren Stücken zusammen.
    var stueck = Array(lage.indices)
    func naechsteKante() -> (von: Int, zu: Int, versatz: CGPoint)? {
        var kuerzester = CGFloat.infinity
        var treffer: (Int, Int, CGPoint)?
        for i in rahmen.indices {
            for j in rahmen.indices where j > i && stueck[i] != stueck[j] {
                let (r, s) = (rahmen[i], rahmen[j])
                // Entlang der Kante nur so weit versetzen, bis ein Punkt gemeinsam ist.
                let dx = max(s.minX - r.maxX + 1, min(0, s.maxX - r.minX - 1))
                let dy = max(s.minY - r.maxY + 1, min(0, s.maxY - r.minY - 1))
                let wege = [CGPoint(x: s.minX - r.maxX, y: dy), CGPoint(x: s.maxX - r.minX, y: dy),
                            CGPoint(x: dx, y: s.minY - r.maxY), CGPoint(x: dx, y: s.maxY - r.minY)]
                for weg in wege {
                    let quadrat = weg.x * weg.x + weg.y * weg.y
                    if quadrat < kuerzester {
                        kuerzester = quadrat
                        treffer = (stueck[i], stueck[j], weg)
                    }
                }
            }
        }
        return treffer
    }

    // Bei einer Überlappung wäre die Kante des Hindernisses schon auf kürzerem Weg erreichbar.
    while lage.count < rueckweg.count, let weg = naechsteKante() {
        let a = lage.indices.filter { stueck[$0] == weg.von }
        let b = lage.indices.filter { stueck[$0] == weg.zu }
        let aRueckt = kleiner(a, b)
        let dx = aRueckt ? weg.versatz.x : -weg.versatz.x
        let dy = aRueckt ? weg.versatz.y : -weg.versatz.y
        for i in (aRueckt ? a : b) {
            rahmen[i] = rahmen[i].offsetBy(dx: dx, dy: dy)
            stueck[i] = aRueckt ? weg.zu : weg.von
        }
    }

    if let haupt {
        let ursprung = rahmen[haupt].origin
        for i in lage.indices {
            lage[i].ursprung = rahmen[i].offsetBy(dx: -ursprung.x, dy: -ursprung.y).origin
        }
    }
    let orte = abraeumLage(rueckweg: lage, gedachte: neue.map { ($0.id, $0.groesse) })
    return lage + neue.map { Halterplan.Lage(id: $0.id, ursprung: orte[$0.id]!, groesse: $0.groesse) }
}

/// `hindernisse` (Teil B): schon vergebene Parkplätze anderer Monitore — der Kandidat hält zu ihnen 1 Pt Abstand, sie sind
/// aber nie Anker.
public func parkRahmen(
    groesse: CGSize, block: CGRect, andere: [Nachbar], park: Parkwahl, ueberlapp: CGFloat, hindernisse: [CGRect] = []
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
            }) && hindernisse.allSatisfy({ mitAbstand.intersection($0).isEmpty }) {
                return kandidat
            }
        }
    }
    return nil
}

public func halterplan(_ a: Aufteilung, monitorMillimeter: CGSize) -> Halterplan {
    let monitorgroesse = a.monitor.rahmen.size
    let neu = a.bereiche.map { bereich in
        Halterplan.Neu(
            nummer: bereich.nummer, punkte: bereich.rahmen.size, pixel: bereich.pixel,
            faktor: a.monitor.faktor, bildrate: a.monitor.bildrate,
            millimeter: CGSize(
                width: monitorMillimeter.width * bereich.kachel.width / monitorgroesse.width,
                height: monitorMillimeter.height * bereich.kachel.height / monitorgroesse.height
            ),
            ursprung: bereich.rahmen.origin
        )
    }
    var bestehende = a.andere.map {
        Halterplan.Lage(id: $0.id, ursprung: $0.ursprung, groesse: $0.vorher.size)
    }
    bestehende.append(Halterplan.Lage(id: a.monitor.id, ursprung: a.parkRahmen.origin, groesse: monitorgroesse))
    var rueckweg = a.andere.map { Halterplan.Lage(id: $0.id, ursprung: $0.vorher.origin, groesse: $0.vorher.size) }
    rueckweg.append(Halterplan.Lage(id: a.monitor.id, ursprung: a.monitor.rahmen.origin, groesse: monitorgroesse))
    return Halterplan(neu: neu, bestehende: bestehende, rueckweg: rueckweg, geteilte: [a.geteilt])
}

// MARK: - Teil B: mehrere Monitore gleichzeitig (plaene/teil-b-mehrere-monitore.md, B1)

/// Die Gesamtrechnung über mehrere geteilte Monitore: jeden Teil unabhängig mit `berechneAufteilung` rechnen, höchstens eine
/// gemeinsame Verschiebung (Ursprungswechsel, wenn der Hauptbildschirm geteilt ist), dann die Gesamtlage prüfen und die
/// Parkplätze nacheinander vergeben. `monitore` = alle angeschlossenen echten Bildschirme einschließlich der geteilten.
/// Ein einziger Teil liefert genau `berechneAufteilung` (bitgleich zu heute).
public func berechneGesamtaufteilung(
    monitore: [Monitor], wahl: [Teilwahl], park: Parkwahl = .auto, ueberlapp: CGFloat = 0
) throws -> Gesamtaufteilung {
    // 1. Reihenfolge nach alter Lage; unbekannte oder doppelte uuid (erzeugt die Oberfläche nicht) → zuKlein.
    guard !wahl.isEmpty, Set(wahl.map(\.uuid)).count == wahl.count else { throw Aufteilungsfehler.zuKlein }
    var paare: [(monitor: Monitor, wahl: Teilwahl)] = []
    for w in wahl {
        guard let m = monitore.first(where: { $0.uuid == w.uuid }) else { throw Aufteilungsfehler.zuKlein }
        paare.append((m, w))
    }
    paare.sort { ($0.monitor.rahmen.minX, $0.monitor.rahmen.minY, $0.monitor.uuid)
        < ($1.monitor.rahmen.minX, $1.monitor.rahmen.minY, $1.monitor.uuid) }
    func uebrige(_ m: Monitor) -> [Monitor] { monitore.filter { $0.uuid != m.uuid } }

    // 2. Ein Teil: genau die heutige Rechnung.
    if paare.count == 1 {
        let (m, w) = paare[0]
        let teil = try berechneAufteilung(
            monitor: m, form: w.form, stufe: w.stufe, andere: uebrige(m), park: park, ueberlapp: ueberlapp
        )
        return Gesamtaufteilung(teile: [teil], ungeteilte: teil.andere, hauptBereich: teil.hauptBereich)
    }

    // 3. Mehrere: jeden Teil einzeln gegen die echten übrigen Monitore in alter Lage. Kein Teil darf einen Nachbarn
    //    schieben; der Teil mit Hauptbereich darf alle Nachbarn nur gemeinsam um denselben Versatz T rücken.
    var teile: [Aufteilung] = []
    var versatz = CGPoint.zero
    for (m, w) in paare {
        let teil = try berechneAufteilung(
            monitor: m, form: w.form, stufe: w.stufe, andere: uebrige(m), park: park, ueberlapp: ueberlapp
        )
        let verschiebungen = teil.andere.map {
            CGPoint(x: $0.ursprung.x - $0.vorher.minX, y: $0.ursprung.y - $0.vorher.minY)
        }
        if teil.hauptBereich != nil {
            let t = verschiebungen.first ?? .zero
            guard verschiebungen.allSatisfy({ $0 == t }) else { throw Aufteilungsfehler.stufeNichtMoeglich }
            versatz = t
        } else {
            guard verschiebungen.allSatisfy({ $0 == .zero }) else { throw Aufteilungsfehler.stufeNichtMoeglich }
        }
        teile.append(teil)
    }

    // 4. T auf die übrigen Teile und die ungeteilten anwenden; Gesamtlage prüfen (verbunden, ohne Überlappung).
    for index in teile.indices where teile[index].hauptBereich == nil {
        teile[index].block = teile[index].block.offsetBy(dx: versatz.x, dy: versatz.y)
        for b in teile[index].bereiche.indices {
            teile[index].bereiche[b].rahmen = teile[index].bereiche[b].rahmen.offsetBy(dx: versatz.x, dy: versatz.y)
        }
    }
    let geteilt = Set(paare.map(\.monitor.uuid))
    let ungeteilte = monitore.filter { !geteilt.contains($0.uuid) }.sorted { $0.id < $1.id }.map {
        Nachbar(id: $0.id, vorher: $0.rahmen,
                ursprung: CGPoint(x: $0.rahmen.minX + versatz.x, y: $0.rahmen.minY + versatz.y))
    }
    guard gueltigeGesamtlage(teile.map(\.block) + ungeteilte.map(\.rahmen)) else {
        throw Aufteilungsfehler.stufeNichtMoeglich
    }

    // 5. Parkplätze nacheinander: Anker = eigener Block + ungeteilte + andere Blöcke; schon vergebene sind Hindernisse.
    var parks: [CGRect] = []
    for (index, teil) in teile.enumerated() {
        let andereBloecke = teile.enumerated().filter { $0.offset != index }.map {
            Nachbar(id: $0.element.monitor.id, vorher: $0.element.block, ursprung: $0.element.block.origin)
        }
        guard let platz = parkRahmen(
            groesse: teil.monitor.rahmen.size, block: teil.block, andere: ungeteilte + andereBloecke,
            park: park, ueberlapp: ueberlapp, hindernisse: parks
        ) else {
            throw Aufteilungsfehler.keinParkplatz
        }
        parks.append(platz)
    }

    // Nummern fortlaufend, Hauptbereich global, `andere` je Teil in der Endlage, keine Kanten.
    var hauptBereich: Int?
    var erste = 0
    for index in teile.indices {
        for b in teile[index].bereiche.indices { teile[index].bereiche[b].nummer += erste }
        if let h = teile[index].hauptBereich {
            teile[index].hauptBereich = h + erste
            hauptBereich = h + erste
        }
        erste += teile[index].bereiche.count
        teile[index].parkRahmen = parks[index]
        teile[index].kanten = []
    }
    for index in teile.indices {
        let geparkt = teile.indices.filter { $0 != index }.map {
            Nachbar(id: teile[$0].monitor.id, vorher: teile[$0].monitor.rahmen, ursprung: parks[$0].origin)
        }
        teile[index].andere = (ungeteilte + geparkt).sorted { $0.id < $1.id }
    }
    return Gesamtaufteilung(teile: teile, ungeteilte: ungeteilte, hauptBereich: hauptBereich)
}

/// Halterplan für eine Gesamtaufteilung. `millimeter` je Monitor-id; fehlt ein Eintrag (oder ist er 0), gilt wie in der App
/// 0,2646 mm je Pixel. `neu` = alle Bereiche; `bestehende` = erst die ungeteilten nach id, dann die geteilten in
/// Teil-Reihenfolge an ihrem Parkplatz; `rueckweg` ebenso in alter Lage. Für einen Teil gleich `halterplan(_:monitorMillimeter:)`.
public func halterplan(_ g: Gesamtaufteilung, millimeter: [UInt32: CGSize]) -> Halterplan {
    var neu: [Halterplan.Neu] = []
    for teil in g.teile {
        var mm = millimeter[teil.monitor.id] ?? .zero
        if !(mm.width > 0 && mm.height > 0) {
            let f = CGFloat(max(1, teil.monitor.faktor))
            mm = CGSize(width: teil.monitor.rahmen.width * f * 0.2646, height: teil.monitor.rahmen.height * f * 0.2646)
        }
        neu += halterplan(teil, monitorMillimeter: mm).neu
    }
    let bestehende = g.ungeteilte.map { Halterplan.Lage(id: $0.id, ursprung: $0.ursprung, groesse: $0.vorher.size) }
        + g.teile.map { Halterplan.Lage(id: $0.monitor.id, ursprung: $0.parkRahmen.origin, groesse: $0.monitor.rahmen.size) }
    let rueckweg = g.ungeteilte.map { Halterplan.Lage(id: $0.id, ursprung: $0.vorher.origin, groesse: $0.vorher.size) }
        + g.teile.map { Halterplan.Lage(id: $0.monitor.id, ursprung: $0.monitor.rahmen.origin, groesse: $0.monitor.rahmen.size) }
    return Halterplan(neu: neu, bestehende: bestehende, rueckweg: rueckweg, geteilte: g.teile.map(\.geteilt))
}

/// Wie `gueltigeLage`, aber für beliebig viele Rahmen (mehrere Blöcke + ungeteilte): keine Überlappung, alle verbunden.
private func gueltigeGesamtlage(_ rahmen: [CGRect]) -> Bool {
    guard !rahmen.isEmpty else { return true }
    var verbindungen = Array(repeating: [Int](), count: rahmen.count)
    for (index, erster) in rahmen.enumerated() {
        for andererIndex in rahmen.indices.dropFirst(index + 1) {
            let zweiter = rahmen[andererIndex]
            guard erster.intersection(zweiter).isEmpty else { return false }
            if beruehren(erster, zweiter) {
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

/// Lage für das schonende Abräumen (plaene/schonend-abraeumen.md, H2): Die echten Bildschirme kommen auf ihren alten
/// Ursprung (der alte Hauptbildschirm wieder bei (0,0)); die gedachten — sie bleiben bis zum Prozess-Ende aktiv — stehen
/// in einer Reihe rechts daneben: der erste bündig an der rechten Kante des am weitesten rechts endenden echten
/// Bildschirms, Oberkante gleich dessen Oberkante, jeder weitere rechts an den vorigen. So überlappt nichts.
public func abraeumLage(rueckweg: [Halterplan.Lage], gedachte: [(id: UInt32, groesse: CGSize)]) -> [UInt32: CGPoint] {
    var lage: [UInt32: CGPoint] = [:]
    var rechtsAussen: CGRect?
    for echt in rueckweg {
        lage[echt.id] = echt.ursprung
        let rahmen = CGRect(origin: echt.ursprung, size: echt.groesse)
        if rechtsAussen == nil || rahmen.maxX > rechtsAussen!.maxX { rechtsAussen = rahmen }
    }
    var x = rechtsAussen?.maxX ?? 0
    let y = rechtsAussen?.minY ?? 0
    for gedacht in gedachte {
        lage[gedacht.id] = CGPoint(x: x, y: y)
        x += gedacht.groesse.width
    }
    return lage
}

private func ankerAmMaximum(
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

private func gueltigeLage(block: CGRect, andere: [Nachbar]) -> Bool {
    // Der Block ist vollständig gekachelt und kann deshalb als ein Rahmen geprüft werden.
    let rahmen = [block] + andere.map(\.rahmen)
    var verbindungen = Array(repeating: [Int](), count: rahmen.count)
    for (index, erster) in rahmen.enumerated() {
        for andererIndex in rahmen.indices.dropFirst(index + 1) {
            let zweiter = rahmen[andererIndex]
            guard erster.intersection(zweiter).isEmpty else { return false }
            if beruehren(erster, zweiter) {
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

private func beruehren(_ a: CGRect, _ b: CGRect) -> Bool {
    let nebeneinander = a.maxX == b.minX || b.maxX == a.minX
    let uebereinander = a.maxY == b.minY || b.maxY == a.minY
    let gemeinsameHoehe = min(a.maxY, b.maxY) - max(a.minY, b.minY)
    let gemeinsameBreite = min(a.maxX, b.maxX) - max(a.minX, b.minX)
    return (nebeneinander && gemeinsameHoehe >= 1) || (uebereinander && gemeinsameBreite >= 1)
}
