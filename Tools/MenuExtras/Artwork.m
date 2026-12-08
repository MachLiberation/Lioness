#import "Artwork.h"
#import "../../Shared/EngravedCell.h"
#import "../../Shared/MountainLionArtwork.h"
#import "../../Shared/MountainLionFonts.h"

static NSString *const systemDirectory = @"/Library/Lioness/ml-root/System/Library";
static const CGFloat menuExtraSpacing = 8.0;

static CGFloat textStatusItemLength(CGFloat textWidth) { return round(textWidth + 4.0) + menuExtraSpacing; }

CGFloat menuExtraLength(NSString *name, NSStatusBarButton *button) {
    CGFloat glyphWidth = button.image.size.width;
    CGFloat textWidth = button.attributedTitle.size.width;
    if (!glyphWidth) return textStatusItemLength(textWidth);
    if ([name isEqualToString:@"battery"]) return 25.0 + (textWidth ? floor(textWidth + 4.0) + 2.0 : 0.0) + menuExtraSpacing;
    return ([name isEqualToString:@"displays"] ? 28.0 : 22.0) + menuExtraSpacing;
}

void styleMenuExtraButton(NSStatusBarButton *button) { engraveCell(button.cell, YES); }

NSPanel *menuExtraHighlightPanel(NSStatusBarButton *button, NSRect anchor) {
    NSRect windowFrame = button.window.frame;
    NSRect frame = NSMakeRect(NSMinX(anchor), NSMinY(windowFrame), NSWidth(anchor), NSHeight(windowFrame));
    if (NSIsEmptyRect(frame)) return nil;

    uint32_t scale = (uint32_t)MAX(1.0, round(button.window.backingScaleFactor));
    CGFloat height = ceil(NSHeight(frame));
    NSDictionary *options = @{@"widget" : @"kCUIWidgetMenuTitle", @"state" : @"pressed", @"is.flipped" : @NO};
    NSImage *background = drawMountainLionArt(options, NSMakeSize(64, height), scale);
    NSRect backgroundStrip = NSMakeRect(32, 0, 1.0 / scale, height);

    NSButtonCell *cell = button.cell;
    NSRect imageRect = [cell imageRectForBounds:button.bounds];
    NSRect titleRect = [cell titleRectForBounds:button.bounds];
    if (!button.isFlipped) {
        imageRect.origin.y = NSMaxY(button.bounds) - NSMaxY(imageRect);
        titleRect.origin.y = NSMaxY(button.bounds) - NSMaxY(titleRect);
    }
    CGFloat topInset = NSMaxY(frame) - NSMaxY(anchor);
    imageRect.origin.y += topInset;
    titleRect.origin.y += topInset;

    NSImage *glyph = button.image;
    NSImage *whiteGlyph = glyph ? [NSImage imageWithSize:glyph.size
                                                 flipped:NO
                                          drawingHandler:^BOOL(NSRect rect) {
                                              [glyph drawInRect:rect];
                                              [NSColor.whiteColor setFill];
                                              NSRectFillUsingOperation(rect, NSCompositingOperationSourceAtop);
                                              return YES;
                                          }]
                                : nil;
    NSMutableAttributedString *title = [button.attributedTitle mutableCopy];
    if (title.length) [title addAttribute:NSForegroundColorAttributeName value:NSColor.whiteColor range:NSMakeRange(0, title.length)];

    NSImage *art = [NSImage imageWithSize:frame.size
                                  flipped:YES
                           drawingHandler:^BOOL(NSRect rect) {
            if (background)
                [background drawInRect:rect fromRect:backgroundStrip operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:YES hints:nil];
            else {
                NSGradient *gradient = [[NSGradient alloc] initWithStartingColor:[NSColor colorWithSRGBRed:0.41 green:0.49 blue:0.93 alpha:1.0]
                                                                     endingColor:[NSColor colorWithSRGBRed:0.26 green:0.36 blue:0.92 alpha:1.0]];
                [gradient drawInRect:rect angle:90];
            }
            [whiteGlyph drawInRect:imageRect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:YES hints:nil];
            if (title.length) [title drawInRect:titleRect];
            return YES;
        }];
    NSImageView *view = [NSImageView imageViewWithImage:art];
    view.imageScaling = NSImageScaleNone;

    NSPanel *panel = [[NSPanel alloc] initWithContentRect:frame
                                                styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                                  backing:NSBackingStoreBuffered
                                                    defer:NO];
    panel.contentView = view;
    panel.hasShadow = NO;
    panel.ignoresMouseEvents = YES;
    panel.hidesOnDeactivate = NO;
    panel.level = NSPopUpMenuWindowLevel;
    panel.animationBehavior = NSWindowAnimationBehaviorNone;
    panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
    return panel;
}

