import Cocoa
import Darwin
import Foundation
import Security

// Bind POSIX flock(2) directly so Swift does not resolve Darwin.flock to C's `struct flock`.
@_silgen_name("flock")
private func sysFlock(_ fd: Int32, _ operation: Int32) -> Int32

private let appId = "dev.leonardobani.unifycloud"
private let uiBinaryName = "unifycloud-ui"
private let bootSyncGraceMs: Int64 = 10 * 1000
private let syncTimerIntervalSec: TimeInterval = 15.0
private let quitFallbackTimeoutSec: TimeInterval = 5.0
private let maxIpcLineBytes = 64 * 1024

private struct TrayMenuItemDescriptor {
  var key: String
  var label: String
  var disabled: Bool
  var separator: Bool
}

private struct TrayPersistedState {
  var existsOnDisk: Bool = false
  var minimizeToTray: Bool = true
  var nextSyncDueMs: Int64 = 0
  var tooltip: String = "UnifyCloud - Cloud Storage Manager"
  var showLabel: String = "Show UnifyCloud"
  var hideLabel: String = "Hide to system tray"
  var statusIdleLine: String = "Status: Idle (No active transfers)"
  var quitLabel: String = "Quit UnifyCloud"

  func buildIdleMenu() -> [TrayMenuItemDescriptor] {
    return [
      TrayMenuItemDescriptor(key: "show_window", label: showLabel, disabled: false, separator: false),
      TrayMenuItemDescriptor(key: "hide_window", label: hideLabel, disabled: true, separator: false),
      TrayMenuItemDescriptor(key: "", label: "", disabled: true, separator: true),
      TrayMenuItemDescriptor(key: "status", label: statusIdleLine, disabled: true, separator: false),
      TrayMenuItemDescriptor(key: "", label: "", disabled: true, separator: true),
      TrayMenuItemDescriptor(key: "exit_app", label: quitLabel, disabled: false, separator: false),
    ]
  }
}

private func resolveCacheDir() -> URL {
  let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
    ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Caches", isDirectory: true)
  return base.appendingPathComponent(appId, isDirectory: true)
}

private func loadPersistedState(from url: URL) -> TrayPersistedState {
  var state = TrayPersistedState()
  guard let data = try? Data(contentsOf: url),
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
    return state
  }
  state.existsOnDisk = true
  if let minimize = obj["minimize_to_tray"] as? Bool {
    state.minimizeToTray = minimize
  }
  if let dueNum = obj["next_sync_due_ms"] as? NSNumber {
    let val = dueNum.int64Value
    if val >= 0 {
      state.nextSyncDueMs = val
    }
  }
  if let s = obj["tooltip"] as? String, !s.isEmpty { state.tooltip = s }
  if let s = obj["show_label"] as? String, !s.isEmpty { state.showLabel = s }
  if let s = obj["hide_label"] as? String, !s.isEmpty { state.hideLabel = s }
  if let s = obj["status_idle_line"] as? String, !s.isEmpty { state.statusIdleLine = s }
  if let s = obj["quit_label"] as? String, !s.isEmpty { state.quitLabel = s }
  return state
}

private func savePersistedState(_ state: TrayPersistedState, to url: URL) {
  let fm = FileManager.default
  let dir = url.deletingLastPathComponent()
  try? fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
  let payload: [String: Any] = [
    "minimize_to_tray": state.minimizeToTray,
    "next_sync_due_ms": state.nextSyncDueMs,
    "tooltip": state.tooltip,
    "show_label": state.showLabel,
    "hide_label": state.hideLabel,
    "status_idle_line": state.statusIdleLine,
    "quit_label": state.quitLabel,
  ]
  guard let data = try? JSONSerialization.data(withJSONObject: payload, options: []) else {
    return
  }
  var withNewline = data
  withNewline.append(0x0A)
  let tmp = dir.appendingPathComponent("tray_state.json.tmp.\(getpid())")
  do {
    try withNewline.write(to: tmp, options: .atomic)
    chmod(tmp.path, 0o600)
    if fm.fileExists(atPath: url.path) {
      _ = try fm.replaceItemAt(url, withItemAt: tmp)
    } else {
      try fm.moveItem(at: tmp, to: url)
    }
    chmod(url.path, 0o600)
  } catch {
    try? fm.removeItem(at: tmp)
  }
}

