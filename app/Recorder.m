#import "Recorder.h"
#import <AVFAudio/AVAudioSession.h>
#import <AVFoundation/AVCaptureSession.h>
#import <AVFoundation/AVCaptureDevice.h>
#import <AVFoundation/AVCaptureInput.h>
#import <AVFoundation/AVCaptureAudioDataOutput.h>
#import <AVFoundation/AVMediaFormat.h>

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
@property (atomic) BOOL started, finishing, usesMJPEG, accepting;
@property (atomic) LVLevels levels;
@property (atomic) NSTimeInterval elapsed;
@property (atomic, copy) NSString *inputName;
@property (atomic) NSUInteger drops;
@end

@implementation LVRecorder {
    dispatch_queue_t _queue;
    dispatch_semaphore_t _slots;
    LVSound _source;
    BOOL _active, _wide, _inputReady, _recordRequested;
    NSInteger _delay;
    NSUInteger _skipped;
    NSString *_portUID;
    NSURL *_url;
    AVCaptureSession *_capture;
    AVCaptureAudioDataOutput *_output;
    LVMovie *_movie;
    NSTimeInterval _lastSpaceCheck;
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
            if (![url.lastPathComponent hasPrefix:@"LiveView "] || ![url.pathExtension isEqual:@"mov"]) continue;
            NSDictionary *flags = [url resourceValuesForKeys:keys error:nil];
            if ([flags[NSURLIsRegularFileKey] boolValue] && ![flags[NSURLIsSymbolicLinkKey] boolValue])
                [clips addObject:url];
        }
    }
    return [clips sortedArrayUsingComparator:^NSComparisonResult(NSURL *a, NSURL *b) {
        return [b.lastPathComponent compare:a.lastPathComponent];
    }];
}

- (BOOL)lowSpace {
    NSDictionary *attributes = [NSFileManager.defaultManager attributesOfFileSystemForPath:
        _url.URLByDeletingLastPathComponent.path error:nil];
    NSNumber *free = attributes[NSFileSystemFreeSize];
    return free && free.unsignedLongLongValue < 128 * 1024 * 1024;
}

