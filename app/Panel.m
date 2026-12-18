#import "Panel.h"
#import <CoreText/CoreText.h>

enum { ink = 0x1B1B18, edge = 0x676863, face = 0xDADAD3, paper = 0xF5F5EF, light = 0xFFFFFB,
    shade = 0xA9A9A1, screen = 0x161715, red = 0xC9362A, lcd = 0xC8D1B4, digit = 0x273223 };
typedef unsigned int Tone;
LVTheme LVStyle = LVClassic;

NSNumber *LVParseDelay(NSString *text) {
    NSString *value = [[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]
        stringByReplacingOccurrencesOfString:@"−" withString:@"-"];
    NSScanner *scanner = [NSScanner scannerWithString:value ?: @""];
    scanner.charactersToBeSkipped = nil;
    NSInteger ms;
    return [scanner scanInteger:&ms] && scanner.isAtEnd && ms>=-500 && ms<=500 ? @(ms) : nil;
}

NSString *LVCapacity(LVReading reading) {
    if (reading.freeBytes<0) return @"— GB";
    NSString *space = reading.freeBytes < 1000000000 ?
        [NSString stringWithFormat:@"%.0f MB",reading.freeBytes/1e6] :
        [NSString stringWithFormat:@"%.1f GB",reading.freeBytes/1e9];
    if (!(reading.remaining>=0) || !isfinite(reading.remaining)) return space;
    NSUInteger minutes = (NSUInteger)(reading.remaining/60);
    if (minutes<1) return [space stringByAppendingString:@"  <1m"];
    return [space stringByAppendingFormat:@"  ~%luh%02lu",(unsigned long)minutes/60,(unsigned long)minutes%60];
}

static void paint(CGContextRef c, Tone col) {
    CGContextSetRGBFillColor(c, (col >> 16)/255., ((col >> 8)&255)/255., (col&255)/255., 1);
}
static void box(CGContextRef c, CGRect r, CGFloat round, Tone col) {
    paint(c, col);
    if (!round) { CGContextFillRect(c,r); return; }
    CGPathRef p = CGPathCreateWithRoundedRect(r, round, round, NULL);
    CGContextAddPath(c,p);
    CGContextFillPath(c);
    CGPathRelease(p);
}
static void bar(CGContextRef c, CGFloat x, CGFloat y, CGFloat w, CGFloat h, Tone col) {
    box(c,CGRectMake(x,y,w,h),0,col);
}
static void dot(CGContextRef c, CGFloat x, CGFloat y, CGFloat r, Tone col) {
    paint(c,col);
    CGContextFillEllipseInRect(c,CGRectMake(x-r,y-r,2*r,2*r));
}
static void label(CGContextRef c, CGRect r, NSString *text, CGFloat size, NSString *name,
                  Tone color, CGFloat align) {
    CTFontRef font = CTFontCreateWithName((__bridge CFStringRef)name, size, NULL);
    NSAttributedString *value = [[NSAttributedString alloc] initWithString:text attributes:@{
        (id)kCTFontAttributeName: (__bridge id)font, (id)kCTForegroundColorFromContextAttributeName: @YES}];
    CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)value);
    CGFloat width = CTLineGetTypographicBounds(line,NULL,NULL,NULL);
    CGFloat scale = MIN(1, r.size.width/MAX(1,width));
    CGFloat y = CGRectGetMidY(r) + (CTFontGetAscent(font)-CTFontGetDescent(font))*scale/2;
    CGContextSaveGState(c);
    CGContextTranslateCTM(c, round((r.origin.x+(r.size.width-width*scale)*align)*2)/2, round(y*2)/2);
    CGContextScaleCTM(c,scale,-scale);
    CGContextSetTextMatrix(c,CGAffineTransformIdentity);
    CGContextSetTextPosition(c,0,0);
    paint(c,color);
    CTLineDraw(line,c);
    CGContextRestoreGState(c);
    CFRelease(line);
    CFRelease(font);
}

static CGRect fit(CGRect r, CGFloat ratio) {
    CGFloat w = MIN(r.size.width, r.size.height*ratio), h = w/ratio;
    return CGRectMake(CGRectGetMidX(r)-w/2, CGRectGetMidY(r)-h/2, w, h);
}

