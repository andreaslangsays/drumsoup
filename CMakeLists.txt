cmake_minimum_required(VERSION 3.25)

set(CMAKE_OSX_DEPLOYMENT_TARGET "14.0" CACHE STRING "Minimum macOS version")
set(CMAKE_OSX_ARCHITECTURES "arm64;x86_64" CACHE STRING "macOS architectures")
project(DrumSoup VERSION 0.3.2 LANGUAGES CXX)

add_library(DrumSoupDSP INTERFACE)
target_compile_features(DrumSoupDSP INTERFACE cxx_std_20)
target_include_directories(DrumSoupDSP INTERFACE "${CMAKE_CURRENT_SOURCE_DIR}/Shared/DSP")

include(CTest)
if(BUILD_TESTING)
    find_package(Threads REQUIRED)
    add_executable(drumsoup_core_tests DrumSoupTests/CoreRenderTests.cpp)
    target_link_libraries(drumsoup_core_tests PRIVATE DrumSoupDSP Threads::Threads)
    add_test(NAME drumsoup_core_tests COMMAND drumsoup_core_tests)
endif()

option(DRUMSOUP_BUILD_VST3 "Build the macOS VST3 instrument and SwiftUI editor" ${APPLE})
if(NOT DRUMSOUP_BUILD_VST3)
    return()
endif()
if(NOT APPLE OR NOT CMAKE_GENERATOR STREQUAL "Xcode")
    message(FATAL_ERROR "The macOS VST3 editor requires the Xcode generator. Use cmake -G Xcode.")
endif()

enable_language(OBJCXX)
enable_language(Swift)
include(FetchContent)

set(DRUMSOUP_VST3_SDK_ROOT "" CACHE PATH "Optional working copy of the pinned Steinberg VST3 SDK")
# CMAKE_OSX_ARCHITECTURES selects the same slices for the SDK and the plugin.
set(SMTG_BUILD_UNIVERSAL_BINARY OFF CACHE BOOL "Use the architecture list supplied by DrumSoup")
set(SMTG_CREATE_PLUGIN_LINK OFF CACHE BOOL "Do not install into the user plug-in directory")
set(SMTG_ENABLE_VST3_PLUGIN_EXAMPLES OFF CACHE BOOL "")
set(SMTG_ENABLE_VST3_HOSTING_EXAMPLES OFF CACHE BOOL "")
set(SMTG_ENABLE_VSTGUI_SUPPORT OFF CACHE BOOL "")
set(SMTG_RUN_VST_VALIDATOR ON CACHE BOOL "Validate the bundle after building")

if(DRUMSOUP_VST3_SDK_ROOT)
    set(drumsoup_vst3sdk_SOURCE_DIR "${DRUMSOUP_VST3_SDK_ROOT}")
    add_subdirectory("${drumsoup_vst3sdk_SOURCE_DIR}" "${CMAKE_BINARY_DIR}/_deps/drumsoup_vst3sdk-build" EXCLUDE_FROM_ALL)
else()
    FetchContent_Declare(drumsoup_vst3sdk
        GIT_REPOSITORY https://github.com/steinbergmedia/vst3sdk.git
        GIT_TAG 3cdf9ca5d1f5b1b21e0a86832aa4abe55607bd96
        GIT_SUBMODULES base cmake pluginterfaces public.sdk
        GIT_SUBMODULES_RECURSE OFF
    )
    FetchContent_MakeAvailable(drumsoup_vst3sdk)
endif()

# Steinberg's platform settings are established in its subdirectory.
list(APPEND CMAKE_MODULE_PATH "${drumsoup_vst3sdk_SOURCE_DIR}/cmake/modules")
include(SMTG_VST3_SDK)
smtg_setup_symbol_visibility()
set(SDK_ROOT "${drumsoup_vst3sdk_SOURCE_DIR}")
set(public_sdk_SOURCE_DIR "${SDK_ROOT}/public.sdk")

set(DRUMSOUP_SWIFT_SOURCES
    Shared/AudioUnit/DrumSoupParameterTree.swift
    Shared/Model/DrumSoupStore.swift
    Shared/Model/KeyboardController.swift
    Shared/Model/LocalizationManager.swift
    Shared/UI/DrumSoupMainView.swift
    Shared/UI/DrumSoupTheme.swift
    Shared/UI/InstrumentRackView.swift
    Shared/UI/KnobView.swift
    Shared/UI/SettingsAndKeyLearnSheet.swift
    Shared/UI/StepSequencerBar.swift
    Shared/UI/TopControlBar.swift
)

