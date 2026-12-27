#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#include <gio/gio.h>
#include <unistd.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include <atomic>
#include <cstring>
#include <string>

#include "flutter/generated_plugin_registrant.h"
#include "linux_vault_fallback.h"
#include "quick_peek_linux.h"

namespace {

constexpr char kAutostartChannelName[] =
    "dev.leonardobani.unifycloud/desktop_autostart";
constexpr char kDeepLinksChannelName[] =
    "dev.leonardobani.unifycloud/deep_links";
constexpr char kPortalBusName[] = "org.freedesktop.portal.Desktop";
constexpr char kPortalObjectPath[] = "/org/freedesktop/portal/desktop";
constexpr char kBackgroundPortalInterface[] =
    "org.freedesktop.portal.Background";
constexpr char kPortalRequestInterface[] = "org.freedesktop.portal.Request";

std::atomic<uint64_t> g_portal_token_counter{1};

bool HasStartHiddenFlag(char* const* args) {
  if (!args) return false;
  for (int i = 0; args[i] != nullptr; ++i) {
    if (g_strcmp0(args[i], "--background") == 0 ||
        g_strcmp0(args[i], "--minimized") == 0 ||
        g_strcmp0(args[i], "--sync-once") == 0) {
      return true;
    }
  }
  return false;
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

std::string SanitizeDbusUniqueName(const char* unique_name) {
  if (!unique_name) return "";
  std::string out(unique_name);
  if (!out.empty() && out[0] == ':') {
    out.erase(0, 1);
  }
  for (char& ch : out) {
    if (ch == '.') ch = '_';
  }
  return out;
}

struct PortalRequestState {
  std::atomic<int> ref_count{1};
  GDBusConnection* conn = nullptr;
  FlMethodCall* method_call = nullptr;
  GPtrArray* owner_registry = nullptr;
  std::string request_path;
  guint signal_sub_id = 0;
  guint timeout_id = 0;
  bool completed = false;
};

void RefPortalRequest(PortalRequestState* state) {
  if (state != nullptr) {
    state->ref_count.fetch_add(1, std::memory_order_relaxed);
  }
}

void UnrefPortalRequest(PortalRequestState* state) {
  if (state == nullptr) return;
  if (state->ref_count.fetch_sub(1, std::memory_order_acq_rel) == 1) {
    g_clear_object(&state->method_call);
    g_clear_object(&state->conn);
    delete state;
  }
}

void FinishPortalRequest(PortalRequestState* state,
                         bool supported,
                         bool ok,
                         bool autostart,
                         bool background,
                         const char* error_message) {
  if (!state || state->completed) return;
  state->completed = true;

  if (state->owner_registry != nullptr) {
    g_ptr_array_remove_fast(state->owner_registry, state);
    state->owner_registry = nullptr;
  }
  if (state->timeout_id != 0) {
    g_source_remove(state->timeout_id);
    state->timeout_id = 0;
  }
  if (state->conn != nullptr && state->signal_sub_id != 0) {
    g_dbus_connection_signal_unsubscribe(state->conn, state->signal_sub_id);
    state->signal_sub_id = 0;
  }

  g_autoptr(FlValue) payload = fl_value_new_map();
  fl_value_set_string_take(payload, "supported", fl_value_new_bool(supported));
  fl_value_set_string_take(payload, "ok", fl_value_new_bool(ok));
  fl_value_set_string_take(payload, "autostart", fl_value_new_bool(autostart));
  fl_value_set_string_take(payload, "background",
                           fl_value_new_bool(background));
  if (error_message != nullptr && error_message[0] != '\0') {
    fl_value_set_string_take(payload, "error",
                             fl_value_new_string(error_message));
  }

  if (state->method_call != nullptr) {
    g_autoptr(GError) respond_error = nullptr;
    if (!fl_method_call_respond_success(state->method_call, payload,
                                        &respond_error)) {
      g_warning("Failed to respond to autostart portal call: %s",
                respond_error ? respond_error->message : "unknown");
    }
    g_clear_object(&state->method_call);
  }

  g_clear_object(&state->conn);
  UnrefPortalRequest(state);
}

void OnPortalResponseSignal(GDBusConnection*,
                            const gchar*,
                            const gchar*,
                            const gchar*,
                            const gchar*,
                            GVariant* parameters,
                            gpointer user_data) {
  auto* state = static_cast<PortalRequestState*>(user_data);
  if (!state || state->completed) return;
  if (parameters == nullptr ||
      !g_variant_is_of_type(parameters, G_VARIANT_TYPE("(ua{sv})"))) {
    FinishPortalRequest(state, true, false, false, false,
                        "malformed portal response");
    return;
  }

  guint32 response_code = 2;
  g_autoptr(GVariant) results = nullptr;
  g_variant_get(parameters, "(u@a{sv})", &response_code, &results);

  gboolean autostart = FALSE;
  gboolean background = FALSE;
  if (results != nullptr) {
    g_variant_lookup(results, "autostart", "b", &autostart);
    g_variant_lookup(results, "background", "b", &background);
  }

  const bool ok = (response_code == 0);
  const char* err = nullptr;
  if (response_code == 1) {
    err = "cancelled";
  } else if (response_code != 0) {
    err = "denied";
  }
  FinishPortalRequest(state, true, ok, autostart == TRUE, background == TRUE,
                      err);
}

gboolean OnPortalRequestTimeout(gpointer user_data) {
  auto* state = static_cast<PortalRequestState*>(user_data);
  if (!state || state->completed) return G_SOURCE_REMOVE;
  state->timeout_id = 0;
  FinishPortalRequest(state, true, false, false, false, "timeout");
  return G_SOURCE_REMOVE;
}

void OnRequestBackgroundCallFinished(GObject* source_object,
                                     GAsyncResult* res,
                                     gpointer user_data) {
  auto* state = static_cast<PortalRequestState*>(user_data);
  g_autoptr(GError) error = nullptr;
  g_autoptr(GVariant) reply = g_dbus_connection_call_finish(
      G_DBUS_CONNECTION(source_object), res, &error);

  if (state == nullptr) return;
  if (state->completed) {
    UnrefPortalRequest(state);
    return;
  }

  if (error != nullptr) {
    const bool unsupported =
        g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_SERVICE_UNKNOWN) ||
        g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_METHOD) ||
        g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_INTERFACE);
    FinishPortalRequest(state, !unsupported, false, false, false,
                        error->message);
    UnrefPortalRequest(state);
    return;
  }
  // If an older portal returned a different request path than predicted, re-subscribe.
  if (reply != nullptr && state->conn != nullptr) {
    const gchar* returned_path = nullptr;
    g_variant_get(reply, "(&o)", &returned_path);
    if (returned_path != nullptr && returned_path[0] != '\0' &&
        state->request_path != returned_path) {
      if (state->signal_sub_id != 0) {
        g_dbus_connection_signal_unsubscribe(state->conn, state->signal_sub_id);
      }
      state->request_path = returned_path;
      state->signal_sub_id = g_dbus_connection_signal_subscribe(
          state->conn, kPortalBusName, kPortalRequestInterface, "Response",
          state->request_path.c_str(), nullptr, G_DBUS_SIGNAL_FLAGS_NONE,
          OnPortalResponseSignal, state, nullptr);
    }
  }
  UnrefPortalRequest(state);
}

}  // namespace

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  GtkWindow* window;
  FlMethodChannel* autostart_channel;
  FlMethodChannel* deep_links_channel;
  QuickPeekLinuxBridge* quick_peek_bridge;
  LinuxVaultFallbackBridge* vault_fallback_bridge;
  gchar* pending_deep_link;
  gboolean deep_link_listener_ready;
  GCancellable* portal_cancellable;
  GPtrArray* active_portal_requests;
  gboolean start_hidden;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

