import Foundation
import RebeccAICore

func ambientFactChecks() -> [(String, Bool)] {
    var results: [(String, Bool)] = []
    let catalog = try? AmbientFactCatalog(facts: (0..<200).map(fact))
    let packRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent("characters")
    let actualPack = try? CharacterPackLoader.load(root: packRoot, id: "rebecca")
    let actualFacts = actualPack?.facts ?? []

    results.append(("rebecca pack ships at least 30 source-checked facts", {
        guard actualFacts.count >= 30, Set(actualFacts.map(\.id)).count == actualFacts.count else { return false }
        return actualFacts.allSatisfy {
            $0.isValid && $0.checked == "2026-11-13"
                && $0.sourceURL?.hasPrefix("https://") == true
                && !$0.text.contains("\n")
        }
    }()))

    results.append(("fact style lives in the character pack", {
        guard let book = actualPack?.phrases else { return false }
        let templates = book["fact"]?["neutral"] ?? []
        guard templates.contains(where: { $0.contains("{fact}") }), let sample = actualFacts.first else { return false }
        let rendered = PhraseSelector.chooseFact(book: book, fact: sample)
        return rendered.contains(sample.text)
    }()))

    results.append(("facts are optional for another character pack", {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("facts-optional-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("other")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data("""
            {"schemaVersion":1,"id":"other","displayName":"Другой",
             "palette":{"primary":"#123456","secondary":"#AABBCC","danger":"#FF0000","background":"#000000"},
             "speechStyle":"Кратко","sprites":{}}
            """.utf8).write(to: folder.appendingPathComponent("manifest.json"))
            try Data("{\"greeting\":{\"neutral\":[\"Привет\"]}}".utf8)
                .write(to: folder.appendingPathComponent("phrases.json"))
            let pack = try CharacterPackLoader.load(root: root, id: "other")
            try Data("{not-facts".utf8).write(to: folder.appendingPathComponent("facts.json"))
            let invalid = (try? CharacterPackLoader.load(root: root, id: "other")) == nil
            return pack.facts.isEmpty && invalid
        } catch { return false }
    }()))

    results.append(("invalid, duplicate and oversized fact catalogs are rejected", {
        let base = AmbientFact(id: "a-fact", text: "Текст", source: "Source",
                               sourceURL: "https://example.com", checked: "2026-11-13", topic: "space")
        let duplicate = (try? AmbientFactCatalog(facts: [base, base])) == nil
        let badDate = AmbientFact(id: "b-fact", text: "Текст", source: "Source",
                                  checked: "2026-02-30", topic: "space")
        let invalid = (try? AmbientFactCatalog(facts: [badDate])) == nil
        let tooMany = (try? AmbientFactCatalog(facts: (0...AmbientFactCatalog.maxFacts).map(fact))) == nil
        return duplicate && invalid && tooMany
    }()))

    results.append(("liveliness zero disables facts for a whole day", {
        guard let catalog else { return false }
        var policy = AmbientFactPolicy()
        var now = 0.0
        _ = policy.advance(now: now, context: AmbientFactContext(liveliness: 0), catalog: catalog)
        while now < 24 * 60 * 60 {
            now += 30
            if policy.advance(now: now, context: AmbientFactContext(liveliness: 0), catalog: catalog) != nil {
                return false
            }
        }
        return policy.recent.isEmpty
    }()))

    results.append(("base intervals follow 90/60/40/25 minutes", {
        guard let catalog else { return false }
        for level in 1...4 {
            var policy = AmbientFactPolicy()
            var now = 0.0
            _ = policy.advance(now: now, context: AmbientFactContext(liveliness: level), catalog: catalog)
            var shownAt: Double?
            while now < 24 * 60 * 60, shownAt == nil {
                now += 30
                if policy.advance(now: now, context: AmbientFactContext(liveliness: level), catalog: catalog) != nil {
                    shownAt = now
                }
            }
            let expected = AmbientFactPolicy.baseInterval(level)
            guard let shownAt, abs(shownAt - expected) <= 30 else { return false }
        }
        return true
    }()))

    results.append(("jitter stays inside ten percent for 100 facts", {
        guard let catalog else { return false }
        var policy = AmbientFactPolicy()
        var now = 0.0
        _ = policy.advance(now: now, context: AmbientFactContext(liveliness: 4), catalog: catalog)
        var shown = 0
        while shown < 100, now < 30 * 24 * 60 * 60 {
            now += 5
            if let fact = policy.advance(now: now, context: AmbientFactContext(liveliness: 4), catalog: catalog) {
                policy.recordShown(fact.id)
                guard let due = policy.nextDueAt else { return false }
                let gap = due - now
                let base = AmbientFactPolicy.baseInterval(4)
                guard gap >= base * 0.9 - 0.001, gap <= base * 1.1 + 0.001 else { return false }
                shown += 1
            }
        }
        return shown == 100
    }()))

    results.append(("recent twenty IDs are excluded and an exhausted catalog stays silent", {
        guard let smallCatalog = try? AmbientFactCatalog(facts: (0..<25).map(fact)) else { return false }
        var policy = AmbientFactPolicy()
        var now = 0.0
        _ = policy.advance(now: now, context: AmbientFactContext(liveliness: 4), catalog: smallCatalog)
        var ids: [String] = []
        while ids.count < 20, now < 24 * 60 * 60 {
            now += 5
            if let fact = policy.advance(now: now, context: AmbientFactContext(liveliness: 4), catalog: smallCatalog) {
                ids.append(fact.id)
                policy.recordShown(fact.id)
            }
        }
        guard ids.count == 20 else { return false }
        var recent = Set(policy.recent)
        guard recent.count == 20 else { return false }
        var noRecent = true
        while now < 48 * 60 * 60 {
            now += 5
            if let fact = policy.advance(now: now, context: AmbientFactContext(liveliness: 4), catalog: smallCatalog) {
                if recent.contains(fact.id) { noRecent = false; break }
                policy.recordShown(fact.id)
                recent = Set(policy.recent)
            }
        }
        guard noRecent, policy.shown.count == 25 else { return false }

        guard let tiny = try? AmbientFactCatalog(facts: (0..<3).map(fact)) else { return false }
        var exhausted = AmbientFactPolicy()
        now = 0
        _ = exhausted.advance(now: now, context: AmbientFactContext(liveliness: 4), catalog: tiny)
        var shown = 0
        while shown < 3, now < 24 * 60 * 60 {
            now += 5
            if let fact = exhausted.advance(now: now, context: AmbientFactContext(liveliness: 4), catalog: tiny) {
                exhausted.recordShown(fact.id)
                shown += 1
            }
        }
        guard shown == 3 else { return false }
        while now < 48 * 60 * 60 {
            now += 5
            if exhausted.advance(now: now, context: AmbientFactContext(liveliness: 4), catalog: tiny) != nil {
                return false
            }
        }
        return true
    }()))

    results.append(("quiet, input, response, recording and reminders suppress without catch-up", {
        guard let catalog else { return false }
        for context in [
            AmbientFactContext(quiet: true),
            AmbientFactContext(inputActive: true),
            AmbientFactContext(busy: true),
            AmbientFactContext(recording: true),
            AmbientFactContext(reminderPending: true),
        ] {
            var policy = AmbientFactPolicy()
            _ = policy.advance(now: 0, context: context, catalog: catalog)
            let due = AmbientFactPolicy.baseInterval(2)
            guard policy.advance(now: due, context: context, catalog: catalog) == nil else { return false }
            guard let shifted = policy.nextDueAt, shifted > due else { return false }
            guard policy.advance(now: shifted, context: AmbientFactContext(liveliness: 2),
                                 catalog: catalog) != nil else { return false }
        }
        return true
    }()))

    results.append(("sleep and wake do not replay a missed fact", {
        guard let catalog else { return false }
        var policy = AmbientFactPolicy()
        _ = policy.advance(now: 0, context: AmbientFactContext(liveliness: 1), catalog: catalog)
        guard policy.advance(now: 8 * 60, context: AmbientFactContext(liveliness: 1), catalog: catalog) == nil,
              let due = policy.nextDueAt, due > 8 * 60 + 80 * 60 else { return false }
        policy.didWake(now: 12 * 60, liveliness: 1)
        guard policy.advance(now: 12 * 60, context: AmbientFactContext(liveliness: 1), catalog: catalog) == nil,
              let wakeDue = policy.nextDueAt, wakeDue >= 12 * 60 + 80 * 60 else { return false }
        return policy.advance(now: wakeDue, context: AmbientFactContext(liveliness: 1), catalog: catalog) != nil
    }()))

    results.append(("fact yields to errors, results, translations and reminders", {
        let t0 = Date(timeIntervalSince1970: 1_780_000_000)
        var queue = BubbleQueue()
        queue.enqueue(BubbleEvent(id: "fact", kind: .fact, text: "fact", createdAt: t0))
        queue.enqueue(BubbleEvent(id: "reminder", kind: .reminder, text: "reminder",
                                  createdAt: t0.addingTimeInterval(1)))
        guard queue.best()?.id == "reminder", queue.event(id: "fact") != nil else { return false }
        queue.enqueue(BubbleEvent(id: "translation", kind: .translation, text: "translation",
                                  createdAt: t0.addingTimeInterval(2)))
        guard queue.best()?.id == "translation", queue.event(id: "fact") != nil else { return false }
        queue.enqueue(BubbleEvent(id: "result", kind: .requestedResult, text: "result",
                                  createdAt: t0.addingTimeInterval(3)))
        guard queue.best()?.id == "result", queue.event(id: "fact") != nil else { return false }
        queue.enqueue(BubbleEvent(id: "error", kind: .error, text: "error",
                                  createdAt: t0.addingTimeInterval(4)))
        guard queue.best()?.id == "error", queue.event(id: "fact") != nil else { return false }
        queue.removeAll(kinds: [.fact])
        return queue.event(id: "fact") == nil && queue.event(id: "error") != nil
    }()))

    results.append(("chat fact text is exact, sourced and idempotent", {
        guard let fact = actualFacts.first,
              let packCatalog = try? AmbientFactCatalog(facts: actualFacts) else { return false }
        var log = AmbientFactChatLog()
        guard let text = log.consume(fact) else { return false }
        let again = log.consume(fact)
        let second = packCatalog.fact(id: fact.id)
        return text.contains(fact.text) && text.contains(fact.source)
            && fact.sourceURL.map { text.contains($0) } == true
            && text.contains(fact.checked) && again == nil && log.contains(fact.id) && second != nil
    }()))

    results.append(("bubble detail names source and check date", {
        guard let fact = actualFacts.first else { return false }
        let detail = AmbientFactPresentation.bubbleDetail(fact)
        return detail.contains(fact.source) && detail.contains(fact.checked)
            && detail.count <= 240
    }()))

    results.append(("history store caps, deduplicates and preserves corrupt files", {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("facts-history-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("ambient-facts.json")
        let store = AmbientFactHistoryStore(file: file)
        let ids = (0..<30).map { "fact-\($0)" }
        guard (try? store.save(recentIDs: ids + ["fact-29"], shownIDs: ids)) != nil else { return false }
        let loaded = store.load()
        guard loaded.recentIDs.count == 20, loaded.recentIDs.last == "fact-29",
              Set(loaded.recentIDs).count == 20, loaded.shownIDs.count == 30 else { return false }
        let corrupt = Data("not-json".utf8)
        try? corrupt.write(to: file)
        guard store.load() == .empty else { return false }
        let after = try? Data(contentsOf: file)
        return after == corrupt
    }()))

    results.append(("ambient facts setting defaults on and survives migration", {
        let defaults = Settings()
        guard defaults.ambientFacts else { return false }
        var off = defaults
        off.ambientFacts = false
        guard let roundTrip = (try? JSONEncoder().encode(off))
            .flatMap({ try? JSONDecoder().decode(Settings.self, from: $0) }) else { return false }
        guard !roundTrip.ambientFacts else { return false }
        let object = (try? JSONEncoder().encode(defaults))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        var legacy = object ?? [:]
        legacy.removeValue(forKey: "ambientFacts")
        return (try? JSONSerialization.data(withJSONObject: legacy))
            .flatMap { try? JSONDecoder().decode(Settings.self, from: $0) }?.ambientFacts == true
    }()))

    return results
}

private func fact(_ index: Int) -> AmbientFact {
    AmbientFact(
        id: "fact-\(index)",
        text: "Проверенный факт номер \(index).",
        source: "Fixture source",
        sourceURL: "https://example.com/\(index)",
        checked: "2026-11-13",
        topic: "test"
    )
}
