cmake_minimum_required(VERSION 3.13)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${UI_BINARY_NAME}
  "main.cc"
  "my_application.cc"
  "quick_peek_linux.cc"
  "linux_vault_fallback.cc"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${UI_BINARY_NAME})

# Add preprocessor definitions for the application ID.
add_definitions(-DAPPLICATION_ID="${APPLICATION_ID}")

# Add dependency libraries. Add any application-specific dependencies here.
target_link_libraries(${UI_BINARY_NAME} PRIVATE flutter)
target_link_libraries(${UI_BINARY_NAME} PRIVATE PkgConfig::GTK)
target_link_libraries(${UI_BINARY_NAME} PRIVATE ${CMAKE_DL_LIBS})

# Workaround for Flutter 3.50+ Linux engine regression (flutter/flutter#196402 / #197043):
# libflutter_linux_gtk.so exports unversioned LLVM libunwind symbols
# (_Unwind_RaiseException, etc.) ahead of libgcc_s.so.1, causing C++ exceptions
# thrown in plugins (such as LibsecretError in flutter_secure_storage_linux) to
# abort with "terminate called recursively" instead of being caught.
target_link_options(${UI_BINARY_NAME} PRIVATE
  "LINKER:--no-as-needed"
  "-lgcc_s"
  "LINKER:--as-needed"
)

target_include_directories(${UI_BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")
