#import <CoreVideo/CoreVideo.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// One face found in one frame.
@interface WLFace : NSObject
/// Position in the frame, 0 to 1, origin bottom left.
@property (nonatomic, readonly) CGRect box;
/// Head turn in radians.
@property (nonatomic, readonly) float yaw;
@property (nonatomic, readonly) float pitch;
/// Apple's capture quality, 0 to 1.
@property (nonatomic, readonly) float quality;
/// Eye height divided by eye width. Falls towards 0 as the eye closes.
@property (nonatomic, readonly) float leftEye;
@property (nonatomic, readonly) float rightEye;
/// Eyes-to-mouth distance over the distance between the eyes. It shrinks when a flat photo is tilted,
/// but not when somebody blinks. 0 if unknown.
@property (nonatomic, readonly) float shape;
/// How much light and dark there is in each eye area, 0 to 1. An eyelid has lashes and a crease, a
/// finger or a strip of paper is smooth. 0 if unknown.
@property (nonatomic, readonly) float leftDetail;
@property (nonatomic, readonly) float rightDetail;
/// Unit-length face descriptor (Float32), or nil if it could not be made.
@property (nonatomic, readonly, nullable) NSData *print;
/// Version of the macOS model that made `print`. Descriptors only compare within one version.
@property (nonatomic, readonly) uint64_t printRevision;
@end

/// Uses the face recognition model built into macOS.
///
/// `VNCreateFaceprintRequest` is a private Vision class. Every call to it is guarded: if Apple
/// removes or changes it, `print` is nil and nothing can match.
@interface WLFaceEngine : NSObject
@property (class, nonatomic, readonly) BOOL isAvailable;
/// Loads the models ahead of the first camera frame.
- (void)warmUp;
/// Largest faces first, at most three.
- (NSArray<WLFace *> *)facesInPixelBuffer:(CVPixelBufferRef)buffer;
- (NSArray<WLFace *> *)facesInImage:(CGImageRef)image;
@end

NS_ASSUME_NONNULL_END
