#ifndef UNIFYCLOUD_SNI_TRAY_H_
#define UNIFYCLOUD_SNI_TRAY_H_

#include <gio/gio.h>

#include <cstdint>
#include <functional>
#include <string>
#include <vector>

namespace unifycloud::tray {

struct TrayMenuItem {
  std::string key;
  std::string label;
  bool disabled = false;
  bool separator = false;
};

struct SniTrayCallbacks {
  std::function<void()> on_activate;
  std::function<void(const std::string& key)> on_menu_click;
};

class SniTray {
 public:
  SniTray(std::string app_id,
          std::string title,
          std::string icon_png_path,
          SniTrayCallbacks callbacks);
  ~SniTray();

  SniTray(const SniTray&) = delete;
  SniTray& operator=(const SniTray&) = delete;

  bool Initialize();
  void Shutdown();

  void SetTooltip(const std::string& tooltip);
  void SetMenu(const std::vector<TrayMenuItem>& items);

 private:
  static void OnBusNameAcquired(GDBusConnection* conn,
                                const gchar* name,
                                gpointer user_data);
  static void OnWatcherAppeared(GDBusConnection* conn,
                                const gchar* name,
                                const gchar* name_owner,
                                gpointer user_data);
  static void OnWatcherVanished(GDBusConnection* conn,
                                const gchar* name,
                                gpointer user_data);
  static void OnSniMethodCall(GDBusConnection* conn,
                              const gchar* sender,
                              const gchar* object_path,
                              const gchar* interface_name,
                              const gchar* method_name,
                              GVariant* parameters,
                              GDBusMethodInvocation* invocation,
                              gpointer user_data);
  static GVariant* OnSniGetProperty(GDBusConnection* conn,
                                    const gchar* sender,
                                    const gchar* object_path,
                                    const gchar* interface_name,
                                    const gchar* property_name,
                                    GError** error,
                                    gpointer user_data);
  static void OnMenuMethodCall(GDBusConnection* conn,
                               const gchar* sender,
                               const gchar* object_path,
                               const gchar* interface_name,
                               const gchar* method_name,
                               GVariant* parameters,
                               GDBusMethodInvocation* invocation,
                               gpointer user_data);
  static GVariant* OnMenuGetProperty(GDBusConnection* conn,
                                     const gchar* sender,
                                     const gchar* object_path,
                                     const gchar* interface_name,
                                     const gchar* property_name,
                                     GError** error,
                                     gpointer user_data);
  static void OnPortalSettingChanged(GDBusConnection* conn,
                                     const gchar* sender_name,
                                     const gchar* object_path,
                                     const gchar* interface_name,
                                     const gchar* signal_name,
                                     GVariant* parameters,
                                     gpointer user_data);
  static gboolean OnMenuOpenSafetyTimeout(gpointer user_data);

  bool LoadIconPng(const std::string& path);
  bool ShouldUseTemplateIcon() const;
  void InitAppearanceWatch();
  void ApplyColorSchemeVariant(GVariant* value);
  GVariant* BuildIconPixmapVariant() const;
  GVariant* BuildEmptyIconPixmapVariant() const;
  GVariant* BuildMenuLayoutItem(int32_t id,
                                const TrayMenuItem& item,
                                bool include_children) const;
  GVariant* BuildMenuPropertiesDict(const TrayMenuItem& item) const;
  void RegisterWithWatcher();
  void EmitSignal(const char* path,
                  const char* iface,
                  const char* name,
                  GVariant* params);
  void FlushDeferredUpdates();
  void SetMenuOpen(bool open);

  std::string app_id_;
  std::string title_;
  std::string icon_png_path_;
  SniTrayCallbacks callbacks_;

  std::vector<uint8_t> raw_rgba_;
  int icon_width_ = 0;
  int icon_height_ = 0;
  bool use_template_icon_ = false;
  uint32_t color_scheme_ = 0;  // 0=no-pref, 1=dark, 2=light

  std::string tooltip_;
  std::vector<TrayMenuItem> menu_items_;
  uint32_t menu_revision_ = 1;
  bool menu_open_ = false;
  bool pending_tooltip_emit_ = false;
  bool pending_layout_emit_ = false;
  guint menu_open_timer_id_ = 0;
  int64_t last_activate_us_ = 0;

  std::string service_name_;
  std::string registered_watcher_owner_;
  GDBusConnection* connection_ = nullptr;
  GDBusNodeInfo* sni_node_info_ = nullptr;
  GDBusNodeInfo* menu_node_info_ = nullptr;
  guint sni_reg_id_ = 0;
  guint menu_reg_id_ = 0;
  guint name_owner_id_ = 0;
  guint watcher_watch_id_ = 0;
  guint appearance_sub_id_ = 0;
};

}  // namespace unifycloud::tray

#endif  // UNIFYCLOUD_SNI_TRAY_H_
