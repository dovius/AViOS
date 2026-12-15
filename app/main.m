#import "Camera.h"
#import "Controls.h"
#import <AVFAudio/AVAudioSession.h>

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

@interface LVCounter : UIView
@property (nonatomic) LVReading reading;
@end
@implementation LVCounter
- (void)drawRect:(CGRect)rect { LVDrawCounter(UIGraphicsGetCurrentContext(),self.bounds,_reading); }
@end

@interface Monitor : UIViewController <UIDocumentInteractionControllerDelegate>
@property (atomic) NSUInteger session;
@property (atomic, strong) LVRecorder *recorder;
@end

@implementation Monitor {
    dispatch_queue_t _usb;
    dispatch_semaphore_t _screenSlot;
    LVFace *_face;
    LVCounter *_counter;
    UIImageView *_video;
    UIControl *_tap;
    UILabel *_state, *_toast;
    LVButton *_keys[LVKeyCount];
    LVSound _sound;
    LVPhase _phase;
    LVRecorder *_meter;
    NSString *_inputIssue;
    NSTimer *_timer;
    NSArray<NSString *> *_modes;
    NSString *_diagnostics, *_selection, *_lastTake;
    UIBackgroundTaskIdentifier _backgroundTask;
    UIDocumentInteractionController *_player;
    NSUInteger _toastID;
}

- (BOOL)prefersStatusBarHidden { return YES; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
    self.view.backgroundColor = UIColor.blackColor;
    _backgroundTask = UIBackgroundTaskInvalid;
    _usb = dispatch_queue_create("lt.gytukas.liveviewusb.usb",DISPATCH_QUEUE_SERIAL);
    _screenSlot = dispatch_semaphore_create(1);
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSInteger audio = [defaults integerForKey:@"audioInput"];
    _sound = audio >= LVUSB && audio <= LVVideoOnly ? audio : LVUSB;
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
    _state = [UILabel new];
    _state.numberOfLines = 0;
    _state.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    _state.textAlignment = NSTextAlignmentCenter;
    _state.textColor = UIColor.whiteColor;
    [_face addSubview:_state];
    _counter = [LVCounter new];
    _counter.isAccessibilityElement = YES;
    _counter.accessibilityLabel = @"Recorder";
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
    [_face addSubview:_toast];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(background:) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [center addObserver:self selector:@selector(foreground:) name:UIApplicationWillEnterForegroundNotification object:nil];
    [self connect];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    _face.frame = UIEdgeInsetsInsetRect(self.view.bounds,self.view.safeAreaInsets);
    LVLayout lay = LVArrange(_face.bounds.size,_face.wide,_face.clean);
    _face.layout = lay;
    _counter.frame = lay.counter;
    _counter.hidden = _face.clean;
    _video.frame = lay.picture;
    _tap.frame = _face.clean ? _face.bounds : lay.picture;
    _tap.hidden = !_face.mode;
    _tap.accessibilityLabel = _face.clean ? @"Show controls" : @"Full screen";
    _state.hidden = _face.mode != nil;
    _state.frame = CGRectMake(lay.bezel.origin.x+18,CGRectGetMidY(lay.bezel)+1,MAX(0,lay.bezel.size.width-36),84);
    _toast.frame = CGRectMake(CGRectGetMidX(lay.picture)-123,CGRectGetMaxY(lay.picture)-50,246,36);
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
    return input;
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
        _timer = [NSTimer scheduledTimerWithTimeInterval:1./15 repeats:YES block:^(__unused NSTimer *timer) {
            [owner tick];
        }];
    }
    _phase = !recorder ? (live ? LVStandby : LVNoSignal) :
        recorder.finishing ? LVFinishing : recorder.started ? LVRecording : LVStarting;
    for (int i=0;i<LVKeyCount;i++) {
        _keys[i].caption = LVKeyName(i,_phase);
        _keys[i].enabled = !_player && (i==LVInfo || !recorder);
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
    NSUInteger seconds = (NSUInteger)rec.elapsed;
    LVRecorder *input = rec ?: _meter;
    LVLevels levels = input ? input.levels : (LVLevels){0};
    BOOL stale = levels.updated && NSProcessInfo.processInfo.systemUptime-levels.updated > 1;
    LVInputState state = _inputIssue || stale ? LVMissing : !input ? LVOffline :
        !levels.updated ? LVWaiting : MAX(levels.left,levels.right)>0.03f ? LVSignal : LVQuiet;
    _counter.reading = (LVReading){.phase=_phase,.sound=_sound,.input=state,.delayMS=self.delay,
        .seconds=seconds,.left=stale?0:levels.left,.right=stale?0:levels.right,.mjpeg=rec.usesMJPEG};
    _counter.accessibilityValue = [NSString stringWithFormat:@"%@, %lu seconds, %@, %@",
        @[@"Idle",@"Ready",@"Starting",@"Recording",@"Saving"][_phase],(unsigned long)seconds,
        @[@"USB audio",@"iPhone microphone",@"Video only"][_sound],LVInputLabel(_sound,state)];
    [_counter setNeedsDisplay];
}

- (void)flash:(NSString *)message {
    _toast.text = message;
    _toast.hidden = NO;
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
    self.session++;
    [self stopMeter];
    if (self.recorder) {
        _backgroundTask = [UIApplication.sharedApplication beginBackgroundTaskWithExpirationHandler:^{
            [self endBackgroundTask];
        }];
        [self.recorder stop:@"Recording stopped when LiveView left the foreground."];
    }
    _video.image = nil;
    _face.mode = nil;
    _face.clean = NO;
    UIApplication.sharedApplication.idleTimerDisabled = NO;
    [self refresh];
}

