// Farbregel — reine Regeln für den Farbverzeichnis-Wächter (Bauplan Teil D): wie liest man die Ausgabe von `ps`.
// Kein AppKit, kein Systemaufruf — voll getestet.

import Foundation

public enum Farbregel {
    /// Eine Zeile aus `ps -A -o pid=,pcpu=,comm=`: Nummer, Last, Programm (Pfad; darf Leerzeichen enthalten).
    public static func psZeile(_ zeile: Substring) -> (pid: Int, last: Double, programm: String)? {
        let teile = zeile.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
        guard teile.count == 3, let pid = Int(teile[0]), let last = Double(teile[1].replacingOccurrences(of: ",", with: ".")) else { return nil }
        return (pid, last, String(teile[2]).trimmingCharacters(in: .whitespaces))
    }

    /// Summe der Last aller Prozesse, deren Programmname (letzter Teil des Pfads) in `namen` steht, dazu deren Nummern.
    /// nil, wenn keiner der Namen vorkommt (Dienst läuft nicht / nicht lesbar) — dann ist der Wert unbekannt.
    public static func lastAusPs(_ text: String, namen: [String]) -> (last: Double, pids: [Int])? {
        var summe = 0.0
        var pids: [Int] = []
        for zeile in text.split(whereSeparator: \.isNewline) {
            guard let z = psZeile(zeile.drop(while: { $0 == " " })) else { continue }
            let name = (z.programm as NSString).lastPathComponent
            if namen.contains(name) { summe += z.last; pids.append(z.pid) }
        }
        return pids.isEmpty ? nil : (summe, pids)
    }

    /// Anzahl Fäden aus `ps -M -p <pid>`: erste Zeile ist die Kopfzeile, danach eine Zeile je Faden.
    public static func faedenAusPsM(_ text: String) -> Int? {
        let zeilen = text.split(whereSeparator: \.isNewline).filter { !$0.allSatisfy(\.isWhitespace) }
        guard zeilen.count >= 2, zeilen[0].contains("PID") else { return nil }
        return zeilen.count - 1
    }
}
