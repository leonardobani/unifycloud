#include "tray_state_store.h"

#include <windows.h>

#include <cctype>
#include <cerrno>
#include <cstdlib>
#include <sstream>
#include <vector>

namespace unifycloud::tray {

namespace {

void SkipWhitespace(const std::string& s, size_t* pos) {
  while (*pos < s.size() &&
         std::isspace(static_cast<unsigned char>(s[*pos]))) {
    ++(*pos);
  }
}

void AppendUtf8(std::string* out, uint32_t cp) {
  if (cp <= 0x7F) {
    out->push_back(static_cast<char>(cp));
  } else if (cp <= 0x7FF) {
    out->push_back(static_cast<char>(0xC0 | ((cp >> 6) & 0x1F)));
    out->push_back(static_cast<char>(0x80 | (cp & 0x3F)));
  } else if (cp <= 0xFFFF) {
    out->push_back(static_cast<char>(0xE0 | ((cp >> 12) & 0x0F)));
    out->push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
    out->push_back(static_cast<char>(0x80 | (cp & 0x3F)));
  } else if (cp <= 0x10FFFF) {
    out->push_back(static_cast<char>(0xF0 | ((cp >> 18) & 0x07)));
    out->push_back(static_cast<char>(0x80 | ((cp >> 12) & 0x3F)));
    out->push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
    out->push_back(static_cast<char>(0x80 | (cp & 0x3F)));
  }
}

bool ParseHex4(const std::string& s, size_t pos, uint32_t* out) {
  if (pos + 4 > s.size()) return false;
  uint32_t val = 0;
  for (size_t i = 0; i < 4; ++i) {
    char c = s[pos + i];
    val <<= 4;
    if (c >= '0' && c <= '9') {
      val |= static_cast<uint32_t>(c - '0');
    } else if (c >= 'a' && c <= 'f') {
      val |= static_cast<uint32_t>(10 + (c - 'a'));
    } else if (c >= 'A' && c <= 'F') {
      val |= static_cast<uint32_t>(10 + (c - 'A'));
    } else {
      return false;
    }
  }
  *out = val;
  return true;
}

bool ParseJsonStringAt(const std::string& s, size_t* pos, std::string* out) {
  if (*pos >= s.size() || s[*pos] != '"') return false;
  ++(*pos);
  std::string result;
  while (*pos < s.size()) {
    char c = s[(*pos)++];
    if (c == '"') {
      *out = std::move(result);
      return true;
    }
    if (c == '\\') {
      if (*pos >= s.size()) return false;
      char esc = s[(*pos)++];
      switch (esc) {
        case '"':
          result.push_back('"');
          break;
        case '\\':
          result.push_back('\\');
          break;
        case '/':
          result.push_back('/');
          break;
        case 'b':
          result.push_back('\b');
          break;
        case 'f':
          result.push_back('\f');
          break;
        case 'n':
          result.push_back('\n');
          break;
        case 'r':
          result.push_back('\r');
          break;
        case 't':
          result.push_back('\t');
          break;
        case 'u': {
          uint32_t cp = 0;
          if (!ParseHex4(s, *pos, &cp)) return false;
          *pos += 4;
          if (cp >= 0xD800 && cp <= 0xDBFF && *pos + 6 <= s.size() &&
              s[*pos] == '\\' && s[*pos + 1] == 'u') {
            uint32_t low = 0;
            if (ParseHex4(s, *pos + 2, &low) && low >= 0xDC00 &&
                low <= 0xDFFF) {
              *pos += 6;
              cp = 0x10000 + (((cp - 0xD800) << 10) | (low - 0xDC00));
            }
          }
          AppendUtf8(&result, cp);
          break;
        }
        default:
          return false;
      }
    } else {
      result.push_back(c);
    }
  }
  return false;
}

bool SkipJsonValue(const std::string& s, size_t* pos) {
  SkipWhitespace(s, pos);
  if (*pos >= s.size()) return false;
  char c = s[*pos];
  if (c == '"') {
    std::string ignored;
    return ParseJsonStringAt(s, pos, &ignored);
  }
  if (c == '{' || c == '[') {
    char close = (c == '{') ? '}' : ']';
    ++(*pos);
    int depth = 1;
    while (*pos < s.size() && depth > 0) {
      char ch = s[*pos];
      if (ch == '"') {
        std::string ignored;
        if (!ParseJsonStringAt(s, pos, &ignored)) return false;
        continue;
      }
      if (ch == c) {
        ++depth;
      } else if (ch == close) {
        --depth;
      }
      ++(*pos);
    }
    return depth == 0;
  }
  while (*pos < s.size()) {
    char ch = s[*pos];
    if (ch == ',' || ch == '}' || ch == ']' ||
        std::isspace(static_cast<unsigned char>(ch))) {
      break;
    }
    ++(*pos);
  }
  return true;
}

bool FindTopLevelKey(const std::string& json,
                     const std::string& key,
                     size_t* value_pos) {
  size_t pos = 0;
  SkipWhitespace(json, &pos);
  if (pos >= json.size() || json[pos] != '{') return false;
  ++pos;

  while (pos < json.size()) {
    SkipWhitespace(json, &pos);
    if (pos >= json.size() || json[pos] == '}') return false;

    std::string cur_key;
    if (!ParseJsonStringAt(json, &pos, &cur_key)) return false;
    SkipWhitespace(json, &pos);
    if (pos >= json.size() || json[pos] != ':') return false;
    ++pos;
    SkipWhitespace(json, &pos);

    if (cur_key == key) {
      *value_pos = pos;
      return true;
    }
    if (!SkipJsonValue(json, &pos)) return false;
    SkipWhitespace(json, &pos);
    if (pos < json.size() && json[pos] == ',') {
      ++pos;
    }
  }
  return false;
}

std::wstring GetEnvVarW(const wchar_t* name) {
  DWORD needed = ::GetEnvironmentVariableW(name, nullptr, 0);
  if (needed == 0) return L"";
  std::wstring buf(needed, L'\0');
  DWORD copied = ::GetEnvironmentVariableW(name, buf.data(), needed);
  if (copied == 0 || copied >= needed) return L"";
  buf.resize(copied);
  return buf;
}

void EnsureDirRecursiveW(const std::wstring& dir) {
  if (dir.empty()) return;
  DWORD attrs = ::GetFileAttributesW(dir.c_str());
  if (attrs != INVALID_FILE_ATTRIBUTES &&
      (attrs & FILE_ATTRIBUTE_DIRECTORY) != 0) {
    return;
  }
  const size_t slash = dir.find_last_of(L"\\/");
  if (slash != std::wstring::npos && slash > 2) {
    EnsureDirRecursiveW(dir.substr(0, slash));
  }
  ::CreateDirectoryW(dir.c_str(), nullptr);
}

}  // namespace

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return L"";
  const int needed = ::MultiByteToWideChar(
      CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
  if (needed <= 0) return L"";
  std::wstring out(static_cast<size_t>(needed), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()),
                        out.data(), needed);
  return out;
}

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return "";
  const int needed = ::WideCharToMultiByte(
      CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()), nullptr, 0,
      nullptr, nullptr);
  if (needed <= 0) return "";
  std::string out(static_cast<size_t>(needed), '\0');
  ::WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()),
                        out.data(), needed, nullptr, nullptr);
  return out;
}

