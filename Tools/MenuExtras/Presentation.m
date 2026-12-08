#import "Presentation.h"
#import "Artwork.h"
#import "../../Client/LionessMenuClient.h"
#import "../../Shared/MenuProtocol.h"
#import "../../Shared/StatusMenuPlacement.h"

static NSSlider *volumeSlider(NSMenuItem *item) {
    NSView *view = item.view.subviews.firstObject;
    return [view isKindOfClass:NSSlider.class] ? (NSSlider *)view : nil;
}

void presentMenuExtra(NSMenu *menu, NSStatusBarButton *button) {
    NSWindow *window = button.window;
    if (!window || !menu.numberOfItems) return;

    NSMutableArray *rows = [NSMutableArray arrayWithCapacity:menu.numberOfItems];
    for (NSMenuItem *item in menu.itemArray) {
        NSMutableDictionary *row =
            [@{@"id" : @(rows.count),
               @"title" : item.title,
               @"enabled" : @(item.enabled),
               @"separator" : @(item.isSeparatorItem)} mutableCopy];

        NSSlider *slider = volumeSlider(item);
        if (slider) {
            row[@"customViewKind"] = lionessVolumeSliderKind;
            row[@"volume"] = @(slider.doubleValue);
        }
        [rows addObject:row];
    }

    NSRect anchor = [window convertRectToScreen:[button convertRect:button.bounds toView:nil]];
    NSPanel *highlight = menuExtraHighlightPanel(button, anchor);
    NSDictionary *reply = nil;

    @try {
        [highlight orderFrontRegardless];
        reply = LionessMenuPresent(@{
            @"style" : @"menubar",
            @"statusExtra" : @YES,
            @"anchorX" : @(NSMinX(anchor)),
            @"anchorY" : @(NSMinY(anchor)),
            @"anchorW" : @(NSWidth(anchor)),
            @"anchorH" : @(NSHeight(anchor)),
            @"items" : rows
        });

        if (!reply && button.window == window) {
            NSScreen *screen = window.screen ?: NSScreen.mainScreen;
            CGFloat x = statusMenuOriginX(anchor, menu.size.width, screen.frame) - NSMinX(anchor);
            NSPoint origin = NSMakePoint(NSMinX(button.bounds) + x, NSMinY(button.bounds));
            [menu popUpMenuPositioningItem:nil atLocation:origin inView:button];
        }
    } @finally {
        [highlight orderOut:nil];
    }

    if ([reply[@"result"] integerValue] != LIONESS_MENU_RESULT_SELECTED) return;
    NSNumber *itemId = reply[@"itemId"];
    if (!itemId) return;
    NSInteger index = itemId.integerValue;
    if (index < 0 || index >= menu.numberOfItems) return;

    NSMenuItem *item = [menu itemAtIndex:index];
    NSSlider *slider = volumeSlider(item);
    NSNumber *volume = reply[@"volume"];

    if (slider && volume) {
        slider.doubleValue = volume.doubleValue;
        [NSApp sendAction:slider.action to:slider.target from:slider];
    } else if (item.action && item.enabled)
        [NSApp sendAction:item.action to:item.target from:item];
}
