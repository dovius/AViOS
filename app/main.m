#import "Performance.h"
#import "Controls.h"
#import <AVFAudio/AVAudioSession.h>
#include <stdatomic.h>
#include <sys/stat.h>

@interface LVFace : UIView
@property (nonatomic) LVLayout layout;
@property (nonatomic) BOOL wide, clean;
@property (nonatomic, copy) NSString *mode;
@end

@implementation LVFace
- (void)drawRect:(CGRect)rect {
    if (_clean) return;
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    LVDrawPanel(ctx, self.bounds, _layout, _mode, _wide);
    if (!_mode) {
        CGRect bezel = _layout.bezel;
        LVDrawCamera(ctx,CGRectMake(CGRectGetMidX(bezel)-36,CGRectGetMidY(bezel)-58,72,52),YES);
    }
}
@end

@interface LVCounter : UIControl
@property (nonatomic) LVReading reading;
@end
@implementation LVCounter
- (void)drawRect:(CGRect)rect { LVDrawCounter(UIGraphicsGetCurrentContext(),self.bounds,_reading); }
- (NSString *)accessibilityValue {
    NSString *levels=_reading.input==LVSignal && _reading.sound!=LVVideoOnly ?
        [NSString stringWithFormat:@", left %.0f, right %.0f decibels",54*(_reading.left-1),54*(_reading.right-1)] : @"";
    return [NSString stringWithFormat:@"%@, %lu seconds, %@, %@%@, %@, %@, %lu dropped",
        @[@"Idle",@"Ready",@"Starting",@"Recording",@"Saving"][_reading.phase],(unsigned long)_reading.seconds,
        @[@"USB audio",@"iPhone microphone",@"Video only"][_reading.sound],LVInputLabel(_reading.sound,_reading.input),levels,
        _reading.battery<0 ? @"Battery unknown" : [NSString stringWithFormat:@"%ld percent%@",
            (long)_reading.battery,_reading.charging?@", charging":@""],LVCapacity(_reading),(unsigned long)_reading.drops];
}
@end

@interface Monitor : UIViewController <UIDocumentInteractionControllerDelegate>
@property (atomic) NSUInteger session;
@property (atomic) LVStream stream;
@property (atomic, strong) LVRecorder *recorder;
@property (atomic, strong) LVFieldCheck *fieldCheck;
@end

@implementation Monitor {
    dispatch_queue_t _usb;
    LVStream _baseStream, _endStream;
    NSUInteger _shown;
    LVFields _fields;
    CMTime _lastShown;
    LVFace *_face;
    LVCounter *_counter;
    UIImageView *_video;
    LVOverlay *_overlay;
    UIControl *_tap;
    UILabel *_state, *_toast;
    LVButton *_keys[LVKeyCount];
    LVSound _sound;
    LVListening _listening;
    LVPhase _phase;
    BOOL _showMeters;
    LVPerformance *_log;
    LVSample _sample;
    LVRates _rates;
    BOOL _geek, _logging, _warnedStorage, _inactive, _beganTake;
    NSUInteger _takeID;
    int64_t _movieBytes;
    double _bitrate, _nextLog, _takePeak;
    NSString *_lastDrop;
    NSTimer *_healthTimer;
    LVRecorder *_meter;
    NSString *_inputIssue;
    NSTimer *_timer;
    NSArray<NSString *> *_modes;
    NSString *_diagnostics, *_selection, *_lastTake;
    NSString *_fieldResult;
    UIBackgroundTaskIdentifier _backgroundTask;
    UIDocumentInteractionController *_player;
    NSUInteger _toastID;
}

