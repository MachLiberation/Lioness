#pragma once
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <dlfcn.h>

static inline CGError ApplyMountainLionWindowBlur(NSWindow *window, bool force = false) {
    if (!window || window.isOpaque || window.windowNumber <= 0) return kCGErrorIllegalArgument;
    static char appliedWindowKey;
    NSNumber *applied = objc_getAssociatedObject(window, &appliedWindowKey);
    if (!force && applied.integerValue == window.windowNumber) return kCGErrorSuccess;
    using Connection = int32_t (*)(void);
    using Setter = CGError (*)(int32_t, uint32_t, uint32_t);
    static Connection connection = (Connection)dlsym(RTLD_DEFAULT, "SLSMainConnectionID");
    static Setter setter = (Setter)dlsym(RTLD_DEFAULT, "SLSSetWindowBackgroundBlurRadius");
    if (!connection || !setter) return kCGErrorNotImplemented;
    CGError result = setter(connection(), (uint32_t)window.windowNumber, 4);
    if (result == kCGErrorSuccess) objc_setAssociatedObject(window, &appliedWindowKey, @(window.windowNumber), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return result;
}
