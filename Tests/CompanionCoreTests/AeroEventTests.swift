import Testing
@testable import CompanionCore

@Suite struct AeroEventTests {
    @Test func focusedMonitor() {
        #expect(AeroEvent.parse(line: #"{"_event":"focused-monitor-changed","monitorId":1,"workspace":"M"}"#)
                == .focusedMonitorChanged(monitorId: 1, workspace: "M"))
    }

    @Test func modeChanged() {
        #expect(AeroEvent.parse(line: #"{"_event":"mode-changed","mode":"split"}"#) == .modeChanged("split"))
    }

    @Test func focusChangedWithAndWithoutWindow() {
        #expect(AeroEvent.parse(line: #"{"_event":"focus-changed","windowId":7,"workspace":"2"}"#)
                == .focusChanged(windowId: 7, workspace: "2"))
        #expect(AeroEvent.parse(line: #"{"_event":"focus-changed","windowId":null,"workspace":"2"}"#)
                == .focusChanged(windowId: nil, workspace: "2"))
        #expect(AeroEvent.parse(line: #"{"_event":"focus-changed","workspace":"2"}"#)
                == .focusChanged(windowId: nil, workspace: "2"))
    }

    @Test func focusedWorkspaceChanged() {
        #expect(AeroEvent.parse(line: #"{"_event":"focused-workspace-changed","prevWorkspace":"1","workspace":"3"}"#)
                == .focusedWorkspaceChanged(workspace: "3", previous: "1"))
        #expect(AeroEvent.parse(line: #"{"_event":"focused-workspace-changed","workspace":"3"}"#)
                == .focusedWorkspaceChanged(workspace: "3", previous: nil))
    }

    @Test func windowDetected() {
        let line = #"{"_event":"window-detected","windowId":9,"workspace":"4","appBundleId":"org.mozilla.firefox","appName":"Firefox"}"#
        #expect(AeroEvent.parse(line: line)
                == .windowDetected(windowId: 9, workspace: "4", bundleId: "org.mozilla.firefox", appName: "Firefox"))
    }

    @Test func bindingTriggered() {
        #expect(AeroEvent.parse(line: #"{"_event":"binding-triggered","binding":"alt-h","mode":"main"}"#)
                == .bindingTriggered(binding: "alt-h", mode: "main"))
    }

    @Test func garbageAndUnknown() {
        #expect(AeroEvent.parse(line: "not json") == nil)
        #expect(AeroEvent.parse(line: "") == nil)
        #expect(AeroEvent.parse(line: #"{"_event":"something-new","x":1}"#) == nil)
        #expect(AeroEvent.parse(line: #"{"_event":"mode-changed"}"#) == nil)
    }

    @Test func realCapturedLines() throws {
        let events = try fixture("events.jsonl").split(separator: "\n").compactMap { AeroEvent.parse(line: String($0)) }
        #expect(events == [
            .focusedWorkspaceChanged(workspace: "3", previous: "3"),
            .focusChanged(windowId: 29105, workspace: "3"),
            .focusedMonitorChanged(monitorId: 1, workspace: "3"),
            .modeChanged("main"),
        ])
    }
}