std::string JsonEscape(const std::string& value) {
  static constexpr char kHex[] = "0123456789abcdef";
  std::string out;
  out.reserve(value.size() + 2);
  for (unsigned char c : value) {
    switch (c) {
      case '"':
        out += "\\\"";
        break;
      case '\\':
        out += "\\\\";
        break;
      case '\b':
        out += "\\b";
        break;
      case '\f':
        out += "\\f";
        break;
      case '\n':
        out += "\\n";
        break;
      case '\r':
        out += "\\r";
        break;
      case '\t':
        out += "\\t";
        break;
      default:
        if (c < 0x20) {
          out += "\\u00";
          out.push_back(kHex[(c >> 4) & 0x0F]);
          out.push_back(kHex[c & 0x0F]);
        } else {
          out.push_back(static_cast<char>(c));
        }
        break;
    }
  }
  return out;
}

bool JsonExtractString(const std::string& json,
                       const std::string& key,
                       std::string* out) {
  size_t pos = 0;
  if (!FindTopLevelKey(json, key, &pos)) return false;
  return ParseJsonStringAt(json, &pos, out);
}

bool JsonExtractBool(const std::string& json,
                     const std::string& key,
                     bool* out) {
  size_t pos = 0;
  if (!FindTopLevelKey(json, key, &pos)) return false;
  if (json.compare(pos, 4, "true") == 0) {
    *out = true;
    return true;
  }
  if (json.compare(pos, 5, "false") == 0) {
    *out = false;
    return true;
  }
  return false;
}

bool JsonExtractInt64(const std::string& json,
                      const std::string& key,
                      int64_t* out) {
  size_t pos = 0;
  if (!FindTopLevelKey(json, key, &pos)) return false;
  if (pos >= json.size() ||
      (!std::isdigit(static_cast<unsigned char>(json[pos])) &&
       json[pos] != '-')) {
    return false;
  }
  const char* start = json.c_str() + pos;
  char* end = nullptr;
  errno = 0;
  const long long val = std::strtoll(start, &end, 10);
  if (errno != 0 || end == start) return false;
  *out = static_cast<int64_t>(val);
  return true;
}

