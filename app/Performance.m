#import "Performance.h"
#import <IOKit/IOKitLib.h>
#include <libproc.h>
#include <mach/mach.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>

LVRates LVMeasure(LVSample s, LVSample p) {
    LVRates r={NAN,NAN,NAN,NAN,NAN,NAN};
    double dt=s.uptime-p.uptime;
    if (!p.uptime || dt<.1) return r;
    if (s.session==p.session && s.video.received && s.video.received>=p.video.received && s.shown>=p.shown) {
        NSUInteger n=s.video.received-p.video.received;
        r.inputFPS=n/dt;
        r.displayFPS=(s.shown-p.shown)/dt;
        if (n) {
            r.decodeMS=1000*(s.video.decodeSeconds-p.video.decodeSeconds)/n;
            if (s.video.fields) r.fieldMS=1000*(s.video.fieldSeconds-p.video.fieldSeconds)/n;
        }
    }
    if (s.takeID==p.takeID && s.take.frames && s.take.frames>=p.take.frames) {
        NSUInteger n=s.take.frames-p.take.frames;
        r.recordingFPS=n/dt;
        if (n) r.submitMS=1000*(s.take.encodeSeconds-p.take.encodeSeconds)/n;
    }
    return r;
}

LVLoss LVLossSince(LVStream s, LVStream base) {
    return (LVLoss){s.missing-MIN(s.missing,base.missing),s.invalid-MIN(s.invalid,base.invalid),
        s.previewDrops-MIN(s.previewDrops,base.previewDrops)};
}

NSUInteger LVWriterDrops(LVTake t) {
    return t.drops-t.queueDrops-t.timestampDrops;
}

NSString *LVNewLoss(LVSample s, LVSample p) {
    if (!s.take.frames) return nil;
    if (s.takeID!=p.takeID || !p.take.frames) p=(LVSample){0};
    if (s.loss.usb>p.loss.usb) return @"USB sequence gap";
    if (s.loss.invalid>p.loss.invalid) return @"invalid image";
    if (s.take.queueDrops>p.take.queueDrops) return @"queue full";
    if (LVWriterDrops(s.take)>LVWriterDrops(p.take)) return @"writer busy";
    if (s.take.timestampDrops>p.take.timestampDrops) return @"video timestamp";
    if (s.take.audioDrops>p.take.audioDrops) return @"audio buffer";
    if (s.take.audioGaps>p.take.audioGaps) return @"audio gap";
    return nil;
}

static NSString *fps(double value) {
    return isfinite(value) ? [NSString stringWithFormat:@"%.1f",value] : @"—";
}

static NSString *percent(double value) {
    return isfinite(value) ? [NSString stringWithFormat:@"%.0f%%",value] : @"—";
}

NSArray<NSString *> *LVOverlayLines(LVSample s, LVRates r) {
    LVTake t=s.take;
    unsigned long seconds=(unsigned long)t.duration;
    NSString *state=t.frames ?
        [NSString stringWithFormat:@"REC %02lu:%02lu · %lu fr",seconds/60,seconds%60,(unsigned long)t.frames] :
        [NSString stringWithFormat:@"PREVIEW · %u×%u",s.video.width,s.video.height];
    NSString *audio=@"Video only";
    if (s.sound!=LVVideoOnly) {
        if (t.frames) {
            NSString *trend=isfinite(t.avTrend) ? [NSString stringWithFormat:@"%+.0f ms",t.avTrend*1000] : @"—";
            audio=[NSString stringWithFormat:@"Trend %@  ·  %lu audio gaps",trend,(unsigned long)t.audioGaps];
        } else audio=[NSString stringWithFormat:@"%@  ·  %ld ms delay",s.sound==LVUSB?@"USB Audio":@"iPhone Mic",(long)s.delayMS];
    }
    return @[[state stringByAppendingFormat:@" · %@",LVThermalName(s.thermal)],
        [NSString stringWithFormat:@"FPS USB %@  UI %@  REC %@",fps(r.inputFPS),fps(r.displayFPS),fps(r.recordingFPS)],
        [NSString stringWithFormat:@"CPU App %@  peak %@  sys %@",percent(s.load.app),percent(s.load.peak),percent(s.load.system)],
        [NSString stringWithFormat:@"DROP USB %lu  bad %lu  REC %lu  UI %lu",(unsigned long)s.loss.usb,
            (unsigned long)s.loss.invalid,(unsigned long)t.drops,(unsigned long)s.loss.preview],
        [@"A/V " stringByAppendingString:audio]];
}

