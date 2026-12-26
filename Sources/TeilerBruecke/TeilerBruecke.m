// Brücke zur privaten Klasse CGVirtualDisplay — Schritt 0b1.
// Vorgehen und Werte nach Refract (probelauf/refract-display, CGVirtualDisplayBridge) und go-macos; eigener Text,
// gewürdigt in Teiler/DRITTE-LIZENZEN.md.
#import "TeilerBruecke.h"

// Muss Kennung.hersteller (TeilerKit/Typen.swift) gleichen: „TE“.
static const uint32_t TLHersteller = 0x5445;

// Selektoren der privaten Klassen — nur zum Senden; die Klassen selbst kommen zur Laufzeit über NSClassFromString.
@interface NSObject (TLPrivateVirtualDisplay)
// CGVirtualDisplayDescriptor
- (void)setQueue:(dispatch_queue_t)queue;
- (void)setName:(NSString *)name;
- (void)setMaxPixelsWide:(uint32_t)wert;
- (void)setMaxPixelsHigh:(uint32_t)wert;
- (void)setSizeInMillimeters:(CGSize)groesse;
- (void)setVendorID:(uint32_t)wert;
- (void)setProductID:(uint32_t)wert;
- (void)setSerialNum:(uint32_t)wert;
- (void)setRedPrimary:(CGPoint)punkt;
- (void)setGreenPrimary:(CGPoint)punkt;
- (void)setBluePrimary:(CGPoint)punkt;
- (void)setWhitePoint:(CGPoint)punkt;
// CGVirtualDisplay
- (nullable instancetype)initWithDescriptor:(id)descriptor;
- (BOOL)applySettings:(id)settings;
- (CGDirectDisplayID)displayID;
// CGVirtualDisplayMode
- (nullable instancetype)initWithWidth:(uint32_t)breite height:(uint32_t)hoehe refreshRate:(double)rate;
// CGVirtualDisplaySettings
- (void)setHiDPI:(uint32_t)wert;
- (void)setModes:(NSArray *)modi;
@end

// Hält alle angelegten Bildschirme samt Warteschlange bis zum Prozess-Ende fest — oder bis `freigeben` (Teil Z2).
static NSMutableArray *TLFestgehalten(void) {
    static NSMutableArray *liste;
    static dispatch_once_t einmal;
    dispatch_once(&einmal, ^{ liste = [NSMutableArray array]; });
    return liste;
}

static NSString *TLLetzterFehler = nil;

static BOOL TLKennt(Class klasse, SEL sel) {
    return klasse != Nil && [klasse instancesRespondToSelector:sel];
}

@implementation TLGedachterBildschirm {
    id _anzeige;                    // CGVirtualDisplay (zusätzlich prozessweit festgehalten)
    dispatch_queue_t _warteschlange;
}

+ (nullable NSString *)letzterFehler { return TLLetzterFehler; }

+ (BOOL)verfuegbar {
    Class descriptor = NSClassFromString(@"CGVirtualDisplayDescriptor");
    Class anzeige = NSClassFromString(@"CGVirtualDisplay");
    Class modus = NSClassFromString(@"CGVirtualDisplayMode");
    Class settings = NSClassFromString(@"CGVirtualDisplaySettings");
    if (descriptor == Nil || anzeige == Nil || modus == Nil || settings == Nil) return NO;
    SEL descriptorSel[] = {
        @selector(setQueue:), @selector(setName:), @selector(setMaxPixelsWide:), @selector(setMaxPixelsHigh:),
        @selector(setSizeInMillimeters:), @selector(setVendorID:), @selector(setProductID:), @selector(setSerialNum:),
        @selector(setRedPrimary:), @selector(setGreenPrimary:), @selector(setBluePrimary:), @selector(setWhitePoint:)
    };
    for (size_t i = 0; i < sizeof(descriptorSel) / sizeof(SEL); i++) {
        if (!TLKennt(descriptor, descriptorSel[i])) return NO;
    }
    return TLKennt(anzeige, @selector(initWithDescriptor:)) && TLKennt(anzeige, @selector(applySettings:))
        && TLKennt(anzeige, @selector(displayID))
        && TLKennt(modus, @selector(initWithWidth:height:refreshRate:))
        && TLKennt(settings, @selector(setHiDPI:)) && TLKennt(settings, @selector(setModes:));
}