- (void)monitor:(LVSound)source completion:(void (^)(NSURL *, NSString *))completion {
    // Audio session ownership is process-wide. Always close the old route before opening another.
    static dispatch_queue_t sessionQueue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sessionQueue = dispatch_queue_create("lt.gytukas.liveviewusb.record", DISPATCH_QUEUE_SERIAL);
    });
    _queue = sessionQueue;
    _slots = dispatch_semaphore_create(2);
    _completion = [completion copy];
    _source = source;
    void (^ready)(BOOL) = ^(BOOL allowed) {
        dispatch_async(self->_queue, ^{
            if (self.finishing) return;
            if (!allowed) {
                [self stop:@"Allow microphone access in Settings for USB or microphone sound, or select Video Only in Audio."];
                return;
            }
            if (source == LVVideoOnly) self.inputName = @"Video only";
            else {
                NSString *failure = [self startAudio];
                if (failure) { [self stop:failure]; return; }
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,4*NSEC_PER_SEC),self->_queue,^{
                    if (!self.finishing && !self.levels.updated)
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
    dispatch_async(_queue, ^{
        if (self.finishing || self->_recordRequested) return;
        self->_recordRequested = YES;
        self->_wide = wide;
        self->_delay = self->_source == LVVideoOnly ? 0 : delay;
        if (self->_inputReady) [self prepare];
    });
}

- (void)prepare {
    NSString *status;
    NSURL *directory = [self.class writableClipsDirectory:&status];
    if (!directory) { [self stop:status]; return; }
    NSDateFormatter *date = [NSDateFormatter new];
    date.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    date.dateFormat = @"yyyy-MM-dd HH.mm.ss";
    NSString *name = [NSString stringWithFormat:@"LiveView %@ %@.mov",
        [date stringFromDate:NSDate.date], [NSUUID.UUID.UUIDString substringToIndex:6]];
    _url = [directory URLByAppendingPathComponent:name];
    if ([self lowSpace]) { _url = nil; [self stop:@"Free at least 128 MB before recording."]; return; }
    if (_source == LVVideoOnly) [self beginWithChannels:0];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4*NSEC_PER_SEC), _queue, ^{
        if (!self.started && !self.finishing)
            [self stop:self->_movie ? @"No picture arrived. Check the video cable." :
                @"No audio arrived on the selected input. Check Audio or choose Video Only."];
    });
}

- (NSString *)startAudio {
    AVAudioSession *audio = AVAudioSession.sharedInstance;
    NSError *error;
    if (![audio setCategory:AVAudioSessionCategoryRecord mode:AVAudioSessionModeMeasurement options:0 error:&error]
        || ![audio setActive:YES error:&error]) return error.localizedDescription ?: @"Cannot activate audio.";
    _active = YES;
    NSString *type = _source == LVUSB ? AVAudioSessionPortUSBAudio : AVAudioSessionPortBuiltInMic;
    AVAudioSessionPortDescription *port = nil;
    for (AVAudioSessionPortDescription *candidate in audio.availableInputs) {
        if ([candidate.portType isEqual:type]) { port = candidate; break; }
    }
    if (!port) return _source == LVUSB ?
        @"No USB audio input. Check adapter power and reconnect the grabber. In Audio you can also select iPhone Mic or Video Only." :
        @"The iPhone microphone is unavailable. Check the Audio setting.";
    if (![audio setPreferredInput:port error:&error]) return error.localizedDescription ?: @"Audio selection failed.";
    _portUID = port.UID.copy;
    self.inputName = port.portName;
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
    return _capture.running ? nil : @"Audio could not start. Close other recording apps.";
}

- (void)beginWithChannels:(NSUInteger)channels {
    _movie = [[LVMovie alloc] initWithURL:_url wide:_wide channels:channels delayMS:_delay];
    self.accepting = YES;
}

- (BOOL)selectedRoute {
    return [AVAudioSession.sharedInstance.currentRoute.inputs.firstObject.UID isEqual:_portUID];
}

- (void)routeChanged:(NSNotification *)note {
    dispatch_async(_queue, ^{
        if (self.levels.updated && ![self selectedRoute]) [self stop:@"Audio input disconnected."];
    });
}

- (void)interrupted:(NSNotification *)note {
    [self stop:@"The system interrupted audio capture."];
}

- (void)captureOutput:(AVCaptureOutput *)output didOutputSampleBuffer:(CMSampleBufferRef)sample
       fromConnection:(AVCaptureConnection *)connection {
    if (self.finishing || !CMSampleBufferDataIsReady(sample)) return;
    if (![self selectedRoute]) {
        if (self.levels.updated) [self stop:@"The audio input changed."];
        return;
    }
    const AudioStreamBasicDescription *format =
        CMAudioFormatDescriptionGetStreamBasicDescription(CMSampleBufferGetFormatDescription(sample));
    if (!format || !format->mChannelsPerFrame || format->mChannelsPerFrame > 2) {
        [self stop:@"Choose a mono or stereo audio input."];
        return;
    }
    LVLevels previous = self.levels;
    if (!previous.updated) {
        self.inputName = [self.inputName stringByAppendingFormat:@" · %u ch · %.0f Hz",
            format->mChannelsPerFrame, format->mSampleRate];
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
    if (!_url) return;
    CMClockRef clock;
    if (@available(iOS 15.4, *)) clock = _capture.synchronizationClock;
    else clock = _capture.masterClock;
    if (!clock) return;
    CMTime host = CMSyncConvertTime(CMSampleBufferGetPresentationTimeStamp(sample),
        clock, CMClockGetHostTimeClock());
    if (!CMTIME_IS_NUMERIC(host)) return;
    if (!_movie) [self beginWithChannels:format->mChannelsPerFrame];
    NSString *failure = [_movie appendAudio:sample at:host];
    if (failure) [self stop:failure];
}

- (void)receive:(CGImageRef)image at:(CMTime)hostTime {
    if (!self.accepting) return;
    // Keep at most two pictures in flight. A late picture must never hold up USB or sound.
    if (dispatch_semaphore_wait(_slots, DISPATCH_TIME_NOW)) { ++_skipped; return; }
    NSUInteger skipped = _skipped;
    CGImageRetain(image);
    dispatch_async(_queue, ^{
        @autoreleasepool {
            if (!self.finishing) [self writeImage:image at:hostTime skipped:skipped];
        }
        CGImageRelease(image);
        dispatch_semaphore_signal(self->_slots);
    });
}

- (void)writeImage:(CGImageRef)image at:(CMTime)time skipped:(NSUInteger)skipped {
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (_source != LVVideoOnly && now - self.levels.updated > 1.5) {
        [self stop:@"Audio stopped arriving. Check the selected input."];
        return;
    }
    if (now - _lastSpaceCheck > 1) {
        _lastSpaceCheck = now;
        if ([self lowSpace]) { [self stop:@"Recording stopped. Storage is running low."]; return; }
    }
    NSString *failure = [_movie appendImage:image at:time];
    if (failure) { [self stop:failure]; return; }
    self.usesMJPEG = _movie.usesMJPEG;
    self.drops = skipped + _movie.droppedFrames;
    self.elapsed = _movie.elapsed;
    self.started = _movie.videoFrames > 0;
}

- (void)stop:(NSString *)message {
    dispatch_async(_queue, ^{
        if (self.finishing) return;
        self.finishing = YES;
        self.accepting = NO;
        [self close:message];
    });
}

- (void)close:(NSString *)message {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_output setSampleBufferDelegate:nil queue:NULL];
    [_capture stopRunning];
    if (_active) {
        AVAudioSession *audio = AVAudioSession.sharedInstance;
        [audio setPreferredInput:nil error:nil];
        [audio setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:nil];
    }
    void (^done)(NSURL *, NSString *) = _completion;
    _completion = nil;
    if (!_movie) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(nil, message); });
        return;
    }
    [_movie finish:^(NSString *error) {
        NSString *notice = message;
        if (error) notice = message ?: error;
        else if (self->_source != LVVideoOnly && !self->_movie.audioBuffers)
            notice = @"This clip was too short to include audio.";
        dispatch_async(dispatch_get_main_queue(), ^{ done(error ? nil : self->_url, notice); });
    }];
}
@end