static std::string GetParentWindowHandle(MyApplication* self) {
#ifdef GDK_WINDOWING_X11
  if (self != nullptr && self->window != nullptr &&
      gtk_widget_get_realized(GTK_WIDGET(self->window))) {
    GdkWindow* gdk_window = gtk_widget_get_window(GTK_WIDGET(self->window));
    if (gdk_window != nullptr && GDK_IS_X11_WINDOW(gdk_window)) {
      unsigned long xid =
          static_cast<unsigned long>(GDK_WINDOW_XID(gdk_window));
      if (xid != 0) {
        g_autofree gchar* handle = g_strdup_printf("x11:%lx", xid);
        return std::string(handle);
      }
    }
  }
#else
  (void)self;
#endif
  return "";
}

static void HandleDeepLinksMethodCall(FlMethodChannel*,
                                      FlMethodCall* method_call,
                                      gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  const gchar* method = fl_method_call_get_name(method_call);

  if (g_strcmp0(method, "getInitialLink") == 0) {
    self->deep_link_listener_ready = TRUE;
    g_autoptr(FlValue) response =
        self->pending_deep_link != nullptr
            ? fl_value_new_string(self->pending_deep_link)
            : fl_value_new_null();
    g_clear_pointer(&self->pending_deep_link, g_free);
    g_autoptr(GError) error = nullptr;
    fl_method_call_respond_success(method_call, response, &error);
    return;
  }

  g_autoptr(GError) error = nullptr;
  fl_method_call_respond_not_implemented(method_call, &error);
}

