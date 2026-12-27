import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  private var isSupervised: Bool {
    let args = CommandLine.arguments
    return args.contains("--ipc-port") ||
      args.contains(where: { $0.hasPrefix("--ipc-port=") }) ||
      args.contains("--sync-once")
  }

  private var isStartHidden: Bool {
    let args = CommandLine.arguments
    return args.contains("--background") ||
      args.contains("--minimized") ||
      args.contains("--sync-once")
  }

  override func applicationDidFinishLaunching(_ notification: Notification) {
    if isStartHidden {
      NSApp.setActivationPolicy(.accessory)
    }
    super.applicationDidFinishLaunching(notification)
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return !(isSupervised || isStartHidden)
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
