#import <Foundation/Foundation.h>
#import <ImageIO/ImageIO.h>
#import "Frame.h"
#include "DefaultDHT.h"

@implementation LVFieldCheck {
    NSData *_previous;
    NSUInteger _count, _moving, _unchanged, _top, _bottom, _progressive;
}

- (NSString *)inspect:(CGImageRef)image {
    // Sample horizontally only. Vertical scaling would mix the two fields we need to compare.
    size_t h=CGImageGetHeight(image), w=160;
    if (h<8 || h>1080 || h%2 || (_previous && _previous.length!=w*h)) return @"Cannot inspect this picture size.";
    NSMutableData *luma=[NSMutableData dataWithLength:w*h];
    CGColorSpaceRef gray=CGColorSpaceCreateDeviceGray();
    CGContextRef ctx=CGBitmapContextCreate(luma.mutableBytes,w,h,8,w,gray,(CGBitmapInfo)kCGImageAlphaNone);
    CGColorSpaceRelease(gray);
    if (!ctx) return @"Not enough memory to inspect fields.";
    CGContextSetInterpolationQuality(ctx,kCGInterpolationNone);
    CGContextDrawImage(ctx,CGRectMake(0,0,w,h),image);
    CGContextRelease(ctx);
    if (_previous) {
        const uint8_t *old=_previous.bytes, *now=luma.bytes;
        double forward=0, reverse=0, within=0, motion=0, difference=0;
        for (size_t y=2;y<h-2;y+=2) for (size_t x=4;x<w-4;x++) {
            size_t i=y*w+x;
            int change=abs(old[i]-now[i])+abs(old[i+w]-now[i+w]);
            difference+=change;
            if (change<36) continue;
            motion+=change;
            within+=abs(now[i]-now[i+w]);
            // Top first makes the previous bottom and current top closest in time.
            forward+=abs(old[i+w]-now[i]);
            reverse+=abs(old[i]-now[i+w]);
        }
        if (difference<(w-8)*(h-4)) _unchanged++;
        if (motion>w*h) {
            _moving++;
            if (within<.10*motion) _progressive++;
            else if (reverse>1.3*forward) _top++;
            else if (forward>1.3*reverse) _bottom++;
        }
        ++_count;
    }
    _previous=luma;
    if (_count<48) return nil;
    NSString *result=@"Inconclusive. Pan slowly across vertical edges and repeat.";
    if (_moving>=10) {
        if (_top>.7*_moving) result=@"Motion suggests top field first. Check for combing before using Top first.";
        else if (_bottom>.7*_moving) result=@"Motion suggests bottom field first. Check for combing before using Bottom first.";
        else if (_progressive>.7*_moving) result=@"No clear field separation in motion. Leave deinterlacing off.";
    }
    return [NSString stringWithFormat:@"%@\nMotion in %lu of 48 pairs. Nearly identical pairs · %lu. A still scene or repeated frames can hide field order.",
        result,(unsigned long)_moving,(unsigned long)_unchanged];
}
@end

LVFields LVMaxFields(uint32_t interval, uint8_t flags, unsigned height) {
    if (height<2 || height%2 || interval<320000 || (flags&2)) return LVFieldsOff;
    // UVC intervals are integer multiples of 100 ns. Do not double native progressive rates.
    return (interval==400000 || interval==333666 || interval==333667) ? LVBottomFirst : LVBottom;
}

static CGImageRef fieldImage(NSMutableData *data, size_t w, size_t h, BOOL bottom, CGColorSpaceRef space) {
    uint32_t *pixels=data.mutableBytes;
    for (size_t y=bottom?0:1;y<h;y+=2) {
        uint32_t *line=pixels+y*w;
        const uint32_t *a=y ? line-w : line+w, *b=y+1<h ? line+w : line-w;
        for (size_t x=0;x<w;x++) {
            // Average each byte independently so the two fields never blend in time.
            line[x]=(a[x]&b[x])+(((a[x]^b[x])&0xfefefefeu)>>1);
        }
    }
    CGDataProviderRef provider=CGDataProviderCreateWithCFData((__bridge CFDataRef)data);
    CGImageRef result=CGImageCreate(w,h,8,32,w*4,space,kCGBitmapByteOrder32Little|kCGImageAlphaNoneSkipFirst,
        provider,NULL,false,kCGRenderingIntentDefault);
    CGDataProviderRelease(provider);
    return result;
}

BOOL LVCreateFields(CGImageRef image, LVFields order, CGImageRef *first, CGImageRef *second) {
    *first=*second=NULL;
    if (!image || order<=LVFieldsOff || order>LVBottomFirst) return NO;
    size_t w=CGImageGetWidth(image), h=CGImageGetHeight(image);
    if (!w || w>1920 || h<2 || h%2 || h>1080) return NO;
    NSMutableData *data=[NSMutableData dataWithLength:w*h*4];
    CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx=CGBitmapContextCreate(data.mutableBytes,w,h,8,w*4,space,
        kCGBitmapByteOrder32Little|kCGImageAlphaNoneSkipFirst);
    if (ctx) {
        CGContextDrawImage(ctx,CGRectMake(0,0,w,h),image);
        CGContextRelease(ctx);
        BOOL bottom=order==LVBottom || order==LVBottomFirst;
        if (order>=LVTopFirst) *second=fieldImage(data.mutableCopy,w,h,!bottom,space);
        *first=fieldImage(data,w,h,bottom,space);
    }
    CGColorSpaceRelease(space);
    if (*first && (order<LVTopFirst || *second)) return YES;
    if (*first) CGImageRelease(*first);
    if (*second) CGImageRelease(*second);
    *first=*second=NULL;
    return NO;
}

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
