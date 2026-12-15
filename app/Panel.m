#import "Panel.h"
#import <CoreText/CoreText.h>

enum { ink = 0x1B1B18, edge = 0x676863, face = 0xDADAD3, paper = 0xF5F5EF, light = 0xFFFFFB,
    shade = 0xA9A9A1, screen = 0x161715, red = 0xC9362A, lcd = 0xC8D1B4, digit = 0x273223 };
typedef unsigned int Tone;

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
        lay.title = CGRectMake(x,3,rail,30);
        CGFloat step = MIN(58, floor((h-121)/4)), row = h-pad-step*4;
        lay.counter = CGRectMake(x,35,rail,row-63);
        lay.status = CGRectMake(x+1,row-27,rail-2,24);
        lay.keys[LVRecord] = CGRectMake(x,row,rail,step-3);
        CGFloat half = floor((rail-6)/2);
        for (int i=0; i<6; i++)
            lay.keys[LVStill+i] = CGRectMake(x+(i%2)*(half+6),row+(i/2+1)*step+3,
                i%2 ? rail-half-6 : half,step-5);
    }
    lay.picture = fit(CGRectInset(lay.bezel,5,5), wide ? 16./9 : 4./3);
    return lay;
}

NSString *LVKeyName(LVKey key, LVPhase phase) {
    if (key == LVRecord) {
        if (phase == LVStarting) return @"Cancel";
        if (phase == LVRecording) return @"Stop";
        if (phase == LVFinishing) return @"Saving";
    }
    return @[@"Record", @"Still", @"Clips", @"Connect", @"Video", @"Audio", @"Info"][key];
}

// A hand-drawn 18 x 13 video camera, used on the faceplate and the home screen.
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

static void titleBar(CGContextRef c, CGRect r, NSString *title, BOOL logo) {
    BOOL compact = r.size.width < 225;
    CGFloat p = compact ? 1 : 1.5;
    CGFloat mid = CGRectGetMidX(r), cy = round(CGRectGetMidY(r));
    CGFloat textW = logo ? (compact ? 90 : 124) : MIN(r.size.width-64, 12 + title.length*9.5);
    CGFloat mark = logo ? p*18 + 7 : 0;
    CGFloat gap = (textW+mark)/2 + (compact ? 6 : 10);
    for (int i=0;i<6;i++) {
        CGFloat y = cy-8+i*3;
        for (int j=0;j<2;j++) {
            CGFloat x = j ? mid+gap : r.origin.x;
            CGFloat len = r.size.width/2-gap;
            bar(c,x,y,len,1,ink); bar(c,x,y+1,len,1,light);
        }
    }
    CGFloat left = mid-(textW+mark)/2;
    if (logo) LVDrawCamera(c,CGRectMake(left,cy-6.5*p,p*18,13*p),NO);
    label(c,CGRectMake(left+mark,cy-13,textW,26),title,logo ? (compact ? 15.5 : 21) : 17,
        @"HelveticaNeue-Bold",ink,0.5);
}

static void recess(CGContextRef c, CGRect r, Tone fill) {
    box(c,CGRectOffset(r,0,1),6,light);
    box(c,r,6,ink);
    box(c,CGRectInset(r,1,1),5,edge);
    box(c,CGRectInset(CGRectOffset(r,.5,1),2,2),4,shade);
    box(c,CGRectInset(r,4,4),2,ink);
    box(c,CGRectInset(r,5,5),1,fill);
}

