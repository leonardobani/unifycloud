#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <objidl.h>
#include <shellapi.h>
#include <gdiplus.h>

#include <cstdint>
#include <cwchar>
#include <string>
#include <thread>
#include <vector>

#include "ipc_server.h"
#include "resource.h"
#include "tray_state_store.h"

namespace {

using unifycloud::tray::IpcEvent;
using unifycloud::tray::IpcEventKind;
using unifycloud::tray::IpcServer;
using unifycloud::tray::IpcStateUpdate;
using unifycloud::tray::LoadTrayState;
using unifycloud::tray::ResolveTrayStatePath;
using unifycloud::tray::SaveTrayState;
using unifycloud::tray::TrayMenuItem;
using unifycloud::tray::TrayPersistedState;
using unifycloud::tray::Utf8ToWide;
using unifycloud::tray::WideToUtf8;
using unifycloud::tray::kWmAppIpcReady;

constexpr wchar_t kSupervisorWindowClass[] =
    L"UNIFYCLOUD_TRAY_SUPERVISOR_WINDOW";
constexpr wchar_t kSupervisorWindowTitle[] = L"UnifyCloudSupervisor";
constexpr wchar_t kSingleInstanceMutexName[] =
    L"Local\\dev.leonardobani.unifycloud.single_instance";
constexpr ULONG_PTR kActivateWindowMagic = 0x55434143;  // 'UCAC'
constexpr ULONG_PTR kDeepLinkMagic = 0x5543444C;        // 'UCDL'

constexpr UINT kTrayIconId = 1;
constexpr UINT kWmAppTrayIcon = WM_APP + 1;
constexpr UINT kWmAppChildExited = WM_APP + 3;
constexpr UINT_PTR kSyncTimerId = 1;
constexpr UINT_PTR kQuitFallbackTimerId = 2;
constexpr UINT kSyncTimerIntervalMs = 15000;
constexpr UINT kQuitFallbackTimeoutMs = 5000;
constexpr int64_t kBootSyncGraceMs = 10 * 1000;
constexpr DWORD kMaxDeepLinkBytes = 8192;
constexpr UINT kMenuCommandBase = 1000;

int64_t CurrentUnixEpochMs() {
  FILETIME ft{};
  ::GetSystemTimeAsFileTime(&ft);
  ULARGE_INTEGER uli{};
  uli.LowPart = ft.dwLowDateTime;
  uli.HighPart = ft.dwHighDateTime;
  constexpr uint64_t kWindowsToUnixEpoch100ns = 116444736000000000ULL;
  if (uli.QuadPart < kWindowsToUnixEpoch100ns) return 0;
  return static_cast<int64_t>((uli.QuadPart - kWindowsToUnixEpoch100ns) /
                              10000ULL);
}

std::wstring GetSelfExePath() {
  std::wstring buf(MAX_PATH, L'\0');
  for (;;) {
    DWORD len = ::GetModuleFileNameW(nullptr, buf.data(),
                                     static_cast<DWORD>(buf.size()));
    if (len == 0) return L"";
    if (len < buf.size() - 1) {
      buf.resize(len);
      return buf;
    }
    buf.resize(buf.size() * 2);
  }
}

std::wstring DirnameOf(const std::wstring& path) {
  const size_t slash = path.find_last_of(L"\\/");
  if (slash == std::wstring::npos) return L".";
  return path.substr(0, slash);
}

std::vector<std::wstring> ParseArgs() {
  std::vector<std::wstring> out;
  int argc = 0;
  wchar_t** argv = ::CommandLineToArgvW(::GetCommandLineW(), &argc);
  if (!argv) return out;
  for (int i = 1; i < argc; ++i) {
    out.emplace_back(argv[i]);
  }
  ::LocalFree(argv);
  return out;
}

bool HasArg(const std::vector<std::wstring>& args, const wchar_t* flag) {
  for (const auto& a : args) {
    if (a == flag) return true;
  }
  return false;
}

bool StartsWithAsciiCI(const std::wstring& value, const wchar_t* prefix) {
  size_t i = 0;
  while (prefix[i] != L'\0') {
    if (i >= value.size()) return false;
    wchar_t a = value[i];
    wchar_t b = prefix[i];
    if (a >= L'A' && a <= L'Z') a = static_cast<wchar_t>(a + (L'a' - L'A'));
    if (b >= L'A' && b <= L'Z') b = static_cast<wchar_t>(b + (L'a' - L'A'));
    if (a != b) return false;
    ++i;
  }
  return true;
}

std::wstring FindFirstHttpUrl(const std::vector<std::wstring>& args) {
  for (const auto& a : args) {
    if (StartsWithAsciiCI(a, L"https://") || StartsWithAsciiCI(a, L"http://")) {
      return a;
    }
  }
  return L"";
}

bool ShouldPassthroughToUi(const std::vector<std::wstring>& args) {
  if (HasArg(args, L"--direct-ui")) return true;
  for (const auto& a : args) {
    if (StartsWithAsciiCI(a, L"--observatory-port") ||
        StartsWithAsciiCI(a, L"--enable-vm-service") ||
        StartsWithAsciiCI(a, L"--vm-service-port")) {
      return true;
    }
  }
  if (::GetEnvironmentVariableW(L"FLUTTER_ENGINE_SWITCHES", nullptr, 0) > 0) {
    return true;
  }
#ifdef _DEBUG
  if (!HasArg(args, L"--tray-supervisor")) return true;
#endif
  return false;
}

std::wstring QuoteWin32Arg(const std::wstring& arg) {
  if (arg.empty()) return L"\"\"";
  if (arg.find_first_of(L" \t\"") == std::wstring::npos) return arg;
  std::wstring out;
  out.push_back(L'"');
  size_t backslashes = 0;
  for (wchar_t ch : arg) {
    if (ch == L'\\') {
      ++backslashes;
    } else if (ch == L'"') {
      out.append(backslashes * 2 + 1, L'\\');
      out.push_back(L'"');
      backslashes = 0;
    } else {
      out.append(backslashes, L'\\');
      out.push_back(ch);
      backslashes = 0;
    }
  }
  out.append(backslashes * 2, L'\\');
  out.push_back(L'"');
  return out;
}

int RunDirectUiPassthrough(const std::wstring& ui_exe,
                           const std::vector<std::wstring>& args) {
  std::wstring cmd = QuoteWin32Arg(ui_exe);
  for (const auto& a : args) {
    cmd.push_back(L' ');
    cmd += QuoteWin32Arg(a);
  }
  STARTUPINFOW si{};
  si.cb = sizeof(si);
  PROCESS_INFORMATION pi{};
  std::vector<wchar_t> cmd_buf(cmd.begin(), cmd.end());
  cmd_buf.push_back(L'\0');
  if (!::CreateProcessW(ui_exe.c_str(), cmd_buf.data(), nullptr, nullptr, TRUE,
                        0, nullptr, nullptr, &si, &pi)) {
    return 127;
  }
  ::WaitForSingleObject(pi.hProcess, INFINITE);
  DWORD code = 0;
  ::GetExitCodeProcess(pi.hProcess, &code);
  ::CloseHandle(pi.hThread);
  ::CloseHandle(pi.hProcess);
  return static_cast<int>(code);
}

bool IsSystemUsesLightTheme() {
  DWORD value = 0;
  DWORD size = sizeof(value);
  if (::RegGetValueW(
          HKEY_CURRENT_USER,
          L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
          L"SystemUsesLightTheme", RRF_RT_REG_DWORD, nullptr, &value,
          &size) == ERROR_SUCCESS) {
    return value == 1;
  }
  return false;
}

HICON LoadTintedTrayIcon(const std::wstring& png_path,
                         HINSTANCE instance,
                         bool light_theme,
                         bool* out_owned) {
  *out_owned = false;
  Gdiplus::Bitmap bmp(png_path.c_str());
  if (bmp.GetLastStatus() == Gdiplus::Ok) {
    const UINT w = bmp.GetWidth();
    const UINT h = bmp.GetHeight();
    if (w > 0 && h > 0 && w <= 512 && h <= 512) {
      Gdiplus::Bitmap tinted(static_cast<INT>(w), static_cast<INT>(h),
                             PixelFormat32bppARGB);
      Gdiplus::Rect rect(0, 0, static_cast<INT>(w), static_cast<INT>(h));
      Gdiplus::BitmapData src{};
      Gdiplus::BitmapData dst{};
      const bool src_locked =
          bmp.LockBits(&rect, Gdiplus::ImageLockModeRead, PixelFormat32bppARGB,
                       &src) == Gdiplus::Ok;
      const bool dst_locked =
          src_locked &&
          tinted.LockBits(&rect, Gdiplus::ImageLockModeWrite,
                          PixelFormat32bppARGB, &dst) == Gdiplus::Ok;
      if (src_locked && dst_locked) {
        const BYTE r = light_theme ? 30 : 255;
        const BYTE g = light_theme ? 30 : 255;
        const BYTE b = light_theme ? 30 : 255;
        for (UINT y = 0; y < h; ++y) {
          const BYTE* src_row = static_cast<const BYTE*>(src.Scan0) +
                                static_cast<ptrdiff_t>(y) * src.Stride;
          BYTE* dst_row = static_cast<BYTE*>(dst.Scan0) +
                          static_cast<ptrdiff_t>(y) * dst.Stride;
          for (UINT x = 0; x < w; ++x) {
            const BYTE a = src_row[x * 4 + 3];
            dst_row[x * 4 + 0] = b;
            dst_row[x * 4 + 1] = g;
            dst_row[x * 4 + 2] = r;
            dst_row[x * 4 + 3] = a;
          }
        }
        tinted.UnlockBits(&dst);
        bmp.UnlockBits(&src);
        HICON hicon = nullptr;
        if (tinted.GetHICON(&hicon) == Gdiplus::Ok && hicon != nullptr) {
          *out_owned = true;
          return hicon;
        }
      } else {
        if (dst_locked) tinted.UnlockBits(&dst);
        if (src_locked) bmp.UnlockBits(&src);
      }
    }
  }
  return ::LoadIconW(instance, MAKEINTRESOURCEW(IDI_APP_ICON));
}

std::vector<TrayMenuItem> BuildIdleMenu(const TrayPersistedState& state) {
  return {
      {"show_window", state.show_label, false, false},
      {"hide_window", state.hide_label, true, false},
      {"", "", true, true},
      {"status", state.status_idle_line, true, false},
      {"", "", true, true},
      {"exit_app", state.quit_label, false, false},
  };
}

int64_t SyncBackoffMs(int level) {
  if (level <= 0) return 0;
  if (level == 1) return 60 * 1000;
  if (level == 2) return 120 * 1000;
  return 300 * 1000;
}

std::vector<wchar_t> BuildChildEnvironment(const std::wstring& self_exe,
                                           const std::string& ipc_token) {
  std::vector<wchar_t> block;
  wchar_t* raw_env = ::GetEnvironmentStringsW();
  if (raw_env != nullptr) {
    const wchar_t* p = raw_env;
    while (*p != L'\0') {
      std::wstring entry(p);
      p += entry.size() + 1;
      if (StartsWithAsciiCI(entry, L"UNIFYCLOUD_SUPERVISOR_BIN=") ||
          StartsWithAsciiCI(entry, L"UNIFYCLOUD_IPC_TOKEN=")) {
        continue;
      }
      block.insert(block.end(), entry.begin(), entry.end());
      block.push_back(L'\0');
    }
    ::FreeEnvironmentStringsW(raw_env);
  }
  const std::wstring sup_entry = L"UNIFYCLOUD_SUPERVISOR_BIN=" + self_exe;
  block.insert(block.end(), sup_entry.begin(), sup_entry.end());
  block.push_back(L'\0');
  if (!ipc_token.empty()) {
    const std::wstring tok_entry =
        L"UNIFYCLOUD_IPC_TOKEN=" + Utf8ToWide(ipc_token);
    block.insert(block.end(), tok_entry.begin(), tok_entry.end());
    block.push_back(L'\0');
  }
  block.push_back(L'\0');
  return block;
}

struct SupervisorState {
  HINSTANCE instance = nullptr;
  HWND hwnd = nullptr;
  UINT wm_taskbar_created = 0;
  ULONG_PTR gdiplus_token = 0;
  HICON tray_icon = nullptr;
  bool tray_icon_owned = false;
  bool tray_icon_added = false;

