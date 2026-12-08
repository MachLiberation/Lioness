#pragma once
#import <AppKit/AppKit.h>

NSArray<NSURL *> *ejectableVolumes(void);
NSMenuItem *addExtraAction(NSMenu *menu, NSString *title, id target, SEL action, id object);
NSMenuItem *addExtraStatus(NSMenu *menu, NSString *title);
void addExtraSettings(NSMenu *menu, NSString *title, NSString *pane);

@interface MenuExtrasMenus : NSObject
- (void)populateMenu:(NSMenu *)menu;
@end
