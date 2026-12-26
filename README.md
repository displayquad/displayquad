# DisplayQuad

**DisplayQuad splits one monitor into 2 to 9 areas that your Mac treats like separate displays.**

It is a small menu bar app. Each area has its own Spaces: a full-screen window fills only its area, and a swipe
switches only that area. You choose the layout, and the menu brings it back with one click.

<!-- WEBSITE -->
[Deutsche Fassung](README.de.md)

<p align="center"><img src="docs/bilder/fenster-en.png" width="712" alt="The DisplayQuad window: choose displays, layout and size"></p>

<p align="center"><img src="docs/bilder/echt.jpg" width="712" alt="Screenshot of one monitor with three areas, each with its own menu bar"><br>
<sub>Real screenshot: one Studio Display with three areas. Each area has its own menu bar.</sub></p>

## Why DisplayQuad?

On a large monitor, one full-screen window takes up the whole screen, and switching Spaces changes everything at once.
With DisplayQuad, one area can show a full-screen window while you keep working in the areas next to it.

## What it does

- **Flexible layouts:** 1 to 3 columns, each with 1 to 3 stacked areas. Drag a handle to change the column widths.
- **One or more monitors:** up to 9 areas on one monitor, up to 12 in total. How many fit depends on the resolution.
  The built-in display of a MacBook can be split too.
- **Five size levels**, from *Larger* to *Most*, set how much fits in an area. Non-Retina monitors: *As today* only.
- **Five saved layouts** for each set of connected displays.
- **Your windows when you end the split:** they stay where they were in the split, or go back to where they were
  before. You choose.
- **Lock the screen or close the lid:** the split on your monitors stays. After sleep, it comes back by itself
  (tested on a MacBook Pro and a Mac mini).
- **Unplug one of several split monitors:** the others stay split. Plug it back in, and everything is set up again by
  itself in about half a minute. (If the screen is locked, the split comes back after you unlock it.)
- **English and German**, switchable in the window. Optional **Launch at Login**.
- **Free, open source, and no network code:** the app does not transmit anything.

## Requirements

- A Mac with **Apple silicon** and **macOS 27** or later
- **Displays have separate Spaces** switched on: System Settings → Desktop & Dock. If you change it, log out and
  back in.
- Display mirroring switched off

## Install

