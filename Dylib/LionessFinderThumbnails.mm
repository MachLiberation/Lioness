#import <AppKit/AppKit.h>
#import <ImageIO/ImageIO.h>
#import <QuickLookThumbnailing/QuickLookThumbnailing.h>
#import <objc/runtime.h>
#include "../Client/LionessClient.h"

@interface QLThumbnailGenerationRequest (Lioness)
@property BOOL iconMode;
@property(readonly) NSURL *fileURL;
@end

@interface QLThumbnailRepresentation (Lioness)
- (instancetype)initWithThumbnailType:(NSInteger)type
                           iconFlavor:(int)flavor
                              CGImage:(CGImageRef)image
                                scale:(CGFloat)scale
                          contentRect:(CGRect)content
                  generatedProperties:(NSDictionary *)properties;
@end

using ThumbnailCompletion = void (^)(QLThumbnailRepresentation *, NSError *);
using GenerateThumbnail = void (*)(id, SEL, QLThumbnailGenerationRequest *, id, id, ThumbnailCompletion);
static GenerateThumbnail GenerateOriginalThumbnail;
using GenerateBestThumbnail = void (*)(id, SEL, QLThumbnailGenerationRequest *, ThumbnailCompletion);
static GenerateBestThumbnail GenerateOriginalBestThumbnail;

static Class ThumbnailRepresentationClass;

static QLThumbnailRepresentation *FrameFileThumbnail(QLThumbnailGenerationRequest *request) {
    CGSize size = request.size;
    CGFloat scale = request.scale;
    NSURL *url = request.fileURL;
    if (!request.iconMode || !url.isFileURL || !(size.width >= 1 && size.height >= 1) || !(scale >= 1 && scale <= LIONESS_MAX_SCALE) || scale != trunc(scale) ||
        MAX(size.width, size.height) * scale > LIONESS_MAX_THUMBNAIL_PIXELS)
        return nil;

    NSUInteger types = request.representationTypes;
    bool fullQuality = types & QLThumbnailGenerationRequestRepresentationTypeThumbnail;
    if ((!fullQuality && !(types & QLThumbnailGenerationRequestRepresentationTypeLowQualityThumbnail)) || !LionessIsReachable()) return nil;

    NSDictionary *sourceOptions = @{(__bridge NSString *)kCGImageSourceShouldCache : @NO};
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)url, (__bridge CFDictionaryRef)sourceOptions);
    if (!source) return nil;

    CFStringRef type = CGImageSourceGetType(source);
    if (!type || CFEqual(type, CFSTR("com.adobe.pdf"))) {
        CFRelease(source);
        return nil;
    }

    NSDictionary *decodeOptions = @{
        (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways : @YES,
        (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform : @YES,
        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize : @(ceil(MAX(size.width, size.height) * scale))
    };
    CGImageRef photo = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)decodeOptions);
    CFRelease(source);
    if (!photo) return nil;

    CGRect content = CGRectZero;
    CGImageRef framed = LionessCopyFramedThumbnail(photo, size, (uint32_t)scale, &content);
    CGImageRelease(photo);
    if (!framed) return nil;

    QLThumbnailRepresentationType quality = fullQuality ? QLThumbnailRepresentationTypeThumbnail : QLThumbnailRepresentationTypeLowQualityThumbnail;
    QLThumbnailRepresentation *thumbnail = [[ThumbnailRepresentationClass alloc] initWithThumbnailType:quality
                                                                                            iconFlavor:5
                                                                                               CGImage:framed
                                                                                                 scale:scale
                                                                                           contentRect:content
                                                                                   generatedProperties:nil];
    CGImageRelease(framed);
    return thumbnail;
}

static void GenerateFramedThumbnail(id generator, SEL selector, QLThumbnailGenerationRequest *request, id update, id status, ThumbnailCompletion completion) {
    if (!update && !status && completion) {
        if (QLThumbnailRepresentation *thumbnail = FrameFileThumbnail(request)) {
            completion(thumbnail, nil);
            return;
        }
    }
    GenerateOriginalThumbnail(generator, selector, request, update, status, completion);
}

static void GenerateBestFramedThumbnail(id generator, SEL selector, QLThumbnailGenerationRequest *request, ThumbnailCompletion completion) {
    if (!completion || !request.iconMode || !request.fileURL.isFileURL) {
        GenerateOriginalBestThumbnail(generator, selector, request, completion);
        return;
    }

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        if (QLThumbnailRepresentation *thumbnail = FrameFileThumbnail(request))
            completion(thumbnail, nil);
        else
            GenerateOriginalBestThumbnail(generator, selector, request, completion);
    });
}

void InstallFinderThumbnails(void) {
    Class generator = objc_getClass("QLThumbnailGenerator");
    Class request = objc_getClass("QLThumbnailGenerationRequest");
    Class representation = objc_getClass("QLThumbnailRepresentation");
    if (!class_getInstanceMethod(request, @selector(fileURL)) || !class_getInstanceMethod(request, @selector(iconMode)) ||
        !class_getInstanceMethod(representation, @selector(initWithThumbnailType:iconFlavor:CGImage:scale:contentRect:generatedProperties:)))
        return;

    ThumbnailRepresentationClass = representation;

    SEL selector = sel_registerName("synchronousGenerateThumbnailForRequest:updateHandler:statusHandler:completionHandler:");
    Method synchronous = class_getInstanceMethod(generator, selector);
    if (synchronous) GenerateOriginalThumbnail = (GenerateThumbnail)method_setImplementation(synchronous, (IMP)GenerateFramedThumbnail);

    Method best = class_getInstanceMethod(generator, @selector(generateBestRepresentationForRequest:completionHandler:));
    if (best) GenerateOriginalBestThumbnail = (GenerateBestThumbnail)method_setImplementation(best, (IMP)GenerateBestFramedThumbnail);
}
