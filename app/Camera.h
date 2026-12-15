#import <Foundation/Foundation.h>
#import "Frame.h"
#import <CoreMedia/CoreMedia.h>

@interface LVMode : NSObject
@property (nonatomic) uvc_stream_ctrl_t control;
@property (nonatomic, copy) NSString *title;
@property (nonatomic) NSInteger priority;
+ (NSArray<LVMode *> *)fromFormats:(const uvc_format_desc_t *)formats;
@end

typedef void (^LVDisplay)(CGImageRef image, CMTime hostTime);
typedef void (^LVStatus)(NSString *message, NSString *log, NSArray<NSString *> *modes);

void LVRun(NSString *selection, BOOL (^cancelled)(void), LVStatus status, LVDisplay display);
