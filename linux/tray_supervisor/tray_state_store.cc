#include "tray_state_store.h"

#include <fcntl.h>
#include <glib.h>
#include <sys/stat.h>
#include <unistd.h>

#include <cctype>
#include <cerrno>
#include <cstdlib>
#include <cstring>
#include <sstream>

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
            if (ParseHex4(s, *pos + 2, &low) && low >= 0xDC00 && low <= 0xDFFF) {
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

// Finds the value start offset for a top-level key inside a JSON object string.
bool FindTopLevelKey(const std::string& json,
                     const std::string& key,
                     size_t* value_pos) {
  size_t pos = 0;
  SkipWhitespace(json, &pos);
  if (pos >= json.size() || json[pos] != '{') return false;
  ++pos;

  while (pos < json.size()) {
    SkipWhitespace(json, &pos);
    if (pos >= json.size()) return false;
    if (json[pos] == '}') return false;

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

bool WriteAll(int fd, const char* data, size_t len) {
  size_t written = 0;
  while (written < len) {
    ssize_t n = write(fd, data + written, len - written);
    if (n < 0) {
      if (errno == EINTR) continue;
      return false;
    }
    written += static_cast<size_t>(n);
  }
  return true;
}

}  // namespace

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
  long long val = std::strtoll(start, &end, 10);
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
  size_t start = pos;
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
  size_t start = pos;
  if (!SkipJsonValue(json, &pos)) return false;
  *out = json.substr(start, pos - start);
  return true;
}

std::string ResolveTrayStatePath() {
  const char* xdg_cache = g_getenv("XDG_CACHE_HOME");
  std::string base;
  if (xdg_cache != nullptr && xdg_cache[0] != '\0') {
    base = xdg_cache;
  } else {
    const char* user_cache = g_get_user_cache_dir();
    if (user_cache != nullptr && user_cache[0] != '\0') {
      base = user_cache;
    } else {
      base = "/tmp/unifycloud-cache-" +
             std::to_string(static_cast<long>(getuid()));
    }
  }
  return base + "/" + APPLICATION_ID + "/tray_state.json";
}

TrayPersistedState LoadTrayState(const std::string& path) {
  TrayPersistedState state;
  gchar* contents = nullptr;
  gsize length = 0;
  if (!g_file_get_contents(path.c_str(), &contents, &length, nullptr)) {
    return state;
  }
  std::string json(contents, length);
  g_free(contents);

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

bool SaveTrayState(const std::string& path, const TrayPersistedState& state) {
  g_autofree gchar* dir = g_path_get_dirname(path.c_str());
  g_autofree gchar* base_name = g_path_get_basename(path.c_str());
  if (g_mkdir_with_parents(dir, 0700) != 0) {
    return false;
  }
  const int dir_fd =
      openat(AT_FDCWD, dir, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
  if (dir_fd < 0) {
    return false;
  }
  struct stat dir_st{};
  if (fstat(dir_fd, &dir_st) != 0 || !S_ISDIR(dir_st.st_mode) ||
      dir_st.st_uid != getuid()) {
    close(dir_fd);
    return false;
  }
  (void)fchmod(dir_fd, 0700);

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

  const std::string tmp_name =
      std::string(base_name) + ".tmp." + std::to_string(static_cast<long>(getpid()));
  (void)unlinkat(dir_fd, tmp_name.c_str(), 0);
  int fd = openat(dir_fd, tmp_name.c_str(),
                  O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
  if (fd < 0) {
    close(dir_fd);
    return false;
  }
  (void)fchmod(fd, 0600);

  bool ok = WriteAll(fd, payload.data(), payload.size());
  if (ok) {
    fsync(fd);
  }
  if (close(fd) != 0) {
    ok = false;
  }
  if (!ok) {
    (void)unlinkat(dir_fd, tmp_name.c_str(), 0);
    close(dir_fd);
    return false;
  }
  if (renameat(dir_fd, tmp_name.c_str(), dir_fd, base_name) != 0) {
    (void)unlinkat(dir_fd, tmp_name.c_str(), 0);
    close(dir_fd);
    return false;
  }
  fsync(dir_fd);
  close(dir_fd);
  return true;
}

}  // namespace unifycloud::tray
