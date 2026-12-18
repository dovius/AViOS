#import "Movie.h"
#import <AVFoundation/AVError.h>
#import <AVFAudio/AVAudioSettings.h>
#import <AVFoundation/AVAssetWriter.h>
#import <AVFoundation/AVAssetWriterInput.h>
#import <AVFoundation/AVVideoSettings.h>
#import <AVFoundation/AVMediaFormat.h>
#import <AVFoundation/AVTime.h>
#import <CoreVideo/CoreVideo.h>
#import <ImageIO/ImageIO.h>

NSInteger LVOutputWidth(NSUInteger height, BOOL wide) {
    return 2 * lround(height * (wide ? 8.0/9 : 2.0/3));
}

NSInteger LVVideoBitrate(NSUInteger height, BOOL wide) {
    return MIN(12000000, MAX(2000000, LVOutputWidth(height,wide)*height*16));
}

@implementation LVMovie {
    AVAssetWriter *_writer;
    AVAssetWriterInput *_video, *_audio;
    AVAssetWriterInputPixelBufferAdaptor *_adaptor;
    CMVideoFormatDescriptionRef _jpegFormat;
    CMTime _origin, _lastVideo, _interval, _audioEnd, _delay;
    double _windowStart, _windowSum, _firstMean;
    NSUInteger _windowCount;
    NSMutableArray<NSArray *> *_pending;
    BOOL _wide, _finished;
    NSUInteger _channels;
}

- (instancetype)initWithURL:(NSURL *)url wide:(BOOL)wide channels:(NSUInteger)channels delayMS:(NSInteger)delay {
    if ((self = [super init])) {
        _url = url;
        _wide = wide;
        _channels = MIN(channels, 2);
        _delay = CMTimeMake(delay, 1000);
        _interval = CMTimeMake(1, 30);
        _firstMean = _avTrend = NAN;
    }
    return self;
}

- (void)dealloc {
    if (_jpegFormat) CFRelease(_jpegFormat);
}

- (NSString *)open:(CGImageRef)image {
    if ([NSFileManager.defaultManager fileExistsAtPath:_url.path]) return @"That clip already exists.";
    NSError *error;
    _writer = [[AVAssetWriter alloc] initWithURL:_url fileType:AVFileTypeQuickTimeMovie error:&error];
    if (!_writer) return error.localizedDescription ?: @"Could not create the movie.";
    // Encode the selected display aspect as square pixels, without the monitor controls.
    NSInteger h = CGImageGetHeight(image) & ~1UL;
    NSInteger w = LVOutputWidth(h,_wide);
    if (h < 2 || h > 1080) return @"Unsupported picture size.";
    NSDictionary *videoSettings = @{
        AVVideoCodecKey: AVVideoCodecTypeH264, AVVideoWidthKey: @(w), AVVideoHeightKey: @(h),
        AVVideoCompressionPropertiesKey: @{
            AVVideoAverageBitRateKey: @(LVVideoBitrate(h,_wide)),
            AVVideoAllowFrameReorderingKey: @NO, AVVideoMaxKeyFrameIntervalDurationKey: @2
        }
    };
    if (_usesMJPEG && CMVideoFormatDescriptionCreate(NULL, kCMVideoCodecType_JPEG,
        (int32_t)w, (int32_t)h, NULL, &_jpegFormat)) return @"Could not set up Motion JPEG.";
    _video = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo
        outputSettings:_usesMJPEG ? nil : videoSettings sourceFormatHint:_jpegFormat];
    _video.expectsMediaDataInRealTime = YES;
    _video.mediaTimeScale = 60000;
    if (!_usesMJPEG) _adaptor = [AVAssetWriterInputPixelBufferAdaptor assetWriterInputPixelBufferAdaptorWithAssetWriterInput:_video
        sourcePixelBufferAttributes:@{
            (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA),
            (id)kCVPixelBufferWidthKey: @(w), (id)kCVPixelBufferHeightKey: @(h),
            (id)kCVPixelBufferIOSurfacePropertiesKey: @{}
        }];
    if (![_writer canAddInput:_video]) return @"The video encoder is unavailable.";
    [_writer addInput:_video];
    if (_channels) {
        _audio = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeAudio outputSettings:_usesMJPEG ? nil : @{
            AVFormatIDKey: @(kAudioFormatMPEG4AAC), AVSampleRateKey: @48000,
            AVNumberOfChannelsKey: @(_channels), AVEncoderBitRateKey: @(_channels == 2 ? 160000 : 96000)
        }];
        _audio.expectsMediaDataInRealTime = YES;
        if (![_writer canAddInput:_audio]) return @"The audio encoder is unavailable.";
        [_writer addInput:_audio];
    }
    // The default 600-tick movie edit list rounds arbitrary millisecond delays.
    _writer.movieTimeScale = 60000;
    _writer.movieFragmentInterval = CMTimeMake(5, 1);
    if (![_writer startWriting]) {
        if (_usesMJPEG || _writer.error.code == AVErrorDiskFull)
            return _writer.error.localizedDescription ?: @"Encoder did not start.";
        // A device without a working hardware encoder can still mux JPEG and uncompressed PCM.
        _adaptor = nil;
        _audio = nil;
        _video = nil;
        _writer = nil;
        [NSFileManager.defaultManager removeItemAtURL:_url error:nil];
        _usesMJPEG = YES;
        return [self open:image];
    }
    [_writer startSessionAtSourceTime:kCMTimeZero];
    return nil;
}

