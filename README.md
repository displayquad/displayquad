# DisplayQuad

**DisplayQuad turns one monitor into several.** A film fills the left side while you write your emails on the right.

The app splits a monitor into 2 to 9 areas. Your Mac treats each area like a separate display.

▶ [**Watch the film**](https://youtu.be/7hV_Kmsb_R0) (on YouTube, 2 minutes)

Website: [displayquad.com](https://displayquad.com) · [Deutsche Fassung](README.de.md)

<p align="center"><img src="docs/bilder/fenster-en.png" width="884" alt="The DisplayQuad window: choose displays, layout and size"></p>

<p align="center"><img src="docs/bilder/monitor-en.jpg" width="884" alt="A monitor with its four areas floating in front of it like four separate displays"><br>
<sub>One monitor with four areas, pulled apart here to show the idea. Simulated, images are computer-generated.</sub></p>

## What the app does

- **Each area on its own:** a full-screen window fills only its own area, so you still see everything next to it. Each area
  also has its own desktops (Apple calls them "Spaces"), and you switch between them separately.
- **As many areas as you need:** up to three side by side and up to three one above the other. A large monitor has room for
  more than a small one.
- **The width and height you want:** drag the lines between the areas in the window, both vertical and horizontal.
- **Several monitors:** split one of them or all, up to 12 areas in total. The screen of a MacBook can be split too.
- **Save your layouts:** click *Save* in the window. DisplayQuad remembers up to five for the monitors that are connected at the
  moment. One click in the menu brings each of them back.
- **Your windows go where you want them:** when you end the split, they stay where they last were or go back to where they
  were before the split. You choose which.
- **The split stays** when you lock the screen. After your Mac has been asleep, it comes back by itself (tested on a MacBook
  Pro and a Mac mini).
- **English and German:** change the language in the top right corner of the window. If you like, DisplayQuad starts with
  your Mac (*Launch at Login*).
- **Free.** The app sends nothing over the internet. Everything stays on your Mac.

## Will it run on my Mac?

Click the Apple logo in the top left corner of your screen, then **About This Mac**.

- Next to **Chip** it must say "Apple", for example "Apple M2". If it says "Processor" and "Intel", DisplayQuad does not run
  on this Mac.
- Next to **macOS** the number must be 27 or higher. If it is lower, an update may help: System Settings → General →
  Software Update.

## Install

1. **Download and open.** Click
   [**Download DisplayQuad**](https://github.com/displayquad/displayquad/releases/latest/download/DisplayQuad.dmg). If Safari
   asks whether you want to allow downloads, click **Allow**. Then open the **Downloads** folder in the Finder (the blue face
   at the bottom of your screen) and double-click **DisplayQuad.dmg**.
2. **Drag it to "Applications".** A small window opens. In it, drag DisplayQuad onto the **Applications** folder with the
   mouse. That is where the apps on your Mac are kept.
3. **Open it for the first time.** In the Finder, open the **Applications** folder and double-click DisplayQuad. Your Mac
   stops the app and says that Apple could not check it. This message appears because we have not submitted the app to Apple
   for checking. The complete program code is public here, so anyone can read what the app does. Click **Done**, not *Move to
   Trash*.
4. **Choose "Open Anyway".** Click the Apple logo in the top left corner, then **System Settings**, then **Privacy & Security** on
   the left. Scroll all the way down. Click **Open Anyway** next to DisplayQuad, and once more in the window that follows. If
   your Mac asks for a password, it is the one you use to log in to your Mac. If you don't see the button, open DisplayQuad
   once more as in step 3 and look again.
5. **Allow Screen Recording.** The DisplayQuad window opens by itself. At the very bottom, click **Allow**. If your Mac shows
   a message with the button **Open System Settings**, click it. A list opens: turn on DisplayQuad in it. Your Mac may ask for your password again. If your Mac offers **Quit & Reopen**, click it. If not,
   click **Quit App** in the DisplayQuad window and open the app again from the "Applications" folder. Your Mac may then ask
   whether DisplayQuad may *bypass the system private window picker*. This is about the same permission; click **Allow**.
6. **Add the shortcut.** At the very bottom of the DisplayQuad window, click **Add Shortcut**. Apple's Shortcuts app opens:
   click **Add Shortcut** there too. If the button is missing in DisplayQuad and it says **✓ Shortcut**, this is already done.

Go back to the DisplayQuad window. At the bottom it now says **✓ Recording** and **✓ Shortcut**. Everything is set up.

**Why these two things?** *Screen Recording* sounds like filming, but it is not: DisplayQuad needs it to draw the picture of
the areas onto your monitor. It saves no pictures and records no sound. A *shortcut* is a small helper in Apple's Shortcuts
app. This one moves your windows into the areas. You can look at every step it takes there.

## Split and go back to one screen

1. **Open the window.** DisplayQuad sits at the very top of your screen, on the right in the row with the clock. Click the
   symbol with four tiles there, then **Open Window…** If you can't see the symbol, the first point under "If something goes
   wrong" helps.
2. **Choose a layout.** Click the monitor you want to split. Then choose how many areas you want side by side and one above
   the other. To try it out, 2 columns are enough. To make an area wider or taller, drag the white handle on the line in
   the picture, for example to the right. With **Grid**, the line snaps to fixed positions, such as the middle. With **Free**, it
   stays where you let go. You switch between the two at the top of the window. If the line does not move, try **Free**. It stops
   before an area becomes too small.
3. **Split.** Click the blue button, for example **Split into 2 areas**. The old picture stays for a few seconds and goes dark
   for a moment, then the areas appear. That is normal. The first time, the app then asks **Keep this split?** Click **Keep**
   within 15 seconds. If you do nothing, your monitor goes back to how it was.
4. **Arrange your windows.** Drag a window by its top edge into an area. Click the green button in its top left corner, and it
   fills the whole area. That way the film plays on the left and your emails stay on the right.
5. **Go back to one screen.** Click the symbol with four tiles at the top, then **End Split**. Your monitor is one big screen
   again.

**A quick way out:** hold down Control (⌃), Option (⌥) and Command (⌘), the three keys to the left of the space bar, and press
Esc. This ends the split. If the DisplayQuad menu is open, click somewhere else first.

To choose another layout in the window, end the running split first. You can click a saved layout in the menu at any time.

## Good to know

- **Splitting takes a few seconds.** With four to six areas, it took about 10 seconds in our measurements, and ending the
  split took just as long. A window shows the progress. Please wait until it closes.
- **Larger or smaller text:** you can choose how large text and windows appear in the areas, in five steps. This works on
  especially sharp displays, which Apple calls "Retina", such as a Studio Display. You can split other monitors just the
  same, but text and windows there stay the size they are without the split (*As today*).
- **Films:** in our test on the MacBook Pro, a Netflix film played full screen in one area. We have not tried other streaming
  services.
- **Where is my full-screen window?** After you end the split, it is still full screen, right next to your desktop. The same
  can happen after your Mac has been asleep. Swipe on the trackpad with three fingers, or press Control and the right arrow
  key.
- **MacBook with a monitor:** it is best to split only the monitor, not the screen of the MacBook. Otherwise everything has to
  be set up again each time you open the lid, which takes about 25 seconds.
- **Unplugging a monitor:** if you unplug one of several split monitors, the others stay split. Plug it back in, and
  everything is set up again by itself in about half a minute. If the screen is locked, this happens after you unlock it.
- **After a macOS update,** the app may have to be adapted first. It uses Apple technology that is not officially documented.
- **What we tested with:** MacBook Pro (M5 Max) with two Studio Displays and macOS 27.3. Earlier versions also ran on a Mac
  mini (M2) with an ultrawide monitor (3440 × 1440) and on a MacBook Air (M2) with one Studio Display. Not tested:
  an iPad as a second display (Sidecar), wireless displays (AirPlay), DisplayLink adapters and monitors in portrait
  orientation.

## Use the split Mac from another Mac

You can do this with Apple's Screen Sharing app. The first time, you may get a bit of a shock: everything is tiny, and the split
monitor shows up twice. **Don't worry, this is normal. Nothing is broken.**

To make the picture bigger:

1. In the Screen Sharing window, click **All Displays** in the top right corner. A list opens.
2. Click one of the displays in it, for example **Display 2**. The window now shows only that one, and it is bigger.
3. Not the right one? Click the same spot in the top right corner again and choose the next one. Feel free to try them all, nothing
   can go wrong.

**The mouse does nothing?** Then you have chosen a display that DisplayQuad only uses internally and that you don't see as an extra
screen on the Mac itself. You can't control it. It is often at the very bottom of the list. Choose a different one, and the mouse
works again.

## If something goes wrong

- **I can't find DisplayQuad:** there is no symbol in the Dock at the bottom. Double-click DisplayQuad in the "Applications"
  folder. The symbol with four tiles is then at the top right of your screen, and another double-click opens the window. You
  need to do this again after restarting your Mac. If you want it to happen by itself, click **Launch at Login** in the window.
  If the row at the top is very full, especially in a narrow area, your Mac does not show every symbol. The double-click still
  opens the window. Click **End Split** there when you are done.
- **It still says "✗ Recording":** open System Settings → Privacy & Security → Screen & System Audio Recording. Click
  DisplayQuad in the list and then the minus sign below it. Then click **Allow** in the DisplayQuad window again
  and continue as in step 5 of the installation.
- **DisplayQuad says a setting is wrong:** *Displays have separate Spaces* must be on (System Settings → Desktop & Dock). After
  changing it, log out and back in. Display mirroring must be off, so no two displays show the same picture (System Settings →
  Displays).
- **My Mac asks something I can't click:** press the keys for the quick way out (⌃⌥⌘Esc, see above). Answer the question, then
  split again.
- **The picture stays frozen for more than a minute:** please don't plug in or unplug anything. End the split, in the menu or
  with ⌃⌥⌘Esc. Then click the Apple logo in the top left corner, log out and log back in.
- **"DisplayQuad is damaged":** move DisplayQuad and "DisplayQuad.dmg" to the Trash, then download the app again.

## Uninstall

1. End the split. If there is a green check mark next to **Launch at Login** in the DisplayQuad window, click it. Then click
   **Quit App**.
2. Drag DisplayQuad from the "Applications" folder to the Trash.
3. Open Apple's Shortcuts app and delete **DisplayQuad** there. If your shortcuts sync via iCloud, it disappears from your
   other devices too.

That is all you need. To delete the last leftovers too, see the next section.

## For experts

- **What the app reads:** app names and the titles, positions and sizes of your windows, to put each one in its place. It
  hands the positions and sizes to the shortcut in a temporary file and deletes the file right away. It adds a title only when
  the position alone does not identify a window. It does not need the *Accessibility* permission. There is no network code in
  the app.
- **Undocumented Apple interface:** DisplayQuad uses one to create the areas as virtual displays.
- **Not notarized:** the app is signed, but not notarized by Apple and not in the App Store.
- **Limits of full-screen windows:** if the MacBook display is split too, a full-screen window can end up in an area of the
  MacBook display after you open the lid. If full-screen windows cover all your monitors when you split, windows behind them
  can end up in a different area.
- **Sleep during Screen Sharing:** if another Mac is connected through Screen Sharing when you put this Mac to sleep, the
  displays can come back on for a few seconds. After you wake the Mac, the split is set up again as usual.
- **Log file:** `~/Library/Logs/Teiler/protokoll.txt`, in German, stays on your Mac. "Teiler" (German for "divider") is the
  internal name.
- **Deleting leftovers:** remove DisplayQuad from the *Screen & System Audio Recording* list, delete the folder
  `~/Library/Logs/Teiler`, and delete settings and saved layouts with `defaults delete com.displayquad.app`.

### Build from source

You need the Xcode Command Line Tools (`xcode-select --install`). The tests also need the full Xcode app.

```
swift test
bash bauen.sh --adhoc
```

The result is in `build/`. After every rebuild, remove DisplayQuad from the *Screen & System Audio Recording* list with "−"
and allow it again. The signed shortcut is included; `werkzeuge/kurzbefehl-bauen.py` writes an unsigned copy. Code comments
are in German. Projects we learned from: [DRITTE-LIZENZEN.md](DRITTE-LIZENZEN.md).

## Feedback

Found a bug, or tried it on another Mac? Please write us a
[report](https://github.com/displayquad/displayquad/issues) with your Mac model and macOS version. You need a free GitHub
account for this. If you attach the log file, read it first: it contains the names of apps you use. DisplayQuad is a
spare-time project, so we cannot promise response times.

## License

[MIT](LICENSE): free to use, change and share. Provided as is, without warranty.
