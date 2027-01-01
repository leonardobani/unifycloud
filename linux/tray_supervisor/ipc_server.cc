#include "ipc_server.h"

#include <fcntl.h>
#include <gio/gunixsocketaddress.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

#include <cctype>
#include <cerrno>
#include <cstring>
#include <memory>

#include "tray_state_store.h"

namespace unifycloud::tray {

namespace {

constexpr gsize kMaxIpcLineBytes = 64 * 1024;

struct ReadContext {
  IpcServer* server;
  uint64_t generation;
};

std::string BuildSocketPath(const std::string& app_id) {
  const char* runtime_dir = g_get_user_runtime_dir();
  std::string dir;
  if (runtime_dir && runtime_dir[0] != '\0') {
    dir = std::string(runtime_dir) + "/" + app_id;
  } else {
    dir = "/tmp/unifycloud-" + std::to_string(static_cast<long>(getuid()));
  }
  if (g_mkdir_with_parents(dir.c_str(), 0700) != 0) {
    return "";
  }
  const int dir_fd = openat(AT_FDCWD, dir.c_str(),
                            O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
  if (dir_fd < 0) {
    g_warning("[TraySupervisor] Refusing unsafe IPC socket directory: %s (%s)",
              dir.c_str(), std::strerror(errno));
    return "";
  }
  struct stat st{};
  if (fstat(dir_fd, &st) != 0 || !S_ISDIR(st.st_mode) ||
      st.st_uid != getuid()) {
    close(dir_fd);
    g_warning("[TraySupervisor] Refusing unsafe IPC socket directory: %s",
              dir.c_str());
    return "";
  }
  if (fchmod(dir_fd, 0700) != 0) {
    close(dir_fd);
    g_warning("[TraySupervisor] Failed to fchmod IPC socket directory: %s",
              dir.c_str());
    return "";
  }
  close(dir_fd);
  return dir + "/tray-" + std::to_string(static_cast<long>(getpid())) + ".sock";
}

void ParseMenuArray(const std::string& arr_json,
                    std::vector<TrayMenuItem>* out) {
  out->clear();
  size_t pos = 0;
  while (pos < arr_json.size()) {
    const size_t obj_start = arr_json.find('{', pos);
    if (obj_start == std::string::npos) break;
    int depth = 0;
    bool in_string = false;
    bool escaped = false;
    size_t obj_end = std::string::npos;
    for (size_t i = obj_start; i < arr_json.size(); ++i) {
      char c = arr_json[i];
      if (in_string) {
        if (escaped) {
          escaped = false;
        } else if (c == '\\') {
          escaped = true;
        } else if (c == '"') {
          in_string = false;
        }
        continue;
      }
      if (c == '"') {
        in_string = true;
      } else if (c == '{') {
        ++depth;
      } else if (c == '}') {
        --depth;
        if (depth == 0) {
          obj_end = i;
          break;
        }
      }
    }
    if (obj_end == std::string::npos) break;
    const std::string obj = arr_json.substr(obj_start, obj_end - obj_start + 1);
    TrayMenuItem item;
    JsonExtractString(obj, "key", &item.key);
    JsonExtractString(obj, "label", &item.label);
    JsonExtractBool(obj, "disabled", &item.disabled);
    JsonExtractBool(obj, "separator", &item.separator);
    out->push_back(std::move(item));
    pos = obj_end + 1;
  }
}

}  // namespace

IpcServer::IpcServer(IpcServerCallbacks callbacks)
    : callbacks_(std::move(callbacks)) {}

IpcServer::~IpcServer() {
  Stop();
}

bool IpcServer::Start(const std::string& app_id) {
  Stop();
  socket_path_ = BuildSocketPath(app_id);
  if (socket_path_.empty()) {
    return false;
  }
  sockaddr_un addr_un{};
  if (socket_path_.size() >= sizeof(addr_un.sun_path)) {
    g_warning("[TraySupervisor] IPC socket path too long: %s",
              socket_path_.c_str());
    socket_path_.clear();
    return false;
  }
  unlink(socket_path_.c_str());

  const int sock_fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
  if (sock_fd < 0) {
    g_warning("[TraySupervisor] Failed to create IPC socket: %s",
              std::strerror(errno));
    socket_path_.clear();
    return false;
  }
  // Set permissions on the unbound AF_UNIX fd prior to bind() so the socket
  // node is materialized with 0600 permissions atomically (no umask mutation
  // or post-bind chmod TOCTOU window).
  if (fchmod(sock_fd, 0600) != 0) {
    g_warning("[TraySupervisor] Failed to fchmod IPC socket %s: %s",
              socket_path_.c_str(), std::strerror(errno));
    close(sock_fd);
    socket_path_.clear();
    return false;
  }

  addr_un.sun_family = AF_UNIX;
  std::memcpy(addr_un.sun_path, socket_path_.c_str(), socket_path_.size() + 1);
  if (bind(sock_fd, reinterpret_cast<const sockaddr*>(&addr_un),
           sizeof(addr_un)) != 0) {
    g_warning("[TraySupervisor] Failed to bind IPC socket %s: %s",
              socket_path_.c_str(), std::strerror(errno));
    close(sock_fd);
    socket_path_.clear();
    return false;
  }
  if (listen(sock_fd, 16) != 0) {
    g_warning("[TraySupervisor] Failed to listen on IPC socket %s: %s",
              socket_path_.c_str(), std::strerror(errno));
    close(sock_fd);
    unlink(socket_path_.c_str());
    socket_path_.clear();
    return false;
  }

  g_autoptr(GError) error = nullptr;
  g_autoptr(GSocket) gsock = g_socket_new_from_fd(sock_fd, &error);
  if (!gsock) {
    g_warning("[TraySupervisor] Failed to wrap IPC socket fd %s: %s",
              socket_path_.c_str(), error ? error->message : "unknown");
    close(sock_fd);
    unlink(socket_path_.c_str());
    socket_path_.clear();
    return false;
  }

  service_ = g_socket_service_new();
  if (!g_socket_listener_add_socket(G_SOCKET_LISTENER(service_), gsock, nullptr,
                                    &error)) {
    g_warning("[TraySupervisor] Failed to attach IPC socket %s: %s",
              socket_path_.c_str(), error ? error->message : "unknown");
    g_clear_object(&service_);
    unlink(socket_path_.c_str());
    socket_path_.clear();
    return false;
  }

  g_signal_connect(service_, "incoming", G_CALLBACK(OnIncoming), this);
  g_socket_service_start(service_);
  return true;
}

void IpcServer::Stop() {
  DetachClient(false);
  if (service_) {
    g_socket_service_stop(service_);
    g_socket_listener_close(G_SOCKET_LISTENER(service_));
    g_clear_object(&service_);
  }
  if (!socket_path_.empty()) {
    unlink(socket_path_.c_str());
    socket_path_.clear();
  }
}

gboolean IpcServer::OnIncoming(GSocketService*,
                               GSocketConnection* connection,
                               GObject*,
                               gpointer user_data) {
  auto* self = static_cast<IpcServer*>(user_data);
  if (self && connection) {
    GSocket* sock = g_socket_connection_get_socket(connection);
    if (!sock) {
      return TRUE;
    }
    const int fd = g_socket_get_fd(sock);
    struct ucred cred{};
    socklen_t cred_len = sizeof(cred);
    if (getsockopt(fd, SOL_SOCKET, SO_PEERCRED, &cred, &cred_len) != 0 ||
        cred.uid != getuid()) {
      g_warning("[TraySupervisor] Rejected IPC connection from unauthorized uid");
      return TRUE;
    }
    self->AttachClient(connection);
  }
  return TRUE;
}

void IpcServer::AttachClient(GSocketConnection* connection) {
  DetachClient(false);
  ++client_generation_;
  active_conn_ = G_SOCKET_CONNECTION(g_object_ref(connection));
  GInputStream* in = g_io_stream_get_input_stream(G_IO_STREAM(active_conn_));
  reader_ = g_data_input_stream_new(in);
  g_data_input_stream_set_newline_type(reader_,
                                       G_DATA_STREAM_NEWLINE_TYPE_LF);
  read_cancellable_ = g_cancellable_new();
  StartNextRead();
}

void IpcServer::DetachClient(bool notify_disconnect) {
  const bool had_client = (active_conn_ != nullptr);
  ++client_generation_;
  if (read_cancellable_) {
    g_cancellable_cancel(read_cancellable_);
    g_clear_object(&read_cancellable_);
  }
  g_clear_object(&reader_);
  if (active_conn_) {
    g_io_stream_close(G_IO_STREAM(active_conn_), nullptr, nullptr);
    g_clear_object(&active_conn_);
  }
  if (had_client && notify_disconnect && callbacks_.on_disconnected) {
    callbacks_.on_disconnected();
  }
}

void IpcServer::StartNextRead() {
  if (!reader_ || !read_cancellable_) return;
  auto* ctx = new ReadContext{this, client_generation_};
  g_data_input_stream_read_line_async(reader_, G_PRIORITY_DEFAULT,
                                      read_cancellable_, OnLineRead, ctx);
}

void IpcServer::OnLineRead(GObject* source_object,
                           GAsyncResult* res,
                           gpointer user_data) {
  std::unique_ptr<ReadContext> ctx(static_cast<ReadContext*>(user_data));
  g_autoptr(GError) error = nullptr;
  gsize len = 0;
  g_autofree gchar* line = g_data_input_stream_read_line_finish_utf8(
      G_DATA_INPUT_STREAM(source_object), res, &len, &error);

  if (error) {
    if (g_error_matches(error, G_IO_ERROR, G_IO_ERROR_CANCELLED)) {
      return;
    }
    if (ctx->server && ctx->generation == ctx->server->client_generation_) {
      ctx->server->DetachClient(true);
    }
    return;
  }

  if (!ctx->server || ctx->generation != ctx->server->client_generation_) {
    return;
  }

  if (!line) {
    // Clean EOF from child process.
    ctx->server->DetachClient(true);
    return;
  }

  if (len > kMaxIpcLineBytes) {
    g_warning("[TraySupervisor] Dropping oversized IPC message (%zu bytes)",
              static_cast<size_t>(len));
    ctx->server->DetachClient(true);
    return;
  }

  ctx->server->HandleLine(std::string(line, len));
  if (ctx->generation == ctx->server->client_generation_) {
    ctx->server->StartNextRead();
  }
}

void IpcServer::DrainPending() {
  if (!active_conn_) return;
  GSocket* sock = g_socket_connection_get_socket(active_conn_);
  if (!sock) return;

  std::string pending;
  // First consume any bytes already buffered inside GDataInputStream.
  if (reader_) {
    const gsize buffered =
        g_buffered_input_stream_get_available(G_BUFFERED_INPUT_STREAM(reader_));
    if (buffered > 0) {
      std::string tmp(std::min<gsize>(buffered, kMaxIpcLineBytes), '\0');
      const gssize n = g_input_stream_read(G_INPUT_STREAM(reader_), tmp.data(),
                                           tmp.size(), nullptr, nullptr);
      if (n > 0) {
        pending.append(tmp.data(), static_cast<size_t>(n));
      }
    }
  }

  // Then drain any bytes still sitting in the kernel socket buffer.
  while ((g_socket_condition_check(sock, G_IO_IN) & G_IO_IN) != 0) {
    char buf[4096];
    g_autoptr(GError) err = nullptr;
    const gssize n = g_socket_receive(sock, buf, sizeof(buf), nullptr, &err);
    if (n <= 0) break;
    if (pending.size() + static_cast<size_t>(n) > kMaxIpcLineBytes * 4) break;
    pending.append(buf, static_cast<size_t>(n));
  }

  size_t start = 0;
  while (start < pending.size()) {
    const size_t nl = pending.find('\n', start);
    if (nl == std::string::npos) break;
    if (nl > start && nl - start <= kMaxIpcLineBytes) {
      HandleLine(pending.substr(start, nl - start));
    }
    start = nl + 1;
  }
}

void IpcServer::HandleLine(const std::string& line) {
  std::string type;
  if (!JsonExtractString(line, "type", &type)) {
    return;
  }
  if (type == "hibernate_ready") {
    if (callbacks_.on_hibernate_ready) {
      callbacks_.on_hibernate_ready();
    }
    return;
  }
  if (type == "quit_all") {
    if (callbacks_.on_quit_all) {
      callbacks_.on_quit_all();
    }
    return;
  }
  if (type == "state") {
    IpcStateUpdate update;
    if (JsonExtractString(line, "tooltip", &update.tooltip)) {
      update.has_tooltip = true;
    }
    if (JsonExtractBool(line, "window_visible", &update.window_visible)) {
      update.has_window_visible = true;
    }
    if (JsonExtractBool(line, "minimize_to_tray", &update.minimize_to_tray)) {
      update.has_minimize_to_tray = true;
    }
    if (JsonExtractInt64(line, "next_sync_due_ms", &update.next_sync_due_ms)) {
      update.has_next_sync_due = true;
    }
    std::string idle_obj;
    if (JsonExtractObject(line, "idle_labels", &idle_obj)) {
      update.has_idle_labels = true;
      JsonExtractString(idle_obj, "tooltip", &update.idle_labels.tooltip);
      JsonExtractString(idle_obj, "show_label", &update.idle_labels.show_label);
      JsonExtractString(idle_obj, "hide_label", &update.idle_labels.hide_label);
      JsonExtractString(idle_obj, "status_idle_line",
                        &update.idle_labels.status_idle_line);
      JsonExtractString(idle_obj, "quit_label", &update.idle_labels.quit_label);
    }
    std::string menu_arr;
    if (JsonExtractArray(line, "menu", &menu_arr)) {
      update.has_menu = true;
      ParseMenuArray(menu_arr, &update.menu);
    }
    if (callbacks_.on_state) {
      callbacks_.on_state(update);
    }
  }
}

bool IpcServer::SendRawLine(const std::string& json_line) {
  if (!active_conn_) return false;
  GOutputStream* out =
      g_io_stream_get_output_stream(G_IO_STREAM(active_conn_));
  if (!out) return false;
  std::string buf = json_line + "\n";
  gsize written = 0;
  g_autoptr(GError) error = nullptr;
  const gboolean ok = g_output_stream_write_all(out, buf.data(), buf.size(),
                                                &written, nullptr, &error);
  if (!ok) {
    DetachClient(true);
    return false;
  }
  return true;
}

bool IpcServer::SendShow() {
  return SendRawLine("{\"type\":\"show\"}");
}

bool IpcServer::SendHide() {
  return SendRawLine("{\"type\":\"hide\"}");
}

bool IpcServer::SendOpenUrl(const std::string& url) {
  return SendRawLine("{\"type\":\"open_url\",\"url\":\"" + JsonEscape(url) +
                     "\"}");
}

bool IpcServer::SendQuit() {
  return SendRawLine("{\"type\":\"quit\"}");
}

}  // namespace unifycloud::tray
