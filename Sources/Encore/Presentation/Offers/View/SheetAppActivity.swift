// Whether the app is in front of the user, for the offer sheet's motion and timed actions.
// Inactive counts as hidden: Control Centre, a call banner or a system alert covers the sheet without a background.

import SwiftUI
import UIKit

/// Sets `hidden` from willResignActive (which also comes before every background) until didBecomeActive.
/// It starts from the app's state on appear, since a sheet shown while inactive missed the resign.
struct SheetAppActivityModifier: ViewModifier {
    @Binding var hidden: Bool
    var center: NotificationCenter = .default
    var currentState: () -> UIApplication.State = { UIApplication.shared.applicationState }

    func body(content: Content) -> some View {
        content
            .onAppear { hidden = currentState() != .active }
            .onReceive(center.publisher(for: UIApplication.willResignActiveNotification)) { _ in hidden = true }
            .onReceive(center.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in hidden = false }
    }
}
