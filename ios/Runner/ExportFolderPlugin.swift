import Flutter
import UIKit
import UniformTypeIdentifiers

/// The folder highlights are exported into for Obsidian (the vault, or a
/// folder in it), chosen once with the system folder picker and kept as a
/// bookmark in UserDefaults so later exports write straight there.
///
/// Dart side: lib/features/highlights_export/export_folder.dart.
/// Methods: `pickFolder` → name or nil, `folderName` → name or nil,
/// `writeFile {name, content}` → "ok" | "noFolder" | "lost" | "failed",
/// `clear`.
final class ExportFolderPlugin: NSObject, FlutterPlugin, UIDocumentPickerDelegate {
  private static let bookmarkKey = "kachaow.exportFolder.bookmark"
  private var pendingPick: FlutterResult?

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = ExportFolderPlugin()
    let channel = FlutterMethodChannel(
      name: "kachaow/export_folder", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "pickFolder":
      pick(result)
    case "folderName":
      result(Self.resolve()?.lastPathComponent)
    case "clear":
      UserDefaults.standard.removeObject(forKey: Self.bookmarkKey)
      result(nil)
    case "writeFile":
      guard let args = call.arguments as? [String: Any],
        let name = args["name"] as? String,
        let content = args["content"] as? String
      else {
        result("failed")
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        let r = Self.write(name: name, content: content)
        DispatchQueue.main.async { result(r) }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - Picking

  private func pick(_ result: @escaping FlutterResult) {
    if let previous = pendingPick {
      previous(nil)
      pendingPick = nil
    }
    guard let presenter = Self.topViewController() else {
      result(nil)
      return
    }
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
    picker.allowsMultipleSelection = false
    picker.delegate = self
    pendingPick = result
    presenter.present(picker, animated: true)
  }

  func documentPicker(
    _ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]
  ) {
    guard let result = pendingPick else { return }
    pendingPick = nil
    guard let url = urls.first else {
      result(nil)
      return
    }
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    do {
      let data = try url.bookmarkData(
        options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
      UserDefaults.standard.set(data, forKey: Self.bookmarkKey)
      result(url.lastPathComponent)
    } catch {
      result(nil)
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    pendingPick?(nil)
    pendingPick = nil
  }

  // MARK: - Bookmark

  /// The remembered folder, refreshing a stale bookmark. Nil when none is
  /// saved or it no longer resolves.
  private static func resolve() -> URL? {
    guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return nil }
    var stale = false
    guard
      let url = try? URL(
        resolvingBookmarkData: data, options: [], relativeTo: nil,
        bookmarkDataIsStale: &stale)
    else { return nil }
    if stale {
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      if let fresh = try? url.bookmarkData(
        options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
      {
        UserDefaults.standard.set(fresh, forKey: bookmarkKey)
      }
    }
    return url
  }

  // MARK: - Writing

  private static func write(name: String, content: String) -> String {
    guard UserDefaults.standard.data(forKey: bookmarkKey) != nil else { return "noFolder" }
    guard let folder = resolve() else { return "lost" }
    let scoped = folder.startAccessingSecurityScopedResource()
    defer { if scoped { folder.stopAccessingSecurityScopedResource() } }

    let safe = name.replacingOccurrences(of: "/", with: " ")
    let target = folder.appendingPathComponent(safe, isDirectory: false)
    guard let data = content.data(using: .utf8) else { return "failed" }

    var coordError: NSError?
    var outcome = "failed"
    // Coordinated write: the vault may live in iCloud Drive or another
    // app's file provider (Obsidian's own folder).
    NSFileCoordinator().coordinate(
      writingItemAt: target, options: .forReplacing, error: &coordError
    ) { url in
      do {
        try data.write(to: url, options: .atomic)
        outcome = "ok"
      } catch {
        let reachable = (try? folder.checkResourceIsReachable()) ?? false
        outcome = reachable ? "failed" : "lost"
      }
    }
    if coordError != nil, outcome != "ok" {
      let reachable = (try? folder.checkResourceIsReachable()) ?? false
      return reachable ? "failed" : "lost"
    }
    return outcome
  }

  // MARK: - Presenting

  private static func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let window =
      scenes.flatMap { $0.windows }.first { $0.isKeyWindow }
      ?? scenes.first?.windows.first
    var top = window?.rootViewController
    while let presented = top?.presentedViewController { top = presented }
    return top
  }
}