bool JsonExtractObject(const std::string& json,
                       const std::string& key,
                       std::string* out) {
  size_t pos = 0;
  if (!FindTopLevelKey(json, key, &pos)) return false;
  if (pos >= json.size() || json[pos] != '{') return false;
  const size_t start = pos;
  if (!SkipJsonValue(json, &pos)) return false;
  *out = json.substr(start, pos - start);
  return true;
}

bool JsonExtractArray(const std::string& json,
                      const std::string& key,
                      std::string* out) {
  size_t pos = 0;
  if (!FindTopLevelKey(json, key, &pos)) return false;
  if (pos >= json.size() || json[pos] != '[') return false;
  const size_t start = pos;
  if (!SkipJsonValue(json, &pos)) return false;
  *out = json.substr(start, pos - start);
  return true;
}

std::wstring ResolveTrayStatePath() {
  std::wstring base = GetEnvVarW(L"LOCALAPPDATA");
  if (base.empty()) {
    base = GetEnvVarW(L"APPDATA");
  }
  if (base.empty()) {
    base = L".";
  }
  return base + L"\\" + APPLICATION_ID_W + L"\\tray_state.json";
}

TrayPersistedState LoadTrayState(const std::wstring& path) {
  TrayPersistedState state;
  HANDLE h = ::CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr,
                           OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (h == INVALID_HANDLE_VALUE) {
    return state;
  }

  LARGE_INTEGER file_size{};
  if (!::GetFileSizeEx(h, &file_size) || file_size.QuadPart <= 0 ||
      file_size.QuadPart > 1024 * 1024) {
    ::CloseHandle(h);
    return state;
  }

  std::string json(static_cast<size_t>(file_size.QuadPart), '\0');
  DWORD read_bytes = 0;
  const BOOL ok = ::ReadFile(h, json.data(), static_cast<DWORD>(json.size()),
                             &read_bytes, nullptr);
  ::CloseHandle(h);
  if (!ok) {
    return state;
  }
  json.resize(static_cast<size_t>(read_bytes));

  state.exists_on_disk = true;
  bool minimize = state.minimize_to_tray;
  if (JsonExtractBool(json, "minimize_to_tray", &minimize)) {
    state.minimize_to_tray = minimize;
  }
  int64_t next_due = 0;
  if (JsonExtractInt64(json, "next_sync_due_ms", &next_due) && next_due >= 0) {
    state.next_sync_due_ms = next_due;
  }
  std::string s;
  if (JsonExtractString(json, "tooltip", &s) && !s.empty()) {
    state.tooltip = s;
  }
  if (JsonExtractString(json, "show_label", &s) && !s.empty()) {
    state.show_label = s;
  }
  if (JsonExtractString(json, "hide_label", &s) && !s.empty()) {
    state.hide_label = s;
  }
  if (JsonExtractString(json, "status_idle_line", &s) && !s.empty()) {
    state.status_idle_line = s;
  }
  if (JsonExtractString(json, "quit_label", &s) && !s.empty()) {
    state.quit_label = s;
  }
  return state;
}

bool SaveTrayState(const std::wstring& path, const TrayPersistedState& state) {
  const size_t slash = path.find_last_of(L"\\/");
  if (slash != std::wstring::npos) {
    EnsureDirRecursiveW(path.substr(0, slash));
  }

  std::ostringstream oss;
  oss << "{"
      << "\"minimize_to_tray\":" << (state.minimize_to_tray ? "true" : "false")
      << ",\"next_sync_due_ms\":" << state.next_sync_due_ms
      << ",\"tooltip\":\"" << JsonEscape(state.tooltip) << "\""
      << ",\"show_label\":\"" << JsonEscape(state.show_label) << "\""
      << ",\"hide_label\":\"" << JsonEscape(state.hide_label) << "\""
      << ",\"status_idle_line\":\"" << JsonEscape(state.status_idle_line) << "\""
      << ",\"quit_label\":\"" << JsonEscape(state.quit_label) << "\""
      << "}\n";
  const std::string payload = oss.str();

  const std::wstring tmp_path =
      path + L".tmp." + std::to_wstring(::GetCurrentProcessId());
  HANDLE h = ::CreateFileW(tmp_path.c_str(), GENERIC_WRITE, 0, nullptr,
                           CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (h == INVALID_HANDLE_VALUE) {
    return false;
  }

  DWORD written = 0;
  const BOOL wrote =
      ::WriteFile(h, payload.data(), static_cast<DWORD>(payload.size()),
                  &written, nullptr);
  const bool ok = wrote != FALSE &&
                  written == static_cast<DWORD>(payload.size()) &&
                  ::FlushFileBuffers(h) != FALSE;
  ::CloseHandle(h);
  if (!ok) {
    ::DeleteFileW(tmp_path.c_str());
    return false;
  }
  if (!::MoveFileExW(tmp_path.c_str(), path.c_str(),
                     MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) {
    ::DeleteFileW(tmp_path.c_str());
    return false;
  }
  return true;
}

}  // namespace unifycloud::tray
