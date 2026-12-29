#include "linux_vault_fallback.h"

#include <dlfcn.h>

#include <cstdint>
#include <cstring>
#include <limits>
#include <vector>

namespace {

constexpr char kVaultFallbackChannelName[] =
    "dev.leonardobani.unifycloud/linux_vault_fallback";
constexpr uint8_t kVaultMagic[4] = {'U', 'C', 'V', '1'};
constexpr size_t kMagicLen = 4;
constexpr size_t kKeyLen = 32;
constexpr size_t kIvLen = 12;
constexpr size_t kTagLen = 16;
constexpr size_t kHeaderLen = kMagicLen + kIvLen + kTagLen;

// Verified OpenSSL constants from <openssl/evp.h>.
constexpr int kEvpCtrlGcmSetIvLen = 0x9;
constexpr int kEvpCtrlGcmGetTag = 0x10;
constexpr int kEvpCtrlGcmSetTag = 0x11;

struct EvpCipherCtx;
struct EvpCipher;
struct Engine;

struct OpenSslApi {
  void* handle = nullptr;
  bool attempted = false;
  bool loaded = false;

  EvpCipherCtx* (*EVP_CIPHER_CTX_new)() = nullptr;
  void (*EVP_CIPHER_CTX_free)(EvpCipherCtx*) = nullptr;
  const EvpCipher* (*EVP_aes_256_gcm)() = nullptr;
  int (*EVP_EncryptInit_ex)(EvpCipherCtx*,
                            const EvpCipher*,
                            Engine*,
                            const unsigned char*,
                            const unsigned char*) = nullptr;
  int (*EVP_EncryptUpdate)(EvpCipherCtx*,
                           unsigned char*,
                           int*,
                           const unsigned char*,
                           int) = nullptr;
  int (*EVP_EncryptFinal_ex)(EvpCipherCtx*, unsigned char*, int*) = nullptr;
  int (*EVP_DecryptInit_ex)(EvpCipherCtx*,
                            const EvpCipher*,
                            Engine*,
                            const unsigned char*,
                            const unsigned char*) = nullptr;
  int (*EVP_DecryptUpdate)(EvpCipherCtx*,
                           unsigned char*,
                           int*,
                           const unsigned char*,
                           int) = nullptr;
  int (*EVP_DecryptFinal_ex)(EvpCipherCtx*, unsigned char*, int*) = nullptr;
  int (*EVP_CIPHER_CTX_ctrl)(EvpCipherCtx*, int, int, void*) = nullptr;
  int (*RAND_bytes)(unsigned char*, int) = nullptr;
};

OpenSslApi g_openssl;

template <typename T>
bool LoadSym(void* handle, const char* name, T* out) {
  dlerror();
  void* sym = dlsym(handle, name);
  if (dlerror() != nullptr || sym == nullptr) {
    return false;
  }
  *out = reinterpret_cast<T>(sym);
  return true;
}

bool EnsureOpenSslLoaded() {
  if (g_openssl.loaded) return true;
  if (g_openssl.attempted) return false;
  g_openssl.attempted = true;

  const char* candidates[] = {"libcrypto.so.3", "libcrypto.so.1.1"};
  void* handle = nullptr;
  for (const char* name : candidates) {
    handle = dlopen(name, RTLD_LAZY | RTLD_LOCAL);
    if (handle != nullptr) break;
  }
  if (handle == nullptr) {
    return false;
  }

  const bool ok =
      LoadSym(handle, "EVP_CIPHER_CTX_new", &g_openssl.EVP_CIPHER_CTX_new) &&
      LoadSym(handle, "EVP_CIPHER_CTX_free", &g_openssl.EVP_CIPHER_CTX_free) &&
      LoadSym(handle, "EVP_aes_256_gcm", &g_openssl.EVP_aes_256_gcm) &&
      LoadSym(handle, "EVP_EncryptInit_ex", &g_openssl.EVP_EncryptInit_ex) &&
      LoadSym(handle, "EVP_EncryptUpdate", &g_openssl.EVP_EncryptUpdate) &&
      LoadSym(handle, "EVP_EncryptFinal_ex", &g_openssl.EVP_EncryptFinal_ex) &&
      LoadSym(handle, "EVP_DecryptInit_ex", &g_openssl.EVP_DecryptInit_ex) &&
      LoadSym(handle, "EVP_DecryptUpdate", &g_openssl.EVP_DecryptUpdate) &&
      LoadSym(handle, "EVP_DecryptFinal_ex", &g_openssl.EVP_DecryptFinal_ex) &&
      LoadSym(handle, "EVP_CIPHER_CTX_ctrl", &g_openssl.EVP_CIPHER_CTX_ctrl) &&
      LoadSym(handle, "RAND_bytes", &g_openssl.RAND_bytes);

  if (!ok) {
    dlclose(handle);
    return false;
  }

  g_openssl.handle = handle;
  g_openssl.loaded = true;
  return true;
}

struct CtxGuard {
  EvpCipherCtx* ctx = nullptr;
  explicit CtxGuard(EvpCipherCtx* c) : ctx(c) {}
  ~CtxGuard() {
    if (ctx != nullptr && g_openssl.EVP_CIPHER_CTX_free != nullptr) {
      g_openssl.EVP_CIPHER_CTX_free(ctx);
    }
  }
};

void SecureZeroMemory(void* ptr, size_t len) {
  if (ptr == nullptr || len == 0) return;
  volatile unsigned char* p = static_cast<volatile unsigned char*>(ptr);
  while (len-- > 0) {
    *p++ = 0;
  }
}

struct VectorWiper {
  std::vector<uint8_t>& buf;
  explicit VectorWiper(std::vector<uint8_t>& b) : buf(b) {}
  ~VectorWiper() { SecureZeroMemory(buf.data(), buf.size()); }
};

void RespondError(FlMethodCall* call, const char* code, const char* message) {
  g_autoptr(FlMethodResponse) response =
      FL_METHOD_RESPONSE(fl_method_error_response_new(code, message, nullptr));
  fl_method_call_respond(call, response, nullptr);
}

void RespondSuccess(FlMethodCall* call, FlValue* result) {
  g_autoptr(FlMethodResponse) response =
      FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  fl_method_call_respond(call, response, nullptr);
}

void HandleEncrypt(FlMethodCall* call, FlValue* args) {
  if (!EnsureOpenSslLoaded()) {
    RespondError(call, "CryptoUnavailable",
                 "OpenSSL libcrypto could not be loaded");
    return;
  }
  if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_MAP) {
    RespondError(call, "BadArgs", "Expected argument map");
    return;
  }

