#import <UIKit/UIKit.h>
#import "Panel.h"

@interface LVButton : UIControl
@property (nonatomic) LVKey key;
@property (nonatomic, copy) NSString *caption;
@end

@interface LVOverlay : UIView
@property (nonatomic, copy) NSArray<NSString *> *lines;
@property (nonatomic) LVLayout layout;
@end

@interface LVSheet : UIView
+ (instancetype)open:(NSString *)title in:(UIView *)view;
- (void)note:(NSString *)text;
- (LVButton *)choice:(NSString *)title action:(dispatch_block_t)action;
- (void)audioDelay:(NSInteger)ms changed:(void (^)(NSInteger value))changed edit:(dispatch_block_t)edit;
@end
