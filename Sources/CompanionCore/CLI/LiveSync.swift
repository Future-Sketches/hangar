import Foundation

/// 2 s, 4 s, 8 s, then every 15 s: how often to look for AeroSpace while it is away.
public struct Backoff: Sendable, Equatable {
    public let initial: Duration
    public let max: Duration

    public init(initial: Duration = .seconds(2), max: Duration = .seconds(15)) {
        self.initial = initial
        self.max = max
    }

    public func delay(attempt: Int) -> Duration {
        var d = initial
        for _ in 0..<Swift.max(0, Swift.min(attempt, 16)) {
            d = d * 2
            if d >= max { return max }
        }
        return Swift.min(d, max)
    }
}

/// Decides when the map refreshes, so that nothing spawns a process while nobody looks.
///
/// - Events come from one long-lived `aerospace subscribe`; no polling.
/// - Popover closed: events only mark the data stale (no CLI calls). Opening refreshes at once.
/// - Popover open: bursts of events become one refresh; a slow tick catches closed windows,
///   which AeroSpace doesn't announce.
/// - Subscribe dies: probe for AeroSpace with backoff, say it is away, restart subscribe when back.
public actor LiveSync {
    private let makeEvents: @Sendable () -> AsyncStream<AeroEvent>
    private let probe: @Sendable () async -> Bool
    private let refresh: @Sendable () async -> Void
    private let onEvent: @Sendable (AeroEvent) async -> Void
    private let onAvailability: @Sendable (Bool) async -> Void
    private let backoff: Backoff
    private let openTick: Duration
    private let coalesce: Duration
    private var coalescer: RefreshCoalescer?

    private var runTask: Task<Void, Never>?
    private var tickTask: Task<Void, Never>?
    private var isOpen = false
    private var available = true
    private var stale = true

    public init(
        makeEvents: @escaping @Sendable () -> AsyncStream<AeroEvent>,
        probe: @escaping @Sendable () async -> Bool,
        refresh: @escaping @Sendable () async -> Void,
        onEvent: @escaping @Sendable (AeroEvent) async -> Void = { _ in },
        onAvailability: @escaping @Sendable (Bool) async -> Void = { _ in },
        backoff: Backoff = Backoff(),
        coalesce: Duration = .milliseconds(100),
        openTick: Duration = .seconds(5)
    ) {
        self.makeEvents = makeEvents
        self.probe = probe
        self.refresh = refresh
        self.onEvent = onEvent
        self.onAvailability = onAvailability
        self.backoff = backoff
        self.openTick = openTick
        self.coalesce = coalesce
    }

    public func start() {
        guard runTask == nil else { return }
        coalescer = RefreshCoalescer(interval: coalesce) { [weak self] in await self?.refreshIfOpen() }
        runTask = Task { await self.run() }
    }

    public func stop() {
        DiagLog.shared.log("subscribe", "stop")
        runTask?.cancel()
        tickTask?.cancel()
        runTask = nil
        tickTask = nil
    }

    /// The popover opened or closed. Opening shows fresh data: refresh now, not after a delay.
    public func setOpen(_ open: Bool) {
        guard open != isOpen else { return }
        isOpen = open
        tickTask?.cancel()
        tickTask = nil
        guard open else { return }
        stale = false
        Task { await refresh() }
        tickTask = Task { await self.tick() }
    }

    /// Something changed that the map may show (an action ran, setups switched). Costs nothing while closed.
    public func invalidate() {
        stale = true
        guard isOpen else { return }
        Task { await coalescer?.trigger() }
    }

    private func refreshIfOpen() async {
        guard isOpen, available else { return }
        stale = false
        await refresh()
    }

    private func tick() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: openTick)
            if Task.isCancelled { return }
            await refreshIfOpen()
        }
    }

    private func run() async {
        var attempt = 0
        while !Task.isCancelled {
            if !available { available = true; DiagLog.shared.log("subscribe", "AeroSpace is back"); await onAvailability(true) }
            DiagLog.shared.log("subscribe", "start")
            let events = makeEvents() // subscribe first, then look: nothing slips between the two
            stale = false
            await refresh() // first start, or AeroSpace is back: fill the map and the status once
            for await event in events {
                attempt = 0
                await onEvent(event)
                invalidate()
            }
            if Task.isCancelled { return }
            DiagLog.shared.log("subscribe", "stream ended")
            // The stream ended. Alive but the subscribe crashed, or gone?
            if await probe() {
                try? await Task.sleep(for: backoff.delay(attempt: attempt))
                attempt += 1
                continue
            }
            available = false
            DiagLog.shared.log("subscribe", "AeroSpace is away")
            await onAvailability(false)
            while !Task.isCancelled {
                try? await Task.sleep(for: backoff.delay(attempt: attempt))
                attempt += 1
                if await probe() { break }
            }
        }
    }
}
