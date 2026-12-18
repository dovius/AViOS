#import "Controls.h"

@implementation LVButton
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = UIColor.clearColor;
        self.contentMode = UIViewContentModeRedraw;
        _key = LVKeyCount;
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitButton;
    }
    return self;
}
- (void)setCaption:(NSString *)caption {
    _caption = caption.copy;
    self.accessibilityLabel = caption;
    [self setNeedsDisplay];
}
- (void)setHighlighted:(BOOL)value { [super setHighlighted:value]; [self setNeedsDisplay]; }
- (void)setSelected:(BOOL)value {
    [super setSelected:value];
    if (value) self.accessibilityTraits |= UIAccessibilityTraitSelected;
    else self.accessibilityTraits &= ~UIAccessibilityTraitSelected;
    [self setNeedsDisplay];
}
- (void)setEnabled:(BOOL)value {
    [super setEnabled:value];
    self.accessibilityTraits = UIAccessibilityTraitButton | (value ? 0 : UIAccessibilityTraitNotEnabled);
    [self setNeedsDisplay];
}
- (void)drawRect:(CGRect)rect {
    LVDrawKey(UIGraphicsGetCurrentContext(),self.bounds,self.caption ?: @"",self.key,
        self.highlighted || self.selected,!self.enabled);
}
@end

@implementation LVOverlay {
    CGPoint _position;
    CGRect _start;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self=[super initWithFrame:frame])) {
        self.backgroundColor=UIColor.clearColor;
        self.opaque=NO;
        self.isAccessibilityElement=YES;
        self.accessibilityLabel=@"Geek Mode";
        self.accessibilityTraits=UIAccessibilityTraitAdjustable;
        self.accessibilityHint=@"Swipe up or down to move to another corner.";
        NSString *saved=[NSUserDefaults.standardUserDefaults stringForKey:@"geekPosition"];
        if (saved) _position=CGPointFromString(saved);
        [self addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(panOverlay:)]];
    }
    return self;
}

- (void)setLayout:(LVLayout)layout {
    _layout=layout;
    self.frame=LVOverlayFrame(layout,_position);
}

- (void)setLines:(NSArray<NSString *> *)lines {
    _lines=lines.copy;
    self.accessibilityValue=[lines componentsJoinedByString:@". "];
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    if (_lines.count) LVDrawOverlay(UIGraphicsGetCurrentContext(),self.bounds,_lines);
}

- (void)savePosition {
    [NSUserDefaults.standardUserDefaults setObject:NSStringFromCGPoint(_position) forKey:@"geekPosition"];
}

- (void)panOverlay:(UIPanGestureRecognizer *)pan {
    if (pan.state==UIGestureRecognizerStateBegan) _start=self.frame;
    CGPoint delta=[pan translationInView:self.superview];
    _position=LVOverlayPosition(_layout.picture,CGRectOffset(_start,delta.x,delta.y));
    self.frame=LVOverlayFrame(_layout,_position);
    if (pan.state==UIGestureRecognizerStateEnded) [self savePosition];
}

- (void)corner:(NSInteger)step {
    CGPoint corners[]={{0,0},{1,0},{1,1},{0,1}};
    NSInteger index=_position.y<.5 ? (_position.x<.5?0:1) : (_position.x<.5?3:2);
    index=(index+step+4)%4;
    _position=corners[index];
    self.frame=LVOverlayFrame(_layout,_position);
    [self savePosition];
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,
        @[@"Top left",@"Top right",@"Bottom right",@"Bottom left"][index]);
}
- (void)accessibilityIncrement { [self corner:1]; }
- (void)accessibilityDecrement { [self corner:-1]; }
@end

@implementation LVSheet {
    NSString *_name;
    UIScrollView *_list;
    LVButton *_done;
    NSMutableArray<UIView *> *_rows;
    CGRect _window;
}

+ (instancetype)open:(NSString *)title in:(UIView *)view {
    for (UIView *old in view.subviews) if ([old isKindOfClass:LVSheet.class]) [old removeFromSuperview];
    LVSheet *panel = [[self alloc] initWithFrame:view.bounds];
    panel->_name = title.copy;
    panel.backgroundColor = [UIColor colorWithWhite:0 alpha:.43];
    panel.contentMode = UIViewContentModeRedraw;
    panel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    panel.accessibilityViewIsModal = YES;
    panel->_list = [UIScrollView new];
    panel->_list.alwaysBounceVertical = NO;
    panel->_list.indicatorStyle = LVStyle==LVLeopard ? UIScrollViewIndicatorStyleWhite : UIScrollViewIndicatorStyleBlack;
    panel->_list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [panel addSubview:panel->_list];
    panel->_rows = [NSMutableArray array];
    panel->_done = [LVButton new];
    panel->_done.caption = @"Done";
    [panel->_done addTarget:panel action:@selector(removeFromSuperview) forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:panel->_done];
    [view addSubview:panel];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, title);
    return panel;
}