- (BOOL)prefersStatusBarHidden { return YES; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;
    _backgroundTask = UIBackgroundTaskInvalid;
    _usb = dispatch_queue_create("lt.gytukas.liveviewusb.usb",DISPATCH_QUEUE_SERIAL);
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSInteger audio = [defaults integerForKey:@"audioInput"];
    _sound = audio >= LVUSB && audio <= LVVideoOnly ? audio : LVUSB;
    NSInteger listening = [defaults integerForKey:@"monitoring"];
    _listening = listening >= LVListenOff && listening <= LVAlways ? listening : LVListenOff;
    NSInteger style = [defaults integerForKey:@"theme"];
    LVStyle = style>=LVClassic && style<=LVLeopard ? style : LVClassic;
    self.overrideUserInterfaceStyle = LVStyle==LVLeopard ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    _face = [LVFace new];
    _face.contentMode = UIViewContentModeRedraw;
    _face.backgroundColor = UIColor.blackColor;
    _face.wide = [defaults boolForKey:@"widePicture"];
    [self.view addSubview:_face];
    _video = [UIImageView new];
    _video.contentMode = UIViewContentModeScaleToFill;
    [_face addSubview:_video];
    _tap = [UIControl new];
    _tap.isAccessibilityElement = YES;
    _tap.accessibilityTraits = UIAccessibilityTraitButton;
    [_tap addTarget:self action:@selector(toggle) forControlEvents:UIControlEventTouchUpInside];
    [_face addSubview:_tap];
    _geek=[defaults boolForKey:@"geekMode"];
    _overlay=[LVOverlay new];
    _overlay.hidden=YES;
    [_face addSubview:_overlay];
    _state = [UILabel new];
    _state.numberOfLines = 0;
    _state.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    _state.textAlignment = NSTextAlignmentCenter;
    _state.textColor = UIColor.whiteColor;
    [_face addSubview:_state];
    _counter = [LVCounter new];
    _counter.isAccessibilityElement = YES;
    _counter.accessibilityLabel = @"Recorder";
    [_counter addTarget:self action:@selector(toggleMeters) forControlEvents:UIControlEventTouchUpInside];
    _counter.backgroundColor = UIColor.clearColor;
    _counter.contentMode = UIViewContentModeRedraw;
    [_face addSubview:_counter];
    for (int i=0;i<LVKeyCount;i++) {
        LVButton *button = [LVButton new];
        button.key = i;
        [button addTarget:self action:@selector(pressed:) forControlEvents:UIControlEventTouchUpInside];
        _keys[i] = button;
        [_face addSubview:button];
    }
    _toast = [UILabel new];
    _toast.hidden = YES;
    _toast.backgroundColor = [UIColor colorWithWhite:.06 alpha:.92];
    _toast.textColor = UIColor.whiteColor;
    _toast.font = [UIFont boldSystemFontOfSize:15];
    _toast.textAlignment = NSTextAlignmentCenter;
    _toast.adjustsFontSizeToFitWidth = YES;
    _toast.numberOfLines=0;
    [self.view addSubview:_toast];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(background:) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [center addObserver:self selector:@selector(foreground:) name:UIApplicationWillEnterForegroundNotification object:nil];
    UIDevice.currentDevice.batteryMonitoringEnabled=YES;
    _sample.battery=-1;
    _sample.freeBytes=-1;
    NSURL *directory=[NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    _log=[[LVPerformance alloc] initWithDirectory:directory];
    [self sampleHealth];
    if ([defaults boolForKey:@"performanceLogging"]) [self setLogging:YES];
    [self connect];
    __weak Monitor *owner = self;
    _healthTimer=[NSTimer timerWithTimeInterval:1 repeats:YES block:^(__unused NSTimer *timer) {
        [owner sampleHealth];
    }];
    [NSRunLoop.mainRunLoop addTimer:_healthTimer forMode:NSRunLoopCommonModes];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    _face.frame = UIEdgeInsetsInsetRect(self.view.bounds,self.view.safeAreaInsets);
    LVLayout lay = LVArrange(_face.bounds.size,_face.wide,_face.clean);
    _face.layout = lay;
    _counter.frame = lay.counter;
    _counter.hidden = _face.clean;
    _counter.userInteractionEnabled = lay.compact;
    _counter.accessibilityTraits = lay.compact ? UIAccessibilityTraitButton : UIAccessibilityTraitStaticText;
    _counter.accessibilityHint = lay.compact ? (_showMeters ? @"Show elapsed time" : @"Show audio levels") : nil;
    _video.frame = lay.picture;
    _overlay.layout=lay;
    _tap.frame = _face.clean ? _face.bounds : lay.picture;
    _tap.hidden = !_face.mode;
    _tap.accessibilityLabel = _face.clean ? @"Show controls" : @"Full screen";
    _state.hidden = _face.mode != nil;
    _state.frame = CGRectMake(lay.bezel.origin.x+18,CGRectGetMidY(lay.bezel)+1,MAX(0,lay.bezel.size.width-36),84);
    CGFloat toastWidth=MIN(350,lay.picture.size.width-14);
    CGFloat toastHeight=MAX(36,[_toast sizeThatFits:CGSizeMake(toastWidth,CGFLOAT_MAX)].height+12);
    _toast.frame = [_face convertRect:CGRectMake(CGRectGetMidX(lay.picture)-toastWidth/2,
        CGRectGetMaxY(lay.picture)-toastHeight-14,toastWidth,toastHeight) toView:self.view];
    for (int i=0;i<LVKeyCount;i++) {
        _keys[i].hidden = _face.clean && (i != LVRecord || !self.recorder);
        _keys[i].frame = lay.keys[i];
    }
    [_face setNeedsDisplay];
}

- (void)pressed:(LVButton *)key {
    switch (key.key) {
        case LVRecord: [self record]; break;
        case LVStill: [self photo]; break;
        case LVClips: [self clips]; break;
        case LVConnect: [self connect]; break;
        case LVVideo: [self videoOptions]; break;
        case LVAudio: [self audioOptions]; break;
        case LVInfo: [self info]; break;
        case LVKeyCount: break;
    }
}

- (void)toggle {
    if (!_video.image) return;
    _face.clean = !_face.clean;
    [self.view setNeedsLayout];
    [self tick];
}

- (void)toggleMeters {
    if (!_face.layout.compact) return;
    _showMeters = !_showMeters;
    _counter.accessibilityHint = _showMeters ? @"Show elapsed time" : @"Show audio levels";
    [self tick];
}

- (NSString *)delayKey { return _sound == LVUSB ? @"usbDelay" : @"micDelay"; }

- (NSInteger)delay {
    if (_sound == LVVideoOnly) return 0;
    NSInteger value = [NSUserDefaults.standardUserDefaults integerForKey:self.delayKey];
    return MAX(-500,MIN(500,value));
}

- (void)stopMeter {
    // A disconnect can cancel playback while it is still waiting for the input to close.
    if (_meter && _player) _player = nil;
    [_meter stop:nil];
    _meter = nil;
    _inputIssue = nil;
}

- (LVRecorder *)openInput {
    LVRecorder *input = [LVRecorder new];
    __weak LVRecorder *session = input;
    __weak Monitor *owner = self;
    [input monitor:_sound completion:^(NSURL *clip, NSString *message) {
        [owner inputEnded:session clip:clip message:message];
    }];
    if (_listening && _sound!=LVVideoOnly) [input listen:_listening];
    return input;
}

- (void)updateDiagnostics {
    BOOL live=_face.mode && !_inactive;
    _overlay.hidden=!live || !_geek;
    [_log setSampling:live && (_geek || _logging)];
}

- (void)refresh {
    LVRecorder *recorder = self.recorder;
    BOOL live = _face.mode != nil;
    if (live && _sound!=LVVideoOnly && !recorder && !_meter && !_inputIssue && !_player)
        _meter = [self openInput];
    if (!recorder && !_meter) {
        [_timer invalidate];
        _timer = nil;
    } else if (!_timer) {
        __weak Monitor *owner = self;
        _timer = [NSTimer timerWithTimeInterval:1./15 repeats:YES block:^(__unused NSTimer *timer) {
            Monitor *live=owner;
            if (live && (live->_phase==LVStarting || live.recorder.finishing ||
                (!live->_face.layout.compact || live->_showMeters))) [live tick];
        }];
        [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
    }
    _phase = !recorder ? (live ? LVStandby : LVNoSignal) :
        recorder.finishing ? LVFinishing : recorder.started ? LVRecording : LVStarting;
    if (_phase==LVFinishing && !_endStream.width) _endStream=self.stream;
    [self updateDiagnostics];
    if (_phase==LVRecording && !_beganTake) {
        _beganTake=YES;
        [self event:@"record_start"];
    }
    for (int i=0;i<LVKeyCount;i++) {
        _keys[i].caption = LVKeyName(i,_phase);
        _keys[i].enabled = !_player && (i==LVInfo || !recorder || (i==LVAudio && _sound!=LVVideoOnly));
    }
    _keys[LVRecord].enabled = !_player && (live || recorder) && _phase != LVFinishing;
    _keys[LVStill].enabled = !_player && live && _phase != LVFinishing;
    [self.view setNeedsLayout];
    [self tick];
}

- (void)tick {
    LVRecorder *rec = self.recorder;
    if (rec && ((rec.finishing && _phase!=LVFinishing) ||
                (!rec.finishing && rec.started && _phase==LVStarting))) {
        [self refresh];
        return;
    }
    if (_face.clean) return;
    NSUInteger seconds = _phase==LVStarting ? 0 : (NSUInteger)rec.elapsed;
    LVRecorder *input = rec ?: _meter;
    LVLevels levels = input ? input.levels : (LVLevels){0};
    BOOL stale = levels.updated && NSProcessInfo.processInfo.systemUptime-levels.updated > 1;
    LVInputState state = _inputIssue || stale ? LVMissing : !input ? LVOffline :
        !levels.updated ? LVWaiting : MAX(levels.left,levels.right)>0.03f ? LVSignal : LVQuiet;
    LVLoss lost=LVLossSince(rec && _endStream.width?_endStream:self.stream,rec?_baseStream:(LVStream){0});
    NSUInteger drops=lost.usb+lost.invalid+(rec && _phase!=LVStarting ? rec.take.drops : 0);
    double fps=rec && _sample.takeID==_takeID ? _rates.recordingFPS : _rates.inputFPS;
    _counter.reading = (LVReading){.phase=_phase,.sound=_sound,.input=state,.delayMS=self.delay,
        .battery=_sample.battery,.charging=_sample.charging>0,.lowPower=_sample.lowPower,
        .freeBytes=_sample.freeBytes,.remaining=_face.mode?LVRemaining(_sample):NAN,.fps=_face.mode?fps:0,.drops=drops,
        .seconds=seconds,.showMeters=_showMeters,.left=stale?0:levels.left,.right=stale?0:levels.right,.mjpeg=rec.usesMJPEG};
    [_counter setNeedsDisplay];
}

- (LVSample)snapshot:(BOOL)final {
    LVRecorder *rec=self.recorder, *input=rec ?: _meter;
    LVTake take=input ? input.take : (LVTake){0};
    if (!rec || (_phase==LVStarting && !final && !rec.started))
        take=(LVTake){.channels=take.channels,.sampleRate=take.sampleRate,.bits=take.bits,.avDelta=NAN,.avTrend=NAN};
    if (take.duration>0 && rec.fileURL && (final || take.duration>=5)) {
        struct stat st;
        if (!lstat(rec.fileURL.fileSystemRepresentation,&st) && S_ISREG(st.st_mode) &&
            (final || st.st_size>_movieBytes) && st.st_size>4096) {
            _movieBytes=st.st_size;
            _bitrate=8.*_movieBytes/take.duration;
        }
    }
    UIDevice *device=UIDevice.currentDevice;
    float level=device.batteryLevel;
    UIDeviceBatteryState state=device.batteryState;
    NSProcessInfo *system=NSProcessInfo.processInfo;
    double lead=input && _listening ? input.monitorLead : NAN;
    LVStream video=rec && _endStream.width ? _endStream : self.stream;
    return (LVSample){.video=video,.take=take,.session=self.session,.shown=_shown,.takeID=_takeID,
        .loss=LVLossSince(video,rec?_baseStream:(LVStream){0}),.load=_sample.load,
        .uptime=system.systemUptime,.bitrate=rec?_bitrate:0,.monitorLead=lead,
        .outputLatency=_logging && isfinite(lead) ? AVAudioSession.sharedInstance.outputLatency : NAN,.freeBytes=_sample.freeBytes,
        .battery=level>=0 && level<=1 ? lroundf(100*level) : -1,.delayMS=self.delay,
        .charging=state==UIDeviceBatteryStateUnknown ? -1 : state!=UIDeviceBatteryStateUnplugged,
        .lowPower=system.lowPowerModeEnabled,.mjpeg=rec.usesMJPEG,.wide=_face.wide,
        .listening=_sound==LVVideoOnly?LVListenOff:_listening,.sound=_sound,.thermal=system.thermalState};
}

- (NSString *)modeName {
    if (_inactive) return @"background";
    if (_player) return @"playback";
    return @[@"idle",@"preview",@"starting",@"recording",@"saving"][_phase];
}

- (void)event:(NSString *)event {
    if (_logging) [_log log:[self snapshot:NO] mode:self.modeName event:event];
}

- (void)setLogging:(BOOL)enabled {
    NSError *error=nil;
    if (enabled) {
        _logging=[_log start:&error];
        if (_logging) {
            _nextLog=NSProcessInfo.processInfo.systemUptime+5;
            [self event:@"logging_on"];
        } else [self notice:@"Performance logging unavailable" detail:error.localizedDescription ?: @"Check storage."];
    } else {
        [self event:@"logging_off"];
        _logging=NO;
        [_log stop];
    }
    [NSUserDefaults.standardUserDefaults setBool:_logging forKey:@"performanceLogging"];
    [self updateDiagnostics];
}

- (BOOL)observeTake:(LVSample)s {
    if (!s.take.frames) return NO;
    _takePeak=fmax(_takePeak,s.load.peak);
    NSString *reason=LVNewLoss(s,_sample);
    if (!reason) return NO;
    _lastDrop=[NSString stringWithFormat:@"Loss near %.1f s · %@",s.take.duration,reason];
    if (isfinite(s.load.peak)) _lastDrop=[_lastDrop stringByAppendingFormat:@" · CPU peak %.0f%%",s.load.peak];
    return YES;
}

- (void)sampleHealth {
    if (_inactive) return;
    LVSample s=[self snapshot:NO];
    s.load=[_log readLoad];
    s.freeBytes=LVFreeBytes(self.recorder.fileURL.URLByDeletingLastPathComponent.path ?: NSHomeDirectory());
    _rates=LVMeasure(s,_sample);
    BOOL loss=[self observeTake:s];
    if (!_overlay.hidden) _overlay.lines=LVOverlayLines(s,_rates);
    NSMutableArray *warnings=[NSMutableArray array];
    if (LVBatteryWarning(_sample.battery,s.battery))
        [warnings addObject:[NSString stringWithFormat:@"Low battery · %ld%% remaining",(long)s.battery]];
    if (s.thermal>=NSProcessInfoThermalStateSerious && s.thermal>_sample.thermal)
        [warnings addObject:s.thermal==NSProcessInfoThermalStateCritical ? @"Critical heat · Let iPhone cool down" : @"iPhone is getting hot"];
    BOOL low=s.freeBytes>=0 && (s.freeBytes<2*LVReserve || LVRemaining(s)<60);
    if (low && !_warnedStorage) [warnings addObject:@"Storage low · Export or free up space"];
    if (warnings.count) [self flash:[warnings componentsJoinedByString:@"\n"]];
    _warnedStorage=low;
    _sample=s;
    if (self.recorder && !self.recorder.finishing && LVShouldSave(s.battery,s.charging!=0,
        [NSUserDefaults.standardUserDefaults boolForKey:@"saveLowBattery"]))
        [self.recorder finishTake:@"Auto-save triggered at 3% battery or less."];
    if (_logging && _log.failure) {
        [self setLogging:NO];
        [self notice:@"Performance logging stopped" detail:_log.failure];
    } else if (_logging && (loss || s.uptime>=_nextLog)) {
        [_log log:s mode:self.modeName event:loss?@"capture_loss":@"sample"];
        if (s.uptime>=_nextLog) {
            _nextLog+=5;
            if (_nextLog<=s.uptime) _nextLog=s.uptime+5;
        }
    }
    [self tick];
}

- (void)flash:(NSString *)message {
    _toast.text = message;
    _toast.hidden = NO;
    [self.view bringSubviewToFront:_toast];
    [self.view setNeedsLayout];
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,message);
    NSUInteger current = ++_toastID;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        if (self->_toastID == current) self->_toast.hidden = YES;
    });
}

