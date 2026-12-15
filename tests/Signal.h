#import "Movie.h"
#include <assert.h>
#include <unistd.h>

static CGImageRef picture(BOOL flash) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, 720, 480, 8, 0, space, (CGBitmapInfo)kCGImageAlphaNoneSkipLast);
    CGColorSpaceRelease(space);
    CGContextSetGrayFillColor(ctx, flash ? 1 : 0, 1);
    CGContextFillRect(ctx, CGRectMake(0, 0, 720, 480));
    CGContextSetRGBFillColor(ctx, 1, 0, 0, 1);
    CGContextFillRect(ctx, CGRectMake(0, 400, 80, 80));
    CGImageRef shot = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return shot;
}

static CMSampleBufferRef tone(int frame, int rate, int channels) {
    int samples = rate/30, bytes = samples * channels * 2;
    AudioStreamBasicDescription fmt = {.mSampleRate=rate, .mFormatID=kAudioFormatLinearPCM,
        .mFormatFlags=kAudioFormatFlagIsSignedInteger|kAudioFormatFlagIsPacked,
        .mBitsPerChannel=16, .mFramesPerPacket=1, .mChannelsPerFrame=channels,
        .mBytesPerPacket=2*channels, .mBytesPerFrame=2*channels};
    CMAudioFormatDescriptionRef desc;
    assert(!CMAudioFormatDescriptionCreate(NULL, &fmt, 0, NULL, 0, NULL, NULL, &desc));
    int16_t *pcm = calloc(1, bytes);
    if (frame % 30 == 15) {
        for (int n=0; n<samples; n++)
            for (int c=0; c<channels; c++)
                pcm[n*channels+c] = 22000 * sin(2 * M_PI * (800+400*c) * n/rate);
    }
    CMBlockBufferRef block;
    assert(!CMBlockBufferCreateWithMemoryBlock(NULL, pcm, bytes, kCFAllocatorMalloc, NULL,
        0, bytes, 0, &block));
    CMSampleBufferRef result;
    assert(!CMAudioSampleBufferCreateReadyWithPacketDescriptions(NULL, block, desc, samples,
        CMTimeMake(frame, 30), NULL, &result));
    CFRelease(desc); CFRelease(block);
    return result;
}

