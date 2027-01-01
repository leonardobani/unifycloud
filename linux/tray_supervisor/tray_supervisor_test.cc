#include <cassert>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <dlfcn.h>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <string>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>
#include <vector>

#include <gio/gio.h>
#include <glib.h>

#include "ipc_server.h"
#include "tray_state_store.h"

namespace fs = std::filesystem;
using namespace unifycloud::tray;

namespace {

constexpr int kEvpCtrlGcmSetIvLen = 0x9;
constexpr int kEvpCtrlGcmGetTag = 0x10;
constexpr int kEvpCtrlGcmSetTag = 0x11;
constexpr uint8_t kVaultMagic[4] = {'U', 'C', 'V', '1'};

struct EvpCipherCtx;
struct EvpCipher;
struct Engine;

struct OpenSslFns {
  void* handle = nullptr;
  EvpCipherCtx* (*EVP_CIPHER_CTX_new)() = nullptr;
  void (*EVP_CIPHER_CTX_free)(EvpCipherCtx*) = nullptr;
  const EvpCipher* (*EVP_aes_256_gcm)() = nullptr;
  int (*EVP_EncryptInit_ex)(EvpCipherCtx*, const EvpCipher*, Engine*,
                            const unsigned char*, const unsigned char*) = nullptr;
  int (*EVP_EncryptUpdate)(EvpCipherCtx*, unsigned char*, int*,
                           const unsigned char*, int) = nullptr;
  int (*EVP_EncryptFinal_ex)(EvpCipherCtx*, unsigned char*, int*) = nullptr;
  int (*EVP_DecryptInit_ex)(EvpCipherCtx*, const EvpCipher*, Engine*,
                            const unsigned char*, const unsigned char*) = nullptr;
  int (*EVP_DecryptUpdate)(EvpCipherCtx*, unsigned char*, int*,
                           const unsigned char*, int) = nullptr;
  int (*EVP_DecryptFinal_ex)(EvpCipherCtx*, unsigned char*, int*) = nullptr;
  int (*EVP_CIPHER_CTX_ctrl)(EvpCipherCtx*, int, int, void*) = nullptr;
  int (*RAND_bytes)(unsigned char*, int) = nullptr;
};

template <typename T>
void MustLoadSym(void* h, const char* name, T* out) {
  dlerror();
  void* sym = dlsym(h, name);
  assert(dlerror() == nullptr && sym != nullptr);
  *out = reinterpret_cast<T>(sym);
}

OpenSslFns LoadOpenSsl() {
  OpenSslFns api{};
  api.handle = dlopen("libcrypto.so.3", RTLD_LAZY | RTLD_LOCAL);
  if (!api.handle) {
    api.handle = dlopen("libcrypto.so.1.1", RTLD_LAZY | RTLD_LOCAL);
  }
  assert(api.handle != nullptr);
  MustLoadSym(api.handle, "EVP_CIPHER_CTX_new", &api.EVP_CIPHER_CTX_new);
  MustLoadSym(api.handle, "EVP_CIPHER_CTX_free", &api.EVP_CIPHER_CTX_free);
  MustLoadSym(api.handle, "EVP_aes_256_gcm", &api.EVP_aes_256_gcm);
  MustLoadSym(api.handle, "EVP_EncryptInit_ex", &api.EVP_EncryptInit_ex);
  MustLoadSym(api.handle, "EVP_EncryptUpdate", &api.EVP_EncryptUpdate);
  MustLoadSym(api.handle, "EVP_EncryptFinal_ex", &api.EVP_EncryptFinal_ex);
  MustLoadSym(api.handle, "EVP_DecryptInit_ex", &api.EVP_DecryptInit_ex);
  MustLoadSym(api.handle, "EVP_DecryptUpdate", &api.EVP_DecryptUpdate);
  MustLoadSym(api.handle, "EVP_DecryptFinal_ex", &api.EVP_DecryptFinal_ex);
  MustLoadSym(api.handle, "EVP_CIPHER_CTX_ctrl", &api.EVP_CIPHER_CTX_ctrl);
  MustLoadSym(api.handle, "RAND_bytes", &api.RAND_bytes);
  return api;
}

std::vector<uint8_t> EncryptUcv1(const OpenSslFns& api,
                                 const std::vector<uint8_t>& plain,
                                 const uint8_t key[32]) {
  uint8_t iv[12];
  assert(api.RAND_bytes(iv, sizeof(iv)) == 1);
  EvpCipherCtx* ctx = api.EVP_CIPHER_CTX_new();
  assert(ctx != nullptr);
  assert(api.EVP_EncryptInit_ex(ctx, api.EVP_aes_256_gcm(), nullptr, nullptr, nullptr) == 1);
  assert(api.EVP_CIPHER_CTX_ctrl(ctx, kEvpCtrlGcmSetIvLen, sizeof(iv), nullptr) == 1);
  assert(api.EVP_EncryptInit_ex(ctx, nullptr, nullptr, key, iv) == 1);

  std::vector<uint8_t> blob(4 + 12 + 16 + plain.size() + 16);
  std::memcpy(blob.data(), kVaultMagic, 4);
  std::memcpy(blob.data() + 4, iv, 12);

  int out_len = 0;
  size_t total = 0;
  if (!plain.empty()) {
    assert(api.EVP_EncryptUpdate(ctx, blob.data() + 32, &out_len, plain.data(),
                                 static_cast<int>(plain.size())) == 1);
    total += static_cast<size_t>(out_len);
  }
  int final_len = 0;
  assert(api.EVP_EncryptFinal_ex(ctx, blob.data() + 32 + total, &final_len) == 1);
  total += static_cast<size_t>(final_len);

  uint8_t tag[16];
  assert(api.EVP_CIPHER_CTX_ctrl(ctx, kEvpCtrlGcmGetTag, sizeof(tag), tag) == 1);
  std::memcpy(blob.data() + 16, tag, 16);
  blob.resize(32 + total);
  api.EVP_CIPHER_CTX_free(ctx);
  return blob;
}

bool DecryptUcv1(const OpenSslFns& api,
                 const std::vector<uint8_t>& blob,
                 const uint8_t key[32],
                 std::vector<uint8_t>* out_plain) {
  if (blob.size() < 32 || std::memcmp(blob.data(), kVaultMagic, 4) != 0) {
    return false;
  }
  uint8_t tag[16];
  std::memcpy(tag, blob.data() + 16, 16);
  EvpCipherCtx* ctx = api.EVP_CIPHER_CTX_new();
  if (!ctx) return false;
  bool ok =
      api.EVP_DecryptInit_ex(ctx, api.EVP_aes_256_gcm(), nullptr, nullptr, nullptr) == 1 &&
      api.EVP_CIPHER_CTX_ctrl(ctx, kEvpCtrlGcmSetIvLen, 12, nullptr) == 1 &&
      api.EVP_DecryptInit_ex(ctx, nullptr, nullptr, key, blob.data() + 4) == 1;
  out_plain->assign(blob.size() - 32 + 16, 0);
  int out_len = 0;
  size_t total = 0;
  if (ok && blob.size() > 32) {
    ok = api.EVP_DecryptUpdate(ctx, out_plain->data(), &out_len, blob.data() + 32,
                               static_cast<int>(blob.size() - 32)) == 1;
    total += static_cast<size_t>(out_len);
  }
  if (ok) {
    ok = api.EVP_CIPHER_CTX_ctrl(ctx, kEvpCtrlGcmSetTag, 16, tag) == 1;
  }
  int final_len = 0;
  if (ok) {
    ok = api.EVP_DecryptFinal_ex(ctx, out_plain->data() + total, &final_len) == 1;
    total += static_cast<size_t>(final_len);
  }
  api.EVP_CIPHER_CTX_free(ctx);
  if (ok) {
    out_plain->resize(total);
  }
  return ok;
}

void TestTrayStateStoreAndJson(const fs::path& tmp_dir) {
  std::string out_s;
  bool out_b = false;
  int64_t out_i = 0;

  // Escaped quotes, backslashes, control chars
  const std::string tricky = "Hello \"world\" \\ line\n\t\r";
  const std::string escaped = JsonEscape(tricky);
  const std::string doc = "{\"s\":\"" + escaped + "\",\"b\":true,\"n\":9223372036854775807,\"neg\":-42}";
  assert(JsonExtractString(doc, "s", &out_s));
  assert(out_s.find("world") != std::string::npos);
  assert(JsonExtractBool(doc, "b", &out_b) && out_b);
  assert(JsonExtractInt64(doc, "n", &out_i) && out_i == 9223372036854775807LL);
  assert(JsonExtractInt64(doc, "neg", &out_i) && out_i == -42);

  // Malformed / truncated / deeply nested inputs must not crash or trigger UBSan.
  assert(!JsonExtractString("{\"s\":\"unterminated", "s", &out_s));
  assert(!JsonExtractInt64("{\"n\":notanumber}", "n", &out_i));
  std::string deep(2048, '{');
  deep.append(2048, '}');
  std::string out_obj;
  (void)JsonExtractObject(deep, "x", &out_obj);

  // Atomic Save/Load round-trip.
  const std::string state_path = (tmp_dir / "tray_state.json").string();
  TrayPersistedState s;
  s.minimize_to_tray = false;
  s.next_sync_due_ms = 1767000000000LL;
  s.tooltip = "UnifyCloud \"Prod\" \\ Sync";
  s.show_label = "Show";
  s.hide_label = "Hide";
  s.status_idle_line = "Idle";
  s.quit_label = "Quit";
  assert(SaveTrayState(state_path, s));

  TrayPersistedState loaded = LoadTrayState(state_path);
  assert(loaded.exists_on_disk);
  assert(loaded.minimize_to_tray == false);
  assert(loaded.next_sync_due_ms == 1767000000000LL);
  assert(loaded.tooltip.find("Prod") != std::string::npos);
  assert(loaded.quit_label == "Quit");

  // Corrupted file gracefully falls back to defaults.
  const std::string corrupt_path = (tmp_dir / "corrupt.json").string();
  {
    std::ofstream ofs(corrupt_path);
    ofs << "{bad json\x01\x02";
  }
  TrayPersistedState fallback = LoadTrayState(corrupt_path);
  assert(fallback.minimize_to_tray == true);
  std::cout << "[PASS] TrayStateStore & JSON stress tests\n";
}

void PumpMainContext(int iterations = 15) {
  GMainContext* ctx = g_main_context_default();
  for (int i = 0; i < iterations; ++i) {
    while (g_main_context_iteration(ctx, FALSE)) {}
    g_usleep(5000);
  }
}

int ConnectUnixSocket(const std::string& path) {
  int fd = socket(AF_UNIX, SOCK_STREAM, 0);
  assert(fd >= 0);
  sockaddr_un addr{};
  addr.sun_family = AF_UNIX;
  assert(path.size() < sizeof(addr.sun_path));
  std::memcpy(addr.sun_path, path.c_str(), path.size() + 1);
  assert(connect(fd, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) == 0);
  return fd;
}

void TestIpcServerSecurityAndFraming(const fs::path& tmp_dir) {
  const fs::path runtime_dir = tmp_dir / "run";
  fs::create_directories(runtime_dir);
  fs::permissions(runtime_dir, fs::perms::owner_all, fs::perm_options::replace);
  setenv("XDG_RUNTIME_DIR", runtime_dir.c_str(), 1);

  int state_count = 0;
  int quit_count = 0;
  int disconnect_count = 0;
  IpcServerCallbacks cbs;
  cbs.on_state = [&](const IpcStateUpdate& u) {
    if (u.has_tooltip && u.tooltip == "ok") ++state_count;
  };
  cbs.on_quit_all = [&]() { ++quit_count; };
  cbs.on_disconnected = [&]() { ++disconnect_count; };

  IpcServer server(cbs);
  assert(server.Start("dev.leonardobani.unifycloud.test"));

  // Check directory (0700) and socket (0600) permissions.
  struct stat dir_st{};
  const fs::path app_dir = runtime_dir / "dev.leonardobani.unifycloud.test";
  assert(lstat(app_dir.c_str(), &dir_st) == 0);
  assert(S_ISDIR(dir_st.st_mode));
  assert((dir_st.st_mode & 0777) == 0700);

  struct stat sock_st{};
  assert(lstat(server.socket_path().c_str(), &sock_st) == 0);
  assert((sock_st.st_mode & 0777) == 0600);

  // Valid state + quit_all messages.
  int c1 = ConnectUnixSocket(server.socket_path());
  const std::string msg1 = "{\"type\":\"state\",\"tooltip\":\"ok\"}\n{\"type\":\"quit_all\"}\n";
  assert(send(c1, msg1.data(), msg1.size(), 0) == static_cast<ssize_t>(msg1.size()));
  PumpMainContext(20);
  assert(state_count == 1);
  assert(quit_count == 1);

  // Oversized (>64 KiB) line must drop the client cleanly.
  std::string huge(70 * 1024, 'A');
  huge.push_back('\n');
  (void)send(c1, huge.data(), huge.size(), MSG_NOSIGNAL);
  PumpMainContext(25);
  close(c1);
  PumpMainContext(15);
  assert(!server.has_client());
  assert(disconnect_count >= 1);

  // Rapid reconnect still works after oversized line drop.
  int c2 = ConnectUnixSocket(server.socket_path());
  const std::string msg2 = "{\"type\":\"state\",\"tooltip\":\"ok\"}\n";
  assert(send(c2, msg2.data(), msg2.size(), 0) == static_cast<ssize_t>(msg2.size()));
  PumpMainContext(20);
  assert(state_count == 2);
  close(c2);
  server.Stop();

  // Symlinked runtime subdir must be refused.
  const fs::path target_dir = tmp_dir / "evil_target";
  fs::create_directories(target_dir);
  const fs::path sym_dir = runtime_dir / "dev.leonardobani.unifycloud.sym";
  fs::create_directory_symlink(target_dir, sym_dir);
  IpcServer sym_server(cbs);
  assert(!sym_server.Start("dev.leonardobani.unifycloud.sym"));

  std::cout << "[PASS] IpcServer security, permissions, symlink & framing tests\n";
}

void TestVaultFallbackCrypto() {
  OpenSslFns api = LoadOpenSsl();
  uint8_t key[32];
  for (size_t i = 0; i < sizeof(key); ++i) key[i] = static_cast<uint8_t>(i * 7 + 3);
  const std::string secret = "unifycloud-secret-rclone-token-payload";
  std::vector<uint8_t> plain(secret.begin(), secret.end());

  std::vector<uint8_t> blob = EncryptUcv1(api, plain, key);
  std::vector<uint8_t> out;
  assert(DecryptUcv1(api, blob, key, &out));
  assert(out == plain);

  // Flip magic byte -> must fail
  auto bad_magic = blob;
  bad_magic[0] ^= 0x01;
  assert(!DecryptUcv1(api, bad_magic, key, &out));

  // Flip IV byte -> must fail
  auto bad_iv = blob;
  bad_iv[6] ^= 0x40;
  assert(!DecryptUcv1(api, bad_iv, key, &out));

  // Flip tag byte -> must fail
  auto bad_tag = blob;
  bad_tag[20] ^= 0x80;
  assert(!DecryptUcv1(api, bad_tag, key, &out));

  // Flip ciphertext byte -> must fail
  auto bad_ct = blob;
  bad_ct[35] ^= 0x04;
  assert(!DecryptUcv1(api, bad_ct, key, &out));

  // Wrong key -> must fail
  uint8_t wrong_key[32];
  std::memcpy(wrong_key, key, 32);
  wrong_key[31] ^= 0xFF;
  assert(!DecryptUcv1(api, blob, wrong_key, &out));

  dlclose(api.handle);
  std::cout << "[PASS] UCV1 AES-256-GCM vault round-trip & tamper tests\n";
}

}  // namespace

int main() {
  char tmpl[] = "/tmp/uc_tray_test_XXXXXX";
  char* created = mkdtemp(tmpl);
  assert(created != nullptr);
  const fs::path tmp_dir(created);

  TestTrayStateStoreAndJson(tmp_dir);
  TestIpcServerSecurityAndFraming(tmp_dir);
  TestVaultFallbackCrypto();

  std::error_code ec;
  fs::remove_all(tmp_dir, ec);
  std::cout << "ALL C++ HARD AUDIT TESTS PASSED\n";
  return 0;
}
