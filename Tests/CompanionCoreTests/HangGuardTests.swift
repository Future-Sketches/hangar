import Testing
@testable import CompanionCore

@Suite struct HangGuardTests {
    static let look = ["list-monitors", "--count"]
    static let move = ["move-node-to-workspace", "--window-id", "1", "2"]

    func make() -> (FakeRunner, CLIHealth, HangGuardRunner) {
        let fake = FakeRunner()
        let health = CLIHealth()
        return (fake, health, HangGuardRunner(fake, health: health))
    }

    @Test func oneTimeoutIsNotAHangTwoInARowIs() async {
        let (fake, health, runner) = make()
        fake.set(Self.look, error: .timedOut)
        _ = try? await runner.run(Self.look)
        #expect(!health.isHung)
        _ = try? await runner.run(Self.look)
        #expect(health.isHung)
    }

    @Test func anAnswerBetweenTimeoutsResetsTheCount() async {
        let (fake, health, runner) = make()
        fake.sequence(Self.look, [.failure(.timedOut), .success(CommandResult()), .failure(.timedOut)])
        for _ in 0..<3 { _ = try? await runner.run(Self.look) }
        #expect(!health.isHung)
    }

    @Test func anErrorExitStillCountsAsAnAnswer() async {
        let (fake, health, runner) = make()
        fake.set(Self.look, error: .timedOut)
        _ = try? await runner.run(Self.look)
        _ = try? await runner.run(Self.look)
        #expect(health.isHung)
        fake.set(Self.look, CommandResult(stderr: "Can't connect to AeroSpace server", exitCode: 1))
        _ = try? await runner.run(Self.look)
        #expect(!health.isHung)
    }

    @Test func whileHungWritesAreRefusedUntriedAndLooksStillGoThrough() async throws {
        let (fake, health, runner) = make()
        fake.set(Self.look, error: .timedOut)
        _ = try? await runner.run(Self.look)
        _ = try? await runner.run(Self.look)
        let before = fake.calls.count
        await #expect(throws: CLIError.timedOut) { try await runner.run(Self.move) }
        await #expect(throws: CLIError.timedOut) { try await runner.run(["reload-config", "--no-gui"]) }
        #expect(fake.calls.count == before, "a refused write must not reach the CLI")
        _ = try? await runner.run(["list-windows", "--all"]) // a look is still tried
        #expect(fake.calls.count == before + 1)
        fake.set(Self.look, CommandResult())
        _ = try await runner.run(Self.look)
        #expect(!health.isHung)
        _ = try await runner.run(Self.move)
        #expect(fake.calls.last == Self.move)
    }

    @Test func theChangeIsReportedOncePerFlip() async {
        let (fake, health, runner) = make()
        let seen = FlipLog()
        health.onChange { seen.add($0) }
        fake.set(Self.look, error: .timedOut)
        for _ in 0..<4 { _ = try? await runner.run(Self.look) }
        fake.set(Self.look, CommandResult())
        for _ in 0..<2 { _ = try? await runner.run(Self.look) }
        #expect(seen.values == [true, false])
    }

    @Test func theWriterWritesNothingWhileHung() async throws {
        let dir = makeTempDir()
        let config = child(dir, "aerospace.toml")
        writeFile("a = 1\n", to: config)
        let fake = FakeRunner()
        let health = CLIHealth()
        let runner = HangGuardRunner(fake, health: health)
        fake.set(Self.look, error: .timedOut)
        _ = try? await runner.run(Self.look)
        _ = try? await runner.run(Self.look)
        let writer = SafeWriter(configURL: config, backups: BackupStore(directory: child(dir, "b")), runner: runner, health: health)
        let before = fake.calls.count
        let outcome = await writer.apply("a = 2\n", expectingCurrentHash: configHash("a = 1\n"))
        #expect(outcome == .notResponding)
        #expect(readFile(config) == "a = 1\n")
        #expect(fileNames(dir) == ["aerospace.toml"])
        #expect(fake.calls.count == before)
    }