- (BOOL)appendJPEG:(CGContextRef)ctx at:(CMTime)pts {
    CGImageRef copy = CGBitmapContextCreateImage(ctx);
    if (!copy) return NO;
    NSMutableData *data = [NSMutableData new];
    CGImageDestinationRef dest = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)data,
        CFSTR("public.jpeg"), 1, NULL);
    if (!dest) { CGImageRelease(copy); return NO; }
    NSDictionary *options = @{(id)kCGImageDestinationLossyCompressionQuality: @0.84};
    CGImageDestinationAddImage(dest, copy, (__bridge CFDictionaryRef)options);
    BOOL ok = CGImageDestinationFinalize(dest);
    CFRelease(dest);
    CGImageRelease(copy);
    CMBlockBufferRef block = NULL;
    CMSampleBufferRef sample = NULL;
    size_t n = data.length;
    CMSampleTimingInfo timing = {kCMTimeInvalid, pts, kCMTimeInvalid};
    ok = ok && n && !CMBlockBufferCreateWithMemoryBlock(NULL, NULL, n, NULL, NULL, 0, n, 0, &block)
        && !CMBlockBufferReplaceDataBytes(data.bytes, block, 0, n)
        && !CMSampleBufferCreateReady(NULL, block, _jpegFormat, 1, 1, &timing, 1, &n, &sample)
        && [_video appendSampleBuffer:sample];
    if (sample) CFRelease(sample);
    if (block) CFRelease(block);
    return ok;
}

