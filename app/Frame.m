#import <Foundation/Foundation.h>
#import <ImageIO/ImageIO.h>
#import "Frame.h"
#include "DefaultDHT.h"

// UVC can omit the default Huffman tables. ImageIO needs a self-contained JPEG.
static NSData *jpegData(const uint8_t *bytes, size_t length) {
    if (length < 4 || bytes[0] != 0xff || bytes[1] != 0xd8) return nil;
    BOOL hasDHT = NO;
    for (size_t i = 2; i + 4 <= length;) {
        if (bytes[i] != 0xff) return nil;
        uint8_t marker = bytes[i + 1];
        if (marker == 0xff) { i++; continue; }
        size_t size = (bytes[i + 2] << 8) | bytes[i + 3];
        if (size < 2 || size > length - i - 2) return nil;
        if (marker == 0xc4) hasDHT = YES;
        if (marker == 0xda) {
            if (hasDHT) return [NSData dataWithBytes:bytes length:length];
            NSMutableData *data = [NSMutableData dataWithCapacity:length + sizeof(defaultDHT)];
            [data appendBytes:bytes length:i];
            [data appendBytes:defaultDHT length:sizeof(defaultDHT)];
            [data appendBytes:bytes + i length:length - i];
            return data;
        }
        i += size + 2;
    }
    return nil;
}

CGImageRef LVCreateImage(uvc_frame_t *f) {
    if (!f || !f->data || !f->width || !f->height ||
        f->width > 1920 || f->height > 1080 || f->data_bytes > 8 * 1024 * 1024) return NULL;
    if (f->frame_format == UVC_FRAME_FORMAT_MJPEG) {
        NSData *data = jpegData(f->data, f->data_bytes);
        if (!data) return NULL;
        CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
        if (!src) return NULL;
        NSDictionary *props = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(src, 0, NULL));
        CGImageRef image = NULL;
        if ([props[(id)kCGImagePropertyPixelWidth] unsignedIntValue] == f->width &&
            [props[(id)kCGImagePropertyPixelHeight] unsignedIntValue] == f->height &&
            CGImageSourceGetStatusAtIndex(src, 0) == kCGImageStatusComplete) {
            NSDictionary *options = @{(id)kCGImageSourceShouldCacheImmediately: @YES};
            image = CGImageSourceCreateImageAtIndex(src, 0, (__bridge CFDictionaryRef)options);
        }
        CFRelease(src);
        return image;
    }
    if (f->frame_format != UVC_FRAME_FORMAT_YUYV && f->frame_format != UVC_FRAME_FORMAT_UYVY)
        return NULL;
    size_t pixels = f->width * f->height;
    if (f->width % 2 || pixels % 8 || f->data_bytes < pixels * 2 ||
        (f->step && f->step != f->width * 2)) return NULL;
    NSMutableData *data = [NSMutableData dataWithLength:pixels * 3];
    uvc_frame_t rgb = {.data = data.mutableBytes, .data_bytes = data.length};
    if (uvc_any2rgb(f, &rgb) != UVC_SUCCESS) return NULL;
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)data);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGImageRef image = CGImageCreate(f->width, f->height, 8, 24, rgb.step, space,
                                    (CGBitmapInfo)kCGImageAlphaNone, provider, NULL,
                                    false, kCGRenderingIntentDefault);
    CGColorSpaceRelease(space);
    CGDataProviderRelease(provider);
    return image;
}
