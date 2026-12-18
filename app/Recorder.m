#import "Recorder.h"
#import <AVFAudio/AVAudioSession.h>
#import <AVFoundation/AVCaptureSession.h>
#import <AVFoundation/AVCaptureDevice.h>
#import <AVFoundation/AVCaptureInput.h>
#import <AVFoundation/AVCaptureAudioDataOutput.h>
#import <AVFoundation/AVMediaFormat.h>
#import <AVFoundation/AVSampleBufferAudioRenderer.h>
#import <AVFoundation/AVSampleBufferRenderSynchronizer.h>
#include <stdatomic.h>

// Read the actual PCM. Some capture routes supply samples but no channel meter values.
static BOOL inputPeaks(CMSampleBufferRef sample, const AudioStreamBasicDescription *format, float peaks[2]) {
    UInt32 flags = format->mFormatFlags, channels = format->mChannelsPerFrame;
    BOOL planar = (flags & kAudioFormatFlagIsNonInterleaved) != 0;
    BOOL floating = (flags & kAudioFormatFlagIsFloat) != 0;
    UInt32 stride = format->mBytesPerFrame, bits = format->mBitsPerChannel;
    if (format->mFormatID != kAudioFormatLinearPCM || !channels || channels>2 ||
        !stride || (flags & kAudioFormatFlagIsBigEndian) || (!planar && stride%channels)) return NO;
    UInt32 bytes = planar ? stride : stride/channels;
    if (!bits || bytes>4 || bits>bytes*8 ||
        (floating ? bits!=32 : !(flags & kAudioFormatFlagIsSignedInteger))) return NO;
    if (flags & kAudioFormatFlagIsAlignedHigh) bits = bytes*8;
    CMBlockBufferRef block = NULL;
    struct { UInt32 count; AudioBuffer buffers[2]; } list = {0};
    // Core Media can require the exact list size, including a single interleaved buffer.
    size_t size = 0;
    if (CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(sample,&size,NULL,0,NULL,NULL,0,NULL)
        || size < sizeof(AudioBufferList) || size > sizeof(list)) return NO;
    if (CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(sample,NULL,(AudioBufferList *)&list,
        size,NULL,NULL,0,&block)) return NO;
    CMItemCount frames = CMSampleBufferGetNumSamples(sample);
    BOOL valid = frames>0 && list.count == (planar ? channels : 1);
    for (UInt32 ch=0;valid && ch<channels;ch++) {
        AudioBuffer b = list.buffers[planar ? ch : 0];
        valid = b.mData && b.mNumberChannels == (planar ? 1 : channels) && frames<=b.mDataByteSize/stride;
        if (!valid) break;
        const uint8_t *p = (const uint8_t *)b.mData + (planar ? 0 : ch*bytes);
        float peak = 0;
        for (CMItemCount i=0;i<frames;i++) {
            float value;
            if (floating) memcpy(&value,p+i*stride,4);
            else {
                uint32_t raw = 0;
                memcpy(&raw,p+i*stride,bytes);
                value = (int32_t)(raw<<(32-bits)) / 2147483648.f;
            }
            if (isfinite(value)) peak = fmaxf(peak,fabsf(value));
        }
        peaks[ch] = peak > 0 ? fminf(1,fmaxf(0,1+20*log10f(peak)/54)) : 0;
    }
    if (block) CFRelease(block);
    if (channels==1) peaks[1]=peaks[0];
    return valid;
}

@interface LVRecorder () <AVCaptureAudioDataOutputSampleBufferDelegate>
@property (atomic) BOOL started, finishing, usesMJPEG, accepting, closed;
@property (atomic) LVLevels levels;
@property (atomic) LVTake take;
@property (atomic, strong) NSURL *fileURL;
@property (atomic) NSTimeInterval elapsed;
@property (atomic) NSTimeInterval monitorLead;
@property (atomic, copy) NSString *inputName, *listenStatus;
@property (atomic, strong) AVSampleBufferAudioRenderer *renderer;
@end

NSString *LVClipStamp(NSURL *url) {
    NSString *name=url.lastPathComponent.stringByDeletingPathExtension;
    for (NSString *prefix in @[@"LiveView ",@"AViOS "])
        if ([name hasPrefix:prefix]) return [name substringFromIndex:prefix.length];
    return nil;
}