static BOOL compactLCD(CGRect r) { return r.size.width<230 && r.size.height<98; }

LVLayout LVArrange(CGSize size, BOOL wide, BOOL clean) {
    CGFloat w = size.width, h = size.height;
    LVLayout lay = {.landscape=w>h};
    if (clean) {
        lay.picture = fit(CGRectMake(0,0,w,h), wide ? 16./9 : 4./3);
        lay.keys[LVRecord] = CGRectMake(w-98,12,86,44);
        return lay;
    }
    if (!lay.landscape) {
        CGFloat pad = w < 360 ? 10 : 14, inner = w-pad*2;
        CGFloat bh = MIN(ceil((inner-10)*.75)+10, floor(h*.41));
        CGFloat second = MIN(73,floor(h*.107)), first = MIN(86,floor(h*.126));
        CGFloat y = h-pad-second-first-9;
        lay.title = CGRectMake(pad,6,inner,38);
        lay.bezel = CGRectMake(pad,48,inner,bh);
        lay.status = CGRectMake(pad+4,48+bh,inner-8,34);
        CGFloat top = CGRectGetMaxY(lay.status)+2, height = MIN(112, y-top-13);
        lay.counter = CGRectMake(pad,top+floor((y-top-height-13)/2),inner,height);
        CGFloat half = floor((inner-16)/2), small = floor((inner-half-16)/2);
        lay.keys[LVRecord] = CGRectMake(pad,y,half,first);
        lay.keys[LVStill] = CGRectMake(pad+half+8,y,small,first);
        lay.keys[LVClips] = CGRectMake(pad+half+small+16,y,inner-half-small-16,first);
        CGFloat step = (inner+8)/4;
        for (int i=0; i<4; i++) {
            CGFloat x=round(step*i);
            lay.keys[LVConnect+i] = CGRectMake(pad+x,y+first+9,round(step*(i+1))-x-8,second);
        }
    } else {
        CGFloat pad = 8, rail = MIN(204, MAX(144,floor(w*.244))), x = w-rail-pad;
        lay.bezel = CGRectMake(pad,pad,x-2*pad,h-2*pad);
        lay.title = CGRectMake(x,1,rail,30);
        CGFloat step = MIN(58, floor((h-121)/4)), row = h-pad-step*4;
        lay.counter = CGRectMake(x,32,rail,row-54);
        lay.compact = compactLCD(lay.counter);
        lay.status = CGRectMake(x+1,row-21,rail-2,20);
        lay.keys[LVRecord] = CGRectMake(x,row,rail,step-3);
        CGFloat half = floor((rail-6)/2);
        for (int i=0; i<6; i++)
            lay.keys[LVStill+i] = CGRectMake(x+(i%2)*(half+6),row+(i/2+1)*step+3,
                i%2 ? rail-half-6 : half,step-5);
    }
    lay.picture = fit(CGRectInset(lay.bezel,5,5), wide ? 16./9 : 4./3);
    return lay;
}

static CGFloat unit(CGFloat n) { return fmin(1,fmax(0,n)); }

CGPoint LVOverlayPosition(CGRect picture, CGRect frame) {
    CGRect area=CGRectInset(picture,6,6);
    return CGPointMake(unit((frame.origin.x-area.origin.x)/MAX(1,area.size.width-frame.size.width)),
        unit((frame.origin.y-area.origin.y)/MAX(1,area.size.height-frame.size.height)));
}

CGRect LVOverlayFrame(LVLayout layout, CGPoint position) {
    CGRect area=CGRectInset(layout.picture,6,6);
    CGFloat w=MIN(238,area.size.width), h=MIN(84,area.size.height);
    CGFloat x=area.origin.x+unit(position.x)*(area.size.width-w);
    CGFloat y=area.origin.y+unit(position.y)*(area.size.height-h);
    CGRect frame=CGRectMake(x,y,w,h);
    CGRect stop=CGRectInset(layout.keys[LVRecord],-5,-5);
    if (CGRectIntersectsRect(frame,stop)) {
        CGFloat left=CGRectGetMinX(stop)-w, below=CGRectGetMaxY(stop);
        if (left>=area.origin.x && x-left<below-y) frame.origin.x=left;
        else frame.origin.y=below;
    }
    return frame;
}

