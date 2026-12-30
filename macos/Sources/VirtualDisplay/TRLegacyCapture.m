#import "TRLegacyCapture.h"
#import <IOSurface/IOSurface.h>
#include <dlfcn.h>
#include <stdatomic.h>
#include <string.h>

typedef void (^TRStreamHandler)(int32_t status, uint64_t time, IOSurfaceRef surface, const void *update);
typedef void *(*TRCreate)(uint32_t, size_t, size_t, int32_t, CFDictionaryRef, dispatch_queue_t, TRStreamHandler);
typedef int32_t (*TRControl)(void *);

static CFStringRef TRKey(const char *name) {
    CFStringRef *value = (CFStringRef *)dlsym(RTLD_DEFAULT, name);
    return value ? *value : NULL;
}

// The stream reuses its surfaces, so keep a private copy of each frame.
static CVPixelBufferRef TRCopy(IOSurfaceRef surface) {
    size_t width = IOSurfaceGetWidth(surface), height = IOSurfaceGetHeight(surface);
    NSDictionary *attrs = @{ (__bridge NSString *)kCVPixelBufferIOSurfacePropertiesKey: @{} };
    CVPixelBufferRef out = NULL;
    if (CVPixelBufferCreate(NULL, width, height, IOSurfaceGetPixelFormat(surface),
                            (__bridge CFDictionaryRef)attrs, &out) != kCVReturnSuccess) return NULL;
    IOSurfaceLock(surface, kIOSurfaceLockReadOnly, NULL);
    CVPixelBufferLockBaseAddress(out, 0);
    size_t planes = IOSurfaceGetPlaneCount(surface);
    for (size_t i = 0; i < (planes ? planes : 1); i++) {
        const uint8_t *src = planes ? IOSurfaceGetBaseAddressOfPlane(surface, i) : IOSurfaceGetBaseAddress(surface);
        uint8_t *dst = planes ? CVPixelBufferGetBaseAddressOfPlane(out, i) : CVPixelBufferGetBaseAddress(out);
        size_t srcRow = planes ? IOSurfaceGetBytesPerRowOfPlane(surface, i) : IOSurfaceGetBytesPerRow(surface);
        size_t dstRow = planes ? CVPixelBufferGetBytesPerRowOfPlane(out, i) : CVPixelBufferGetBytesPerRow(out);
        size_t rows = planes ? IOSurfaceGetHeightOfPlane(surface, i) : height;
        for (size_t y = 0; y < rows; y++) {
            memcpy(dst + y * dstRow, src + y * srcRow, MIN(srcRow, dstRow));
        }
    }
    CVPixelBufferUnlockBaseAddress(out, 0);
    IOSurfaceUnlock(surface, kIOSurfaceLockReadOnly, NULL);
    return out;
}

@implementation TRLegacyCapture {
    void *_stream;
    TRControl _stopStream;
    atomic_bool _stopped;
    atomic_bool _gotFrame;
    dispatch_queue_t _queue;
    dispatch_source_t _timer;
    NSData *_previous;
}

// Second fallback: take a screenshot, scaled to the requested size.
- (CVPixelBufferRef)screenshot:(CGDirectDisplayID)display width:(size_t)width height:(size_t)height CF_RETURNS_RETAINED {
    typedef CGImageRef (*TRShot)(uint32_t);
    TRShot shot = (TRShot)dlsym(RTLD_DEFAULT, "CGDisplayCreateImage");
    CGImageRef image = shot ? shot(display) : NULL;
    if (!image) return NULL;
    NSDictionary *attrs = @{ (__bridge NSString *)kCVPixelBufferIOSurfacePropertiesKey: @{} };
    CVPixelBufferRef out = NULL;
    if (CVPixelBufferCreate(NULL, width, height, kCVPixelFormatType_32BGRA,
                            (__bridge CFDictionaryRef)attrs, &out) != kCVReturnSuccess) {
        CGImageRelease(image);
        return NULL;
    }
    CVPixelBufferLockBaseAddress(out, 0);
    void *base = CVPixelBufferGetBaseAddress(out);
    size_t row = CVPixelBufferGetBytesPerRow(out);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(base, width, height, 8, row, space,
        (uint32_t)kCGImageAlphaPremultipliedFirst | (uint32_t)kCGBitmapByteOrder32Little);
    BOOL changed = NO;
    if (context) {
        CGContextDrawImage(context, CGRectMake(0, 0, width, height), image);
        // Skip identical frames so a still screen costs little to encode.
        changed = !_previous || _previous.length != row * height || memcmp(_previous.bytes, base, row * height) != 0;
        if (changed) _previous = [NSData dataWithBytes:base length:row * height];
        CGContextRelease(context);
    }
    CGColorSpaceRelease(space);
    CVPixelBufferUnlockBaseAddress(out, 0);
    CGImageRelease(image);
    if (!changed) { CVPixelBufferRelease(out); return NULL; }
    return out;
}

