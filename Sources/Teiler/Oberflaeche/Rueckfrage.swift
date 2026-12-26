// Rückfrage.swift — „Aufteilung behalten?“ mit Zähler. Öffnet sich bei `.probe`, schließt sich bei jedem anderen Zustand.
// Steht auf JEDEM Monitor einmal (sein Wunsch 24.12.2026: auf dem linken Studio übersah er sie, während er am MacBook arbeitete); eine
// Antwort auf irgendeinem gilt für alle (ein Klick genügt auch auf einem Feld ohne Tastatur, nachgemessen). Ort je Monitor:
// `Rueckfrageort`, aus CG-Weltkoordinaten, nicht aus NSScreen.
import AppKit
import CoreGraphics
import SwiftUI
import TeilerKit

/// Randloses, schwebendes Feld, das Tastatureingaben annimmt (Esc = Zurück). Nicht aktivierend (`.nonactivatingPanel` im
/// Initialisierer): macOS lehnte das frühere `NSApp.activate()` ohne Nutzerhandlung ab, die Eingabetaste ging an die zuvor
/// aktive App (gemessen 12.12.2026, Systemmitschnitt `probelauf/sitzung-2026-12-12-1654`); so nimmt das Feld die Tastatur an.
final class RueckfragePanel: NSPanel {
    var beiEsc: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { beiEsc?() }
}

@MainActor final class Rueckfrage {
    private let ansicht: Ansicht
    private var felder: [RueckfragePanel] = []

    init(ansicht: Ansicht) { self.ansicht = ansicht }

    private var sitzung: SitzungSteuerung { ansicht.sitzung }

    /// Bei jeder Änderung der Sitzung aufrufen.
    func aktualisieren() {
        guard case .probe = sitzung.zustand, sitzung.rueckfrageZeigen else { schliessen(); return }
        if felder.isEmpty { oeffnen() }
    }

    private func oeffnen() {
        var (orte, mitZeiger) = Rueckfrageort.waehle(monitore: sitzung.rueckfrageflaechen, zeiger: CGEvent(source: nil)?.location)
        if orte.isEmpty { orte = [CGDisplayBounds(CGMainDisplayID())] }
        felder = orte.map(feld)
        felder.forEach { $0.orderFrontRegardless() }
        felder[mitZeiger].makeKeyAndOrderFront(nil)  // kein NSApp.activate: nach dem Schließen tippt die vorige App weiter
        Protokoll.schreibe("Rückfrage auf \(felder.count) Monitoren")
    }

    /// Ein Feld in der Mitte dieser Fläche.
    private func feld(auf flaeche: CGRect) -> RueckfragePanel {
        let hosting = NSHostingController(rootView: RueckfrageAnsicht(
            ansicht: ansicht,
            zurueck: { [weak self] in self?.zurueck() },
            behalten: { [weak self] in self?.behalten() }))
        let p = RueckfragePanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 170),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.contentViewController = hosting
        p.isReleasedWhenClosed = false
        p.level = .screenSaver                       // über den Bereichen; der Vorhang (+ 1) öffnet sich gleichzeitig
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.beiEsc = { [weak self] in self?.zurueck() }
        p.contentView?.layoutSubtreeIfNeeded()
        let groesse = p.contentView?.fittingSize ?? CGSize(width: 420, height: 170)
        // CG (y nach unten) → AppKit (y nach oben): y = Haupthöhe − CG-maxY
        let haupthoehe = CGDisplayBounds(CGMainDisplayID()).height
        p.setFrame(NSRect(x: flaeche.midX - groesse.width / 2, y: haupthoehe - flaeche.midY - groesse.height / 2,
                          width: groesse.width, height: groesse.height), display: true)
        return p
    }

    private func schliessen() {
        for p in felder {
            p.orderOut(nil)
            p.contentViewController = nil
        }
        felder = []
    }

    private func zurueck() { sitzung.beenden(.nutzer) }
    private func behalten() { if sitzung.alleBereicheHabenBild { sitzung.behalten() } }
}

struct RueckfrageAnsicht: View {
    @ObservedObject var ansicht: Ansicht
    var zurueck: () -> Void
    var behalten: () -> Void

    private var rest: Int {
        if case .probe(let r) = ansicht.sitzung.zustand { return r }
        return 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(T.rueckfrageTitel)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 22).padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(nsColor: .systemRed))
            VStack(alignment: .leading, spacing: 0) {
                Text(T.zurueckIn(rest)).font(.system(size: 17)).monospacedDigit()
                if !ansicht.sitzung.alleBereicheHabenBild {
                    Text(T.wartetAufBild).font(.system(size: 12)).foregroundStyle(.secondary).padding(.top, 4)
                }
                HStack(spacing: 10) {
                    Button(T.zurueck, action: zurueck)
                        .buttonStyle(RueckfrageKnopf(hervorgehoben: true))
                        .keyboardShortcut(.defaultAction)          // Standard = Zurück (Eingabetaste); Esc fängt das Feld selbst ab
                    Button(T.behalten, action: behalten)
                        .buttonStyle(RueckfrageKnopf(hervorgehoben: false))
                        .disabled(!ansicht.sitzung.alleBereicheHabenBild)
                }
                .padding(.top, 16)
            }
            .padding(.horizontal, 22).padding(.top, 16).padding(.bottom, 22)
        }
        .frame(width: 420, alignment: .leading)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(Rectangle().strokeBorder(Color(nsColor: .systemRed), lineWidth: 3))
        .id(Sprache.aktuell)          // Sprachwechsel baut die Ansicht neu auf
    }
}

struct RueckfrageKnopf: ButtonStyle {
    let hervorgehoben: Bool
    @Environment(\.isEnabled) private var aktiv

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .frame(maxWidth: .infinity).frame(height: 40)
            .foregroundStyle(hervorgehoben ? Color.white : Color.primary)
            .background(RoundedRectangle(cornerRadius: 3).fill(hervorgehoben ? Color.accentColor : Color.clear))
            .overlay(RoundedRectangle(cornerRadius: 3)
                .strokeBorder(hervorgehoben ? Color.accentColor : Color.primary.opacity(0.4), lineWidth: 1))
            .opacity(aktiv ? (configuration.isPressed ? 0.75 : 1) : 0.35)
            .contentShape(Rectangle())
    }
}