- (NSString *)appendImage:(CGImageRef)image at:(CMTime)hostTime {
    if (_finished || !image || !CMTIME_IS_NUMERIC(hostTime)) return @"Invalid video sample.";
    if (!_writer) {
        NSString *error = [self open:image];
        if (error) return error;
    }
    if (_writer.status != AVAssetWriterStatusWriting)
        return _writer.error.localizedDescription ?: @"Video encoder stopped.";
    CMTime pts = _videoFrames ? CMTimeConvertScale(CMTimeSubtract(hostTime, _origin), 60000,
        kCMTimeRoundingMethod_Default) : kCMTimeZero;
    if (_videoFrames && CMTimeCompare(pts, _lastVideo) <= 0) {
        ++_timestampDrops;
        ++_droppedFrames;
        return nil;
    }
    if (!_video.readyForMoreMediaData) {
        ++_droppedFrames;
        return nil;
    }
    CVPixelBufferRef pixels = NULL;
    size_t w, h, stride = 0;
    void *base = NULL;
    if (_usesMJPEG) {
        CMVideoDimensions size = CMVideoFormatDescriptionGetDimensions(_jpegFormat);
        w = size.width;
        h = size.height;
    } else {
        CVPixelBufferPoolRef pool = _adaptor.pixelBufferPool;
        if (!pool || CVPixelBufferPoolCreatePixelBuffer(NULL, pool, &pixels) != kCVReturnSuccess)
            return @"Could not allocate video memory.";
        if (CVPixelBufferLockBaseAddress(pixels, 0) != kCVReturnSuccess) {
            CVPixelBufferRelease(pixels);
            return @"Could not access video memory.";
        }
        w = CVPixelBufferGetWidth(pixels);
        h = CVPixelBufferGetHeight(pixels);
        base = CVPixelBufferGetBaseAddress(pixels);
        stride = CVPixelBufferGetBytesPerRow(pixels);
    }
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(base, w, h, 8, stride, space,
        kCGBitmapByteOrder32Little | kCGImageAlphaNoneSkipFirst);
    CGColorSpaceRelease(space);
    BOOL ok = NO;
    if (ctx) {
        CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), image);
        if (_usesMJPEG) ok = [self appendJPEG:ctx at:pts];
        CGContextRelease(ctx);
    }
    if (pixels) {
        CVPixelBufferUnlockBaseAddress(pixels, 0);
        ok = ctx && [_adaptor appendPixelBuffer:pixels withPresentationTime:pts];
        CVPixelBufferRelease(pixels);
    }
    if (!ok) return _writer.error.localizedDescription ?: @"Could not write video.";
    if (!_videoFrames) _origin = hostTime;
    else {
        CMTime interval = CMTimeSubtract(pts, _lastVideo);
        double seconds = CMTimeGetSeconds(interval);
        if (seconds > _longestInterval) {
            _longestInterval = seconds;
            _longestAt = CMTimeGetSeconds(pts);
        }
        _interval = CMTimeMinimum(interval, CMTimeMake(1, 10));
    }
    _lastVideo = pts;
    ++_videoFrames;
    if (_pending) {
        NSArray *pending = _pending;
        _pending = nil;
        for (NSArray *pair in pending) {
            NSString *error = [self appendAudio:(__bridge CMSampleBufferRef)pair[0] at:[pair[1] CMTimeValue]];
            if (error) return error;
        }
    }
    // Compare full windows at video submission. Single end deltas fluctuate with audio buffer cadence.
    if (_audioBuffers && self.elapsed>=2) {
        if (!_windowCount) _windowStart=self.elapsed;
        _windowSum+=self.avDelta;
        ++_windowCount;
        if (self.elapsed-_windowStart>=5) {
            double mean=_windowSum/_windowCount;
            if (isfinite(_firstMean)) _avTrend=mean-_firstMean;
            else _firstMean=mean;
            _windowCount=0;
            _windowSum=0;
        }
    }
    return nil;
}

- (BOOL)fillGap:(CMItemCount)frames at:(CMTime)start format:(CMAudioFormatDescriptionRef)desc {
    const AudioStreamBasicDescription *format=CMAudioFormatDescriptionGetStreamBasicDescription(desc);
    if (frames>start.timescale*1.5 || !format->mBytesPerFrame || format->mBytesPerFrame>16 ||
        !(format->mFormatFlags & (kAudioFormatFlagIsFloat|kAudioFormatFlagIsSignedInteger))) return NO;
    size_t bytes=frames*format->mBytesPerFrame;
    if (format->mFormatFlags & kAudioFormatFlagIsNonInterleaved) bytes*=_channels;
    CMBlockBufferRef block=NULL;
    CMSampleBufferRef silence=NULL;
    BOOL ok=!CMBlockBufferCreateWithMemoryBlock(NULL,NULL,bytes,NULL,NULL,0,bytes,0,&block)
        && !CMBlockBufferFillDataBytes(0,block,0,bytes)
        && !CMAudioSampleBufferCreateReadyWithPacketDescriptions(NULL,block,desc,frames,start,NULL,&silence)
        && _audio.readyForMoreMediaData && [_audio appendSampleBuffer:silence];
    if (silence) CFRelease(silence);
    if (block) CFRelease(block);
    return ok;
}

