// Run the actual recorder state machine on macOS with only the iOS input devices replaced.
#import "Signal.h"
#import "Recorder.h"
#import <AVFoundation/AVFoundation.h>
#include <sys/stat.h>
#include <stdatomic.h>

static BOOL allowed, busy, active, noUSB, diskLow, recordOnly;
static NSString *route, *listeningRoute;
static int permissions, activations, starts;
static atomic_ulong played;
static __weak id<AVCaptureAudioDataOutputSampleBufferDelegate> sink;
static dispatch_queue_t soundQueue;
static dispatch_semaphore_t inputStarted;

@interface TestDevice : NSObject
@property NSString *portType;
@property BOOL usesApplicationAudioSession, automaticallyConfiguresApplicationAudioSession;
@property BOOL muted, delaysRateChangeUntilHasSufficientMediaData, duplex;
@property float rate, volume;
@property CMTime currentTime;
@end
@implementation TestDevice
+ (instancetype)sharedInstance { static TestDevice *a; return a ?: (a=[self new]); }
+ (instancetype)port:(NSString *)name { TestDevice *d = [self new]; d.portType=name; return d; }
- (NSArray *)availableInputs { return noUSB || (recordOnly && _duplex) ? @[[TestDevice port:@"mic"]] :
    @[[TestDevice port:@"mic"],[TestDevice port:@"usb"]]; }
- (instancetype)currentRoute { return self; }
- (NSArray<TestDevice *> *)inputs { return @[[TestDevice port:route]]; }
- (NSArray<TestDevice *> *)outputs { return @[[TestDevice port:listeningRoute ?: @"speaker"]]; }
- (NSTimeInterval)outputLatency { return .005; }
- (NSTimeInterval)IOBufferDuration { return .02; }
- (void)addRenderer:(id)renderer {}
- (BOOL)readyForMoreMediaData { return YES; }
- (int)status { return 0; }
- (NSError *)error { return nil; }
- (void)enqueueSampleBuffer:(CMSampleBufferRef)sample { assert(!_muted && _volume>0); ++played; }
- (void)setRate:(float)rate time:(CMTime)time atHostTime:(CMTime)host { _rate=rate; _currentTime=time; }
- (void)flush {}
- (NSString *)UID { return _portType; }
- (NSString *)portName { return _portType; }
- (NSInteger)maximumInputNumberOfChannels { return 2; }
- (void)requestRecordPermission:(void (^)(BOOL))block { permissions++; block(allowed); }
- (BOOL)setCategory:(id)c mode:(id)m options:(int)o error:(NSError **)e { _duplex=[c isEqual:@"duplex"]; return YES; }
- (BOOL)setActive:(BOOL)b error:(NSError **)e { activations++; active=b; return YES; }
- (BOOL)setActive:(BOOL)b withOptions:(int)o error:(NSError **)e { active=b; return YES; }
- (BOOL)setPreferredInput:(TestDevice *)device error:(NSError **)e { route=device.portType; return YES; }
- (BOOL)setPreferredInputNumberOfChannels:(int)n error:(NSError **)e { return YES; }
+ (instancetype)defaultDeviceWithMediaType:(id)t { return [self new]; }
+ (instancetype)deviceInputWithDevice:(TestDevice *)device error:(NSError **)e { return device; }
- (BOOL)canAddInput:(id)i { return !busy; }
- (BOOL)canAddOutput:(id)o { return YES; }
- (void)addInput:(id)i {}
- (void)addOutput:(id)o {}
- (void)setSampleBufferDelegate:(id)d queue:(dispatch_queue_t)queue { if (queue) soundQueue=queue; sink=d; }
- (void)startRunning { starts++; dispatch_semaphore_signal(inputStarted); }
- (void)stopRunning {}
- (NSArray *)audioChannels { return @[]; }
- (BOOL)running { return YES; }
- (CMClockRef)synchronizationClock { return CMClockGetHostTimeClock(); }
- (CMClockRef)masterClock { return CMClockGetHostTimeClock(); }
@end

