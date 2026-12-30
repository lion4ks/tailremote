#import <CoreGraphics/CoreGraphics.h>
#import <CoreVideo/CoreVideo.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
CF_IMPLICIT_BRIDGING_ENABLED

/// Screen capture through CGDisplayStream, for Macs without Metal.
@interface TRLegacyCapture : NSObject
- (nullable instancetype)initWithDisplay:(CGDirectDisplayID)display
                                   width:(size_t)width
                                  height:(size_t)height
                             pixelFormat:(uint32_t)pixelFormat
                              showCursor:(BOOL)showCursor
                                interval:(double)interval
                                   queue:(dispatch_queue_t)queue
                                 handler:(void (^)(CVPixelBufferRef buffer))handler
    NS_SWIFT_NAME(init(display:width:height:pixelFormat:showCursor:interval:queue:handler:));
- (void)stop;
@end

CF_IMPLICIT_BRIDGING_DISABLED
NS_ASSUME_NONNULL_END
