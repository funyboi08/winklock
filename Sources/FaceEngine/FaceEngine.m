#import "FaceEngine.h"
#import <Vision/Vision.h>
#import <math.h>

static const NSUInteger kMaxFaces = 3;

@interface WLFace ()
@property (nonatomic) CGRect box;
@property (nonatomic) float yaw;
@property (nonatomic) float pitch;
@property (nonatomic) float quality;
@property (nonatomic) float leftEye;
@property (nonatomic) float rightEye;
@property (nonatomic) float shape;
@property (nonatomic) float leftDetail;
@property (nonatomic) float rightDetail;
@property (nonatomic, nullable) NSData *print;
@property (nonatomic) uint64_t printRevision;
@end

@implementation WLFace
@end

/// Height over width of an eye outline, measured along the eye's own axis so head tilt cancels out.
static float eyeOpenness(VNFaceLandmarkRegion2D *_Nullable eye, CGSize size) {
    NSUInteger n = eye.pointCount;
    if (n < 4) return 0;
    const CGPoint *p = [eye pointsInImageOfSize:size];
    CGPoint a = p[0], b = p[0];
    for (NSUInteger i = 1; i < n; i++) {
        if (p[i].x < a.x) a = p[i];
        if (p[i].x > b.x) b = p[i];
    }
    double dx = b.x - a.x, dy = b.y - a.y, width = hypot(dx, dy);
    if (width < 1) return 0;
    double top = 0, bottom = 0;
    for (NSUInteger i = 0; i < n; i++) {
        double d = (dx * (p[i].y - a.y) - dy * (p[i].x - a.x)) / width;
        top = fmax(top, d);
        bottom = fmin(bottom, d);
    }
    return (float)((top - bottom) / width);
}

static CGPoint middle(VNFaceLandmarkRegion2D *region, CGSize size) {
    const CGPoint *p = [region pointsInImageOfSize:size];
    CGPoint sum = CGPointZero;
    for (NSUInteger i = 0; i < region.pointCount; i++) sum = CGPointMake(sum.x + p[i].x, sum.y + p[i].y);
    return CGPointMake(sum.x / region.pointCount, sum.y / region.pointCount);
}

/// Halfway between the corners of an eye. The corners stay where they are when the eye closes.
static CGPoint eyeCentre(VNFaceLandmarkRegion2D *eye, CGSize size) {
    const CGPoint *p = [eye pointsInImageOfSize:size];
    CGPoint a = p[0], b = p[0];
    for (NSUInteger i = 1; i < eye.pointCount; i++) {
        if (p[i].x < a.x) a = p[i];
        if (p[i].x > b.x) b = p[i];
    }
    return CGPointMake((a.x + b.x) / 2, (a.y + b.y) / 2);
}

static float faceShape(VNFaceLandmarks2D *_Nullable marks, CGSize size) {
    if (!marks.leftEye.pointCount || !marks.rightEye.pointCount || !marks.outerLips.pointCount) return 0;
    CGPoint l = eyeCentre(marks.leftEye, size), r = eyeCentre(marks.rightEye, size), m = middle(marks.outerLips, size);
    double dx = r.x - l.x, dy = r.y - l.y, width = hypot(dx, dy);
    if (width < 1) return 0;
    return (float)(fabs(dx * (m.y - l.y) - dy * (m.x - l.x)) / (width * width));
}

static int compareBytes(const void *a, const void *b) { return *(const uint8_t *)a - *(const uint8_t *)b; }

