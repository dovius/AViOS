#import "Movie.h"

typedef NS_ENUM(NSInteger, LVSound) { LVUSB, LVMicrophone, LVVideoOnly };
typedef NS_ENUM(NSInteger, LVListening) { LVListenOff, LVHeadphones, LVAlways };
typedef struct { float left, right; NSTimeInterval updated; } LVLevels;
typedef struct {
    NSUInteger frames, drops, queueDrops, timestampDrops, audioDrops, audioGaps, channels, bits;
    double sampleRate, duration, avDelta, avTrend, encodeSeconds, longestInterval, longestAt, maxWait, maxSubmit;
    NSTimeInterval startedAt, stoppedAt;
} LVTake;

enum { LVReserve = 128 * 1024 * 1024 };
int64_t LVFreeBytes(NSString *path);
NSString *LVClipStamp(NSURL *url);

@interface LVRecorder : NSObject
@property (atomic, readonly) BOOL started, finishing, usesMJPEG, closed;
@property (atomic, readonly) LVLevels levels;
@property (atomic, readonly) LVTake take;
@property (atomic, readonly) NSURL *fileURL;
@property (atomic, readonly) NSTimeInterval elapsed;
@property (atomic, readonly) NSTimeInterval monitorLead;
@property (atomic, readonly, copy) NSString *inputName, *listenStatus;
+ (NSURL *)writableClipsDirectory:(NSString **)status;
+ (NSArray<NSURL *> *)clips;
+ (BOOL)canConfirmHeadphones;
- (void)monitor:(LVSound)source completion:(void (^)(NSURL *clip, NSString *message))completion;
- (void)listen:(LVListening)mode;
- (void)recordWide:(BOOL)wide delayMS:(NSInteger)delay;
- (void)receive:(CGImageRef)image at:(CMTime)hostTime;
- (void)finishTake:(NSString *)message;
- (void)stop:(NSString *)message;
@end