    @Test func autoSwitchingPausesThenResumesWhenAeroSpaceAnswers() async throws {
        let env = SetupSwitcherTests.Env(file: ConfigDocument(base: SetupSwitcherTests.base, managed: SetupSwitcherTests.deskText).render())
        let health = CLIHealth()
        let runner = HangGuardRunner(env.runner, health: health)
        env.runner.set(Self.look, error: .timedOut)
        _ = try? await runner.run(Self.look)
        _ = try? await runner.run(Self.look)
        let writer = SafeWriter(configURL: env.config,
                                backups: BackupStore(directory: child(env.dir, "backups"), trash: mover(into: child(env.dir, "trash"))),
                                runner: runner, health: health)
        let sw = SetupSwitcher(store: env.store, writer: writer, configURL: env.config, version: env.version,
                               debounce: .milliseconds(20), health: health)
        let paused = await sw.displaysChanged(SetupSwitcherTests.laptop)
        #expect(paused == .notResponding)
        #expect(env.reloads == 0)
        #expect(readFile(env.config).contains("inner.horizontal = 8"))
        #expect(await sw.undo() == .notResponding)
        #expect(await sw.choose(env.laptopSetup.id) == .notResponding)
        env.runner.set(Self.look, CommandResult())
        _ = try await runner.run(Self.look) // it answers
        let resumed = await sw.displaysChanged(SetupSwitcherTests.laptop)
        #expect(resumed == .switched(to: "Laptop only"))
        #expect(env.reloads == 1)
    }

    @Test func aWriteThatHangsOnTheProbeIsNotResponding() async {
        let env = SetupSwitcherTests.Env(file: ConfigDocument(base: SetupSwitcherTests.base, managed: SetupSwitcherTests.deskText).render())
        let health = CLIHealth()
        let runner = HangGuardRunner(env.runner, health: health)
        env.runner.set(Self.look, error: .timedOut)
        _ = try? await runner.run(Self.look) // one timeout already; the writer's own probe makes two
        let writer = SafeWriter(configURL: env.config,
                                backups: BackupStore(directory: child(env.dir, "backups"), trash: mover(into: child(env.dir, "trash"))),
                                runner: runner, health: health)
        let sw = SetupSwitcher(store: env.store, writer: writer, configURL: env.config, version: env.version,
                               debounce: .milliseconds(20), health: health)
        #expect(await sw.displaysChanged(SetupSwitcherTests.laptop) == .notResponding)
        #expect(readFile(env.config).contains("inner.horizontal = 8"))
    }

    @Test func recoveryProbesWhileHungAndStopsOnceItAnswers() async throws {
        let (fake, health, runner) = make()
        fake.set(Self.look, error: .timedOut)
        _ = try? await runner.run(Self.look)
        _ = try? await runner.run(Self.look)
        let recovery = HangRecovery(health: health, backoff: Backoff(initial: .milliseconds(5), max: .milliseconds(10))) {
            _ = try? await runner.run(Self.look)
        }
        await recovery.hungChanged(true)
        for _ in 0..<200 where fake.calls.count <= 5 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(fake.calls.count > 5) // it keeps asking
        fake.set(Self.look, CommandResult())
        for _ in 0..<200 where health.isHung { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!health.isHung)
        try await Task.sleep(for: .milliseconds(50)) // let a probe in flight finish
        let settled = fake.calls.count
        try await Task.sleep(for: .milliseconds(60))
        #expect(fake.calls.count == settled, "healthy again: no more probes")
    }

    @Test func aHealthyAeroSpaceCostsNoProbes() async throws {
        let (fake, health, runner) = make()
        let recovery = HangRecovery(health: health, backoff: Backoff(initial: .milliseconds(5), max: .milliseconds(10))) {
            _ = try? await runner.run(Self.look)
        }
        await recovery.hungChanged(false)
        try await Task.sleep(for: .milliseconds(40))
        #expect(fake.calls.isEmpty)
    }
}

