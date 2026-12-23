// The renderer's cap on particle effects drawn at once: a reveal that fires a burst per card stacks a particle system
// per card, and each costs its own draw calls. Render only: the core still logs every effect, so parity is unchanged.

import Foundation

enum SceneEffectBudget {
    /// Particle effects drawn at once; a start past this is skipped (its haptic and the motion still play).
    static let maxLiveParticleEffects = 3

    /// The presets that each run a particle system.
    static func isParticle(_ preset: String) -> Bool {
        preset.hasPrefix("particles.")
    }

    /// Whether a new effect may draw while `liveParticles` particle effects are still running. A while-effect (a drag's
    /// trail) always draws: it answers the finger for the whole gesture. It still counts as live.
    static func admits(preset: String, liveParticles: Int, isWhile: Bool = false) -> Bool {
        isWhile || !isParticle(preset) || liveParticles < maxLiveParticleEffects
    }
}
