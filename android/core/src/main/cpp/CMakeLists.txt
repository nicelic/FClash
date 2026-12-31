cmake_minimum_required(VERSION 3.22.1)
project(concord_jni LANGUAGES CXX)

add_library(concord_jni SHARED concord_jni.cpp)

target_compile_features(concord_jni PRIVATE cxx_std_17)
target_link_libraries(concord_jni PRIVATE log dl)
target_link_options(concord_jni PRIVATE "-Wl,-z,max-page-size=16384")
