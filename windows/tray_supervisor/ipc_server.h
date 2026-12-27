#ifndef UNIFYCLOUD_WINDOWS_IPC_SERVER_H_
#define UNIFYCLOUD_WINDOWS_IPC_SERVER_H_

#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>

#include <atomic>
#include <cstdint>
#include <deque>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

namespace unifycloud::tray {

constexpr UINT kWmAppIpcReady = WM_APP + 2;

struct TrayMenuItem {
  std::string key;
  std::string label;
  bool disabled = false;
  bool separator = false;
};

struct IpcIdleLabels {
  std::string tooltip;
  std::string show_label;
  std::string hide_label;
  std::string status_idle_line;
  std::string quit_label;
};

struct IpcStateUpdate {
  bool has_tooltip = false;
  std::string tooltip;
  bool has_window_visible = false;
  bool window_visible = false;
  bool has_minimize_to_tray = false;
  bool minimize_to_tray = true;
  bool has_next_sync_due = false;
  int64_t next_sync_due_ms = 0;
  bool has_idle_labels = false;
  IpcIdleLabels idle_labels;
  bool has_menu = false;
  std::vector<TrayMenuItem> menu;
};

enum class IpcEventKind {
  state,
  hibernate_ready,
  quit_all,
  disconnected,
};

struct IpcEvent {
  IpcEventKind kind = IpcEventKind::disconnected;
  IpcStateUpdate state;
};

class IpcServer {
 public:
  IpcServer();
  ~IpcServer();

  IpcServer(const IpcServer&) = delete;
  IpcServer& operator=(const IpcServer&) = delete;

  bool Start(HWND notify_hwnd);
  void Stop();

  uint16_t port() const { return port_; }
  const std::string& auth_token() const { return auth_token_; }
  bool has_client() const { return client_authenticated_.load(); }

  std::vector<IpcEvent> DrainEvents();

  bool SendShow();
  bool SendHide();
  bool SendOpenUrl(const std::string& url);
  bool SendQuit();

 private:
  void WorkerLoop();
  void HandleClient(SOCKET client_sock);
  void EnqueueEvent(IpcEvent event);
  bool SendRawLine(const std::string& json_line);
  void CloseActiveClient();

  HWND notify_hwnd_ = nullptr;
  SOCKET listen_sock_ = INVALID_SOCKET;
  uint16_t port_ = 0;
  std::string auth_token_;
  bool wsa_initialized_ = false;
  std::atomic<bool> stopping_{false};
  std::atomic<bool> client_authenticated_{false};

  std::mutex client_mutex_;
  SOCKET active_client_ = INVALID_SOCKET;

  std::mutex events_mutex_;
  std::deque<IpcEvent> events_;

  std::thread worker_;
};

}  // namespace unifycloud::tray

#endif  // UNIFYCLOUD_WINDOWS_IPC_SERVER_H_
