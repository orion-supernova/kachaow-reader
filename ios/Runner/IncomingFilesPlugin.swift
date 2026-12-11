import Flutter
import UIKit

/// Files other apps hand to Ka-Chaow ("Open in…" / "Copy to Ka-Chaow" in
/// the share sheet, Files › Share), declared by CFBundleDocumentTypes in
/// Info.plist.
///
/// Each incoming file is copied into tmp/Incoming/<uuid>/ (with security-
/// scoped access when the URL needs it; iOS's own Documents/Inbox copy is
/// removed afterwards), then queued. Dart (`lib/features/library/
/// incoming_files.dart`) drains the queue with `takePending` once the app
/// is ready, and is nudged with `filesAvailable` whenever more arrive — so
/// a cold start and a file opened while running take the same path.
final class IncomingFilesPlugin: NSObject, FlutterPlugin, FlutterSceneLifeCycleDelegate {
  private var channel: FlutterMethodChannel?
  private var pending: [[String: Any]] = []
  private let copyQueue = DispatchQueue(label: "kachaow.incoming-files")

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = IncomingFilesPlugin()
    let channel = FlutterMethodChannel(
      name: "kachaow/incoming_files", binaryMessenger: registrar.messenger())
    instance.channel = channel
    registrar.addMethodCallDelegate(instance, channel: channel)
    // Scene lifecycle (the app uses UIScene): cold start + while running.
    registrar.addSceneDelegate(instance)
    // Pre-scene fallback, should the app delegate ever receive the URL.
    registrar.addApplicationDelegate(instance)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "takePending":
      pending.append(contentsOf: Self.sweepSharedLinks())
      result(pending)
      pending.removeAll()
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - Scene lifecycle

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

  /// Links shared through the share extension while iOS didn't let it
  /// open the app wait in the App Group; take them whenever we're back.
  func sceneDidBecomeActive(_ scene: UIScene) {
    let links = Self.sweepSharedLinks()
    if links.isEmpty { return }
    pending.append(contentsOf: links)
    channel?.invokeMethod("filesAvailable", arguments: nil)
  }

  // MARK: - Application delegate fallback

  func application(
    _ app: UIApplication, open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    receive([url])
  }

  // MARK: - Copying

  /// Takes the file URLs among [urls] (others belong to other plugins).
  private func receive(_ urls: [URL]) -> Bool {
    // kachaow://import — the share extension saved a link for us. Only
    // that host is ours: kachaow://widget/… belongs to HomeWidgetPlugin.
    let isImportLink: (URL) -> Bool = {
      $0.scheme?.lowercased() == Self.scheme && $0.host?.lowercased() == "import"
    }
    if urls.contains(where: isImportLink) {
      let links = Self.sweepSharedLinks()
      if !links.isEmpty {
        pending.append(contentsOf: links)
        channel?.invokeMethod("filesAvailable", arguments: nil)
      }
      if !urls.contains(where: { $0.isFileURL }) { return true }
    }
    let files = urls.filter { $0.isFileURL }
    if files.isEmpty { return false }
    copyQueue.async { [weak self] in
      let entries = files.map { Self.copyIn($0) }
      DispatchQueue.main.async {
        guard let self = self else { return }
        self.pending.append(contentsOf: entries)
        self.channel?.invokeMethod("filesAvailable", arguments: nil)
      }
    }
    return true
  }

  // MARK: - Shared links (ios/ShareExtension)

  static let scheme = "kachaow"
  static let appGroup = "group.com.walhallaa.kachaowReader.v02"

  /// Moves every link the share extension left in the App Group into its
  /// own temp folder, like a received file (`shared.weblink`, which Dart
  /// imports as a web article), and returns the queue entries.
  static func sweepSharedLinks() -> [[String: Any]] {
    let fm = FileManager.default
    guard
      let root = fm.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
    else { return [] }
    let dir = root.appendingPathComponent("SharedLinks", isDirectory: true)
    guard
      let files = try? fm.contentsOfDirectory(
        at: dir, includingPropertiesForKeys: [.creationDateKey])
    else { return [] }
    let links = files.filter { $0.pathExtension == "weblink" }.sorted {
      let a = (try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
      let b = (try? $1.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
      return a < b
    }
    var entries: [[String: Any]] = []
    for link in links {
      let folder = fm.temporaryDirectory
        .appendingPathComponent("Incoming", isDirectory: true)
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
      let dest = folder.appendingPathComponent("shared.weblink")
      do {
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try fm.moveItem(at: link, to: dest)
        entries.append(["name": "shared.weblink", "path": dest.path])
      } catch {
        try? fm.removeItem(at: link)
      }
    }
    return entries
  }

  /// Copies [url] into a fresh temp folder. Returns `{name, path}`, with
  /// no path when the file could not be read.
  private static func copyIn(_ url: URL) -> [String: Any] {
    let name = url.lastPathComponent
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }

    let fm = FileManager.default
    let dir = fm.temporaryDirectory
      .appendingPathComponent("Incoming", isDirectory: true)
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let dest = dir.appendingPathComponent(name.isEmpty ? "book" : name)

    var copyError: NSError?
    var copied = false
    // Coordinated read: the file may live in iCloud Drive or another
    // app's file provider and need downloading first.
    NSFileCoordinator().coordinate(
      readingItemAt: url, options: .withoutChanges, error: &copyError
    ) { readable in
      do {
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try fm.copyItem(at: readable, to: dest)
        copied = true
      } catch {
        copied = false
      }
    }

    // With LSSupportsOpeningDocumentsInPlace = NO iOS hands over its own
    // copy in Documents/Inbox; ours is in tmp now, so don't let it pile up.
    if copied, url.path.contains("/Documents/Inbox/") {
      try? fm.removeItem(at: url)
    }

    var entry: [String: Any] = ["name": name]
    if copied { entry["path"] = dest.path }
    return entry
  }
}
