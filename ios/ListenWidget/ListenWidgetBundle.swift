import SwiftUI
import WidgetKit

/// The ListenWidget extension: the home-screen / lock-screen reading widget
/// (goal ring, streak, Continue). Listen mode's lock-screen player is the
/// system Now Playing card, so there is no Live Activity here any more.
@main
struct ListenWidgetBundle: WidgetBundle {
    var body: some Widget {
        ReadingWidget()
    }
}
