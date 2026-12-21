cmake_minimum_required(VERSION 3.22.1)
project(apriltag_jni LANGUAGES C CXX)

set(CMAKE_C_STANDARD 99)
set(CMAKE_CXX_STANDARD 17)

set(APRILTAG_DIR "${CMAKE_CURRENT_SOURCE_DIR}/apriltag")

set(APRILTAG_SOURCES
    "${APRILTAG_DIR}/apriltag.c"
    "${APRILTAG_DIR}/apriltag_pose.c"
    "${APRILTAG_DIR}/apriltag_quad_thresh.c"
    "${APRILTAG_DIR}/tag36h11.c"
    "${APRILTAG_DIR}/common/g2d.c"
    "${APRILTAG_DIR}/common/homography.c"
    "${APRILTAG_DIR}/common/image_u8.c"
    "${APRILTAG_DIR}/common/image_u8x3.c"
    "${APRILTAG_DIR}/common/image_u8x4.c"
    "${APRILTAG_DIR}/common/matd.c"
    "${APRILTAG_DIR}/common/pam.c"
    "${APRILTAG_DIR}/common/pjpeg.c"
    "${APRILTAG_DIR}/common/pjpeg-idct.c"
    "${APRILTAG_DIR}/common/pnm.c"
    "${APRILTAG_DIR}/common/pthreads_cross.c"
    "${APRILTAG_DIR}/common/string_util.c"
    "${APRILTAG_DIR}/common/svd22.c"
    "${APRILTAG_DIR}/common/time_util.c"
    "${APRILTAG_DIR}/common/unionfind.c"
    "${APRILTAG_DIR}/common/workerpool.c"
    "${APRILTAG_DIR}/common/zarray.c"
    "${APRILTAG_DIR}/common/zhash.c"
    "${APRILTAG_DIR}/common/zmaxheap.c"
)

add_library(apriltag_jni SHARED
    apriltag_jni.cpp
    ${APRILTAG_SOURCES}
)

target_include_directories(apriltag_jni PRIVATE
    "${APRILTAG_DIR}"
    "${APRILTAG_DIR}/common"
)

target_compile_options(apriltag_jni PRIVATE
    -O3
    -ffunction-sections
    -fdata-sections
    -Wno-unused-parameter
    -Wno-unused-function
    -Wno-sign-compare
)

target_link_options(apriltag_jni PRIVATE
    -Wl,--gc-sections
)

find_library(log-lib log)
target_link_libraries(apriltag_jni
    ${log-lib}
    m
)
