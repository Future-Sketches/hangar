import Testing
@testable import CompanionCore

@Suite struct SafeWriterTests {
    struct Env {
        let dir = makeTempDir()
        let runner = FakeRunner()
        var config: FileURL { child(dir, "aerospace.toml") }
        var backupDir: FileURL { child(dir, "backups") }
        var trashDir: FileURL { child(dir, "trash") }
        func store(keep: Int = 20) -> BackupStore {
            BackupStore(directory: backupDir, keep: keep, trash: mover(into: trashDir))
        }
        func writer(keep: Int = 20) -> SafeWriter {
            SafeWriter(configURL: config, backups: store(keep: keep), runner: runner)
        }
    }

    static let probe = ["list-monitors", "--count"]
    static let dry = ["reload-config", "--dry-run", "--no-gui"]
    static let reload = ["reload-config", "--no-gui"]

    @Test func appliesValidConfig() async throws {
        let env = Env()
        writeFile("old = 1\n", to: env.config)
        let w = env.writer()
        let outcome = await w.apply("new = 2\n", expectingCurrentHash: configHash("old = 1\n"))
        #expect(outcome == .applied)
        #expect(readFile(env.config) == "new = 2\n")
        #expect(fileCount(env.backupDir) == 1)
        #expect(env.runner.calls == [Self.probe, Self.dry, Self.reload])
        #expect(await w.lastWrittenHash == configHash("new = 2\n"))
    }

    @Test func rejectsAndRestores() async throws {
        let env = Env()
        writeFile("old = 1\n", to: env.config)
        env.runner.set(Self.dry, CommandResult(stdout: "Unknown key 'foo'\n", exitCode: 1))
        let outcome = await env.writer().apply("foo = 2\n", expectingCurrentHash: configHash("old = 1\n"))
        #expect(outcome == .rejected(reason: "Unknown key 'foo'"))
        #expect(readFile(env.config) == "old = 1\n")
        #expect(!env.runner.calls.contains(Self.reload))
        // a rejected write leaves no duplicate backup that would make Undo a no-op
        #expect(fileCount(env.backupDir) == 0)
    }

    @Test func refusesWhenChangedOnDisk() async throws {
        let env = Env()
        writeFile("edited by hand\n", to: env.config)
        let outcome = await env.writer().apply("new = 2\n", expectingCurrentHash: configHash("old = 1\n"))
        #expect(outcome == .changedOnDisk)
        #expect(readFile(env.config) == "edited by hand\n")
        #expect(env.runner.calls.isEmpty)
        #expect(fileCount(env.backupDir) == 0)
    }

    @Test func refusesWhenAeroSpaceDown() async throws {
        let env = Env()
        writeFile("old = 1\n", to: env.config)
        env.runner.set(Self.probe, CommandResult(stderr: "Can't connect to AeroSpace server.", exitCode: 1))
        let outcome = await env.writer().apply("new = 2\n", expectingCurrentHash: configHash("old = 1\n"))
        #expect(outcome == .aeroSpaceUnavailable)
        #expect(readFile(env.config) == "old = 1\n")
        #expect(fileCount(env.backupDir) == 0)
    }

    @Test func refusesWhenCLIThrows() async throws {
        let env = Env()
        writeFile("old = 1\n", to: env.config)
        env.runner.set(Self.probe, error: .timedOut)
        let outcome = await env.writer().apply("new = 2\n", expectingCurrentHash: configHash("old = 1\n"))
        #expect(outcome == .aeroSpaceUnavailable)
        #expect(readFile(env.config) == "old = 1\n")
    }

    @Test func sameTextIsUnchanged() async throws {
        let env = Env()
        writeFile("old = 1\n", to: env.config)
        let outcome = await env.writer().apply("old = 1\n", expectingCurrentHash: configHash("old = 1\n"))
        #expect(outcome == .unchanged)
        #expect(env.runner.calls.isEmpty)
    }

    @Test func undoRestoresPrevious() async throws {
        let env = Env()
        writeFile("old = 1\n", to: env.config)
        let w = env.writer()
        _ = await w.apply("new = 2\n", expectingCurrentHash: configHash("old = 1\n"))
        let outcome = await w.undoLast()
        #expect(outcome == .applied)
        #expect(readFile(env.config) == "old = 1\n")
    }

    @Test func undoWithoutBackupsIsUnchanged() async throws {
        let env = Env()
        writeFile("old = 1\n", to: env.config)
        #expect(await env.writer().undoLast() == .unchanged)
    }