@implementation LVRecorder {
    dispatch_queue_t _queue;
    dispatch_semaphore_t _slots;
    LVSound _source;
    BOOL _active, _wide, _inputReady, _recordRequested;
    NSInteger _delay;
    atomic_ulong _skipped;
    CMTime _recordFrom;
    LVTake _stats;
    NSString *_portUID;
    AVCaptureSession *_capture;
    AVCaptureAudioDataOutput *_output;
    LVListening _listening;
    BOOL _duplex;
    NSString *_listenToUID;
    dispatch_queue_t _playback;
    dispatch_semaphore_t _playSlots;
    AVSampleBufferRenderSynchronizer *_timeline;
    LVMovie *_movie;
    NSTimeInterval _lastSpaceCheck, _lastAudioStamp;
    void (^_completion)(NSURL *, NSString *);
}

+ (NSArray<NSURL *> *)clipDirectories {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSMutableArray *folders = [NSMutableArray array];
    for (NSNumber *kind in @[@(NSDocumentDirectory), @(NSApplicationSupportDirectory)]) {
        NSURL *base = [fm URLsForDirectory:kind.unsignedIntegerValue inDomains:NSUserDomainMask].firstObject;
        if (base) [folders addObject:[base URLByAppendingPathComponent:@"LiveView Clips" isDirectory:YES]];
    }
    return folders;
}

+ (NSURL *)writableClipsDirectory:(NSString **)status {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSMutableArray *errors = [NSMutableArray array];
    for (NSURL *folder in self.clipDirectories) {
        NSString *name = folder.URLByDeletingLastPathComponent.lastPathComponent;
        NSError *error = nil;
        // Creating an existing directory can succeed even when new movies are denied.
        NSURL *probe = [folder URLByAppendingPathComponent:[@"." stringByAppendingString:NSUUID.UUID.UUIDString]];
        if ([fm createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:&error]
            && [self isClipFolder:folder] && [fm isReadableFileAtPath:folder.path]
            && [[NSData dataWithBytes:"x" length:1] writeToURL:probe options:NSDataWritingWithoutOverwriting error:&error]
            && [fm removeItemAtURL:probe error:&error]) {
            *status = [NSString stringWithFormat:@"Clips · %@ · Ready",name];
            return folder;
        }
        [errors addObject:[NSString stringWithFormat:@"%@ · %@",name,
            error ? [NSString stringWithFormat:@"%@ %ld",error.domain,(long)error.code] : @"Unavailable"]];
    }
    *status = [@"Clips storage unavailable.\n" stringByAppendingString:[errors componentsJoinedByString:@"\n"]];
    return nil;
}

+ (BOOL)isClipFolder:(NSURL *)folder {
    NSDictionary *flags = [folder resourceValuesForKeys:@[NSURLIsDirectoryKey,NSURLIsSymbolicLinkKey] error:nil];
    return [flags[NSURLIsDirectoryKey] boolValue] && ![flags[NSURLIsSymbolicLinkKey] boolValue];
}