NSImage *notificationCenterImage(NSString *name) {
    NSString *directory = [systemDirectory stringByAppendingPathComponent:@"CoreServices/NotificationCenter.app/Contents/Resources"];
    NSImage *glyph = [[NSImage alloc] initWithContentsOfFile:[directory stringByAppendingPathComponent:name]];
    if (!glyph) return nil;
    NSImage *inverse = [[NSImage alloc] initWithSize:glyph.size];
    for (NSBitmapImageRep *rep in [NSBitmapImageRep imageRepsWithData:glyph.TIFFRepresentation]) {
        for (NSInteger y = 0; y < rep.pixelsHigh; y++)
            for (NSInteger x = 0; x < rep.pixelsWide; x++) {
                NSColor *pixel = [[rep colorAtX:x y:y] colorUsingColorSpace:NSColorSpace.deviceRGBColorSpace];
                [rep setColor:[NSColor colorWithDeviceRed:1 - pixel.redComponent
                                                    green:1 - pixel.greenComponent
                                                     blue:1 - pixel.blueComponent
                                                    alpha:pixel.alphaComponent]
                          atX:x
                            y:y];
            }
        [inverse addRepresentation:rep];
    }
    NSImage *image = [NSImage imageWithSize:NSMakeSize(30, 22)
                                    flipped:NO
                             drawingHandler:^BOOL(NSRect rect) {
                                 BOOL dark = [NSAppearance.currentDrawingAppearance.name containsString:@"Dark"];
                                 NSImage *art = dark ? inverse : glyph;
                                 [art drawInRect:NSMakeRect(2, 0, glyph.size.width, glyph.size.height)];
                                 return YES;
                             }];
    image.template = NO;
    image.cacheMode = NSImageCacheNever;
    return image;
}

static NSNumber *clockPreference(NSString *key) {
    return CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, CFSTR("com.apple.menuextra.clock")));
}

void setMenuExtraLength(NSStatusItem *item, CGFloat length) {
    if (item.length != length) item.length = length;
}

void setMenuExtraImage(NSStatusBarButton *button, NSImage *image, NSString *label) {
    if (button.image != image) button.image = image;
    NSString *title = image ? @"" : label;
    if (![button.title isEqualToString:title]) button.title = title;
    button.toolTip = label;
    [button setAccessibilityLabel:label];
}

@implementation MenuExtrasArtwork {
    NSCache<NSString *, NSImage *> *_images;
    NSDateFormatter *_clockFormatter;
    NSFont *_clockFont;
    NSString *_clockText;
    __weak NSStatusItem *_clockItem;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _images = [NSCache new];
        _clockFormatter = [NSDateFormatter new];
        _clockFont = mountainLionFont(@"LucidaGrande", 14.0);
    }
    return self;
}

