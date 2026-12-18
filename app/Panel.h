#import "Recorder.h"

typedef NS_ENUM(NSInteger, LVPhase) { LVNoSignal, LVStandby, LVStarting, LVRecording, LVFinishing };
typedef NS_ENUM(NSInteger, LVInputState) { LVSignal, LVQuiet, LVWaiting, LVMissing, LVOffline };
typedef NS_ENUM(NSInteger, LVKey) { LVRecord, LVStill, LVClips, LVConnect, LVVideo, LVAudio, LVInfo, LVKeyCount };
typedef NS_ENUM(NSInteger, LVTheme) { LVClassic, LVTiger, LVLeopard };
extern LVTheme LVStyle;

typedef struct {
    CGRect title, bezel, picture, status, counter, keys[LVKeyCount];
    BOOL landscape, compact;
} LVLayout;

typedef struct {
    LVPhase phase;
    LVSound sound;
    LVInputState input;
    NSInteger delayMS;
    NSUInteger seconds;
    float left, right;
    BOOL mjpeg, showMeters, charging, lowPower;
    NSInteger battery;
    int64_t freeBytes;
    double remaining, fps;
    NSUInteger drops;
} LVReading;

LVLayout LVArrange(CGSize size, BOOL wide, BOOL clean);
CGRect LVOverlayFrame(LVLayout layout, CGPoint position);
CGPoint LVOverlayPosition(CGRect picture, CGRect frame);
void LVDrawOverlay(CGContextRef ctx, CGRect bounds, NSArray<NSString *> *lines);
NSString *LVKeyName(LVKey key, LVPhase phase);
NSString *LVInputLabel(LVSound source, LVInputState state);
NSNumber *LVParseDelay(NSString *text);
NSString *LVCapacity(LVReading reading);
void LVDrawPanel(CGContextRef ctx, CGRect bounds, LVLayout layout, NSString *mode, BOOL wide);
void LVDrawCounter(CGContextRef ctx, CGRect bounds, LVReading reading);
void LVDrawKey(CGContextRef ctx, CGRect rect, NSString *title, NSInteger key, BOOL down, BOOL disabled);
void LVDrawWindow(CGContextRef ctx, CGRect bounds, NSString *title);
void LVDrawCamera(CGContextRef ctx, CGRect rect, BOOL inverse);