+ (NSArray<NSURL *> *)clips {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSMutableArray *clips = [NSMutableArray array];
    NSArray *keys = @[NSURLFileSizeKey,NSURLIsRegularFileKey,NSURLIsSymbolicLinkKey];
    for (NSURL *folder in self.clipDirectories) {
        if (![self isClipFolder:folder]) continue;
        NSArray *files = [fm contentsOfDirectoryAtURL:folder includingPropertiesForKeys:keys
            options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
        for (NSURL *url in files) {
            if (![url.pathExtension isEqual:@"mov"] || !LVClipStamp(url).length) continue;
            NSDictionary *flags = [url resourceValuesForKeys:keys error:nil];
            if ([flags[NSURLIsRegularFileKey] boolValue] && ![flags[NSURLIsSymbolicLinkKey] boolValue])
                [clips addObject:url];
        }
    }
    return [clips sortedArrayUsingComparator:^NSComparisonResult(NSURL *a, NSURL *b) {
        return [LVClipStamp(b) compare:LVClipStamp(a)];
    }];
}

int64_t LVFreeBytes(NSString *path) {
    NSDictionary *attributes = [NSFileManager.defaultManager attributesOfFileSystemForPath:path error:nil];
    NSNumber *free = attributes[NSFileSystemFreeSize];
    return free ? free.longLongValue : -1;
}

- (BOOL)lowSpace {
    int64_t bytes=LVFreeBytes(self.fileURL.URLByDeletingLastPathComponent.path);
    return bytes>=0 && bytes<LVReserve;
}

- (void)monitor:(LVSound)source completion:(void (^)(NSURL *, NSString *))completion {
    // Audio session ownership is process-wide. Always close the old route before opening another.
    static dispatch_queue_t sessionQueue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sessionQueue = dispatch_queue_create("lt.gytukas.liveviewusb.record", DISPATCH_QUEUE_SERIAL);
    });
    _queue = sessionQueue;
    // Two USB frames can arrive as two pairs of fields during a brief writer stall.
    _slots = dispatch_semaphore_create(4);
    _completion = [completion copy];
    _source = source;
    self.monitorLead = NAN;
    void (^ready)(BOOL) = ^(BOOL allowed) {
        dispatch_async(self->_queue, ^{
            if (self.closed) return;
            if (!allowed) {
                [self stop:@"Allow microphone access in Settings for USB or microphone sound, or select Video Only in Audio."];
                return;
            }
            if (source == LVVideoOnly) self.inputName = @"Video only";
            else {
                NSString *failure = [self startAudio];
                if (failure) { [self stop:failure]; return; }
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,4*NSEC_PER_SEC),self->_queue,^{
                    if (!self.closed && !self.levels.updated)
                        [self stop:@"No audio samples on the selected input. Check Audio and reconnect the grabber."];
                });
            }
            self->_inputReady = YES;
            if (self->_recordRequested) [self prepare];
        });
    };
    if (source == LVVideoOnly) ready(YES);
    else [AVAudioSession.sharedInstance requestRecordPermission:ready];
}

- (void)recordWide:(BOOL)wide delayMS:(NSInteger)delay {
    CMTime now = CMClockGetTime(CMClockGetHostTimeClock());
    dispatch_async(_queue, ^{
        if (self.closed || self.finishing || self->_recordRequested) return;
        self->_recordFrom = now;
        self->_lastAudioStamp = NSProcessInfo.processInfo.systemUptime;
        self->_skipped = 0;
        self->_stats = (LVTake){.channels=self->_stats.channels,.sampleRate=self->_stats.sampleRate,
            .bits=self->_stats.bits,.avDelta=NAN,.avTrend=NAN};
        self.take = self->_stats;
        self.elapsed = 0;
        self.usesMJPEG = NO;
        self.fileURL = nil;
        self->_recordRequested = YES;
        self->_wide = wide;
        self->_delay = self->_source == LVVideoOnly ? 0 : delay;
        if (self->_inputReady) [self prepare];
    });
}

- (void)prepare {
    NSString *status;
    NSURL *directory = [self.class writableClipsDirectory:&status];
    if (!directory) { [self finishTake:status]; return; }
    NSDateFormatter *date = [NSDateFormatter new];
    date.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    date.dateFormat = @"yyyy-MM-dd HH.mm.ss";
    NSString *name = [NSString stringWithFormat:@"AViOS %@ %@.mov",
        [date stringFromDate:NSDate.date], [NSUUID.UUID.UUIDString substringToIndex:6]];
    NSURL *url = [directory URLByAppendingPathComponent:name];
    self.fileURL = url;
    if ([self lowSpace]) { self.fileURL = nil; [self finishTake:@"Free at least 128 MB before recording."]; return; }
    if (_source == LVVideoOnly || _stats.channels) [self beginWithChannels:_stats.channels];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4*NSEC_PER_SEC), _queue, ^{
        if (self->_recordRequested && self.fileURL == url && !self.started && !self.finishing)
            [self stop:self->_movie ? @"No picture arrived. Check the video cable." :
                @"No audio arrived on the selected input. Check Audio or choose Video Only."];
    });
}

- (BOOL)selectPort:(AVAudioSession *)audio error:(NSError **)error {
    NSString *type = _source == LVUSB ? AVAudioSessionPortUSBAudio : AVAudioSessionPortBuiltInMic;
    for (AVAudioSessionPortDescription *port in audio.availableInputs) {
        if (![port.portType isEqual:type] || ![audio setPreferredInput:port error:error]) continue;
        _portUID = port.UID.copy;
        self.inputName = port.portName;
        return YES;
    }
    return NO;
}