private func generateHexToken() -> String {
  var bytes = [UInt8](repeating: 0, count: 32)
  let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
  if status != errSecSuccess {
    var rng = SystemRandomNumberGenerator()
    for i in 0..<bytes.count {
      bytes[i] = UInt8.random(in: 0...255, using: &rng)
    }
  }
  return bytes.map { String(format: "%02x", $0) }.joined()
}

private func constantTimeEquals(_ a: String, _ b: String) -> Bool {
  let ab = Array(a.utf8)
  let bb = Array(b.utf8)
  guard ab.count == bb.count else { return false }
  var diff: UInt8 = 0
  for i in 0..<ab.count {
    diff |= ab[i] ^ bb[i]
  }
  return diff == 0
}

private func currentUnixEpochMs() -> Int64 {
  return Int64(Date().timeIntervalSince1970 * 1000.0)
}

private func syncBackoffMs(level: Int) -> Int64 {
  if level <= 0 { return 0 }
  if level == 1 { return 60 * 1000 }
  if level == 2 { return 120 * 1000 }
  return 300 * 1000
}

private final class LoopbackIpcServer {
  let authToken: String = generateHexToken()
  private(set) var port: UInt16 = 0

  var onState: (([String: Any]) -> Void)?
  var onHibernateReady: (() -> Void)?
  var onQuitAll: (() -> Void)?

  private let queue = DispatchQueue(label: "dev.leonardobani.unifycloud.ipc")
  private let fdLock = NSLock()
  private var listenFd: Int32 = -1
  private var clientFd: Int32 = -1
  private var stopping = false

  var hasClient: Bool {
    fdLock.lock()
    defer { fdLock.unlock() }
    return clientFd >= 0
  }

  private func getClientFd() -> Int32 {
    fdLock.lock()
    defer { fdLock.unlock() }
    return clientFd
  }

  private func setClientFd(_ fd: Int32) -> Int32 {
    fdLock.lock()
    defer { fdLock.unlock() }
    let prev = clientFd
    clientFd = fd
    return prev
  }

  private func clearClientFd(ifMatches fd: Int32) {
    fdLock.lock()
    if clientFd == fd {
      clientFd = -1
    }
    fdLock.unlock()
  }

