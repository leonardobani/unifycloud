cmake_minimum_required(VERSION 3.14)
project(tray_supervisor LANGUAGES CXX)

add_executable(${BINARY_NAME} WIN32
  "main.cpp"
  "tray_state_store.cpp"
  "ipc_server.cpp"
  "${CMAKE_SOURCE_DIR}/runner/Runner.rc"
  "${CMAKE_SOURCE_DIR}/runner/runner.exe.manifest"
)

apply_standard_settings(${BINARY_NAME})

target_compile_definitions(${BINARY_NAME} PRIVATE
  "FLUTTER_VERSION=\"${FLUTTER_VERSION}\""
  "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}"
  "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}"
  "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}"
  "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}"
  "NOMINMAX"
  "WIN32_LEAN_AND_MEAN"
  "APPLICATION_ID_W=L\"dev.leonardobani.unifycloud\""
  "UI_BINARY_NAME_W=L\"${UI_BINARY_NAME}.exe\""
)

target_link_libraries(${BINARY_NAME} PRIVATE
  "user32.lib"
  "shell32.lib"
  "ws2_32.lib"
  "gdiplus.lib"
  "bcrypt.lib"
  "advapi32.lib"
)

target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}/runner")

# Keep unifycloud.exe in build/windows/x64/runner/<Config>/ alongside unifycloud-ui.exe
# and all bundled DLLs/data so existing packaging scripts work unchanged.
set_target_properties(${BINARY_NAME} PROPERTIES
  RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/runner"
)