double LVRemaining(LVSample s) {
    if (s.freeBytes<0 || !s.video.height) return NAN;
    double rate=s.bitrate;
    if (!(rate>0)) {
        if (s.mjpeg) return NAN;
        rate = LVVideoBitrate(s.video.height & ~1u,s.wide);
        if (s.sound!=LVVideoOnly) rate += s.take.channels==1 ? 96000 : 160000;
    }
    return 8.0*MAX(0,s.freeBytes-LVReserve)/rate;
}

NSInteger LVBatteryWarning(NSInteger old, NSInteger now) {
    if (now<0) return 0;
    if (now<=5 && (old<0 || old>5)) return 5;
    if (now<=10 && (old<0 || old>10)) return 10;
    return 0;
}

BOOL LVShouldSave(NSInteger percent, BOOL charging, BOOL enabled) {
    return enabled && !charging && percent>=0 && percent<=3;
}

NSString *LVThermalName(NSProcessInfoThermalState state) {
    switch (state) {
        case NSProcessInfoThermalStateNominal: return @"nominal";
        case NSProcessInfoThermalStateFair: return @"fair";
        case NSProcessInfoThermalStateSerious: return @"serious";
        case NSProcessInfoThermalStateCritical: return @"critical";
        default: return @"N/A";
    }
}

typedef struct {
    double uptime, processTime, footprint, freeRAM, written;
    BOOL hasCPU;
    host_cpu_load_info_data_t cpu;
} SystemStats;

static SystemStats systemStats(BOOL full) {
    SystemStats stats={.uptime=NSProcessInfo.processInfo.systemUptime,.processTime=NAN,
        .footprint=NAN,.freeRAM=NAN,.written=NAN};
    struct rusage usage;
    if (!getrusage(RUSAGE_SELF,&usage))
        stats.processTime=usage.ru_utime.tv_sec+usage.ru_stime.tv_sec+(usage.ru_utime.tv_usec+usage.ru_stime.tv_usec)/1e6;
    mach_port_t host=mach_host_self();
    mach_msg_type_number_t n=HOST_CPU_LOAD_INFO_COUNT;
    stats.hasCPU=host_statistics(host,HOST_CPU_LOAD_INFO,(host_info_t)&stats.cpu,&n)==KERN_SUCCESS;
    if (full) {
        vm_statistics64_data_t vm;
        n=HOST_VM_INFO64_COUNT;
        if (host_statistics64(host,HOST_VM_INFO64,(host_info64_t)&vm,&n)==KERN_SUCCESS)
            stats.freeRAM=(double)vm.free_count*vm_page_size;
    }
    mach_port_deallocate(mach_task_self(),host);
    if (!full) return stats;
    struct rusage_info_v2 io;
    if (!proc_pid_rusage(getpid(),RUSAGE_INFO_V2,(rusage_info_t *)&io)) {
        stats.footprint=io.ri_phys_footprint;
        stats.written=io.ri_diskio_byteswritten;
    } else {
        task_vm_info_data_t vm;
        mach_msg_type_number_t count=TASK_VM_INFO_COUNT;
        if (task_info(mach_task_self(),TASK_VM_INFO,(task_info_t)&vm,&count)==KERN_SUCCESS && count>=TASK_VM_INFO_REV1_COUNT)
            stats.footprint=vm.phys_footprint;
    }
    return stats;
}

static double appPercent(SystemStats s, SystemStats p) {
    double dt=s.uptime-p.uptime;
    return p.uptime && dt>=.1 ? 100*(s.processTime-p.processTime)/dt : NAN;
}

