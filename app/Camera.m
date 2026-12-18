#import "Camera.h"
#include <libuvc/libuvc_internal.h>

@implementation LVMode
+ (NSArray<LVMode *> *)fromFormats:(const uvc_format_desc_t *)formats {
    NSMutableArray *modes = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (const uvc_format_desc_t *fmt = formats; fmt; fmt = fmt->next) {
        uint8_t guid[16];
        memcpy(guid, fmt->guidFormat, sizeof(guid));
        enum uvc_frame_format type = uvc_frame_format_for_guid(guid);
        BOOL jpeg = type == UVC_FRAME_FORMAT_MJPEG;
        if (!jpeg && type != UVC_FRAME_FORMAT_YUYV && type != UVC_FRAME_FORMAT_UYVY) continue;
        NSString *name = jpeg ? @"MJPEG" : type == UVC_FRAME_FORMAT_YUYV ? @"YUY2" : @"UYVY";
        for (const uvc_frame_desc_t *f = fmt->frame_descs; f; f = f->next) {
            unsigned w = f->wWidth, h = f->wHeight;
            if (!w || !h || w > 1920 || h > 1080 || (!jpeg && (w % 2 || w * h % 8))) continue;
            unsigned count = f->intervals ? f->bFrameIntervalType : 1;
            for (unsigned i = 0; i < count; ++i) {
                uint32_t interval = f->intervals ? f->intervals[i] : f->dwDefaultFrameInterval;
                if (!interval || interval > 10000000) continue;
                double fps = 10000000.0 / interval;
                NSString *title = [NSString stringWithFormat:@"%@  %u×%u  %.4g fps", name, w, h, fps];
                if ([seen containsObject:title]) continue;
                [seen addObject:title];
                LVMode *mode = [LVMode new];
                mode.title = title;
                // Keep the advertised interval intact, including fractional NTSC rates.
                mode.control = (uvc_stream_ctrl_t){.bmHint = 1, .bFormatIndex = fmt->bFormatIndex,
                    .bFrameIndex = f->bFrameIndex, .bInterfaceNumber = fmt->parent->bInterfaceNumber,
                    .dwFrameInterval = interval};
                // Prefer SD at 25–30 fps, then smaller frames before high-bandwidth modes.
                mode.priority = (fps > 30.1 || w > 720 || h > 576) ? 5 :
                                fps < 24 ? 4 : jpeg && w == 720 ? 0 :
                                jpeg && w == 640 ? 1 : !jpeg ? 2 : 3;
                [modes addObject:mode];
            }
        }
    }
    return [modes sortedArrayUsingDescriptors:@[
        [NSSortDescriptor sortDescriptorWithKey:@"priority" ascending:YES]]];
}
@end

static NSString *failure(NSString *stage, uvc_error_t err) {
    return [NSString stringWithFormat:@"%@ · %s (%d)", stage, uvc_strerror(err), err];
}

static uvc_error_t openStream(uvc_device_handle_t *dev, uvc_stream_ctrl_t *ctrl,
                              uvc_stream_handle_t **stream) {
    uvc_error_t err = uvc_claim_if(dev, ctrl->bInterfaceNumber);
    if (!err) err = uvc_probe_stream_ctrl(dev, ctrl);
    if (err) return err;
    if (!ctrl->dwFrameInterval || ctrl->dwFrameInterval>10000000 ||
        !ctrl->dwMaxVideoFrameSize || ctrl->dwMaxVideoFrameSize > 8 * 1024 * 1024 ||
        !ctrl->dwMaxPayloadTransferSize || ctrl->dwMaxPayloadTransferSize > 1024 * 1024)
        return UVC_ERROR_INVALID_MODE;
    err = uvc_stream_open_ctrl(dev, stream, ctrl);
    return err ? err : uvc_stream_start(*stream, NULL, NULL, 0);
}

