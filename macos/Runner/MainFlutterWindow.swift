import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow, NSWindowDelegate {
  private var windowChannel: FlutterMethodChannel?

  /// Must stay in sync with `kSlateTopBarHeight` (52.0) in Dart so the native
  /// macOS traffic lights share the exact vertical midline with the top bar
  /// controls (sidebar toggle, tabs, and save button).
  private let topBarHeight: CGFloat = 52.0
  private let trafficLightLeading: CGFloat = 18.0
  private let trafficLightSpacing: CGFloat = 20.0

  private let defaultWindowSize = NSSize(width: 1360.0, height: 860.0)
  private let minWindowSize = NSSize(width: 900.0, height: 600.0)

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    self.minSize = minWindowSize

    let targetSize: NSSize
    if let visibleFrame = (self.screen ?? NSScreen.main)?.visibleFrame {
      targetSize = NSSize(
        width: min(defaultWindowSize.width, floor(visibleFrame.width * 0.9)),
        height: min(defaultWindowSize.height, floor(visibleFrame.height * 0.9))
      )
    } else {
      targetSize = defaultWindowSize
    }
    self.setContentSize(targetSize)
    self.center()
    self.delegate = self

    // Full-size content view without a system titlebar so the two-column
    // layout extends all the way to the top edge while preserving native
    // macOS traffic light buttons.
    self.styleMask.insert(.fullSizeContentView)
    self.titleVisibility = .hidden
    self.titlebarAppearsTransparent = true
    self.isMovableByWindowBackground = false

    RegisterGeneratedPlugins(registry: flutterViewController)
    setupWindowChannel(messenger: flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
    DispatchQueue.main.async { [weak self] in
      self?.positionTrafficLights()
    }
  }

  override func layoutIfNeeded() {
    super.layoutIfNeeded()
    positionTrafficLights()
  }

  private func positionTrafficLights() {
    guard !self.styleMask.contains(.fullScreen) else { return }
    guard
      let closeButton = self.standardWindowButton(.closeButton),
      let miniButton = self.standardWindowButton(.miniaturizeButton),
      let zoomButton = self.standardWindowButton(.zoomButton),
      let titlebarView = closeButton.superview,
      let titlebarContainer = titlebarView.superview,
      let themeFrame = titlebarContainer.superview
    else {
      return
    }

    let containerFrame = NSRect(
      x: 0,
      y: themeFrame.bounds.height - topBarHeight,
      width: themeFrame.bounds.width,
      height: topBarHeight
    )
    if titlebarContainer.frame != containerFrame {
      titlebarContainer.frame = containerFrame
    }
    if titlebarView.frame != titlebarContainer.bounds {
      titlebarView.frame = titlebarContainer.bounds
    }

    let buttons = [closeButton, miniButton, zoomButton]
    for (index, button) in buttons.enumerated() {
      let buttonHeight = button.frame.height
      let targetOrigin = NSPoint(
        x: trafficLightLeading + CGFloat(index) * trafficLightSpacing,
        y: floor((topBarHeight - buttonHeight) / 2.0)
      )
      if button.frame.origin != targetOrigin {
        button.setFrameOrigin(targetOrigin)
      }
    }
  }

  private func setupWindowChannel(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "slate/window",
      binaryMessenger: messenger
    )
    self.windowChannel = channel

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "startDragging":
        if let event = NSApp.currentEvent {
          self.performDrag(with: event)
        }
        result(nil)
      case "handleTitleBarDoubleClick":
        let action = UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick")
        if action == "Minimize" {
          self.miniaturize(nil)
        } else {
          self.performZoom(nil)
        }
        result(nil)
      case "minimize":
        self.miniaturize(nil)
        result(nil)
      case "toggleMaximize":
        self.performZoom(nil)
        result(nil)
      case "close":
        self.performClose(nil)
        result(nil)
      case "getWindowState":
        result(self.currentWindowState())
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func currentWindowState() -> [String: Any] {
    return [
      "isFullScreen": self.styleMask.contains(.fullScreen),
      "isMaximized": self.isZoomed,
    ]
  }

  private func notifyWindowStateChanged() {
    windowChannel?.invokeMethod("onWindowStateChanged", arguments: currentWindowState())
  }

  func windowDidResize(_ notification: Notification) {
    positionTrafficLights()
  }

  func windowDidEndLiveResize(_ notification: Notification) {
    positionTrafficLights()
  }

  func windowDidBecomeKey(_ notification: Notification) {
    positionTrafficLights()
  }

  func windowDidEnterFullScreen(_ notification: Notification) {
    notifyWindowStateChanged()
  }

  func windowDidExitFullScreen(_ notification: Notification) {
    notifyWindowStateChanged()
    DispatchQueue.main.async { [weak self] in
      self?.positionTrafficLights()
    }
  }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    NSApp.terminate(nil)
    return false
  }
}
