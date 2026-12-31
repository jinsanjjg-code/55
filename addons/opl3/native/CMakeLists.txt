cmake_minimum_required(VERSION 3.20)
project(opl3_gdextension LANGUAGES C CXX)

include(FetchContent)
set(FETCHCONTENT_QUIET OFF)

set(OPL3_VARIANT "release" CACHE STRING "OPL3 GDExtension binary variant (debug or release)")
set_property(CACHE OPL3_VARIANT PROPERTY STRINGS "debug" "editor" "release")
if(NOT OPL3_VARIANT STREQUAL "debug" AND NOT OPL3_VARIANT STREQUAL "editor" AND NOT OPL3_VARIANT STREQUAL "release")
    message(FATAL_ERROR "OPL3_VARIANT must be debug, editor, or release.")
endif()

FetchContent_Declare(
    godot-cpp
    GIT_REPOSITORY https://github.com/godotengine/godot-cpp.git
    GIT_TAG b0e3b1e4b78a606f48d162898afb5eeda533d2a9
)
FetchContent_MakeAvailable(godot-cpp)

add_library(opl3_gdextension SHARED opl3_synth.cpp vendor/opl3.c)
target_link_libraries(opl3_gdextension PRIVATE godot-cpp)
target_include_directories(opl3_gdextension PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}"
    "${CMAKE_CURRENT_SOURCE_DIR}/vendor"
)
target_compile_features(opl3_gdextension PRIVATE cxx_std_17)
set_target_properties(opl3_gdextension PROPERTIES
    PREFIX ""
    OUTPUT_NAME "opl3_gdextension_${OPL3_VARIANT}"
    C_STANDARD 99
    C_STANDARD_REQUIRED YES
    CXX_STANDARD 17
    CXX_EXTENSIONS OFF
    CXX_STANDARD_REQUIRED YES
    POSITION_INDEPENDENT_CODE ON
    RUNTIME_OUTPUT_DIRECTORY "$<1:${CMAKE_CURRENT_SOURCE_DIR}/../bin>"
    LIBRARY_OUTPUT_DIRECTORY "$<1:${CMAKE_CURRENT_SOURCE_DIR}/../bin>"
    ARCHIVE_OUTPUT_DIRECTORY "$<1:${CMAKE_CURRENT_SOURCE_DIR}/../bin>"
)
