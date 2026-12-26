import Foundation

/// Der einzige Weg ins Protokoll: `~/Library/Logs/Teiler/protokoll.txt`.
/// Jede Zeile trägt Zeit (Millisekunden), Prozessname und Prozessnummer. Eigener Datei-Deskriptor mit `O_APPEND`
/// und genau ein `write(2)` je Zeile — dadurch aus jedem Thread und aus beiden Programmen (App, Halter) gefahrlos.
/// Ruft keine Bildschirm-Funktion (wichtig für den Halter: vor dem Anlegen darf nichts Bildschirme abfragen).
public enum Protokoll {
    public static let pfad: String = NSHomeDirectory() + "/Library/Logs/Teiler/protokoll.txt"

    private static let prozess: String = ProcessInfo.processInfo.processName
    private static let fd: Int32 = {
        let ordner = (pfad as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: ordner, withIntermediateDirectories: true)
        return open(pfad, O_WRONLY | O_CREAT | O_APPEND, 0o644)
    }()

    public static func schreibe(_ text: String) {
        guard fd >= 0 else { return }
        var jetzt = timeval()
        gettimeofday(&jetzt, nil)
        var sekunden = jetzt.tv_sec
        var teile = tm()
        localtime_r(&sekunden, &teile)
        var puffer = [CChar](repeating: 0, count: 32)
        strftime(&puffer, puffer.count, "%Y-%m-%d %H:%M:%S", &teile)
        let millis = String(format: "%03d", Int(jetzt.tv_usec) / 1000)
        let einzeilig = text.replacingOccurrences(of: "\n", with: " | ")
        let zeile = "\(String(cString: puffer)).\(millis) \(prozess)[\(getpid())] \(einzeilig)\n"
        let bytes = Array(zeile.utf8)
        _ = bytes.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
    }

    // MARK: Kürzen (nur die App ruft das, nie der Halter)

    public enum Kuerzung: Equatable, Sendable {
        case unveraendert                      // klein genug, kein ganzer Zeilenanfang im Rest — oder nicht lesbar/kürzbar
        case gekuerzt(von: Int, auf: Int)      // Bytes
        case unvollstaendig(fehlend: Int)      // auf 0 gesetzt, aber so viele Bytes des Rests ließen sich nicht zurückschreiben
    }

    /// Hält das Protokoll auf rund vier Wochen (etwa 0,3 MB am Tag): Ist die Datei größer als `grenze`, bleiben die letzten
    /// `behalte` Bytes stehen, ab einem ganzen Zeilenanfang. Gekürzt wird in DERSELBEN Datei, nicht durch Umbenennen — App
    /// und Halter halten sie offen und hängen (`O_APPEND`) danach richtig an. Zeilen, die genau in diesem Augenblick
    /// geschrieben werden, können fehlen oder vor dem Rest stehen; `schreibe` wird dafür nie gesperrt.
    /// Liest und schreibt mehrere MB — nicht auf dem Hauptthread rufen.
    public static func begrenze(pfad: String = Protokoll.pfad, grenze: Int = 10_000_000, behalte: Int = 8_500_000) -> Kuerzung {
        let datei = open(pfad, O_RDWR | O_APPEND)      // ohne O_CREAT: eine fehlende Datei bleibt fehlend
        guard datei >= 0 else { return .unveraendert }
        defer { close(datei) }
        var angaben = stat()
        guard fstat(datei, &angaben) == 0 else { return .unveraendert }
        let groesse = Int(angaben.st_size)
        guard groesse > grenze, behalte > 0, behalte < groesse else { return .unveraendert }

        // Ein Byte früher anfangen: Ist es ein Zeilenende, beginnt der Rest genau an einem Zeilenanfang.
        // Erst wenn alles bis zum Dateiende im Speicher ist, wird auf 0 gesetzt.
        guard let gelesen = lies(datei, ab: groesse - behalte - 1),
              let zeilenende = gelesen.firstIndex(of: UInt8(ascii: "\n")),
              zeilenende + 1 < gelesen.count else { return .unveraendert }
        let rest = gelesen[(zeilenende + 1)...]
        guard ftruncate(datei, 0) == 0 else { return .unveraendert }

        let fehlend = rest.withUnsafeBytes { bytes -> Int in
            var fertig = 0
            while fertig < bytes.count {
                let n = write(datei, bytes.baseAddress! + fertig, bytes.count - fertig)
                if n > 0 { fertig += n } else if n == 0 || errno != EINTR { break }
            }
            return bytes.count - fertig
        }
        return fehlend == 0 ? .gekuerzt(von: groesse, auf: rest.count) : .unvollstaendig(fehlend: fehlend)
    }

    /// Alles ab `stelle` bis zum Dateiende (auch, was inzwischen angehängt wurde); nil bei einem Lesefehler.
    private static func lies(_ datei: Int32, ab stelle: Int) -> [UInt8]? {
        var alles: [UInt8] = []
        var stueck = [UInt8](repeating: 0, count: 1 << 20)
        while true {
            let n = pread(datei, &stueck, stueck.count, off_t(stelle + alles.count))
            if n > 0 { alles.append(contentsOf: stueck[0..<n]) } else if n == 0 { return alles } else if errno != EINTR { return nil }
        }
    }
}
