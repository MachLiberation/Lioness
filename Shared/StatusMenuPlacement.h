#pragma once

#import <AppKit/AppKit.h>
#import <objc/message.h>

static inline CGFloat revealedMenuBarHeight(NSScreen *screen, CGFloat fallback) {
    SEL selector = sel_registerName("_revealedMenuBarHeight");
    if (![screen respondsToSelector:selector]) return fallback;

    CGFloat height = ((CGFloat (*)(id, SEL))objc_msgSend)(screen, selector);
    return height > 0.0 ? height : fallback;
}

static inline CGFloat statusMenuOriginX(NSRect item, CGFloat width, NSRect screen) {
    const CGFloat edgeInset = 11.0;
    CGFloat rightEdge = NSMaxX(screen) - edgeInset;
    CGFloat x = NSMinX(item);
    if (x + width > rightEdge) x = NSMaxX(item) - width;
    return MAX(NSMinX(screen), MIN(x, rightEdge - width));
}
