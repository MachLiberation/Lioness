#pragma once
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

static char engravedMenuCellKey;

static void drawEngravedCell(NSCell *cell, SEL selector, NSRect frame, NSView *view) {
    CGContextRef context = NSGraphicsContext.currentContext.CGContext;
    [NSGraphicsContext saveGraphicsState];
    NSShadow *highlight = [NSShadow new];
    BOOL menu = [objc_getAssociatedObject(cell, &engravedMenuCellKey) boolValue];
    BOOL dark = menu && [NSAppearance.currentDrawingAppearance.name containsString:@"Dark"];
    highlight.shadowColor = [(dark ? NSColor.blackColor : NSColor.whiteColor) colorWithAlphaComponent:0.4];
    highlight.shadowOffset = NSMakeSize(0, -1);
    highlight.shadowBlurRadius = 0;
    [highlight set];
    CGContextBeginTransparencyLayer(context, NULL);
    Class originalClass = class_getSuperclass(object_getClass(cell));
    IMP original = class_getMethodImplementation(originalClass, selector);
    ((void (*)(id, SEL, NSRect, NSView *))original)(cell, selector, frame, view);
    CGContextEndTransparencyLayer(context);
    [NSGraphicsContext restoreGraphicsState];
}

static inline void engraveCell(NSCell *cell, BOOL menu) {
    if (!cell) return;
    Class originalClass = object_getClass(cell);
    if ([NSStringFromClass(originalClass) hasPrefix:@"LionessEngraved_"]) return;
    NSString *name = [@"LionessEngraved_" stringByAppendingString:NSStringFromClass(originalClass)];
    Class engravedClass = NSClassFromString(name);
    if (!engravedClass) {
        engravedClass = objc_allocateClassPair(originalClass, name.UTF8String, 0);
        SEL selector = @selector(drawWithFrame:inView:);
        Method method = class_getInstanceMethod(originalClass, selector);
        class_addMethod(engravedClass, selector, (IMP)drawEngravedCell, method_getTypeEncoding(method));
        objc_registerClassPair(engravedClass);
    }
    objc_setAssociatedObject(cell, &engravedMenuCellKey, @(menu), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    object_setClass(cell, engravedClass);
}
