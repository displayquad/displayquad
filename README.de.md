# DisplayQuad

**DisplayQuad teilt einen Monitor in 2 bis 9 Bereiche, die Ihr Mac wie eigene Bildschirme behandelt.**

Es ist eine kleine App in der Menüleiste. Jeder Bereich hat eigene Spaces: Ein Vollbild-Fenster füllt nur seinen
Bereich, und ein Wisch wechselt nur diesen Bereich. Sie wählen die Aufteilung, das Menü holt sie mit einem Klick zurück.

<!-- WEBSITE -->
[English version](README.md)

<p align="center"><img src="docs/bilder/fenster-de.png" width="712" alt="Das DisplayQuad-Fenster: Monitore, Aufteilung und Größe wählen"></p>

<p align="center"><img src="docs/bilder/echt.jpg" width="712" alt="Bildschirmfoto eines Monitors mit drei Bereichen, jeder mit eigener Menüleiste"><br>
<sub>Echtes Bildschirmfoto: ein Studio Display mit drei Bereichen. Jeder Bereich hat eine eigene Menüleiste.</sub></p>

## Warum DisplayQuad?

Auf einem großen Monitor belegt ein Vollbild-Fenster den ganzen Bildschirm, und ein Wechsel des Space tauscht alles auf
einmal aus. Mit DisplayQuad zeigt ein Bereich ein Vollbild-Fenster, während Sie in den Bereichen daneben weiterarbeiten.

## Was die App macht

- **Freie Aufteilung:** 1 bis 3 Spalten mit je 1 bis 3 Bereichen übereinander. Die Spaltenbreite ziehen Sie am Griff.
- **Ein oder mehrere Monitore:** bis zu 9 Bereiche auf einem Monitor, bis zu 12 insgesamt. Wie viele passen, hängt von
  der Auflösung ab. Auch der eingebaute Bildschirm eines MacBook lässt sich teilen.
- **Fünf Größenstufen** von *Größer* bis *Am meisten* legen fest, wie viel auf einen Bereich passt. Monitore ohne
  Retina: nur *Wie heute*.
- **Fünf gespeicherte Aufteilungen** für jede Zusammenstellung angeschlossener Monitore.
- **Ihre Fenster beim Beenden:** Sie bleiben dort, wo sie in der Teilung lagen, oder kehren dorthin zurück, wo sie
  vorher lagen. Das wählen Sie.
- **Bildschirm gesperrt oder Deckel geschlossen:** Die Teilung auf Ihren Monitoren bleibt. Nach dem Ruhezustand kommt sie
  von selbst wieder (getestet auf einem MacBook Pro und einem Mac mini).
- **Einer von mehreren geteilten Monitoren abgezogen:** Die übrigen bleiben geteilt. Stecken Sie ihn wieder an, baut sich
  alles in etwa einer halben Minute von selbst neu auf. (Bei gesperrtem Bildschirm kommt die Teilung nach dem Entsperren
  wieder.)
- **Deutsch und Englisch**, im Fenster umschaltbar. Auf Wunsch **Beim Anmelden starten**.
- **Kostenlos, quelloffen und ohne Netzwerkcode:** Die App überträgt nichts.

## Voraussetzungen

- Ein Mac mit **Apple-Chip** und **macOS 27** oder neuer
- **Monitore verwenden verschiedene Spaces** ist eingeschaltet: Systemeinstellungen → Schreibtisch & Dock. Nach dem
  Umschalten bitte ab- und wieder anmelden.
- Die Bildschirm-Spiegelung ist ausgeschaltet

## Installieren