void LVDrawOverlay(CGContextRef c, CGRect r, NSArray<NSString *> *lines) {
    CGContextSaveGState(c);
    CGContextSetAlpha(c,.88);
    box(c,r,6,0x0C1014);
    CGContextRestoreGState(c);
    CGFloat x=r.origin.x, y=r.origin.y, w=r.size.width;
    for (int i=0;i<6;i++) dot(c,x+9+i%2*4,y+6+i/2*4,1,0xABBDC4);
    label(c,CGRectMake(x+21,y+2,w-28,16),lines[0],11.5,@"Menlo-Bold",light,0);
    bar(c,x+8,y+19,w-16,.5,0x65727A);
    for (int i=1;i<=4;i++) {
        NSString *line=lines[i];
        NSRange split=[line rangeOfString:@" "];
        CGRect row=CGRectMake(x+8,y+6+i*15,33,15);
        label(c,row,[line substringToIndex:split.location],10.8,@"Menlo-Bold",0x9FE4CD,0);
        label(c,CGRectMake(x+44,row.origin.y,w-51,15),[line substringFromIndex:NSMaxRange(split)],
            11,@"Menlo-Bold",light,0);
    }
}

NSString *LVKeyName(LVKey key, LVPhase phase) {
    if (key == LVRecord) {
        if (phase == LVStarting) return @"Cancel";
        if (phase == LVRecording) return @"Stop";
        if (phase == LVFinishing) return @"Saving";
    }
    return @[@"Record", @"Still", @"Clips", @"Connect", @"Video", @"Audio", @"Info"][key];
}

// A hand-drawn 18 x 13 video camera for the faceplate.
void LVDrawCamera(CGContextRef c, CGRect r, BOOL inverse) {
    CGFloat p = MIN(r.size.width/18,r.size.height/13);
    CGContextSaveGState(c);
    CGContextTranslateCTM(c,CGRectGetMidX(r)-9*p,CGRectGetMidY(r)-6.5*p);
    CGContextScaleCTM(c,p,p);
    CGContextSetShouldAntialias(c,NO);
    Tone a = inverse ? paper : ink, b = inverse ? screen : face;
    bar(c,2,0,9,1,a); bar(c,1,1,2,2,a); bar(c,10,1,2,2,a);
    bar(c,1,3,12,9,a); bar(c,0,4,14,7,a);
    bar(c,2,5,10,5,b); bar(c,3,6,5,3,a);
    for (int j=0;j<4;j++) bar(c,14+j,6-j,1,3+2*j,a);
    bar(c,4,12,6,1,a);
    bar(c,9,6,2,2,inverse ? paper : red);
    CGContextRestoreGState(c);
}

static Tone textTone(void) { return LVStyle==LVLeopard ? 0xF9F9FA : ink; }

static void metal(CGContextRef c, CGRect r, CGFloat radius, BOOL vertical, const Tone colors[5]) {
    const CGFloat stops[] = {0,.45,.5,.56,1};
    CGFloat values[20];
    for (int i=0;i<5;i++) {
        values[i*4]=(colors[i]>>16)/255.;
        values[i*4+1]=((colors[i]>>8)&255)/255.;
        values[i*4+2]=(colors[i]&255)/255.;
        values[i*4+3]=1;
    }
    CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();
    CGGradientRef gradient=CGGradientCreateWithColorComponents(space,values,stops,5);
    CGContextSaveGState(c);
    CGPathRef path=CGPathCreateWithRoundedRect(r,radius,radius,NULL);
    CGContextAddPath(c,path);
    CGContextClip(c);
    CGPoint end = vertical ? CGPointMake(r.origin.x,CGRectGetMaxY(r)) : CGPointMake(CGRectGetMaxX(r),r.origin.y);
    CGContextDrawLinearGradient(c,gradient,r.origin,end,0);
    CGContextRestoreGState(c);
    CGPathRelease(path);
    CGGradientRelease(gradient);
    CGColorSpaceRelease(space);
}

