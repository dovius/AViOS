#import "Movie.h"
#import <AVFoundation/AVError.h>
#import <AVFAudio/AVAudioSettings.h>
#import <AVFoundation/AVAssetWriter.h>
#import <AVFoundation/AVAssetWriterInput.h>
#import <AVFoundation/AVVideoSettings.h>
#import <AVFoundation/AVMediaFormat.h>
#import <CoreVideo/CoreVideo.h>
#import <ImageIO/ImageIO.h>

@implementation LVMovie {
    AVAssetWriter *_writer;
    AVAssetWriterInput *_video, *_audio;
    AVAssetWriterInputPixelBufferAdaptor *_adaptor;
    CMVideoFormatDescriptionRef _jpegFormat;
    CMTime _origin, _lastVideo, _interval, _lastAudio, _delay;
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
    NSInteger w = 2 * lround(h * (_wide ? 8.0/9 : 2.0/3));
    if (h < 2 || h > 1080) return @"Unsupported picture size.";
    NSDictionary *videoSettings = @{
        AVVideoCodecKey: AVVideoCodecTypeH264, AVVideoWidthKey: @(w), AVVideoHeightKey: @(h),
        AVVideoCompressionPropertiesKey: @{
            AVVideoAverageBitRateKey: @(MIN(12000000, MAX(2000000, w*h*16))),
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
    if (!_video.readyForMoreMediaData || (_videoFrames && CMTimeCompare(pts, _lastVideo) <= 0)) {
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
    else _interval = CMTimeMinimum(CMTimeSubtract(pts, _lastVideo), CMTimeMake(1, 10));
    _lastVideo = pts;
    ++_videoFrames;
    return nil;
}

- (NSString *)appendAudio:(CMSampleBufferRef)sample at:(CMTime)hostTime {
    if (_finished || !sample || !CMTIME_IS_NUMERIC(hostTime)) return @"Invalid audio sample.";
    if (!_videoFrames || !_audio) return nil;
    if (_writer.status != AVAssetWriterStatusWriting)
        return _writer.error.localizedDescription ?: @"Audio encoder stopped.";
    const AudioStreamBasicDescription *format =
        CMAudioFormatDescriptionGetStreamBasicDescription(CMSampleBufferGetFormatDescription(sample));
    if (!format || format->mFormatID != kAudioFormatLinearPCM || !(format->mSampleRate > 0))
        return @"The audio input did not deliver PCM.";
    // Shift only audio. Discard samples preceding the first picture, preserving sub-buffer alignment.
    CMTime pts = CMTimeAdd(CMTimeSubtract(hostTime, _origin), _delay);
    CMTimeScale rate = (CMTimeScale)lround(format->mSampleRate);
    pts = CMTimeConvertScale(pts, rate, kCMTimeRoundingMethod_Default);
    if (_audioBuffers && CMTimeCompare(pts, _lastAudio) <= 0) return nil;
    CMSampleBufferRef trimmed = NULL;
    if (pts.value < 0) {
        CMItemCount count = CMSampleBufferGetNumSamples(sample);
        if (pts.value <= -count) return nil;
        CFRange range = CFRangeMake(-pts.value, count + pts.value);
        if (CMSampleBufferCopySampleBufferForRange(NULL, sample, range, &trimmed))
            return @"Could not align the first audio buffer.";
        sample = trimmed;
        pts = CMTimeMake(0, rate);
    }
    CMSampleTimingInfo timing = { CMTimeMake(1, rate), pts, kCMTimeInvalid };
    CMSampleBufferRef aligned = NULL;
    OSStatus status = CMSampleBufferCreateCopyWithNewTiming(NULL, sample, 1, &timing, &aligned);
    if (trimmed) CFRelease(trimmed);
    if (status) return @"Invalid audio timestamp.";
    BOOL ok = _audio.readyForMoreMediaData && [_audio appendSampleBuffer:aligned];
    CFRelease(aligned);
    if (!ok) return _writer.error.localizedDescription ?: @"Audio encoder could not keep up.";
    _lastAudio = pts;
    ++_audioBuffers;
    return nil;
}

- (NSTimeInterval)elapsed { return _videoFrames ? CMTimeGetSeconds(_lastVideo) : 0; }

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