/// Spread between the dark and light parts around an eye, relative to its brightness.
static float eyeDetail(CVPixelBufferRef _Nullable buffer, VNFaceLandmarkRegion2D *_Nullable eye, double eyeDistance) {
    if (!buffer || !eye.pointCount || eyeDistance < 8) return 0;
    BOOL planar = CVPixelBufferIsPlanar(buffer);
    size_t width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer);
    size_t row = planar ? CVPixelBufferGetBytesPerRowOfPlane(buffer, 0) : CVPixelBufferGetBytesPerRow(buffer);
    size_t step = planar ? 1 : 4, green = planar ? 0 : 1;
    CGPoint c = eyeCentre(eye, CGSizeMake(width, height));
    enum { kAcross = 14, kDown = 9 };
    uint8_t light[kAcross * kDown];
    if (CVPixelBufferLockBaseAddress(buffer, kCVPixelBufferLock_ReadOnly) != kCVReturnSuccess) return 0;
    const uint8_t *base = planar ? CVPixelBufferGetBaseAddressOfPlane(buffer, 0) : CVPixelBufferGetBaseAddress(buffer);
    double total = 0;
    int n = 0;
    for (int j = 0; j < kDown; j++) {
        for (int i = 0; i < kAcross; i++) {
            long x = lround(c.x + ((i + 0.5) / kAcross - 0.5) * eyeDistance * 0.50);
            long y = lround(height - 1 - c.y + ((j + 0.5) / kDown - 0.5) * eyeDistance * 0.26);
            if (x < 1 || y < 1 || x + 1 >= (long)width || y + 1 >= (long)height) continue;
            // Averages 3 x 3 pixels, so camera noise does not count as detail.
            int sum = 0;
            for (long v = y - 1; v <= y + 1; v++) for (long u = x - 1; u <= x + 1; u++) sum += base[v * row + u * step + green];
            light[n++] = (uint8_t)(sum / 9);
            total += sum / 9.0;
        }
    }
    CVPixelBufferUnlockBaseAddress(buffer, kCVPixelBufferLock_ReadOnly);
    if (n < kAcross * kDown / 2 || total < n) return 0;
    qsort(light, n, 1, compareBytes);
    return (float)fmin(1, (light[n * 9 / 10] - light[n / 10]) / (total / n));
}

static NSData *_Nullable normalised(NSData *data) {
    NSUInteger n = data.length / sizeof(float);
    const float *v = data.bytes;
    double sum = 0;
    for (NSUInteger i = 0; i < n; i++) sum += (double)v[i] * v[i];
    double length = sqrt(sum);
    if (!isfinite(length) || length < 1e-6) return nil;
    NSMutableData *out = [NSMutableData dataWithLength:n * sizeof(float)];
    float *o = out.mutableBytes;
    for (NSUInteger i = 0; i < n; i++) o[i] = (float)(v[i] / length);
    return out;
}

@implementation WLFaceEngine

+ (Class)printRequestClass {
    Class c = NSClassFromString(@"VNCreateFaceprintRequest");
    return [c isSubclassOfClass:[VNImageBasedRequest class]] ? c : Nil;
}

+ (BOOL)isAvailable {
    return [self printRequestClass] != Nil;
}

- (void)warmUp {
    CVPixelBufferRef buffer = NULL;
    if (CVPixelBufferCreate(NULL, 320, 240, kCVPixelFormatType_32BGRA, NULL, &buffer) != kCVReturnSuccess) return;
    CVPixelBufferLockBaseAddress(buffer, 0);
    memset(CVPixelBufferGetBaseAddress(buffer), 0x7f, CVPixelBufferGetDataSize(buffer));
    CVPixelBufferUnlockBaseAddress(buffer, 0);
    VNImageRequestHandler *handler = [[VNImageRequestHandler alloc] initWithCVPixelBuffer:buffer options:@{}];
    VNFaceObservation *dummy = [VNFaceObservation observationWithBoundingBox:CGRectMake(.3, .2, .4, .55)];
    [handler performRequests:@[ [VNDetectFaceRectanglesRequest new] ] error:nil];
    [self describe:@[ dummy ] handler:handler size:CGSizeMake(320, 240) buffer:NULL];
    CVPixelBufferRelease(buffer);
}

- (NSArray<WLFace *> *)facesInPixelBuffer:(CVPixelBufferRef)buffer {
    CGSize size = CGSizeMake(CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer));
    return [self facesWithHandler:[[VNImageRequestHandler alloc] initWithCVPixelBuffer:buffer options:@{}] size:size buffer:buffer];
}

- (NSArray<WLFace *> *)facesInImage:(CGImageRef)image {
    CGSize size = CGSizeMake(CGImageGetWidth(image), CGImageGetHeight(image));
    return [self facesWithHandler:[[VNImageRequestHandler alloc] initWithCGImage:image options:@{}] size:size buffer:NULL];
}

