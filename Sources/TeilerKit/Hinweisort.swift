// Hinweisort.swift — Z3c: welcher Bildschirm zeigt das Hinweisfenster „Bildschirme werden auf-/abgebaut“. Rein, ohne AppKit.
// Plan „Hinweisfenster“ 1.3: Teilschritte (H2), „Fertig“ (F), bisheriger Bildschirm bleibt (H3).
import CoreGraphics

/// Ein Teilschritt im Hinweisfenster (Plan „Hinweisfenster“ H2). Die Texte stehen in der App (`T.warteschritt`).
public enum Warteschritt: String, CaseIterable, Equatable, Sendable {
    case bereicheSchliessen          // Abbau: Bereiche schließen
    case macOrdnet                   // Abbau: warten, bis macOS die Bildschirme neu geordnet hat
    case fensterZurueck              // Abbau: Fenster an ihren Platz zurückstellen (nur wenn B4 wirklich läuft)
    case ruhigWarten                 // Lücke: Bild prüfen und kurz warten
    case bereicheAnlegen             // Aufbau: Bereiche anlegen
    case fensterStellen              // Aufbau: Fenster in ihre Bereiche stellen (nur mit Buch)
    case bildPruefen                 // Aufbau: Bild der Bereiche prüfen (nur ohne Rückfrage)
    case nacharbeitFenster           // Aufbau: übrige Fenster stellen (zweiter Versuch)
}

/// Was das Hinweisfenster gerade sagen soll: aufbauen, abbauen oder fertig — dazu die Kennungen der geteilten Monitore
/// (dort erscheint das Fenster nur, wenn kein ungeteilter echter Bildschirm frei ist — Feinschliff T1), die Schritte der
/// laufenden Phase und der laufende Schritt (Index in `schritte`; erledigt = alles davor).
public struct Wartehinweis: Equatable, Sendable {
    public enum Art: Equatable, Sendable { case aufbau, abbau, fertig }
    public let art: Art
    public let geteilte: [UInt32]
    public let schritte: [Warteschritt]
    public let aktuell: Int?
    /// Ein Satz unter den Schritten, nur bei „fertig“ (wo die Vollbild-Fenster jetzt liegen).
    public let zusatz: String?
    public init(art: Art, geteilte: [UInt32], schritte: [Warteschritt] = [], aktuell: Int? = nil, zusatz: String? = nil) {
        self.art = art
        self.geteilte = geteilte
        self.schritte = schritte
        self.aktuell = aktuell
        self.zusatz = art == .fertig ? zusatz : nil
    }
}

public enum Hinweisort {
    /// Wählt den Bildschirm für das Hinweisfenster. Gedachte Bildschirme sind immer ausgeschlossen. ZUERST gilt die Wahl
    /// unter den ungeteilten echten Bildschirmen: der, dessen Rahmen den Zeiger enthält, sonst der Hauptbildschirm (falls
    /// darunter), sonst der erste der Liste. Ist dort keiner übrig (Rückfall, Feinschliff T1), gilt dieselbe Vorrangregel auf
    /// den echten geteilten Monitoren; „erster“ ist dort die kleinste Bildschirm-ID (unabhängig von der Listenreihenfolge).
    /// Plan „Hinweisfenster“ H3: Liegt der bisherige Bildschirm (`bisher`) in der Stufe, aus der die Regel ohnehin wählen
    /// würde, bleibt er — kein Springen; sonst gilt die Regel. nil nur, wenn es gar keinen echten Bildschirm gibt.
    public static func waehle(zeiger: CGPoint?, bildschirme: [(id: UInt32, rahmen: CGRect, gedacht: Bool)],
                              geteilte: [UInt32], haupt: UInt32, bisher: UInt32? = nil) -> UInt32? {
        let echte = bildschirme.filter { !$0.gedacht }
        let rest = echte.filter { !geteilte.contains($0.id) }
        if !rest.isEmpty {
            if let b = bisher, rest.contains(where: { $0.id == b }) { return b }
            if let z = zeiger, let treffer = rest.first(where: { $0.rahmen.contains(z) }) { return treffer.id }
            if rest.contains(where: { $0.id == haupt }) { return haupt }
            return rest.first?.id
        }
        if let b = bisher, echte.contains(where: { $0.id == b }) { return b }
        if let z = zeiger, let treffer = echte.first(where: { $0.rahmen.contains(z) }) { return treffer.id }
        if echte.contains(where: { $0.id == haupt }) { return haupt }
        return echte.map(\.id).min()
    }
}
