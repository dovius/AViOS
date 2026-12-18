#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#include <libuvc/libuvc.h>

CGImageRef LVCreateImage(uvc_frame_t *frame) CF_RETURNS_RETAINED;

typedef NS_ENUM(NSInteger, LVFields) { LVFieldsOff, LVTop, LVBottom, LVTopFirst, LVBottomFirst };
LVFields LVMaxFields(uint32_t interval, uint8_t flags, unsigned height);
BOOL LVCreateFields(CGImageRef image, LVFields order, CGImageRef *first, CGImageRef *second);

@interface LVFieldCheck : NSObject
- (NSString *)inspect:(CGImageRef)image;
@end