#define AVAudioSession TestDevice
#define AVAudioSessionPortDescription TestDevice
#define AVAudioSessionCategoryRecord @"record"
#define AVAudioSessionCategoryPlayAndRecord @"duplex"
#define AVAudioSessionCategoryOptionAllowBluetoothA2DP 32
#define AVAudioSessionPortHeadphones @"headphones"
#define AVAudioSessionPortBluetoothA2DP @"a2dp"
#define AVAudioSessionPortBluetoothHFP @"hfp"
#define AVAudioSessionPortBluetoothLE @"ble"
#define AVSampleBufferRenderSynchronizer TestDevice
#define AVSampleBufferAudioRenderer TestDevice
#define AVAudioSessionModeMeasurement @"measurement"
#define AVAudioSessionPortUSBAudio @"usb"
#define AVAudioSessionPortBuiltInMic @"mic"
#define AVAudioSessionInterruptionNotification @"pause"
#define AVAudioSessionRouteChangeNotification @"route"
#define AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation 1
#define AVCaptureDevice TestDevice
#define AVCaptureDeviceInput TestDevice
#define AVCaptureSession TestDevice
#define AVCaptureAudioDataOutput TestDevice
#import "../app/Recorder.m"

@interface TestRecorder : LVRecorder
@end
static NSURL *home, *expectedDirectory;
@implementation TestRecorder
+ (NSArray<NSURL *> *)clipDirectories {
    return @[[home URLByAppendingPathComponent:@"Documents/LiveView Clips" isDirectory:YES],
             [home URLByAppendingPathComponent:@"Library/Application Support/LiveView Clips" isDirectory:YES]];
}
- (BOOL)lowSpace { return diskLow; }
@end

static void feed(LVSound mode, int index, int mutedChannel, CMTime clock) {
    dispatch_sync(soundQueue, ^{
        assert([route isEqual:mode==LVUSB ? @"usb":@"mic"]);
        CMSampleBufferRef s=tone(index,48000,mode==LVUSB?2:1);
        if (mutedChannel>=0) {
            CMBlockBufferRef block=CMSampleBufferGetDataBuffer(s);
            char *raw=NULL;
            assert(!CMBlockBufferGetDataPointer(block,0,NULL,NULL,&raw));
            for (int i=0;i<1600;i++) ((int16_t *)raw)[i*2+mutedChannel]=0;
        }
        CMSampleTimingInfo timing={CMTimeMake(1,48000),clock,kCMTimeInvalid};
        CMSampleBufferRef retimed=NULL;
        assert(!CMSampleBufferCreateCopyWithNewTiming(NULL,s,1,&timing,&retimed));
        [sink captureOutput:(id)TestDevice.sharedInstance didOutputSampleBuffer:retimed fromConnection:(id)TestDevice.sharedInstance];
        CFRelease(retimed); CFRelease(s);
    });
}

static void waitForInput(void) {
    assert(!dispatch_semaphore_wait(inputStarted,dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC)));
    assert(sink);
}

static void checkFloatPCM(void) {
    float data[8] = {0,0,.5f,-.5f,0,0,.125f,-.125f};
    AudioStreamBasicDescription fmt = {.mSampleRate=44100,.mFormatID=kAudioFormatLinearPCM,
        .mFormatFlags=kAudioFormatFlagIsFloat|kAudioFormatFlagIsPacked|kAudioFormatFlagIsNonInterleaved,
        .mBitsPerChannel=32,.mFramesPerPacket=1,.mChannelsPerFrame=2,.mBytesPerPacket=4,.mBytesPerFrame=4};
    CMAudioFormatDescriptionRef desc;
    assert(!CMAudioFormatDescriptionCreate(NULL,&fmt,0,NULL,0,NULL,NULL,&desc));
    CMBlockBufferRef block;
    assert(!CMBlockBufferCreateWithMemoryBlock(NULL,data,sizeof(data),kCFAllocatorNull,NULL,0,sizeof(data),0,&block));
    CMSampleBufferRef sample;
    assert(!CMAudioSampleBufferCreateReadyWithPacketDescriptions(NULL,block,desc,4,kCMTimeZero,NULL,&sample));
    float peaks[2]={0};
    assert(inputPeaks(sample,&fmt,peaks));
    assert(fabsf(peaks[0]-.8885f)<.001f && fabsf(peaks[1]-.6655f)<.001f);
    CFRelease(sample); CFRelease(block); CFRelease(desc);
    puts("OK   Planar Float32 audio, separate channel peaks at -6 and -18 dBFS");
}