1. [**DisplayQuad.dmg**](https://github.com/displayquad/displayquad/releases/latest/download/DisplayQuad.dmg)
   herunterladen ([alle Versionen](https://github.com/displayquad/displayquad/releases/latest)).
2. Öffnen und **DisplayQuad** in den Ordner **Programme** (*Applications*) ziehen.
3. DisplayQuad im Programme-Ordner öffnen. Die App ist nicht von Apple notarisiert (geprüft und beglaubigt) und kommt
   nicht aus dem App Store, deshalb blockiert macOS den ersten Start. Klicken Sie auf **Fertig**, nicht auf
   *In den Papierkorb legen*. Danach: Systemeinstellungen → **Datenschutz & Sicherheit** → nach unten scrollen → bei
   DisplayQuad auf **Dennoch öffnen**. macOS fragt noch einmal nach: wieder **Dennoch öffnen**.

Meldet macOS, die App *„ist beschädigt“*: Datei löschen und neu laden.

## Die erste Teilung

Beim ersten Start öffnet sich das Fenster von DisplayQuad von selbst. Ein Symbol im Dock gibt es nicht: Später klicken Sie
oben in der Menüleiste auf das DisplayQuad-Symbol (vier Kacheln auf einem Fuß) → **Fenster öffnen …**

1. **Eine Erlaubnis:** Unten im Fenster auf **Erlauben** klicken und DisplayQuad unter *Aufnahme von Bildschirm &
   Systemaudio* einschalten. Die App braucht das, um das Bild der Bereiche auf Ihren Monitor zu zeichnen. Bietet macOS
   **Beenden & erneut öffnen** an, wählen Sie das. Sonst auf **App beenden** klicken und DisplayQuad neu öffnen. Fragt
   macOS danach, ob DisplayQuad *die Systemauswahl für private Fenster umgehen und direkt auf deinen Bildschirm und Ton
   zugreifen* darf: **Erlauben**. Die App zeigt das Bild der Bereiche. Den Ton nutzt sie nicht, und sie speichert keine
   Bilder.
2. **Ein Kurzbefehl:** Steht unten im Fenster noch kein **✓ Kurzbefehl**, dort auf **Kurzbefehl hinzufügen** klicken. Es
   öffnet sich Apples App Kurzbefehle: Auch dort auf **Kurzbefehl hinzufügen** klicken. Mit diesem Kurzbefehl stellt
   DisplayQuad die Fenster in ihre Bereiche und braucht deshalb die Erlaubnis *Bedienungshilfen* nicht. Jeden Schritt
   des Kurzbefehls können Sie in der App Kurzbefehle ansehen.

   Unten im Fenster muss jetzt **✓ Aufnahme** und **✓ Kurzbefehl** stehen.
3. Monitor, Spalten und Zahl der Bereiche übereinander wählen. Auf **… Bereiche teilen** klicken.
4. Beim ersten Mal mit einer Aufteilung fragt die App **Aufteilung behalten?** Klicken Sie innerhalb von 15 Sekunden auf
   **Behalten**, dann merkt sich die App das: Diese Aufteilung startet künftig ohne Frage. Sonst endet die Teilung, und der
   Monitor ist wieder ungeteilt.

## Benutzen

- **Vollbild:** Ein Vollbild-Fenster füllt nur seinen Bereich. Ist beim Teilen schon eines offen, zieht es in einen Bereich
  um und bleibt im Vollbild.
- **Aufteilung speichern:** im Fenster auf **Speichern** klicken. Danach steht sie im Menü, ein Klick startet sie.
- **Aufteilung ändern:** erst die Teilung beenden, dann im Fenster eine andere wählen. Eine gespeicherte Aufteilung im
  Menü können Sie jederzeit anklicken; sie ersetzt die laufende Teilung.
- **Bitte warten,** solange ein Fenster *Bildschirme werden aufgebaut* oder *Bildschirme werden abgebaut* meldet. Es
  schließt sich, wenn alles fertig ist. Das alte Bild bleibt dabei einige Sekunden auf dem Monitor stehen und blendet aus,
  dann blendet das neue ein.
- **MacBook mit externen Monitoren:** Teilen Sie den eingebauten Bildschirm nur, wenn es sein muss. Ist er mitgeteilt, baut
  sich nach jedem Aufklappen alles neu auf (etwa 25 Sekunden). Sonst bleibt die Teilung stehen und passt sich in etwa
  2 Sekunden an.

## Teilung beenden / Notaus

- Symbol in der Menüleiste → **Teilung beenden**, oder **Control + Option + Command + Escape** (⌃⌥⌘Esc) drücken.
- Das Kürzel wirkt nicht, solange das Menü von DisplayQuad offen ist. Erst danebenklicken, dann drücken.
- **Zeigt macOS während einer Teilung eine Frage, die sich nicht anklicken lässt:** ⌃⌥⌘Esc drücken, beantworten, neu
  teilen.
- **Bleibt das Bild stehen:** nichts an- oder abstecken. Möglichst **Teilung beenden** wählen, dann ab- und wieder anmelden.

## Entfernen

1. Im DisplayQuad-Fenster **Beim Anmelden starten** ausschalten.
2. Die Teilung beenden, dann DisplayQuad beenden (**App beenden**).
3. DisplayQuad aus dem Programme-Ordner in den Papierkorb ziehen.
4. In Systemeinstellungen → Datenschutz & Sicherheit → Aufnahme von Bildschirm & Systemaudio DisplayQuad aus der Liste
   entfernen.
5. In der App Kurzbefehle den Kurzbefehl **DisplayQuad** löschen. Gleichen Sie Kurzbefehle über iCloud ab, verschwindet er
   auch auf Ihren anderen Geräten.
6. Wer auch die Dateien der App löschen möchte: im Finder Gehe zu → Gehe zu Ordner … wählen, `~/Library/Logs/Teiler`
   eingeben und diesen Ordner löschen. Gespeicherte Aufteilungen und Einstellungen löscht im Programm Terminal der
   Befehl `defaults delete com.displayquad.app`.

## Gut zu wissen

- **Getestet auf** einem MacBook Pro (M5 Max) mit zwei Studio Displays und einem Mac mini (M2) mit einem Breitbild-Monitor
  ohne Retina (3440 × 1440), beide mit macOS 27.3. Eine frühere Fassung lief auch auf einem MacBook Air (M2) mit einem
  Studio Display.
- **Nicht getestet:** Sidecar, AirPlay, DisplayLink, Monitore im Hochformat.
- **Kopiergeschützte Videos:** In unserem Test auf dem MacBook Pro lief ein Netflix-Film als Vollbild in einem Bereich.
  Andere Streaming-Dienste sind nicht getestet.
- **Auf- und Abbau brauchen Zeit:** mit 4 bis 6 Bereichen in unseren Messungen jeweils etwa 10 Sekunden.
- **Vollbild-Fenster** haben Grenzen. Beenden Sie die Teilung, bleiben sie im Vollbild und liegen auf ihrem Monitor neben
  dem Schreibtisch: Sie erreichen sie durch Wischen. Nach einer Unterbrechung (Deckel, Ruhezustand, Kabel) müssen Sie
  eventuell einmal wischen, um ein Vollbild wieder zu sehen. Ist der MacBook-Bildschirm mitgeteilt, kann es nach dem
  Aufklappen in einem Bereich des MacBook landen. Verdecken beim Teilen Vollbild-Fenster alle Monitore, können Fenster
  dahinter in einen anderen Bereich geraten.
- **Ruhezustand bei Bildschirmfreigabe:** Ist ein anderer Mac über die Bildschirmfreigabe verbunden, wenn Sie diesen Mac
  in den Ruhezustand versetzen, können die Bildschirme noch einmal für einige Sekunden angehen. Nach dem Aufwecken baut
  sich die Teilung wie gewohnt wieder auf.
- **Was die App liest:** Programmnamen sowie Titel, Lage und Größe Ihrer Fenster, um jedes an seinen Platz zu stellen.
  Lage und Größe gibt sie dem Kurzbefehl in einer vorübergehenden Datei mit und löscht sie gleich danach. Einen Titel
  schreibt sie nur dazu, wenn die Lage allein ein Fenster nicht eindeutig bestimmt. Nichts davon verlässt Ihren Mac.
- **Nicht dokumentierte Apple-Schnittstelle:** DisplayQuad legt damit die Bereiche an. Ein macOS-Update kann sie ändern.
- **Protokoll:** `~/Library/Logs/Teiler/protokoll.txt`, auf Deutsch, bleibt auf Ihrem Mac. „Teiler“ ist der interne Name.

## Selbst bauen

Sie brauchen die Xcode-Befehlszeilenwerkzeuge (`xcode-select --install`), für die Tests das vollständige Xcode.

```
swift test
bash bauen.sh --adhoc
```

Das Ergebnis liegt in `build/`. Nach jedem neuen Bau DisplayQuad in der Liste *Aufnahme von Bildschirm & Systemaudio* mit
„−“ entfernen und neu erlauben. Der signierte Kurzbefehl liegt bei, eine unsignierte Fassung schreibt
`werkzeuge/kurzbefehl-bauen.py`. Die Kommentare im Code sind Deutsch, das interne Modul heißt „Teiler“. Projekte, von denen wir gelernt haben:
[DRITTE-LIZENZEN.md](DRITTE-LIZENZEN.md).

## Rückmeldungen

Einen Fehler gefunden oder auf einem anderen Mac ausprobiert? Bitte eine
[Meldung (Issue)](https://github.com/displayquad/displayquad/issues) anlegen und Mac-Modell und macOS-Version angeben.
Wenn Sie das Protokoll anhängen, sehen Sie es vorher an: Es enthält die Namen von Programmen, die Sie benutzen.
Ein Freizeitprojekt, ohne Zusage zu Antwortzeiten.

## Lizenz

[MIT](LICENSE): frei nutzbar, veränderbar und weitergebbar. Ohne Gewähr.
