#import <Foundation/Foundation.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreGraphics/CoreGraphics.h>

// Both inputs use CMClockGetHostTimeClock(). Call on a single serial queue.
@interface LVMovie : NSObject
@property (nonatomic, readonly) NSURL *url;
@property (nonatomic, readonly) NSUInteger videoFrames, audioBuffers, droppedFrames;
@property (nonatomic, readonly) NSTimeInterval elapsed;
@property (nonatomic, readonly) BOOL usesMJPEG;
- (instancetype)initWithURL:(NSURL *)url wide:(BOOL)wide channels:(NSUInteger)channels delayMS:(NSInteger)delay;
- (NSString *)appendImage:(CGImageRef)image at:(CMTime)hostTime;
- (NSString *)appendAudio:(CMSampleBufferRef)sample at:(CMTime)hostTime;
- (void)finish:(void (^)(NSString *error))completion;
@end