static double cpuPercent(SystemStats s, SystemStats p) {
    if (!s.hasCPU || !p.hasCPU) return NAN;
    uint64_t total=0, idle=0;
    for (int i=0;i<CPU_STATE_MAX;i++) {
        uint32_t ticks=s.cpu.cpu_ticks[i]-p.cpu.cpu_ticks[i];
        total+=ticks;
        if (i==CPU_STATE_IDLE) idle=ticks;
    }
    return total ? 100.*(total-idle)/total : NAN;
}

static id property(io_service_t service, CFStringRef key) {
    if (!service) return nil;
    return CFBridgingRelease(IORegistryEntryCreateCFProperty(service,key,kCFAllocatorDefault,0));
}

static NSString *number(double value) {
    return isfinite(value) ? [NSString stringWithFormat:@"%.3f",value] : @"N/A";
}

static NSString *csv(NSString *value) {
    return [NSString stringWithFormat:@"\"%@\"",[value stringByReplacingOccurrencesOfString:@"\"" withString:@"\"\""]];
}

static NSString *const header=@"utc,mode,event,process_cpu_pct,system_cpu_pct,app_footprint_bytes,free_ram_bytes,gpu_pct,"
    "battery_pct,charging,low_power,battery_current_mA,battery_temperature_raw,thermal,free_bytes,process_write_Bps,"
    "input_fps,display_fps,recording_fps,usb_missing,invalid_frames,recorder_drops,decode_ms,field_ms,video_submit_ms,"
    "encoder_latency_ms,audio_buffer_drops,audio_gaps,av_end_delta_ms,recording_bps,usb_format,width,height,uvc_interval_100ns,"
    "interlace_flags,fields,codec,audio_source,input_channels,input_hz,input_bits,recorded_audio,delay_ms,monitoring,output_latency_ms,"
    "monitor_lead_ms,written_frames,duration_s,recorded_width,recorded_height,app_cpu_peak_pct,take_usb_missing,"
    "take_invalid,preview_skips,queue_drops,writer_busy,timestamp_drops,max_wait_ms,max_submit_ms,"
    "longest_interval_ms,longest_at_s,av_end_trend_ms\n";

@interface LVPerformance ()
@property (atomic, copy) NSString *failure;
@end

@implementation LVPerformance {
    dispatch_queue_t _queue;
    dispatch_source_t _sampler;
    SystemStats _first, _latest;
    double _peak;
    NSFileHandle *_file;
    NSISO8601DateFormatter *_date;
    LVSample _previous;
    SystemStats _system;
}

- (instancetype)initWithDirectory:(NSURL *)directory {
    if ((self=[super init])) {
        _url=[directory URLByAppendingPathComponent:@"AViOS-3.1-Performance.csv"];
        _legacyURL=[directory URLByAppendingPathComponent:@"AViOS-3.0-Performance.csv"];
        _queue=dispatch_queue_create("lt.gytukas.liveviewusb.csv",DISPATCH_QUEUE_SERIAL);
        _date=[NSISO8601DateFormatter new];
        _date.formatOptions=NSISO8601DateFormatWithInternetDateTime|NSISO8601DateFormatWithFractionalSeconds;
    }
    return self;
}

- (void)setSampling:(BOOL)enabled {
    if (enabled==(_sampler!=nil)) return;
    if (!enabled) {
        dispatch_source_cancel(_sampler);
        _sampler=nil;
        @synchronized(self) { _first=(SystemStats){0}; }
        return;
    }
    _sampler=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,_queue);
    dispatch_source_set_timer(_sampler,DISPATCH_TIME_NOW,NSEC_PER_SEC/4,NSEC_PER_MSEC*15);
    __weak LVPerformance *owner=self;
    __block BOOL first=YES;
    dispatch_source_set_event_handler(_sampler, ^{
        LVPerformance *meter=owner;
        if (!meter) return;
        SystemStats now=systemStats(NO);
        @synchronized(meter) {
            if (first) {
                meter->_first=now;
                meter->_peak=NAN;
                first=NO;
            } else meter->_peak=fmax(meter->_peak,appPercent(now,meter->_latest));
            meter->_latest=now;
        }
    });
    dispatch_resume(_sampler);
}

