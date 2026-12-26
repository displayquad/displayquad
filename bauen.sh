#!/bin/bash
# Builds DisplayQuad from source: build/DisplayQuad.app and build/DisplayQuad.dmg. It never starts the app and installs nothing.
#   bash bauen.sh --adhoc     build it yourself, no certificate needed
#   bash bauen.sh             release build, signed with the maintainers' certificate
#   bash bauen.sh --nur-dmg   only repack the DMG from the existing signed app; nothing is rebuilt or re-signed
#
# Baut „DisplayQuad“ als App-Bündel mit Halter-Programm und Prüfer darin, dazu build/teiler-halter und build/bildpruefer
# (dieselben Programme, für Messungen im Terminal) und die DMG zum Installieren und Weitergeben.
# SwiftPM-Produkt und Module heißen intern „Teiler“; erst beim Kopieren ins Bündel wird die Datei „DisplayQuad“.
# Das Zertifikat hält die Erlaubnisse über Neubauten hinweg: Ad hoc signiert erkennt macOS jeden Neubau als neue App.
set -euo pipefail
ORDNER="$(cd "$(dirname "$0")" && pwd)"
APP="$ORDNER/build/DisplayQuad.app"
DMG="$ORDNER/build/DisplayQuad.dmg"
KURZBEFEHL="$ORDNER/Ressourcen/DisplayQuad.shortcut"
ZERT="Teiler Entwicklung"
KENNUNG="com.displayquad.app"
VERSION="1.0"
BAUNUMMER="1"
# Steht nur hier, nicht in Package.swift: Die Zeile dort bestimmt auch, wie macOS Fenster und Knöpfe der App zeichnet.
MINDESTVERSION="27.0"

abbruch() {  # abbruch "English" "Deutsch"
  echo "!!! STOPPED: $1" >&2
  echo "!!! ABBRUCH: $2" >&2
  exit 1
}

hilfe() {
  echo "Usage / Aufruf:"
  echo "  bash bauen.sh --adhoc     build it yourself, no certificate / selbst bauen, ohne Zertifikat"
  echo "  bash bauen.sh             release build, needs our certificate / mit unserem Zertifikat"
  echo "  bash bauen.sh --nur-dmg   only repack the DMG / nur die DMG neu packen"
}

ART="zertifikat"
if [ $# -gt 1 ]; then
  echo "!!! Only one option at a time. / Nur ein Schalter auf einmal." >&2
  hilfe >&2
  exit 2
fi
case "${1:-}" in
  "")        ;;
  --adhoc)   ART="adhoc" ;;
  --nur-dmg) ART="nur-dmg" ;;
  -h|--help) hilfe; exit 0 ;;
  *)         echo "!!! Unknown option / Unbekannter Schalter: $1" >&2; hilfe >&2; exit 2 ;;
esac

TMP="$(mktemp -d)"
EINH="$TMP/einhaengepunkt"
aufraeumen() {
  hdiutil detach -quiet "$EINH" 2>/dev/null || true
  rm -rf "$TMP"
}
trap aufraeumen EXIT

# Sperre: Der Compiler schreibt den Ordner, in dem gebaut wurde, in die Programme – samt Benutzernamen. „strip -S“ entfernt
# das; hier wird nachgesehen. grep: 0 = gefunden, 1 = nichts gefunden, alles andere = nicht richtig gesucht.
keine_benutzerpfade() {
  local fund status=0
  fund="$(LC_ALL=C grep -a -r -l '/Users/' "$1")" || status=$?
  case "$status" in
    1) return 0 ;;
    0) echo "$fund" >&2
       abbruch "The files above contain a path of this Mac (/Users/…) and must not be published." \
               "Die Dateien oben enthalten einen Pfad dieses Macs (/Users/…) und dürfen nicht hinaus." ;;
    *) abbruch "The search for user paths in $1 failed (grep: $status)." \
               "Die Suche nach Benutzerpfaden in $1 ist gescheitert (grep: $status)." ;;
  esac
}