  std::wstring self_exe;
  std::wstring bundle_dir;
  std::wstring ui_exe;
  std::wstring icon_png_path;
  std::wstring state_path;
  TrayPersistedState state;

  std::string current_tooltip;
  std::vector<TrayMenuItem> current_menu;
  bool window_visible = false;

  IpcServer ipc;
  HANDLE child_process = nullptr;
  std::thread child_wait_thread;

  bool quitting_supervisor = false;
  bool expected_hibernate = false;
  bool expected_quit_all = false;
  bool sync_once_active = false;
  bool bootstrap_sync_attempted = false;
  int64_t started_at_ms = 0;
  int64_t next_sync_retry_after_ms = 0;
  int64_t sync_launch_due_snapshot_ms = 0;
  int sync_backoff_level = 0;
  std::string pending_url;

  void RefreshTrayIconImage() {
    bool owns_next = false;
    HICON next = LoadTintedTrayIcon(icon_png_path, instance,
                                    IsSystemUsesLightTheme(), &owns_next);
    if (tray_icon_owned && tray_icon != nullptr) {
      ::DestroyIcon(tray_icon);
    }
    tray_icon = next;
    tray_icon_owned = owns_next;
    if (tray_icon_added) {
      NOTIFYICONDATAW nid{};
      nid.cbSize = sizeof(nid);
      nid.hWnd = hwnd;
      nid.uID = kTrayIconId;
      nid.uFlags = NIF_ICON;
      nid.hIcon = tray_icon;
      ::Shell_NotifyIconW(NIM_MODIFY, &nid);
    }
  }

