cmake_minimum_required(VERSION 3.5.0)
project(lxmine_fx_player)

set(NATIVERENDER_ROOT_PATH ${CMAKE_CURRENT_SOURCE_DIR})

add_library(lxmine_fx_player SHARED
    lxmine_fx_player.cpp
)

target_compile_features(lxmine_fx_player PRIVATE cxx_std_17)
target_compile_options(lxmine_fx_player PRIVATE -O2 -Wall -Wno-unused-parameter)

target_link_libraries(lxmine_fx_player PUBLIC
    libace_napi.z.so
    libhilog_ndk.z.so
    libnative_media_avsource.so
    libnative_media_avdemuxer.so
    libnative_media_acodec.so
    libnative_media_codecbase.so
    libnative_media_core.so
    libohaudio.so
)
