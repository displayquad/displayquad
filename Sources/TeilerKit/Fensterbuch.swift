import CoreGraphics
import Foundation

public struct Buchwert: Equatable, Sendable {
    public var zeit: TimeInterval
    public var monitor: String
    public var bereich: Int
    public var kachelpunkt: CGPoint
    public var groesse: CGSize
    public var vollbild: Bool
    /// Fensterbuch Teil 2 M: Fenster auf einem ungeteilten Bildschirm (`monitor` = dessen UUID, `bereich` 0, `vollbild` false).
    public var aussen: Bool

    public init(zeit: TimeInterval, monitor: String, bereich: Int, kachelpunkt: CGPoint, groesse: CGSize, vollbild: Bool,
                aussen: Bool = false) {
        self.zeit = zeit
        self.monitor = monitor
        self.bereich = bereich
        self.kachelpunkt = kachelpunkt
        self.groesse = groesse
        self.vollbild = vollbild
        self.aussen = aussen
    }

    /// Wert für ein Fenster auf einem ungeteilten Bildschirm (`schirm` = dessen Rahmen in derselben Welt).
    public static func aussen(zeit: TimeInterval, monitor: String, schirm: CGRect, fenster: CGRect) -> Buchwert {
        Buchwert(zeit: zeit, monitor: monitor, bereich: 0, kachelpunkt: CGPoint(x: fenster.midX - schirm.minX, y: fenster.midY - schirm.minY),
                 groesse: fenster.size, vollbild: false, aussen: true)
    }
}

public struct Buchfoto: Equatable, Sendable {
    public var nummer: Int
    public var pid: Int32
    public var app: String
    public var wert: Buchwert

    public init(nummer: Int, pid: Int32, app: String, wert: Buchwert) {
        self.nummer = nummer
        self.pid = pid
        self.app = app
        self.wert = wert
    }
}

public struct Bucheintrag: Equatable, Sendable {
    public var nummer: Int
    public var pid: Int32
    public var app: String
    public var wert: Buchwert
    public var juenger: Bool
    /// Fensterbuch Teil 2 „vorn“: der gültige Wert stammt aus dem letzten geschriebenen Foto vor der Grenze (nie bei `juenger`).
    public var vorn: Bool

    public init(nummer: Int, pid: Int32, app: String, wert: Buchwert, juenger: Bool, vorn: Bool = false) {
        self.nummer = nummer
        self.pid = pid
        self.app = app
        self.wert = wert
        self.juenger = juenger
        self.vorn = vorn
    }
}

public final class Fensterbuch: @unchecked Sendable {
    private struct Verlauf {
        var pid: Int32
        var app: String
        var werte: [Buchwert]
    }

    private let sperre = NSLock()
    private var verlaeufe: [Int: Verlauf] = [:]
    private var ruhezeit: TimeInterval?
    private var vollbildMerker: [Int: (rahmen: CGRect, wert: Bool)] = [:]
    /// Teil 2 „vorn“: Fotozeiten (Listenzeit) der letzten 5 Schreibvorgänge, älteste zuerst.
    private var fotozeiten: [TimeInterval] = []
    /// Wo die Fenster nach dem Teilen lagen, auch die hinter einem Vollbild: Die sieht kein Foto, und dort verschiebt sie niemand.
    private var plaetze: [Int: Buchfoto] = [:]

    public init() {}

    /// `darf` läuft unter der Sperre und darf das Buch nicht erneut aufrufen.
    public func schreibe(_ fotos: [Buchfoto], darf: () -> Bool) {
        sperre.lock()
        defer { sperre.unlock() }
        guard ruhezeit == nil, darf() else { return }
        if let fotozeit = fotos.map(\.wert.zeit).max() {   // alle gleich; sonst gilt die größte
            if fotozeiten.count == 5 { fotozeiten.removeFirst() }
            fotozeiten.append(fotozeit)
        }
        for foto in fotos {
            var werte = verlaeufe[foto.nummer]?.werte ?? []
            if werte.count == 3 { werte.removeFirst() }
            werte.append(foto.wert)
            verlaeufe[foto.nummer] = Verlauf(pid: foto.pid, app: foto.app, werte: werte)
        }
    }

    /// Nach dem Stellen beim Teilen, auch während das Buch ruht. `bekannte` behalten ihren Platz: Bei der Rückkehr stehen die Fenster aus
    /// dem Buch zu diesem Zeitpunkt noch nicht richtig. Rückgabe: Zahl der gemerkten.
    @discardableResult
    public func merkePlaetze(_ neue: [Buchfoto], ausser bekannte: Set<Int> = []) -> Int {
        sperre.lock()
        defer { sperre.unlock() }
        let zuMerken = neue.filter { !bekannte.contains($0.nummer) }
        for p in zuMerken { plaetze[p.nummer] = p }
        return zuMerken.count
    }

