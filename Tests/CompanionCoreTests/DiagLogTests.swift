import Testing
@testable import CompanionCore

@Suite struct DiagLogTests {
    @Test func doesNothingUntilConfigured() {
        let log = DiagLog()
        log.log("x", "nothing")
        log.flush()
        #expect(log.tail().isEmpty)
        #expect(!log.isEnabled)
    }

    @Test func writesTimestampedCategorisedLines() {
        let dir = makeTempDir()
        let log = DiagLog(directory: dir)
        log.log("action", "focus --window-id 4 rc=0\nsecond line of stderr")
        log.flush()
        let text = log.tail()
        #expect(text.contains("[action] focus --window-id 4 rc=0 second line of stderr"))
        #expect(text.hasPrefix("20"))
        #expect(text.hasSuffix("\n"))
    }

    @Test func rotationKeepsThreeFilesAndDropsTheOldest() {
        let dir = makeTempDir()
        let log = DiagLog(directory: dir, maxBytes: 400, files: 3)
        for i in 0..<100 { log.log("t", "line \(i) " + String(repeating: "x", count: 30)) }
        log.flush()
        let names = fileNames(dir)
        #expect(names == ["diagnostics.1.log", "diagnostics.2.log", "diagnostics.log"])
        for n in names {
            #expect(fileSize(child(dir, n)) <= 400)
        }
        #expect(log.tail(lines: 1000).contains("line 99 "))
        #expect(!log.tail(lines: 1000).contains("line 0 "))
    }

    @Test func tailSpansAFileBoundaryInOrder() {
        let dir = makeTempDir()
        let log = DiagLog(directory: dir, maxBytes: 300, files: 3)
        for i in 0..<30 { log.log("t", "n=\(i)") }
        log.flush()
        let lines = log.tail(lines: 20).split(separator: "\n")
        #expect(lines.count == 20)
        #expect(lines.first!.hasSuffix("n=10"))
        #expect(lines.last!.hasSuffix("n=29"))
        let nums = lines.map { Int($0.split(separator: "=").last!)! }
        #expect(nums == Array(10..<30))
    }

    @Test func reopeningAppendsToTheSameFile() {
        let dir = makeTempDir()
        do { let a = DiagLog(directory: dir); a.log("t", "first"); a.flush() }
        let b = DiagLog(directory: dir)
        b.log("t", "second")
        b.flush()
        #expect(b.tail().contains("first") && b.tail().contains("second"))
    }

    @Test func debugLinesAreOmittedUnlessDebugModeIsEnabled() {
        let dir = makeTempDir()
        let log = DiagLog(directory: dir)
        #expect(!log.isDebugEnabled)
        log.debug("hud", "hidden line")
        log.flush()
        #expect(!log.tail().contains("hidden line"))

        log.setDebugEnabled(true)
        #expect(log.isDebugEnabled)
        log.debug("hud", "shown desktop 2")
        log.flush()
        let text = log.tail()
        #expect(text.contains("[hud:debug] shown desktop 2"))
        #expect(!text.contains("hidden line"))
    }

    @Test func screensReadAsAShortList() {
        let fp = ScreenFingerprint(displays: [DisplayIdentity(vendor: 0x610, model: 3, serial: 0, name: "Built-in"),
                                              DisplayIdentity(vendor: 0x10, model: 1, serial: 111, name: "SAMSUNG")])
        #expect(fp.summary == "SAMSUNG(10:1:111) + Built-in(610:3)")
    }
}

@Suite struct LoggedRunnerTests {
    @Test func logsActionsAndFailuresButNotRoutineLooks() async throws {
        let dir = makeTempDir()
        let log = DiagLog(directory: dir)
        let fake = FakeRunner()
        fake.set(["move-node-to-workspace", "--window-id", "7", "3"], CommandResult(stderr: "Invalid <window-id> 7 passed to --window-id\n", exitCode: 2))
        fake.set(["list-windows", "--all"], error: .timedOut)
        let runner = LoggedRunner(fake, log: log)
        _ = try await runner.run(["list-monitors", "--json"])
        _ = try await runner.run(["workspace", "2"])
        _ = try await runner.run(["move-node-to-workspace", "--window-id", "7", "3"])
        _ = try? await runner.run(["list-windows", "--all"])
        log.flush()
        let text = log.tail()
        #expect(!text.contains("list-monitors"))
        #expect(text.contains("workspace 2 rc=0"))
        #expect(text.contains("move-node-to-workspace --window-id 7 3 rc=2"))
        #expect(text.contains("stderr=Invalid <window-id> 7"))
        #expect(text.contains("list-windows --all threw"))
    }

    @Test func readAndWriteCommandsAreTold() {
        #expect(CLICommand.isRead(["list-windows", "--all", "--json"]))
        #expect(CLICommand.isRead(["--version"]))
        #expect(CLICommand.isRead(["config", "--get", "mode", "--keys"]))
        #expect(CLICommand.isRead(["reload-config", "--dry-run", "--no-gui"]))
        #expect(!CLICommand.isRead(["reload-config", "--no-gui"]))
        #expect(!CLICommand.isRead(["move-node-to-monitor", "--window-id", "1", "2"]))
        #expect(!CLICommand.isRead(["workspace", "3"]))
    }
}