static void HandleAutostartMethodCall(FlMethodChannel*,
                                      FlMethodCall* method_call,
                                      gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  const gchar* method = fl_method_call_get_name(method_call);

  if (g_strcmp0(method, "requestBackground") != 0) {
    g_autoptr(GError) error = nullptr;
    fl_method_call_respond_not_implemented(method_call, &error);
    return;
  }

  FlValue* args = fl_method_call_get_args(method_call);
  gboolean autostart = FALSE;
  gboolean background = FALSE;
  const char* reason = "Start UnifyCloud in the background at login";
  FlValue* commandline_val = nullptr;

  if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
    FlValue* v_auto = fl_value_lookup_string(args, "autostart");
    if (v_auto != nullptr && fl_value_get_type(v_auto) == FL_VALUE_TYPE_BOOL) {
      autostart = fl_value_get_bool(v_auto);
    }
    FlValue* v_bg = fl_value_lookup_string(args, "background");
    if (v_bg != nullptr && fl_value_get_type(v_bg) == FL_VALUE_TYPE_BOOL) {
      background = fl_value_get_bool(v_bg);
    } else {
      background = autostart;
    }
    FlValue* v_reason = fl_value_lookup_string(args, "reason");
    if (v_reason != nullptr &&
        fl_value_get_type(v_reason) == FL_VALUE_TYPE_STRING) {
      const char* s = fl_value_get_string(v_reason);
      if (s != nullptr && s[0] != '\0') reason = s;
    }
    FlValue* v_cmd = fl_value_lookup_string(args, "commandline");
    if (v_cmd != nullptr && fl_value_get_type(v_cmd) == FL_VALUE_TYPE_LIST) {
      commandline_val = v_cmd;
    }
  }

  g_autoptr(GError) bus_error = nullptr;
  GDBusConnection* conn =
      g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, &bus_error);
  if (conn == nullptr) {
    auto* state = new PortalRequestState();
    state->method_call = FL_METHOD_CALL(g_object_ref(method_call));
    FinishPortalRequest(state, false, false, false, false,
                        bus_error ? bus_error->message : "no session bus");
    return;
  }

  const std::string sender_segment =
      SanitizeDbusUniqueName(g_dbus_connection_get_unique_name(conn));
  const uint64_t seq = g_portal_token_counter.fetch_add(1);
  g_autofree gchar* token =
      g_strdup_printf("unifycloud_bg_%ld_%lu", static_cast<long>(getpid()),
                      static_cast<unsigned long>(seq));
  const std::string request_path = "/org/freedesktop/portal/desktop/request/" +
                                   sender_segment + "/" + token;

  auto* state = new PortalRequestState();
  state->conn = conn;  // adopts ownership from g_bus_get_sync
  state->method_call = FL_METHOD_CALL(g_object_ref(method_call));
  state->owner_registry = self->active_portal_requests;
  if (self->active_portal_requests != nullptr) {
    g_ptr_array_add(self->active_portal_requests, state);
  }
  state->request_path = request_path;
  state->signal_sub_id = g_dbus_connection_signal_subscribe(
      conn, kPortalBusName, kPortalRequestInterface, "Response",
      state->request_path.c_str(), nullptr, G_DBUS_SIGNAL_FLAGS_NONE,
      OnPortalResponseSignal, state, nullptr);
  state->timeout_id =
      g_timeout_add_seconds(30, OnPortalRequestTimeout, state);

  GVariantBuilder options;
  g_variant_builder_init(&options, G_VARIANT_TYPE("a{sv}"));
  g_variant_builder_add(&options, "{sv}", "handle_token",
                        g_variant_new_string(token));
  g_variant_builder_add(&options, "{sv}", "reason",
                        g_variant_new_string(reason));
  g_variant_builder_add(&options, "{sv}", "autostart",
                        g_variant_new_boolean(autostart));
  g_variant_builder_add(&options, "{sv}", "background",
                        g_variant_new_boolean(background));
  g_variant_builder_add(&options, "{sv}", "dbus-activatable",
                        g_variant_new_boolean(FALSE));

  if (autostart && commandline_val != nullptr &&
      fl_value_get_length(commandline_val) > 0) {
    GVariantBuilder cmd_builder;
    g_variant_builder_init(&cmd_builder, G_VARIANT_TYPE("as"));
    const size_t len = fl_value_get_length(commandline_val);
    bool added_any = false;
    for (size_t i = 0; i < len; ++i) {
      FlValue* item = fl_value_get_list_value(commandline_val, i);
      if (item != nullptr && fl_value_get_type(item) == FL_VALUE_TYPE_STRING) {
        g_variant_builder_add(&cmd_builder, "s", fl_value_get_string(item));
        added_any = true;
      }
    }
    if (added_any) {
      g_variant_builder_add(&options, "{sv}", "commandline",
                            g_variant_builder_end(&cmd_builder));
    } else {
      g_variant_builder_clear(&cmd_builder);
    }
  }

  const std::string parent_window = GetParentWindowHandle(self);
  // Hold an extra reference for the async D-Bus callback so early signal or
  // timeout completion cannot free `state` before OnRequestBackgroundCallFinished runs.
  RefPortalRequest(state);
  g_dbus_connection_call(
      conn, kPortalBusName, kPortalObjectPath, kBackgroundPortalInterface,
      "RequestBackground",
      g_variant_new("(sa{sv})", parent_window.c_str(), &options),
      G_VARIANT_TYPE("(o)"), G_DBUS_CALL_FLAGS_NONE, 10000,
      self->portal_cancellable, OnRequestBackgroundCallFinished, state);
}