  FlValue* plaintext_val = fl_value_lookup_string(args, "plaintext");
  FlValue* key_val = fl_value_lookup_string(args, "key");
  if (plaintext_val == nullptr ||
      fl_value_get_type(plaintext_val) != FL_VALUE_TYPE_UINT8_LIST ||
      key_val == nullptr ||
      fl_value_get_type(key_val) != FL_VALUE_TYPE_UINT8_LIST) {
    RespondError(call, "BadArgs", "Expected uint8_list plaintext and key");
    return;
  }

  const size_t key_len = fl_value_get_length(key_val);
  const size_t plain_len = fl_value_get_length(plaintext_val);
  if (key_len != kKeyLen) {
    RespondError(call, "BadKey", "Expected 32-byte encryption key");
    return;
  }
  if (plain_len > static_cast<size_t>(std::numeric_limits<int>::max())) {
    RespondError(call, "BadArgs", "Plaintext exceeds maximum supported size");
    return;
  }

  const uint8_t* key = fl_value_get_uint8_list(key_val);
  const uint8_t* plaintext = fl_value_get_uint8_list(plaintext_val);

  uint8_t iv[kIvLen];
  if (g_openssl.RAND_bytes(iv, static_cast<int>(kIvLen)) != 1) {
    RespondError(call, "EncryptFailed", "RAND_bytes failed");
    return;
  }

  CtxGuard guard(g_openssl.EVP_CIPHER_CTX_new());
  if (guard.ctx == nullptr) {
    RespondError(call, "EncryptFailed", "EVP_CIPHER_CTX_new failed");
    return;
  }