1. Download [**DisplayQuad.dmg**](https://github.com/displayquad/displayquad/releases/latest/download/DisplayQuad.dmg)
   ([all releases](https://github.com/displayquad/displayquad/releases/latest)).
2. Open it and drag **DisplayQuad** into the **Applications** folder.
3. Open DisplayQuad from the Applications folder. The app is not notarized by Apple and not in the App Store, so macOS
   blocks the first start. Click **Done**, not *Move to Trash*. Then go to System Settings → **Privacy & Security** →
   scroll down → **Open Anyway** next to DisplayQuad. macOS asks once more: click **Open Anyway** again.

If macOS says the app *"is damaged"*, delete the file and download it again.

## First split

The DisplayQuad window opens by itself the first time. There is no Dock icon: later, click the DisplayQuad symbol (four
tiles on a stand) in the menu bar at the top of the screen → **Open Window…**

1. **One permission:** at the bottom of the window, click **Allow** and turn on DisplayQuad under *Screen & System
   Audio Recording*. The app needs this to draw the picture of the areas on your monitor. If macOS offers
   **Quit & Reopen**, choose it. Otherwise click **Quit App** and open DisplayQuad again. macOS may then ask whether
   DisplayQuad may *bypass the system private window picker and directly access your screen and audio*: click **Allow**.
   The app shows the picture of the areas; it does not use audio and does not save any pictures.
2. **One shortcut:** if **✓ Shortcut** is not there yet, click **Add Shortcut** at the bottom of the window. Apple's
   Shortcuts app opens: click **Add Shortcut** there too. DisplayQuad uses this shortcut to place windows in their
   areas, so it does not need the *Accessibility* permission. You can look at every step of the shortcut in the
   Shortcuts app.

   The bottom of the window must now show **✓ Recording** and **✓ Shortcut**.
3. Choose the monitor, the columns and the number of stacked areas. Click **Split into … areas**.
4. The first time you use a layout, the app asks **Keep this split?** Click **Keep** within 15 seconds, and the app
   remembers it: from then on, this layout starts without the question. Otherwise the split ends and the monitor is whole
   again.

## Use

- **Full screen:** a full-screen window fills only its area. If one is already open when you split, it moves into an area
  and stays full screen.
- **Save a layout:** click **Save** in the window. From then on it is in the menu, and one click starts it.
- **Change the layout:** end the split first, then choose another one in the window. A saved layout in the menu can be
  clicked at any time; it replaces the running split.
- **Please wait** while a window says *Setting up displays* or *Removing displays*. It closes when everything is done. The
  old picture stays on the monitor for a few seconds, fades out, and the new one fades in.
- **MacBook with external monitors:** split the built-in display only if you need to. If it is split too, everything is set
  up again each time you open the lid (about 25 seconds). If not, the split stays and adjusts in about 2 seconds.

## End a split / emergency exit

- Menu bar symbol → **End Split**, or press **Control + Option + Command + Escape** (⌃⌥⌘Esc).
- These keys do not work while the DisplayQuad menu is open. Click somewhere else first, then press it.
- **If macOS shows a question during a split and you cannot click it:** press ⌃⌥⌘Esc, answer it, then split again.
- **If the picture freezes:** do not plug or unplug anything. Use **End Split** if you can, then log out and back in.

## Uninstall

1. Switch off **Launch at Login** in the DisplayQuad window.
2. End the split, then quit DisplayQuad (**Quit App**).
3. Drag DisplayQuad from the Applications folder to the Trash.
4. In System Settings → Privacy & Security → Screen & System Audio Recording, remove DisplayQuad from the list.
5. In the Shortcuts app, delete the shortcut **DisplayQuad**. If your Shortcuts sync through iCloud, this removes it from
   your other devices too.
6. To delete the app's own files too: in Finder, choose Go → Go to Folder…, enter `~/Library/Logs/Teiler` and delete
   that folder. To delete saved layouts and settings, open Terminal and run `defaults delete com.displayquad.app`.

## Good to know

- **Tested on** a MacBook Pro (M5 Max) with two Studio Displays and a Mac mini (M2) with an ultrawide monitor without
  Retina (3440 × 1440), both with macOS 27.3. An earlier build also ran on a MacBook Air (M2) with one Studio Display.
- **Not tested:** Sidecar, AirPlay, DisplayLink, monitors in portrait orientation.
- **Copy-protected videos:** in our test on the MacBook Pro, a Netflix film played full screen in one area. Other
  streaming services are not tested.
- **Setting up and removing takes time:** with 4 to 6 areas, about 10 seconds each in our measurements.
- **Full-screen windows** have limits. When you end the split, they stay full screen on their monitor, next to its desktop:
  swipe to get there. After a break (lid, sleep, cable), you may have to swipe once to see a full-screen window again. If the
  MacBook display is split too, it can end up in an area of the MacBook display after you open the lid. If full-screen
  windows cover all your monitors when you split, windows behind them can end up in a different area.
- **Sleep during Screen Sharing:** if another Mac is connected through Screen Sharing when you put this Mac to sleep, the
  displays can come back on for a few seconds. After you wake the Mac, the split is set up again as usual.
- **What the app reads:** app names and the titles, positions and sizes of your windows, to put each one back in its
  place. It hands the positions and sizes to the shortcut in a temporary file and deletes the file right away. It adds a
  title only when the position alone does not identify a window. Nothing leaves your Mac.
- **Undocumented Apple interface:** DisplayQuad relies on one to create the areas. A macOS update can change it.
- **Log file:** `~/Library/Logs/Teiler/protokoll.txt`, in German, stays on your Mac. "Teiler" is the internal name.

## Build from source

You need the Xcode Command Line Tools (`xcode-select --install`). The tests also need the full Xcode app.

```
swift test
bash bauen.sh --adhoc
```

The result is in `build/`. After every rebuild, remove DisplayQuad from the *Screen & System Audio Recording* list with "−"
and allow it again. The signed shortcut is included; `werkzeuge/kurzbefehl-bauen.py` writes an unsigned copy. Code
comments are in German, and the internal module is called "Teiler" (German for "divider"). Projects we learned from: [DRITTE-LIZENZEN.md](DRITTE-LIZENZEN.md).

## Feedback

Found a bug, or tried it on another Mac? Please open an [issue](https://github.com/displayquad/displayquad/issues) with
your Mac model and macOS version. If you attach the log file, read it first: it contains the names of apps you use.
This is a spare-time project, with no promises on response times.

## License

[MIT](LICENSE): free to use, change and share. Provided as is, without warranty.