  func start() -> Bool {
    stop()
    stopping = false

    let fd = Darwin.socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
    guard fd >= 0 else { return false }

    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = 0
    addr.sin_addr.s_addr = UInt32(INADDR_LOOPBACK).bigEndian

    let bindOk = withUnsafePointer(to: &addr) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
      }
    }
    guard bindOk else {
      Darwin.close(fd)
      return false
    }

    var boundAddr = sockaddr_in()
    var boundLen = socklen_t(MemoryLayout<sockaddr_in>.size)
    let nameOk = withUnsafeMutablePointer(to: &boundAddr) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        Darwin.getsockname(fd, $0, &boundLen) == 0
      }
    }
    guard nameOk else {
      Darwin.close(fd)
      return false
    }
    port = UInt16(bigEndian: boundAddr.sin_port)

    guard Darwin.listen(fd, 4) == 0 else {
      Darwin.close(fd)
      port = 0
      return false
    }

    fdLock.lock()
    listenFd = fd
    fdLock.unlock()
    queue.async { [weak self] in
      self?.acceptLoop()
    }
    return true
  }

  func stop() {
    stopping = true
    fdLock.lock()
    let lfd = listenFd
    listenFd = -1
    let active = clientFd
    clientFd = -1
    fdLock.unlock()
    if lfd >= 0 {
      Darwin.shutdown(lfd, SHUT_RDWR)
      Darwin.close(lfd)
    }
    if active >= 0 {
      Darwin.shutdown(active, SHUT_RDWR)
      Darwin.close(active)
    }
    port = 0
  }

  private func acceptLoop() {
    while !stopping {
      fdLock.lock()
      let lfd = listenFd
      fdLock.unlock()
      if lfd < 0 { break }
      var peer = sockaddr_in()
      var peerLen = socklen_t(MemoryLayout<sockaddr_in>.size)
      let fd = withUnsafeMutablePointer(to: &peer) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
          Darwin.accept(lfd, $0, &peerLen)
        }
      }
      if fd < 0 {
        if stopping { break }
        continue
      }
      var one: Int32 = 1
      _ = setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, socklen_t(MemoryLayout<Int32>.size))
      _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
      handleClient(fd)
    }
  }

  private func handleClient(_ fd: Int32) {
    var buffer = Data()
    var chunk = [UInt8](repeating: 0, count: 4096)
    var authed = false
    var protocolError = false

    // Guard against unauthenticated slow-loris local connections.
    var authTimeout = timeval(tv_sec: 3, tv_usec: 0)
    _ = setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &authTimeout, socklen_t(MemoryLayout<timeval>.size))

    while !stopping && !protocolError {
      let n = Darwin.recv(fd, &chunk, chunk.count, 0)
      if n <= 0 { break }
      buffer.append(contentsOf: chunk[0..<n])
      if buffer.count > maxIpcLineBytes * 4 {
        protocolError = true
        break
      }

      while let nl = buffer.firstIndex(of: 0x0A) {
        let lineData = buffer.subdata(in: buffer.startIndex..<nl)
        buffer.removeSubrange(buffer.startIndex...nl)
        if lineData.count > maxIpcLineBytes {
          buffer.removeAll()
          protocolError = true
          break
        }
        guard let line = String(data: lineData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !line.isEmpty,
              let jsonData = line.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: jsonData)) as? [String: Any],
              let type = obj["type"] as? String else {
          continue
        }

        if !authed {
          guard type == "auth",
                let token = obj["token"] as? String,
                constantTimeEquals(token, authToken) else {
            Darwin.shutdown(fd, SHUT_RDWR)
            Darwin.close(fd)
            return
          }
          authed = true
          var noTimeout = timeval(tv_sec: 0, tv_usec: 0)
          _ = setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &noTimeout, socklen_t(MemoryLayout<timeval>.size))
          let prev = setClientFd(fd)
          if prev >= 0 && prev != fd {
            Darwin.shutdown(prev, SHUT_RDWR)
            Darwin.close(prev)
          }
          continue
        }

        DispatchQueue.main.async { [weak self] in
          guard let self = self else { return }
          switch type {
          case "state":
            self.onState?(obj)
          case "hibernate_ready":
            self.onHibernateReady?()
          case "quit_all":
            self.onQuitAll?()
          default:
            break
          }
        }
      }
    }

    clearClientFd(ifMatches: fd)
    Darwin.close(fd)
  }

  private func send(_ dict: [String: Any]) -> Bool {
    let fd = getClientFd()
    guard fd >= 0,
          var data = try? JSONSerialization.data(withJSONObject: dict, options: []) else {
      return false
    }
    data.append(0x0A)
    return data.withUnsafeBytes { rawBuf in
      guard let ptr = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
        return false
      }
      var sent = 0
      while sent < data.count {
        let n = Darwin.send(fd, ptr.advanced(by: sent), data.count - sent, 0)
        if n <= 0 { return false }
        sent += n
      }
      return true
    }
  }

  @discardableResult func sendShow() -> Bool { send(["type": "show"]) }
  @discardableResult func sendHide() -> Bool { send(["type": "hide"]) }
  @discardableResult func sendOpenUrl(_ url: String) -> Bool { send(["type": "open_url", "url": url]) }
  @discardableResult func sendQuit() -> Bool { send(["type": "quit"]) }
}