# DMG: App + Verknüpfung „Applications“ + Installation.txt + Laufwerks-Symbol.
# Das Laufwerkssymbol braucht das Kennzeichen „eigenes Symbol“ (SetFile -a C) am eingehängten Laufwerk – in der fertigen,
# schreibgeschützten DMG lässt es sich nicht mehr setzen. Darum: erst beschreibbare DMG, einhängen, Kennzeichen setzen,
# umwandeln. Nach build/ kommt die DMG erst, wenn ihr Inhalt geprüft ist.
dmg_packen() {
  echo "==> Packing the DMG …"
  local stage="$TMP/DisplayQuad"
  mkdir -p "$stage" "$EINH"
  cp -R "$APP" "$stage/"
  ln -s /Applications "$stage/Applications"
  cp "$ORDNER/Installation.txt" "$stage/"
  cp "$APP/Contents/Resources/AppIcon.icns" "$stage/.VolumeIcon.icns"
  hdiutil create -quiet -volname "DisplayQuad" -srcfolder "$stage" -ov -format UDRW "$TMP/rw.dmg"
  hdiutil attach -quiet -nobrowse -mountpoint "$EINH" "$TMP/rw.dmg"
  SetFile -a C "$EINH"
  hdiutil detach -quiet "$EINH"
  hdiutil convert -quiet "$TMP/rw.dmg" -format UDZO -o "$TMP/fertig.dmg"

  echo "==> Checking the contents of the DMG …"
  # Eingehängt suchen: In der gepackten Datei fände grep nichts.
  hdiutil attach -quiet -nobrowse -readonly -mountpoint "$EINH" "$TMP/fertig.dmg"
  codesign --verify --deep --strict "$EINH/DisplayQuad.app"
  keine_benutzerpfade "$EINH"
  hdiutil detach -quiet "$EINH"
  mv "$TMP/fertig.dmg" "$DMG"
}

fertig() {
  echo "DONE / FERTIG:"
  echo "  $APP"
  echo "  $DMG"
  echo "  SHA-256: $(shasum -a 256 "$DMG" | cut -d ' ' -f 1)"
}

if [ "$ART" = "nur-dmg" ]; then
  [ -d "$APP" ] || abbruch "There is no build/DisplayQuad.app yet – build it first." \
                           "build/DisplayQuad.app gibt es noch nicht – zuerst bauen."
  codesign --verify --deep --strict "$APP" \
    || abbruch "The signature of build/DisplayQuad.app is not valid – build it again." \
               "Die Signatur von build/DisplayQuad.app ist nicht gültig – bitte neu bauen."
  # Zeigt, womit das Bündel signiert ist: Eine ad hoc signierte Fassung soll nicht unbemerkt weitergegeben werden.
  echo "==> Existing app, signed with / Vorhandene App, signiert mit:"
  codesign -dvv "$APP" 2>&1 | grep -E '^(Authority|Signature)='
  keine_benutzerpfade "$APP"
  dmg_packen
  fertig
  exit 0
fi

# Der Kurzbefehl muss von Apple signiert sein (Dateianfang „AEA1“), sonst lässt er sich nicht hinzufügen.
[ -f "$KURZBEFEHL" ] && [ "$(head -c 4 "$KURZBEFEHL")" = "AEA1" ] \
  || abbruch "Ressourcen/DisplayQuad.shortcut is missing or not signed by Apple (it has to start with “AEA1”)." \
             "Ressourcen/DisplayQuad.shortcut fehlt oder ist nicht von Apple signiert (muss mit „AEA1“ beginnen)."

if [ "$ART" = "adhoc" ]; then
  SIGNATUR="-"
  echo "==> Ad-hoc signature: after every rebuild, remove DisplayQuad from the Screen Recording list with “−” and allow it again."
  echo "    Ad hoc signiert: DisplayQuad nach jedem Neubau in der Liste „Bildschirmaufnahme“ mit „−“ entfernen und neu erlauben."