- (nullable instancetype)initMitName:(NSString *)name modusBreite:(uint32_t)b modusHoehe:(uint32_t)h maxPixelBreite:(uint32_t)pb
     maxPixelHoehe:(uint32_t)ph hiDPI:(BOOL)hiDPI bildrate:(double)hz produkt:(uint32_t)produkt seriennummer:(uint32_t)serie millimeter:(CGSize)mm {
    self = [super init];
    if (!self) return nil;
    TLLetzterFehler = nil;

    if (![TLGedachterBildschirm verfuegbar]) {
        TLLetzterFehler = @"private Klassen CGVirtualDisplay… fehlen oder kennen die Methoden nicht";
        return nil;
    }
    if (b == 0 || h == 0 || pb == 0 || ph == 0 || pb < b || ph < h || !(hz > 0)) {
        TLLetzterFehler = [NSString stringWithFormat:@"ungültige Werte: Modus %u×%u, maxPixel %u×%u, Bildrate %.2f",
                           b, h, pb, ph, hz];
        return nil;
    }

    Class descriptorKlasse = NSClassFromString(@"CGVirtualDisplayDescriptor");
    Class anzeigeKlasse = NSClassFromString(@"CGVirtualDisplay");
    Class modusKlasse = NSClassFromString(@"CGVirtualDisplayMode");
    Class settingsKlasse = NSClassFromString(@"CGVirtualDisplaySettings");

    // Eigene serielle Warteschlange je Bildschirm — nie die Hauptwarteschlange.
    NSString *schlangenName = [NSString stringWithFormat:@"teiler.gedacht.%u", serie];
    _warteschlange = dispatch_queue_create(schlangenName.UTF8String, DISPATCH_QUEUE_SERIAL);

    id descriptor = [[descriptorKlasse alloc] init];
    if (descriptor == nil) {
        TLLetzterFehler = @"CGVirtualDisplayDescriptor init lieferte nil";
        return nil;
    }
    [descriptor setQueue:_warteschlange];
    [descriptor setName:name];
    [descriptor setMaxPixelsWide:pb];
    [descriptor setMaxPixelsHigh:ph];
    [descriptor setSizeInMillimeters:mm];
    [descriptor setVendorID:TLHersteller];
    [descriptor setProductID:produkt];
    [descriptor setSerialNum:serie];
    // Farbraum Display P3
    [descriptor setRedPrimary:CGPointMake(0.680, 0.320)];
    [descriptor setGreenPrimary:CGPointMake(0.265, 0.690)];
    [descriptor setBluePrimary:CGPointMake(0.150, 0.060)];
    [descriptor setWhitePoint:CGPointMake(0.3127, 0.3290)];

    // Eigener Autorelease-Pool: Das CGVirtualDisplay-Objekt wird hier vermutlich über `@[anzeige, _warteschlange]` autoreleast;
    // ein Kommandozeilenprozess leert seinen äußersten Pool nie — dann lebt das Objekt nach `freigeben` weiter und der
    // Bildschirm bleibt bis zum Prozess-Ende (Messung 10.12.2026 abends, Zweig probe-weg).
    @autoreleasepool {
        id anzeige = [[anzeigeKlasse alloc] initWithDescriptor:descriptor];
        if (anzeige == nil) {
            TLLetzterFehler = @"CGVirtualDisplay initWithDescriptor lieferte nil";
            return nil;
        }
        // Ab hier existiert der Bildschirm im System → sofort festhalten (Freigabe über Prozess-Ende oder `freigeben`).
        @synchronized (TLFestgehalten()) {
            [TLFestgehalten() addObject:@[anzeige, _warteschlange]];
        }

        id modus = [[modusKlasse alloc] initWithWidth:b height:h refreshRate:hz];
        if (modus == nil) {
            TLLetzterFehler = @"CGVirtualDisplayMode init lieferte nil";
            return nil;
        }
        id settings = [[settingsKlasse alloc] init];
        if (settings == nil) {
            TLLetzterFehler = @"CGVirtualDisplaySettings init lieferte nil";
            return nil;
        }
        [settings setHiDPI:(hiDPI ? 1 : 0)];
        [settings setModes:@[modus]];

        if (![anzeige applySettings:settings]) {
            TLLetzterFehler = @"applySettings lieferte NO";
            return nil;
        }
        CGDirectDisplayID kennung = [anzeige displayID];
        if (kennung == kCGNullDirectDisplay) {
            TLLetzterFehler = @"displayID ist 0";
            return nil;
        }
        _anzeige = anzeige;
        _displayID = kennung;
        return self;
    }
}

// Teil Z2 (Abbau einzeln): aus der prozessweiten Liste nehmen und die letzte starke Referenz loslassen (ARC gibt das
// CGVirtualDisplay-Objekt frei). Gemessen 10.12.2026 (Zweig probe-abbau): verschwindet nach ~0,4 s, Anordnung bleibt heil —
// nur mit geleertem Pool (ohne ihn lebt das Objekt weiter).
- (void)freigeben {
    // Pool: sonst bleibt das Objekt in einem Kommandozeilenprozess am äußersten Pool hängen (siehe `init`).
    @autoreleasepool {
        id anzeige = _anzeige;
        if (anzeige == nil) return;     // schon freigegeben (oder nie fertig angelegt) — harmlos
        @synchronized (TLFestgehalten()) {
            NSMutableArray *liste = TLFestgehalten();
            for (NSUInteger i = liste.count; i > 0; i--) {
                NSArray *eintrag = liste[i - 1];
                if (eintrag.firstObject == anzeige) [liste removeObjectAtIndex:i - 1];
            }
        }
        _anzeige = nil;
        _warteschlange = nil;
        anzeige = nil;                  // letzte starke Referenz weg → ARC gibt das CGVirtualDisplay-Objekt frei
    }
}

@end