- (void)notice:(NSString *)title detail:(NSString *)message {
    LVSheet *panel = [LVSheet open:title in:self.view];
    [panel note:message];
}

- (void)endBackgroundTask {
    if (_backgroundTask == UIBackgroundTaskInvalid) return;
    [UIApplication.sharedApplication endBackgroundTask:_backgroundTask];
    _backgroundTask = UIBackgroundTaskInvalid;
}

- (void)background:(NSNotification *)note {
    self.fieldCheck=nil;
    [self event:@"background"];
    if (_face.mode) [self event:@"capture_closed"];
    _inactive=YES;
    self.session++;
    [self stopMeter];
    if (self.recorder) {
        if (!_endStream.width) _endStream=self.stream;
        _backgroundTask = [UIApplication.sharedApplication beginBackgroundTaskWithExpirationHandler:^{
            [self endBackgroundTask];
        }];
        [self.recorder stop:@"Recording stopped when AViOS left the foreground."];
    }
    _video.image = nil;
    _face.mode = nil;
    _face.clean = NO;
    UIApplication.sharedApplication.idleTimerDisabled = NO;
    [self refresh];
}

- (void)foreground:(NSNotification *)note {
    _inactive=NO;
    [self connect];
    [self sampleHealth];
    [self event:@"foreground"];
}

