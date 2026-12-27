cmake_minimum_required(VERSION 3.5.0)
project(studyhelper_speech)
# The OHOS SDK points Clang's external GCC toolchain at its own LLVM directory.
# There is no GCC toolchain there; current Clang ignores it and warns for each ABI.
# Keep the SDK's compiler, sysroot, target and linker settings unchanged.
if(OHOS AND CMAKE_CXX_COMPILER_ID STREQUAL "Clang" AND
   CMAKE_CXX_COMPILER_EXTERNAL_TOOLCHAIN STREQUAL "${OHOS_SDK_NATIVE}/llvm")
  set(CMAKE_CXX_COMPILER_EXTERNAL_TOOLCHAIN "")
endif()
set(CMAKE_CXX_STANDARD 17)
get_filename_component(REPO_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../../../.." ABSOLUTE)
set(SHERPA_ROOT "${REPO_ROOT}/.local/sherpa-runtime/ohos/${OHOS_ARCH}")
if(NOT EXISTS "${SHERPA_ROOT}/include/sherpa-onnx/c-api/c-api.h")
  message(FATAL_ERROR "Run scripts/prepare-local-speech-runtime.ps1 before building HarmonyOS")
endif()
add_library(sherpa_c_api SHARED IMPORTED)
set_target_properties(sherpa_c_api PROPERTIES IMPORTED_LOCATION "${SHERPA_ROOT}/lib/libsherpa-onnx-c-api.so")
add_library(studyhelper_speech SHARED local_speech.cpp)
target_include_directories(studyhelper_speech PRIVATE "${SHERPA_ROOT}/include")
target_link_libraries(studyhelper_speech PUBLIC sherpa_c_api libace_napi.z.so libhilog_ndk.z.so)
