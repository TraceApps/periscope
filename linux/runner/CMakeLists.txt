cmake_minimum_required(VERSION 3.13)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME}
  "main.cc"
  "my_application.cc"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# Add preprocessor definitions for the application ID.
add_definitions(-DAPPLICATION_ID="${APPLICATION_ID}")

# Add dependency libraries. Add any application-specific dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter)
target_link_libraries(${BINARY_NAME} PRIVATE PkgConfig::GTK)
target_link_libraries(${BINARY_NAME} PRIVATE PkgConfig::LIBSECRET)
# Capture Mouse on X11: the mouse's raw movement (XInput2).
target_link_libraries(${BINARY_NAME} PRIVATE PkgConfig::XI)

# Capture Mouse on Wayland: the pointer-constraints and relative-pointer
# protocols' client code, made from their XML at build time (C).
enable_language(C)
set(WAYLAND_GENERATED "${CMAKE_CURRENT_BINARY_DIR}/wayland")
foreach(protocol "pointer-constraints" "relative-pointer")
  set(xml "${WAYLAND_PROTOCOLS_DIR}/unstable/${protocol}/${protocol}-unstable-v1.xml")
  set(header "${WAYLAND_GENERATED}/${protocol}-unstable-v1-client-protocol.h")
  set(code "${WAYLAND_GENERATED}/${protocol}-unstable-v1-protocol.c")
  add_custom_command(
    OUTPUT "${header}" "${code}"
    COMMAND ${CMAKE_COMMAND} -E make_directory "${WAYLAND_GENERATED}"
    COMMAND "${WAYLAND_SCANNER}" client-header "${xml}" "${header}"
    COMMAND "${WAYLAND_SCANNER}" private-code "${xml}" "${code}"
    DEPENDS "${xml}"
  )
  target_sources(${BINARY_NAME} PRIVATE "${header}" "${code}")
endforeach()
target_include_directories(${BINARY_NAME} PRIVATE "${WAYLAND_GENERATED}")
target_link_libraries(${BINARY_NAME} PRIVATE PkgConfig::WAYLAND_CLIENT)

target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")
