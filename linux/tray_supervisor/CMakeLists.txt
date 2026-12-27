cmake_minimum_required(VERSION 3.13)
project(tray_supervisor LANGUAGES CXX)

add_executable(${BINARY_NAME}
  "main.cc"
  "sni_tray.cc"
  "ipc_server.cc"
  "tray_state_store.cc"
)

target_compile_features(${BINARY_NAME} PRIVATE cxx_std_17)
target_compile_options(${BINARY_NAME} PRIVATE -Wall -Werror)
target_compile_options(${BINARY_NAME} PRIVATE "$<$<NOT:$<CONFIG:Debug>>:-O3>")
target_compile_definitions(${BINARY_NAME} PRIVATE
  "$<$<NOT:$<CONFIG:Debug>>:NDEBUG>"
  APPLICATION_ID="${APPLICATION_ID}"
  UI_BINARY_NAME="${UI_BINARY_NAME}"
)

target_link_libraries(${BINARY_NAME} PRIVATE
  PkgConfig::GIO_UNIX
  PkgConfig::LIBPNG
)

set_target_properties(${BINARY_NAME}
  PROPERTIES
  RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/intermediates_do_not_run"
)
