#import "Camera.h"
#import "Recorder.h"

typedef struct { double app, peak, system; } LVLoad;
typedef struct { NSUInteger usb, invalid, preview; } LVLoss;

typedef struct {
    LVStream video;
    LVTake take;
    LVLoss loss;
    LVLoad load;
    NSUInteger session, shown, takeID;
    double uptime, bitrate, outputLatency, monitorLead;
    int64_t freeBytes;
    NSInteger battery, delayMS, charging;
    BOOL lowPower, mjpeg, wide;
    LVListening listening;
    LVSound sound;
    NSProcessInfoThermalState thermal;
} LVSample;

typedef struct {
    double inputFPS, displayFPS, recordingFPS, decodeMS, fieldMS, submitMS;
} LVRates;

LVRates LVMeasure(LVSample current, LVSample previous);
LVLoss LVLossSince(LVStream stream, LVStream baseline);
NSUInteger LVWriterDrops(LVTake take);
NSString *LVNewLoss(LVSample current, LVSample previous);
NSArray<NSString *> *LVOverlayLines(LVSample sample, LVRates rates);
double LVRemaining(LVSample sample);
NSInteger LVBatteryWarning(NSInteger previous, NSInteger current);
BOOL LVShouldSave(NSInteger percent, BOOL charging, BOOL enabled);
NSString *LVThermalName(NSProcessInfoThermalState state);

@interface LVPerformance : NSObject
@property (atomic, readonly, copy) NSString *failure;
@property (nonatomic, readonly) NSURL *url, *legacyURL;
- (instancetype)initWithDirectory:(NSURL *)directory;
- (void)setSampling:(BOOL)enabled;
- (LVLoad)readLoad;
- (BOOL)start:(NSError **)error;
- (void)log:(LVSample)sample mode:(NSString *)mode event:(NSString *)event;
- (void)stop;
- (void)exportLegacy:(BOOL)legacy completion:(void (^)(NSURL *copy, NSError *error))completion;
@end
