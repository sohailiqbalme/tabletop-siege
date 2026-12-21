#include <jni.h>
#include <android/log.h>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <vector>

extern "C" {
#include "apriltag.h"
#include "tag36h11.h"
}

#define TAG "AprilTagJNI"

namespace {

struct DetectorHandle {
    apriltag_family_t* family = nullptr;
    apriltag_detector_t* detector = nullptr;
    std::vector<uint8_t> scratch;
};

constexpr int kStrideDoubles = 14;

inline double edgeLen(const double p0[2], const double p1[2]) {
    const double dx = p1[0] - p0[0];
    const double dy = p1[1] - p0[1];
    return std::sqrt(dx * dx + dy * dy);
}

}  // namespace

extern "C" JNIEXPORT jlong JNICALL
Java_com_tabletopsiege_tabletop_1siege_NativeVisionController_nativeCreate(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jfloat quadDecimate,
    jint threads
) {
    auto* handle = new DetectorHandle();
    handle->family = tag36h11_create();
    handle->detector = apriltag_detector_create();
    apriltag_detector_add_family(handle->detector, handle->family);
    handle->detector->quad_decimate = quadDecimate < 1.0f ? 1.0f : quadDecimate;
    handle->detector->quad_sigma = 0.0f;
    handle->detector->nthreads = threads < 1 ? 1 : (threads > 4 ? 4 : threads);
    handle->detector->debug = 0;
    handle->detector->refine_edges = 1;
    __android_log_print(
        ANDROID_LOG_INFO,
        TAG,
        "Initialized tag36h11 detector (decimate=%.1f, threads=%d)",
        handle->detector->quad_decimate,
        handle->detector->nthreads
    );
    return reinterpret_cast<jlong>(handle);
}

extern "C" JNIEXPORT void JNICALL
Java_com_tabletopsiege_tabletop_1siege_NativeVisionController_nativeDestroy(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handlePtr
) {
    if (handlePtr == 0) return;
    auto* handle = reinterpret_cast<DetectorHandle*>(handlePtr);
    if (handle->detector != nullptr) {
        apriltag_detector_destroy(handle->detector);
    }
    if (handle->family != nullptr) {
        tag36h11_destroy(handle->family);
    }
    delete handle;
}

extern "C" JNIEXPORT jdoubleArray JNICALL
Java_com_tabletopsiege_tabletop_1siege_NativeVisionController_nativeDetect(
    JNIEnv* env,
    jobject /*thiz*/,
    jlong handlePtr,
    jobject yBuffer,
    jint width,
    jint height,
    jint rowStride,
    jint pixelStride,
    jdouble fovDeg,
    jdouble tagSizeMeters,
    jfloat minMargin
) {
    if (handlePtr == 0 || yBuffer == nullptr || width <= 0 || height <= 0) {
        return env->NewDoubleArray(0);
    }

    auto* handle = reinterpret_cast<DetectorHandle*>(handlePtr);
    auto* rawPtr = static_cast<uint8_t*>(env->GetDirectBufferAddress(yBuffer));
    if (rawPtr == nullptr) {
        return env->NewDoubleArray(0);
    }

    const jlong capacity = env->GetDirectBufferCapacity(yBuffer);
    if (capacity < static_cast<jlong>(rowStride) * (height - 1) + width) {
        return env->NewDoubleArray(0);
    }

    // Zero-copy fast path when Y plane is tightly packed; reusable scratch buffer otherwise.
    uint8_t* frameBuf = rawPtr;
    if (pixelStride != 1 || rowStride != width) {
        const size_t needed = static_cast<size_t>(width) * static_cast<size_t>(height);
        if (handle->scratch.size() != needed) {
            handle->scratch.resize(needed);
        }
        uint8_t* dst = handle->scratch.data();
        for (int y = 0; y < height; ++y) {
            const uint8_t* srcRow = rawPtr + static_cast<size_t>(y) * rowStride;
            uint8_t* dstRow = dst + static_cast<size_t>(y) * width;
            if (pixelStride == 1) {
                std::memcpy(dstRow, srcRow, static_cast<size_t>(width));
            } else {
                for (int x = 0; x < width; ++x) {
                    dstRow[x] = srcRow[x * pixelStride];
                }
            }
        }
        frameBuf = dst;
    }

    // Aggregate-initialize because image_u8_t declares width/height/stride as const int32_t.
    image_u8_t im = {width, height, width, frameBuf};

    zarray_t* detections = apriltag_detector_detect(handle->detector, &im);
    const int total = zarray_size(detections);

    std::vector<jdouble> packed;
    packed.reserve(static_cast<size_t>(total) * kStrideDoubles);

    const double halfFovRad = (fovDeg * M_PI / 180.0) * 0.5;
    const double focalPx = (width * 0.5) / std::tan(halfFovRad);

    for (int i = 0; i < total; ++i) {
        apriltag_detection_t* det = nullptr;
        zarray_get(detections, i, &det);
        if (det == nullptr) continue;
        if (det->hamming > 0 || det->decision_margin < minMargin) continue;

        const double avgEdge = (
            edgeLen(det->p[0], det->p[1]) +
            edgeLen(det->p[1], det->p[2]) +
            edgeLen(det->p[2], det->p[3]) +
            edgeLen(det->p[3], det->p[0])
        ) * 0.25;
        const double distMeters =
            avgEdge > 1.0 ? (tagSizeMeters * focalPx / avgEdge) : 0.0;

        packed.push_back(static_cast<jdouble>(det->id));
        packed.push_back(static_cast<jdouble>(det->hamming));
        packed.push_back(static_cast<jdouble>(det->decision_margin));
        packed.push_back(det->c[0]);
        packed.push_back(det->c[1]);
        packed.push_back(det->p[0][0]);
        packed.push_back(det->p[0][1]);
        packed.push_back(det->p[1][0]);
        packed.push_back(det->p[1][1]);
        packed.push_back(det->p[2][0]);
        packed.push_back(det->p[2][1]);
        packed.push_back(det->p[3][0]);
        packed.push_back(det->p[3][1]);
        packed.push_back(distMeters);
    }

    apriltag_detections_destroy(detections);

    jdoubleArray out = env->NewDoubleArray(static_cast<jsize>(packed.size()));
    if (out != nullptr && !packed.empty()) {
        env->SetDoubleArrayRegion(out, 0, static_cast<jsize>(packed.size()), packed.data());
    }
    return out;
}
