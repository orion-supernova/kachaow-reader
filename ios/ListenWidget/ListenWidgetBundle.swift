import SwiftUI
import WidgetKit

/// The ListenWidget extension: the Listen-mode Live Activity and the
/// home-screen / lock-screen reading widget (goal ring, streak, Continue).
@main
struct ListenWidgetBundle: WidgetBundle {
    var body: some Widget {
        ReadingWidget()
        if #available(iOS 16.2, *) {
            ListenLiveActivity()
        }
    }
}