- (void)startScreenshots:(CGDirectDisplayID)display width:(size_t)width height:(size_t)height
                interval:(double)interval handler:(void (^)(CVPixelBufferRef))handler {
    if (atomic_load(&_stopped) || _timer) return;
    NSLog(@"Legacy capture: using screenshots");
    _timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, _queue);
    uint64_t step = (uint64_t)(MAX(interval, 1.0 / 30) * NSEC_PER_SEC);
    dispatch_source_set_timer(_timer, DISPATCH_TIME_NOW, step, step / 10);
    __block BOOL reported = NO;
    dispatch_source_set_event_handler(_timer, ^{
        if (atomic_load(&self->_stopped)) return;
        CVPixelBufferRef buffer = [self screenshot:display width:width height:height];
        if (!buffer) return;
        if (!reported) {
            reported = YES;
            NSLog(@"Legacy capture: first screenshot frame");
        }
        handler(buffer);
        CVPixelBufferRelease(buffer);
    });
    dispatch_resume(_timer);
}

- (instancetype)initWithDisplay:(CGDirectDisplayID)display width:(size_t)width height:(size_t)height
                    pixelFormat:(uint32_t)pixelFormat showCursor:(BOOL)showCursor interval:(double)interval
                          queue:(dispatch_queue_t)queue handler:(void (^)(CVPixelBufferRef))handler {
    if (!(self = [super init])) return nil;
    _queue = queue;
    NSLog(@"Legacy capture: starting %zux%zu", width, height);
    TRCreate create = (TRCreate)dlsym(RTLD_DEFAULT, "CGDisplayStreamCreateWithDispatchQueue");
    TRControl start = (TRControl)dlsym(RTLD_DEFAULT, "CGDisplayStreamStart");
    _stopStream = (TRControl)dlsym(RTLD_DEFAULT, "CGDisplayStreamStop");
    if (!create || !start || !_stopStream) {
        NSLog(@"Legacy capture: CGDisplayStream is not available");
        dispatch_async(queue, ^{
            [self startScreenshots:display width:width height:height interval:interval handler:handler];
        });
        return self;
    }
    NSMutableDictionary *options = [NSMutableDictionary dictionary];
    CFStringRef cursor = TRKey("kCGDisplayStreamShowCursor");
    CFStringRef frameTime = TRKey("kCGDisplayStreamMinimumFrameTime");
    if (cursor) options[(__bridge NSString *)cursor] = @(showCursor);
    if (frameTime) options[(__bridge NSString *)frameTime] = @(interval);

    __block BOOL reported = NO;
    _stream = create(display, width, height, (int32_t)pixelFormat, (__bridge CFDictionaryRef)options, queue,
                     ^(int32_t status, uint64_t time, IOSurfaceRef surface, const void *update) {
        if (status == 3) {  // stopped: no more callbacks
            // Releasing the stream frees this block and what it captured,
            // so finish with self before the release.
            void *stream = self->_stream;
            self->_stream = NULL;
            if (stream) CFRelease(stream);
            return;
        }
        if (status != 0 || !surface || atomic_load(&self->_stopped) || self->_timer) return;
        CVPixelBufferRef buffer = TRCopy(surface);
        if (!buffer) return;
        atomic_store(&self->_gotFrame, true);
        if (!reported) {
            reported = YES;
            NSLog(@"Legacy capture: first frame %zux%zu", CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer));
        }
        handler(buffer);
        CVPixelBufferRelease(buffer);
    });
    int32_t error = _stream ? start(_stream) : -1;
    if (error != 0) {
        NSLog(@"Legacy capture: stream failed with error %d", error);
        if (_stream) { CFRelease(_stream); _stream = NULL; }
    } else {
        NSLog(@"Legacy capture: stream started");
    }
    dispatch_time_t wait = dispatch_time(DISPATCH_TIME_NOW, error == 0 ? 2 * NSEC_PER_SEC : 0);
    dispatch_after(wait, queue, ^{
        if (!atomic_load(&self->_gotFrame)) {
            [self startScreenshots:display width:width height:height interval:interval handler:handler];
        }
    });
    return self;
}

- (void)stop {
    if (atomic_exchange(&_stopped, true)) return;
    dispatch_async(_queue, ^{
        if (self->_timer) { dispatch_source_cancel(self->_timer); self->_timer = nil; }
        if (self->_stream) self->_stopStream(self->_stream);
    });
}

@end
