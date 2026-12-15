#import "Panel.h"
#import <ImageIO/ImageIO.h>
#include <assert.h>

static void check(CGSize size, BOOL wide, BOOL clean) {
    CGRect bounds = {CGPointZero, size};
    LVLayout lay = LVArrange(size,wide,clean);
    assert(fabs(lay.picture.size.width/lay.picture.size.height-(wide?16.0/9:4.0/3)) < 0.0001);
    assert(CGRectContainsRect(bounds,lay.picture));
    if (clean) return;
    assert(CGRectContainsRect(lay.bezel,lay.picture));
    CGRect chrome[] = {lay.title, lay.bezel, lay.counter, lay.status};
    for (int i=0;i<4;i++) {
        assert(CGRectContainsRect(bounds,chrome[i]));
        for (int j=0;j<i;j++) assert(!CGRectIntersectsRect(chrome[i],chrome[j]));
    }
    for (int i=0;i<LVKeyCount;i++) {
        CGRect key=lay.keys[i];
        assert(CGRectContainsRect(bounds,key) && key.size.width>=44 && key.size.height>=44);
        for (int j=0;j<i;j++) assert(!CGRectIntersectsRect(key,lay.keys[j]));
        for (int j=0;j<4;j++) assert(!CGRectIntersectsRect(key,chrome[j]));
    }
}

static CGContextRef canvas(CGSize size, int scale) {
    CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx=CGBitmapContextCreate(NULL, size.width*scale, size.height*scale, 8, 0, space,
        (CGBitmapInfo)kCGImageAlphaNoneSkipLast);
    CGColorSpaceRelease(space);
    assert(ctx);
    CGContextTranslateCTM(ctx,0,size.height*scale);
    CGContextScaleCTM(ctx,scale,-scale);
    return ctx;
}

static void save(CGContextRef ctx, NSString *path) {
    NSURL *url=[NSURL fileURLWithPath:path];
    CGImageDestinationRef dest=CGImageDestinationCreateWithURL((__bridge CFURLRef)url,CFSTR("public.png"),1,NULL);
    CGImageRef image=CGBitmapContextCreateImage(ctx);
    assert(image && dest);
    CGImageDestinationAddImage(dest,image,NULL);
    assert(CGImageDestinationFinalize(dest));
    CFRelease(dest); CGImageRelease(image); CGContextRelease(ctx);
}

static void bars(CGContextRef ctx, CGRect r) {
    const int colors[] = {0xc4c5c1,0xccc31a,0x12bcbb,0x1aba37,0xbb22b2,0xc52724,0x1e25b2,
        0x1829b7,0x161717,0xac1a9d,0x171718,0x19b3b3,0x1b1b1b,0xc1beb8,
        0x143555,0xeeeeeb,0x40165e,0x131413,0x1a1b1b,0x111212,0x1c1c1c};
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx,r.origin.x,r.origin.y);
    CGContextScaleCTM(ctx,r.size.width/7,r.size.height/12);
    CGContextSetShouldAntialias(ctx,NO);
    for (int i=0;i<21;i++) {
        int col=colors[i], n=i/7;
        CGContextSetRGBFillColor(ctx,(col>>16)/255.,((col>>8)&255)/255.,(col&255)/255.,1);
        CGContextFillRect(ctx,CGRectMake(i%7,n==0?0:n==1?8:9,1,n==0?8:n==1?1:3));
    }
    CGContextRestoreGState(ctx);
}

static void draw(CGSize size, LVPhase phase, BOOL wide, NSString *file) {
    CGContextRef ctx=canvas(size,2);
    LVLayout l=LVArrange(size,wide,NO);
    NSString *mode=phase == LVNoSignal ? nil : @"MJPEG  720×480  30 fps";
    LVDrawPanel(ctx, (CGRect){CGPointZero,size},l,mode,wide);
    if (mode) bars(ctx,l.picture);
    else LVDrawCamera(ctx,CGRectInset(l.picture,118,92),YES);
    LVReading reading = {.phase=phase, .sound=LVUSB, .input=LVSignal};
    if (phase==LVStandby) {
        reading.left=.69;
        reading.right=.45;
    }
    if (phase==LVRecording) {
        reading.seconds=1062;
        reading.left=.76;
        reading.right=.58;
        reading.delayMS=40;
    }
    LVDrawCounter(ctx,l.counter,reading);
    for (int k=0;k<LVKeyCount;k++) {
        BOOL disabled = phase==LVRecording ? (k>LVStill && k!=LVInfo) :
            (phase==LVNoSignal && (k==LVRecord || k==LVStill));
        LVDrawKey(ctx,l.keys[k],LVKeyName(k,phase),k,NO,disabled);
    }
    save(ctx,file);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        assert([LVInputLabel(LVUSB,LVQuiet) isEqual:@"USB QUIET"]);
        assert([LVInputLabel(LVUSB,LVMissing) isEqual:@"NO INPUT"]);
        assert([LVInputLabel(LVUSB,LVSignal) isEqual:@"USB IN"]);
        assert([LVInputLabel(LVMicrophone,LVSignal) isEqual:@"MIC"]);
        assert([LVInputLabel(LVVideoOnly,LVOffline) isEqual:@"MUTE"]);
        CGSize sizes[]={{320,568},{375,667},{414,736},{375,647},{375,603},{390,763}};
        for (int i=0;i<6;i++) for (int j=0;j<4;j++) {
            check(sizes[i],j&1,j&2);
            check(CGSizeMake(sizes[i].height,sizes[i].width),j&1,j&2);
        }
        draw(CGSizeMake(375,667),LVStandby,NO,@".build/portrait.png");
        draw(CGSizeMake(667,375),LVRecording,NO,@".build/landscape.png");
        draw(CGSizeMake(375,667),LVRecording,YES,@".build/record.png");
        if (argc>1 && !strcmp(argv[1],"--icons")) {
            for (int i=2;i<=3;i++) {
                CGContextRef c=canvas(CGSizeMake(60,60),i);
                LVDrawIcon(c,60);
                save(c,[NSString stringWithFormat:@"app/Icon60@%dx.png",i]);
            }
        }
        puts("OK   48 layouts, aspect ratios and 44-point controls");
    }
}
