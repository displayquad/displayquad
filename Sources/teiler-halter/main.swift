// Einstieg des Halter-Programms `teiler-halter` — Schritt 0b2. Ohne AppKit.
// Verteilt auf die Unterbefehle; Schreiben in eine geschlossene Pipe liefert einen Fehler statt SIGPIPE.
import Foundation

signal(SIGPIPE, SIG_IGN)

let alleArgumente = Array(CommandLine.arguments.dropFirst())
let restArgumente = Array(alleArgumente.dropFirst())

switch alleArgumente.first ?? "" {
case "dienst": Dienst.laufen(restArgumente)
case "stoss": Stoss.laufen(restArgumente)
case "treiber": Treiber.laufen(restArgumente)
case "plane": Plane.laufen(restArgumente)
case "halte": Halte.laufen(restArgumente)
case "anordnung": Messbefehle.anordnung(restArgumente)
case "vergleiche": Messbefehle.vergleiche(restArgumente)
case "fenster": Messbefehle.fenster(restArgumente)
case "zurueck": Messbefehle.zurueck(restArgumente)
case "hilfe", "-h", "--help":
    ausgabe(gebrauch)
    exit(0)
default:
    meldeFehler(gebrauch)
    exit(2)
}