static void surface(CGContextRef c, CGRect r) {
    if (LVStyle==LVClassic) { box(c,r,0,face); return; }
    BOOL dark = LVStyle==LVLeopard;
    const Tone silver[]={0xBFC0C6,0xF5F5F6,0xF7F7F8,0xF3F4F6,0xC2C3C9};
    const Tone graphite[]={0x303036,0x505054,0x505055,0x4F4F54,0x323237};
    metal(c,r,0,NO,dark?graphite:silver);
    CGContextSaveGState(c);
    CGContextSetAlpha(c,.052);
    for (int y=1;y<r.size.height;y+=2) {
        bar(c,r.origin.x,r.origin.y+y,r.size.width,.5,ink);
        bar(c,r.origin.x,r.origin.y+y+.5,r.size.width,.5,light);
    }
    CGContextRestoreGState(c);
    bar(c,r.origin.x,r.origin.y,r.size.width,1,dark?0x97979B:light);
    bar(c,r.origin.x,CGRectGetMaxY(r)-1,r.size.width,1,dark?ink:shade);
}

static void titleBar(CGContextRef c, CGRect r, NSString *title, BOOL logo) {
    BOOL compact = r.size.width < 225;
    CGFloat p = compact ? 1 : 1.5;
    CGFloat mid = CGRectGetMidX(r), cy = round(CGRectGetMidY(r));
    CGFloat textW = logo ? (compact ? 59 : 81) : MIN(r.size.width-64, 12 + title.length*9.5);
    CGFloat mark = logo ? p*18 + 7 : 0;
    CGFloat gap = (textW+mark)/2 + (compact ? 6 : 10);
    for (int i=0;i<6;i++) {
        CGFloat y = cy-8+i*3;
        for (int j=0;j<2;j++) {
            CGFloat x = j ? mid+gap : r.origin.x;
            CGFloat len = r.size.width/2-gap;
            bar(c,x,y,len,1,ink); bar(c,x,y+1,len,1,LVStyle==LVLeopard?0xABABB0:light);
        }
    }
    CGFloat left = mid-(textW+mark)/2;
    if (logo) LVDrawCamera(c,CGRectMake(left,cy-6.5*p,p*18,13*p),LVStyle==LVLeopard);
    label(c,CGRectMake(left+mark,cy-13,textW,26),title,logo ? (compact ? 18 : 24) : 17,
        @"HelveticaNeue-Bold",textTone(),0.5);
}

static void recess(CGContextRef c, CGRect r, Tone fill) {
    box(c,CGRectOffset(r,0,1),6,LVStyle==LVLeopard?0x8B8B8E:light);
    box(c,r,6,ink);
    box(c,CGRectInset(r,1,1),5,edge);
    box(c,CGRectInset(CGRectOffset(r,.5,1),2,2),4,shade);
    box(c,CGRectInset(r,4,4),2,ink);
    box(c,CGRectInset(r,5,5),1,fill);
}

void LVDrawPanel(CGContextRef c, CGRect bounds, LVLayout lay, NSString *mode, BOOL wide) {
    surface(c,bounds);
    titleBar(c,lay.title,@"AViOS",YES);
    recess(c,lay.bezel,0x060705);
    CGRect r = lay.status;
    CGFloat cy=round(CGRectGetMidY(r));
    dot(c,r.origin.x+4,cy,4,light);
    dot(c,r.origin.x+4,cy-.5,4,ink);
    dot(c,r.origin.x+4,cy-.5,3,mode ? 0x58964B : 0x92928A);
    dot(c,r.origin.x+3,cy-1.5,1,mode ? 0xD6F0A5 : 0xD6D6D1);
    NSString *status = mode ?: @"NO SIGNAL";
    label(c,CGRectMake(r.origin.x+15,r.origin.y,r.size.width-(lay.landscape?16:65),r.size.height),
        status,lay.landscape ? 10.1:12.5,@"Menlo-Bold",textTone(),0);
    if (!lay.landscape)
        label(c,CGRectMake(CGRectGetMaxX(r)-51,r.origin.y,51,r.size.height),wide ? @"16:9" : @"4:3",12.5,@"Menlo-Bold",textTone(),1);
}

