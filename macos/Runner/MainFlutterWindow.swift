import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var windowChannel: FlutterMethodChannel?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    let channel = FlutterMethodChannel(
      name: "dev.leonardobani.unifycloud/macos_window",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "showAndActivate" {
        NSApp.setActivationPolicy(.regular)
        self?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        result(nil)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    self.windowChannel = channel

    let args = CommandLine.arguments
    let startHidden = args.contains("--background") ||
      args.contains("--minimized") ||
      args.contains("--sync-once")
    if startHidden {
      self.orderOut(nil)
    }

    super.awakeFromNib()
  }
}
