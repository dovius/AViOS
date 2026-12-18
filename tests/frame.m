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

static void checkMotion(int repeat, int direction, NSString *expected) {
    LVFieldCheck *probe=[LVFieldCheck new];
    uint8_t bytes[160*12*2];
    uvc_frame_t f={.data=bytes,.data_bytes=sizeof(bytes),.width=160,.height=12,.frame_format=UVC_FRAME_FORMAT_YUYV};
    NSString *result=nil;
    for (int n=0;n<49;n++) @autoreleasepool {
        for (int y=0;y<12;y++) for (int x=0;x<160;x++) {
            int position=(repeat?n/repeat*4:0)+direction*(y%2)*2;
            int index=2*(y*160+x);
            bytes[index]=((x+position+320)%40<20) ? 235 : 16;
            bytes[index+1]=128;
        }
        CGImageRef image=LVCreateImage(&f);
        result=[probe inspect:image];
        CGImageRelease(image);
        if (n<48) assert(!result);
    }
    assert([result containsString:expected]);
    assert([result containsString:!repeat ? @"identical pairs · 48" : repeat==2 ? @"identical pairs · 24" : @"identical pairs · 0"]);
}

static void checkFields(void) {
    checkMotion(0,0,@"Inconclusive");
    checkMotion(1,0,@"No clear field separation");
    checkMotion(2,0,@"No clear field separation");
    checkMotion(1,1,@"top field first");
    checkMotion(1,-1,@"bottom field first");
    assert(LVMaxFields(400000,1,576)==LVBottomFirst && LVMaxFields(333667,0,480)==LVBottomFirst);
    assert(LVMaxFields(333666,5,480)==LVBottomFirst && LVMaxFields(333333,0,480)==LVBottom);
    assert(!LVMaxFields(400000,3,480) && !LVMaxFields(400000,2,480) && !LVMaxFields(400000,0,479));
    assert(!LVMaxFields(200000,0,480) && !LVMaxFields(166833,1,480));
    uint8_t bytes[4*4*2];
    int rows[]={20,210,60,130};
    for (int i=0;i<16;i++) { bytes[i*2]=rows[i/4]; bytes[i*2+1]=128; }
    uvc_frame_t f = {.data=bytes,.data_bytes=sizeof(bytes),.width=4,.height=4,.frame_format=UVC_FRAME_FORMAT_YUYV};
    CGImageRef frame=LVCreateImage(&f);
    for (LVFields order=LVTop;order<=LVBottomFirst;order++) {
        CGImageRef first=NULL, second=NULL;
        assert(LVCreateFields(frame,order,&first,&second));
        assert(first && (second!=NULL)==(order>=LVTopFirst));
        BOOL bottom=order==LVBottom || order==LVBottomFirst;
        int top[]={20,40,60,60}, lower[]={210,210,170,130};
        for (int i=0;i<4;i++) {
            CGRect r=CGRectMake(0,i,4,1);
            int a=bottom?lower[i]:top[i], b=bottom?top[i]:lower[i];
            checkPixel(CGImageCreateWithImageInRect(first,r),a,a,a);
            if (second) checkPixel(CGImageCreateWithImageInRect(second,r),b,b,b);
        }
        CGImageRelease(first);
        if (second) CGImageRelease(second);
    }
    CGImageRelease(frame);
    puts("OK   Interpolated lines, distinct temporal fields in both orders, PAL/NTSC rate guards");
}

int main(void) {
    @autoreleasepool {
        checkFields();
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
