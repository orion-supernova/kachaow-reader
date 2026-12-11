import UIKit
import UniformTypeIdentifiers

/// "Share → Ka-Chaow" from Safari, Chrome and any app that shares a web
/// link. Safari only lists apps that ship a share extension, so this is
/// the smallest one that works: it never fetches anything itself.
///
/// It writes the shared link into the App Group (`SharedLinks/<uuid>
/// .weblink`), opens Ka-Chaow with `kachaow://import`, and closes. The app
/// (ios/Runner/IncomingFilesPlugin.swift) sweeps that folder whenever it
/// becomes active, so the link is picked up even when iOS doesn't let the
/// extension open the app; then the article import in Dart takes over.
final class ShareViewController: UIViewController {
  static let appGroup = "group.com.walhallaa.kachaowReader.v02"
  static let openURL = URL(string: "kachaow://import")!

  private let card = UIView()
  private let label = UILabel()
  private let spinner = UIActivityIndicatorView(style: .medium)
  private var finished = false

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = UIColor.black.withAlphaComponent(0.18)
    buildCard()
    Task { @MainActor in await self.run() }
  }

  // MARK: - Flow

  @MainActor
  private func run() async {
    label.text = Copy.adding
    guard let text = await sharedLink(), !text.isEmpty else {
      await show(Copy.noLink, after: 1.6)
      return
    }
    guard save(text) else {
      await show(Copy.failed, after: 1.8)
      return
    }
    if openApp() {
      finish()
    } else {
      // The link is saved; the app takes it the next time it opens.
      await show(Copy.saved, after: 1.8)
    }
  }

  /// The web link among the shared items (a URL, or text that holds one).
  private func sharedLink() async -> String? {
    let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
    var fallbackText: String?
    for item in items {
      for provider in item.attachments ?? [] {
        if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
          let url = await load(provider, UTType.url.identifier) as? URL,
          !url.isFileURL
        {
          return url.absoluteString
        }
        if fallbackText == nil,
          provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier)
        {
          fallbackText = await load(provider, UTType.plainText.identifier) as? String
        }
      }
      if fallbackText == nil { fallbackText = item.attributedContentText?.string }
    }
    if let t = fallbackText, t.contains("http") { return String(t.prefix(8192)) }
    return nil
  }

  private func load(_ provider: NSItemProvider, _ type: String) async -> NSSecureCoding? {
    await withCheckedContinuation { cont in
      provider.loadItem(forTypeIdentifier: type, options: nil) { item, _ in
        cont.resume(returning: item)
      }
    }
  }

  /// Writes [text] where the app looks for shared links.
  private func save(_ text: String) -> Bool {
    let fm = FileManager.default
    guard
      let root = fm.containerURL(
        forSecurityApplicationGroupIdentifier: Self.appGroup)
    else { return false }
    let dir = root.appendingPathComponent("SharedLinks", isDirectory: true)
    do {
      try fm.createDirectory(at: dir, withIntermediateDirectories: true)
      let file = dir.appendingPathComponent("\(UUID().uuidString).weblink")
      try text.write(to: file, atomically: true, encoding: .utf8)
      return true
    } catch {
      return false
    }
  }

  /// Opens Ka-Chaow through the responder chain. `UIApplication.open` is
  /// off limits to extensions at compile time, so it is looked up by
  /// selector; where iOS doesn't allow it, the app still finds the link
  /// the next time it becomes active.
  private func openApp() -> Bool {
    let selector = NSSelectorFromString("openURL:options:completionHandler:")
    var responder: UIResponder? = self
    while let r = responder {
      if r is UIApplication, r.responds(to: selector),
        let imp = r.method(for: selector)
      {
        typealias Open =
          @convention(c) (
            AnyObject, Selector, NSURL, NSDictionary,
            (@convention(block) (Bool) -> Void)?
          ) -> Void
        let open = unsafeBitCast(imp, to: Open.self)
        open(r, selector, Self.openURL as NSURL, NSDictionary(), nil)
        return true
      }
      responder = r.next
    }
    return false
  }

  @MainActor
  private func show(_ message: String, after seconds: Double) async {
    spinner.stopAnimating()
    spinner.isHidden = true
    label.text = message
    try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    finish()
  }

  private func finish() {
    if finished { return }
    finished = true
    extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
  }

  // MARK: - UI

  private func buildCard() {
    card.backgroundColor = .secondarySystemBackground
    card.layer.cornerRadius = 22
    card.layer.cornerCurve = .continuous
    card.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(card)

    label.font = .systemFont(ofSize: 16, weight: .medium)
    label.textColor = .label
    label.numberOfLines = 0
    label.textAlignment = .center
    spinner.startAnimating()

    let stack = UIStackView(arrangedSubviews: [spinner, label])
    stack.axis = .vertical
    stack.spacing = 12
    stack.alignment = .center
    stack.translatesAutoresizingMaskIntoConstraints = false
    card.addSubview(stack)

    NSLayoutConstraint.activate([
      card.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      card.centerYAnchor.constraint(equalTo: view.centerYAnchor),
      card.widthAnchor.constraint(lessThanOrEqualToConstant: 320),
      card.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 32),
      stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 24),
      stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -24),
      stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 24),
      stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -24),
    ])
  }
}

/// The extension's few words, in Turkish or English like the app.
private enum Copy {
  static let turkish = Locale.preferredLanguages.first?.lowercased().hasPrefix("tr") ?? false
  static var adding: String { turkish ? "Ka-Chaow’a ekleniyor…" : "Adding to Ka-Chaow…" }
  static var saved: String {
    turkish
      ? "Kaydedildi. Eklemeyi bitirmek için Ka-Chaow’u aç."
      : "Saved. Open Ka-Chaow to finish adding it."
  }
  static var noLink: String {
    turkish ? "Burada eklenecek bir web bağlantısı yok." : "There’s no web link here to add."
  }
  static var failed: String {
    turkish ? "Bu bağlantı kaydedilemedi. Yeniden dene." : "Couldn’t save this link. Try again."
  }
}