- (NSString *)startAudio {
    AVAudioSession *audio = AVAudioSession.sharedInstance;
    NSError *error;
    // Keep the input route and clock intact when listening is toggled during a take.
    _active = [audio setCategory:AVAudioSessionCategoryPlayAndRecord mode:AVAudioSessionModeMeasurement
        options:AVAudioSessionCategoryOptionAllowBluetoothA2DP error:&error] && [audio setActive:YES error:&error];
    _duplex = _active && [self selectPort:audio error:&error];
    if (!_duplex) {
        error=nil;
        if (![audio setCategory:AVAudioSessionCategoryRecord mode:AVAudioSessionModeMeasurement options:0 error:&error]
            || ![audio setActive:YES error:&error]) return error.localizedDescription ?: @"Cannot activate audio.";
        _active = YES;
        if (![self selectPort:audio error:&error]) return error.localizedDescription ?: (_source == LVUSB ?
            @"No USB audio input. Check adapter power and reconnect the grabber. In Audio you can also select iPhone Mic or Video Only." :
            @"The iPhone microphone is unavailable. Check the Audio setting.");
    }
    if (_source == LVUSB && audio.maximumInputNumberOfChannels >= 2)
        [audio setPreferredInputNumberOfChannels:2 error:nil];

    AVCaptureDevice *device = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeAudio];
    if (!device) return @"No audio capture device is available.";
    AVCaptureDeviceInput *input = [AVCaptureDeviceInput deviceInputWithDevice:device error:&error];
    if (!input) return error.localizedDescription ?: @"Audio input is busy.";
    _capture = [AVCaptureSession new];
    _capture.usesApplicationAudioSession = YES;
    _capture.automaticallyConfiguresApplicationAudioSession = NO;
    if (![_capture canAddInput:input]) return @"Cannot attach the audio input.";
    [_capture addInput:input];
    _output = [AVCaptureAudioDataOutput new];
    if (![_capture canAddOutput:_output]) return @"Cannot attach the audio output.";
    [_capture addOutput:_output];
    [_output setSampleBufferDelegate:self queue:_queue];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(interrupted:) name:AVAudioSessionInterruptionNotification object:audio];
    [center addObserver:self selector:@selector(interrupted:) name:AVCaptureSessionRuntimeErrorNotification object:_capture];
    [center addObserver:self selector:@selector(interrupted:) name:AVCaptureSessionWasInterruptedNotification object:_capture];
    [center addObserver:self selector:@selector(routeChanged:) name:AVAudioSessionRouteChangeNotification object:audio];
    [_capture startRunning];
    [self updateListening];
    return _capture.running ? nil : @"Audio could not start. Close other recording apps.";
}

- (void)beginWithChannels:(NSUInteger)channels {
    _movie = [[LVMovie alloc] initWithURL:self.fileURL wide:_wide channels:channels delayMS:_delay];
    self.accepting = YES;
}

- (BOOL)selectedRoute {
    return [AVAudioSession.sharedInstance.currentRoute.inputs.firstObject.UID isEqual:_portUID];
}

+ (BOOL)canConfirmHeadphones {
    NSString *type = AVAudioSession.sharedInstance.currentRoute.outputs.firstObject.portType;
    return [type isEqual:AVAudioSessionPortBluetoothA2DP] || [type isEqual:AVAudioSessionPortBluetoothLE] ||
        [type isEqual:AVAudioSessionPortBluetoothHFP] || [type isEqual:AVAudioSessionPortUSBAudio];
}

- (void)listen:(LVListening)mode {
    dispatch_async(_queue, ^{
        if (self.closed) return;
        self->_listening = mode;
        [self updateListening];
    });
}