- (NSString *)appendAudio:(CMSampleBufferRef)sample at:(CMTime)hostTime {
    if (_finished || !sample || !CMTIME_IS_NUMERIC(hostTime)) return @"Invalid audio sample.";
    if (!_channels) return nil;
    if (!_videoFrames) {
        // Audio can arrive first. Bound retained capture buffers while waiting for the video origin.
        if (!_pending) _pending = [NSMutableArray array];
        if (_pending.count == 16) [_pending removeObjectAtIndex:0];
        [_pending addObject:@[(__bridge id)sample,[NSValue valueWithCMTime:hostTime]]];
        return nil;
    }
    if (_writer.status != AVAssetWriterStatusWriting)
        return _writer.error.localizedDescription ?: @"Audio encoder stopped.";
    const AudioStreamBasicDescription *format =
        CMAudioFormatDescriptionGetStreamBasicDescription(CMSampleBufferGetFormatDescription(sample));
    if (!format || format->mFormatID != kAudioFormatLinearPCM || format->mChannelsPerFrame != _channels ||
        !(format->mSampleRate >= 1 && format->mSampleRate <= 384000) || CMSampleBufferGetNumSamples(sample)<=0)
        return @"The audio input did not deliver PCM.";
    // Shift only audio. Discard samples preceding the first picture, preserving sub-buffer alignment.
    CMTime pts = CMTimeAdd(CMTimeSubtract(hostTime, _origin), _delay);
    CMTimeScale rate = (CMTimeScale)lround(format->mSampleRate);
    pts = CMTimeConvertScale(pts, rate, kCMTimeRoundingMethod_Default);
    CMTime earliest = _audioBuffers ? CMTimeConvertScale(_audioEnd,rate,kCMTimeRoundingMethod_Default)
                                   : CMTimeMake(0,rate);
    if (!CMTIME_IS_NUMERIC(pts)) return @"Invalid audio timestamp.";
    if (_audioBuffers && pts.value>=earliest.value-1 && pts.value<=earliest.value+1) pts = earliest;
    // A PCM movie otherwise concatenates buffers across missing samples, moving all later audio early.
    if (_audioBuffers && pts.value>earliest.value) {
        CMItemCount missing=pts.value-earliest.value;
        if (missing>rate/500) ++_audioGaps;
        if (![self fillGap:missing at:earliest format:CMSampleBufferGetFormatDescription(sample)])
            return @"Could not bridge a gap in the audio stream. Check the audio input.";
    }
    CMSampleBufferRef trimmed = NULL;
    if (pts.value < earliest.value) {
        CMItemCount count = CMSampleBufferGetNumSamples(sample);
        if (pts.value <= earliest.value-count) {
            if (_audioBuffers) ++_droppedAudioBuffers;
            return nil;
        }
        CMItemCount skip = earliest.value-pts.value;
        CFRange range = CFRangeMake(skip,count-skip);
        if (CMSampleBufferCopySampleBufferForRange(NULL, sample, range, &trimmed))
            return @"Could not align the first audio buffer.";
        sample = trimmed;
        pts = earliest;
    }
    CMSampleTimingInfo timing = { CMTimeMake(1, rate), pts, kCMTimeInvalid };
    CMSampleBufferRef aligned = NULL;
    OSStatus status = CMSampleBufferCreateCopyWithNewTiming(NULL, sample, 1, &timing, &aligned);
    if (trimmed) CFRelease(trimmed);
    if (status) return @"Invalid audio timestamp.";
    CMItemCount samples = CMSampleBufferGetNumSamples(aligned);
    BOOL ok = _audio.readyForMoreMediaData && [_audio appendSampleBuffer:aligned];
    CFRelease(aligned);
    if (!ok) {
        ++_droppedAudioBuffers;
        return _writer.error.localizedDescription ?: @"Audio encoder could not keep up.";
    }
    _audioEnd = CMTimeMake(pts.value+samples,rate);
    ++_audioBuffers;
    return nil;
}

- (NSTimeInterval)elapsed { return _videoFrames ? CMTimeGetSeconds(_lastVideo) : 0; }
- (NSTimeInterval)duration { return _videoFrames ? self.elapsed+CMTimeGetSeconds(_interval) : 0; }
- (NSTimeInterval)avDelta { return _audioBuffers ? CMTimeGetSeconds(_audioEnd)-self.duration : NAN; }

- (void)finish:(void (^)(NSString *))completion {
    if (_finished) return;
    _finished = YES;
    if (!_videoFrames || _writer.status != AVAssetWriterStatusWriting) {
        NSString *reason = _writer.error.localizedDescription;
        if (_writer.status == AVAssetWriterStatusWriting) [_writer cancelWriting];
        completion(reason ?: @"No video frames were recorded.");
        return;
    }
    [_writer endSessionAtSourceTime:CMTimeAdd(_lastVideo, _interval)];
    [_video markAsFinished];
    [_audio markAsFinished];
    [_writer finishWritingWithCompletionHandler:^{
        completion(self->_writer.status == AVAssetWriterStatusCompleted ? nil :
            self->_writer.error.localizedDescription ?: @"Could not finish the movie.");
    }];
}
@end
