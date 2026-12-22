import Testing
@testable import CompanionCore

@Suite struct EventStreamTests {
    @Test func cancellingKillsTheSubscribeProcess() async {
        let pidFile = child(makeTempDir(), "pid")
        let stream = EventStream(binary: fakeSubscribeBinary(pidFile: pidFile))
        var it = stream.events().makeAsyncIterator()
        #expect(await it.next() == .modeChanged("main"))
        #expect(processIsAlive(pidFile: pidFile))
        stream.cancel()
        pause(0.5)
        #expect(!processIsAlive(pidFile: pidFile))
    }
}
