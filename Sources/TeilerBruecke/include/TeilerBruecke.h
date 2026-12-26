// Brücke zur privaten Klasse CGVirtualDisplay („gedachter Bildschirm“) — Schritt 0b1.
// Die privaten Klassen werden erst zur Laufzeit über NSClassFromString geholt: Fehlen sie, liefert `verfuegbar` NO
// und der Initialisierer nil — beim Laden stürzt nichts ab.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

/// Ein gedachter Bildschirm. Er lebt bis zum Ende des Prozesses (go-macos-Messbericht: erst das Prozess-Ende entfernt ihn
/// zuverlässig); die Brücke hält ihn prozessweit fest, auch wenn dieses Objekt freigegeben wird. Einzige Ausnahme: `freigeben`
/// (Teil Z2, Abbau einzeln beim „Teilung beenden“) lässt ihn vorzeitig los.
@interface TLGedachterBildschirm : NSObject

@property (nonatomic, readonly) CGDirectDisplayID displayID;

/// YES, wenn alle vier privaten Klassen (CGVirtualDisplay, …Descriptor, …Mode, …Settings) vorhanden sind
/// und die benutzten Methoden kennen.
+ (BOOL)verfuegbar;

/// Kurzer Grund, warum der letzte Initialisierer nil geliefert hat (nur fürs Protokoll; nicht thread-sicher gedacht,
/// der Halter legt aus einem einzigen Thread an). nil nach einem erfolgreichen Anlegen.
@property (class, nonatomic, readonly, copy, nullable) NSString *letzterFehler;

/// Legt den Bildschirm an. Modus = Pixelgröße (modusBreite × modusHoehe), maxPixel = Pixel;
/// hiDPI = YES bietet zusätzlich den Retina-Modus (Punkte = Pixel / 2) an, schaltet ihn aber nicht ein.
/// Hersteller-Kennung ist fest 0x5445 („TE“, muss `Kennung.hersteller` in TeilerKit gleichen).
/// Ruft keine CG-Bildschirmfunktion (CGDisplay…/CGGet…), nur die privaten Klassen.
- (nullable instancetype)initMitName:(NSString *)name modusBreite:(uint32_t)b modusHoehe:(uint32_t)h maxPixelBreite:(uint32_t)pb
     maxPixelHoehe:(uint32_t)ph hiDPI:(BOOL)hiDPI bildrate:(double)hz produkt:(uint32_t)produkt seriennummer:(uint32_t)serie millimeter:(CGSize)mm;

/// Teil Z2: nimmt den Bildschirm samt Warteschlange aus der prozessweiten Liste und lässt die letzte starke Referenz los
/// (ARC); gemessen verschwindet er nach ~0,4 s aus der Liste der aktiven Bildschirme. Zweimal aufrufen ist harmlos.
/// `displayID` bleibt danach als Erinnerungswert lesbar.
- (void)freigeben;

- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;

@end   // eigene serielle Warteschlange für den Descriptor (nie main); Freigabe über Prozess-Ende oder `freigeben`

NS_ASSUME_NONNULL_END
