// The 3D warm no publisher asks for: once /config lands with a 3D variant for a use case, its art downloads and its
// programs compile offscreen, so the first sheet opens on a warm cache. Guarded for data and power, once per art set
// per session, cancellable, and never fatal (it only fills the caches a sheet reads anyway).

#if canImport(UIKit) && canImport(SceneKit)
import Foundation

@MainActor
enum SceneAutoWarm {
    /// What a download may cost now: Low Power and Low Data Mode warm nothing, a metered path spends a daily budget.
    struct Conditions: Equatable, Sendable {
        var online: Bool
        var expensive: Bool
        var constrained: Bool
        var lowPower: Bool

        /// Nil before the network monitor's first update: nothing is decided on an unknown path.
        static var current: Conditions? {
            guard let cost = ConnectionMonitor.shared.cost else { return nil }
            return Conditions(online: cost.online, expensive: cost.expensive, constrained: cost.constrained,
                              lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
        }
    }

    enum Decision: Equatable {
        /// Warm, charging `meteredBytes` to today's cellular budget.
        case warm(meteredBytes: Int)
        case skip(String)
    }

    /// The most a metered path (cellular, a hotspot) downloads for auto-warms per day: about two gift boxes (~400 KB of
    /// declared art each). A set over what is left waits for Wi-Fi, or loads when its sheet begins, as before.
    nonisolated static let meteredBytesPerDay = 1_000_000

    /// What a file that declares no size is charged: more than a whole day's budget, so a set with one never warms on a
    /// metered path, even as its only remote art on a fresh day.
    nonisolated static let undeclaredBytes = meteredBytesPerDay + 1

    /// Whether an art set of `bytes` may warm under `conditions`, with `spentToday` metered bytes already used.
    nonisolated static func decide(bytes: Int, conditions: Conditions, spentToday: Int) -> Decision {
        if conditions.lowPower { return .skip("lowPower") }
        if conditions.constrained { return .skip("lowData") }
        guard conditions.online else { return .skip("offline") }
        guard conditions.expensive else { return .warm(meteredBytes: 0) }
        return spentToday + bytes <= meteredBytesPerDay ? .warm(meteredBytes: bytes) : .skip("meteredBudget")
    }

    /// The declared bytes of a scene's url art: every texture with a url and every mesh file (an upper bound). A url
    /// texture with no declared size counts as `undeclaredBytes`, and so does each static image a card face draws
    /// (`asyncImage.url`), which the offscreen compile downloads and which declares no size.
    nonisolated static func artBytes(_ model: SceneModel) -> Int {
        model.textures.values.reduce(0) { $0 + ($1.url == nil ? 0 : max($1.bytes ?? undeclaredBytes, 0)) }
            + model.meshes.values.reduce(0) { $0 + max($1.bytes, 0) }
            + SceneKitRenderer.staticImageURLs(in: model.textures.values.compactMap(\.element)).count * undeclaredBytes
    }

    // MARK: - Running

    /// Art sets (scene fingerprints) started this session: each warms at most once, whatever /config refreshes.
    private static var started: Set<Data> = []
    /// Scenes waiting their turn, with the metered bytes each was charged. One runs at a time.
    private static var queue: [(model: SceneModel, meteredBytes: Int)] = []
    private static var task: Task<Void, Never>?
    /// Tells a cancelled run apart from the one that replaced it.
    private static var generation = 0
    /// Today's metered spend, persisted so a relaunch can't reset the budget.
    static var budget = MeteredBudget(store: UserDefaultsStore())
    /// The use cases' roots to warm; a seam so tests needn't configure the SDK.
    static var roots: () -> [SDUIElement] = {
        UseCase.allCases.compactMap { useCase in
            guard var layout = sduiConfigManager?.presentationLayout(for: useCase, strings: SDKStrings.current) else { return nil }
            // A 3D variant this device can't play draws its 2D default: nothing to warm.
            _ = SceneGate.applyPreflight(to: &layout)
            return layout.config?.root
        }
    }
    /// The art wait and the offscreen compile; seams so tests run without a network or a GPU.
    static var awaitArt: (SceneModel) async -> String? = { await fetchArt($0) }
    static var compile: (SceneModel) async -> Bool = { model in
        await withCheckedContinuation { continuation in ScenePrewarm.warm(model, completion: { continuation.resume(returning: $0) }) }
    }

    /// Every mesh and url texture of `model`, one at a time through the sheet's own caches (`SceneMeshCache`,
    /// `SceneAssetCache`), so a cancelled warm, or one the SDK was turned off under, stops before its next file.
    /// `assets` on the first that fails.
    nonisolated static func fetchArt(_ model: SceneModel, resolve: @escaping @Sendable (String) -> URL? = SDUIScene.textureURL) async -> String? {
        for asset in model.meshes.values.sorted(by: { $0.url < $1.url }) {
            guard !Task.isCancelled else { return "cancelled" }
            guard SDKSwitch.isOn else { return "switchedOff" }
            if case .failure = await SceneMeshCache.shared.parts(resolve(asset.url), asset: asset) { return "assets" }
        }
        for (id, texture) in model.textures.sorted(by: { $0.key < $1.key }) {
            guard !Task.isCancelled else { return "cancelled" }
            guard SDKSwitch.isOn else { return "switchedOff" }
            guard let raw = texture.url, let url = resolve(raw) else { continue }
            let cube = model.environment.texture == id ? model.environment.scale : nil
            let asset = await SceneKitRenderer.decodedAsset(url, limit: texture.bytes ?? 0, linear: texture.colorSpace == "linear",
                                                            environmentScale: cube)
            if asset == nil { return "assets" }
        }
        return nil
    }

