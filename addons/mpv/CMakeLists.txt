cmake_minimum_required(VERSION 3.21)
project(MpvHdrBeforeSubtitles LANGUAGES CXX)

if(NOT MSVC OR NOT CMAKE_SIZEOF_VOID_P EQUAL 8)
    message(FATAL_ERROR "Use Visual Studio with the Windows SDK and -A x64.")
endif()

find_path(RESHADE_INCLUDE_DIR reshade.hpp REQUIRED)
add_library(MpvHdrBeforeSubtitles MODULE hdr_before_subtitles.cpp)
target_include_directories(MpvHdrBeforeSubtitles SYSTEM PRIVATE "${RESHADE_INCLUDE_DIR}")
target_compile_features(MpvHdrBeforeSubtitles PRIVATE cxx_std_17)
target_compile_options(MpvHdrBeforeSubtitles PRIVATE /utf-8 /W4)
set_target_properties(MpvHdrBeforeSubtitles PROPERTIES
    PREFIX "" SUFFIX ".addon64"
    MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")