static void preview(uvc_device_handle_t *dev, NSString *selection, LVFields fields, BOOL (^cancelled)(void),
                    LVStatus status, LVDisplay display, NSMutableString *log) {
    NSArray<LVMode *> *modes = [LVMode fromFormats:uvc_get_format_descs(dev)];
    NSArray *titles = [modes valueForKey:@"title"];
    [log appendFormat:@"UVC %04x · %lu modes\n", uvc_get_spec_version(dev), (unsigned long)modes.count];
    if (!modes.count) {
        for (const uvc_format_desc_t *fmt = uvc_get_format_descs(dev); fmt; fmt = fmt->next) {
            const uint8_t *id = fmt->fourccFormat;
            [log appendFormat:@"Format %u · %02x %02x %02x %02x\n",
                fmt->bFormatIndex, id[0], id[1], id[2], id[3]];
        }
        status(@"No compatible MJPEG, YUY2 or UYVY mode.", log, titles);
        return;
    }
    if (selection && ![titles containsObject:selection]) selection = nil;
    for (LVMode *mode in modes) {
        if (cancelled()) return;
        if (selection && ![mode.title isEqual:selection]) continue;
        status([@"Trying " stringByAppendingString:mode.title], log, titles);
        uvc_stream_ctrl_t ctrl = mode.control;
        uvc_stream_handle_t *stream = NULL;
        uvc_error_t err = openStream(dev, &ctrl, &stream);
        BOOL live = NO;
        LVStream stats = {.interval=ctrl.dwFrameInterval, .fields=fields};
        for (const uvc_format_desc_t *fmt=uvc_get_format_descs(dev);fmt;fmt=fmt->next) {
            if (fmt->bFormatIndex==ctrl.bFormatIndex) stats.interlaceFlags=fmt->bmInterlaceFlags;
        }
        uint32_t previous=0;
        double last = NSProcessInfo.processInfo.systemUptime;
        while (!err && !cancelled()) @autoreleasepool {
            uvc_frame_t *frame = NULL;
            err = uvc_stream_get_frame(stream, &frame, 200000);
            if (err && err != UVC_ERROR_TIMEOUT) break;
            err = UVC_SUCCESS;
            // Timestamp the completed USB frame before decoding or dispatching it for display.
            CMTime stamp = CMClockGetTime(CMClockGetHostTimeClock());
            if (frame) {
                ++stats.received;
                if (frame->sequence>previous) stats.missing+=frame->sequence-previous-1;
                previous=frame->sequence;
                struct timespec t;
                clock_gettime(CLOCK_MONOTONIC, &t);
                struct timespec end = frame->capture_time_finished;
                CMTime age = CMTimeMake((t.tv_sec - end.tv_sec)*1000000000LL + t.tv_nsec - end.tv_nsec, 1000000000);
                if (age.value >= 0 && age.value < 2500000000LL) stamp = CMTimeSubtract(stamp, age);
            }
            double start = NSProcessInfo.processInfo.systemUptime;
            CGImageRef image = frame ? LVCreateImage(frame) : NULL;
            double now = NSProcessInfo.processInfo.systemUptime;
            if (frame) stats.decodeSeconds+=now-start;
            if (!image) {
                if (frame) {
                    ++stats.invalid;
                    if (live) display(NULL,stamp,stats,0);
                }
                if (now - last > 2.5) err = UVC_ERROR_TIMEOUT;
                continue;
            }
            if (!live) {
                stats.width=frame->width;
                stats.height=frame->height;
                stats.format=frame->frame_format;
                if (fields>LVMaxFields(stats.interval,stats.interlaceFlags,stats.height)) stats.fields=LVFieldsOff;
                NSString *type = frame->frame_format==UVC_FRAME_FORMAT_MJPEG ? @"MJPEG" :
                    frame->frame_format==UVC_FRAME_FORMAT_YUYV ? @"YUY2" : @"UYVY";
                NSString *actual = [NSString stringWithFormat:@"%@  %u×%u  %.4g fps",type,stats.width,stats.height,
                    1e7/stats.interval];
                [log appendFormat:@"%@ · USB %u B · %u × 100 ns\nUVC interlace flags 0x%02x · %@\n",
                    actual,ctrl.dwMaxPayloadTransferSize,stats.interval,stats.interlaceFlags,
                    stats.interlaceFlags&2 ? @"single field" :
                    stats.interlaceFlags&1 ? @"interlaced or variable" : @"no interlace flag"];
                if (stats.fields!=fields) [log appendString:@"Deinterlacing bypassed for this mode.\n"];
                status(actual, log, titles);
                live = YES;
            }
            if (stats.fields) {
                CGImageRef first=NULL, second=NULL;
                double begin = NSProcessInfo.processInfo.systemUptime;
                if (!LVCreateFields(image,stats.fields,&first,&second)) {
                    CGImageRelease(image);
                    err = UVC_ERROR_OTHER;
                    break;
                }
                stats.fieldSeconds+=NSProcessInfo.processInfo.systemUptime-begin;
                CMTime half=CMTimeMake(stats.interval,20000000);
                display(first,second?CMTimeSubtract(stamp,half):stamp,stats,0);
                CGImageRelease(first);
                if (second) {
                    display(second,stamp,stats,CMTimeGetSeconds(half));
                    CGImageRelease(second);
                }
            } else display(image, stamp, stats, 0);
            CGImageRelease(image);
            last = now;
        }
        [log appendFormat:@"%@ · invalid frames %lu\n", failure(mode.title, err), (unsigned long)stats.invalid];
        if (!cancelled() && (live || err==UVC_ERROR_NO_DEVICE))
            status(@"Signal lost. Check USB and press Connect.", log, titles);
        if (stream) uvc_stream_close(stream);
        if (cancelled() || live || err==UVC_ERROR_NO_DEVICE) return;
        if (err == UVC_ERROR_ACCESS || err == UVC_ERROR_BUSY) break;
    }
    status(@"No frames received. Check power or choose another video mode.", log, titles);
}