    /// `gueltige()`, dazu die Plätze der nie fotografierten Fenster. Nur für die Rückkehr: Ohne sie hielte die den Ort für richtig, an
    /// dem macOS diese Fenster beim Abbau gesammelt hat (24.12.2026: 5 von 5 im falschen Bereich).
    public func fuerRueckkehr() -> [Bucheintrag] {
        let fotografiert = gueltige()
        let nummern = Set(fotografiert.map(\.nummer))
        sperre.lock()
        defer { sperre.unlock() }
        let uebrige = plaetze.values.filter { !nummern.contains($0.nummer) }
            .map { Bucheintrag(nummer: $0.nummer, pid: $0.pid, app: $0.app, wert: $0.wert, juenger: false) }
        return (fotografiert + uebrige).sorted { $0.nummer < $1.nummer }
    }

    public func ruhen(ab t: TimeInterval) -> Bool {
        sperre.lock()
        defer { sperre.unlock() }
        guard ruhezeit == nil else { return false }
        ruhezeit = t
        return true
    }

    public var ruht: Bool {
        sperre.lock()
        defer { sperre.unlock() }
        return ruhezeit != nil
    }

    public func gueltige() -> [Bucheintrag] {
        sperre.lock()
        defer { sperre.unlock() }
        let grenze = ruhezeit.map { $0 - 2 }
        let vornZeit = Self.vornZeit(fotozeiten, grenze: grenze)
        return verlaeufe.sorted { $0.key < $1.key }.compactMap { nummer, verlauf in
            Self.eintrag(nummer: nummer, verlauf: verlauf, grenze: grenze, vornZeit: vornZeit)
        }
    }

    /// Teil 2 P: derselbe gültige Eintrag wie in `gueltige()`, für eine Nummer (gilt auch, während das Buch ruht).
    public func eintrag(nummer: Int) -> Bucheintrag? {
        sperre.lock()
        defer { sperre.unlock() }
        guard let verlauf = verlaeufe[nummer] else { return nil }
        let grenze = ruhezeit.map { $0 - 2 }
        return Self.eintrag(nummer: nummer, verlauf: verlauf, grenze: grenze,
                            vornZeit: Self.vornZeit(fotozeiten, grenze: grenze))
    }

    /// Das Fenster gehört laut Buch (gültiger Eintrag, sonst Platz vom Teilen) auf einen Monitor, der in diesem Lauf fehlt: Es liegt nur
    /// vorübergehend hier, ein Foto überschriebe seinen Platz.
    public func wartet(nummer: Int, pid: Int32, bekannte: Set<String>) -> Bool {
        let gueltig = eintrag(nummer: nummer).map { (pid: $0.pid, monitor: $0.wert.monitor) }
        sperre.lock()
        defer { sperre.unlock() }
        guard let e = gueltig ?? plaetze[nummer].map({ (pid: $0.pid, monitor: $0.wert.monitor) }) else { return false }
        return e.pid == pid && !bekannte.contains(e.monitor)
    }

    /// Größte gemerkte Fotozeit ≤ Grenze (ohne Grenze: die größte überhaupt).
    private static func vornZeit(_ zeiten: [TimeInterval], grenze: TimeInterval?) -> TimeInterval? {
        (grenze.map { g in zeiten.filter { $0 <= g } } ?? zeiten).max()
    }

    private static func eintrag(nummer: Int, verlauf: Verlauf, grenze: TimeInterval?, vornZeit: TimeInterval?) -> Bucheintrag? {
        let werte = verlauf.werte
        let passende = grenze.map { grenze in werte.filter { $0.zeit <= grenze } } ?? werte
        let neuester = passende.reversed().max { $0.zeit < $1.zeit }
        guard let wert = neuester ?? werte.min(by: { $0.zeit < $1.zeit }) else { return nil }
        let juenger = neuester == nil
        let vorn = !juenger && vornZeit != nil && wert.zeit == vornZeit
        return Bucheintrag(nummer: nummer, pid: verlauf.pid, app: verlauf.app, wert: wert, juenger: juenger, vorn: vorn)
    }

    public func weiter() {
        sperre.lock()
        defer { sperre.unlock() }
        ruhezeit = nil
    }

    public func behalteNur(_ nummern: Set<Int>) {
        sperre.lock()
        defer { sperre.unlock() }
        guard ruhezeit == nil, !nummern.isEmpty else { return }
        verlaeufe = verlaeufe.filter { nummern.contains($0.key) }
        plaetze = plaetze.filter { nummern.contains($0.key) }
        vollbildMerker = vollbildMerker.filter { nummern.contains($0.key) }
    }

    public func merkeVollbild(nummer: Int, rahmen: CGRect, wert: Bool) {
        sperre.lock()
        defer { sperre.unlock() }
        vollbildMerker[nummer] = (rahmen, wert)
    }

    public func vollbildWert(nummer: Int, rahmen: CGRect?) -> Bool? {
        sperre.lock()
        defer { sperre.unlock() }
        guard let merker = vollbildMerker[nummer] else { return nil }
        if let rahmen {
            guard abs(merker.rahmen.minX - rahmen.minX) <= 1,
                  abs(merker.rahmen.minY - rahmen.minY) <= 1,
                  abs(merker.rahmen.width - rahmen.width) <= 1,
                  abs(merker.rahmen.height - rahmen.height) <= 1 else { return nil }
        }
        return merker.wert
    }
}