  void AddTrayIcon() {
    NOTIFYICONDATAW nid{};
    nid.cbSize = sizeof(nid);
    nid.hWnd = hwnd;
    nid.uID = kTrayIconId;
    nid.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP | NIF_SHOWTIP;
    nid.uCallbackMessage = kWmAppTrayIcon;
    nid.hIcon = tray_icon;
    const std::wstring tip_w = Utf8ToWide(current_tooltip);
    wcsncpy_s(nid.szTip, tip_w.c_str(), _TRUNCATE);
    if (::Shell_NotifyIconW(NIM_ADD, &nid)) {
      tray_icon_added = true;
      nid.uVersion = NOTIFYICON_VERSION_4;
      ::Shell_NotifyIconW(NIM_SETVERSION, &nid);
    }
  }

  void RemoveTrayIcon() {
    if (!tray_icon_added) return;
    NOTIFYICONDATAW nid{};
    nid.cbSize = sizeof(nid);
    nid.hWnd = hwnd;
    nid.uID = kTrayIconId;
    ::Shell_NotifyIconW(NIM_DELETE, &nid);
    tray_icon_added = false;
  }

  void UpdateTooltip(const std::string& tooltip) {
    if (current_tooltip == tooltip) return;
    current_tooltip = tooltip;
    if (!tray_icon_added) return;
    NOTIFYICONDATAW nid{};
    nid.cbSize = sizeof(nid);
    nid.hWnd = hwnd;
    nid.uID = kTrayIconId;
    nid.uFlags = NIF_TIP | NIF_SHOWTIP;
    const std::wstring tip_w = Utf8ToWide(current_tooltip);
    wcsncpy_s(nid.szTip, tip_w.c_str(), _TRUNCATE);
    ::Shell_NotifyIconW(NIM_MODIFY, &nid);
  }