- (NSArray<WLFace *> *)facesWithHandler:(VNImageRequestHandler *)handler size:(CGSize)size buffer:(nullable CVPixelBufferRef)buffer {
    VNDetectFaceRectanglesRequest *detect = [VNDetectFaceRectanglesRequest new];
    if (![handler performRequests:@[ detect ] error:nil] || detect.results.count == 0) return @[];
    NSArray<VNFaceObservation *> *faces =
        [detect.results sortedArrayUsingComparator:^NSComparisonResult(VNFaceObservation *a, VNFaceObservation *b) {
            CGFloat x = a.boundingBox.size.width, y = b.boundingBox.size.width;
            return x > y ? NSOrderedAscending : x < y ? NSOrderedDescending : NSOrderedSame;
        }];
    if (faces.count > kMaxFaces) faces = [faces subarrayWithRange:NSMakeRange(0, kMaxFaces)];
    return [self describe:faces handler:handler size:size buffer:buffer];
}

/// Runs landmarks, quality and the face descriptor on known face boxes.
- (NSArray<WLFace *> *)describe:(NSArray<VNFaceObservation *> *)faces
                        handler:(VNImageRequestHandler *)handler
                           size:(CGSize)size
                         buffer:(nullable CVPixelBufferRef)buffer {
    NSMutableArray<WLFace *> *out = [NSMutableArray array];
    // One face at a time, so results can never be attributed to the wrong person.
    for (VNFaceObservation *face in faces) {
        WLFace *f = [WLFace new];
        f.box = face.boundingBox;
        f.yaw = face.yaw.floatValue;
        f.pitch = face.pitch.floatValue;

        VNDetectFaceLandmarksRequest *landmarks = [VNDetectFaceLandmarksRequest new];
        VNDetectFaceCaptureQualityRequest *quality = [VNDetectFaceCaptureQualityRequest new];
        landmarks.inputFaceObservations = @[ face ];
        quality.inputFaceObservations = @[ face ];
        if ([handler performRequests:@[ landmarks, quality ] error:nil]) {
            VNFaceLandmarks2D *marks = landmarks.results.firstObject.landmarks;
            f.leftEye = eyeOpenness(marks.leftEye, size);
            f.rightEye = eyeOpenness(marks.rightEye, size);
            f.shape = faceShape(marks, size);
            if (f.shape > 0) {
                CGPoint l = eyeCentre(marks.leftEye, size), r = eyeCentre(marks.rightEye, size);
                double apart = hypot(r.x - l.x, r.y - l.y);
                f.leftDetail = eyeDetail(buffer, marks.leftEye, apart);
                f.rightDetail = eyeDetail(buffer, marks.rightEye, apart);
            }
            f.quality = quality.results.firstObject.faceCaptureQuality.floatValue;
        }
        [self addPrintTo:f face:face handler:handler];
        [out addObject:f];
    }
    return out;
}

/// The only place that touches private API. Any surprise leaves `print` nil.
- (void)addPrintTo:(WLFace *)f face:(VNFaceObservation *)face handler:(VNImageRequestHandler *)handler {
    Class requestClass = [WLFaceEngine printRequestClass];
    if (!requestClass) return;
    @try {
        VNImageBasedRequest *request = [requestClass new];
        [request setValue:@[ face ] forKey:@"inputFaceObservations"];
        if (![handler performRequests:@[ request ] error:nil] || request.results.count != 1) return;
        id print = [request.results.firstObject valueForKey:@"faceprint"];
        NSData *data = [print valueForKey:@"descriptorData"];
        NSUInteger count = [[print valueForKey:@"elementCount"] unsignedIntegerValue];
        if (![data isKindOfClass:[NSData class]] || count < 64 || data.length != count * sizeof(float)) return;
        f.printRevision = [[print valueForKey:@"requestRevision"] unsignedLongLongValue];
        f.print = normalised(data);
    } @catch (NSException *e) {
        f.print = nil;
    }
}

@end