void LVRun(NSString *selection, LVFields fields, BOOL (^cancelled)(void), LVStatus status, LVDisplay display) {
    if (cancelled()) return;
    uvc_context_t *ctx = NULL;
    uvc_error_t err = uvc_init(&ctx, NULL);
    if (err) {
        status(@"USB is unavailable. Check Dopamine.", failure(@"uvc_init", err), @[]);
        return;
    }
    NSMutableString *log = [NSMutableString stringWithString:@"AViOS · 3.1\n"];
    libusb_device **usb = NULL;
    ssize_t count = libusb_get_device_list(ctx->usb_ctx, &usb);
    if (count < 0) {
        status(@"USB scan failed. Check Dopamine.", failure(@"libusb_get_device_list", (uvc_error_t)count), @[]);
        uvc_exit(ctx);
        return;
    }
    for (ssize_t i = 0; i < count; i++) {
        struct libusb_device_descriptor d;
        if (!libusb_get_device_descriptor(usb[i], &d))
            [log appendFormat:@"USB %04x:%04x\n", d.idVendor, d.idProduct];
    }
    if (usb) libusb_free_device_list(usb, 1);
    uvc_device_t **list = NULL;
    err = uvc_get_device_list(ctx, &list);
    if (err || !list || !list[0]) {
        [log appendString:failure(@"uvc_get_device_list", err ?: UVC_ERROR_NO_DEVICE)];
        status(count > 0 ? @"USB detected. No UVC video source found." :
               @"No USB device. Power the adapter and press Connect.", log, @[]);
    } else {
        uvc_device_handle_t *dev = NULL;
        err = uvc_open(list[0], &dev);
        if (!err) {
            preview(dev, selection, fields, cancelled, status, display, log);
            uvc_close(dev);
        } else {
            [log appendString:failure(@"uvc_open", err)];
            status(@"Cannot open the video source. Check USB and Dopamine.", log, @[]);
        }
    }
    if (list) uvc_free_device_list(list, 1);
    uvc_exit(ctx);
}
