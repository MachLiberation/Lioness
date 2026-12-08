#pragma once
#import <AppKit/AppKit.h>

void styleMenuExtraButton(NSStatusBarButton *button);
NSPanel *menuExtraHighlightPanel(NSStatusBarButton *button, NSRect anchor);
NSImage *notificationCenterImage(NSString *name);
CGFloat menuExtraLength(NSString *name, NSStatusBarButton *button);
void setMenuExtraLength(NSStatusItem *item, CGFloat length);
void setMenuExtraImage(NSStatusBarButton *button, NSImage *image, NSString *label);

@interface MenuExtrasArtwork : NSObject
- (NSImage *)imageForBundle:(NSString *)bundle asset:(NSString *)asset;
- (NSImage *)batteryImageWithPercent:(NSInteger)percent;
- (void)refreshClock:(NSStatusItem *)item;
@end
