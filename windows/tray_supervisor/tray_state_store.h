#ifndef UNIFYCLOUD_WINDOWS_TRAY_STATE_STORE_H_
#define UNIFYCLOUD_WINDOWS_TRAY_STATE_STORE_H_

#include <cstdint>
#include <string>

namespace unifycloud::tray {

struct TrayPersistedState {
  bool exists_on_disk = false;
  bool minimize_to_tray = true;
  int64_t next_sync_due_ms = 0;  // UTC epoch milliseconds; 0 = none scheduled
  std::string tooltip = "UnifyCloud - Cloud Storage Manager";
  std::string show_label = "Show UnifyCloud";
  std::string hide_label = "Hide to system tray";
  std::string status_idle_line = "Status: Idle (No active transfers)";
  std::string quit_label = "Quit UnifyCloud";
};

std::wstring Utf8ToWide(const std::string& utf8);
std::string WideToUtf8(const std::wstring& wide);

std::wstring ResolveTrayStatePath();
TrayPersistedState LoadTrayState(const std::wstring& path);
bool SaveTrayState(const std::wstring& path, const TrayPersistedState& state);

// Minimal exception-free JSON helpers shared with ipc_server.cpp.
std::string JsonEscape(const std::string& value);
bool JsonExtractString(const std::string& json,
                       const std::string& key,
                       std::string* out);
bool JsonExtractBool(const std::string& json,
                     const std::string& key,
                     bool* out);
bool JsonExtractInt64(const std::string& json,
                      const std::string& key,
                      int64_t* out);
bool JsonExtractObject(const std::string& json,
                       const std::string& key,
                       std::string* out);
bool JsonExtractArray(const std::string& json,
                      const std::string& key,
                      std::string* out);

}  // namespace unifycloud::tray

#endif  // UNIFYCLOUD_WINDOWS_TRAY_STATE_STORE_H_
