import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  /// Talks to `lib/core/window/live_resize.dart` (WindowChrome).
  private var chromeChannel: FlutterMethodChannel?

  /// Height of the standard titlebar, measured before the content is
  /// moved under it. The app keeps this much clear at the top (for the
  /// traffic lights) in both windowed and full-screen mode, so nothing
  /// shifts when full screen toggles.
  private var titlebarHeight: CGFloat = 28

  private static let canvasDefaultsKey = "KaChaowWindowCanvasARGB"

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    configureChrome(flutterViewController)

    RegisterGeneratedPlugins(registry: flutterViewController)
    OcrPlugin.register(with: flutterViewController.registrar(forPlugin: "OcrPlugin"))
    LookupPlugin.register(
      with: flutterViewController.registrar(forPlugin: "LookupPlugin"))

    super.awakeFromNib()
  }

  // MARK: - Seamless full screen

  /// With a standard titlebar the Flutter view sits 28 pt below the top of
  /// the window; in full screen the titlebar goes away and the view grows
  /// and shifts up by that much in one step — the "jump" when toggling
  /// full screen. A full-size content view under a transparent titlebar
  /// keeps the view's top edge where it is: only its size changes.
  private func configureChrome(_ controller: FlutterViewController) {
    let measured = frame.height - contentLayoutRect.height
    if measured > 0 { titlebarHeight = measured }

    styleMask.insert(.fullSizeContentView)
    titlebarAppearsTransparent = true
    titleVisibility = .hidden
    isOpaque = true
    collectionBehavior.insert(.fullScreenPrimary)

    // The window and the Flutter view both paint the app's canvas colour
    // behind the content: the view's default is black and the window's is
    // system grey, either of which flashes at the edges mid-resize.
    let canvas =
      Self.storedCanvas() ?? NSColor(srgbRed: 0x10 / 255, green: 0x10 / 255, blue: 0x14 / 255, alpha: 1)
    backgroundColor = canvas
    controller.backgroundColor = canvas

    let channel = FlutterMethodChannel(
      name: "kachaow/window", binaryMessenger: controller.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self, weak controller] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "titlebarInset":
        result(Double(self.titlebarHeight))
      case "setCanvasColor":
        if let argb = (call.arguments as? NSNumber)?.uint32Value {
          let color = Self.color(argb: argb)
          self.backgroundColor = color
          controller?.backgroundColor = color
          UserDefaults.standard.set(Int(argb), forKey: Self.canvasDefaultsKey)
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    chromeChannel = channel

    // window_manager owns the window's delegate, so listen by notification.
    let events: [(Notification.Name, Bool)] = [
      (NSWindow.willStartLiveResizeNotification, true),
      (NSWindow.didEndLiveResizeNotification, false),
      (NSWindow.willEnterFullScreenNotification, true),
      (NSWindow.didEnterFullScreenNotification, false),
      (NSWindow.willExitFullScreenNotification, true),
      (NSWindow.didExitFullScreenNotification, false),
    ]
    for (name, resizing) in events {
      NotificationCenter.default.addObserver(forName: name, object: self, queue: .main) {
        [weak self] _ in
        self?.chromeChannel?.invokeMethod("liveResize", arguments: resizing)
      }
    }
  }

  private static func storedCanvas() -> NSColor? {
    guard let argb = UserDefaults.standard.object(forKey: canvasDefaultsKey) as? Int else {
      return nil
    }
    return color(argb: UInt32(truncatingIfNeeded: argb))
  }

  private static func color(argb: UInt32) -> NSColor {
    NSColor(
      srgbRed: CGFloat((argb >> 16) & 0xFF) / 255,
      green: CGFloat((argb >> 8) & 0xFF) / 255,
      blue: CGFloat(argb & 0xFF) / 255,
      alpha: 1)
  }

  // MARK: - Titlebar strip

  /// The titlebar is transparent and the Flutter view runs under it, so
  /// clicks there would reach Flutter. The app keeps that strip free of
  /// controls, so it behaves as a real titlebar: drag to move the window,
  /// double-click for the system's titlebar action (zoom by default).
  /// The traffic lights keep their own clicks; full screen has no strip.
  override func sendEvent(_ event: NSEvent) {
    if event.type == .leftMouseDown, isInTitlebarStrip(event.locationInWindow) {
      if event.clickCount >= 2 {
        performTitlebarDoubleClick()
      } else {
        performDrag(with: event)
      }
      return
    }
    super.sendEvent(event)
  }

  private func isInTitlebarStrip(_ point: NSPoint) -> Bool {
    if styleMask.contains(.fullScreen) { return false }
    guard let content = contentView else { return false }
    if point.y < content.bounds.height - titlebarHeight { return false }
    for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
      guard let button = standardWindowButton(kind), let parent = button.superview,
        !button.isHidden
      else { continue }
      if parent.convert(button.frame, to: nil).insetBy(dx: -4, dy: -4).contains(point) {
        return false
      }
    }
    return true
  }

  private func performTitlebarDoubleClick() {
    switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
    case "Minimize":
      performMiniaturize(nil)
    case "None":
      break
    default:  // "Maximize" (the default) and "Fill"
      performZoom(nil)
    }
  }
}