static void number(CGContextRef c, int value, CGFloat x) {
    static const int masks[] = {0x3f,0x06,0x5b,0x4f,0x66,0x6d,0x7d,0x07,0x7f,0x6f};
    const int segments[][3] = {{0,0,0},{9,0,1},{9,10,1},{0,20,0},{0,10,1},{0,0,1},{0,10,0}};
    for (int i=0;i<7;i++) {
        CGContextSaveGState(c);
        CGContextTranslateCTM(c,x+segments[i][0]+1.1,segments[i][1]+1.1);
        BOOL vert=segments[i][2];
        if (vert) CGContextRotateCTM(c,M_PI_2);
        CGFloat length=vert ? 10 : 9;
        CGPoint points[] = {{.35,0},{1.45,-1.1},{length-1.45,-1.1},{length-.35,0},{length-1.45,1.1},{1.45,1.1}};
        CGContextAddLines(c,points,6);
        paint(c,(masks[value]>>i)&1 ? digit : 0xBBC5A8);
        CGContextFillPath(c);
        CGContextRestoreGState(c);
    }
}

static void timecode(CGContextRef c, CGRect r, NSUInteger seconds) {
    CGFloat unit = MIN(r.size.width/94, r.size.height/22.2);
    CGContextSaveGState(c);
    CGContextTranslateCTM(c,CGRectGetMidX(r)-47*unit,CGRectGetMidY(r)-11.1*unit);
    CGContextScaleCTM(c,unit,unit);
    for (int i=0;i<3;i++) {
        NSUInteger val = i==0 ? (seconds/3600)%100 : i==1 ? (seconds/60)%60 : seconds%60;
        number(c,(int)val/10,i*34); number(c,(int)val%10,i*34+14);
        if (i<2) for (int j=0;j<2;j++) bar(c,i*34+28.6,6+j*8,2.4,2.4,digit);
    }
    CGContextRestoreGState(c);
}

static void meters(CGContextRef c, CGRect r, float l, float right) {
    CGFloat line = floor(r.size.height/2);
    CGFloat step = (r.size.width-14)/15;
    for (int i=0;i<2;i++) {
        CGFloat y = round(r.origin.y+line*i);
        label(c,CGRectMake(r.origin.x,y,10,line),i?@"R":@"L",10,@"Menlo-Bold",digit,.5);
        for (int j=0;j<15;j++) {
            BOOL active = j+.3 < (i?right:l)*15;
            bar(c,round(r.origin.x+14+j*step),y+1,MAX(1,floor(step)-1.5),line-2,
                active ? digit : 0xB0BC9E);
        }
    }
}

NSString *LVInputLabel(LVSound source, LVInputState state) {
    if (source == LVVideoOnly) return @"MUTE";
    if (state == LVMissing) return @"NO INPUT";
    if (state == LVWaiting) return @"CHECKING";
    if (state == LVOffline) return source == LVUSB ? @"USB OFF" : @"MIC OFF";
    if (state == LVQuiet) return source == LVUSB ? @"USB QUIET" : @"MIC QUIET";
    return source == LVUSB ? @"USB IN" : @"MIC";
}

static void battery(CGContextRef c, CGRect r, LVReading read) {
    BOOL low=read.battery>=0 && read.battery<=20;
    Tone outline = low ? 0xD41F20 : digit;
    Tone fill = read.lowPower ? 0xF5C325 : outline;
    NSString *pct = read.battery<0 ? @"—" : [NSString stringWithFormat:@"%ld%%",(long)read.battery];
    CGFloat x=CGRectGetMaxX(r)-21,y=round(CGRectGetMidY(r))-5;
    label(c,CGRectMake(r.origin.x,r.origin.y,r.size.width-24,r.size.height),pct,
        10.5,@"Menlo-Bold",low?0x9B1A16:digit,1);
    box(c,CGRectMake(x,y,19,10),1.6,outline);
    bar(c,x+19.5,y+3,1.5,4,outline);
    bar(c,x+1,y+1,17,8,0xE3E9D1);
    if (read.battery>=0) bar(c,x+2,y+2,MAX(1,round(15*read.battery/100.)),6,fill);
    if (read.charging) {
        CGPoint bolt[]={{x+11,y-1},{x+5,y+6},{x+9,y+6},{x+8,y+11},{x+14,y+4},{x+10,y+4}};
        CGContextAddLines(c,bolt,6);
        CGContextClosePath(c);
        CGContextSetLineWidth(c,1);
        CGContextSetRGBStrokeColor(c,.13,.16,.12,1);
        paint(c,0xFFEB56);
        CGContextDrawPath(c,kCGPathFillStroke);
    }
}