- (BOOL)accessibilityPerformEscape { [self removeFromSuperview]; return YES; }

- (void)addRow:(UIView *)row {
    [_rows addObject:row];
    [_list addSubview:row];
    [self setNeedsLayout];
}

- (void)note:(NSString *)text {
    UILabel *label = [UILabel new];
    label.text = text;
    label.numberOfLines = 0;
    label.textColor = LVStyle==LVLeopard ? UIColor.whiteColor : UIColor.blackColor;
    label.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    [self addRow:label];
}

- (LVButton *)choice:(NSString *)title action:(dispatch_block_t)action {
    LVButton *button = [LVButton new];
    button.caption = title;
    __weak LVSheet *sheet = self;
    [button addAction:[UIAction actionWithHandler:^(__unused UIAction *sender) {
        [sheet removeFromSuperview];
        action();
    }] forControlEvents:UIControlEventTouchUpInside];
    [self addRow:button];
    return button;
}

- (void)audioDelay:(NSInteger)ms changed:(void (^)(NSInteger))changed edit:(dispatch_block_t)edit {
    if (![NSUserDefaults.standardUserDefaults boolForKey:@"delaySteps"]) {
        [self choice:[NSString stringWithFormat:@"Audio delay   %+.0f ms…",(double)ms] action:edit];
        return;
    }
    UIStackView *row = [UIStackView new];
    row.distribution = UIStackViewDistributionFillEqually;
    row.spacing = 6;
    LVButton *less = [LVButton new], *number = [LVButton new], *more = [LVButton new];
    [row addArrangedSubview:less]; [row addArrangedSubview:number]; [row addArrangedSubview:more];
    less.caption = @"−20 ms";
    more.caption = @"+20 ms";
    __weak LVButton *minus = less, *value = number, *plus = more;
    __block NSInteger offset = ms;
    void (^update)(void) = ^{
        minus.enabled = offset > -500;
        plus.enabled = offset < 500;
        value.caption = [NSString stringWithFormat:@"%+ld ms",(long)offset];
        value.accessibilityHint = @"Enter audio delay in milliseconds";
    };
    update();
    __weak LVSheet *sheet = self;
    for (int i=-1; i<=1; i++) {
        [row.arrangedSubviews[i+1] addAction:[UIAction actionWithHandler:^(__unused UIAction *action) {
            if (!i) { [sheet removeFromSuperview]; edit(); return; }
            offset = MAX(-500,MIN(500,offset+i*20));
            update();
            changed(offset);
        }] forControlEvents:UIControlEventTouchUpInside];
    }
    [self addRow:row];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect area = UIEdgeInsetsInsetRect(self.bounds,self.safeAreaInsets);
    CGFloat windowWidth = MIN(388,area.size.width-26);
    CGFloat width = windowWidth-34, y = 8;
    for (UIView *row in _rows) {
        BOOL label = [row isKindOfClass:UILabel.class];
        CGFloat height = label ? ceil([row sizeThatFits:CGSizeMake(width,CGFLOAT_MAX)].height)+6 : 46;
        row.frame = CGRectMake(4,y,width,height);
        y += height + 6;
    }
    CGFloat h = MIN(y+100,area.size.height-20);
    _window = CGRectMake(round(CGRectGetMidX(area)-windowWidth/2),round(CGRectGetMidY(area)-h/2),windowWidth,h);
    _list.frame = CGRectMake(_window.origin.x+13,_window.origin.y+41,width+8,h-104);
    _list.contentSize = CGSizeMake(width+8,y);
    _done.frame = CGRectMake(CGRectGetMaxX(_window)-118,CGRectGetMaxY(_window)-55,101,44);
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx=UIGraphicsGetCurrentContext();
    CGContextTranslateCTM(ctx,_window.origin.x,_window.origin.y);
    LVDrawWindow(ctx,(CGRect){CGPointZero,_window.size},_name);
}
@end