- (void)updateListening {
    _listenToUID = nil;
    if (_playback) dispatch_async(_playback, ^{
        self.monitorLead=NAN;
        self.renderer.muted = YES;
        self->_timeline.rate = 0;
        [self.renderer flush];
        self.renderer = nil;
        self->_timeline = nil;
    });
    self.listenStatus = @"Off";
    if (!_active || self.closed || !_listening) return;
    AVAudioSessionPortDescription *out = AVAudioSession.sharedInstance.currentRoute.outputs.firstObject;
    BOOL phones = [out.portType isEqual:AVAudioSessionPortHeadphones] ||
        (self.class.canConfirmHeadphones && [out.UID isEqual:[NSUserDefaults.standardUserDefaults stringForKey:@"headphoneUID"]]);
    if (!_duplex || !out.UID.length || AVAudioSession.sharedInstance.currentRoute.outputs.count!=1) {
        self.listenStatus = @"Output unavailable";
        return;
    }
    if (!phones && (_listening == LVHeadphones || _source == LVMicrophone)) {
        self.listenStatus = @"Waiting for headphones";
        return;
    }
    if (!_playback) {
        _playback = dispatch_queue_create("lt.gytukas.liveviewusb.listen",DISPATCH_QUEUE_SERIAL);
        _playSlots = dispatch_semaphore_create(3);
    }
    _listenToUID = out.UID.copy;
    self.listenStatus = out.portName ?: @"Playing";
    dispatch_async(_playback, ^{
        self.renderer = [AVSampleBufferAudioRenderer new];
        self.renderer.volume = phones ? 0.8f : 0.18f;
        self->_timeline = [AVSampleBufferRenderSynchronizer new];
        self->_timeline.delaysRateChangeUntilHasSufficientMediaData = NO;
        [self->_timeline addRenderer:self.renderer];
    });
}

- (void)playSample:(CMSampleBufferRef)sample {
    // Drop monitor work under pressure. No renderer wait, gain or retiming on the movie path.
    if (!_listenToUID || dispatch_semaphore_wait(_playSlots,DISPATCH_TIME_NOW)) return;
    NSString *uid = _listenToUID;
    CFRetain(sample);
    dispatch_async(_playback, ^{
        AVAudioSession *session = AVAudioSession.sharedInstance;
        AVSampleBufferAudioRenderer *renderer = self.renderer;
        AVSampleBufferRenderSynchronizer *sync = self->_timeline;
        CMTime pts = CMSampleBufferGetOutputPresentationTimeStamp(sample);
        if (session.currentRoute.outputs.count!=1 || ![uid isEqual:session.currentRoute.outputs.firstObject.UID]) {
            renderer.muted = YES;
            [renderer flush];
        } else if (renderer.status == AVQueuedSampleBufferRenderingStatusFailed) {
            self.monitorLead=NAN;
            self.listenStatus = renderer.error.localizedDescription ?: @"Monitoring failed. Switch off and retry.";
            self.renderer = nil;
            self->_timeline = nil;
        } else if (renderer.readyForMoreMediaData && CMTIME_IS_NUMERIC(pts) && pts.value >= 0) {
            double lead = MAX(.04,session.outputLatency+session.IOBufferDuration);
            double offset = sync.rate ? CMTimeGetSeconds(CMTimeSubtract(pts,sync.currentTime)) : 0;
            BOOL reset = !sync.rate || offset < -.05 || offset > lead+.1;
            self.monitorLead=reset ? NAN : offset;
            if (reset) [renderer flush];
            [renderer enqueueSampleBuffer:sample];
            if (reset) [sync setRate:1 time:pts atHostTime:CMTimeAdd(CMClockGetTime(CMClockGetHostTimeClock()),
                CMTimeMakeWithSeconds(lead,1000000000))];
        }
        CFRelease(sample);
        dispatch_semaphore_signal(self->_playSlots);
    });
}

- (void)routeChanged:(NSNotification *)note {
    self.renderer.muted=YES;
    dispatch_async(_queue, ^{
        if (self.closed) return;
        if (self.levels.updated && ![self selectedRoute]) [self stop:@"Audio input disconnected."];
        else [self updateListening];
    });
}

- (void)interrupted:(NSNotification *)note {
    [self stop:@"The system interrupted audio capture."];
}