void LVDrawCounter(CGContextRef c, CGRect r, LVReading read) {
    recess(c,r,lcd);
    BOOL rail=r.size.width<230, active=read.phase==LVRecording;
    NSString *source=LVInputLabel(read.sound,read.input);
    Tone sourceColor=read.input==LVMissing ? 0x862B22 : digit;
    NSString *state=@[@"IDLE",@"READY",@"WAIT",@"REC",@"SAVE"][read.phase];
    CGRect area=CGRectInset(r,rail?10:13,rail?8:10);
    CGFloat x=area.origin.x, y=area.origin.y, w=area.size.width, h=area.size.height;
    CGFloat foot=rail?12:15;
    CGFloat bottom=y+h-foot;
    NSString *space=LVCapacity(read);
    NSString *rate=read.fps>0 ? [NSString stringWithFormat:@"%.1f fps",read.fps] : @"— fps";
    NSString *drops=[NSString stringWithFormat:rail?@"D%lu":@"DROP %lu",(unsigned long)read.drops];
    CGFloat a=rail?w*.52:w*.45, b=rail?w*.31:w*.3;
    label(c,CGRectMake(x,bottom,a-4,foot),space,rail?9:10.5,@"Menlo-Bold",digit,0);
    label(c,CGRectMake(x+a,bottom,b,foot),rate,rail?9:10.5,@"Menlo-Bold",digit,.5);
    label(c,CGRectMake(x+a+b+1,bottom,w-a-b-1,foot),drops,rail?9:10.5,@"Menlo-Bold",read.drops?0x89251C:digit,1);
    if (rail) {
        CGFloat power=MIN(52,w*.36);
        label(c,CGRectMake(x,y,30,13),state,10,@"Menlo-Bold",active?red:digit,0);
        label(c,CGRectMake(x+32,y,w-35-power,13),source,9.5,@"Menlo-Bold",sourceColor,.5);
        battery(c,CGRectMake(x+w-power,y,power,13),read);
        CGRect body=CGRectMake(x,y+15,w,bottom-y-17);
        if (compactLCD(r)) {
            if (read.showMeters) meters(c,body,read.left,read.right);
            else timecode(c,body,read.seconds);
        } else {
            CGFloat clock=MIN(33,round(body.size.height*.54));
            timecode(c,CGRectMake(x,body.origin.y,w,clock),read.seconds);
            meters(c,CGRectMake(x,body.origin.y+clock+3,w,body.size.height-clock-3),read.left,read.right);
        }
        return;
    }
    CGFloat split=round(w*.545), left=split-10;
    bar(c,x+split,y+2,1,bottom-y-6,0x94A184);
    box(c,CGRectMake(x,y,49,17),2,active?red:digit);
    label(c,CGRectMake(x,y,49,17),active ? @"• REC":state,11,@"Menlo-Bold",active?paper:lcd,.5);
    if (active && left>=154)
        label(c,CGRectMake(x+52,y,left-109,17),read.mjpeg?@"MJPEG":@"H.264",10,@"Menlo-Bold",digit,.5);
    battery(c,CGRectMake(x+left-54,y,54,17),read);
    timecode(c,CGRectMake(x,y+21,left,bottom-y-28),read.seconds);
    CGFloat mx=x+split+10, mw=w-split-10;
    label(c,CGRectMake(mx,y,mw*.54,17),source,11,@"Menlo-Bold",sourceColor,0);
    NSString *delay=read.sound==LVVideoOnly?@"": [NSString stringWithFormat:@"%+ld ms",(long)read.delayMS];
    label(c,CGRectMake(mx+mw*.54,y,mw*.46,17),delay,10.6,@"Menlo-Bold",digit,1);
    BOOL scale=bottom-y>=59;
    meters(c,CGRectMake(mx,y+19,mw,bottom-y-(scale?34:22)),read.left,read.right);
    if (scale) for (int i=0;i<=3;i++)
        label(c,CGRectMake(mx+5+i*(mw-26)/3,bottom-14,21,12),@[@"-54",@"-36",@"-18",@"0"][i],
            8.6,@"Menlo-Bold",digit,.5);
}

