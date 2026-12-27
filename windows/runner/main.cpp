#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <string>
#include <vector>

#include "flutter_window.h"
#include "utils.h"

namespace {

bool HasStartHiddenFlag(const std::vector<std::string>& args) {
  for (const auto& arg : args) {
    if (arg == "--background" || arg == "--minimized" || arg == "--sync-once") {
      return true;
    }
  }
  return false;
}

bool IsSupervisedLaunch(const std::vector<std::string>& args) {
  for (const auto& arg : args) {
    if (arg == "--ipc-port" || arg.rfind("--ipc-port=", 0) == 0 ||
        arg == "--sync-once") {
      return true;
    }
  }
  return false;
}

char AsciiToLower(char ch) {
  if (ch >= 'A' && ch <= 'Z') {
    return static_cast<char>(ch + ('a' - 'A'));
  }
  return ch;
}

bool StartsWithCaseInsensitiveAscii(const std::string& value,
                                    const char* prefix) {
  size_t i = 0;
  while (prefix[i] != '\0') {
    if (i >= value.size() || AsciiToLower(value[i]) != AsciiToLower(prefix[i])) {
      return false;
    }
    ++i;
  }
  return true;
}

std::string FindFirstHttpUrl(const std::vector<std::string>& args) {
  for (const auto& arg : args) {
    if (StartsWithCaseInsensitiveAscii(arg, "https://") ||
        StartsWithCaseInsensitiveAscii(arg, "http://")) {
      return arg;
    }
  }
  return "";
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();
  const bool start_hidden = HasStartHiddenFlag(command_line_arguments);
  const bool supervised = IsSupervisedLaunch(command_line_arguments);
  const std::string cli_url = FindFirstHttpUrl(command_line_arguments);

  HANDLE single_instance_mutex = nullptr;
#ifdef NDEBUG
  // Release builds run as a single instance when launched standalone; when
  // launched by the tray supervisor (--ipc-port / --sync-once), the supervisor
  // owns the single-instance mutex instead.
  if (!supervised) {
    single_instance_mutex = ::CreateMutexW(
        nullptr, TRUE, L"Local\\dev.leonardobani.unifycloud.single_instance");
    if (single_instance_mutex != nullptr &&
        ::GetLastError() == ERROR_ALREADY_EXISTS) {
      HWND existing =
          ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"UnifyCloud");
      if (existing != nullptr) {
        if (!cli_url.empty()) {
          COPYDATASTRUCT cds{};
          cds.dwData = FlutterWindow::kDeepLinkMagic;
          cds.cbData = static_cast<DWORD>(cli_url.size());
          cds.lpData = const_cast<char*>(cli_url.data());
          ::SendMessageTimeoutW(existing, WM_COPYDATA, 0,
                                reinterpret_cast<LPARAM>(&cds),
                                SMTO_ABORTIFHUNG, 2000, nullptr);
        } else if (!start_hidden) {
          COPYDATASTRUCT cds{};
          cds.dwData = FlutterWindow::kActivateWindowMagic;
          cds.cbData = 0;
          cds.lpData = nullptr;
          ::SendMessageTimeoutW(existing, WM_COPYDATA, 0,
                                reinterpret_cast<LPARAM>(&cds),
                                SMTO_ABORTIFHUNG, 2000, nullptr);
        }
      }
      ::CloseHandle(single_instance_mutex);
      ::CoUninitialize();
      return EXIT_SUCCESS;
    }
  }
#else
  (void)supervised;
#endif

  flutter::DartProject project(L"data");
  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project, start_hidden);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"UnifyCloud", origin, size)) {
    if (single_instance_mutex != nullptr) {
      ::CloseHandle(single_instance_mutex);
    }
    ::CoUninitialize();
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  if (single_instance_mutex != nullptr) {
    ::CloseHandle(single_instance_mutex);
  }
  ::CoUninitialize();
  return EXIT_SUCCESS;
}
