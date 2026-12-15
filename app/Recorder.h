#import "Movie.h"

typedef NS_ENUM(NSInteger, LVSound) { LVUSB, LVMicrophone, LVVideoOnly };
typedef struct { float left, right; NSTimeInterval updated; } LVLevels;

@interface LVRecorder : NSObject
@property (atomic, readonly) BOOL started, finishing, usesMJPEG;
@property (atomic, readonly) LVLevels levels;
@property (atomic, readonly) NSTimeInterval elapsed;
@property (atomic, readonly, copy) NSString *inputName;
@property (atomic, readonly) NSUInteger drops;
+ (NSURL *)writableClipsDirectory:(NSString **)status;
+ (NSArray<NSURL *> *)clips;
- (void)monitor:(LVSound)source completion:(void (^)(NSURL *clip, NSString *message))completion;
- (void)recordWide:(BOOL)wide delayMS:(NSInteger)delay;
- (void)receive:(CGImageRef)image at:(CMTime)hostTime;
- (void)stop:(NSString *)message;
@end