static void glyph(CGContextRef c, NSInteger key, CGFloat cx, CGFloat cy, CGFloat p, Tone fg) {
    // Each key has a 16-pixel monochrome master.
    static const uint16_t icons[][16] = {
        {0},
        {0,0x07c0,0x0fe0,0x7ffe,0xffff,0xc3c3,0xce73,0xd81b,0xd81b,0xd81b,0xce73,0xc3c3,0xffff,0x7ffe,0,0},
        {0,0,0x7e00,0xff00,0xc1fe,0xffff,0xffff,0xc003,0xc003,0xc003,0xc003,0xc003,0xffff,0x7ffe,0,0},
        {0,0x0630,0x0630,0x0630,0x3ffc,0x3ffc,0x1818,0x1818,0x1818,0x0ff0,0x07e0,0x0180,0x0180,0x0180,0x0180,0},
        {0,0x7ffe,0xffff,0xc003,0xc003,0xc003,0xc003,0xc003,0xc003,0xffff,0x7ffe,0x0180,0x0180,0x0ff0,0,0},
        {0,0x0080,0x0188,0x0384,0x0792,0x7f89,0xffa9,0xc1a9,0xc1a9,0xffa9,0x7f89,0x0792,0x0384,0x0188,0x0080,0},
        {0x07e0,0x1ff8,0x381c,0x6186,0x6186,0xc003,0xc783,0xc383,0xc183,0xc183,0xc7e3,0x6006,0x6006,0x381c,0x1ff8,0x07e0}
    };
    for (int y=0;y<16;y++) for (int x=0;x<16;x++)
        if (icons[key][y] & (0x8000 >> x)) bar(c,round(cx*2)/2+(x-8)*p,round(cy*2)/2+(y-8)*p,p,p,fg);
}

static void glossyKey(CGContextRef c, CGRect r, NSString *title, NSInteger key, BOOL down, BOOL disabled) {
    BOOL dark = LVStyle==LVLeopard, record = key==LVRecord;
    BOOL blue = down || (key==LVConnect && !disabled);
    const Tone aqua[]={0xF5FDFF,0x88C9FF,0x60B1F7,0x62B7FC,0xD5F9FF};
    const Tone indigo[]={0xACCDF8,0x537FCE,0x3664BE,0x3666C3,0x214693};
    const Tone pearl[]={0xFFFFFF,0xF9F9FA,0xEFF0F2,0xEFF0F2,0xD3D3D6};
    const Tone glass[]={0xA1A1A6,0x555559,0x3B3B40,0x39393E,0x252529};
    const Tone ice[]={0xFAFDFF,0xFFFFFF,0xE2F3FF,0xE5F5FF,0xFCFEFF};
    const Tone *colors = blue ? (dark?indigo:aqua) : dark ? glass : record ? ice : pearl;
    CGFloat radius = record ? (r.size.height-3)/2 : 8;
    if (disabled) CGContextSetAlpha(c,.62);
    r.size.height-=2;
    if (down) r.origin.y+=1;
    box(c,CGRectOffset(r,0,1.5),radius,dark?0x19191D:0x98989F);
    box(c,r,radius,dark?0x0F1015:blue?0x32669D:record?0x639DC8:0x797A7F);
    box(c,CGRectInset(r,1,1),radius-1,dark?0xBDBDC3:light);
    metal(c,CGRectInset(r,1.5,2),radius-2,YES,colors);
    CGFloat cy=CGRectGetMidY(r), cx=CGRectGetMidX(r);
    CGFloat size=record ? (r.size.height>=62 ? 21 : 18) : 15;
    CGRect text=CGRectInset(r,5,0);
    if (record) {
        BOOL dotKey = [title isEqual:@"Record"];
        CGFloat mid = cx-size*title.length*.27-5, d = size*.51;
        if (dotKey) {
            dot(c,mid,cy+.5,d+1,shade);
            dot(c,mid,cy,d+.4,0x47050B);
            dot(c,mid,cy,d-1,0xC40F10);
            dot(c,mid,cy-.5,d-2,0xFA2021);
            box(c,CGRectMake(mid-d*.58,cy-d*.68,d*1.16,d*.42),d*.2,0xFFCBC8);
        } else {
            box(c,CGRectMake(mid-d,cy-d,2*d,2*d),2,0x760B13);
            box(c,CGRectMake(mid-d+1,cy-d+1,2*d-2,2*d-2),1.5,0xED242C);
        }
        text.origin.x+=2*d+6;
        text.size.width-=2*d+6;
    }
    label(c,CGRectOffset(text,0,dark?-1:1),title,size,@"HelveticaNeue-Bold",dark?ink:light,.5);
    label(c,text,title,size,@"HelveticaNeue-Bold",textTone(),.5);
    if (disabled) CGContextSetAlpha(c,1);
}

