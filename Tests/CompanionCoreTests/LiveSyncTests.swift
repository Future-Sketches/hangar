import Testing
@testable import CompanionCore

actor Log<T: Sendable> {
    private(set) var items: [T] = []
    func add(_ x: T) { items.append(x) }
}

@Suite struct LiveSyncTests {
    static let event = AeroEvent.focusedWorkspaceChanged(workspace: "2", previous: "1")

    struct Rig {
        let events = FakeEvents()
        let refreshes = Counter()
        let probes = Counter()
        let availability = Log<Bool>()
        let probeAnswers: ProbeAnswers
        let sync: LiveSync

        init(probe: [Bool] = [true], coalesce: Duration = .milliseconds(20), tick: Duration = .seconds(60)) {
            let events = events, refreshes = refreshes, probes = probes, availability = availability
            let answers = ProbeAnswers(probe)
            probeAnswers = answers
            sync = LiveSync(
                makeEvents: { events.make() },
                probe: { await probes.bump(); return await answers.next() },
                refresh: { await refreshes.bump() },
                onAvailability: { await availability.add($0) },
                backoff: Backoff(initial: .milliseconds(10), max: .milliseconds(40)),
                coalesce: coalesce, openTick: tick)
        }
    }

    @Test func backoffGrowsThenStaysAtTheCap() {
        let b = Backoff()
        #expect([0, 1, 2, 3, 4, 40].map { b.delay(attempt: $0) } == [.seconds(2), .seconds(4), .seconds(8), .seconds(15), .seconds(15), .seconds(15)])
    }

    @Test func closedAndIdleSpawnsNothingAfterTheFirstLook() async throws {
        let rig = Rig()
        await rig.sync.start()
        try await Task.sleep(for: .milliseconds(60))
        for _ in 0..<25 { rig.events.send(Self.event) } // a busy desktop, popover closed
        try await Task.sleep(for: .milliseconds(120))
        #expect(await rig.refreshes.value == 1)
        #expect(await rig.probes.value == 0)
        await rig.sync.stop()
    }

    @Test func openingRefreshesAtOnceAndABurstIsOneRefresh() async throws {
        let rig = Rig()
        await rig.sync.start()
        try await Task.sleep(for: .milliseconds(40))
        await rig.sync.setOpen(true)
        try await Task.sleep(for: .milliseconds(40))
        #expect(await rig.refreshes.value == 2)
        for _ in 0..<10 { rig.events.send(Self.event) }
        try await Task.sleep(for: .milliseconds(150))
        #expect(await rig.refreshes.value == 3)
        await rig.sync.setOpen(false)
        rig.events.send(Self.event)
        try await Task.sleep(for: .milliseconds(80))
        #expect(await rig.refreshes.value == 3)
        await rig.sync.stop()
    }

    @Test func whileOpenASlowTickCatchesWhatNoEventAnnounced() async throws {
        let rig = Rig(tick: .milliseconds(50))
        await rig.sync.start()
        await rig.sync.setOpen(true)
        // first look + open + a few ticks; waits up to 2 s so a busy parallel test run cannot starve the ticks
        let deadline = ContinuousClock.now + .seconds(2)
        while await rig.refreshes.value < 4, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(await rig.refreshes.value >= 4)
        await rig.sync.setOpen(false)
        await rig.sync.stop()
    }

    @Test func subscribeDyingMeansDownThenProbesWithBackoffThenRestarts() async throws {
        let rig = Rig(probe: [false, false, false, true])
        await rig.sync.start()
        try await Task.sleep(for: .milliseconds(30))
        rig.events.end()
        try await Task.sleep(for: .milliseconds(400))
        #expect(await rig.availability.items == [false, true])
        #expect(await rig.probes.value == 4)
        #expect(rig.events.made == 2)           // subscribe restarted once, when AeroSpace was back
        #expect(await rig.refreshes.value == 2) // and the map refilled
        await rig.sync.stop()
    }

    @Test func aCrashedSubscribeWithAeroSpaceAliveRestartsQuietly() async throws {
        let rig = Rig(probe: [true])
        await rig.sync.start()
        try await Task.sleep(for: .milliseconds(30))
        rig.events.end()
        try await Task.sleep(for: .milliseconds(120))
        #expect(await rig.availability.items.isEmpty)
        #expect(rig.events.made == 2)
        await rig.sync.stop()
    }

    @Test func idleMinuteCostsNoProcessesWhenClosed() async throws {
        // The real refresh: monitors + workspaces + windows + focused window = 4 CLI calls.
        let runner = FakeRunner()
        runner.setFallback(.success(CommandResult(stdout: "[]")))
        let client = AeroSpaceClient(runner: runner)
        let events = FakeEvents()
        let sync = LiveSync(
            makeEvents: { events.make() },
            probe: { true },
            refresh: {
                async let m = client.monitors(), w = client.workspaces(), win = client.windows(), f = client.focusedWindowId()
                _ = try? await (m, w, win, f)
            })
        await sync.start()
        try await Task.sleep(for: .milliseconds(100))
        let afterFirstLook = runner.calls.count
        #expect(afterFirstLook == 4)
        for _ in 0..<50 { events.send(Self.event) }
        try await Task.sleep(for: .milliseconds(300))
        #expect(runner.calls.count == afterFirstLook) // the old 3 s poll would have spawned 4 per tick: ~80 a minute
        await sync.stop()
    }
}

actor ProbeAnswers {
    private var answers: [Bool]
    init(_ a: [Bool]) { answers = a }
    func next() -> Bool { answers.count > 1 ? answers.removeFirst() : answers[0] }
}
