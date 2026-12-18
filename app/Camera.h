#import <Foundation/Foundation.h>
#import "Frame.h"
#import <CoreMedia/CoreMedia.h>

@interface LVMode : NSObject
@property (nonatomic) uvc_stream_ctrl_t control;
@property (nonatomic, copy) NSString *title;
@property (nonatomic) NSInteger priority;
+ (NSArray<LVMode *> *)fromFormats:(const uvc_format_desc_t *)formats;
@end

typedef struct {
    NSUInteger received, missing, invalid, previewDrops;
    double decodeSeconds, fieldSeconds;
    unsigned width, height, interval;
    enum uvc_frame_format format;
    uint8_t interlaceFlags;
    LVFields fields;
} LVStream;

// A rejected live frame publishes its counters with a null image.
typedef void (^LVDisplay)(CGImageRef image, CMTime hostTime, LVStream stats, double displayDelay);
typedef void (^LVStatus)(NSString *message, NSString *log, NSArray<NSString *> *modes);

void LVRun(NSString *selection, LVFields fields, BOOL (^cancelled)(void), LVStatus status, LVDisplay display);
