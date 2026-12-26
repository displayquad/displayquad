import AppKit
import TeilerKit

final class Systemereignisse: NSObject {
    private static let sperrmeldung = Notification.Name("com.apple.screenIsLocked")
    private static let entsperrmeldung = Notification.Name("com.apple.screenIsUnlocked")   // Sperre (plaene/dauerfassung-sperre.md)
    private let melde: (Systemsignal) -> Void
    private var beobachter: [(zentrum: NotificationCenter, token: NSObjectProtocol)] = []

    init(melde: @escaping (Systemsignal) -> Void) {
        self.melde = melde
    }

    deinit {
        stoppe()
    }

    /// Meldet nur; was daraus folgt, entscheidet die Sitzung (vor „läuft“ die bisherigen Wege, danach `Lageregel`).
    func starte() {
        guard beobachter.isEmpty else { return }

        let arbeitsplatz = NSWorkspace.shared.notificationCenter
        let arbeitsplatzSignale: [(Notification.Name, Systemsignal)] = [
            (NSWorkspace.willSleepNotification, .ruhezustand),
            (NSWorkspace.screensDidSleepNotification, .bildschirmeSchlafen),
            (NSWorkspace.sessionDidResignActiveNotification, .sitzungInaktiv),
            (NSWorkspace.screensDidWakeNotification, .bildschirmeWach),
        ]
        for (name, signal) in arbeitsplatzSignale {
            let token = arbeitsplatz.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.melde(signal)
            }
            beobachter.append((arbeitsplatz, token))
        }

        let app = NotificationCenter.default
        let token = app.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                    object: nil, queue: .main) { [weak self] _ in
            self?.melde(.bildschirmmeldung)
        }
        beobachter.append((app, token))

        DistributedNotificationCenter.default().addObserver(self, selector: #selector(sperreGemeldet(_:)),
                                                            name: Self.sperrmeldung, object: nil,
                                                            suspensionBehavior: .deliverImmediately)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(entsperrtGemeldet(_:)),
                                                            name: Self.entsperrmeldung, object: nil,
                                                            suspensionBehavior: .deliverImmediately)
    }

    func stoppe() {
        guard !beobachter.isEmpty else { return }
        DistributedNotificationCenter.default().removeObserver(self)      // alle verteilten Meldungen (Sperre, Entsperren)
        for (zentrum, token) in beobachter {
            zentrum.removeObserver(token)
        }
        beobachter.removeAll()
    }

    @objc private func sperreGemeldet(_ meldung: Notification) {
        melde(.gesperrt)
    }

    @objc private func entsperrtGemeldet(_ meldung: Notification) {
        melde(.entsperrt)
    }

}
