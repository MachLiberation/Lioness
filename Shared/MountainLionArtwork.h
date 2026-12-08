#pragma once

#import <AppKit/AppKit.h>
#import "../Client/LionessClient.h"

static inline NSImage *drawMountainLionArt(NSDictionary *options, NSSize size, uint32_t scale) {
    uint32_t width = (uint32_t)ceil(size.width);
    uint32_t height = (uint32_t)ceil(size.height);
    CGImageRef drawn = LionessCopyDrawnImage((__bridge CFDictionaryRef)options, width, height, scale);
    if (!drawn) return nil;

    size_t padding = LIONESS_PADDING * scale;
    CGRect crop = CGRectMake(padding, padding, width * scale, height * scale);
    CGImageRef cropped = CGImageCreateWithImageInRect(drawn, crop);
    CGImageRelease(drawn);
    if (!cropped) return nil;

    NSImage *image = [[NSImage alloc] initWithCGImage:cropped size:size];
    CGImageRelease(cropped);
    return image;
}
