#include "ipc_server.h"

#include <bcrypt.h>

#include <array>
#include <cstring>

#include "tray_state_store.h"

namespace unifycloud::tray {

namespace {

constexpr size_t kMaxIpcLineBytes = 64 * 1024;

std::string GenerateHexToken() {
  static constexpr char kHex[] = "0123456789abcdef";
  std::array<unsigned char, 32> bytes{};
  if (::BCryptGenRandom(nullptr, bytes.data(), static_cast<ULONG>(bytes.size()),
                        BCRYPT_USE_SYSTEM_PREFERRED_RNG) != 0) {
    // Fallback entropy mixing if CNG fails unexpectedly.
    ULONGLONG tick = ::GetTickCount64();
    DWORD pid = ::GetCurrentProcessId();
    for (size_t i = 0; i < bytes.size(); ++i) {
      bytes[i] = static_cast<unsigned char>((tick >> ((i % 8) * 8)) ^
                                            (pid >> ((i % 4) * 8)) ^
                                            (i * 37));
    }
  }
  std::string out;
  out.reserve(bytes.size() * 2);
  for (unsigned char b : bytes) {
    out.push_back(kHex[(b >> 4) & 0x0F]);
    out.push_back(kHex[b & 0x0F]);
  }
  return out;
}

bool ConstantTimeEquals(const std::string& a, const std::string& b) {
  if (a.size() != b.size()) return false;
  unsigned char diff = 0;
  for (size_t i = 0; i < a.size(); ++i) {
    diff |= static_cast<unsigned char>(a[i] ^ b[i]);
  }
  return diff == 0;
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
      const char c = arr_json[i];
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

bool ParseEventLine(const std::string& line, IpcEvent* out) {
  std::string type;
  if (!JsonExtractString(line, "type", &type)) {
    return false;
  }
  if (type == "hibernate_ready") {
    out->kind = IpcEventKind::hibernate_ready;
    return true;
  }
  if (type == "quit_all") {
    out->kind = IpcEventKind::quit_all;
    return true;
  }
  if (type == "state") {
    out->kind = IpcEventKind::state;
    auto& u = out->state;
    if (JsonExtractString(line, "tooltip", &u.tooltip)) {
      u.has_tooltip = true;
    }
    if (JsonExtractBool(line, "window_visible", &u.window_visible)) {
      u.has_window_visible = true;
    }
    if (JsonExtractBool(line, "minimize_to_tray", &u.minimize_to_tray)) {
      u.has_minimize_to_tray = true;
    }
    if (JsonExtractInt64(line, "next_sync_due_ms", &u.next_sync_due_ms)) {
      u.has_next_sync_due = true;
    }
    std::string idle_obj;
    if (JsonExtractObject(line, "idle_labels", &idle_obj)) {
      u.has_idle_labels = true;
      JsonExtractString(idle_obj, "tooltip", &u.idle_labels.tooltip);
      JsonExtractString(idle_obj, "show_label", &u.idle_labels.show_label);
      JsonExtractString(idle_obj, "hide_label", &u.idle_labels.hide_label);
      JsonExtractString(idle_obj, "status_idle_line",
                        &u.idle_labels.status_idle_line);
      JsonExtractString(idle_obj, "quit_label", &u.idle_labels.quit_label);
    }
    std::string menu_arr;
    if (JsonExtractArray(line, "menu", &menu_arr)) {
      u.has_menu = true;
      ParseMenuArray(menu_arr, &u.menu);
    }
    return true;
  }
  return false;
}

}  // namespace

IpcServer::IpcServer() = default;

IpcServer::~IpcServer() {
  Stop();
}

bool IpcServer::Start(HWND notify_hwnd) {
  Stop();
  notify_hwnd_ = notify_hwnd;
  stopping_.store(false);
  auth_token_ = GenerateHexToken();

  WSADATA wsa_data{};
  if (::WSAStartup(MAKEWORD(2, 2), &wsa_data) != 0) {
    return false;
  }
  wsa_initialized_ = true;

  listen_sock_ = ::socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  if (listen_sock_ == INVALID_SOCKET) {
    Stop();
    return false;
  }

  sockaddr_in addr{};
  addr.sin_family = AF_INET;
  addr.sin_addr.s_addr = ::htonl(INADDR_LOOPBACK);
  addr.sin_port = 0;
  if (::bind(listen_sock_, reinterpret_cast<const sockaddr*>(&addr),
             sizeof(addr)) == SOCKET_ERROR) {
    Stop();
    return false;
  }

  int addr_len = sizeof(addr);
  if (::getsockname(listen_sock_, reinterpret_cast<sockaddr*>(&addr),
                    &addr_len) == SOCKET_ERROR) {
    Stop();
    return false;
  }
  port_ = ::ntohs(addr.sin_port);

  if (::listen(listen_sock_, 4) == SOCKET_ERROR) {
    Stop();
    return false;
  }

  worker_ = std::thread([this]() { WorkerLoop(); });
  return true;
}

void IpcServer::Stop() {
  stopping_.store(true);
  CloseActiveClient();
  if (listen_sock_ != INVALID_SOCKET) {
    ::closesocket(listen_sock_);
    listen_sock_ = INVALID_SOCKET;
  }
  if (worker_.joinable()) {
    worker_.join();
  }
  if (wsa_initialized_) {
    ::WSACleanup();
    wsa_initialized_ = false;
  }
  port_ = 0;
}

void IpcServer::CloseActiveClient() {
  client_authenticated_.store(false);
  SOCKET s = INVALID_SOCKET;
  {
    std::lock_guard<std::mutex> lock(client_mutex_);
    s = active_client_;
    active_client_ = INVALID_SOCKET;
  }
  if (s != INVALID_SOCKET) {
    ::shutdown(s, SD_BOTH);
    ::closesocket(s);
  }
}

void IpcServer::WorkerLoop() {
  while (!stopping_.load()) {
    sockaddr_in peer{};
    int peer_len = sizeof(peer);
    SOCKET client = ::accept(listen_sock_, reinterpret_cast<sockaddr*>(&peer),
                             &peer_len);
    if (client == INVALID_SOCKET) {
      if (stopping_.load()) break;
      continue;
    }
    BOOL nodelay = TRUE;
    ::setsockopt(client, IPPROTO_TCP, TCP_NODELAY,
                 reinterpret_cast<const char*>(&nodelay), sizeof(nodelay));
    HandleClient(client);
  }
}

void IpcServer::HandleClient(SOCKET client_sock) {
  std::string buffer;
  char chunk[4096];
  bool authed = false;
  bool protocol_error = false;

  // Guard against unauthenticated slow-loris local connections.
  DWORD recv_timeout_ms = 3000;
  ::setsockopt(client_sock, SOL_SOCKET, SO_RCVTIMEO,
               reinterpret_cast<const char*>(&recv_timeout_ms),
               sizeof(recv_timeout_ms));

  while (!stopping_.load() && !protocol_error) {
    const int n = ::recv(client_sock, chunk, sizeof(chunk), 0);
    if (n <= 0) break;
    buffer.append(chunk, static_cast<size_t>(n));
    if (buffer.size() > kMaxIpcLineBytes * 4) {
      protocol_error = true;
      break;
    }

    size_t nl = std::string::npos;
    while ((nl = buffer.find('\n')) != std::string::npos) {
      std::string line = buffer.substr(0, nl);
      buffer.erase(0, nl + 1);
      if (!line.empty() && line.back() == '\r') {
        line.pop_back();
      }
      if (line.empty()) continue;
      if (line.size() > kMaxIpcLineBytes) {
        buffer.clear();
        protocol_error = true;
        break;
      }

      if (!authed) {
        std::string type;
        std::string token;
        if (!JsonExtractString(line, "type", &type) || type != "auth" ||
            !JsonExtractString(line, "token", &token) ||
            !ConstantTimeEquals(token, auth_token_)) {
          ::shutdown(client_sock, SD_BOTH);
          ::closesocket(client_sock);
          return;
        }
        authed = true;
        // Disable receive timeout once authenticated for persistent IPC.
        DWORD no_timeout = 0;
        ::setsockopt(client_sock, SOL_SOCKET, SO_RCVTIMEO,
                     reinterpret_cast<const char*>(&no_timeout),
                     sizeof(no_timeout));
        CloseActiveClient();
        {
          std::lock_guard<std::mutex> lock(client_mutex_);
          active_client_ = client_sock;
        }
        client_authenticated_.store(true);
        continue;
      }

      IpcEvent ev;
      if (ParseEventLine(line, &ev)) {
        EnqueueEvent(std::move(ev));
      }
    }
  }

  if (authed) {
    bool cleared = false;
    {
      std::lock_guard<std::mutex> lock(client_mutex_);
      if (active_client_ == client_sock) {
        active_client_ = INVALID_SOCKET;
        cleared = true;
      }
    }
    if (cleared) {
      client_authenticated_.store(false);
    }
    ::closesocket(client_sock);
    IpcEvent disc;
    disc.kind = IpcEventKind::disconnected;
    EnqueueEvent(std::move(disc));
  } else {
    ::closesocket(client_sock);
  }
}

void IpcServer::EnqueueEvent(IpcEvent event) {
  {
    std::lock_guard<std::mutex> lock(events_mutex_);
    events_.push_back(std::move(event));
  }
  if (notify_hwnd_ != nullptr) {
    ::PostMessageW(notify_hwnd_, kWmAppIpcReady, 0, 0);
  }
}

std::vector<IpcEvent> IpcServer::DrainEvents() {
  std::vector<IpcEvent> out;
  std::lock_guard<std::mutex> lock(events_mutex_);
  out.reserve(events_.size());
  while (!events_.empty()) {
    out.push_back(std::move(events_.front()));
    events_.pop_front();
  }
  return out;
}

bool IpcServer::SendRawLine(const std::string& json_line) {
  std::lock_guard<std::mutex> lock(client_mutex_);
  if (active_client_ == INVALID_SOCKET) return false;
  std::string payload = json_line + "\n";
  size_t sent = 0;
  while (sent < payload.size()) {
    const int n = ::send(active_client_, payload.data() + sent,
                         static_cast<int>(payload.size() - sent), 0);
    if (n <= 0) {
      return false;
    }
    sent += static_cast<size_t>(n);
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
