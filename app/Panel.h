#import "Recorder.h"

typedef NS_ENUM(NSInteger, LVPhase) { LVNoSignal, LVStandby, LVStarting, LVRecording, LVFinishing };
typedef NS_ENUM(NSInteger, LVInputState) { LVSignal, LVQuiet, LVWaiting, LVMissing, LVOffline };
typedef NS_ENUM(NSInteger, LVKey) { LVRecord, LVStill, LVClips, LVConnect, LVVideo, LVAudio, LVInfo, LVKeyCount };

typedef struct {
    CGRect title, bezel, picture, status, counter, keys[LVKeyCount];
    BOOL landscape;
} LVLayout;

typedef struct {
    LVPhase phase;
    LVSound sound;
    LVInputState input;
    NSInteger delayMS;
    NSUInteger seconds;
    float left, right;
    BOOL mjpeg;
} LVReading;

LVLayout LVArrange(CGSize size, BOOL wide, BOOL clean);
NSString *LVKeyName(LVKey key, LVPhase phase);
NSString *LVInputLabel(LVSound source, LVInputState state);
void LVDrawPanel(CGContextRef ctx, CGRect bounds, LVLayout layout, NSString *mode, BOOL wide);
void LVDrawCounter(CGContextRef ctx, CGRect bounds, LVReading reading);
void LVDrawKey(CGContextRef ctx, CGRect rect, NSString *title, NSInteger key, BOOL down, BOOL disabled);
void LVDrawWindow(CGContextRef ctx, CGRect bounds, NSString *title);
void LVDrawCamera(CGContextRef ctx, CGRect rect, BOOL inverse);
void LVDrawIcon(CGContextRef ctx, CGFloat width);