- (void)connect {
    NSUInteger session = ++self.session;
    NSString *selection = _selection;
    LVFields fields = _fields;
    dispatch_semaphore_t slots=dispatch_semaphore_create(fields>=LVTopFirst ? 2 : 1);
    __block atomic_ulong previewDrops=0;
    [self update:@"Looking for USB video…" log:@"Scanning USB…" modes:@[]];
    dispatch_async(_usb, ^{
        BOOL (^cancelled)(void) = ^BOOL{ return self.session != session; };
        LVRun(selection, fields, cancelled, ^(NSString *message, NSString *log, NSArray *modes) {
            dispatch_sync(dispatch_get_main_queue(), ^{
                if (cancelled()) return;
                if (self->_face.mode) self.session++;
                [self update:message log:log modes:modes];
            });
        }, ^(CGImageRef image, CMTime hostTime, LVStream stats, double delay) {
            if (cancelled()) return;
            if (image) [self.recorder receive:image at:hostTime];
            BOOL skipped=image && dispatch_semaphore_wait(slots,DISPATCH_TIME_NOW);
            if (skipped) ++previewDrops;
            stats.previewDrops=previewDrops;
            self.stream=stats;
            if (!image) return;
            LVFieldCheck *check=self.fieldCheck;
            if (check) {
                NSString *result=[check inspect:image];
                if (result) dispatch_async(dispatch_get_main_queue(), ^{
                    if (cancelled() || check!=self.fieldCheck) return;
                    self.fieldCheck=nil;
                    self->_fieldResult=result;
                    [self notice:@"Field check" detail:result];
                });
            }
            if (skipped) return;
            CGImageRetain(image);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay*NSEC_PER_SEC)),dispatch_get_main_queue(), ^{
                if (!cancelled() && (!self->_shown || CMTimeCompare(hostTime,self->_lastShown)>0)) {
                    self->_lastShown=hostTime;
                    ++self->_shown;
                    self->_video.image = [UIImage imageWithCGImage:image];
                    if (!self->_face.mode) {
                        self->_face.mode = self->_state.text;
                        self->_fields=stats.fields;
                        UIApplication.sharedApplication.idleTimerDisabled = YES;
                        [self refresh];
                        [self sampleHealth];
                        [self event:@"capture_connected"];
                    }
                } else if (!cancelled()) ++previewDrops;
                CGImageRelease(image);
                dispatch_semaphore_signal(slots);
            });
        });
    });
}