  void ShowContextMenu() {
    HMENU menu = ::CreatePopupMenu();
    if (!menu) return;
    for (size_t i = 0; i < current_menu.size(); ++i) {
      const auto& item = current_menu[i];
      if (item.separator) {
        ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
      } else {
        UINT flags = MF_STRING;
        if (item.disabled) flags |= MF_GRAYED | MF_DISABLED;
        const std::wstring label_w = Utf8ToWide(item.label);
        ::AppendMenuW(menu, flags, kMenuCommandBase + static_cast<UINT>(i),
                      label_w.c_str());
      }
    }
    POINT pt{};
    ::GetCursorPos(&pt);
    ::SetForegroundWindow(hwnd);
    const UINT cmd = static_cast<UINT>(::TrackPopupMenuEx(
        menu, TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON, pt.x, pt.y, hwnd,
        nullptr));
    ::PostMessageW(hwnd, WM_NULL, 0, 0);
    ::DestroyMenu(menu);

    if (cmd >= kMenuCommandBase &&
        static_cast<size_t>(cmd - kMenuCommandBase) < current_menu.size()) {
      const std::string key = current_menu[cmd - kMenuCommandBase].key;
      HandleMenuClick(key);
    }
  }

  void DrainIpcEvents() {
    const auto events = ipc.DrainEvents();
    for (const auto& ev : events) {
      switch (ev.kind) {
        case IpcEventKind::state:
          HandleIpcState(ev.state);
          break;
        case IpcEventKind::hibernate_ready:
          expected_hibernate = true;
          break;
        case IpcEventKind::quit_all:
          expected_quit_all = true;
          quitting_supervisor = true;
          break;
        case IpcEventKind::disconnected:
          break;
      }
    }
  }

