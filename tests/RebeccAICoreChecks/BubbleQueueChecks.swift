import Foundation
import RebeccAICore

func bubbleQueueChecks() -> [(String, Bool)] {
    var results: [(String, Bool)] = []
    let t0 = Date(timeIntervalSince1970: 1_780_000_000)

    results.append(("bubble queue reminder preempts idle and fact", {
        var queue = BubbleQueue()
        queue.enqueue(BubbleEvent(id: "idle", kind: .idle, text: "idle", createdAt: t0))
        queue.enqueue(BubbleEvent(id: "fact", kind: .fact, text: "fact", createdAt: t0.addingTimeInterval(1)))
        queue.enqueue(BubbleEvent(id: "reminder", kind: .reminder, text: "reminder",
                                  createdAt: t0.addingTimeInterval(2)))
        return queue.best()?.id == "reminder"
    }()))

    results.append(("bubble queue translation is not displaced by reminder", {
        var queue = BubbleQueue()
        queue.enqueue(BubbleEvent(id: "translation", kind: .translation, text: "translation",
                                  createdAt: t0))
        queue.enqueue(BubbleEvent(id: "reminder", kind: .reminder, text: "reminder",
                                  createdAt: t0.addingTimeInterval(10)))
        return queue.best()?.id == "translation"
    }()))

    results.append(("bubble queue paused facts do not displace reminder", {
        var queue = BubbleQueue()
        queue.pause([.idle, .fact])
        queue.enqueue(BubbleEvent(id: "fact", kind: .fact, text: "fact", createdAt: t0))
        queue.enqueue(BubbleEvent(id: "reminder", kind: .reminder, text: "reminder",
                                  createdAt: t0.addingTimeInterval(1)))
        return queue.best()?.id == "reminder" && queue.pendingCount == 1
            && queue.allCount == 2
    }()))

    results.append(("bubble queue stable id updates text without duplicating", {
        var queue = BubbleQueue()
        queue.enqueue(BubbleEvent(id: "translation", kind: .translation, text: "waiting",
                                  createdAt: t0))
        let createdAt = queue.event(id: "translation")?.createdAt
        queue.enqueue(BubbleEvent(id: "translation", kind: .translation, text: "ready",
                                  createdAt: t0.addingTimeInterval(5)))
        return queue.allCount == 1 && queue.event(id: "translation")?.text == "ready"
            && queue.event(id: "translation")?.createdAt == createdAt
    }()))

    results.append(("bubble queue acknowledge and quiet removal are exact", {
        var queue = BubbleQueue()
        queue.enqueue(BubbleEvent(id: "a", kind: .reminder, text: "a", createdAt: t0))
        queue.enqueue(BubbleEvent(id: "b", kind: .idle, text: "b", createdAt: t0))
        queue.enqueue(BubbleEvent(id: "c", kind: .fact, text: "c", createdAt: t0))
        queue.acknowledge("a")
        queue.removeAll(kinds: [.idle, .fact])
        return queue.allCount == 0 && queue.pending.isEmpty
    }()))

    results.append(("bubble queue priority order is deterministic", {
        var queue = BubbleQueue()
        queue.enqueue(BubbleEvent(id: "reminder-old", kind: .reminder, text: "old", createdAt: t0))
        queue.enqueue(BubbleEvent(id: "reminder-new", kind: .reminder, text: "new",
                                  createdAt: t0.addingTimeInterval(1)))
        queue.enqueue(BubbleEvent(id: "error", kind: .error, text: "error",
                                  createdAt: t0.addingTimeInterval(2)))
        let ids = queue.pending.map(\.id)
        return ids == ["error", "reminder-old", "reminder-new"]
            && queue.reminderCount == 2
    }()))

    return results
}