static void checkPreview(void) {
    TestRecorder *rec=[TestRecorder new];
    __block BOOL done=NO;
    [rec monitor:LVUSB completion:^(NSURL *file,NSString *notice) {
        assert(!file && !notice && !active && !sink);
        done=YES;
    }];
    waitForInput();
    feed(LVUSB,0,-1,kCMTimeZero);
    assert(rec.levels.updated>0 && !rec.levels.left && !rec.levels.right);
    feed(LVUSB,15,1,kCMTimeZero);
    assert(rec.levels.left>.9 && !rec.levels.right);
    feed(LVUSB,0,-1,kCMTimeZero);
    assert(rec.levels.left>.8);
    usleep(1100000);
    feed(LVUSB,15,0,kCMTimeZero);
    assert(!rec.levels.left && rec.levels.right>.9);
    assert(!rec.started && !rec.accepting && [rec.inputName containsString:@"2 ch · 48000 Hz"]);
    assert(![NSFileManager.defaultManager fileExistsAtPath:home.path]);
    [rec stop:nil];
    NSDate *timeout=[NSDate dateWithTimeIntervalSinceNow:3];
    while (!done && timeout.timeIntervalSinceNow>0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    assert(done);
    puts("OK   Standby meters, real PCM silence, left only, right only, decay, no file or directory");
}

static void checkMonitoringSafety(void) {
    for (int i=0;i<3;i++) {
        TestRecorder *rec=[TestRecorder new];
        __block BOOL done=NO;
        LVSound source=i==1 ? LVMicrophone : LVUSB;
        recordOnly=i==0;
        listeningRoute=i==2 ? @"a2dp" : @"speaker";
        assert(LVRecorder.canConfirmHeadphones==(i==2));
        [rec monitor:source completion:^(NSURL *file,NSString *notice) {
            assert(!notice && !file && !active && !sink);
            done=YES;
        }];
        waitForInput();
        [rec listen:i==2 ? LVHeadphones : LVAlways];
        feed(source,15,-1,CMClockGetTime(CMClockGetHostTimeClock()));
        assert(rec.levels.left>.9 && !played && isnan(rec.monitorLead));
        assert([rec.listenStatus containsString:recordOnly ? @"unavailable" : @"Waiting"]);
        assert(TestDevice.sharedInstance.duplex==!recordOnly);
        [rec stop:nil];
        NSDate *limit=[NSDate dateWithTimeIntervalSinceNow:3];
        while (!done && limit.timeIntervalSinceNow>0)
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
        assert(done);
    }
    listeningRoute=nil;
    puts("OK   USB record-only fallback, no mic through speaker or unconfirmed Bluetooth monitor, VU stays live");
}

static void checkContinuousInput(void) {
    TestRecorder *rec=[TestRecorder new];
    __weak TestRecorder *session=rec;
    __block int completed=0;
    [rec monitor:LVUSB completion:^(NSURL *file,NSString *notice) {
        TestRecorder *rec=session;
        assert(!notice && NSThread.isMainThread);
        if (completed<2) {
            assert(file && active && sink==rec && !rec.closed && !rec.finishing && !rec.started);
            assert(rec.take.frames==8 && rec.take.channels==2 && !rec.take.audioDrops);
            assert(!rec.take.queueDrops && !rec.take.timestampDrops && isnan(rec.take.avTrend));
            assert(rec.take.startedAt>0 && rec.take.stoppedAt>rec.take.startedAt);
            assert(rec.take.stoppedAt<=NSDate.timeIntervalSinceReferenceDate);
            assert([file.lastPathComponent hasPrefix:@"AViOS "]);
            assert([[TestRecorder.clips valueForKey:@"path"] containsObject:file.path]);
            assert([NSFileManager.defaultManager removeItemAtURL:file error:nil]);
        } else assert(!file && rec.closed && !active && !sink);
        completed++;
    }];
    waitForInput();
    int startCount=starts, activationCount=activations;
    [rec listen:LVHeadphones];
    feed(LVUSB,15,1,CMClockGetTime(CMClockGetHostTimeClock()));
    assert(!played && rec.levels.left>.9 && !rec.levels.right);
    assert([rec.listenStatus containsString:@"Waiting"]);
    listeningRoute=@"headphones";
    [NSNotificationCenter.defaultCenter postNotificationName:@"route" object:TestDevice.sharedInstance];
    CGImageRef pic=picture(YES);
    for (int take=0;take<2;take++) {
        NSUInteger before=played;
        [rec listen:LVHeadphones];
        feed(LVUSB,15,-1,CMClockGetTime(CMClockGetHostTimeClock()));
        for (int i=0;i<100 && played==before;i++) usleep(1000);
        assert(played==before+1 && rec.levels.right>.9);
        [rec recordWide:NO delayMS:take ? 7 : -13];
        for (int i=0;i<8;i++) {
            if (i==2) [rec listen:LVListenOff];
            if (i==4) [rec listen:LVAlways];
            CMTime clock=CMClockGetTime(CMClockGetHostTimeClock());
            feed(LVUSB,15,-1,clock);
            [rec receive:pic at:clock];
            usleep(33333);
        }
        assert(played==before+7 && rec.started);
        [rec finishTake:nil]; [rec finishTake:nil];
        NSTimeInterval last=rec.levels.updated;
        feed(LVUSB,15,0,CMClockGetTime(CMClockGetHostTimeClock()));
        assert(rec.levels.updated>last && rec.levels.right>.9 && active);
        NSDate *timeout=[NSDate dateWithTimeIntervalSinceNow:5];
        while (completed<=take && timeout.timeIntervalSinceNow>0)
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
        assert(completed==take+1 && starts==startCount && activations==activationCount);
    }
    CGImageRelease(pic);
    listeningRoute=nil;
    [NSNotificationCenter.defaultCenter postNotificationName:@"route" object:TestDevice.sharedInstance];
    [rec listen:LVHeadphones];
    feed(LVUSB,15,-1,CMClockGetTime(CMClockGetHostTimeClock()));
    assert([rec.listenStatus containsString:@"Waiting"]);
    [rec stop:nil];
    NSDate *timeout=[NSDate dateWithTimeIntervalSinceNow:5];
    while (completed<3 && timeout.timeIntervalSinceNow>0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
    assert(completed==3);
    puts("OK   One USB session through two takes, continuous VU through save, output routing, live monitor toggles");
}

static void checkBurst(void) {
    TestRecorder *rec=[TestRecorder new];
    __block BOOL done=NO;
    [rec monitor:LVUSB completion:^(NSURL *file,NSString *notice) {
        assert(file && !notice);
        assert([NSFileManager.defaultManager removeItemAtURL:file error:nil]);
        done=YES;
    }];
    waitForInput();
    [rec recordWide:NO delayMS:0];
    CMTime start=CMClockGetTime(CMClockGetHostTimeClock());
    feed(LVUSB,15,-1,start);
    CGImageRef pic=picture(YES);
    // Two pairs of fields arrive while the writer is occupied, then one excess picture.
    dispatch_sync(soundQueue, ^{
        for (int i=0;i<5;i++) [rec receive:pic at:CMTimeAdd(start,CMTimeMake(i,50))];
    });
    dispatch_sync(soundQueue, ^{});
    printf("Burst: %lu saved, %lu skipped\n",(unsigned long)rec.take.frames,(unsigned long)rec.take.drops);
    assert(rec.take.frames==4 && rec.take.drops==1 && rec.take.queueDrops==1);
    [rec receive:pic at:CMTimeAdd(start,CMTimeMake(5,50))];
    CGImageRelease(pic);
    [rec stop:nil];
    NSDate *timeout=[NSDate dateWithTimeIntervalSinceNow:5];
    while (!done && timeout.timeIntervalSinceNow>0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
    assert(done && rec.take.frames==5 && fabs(rec.elapsed-.1)<.0001);
    assert(fabs(rec.take.longestInterval-.04)<.0001 && rec.take.longestAt==rec.elapsed);
    puts("OK   Bounded writer burst, overflow and preserved frame timestamps");
}

static void runCase(LVSound mode, NSString *expected, BOOL shouldRecord) {
    TestRecorder *rec=[TestRecorder new];
    __block BOOL done=NO;
    int count=permissions;
    [rec monitor:mode completion:^(NSURL *file,NSString *notice) {
        assert(!done && !active && !sink && NSThread.isMainThread);
        assert(shouldRecord == !!file);
        if (expected) assert([notice containsString:expected]);
        else assert(!notice);
        if (file) {
            assert([file.URLByDeletingLastPathComponent.path isEqual:expectedDirectory.path]);
            assert([[TestRecorder.clips valueForKey:@"path"] containsObject:file.path]);
            NSData *movie=[NSData dataWithContentsOfURL:file];
            assert(movie.length > 1000);
            if (mode==LVUSB && [file.path containsString:@"Application Support"])
                assert([movie writeToFile:@".build/standby.mov" atomically:YES]);
            assert([NSFileManager.defaultManager removeItemAtURL:file error:nil]);
        }
        done=YES;
    }];
    if (shouldRecord && mode!=LVVideoOnly) {
        waitForInput();
        feed(mode,15,-1,CMClockGetTime(CMClockGetHostTimeClock()));
        assert(rec.levels.left>.9 && rec.levels.right>.9 && !rec.accepting);
    }
    [rec recordWide:NO delayMS:0];
    assert(permissions == count + (mode != LVVideoOnly));
    if (shouldRecord) {
        CGImageRef image = picture(YES);
        for (int i=0;i<1000 && !(mode==LVVideoOnly ? rec.accepting : sink!=nil);i++) usleep(1000);
        assert(mode==LVVideoOnly ? rec.accepting : sink!=nil);
        for (int i=0;i<12;i++) {
            CMTime clock=CMClockGetTime(CMClockGetHostTimeClock());
            if (mode!=LVVideoOnly) feed(mode,i+9,-1,clock);
            [rec receive:image at:clock];
            usleep(33333);
        }
        CGImageRelease(image);
        assert(rec.started && rec.elapsed > 0.2);
        if (mode==LVUSB) {
            dispatch_sync(soundQueue, ^{ route=@"mic"; });
            [NSNotificationCenter.defaultCenter postNotificationName:@"route" object:TestDevice.sharedInstance];
        } else if (mode==LVMicrophone) {
            [NSNotificationCenter.defaultCenter postNotificationName:@"pause" object:TestDevice.sharedInstance];
        } else {
            [rec stop:nil]; [rec stop:nil];
        }
    }
    NSDate *timeout=[NSDate dateWithTimeIntervalSinceNow:8];
    while (!done && timeout.timeIntervalSinceNow>0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    assert(done);
}

static void checkStorage(void) {
    NSFileManager *fm=NSFileManager.defaultManager;
    NSURL *clips=TestRecorder.clipDirectories.firstObject;
    NSURL *docs=clips.URLByDeletingLastPathComponent;
    NSURL *backup=TestRecorder.clipDirectories.lastObject;
    NSString *status;
    assert([fm createDirectoryAtURL:docs withIntermediateDirectories:YES attributes:nil error:nil]);
    // Reproduce the phone's NSCocoaErrorDomain 513 on a read-only Documents directory.
    assert(!chmod(docs.path.fileSystemRepresentation,0555));
    NSError *error;
    assert(![fm createDirectoryAtURL:clips withIntermediateDirectories:YES attributes:nil error:&error]);
    assert(error.code==NSFileWriteNoPermissionError);
    expectedDirectory=backup;
    assert([[TestRecorder writableClipsDirectory:&status].path isEqual:backup.path]);
    assert([status containsString:@"Application Support · Ready"]);
    runCase(LVUSB,@"disconnected",YES);
    assert(![fm contentsOfDirectoryAtPath:backup.path error:nil].count);
    assert(!chmod(docs.path.fileSystemRepresentation,0700));
    assert([[TestRecorder writableClipsDirectory:&status].path isEqual:clips.path]);
    assert([status containsString:@"Documents · Ready"]);
    NSURL *old=[clips URLByAppendingPathComponent:@"LiveView 2026-01-01.mov"];
    NSURL *mid=[clips URLByAppendingPathComponent:@"AViOS 2026-06-01.mov"];
    NSURL *newer=[backup URLByAppendingPathComponent:@"LiveView 2026-12-01.mov"];
    NSData *sentinel=[@"keep me" dataUsingEncoding:NSUTF8StringEncoding];
    assert([sentinel writeToURL:mid atomically:YES]);
    assert([sentinel writeToURL:old atomically:YES] && [sentinel writeToURL:newer atomically:YES]);
    assert([fm createSymbolicLinkAtURL:[clips URLByAppendingPathComponent:@"LiveView link.mov"]
        withDestinationURL:newer error:nil]);
    assert(!chmod(clips.path.fileSystemRepresentation,0555));
    runCase(LVVideoOnly,nil,YES);
    assert(!chmod(backup.path.fileSystemRepresentation,0555));
    assert(![TestRecorder writableClipsDirectory:&status] && [status containsString:@"Documents"]
        && [status containsString:@"Application Support"]);
    runCase(LVVideoOnly,@"Clips storage unavailable",NO);
    assert(!chmod(backup.path.fileSystemRepresentation,0700));
    assert(!chmod(clips.path.fileSystemRepresentation,0700));
    assert(([[TestRecorder.clips valueForKey:@"path"] isEqual:@[newer.path,mid.path,old.path]]));
    assert([sentinel isEqual:[NSData dataWithContentsOfURL:old]]);
    assert([sentinel isEqual:[NSData dataWithContentsOfURL:newer]]);
    expectedDirectory=clips;
    puts("OK   Error 513, fallback USB movie, existing read-only Clips, both denied, merged list, old files preserved");
}

int main(void) {
    @autoreleasepool {
        inputStarted=dispatch_semaphore_create(0);
        home=[[NSURL fileURLWithPath:@".build" isDirectory:YES]
            URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
        runCase(LVUSB,@"microphone access",NO);
        allowed=YES; noUSB=YES;
        runCase(LVUSB,@"No USB audio",NO);
        noUSB=NO; busy=YES;
        runCase(LVUSB,@"Cannot attach",NO);
        busy=NO; diskLow=YES;
        runCase(LVVideoOnly,@"128 MB",NO);
        diskLow=NO;
        assert([NSFileManager.defaultManager removeItemAtURL:home error:nil]);
        checkFloatPCM();
        checkPreview();
        checkMonitoringSafety();
        checkStorage();
        checkContinuousInput();
        checkBurst();
        runCase(LVUSB,@"disconnected",YES);
        runCase(LVMicrophone,@"interrupted",YES);
        runCase(LVVideoOnly,nil,YES);
        assert([NSFileManager.defaultManager removeItemAtURL:home error:nil]);
        puts("OK   Permission, unavailable USB, busy input, low disk, route change, interruption, repeated stop");
    }
}