  void HandleIpcState(const IpcStateUpdate& update) {
    bool should_persist = false;
    if (update.has_tooltip) {
      UpdateTooltip(update.tooltip);
    }
    if (update.has_menu) {
      current_menu = update.menu;
    }
    if (update.has_window_visible) {
      window_visible = update.window_visible;
      if (window_visible) {
        sync_once_active = false;
        sync_backoff_level = 0;
        next_sync_retry_after_ms = 0;
      }
    }
    if (update.has_minimize_to_tray &&
        state.minimize_to_tray != update.minimize_to_tray) {
      state.minimize_to_tray = update.minimize_to_tray;
      should_persist = true;
    }
    if (update.has_next_sync_due) {
      const int64_t next_due =
          update.next_sync_due_ms >= 0 ? update.next_sync_due_ms : 0;
      if (state.next_sync_due_ms != next_due) {
        state.next_sync_due_ms = next_due;
        should_persist = true;
        sync_backoff_level = 0;
        next_sync_retry_after_ms = 0;
      }
    }
    if (update.has_idle_labels) {
      const auto& labels = update.idle_labels;
      if (!labels.tooltip.empty() && state.tooltip != labels.tooltip) {
        state.tooltip = labels.tooltip;
        should_persist = true;
      }
      if (!labels.show_label.empty() && state.show_label != labels.show_label) {
        state.show_label = labels.show_label;
        should_persist = true;
      }
      if (!labels.hide_label.empty() && state.hide_label != labels.hide_label) {
        state.hide_label = labels.hide_label;
        should_persist = true;
      }
      if (!labels.status_idle_line.empty() &&
          state.status_idle_line != labels.status_idle_line) {
        state.status_idle_line = labels.status_idle_line;
        should_persist = true;
      }
      if (!labels.quit_label.empty() && state.quit_label != labels.quit_label) {
        state.quit_label = labels.quit_label;
        should_persist = true;
      }
    }
    if (should_persist || !state.exists_on_disk) {
      state.exists_on_disk = true;
      SaveTrayState(state_path, state);
    }
  }

  void HandleMenuClick(const std::string& key) {
    if (key == "show_window") {
      ShowOrSpawnUi("");
    } else if (key == "hide_window") {
      if (child_process != nullptr && ipc.has_client()) {
        ipc.SendHide();
      }
    } else if (key == "exit_app") {
      BeginQuit();
    }
  }

  void ShowOrSpawnUi(const std::string& url) {
    if (quitting_supervisor) return;
    sync_backoff_level = 0;
    next_sync_retry_after_ms = 0;

    if (child_process != nullptr) {
      sync_once_active = false;
      if (ipc.has_client()) {
        if (!url.empty()) {
          ipc.SendOpenUrl(url);
        } else {
          ipc.SendShow();
        }
      } else if (!url.empty()) {
        pending_url = url;
      }
      return;
    }

    SpawnUi(false, url);
  }

  void ToggleOrSpawnUi() {
    if (child_process != nullptr && ipc.has_client() && window_visible) {
      ipc.SendHide();
      return;
    }
    ShowOrSpawnUi("");
  }