- (LVLoad)readLoad {
    if (!_sampler) return (LVLoad){NAN,NAN,NAN};
    @synchronized(self) {
        if (!_first.uptime || _latest.uptime<=_first.uptime) return (LVLoad){NAN,NAN,NAN};
        LVLoad load={appPercent(_latest,_first),_peak,cpuPercent(_latest,_first)};
        _first=_latest;
        _peak=NAN;
        return load;
    }
}

- (BOOL)start:(NSError **)error {
    if (_file) return YES;
    if (![NSFileManager.defaultManager createDirectoryAtURL:_url.URLByDeletingLastPathComponent
        withIntermediateDirectories:YES attributes:nil error:error]) return NO;
    int fd=open(_url.fileSystemRepresentation,O_CREAT|O_APPEND|O_WRONLY|O_NOFOLLOW|O_CLOEXEC|O_NONBLOCK,0600);
    struct stat st;
    if (fd<0 || fstat(fd,&st) || !S_ISREG(st.st_mode) || st.st_nlink!=1) {
        if (error) *error=[NSError errorWithDomain:NSPOSIXErrorDomain code:fd<0?errno:EINVAL userInfo:nil];
        if (fd>=0) close(fd);
        return NO;
    }
    _file=[[NSFileHandle alloc] initWithFileDescriptor:fd closeOnDealloc:YES];
    if (!st.st_size && ![_file writeData:[header dataUsingEncoding:NSUTF8StringEncoding] error:error]) {
        _file=nil;
        return NO;
    }
    self.failure=nil;
    dispatch_async(_queue, ^{ self->_previous=(LVSample){0}; });
    return YES;
}

