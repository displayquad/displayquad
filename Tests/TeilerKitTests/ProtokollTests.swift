import XCTest
@testable import TeilerKit

/// Kürzen des Protokolls (plaene/zeiger-ecke-und-mitschreiben.md, T4) — nur an eigenen Dateien im Temp-Ordner.
final class ProtokollTests: XCTestCase {
    private var datei = ""

    override func setUpWithError() throws {
        datei = NSTemporaryDirectory() + "protokolltest-\(UUID().uuidString).txt"
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(atPath: datei)
    }

    /// Zeilen zu je 10 Bytes: „zeile0001\n“ …
    private func zeilen(_ bereich: ClosedRange<Int>) -> String {
        bereich.map { String(format: "zeile%04d\n", $0) }.joined()
    }

    private func schreibeDatei(_ text: String) throws { try Data(text.utf8).write(to: URL(fileURLWithPath: datei)) }
    private func inhalt() throws -> String { String(decoding: try Data(contentsOf: URL(fileURLWithPath: datei)), as: UTF8.self) }

    func test_unterDerGrenzeUnveraendert() throws {
        try schreibeDatei(zeilen(1...100))                       // genau 1000 Bytes = Grenze
        XCTAssertEqual(Protokoll.begrenze(pfad: datei, grenze: 1000, behalte: 500), .unveraendert)
        XCTAssertEqual(try inhalt(), zeilen(1...100))
    }

    func test_darueberGekuerztAbGanzerZeile() throws {
        try schreibeDatei(zeilen(1...200))
        // Die letzten 505 Bytes beginnen mitten in Zeile 150 → die angeschnittene Zeile fällt weg.
        XCTAssertEqual(Protokoll.begrenze(pfad: datei, grenze: 1000, behalte: 505), .gekuerzt(von: 2000, auf: 500))
        XCTAssertEqual(try inhalt(), zeilen(151...200))
    }

    func test_schnittGenauAmZeilenanfang() throws {
        try schreibeDatei(zeilen(1...200))
        XCTAssertEqual(Protokoll.begrenze(pfad: datei, grenze: 1000, behalte: 500), .gekuerzt(von: 2000, auf: 500))
        XCTAssertEqual(try inhalt(), zeilen(151...200))
    }

    func test_schnittMittenImUmlaut() throws {
        // „ä“ = 2 Bytes; der Schnitt liegt zwischen beiden. Gesucht wird das Zeilenende, nie ein Zeichen zerteilt.
        try schreibeDatei(zeilen(1...200) + "ä\nende\n")
        XCTAssertEqual(Protokoll.begrenze(pfad: datei, grenze: 1000, behalte: 7), .gekuerzt(von: 2008, auf: 5))
        XCTAssertEqual(try inhalt(), "ende\n")
    }

    func test_offenerZweiterSchreiberHaengtRichtigAn() throws {
        try schreibeDatei(zeilen(1...200))
        let fd = open(datei, O_WRONLY | O_APPEND)                // wie der Halter: vor dem Kürzen geöffnet
        XCTAssertGreaterThanOrEqual(fd, 0)
        defer { close(fd) }
        XCTAssertEqual(Protokoll.begrenze(pfad: datei, grenze: 1000, behalte: 500), .gekuerzt(von: 2000, auf: 500))
        let neu = Array("zeile0201\n".utf8)
        XCTAssertEqual(write(fd, neu, neu.count), neu.count)
        XCTAssertEqual(try inhalt(), zeilen(151...201))
    }

    func test_ohneZeilenendeBleibtAllesStehen() throws {
        let text = String(repeating: "x", count: 2000)
        try schreibeDatei(text)
        XCTAssertEqual(Protokoll.begrenze(pfad: datei, grenze: 1000, behalte: 500), .unveraendert)
        XCTAssertEqual(try inhalt(), text)
    }

    func test_nichtLesbarBleibtAllesStehen() throws {
        XCTAssertEqual(Protokoll.begrenze(pfad: datei, grenze: 1000, behalte: 500), .unveraendert)
        XCTAssertFalse(FileManager.default.fileExists(atPath: datei), "eine fehlende Datei wird nicht angelegt")
        try schreibeDatei(zeilen(1...200))
        XCTAssertEqual(chmod(datei, 0o200), 0)                   // nur schreiben erlaubt
        XCTAssertEqual(Protokoll.begrenze(pfad: datei, grenze: 1000, behalte: 500), .unveraendert)
        XCTAssertEqual(chmod(datei, 0o600), 0)
        XCTAssertEqual(try inhalt(), zeilen(1...200))
    }
}