  bool SpawnUi(bool sync_once, const std::string& url) {
    if (child_process != nullptr || quitting_supervisor) return false;
    if (child_wait_thread.joinable()) {
      child_wait_thread.join();
    }

    std::wstring cmd = QuoteWin32Arg(ui_exe);
    if (ipc.port() > 0) {
      cmd += L" --ipc-port " + std::to_wstring(ipc.port());
    }
    if (sync_once) {
      cmd += L" --background --sync-once";
    } else if (!url.empty()) {
      cmd.push_back(L' ');
      cmd += QuoteWin32Arg(Utf8ToWide(url));
    }

    std::vector<wchar_t> env_block =
        BuildChildEnvironment(self_exe, ipc.auth_token());
    std::vector<wchar_t> cmd_buf(cmd.begin(), cmd.end());
    cmd_buf.push_back(L'\0');

    STARTUPINFOW si{};
    si.cb = sizeof(si);
    PROCESS_INFORMATION pi{};
    const BOOL ok = ::CreateProcessW(
        ui_exe.c_str(), cmd_buf.data(), nullptr, nullptr, FALSE,
        CREATE_UNICODE_ENVIRONMENT, env_block.data(), bundle_dir.c_str(), &si,
        &pi);
    if (!ok) {
      return false;
    }
    ::CloseHandle(pi.hThread);
    child_process = pi.hProcess;
    expected_hibernate = false;
    expected_quit_all = false;
    sync_once_active = sync_once;
    sync_launch_due_snapshot_ms = state.next_sync_due_ms;

    HANDLE wait_handle = child_process;
    HWND notify = hwnd;
    child_wait_thread = std::thread([wait_handle, notify]() {
      ::WaitForSingleObject(wait_handle, INFINITE);
      ::PostMessageW(notify, kWmAppChildExited, 0, 0);
    });
    return true;
  }

  void OnChildExited() {
    if (child_wait_thread.joinable()) {
      child_wait_thread.join();
    }
    if (child_process != nullptr) {
      ::CloseHandle(child_process);
      child_process = nullptr;
    }
    ::KillTimer(hwnd, kQuitFallbackTimerId);

    DrainIpcEvents();
    window_visible = false;

    if (quitting_supervisor || expected_quit_all) {
      ::DestroyWindow(hwnd);
      return;
    }

    const bool was_sync_once = sync_once_active;
    sync_once_active = false;
    const int64_t now_ms = CurrentUnixEpochMs();
    if (was_sync_once && state.next_sync_due_ms > 0 &&
        state.next_sync_due_ms <= now_ms &&
        state.next_sync_due_ms == sync_launch_due_snapshot_ms) {
      sync_backoff_level =
          sync_backoff_level < 3 ? sync_backoff_level + 1 : 3;
      next_sync_retry_after_ms = now_ms + SyncBackoffMs(sync_backoff_level);
    }

    current_menu = BuildIdleMenu(state);
    UpdateTooltip(state.tooltip);

    if (!pending_url.empty()) {
      std::string url = std::move(pending_url);
      pending_url.clear();
      SpawnUi(false, url);
    }
  }

  void OnSyncTimerTick() {
    if (quitting_supervisor || child_process != nullptr) return;
    const int64_t now_ms = CurrentUnixEpochMs();
    if (now_ms - started_at_ms < kBootSyncGraceMs) return;

    if (!state.exists_on_disk && !bootstrap_sync_attempted) {
      bootstrap_sync_attempted = true;
      SpawnUi(true, "");
      return;
    }
    if (state.next_sync_due_ms > 0 && now_ms >= state.next_sync_due_ms &&
        now_ms >= next_sync_retry_after_ms) {
      SpawnUi(true, "");
    }
  }

  void BeginQuit() {
    if (quitting_supervisor) return;
    quitting_supervisor = true;
    ::KillTimer(hwnd, kSyncTimerId);

    if (child_process != nullptr) {
      if (ipc.has_client()) {
        ipc.SendQuit();
      } else {
        ::TerminateProcess(child_process, 0);
      }
      ::SetTimer(hwnd, kQuitFallbackTimerId, kQuitFallbackTimeoutMs, nullptr);
      return;
    }
    ::DestroyWindow(hwnd);
  }