- (void)foreground:(NSNotification *)note { [self connect]; }

- (void)connect {
    NSUInteger session = ++self.session;
    NSString *selection = _selection;
    [self update:@"Looking for USB video…" log:@"Scanning USB…" modes:@[]];
    dispatch_async(_usb, ^{
        BOOL (^cancelled)(void) = ^BOOL{ return self.session != session; };
        LVRun(selection, cancelled, ^(NSString *message, NSString *log, NSArray *modes) {
            dispatch_sync(dispatch_get_main_queue(), ^{
                if (!cancelled()) [self update:message log:log modes:modes];
            });
        }, ^(CGImageRef image, CMTime hostTime) {
            if (cancelled()) return;
            [self.recorder receive:image at:hostTime];
            if (dispatch_semaphore_wait(self->_screenSlot,DISPATCH_TIME_NOW)) return;
            CGImageRetain(image);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!cancelled()) {
                    self->_video.image = [UIImage imageWithCGImage:image];
                    if (!self->_face.mode) {
                        self->_face.mode = self->_state.text;
                        UIApplication.sharedApplication.idleTimerDisabled = YES;
                        [self refresh];
                    }
                }
                CGImageRelease(image);
                dispatch_semaphore_signal(self->_screenSlot);
            });
        });
    });
}

- (void)update:(NSString *)message log:(NSString *)log modes:(NSArray *)modes {
    [self stopMeter];
    if (_face.mode && self.recorder) [self.recorder stop:@"The video signal was lost."];
    _state.text = message;
    _diagnostics = log.copy;
    _modes = modes;
    if (_selection && modes.count && ![modes containsObject:_selection]) _selection = nil;
    _face.mode = nil;
    _face.clean = NO;
    _video.image = nil;
    UIApplication.sharedApplication.idleTimerDisabled = NO;
    [self refresh];
}

- (void)record {
    if (self.recorder) { [self.recorder stop:nil]; return; }
    if (!_video.image || _player) return;
    _inputIssue = nil;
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
    if (clip) _lastTake = [self takeInfo:input];
    if (!input.inputName) _inputIssue = message;
    self.recorder = nil;
    _face.clean = NO;
    [self refresh];
    if (message) [self notice:clip ? @"Clip saved" : @"Recording stopped" detail:message];
    else if (clip) [self flash:@"Saved to Clips"];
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
    [panel note:_modes.count ? @"USB video mode" : @"Connect a grabber to see its video modes."];
    if (_modes.count) {
        for (NSString *title in [@[@"Automatic"] arrayByAddingObjectsFromArray:_modes]) {
            [panel choice:title action:^{
                self->_selection = [title isEqual:@"Automatic"] ? nil : title;
                [self connect];
            }].selected = [title isEqual:(_selection ?: @"Automatic")];
        }
    }
}

- (void)audioOptions {
    LVSheet *panel = [LVSheet open:@"Audio" in:self.view];
    [panel note:@"L/R meters show live levels with a picture connected. Sound is saved only after you press Record."];
    for (LVSound input=LVUSB; input<=LVVideoOnly; input++) {
        [panel choice:@[@"USB Audio",@"iPhone Mic",@"Video Only"][input] action:^{
            [self stopMeter];
            self->_sound = input;
            [NSUserDefaults.standardUserDefaults setInteger:input forKey:@"audioInput"];
            [self refresh];
            [self audioOptions];
        }].selected = input == _sound;
    }
    if (_sound == LVVideoOnly) return;
    [panel note:_sound == LVUSB ?
        @"White is left, red is right. USB QUIET means the input is live but very quiet. For NO INPUT, tap Info or select USB Audio again to retry." :
        @"Records sound around the phone using the built-in microphone."];
    [panel note:@"Audio delay"];
    [panel audioDelay:self.delay changed:^(NSInteger delay) {
        [NSUserDefaults.standardUserDefaults setInteger:delay forKey:self.delayKey];
        [self tick];
    }];
    [panel note:@"Clap on camera. If you hear it early, add delay. If you hear it late, subtract delay. Tap the number to reset."];
}

- (NSString *)takeInfo:(LVRecorder *)rec {
    if (!rec.started) return rec.finishing ? @"Stopping…" : @"Waiting for input…";
    return [NSString stringWithFormat:@"%@\n%@ · %+.0f ms\n%lu frames skipped by the recorder",
        rec.usesMJPEG ? @"Motion JPEG" : @"H.264",rec.inputName ?: @"No audio input",
        (double)self.delay,(unsigned long)rec.drops];
}

- (void)info {
    LVSheet *panel = [LVSheet open:@"LiveView USB 2.1" in:self.view];
    NSString *status;
    [LVRecorder writableClipsDirectory:&status];
    [panel note:status];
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
    if (self.recorder) [panel note:[self takeInfo:self.recorder]];
    else if (_lastTake) [panel note:[@"Last recording\n" stringByAppendingString:_lastTake]];
    [panel note:@"Tap the picture for full screen. Still saves a photo. Movies stay in Clips until you export or delete them."];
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
        NSString *stamp = [[url.lastPathComponent stringByDeletingPathExtension] substringFromIndex:9];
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
    [panel choice:@"Share or Save to Files" action:^{
        UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[url]
            applicationActivities:nil];
        share.popoverPresentationController.sourceView = self->_keys[LVClips];
        share.popoverPresentationController.sourceRect = self->_keys[LVClips].bounds;
        [self presentViewController:share animated:YES completion:nil];
    }];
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