  if (g_openssl.EVP_EncryptInit_ex(guard.ctx, g_openssl.EVP_aes_256_gcm(),
                                   nullptr, nullptr, nullptr) != 1 ||
      g_openssl.EVP_CIPHER_CTX_ctrl(guard.ctx, kEvpCtrlGcmSetIvLen,
                                    static_cast<int>(kIvLen), nullptr) != 1 ||
      g_openssl.EVP_EncryptInit_ex(guard.ctx, nullptr, nullptr, key, iv) != 1) {
    RespondError(call, "EncryptFailed", "EVP_EncryptInit_ex failed");
    return;
  }

  std::vector<uint8_t> out(kHeaderLen + plain_len + 16);
  std::memcpy(out.data(), kVaultMagic, kMagicLen);
  std::memcpy(out.data() + kMagicLen, iv, kIvLen);

  int out_len = 0;
  size_t cipher_len = 0;
  if (plain_len > 0) {
    if (g_openssl.EVP_EncryptUpdate(guard.ctx, out.data() + kHeaderLen,
                                    &out_len, plaintext,
                                    static_cast<int>(plain_len)) != 1) {
      RespondError(call, "EncryptFailed", "EVP_EncryptUpdate failed");
      return;
    }
    cipher_len += static_cast<size_t>(out_len);
  }

  int final_len = 0;
  if (g_openssl.EVP_EncryptFinal_ex(
          guard.ctx, out.data() + kHeaderLen + cipher_len, &final_len) != 1) {
    RespondError(call, "EncryptFailed", "EVP_EncryptFinal_ex failed");
    return;
  }
  cipher_len += static_cast<size_t>(final_len);

  uint8_t tag[kTagLen];
  if (g_openssl.EVP_CIPHER_CTX_ctrl(guard.ctx, kEvpCtrlGcmGetTag,
                                    static_cast<int>(kTagLen), tag) != 1) {
    RespondError(call, "EncryptFailed", "Failed to read GCM tag");
    return;
  }
  std::memcpy(out.data() + kMagicLen + kIvLen, tag, kTagLen);
  out.resize(kHeaderLen + cipher_len);

  g_autoptr(FlValue) result = fl_value_new_uint8_list(out.data(), out.size());
  RespondSuccess(call, result);
}