set(combined_component "${public_sdk_SOURCE_DIR}/source/vst/vstsinglecomponenteffect.cpp")
set_source_files_properties("${combined_component}" PROPERTIES COMPILE_DEFINITIONS PROJECT_INCLUDES_VSTEDITCONTROLLER=1)
smtg_add_vst3plugin(DrumSoupVST3 PACKAGE_NAME DrumSoup SOURCES_LIST
    "${combined_component}"
    VST3/DrumSoupVST3.mm
    VST3/DrumSoupVSTEditor.swift
    Shared/DSP/DrumSoupBridge.mm
    ${DRUMSOUP_SWIFT_SOURCES}
)
smtg_target_set_bundle(DrumSoupVST3
    BUNDLE_IDENTIFIER "com.drumsoup.impact.vst3"
    COMPANY_NAME "DrumSoup"
)
smtg_target_configure_version_file(DrumSoupVST3)
target_link_libraries(DrumSoupVST3 PRIVATE DrumSoupDSP sdk
    "-framework Foundation" "-framework AppKit" "-framework SwiftUI"
    "-framework AudioToolbox" "-framework AVFoundation" "-framework CoreMIDI"
)
set_target_properties(DrumSoupVST3 PROPERTIES
    XCODE_ATTRIBUTE_CLANG_CXX_LANGUAGE_STANDARD "c++20"
    XCODE_ATTRIBUTE_CLANG_ENABLE_OBJC_ARC "YES"
    XCODE_ATTRIBUTE_GCC_PREPROCESSOR_DEFINITIONS "$(inherited) DRUMSOUP_VST3_OBJC_RUNTIME=1"
    XCODE_ATTRIBUTE_OTHER_SWIFT_FLAGS "$(inherited) -Xcc -DDRUMSOUP_VST3_OBJC_RUNTIME=1"
    XCODE_ATTRIBUTE_PRODUCT_MODULE_NAME "DrumSoupVST3"
    XCODE_ATTRIBUTE_SWIFT_VERSION "5.0"
    XCODE_ATTRIBUTE_SWIFT_OBJC_BRIDGING_HEADER "${CMAKE_CURRENT_SOURCE_DIR}/Shared/DrumSoup-Bridging-Header.h"
    XCODE_ATTRIBUTE_CODE_SIGN_IDENTITY "-"
    XCODE_ATTRIBUTE_ENABLE_HARDENED_RUNTIME "YES"
    XCODE_ATTRIBUTE_LD_RUNPATH_SEARCH_PATHS "/usr/lib/swift"
)
foreach(directory Locales KeyLayouts)
    file(GLOB files CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/Shared/Resources/${directory}/*.json")
    target_sources(DrumSoupVST3 PRIVATE ${files})
    set_source_files_properties(${files} PROPERTIES MACOSX_PACKAGE_LOCATION "Resources/${directory}")
endforeach()
configure_file(LICENSE "${CMAKE_CURRENT_BINARY_DIR}/DrumSoup-LICENSE.txt" COPYONLY)
configure_file("${SDK_ROOT}/LICENSE.txt" "${CMAKE_CURRENT_BINARY_DIR}/Steinberg-VST3-LICENSE.txt" COPYONLY)
set(licenses
    "${CMAKE_CURRENT_BINARY_DIR}/DrumSoup-LICENSE.txt"
    "${CMAKE_CURRENT_BINARY_DIR}/Steinberg-VST3-LICENSE.txt"
)
target_sources(DrumSoupVST3 PRIVATE ${licenses})
set_source_files_properties(${licenses} PROPERTIES MACOSX_PACKAGE_LOCATION Resources)

if(BUILD_TESTING)
    add_executable(drumsoup-vst3-smoke
        VST3/Smoke.mm
        Shared/DSP/DrumSoupBridge.mm
        "${public_sdk_SOURCE_DIR}/source/vst/hosting/module_mac.mm"
    )
    target_link_libraries(drumsoup-vst3-smoke PRIVATE DrumSoupDSP sdk_hosting sdk
        "-framework Foundation" "-framework AppKit" "-framework AudioToolbox" "-framework CoreMIDI"
    )
    set_target_properties(drumsoup-vst3-smoke PROPERTIES
        XCODE_ATTRIBUTE_CLANG_ENABLE_OBJC_ARC "YES"
        XCODE_ATTRIBUTE_CLANG_CXX_LANGUAGE_STANDARD "c++20"
    )
    get_target_property(vst3_bundle DrumSoupVST3 SMTG_PLUGIN_PACKAGE_PATH)
    add_test(NAME drumsoup-vst3-smoke COMMAND drumsoup-vst3-smoke "${vst3_bundle}")
endif()