static void queue_resize_leaves(GtkWidget* widget, gpointer) {
  if (GTK_IS_CONTAINER(widget)) {
    gtk_container_forall(GTK_CONTAINER(widget), queue_resize_leaves, nullptr);
  }
  gtk_widget_queue_resize(widget);
}

// Workaround for Flutter 3.50+ Linux Wayland subsurface bug (flutter/flutter#197519):
// Hiding a GTK3 window destroys its toplevel wl_surface; when re-shown at the
// same size, GTK maps FlView's internal child renderer before gdk_window_show()
// creates the new wl_surface, leaving the subsurface unattached (black screen)
// until resized. Queueing a resize on FlView's internal children on map-event
// forces size_allocate after the new wl_surface exists (including when maximized).
static gboolean on_window_map_event(GtkWidget*, GdkEvent*, gpointer user_data) {
  auto* view = GTK_WIDGET(user_data);
  if (view != nullptr && gtk_widget_get_visible(view)) {
    queue_resize_leaves(view, nullptr);
    gtk_widget_queue_draw(view);
  }
  return FALSE;
}

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  // Respect --background / --minimized so login autostart stays hidden in tray.
  if (self->start_hidden) {
    return;
  }
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

static void on_window_destroyed(GtkWidget*, gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  self->window = nullptr;
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  // Single-instance activation: if our primary window already exists (for
  // example running hidden in the system tray after login autostart), raise it
  // instead of creating a duplicate window.
  if (self->window != nullptr) {
    gtk_widget_show(GTK_WIDGET(self->window));
    gtk_window_deiconify(self->window);
    gtk_window_present(self->window);
    return;
  }

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  self->window = window;
  g_signal_connect(window, "destroy", G_CALLBACK(on_window_destroyed), self);

  // Use a header bar when running in GNOME as this is the common style used
  // by applications and is the setup most users will be using (e.g. Ubuntu
  // desktop).
  // If running on X and not using GNOME then just use a traditional title bar
  // in case the window manager does more exotic layout, e.g. tiling.
  // If running on Wayland assume the header bar will work (may need changing
  // if future cases occur).
  gboolean use_header_bar = TRUE;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, "UnifyCloud");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, "UnifyCloud");
  }

  gtk_window_set_default_size(window, 1280, 720);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));
  g_signal_connect_object(window, "map-event",
                          G_CALLBACK(on_window_map_event), view,
                          static_cast<GConnectFlags>(0));

  // Show the window when Flutter renders (unless started with --background).
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  // Register native XDG Background Portal channel for Flatpak/Linux autostart.
  FlEngine* engine = fl_view_get_engine(view);
  FlBinaryMessenger* messenger = fl_engine_get_binary_messenger(engine);
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_clear_object(&self->autostart_channel);
  self->autostart_channel = fl_method_channel_new(
      messenger, kAutostartChannelName, FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      self->autostart_channel, HandleAutostartMethodCall, self, nullptr);

  g_clear_object(&self->deep_links_channel);
  self->deep_links_channel = fl_method_channel_new(
      messenger, kDeepLinksChannelName, FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      self->deep_links_channel, HandleDeepLinksMethodCall, self, nullptr);

  if (self->quick_peek_bridge != nullptr) {
    quick_peek_linux_dispose(self->quick_peek_bridge);
  }
  self->quick_peek_bridge = quick_peek_linux_register(engine);

  if (self->vault_fallback_bridge != nullptr) {
    linux_vault_fallback_dispose(self->vault_fallback_bridge);
  }
  self->vault_fallback_bridge = linux_vault_fallback_register(engine);

  if (!self->start_hidden) {
    gtk_widget_grab_focus(GTK_WIDGET(view));
  }
}