void LVDrawKey(CGContextRef c, CGRect r, NSString *title, NSInteger key, BOOL down, BOOL disabled) {
    if (LVStyle!=LVClassic) { glossyKey(c,r,title,key,down,disabled); return; }
    BOOL large = r.size.height >= 62;
    BOOL record = key == LVRecord;
    Tone fg = disabled ? 0x85857F : down ? light : ink;
    if (!down) box(c,CGRectMake(r.origin.x,r.origin.y+2,r.size.width,r.size.height-2),5,ink);
    r.size.height -= 2;
    if (down) r.origin.y += 2;
    box(c,r,5,ink);
    if (!down) {
        box(c,CGRectInset(r,1,1),4,shade);
        box(c,CGRectInset(CGRectOffset(r,-1,-1),2,2),3,light);
        box(c,CGRectInset(r,3,3),2,record?0xF5F4ED:0xE9E9E2);
    }
    CGFloat cx=CGRectGetMidX(r), cy=CGRectGetMidY(r);
    if (record) {
        CGFloat radius = large ? 11 : 8;
        CGFloat textWidth = [title isEqual:@"Stop"] ? (large ? 47:39) : (large ? 70:55);
        CGFloat dx = r.size.width < 102 ? 10 : radius+5;
        if ([title isEqual:@"Record"]) {
            dot(c,cx-textWidth/2-dx/2,cy,radius,fg);
            dot(c,cx-textWidth/2-dx/2,cy,radius-1.6,disabled ? shade : red);
        } else {
            CGFloat d=radius*1.72;
            box(c,CGRectMake(cx-textWidth/2-dx/2-d/2,cy-d/2,d,d),1.6,[title isEqual:@"Stop"]?red:fg);
        }
        label(c,CGRectMake(cx+radius+dx/2-textWidth/2,cy-14,textWidth,28),title,
            large ? 20 : 16,@"HelveticaNeue-Bold",fg,.5);
    } else if (large && key>0 && key<LVKeyCount) {
        glyph(c,key,cx,cy-10,1.5,fg);
        label(c,CGRectMake(r.origin.x+3,cy+6,r.size.width-6,21),title,14,@"HelveticaNeue-Bold",fg,.5);
    } else {
        label(c,CGRectInset(r,5,0),title,14.5,@"HelveticaNeue-Bold",fg,.5);
    }
}

void LVDrawWindow(CGContextRef c, CGRect r, NSString *title) {
    box(c,r,2,ink);
    box(c,CGRectInset(r,1.5,1.5),1,light);
    surface(c,CGRectInset(r,3,3));
    titleBar(c,CGRectMake(10,4,r.size.width-20,32),title,NO);
    bar(c,3,38,r.size.width-6,1,ink);
    bar(c,3,39,r.size.width-6,1,light);
}
