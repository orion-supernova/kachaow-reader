import Cocoa
import FlutterMacOS

/// Look Up and Translate for the reader's selection menu
/// (`ka_chow_reader/lookup`), macOS side.
///
///  * `lookUp` — the system Dictionary popover (`NSView.showDefinition`),
///    pinned under the selection: the same panel as a three-finger tap,
///    offline with the installed dictionaries. Without a view to anchor to,
///    the Dictionary app opens on the word via a `dict://` URL.
///  * `translate` — macOS exposes no public API to summon its translation
///    popover from AppKit, so this opens a web translator: ONLINE.
///
/// Arguments: `text`, optional `targetLanguage`, and the selection's rect
/// (`x`, `y`, `width`, `height`, logical points from the window's top-left).
class LookupPlugin: NSObject, FlutterPlugin {
  private weak var registrar: FlutterPluginRegistrar?

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "ka_chow_reader/lookup",
      binaryMessenger: registrar.messenger
    )
    let instance = LookupPlugin()
    instance.registrar = registrar
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any],
          let text = (args["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
          !text.isEmpty else {
      result(false)
      return
    }
    switch call.method {
    case "lookUp":
      result(lookUp(text, args: args))
    case "translate":
      result(openWebTranslator(text, target: args["targetLanguage"] as? String))
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func lookUp(_ term: String, args: [String: Any]) -> Bool {
    if let view = registrar?.view ?? NSApp.keyWindow?.contentView,
       let x = args["x"] as? Double, let y = args["y"] as? Double,
       let h = args["height"] as? Double {
      // showDefinition wants the text's baseline origin in view coordinates;
      // Flutter's are top-left based, AppKit's usually bottom-left.
      let baselineFromTop = y + h * 0.8
      let point = NSPoint(
        x: x,
        y: view.isFlipped ? baselineFromTop : view.bounds.height - baselineFromTop
      )
      let attributed = NSAttributedString(
        string: term,
        attributes: [.font: NSFont.systemFont(ofSize: max(12, h * 0.8))]
      )
      view.showDefinition(for: attributed, at: point)
      return true
    }
    let encoded = term.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? term
    guard let url = URL(string: "dict://\(encoded)") else { return false }
    return NSWorkspace.shared.open(url)
  }

  /// ONLINE: a web translator in the default browser.
  private func openWebTranslator(_ text: String, target: String?) -> Bool {
    var components = URLComponents(string: "https://translate.google.com/")!
    components.queryItems = [
      URLQueryItem(name: "sl", value: "auto"),
      URLQueryItem(name: "tl", value: target ?? Locale.preferredLanguages.first ?? "en"),
      URLQueryItem(name: "text", value: text),
      URLQueryItem(name: "op", value: "translate"),
    ]
    guard let url = components.url else { return false }
    return NSWorkspace.shared.open(url)
  }
}
