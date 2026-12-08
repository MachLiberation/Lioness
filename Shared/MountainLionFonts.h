#pragma once

#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>

static NSString *const installedMountainLionRoot = @"/Library/Lioness/ml-root";

static inline NSURL *mountainLionFontCollection(NSString *root) {
    NSString *directory = [root stringByAppendingPathComponent:@"System/Library/Fonts"];
    NSString *path = [directory stringByAppendingPathComponent:@"Base/LucidaGrande.ttc"];
    if (![NSFileManager.defaultManager fileExistsAtPath:path]) path = [directory stringByAppendingPathComponent:@"LucidaGrande.ttc"];
    return [NSFileManager.defaultManager fileExistsAtPath:path] ? [NSURL fileURLWithPath:path] : nil;
}

static inline void registerMountainLionFonts(NSString *root) {
    NSURL *url = mountainLionFontCollection(root);
    if (url) CTFontManagerRegisterFontsForURL((__bridge CFURLRef)url, kCTFontManagerScopeProcess, NULL);
}

static inline NSFont *mountainLionFont(NSString *name, CGFloat size) {
    NSURL *url = mountainLionFontCollection(installedMountainLionRoot);
    if (url) {
        NSArray *descriptors = CFBridgingRelease(CTFontManagerCreateFontDescriptorsFromURL((__bridge CFURLRef)url));
        for (id descriptor in descriptors) {
            CTFontDescriptorRef font = (__bridge CTFontDescriptorRef)descriptor;
            NSString *fontName = CFBridgingRelease(CTFontDescriptorCopyAttribute(font, kCTFontNameAttribute));
            if (![fontName isEqualToString:name]) continue;
            NSFont *match = CFBridgingRelease(CTFontCreateWithFontDescriptor(font, size, NULL));
            if (match) return match;
        }
    }
    return [NSFont fontWithName:name size:size];
}
