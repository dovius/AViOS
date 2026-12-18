// Feed real libuvc synthetic composite descriptors and USB transfers, without touching host devices.
#import "Camera.h"
#include <libusb.h>
#include <libuvc/libuvc_internal.h>
#include <assert.h>
#include <stdatomic.h>
#include <unistd.h>

static enum { NONE, SCAN_ERROR, OTHER, DENIED, BAD_VC, NO_FORMAT, ISO, BULK, BURST, STALL, UNPLUG, RESUBMIT_LOST, FALLBACK, SILENT, MANUAL } scenario;
static struct libusb_transfer *burst;
static uint8_t vc[] = {13,36,1,0,1,21,0,0,0,0,0,1,1, 8,36,2,2,1,4,0,0};
#define LE32(n) (n)&255, ((n)>>8)&255, ((n)>>16)&255, ((n)>>24)&255
static const uint8_t vs[] = {
    15,36,1,2,0,0,0x81,0,3,0,0,0,1,0,0,
    11,36,6,1,1,0,1,4,3,0,0,
    38,36,7,1,0,128,2,224,1, LE32(0),LE32(0),LE32(614400),LE32(0),3,
    LE32(200000),LE32(333667),LE32(0),
    27,36,4,2,1,'Y','U','Y','2',0,0,16,0,128,0,0,170,0,56,155,113,16,1,4,3,0,0,
    30,36,5,1,0,224,1,64,1, LE32(0),LE32(0),LE32(307200),LE32(333333),1,LE32(333333)
};
static const struct libusb_endpoint_descriptor ep = {.bEndpointAddress=0x81,.wMaxPacketSize=1024};
static struct libusb_interface_descriptor control = {
    .bInterfaceClass=14,.bInterfaceSubClass=1,.extra=vc,.extra_length=sizeof(vc),
    .bNumEndpoints=1,.endpoint=&ep};
static struct libusb_interface_descriptor video[] = {
    {.bInterfaceNumber=1,.bInterfaceClass=14,.bInterfaceSubClass=2,.extra=vs,.extra_length=sizeof(vs)},
    {.bInterfaceNumber=1,.bAlternateSetting=1,.bNumEndpoints=1,.endpoint=&ep}};
static struct libusb_interface interfaces[] = {{&control,1},{video,1}};
static struct libusb_config_descriptor config = {.bNumInterfaces=2,.interface=interfaces};
static uint8_t probe[26];
static NSData *jpeg;
static int references, commits, sent;
static atomic_int outstanding;
static dispatch_semaphore_t interrupt;
static BOOL interrupted;

