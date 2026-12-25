#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>
#include <string>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Magic COPYDATASTRUCT::dwData identifiers for single-instance IPC.
  static constexpr ULONG_PTR kActivateWindowMagic = 0x55434143;  // 'UCAC'
  static constexpr ULONG_PTR kDeepLinkMagic = 0x5543444C;        // 'UCDL'

  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project,
                         bool start_hidden = false);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  void DispatchDeepLink(const std::string& url);
  void BringToFront(HWND hwnd);

  // The project to run.
  flutter::DartProject project_;
  bool start_hidden_ = false;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      deep_links_channel_;
  std::string pending_deep_link_;
  bool deep_link_listener_ready_ = false;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
