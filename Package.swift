// swift-tools-version: 6.0
// DisplayQuad – intern heißen Paket und Module „Teiler“ (internal name). Bauen / build: bash bauen.sh --adhoc
import PackageDescription

let package = Package(
    name: "Teiler",
    platforms: [.macOS(.v15)],
    targets: [
        // Reine Rechnung und gemeinsame Typen — ohne AppKit, voll getestet.
        .target(name: "TeilerKit"),
        // Kleine Objective-C-Brücke zur privaten Klasse CGVirtualDisplay.
        .target(name: "TeilerBruecke", publicHeadersPath: "include"),
        // Gedachte Bildschirme anlegen, Anordnung messen und umstellen — ohne AppKit.
        .target(name: "TeilerSystem", dependencies: ["TeilerKit", "TeilerBruecke"]),
        // Die Menüleisten-App.
        .executableTarget(name: "Teiler", dependencies: ["TeilerSystem", "TeilerKit"]),
        // Das Halter-Programm: hält die gedachten Bildschirme; sein Ende stellt alles zurück.
        .executableTarget(name: "teiler-halter", dependencies: ["TeilerSystem", "TeilerKit"]),
        // Der Prüfer: „Nimmt der eingebaute Bildschirm neue Bilder an?“ — eigenes kleines Programm (braucht AppKit
        // für das Blinkfeld), von Halter und App als Unterprogramm gerufen; Urteil über TeilerKit.bildurteil.
        .executableTarget(name: "bildpruefer", dependencies: ["TeilerKit"]),
        // Messwerkzeug (nicht Teil der App): wie viele Bereiche verträgt der Mac? — werkzeuge/vielemessung.sh
        .executableTarget(name: "messbank", dependencies: ["TeilerSystem", "TeilerKit"]),
        .testTarget(name: "TeilerKitTests", dependencies: ["TeilerKit"]),
    ],
    swiftLanguageModes: [.v5]
)
