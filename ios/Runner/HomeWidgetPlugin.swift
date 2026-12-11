import Flutter
import UIKit
import WidgetKit

/// `kachaow/home_widget` on iOS: feeds the home-screen / lock-screen
/// reading widget (ios/ListenWidget/ReadingWidget.swift) and hands its taps
/// to Dart (lib/features/home_widget/).
///
///  * `update`: writes the Dart snapshot (JSON) into the App Group, with a
///    small thumbnail of the current book's cover beside it, then reloads
///    the widget's timeline.
///  * Taps open the app with `kachaow://widget/…` (CFBundleURLTypes). The
///    link is queued here; Dart drains it with `takePendingLink` and is
///    nudged with `linkAvailable`, so a cold start and a tap while running
///    take the same path.
final class HomeWidgetPlugin: NSObject, FlutterPlugin, FlutterSceneLifeCycleDelegate {
  private var channel: FlutterMethodChannel?
  private var pendingLink: String?
  private let io = DispatchQueue(label: "kachaow.home-widget")

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = HomeWidgetPlugin()
    let channel = FlutterMethodChannel(
      name: "kachaow/home_widget", binaryMessenger: registrar.messenger())
    instance.channel = channel
    registrar.addMethodCallDelegate(instance, channel: channel)
    registrar.addSceneDelegate(instance)
    registrar.addApplicationDelegate(instance)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "update":
      let args = call.arguments as? [String: Any] ?? [:]
      guard let json = args["json"] as? String else {
        result(false)
        return
      }
      let bookId = args["bookId"] as? String
      let coverPath = args["coverPath"] as? String
      io.async {
        let ok = Self.write(json: json, bookId: bookId, coverPath: coverPath)
        DispatchQueue.main.async {
          if ok { WidgetCenter.shared.reloadTimelines(ofKind: ReadingWidgetStore.kind) }
          result(ok)
        }
      }
    case "takePendingLink":
      result(pendingLink)
      pendingLink = nil
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - Links

  func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions?
  ) -> Bool {
    guard let contexts = connectionOptions?.urlContexts else { return false }
    return receive(contexts.map { $0.url })
  }

  func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) -> Bool {
    receive(URLContexts.map { $0.url })
  }

  func application(
    _ app: UIApplication, open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    receive([url])
  }

  /// Takes the widget link among [urls] (others belong to other plugins).
  private func receive(_ urls: [URL]) -> Bool {
    guard let url = urls.last(where: ReadingWidgetLink.matches) else { return false }
    pendingLink = url.absoluteString
    channel?.invokeMethod("linkAvailable", arguments: nil)
    return true
  }

  // MARK: - Snapshot

  /// Writes the snapshot (adding `book.coverFile`) into the App Group.
  private static func write(json: String, bookId: String?, coverPath: String?) -> Bool {
    guard let dir = ReadingWidgetStore.directoryURL,
          let url = ReadingWidgetStore.snapshotURL,
          let data = json.data(using: .utf8),
          var root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    else { return false }
    let fm = FileManager.default
    do {
      try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    } catch {
      NSLog("Home widget: no App Group directory: \(error)")
      return false
    }

    var keep: String?
    if var book = root["book"] as? [String: Any] {
      book.removeValue(forKey: "coverPath")
      if let bookId, let coverPath {
        keep = thumbnail(source: coverPath, bookId: bookId, in: dir)
      }
      book["coverFile"] = keep
      root["book"] = book
    }
    // One cover at a time: drop the previous book's.
    if let names = try? fm.contentsOfDirectory(atPath: dir.path) {
      for name in names where name.hasPrefix("cover-") && name != keep {
        try? fm.removeItem(at: dir.appendingPathComponent(name))
      }
    }

    do {
      let out = try JSONSerialization.data(withJSONObject: root)
      try out.write(to: url, options: .atomic)
      return true
    } catch {
      NSLog("Home widget: snapshot write failed: \(error)")
      return false
    }
  }

  /// A small JPEG of the cover for the widget, rewritten only when the
  /// source is newer. Returns its file name, or nil without a cover.
  private static func thumbnail(source: String, bookId: String, in dir: URL) -> String? {
    let fm = FileManager.default
    let safeId = bookId.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "book"
    let name = "cover-\(safeId).jpg"
    let dest = dir.appendingPathComponent(name)
    func modified(_ path: String) -> Date? {
      (try? fm.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }
    if let thumbAt = modified(dest.path), let sourceAt = modified(source), thumbAt >= sourceAt {
      return name
    }
    guard let image = UIImage(contentsOfFile: source) else { return nil }
    // Sized for the medium widget's cover at 3x.
    let maxSide: CGFloat = 320
    let scale = min(1, maxSide / max(image.size.width, image.size.height))
    let size = CGSize(
      width: max(1, (image.size.width * scale).rounded()),
      height: max(1, (image.size.height * scale).rounded()))
    let format = UIGraphicsImageRendererFormat.default()
    format.scale = 1
    let thumb = UIGraphicsImageRenderer(size: size, format: format).image { _ in
      image.draw(in: CGRect(origin: .zero, size: size))
    }
    guard let data = thumb.jpegData(compressionQuality: 0.82) else { return nil }
    do {
      try data.write(to: dest, options: .atomic)
      return name
    } catch {
      NSLog("Home widget: cover thumbnail failed: \(error)")
      return nil
    }
  }
}