- (void)update:(NSString *)message log:(NSString *)log modes:(NSArray *)modes {
    self.fieldCheck=nil;
    _fieldResult=nil;
    if (_face.mode) [self event:@"capture_disconnected"];
    [self stopMeter];
    if (_face.mode && self.recorder) {
        if (!_endStream.width) _endStream=self.stream;
        [self.recorder stop:@"The video signal was lost."];
    }
    _state.text = message;
    _diagnostics = log.copy;
    self.stream = (LVStream){0};
    _shown = 0;
    _modes = modes;
    if (_selection && modes.count && ![modes containsObject:_selection]) _selection = nil;
    _face.mode = nil;
    _face.clean = NO;
    _video.image = nil;
    UIApplication.sharedApplication.idleTimerDisabled = NO;
    [self refresh];
}

- (void)record {
    if (self.recorder) {
        if (!_endStream.width) _endStream=self.stream;
        [self.recorder finishTake:nil];
        return;
    }
    if (!_video.image || _player) return;
    if (LVShouldSave(_sample.battery,_sample.charging!=0,[NSUserDefaults.standardUserDefaults boolForKey:@"saveLowBattery"])) {
        [self notice:@"Low battery" detail:@"Connect power to start a take. Auto-save at 3% is on in Settings."];
        return;
    }
    _inputIssue = nil;
    self.fieldCheck=nil;
    _baseStream=self.stream;
    _endStream=(LVStream){0};
    _takePeak=NAN;
    _lastDrop=nil;
    [_log readLoad];
    _takeID++;
    _movieBytes=0;
    _bitrate=0;
    _beganTake=NO;
    self.recorder = _meter ?: [self openInput];
    _meter = nil;
    [self.recorder recordWide:_face.wide delayMS:self.delay];
    [self refresh];
}

- (void)inputEnded:(LVRecorder *)input clip:(NSURL *)clip message:(NSString *)message {
    if (!input) return;
    if (input == _meter) {
        _meter = nil;
        _inputIssue = message;
        [self refresh];
        if (_player) [self presentPlayer];
        return;
    }
    if (input != self.recorder) return;
    LVSample last=[self snapshot:YES];
    last.load=[_log readLoad];
    BOOL loss=[self observeTake:last];
    if (last.take.frames && !_beganTake && _logging) [_log log:last mode:@"recording" event:@"record_start"];
    if (loss && _logging) [_log log:last mode:@"recording" event:@"capture_loss"];
    if (_logging) [_log log:last mode:@"saving" event:clip ? @"record_stop" : message ? @"record_error" : @"record_cancel"];
    if (clip) _lastTake = [self takeInfo:last input:input];
    if (!input.inputName) _inputIssue = message;
    if (!input.closed) {
        if (_face.mode && !_player) _meter = input;
        else [input stop:nil];
    }
    self.recorder = nil;
    _face.clean = NO;
    [self refresh];
    [self sampleHealth];
    if (message) [self notice:clip ? @"Clip saved" : @"Recording stopped" detail:message];
    else if (clip) [self flash:_geek ? @"Saved to Clips · See Info for results" : @"Saved to Clips"];
    else [self flash:@"Recording cancelled"];
    [self endBackgroundTask];
}

- (void)photo {
    if (_video.image)
        UIImageWriteToSavedPhotosAlbum(_video.image,self,@selector(saved:error:context:),NULL);
}

- (void)saved:(id)item error:(NSError *)error context:(void *)context {
    if (error) [self notice:@"Could not save" detail:error.localizedDescription];
    else [self flash:@"Saved to Photos"];
}

- (void)videoOptions {
    LVSheet *panel = [LVSheet open:@"Video" in:self.view];
    [panel note:@"Picture shape for preview and recording"];
    for (int i=0;i<2;i++) {
        [panel choice:i ? @"16:9   Widescreen" : @"4:3   Standard" action:^{
            self->_face.wide = i;
            [NSUserDefaults.standardUserDefaults setBool:i forKey:@"widePicture"];
            [self.view setNeedsLayout];
        }].selected = (i == _face.wide);
    }
    if (_face.mode) {
        NSString *name=@[@"Off",@"Top field",@"Bottom field",@"Top first · 2×",@"Bottom first · 2×"][_fields];
        [panel choice:[@"Deinterlacing · " stringByAppendingString:name] action:^{ [self fieldOptions]; }];
    }
    [panel note:_modes.count ? @"USB video mode" : @"Connect a grabber to see its video modes."];
    if (_modes.count) {
        for (NSString *title in [@[@"Automatic"] arrayByAddingObjectsFromArray:_modes]) {
            [panel choice:title action:^{
                self->_selection = [title isEqual:@"Automatic"] ? nil : title;
                self->_fields = LVFieldsOff;
                [self connect];
            }].selected = [title isEqual:(_selection ?: @"Automatic")];
        }
    }
}

