cmake_minimum_required(VERSION 3.24)

# System apps are arm64e; everything else is arm64.
if(NOT CMAKE_OSX_ARCHITECTURES)
    set(CMAKE_OSX_ARCHITECTURES "arm64;arm64e" CACHE STRING "" FORCE)
endif()

project(Lioness LANGUAGES C CXX OBJC OBJCXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS ON)
if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE RelWithDebInfo)
endif()

add_library(LionessEngine STATIC
    Engine/Interpreter.cpp
    Engine/Jit.cpp
    Engine/InterpreterSSE.cpp
    Engine/InterpreterX87.cpp
    Engine/Loader.cpp
    Engine/Syscalls.cpp
    Engine/IOKit.cpp
)
target_include_directories(LionessEngine PUBLIC Engine Engine/Include)
target_compile_options(LionessEngine PRIVATE -Wall -Wno-multichar -Wno-deprecated-declarations -fvisibility=hidden -Wno-register -O3)

add_executable(appkitd Daemon/Appkitd.cpp)
target_link_libraries(appkitd PRIVATE LionessEngine)
target_compile_options(appkitd PRIVATE -Wno-deprecated-declarations)

add_executable(skylightaugmentord Daemon/SkylightAugmentord.cpp Daemon/SkylightPayload.c)
set_target_properties(skylightaugmentord PROPERTIES OSX_ARCHITECTURES arm64e)
set_source_files_properties(Daemon/SkylightPayload.c PROPERTIES COMPILE_OPTIONS "-fno-stack-protector;-fno-common;-O2;-fvisibility=hidden")
target_compile_options(skylightaugmentord PRIVATE -Wno-deprecated-declarations)
target_link_libraries(skylightaugmentord PRIVATE "-framework CoreFoundation" "-framework CoreGraphics" "-framework QuartzCore" "-lobjc")

# The guest half: x86-64, linked against Mountain Lion's frameworks, installed inside ml-root where the engine finds it.
set(LION_ROOT ${CMAKE_SOURCE_DIR}/ml-root)
set(RENDERER ${LION_ROOT}/usr/libexec/lioness/renderer)
add_custom_command(OUTPUT ${RENDERER}
    COMMAND ${CMAKE_SOURCE_DIR}/Scripts/BuildGuest.sh ${CMAKE_SOURCE_DIR}/Guest/Renderer.m renderer
    DEPENDS Guest/Renderer.m Shared/Protocol.h Scripts/BuildGuest.sh
    COMMENT "Building the guest renderer against Lion's frameworks")
add_custom_target(LionessRenderer ALL DEPENDS ${RENDERER})
add_dependencies(appkitd LionessRenderer)

add_library(LionessClient STATIC Client/LionessClient.cpp)
target_compile_options(LionessClient PRIVATE -fvisibility=hidden -Wno-deprecated-declarations)
target_link_libraries(LionessClient PUBLIC "-framework CoreGraphics")

add_library(LionessMenuClient STATIC Client/LionessMenuClient.mm)
target_compile_options(LionessMenuClient PRIVATE -fobjc-arc -fvisibility=hidden -Wno-deprecated-declarations)
target_link_libraries(LionessMenuClient PUBLIC "-framework Foundation" "-framework AppKit")

add_executable(lionessmenud Daemon/LionessMenud.mm)
target_compile_options(lionessmenud PRIVATE -fobjc-arc -Wno-deprecated-declarations)
target_link_libraries(lionessmenud PRIVATE LionessClient
    "-framework AppKit" "-framework QuartzCore" "-framework CoreText")

add_executable(LionessSpotlight Tools/LionessSpotlight.mm)
target_compile_options(LionessSpotlight PRIVATE -fobjc-arc -Wno-deprecated-declarations)
target_link_libraries(LionessSpotlight PRIVATE LionessClient LionessMenuClient
    "-framework AppKit" "-framework CoreServices" "-framework CoreText")

add_executable(LionessBunzip2 Tools/LionessBunzip2.c)
target_compile_options(LionessBunzip2 PRIVATE -O2)
target_link_libraries(LionessBunzip2 PRIVATE bz2)

