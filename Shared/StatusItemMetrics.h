#pragma once
#import <objc/runtime.h>
#include <string.h>

static void (*originalStatusItemPadding)(NSWindow *, SEL, CGFloat);

static void setStatusItemPadding(NSWindow *window, SEL selector, CGFloat padding) {
    originalStatusItemPadding(window, selector, padding == 16.0 ? 0.0 : padding);
}

static inline void installCompactStatusItemPadding(void) {
    if (originalStatusItemPadding) return;
    SEL selector = sel_registerName("setExternalItemContentPadding:");
    Method method = class_getInstanceMethod(NSClassFromString(@"NSStatusBarWindow"), selector);
    if (!method || strcmp(method_getTypeEncoding(method), "v24@0:8d16")) return;
    originalStatusItemPadding = (void (*)(NSWindow *, SEL, CGFloat))method_setImplementation(method, (IMP)setStatusItemPadding);
}