- (void)log:(LVSample)s mode:(NSString *)mode event:(NSString *)event {
    NSFileHandle *file=_file;
    if (!file || self.failure) return;
    NSDate *now=NSDate.date;
    // Saving the file and refreshing the UI can happen well after the capture boundary.
    if (s.take.startedAt && [event isEqual:@"record_start"])
        now=[NSDate dateWithTimeIntervalSinceReferenceDate:s.take.startedAt];
    if (s.take.stoppedAt && ([event isEqual:@"record_stop"] || [event isEqual:@"capture_loss"]))
        now=[NSDate dateWithTimeIntervalSinceReferenceDate:s.take.stoppedAt];
    dispatch_async(_queue, ^{
        SystemStats sys=systemStats(YES);
        double dt=s.uptime-self->_previous.uptime;
        BOOL interval=self->_previous.uptime && dt>=.1;
        LVRates r=LVMeasure(s,self->_previous);
        io_service_t gpu=IOServiceGetMatchingService(MACH_PORT_NULL,IOServiceMatching("IOAccelerator"));
        id performance=property(gpu,CFSTR("PerformanceStatistics"));
        id load=[performance isKindOfClass:NSDictionary.class] ? performance[@"Device Utilization %"] : nil;
        if (gpu) IOObjectRelease(gpu);
        io_service_t battery=IOServiceGetMatchingService(MACH_PORT_NULL,IOServiceMatching("AppleSmartBattery"));
        id current=property(battery,CFSTR("InstantAmperage")) ?: property(battery,CFSTR("Amperage"));
        id temp=property(battery,CFSTR("Temperature"));
        if (battery) IOObjectRelease(battery);
        LVTake t=s.take;
        LVStream v=s.video;
        NSUInteger height=t.frames ? v.height & ~1u : 0;
        NSString *input = !v.width ? @"N/A" : v.format==UVC_FRAME_FORMAT_MJPEG ? @"MJPEG" :
            v.format==UVC_FRAME_FORMAT_YUYV ? @"YUY2" : @"UYVY";
        NSArray *values=@[
            [self->_date stringFromDate:now],csv(mode),csv(event),
            number(interval ? appPercent(sys,self->_system) : NAN),
            number(interval ? cpuPercent(sys,self->_system) : NAN),
            number(sys.footprint),number(sys.freeRAM),
            [load isKindOfClass:NSNumber.class] && [load doubleValue]>=0 && [load doubleValue]<=100 ? load : @"N/A",
            s.battery>=0 ? @(s.battery) : @"N/A",s.charging>=0 ? @(s.charging) : @"N/A",@(s.lowPower),
            [current isKindOfClass:NSNumber.class] ? @([current intValue]) : @"N/A",
            [temp isKindOfClass:NSNumber.class] ? temp : @"N/A",LVThermalName(s.thermal),
            s.freeBytes>=0 ? @(s.freeBytes) : @"N/A",
            number(interval ? (sys.written-self->_system.written)/dt : NAN),
            number(r.inputFPS),number(r.displayFPS),number(r.recordingFPS),
            v.width?@(v.missing):@"N/A",v.width?@(v.invalid):@"N/A",t.frames?@(t.drops):@"N/A",
            number(r.decodeMS),number(r.fieldMS),number(r.submitMS),
            @"N/A",t.frames && t.channels?@(t.audioDrops):@"N/A",t.frames && t.channels?@(t.audioGaps):@"N/A",
            number(t.frames && t.channels ? t.avDelta*1000 : NAN),number(s.bitrate>0?s.bitrate:NAN),
            input,v.width?@(v.width):@"N/A",v.height?@(v.height):@"N/A",v.interval?@(v.interval):@"N/A",
            v.width?@(v.interlaceFlags):@"N/A",@[@"off",@"top",@"bottom",@"top_first",@"bottom_first"][v.fields],
            t.frames ? (s.mjpeg ? @"MJPEG" : @"H.264") : @"N/A",@[@"usb",@"mic",@"off"][s.sound],
            t.channels?@(t.channels):@"N/A",t.sampleRate?@(t.sampleRate):@"N/A",t.bits?@(t.bits):@"N/A",
            t.frames && t.channels ? (s.mjpeg ? @"PCM" : @"AAC 48000") : @"N/A",
            @(s.delayMS),@[@"off",@"headphones",@"always"][s.listening],number(s.outputLatency*1000),
            number(s.monitorLead*1000),@(t.frames),number(t.duration),
            height?@(LVOutputWidth(height,s.wide)):@"N/A",height?@(height):@"N/A",
            number(s.load.peak),t.frames?@(s.loss.usb):@"N/A",t.frames?@(s.loss.invalid):@"N/A",
            v.width?@(s.loss.preview):@"N/A",t.frames?@(t.queueDrops):@"N/A",
            t.frames?@(LVWriterDrops(t)):@"N/A",t.frames?@(t.timestampDrops):@"N/A",
            number(t.frames?t.maxWait*1000:NAN),number(t.frames>1?t.maxSubmit*1000:NAN),
            number(t.frames>1?t.longestInterval*1000:NAN),number(t.frames>1?t.longestAt:NAN),
            number(t.frames && t.channels?t.avTrend*1000:NAN)];
        NSString *row=[[values componentsJoinedByString:@","] stringByAppendingString:@"\n"];
        NSError *error;
        if (![file writeData:[row dataUsingEncoding:NSUTF8StringEncoding] error:&error])
            self.failure=error.localizedDescription ?: @"Could not write performance data.";
        if (!self->_previous.uptime || interval) {
            self->_previous=s;
            self->_system=sys;
        }
    });
}

- (void)stop {
    NSFileHandle *file=_file;
    _file=nil;
    if (file) dispatch_async(_queue, ^{ [file closeAndReturnError:nil]; });
}

- (void)exportLegacy:(BOOL)legacy completion:(void (^)(NSURL *,NSError *))completion {
    NSURL *source=legacy?_legacyURL:_url;
    dispatch_async(_queue, ^{
        NSURL *temp=[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES];
        NSURL *copy=[temp URLByAppendingPathComponent:[NSString stringWithFormat:@"AViOS-%@.csv",NSUUID.UUID.UUIDString]];
        struct stat st;
        NSError *error=nil;
        if (lstat(source.fileSystemRepresentation,&st) || !S_ISREG(st.st_mode) || st.st_nlink!=1)
            error=[NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadNoSuchFileError userInfo:nil];
        else [NSFileManager.defaultManager copyItemAtURL:source toURL:copy error:&error];
        dispatch_async(dispatch_get_main_queue(), ^{ completion(error?nil:copy,error); });
    });
}
@end