private final class TraySupervisorDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
  private let selfExe: String
  private let uiExe: String
  private let stateUrl: URL
  private var state: TrayPersistedState

  private let ipc = LoopbackIpcServer()
  private var statusItem: NSStatusItem?
  private let menu = NSMenu()
  private var menuItems: [TrayMenuItemDescriptor] = []
  private var menuOpen = false
  private var pendingMenuRebuild = false
  private var menuOpenSafetyTimer: Timer?

  private var childProcess: Process?
  private var syncTimer: Timer?
  private var quitFallbackTimer: Timer?
  private var wakeObserver: NSObjectProtocol?
  private var sigtermSource: DispatchSourceSignal?
  private var sigintSource: DispatchSourceSignal?

  private var startHidden = false
  private var quittingSupervisor = false
  private var expectedHibernate = false
  private var expectedQuitAll = false
  private var syncOnceActive = false
  private var bootstrapSyncAttempted = false
  private var startedAtMs: Int64 = currentUnixEpochMs()
  private var nextSyncRetryAfterMs: Int64 = 0
  private var syncLaunchDueSnapshotMs: Int64 = 0
  private var syncBackoffLevel: Int = 0
  private var pendingUrl: String?
  private var lockFd: Int32 = -1

  override init() {
    let exePath = CommandLine.arguments[0]
    let resolved = (Bundle.main.executableURL?.path ?? URL(fileURLWithPath: exePath).standardizedFileURL.path)
    self.selfExe = resolved
    let macosDir = URL(fileURLWithPath: resolved).deletingLastPathComponent()
    self.uiExe = macosDir.appendingPathComponent(uiBinaryName).path
    self.stateUrl = resolveCacheDir().appendingPathComponent("tray_state.json")
    self.state = loadPersistedState(from: stateUrl)
    super.init()
  }

  private func acquireSingleInstanceLock() -> Bool {
    let cacheDir = resolveCacheDir()
    try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let lockPath = cacheDir.appendingPathComponent("supervisor.lock").path
    let fd = Darwin.open(lockPath, O_CREAT | O_RDWR, 0o600)
    guard fd >= 0 else { return true }
    if sysFlock(fd, LOCK_EX | LOCK_NB) != 0 {
      Darwin.close(fd)
      return false
    }
    lockFd = fd
    return true
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    let args = Array(CommandLine.arguments.dropFirst())
    startHidden = args.contains("--background") || args.contains("--minimized")
    let cliUrl = args.first(where: {
      let lower = $0.lowercased()
      return lower.hasPrefix("https://") || lower.hasPrefix("http://")
    })

    if !acquireSingleInstanceLock() {
      NSApp.terminate(nil)
      return
    }

    NSApp.setActivationPolicy(.accessory)
    startedAtMs = currentUnixEpochMs()

    ipc.onState = { [weak self] obj in self?.handleIpcState(obj) }
    ipc.onHibernateReady = { [weak self] in self?.expectedHibernate = true }
    ipc.onQuitAll = { [weak self] in
      self?.expectedQuitAll = true
      self?.quittingSupervisor = true
    }
    _ = ipc.start()

    setupStatusItem()
    menuItems = state.buildIdleMenu()
    rebuildMenu()

    syncTimer = Timer.scheduledTimer(withTimeInterval: syncTimerIntervalSec, repeats: true) { [weak self] _ in
      self?.onSyncTimerTick()
    }
    wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.didWakeNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      DispatchQueue.main.asyncAfter(deadline: .now() + 10.0) {
        self?.onSyncTimerTick()
      }
    }

    installSignalHandlers()

    if !startHidden || cliUrl != nil {
      showOrSpawnUi(url: cliUrl)
    }
  }

  private func installSignalHandlers() {
    Darwin.signal(SIGTERM, SIG_IGN)
    Darwin.signal(SIGINT, SIG_IGN)

    let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
    term.setEventHandler { [weak self] in self?.beginQuit() }
    term.resume()
    sigtermSource = term

    let intr = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
    intr.setEventHandler { [weak self] in self?.beginQuit() }
    intr.resume()
    sigintSource = intr
  }

  private func setupStatusItem() {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    if let button = item.button {
      if let icon = loadTrayIconImage() {
        icon.isTemplate = true
        icon.size = NSSize(width: 18, height: 18)
        button.image = icon
      } else {
        button.title = "UC"
      }
      button.toolTip = state.tooltip
    }
    menu.autoenablesItems = false
    menu.delegate = self
    item.menu = menu
    statusItem = item
  }

  private func loadTrayIconImage() -> NSImage? {
    let bundleUrl = Bundle.main.bundleURL
    let candidates = [
      bundleUrl.appendingPathComponent("Contents/Frameworks/App.framework/Resources/flutter_assets/assets/icons/tray_icon.png"),
      bundleUrl.appendingPathComponent("Contents/Resources/flutter_assets/assets/icons/tray_icon.png"),
    ]
    for url in candidates where FileManager.default.fileExists(atPath: url.path) {
      if let img = NSImage(contentsOf: url) {
        return img
      }
    }
    return nil
  }

  private func rebuildMenu() {
    if menuOpen {
      pendingMenuRebuild = true
      return
    }
    pendingMenuRebuild = false
    menu.removeAllItems()
    for desc in menuItems {
      if desc.separator {
        menu.addItem(NSMenuItem.separator())
      } else {
        let item = NSMenuItem(title: desc.label, action: #selector(handleMenuAction(_:)), keyEquivalent: "")
        item.target = self
        item.isEnabled = !desc.disabled
        item.representedObject = desc.key
        menu.addItem(item)
      }
    }
  }

  func menuWillOpen(_ menu: NSMenu) {
    menuOpen = true
    menuOpenSafetyTimer?.invalidate()
    menuOpenSafetyTimer = Timer.scheduledTimer(withTimeInterval: 15.0, repeats: false) { [weak self] _ in
      guard let self = self else { return }
      self.menuOpen = false
      if self.pendingMenuRebuild {
        self.rebuildMenu()
      }
    }
  }

  func menuDidClose(_ menu: NSMenu) {
    menuOpenSafetyTimer?.invalidate()
    menuOpenSafetyTimer = nil
    menuOpen = false
    if pendingMenuRebuild {
      rebuildMenu()
    }
  }

  @objc private func handleMenuAction(_ sender: NSMenuItem) {
    guard let key = sender.representedObject as? String else { return }
    switch key {
    case "show_window":
      showOrSpawnUi(url: nil)
    case "hide_window":
      if childProcess != nil && ipc.hasClient {
        ipc.sendHide()
      }
    case "exit_app":
      beginQuit()
    default:
      break
    }
  }

  private func handleIpcState(_ obj: [String: Any]) {
    var shouldPersist = false
    if let tooltip = obj["tooltip"] as? String {
      statusItem?.button?.toolTip = tooltip
    }
    if let rawMenu = obj["menu"] as? [[String: Any]] {
      var parsed: [TrayMenuItemDescriptor] = []
      for entry in rawMenu {
        parsed.append(TrayMenuItemDescriptor(
          key: entry["key"] as? String ?? "",
          label: entry["label"] as? String ?? "",
          disabled: entry["disabled"] as? Bool ?? false,
          separator: entry["separator"] as? Bool ?? false
        ))
      }
      menuItems = parsed
      rebuildMenu()
    }
    if let visible = obj["window_visible"] as? Bool, visible {
      syncOnceActive = false
      syncBackoffLevel = 0
      nextSyncRetryAfterMs = 0
    }
    if let minimize = obj["minimize_to_tray"] as? Bool, state.minimizeToTray != minimize {
      state.minimizeToTray = minimize
      shouldPersist = true
    }
    if let dueNum = obj["next_sync_due_ms"] as? NSNumber {
      let nextDue = max(0, dueNum.int64Value)
      if state.nextSyncDueMs != nextDue {
        state.nextSyncDueMs = nextDue
        shouldPersist = true
        syncBackoffLevel = 0
        nextSyncRetryAfterMs = 0
      }
    }
    if let labels = obj["idle_labels"] as? [String: Any] {
      if let s = labels["tooltip"] as? String, !s.isEmpty, state.tooltip != s {
        state.tooltip = s
        shouldPersist = true
      }
      if let s = labels["show_label"] as? String, !s.isEmpty, state.showLabel != s {
        state.showLabel = s
        shouldPersist = true
      }
      if let s = labels["hide_label"] as? String, !s.isEmpty, state.hideLabel != s {
        state.hideLabel = s
        shouldPersist = true
      }
      if let s = labels["status_idle_line"] as? String, !s.isEmpty, state.statusIdleLine != s {
        state.statusIdleLine = s
        shouldPersist = true
      }
      if let s = labels["quit_label"] as? String, !s.isEmpty, state.quitLabel != s {
        state.quitLabel = s
        shouldPersist = true
      }
    }
    if shouldPersist || !state.existsOnDisk {
      state.existsOnDisk = true
      savePersistedState(state, to: stateUrl)
    }
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    showOrSpawnUi(url: nil)
    return true
  }

  func application(_ application: NSApplication, open urls: [URL]) {
    let httpUrl = urls.first(where: {
      let scheme = $0.scheme?.lowercased()
      return scheme == "https" || scheme == "http"
    })?.absoluteString
    showOrSpawnUi(url: httpUrl)
  }

  private func showOrSpawnUi(url: String?) {
    guard !quittingSupervisor else { return }
    syncBackoffLevel = 0
    nextSyncRetryAfterMs = 0

    if childProcess != nil {
      syncOnceActive = false
      if ipc.hasClient {
        if let url = url, !url.isEmpty {
          ipc.sendOpenUrl(url)
        } else {
          ipc.sendShow()
        }
      } else if let url = url, !url.isEmpty {
        pendingUrl = url
      }
      return
    }
    spawnUi(syncOnce: false, url: url)
  }

  private func spawnUi(syncOnce: Bool, url: String?) {
    guard childProcess == nil, !quittingSupervisor else { return }

    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: uiExe)
    var args: [String] = []
    if ipc.port > 0 {
      args.append(contentsOf: ["--ipc-port", String(ipc.port)])
    }
    if syncOnce {
      args.append(contentsOf: ["--background", "--sync-once"])
    } else if let url = url, !url.isEmpty {
      args.append(url)
    }
    proc.arguments = args

    var env = ProcessInfo.processInfo.environment
    env["UNIFYCLOUD_SUPERVISOR_BIN"] = selfExe
    env["UNIFYCLOUD_IPC_TOKEN"] = ipc.authToken
    proc.environment = env

    expectedHibernate = false
    expectedQuitAll = false
    syncOnceActive = syncOnce
    syncLaunchDueSnapshotMs = state.nextSyncDueMs

    proc.terminationHandler = { [weak self] _ in
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
        self?.handleChildExited()
      }
    }

    do {
      try proc.run()
      childProcess = proc
    } catch {
      syncOnceActive = false
    }
  }

  private func handleChildExited() {
    childProcess = nil
    quitFallbackTimer?.invalidate()
    quitFallbackTimer = nil

    if quittingSupervisor || expectedQuitAll {
      finishShutdown()
      return
    }

    let wasSyncOnce = syncOnceActive
    syncOnceActive = false
    let nowMs = currentUnixEpochMs()
    if wasSyncOnce && state.nextSyncDueMs > 0 && state.nextSyncDueMs <= nowMs &&
        state.nextSyncDueMs == syncLaunchDueSnapshotMs {
      syncBackoffLevel = min(3, syncBackoffLevel + 1)
      nextSyncRetryAfterMs = nowMs + syncBackoffMs(level: syncBackoffLevel)
    }

    statusItem?.button?.toolTip = state.tooltip
    menuItems = state.buildIdleMenu()
    rebuildMenu()

    if let url = pendingUrl, !url.isEmpty {
      pendingUrl = nil
      spawnUi(syncOnce: false, url: url)
    }
  }

  private func onSyncTimerTick() {
    guard !quittingSupervisor, childProcess == nil else { return }
    let nowMs = currentUnixEpochMs()
    guard nowMs - startedAtMs >= bootSyncGraceMs else { return }

    if !state.existsOnDisk && !bootstrapSyncAttempted {
      bootstrapSyncAttempted = true
      spawnUi(syncOnce: true, url: nil)
      return
    }
    if state.nextSyncDueMs > 0 && nowMs >= state.nextSyncDueMs && nowMs >= nextSyncRetryAfterMs {
      spawnUi(syncOnce: true, url: nil)
    }
  }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if quittingSupervisor && childProcess == nil {
      return .terminateNow
    }
    beginQuit()
    return .terminateCancel
  }

  private func beginQuit() {
    guard !quittingSupervisor else { return }
    quittingSupervisor = true
    syncTimer?.invalidate()
    syncTimer = nil

    if let proc = childProcess {
      if ipc.hasClient {
        ipc.sendQuit()
      } else {
        proc.terminate()
      }
      quitFallbackTimer = Timer.scheduledTimer(withTimeInterval: quitFallbackTimeoutSec, repeats: false) { [weak self] _ in
        self?.childProcess?.terminate()
        self?.finishShutdown()
      }
      return
    }
    finishShutdown()
  }

  private func finishShutdown() {
    syncTimer?.invalidate()
    syncTimer = nil
    quitFallbackTimer?.invalidate()
    quitFallbackTimer = nil
    menuOpenSafetyTimer?.invalidate()
    menuOpenSafetyTimer = nil
    if let obs = wakeObserver {
      NSWorkspace.shared.notificationCenter.removeObserver(obs)
      wakeObserver = nil
    }
    ipc.stop()
    if let item = statusItem {
      NSStatusBar.system.removeStatusItem(item)
      statusItem = nil
    }
    if lockFd >= 0 {
      Darwin.close(lockFd)
      lockFd = -1
    }
    exit(0)
  }
}

private let app = NSApplication.shared
private let delegate = TraySupervisorDelegate()
app.delegate = delegate
app.run()
