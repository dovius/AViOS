#import "Signal.h"

static void record(NSString *name, int seconds, BOOL wide, int rate, int channels, int delay, int pace, CMTime interval) {
    NSURL *url = [NSURL fileURLWithPath:[NSString stringWithFormat:@".build/%@.mov", name]];
    [NSFileManager.defaultManager removeItemAtURL:url error:nil];
    LVMovie *movie = [[LVMovie alloc] initWithURL:url wide:wide channels:channels delayMS:delay];
    CGImageRef dark = picture(NO), light = picture(YES);
    int frame = 0;
    NSUInteger submitted = 0;
    double last = 0, nextFlash = .5;
    CMTime origin = CMTimeMake(712345, 1);
    for (int i=0; i<seconds*30; i++) @autoreleasepool {
        CMTime host = CMTimeAdd(origin,CMTimeMake(i,30));
        // Audio has 30 buffers per second. Take the first picture at or after each pulse.
        CMTime offset = CMTimeMultiply(interval,frame);
        NSString *err = nil;
        if (CMTimeCompare(offset,CMTimeMake(i+1,30)) < 0) {
            ++frame;
            // Missing pictures must leave a gap, preserving the rest of the timeline.
            if (i%30 != 8 && i%30 != 9) {
                last = CMTimeGetSeconds(offset);
                BOOL flash = last >= nextFlash;
                if (flash) nextFlash += 1;
                err = [movie appendImage:flash ? light : dark at:CMTimeAdd(origin,offset)];
                if (err) fprintf(stderr, "Video %d: %s\n",i,err.UTF8String);
                assert(!err);
                ++submitted;
            }
        }
        if (channels) {
            CMSampleBufferRef pcm = tone(i, rate, channels);
            err = [movie appendAudio:pcm at:host];
            CFRelease(pcm);
            if (err) fprintf(stderr, "Audio %d: %s\n",i,err.UTF8String);
            assert(!err);
        }
        usleep(pace);
    }
    CGImageRelease(light); CGImageRelease(dark);
    dispatch_semaphore_t finished = dispatch_semaphore_create(0);
    [movie finish:^(NSString *err) {
        if (err) fprintf(stderr, "Finish: %s\n",err.UTF8String);
        assert(!err);
        dispatch_semaphore_signal(finished);
    }];
    assert(!dispatch_semaphore_wait(finished, dispatch_time(DISPATCH_TIME_NOW, 15*NSEC_PER_SEC)));
    assert(movie.videoFrames == submitted && nextFlash == seconds+.5);
    assert(channels ? movie.audioBuffers > 0 : movie.audioBuffers == 0);
    assert(fabs(movie.elapsed - last) < 0.0001);
    if (!channels) {
        NSData *saved = [NSData dataWithContentsOfURL:url];
        LVMovie *duplicate = [[LVMovie alloc] initWithURL:url wide:NO channels:0 delayMS:0];
        CGImageRef frame = picture(NO);
        assert([[duplicate appendImage:frame at:kCMTimeZero] containsString:@"exists"]);
        CGImageRelease(frame);
        __block BOOL rejected = NO;
        [duplicate finish:^(NSString *error) { rejected = error != nil; }];
        assert(rejected && [saved isEqual:[NSData dataWithContentsOfURL:url]]);
    }
    printf("OK   %s   %lu frames, %lu audio buffers, %+d ms\n",name.UTF8String,
        (unsigned long)movie.videoFrames,(unsigned long)movie.audioBuffers,delay);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        int pace = argc > 1 ? atoi(argv[1]) : 8000;
        int duration = argc > 2 ? atoi(argv[2]) : 7;
        CMTime step = CMTimeMake(1,30);
        record(@"sync", duration, NO, 48000, 2, 0, pace, step);
        record(@"late", 3, YES, 44100, 1, 120, pace, step);
        record(@"early", 3, NO, 48000, 2, -80, pace, step);
        record(@"silent", 1, NO, 0, 0, 0, pace, step);
        record(@"pal", duration, NO, 48000, 2, 20, pace, CMTimeMake(1,25));
        record(@"ntsc", duration, NO, 48000, 2, 0, pace, CMTimeMake(1001,30000));
    }
}