- (NSImage *)imageForBundle:(NSString *)bundle asset:(NSString *)asset {
    NSString *key = [NSString stringWithFormat:@"%@/%@", bundle, asset];
    NSImage *image = [_images objectForKey:key];
    if (image) return image;

    NSString *relativePath;
    if ([bundle isEqualToString:@"CoreWLANKit.framework"]) {
        relativePath = @"PrivateFrameworks/CoreWLANKit.framework/Resources";
    } else {
        relativePath = [NSString stringWithFormat:@"CoreServices/Menu Extras/%@/Contents/Resources", bundle];
    }
    NSString *directory = [systemDirectory stringByAppendingPathComponent:relativePath];
    image = [[NSImage alloc] initWithContentsOfFile:[directory stringByAppendingPathComponent:asset]];
    if (image) {
        image.template = YES;
        [_images setObject:image forKey:key];
    }
    return image;
}

- (NSImage *)batteryImageWithPercent:(NSInteger)percent {
    NSString *key = [NSString stringWithFormat:@"battery:%ld", (long)percent];
    NSImage *image = [_images objectForKey:key];
    if (image) return image;

    NSString *bundle = @"Battery.menu";
    NSImage *outline = [self imageForBundle:bundle asset:@"BatteryEmpty.pdf"];
    if (!outline || !percent) return outline;
    NSImage *left = [self imageForBundle:bundle asset:@"BatteryLevelCapB-L.pdf"];
    NSImage *middle = [self imageForBundle:bundle asset:@"BatteryLevelCapB-M.pdf"];
    NSImage *right = [self imageForBundle:bundle asset:@"BatteryLevelCapB-R.pdf"];
    if (!left || !middle || !right) return outline;

    CGFloat fillWidth = MAX(2.0, round(14.0 * percent / 100.0));
    image = [NSImage imageWithSize:outline.size
                           flipped:NO
                    drawingHandler:^BOOL(NSRect rect) {
                        [outline drawInRect:rect];
                        [left drawInRect:NSMakeRect(3, 3, 1, 6)];
                        if (fillWidth > 2) [middle drawInRect:NSMakeRect(4, 3, fillWidth - 2, 6)];
                        [right drawInRect:NSMakeRect(2 + fillWidth, 3, 1, 6)];
                        return YES;
                    }];
    image.template = YES;
    [_images setObject:image forKey:key];
    return image;
}