    /// The device's conditions when a /config lands; a seam for tests.
    static var currentConditions: () -> Conditions? = { Conditions.current }

    /// A fresh /config was decoded. Safe from any thread; never throws.
    nonisolated static func configLoaded() {
        Task { @MainActor in start(conditions: currentConditions()) }
    }

    /// Warms each playable scene the current layouts draw that hasn't warmed this session and the device allows now.
    /// Returns the models it started (tests).
    @discardableResult
    static func start(conditions: Conditions?, now: Date = Date()) -> [SceneModel] {
        guard SDKSwitch.isOn, let conditions else { return [] }
        var spent = budget.spent(on: now)
        var models: [SceneModel] = []
        var charged: [Data: Int] = [:]
        for root in roots() where root.containsScene {
            for model in SceneGate.playable(in: root, plays: { ScenePreflight.device(model: $0) == nil })
            where !started.contains(model.fingerprint) && !models.contains(where: { $0.fingerprint == model.fingerprint }) {
                switch decide(bytes: artBytes(model), conditions: conditions, spentToday: spent) {
                case .warm(let metered):
                    spent += metered
                    budget.spend(metered, on: now)
                    charged[model.fingerprint] = metered
                    models.append(model)
                case .skip(let reason):
                    Logger.debug(.presentation, "[SCENE] auto-warm \(model.id) skipped: \(reason)")
                }
            }
        }
        guard !models.isEmpty else { return [] }
        for model in models { started.insert(model.fingerprint) }
        queue += models.map { ($0, charged[$0.fingerprint] ?? 0) }
        // A memory warning must reach a warm started before any scene art was cached.
        SceneMemoryWarning.observe()
        if task == nil {
            generation += 1
            let run = generation
            task = Task { @MainActor in
                await drain(run)
                if generation == run { task = nil }
            }
        }
        return models
    }

    /// Runs the queue in order. Each scene re-checks the device first: one queued on Wi-Fi does not download on a path
    /// that has since become metered, nor in Low Power or Low Data Mode; it is left for a later /config.
    private static func drain(_ run: Int) async {
        while !queue.isEmpty {
            // A cancelled run that wakes after a newer one began leaves the queue to it.
            guard !Task.isCancelled, generation == run else { return }
            let next = queue.removeFirst()
            let model = next.model
            guard SDKSwitch.isOn else {
                started.remove(model.fingerprint)
                return release()
            }
            guard let now = currentConditions(), stillAllows(now, bytes: artBytes(model), meteredBytes: next.meteredBytes) else {
                started.remove(model.fingerprint)
                Logger.debug(.presentation, "[SCENE] auto-warm \(model.id) left for later: the device no longer allows it")
                continue
            }
            let began = Date()
            let artFailure = await awaitArt(model)
            guard !Task.isCancelled, generation == run else { return }
            guard SDKSwitch.isOn else {
                started.remove(model.fingerprint)
                return release()
            }
            let artMs = Int(Date().timeIntervalSince(began) * 1000)
            // Art that failed or is late still compiles: the programs don't depend on it, the sheet decides.
            let compiled = await compile(model)
            Logger.debug(.presentation, "[SCENE] auto-warm \(model.id): art \(artFailure ?? "ready") in \(artMs) ms, "
                         + "programs \(compiled ? "compiled" : "skipped"), \(Int(Date().timeIntervalSince(began) * 1000)) ms in all")
        }
    }

    /// Whether a queued scene of `bytes` may still run: a free path, a metered one it was charged for when queued,
    /// or no art to download at all.
    nonisolated static func stillAllows(_ c: Conditions, bytes: Int, meteredBytes: Int) -> Bool {
        guard c.online, !c.lowPower, !c.constrained else { return false }
        return !c.expensive || meteredBytes > 0 || bytes == 0
    }

    /// The SDK was turned off: what is still queued is forgotten, so the next /config after a turn-on warms it.
    private static func release() {
        for item in queue { started.remove(item.model.fingerprint) }
        queue = []
    }

    /// Stops the warm before its next step (a memory warning). Downloads already started finish into the capped cache,
    /// as a sheet's do. The art sets it covered stay started: no second try under memory pressure this session.
    static func cancel() {
        task?.cancel()
        task = nil
        generation += 1
        queue = []
    }

    /// Tests only.
    static var isRunning: Bool { task != nil }

    /// Tests only: forget what warmed and the seams.
    static func reset() {
        cancel()
        started = []
    }

    /// Tests only: waits for the warm in flight.
    static func settle() async {
        await task?.value
    }
}

/// Metered bytes spent on auto-warms per calendar day (UTC), on disk.
struct MeteredBudget: Sendable {
    private struct Spend: Codable {
        var day: String
        var bytes: Int
    }

    let store: KeyValueStore
    static let key = "encore.scene.autoWarm.metered"

    func spent(on date: Date) -> Int {
        guard let spend: Spend = store.load(Self.key), spend.day == Self.day(date) else { return 0 }
        return spend.bytes
    }

    func spend(_ bytes: Int, on date: Date) {
        guard bytes > 0 else { return }
        store.save(Spend(day: Self.day(date), bytes: spent(on: date) + bytes), to: Self.key)
    }

    private static func day(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }
}
#endif