int libusb_init(libusb_context **c) { *c = (void *)&config; return 0; }
void libusb_exit(libusb_context *c) {}
ssize_t libusb_get_device_list(libusb_context *c, libusb_device ***out) {
    if (scenario == SCAN_ERROR) return LIBUSB_ERROR_ACCESS;
    static libusb_device *list[2];
    list[0] = scenario == NONE ? NULL : (void *)&config;
    *out = list;
    return list[0] != NULL;
}
void libusb_free_device_list(libusb_device **l,int unref) {}
libusb_device *libusb_ref_device(libusb_device *d) { ++references; return d; }
void libusb_unref_device(libusb_device *d) { --references; }
int libusb_get_device_descriptor(libusb_device *d,struct libusb_device_descriptor *desc) {
    *desc = (struct libusb_device_descriptor){.idVendor=0x1234,.idProduct=0xabcd};
    return 0;
}
int libusb_get_config_descriptor(libusb_device *d,uint8_t i,struct libusb_config_descriptor **out) {
    interfaces[1].num_altsetting = scenario == ISO ? 2 : 1;
    video[0].bInterfaceClass = scenario == OTHER ? 255 : 14;
    vc[18] = scenario == BAD_VC ? 2 : 4;
    video[0].extra_length = scenario == NO_FORMAT ? 15 : sizeof(vs);
    *out = &config;
    return 0;
}
void libusb_free_config_descriptor(struct libusb_config_descriptor *d) {}
int libusb_get_ss_endpoint_companion_descriptor(libusb_context *c,
    const struct libusb_endpoint_descriptor *e, struct libusb_ss_endpoint_companion_descriptor **d) {
    return LIBUSB_ERROR_NOT_FOUND;
}
void libusb_free_ss_endpoint_companion_descriptor(struct libusb_ss_endpoint_companion_descriptor *d) {}
int libusb_open(libusb_device *d,libusb_device_handle **h) {
    *h = (void *)&config;
    return scenario == DENIED ? LIBUSB_ERROR_ACCESS : 0;
}
void libusb_close(libusb_device_handle *h) {}
int libusb_get_string_descriptor_ascii(libusb_device_handle *h,uint8_t i,unsigned char *s,int n) { return 0; }
int libusb_claim_interface(libusb_device_handle *h,int i) { return 0; }
int libusb_release_interface(libusb_device_handle *h,int i) { return 0; }
int libusb_set_interface_alt_setting(libusb_device_handle *h,int i,int s) { return 0; }
int libusb_detach_kernel_driver(libusb_device_handle *h,int i) { return LIBUSB_ERROR_NOT_SUPPORTED; }
int libusb_attach_kernel_driver(libusb_device_handle *h,int i) { return LIBUSB_ERROR_NOT_SUPPORTED; }
int libusb_handle_events_completed(libusb_context *c,int *done) {
    assert(!done && !dispatch_semaphore_wait(interrupt,dispatch_time(DISPATCH_TIME_NOW,8*NSEC_PER_SEC)));
    return 0;
}
void libusb_interrupt_event_handler(libusb_context *c) {
    interrupted=YES;
    dispatch_semaphore_signal(interrupt);
}
int libusb_control_transfer(libusb_device_handle *h,uint8_t type,uint8_t req,uint16_t value,
                            uint16_t index,unsigned char *data,uint16_t n,unsigned timeout) {
    assert(n == sizeof(probe) && index == 1 && timeout > 0);
    if (req == UVC_SET_CUR) {
        if (scenario == FALLBACK && data[2] == 1) return LIBUSB_ERROR_PIPE;
        memcpy(probe,data,n);
        if (value == 0x200) { commits++; sent=0; }
    } else {
        assert(req == UVC_GET_CUR);
        memcpy(data,probe,n);
        uint32_t size = probe[2] == 1 ? 614400 : 307200;
        uint32_t payload = scenario == ISO ? 1024 : size+2;
        memcpy(data+18,&size,4);
        memcpy(data+22,&payload,4);
    }
    return n;
}
struct libusb_transfer *libusb_alloc_transfer(int n) {
    outstanding++;
    return calloc(1,sizeof(struct libusb_transfer)+n*sizeof(struct libusb_iso_packet_descriptor));
}
void libusb_free_transfer(struct libusb_transfer *t) { outstanding--; free(t); }
int libusb_cancel_transfer(struct libusb_transfer *t) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT,0), ^{
        t->status = LIBUSB_TRANSFER_CANCELLED;
        t->callback(t);
    });
    return 0;
}
int libusb_submit_transfer(struct libusb_transfer *t) {
    if (scenario==UNPLUG && sent==2) {
        sent++;
        t->status=LIBUSB_TRANSFER_NO_DEVICE;
        t->callback(t);
        return 0;
    }
    if (scenario==RESUBMIT_LOST && sent==1) {
        sent++;
        return LIBUSB_ERROR_NO_DEVICE;
    }
    if (sent++ || (scenario == SILENT && probe[2] == 1)) return 0;
    BOOL raw = probe[2] == 2;
    size_t left = raw ? 307200 : jpeg.length;
    const uint8_t *p = jpeg.bytes;
    for (int i=0; left; i++) {
        uint8_t *dest = t->buffer;
        size_t chunk = left;
        if (t->num_iso_packets) {
            assert(i < t->num_iso_packets);
            dest = libusb_get_iso_packet_buffer_simple(t,i);
            chunk = MIN(left,t->iso_packet_desc[i].length-2);
            t->iso_packet_desc[i].actual_length = (unsigned)chunk+2;
        }
        assert(dest + chunk + 2 <= t->buffer + t->length);
        dest[0] = 2; dest[1] = left == chunk ? 0x82 : 0x80;
        if (raw) memset(dest+2,128,chunk);
        else { memcpy(dest+2,p,chunk); p+=chunk; }
        t->actual_length += chunk+2; left -= chunk;
    }
    if (scenario==BURST) burst=t;
    t->callback(t);
    return 0;
}

// Published VGRRU101BK modes, with YUY2 chosen as an example YUV422 byte order.
static void checkNedis(void) {
    uint32_t rates[] = {200000, 333333, 500000, 1000000, 0};
    uvc_streaming_interface_t iface = {.bInterfaceNumber=1};
    uvc_frame_desc_t small = {.bFrameIndex=3, .wWidth=480, .wHeight=320,
        .bFrameIntervalType=1, .intervals=rates+1};
    uvc_frame_desc_t medium = {.bFrameIndex=2, .wWidth=640, .wHeight=480,
        .bFrameIntervalType=4, .intervals=rates, .next=&small};
    uvc_frame_desc_t large = {.bFrameIndex=1, .wWidth=720, .wHeight=480,
        .bFrameIntervalType=4, .intervals=rates, .next=&medium};
    uvc_format_desc_t mjpeg = {.parent=&iface, .bFormatIndex=1, .guidFormat="MJPG", .frame_descs=&large};
    uvc_format_desc_t yuy2 = {.parent=&iface, .bFormatIndex=2, .next=&mjpeg, .frame_descs=&small,
        .guidFormat={'Y','U','Y','2',0,0,16,0,128,0,0,170,0,56,155,113}};
    NSArray<LVMode *> *modes = [LVMode fromFormats:&yuy2];
    assert(modes.count == 10 && [modes[0].title isEqual:@"MJPEG  720×480  30 fps"]);
    assert(modes[0].control.dwFrameInterval == 333333 && modes[0].control.bFrameIndex == 1);
    assert([modes[1].title isEqual:@"MJPEG  640×480  30 fps"]);
    assert([modes[2].title isEqual:@"YUY2  480×320  30 fps"]);
    assert([modes[3].title isEqual:@"MJPEG  480×320  30 fps"]);
    puts("OK   VGRRU101BK mode order and intervals (simulated)");
}