- (void)captureOutput:(AVCaptureOutput *)output didOutputSampleBuffer:(CMSampleBufferRef)sample
       fromConnection:(AVCaptureConnection *)connection {
    if (self.closed) return;
    if (!CMSampleBufferDataIsReady(sample)) { ++_stats.audioDrops; return; }
    if (![self selectedRoute]) {
        if (self.levels.updated) [self stop:@"The audio input changed."];
        return;
    }
    const AudioStreamBasicDescription *format =
        CMAudioFormatDescriptionGetStreamBasicDescription(CMSampleBufferGetFormatDescription(sample));
    if (!format || !format->mChannelsPerFrame || format->mChannelsPerFrame > 2 ||
        !(format->mSampleRate>=1 && format->mSampleRate<=384000)) {
        [self stop:@"Choose a mono or stereo audio input."];
        return;
    }
    LVLevels previous = self.levels;
    if (!previous.updated || _stats.channels != format->mChannelsPerFrame || _stats.sampleRate != format->mSampleRate) {
        if (_movie && _stats.channels) { [self stop:@"Audio format changed. Check the input and start a new take."]; return; }
        self.inputName = [NSString stringWithFormat:@"%@ · %u ch · %.0f Hz",
            AVAudioSession.sharedInstance.currentRoute.inputs.firstObject.portName,format->mChannelsPerFrame,format->mSampleRate];
        _stats.channels = format->mChannelsPerFrame;
        _stats.sampleRate = format->mSampleRate;
        _stats.bits = format->mBitsPerChannel;
        self.take = _stats;
    }
    float peaks[2] = {0,0};
    if (!inputPeaks(sample,format,peaks)) {
        NSArray<AVCaptureAudioChannel *> *channels = connection.audioChannels;
        if (channels.count) {
            peaks[0] = fminf(1,fmaxf(0,1+channels.firstObject.averagePowerLevel/54));
            peaks[1] = fminf(1,fmaxf(0,1+channels.lastObject.averagePowerLevel/54));
        }
    }
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    // Immediate attack and a 54 dB/s release keep a brief clap visible between display updates.
    float drop = (float)fmax(0,now-previous.updated);
    self.levels = (LVLevels){fmaxf(peaks[0],previous.left-drop),fmaxf(peaks[1],previous.right-drop),now};
    if (_listenToUID) [self playSample:sample];
    if (!_recordRequested || self.finishing || !self.fileURL) return;
    CMClockRef clock;
    if (@available(iOS 15.4, *)) clock = _capture.synchronizationClock;
    else clock = _capture.masterClock;
    if (!clock) { ++_stats.audioDrops; return; }
    CMTime host = CMSyncConvertTime(CMSampleBufferGetPresentationTimeStamp(sample),
        clock, CMClockGetHostTimeClock());
    if (!CMTIME_IS_NUMERIC(host)) { ++_stats.audioDrops; return; }
    _lastAudioStamp=now;
    CMSampleBufferRef trimmed=NULL;
    if (CMTimeCompare(host,_recordFrom)<0) {
        CMTime skip=CMTimeConvertScale(CMTimeSubtract(_recordFrom,host),(CMTimeScale)lround(format->mSampleRate),
            kCMTimeRoundingMethod_RoundTowardPositiveInfinity);
        CMItemCount count=CMSampleBufferGetNumSamples(sample);
        if (!CMTIME_IS_NUMERIC(skip) || skip.value>=count) return;
        if (CMSampleBufferCopySampleBufferForRange(NULL,sample,CFRangeMake(skip.value,count-skip.value),&trimmed)) {
            [self stop:@"Could not trim the audio at Record."];
            return;
        }
        host=CMTimeAdd(host,skip);
        sample=trimmed;
    }
    if (!_movie) [self beginWithChannels:format->mChannelsPerFrame];
    NSString *failure = [_movie appendAudio:sample at:host];
    if (trimmed) CFRelease(trimmed);
    if (failure) [self stop:failure];
}

- (void)receive:(CGImageRef)image at:(CMTime)hostTime {
    if (!self.accepting) return;
    // Never hold up USB or sound when the queue is full.
    if (dispatch_semaphore_wait(_slots, DISPATCH_TIME_NOW)) { ++_skipped; return; }
    double queued=NSProcessInfo.processInfo.systemUptime;
    CGImageRetain(image);
    dispatch_async(_queue, ^{
        @autoreleasepool {
            if (self.accepting && CMTimeCompare(hostTime,self->_recordFrom)>=0)
                [self writeImage:image at:hostTime queued:queued];
        }
        CGImageRelease(image);
        dispatch_semaphore_signal(self->_slots);
    });
}