  void Shutdown() {
    ::KillTimer(hwnd, kSyncTimerId);
    ::KillTimer(hwnd, kQuitFallbackTimerId);
    ipc.Stop();
    if (child_process != nullptr) {
      ::TerminateProcess(child_process, 0);
      child_process = nullptr;
    }
    if (child_wait_thread.joinable()) {
      child_wait_thread.join();
    }
    RemoveTrayIcon();
    if (tray_icon_owned && tray_icon != nullptr) {
      ::DestroyIcon(tray_icon);
      tray_icon = nullptr;
      tray_icon_owned = false;
    }
    if (gdiplus_token != 0) {
      Gdiplus::GdiplusShutdown(gdiplus_token);
      gdiplus_token = 0;
    }
  }
};

SupervisorState* g_supervisor = nullptr;

LRESULT CALLBACK SupervisorWndProc(HWND hwnd,
                                   UINT message,
                                   WPARAM wparam,
                                   LPARAM lparam) {
  auto* app = g_supervisor;
  if (app != nullptr && app->wm_taskbar_created != 0 &&
      message == app->wm_taskbar_created) {
    app->tray_icon_added = false;
    app->AddTrayIcon();
    return 0;
  }

  switch (message) {
    case kWmAppIpcReady:
      if (app != nullptr) app->DrainIpcEvents();
      return 0;
    case kWmAppChildExited:
      if (app != nullptr) app->OnChildExited();
      return 0;
    case kWmAppTrayIcon: {
      if (app == nullptr) return 0;
      const UINT ev = LOWORD(lparam);
      if (ev == WM_CONTEXTMENU || ev == WM_RBUTTONUP) {
        app->ShowContextMenu();
      } else if (ev == WM_LBUTTONUP || ev == NIN_SELECT ||
                 ev == WM_LBUTTONDBLCLK) {
        app->ToggleOrSpawnUi();
      }
      return 0;
    }
    case WM_TIMER:
      if (app == nullptr) return 0;
      if (wparam == kSyncTimerId) {
        app->OnSyncTimerTick();
      } else if (wparam == kQuitFallbackTimerId) {
        ::KillTimer(hwnd, kQuitFallbackTimerId);
        if (app->child_process != nullptr) {
          ::TerminateProcess(app->child_process, 0);
        }
        ::DestroyWindow(hwnd);
      }
      return 0;
    case WM_SETTINGCHANGE:
      if (app != nullptr && lparam != 0 &&
          wcscmp(reinterpret_cast<const wchar_t*>(lparam),
                 L"ImmersiveColorSet") == 0) {
        app->RefreshTrayIconImage();
      }
      return 0;
    case WM_COPYDATA: {
      if (app == nullptr) return FALSE;
      const auto* cds = reinterpret_cast<const COPYDATASTRUCT*>(lparam);
      if (cds != nullptr) {
        if (cds->dwData == kActivateWindowMagic) {
          app->ShowOrSpawnUi("");
          return TRUE;
        }
        if (cds->dwData == kDeepLinkMagic && cds->lpData != nullptr &&
            cds->cbData > 0 && cds->cbData <= kMaxDeepLinkBytes) {
          std::string url(static_cast<const char*>(cds->lpData),
                          static_cast<size_t>(cds->cbData));
          while (!url.empty() && url.back() == '\0') {
            url.pop_back();
          }
          bool valid = !url.empty();
          for (unsigned char ch : url) {
            if (ch < 0x20 || ch == 0x7F) {
              valid = false;
              break;
            }
          }
          if (valid) {
            const bool is_http =
                (url.size() >= 8 && _strnicmp(url.c_str(), "https://", 8) == 0) ||
                (url.size() >= 7 && _strnicmp(url.c_str(), "http://", 7) == 0);
            if (is_http) {
              app->ShowOrSpawnUi(url);
              return TRUE;
            }
          }
          return FALSE;
        }
      }
      return FALSE;
    }
    case WM_CLOSE:
      if (app != nullptr) {
        app->BeginQuit();
      } else {
        ::DestroyWindow(hwnd);
      }
      return 0;
    case WM_QUERYENDSESSION:
      return TRUE;
    case WM_ENDSESSION:
      if (wparam != FALSE && app != nullptr) {
        app->Shutdown();
      }
      return 0;
    case WM_DESTROY:
      if (app != nullptr) {
        app->Shutdown();
      }
      ::PostQuitMessage(0);
      return 0;
  }
  return ::DefWindowProcW(hwnd, message, wparam, lparam);
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance,
                      _In_opt_ HINSTANCE,
                      _In_ wchar_t*,
                      _In_ int) {
  const std::vector<std::wstring> args = ParseArgs();
  const std::wstring self_exe = GetSelfExePath();
  const std::wstring bundle_dir = DirnameOf(self_exe);
  const std::wstring ui_exe = bundle_dir + L"\\" + UI_BINARY_NAME_W;

  if (ShouldPassthroughToUi(args)) {
    return RunDirectUiPassthrough(ui_exe, args);
  }

  const bool start_hidden =
      HasArg(args, L"--background") || HasArg(args, L"--minimized");
  const std::wstring cli_url_w = FindFirstHttpUrl(args);
  const std::string cli_url = WideToUtf8(cli_url_w);

  HANDLE single_instance_mutex = nullptr;
#ifndef _DEBUG
  single_instance_mutex =
      ::CreateMutexW(nullptr, TRUE, kSingleInstanceMutexName);
  if (single_instance_mutex != nullptr &&
      ::GetLastError() == ERROR_ALREADY_EXISTS) {
    HWND existing =
        ::FindWindowW(kSupervisorWindowClass, kSupervisorWindowTitle);
    if (existing != nullptr) {
      if (!cli_url.empty()) {
        COPYDATASTRUCT cds{};
        cds.dwData = kDeepLinkMagic;
        cds.cbData = static_cast<DWORD>(cli_url.size());
        cds.lpData = const_cast<char*>(cli_url.data());
        ::SendMessageTimeoutW(existing, WM_COPYDATA, 0,
                              reinterpret_cast<LPARAM>(&cds),
                              SMTO_ABORTIFHUNG, 2000, nullptr);
      } else if (!start_hidden) {
        COPYDATASTRUCT cds{};
        cds.dwData = kActivateWindowMagic;
        cds.cbData = 0;
        cds.lpData = nullptr;
        ::SendMessageTimeoutW(existing, WM_COPYDATA, 0,
                              reinterpret_cast<LPARAM>(&cds),
                              SMTO_ABORTIFHUNG, 2000, nullptr);
      }
    }
    ::CloseHandle(single_instance_mutex);
    return EXIT_SUCCESS;
  }
#endif

  SupervisorState app;
  app.instance = instance;
  app.self_exe = self_exe;
  app.bundle_dir = bundle_dir;
  app.ui_exe = ui_exe;
  app.icon_png_path =
      bundle_dir + L"\\data\\flutter_assets\\assets\\icons\\tray_icon.png";
  app.state_path = ResolveTrayStatePath();
  app.state = LoadTrayState(app.state_path);
  app.current_tooltip = app.state.tooltip;
  app.current_menu = BuildIdleMenu(app.state);
  app.started_at_ms = CurrentUnixEpochMs();
  app.wm_taskbar_created = ::RegisterWindowMessageW(L"TaskbarCreated");
  g_supervisor = &app;

  Gdiplus::GdiplusStartupInput gdi_input;
  Gdiplus::GdiplusStartup(&app.gdiplus_token, &gdi_input, nullptr);

  WNDCLASSEXW wc{};
  wc.cbSize = sizeof(wc);
  wc.lpfnWndProc = SupervisorWndProc;
  wc.hInstance = instance;
  wc.lpszClassName = kSupervisorWindowClass;
  ::RegisterClassExW(&wc);

  // Use a hidden top-level WS_POPUP window (NOT HWND_MESSAGE) so FindWindowW,
  // TaskbarCreated, WM_SETTINGCHANGE, and WM_ENDSESSION are all delivered.
  app.hwnd = ::CreateWindowExW(
      WS_EX_TOOLWINDOW, kSupervisorWindowClass, kSupervisorWindowTitle,
      WS_POPUP, 0, 0, 0, 0, nullptr, nullptr, instance, nullptr);
  if (app.hwnd == nullptr) {
    app.Shutdown();
    if (single_instance_mutex != nullptr) {
      ::CloseHandle(single_instance_mutex);
    }
    g_supervisor = nullptr;
    return EXIT_FAILURE;
  }

  app.ipc.Start(app.hwnd);
  app.RefreshTrayIconImage();
  app.AddTrayIcon();
  ::SetTimer(app.hwnd, kSyncTimerId, kSyncTimerIntervalMs, nullptr);

  if (!start_hidden || !cli_url.empty()) {
    app.ShowOrSpawnUi(cli_url);
  }

  MSG msg{};
  while (::GetMessageW(&msg, nullptr, 0, 0) > 0) {
    ::TranslateMessage(&msg);
    ::DispatchMessageW(&msg);
  }

  app.Shutdown();
  g_supervisor = nullptr;
  if (single_instance_mutex != nullptr) {
    ::CloseHandle(single_instance_mutex);
  }
  return EXIT_SUCCESS;
}
