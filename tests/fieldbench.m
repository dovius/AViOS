#import "Frame.h"
#include <assert.h>
#include <time.h>
#include <sys/resource.h>
static double cpu(void) {
    struct rusage u;
    assert(!getrusage(RUSAGE_SELF,&u));
    return u.ru_utime.tv_sec+u.ru_stime.tv_sec+(u.ru_utime.tv_usec+u.ru_stime.tv_usec)*.000001;
}
int main(void) {
    @autoreleasepool {
        for (int h=480;h<=576;h+=96) {
            NSUInteger n=720*h;
            NSMutableData *source=[NSMutableData dataWithLength:n*2];
            uint8_t *raw=source.mutableBytes;
            for (unsigned i=0;i<n;++i) {
                raw[i*2]=(i/720%2 ? (i+17) : i)%218+16;
                raw[i*2+1]=128;
            }
            uvc_frame_t f={.data=raw,.width=720,.height=h,.data_bytes=n*2,.frame_format=UVC_FRAME_FORMAT_YUYV};
            CGImageRef pic=LVCreateImage(&f);
            assert(pic);
            for (int mode=LVTop;mode<=LVTopFirst;mode+=2) {
                double sum=0, cpuStart=0;
                for (int i=-20;i<600;i++) @autoreleasepool {
                    if (!i) cpuStart=cpu();
                    double t=NSProcessInfo.processInfo.systemUptime;
                    CGImageRef first=NULL, second=NULL;
                    assert(LVCreateFields(pic,mode,&first,&second));
                    assert(CGImageGetHeight(first)==h);
                    if (mode==LVTopFirst) assert(CGImageGetWidth(second)==720);
                    CGImageRelease(first);
                    if (second) CGImageRelease(second);
                    if (i>=0) sum+=NSProcessInfo.processInfo.systemUptime-t;
                }
                printf("720x%d %s 600 iterations mean %.3f ms wall %.3f ms CPU per input frame\n",h,mode==LVTop?"one":"both",sum*1000/600,(cpu()-cpuStart)*1000/600);
            }
            CGImageRelease(pic);
        }
    }
}
