#pragma once

static inline NSImage *spotlightMenuGlyph(void) {
    static NSImage *glyph;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *path = @"/Library/Lioness/ml-root/System/Library/CoreServices/Search.bundle/Contents/Resources/MDSearchMenuIcon.pdf";
        glyph = [[NSImage alloc] initWithContentsOfFile:path];
        [glyph setTemplate:YES];
    });
    return glyph;
}
