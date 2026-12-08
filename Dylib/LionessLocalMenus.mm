#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import "../Shared/WindowBlur.h"
#import "../Shared/MenuProtocol.h"
#import "../Shared/StatusMenuPlacement.h"
#import "../Shared/MountainLionArtwork.h"
#import "../Shared/MountainLionFonts.h"
#import "../Shared/LocalMenuRenderer.h"
#include <dlfcn.h>
#include <mach/mach.h>

#define LionessMenuView LionessEmbeddedMenuView
#define LionessMenuPanel LionessEmbeddedMenuPanel
#define LionessMenuSession LionessEmbeddedMenuSession
#include "../Shared/MenuRenderer.inc"
#undef LionessMenuView
#undef LionessMenuPanel
#undef LionessMenuSession

NSDictionary *LionessPresentLocalMenu(NSDictionary *request) { return LionessPresentLocalMenuWithSubmenus(request, nil); }

NSDictionary *LionessPresentLocalMenuWithSubmenus(NSDictionary *request, NSDictionary * (^provider)(NSNumber *)) {
    if ([request[@"style"] isEqualToString:@"dock"]) return nil;
    if (![NSThread isMainThread]) {
        __block NSDictionary *reply;
        dispatch_sync(dispatch_get_main_queue(), ^{
            reply = LionessPresentLocalMenuWithSubmenus(request, provider);
        });
        return reply;
    }
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        RegisterMountainLionFonts();
    });
    [gActiveSession cancelAndCloseImmediately];
    LionessEmbeddedMenuSession *session = [[LionessEmbeddedMenuSession alloc] initWithRequest:request replyPort:MACH_PORT_NULL];
    session.submenuProvider = provider;
    __block NSDictionary *reply;
    session.replyHandler = ^(NSDictionary *result) {
        reply = result;
    };
    gActiveSession = session;
    @try {
        [session start];
        while (!session.finished) {
            @autoreleasepool {
                NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny
                                                    untilDate:[NSDate dateWithTimeIntervalSinceNow:0.025]
                                                       inMode:NSEventTrackingRunLoopMode
                                                      dequeue:YES];
                if (event) [NSApp sendEvent:event];
                [NSApp updateWindows];
            }
        }
    } @finally {
        if (!session.finished) [session cancelAndCloseImmediately];
        session.replyHandler = nil;
    }
    return reply ?: @{@"result" : @(LIONESS_MENU_RESULT_CANCELLED)};
}
