// Exercise the UIKit overlay offscreen, with a simulated pan and in-memory preferences.
#import "Controls.h"
#import <QuartzCore/QuartzCore.h>
#include <assert.h>

static NSString *position;
@interface TestDefaults : NSObject
@end
@implementation TestDefaults
+ (instancetype)standardUserDefaults { return [TestDefaults new]; }
- (NSString *)stringForKey:(NSString *)k { assert([k isEqual:@"geekPosition"]); return position; }
- (void)setObject:(id)val forKey:(NSString *)k { assert([k isEqual:@"geekPosition"]); position=[val copy]; }
- (BOOL)boolForKey:(NSString *)k { return NO; }
@end
#define NSUserDefaults TestDefaults
#import "../app/Controls.m"

@interface TestPan : UIPanGestureRecognizer
@property CGPoint movement;
@property UIGestureRecognizerState phase;
@end
@implementation TestPan
- (UIGestureRecognizerState)state { return self.phase; }
- (CGPoint)translationInView:(UIView *)view { return self.movement; }
@end

static NSData *snapshot(UIView *v) {
    UIGraphicsBeginImageContextWithOptions(v.bounds.size, NO, 2);
    [v.layer renderInContext:UIGraphicsGetCurrentContext()];
    NSData *data=UIImagePNGRepresentation(UIGraphicsGetImageFromCurrentImageContext());
    UIGraphicsEndImageContext();
    assert(data.length);
    return data;
}

int main(void) {
    @autoreleasepool {
        UIView *screen=[[UIView alloc] initWithFrame:CGRectMake(0,0,667,375)];
        LVLayout layout=LVArrange(screen.bounds.size,NO,NO);
        UIImageView *picture=[[UIImageView alloc] initWithFrame:layout.picture];
        picture.backgroundColor=UIColor.blueColor;
        [screen addSubview:picture];
        UIControl *tap=[[UIControl alloc] initWithFrame:layout.picture];
        [screen addSubview:tap];
        NSData *raw=snapshot(picture);
        NSData *clean=snapshot(screen);
        LVOverlay *hud=[LVOverlay new];
        [screen addSubview:hud];
        hud.layout=layout;
        hud.lines=@[@"REC 02:10 · 3250 fr · nominal",@"FPS USB 25  UI 25  REC 25",
            @"CPU App 71%  peak 118%  sys 45%",@"DROP USB 0  bad 0  REC 1  UI 3",@"A/V Trend +4 ms  ·  0 audio gaps"];
        assert(hud.gestureRecognizers.count==1 && hud.isAccessibilityElement);
        assert([hud.accessibilityValue containsString:@"peak 118%"]);
        assert([screen hitTest:hud.center withEvent:nil]==hud);
        assert([screen hitTest:CGPointMake(400,300) withEvent:nil]==tap);
        NSData *shown=snapshot(screen);
        assert(raw && [snapshot(picture) isEqual:raw] && ![shown isEqual:clean]);
        CGRect initial=hud.frame;
        TestPan *pan=[TestPan new];
        pan.phase=UIGestureRecognizerStateBegan;
        [hud panOverlay:pan];
        pan.phase=UIGestureRecognizerStateChanged;
        pan.movement=CGPointMake(45,76);
        [hud panOverlay:pan];
        assert(CGRectEqualToRect(hud.frame,CGRectOffset(initial,45,76)) && !position);
        pan.phase=UIGestureRecognizerStateEnded;
        pan.movement=CGPointMake(800,800);
        [hud panOverlay:pan];
        assert(CGRectContainsRect(layout.picture,hud.frame) && position);
        LVOverlay *restored=[LVOverlay new];
        restored.layout=layout;
        assert(CGRectEqualToRect(restored.frame,hud.frame));
        for (int i=0;i<8;i++) {
            restored.layout=LVArrange(i%2?CGSizeMake(667,375):CGSizeMake(375,667),YES,YES);
            if(i<4) [restored accessibilityIncrement]; else [restored accessibilityDecrement];
            assert(CGRectContainsRect(restored.layout.picture,restored.frame));
            assert(!CGRectIntersectsRect(restored.layout.keys[LVRecord],restored.frame));
        }
        assert([snapshot(picture) isEqual:raw]);
        hud.hidden=YES;
        assert([snapshot(screen) isEqual:clean]);
        assert([screen hitTest:hud.center withEvent:nil]==tap);
        puts("OK   UIKit offscreen overlay, gesture motion, hit tests, accessibility, restore, live image isolation");
    }
}