void HandleDecrypt(FlMethodCall* call, FlValue* args) {
  if (!EnsureOpenSslLoaded()) {
    RespondError(call, "CryptoUnavailable",
                 "OpenSSL libcrypto could not be loaded");
    return;
  }
  if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_MAP) {
    RespondError(call, "BadArgs", "Expected argument map");
    return;
  }

  FlValue* blob_val = fl_value_lookup_string(args, "blob");
  FlValue* key_val = fl_value_lookup_string(args, "key");
  if (blob_val == nullptr ||
      fl_value_get_type(blob_val) != FL_VALUE_TYPE_UINT8_LIST ||
      key_val == nullptr ||
      fl_value_get_type(key_val) != FL_VALUE_TYPE_UINT8_LIST) {
    RespondError(call, "BadArgs", "Expected uint8_list blob and key");
    return;
  }

  const size_t key_len = fl_value_get_length(key_val);
  const size_t blob_len = fl_value_get_length(blob_val);
  if (key_len != kKeyLen) {
    RespondError(call, "BadKey", "Expected 32-byte encryption key");
    return;
  }
  if (blob_len < kHeaderLen) {
    RespondError(call, "DecryptFailed", "Vault blob too short");
    return;
  }

  const uint8_t* blob = fl_value_get_uint8_list(blob_val);
  const uint8_t* key = fl_value_get_uint8_list(key_val);
  if (std::memcmp(blob, kVaultMagic, kMagicLen) != 0) {
    RespondError(call, "DecryptFailed", "Invalid vault header magic");
    return;
  }

  const uint8_t* iv = blob + kMagicLen;
  uint8_t tag[kTagLen];
  std::memcpy(tag, blob + kMagicLen + kIvLen, kTagLen);
  const uint8_t* ciphertext = blob + kHeaderLen;
  const size_t cipher_len = blob_len - kHeaderLen;
  if (cipher_len > static_cast<size_t>(std::numeric_limits<int>::max())) {
    RespondError(call, "DecryptFailed", "Ciphertext exceeds maximum size");
    return;
  }

  CtxGuard guard(g_openssl.EVP_CIPHER_CTX_new());
  if (guard.ctx == nullptr) {
    RespondError(call, "DecryptFailed", "EVP_CIPHER_CTX_new failed");
    return;
  }

  if (g_openssl.EVP_DecryptInit_ex(guard.ctx, g_openssl.EVP_aes_256_gcm(),
                                   nullptr, nullptr, nullptr) != 1 ||
      g_openssl.EVP_CIPHER_CTX_ctrl(guard.ctx, kEvpCtrlGcmSetIvLen,
                                    static_cast<int>(kIvLen), nullptr) != 1 ||
      g_openssl.EVP_DecryptInit_ex(guard.ctx, nullptr, nullptr, key, iv) != 1) {
    RespondError(call, "DecryptFailed", "EVP_DecryptInit_ex failed");
    return;
  }

  std::vector<uint8_t> plain(cipher_len + 16);
  VectorWiper plain_wiper(plain);
  int out_len = 0;
  size_t plain_len = 0;
  if (cipher_len > 0) {
    if (g_openssl.EVP_DecryptUpdate(guard.ctx, plain.data(), &out_len,
                                    ciphertext,
                                    static_cast<int>(cipher_len)) != 1) {
      RespondError(call, "DecryptFailed", "EVP_DecryptUpdate failed");
      return;
    }
    plain_len += static_cast<size_t>(out_len);
  }

  if (g_openssl.EVP_CIPHER_CTX_ctrl(guard.ctx, kEvpCtrlGcmSetTag,
                                    static_cast<int>(kTagLen), tag) != 1) {
    RespondError(call, "DecryptFailed", "Failed to set GCM tag");
    return;
  }

  int final_len = 0;
  if (g_openssl.EVP_DecryptFinal_ex(guard.ctx, plain.data() + plain_len,
                                    &final_len) != 1) {
    RespondError(call, "DecryptFailed", "GCM authentication failed");
    return;
  }
  plain_len += static_cast<size_t>(final_len);

  g_autoptr(FlValue) result = fl_value_new_uint8_list(plain.data(), plain_len);
  RespondSuccess(call, result);
}

}  // namespace

struct _LinuxVaultFallbackBridge {
  FlMethodChannel* channel = nullptr;
};

static void HandleVaultMethodCall(FlMethodChannel*,
                                  FlMethodCall* method_call,
                                  gpointer) {
  const gchar* method = fl_method_call_get_name(method_call);
  FlValue* args = fl_method_call_get_args(method_call);

  if (g_strcmp0(method, "encrypt") == 0) {
    HandleEncrypt(method_call, args);
    return;
  }
  if (g_strcmp0(method, "decrypt") == 0) {
    HandleDecrypt(method_call, args);
    return;
  }
  g_autoptr(FlMethodResponse) response =
      FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  fl_method_call_respond(method_call, response, nullptr);
}

LinuxVaultFallbackBridge* linux_vault_fallback_register(FlEngine* engine) {
  if (engine == nullptr) return nullptr;

  auto* bridge = new LinuxVaultFallbackBridge();
  FlBinaryMessenger* messenger = fl_engine_get_binary_messenger(engine);
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  bridge->channel = fl_method_channel_new(messenger, kVaultFallbackChannelName,
                                          FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      bridge->channel, HandleVaultMethodCall, bridge, nullptr);
  return bridge;
}

void linux_vault_fallback_dispose(LinuxVaultFallbackBridge* bridge) {
  if (bridge == nullptr) return;
  if (bridge->channel != nullptr) {
    fl_method_channel_set_method_call_handler(bridge->channel, nullptr, nullptr,
                                              nullptr);
    g_clear_object(&bridge->channel);
  }
  delete bridge;
}