int main(void) {
    @autoreleasepool {
        checkNedis();
        alarm(20);
        jpeg = [NSData dataWithContentsOfFile:@"tests/fixtures/red-640x480.jpg"];
        assert(jpeg.length);
        for (scenario=NONE; scenario<=MANUAL; scenario++) {
            commits = 0;
            interrupt=dispatch_semaphore_create(0);
            interrupted=NO;
            __block NSString *log, *message;
            __block NSUInteger width = 0;
            __block CMTime first=kCMTimeInvalid;
            __block NSUInteger shown=0;
            __block BOOL rejected=NO;
            LVRun(scenario == MANUAL ? @"YUY2  480×320  30 fps" : nil,
                scenario==BULK || scenario==MANUAL ? LVBottomFirst : LVFieldsOff,
                ^BOOL{ return scenario==BURST ? rejected : width > 0 && scenario != STALL && scenario!=UNPLUG && scenario!=RESUBMIT_LOST; },
                ^(NSString *m, NSString *l, NSArray *modes) {
                    message = m; log = l.copy;
                    if (modes.count) {
                        assert(modes.count == 3);
                        assert([modes[0] isEqual:@"MJPEG  640×480  29.97 fps"]);
                    }
                }, ^(CGImageRef image, CMTime stamp, LVStream stats, double delay) {
                    double age = CMTimeGetSeconds(CMTimeSubtract(CMClockGetTime(CMClockGetHostTimeClock()),stamp));
                    assert(age >= 0 && age < 1);
                    if (!image) {
                        assert(scenario==BURST && shown==1 && stats.received==2 && stats.missing==1 && stats.invalid==1);
                        rejected=YES;
                        return;
                    }
                    width = CGImageGetWidth(image);
                    assert(stats.received==1 && stats.width==width && !stats.missing && !stats.invalid);
                    assert(stats.decodeSeconds>=0 && stats.fields==(scenario==BULK ? LVBottomFirst : LVFieldsOff));
                    if (shown++) {
                        assert(fabs(CMTimeGetSeconds(CMTimeSubtract(stamp,first))-.01668335)<1e-8);
                        assert(fabs(delay-.01668335)<1e-8);
                    } else { first=stamp; assert(!delay); }
                    if (scenario==BURST) {
                        // Overwrite a valid frame with a corrupt one before the next USB poll.
                        burst->callback(burst);
                        burst->actual_length=3;
                        burst->callback(burst);
                    }
                });
            printf("%d  %s\n",scenario,message.UTF8String);
            assert(references == 0 && outstanding == 0);
            if (scenario>=ISO) assert(interrupted);
            if (scenario < ISO) assert(width == 0 && !commits);
            else assert(shown==(scenario==BULK ? 2 : 1));
            if (scenario == NONE) assert([message containsString:@"No USB"]);
            if (scenario == SCAN_ERROR) assert([log containsString:@"libusb_get_device_list"]);
            if (scenario == OTHER) assert([log containsString:@"1234:abcd"]);
            if (scenario == DENIED) assert([log containsString:@"(-3)"]);
            if (scenario == BAD_VC) assert([log containsString:@"(-50)"]);
            if (scenario == NO_FORMAT) assert([message containsString:@"No compatible"]);
            if (scenario == ISO || scenario == BULK) assert(width == 640 && [log containsString:@"333667"]);
            if (scenario == BURST) assert(rejected);
            if (scenario == STALL) assert(width == 640 && [message containsString:@"Signal lost"]);
            if (scenario==UNPLUG || scenario==RESUBMIT_LOST)
                assert(width==640 && [message containsString:@"Signal lost"] && [log containsString:@"(-4)"]);
            if (scenario >= FALLBACK) assert(width == 480);
            if (scenario == FALLBACK) assert([log containsString:@"(-9)"]);
            if (scenario == SILENT) assert(commits == 2 && [log containsString:@"(-7)"]);
            if (scenario == MANUAL) assert(commits == 1);
        }
        puts("OK   USB detection, composite input, probe, isochronous + bulk, timeout, fallback, manual, close");
    }
}
