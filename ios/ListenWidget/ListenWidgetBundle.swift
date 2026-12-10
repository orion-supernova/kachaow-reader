import SwiftUI
import WidgetKit

/// The ListenWidget extension: hosts only the Listen-mode Live Activity.
@main
struct ListenWidgetBundle: WidgetBundle {
    var body: some Widget {
        if #available(iOS 16.2, *) {
            ListenLiveActivity()
        }
    }
}
