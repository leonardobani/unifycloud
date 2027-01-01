#include <fcntl.h>
#include <gio/gio.h>
#include <glib-unix.h>
#include <glib.h>
#include <sys/stat.h>
#include <unistd.h>

extern char** environ;

#include <cerrno>
#include <csignal>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <string>
#include <vector>

#include "ipc_server.h"
#include "sni_tray.h"
#include "tray_state_store.h"

namespace {

using unifycloud::tray::IpcServer;
using unifycloud::tray::IpcStateUpdate;
using unifycloud::tray::LoadTrayState;
using unifycloud::tray::ResolveTrayStatePath;
using unifycloud::tray::SaveTrayState;
using unifycloud::tray::SniTray;
using unifycloud::tray::TrayMenuItem;
using unifycloud::tray::TrayPersistedState;

constexpr int64_t kBootSyncGraceMs = 10 * 1000;
constexpr guint kSyncTimerIntervalSec = 15;
constexpr guint kQuitFallbackTimeoutSec = 5;

std::string ResolveSelfExe() {
  g_autofree gchar* exe = g_file_read_link("/proc/self/exe", nullptr);
  if (exe) {
    std::string out(exe);
    const std::string deleted = " (deleted)";
    if (out.size() >= deleted.size() &&
        out.compare(out.size() - deleted.size(), deleted.size(), deleted) ==
            0) {
      out.resize(out.size() - deleted.size());
    }
    return out;
  }
  return "";
}

std::string DirnameOf(const std::string& path) {
  g_autofree gchar* dir = g_path_get_dirname(path.c_str());
  return dir ? std::string(dir) : ".";
}

bool HasFlag(int argc, char* const* argv, const char* flag) {
  for (int i = 1; i < argc; ++i) {
    if (argv[i] && g_strcmp0(argv[i], flag) == 0) return true;
  }
  return false;
}

bool HasFlagInStrv(char* const* args, const char* flag) {
  if (!args) return false;
  for (int i = 0; args[i] != nullptr; ++i) {
    if (g_strcmp0(args[i], flag) == 0) return true;
  }
  return false;
}

bool HasStartHiddenFlag(char* const* args) {
  return HasFlagInStrv(args, "--background") ||
         HasFlagInStrv(args, "--minimized");
}

const char* FindFirstHttpUrl(char* const* args) {
  if (!args) return nullptr;
  for (int i = 0; args[i] != nullptr; ++i) {
    if (g_ascii_strncasecmp(args[i], "https://", 8) == 0 ||
        g_ascii_strncasecmp(args[i], "http://", 7) == 0) {
      return args[i];
    }
  }
  return nullptr;
}

bool ShouldPassthroughToUi(int argc, char* const* argv) {
  if (HasFlag(argc, argv, "--direct-ui")) return true;
  for (int i = 1; i < argc; ++i) {
    if (!argv[i]) continue;
    if (g_str_has_prefix(argv[i], "--observatory-port") ||
        g_str_has_prefix(argv[i], "--enable-vm-service") ||
        g_str_has_prefix(argv[i], "--vm-service-port")) {
      return true;
    }
  }
  if (g_getenv("FLUTTER_ENGINE_SWITCHES") != nullptr) return true;
#ifndef NDEBUG
  if (!HasFlag(argc, argv, "--tray-supervisor")) return true;
#endif
  return false;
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

struct SupervisorApp {
  GApplication* gapp = nullptr;
  bool hold_active = false;
  std::string self_exe;
  std::string bundle_dir;
  std::string ui_exe;
  std::string icon_path;
  std::string state_path;
  TrayPersistedState state;

  std::unique_ptr<SniTray> tray;
  std::unique_ptr<IpcServer> ipc;

  bool initialized = false;
  bool initial_start_hidden = false;
  bool quitting_supervisor = false;
  bool expected_hibernate = false;
  bool expected_quit_all = false;
  bool sync_once_active = false;
  bool bootstrap_sync_attempted = false;
  int64_t started_at_ms = 0;
  int64_t next_sync_retry_after_ms = 0;
  int64_t sync_launch_due_snapshot_ms = 0;
  int sync_backoff_level = 0;

  GPid child_pid = 0;
  guint child_watch_id = 0;
  guint sync_timer_id = 0;
  guint quit_fallback_timer_id = 0;
  guint sigterm_id = 0;
  guint sigint_id = 0;

  std::string pending_url;

  void EnsureInitialized() {
    if (initialized) return;
    initialized = true;
    started_at_ms = g_get_real_time() / 1000;
    state_path = ResolveTrayStatePath();
    state = LoadTrayState(state_path);

    if (!hold_active && gapp) {
      g_application_hold(gapp);
      hold_active = true;
    }

    ipc = std::make_unique<IpcServer>(unifycloud::tray::IpcServerCallbacks{
        [this](const IpcStateUpdate& update) { HandleIpcState(update); },
        [this]() { expected_hibernate = true; },
        [this]() {
          expected_quit_all = true;
          quitting_supervisor = true;
        },
        []() {
          // Wait for child watch to finalize cleanup; reset menu if still idle.
        },
    });
    if (!ipc->Start(APPLICATION_ID)) {
      g_warning("[TraySupervisor] IPC socket startup failed");
    }

    tray = std::make_unique<SniTray>(
        APPLICATION_ID, "UnifyCloud", icon_path,
        unifycloud::tray::SniTrayCallbacks{
            [this]() { ShowOrSpawnUi(""); },
            [this](const std::string& key) { HandleMenuClick(key); },
        });
    tray->Initialize();
    tray->SetTooltip(state.tooltip);
    tray->SetMenu(BuildIdleMenu(state));

    sync_timer_id = g_timeout_add_seconds(kSyncTimerIntervalSec,
                                          OnSyncScheduleTick, this);
    sigterm_id = g_unix_signal_add(SIGTERM, OnUnixSignal, this);
    sigint_id = g_unix_signal_add(SIGINT, OnUnixSignal, this);
  }

  void HandleIpcState(const IpcStateUpdate& update) {
    bool should_persist = false;

    if (update.has_tooltip && tray) {
      tray->SetTooltip(update.tooltip);
    }
    if (update.has_menu && tray) {
      tray->SetMenu(update.menu);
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
    if (update.has_window_visible && update.window_visible) {
      sync_once_active = false;
      sync_backoff_level = 0;
      next_sync_retry_after_ms = 0;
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
      if (child_pid != 0 && ipc && ipc->has_client()) {
        ipc->SendHide();
      }
    } else if (key == "exit_app") {
      BeginQuit();
    }
  }

  void ShowOrSpawnUi(const std::string& url) {
    if (quitting_supervisor) return;
    sync_backoff_level = 0;
    next_sync_retry_after_ms = 0;

    if (child_pid != 0) {
      sync_once_active = false;
      if (ipc && ipc->has_client()) {
        if (!url.empty()) {
          ipc->SendOpenUrl(url);
        } else {
          ipc->SendShow();
        }
      } else if (!url.empty()) {
        pending_url = url;
      }
      return;
    }

    SpawnUi(false, url);
  }

  bool SpawnUi(bool sync_once, const std::string& url) {
    if (child_pid != 0 || quitting_supervisor) return false;

    std::vector<std::string> argv_storage;
    argv_storage.push_back(ui_exe);
    if (ipc && !ipc->socket_path().empty()) {
      argv_storage.push_back("--ipc-socket");
      argv_storage.push_back(ipc->socket_path());
    }
    if (sync_once) {
      argv_storage.push_back("--background");
      argv_storage.push_back("--sync-once");
    } else if (!url.empty()) {
      argv_storage.push_back(url);
    }

    std::vector<char*> argv_ptrs;
    argv_ptrs.reserve(argv_storage.size() + 1);
    for (auto& s : argv_storage) {
      argv_ptrs.push_back(const_cast<char*>(s.c_str()));
    }
    argv_ptrs.push_back(nullptr);

    gchar** envp = g_get_environ();
    if (!self_exe.empty()) {
      envp = g_environ_setenv(envp, "UNIFYCLOUD_SUPERVISOR_BIN",
                              self_exe.c_str(), TRUE);
    }

    expected_hibernate = false;
    expected_quit_all = false;
    sync_once_active = sync_once;
    sync_launch_due_snapshot_ms = state.next_sync_due_ms;

    GPid pid = 0;
    g_autoptr(GError) error = nullptr;
    const gboolean ok = g_spawn_async(
        bundle_dir.c_str(), argv_ptrs.data(), envp, G_SPAWN_DO_NOT_REAP_CHILD,
        nullptr, nullptr, &pid, &error);
    g_strfreev(envp);

    if (!ok) {
      g_warning("[TraySupervisor] Failed to launch %s: %s", ui_exe.c_str(),
                error ? error->message : "unknown");
      sync_once_active = false;
      return false;
    }

    child_pid = pid;
    child_watch_id = g_child_watch_add(child_pid, OnChildExited, this);
    return true;
  }

  static void OnChildExited(GPid pid, gint, gpointer user_data) {
    auto* self = static_cast<SupervisorApp*>(user_data);
    g_spawn_close_pid(pid);
    if (!self) return;

    if (self->ipc) {
      self->ipc->DrainPending();
    }

    self->child_watch_id = 0;
    self->child_pid = 0;
    if (self->quit_fallback_timer_id != 0) {
      g_source_remove(self->quit_fallback_timer_id);
      self->quit_fallback_timer_id = 0;
    }

    if (self->quitting_supervisor || self->expected_quit_all) {
      self->FinishShutdown();
      return;
    }

    const bool was_sync_once = self->sync_once_active;
    self->sync_once_active = false;

    const int64_t now_ms = g_get_real_time() / 1000;
    if (was_sync_once && self->state.next_sync_due_ms > 0 &&
        self->state.next_sync_due_ms <= now_ms &&
        self->state.next_sync_due_ms == self->sync_launch_due_snapshot_ms) {
      self->sync_backoff_level =
          self->sync_backoff_level < 3 ? self->sync_backoff_level + 1 : 3;
      self->next_sync_retry_after_ms =
          now_ms + SyncBackoffMs(self->sync_backoff_level);
    }

    if (self->tray) {
      self->tray->SetTooltip(self->state.tooltip);
      self->tray->SetMenu(BuildIdleMenu(self->state));
    }

    if (!self->pending_url.empty()) {
      std::string url = std::move(self->pending_url);
      self->pending_url.clear();
      self->SpawnUi(false, url);
    }
  }

  static gboolean OnSyncScheduleTick(gpointer user_data) {
    auto* self = static_cast<SupervisorApp*>(user_data);
    if (!self || self->quitting_supervisor || self->child_pid != 0) {
      return G_SOURCE_CONTINUE;
    }

    const int64_t now_ms = g_get_real_time() / 1000;
    if (now_ms - self->started_at_ms < kBootSyncGraceMs) {
      return G_SOURCE_CONTINUE;
    }

    // First run after upgrading from the single-process build: run once silently
    // so existing sync rules, locale, and next_sync_due_ms are persisted.
    if (!self->state.exists_on_disk && !self->bootstrap_sync_attempted) {
      self->bootstrap_sync_attempted = true;
      self->SpawnUi(true, "");
      return G_SOURCE_CONTINUE;
    }

    if (self->state.next_sync_due_ms > 0 &&
        now_ms >= self->state.next_sync_due_ms &&
        now_ms >= self->next_sync_retry_after_ms) {
      self->SpawnUi(true, "");
    }
    return G_SOURCE_CONTINUE;
  }

  void BeginQuit() {
    if (quitting_supervisor) return;
    quitting_supervisor = true;

    if (sync_timer_id != 0) {
      g_source_remove(sync_timer_id);
      sync_timer_id = 0;
    }

    if (child_pid != 0) {
      if (ipc && ipc->has_client()) {
        ipc->SendQuit();
      } else {
        kill(child_pid, SIGTERM);
      }
      if (quit_fallback_timer_id == 0) {
        quit_fallback_timer_id = g_timeout_add_seconds(
            kQuitFallbackTimeoutSec, OnQuitFallbackTimeout, this);
      }
      return;
    }

    FinishShutdown();
  }

  static gboolean OnQuitFallbackTimeout(gpointer user_data) {
    auto* self = static_cast<SupervisorApp*>(user_data);
    if (!self) return G_SOURCE_REMOVE;
    self->quit_fallback_timer_id = 0;
    if (self->child_pid != 0) {
      kill(self->child_pid, SIGTERM);
    }
    self->FinishShutdown();
    return G_SOURCE_REMOVE;
  }

  static gboolean OnUnixSignal(gpointer user_data) {
    auto* self = static_cast<SupervisorApp*>(user_data);
    if (self) {
      self->BeginQuit();
    }
    return G_SOURCE_REMOVE;
  }

  void FinishShutdown() {
    if (sigterm_id != 0) {
      g_source_remove(sigterm_id);
      sigterm_id = 0;
    }
    if (sigint_id != 0) {
      g_source_remove(sigint_id);
      sigint_id = 0;
    }
    if (sync_timer_id != 0) {
      g_source_remove(sync_timer_id);
      sync_timer_id = 0;
    }
    if (quit_fallback_timer_id != 0) {
      g_source_remove(quit_fallback_timer_id);
      quit_fallback_timer_id = 0;
    }
    if (ipc) {
      ipc->Stop();
      ipc.reset();
    }
    if (tray) {
      tray->Shutdown();
      tray.reset();
    }
    if (hold_active && gapp) {
      hold_active = false;
      g_application_release(gapp);
    }
    if (gapp) {
      g_application_quit(gapp);
    }
  }
};

SupervisorApp* g_supervisor = nullptr;

void OnAppActivate(GApplication*, gpointer user_data) {
  auto* app = static_cast<SupervisorApp*>(user_data);
  if (!app) return;
  const bool first_init = !app->initialized;
  app->EnsureInitialized();
  if (first_init && app->initial_start_hidden) {
    // Stay hibernated at login / --background cold start (~6-10 MB RSS).
    return;
  }
  app->ShowOrSpawnUi("");
}

void OnAppOpen(GApplication*, GFile** files, gint n_files, const gchar*, gpointer user_data) {
  auto* app = static_cast<SupervisorApp*>(user_data);
  if (!app) return;
  app->initial_start_hidden = false;
  app->EnsureInitialized();
  std::string uri;
  if (files && n_files > 0) {
    g_autofree gchar* raw = g_file_get_uri(files[0]);
    if (raw && (g_ascii_strncasecmp(raw, "https://", 8) == 0 ||
                g_ascii_strncasecmp(raw, "http://", 7) == 0)) {
      uri = raw;
    }
  }
  app->ShowOrSpawnUi(uri);
}

gboolean OnLocalCommandLine(GApplication* application,
                            gchar*** arguments,
                            int* exit_status,
                            gpointer user_data) {
  auto* app = static_cast<SupervisorApp*>(user_data);
  char** args = (*arguments) + 1;
  const bool start_hidden = HasStartHiddenFlag(args);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("[TraySupervisor] Failed to register GApplication: %s",
              error ? error->message : "unknown");
    *exit_status = 1;
    return TRUE;
  }

  const char* url = FindFirstHttpUrl(args);
  if (url != nullptr) {
    GFile* file = g_file_new_for_uri(url);
    g_application_open(application, &file, 1, "");
    g_object_unref(file);
    *exit_status = 0;
    return TRUE;
  }

  if (g_application_get_is_remote(application) && start_hidden) {
    *exit_status = 0;
    return TRUE;
  }

  if (app && !g_application_get_is_remote(application)) {
    app->initial_start_hidden = start_hidden;
  }
  g_application_activate(application);
  *exit_status = 0;
  return TRUE;
}

// GApplication subclass to override local_command_line cleanly.
struct _UcSupervisorApp {
  GApplication parent_instance;
};

G_DECLARE_FINAL_TYPE(UcSupervisorApp, uc_supervisor_app, UC, SUPERVISOR_APP, GApplication)
G_DEFINE_TYPE(UcSupervisorApp, uc_supervisor_app, G_TYPE_APPLICATION)

static gboolean uc_supervisor_app_local_command_line(GApplication* app,
                                                     gchar*** arguments,
                                                     int* exit_status) {
  return OnLocalCommandLine(app, arguments, exit_status, g_supervisor);
}

static void uc_supervisor_app_class_init(UcSupervisorAppClass* klass) {
  G_APPLICATION_CLASS(klass)->local_command_line =
      uc_supervisor_app_local_command_line;
}

static void uc_supervisor_app_init(UcSupervisorApp*) {}

}  // namespace

int main(int argc, char** argv) {
  const std::string self_exe = ResolveSelfExe();
  const std::string bundle_dir = DirnameOf(self_exe);
  const std::string ui_exe = bundle_dir + "/" + UI_BINARY_NAME;

  if (ShouldPassthroughToUi(argc, argv)) {
    const int ui_fd =
        openat(AT_FDCWD, ui_exe.c_str(), O_RDONLY | O_NOFOLLOW | O_CLOEXEC);
    if (ui_fd < 0) {
      g_printerr("[TraySupervisor] Failed to open %s: %s\n", ui_exe.c_str(),
                 std::strerror(errno));
      return 127;
    }
    struct stat st{};
    if (fstat(ui_fd, &st) != 0 || !S_ISREG(st.st_mode) ||
        (st.st_mode & S_IWOTH) != 0 ||
        (st.st_uid != getuid() && st.st_uid != 0)) {
      close(ui_fd);
      g_printerr("[TraySupervisor] Refusing unsafe UI binary: %s\n",
                 ui_exe.c_str());
      return 127;
    }
    fexecve(ui_fd, argv, environ);
    const int exec_err = errno;
    close(ui_fd);
    g_printerr("[TraySupervisor] Failed to exec %s: %s\n", ui_exe.c_str(),
               std::strerror(exec_err));
    return 127;
  }

  g_set_prgname(APPLICATION_ID);

  SupervisorApp state;
  state.self_exe = self_exe;
  state.bundle_dir = bundle_dir;
  state.ui_exe = ui_exe;
  state.icon_path =
      bundle_dir + "/data/flutter_assets/assets/icons/tray_icon.png";
  g_supervisor = &state;

#ifdef NDEBUG
  const GApplicationFlags flags = G_APPLICATION_HANDLES_OPEN;
#else
  const GApplicationFlags flags = static_cast<GApplicationFlags>(
      G_APPLICATION_NON_UNIQUE | G_APPLICATION_HANDLES_OPEN);
#endif

  g_autoptr(GApplication) app = G_APPLICATION(g_object_new(
      uc_supervisor_app_get_type(), "application-id", APPLICATION_ID, "flags",
      flags, nullptr));
  state.gapp = app;

  g_signal_connect(app, "activate", G_CALLBACK(OnAppActivate), &state);
  g_signal_connect(app, "open", G_CALLBACK(OnAppOpen), &state);

  const int status = g_application_run(app, argc, argv);
  state.FinishShutdown();
  g_supervisor = nullptr;
  return status;
}
