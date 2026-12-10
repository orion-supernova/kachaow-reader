import Flutter
import SwiftUI
import UIKit
#if canImport(Translation)
import Translation
#endif

/// Look Up and Translate for the reader's selection menu
/// (`ka_chow_reader/lookup`).
///
///  * `lookUp` — the system dictionary panel (UIReferenceLibraryViewController):
///    offline with the dictionaries the user has downloaded; its sheet also
///    offers web search and, on recent iOS, translation.
///  * `translate` — the system translation sheet on iOS 17.4+ (on-device
///    when the language pair is downloaded). Older systems fall back to a
///    web translator — the one ONLINE path here.
///
/// Arguments: `text`, optional `targetLanguage` (BCP-47), and the
/// selection's rect (`x`, `y`, `width`, `height`, logical points in window
/// coordinates) to anchor the iPad popover. Resolves to whether the request
/// was shown.
public class LookupPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "ka_chow_reader/lookup",
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(LookupPlugin(), channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any],
          let text = (args["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
          !text.isEmpty else {
      result(false)
      return
    }
    let anchor = Self.anchor(from: args)
    switch call.method {
    case "lookUp":
      result(lookUp(text, anchor: anchor))
    case "translate":
      result(translate(text, target: args["targetLanguage"] as? String, anchor: anchor))
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private static func anchor(from args: [String: Any]) -> CGRect? {
    guard let x = args["x"] as? Double, let y = args["y"] as? Double,
          let w = args["width"] as? Double, let h = args["height"] as? Double else {
      return nil
    }
    return CGRect(x: x, y: y, width: w, height: h)
  }

  // MARK: Look Up

  private func lookUp(_ term: String, anchor: CGRect?) -> Bool {
    guard let host = topController() else { return false }
    let panel = UIReferenceLibraryViewController(term: term)
    present(panel, from: host, anchor: anchor)
    return true
  }

  // MARK: Translate

  private func translate(_ text: String, target: String?, anchor: CGRect?) -> Bool {
    guard let host = topController() else { return false }
    #if canImport(Translation)
    if #available(iOS 17.4, *) {
      // The system translation sheet is SwiftUI-only: host it in a clear,
      // full-screen controller that leaves as soon as the sheet closes.
      var holder: UIViewController?
      let sheet = TranslationSheetHost(text: text) {
        holder?.dismiss(animated: false)
        holder = nil
      }
      let controller = UIHostingController(rootView: sheet)
      controller.view.backgroundColor = .clear
      controller.modalPresentationStyle = .overFullScreen
      holder = controller
      host.present(controller, animated: false)
      return true
    }
    #endif
    // ONLINE fallback for systems without the translation sheet.
    return openWebTranslator(text, target: target)
  }

  private func openWebTranslator(_ text: String, target: String?) -> Bool {
    var components = URLComponents(string: "https://translate.google.com/")!
    components.queryItems = [
      URLQueryItem(name: "sl", value: "auto"),
      URLQueryItem(name: "tl", value: target ?? Locale.preferredLanguages.first ?? "en"),
      URLQueryItem(name: "text", value: text),
      URLQueryItem(name: "op", value: "translate"),
    ]
    guard let url = components.url else { return false }
    UIApplication.shared.open(url)
    return true
  }

  // MARK: Presentation

  private func topController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let windows = scenes.flatMap { $0.windows }
    var top = (windows.first { $0.isKeyWindow } ?? windows.first)?.rootViewController
    while let presented = top?.presentedViewController {
      top = presented
    }
    return top
  }

  /// A sheet on iPhone; on iPad a popover pointing at the selection.
  private func present(_ controller: UIViewController, from host: UIViewController, anchor: CGRect?) {
    if UIDevice.current.userInterfaceIdiom == .pad {
      controller.modalPresentationStyle = .popover
      if let popover = controller.popoverPresentationController {
        popover.sourceView = host.view
        popover.sourceRect = anchor ?? CGRect(
          x: host.view.bounds.midX, y: host.view.bounds.midY, width: 1, height: 1
        )
        popover.permittedArrowDirections = [.up, .down]
      }
    }
    host.present(controller, animated: true)
  }
}

#if canImport(Translation)
/// Shows the system translation sheet for [text] as soon as it appears and
/// reports when the reader closes it.
@available(iOS 17.4, *)
private struct TranslationSheetHost: View {
  let text: String
  let onClose: () -> Void
  @State private var shown = false

  var body: some View {
    Color.clear
      .ignoresSafeArea()
      .translationPresentation(isPresented: $shown, text: text)
      .onAppear { shown = true }
      .onChange(of: shown) { _, isShown in
        if !isShown { onClose() }
      }
  }
}
#endif
