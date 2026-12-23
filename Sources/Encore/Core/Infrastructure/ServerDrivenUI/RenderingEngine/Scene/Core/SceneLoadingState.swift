// What a scene host shows while it loads: the loading indicator from mount until the scene plays, then the scene.
// Pure, so the order of load events (attach, poster, interactive, fallback) is tested without SceneKit.

import Foundation

struct SceneLoadingState: Equatable {
    enum Phase: Equatable {
        /// Built, not yet loading.
        case idle
        /// The load beat runs; nothing of the scene is drawn.
        case loading
        /// The scene is attached but its first state has not started: the stage is still empty, so the indicator stays.
        case attached
        /// The scene plays. Terminal for the indicator: it never comes back.
        case playing
        /// The scene gave way to its fallback, or the host was torn down.
        case ended
    }

    private(set) var phase: Phase = .idle
    /// A cached frame of the settled scene covers the stage, so no indicator is needed over it.
    private(set) var posterShown = false

    var showsIndicator: Bool {
        (phase == .loading || phase == .attached) && !posterShown
    }

    mutating func begin() {
        if phase == .idle { phase = .loading }
    }

    mutating func attach() {
        if phase == .loading { phase = .attached }
    }

    mutating func poster() {
        if phase == .loading || phase == .attached { posterShown = true }
    }

    mutating func interactive() {
        if phase == .loading || phase == .attached { phase = .playing }
    }

    mutating func end() {
        if phase != .playing { phase = .ended }
    }
}
