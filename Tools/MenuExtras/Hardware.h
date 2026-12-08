#pragma once
#import <AppKit/AppKit.h>
@class MenuExtrasArtwork;

NSNumber *controlCenterPreference(CFStringRef key);

@interface MenuExtrasHardware : NSObject
- (instancetype)initWithArtwork:(MenuExtrasArtwork *)artwork;
- (void)observeChanges:(void (^)(NSString *name))refresh;
- (void)updateItem:(NSStatusItem *)item;
- (BOOL)populateMenu:(NSMenu *)menu;
@end
