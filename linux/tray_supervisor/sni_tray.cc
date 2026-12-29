#include "sni_tray.h"

#include <png.h>
#include <unistd.h>

#include <algorithm>
#include <cctype>
#include <cstdio>
#include <cstring>

namespace unifycloud::tray {

namespace {

constexpr char kKdeWatcher[] = "org.kde.StatusNotifierWatcher";
constexpr char kSniObjectPath[] = "/StatusNotifierItem";
constexpr char kMenuObjectPath[] = "/MenuBar";
constexpr char kSniInterface[] = "org.kde.StatusNotifierItem";
constexpr char kMenuInterface[] = "com.canonical.dbusmenu";

const char kSniIntrospectionXml[] =
    "<node>"
    "  <interface name='org.kde.StatusNotifierItem'>"
    "    <property name='Category'            type='s'           access='read'/>"
    "    <property name='Id'                  type='s'           access='read'/>"
    "    <property name='Title'               type='s'           access='read'/>"
    "    <property name='Status'              type='s'           access='read'/>"
    "    <property name='WindowId'            type='i'           access='read'/>"
    "    <property name='IconName'            type='s'           access='read'/>"
    "    <property name='IconPixmap'          type='a(iiay)'     access='read'/>"
    "    <property name='OverlayIconName'     type='s'           access='read'/>"
    "    <property name='OverlayIconPixmap'   type='a(iiay)'     access='read'/>"
    "    <property name='AttentionIconName'   type='s'           access='read'/>"
    "    <property name='AttentionIconPixmap' type='a(iiay)'     access='read'/>"
    "    <property name='AttentionMovieName'  type='s'           access='read'/>"
    "    <property name='ToolTip'             type='(sa(iiay)ss)' access='read'/>"
    "    <property name='ItemIsMenu'          type='b'           access='read'/>"
    "    <property name='Menu'                type='o'           access='read'/>"
    "    <property name='XAyatanaLabel'       type='s'           access='read'/>"
    "    <property name='XAyatanaLabelGuide'  type='s'           access='read'/>"
    "    <method name='ContextMenu'>"
    "      <arg type='i' direction='in' name='x'/>"
    "      <arg type='i' direction='in' name='y'/>"
    "    </method>"
    "    <method name='Activate'>"
    "      <arg type='i' direction='in' name='x'/>"
    "      <arg type='i' direction='in' name='y'/>"
    "    </method>"
    "    <method name='SecondaryActivate'>"
    "      <arg type='i' direction='in' name='x'/>"
    "      <arg type='i' direction='in' name='y'/>"
    "    </method>"
    "    <method name='Scroll'>"
    "      <arg type='i' direction='in' name='delta'/>"
    "      <arg type='s' direction='in' name='orientation'/>"
    "    </method>"
    "    <signal name='NewTitle'/>"
    "    <signal name='NewIcon'/>"
    "    <signal name='NewAttentionIcon'/>"
    "    <signal name='NewOverlayIcon'/>"
    "    <signal name='NewToolTip'/>"
    "    <signal name='XAyatanaNewLabel'>"
    "      <arg type='s' name='label'/>"
    "      <arg type='s' name='guide'/>"
    "    </signal>"
    "    <signal name='NewStatus'>"
    "      <arg type='s' name='status'/>"
    "    </signal>"
    "  </interface>"
    "</node>";

const char kDbusMenuIntrospectionXml[] =
    "<node>"
    "  <interface name='com.canonical.dbusmenu'>"
    "    <property name='Version' type='u' access='read'/>"
    "    <property name='TextDirection' type='s' access='read'/>"
    "    <property name='Status' type='s' access='read'/>"
    "    <property name='IconThemePath' type='as' access='read'/>"
    "    <method name='GetLayout'>"
    "      <arg type='i' name='parentId' direction='in'/>"
    "      <arg type='i' name='recursionDepth' direction='in'/>"
    "      <arg type='as' name='propertyNames' direction='in'/>"
    "      <arg type='u' name='revision' direction='out'/>"
    "      <arg type='(ia{sv}av)' name='layout' direction='out'/>"
    "    </method>"
    "    <method name='GetGroupProperties'>"
    "      <arg type='ai' name='ids' direction='in'/>"
    "      <arg type='as' name='propertyNames' direction='in'/>"
    "      <arg type='a(ia{sv})' name='properties' direction='out'/>"
    "    </method>"
    "    <method name='GetProperty'>"
    "      <arg type='i' name='id' direction='in'/>"
    "      <arg type='s' name='name' direction='in'/>"
    "      <arg type='v' name='value' direction='out'/>"
    "    </method>"
    "    <method name='Event'>"
    "      <arg type='i' name='id' direction='in'/>"
    "      <arg type='s' name='eventId' direction='in'/>"
    "      <arg type='v' name='data' direction='in'/>"
    "      <arg type='u' name='timestamp' direction='in'/>"
    "    </method>"
    "    <method name='EventGroup'>"
    "      <arg type='a(isvu)' name='events' direction='in'/>"
    "      <arg type='ai' name='idErrors' direction='out'/>"
    "    </method>"
    "    <method name='AboutToShow'>"
    "      <arg type='i' name='id' direction='in'/>"
    "      <arg type='b' name='needUpdate' direction='out'/>"
    "    </method>"
    "    <method name='AboutToShowGroup'>"
    "      <arg type='ai' name='ids' direction='in'/>"
    "      <arg type='ai' name='updatesNeeded' direction='out'/>"
    "      <arg type='ai' name='idErrors' direction='out'/>"
    "    </method>"
    "    <signal name='ItemsPropertiesUpdated'>"
    "      <arg type='a(ia{sv})' name='updatedProps'/>"
    "      <arg type='a(ias)' name='removedProps'/>"
    "    </signal>"
    "    <signal name='LayoutUpdated'>"
    "      <arg type='u' name='revision'/>"
    "      <arg type='i' name='parent'/>"
    "    </signal>"
    "    <signal name='ItemActivationRequested'>"
    "      <arg type='i' name='id'/>"
    "      <arg type='u' name='timestamp'/>"
    "    </signal>"
    "  </interface>"
    "</node>";

std::string ToLower(std::string s) {
  std::transform(s.begin(), s.end(), s.begin(), [](unsigned char c) {
    return static_cast<char>(std::tolower(c));
  });
  return s;
}

uint32_t ExtractColorSchemeUint(GVariant* v) {
  if (!v) return 0;
  g_autoptr(GVariant) inner = nullptr;
  GVariant* cur = v;
  while (cur && g_variant_is_of_type(cur, G_VARIANT_TYPE_VARIANT)) {
    GVariant* next = g_variant_get_variant(cur);
    if (inner) g_variant_unref(inner);
    inner = next;
    cur = inner;
  }
  if (!cur) return 0;
  if (g_variant_is_of_type(cur, G_VARIANT_TYPE_UINT32)) {
    return g_variant_get_uint32(cur);
  }
  if (g_variant_is_of_type(cur, G_VARIANT_TYPE_INT32)) {
    int32_t iv = g_variant_get_int32(cur);
    return iv >= 0 ? static_cast<uint32_t>(iv) : 0;
  }
  return 0;
}

}  // namespace

SniTray::SniTray(std::string app_id,
                 std::string title,
                 std::string icon_png_path,
                 SniTrayCallbacks callbacks)
    : app_id_(std::move(app_id)),
      title_(std::move(title)),
      icon_png_path_(std::move(icon_png_path)),
      callbacks_(std::move(callbacks)),
      tooltip_(title_) {}

SniTray::~SniTray() {
  Shutdown();
}

bool SniTray::ShouldUseTemplateIcon() const {
  const char* xdg_desktop = g_getenv("XDG_CURRENT_DESKTOP");
  const char* session = g_getenv("DESKTOP_SESSION");
  const std::string desktop =
      ToLower(xdg_desktop ? xdg_desktop : (session ? session : ""));
  static constexpr const char* kAlwaysDarkPanels[] = {
      "gnome", "unity", "cinnamon", "pantheon"};
  for (const char* name : kAlwaysDarkPanels) {
    if (desktop.find(name) != std::string::npos) {
      return false;
    }
  }
  return true;
}

bool SniTray::LoadIconPng(const std::string& path) {
  FILE* fp = std::fopen(path.c_str(), "rb");
  if (!fp) {
    g_warning("[TraySupervisor] Could not open tray icon: %s", path.c_str());
    return false;
  }

  png_structp png =
      png_create_read_struct(PNG_LIBPNG_VER_STRING, nullptr, nullptr, nullptr);
  if (!png) {
    std::fclose(fp);
    return false;
  }
  png_infop info = png_create_info_struct(png);
  if (!info) {
    png_destroy_read_struct(&png, nullptr, nullptr);
    std::fclose(fp);
    return false;
  }
  if (setjmp(png_jmpbuf(png))) {
    png_destroy_read_struct(&png, &info, nullptr);
    std::fclose(fp);
    return false;
  }

  png_init_io(png, fp);
  png_read_info(png, info);

  const int width = static_cast<int>(png_get_image_width(png, info));
  const int height = static_cast<int>(png_get_image_height(png, info));
  const png_byte color_type = png_get_color_type(png, info);
  const png_byte bit_depth = png_get_bit_depth(png, info);

  if (width <= 0 || height <= 0 || width > 1024 || height > 1024) {
    png_destroy_read_struct(&png, &info, nullptr);
    std::fclose(fp);
    return false;
  }

  if (bit_depth == 16) png_set_strip_16(png);
  if (color_type == PNG_COLOR_TYPE_PALETTE) png_set_palette_to_rgb(png);
  if (color_type == PNG_COLOR_TYPE_GRAY && bit_depth < 8) {
    png_set_expand_gray_1_2_4_to_8(png);
  }
  const bool has_trns = png_get_valid(png, info, PNG_INFO_tRNS) != 0;
  if (has_trns) png_set_tRNS_to_alpha(png);
  if (!has_trns &&
      (color_type == PNG_COLOR_TYPE_RGB || color_type == PNG_COLOR_TYPE_GRAY ||
       color_type == PNG_COLOR_TYPE_PALETTE)) {
    png_set_filler(png, 0xFF, PNG_FILLER_AFTER);
  }
  if (color_type == PNG_COLOR_TYPE_GRAY ||
      color_type == PNG_COLOR_TYPE_GRAY_ALPHA) {
    png_set_gray_to_rgb(png);
  }
  png_read_update_info(png, info);

  const size_t row_bytes = png_get_rowbytes(png, info);
  if (row_bytes != static_cast<size_t>(width) * 4) {
    g_warning("[TraySupervisor] Unexpected PNG row stride (%zu for width %d)",
              row_bytes, width);
    png_destroy_read_struct(&png, &info, nullptr);
    std::fclose(fp);
    return false;
  }
  raw_rgba_.assign(row_bytes * static_cast<size_t>(height), 0);
  std::vector<png_bytep> row_pointers(static_cast<size_t>(height));
  for (int y = 0; y < height; ++y) {
    row_pointers[static_cast<size_t>(y)] =
        raw_rgba_.data() + static_cast<size_t>(y) * row_bytes;
  }
  png_read_image(png, row_pointers.data());

  png_destroy_read_struct(&png, &info, nullptr);
  std::fclose(fp);

  icon_width_ = width;
  icon_height_ = height;
  return true;
}

GVariant* SniTray::BuildEmptyIconPixmapVariant() const {
  GVariantBuilder builder;
  g_variant_builder_init(&builder, G_VARIANT_TYPE("a(iiay)"));
  return g_variant_builder_end(&builder);
}

GVariant* SniTray::BuildIconPixmapVariant() const {
  GVariantBuilder array_builder;
  g_variant_builder_init(&array_builder, G_VARIANT_TYPE("a(iiay)"));

  if (!raw_rgba_.empty() && icon_width_ > 0 && icon_height_ > 0) {
    const size_t pixel_count =
        static_cast<size_t>(icon_width_) * static_cast<size_t>(icon_height_);
    std::vector<uint8_t> argb;
    argb.reserve(pixel_count * 4);

    // Light mode panel (color_scheme == 2) gets dark ink; dark/unknown gets white.
    const bool tint_dark = use_template_icon_ && (color_scheme_ == 2);
    const bool tint_white = use_template_icon_ && (color_scheme_ != 2);

    for (size_t i = 0; i < pixel_count; ++i) {
      const uint8_t* px = raw_rgba_.data() + i * 4;
      uint8_t r = px[0];
      uint8_t g = px[1];
      uint8_t b = px[2];
      const uint8_t a = px[3];
      if (tint_dark) {
        r = 30;
        g = 30;
        b = 30;
      } else if (tint_white) {
        r = 255;
        g = 255;
        b = 255;
      }
      argb.push_back(a);
      argb.push_back(r);
      argb.push_back(g);
      argb.push_back(b);
    }

    GVariantBuilder entry_builder;
    g_variant_builder_init(&entry_builder, G_VARIANT_TYPE("(iiay)"));
    g_variant_builder_add(&entry_builder, "i", icon_width_);
    g_variant_builder_add(&entry_builder, "i", icon_height_);
    g_variant_builder_add_value(
        &entry_builder,
        g_variant_new_fixed_array(G_VARIANT_TYPE_BYTE, argb.data(), argb.size(),
                                  sizeof(uint8_t)));
    g_variant_builder_add_value(&array_builder,
                                g_variant_builder_end(&entry_builder));
  }

  return g_variant_builder_end(&array_builder);
}

void SniTray::ApplyColorSchemeVariant(GVariant* value) {
  const uint32_t next = ExtractColorSchemeUint(value);
  if (next != color_scheme_) {
    color_scheme_ = next;
    EmitSignal(kSniObjectPath, kSniInterface, "NewIcon", nullptr);
  }
}

void SniTray::OnPortalSettingChanged(GDBusConnection*,
                                     const gchar*,
                                     const gchar*,
                                     const gchar*,
                                     const gchar*,
                                     GVariant* parameters,
                                     gpointer user_data) {
  auto* self = static_cast<SniTray*>(user_data);
  if (!self || !parameters) return;
  const gchar* ns = nullptr;
  const gchar* key = nullptr;
  g_autoptr(GVariant) value = nullptr;
  g_variant_get(parameters, "(&s&sv)", &ns, &key, &value);
  if (g_strcmp0(ns, "org.freedesktop.appearance") == 0 &&
      g_strcmp0(key, "color-scheme") == 0) {
    self->ApplyColorSchemeVariant(value);
  }
}

void SniTray::InitAppearanceWatch() {
  if (!use_template_icon_ || !connection_) return;
  appearance_sub_id_ = g_dbus_connection_signal_subscribe(
      connection_, "org.freedesktop.portal.Desktop",
      "org.freedesktop.portal.Settings", "SettingChanged",
      "/org/freedesktop/portal/desktop", nullptr, G_DBUS_SIGNAL_FLAGS_NONE,
      OnPortalSettingChanged, this, nullptr);

  g_autoptr(GVariant) res = g_dbus_connection_call_sync(
      connection_, "org.freedesktop.portal.Desktop",
      "/org/freedesktop/portal/desktop", "org.freedesktop.portal.Settings",
      "Read",
      g_variant_new("(ss)", "org.freedesktop.appearance", "color-scheme"),
      G_VARIANT_TYPE("(v)"), G_DBUS_CALL_FLAGS_NONE, 250, nullptr, nullptr);
  if (res) {
    g_autoptr(GVariant) val = g_variant_get_child_value(res, 0);
    color_scheme_ = ExtractColorSchemeUint(val);
  }
}

bool SniTray::Initialize() {
  use_template_icon_ = ShouldUseTemplateIcon();
  LoadIconPng(icon_png_path_);

  g_autoptr(GError) error = nullptr;
  g_autofree gchar* address =
      g_dbus_address_get_for_bus_sync(G_BUS_TYPE_SESSION, nullptr, &error);
  if (!address) {
    g_warning("[TraySupervisor] Session D-Bus address unavailable: %s",
              error ? error->message : "unknown");
    return false;
  }

  connection_ = g_dbus_connection_new_for_address_sync(
      address,
      static_cast<GDBusConnectionFlags>(
          G_DBUS_CONNECTION_FLAGS_AUTHENTICATION_CLIENT |
          G_DBUS_CONNECTION_FLAGS_MESSAGE_BUS_CONNECTION),
      nullptr, nullptr, &error);
  if (!connection_) {
    g_warning("[TraySupervisor] Private D-Bus connection failed: %s",
              error ? error->message : "unknown");
    return false;
  }
  g_dbus_connection_set_exit_on_close(connection_, FALSE);

  InitAppearanceWatch();

  service_name_ = "org.kde.StatusNotifierItem-" +
                  std::to_string(static_cast<long>(getpid())) + "-1";

  sni_node_info_ = g_dbus_node_info_new_for_xml(kSniIntrospectionXml, &error);
  if (!sni_node_info_) {
    g_warning("[TraySupervisor] Bad SNI XML: %s",
              error ? error->message : "unknown");
    return false;
  }
  menu_node_info_ =
      g_dbus_node_info_new_for_xml(kDbusMenuIntrospectionXml, &error);
  if (!menu_node_info_) {
    g_warning("[TraySupervisor] Bad dbusmenu XML: %s",
              error ? error->message : "unknown");
    return false;
  }

  static const GDBusInterfaceVTable sni_vtable = {
      &SniTray::OnSniMethodCall, &SniTray::OnSniGetProperty, nullptr};
  static const GDBusInterfaceVTable menu_vtable = {
      &SniTray::OnMenuMethodCall, &SniTray::OnMenuGetProperty, nullptr};

  sni_reg_id_ = g_dbus_connection_register_object(
      connection_, kSniObjectPath,
      g_dbus_node_info_lookup_interface(sni_node_info_, kSniInterface),
      &sni_vtable, this, nullptr, &error);
  if (sni_reg_id_ == 0) {
    g_warning("[TraySupervisor] Failed to export SNI object: %s",
              error ? error->message : "unknown");
    return false;
  }

  menu_reg_id_ = g_dbus_connection_register_object(
      connection_, kMenuObjectPath,
      g_dbus_node_info_lookup_interface(menu_node_info_, kMenuInterface),
      &menu_vtable, this, nullptr, &error);
  if (menu_reg_id_ == 0) {
    g_warning("[TraySupervisor] Failed to export dbusmenu object: %s",
              error ? error->message : "unknown");
    return false;
  }

  name_owner_id_ = g_bus_own_name_on_connection(
      connection_, service_name_.c_str(), G_BUS_NAME_OWNER_FLAGS_NONE,
      OnBusNameAcquired, nullptr, this, nullptr);

  watcher_watch_id_ = g_bus_watch_name_on_connection(
      connection_, kKdeWatcher, G_BUS_NAME_WATCHER_FLAGS_NONE,
      OnWatcherAppeared, OnWatcherVanished, this, nullptr);

  return true;
}

void SniTray::Shutdown() {
  if (menu_open_timer_id_ != 0) {
    g_source_remove(menu_open_timer_id_);
    menu_open_timer_id_ = 0;
  }
  if (watcher_watch_id_ != 0) {
    g_bus_unwatch_name(watcher_watch_id_);
    watcher_watch_id_ = 0;
  }
  if (name_owner_id_ != 0) {
    g_bus_unown_name(name_owner_id_);
    name_owner_id_ = 0;
  }
  if (connection_) {
    if (appearance_sub_id_ != 0) {
      g_dbus_connection_signal_unsubscribe(connection_, appearance_sub_id_);
      appearance_sub_id_ = 0;
    }
    if (sni_reg_id_ != 0) {
      g_dbus_connection_unregister_object(connection_, sni_reg_id_);
      sni_reg_id_ = 0;
    }
    if (menu_reg_id_ != 0) {
      g_dbus_connection_unregister_object(connection_, menu_reg_id_);
      menu_reg_id_ = 0;
    }
    g_dbus_connection_close_sync(connection_, nullptr, nullptr);
    g_clear_object(&connection_);
  }
  g_clear_pointer(&sni_node_info_, g_dbus_node_info_unref);
  g_clear_pointer(&menu_node_info_, g_dbus_node_info_unref);
}

void SniTray::RegisterWithWatcher() {
  if (!connection_ || service_name_.empty()) return;
  g_dbus_connection_call(
      connection_, kKdeWatcher, "/StatusNotifierWatcher", kKdeWatcher,
      "RegisterStatusNotifierItem", g_variant_new("(s)", service_name_.c_str()),
      nullptr, G_DBUS_CALL_FLAGS_NONE, 5000, nullptr, nullptr, nullptr);
}

void SniTray::OnBusNameAcquired(GDBusConnection*,
                                const gchar*,
                                gpointer user_data) {
  auto* self = static_cast<SniTray*>(user_data);
  if (self) {
    self->RegisterWithWatcher();
  }
}

void SniTray::OnWatcherAppeared(GDBusConnection*,
                                const gchar*,
                                const gchar* name_owner,
                                gpointer user_data) {
  auto* self = static_cast<SniTray*>(user_data);
  if (!self) return;
  const std::string owner = name_owner ? name_owner : "";
  if (!owner.empty() && owner != self->registered_watcher_owner_) {
    self->registered_watcher_owner_ = owner;
    self->RegisterWithWatcher();
  }
}

void SniTray::OnWatcherVanished(GDBusConnection*,
                                const gchar*,
                                gpointer user_data) {
  auto* self = static_cast<SniTray*>(user_data);
  if (self) {
    self->registered_watcher_owner_.clear();
  }
}

void SniTray::EmitSignal(const char* path,
                         const char* iface,
                         const char* name,
                         GVariant* params) {
  if (!connection_) {
    if (params) g_variant_unref(g_variant_ref_sink(params));
    return;
  }
  g_dbus_connection_emit_signal(connection_, nullptr, path, iface, name, params,
                                nullptr);
}

gboolean SniTray::OnMenuOpenSafetyTimeout(gpointer user_data) {
  auto* self = static_cast<SniTray*>(user_data);
  if (!self) return G_SOURCE_REMOVE;
  self->menu_open_timer_id_ = 0;
  self->menu_open_ = false;
  self->FlushDeferredUpdates();
  return G_SOURCE_REMOVE;
}

void SniTray::SetMenuOpen(bool open) {
  menu_open_ = open;
  if (menu_open_timer_id_ != 0) {
    g_source_remove(menu_open_timer_id_);
    menu_open_timer_id_ = 0;
  }
  if (open) {
    menu_open_timer_id_ =
        g_timeout_add_seconds(15, OnMenuOpenSafetyTimeout, this);
  } else {
    FlushDeferredUpdates();
  }
}

void SniTray::FlushDeferredUpdates() {
  if (pending_tooltip_emit_) {
    pending_tooltip_emit_ = false;
    EmitSignal(kSniObjectPath, kSniInterface, "NewToolTip", nullptr);
  }
  if (pending_layout_emit_) {
    pending_layout_emit_ = false;
    EmitSignal(kMenuObjectPath, kMenuInterface, "LayoutUpdated",
               g_variant_new("(ui)", menu_revision_, 0));
  }
}

void SniTray::SetTooltip(const std::string& tooltip) {
  if (tooltip_ == tooltip) return;
  tooltip_ = tooltip;
  if (menu_open_) {
    pending_tooltip_emit_ = true;
    return;
  }
  EmitSignal(kSniObjectPath, kSniInterface, "NewToolTip", nullptr);
}

void SniTray::SetMenu(const std::vector<TrayMenuItem>& items) {
  bool unchanged = (items.size() == menu_items_.size());
  if (unchanged) {
    for (size_t i = 0; i < items.size(); ++i) {
      const auto& a = items[i];
      const auto& b = menu_items_[i];
      if (a.key != b.key || a.label != b.label || a.disabled != b.disabled ||
          a.separator != b.separator) {
        unchanged = false;
        break;
      }
    }
  }
  if (unchanged) return;

  menu_items_ = items;
  ++menu_revision_;
  if (menu_open_) {
    pending_layout_emit_ = true;
    return;
  }
  EmitSignal(kMenuObjectPath, kMenuInterface, "LayoutUpdated",
             g_variant_new("(ui)", menu_revision_, 0));
}

void SniTray::OnSniMethodCall(GDBusConnection*,
                              const gchar*,
                              const gchar*,
                              const gchar*,
                              const gchar* method_name,
                              GVariant*,
                              GDBusMethodInvocation* invocation,
                              gpointer user_data) {
  auto* self = static_cast<SniTray*>(user_data);
  if (g_strcmp0(method_name, "Activate") == 0) {
    if (self && !self->menu_open_ && self->callbacks_.on_activate) {
      const int64_t now_us = g_get_monotonic_time();
      if (now_us - self->last_activate_us_ >= 250000) {
        self->last_activate_us_ = now_us;
        self->callbacks_.on_activate();
      }
    }
    g_dbus_method_invocation_return_value(invocation, nullptr);
    return;
  }
  if (g_strcmp0(method_name, "ContextMenu") == 0 ||
      g_strcmp0(method_name, "SecondaryActivate") == 0 ||
      g_strcmp0(method_name, "Scroll") == 0) {
    g_dbus_method_invocation_return_value(invocation, nullptr);
    return;
  }
  g_dbus_method_invocation_return_error(invocation, G_DBUS_ERROR,
                                        G_DBUS_ERROR_UNKNOWN_METHOD,
                                        "Unknown SNI method: %s", method_name);
}

GVariant* SniTray::OnSniGetProperty(GDBusConnection*,
                                    const gchar*,
                                    const gchar*,
                                    const gchar*,
                                    const gchar* property_name,
                                    GError** error,
                                    gpointer user_data) {
  auto* self = static_cast<SniTray*>(user_data);
  if (g_strcmp0(property_name, "Category") == 0) {
    return g_variant_new_string("ApplicationStatus");
  }
  if (g_strcmp0(property_name, "Id") == 0) {
    return g_variant_new_string(self->app_id_.c_str());
  }
  if (g_strcmp0(property_name, "Title") == 0) {
    return g_variant_new_string(self->title_.c_str());
  }
  if (g_strcmp0(property_name, "Status") == 0) {
    return g_variant_new_string("Active");
  }
  if (g_strcmp0(property_name, "WindowId") == 0) {
    return g_variant_new_int32(0);
  }
  if (g_strcmp0(property_name, "IconName") == 0 ||
      g_strcmp0(property_name, "OverlayIconName") == 0 ||
      g_strcmp0(property_name, "AttentionIconName") == 0 ||
      g_strcmp0(property_name, "AttentionMovieName") == 0 ||
      g_strcmp0(property_name, "XAyatanaLabel") == 0 ||
      g_strcmp0(property_name, "XAyatanaLabelGuide") == 0) {
    return g_variant_new_string("");
  }
  if (g_strcmp0(property_name, "IconPixmap") == 0) {
    return self->BuildIconPixmapVariant();
  }
  if (g_strcmp0(property_name, "OverlayIconPixmap") == 0 ||
      g_strcmp0(property_name, "AttentionIconPixmap") == 0) {
    return self->BuildEmptyIconPixmapVariant();
  }
  if (g_strcmp0(property_name, "ToolTip") == 0) {
    return g_variant_new("(s@a(iiay)ss)", "",
                         self->BuildEmptyIconPixmapVariant(),
                         self->title_.c_str(), self->tooltip_.c_str());
  }
  if (g_strcmp0(property_name, "ItemIsMenu") == 0) {
    return g_variant_new_boolean(TRUE);
  }
  if (g_strcmp0(property_name, "Menu") == 0) {
    return g_variant_new_object_path(kMenuObjectPath);
  }
  g_set_error(error, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_PROPERTY,
              "Unknown SNI property: %s", property_name);
  return nullptr;
}

GVariant* SniTray::BuildMenuPropertiesDict(const TrayMenuItem& item) const {
  GVariantBuilder props;
  g_variant_builder_init(&props, G_VARIANT_TYPE("a{sv}"));
  if (item.separator) {
    g_variant_builder_add(&props, "{sv}", "type",
                          g_variant_new_string("separator"));
    g_variant_builder_add(&props, "{sv}", "visible",
                          g_variant_new_boolean(TRUE));
  } else {
    g_variant_builder_add(&props, "{sv}", "type",
                          g_variant_new_string("standard"));
    g_variant_builder_add(&props, "{sv}", "label",
                          g_variant_new_string(item.label.c_str()));
    g_variant_builder_add(&props, "{sv}", "enabled",
                          g_variant_new_boolean(!item.disabled));
    g_variant_builder_add(&props, "{sv}", "visible",
                          g_variant_new_boolean(TRUE));
  }
  return g_variant_builder_end(&props);
}

GVariant* SniTray::BuildMenuLayoutItem(int32_t id,
                                       const TrayMenuItem& item,
                                       bool) const {
  GVariantBuilder empty_children;
  g_variant_builder_init(&empty_children, G_VARIANT_TYPE("av"));
  return g_variant_new("(i@a{sv}@av)", id, BuildMenuPropertiesDict(item),
                       g_variant_builder_end(&empty_children));
}

void SniTray::OnMenuMethodCall(GDBusConnection*,
                               const gchar*,
                               const gchar*,
                               const gchar*,
                               const gchar* method_name,
                               GVariant* parameters,
                               GDBusMethodInvocation* invocation,
                               gpointer user_data) {
  auto* self = static_cast<SniTray*>(user_data);

  if (g_strcmp0(method_name, "GetLayout") == 0) {
    int32_t parent_id = 0;
    int32_t recursion_depth = 0;
    g_autoptr(GVariantIter) prop_iter = nullptr;
    g_variant_get(parameters, "(iias)", &parent_id, &recursion_depth,
                  &prop_iter);

    if (parent_id == 0) {
      GVariantBuilder root_props;
      g_variant_builder_init(&root_props, G_VARIANT_TYPE("a{sv}"));
      g_variant_builder_add(&root_props, "{sv}", "children-display",
                            g_variant_new_string("submenu"));

      GVariantBuilder children;
      g_variant_builder_init(&children, G_VARIANT_TYPE("av"));
      if (recursion_depth != 0) {
        for (size_t i = 0; i < self->menu_items_.size(); ++i) {
          GVariant* child = self->BuildMenuLayoutItem(
              static_cast<int32_t>(i + 1), self->menu_items_[i], false);
          g_variant_builder_add(&children, "v", child);
        }
      }
      GVariant* root = g_variant_new("(i@a{sv}@av)", 0,
                                     g_variant_builder_end(&root_props),
                                     g_variant_builder_end(&children));
      g_dbus_method_invocation_return_value(
          invocation, g_variant_new("(u@*)", self->menu_revision_, root));
      return;
    }

    if (parent_id >= 1 &&
        static_cast<size_t>(parent_id) <= self->menu_items_.size()) {
      GVariant* node = self->BuildMenuLayoutItem(
          parent_id, self->menu_items_[static_cast<size_t>(parent_id - 1)],
          false);
      g_dbus_method_invocation_return_value(
          invocation, g_variant_new("(u@*)", self->menu_revision_, node));
      return;
    }

    GVariantBuilder empty_props;
    g_variant_builder_init(&empty_props, G_VARIANT_TYPE("a{sv}"));
    GVariantBuilder empty_children;
    g_variant_builder_init(&empty_children, G_VARIANT_TYPE("av"));
    GVariant* empty_node = g_variant_new("(i@a{sv}@av)", parent_id,
                                         g_variant_builder_end(&empty_props),
                                         g_variant_builder_end(&empty_children));
    g_dbus_method_invocation_return_value(
        invocation, g_variant_new("(u@*)", self->menu_revision_, empty_node));
    return;
  }

  if (g_strcmp0(method_name, "GetGroupProperties") == 0) {
    g_autoptr(GVariantIter) ids = nullptr;
    g_autoptr(GVariantIter) props = nullptr;
    g_variant_get(parameters, "(aias)", &ids, &props);

    GVariantBuilder out;
    g_variant_builder_init(&out, G_VARIANT_TYPE("a(ia{sv})"));
    int32_t id = 0;
    while (g_variant_iter_next(ids, "i", &id)) {
      if (id == 0) {
        GVariantBuilder root_props;
        g_variant_builder_init(&root_props, G_VARIANT_TYPE("a{sv}"));
        g_variant_builder_add(&root_props, "{sv}", "children-display",
                              g_variant_new_string("submenu"));
        g_variant_builder_add(&out, "(i@a{sv})", 0,
                              g_variant_builder_end(&root_props));
      } else if (id >= 1 &&
                 static_cast<size_t>(id) <= self->menu_items_.size()) {
        g_variant_builder_add(
            &out, "(i@a{sv})", id,
            self->BuildMenuPropertiesDict(
                self->menu_items_[static_cast<size_t>(id - 1)]));
      }
    }
    g_dbus_method_invocation_return_value(
        invocation, g_variant_new("(@a(ia{sv}))", g_variant_builder_end(&out)));
    return;
  }

  if (g_strcmp0(method_name, "GetProperty") == 0) {
    int32_t id = 0;
    const gchar* name = nullptr;
    g_variant_get(parameters, "(i&s)", &id, &name);
    if (id == 0 && g_strcmp0(name, "children-display") == 0) {
      g_dbus_method_invocation_return_value(
          invocation, g_variant_new("(v)", g_variant_new_string("submenu")));
      return;
    }
    if (id >= 1 && static_cast<size_t>(id) <= self->menu_items_.size()) {
      const auto& item = self->menu_items_[static_cast<size_t>(id - 1)];
      if (g_strcmp0(name, "type") == 0) {
        g_dbus_method_invocation_return_value(
            invocation,
            g_variant_new("(v)", g_variant_new_string(
                                     item.separator ? "separator" : "standard")));
        return;
      }
      if (g_strcmp0(name, "label") == 0) {
        g_dbus_method_invocation_return_value(
            invocation,
            g_variant_new("(v)", g_variant_new_string(item.label.c_str())));
        return;
      }
      if (g_strcmp0(name, "enabled") == 0) {
        g_dbus_method_invocation_return_value(
            invocation,
            g_variant_new("(v)", g_variant_new_boolean(!item.disabled)));
        return;
      }
      if (g_strcmp0(name, "visible") == 0) {
        g_dbus_method_invocation_return_value(
            invocation, g_variant_new("(v)", g_variant_new_boolean(TRUE)));
        return;
      }
    }
    g_dbus_method_invocation_return_error(
        invocation, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_PROPERTY,
        "Unknown menu property %s for id %d", name ? name : "", id);
    return;
  }

  if (g_strcmp0(method_name, "Event") == 0) {
    int32_t id = 0;
    const gchar* event_id = nullptr;
    g_autoptr(GVariant) data = nullptr;
    uint32_t timestamp = 0;
    g_variant_get(parameters, "(i&svu)", &id, &event_id, &data, &timestamp);

    if (id == 0 && g_strcmp0(event_id, "opened") == 0) {
      self->SetMenuOpen(true);
    } else if (id == 0 && g_strcmp0(event_id, "closed") == 0) {
      self->SetMenuOpen(false);
    } else if (g_strcmp0(event_id, "clicked") == 0 && id >= 1 &&
               static_cast<size_t>(id) <= self->menu_items_.size()) {
      const auto item = self->menu_items_[static_cast<size_t>(id - 1)];
      if (!item.separator && !item.disabled && !item.key.empty() &&
          self->callbacks_.on_menu_click) {
        self->callbacks_.on_menu_click(item.key);
      }
    }
    g_dbus_method_invocation_return_value(invocation, nullptr);
    return;
  }

  if (g_strcmp0(method_name, "EventGroup") == 0) {
    g_autoptr(GVariantIter) events = nullptr;
    g_variant_get(parameters, "(a(isvu))", &events);
    int32_t id = 0;
    const gchar* event_id = nullptr;
    GVariant* data = nullptr;
    uint32_t timestamp = 0;
    while (g_variant_iter_next(events, "(i&svu)", &id, &event_id, &data,
                               &timestamp)) {
      if (data) g_variant_unref(data);
      if (id == 0 && g_strcmp0(event_id, "opened") == 0) {
        self->SetMenuOpen(true);
      } else if (id == 0 && g_strcmp0(event_id, "closed") == 0) {
        self->SetMenuOpen(false);
      } else if (g_strcmp0(event_id, "clicked") == 0 && id >= 1 &&
                 static_cast<size_t>(id) <= self->menu_items_.size()) {
        const auto item = self->menu_items_[static_cast<size_t>(id - 1)];
        if (!item.separator && !item.disabled && !item.key.empty() &&
            self->callbacks_.on_menu_click) {
          self->callbacks_.on_menu_click(item.key);
        }
      }
    }
    GVariantBuilder errs;
    g_variant_builder_init(&errs, G_VARIANT_TYPE("ai"));
    g_dbus_method_invocation_return_value(
        invocation, g_variant_new("(@ai)", g_variant_builder_end(&errs)));
    return;
  }

  if (g_strcmp0(method_name, "AboutToShow") == 0) {
    g_dbus_method_invocation_return_value(invocation,
                                          g_variant_new("(b)", FALSE));
    return;
  }

  if (g_strcmp0(method_name, "AboutToShowGroup") == 0) {
    GVariantBuilder updates;
    GVariantBuilder errs;
    g_variant_builder_init(&updates, G_VARIANT_TYPE("ai"));
    g_variant_builder_init(&errs, G_VARIANT_TYPE("ai"));
    g_dbus_method_invocation_return_value(
        invocation, g_variant_new("(@ai@ai)", g_variant_builder_end(&updates),
                                  g_variant_builder_end(&errs)));
    return;
  }

  g_dbus_method_invocation_return_error(invocation, G_DBUS_ERROR,
                                        G_DBUS_ERROR_UNKNOWN_METHOD,
                                        "Unknown menu method: %s", method_name);
}

GVariant* SniTray::OnMenuGetProperty(GDBusConnection*,
                                     const gchar*,
                                     const gchar*,
                                     const gchar*,
                                     const gchar* property_name,
                                     GError** error,
                                     gpointer) {
  if (g_strcmp0(property_name, "Version") == 0) {
    return g_variant_new_uint32(3);
  }
  if (g_strcmp0(property_name, "TextDirection") == 0) {
    return g_variant_new_string("ltr");
  }
  if (g_strcmp0(property_name, "Status") == 0) {
    return g_variant_new_string("normal");
  }
  if (g_strcmp0(property_name, "IconThemePath") == 0) {
    GVariantBuilder b;
    g_variant_builder_init(&b, G_VARIANT_TYPE("as"));
    return g_variant_builder_end(&b);
  }
  g_set_error(error, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_PROPERTY,
              "Unknown dbusmenu property: %s", property_name);
  return nullptr;
}

}  // namespace unifycloud::tray