- (void)refreshClock:(NSStatusItem *)item {
    if (_clockItem != item) {
        _clockItem = item;
        _clockText = nil;
    }
    if (!item) return;

    NSStatusBarButton *clock = item.button;
    clock.imagePosition = NSImageOnly;

    CFPreferencesAppSynchronize(CFSTR("com.apple.menuextra.clock"));
    NSDate *now = [NSDate date];

    NSNumber *military = clockPreference(@"Show24Hour");
    NSString *time = military ? (military.boolValue ? @"Hm" : @"hm") : @"jm";
    if (clockPreference(@"ShowSeconds").boolValue) time = [time stringByAppendingString:@"s"];

    NSNumber *day = clockPreference(@"ShowDayOfWeek");
    NSInteger date = clockPreference(@"ShowDate").integerValue;
    NSScreen *screen = clock.window.screen ?: NSScreen.mainScreen;
    BOOL showDate = date == 1 || (date == 0 && NSWidth(screen.frame) >= 1200);

    NSString *format = [NSString stringWithFormat:@"%@%@%@", !day || day.boolValue ? @"EEE" : @"", showDate ? @"MMMd" : @"", time];
    _clockFormatter.locale = NSLocale.autoupdatingCurrentLocale;
    [_clockFormatter setLocalizedDateFormatFromTemplate:format];
    NSNumber *meridiem = clockPreference(@"ShowAMPM");
    if (meridiem && !meridiem.boolValue) {
        NSString *pattern = [_clockFormatter.dateFormat stringByReplacingOccurrencesOfString:@"[\\s\\u202f]*a+"
                                                                                  withString:@""
                                                                                     options:NSRegularExpressionSearch
                                                                                       range:NSMakeRange(0, _clockFormatter.dateFormat.length)];
        _clockFormatter.dateFormat = [pattern stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    }
    NSString *text = [_clockFormatter stringFromDate:now];
    [clock setAccessibilityLabel:[NSString stringWithFormat:@"Clock, %@", text]];

    NSImage *ring = clockPreference(@"IsAnalog").boolValue ? [self imageForBundle:@"Clock.menu" asset:@"Clock.pdf"] : nil;
    if (ring) {
        [self drawAnalogClock:item ring:ring date:now];
        return;
    }
    if (!_clockFont) {
        clock.image = nil;
        clock.imagePosition = NSNoImage;
        clock.title = text;
        CGFloat length = textStatusItemLength(clock.attributedTitle.size.width);
        setMenuExtraLength(item, length);
        return;
    }
    if (clockPreference(@"FlashDateSeparators").boolValue && ((NSInteger)now.timeIntervalSince1970 % 2))
        text = [text stringByReplacingOccurrencesOfString:@":" withString:@"\u2007"];
    if ([_clockText isEqualToString:text]) return;
    _clockText = text;

    NSAttributedString *title =
        [[NSAttributedString alloc] initWithString:text attributes:@{NSFontAttributeName : _clockFont, NSForegroundColorAttributeName : NSColor.blackColor}];
    NSSize textSize = title.size;
    CGFloat length = textStatusItemLength(textSize.width);

    CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)title);
    CGRect glyphBounds = CTLineGetBoundsWithOptions(line, kCTLineBoundsUseGlyphPathBounds);
    CFRelease(line);

    CGFloat textCenter = CGRectIsEmpty(glyphBounds) ? textSize.width / 2.0 : CGRectGetMidX(glyphBounds);
    NSSize size = NSMakeSize(length, 22.0);
    NSImage *image = [NSImage imageWithSize:size
                                    flipped:YES
                             drawingHandler:^BOOL(NSRect rect) {
                                 [title drawAtPoint:NSMakePoint(NSMidX(rect) - textCenter, floor(NSMidY(rect) - textSize.height / 2.0))];
                                 return YES;
                             }];
    image.template = YES;
    clock.title = @"";
    clock.image = image;
    setMenuExtraLength(item, length);
}

- (void)drawAnalogClock:(NSStatusItem *)item ring:(NSImage *)ring date:(NSDate *)date {
    NSStatusBarButton *clock = item.button;
    NSDateComponents *parts = [NSCalendar.autoupdatingCurrentCalendar components:NSCalendarUnitHour | NSCalendarUnitMinute fromDate:date];
    NSString *key = [NSString stringWithFormat:@"analog:%ld:%ld", (long)parts.hour, (long)parts.minute];
    if ([_clockText isEqualToString:key]) return;
    _clockText = key;

    NSImage *face = [NSImage imageWithSize:ring.size
                                   flipped:NO
                            drawingHandler:^BOOL(NSRect rect) {
                                [ring drawInRect:rect];
                                [NSColor.blackColor setStroke];
                                NSPoint center = NSMakePoint(NSMidX(rect), NSMidY(rect));
                                CGFloat angles[] = {(parts.hour + parts.minute / 60.0) * M_PI / 6, parts.minute * M_PI / 30};
                                NSBezierPath *hands = [NSBezierPath bezierPath];
                                for (NSUInteger i = 0; i < 2; i++) {
                                    CGFloat length = i ? 5.0 : 3.5;
                                    [hands moveToPoint:center];
                                    [hands lineToPoint:NSMakePoint(center.x + sin(angles[i]) * length, center.y + cos(angles[i]) * length)];
                                }
                                [hands stroke];
                                return YES;
                            }];
    face.template = YES;
    clock.title = @"";
    clock.image = face;
    CGFloat length = 22.0 + menuExtraSpacing;
    setMenuExtraLength(item, length);
}

@end