// Implements GApplication::open (receives URLs on cold start or single-instance forwarding).
static void my_application_open(GApplication* application,
                                GFile** files,
                                gint n_files,
                                const gchar*) {
  MyApplication* self = MY_APPLICATION(application);
  self->start_hidden = FALSE;
  my_application_activate(application);

  if (files == nullptr || n_files <= 0) {
    return;
  }
  g_autofree gchar* uri = g_file_get_uri(files[0]);
  if (uri == nullptr) {
    return;
  }
  if (g_ascii_strncasecmp(uri, "https://", 8) != 0 &&
      g_ascii_strncasecmp(uri, "http://", 7) != 0) {
    return;
  }

  if (self->deep_link_listener_ready && self->deep_links_channel != nullptr) {
    g_autoptr(FlValue) arg = fl_value_new_string(uri);
    fl_method_channel_invoke_method(self->deep_links_channel, "onDeepLink", arg,
                                    nullptr, nullptr, nullptr);
  } else {
    g_clear_pointer(&self->pending_deep_link, g_free);
    self->pending_deep_link = g_strdup(uri);
  }
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);
  self->start_hidden = HasStartHiddenFlag(self->dart_entrypoint_arguments);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  const char* cli_url = FindFirstHttpUrl(self->dart_entrypoint_arguments);
  if (cli_url != nullptr) {
    GFile* file = g_file_new_for_uri(cli_url);
    g_application_open(application, &file, 1, "");
    g_object_unref(file);
    *exit_status = 0;
    return TRUE;
  }

  // If another Release primary instance is already running and this invocation
  // is a redundant --background launch, exit quietly without popping the UI.
  if (g_application_get_is_remote(application) && self->start_hidden) {
    *exit_status = 0;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  if (self->portal_cancellable != nullptr) {
    g_cancellable_cancel(self->portal_cancellable);
    g_clear_object(&self->portal_cancellable);
  }
  if (self->active_portal_requests != nullptr) {
    while (self->active_portal_requests->len > 0) {
      auto* pending = static_cast<PortalRequestState*>(
          g_ptr_array_index(self->active_portal_requests, 0));
      FinishPortalRequest(pending, false, false, false, false,
                          "application shutting down");
    }
    g_clear_pointer(&self->active_portal_requests, g_ptr_array_unref);
  }
  if (self->autostart_channel != nullptr) {
    fl_method_channel_set_method_call_handler(self->autostart_channel, nullptr,
                                              nullptr, nullptr);
    g_clear_object(&self->autostart_channel);
  }
  if (self->deep_links_channel != nullptr) {
    fl_method_channel_set_method_call_handler(self->deep_links_channel, nullptr,
                                              nullptr, nullptr);
    g_clear_object(&self->deep_links_channel);
  }
  if (self->quick_peek_bridge != nullptr) {
    quick_peek_linux_dispose(self->quick_peek_bridge);
    self->quick_peek_bridge = nullptr;
  }
  if (self->vault_fallback_bridge != nullptr) {
    linux_vault_fallback_dispose(self->vault_fallback_bridge);
    self->vault_fallback_bridge = nullptr;
  }
  g_clear_pointer(&self->pending_deep_link, g_free);
  self->deep_link_listener_ready = FALSE;
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  self->window = nullptr;
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->open = my_application_open;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {
  self->dart_entrypoint_arguments = nullptr;
  self->window = nullptr;
  self->autostart_channel = nullptr;
  self->deep_links_channel = nullptr;
  self->quick_peek_bridge = nullptr;
  self->vault_fallback_bridge = nullptr;
  self->pending_deep_link = nullptr;
  self->deep_link_listener_ready = FALSE;
  self->portal_cancellable = g_cancellable_new();
  self->active_portal_requests = g_ptr_array_new();
  self->start_hidden = FALSE;
}

MyApplication* my_application_new(gboolean non_unique) {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

#ifdef NDEBUG
  // Release builds run as a single instance when launched standalone; when
  // launched as a supervised child (--ipc-socket / --sync-once), the tray
  // supervisor owns the well-known application ID bus name instead.
  const GApplicationFlags app_flags =
      non_unique ? static_cast<GApplicationFlags>(G_APPLICATION_NON_UNIQUE |
                                                  G_APPLICATION_HANDLES_OPEN)
                 : G_APPLICATION_HANDLES_OPEN;
#else
  // Keep debug builds non-unique so `flutter run -d linux` works smoothly even
  // while a Flatpak release instance is already running in the tray.
  (void)non_unique;
  const GApplicationFlags app_flags = static_cast<GApplicationFlags>(
      G_APPLICATION_NON_UNIQUE | G_APPLICATION_HANDLES_OPEN);
#endif

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     app_flags, nullptr));
}