void LVDrawPanel(CGContextRef c, CGRect bounds, LVLayout lay, NSString *mode, BOOL wide) {
    box(c,bounds,0,face);
    titleBar(c,lay.title,@"LiveView 2.1",YES);
    recess(c,lay.bezel,0x060705);
    CGRect r = lay.status;
    CGFloat cy=round(CGRectGetMidY(r));
    dot(c,r.origin.x+4,cy,4,light);
    dot(c,r.origin.x+4,cy-.5,4,ink);
    dot(c,r.origin.x+4,cy-.5,3,mode ? 0x58964B : 0x92928A);
    dot(c,r.origin.x+3,cy-1.5,1,mode ? 0xD6F0A5 : 0xD6D6D1);
    NSString *status = mode ?: @"NO SIGNAL";
    label(c,CGRectMake(r.origin.x+15,r.origin.y,r.size.width-(lay.landscape?16:65),r.size.height),
        status,lay.landscape ? 10.1:12.5,@"Menlo-Bold",ink,0);
    if (!lay.landscape)
        label(c,CGRectMake(CGRectGetMaxX(r)-51,r.origin.y,51,r.size.height),wide ? @"16:9" : @"4:3",12.5,@"Menlo-Bold",ink,1);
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

void LVDrawCounter(CGContextRef c, CGRect r, LVReading read) {
    recess(c,r,lcd);
    CGRect area = CGRectInset(r,13,10);
    CGFloat x=area.origin.x, y=area.origin.y, w=area.size.width, h=area.size.height;
    BOOL compact = r.size.width < 230;
    BOOL active = read.phase == LVRecording;
    NSString *source = LVInputLabel(read.sound,read.input);
    Tone sourceColor = read.input == LVMissing ? 0x862B22 : digit;
    NSString *state = @[@"IDLE",@"READY",@"WAIT",@"REC",@"SAVE"][read.phase];
    if (compact) {
        CGFloat top = y-2;
        label(c,CGRectMake(x,top,47,13),state,10.5,@"Menlo-Bold",active?red:digit,0);
        label(c,CGRectMake(x+w-67,top,67,13),source,10,@"Menlo-Bold",sourceColor,1);
        if (h>=49) {
            timecode(c,CGRectMake(x,y+13,w,h-28),read.seconds);
            CGFloat step=(w-2)/2;
            for (int i=0;i<2;i++) {
                label(c,CGRectMake(x+i*(step+2),y+h-11,9,10),i?@"R":@"L",9,@"Menlo-Bold",digit,0);
                for (int j=0;j<10;j++)
                    bar(c,x+10+i*(step+2)+j*(step-11)/10,y+h-9,(step-11)/10-1,6,
                        j+.3<(i?read.right:read.left)*10?digit:0xB0BC9E);
            }
        } else timecode(c,CGRectMake(x,y+13,w,h-12),read.seconds);
        return;
    }
    CGFloat split = round(w*.583);
    bar(c,x+split,y+2,1,h-4,0x94A184);
    CGFloat left = split-13;
    box(c,CGRectMake(x+3,y+4,active ? 48:53,18),2,active ? red:digit);
    label(c,CGRectMake(x+3,y+4,active ? 48:53,18),active ? @"• REC":state,11.4,@"Menlo-Bold",active?paper:lcd,.5);
    label(c,CGRectMake(x+62,y+4,left-64,18),active ? (read.mjpeg?@"MJPEG":@"H.264") : @"H  M  S",10.6,
        @"Menlo-Bold",digit,1);
    timecode(c,CGRectMake(x+3,y+27,left-5,h-33),read.seconds);
    CGFloat a = x+split+12, b = w-split-14;
    label(c,CGRectMake(a,y+4,b*.53,18),source,11.5,@"Menlo-Bold",sourceColor,0);
    NSString *delay = read.sound==LVVideoOnly?@"": [NSString stringWithFormat:@"%+ld ms",(long)read.delayMS];
    label(c,CGRectMake(a+b*.53,y+4,b*.47,18),delay,10.6,@"Menlo-Bold",digit,1);
    meters(c,CGRectMake(a,y+29,b,h-46),read.left,read.right);
    for (int i=0;i<=3;i++)
        label(c,CGRectMake(a+5+i*(b-26)/3,y+h-14,21,13),@[@"-54",@"-36",@"-18",@"0"][i],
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

void LVDrawKey(CGContextRef c, CGRect r, NSString *title, NSInteger key, BOOL down, BOOL disabled) {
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
    box(c,CGRectInset(r,3,3),0,face);
    titleBar(c,CGRectMake(10,4,r.size.width-20,32),title,NO);
    bar(c,3,38,r.size.width-6,1,ink);
    bar(c,3,39,r.size.width-6,1,light);
}

void LVDrawIcon(CGContextRef c, CGFloat width) {
    CGContextSaveGState(c);
    CGContextScaleCTM(c,width/120,width/120);
    box(c,CGRectMake(0,0,120,120),0,face);
    for (int i=0;i<4;i++) {
        bar(c,0,9+i*3,120,1,edge); bar(c,0,10+i*3,120,1,light);
        bar(c,0,100+i*3,120,1,edge); bar(c,0,101+i*3,120,1,light);
    }
    LVDrawCamera(c,CGRectMake(15,27,90,65),NO);
    CGContextRestoreGState(c);
}