    @Test func keepsOnly20Backups() async throws {
        let env = Env()
        writeFile("v0\n", to: env.config)
        let w = env.writer(keep: 20)
        for i in 1...21 {
            let outcome = await w.apply("v\(i)\n", expectingCurrentHash: configHash("v\(i - 1)\n"))
            #expect(outcome == .applied)
        }
        #expect(fileCount(env.backupDir) == 20)
        #expect(fileCount(env.trashDir) == 1)
        // newest first; the oldest (v0) is the one trashed
        let list = try env.store().list()
        #expect(readFile(list[0]) == "v20\n")
        #expect(readFile(list[19]) == "v1\n")
    }

    @Test func backupNamesAreSortableAndUnique() throws {
        let env = Env()
        let store = env.store()
        let a = try store.save("a")
        let b = try store.save("b")
        #expect(a != b)
        #expect(try store.latest() == b)
        #expect(a.lastPathComponent.hasPrefix("aerospace-") && a.lastPathComponent.hasSuffix(".toml"))
    }

    @Test func missingConfigIsEmptyText() async throws {
        let env = Env()
        let outcome = await env.writer().apply("new = 1\n", expectingCurrentHash: configHash(""))
        #expect(outcome == .applied)
        #expect(readFile(env.config) == "new = 1\n")
    }

    @Test func editDuringTheProbeIsNotOverwritten() async throws {
        let env = Env()
        writeFile("old = 1\n", to: env.config)
        let url = env.config
        env.runner.once(during: Self.probe) { writeFile("old = 1\n# mine\n", to: url) }
        let outcome = await env.writer().apply("new = 2\n", expectingCurrentHash: configHash("old = 1\n"))
        #expect(outcome == .changedOnDisk)
        #expect(readFile(env.config) == "old = 1\n# mine\n")
        #expect(fileCount(env.backupDir) == 0)
    }

    @Test func editDuringTheDryRunSurvivesARejection() async throws {
        let env = Env()
        writeFile("old = 1\n", to: env.config)
        let url = env.config
        env.runner.set(Self.dry, CommandResult(stdout: "Bad", exitCode: 1))
        env.runner.once(during: Self.dry) { writeFile("old = 1\n# mine\n", to: url) }
        let outcome = await env.writer().apply("new = 2\n", expectingCurrentHash: configHash("old = 1\n"))
        #expect(outcome == .rejected(reason: "Bad"))
        #expect(readFile(env.config) == "old = 1\n# mine\n") // not put back to the stale text
    }

    @Test func rejectedWriteLeavesNothingInTheTrash() async throws {
        let env = Env()
        writeFile("v0\n", to: env.config)
        let w = env.writer(keep: 1)
        #expect(await w.apply("v1\n", expectingCurrentHash: configHash("v0\n")) == .applied) // 1 backup (keep = 1)
        env.runner.set(Self.dry, CommandResult(stdout: "Bad", exitCode: 1))
        for _ in 0..<3 {
            #expect(await w.apply("bad\n", expectingCurrentHash: configHash("v1\n")) == .rejected(reason: "Bad"))
        }
        #expect(fileCount(env.trashDir) == 0)
        #expect(fileCount(env.backupDir) == 1)
        #expect(readFile(try env.store().list()[0]) == "v0\n") // Undo still has what it needs
    }

    @Test func sameTextIsNotBackedUpTwice() async throws {
        let env = Env()
        writeFile("v0\n", to: env.config)
        let w = env.writer()
        env.runner.sequence(Self.dry, [.success(CommandResult(stdout: "Bad", exitCode: 1)), .success(CommandResult())])
        _ = await w.apply("v1\n", expectingCurrentHash: configHash("v0\n")) // rejected
        _ = await w.apply("v1\n", expectingCurrentHash: configHash("v0\n")) // applied
        #expect(fileCount(env.backupDir) == 1)
        #expect(fileCount(env.trashDir) == 0)
    }

    @Test func reloadTimeoutIsRetriedOnce() async throws {
        let env = Env()
        writeFile("old = 1\n", to: env.config)
        env.runner.sequence(Self.reload, [.failure(.timedOut), .success(CommandResult())])
        let outcome = await env.writer().apply("new = 2\n", expectingCurrentHash: configHash("old = 1\n"))
        #expect(outcome == .applied)
        #expect(readFile(env.config) == "new = 2\n")
        #expect(env.runner.calls.filter { $0 == Self.reload }.count == 2)
    }

    @Test func reloadStillTimingOutKeepsTheValidatedFileAndSaysSo() async throws {
        let env = Env()
        writeFile("old = 1\n", to: env.config)
        env.runner.set(Self.reload, error: .timedOut)
        let w = env.writer()
        let outcome = await w.apply("new = 2\n", expectingCurrentHash: configHash("old = 1\n"))
        #expect(outcome == .appliedNotConfirmed)
        #expect(readFile(env.config) == "new = 2\n") // the dry-run proved it valid: not restored blindly
        #expect(await w.lastWrittenHash == configHash("new = 2\n"))
        #expect(fileCount(env.backupDir) == 1)
    }
}
