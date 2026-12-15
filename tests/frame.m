#import <Foundation/Foundation.h>
#import "Frame.h"
#include <assert.h>

static void checkPixel(CGImageRef image, int red, int green, int blue) {
    assert(image);
    uint8_t rgba[4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(rgba, 1, 1, 8, 4, space,
                                            (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGContextDrawImage(ctx, CGRectMake(0, 0, 1, 1), image);
    assert(abs(rgba[0] - red) < 6 && abs(rgba[1] - green) < 6 && abs(rgba[2] - blue) < 6);
    CGContextRelease(ctx);
    CGColorSpaceRelease(space);
    CGImageRelease(image);
}

int main(void) {
    @autoreleasepool {
        NSMutableData *jpeg = [NSMutableData dataWithContentsOfFile:@"tests/fixtures/red-640x480.jpg"];
        assert(jpeg.length > 420);
        uvc_frame_t f = {.data = jpeg.mutableBytes, .data_bytes = jpeg.length,
                         .width = 640, .height = 480, .frame_format = UVC_FRAME_FORMAT_MJPEG};
        checkPixel(LVCreateImage(&f), 255, 0, 0);
        const uint8_t marker[] = {0xff, 0xc4, 0x01, 0xa2};
        NSRange dht = [jpeg rangeOfData:[NSData dataWithBytes:marker length:4]
                                options:0 range:NSMakeRange(0, jpeg.length)];
        assert(dht.location != NSNotFound);
        [jpeg replaceBytesInRange:NSMakeRange(dht.location, 420) withBytes:NULL length:0];
        f.data = jpeg.mutableBytes;
        f.data_bytes = jpeg.length;
        checkPixel(LVCreateImage(&f), 255, 0, 0);
        f.width = 720;
        assert(!LVCreateImage(&f));
        f.width = 640;
        f.data_bytes = 12;
        assert(!LVCreateImage(&f));
        uint8_t yuv[16] = {0};
        f = (uvc_frame_t){.data = yuv, .data_bytes = sizeof(yuv), .width = 4, .height = 2,
                          .frame_format = UVC_FRAME_FORMAT_YUYV};
        for (int i = 0; i < 16; i += 2) { yuv[i] = 100; yuv[i+1] = 128; }
        CGImageRef copy = LVCreateImage(&f);
        for (int i = 0; i < 16; i += 2) { yuv[i] = 128; yuv[i+1] = 180; }
        checkPixel(copy, 100, 100, 100);
        f.frame_format = UVC_FRAME_FORMAT_UYVY;
        checkPixel(LVCreateImage(&f), 180, 180, 180);
        f.data_bytes--;
        assert(!LVCreateImage(&f));
        assert(!LVCreateImage(NULL));
        puts("OK   MJPEG with and without DHT, YUY2, UYVY, invalid frames, pixel ownership");
    }
}
