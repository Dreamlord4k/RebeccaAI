import Foundation

var failures = 0
var passes = 0

func check(_ name: String, _ condition: Bool) {
    if condition { passes += 1; print("PASS \(name)") }
    else { failures += 1; print("FAIL \(name)") }
}

@main
struct A1VoiceDraftChecks {
    static func main() {
        let rid = UUID()
        let chat = UUID()

        // Append at the end; partial replacement does not duplicate.
        do {
            var draft = VoiceDraftSession(requestID: rid, chatID: chat,
                                          baseText: "Привет, ")
            _ = draft.apply(text: "мир", requestID: rid, chatID: chat)
            check("partial appends once", draft.currentText == "Привет, мир")
            let final = draft.apply(text: "мир!", requestID: rid, chatID: chat,
                                    isFinal: true)
            check("final replaces partial", final == "Привет, мир!")
            check("no duplicated partial", draft.currentText == "Привет, мир!")
        }

        // Selection is replaced; cancel restores the original draft.
        do {
            var draft = VoiceDraftSession(requestID: rid, chatID: chat,
                                          baseText: "Привет мир",
                                          selection: 7..<11)
            _ = draft.apply(text: "вселенная", requestID: rid, chatID: chat)
            check("selection replaced", draft.currentText == "Привет вселенная")
            _ = draft.apply(text: "космос", requestID: rid, chatID: chat)
            check("revision replaces same region", draft.currentText == "Привет космос")
            let restored = draft.cancel()
            check("cancel restores base selection", restored == "Привет мир")
        }

        // Manual edit is preserved; final appends instead of overwriting.
        do {
            var draft = VoiceDraftSession(requestID: rid, chatID: chat,
                                          baseText: "Начало ")
            _ = draft.apply(text: "голос", requestID: rid, chatID: chat)
            draft.noteManualEdit("Начало голос вручную")
            _ = draft.apply(text: "голос второй", requestID: rid, chatID: chat)
            check("partial replaces intact voice region and keeps manual suffix",
                  draft.currentText == "Начало голос второй вручную")
            _ = draft.apply(text: "голос второй", requestID: rid, chatID: chat,
                            isFinal: true)
            check("final does not duplicate the kept manual edit",
                  draft.currentText == "Начало голос второй вручную")
            let cancelled = draft.cancel()
            check("cancel keeps manual edit", cancelled.contains("вручную"))
        }

        // Editing the voice region itself preserves it and appends only the new suffix.
        do {
            var draft = VoiceDraftSession(requestID: rid, chatID: chat, baseText: "")
            _ = draft.apply(text: "голос", requestID: rid, chatID: chat)
            draft.noteManualEdit("голос2")
            _ = draft.apply(text: "голос второй", requestID: rid, chatID: chat,
                            isFinal: true)
            check("edited voice region is preserved without duplicate",
                  draft.currentText == "голос2 второй")
        }

        // Wrong request/chat cannot insert.
        do {
            var draft = VoiceDraftSession(requestID: rid, chatID: chat,
                                          baseText: "черновик")
            let wrong = draft.apply(text: "чужой", requestID: UUID(), chatID: chat)
            check("wrong requestID ignored", wrong == nil && draft.currentText == "черновик")
            let wrongChat = draft.apply(text: "чужой", requestID: rid, chatID: UUID())
            check("wrong chatID ignored", wrongChat == nil && draft.currentText == "черновик")
        }

        // UTF-16 offsets with an emoji before the caret.
        do {
            var draft = VoiceDraftSession(requestID: rid, chatID: chat,
                                          baseText: "🙂 ")
            _ = draft.apply(text: "тест", requestID: rid, chatID: chat)
            check("UTF-16 emoji draft", draft.currentText == "🙂 тест")
            let restored = draft.cancel()
            check("UTF-16 cancel", restored == "🙂 ")
        }

        // A final arriving after cancel must not insert.
        do {
            var draft = VoiceDraftSession(requestID: rid, chatID: chat, baseText: "x")
            _ = draft.apply(text: "голос", requestID: rid, chatID: chat)
            _ = draft.cancel()
            let late = draft.apply(text: "поздний", requestID: rid, chatID: chat,
                                   isFinal: true)
            check("late final after cancel ignored", late == nil && draft.currentText == "x")
        }

        // Gesture threshold and progress.
        do {
            check("39 pt does not lock", !MicGesturePolicy.shouldLock(verticalTranslation: -39))
            check("40 pt locks", MicGesturePolicy.shouldLock(verticalTranslation: -40))
            check("41 pt locks", MicGesturePolicy.shouldLock(verticalTranslation: -41))
            check("downward does not lock", !MicGesturePolicy.shouldLock(verticalTranslation: 20))
            check("progress clamps", MicGesturePolicy.progress(verticalTranslation: -80) == 1)
            check("release stops a plain hold",
                  MicGesturePolicy.shouldStopOnRelease(isRecording: true,
                                                       isLocked: false,
                                                       didLock: false))
            check("release after lock keeps capture",
                  !MicGesturePolicy.shouldStopOnRelease(isRecording: false,
                                                        isLocked: true,
                                                        didLock: true))
            check("release after drag threshold keeps capture",
                  !MicGesturePolicy.shouldStopOnRelease(isRecording: true,
                                                        isLocked: false,
                                                        didLock: true))
            check("release in finalizing does not stop again",
                  !MicGesturePolicy.shouldStopOnRelease(isRecording: false,
                                                        isLocked: false,
                                                        didLock: false))
        }

        print("A1 draft checks: \(passes) PASS, \(failures) FAIL")
        if failures > 0 { exit(1) }
    }
}