- (void)writeImage:(CGImageRef)image at:(CMTime)time queued:(double)queued {
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    _stats.maxWait=fmax(_stats.maxWait,now-queued);
    if (_source != LVVideoOnly && now - self.levels.updated > 1.5) {
        [self stop:@"Audio stopped arriving. Check the selected input."];
        return;
    }
    if (_source != LVVideoOnly && now - _lastAudioStamp > 1.5) {
        [self stop:@"Audio timing was lost. Reconnect the selected input."];
        return;
    }
    if (now - _lastSpaceCheck > 1) {
        _lastSpaceCheck = now;
        if ([self lowSpace]) { [self finishTake:@"Recording stopped. Storage is running low."]; return; }
    }
    double begin=NSProcessInfo.processInfo.systemUptime;
    NSString *failure = [_movie appendImage:image at:time];
    double submit=NSProcessInfo.processInfo.systemUptime-begin;
    _stats.encodeSeconds += submit;
    if (_stats.frames) _stats.maxSubmit=fmax(_stats.maxSubmit,submit);
    if (failure) { [self stop:failure]; return; }
    if (!_stats.frames && _movie.videoFrames) {
        CMTime nowHost=CMClockGetTime(CMClockGetHostTimeClock());
        _stats.startedAt=NSDate.timeIntervalSinceReferenceDate-CMTimeGetSeconds(CMTimeSubtract(nowHost,time));
    }
    self.usesMJPEG = _movie.usesMJPEG;
    [self updateStats];
    self.elapsed = _movie.elapsed;
    self.started = _movie.videoFrames > 0;
}

- (void)updateStats {
    _stats.frames = _movie.videoFrames;
    _stats.queueDrops = _skipped;
    _stats.timestampDrops = _movie.timestampDrops;
    _stats.drops = _stats.queueDrops + _movie.droppedFrames;
    _stats.duration = _movie.duration;
    _stats.avDelta = _movie.avDelta;
    _stats.avTrend = _movie.avTrend;
    _stats.longestInterval = _movie.longestInterval;
    _stats.longestAt = _movie.longestAt;
    _stats.audioGaps = _movie.audioGaps;
    LVTake snapshot = _stats;
    snapshot.audioDrops += _movie.droppedAudioBuffers;
    self.take = snapshot;
}

- (void)finishTake:(NSString *)message {
    dispatch_async(_queue, ^{
        if (!self->_recordRequested || self.finishing || self.closed) return;
        if (self->_source == LVVideoOnly) [self closeInput];
        [self finish:message];
    });
}

- (void)stop:(NSString *)message {
    dispatch_async(_queue, ^{
        if (self.closed) return;
        [self closeInput];
        if (!self.finishing) [self finish:message];
    });
}

- (void)closeInput {
    if (_recordRequested) _stats.stoppedAt=NSDate.timeIntervalSinceReferenceDate;
    self.closed = YES;
    [self updateListening];
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_output setSampleBufferDelegate:nil queue:NULL];
    [_capture stopRunning];
    if (_active) {
        AVAudioSession *audio = AVAudioSession.sharedInstance;
        [audio setPreferredInput:nil error:nil];
        [audio setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:nil];
    }
}

- (void)finish:(NSString *)message {
    self.finishing = YES;
    self.accepting = NO;
    _recordRequested = NO;
    if (!_stats.stoppedAt) _stats.stoppedAt=NSDate.timeIntervalSinceReferenceDate;
    if (_movie) [self updateStats];
    LVMovie *movie = _movie;
    _movie = nil;
    void (^completed)(NSString *) = ^(NSString *error) {
        NSString *notice = message;
        if (error && movie.videoFrames) notice = message ? [message stringByAppendingFormat:@"\n%@",error] : error;
        else if (movie.videoFrames && self->_source != LVVideoOnly && !movie.audioBuffers)
            notice = [message ?: @"" stringByAppendingString:@" This clip was too short to include audio."];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.started = NO;
            self.finishing = NO;
            self->_completion(error ? nil : movie.url, notice);
        });
    };
    if (movie) [movie finish:completed];
    else completed(nil);
}
@end
