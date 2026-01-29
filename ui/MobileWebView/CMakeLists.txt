cmake_minimum_required(VERSION 3.19)

project(MobileWebView
    VERSION 1.0.0
    DESCRIPTION "Cross-platform native WebView for Qt applications (Android, iOS, macOS)"
    LANGUAGES CXX
)

option(MOBILEWEBVIEW_STATIC_LIB "Build MobileWebView as a static library" OFF)
option(MOBILEWEBVIEW_SHADOW_BUILD "Bundle QML resources into the library" ON)

set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

# Find Qt packages
find_package(QT NAMES Qt6 REQUIRED COMPONENTS Core)
find_package(Qt${QT_VERSION_MAJOR} COMPONENTS
    Core Qml Gui Quick WebChannel REQUIRED)

# Determine library type
if(MOBILEWEBVIEW_STATIC_LIB)
    set(LIB_TYPE STATIC)
else()
    set(LIB_TYPE SHARED)
endif()

# Resource files
if(MOBILEWEBVIEW_SHADOW_BUILD)
    set(MOBILEWEBVIEW_QRC_FILES src/customwebview.qrc)
    if(MOBILEWEBVIEW_STATIC_LIB)
        qt_add_resources(MOBILEWEBVIEW_QRC_COMPILED ${MOBILEWEBVIEW_QRC_FILES})
    else()
        qt_add_big_resources(MOBILEWEBVIEW_QRC_COMPILED ${MOBILEWEBVIEW_QRC_FILES})
    endif()
endif()

# Common source files (always included, but may be empty stubs on unsupported platforms)
set(MOBILEWEBVIEW_COMMON_SOURCES
    include/MobileWebView/mobilewebviewbackend.h
    src/common/mobilewebviewbackend.cpp
    src/common/mobilewebviewbackend_p.h
    src/common/origin_utils.h
    src/common/origin_utils.cpp
    src/common/webchanneltransport.h
    src/common/webchanneltransport.cpp
)

# Platform-specific sources
set(MOBILEWEBVIEW_PLATFORM_SOURCES "")
set(MOBILEWEBVIEW_PLATFORM_LIBS "")

if(CMAKE_SYSTEM_NAME MATCHES "Darwin")
    # macOS
    find_library(Foundation Foundation REQUIRED)
    find_library(WebKit WebKit REQUIRED)

    list(APPEND MOBILEWEBVIEW_PLATFORM_SOURCES
        src/darwin/mobilewebviewbackend_darwin.mm
        src/darwin/navigationdelegate.h
        src/darwin/navigationdelegate.mm
        src/darwin/userscripts.h
        src/darwin/userscripts.mm
        src/darwin/origin_utils.h
        src/darwin/origin_utils.mm
        src/darwin/script_utils.h
        src/darwin/script_utils.mm
        src/darwin/dispatch_utils.h
    )
    list(APPEND MOBILEWEBVIEW_PLATFORM_LIBS ${Foundation} ${WebKit})

elseif(CMAKE_SYSTEM_NAME MATCHES "iOS")
    # iOS
    find_library(UIKit UIKit REQUIRED)
    find_library(Foundation Foundation REQUIRED)
    find_library(WebKit WebKit REQUIRED)

    list(APPEND MOBILEWEBVIEW_PLATFORM_SOURCES
        src/darwin/mobilewebviewbackend_darwin.mm
        src/darwin/navigationdelegate.h
        src/darwin/navigationdelegate.mm
        src/darwin/userscripts.h
        src/darwin/userscripts.mm
        src/darwin/origin_utils.h
        src/darwin/origin_utils.mm
        src/darwin/script_utils.h
        src/darwin/script_utils.mm
        src/darwin/dispatch_utils.h
    )
    list(APPEND MOBILEWEBVIEW_PLATFORM_LIBS ${UIKit} ${Foundation} ${WebKit})

elseif(CMAKE_SYSTEM_NAME MATCHES "Android")
    # Android
    list(APPEND MOBILEWEBVIEW_PLATFORM_SOURCES
        src/android/mobilewebviewbackend_android.cpp
    )
endif()

# Create library (only on supported platforms)
if(CMAKE_SYSTEM_NAME MATCHES "Darwin|iOS|Android")
    add_library(MobileWebView ${LIB_TYPE}
        ${MOBILEWEBVIEW_QRC_COMPILED}
        ${MOBILEWEBVIEW_COMMON_SOURCES}
        ${MOBILEWEBVIEW_PLATFORM_SOURCES}
    )

    target_compile_features(MobileWebView PRIVATE cxx_std_17)

    target_link_libraries(MobileWebView PUBLIC
        Qt::Core
        Qt::Qml
        Qt::Gui
        Qt::Quick
        Qt::WebChannel
    )

    if(MOBILEWEBVIEW_PLATFORM_LIBS)
        target_link_libraries(MobileWebView PRIVATE ${MOBILEWEBVIEW_PLATFORM_LIBS})
    endif()

    target_include_directories(MobileWebView PUBLIC
        $<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>
        $<INSTALL_INTERFACE:include>
    )

    # For internal headers
    target_include_directories(MobileWebView PRIVATE
        ${CMAKE_CURRENT_SOURCE_DIR}/src
    )

    # Export Android Java sources path for consuming projects
    if(CMAKE_SYSTEM_NAME MATCHES "Android")
        set(MOBILEWEBVIEW_ANDROID_JAVA_DIR "${CMAKE_CURRENT_SOURCE_DIR}/android" CACHE PATH "Path to MobileWebView Android sources")
        if(NOT PROJECT_IS_TOP_LEVEL)
            set(MOBILEWEBVIEW_ANDROID_JAVA_DIR "${MOBILEWEBVIEW_ANDROID_JAVA_DIR}" PARENT_SCOPE)
        endif()
    endif()

    # Install targets
    install(TARGETS MobileWebView
        RUNTIME DESTINATION bin
        LIBRARY DESTINATION lib
        ARCHIVE DESTINATION lib
    )

    install(DIRECTORY include/MobileWebView
        DESTINATION include
    )

else()
    # Create an INTERFACE library on unsupported platforms
    # This allows projects to always link against MobileWebView without conditional logic
    add_library(MobileWebView INTERFACE)
    message(STATUS "MobileWebView: Unsupported platform (${CMAKE_SYSTEM_NAME}), creating empty interface target")
endif()
