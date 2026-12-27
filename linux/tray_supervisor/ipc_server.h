#ifndef UNIFYCLOUD_IPC_SERVER_H_
#define UNIFYCLOUD_IPC_SERVER_H_

#include <gio/gio.h>

#include <cstdint>
#include <functional>
#include <string>
#include <vector>

#include "sni_tray.h"

namespace unifycloud::tray {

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

struct IpcServerCallbacks {
  std::function<void(const IpcStateUpdate& update)> on_state;
  std::function<void()> on_hibernate_ready;
  std::function<void()> on_quit_all;
  std::function<void()> on_disconnected;
};

class IpcServer {
 public:
  explicit IpcServer(IpcServerCallbacks callbacks);
  ~IpcServer();

  IpcServer(const IpcServer&) = delete;
  IpcServer& operator=(const IpcServer&) = delete;

  bool Start(const std::string& app_id);
  void Stop();

  const std::string& socket_path() const { return socket_path_; }
  bool has_client() const { return active_conn_ != nullptr; }
  void DrainPending();

  bool SendShow();
  bool SendHide();
  bool SendOpenUrl(const std::string& url);
  bool SendQuit();

 private:
  static gboolean OnIncoming(GSocketService* service,
                             GSocketConnection* connection,
                             GObject* source_object,
                             gpointer user_data);
  static void OnLineRead(GObject* source_object,
                         GAsyncResult* res,
                         gpointer user_data);

  void AttachClient(GSocketConnection* connection);
  void DetachClient(bool notify_disconnect);
  void StartNextRead();
  void HandleLine(const std::string& line);
  bool SendRawLine(const std::string& json_line);

  IpcServerCallbacks callbacks_;
  std::string socket_path_;
  GSocketService* service_ = nullptr;
  GSocketConnection* active_conn_ = nullptr;
  GDataInputStream* reader_ = nullptr;
  GCancellable* read_cancellable_ = nullptr;
  uint64_t client_generation_ = 0;
};

}  // namespace unifycloud::tray

#endif  // UNIFYCLOUD_IPC_SERVER_H_
