// Element renderers re-evaluate on SDUIContext changes, except under `sduiContextMuted` (a hidden, premounted branch;
// nothing sets it yet). Unmuting re-evaluates them once with the context as it is then. A view with its own
// `@ObservedObject` context (the scroll modifiers, the slide button, text field, hold button, scene view) is not muted.

import Combine
import SwiftUI

private struct SDUIContextMutedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True in a subtree that must not re-evaluate on context changes while it is off screen.
    var sduiContextMuted: Bool {
        get { self[SDUIContextMutedKey.self] }
        set { self[SDUIContextMutedKey.self] = newValue }
    }
}

/// One per renderer: forwards its context's changes to the renderer, unless muted.
@MainActor
final class SDUIContextRelay: ObservableObject {
    nonisolated(unsafe) let objectWillChange = ObservableObjectPublisher()
    private weak var context: SDUIContext?
    private var muted = false
    private var subscription: AnyCancellable?

    /// Idempotent; called at the top of each body evaluation, so a new context or a mute change applies at once.
    func bind(_ context: SDUIContext, muted: Bool) {
        guard context !== self.context || muted != self.muted || (subscription == nil && !muted) else { return }
        self.context = context
        self.muted = muted
        subscription = muted ? nil : context.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }
}
