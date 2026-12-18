#import "Panel.h"
#import "Performance.h"
#import <ImageIO/ImageIO.h>
#include <assert.h>

static void check(CGSize size, BOOL wide, BOOL clean) {
    CGRect bounds = {CGPointZero, size};
    LVLayout lay = LVArrange(size,wide,clean);
    assert(fabs(lay.picture.size.width/lay.picture.size.height-(wide?16.0/9:4.0/3)) < 0.0001);
    assert(CGRectContainsRect(bounds,lay.picture));
    for (int x=-1;x<=11;x++) for (int y=-1;y<=11;y++) {
        CGRect overlay=LVOverlayFrame(lay,CGPointMake(x/10.,y/10.));
        assert(CGRectContainsRect(lay.picture,overlay));
        assert(overlay.size.width>=220 && overlay.size.height==84);
        CGPoint saved=LVOverlayPosition(lay.picture,overlay);
        CGRect restored=LVOverlayFrame(lay,saved);
        assert(fabs(restored.origin.x-overlay.origin.x)<.001 && fabs(restored.origin.y-overlay.origin.y)<.001);
        assert(CGPointEqualToPoint(LVOverlayPosition(lay.picture,CGRectOffset(overlay,-900,900)),CGPointMake(0,1)));
        for (int k=0;k<LVKeyCount;k++) assert(!CGRectIntersectsRect(overlay,lay.keys[k]));
    }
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

static void draw(CGSize size, LVPhase phase, BOOL wide, BOOL meters, NSString *file) {
    CGContextRef ctx=canvas(size,2);
    LVLayout l=LVArrange(size,wide,NO);
    NSString *mode=phase == LVNoSignal ? nil : @"MJPEG  720×480  29.97 fps";
    LVDrawPanel(ctx, (CGRect){CGPointZero,size},l,mode,wide);
    if (mode) bars(ctx,l.picture);
    else LVDrawCamera(ctx,CGRectInset(l.picture,118,92),YES);
    LVReading reading = {.phase=phase, .sound=LVUSB, .input=mode?LVSignal:LVOffline,
        .fps=mode?29.97:0,.drops=phase==LVRecording?2:0,.showMeters=meters,
        .battery=meters?18:76,.lowPower=LVStyle==LVTiger,.charging=LVStyle==LVLeopard,
        .freeBytes=8900000000,.remaining=mode?13812:-1};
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
        BOOL disabled = phase==LVRecording ? (k>LVStill && k<LVAudio) :
            (phase==LVNoSignal && (k==LVRecord || k==LVStill));
        LVDrawKey(ctx,l.keys[k],LVKeyName(k,phase),k,NO,disabled);
    }
    if ([file containsString:@"geek"]) {
        LVSample sample={.take={.frames=31826,.duration=reading.seconds,.drops=1,.channels=2,.avTrend=.002},
            .sound=LVUSB,.load={42,83,52},.loss={1,0,5},.thermal=NSProcessInfoThermalStateFair};
        LVRates rates={.inputFPS=reading.fps,.displayFPS=29,.recordingFPS=reading.fps};
        LVDrawOverlay(ctx,LVOverlayFrame(l,l.landscape?CGPointZero:CGPointMake(1,1)),LVOverlayLines(sample,rates));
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
        assert([LVParseDelay(@" −37 ") isEqual:@(-37)] && [LVParseDelay(@"+500") isEqual:@500]);
        assert([LVParseDelay(@"-500") isEqual:@(-500)] && [LVParseDelay(@"0") isEqual:@0]);
        for (NSString *s in @[@"",@"--1",@"-501",@"501",@"37ms",@"1.5",@"x",@"6 7",@"99999999999999999999"])
            assert(!LVParseDelay(s));
        assert(LVArrange(CGSizeMake(667,375),NO,NO).compact);
        assert(!LVArrange(CGSizeMake(736,414),NO,NO).compact);
        assert(LVArrange(CGSizeMake(736,360),NO,NO).compact);
        assert(!LVArrange(CGSizeMake(375,667),NO,NO).compact);
        assert([LVCapacity((LVReading){.freeBytes=1500000000,.remaining=3670}) containsString:@"1h01"]);
        CGSize sizes[]={{320,568},{375,667},{414,736},{375,647},{375,603},{390,763}};
        for (int i=0;i<6;i++) for (int j=0;j<4;j++) {
            check(sizes[i],j&1,j&2);
            check(CGSizeMake(sizes[i].height,sizes[i].width),j&1,j&2);
        }
        draw(CGSizeMake(375,667),LVStandby,NO,NO,@".build/portrait.png");
        draw(CGSizeMake(667,375),LVRecording,NO,NO,@".build/landscape.png");
        draw(CGSizeMake(667,375),LVRecording,NO,NO,@".build/geek.png");
        draw(CGSizeMake(320,568),LVRecording,YES,NO,@".build/geek-small.png");
        draw(CGSizeMake(667,375),LVRecording,NO,YES,@".build/levels.png");
        draw(CGSizeMake(375,667),LVRecording,YES,NO,@".build/record.png");
        LVStyle=LVTiger;
        draw(CGSizeMake(736,414),LVStandby,NO,NO,@".build/tiger.png");
        draw(CGSizeMake(320,568),LVStandby,NO,NO,@".build/small.png");
        LVStyle=LVLeopard;
        draw(CGSizeMake(736,414),LVRecording,NO,NO,@".build/leopard.png");
        draw(CGSizeMake(568,320),LVStandby,NO,YES,@".build/narrow.png");
        draw(CGSizeMake(414,736),LVRecording,YES,NO,@".build/large.png");
        puts("OK   48 layouts, aspect ratios, 44-point controls and 8112 overlay positions clear of Stop");
    }
}
