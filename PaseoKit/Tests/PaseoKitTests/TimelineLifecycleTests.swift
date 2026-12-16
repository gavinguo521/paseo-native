import Testing
@testable import PaseoKit

@Suite @MainActor struct TimelineLifecycleTests {
    @Test func multipleViewsKeepTimelineAliveUntilLastCloseAndInactiveCacheIsBounded() {
        let host = HostStore(offer: .direct(serverId: "test", endpoint: "localhost:1", useTls: false, password: nil),
                             label: "测试", clientId: "test", appVersion: "test")
        // 不启动网络连接；两个窗口打开同一会话，关闭其中一个不能淘汰另一个正在读的内容。
        host.timelines["shared"] = AgentTimeline()
        host.openTimeline("shared")
        host.openTimeline("shared")
        host.closeTimeline("shared")
        for i in 0..<12 {
            let id = "session-\(i)"
            host.timelines[id] = AgentTimeline()
            host.openTimeline(id)
            host.closeTimeline(id)
        }
        #expect(host.timelines["shared"] != nil)
        #expect(host.timelines.count == 9)
        #expect(host.timelines["session-3"] == nil)
        #expect(host.timelines["session-4"] != nil)
        host.closeTimeline("shared")
        #expect(host.timelines.count == 8)
        #expect(host.timelines["shared"] == nil)
    }

    @Test func pendingStreamIsDiscardedOnStopReloadAndCacheTrim() async throws {
        let host = HostStore(offer: .direct(serverId: "test", endpoint: "localhost:1", useTls: false, password: nil),
                             label: "测试", clientId: "test", appVersion: "test")
        let payload: JSONValue = [
            "agentId": "a1",
            "epoch": "e1",
            "seq": 1,
            "event": ["type": "timeline", "item": ["type": "assistant_message", "text": "hello"]],
        ]
        var timeline = AgentTimeline()
        timeline.applyPage(["epoch": "e1", "endCursor": ["epoch": "e1", "seq": 0], "entries": []])
        host.timelines["a1"] = timeline
        host.openTimeline("a1")

        // reloadTimeline 必须丢弃该会话尚未 flush 的旧事件，避免 16ms 后回放污染
        host.queueStream("a1", payload)
        #expect(host.pendingStream.count == 1)
        host.reloadTimeline("a1")
        #expect(host.pendingStream.isEmpty)

        // stop 必须丢弃全部挂起事件并取消延迟 flush
        host.timelines["a1"] = timeline
        host.queueStream("a1", payload)
        #expect(host.pendingStream.count == 1)
        host.stop()
        #expect(host.pendingStream.isEmpty)

        // 正常合批在 16ms 后按序落地
        host.queueStream("a1", payload)
        try await Task.sleep(for: .milliseconds(50))
        #expect(host.pendingStream.isEmpty)
        #expect(host.timelines["a1"]?.endSeq == 1)
    }
}