- (void)fieldOptions {
    LVSheet *panel=[LVSheet open:@"Deinterlacing" in:self.view];
    [panel note:@"Start with Off. Look for comb teeth along moving edges. Leave progressive video and native 50 or 59.94 fps untouched."];
    if (!_fields) {
        [panel choice:@"Check fields while panning" action:^{
            self.fieldCheck=[LVFieldCheck new];
            [self flash:@"Pan slowly across vertical edges"];
        }];
        if (_fieldResult) [panel note:_fieldResult];
    }
    LVStream stream=self.stream;
    LVFields available=LVMaxFields(stream.interval,stream.interlaceFlags,stream.height);
    NSString *rate=stream.interval==400000 ? @"50p" : @"59.94p";
    NSArray *names=@[@"Off",@"Top field only",@"Bottom field only",
        [@"Top first · " stringByAppendingString:rate],[@"Bottom first · " stringByAppendingString:rate]];
    for (LVFields i=LVFieldsOff;i<=available;i++) {
        [panel choice:names[i] action:^{
            if (self->_fields==i) return;
            self->_fields=i;
            [self connect];
        }].selected=i==_fields;
    }
    [panel note:available==LVBottomFirst ?
        @"Use both fields only for verified interlaced motion. Reverse the order if movement steps backwards. Check FPS, drops and heat before a long take." :
        @"Two-field output needs 25 or 29.97 interlaced frames per second. No extra frames will be inserted."];
}

- (void)monitorOptions {
    LVSheet *panel = [LVSheet open:@"Live monitoring" in:self.view];
    LVRecorder *input = self.recorder ?: _meter;
    [panel note:[@"Live monitoring · " stringByAppendingString:input.listenStatus ?: @"No input"]];
    for (LVListening mode=LVListenOff;mode<=LVAlways;mode++) {
        [panel choice:@[@"Off",@"Headphones only",@"Always on"][mode] action:^{
            self->_listening = mode;
            [NSUserDefaults.standardUserDefaults setInteger:mode forKey:@"monitoring"];
            [self.recorder ?: self->_meter listen:mode];
            [self flash:@[@"Monitoring off",@"Headphones only",@"Always on selected"][mode]];
        }].selected = _listening==mode;
    }
    if (LVRecorder.canConfirmHeadphones) {
        AVAudioSessionPortDescription *out = AVAudioSession.sharedInstance.currentRoute.outputs.firstObject;
        BOOL known = [out.UID isEqual:[NSUserDefaults.standardUserDefaults stringForKey:@"headphoneUID"]];
        [panel note:[@"Current output · " stringByAppendingString:out.portName ?: @"Unknown"]];
        [panel choice:known ? @"Forget these headphones" : @"Confirm output is headphones" action:^{
            [NSUserDefaults.standardUserDefaults setObject:known?nil:out.UID forKey:@"headphoneUID"];
            [self.recorder ?: self->_meter listen:self->_listening];
        }];
    }
    [panel note:@"Use low volume to avoid feedback. Always on follows the iOS output for USB. The iPhone mic requires headphones. Confirm Bluetooth or USB headphones once."];
    if (self.recorder) [panel note:@"The recording input and delay stay fixed until you stop."];
}

- (void)editDelay {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Audio delay"
        message:@"Enter whole milliseconds from −500 to +500. Positive values play the audio later."
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.keyboardType = UIKeyboardTypeNumbersAndPunctuation;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.smartDashesType = UITextSmartDashesTypeNo;
        field.accessibilityLabel = @"Audio delay in milliseconds";
        field.text = @(self.delay).stringValue;
    }];
    __weak UITextField *field = alert.textFields.firstObject;
    UIAlertAction *save = [UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction *action) {
            NSNumber *value=LVParseDelay(field.text);
            if (value) [NSUserDefaults.standardUserDefaults setObject:value forKey:self.delayKey];
            [self tick];
            [self audioOptions];
        }];
    [field addAction:[UIAction actionWithHandler:^(__unused UIAction *action) {
        save.enabled = LVParseDelay(field.text)!=nil;
    }] forControlEvents:UIControlEventEditingChanged];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel
        handler:^(__unused UIAlertAction *action) { [self audioOptions]; }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Reset" style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction *action) {
            [NSUserDefaults.standardUserDefaults removeObjectForKey:self.delayKey];
            [self tick];
            [self audioOptions];
        }]];
    [alert addAction:save];
    alert.preferredAction = save;
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)audioOptions {
    if (self.recorder) { [self monitorOptions]; return; }
    LVSheet *panel = [LVSheet open:@"Audio" in:self.view];
    [panel note:@"Choose an input to check L/R levels, even without a picture. Only Record saves sound."];
    for (LVSound input=LVUSB; input<=LVVideoOnly; input++) {
        [panel choice:@[@"USB Audio",@"iPhone Mic",@"Video Only"][input] action:^{
            [self stopMeter];
            self->_sound = input;
            [NSUserDefaults.standardUserDefaults setInteger:input forKey:@"audioInput"];
            if (!self->_face.mode && input!=LVVideoOnly) self->_meter=[self openInput];
            [self refresh];
            [self audioOptions];
        }].selected = input == _sound;
    }
    if (_sound == LVVideoOnly) return;
    [panel choice:[@"Live monitoring · " stringByAppendingString:@[@"Off",@"Headphones only",@"Always on"][_listening]]
        action:^{ [self monitorOptions]; }];
    [panel audioDelay:self.delay changed:^(NSInteger delay) {
        [NSUserDefaults.standardUserDefaults setInteger:delay forKey:self.delayKey];
        [self tick];
    } edit:^{ [self editDelay]; }];
    [panel note:@"Tap the delay to enter milliseconds. Clap on camera. Add delay for early sound or subtract it for late sound."];
    [panel note:_sound == LVUSB ?
        @"White is left, red is right. For NO INPUT, tap Info or select USB Audio again to retry." :
        @"Records sound around the phone using the built-in microphone."];
}

