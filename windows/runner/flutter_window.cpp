#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>
#include <string>
#include <cstring>

#include "flutter/generated_plugin_registrant.h"

namespace {
constexpr char kDeepLinksChannelName[] =
    "dev.leonardobani.unifycloud/deep_links";
constexpr DWORD kMaxDeepLinkBytes = 8192;
}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project,
                             bool start_hidden)
    : project_(project), start_hidden_(start_hidden) {}

FlutterWindow::~FlutterWindow() {}

void FlutterWindow::BringToFront(HWND hwnd) {
  if (::IsIconic(hwnd)) {
    ::ShowWindow(hwnd, SW_RESTORE);
  } else {
    ::ShowWindow(hwnd, SW_SHOW);
  }
  ::SetForegroundWindow(hwnd);
}

void FlutterWindow::DispatchDeepLink(const std::string& url) {
  if (url.empty()) {
    return;
  }
  if (deep_link_listener_ready_ && deep_links_channel_) {
    deep_links_channel_->InvokeMethod(
        "onDeepLink", std::make_unique<flutter::EncodableValue>(url));
  } else {
    pending_deep_link_ = url;
  }
}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());

  deep_links_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), kDeepLinksChannelName,
          &flutter::StandardMethodCodec::GetInstance());
  deep_links_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "getInitialLink") {
          deep_link_listener_ready_ = true;
          if (!pending_deep_link_.empty()) {
            std::string initial = std::move(pending_deep_link_);
            pending_deep_link_.clear();
            result->Success(flutter::EncodableValue(initial));
          } else {
            result->Success();
          }
          return;
        }
        result->NotImplemented();
      });

  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([this]() {
    if (!start_hidden_) {
      this->Show();
    }
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (deep_links_channel_) {
    deep_links_channel_->SetMethodCallHandler(nullptr);
    deep_links_channel_ = nullptr;
  }
  deep_link_listener_ready_ = false;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
    case WM_COPYDATA: {
      const auto* cds = reinterpret_cast<const COPYDATASTRUCT*>(lparam);
      if (cds != nullptr) {
        if (cds->dwData == kActivateWindowMagic) {
          BringToFront(hwnd);
          return TRUE;
        }
        if (cds->dwData == kDeepLinkMagic && cds->lpData != nullptr &&
            cds->cbData > 0 && cds->cbData <= kMaxDeepLinkBytes) {
          std::string url(static_cast<const char*>(cds->lpData),
                          static_cast<size_t>(cds->cbData));
          while (!url.empty() && url.back() == '\0') {
            url.pop_back();
          }
          bool valid = !url.empty();
          for (unsigned char ch : url) {
            if (ch < 0x20 || ch == 0x7F) {
              valid = false;
              break;
            }
          }
          if (valid) {
            const bool is_http =
                (url.size() >= 8 && _strnicmp(url.c_str(), "https://", 8) == 0) ||
                (url.size() >= 7 && _strnicmp(url.c_str(), "http://", 7) == 0);
            if (is_http) {
              BringToFront(hwnd);
              DispatchDeepLink(url);
              return TRUE;
            }
          }
          return FALSE;
        }
      }
      break;
    }
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