add_executable(LionessMenuExtras MACOSX_BUNDLE
    Tools/LionessMenuExtras.m
    Tools/MenuExtras/Artwork.m
    Tools/MenuExtras/Hardware.m
    Tools/MenuExtras/Menus.m
    Tools/MenuExtras/Presentation.m)
set_target_properties(LionessMenuExtras PROPERTIES
    OSX_ARCHITECTURES arm64
    MACOSX_BUNDLE_INFO_PLIST "${CMAKE_CURRENT_SOURCE_DIR}/Package/MenuExtras-Info.plist")
target_compile_options(LionessMenuExtras PRIVATE -fobjc-arc -Wno-deprecated-declarations)
target_link_libraries(LionessMenuExtras PRIVATE
    LionessClient LionessMenuClient
    "-framework AppKit" "-framework CoreText"
    "-framework AudioToolbox" "-framework CoreAudio"
    "-framework CoreBluetooth" "-framework CoreWLAN" "-framework IOBluetooth" "-framework IOKit")

add_library(LionessMenus SHARED Dylib/LionessMenus.mm Dylib/LionessLocalMenus.mm)
target_compile_options(LionessMenus PRIVATE -fobjc-arc -fvisibility=hidden -Wno-deprecated-declarations)
target_link_libraries(LionessMenus PRIVATE LionessMenuClient LionessClient
    "-framework AppKit" "-framework QuartzCore" "-framework CoreGraphics")

# Dobby, pinned. Its symbol resolver finds SwiftUI's unexported functions.
include(FetchContent)
set(DOBBY_DEBUG OFF CACHE BOOL "" FORCE)
set(CMAKE_POLICY_VERSION_MINIMUM 3.5)   # upstream still asks for 3.5, which CMake 4 refuses
FetchContent_Declare(Dobby
    GIT_REPOSITORY https://github.com/jmpews/Dobby.git
    GIT_TAG 5dfc8546954ce3b3198132ab13fddb89ee92cdd7
    EXCLUDE_FROM_ALL)
FetchContent_MakeAvailable(Dobby)

# LionLayout.m and ZKSwizzle come from MacOSXArt, which is written for ARC.
add_library(LionessAqua SHARED
    Dylib/LionessAqua.mm
    Dylib/LionessSheets.mm
    Dylib/LionessFinderThumbnails.mm
    Dylib/LionLayout.m
    Dylib/ZKSwizzle.m)
set_source_files_properties(Dylib/LionLayout.m Dylib/ZKSwizzle.m PROPERTIES COMPILE_OPTIONS "-fobjc-arc;-w;-fmodules")
target_link_libraries(LionessAqua PRIVATE LionessClient dobby_static
    "-framework AppKit" "-framework QuartzCore" "-framework CoreText" "-framework ImageIO" "-lc++")
target_compile_options(LionessAqua PRIVATE -fvisibility=hidden -Wno-deprecated-declarations)
set_source_files_properties(Dylib/LionessAqua.mm PROPERTIES COMPILE_OPTIONS "-fno-objc-arc")
set_source_files_properties(Dylib/LionessSheets.mm Dylib/LionessFinderThumbnails.mm PROPERTIES COMPILE_OPTIONS "-fobjc-arc")

add_library(DockFixes SHARED Dylib/DockFixes.mm)
target_link_libraries(DockFixes PRIVATE "-framework AppKit" "-framework QuartzCore" "-framework CoreText" "-framework ImageIO" "-lc++")
target_compile_options(DockFixes PRIVATE -fobjc-arc -fvisibility=hidden -Wno-deprecated-declarations)

add_executable(AquaGallery Tools/AquaGallery.m)
set_target_properties(AquaGallery PROPERTIES OSX_ARCHITECTURES arm64)
target_link_libraries(AquaGallery PRIVATE "-framework AppKit" "-framework QuartzCore")
target_compile_options(AquaGallery PRIVATE -fobjc-arc -w)
