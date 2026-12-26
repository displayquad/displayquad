import XCTest
@testable import TeilerKit

final class FarbregelTests: XCTestCase {
    func testLastAusPsSummiertBeideDienste() {
        let text = """
          527   1.5 /usr/libexec/colorsync.displayservices
          543   9.0 /System/Library/Frameworks/ColorSync.framework/Versions/A/XPCServices/com.apple.ColorSyncXPCAgent.xpc/Contents/MacOS/com.apple.ColorSyncXPCAgent
          546   2.0 /usr/libexec/colorsyncd
        """
        let r = Farbregel.lastAusPs(text, namen: ["colorsync.displayservices", "colorsyncd"])
        XCTAssertEqual(r?.last, 3.5)
        XCTAssertEqual(r?.pids, [527, 546])
        XCTAssertNil(Farbregel.lastAusPs("  1 0.0 /sbin/launchd\n", namen: ["colorsyncd"]))
        XCTAssertNil(Farbregel.lastAusPs("", namen: ["colorsyncd"]))
    }

    func testFaedenAusPsM() {
        let text = """
        USER   PID   TT   %CPU STAT PRI     STIME     UTIME COMMAND
        root   527   ??    0.0 S     4T   0:00.01   0:00.00 /usr/libexec/colorsync.displayservices
               527         0.0 S     4T   0:00.00   0:00.00
               527         0.0 S     4T   0:00.00   0:00.00
        """
        XCTAssertEqual(Farbregel.faedenAusPsM(text), 3)
        XCTAssertNil(Farbregel.faedenAusPsM(""))
        XCTAssertNil(Farbregel.faedenAusPsM("USER PID\n"))
    }
}