- (NSString *)takeInfo:(LVSample)s input:(LVRecorder *)rec {
    LVTake take=s.take;
    if (!take.frames) return rec.finishing ? @"Stopping…" : @"Waiting for input…";
    NSString *bitrate=_bitrate>0 ? [NSString stringWithFormat:@"%.2f Mb/s",_bitrate/1e6] : @"Measuring…";
    NSMutableString *text=[NSMutableString stringWithFormat:@"%@ · %.1f s · %@\n%@ · %+.0f ms\n%lu frames · %lu recorder drops",
        rec.usesMJPEG ? @"Motion JPEG" : @"H.264",take.duration,bitrate,rec.inputName ?: @"No audio input",
        (double)self.delay,(unsigned long)take.frames,(unsigned long)take.drops];
    [text appendFormat:@"\n%lu queue full · %lu writer busy · %lu timestamp\n%lu USB missing · %lu invalid · %lu preview skips",
        (unsigned long)take.queueDrops,(unsigned long)LVWriterDrops(take),(unsigned long)take.timestampDrops,
        (unsigned long)s.loss.usb,(unsigned long)s.loss.invalid,(unsigned long)s.loss.preview];
    if (take.frames>1) [text appendFormat:@"\nLongest frame interval %.1f ms at %.2f s\nMax wait %.1f ms · submit %.1f ms",
        take.longestInterval*1000,take.longestAt,take.maxWait*1000,take.maxSubmit*1000];
    if (isfinite(_takePeak)) [text appendFormat:@"\nPeak app CPU %.0f%%",_takePeak];
    if (_lastDrop) [text appendFormat:@"\n%@",_lastDrop];
    if (take.channels) [text appendFormat:@"\n%lu audio drops · %lu gaps",(unsigned long)take.audioDrops,(unsigned long)take.audioGaps];
    if (take.channels && isfinite(take.avDelta)) [text appendFormat:@"\nAudio end − video end · %+.1f ms",take.avDelta*1000];
    if (take.channels && isfinite(take.avTrend)) [text appendFormat:@"\nA/V end trend · %+.1f ms",take.avTrend*1000];
    return text;
}

- (void)selectTheme:(LVTheme)theme {
    LVStyle=theme;
    [NSUserDefaults.standardUserDefaults setInteger:theme forKey:@"theme"];
    self.overrideUserInterfaceStyle=theme==LVLeopard ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    [_face setNeedsDisplay];
    [_counter setNeedsDisplay];
    for (int i=0;i<LVKeyCount;i++) [_keys[i] setNeedsDisplay];
    UIApplication *app=UIApplication.sharedApplication;
    NSString *icon=theme==LVClassic ? nil : theme==LVTiger ? @"Tiger" : @"Leopard";
    if (app.alternateIconName==icon || [app.alternateIconName isEqual:icon]) return;
    if (!app.supportsAlternateIcons) { [self flash:@"Theme applied · Icon change unavailable"]; return; }
    [app setAlternateIconName:icon completionHandler:^(NSError *error) {
        if (error) dispatch_async(dispatch_get_main_queue(), ^{
            [self notice:@"Theme applied · Icon unchanged" detail:error.localizedDescription];
        });
    }];
}

- (void)settings {
    LVSheet *panel=[LVSheet open:@"Settings" in:self.view];
    NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;
    NSArray *themes=@[@"Classic",@"Tiger Light",@"Leopard Dark"];
    [panel choice:[@"Theme & icon · " stringByAppendingString:themes[LVStyle]] action:^{
        LVSheet *styles=[LVSheet open:@"Theme & icon" in:self.view];
        for (LVTheme style=LVClassic;style<=LVLeopard;style++)
            [styles choice:themes[style] action:^{ [self selectTheme:style]; }].selected=style==LVStyle;
    }];
    BOOL steps=[defaults boolForKey:@"delaySteps"];
    [panel choice:steps ? @"±20 ms buttons · On" : @"±20 ms buttons · Off" action:^{
        [defaults setBool:!steps forKey:@"delaySteps"];
        [self settings];
    }].selected=steps;
    BOOL protect=[defaults boolForKey:@"saveLowBattery"];
    [panel choice:protect ? @"Auto-save at 3% · On" : @"Auto-save at 3% · Off" action:^{
        [defaults setBool:!protect forKey:@"saveLowBattery"];
        [self settings];
    }].selected=protect;
    [panel note:@"Warnings at 10% and 5% leave recording running. Auto-save tries to finish your take at 3% or less while unplugged."];
    [panel choice:_logging ? @"Performance Logging · On" : @"Performance Logging · Off" action:^{
        BOOL enable=!self->_logging;
        [self setLogging:enable];
        if (self->_logging==enable) [self settings];
    }].selected=_logging;
    [panel note:@"Logs locally every 5 seconds and on capture events, including new drops. No sound, images or device names are included."];
    for (NSURL *file in @[_log.url,_log.legacyURL]) {
        BOOL legacy=[file isEqual:_log.legacyURL];
        BOOL exists=[NSFileManager.defaultManager fileExistsAtPath:file.path];
        if (legacy && !exists) continue;
        [panel choice:legacy?@"Share 3.0 CSV…":@"Share performance CSV…" action:^{
            [self->_log exportLegacy:legacy completion:^(NSURL *copy, NSError *error) {
                if (copy) [self share:copy temporary:YES];
                else [self notice:@"CSV unavailable" detail:error.localizedDescription];
            }];
        }].enabled=exists;
    }
}