else
  SIGNATUR="$ZERT"
  VORHANDEN="$(security find-identity -v -p codesigning 2>/dev/null || true)"
  case "$VORHANDEN" in
    *"\"${ZERT}\""*) ;;
    *) abbruch "The certificate “${ZERT}” is not on this Mac. To build it yourself: bash bauen.sh --adhoc" \
               "Das Zertifikat „${ZERT}“ fehlt auf diesem Mac. Zum Selbstbauen: bash bauen.sh --adhoc" ;;
  esac
fi

echo "==> Building (release) …"
swift build --package-path "$ORDNER" -c release
BIN="$(swift build --package-path "$ORDNER" -c release --show-bin-path)"

# Debug-Angaben (mit den Pfaden dieses Macs) entfernen, an Kopien: Die Dateien in .build bleiben, wie sie sind.
# Die Funktionsnamen bleiben erhalten, Absturzberichte sind also weiter lesbar.
PROGRAMME="$TMP/programme"
mkdir -p "$PROGRAMME"
for P in Teiler teiler-halter bildpruefer; do
  cp "$BIN/$P" "$PROGRAMME/$P"
  strip -S "$PROGRAMME/$P"
done

echo "==> Assembling the app …"
# Die alte DMG gleich mit weg: Bricht der Bau ab, bleibt keine liegen, die nicht zum Bündel passt.
rm -f "$DMG"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$PROGRAMME/Teiler" "$APP/Contents/MacOS/DisplayQuad"
cp "$PROGRAMME/teiler-halter" "$APP/Contents/MacOS/teiler-halter"
cp "$PROGRAMME/teiler-halter" "$ORDNER/build/teiler-halter"
cp "$PROGRAMME/bildpruefer" "$APP/Contents/MacOS/bildpruefer"
cp "$PROGRAMME/bildpruefer" "$ORDNER/build/bildpruefer"
cp "$ORDNER/Ressourcen/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp "$KURZBEFEHL" "$APP/Contents/Resources/"
cp "$ORDNER/LICENSE" "$ORDNER/DRITTE-LIZENZEN.md" "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>               <string>DisplayQuad</string>
    <key>CFBundleDisplayName</key>        <string>DisplayQuad</string>
    <key>CFBundleIdentifier</key>         <string>${KENNUNG}</string>
    <key>CFBundleExecutable</key>         <string>DisplayQuad</string>
    <key>CFBundleIconFile</key>           <string>AppIcon</string>
    <key>CFBundlePackageType</key>        <string>APPL</string>
    <key>CFBundleShortVersionString</key> <string>${VERSION}</string>
    <key>CFBundleVersion</key>            <string>${BAUNUMMER}</string>
    <key>LSMinimumSystemVersion</key>     <string>${MINDESTVERSION}</string>
    <key>LSArchitecturePriority</key>     <array><string>arm64</string></array>
    <key>LSUIElement</key>                <true/>
    <key>NSPrincipalClass</key>           <string>NSApplication</string>
    <key>NSHighResolutionCapable</key>    <true/>
</dict>
</plist>
PLIST

echo "==> Signing …"
# Erst Halter-Programm und Prüfer (je im Bündel und die Kopie daneben), dann das Bündel als Ganzes.
codesign --force -s "$SIGNATUR" -i "${KENNUNG}.halter" "$APP/Contents/MacOS/teiler-halter"
codesign --force -s "$SIGNATUR" -i "${KENNUNG}.halter" "$ORDNER/build/teiler-halter"
codesign --force -s "$SIGNATUR" -i "${KENNUNG}.pruefer" "$APP/Contents/MacOS/bildpruefer"
codesign --force -s "$SIGNATUR" -i "${KENNUNG}.pruefer" "$ORDNER/build/bildpruefer"
codesign --force -s "$SIGNATUR" "$APP"
codesign --verify --deep --strict "$APP"
codesign --verify --strict "$APP/Contents/MacOS/bildpruefer"
codesign --verify --strict "$ORDNER/build/bildpruefer"

echo "==> Checking for user paths …"
keine_benutzerpfade "$APP"

dmg_packen
fertig
echo "  $ORDNER/build/teiler-halter"
echo "  $ORDNER/build/bildpruefer"