- (void)info {
    LVSheet *panel = [LVSheet open:@"AViOS 3.1" in:self.view];
    [panel choice:_geek ? @"Geek Mode · On" : @"Geek Mode · Off" action:^{
        self->_geek=!self->_geek;
        [NSUserDefaults.standardUserDefaults setBool:self->_geek forKey:@"geekMode"];
        [self updateDiagnostics];
        [self sampleHealth];
        if (self->_geek) [self flash:self->_face.mode ? @"Drag the stats anywhere on the picture" : @"Stats appear when video connects"];
    }].selected=_geek;
    [panel choice:@"Settings" action:^{ [self settings]; }];
    NSString *status;
    [LVRecorder writableClipsDirectory:&status];
    [panel note:status];
    [panel note:[NSString stringWithFormat:@"%@ · Thermal state %@%@",LVCapacity(_counter.reading),
        LVThermalName(_sample.thermal),_logging?@"\nPerformance Logging · On":@""]];
    LVRecorder *rec=self.recorder;
    if (rec) [panel note:[self takeInfo:[self snapshot:NO] input:rec]];
    else if (_lastTake) [panel note:[@"Last recording\n" stringByAppendingString:_lastTake]];
    if (_geek) [panel note:@"Drag the overlay on live video. UI skips affect only the preview. CPU peak uses short samples, with 100% per core. A/V trend compares track ends over time. Check actual sync with a clap. CSV logging is separate."];
    if (_face.mode) {
        LVStream stream=self.stream;
        NSString *(^rate)(double) = ^NSString *(double fps) {
            return isfinite(fps) ? [NSString stringWithFormat:@"%.2f",fps] : @"—";
        };
        [panel note:[NSString stringWithFormat:@"FPS · USB %@ · screen %@ · file %@\n%lu missing USB frames · %lu invalid\nFields · %@",
            rate(_rates.inputFPS),rate(_rates.displayFPS),rate(_rates.recordingFPS),
            (unsigned long)stream.missing,(unsigned long)stream.invalid,
            @[@"Off",@"Top only",@"Bottom only",@"Top first · 2×",@"Bottom first · 2×"][stream.fields]]];
    }
    if (_inputIssue) [panel note:_inputIssue];
    else if (_meter) {
        [self tick];
        LVReading reading = _counter.reading;
        [panel note:[NSString stringWithFormat:@"%@\n%@",LVInputLabel(_sound,reading.input),
            _meter.inputName ?: @"Checking the selected audio input…"]];
        if (reading.input==LVQuiet) [panel note:@"Audio samples are arriving. Check the camera’s AUDIO OUT and both RCA leads if the meters stay low."];
        if (reading.input==LVMissing) [panel note:@"Audio samples stopped. Select the input again in Audio."];
    }
    [panel note:_diagnostics ?: @"No USB details yet."];
    if (_fieldResult) [panel note:_fieldResult];
    [panel note:@"Tap the picture for full screen. Tap the compact LCD to swap time and levels. D counts dropped frames. Remaining time is an estimate."];
}

- (void)share:(NSURL *)url temporary:(BOOL)temporary {
    UIActivityViewController *share=[[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
    LVButton *source=_keys[temporary?LVInfo:LVClips];
    share.popoverPresentationController.sourceView=source;
    share.popoverPresentationController.sourceRect=source.bounds;
    share.completionWithItemsHandler=^(__unused UIActivityType type, __unused BOOL completed,
            __unused NSArray *items, NSError *error) {
        if (temporary) [NSFileManager.defaultManager removeItemAtURL:url error:nil];
        if (error) [self notice:@"Could not share" detail:error.localizedDescription];
    };
    [self presentViewController:share animated:YES completion:nil];
}

- (void)clips {
    LVSheet *panel = [LVSheet open:@"Clips" in:self.view];
    NSArray<NSURL *> *files = LVRecorder.clips;
    if (!files.count) {
        NSString *status;
        [panel note:[LVRecorder writableClipsDirectory:&status] ?
            @"No clips yet. Connect a camera, then press Record. Tap Stop to save a movie here." : status];
        return;
    }
    for (NSURL *url in files) {
        NSDictionary *data = [url resourceValuesForKeys:@[NSURLFileSizeKey] error:nil];
        NSString *size = [NSByteCountFormatter stringFromByteCount:[data[NSURLFileSizeKey] longLongValue]
            countStyle:NSByteCountFormatterCountStyleFile];
        NSString *stamp = LVClipStamp(url);
        [panel choice:[NSString stringWithFormat:@"%@   %@",stamp,size] action:^{ [self showClip:url size:size]; }];
    }
    [panel note:@"Select a clip to play, save, share or delete it. Export your clips before uninstalling."];
}

- (void)showClip:(NSURL *)url size:(NSString *)size {
    LVSheet *panel = [LVSheet open:@"Movie" in:self.view];
    [panel note:[NSString stringWithFormat:@"%@\n%@",url.lastPathComponent,size]];
    [panel choice:@"Play" action:^{
        self->_player = [UIDocumentInteractionController interactionControllerWithURL:url];
        self->_player.delegate = self;
        [self refresh];
        if (self->_meter) [self->_meter stop:nil];
        else [self presentPlayer];
    }];
    [panel choice:@"Save to Photos" action:^{
        if (UIVideoAtPathIsCompatibleWithSavedPhotosAlbum(url.path))
            UISaveVideoAtPathToSavedPhotosAlbum(url.path,self,@selector(saved:error:context:),NULL);
        else [self notice:@"Photos unavailable" detail:@"Use Share to keep this movie in Files."];
    }];
    [panel choice:@"Share or Save to Files" action:^{ [self share:url temporary:NO]; }];
    [panel choice:@"Delete…" action:^{
        LVSheet *confirm = [LVSheet open:@"Delete clip?" in:self.view];
        [confirm note:[NSString stringWithFormat:@"%@\nThis permanently removes the local movie. Exported copies are kept.",url.lastPathComponent]];
        [confirm choice:@"Cancel" action:^{ [self clips]; }];
        [confirm choice:@"Delete permanently" action:^{
            NSError *error;
            if (![NSFileManager.defaultManager removeItemAtURL:url error:&error])
                [self notice:@"Could not delete" detail:error.localizedDescription];
            else [self clips];
        }];
    }];
}

- (void)presentPlayer {
    [AVAudioSession.sharedInstance setCategory:AVAudioSessionCategoryPlayback error:nil];
    if (![_player presentPreviewAnimated:YES]) {
        _player = nil;
        [self refresh];
        [self notice:@"Preview unavailable" detail:@"Use Share to open the movie in another player."];
    }
}

- (void)documentInteractionControllerDidEndPreview:(UIDocumentInteractionController *)controller {
    _player = nil;
    [self refresh];
}

- (UIViewController *)documentInteractionControllerViewControllerForPreview:(UIDocumentInteractionController *)controller {
    return self;
}
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation AppDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [Monitor new];
    [self.window makeKeyAndVisible];
    return YES;
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(AppDelegate.class));
    }
}
