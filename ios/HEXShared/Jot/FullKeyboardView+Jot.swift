import UIKit

/// The Jot key menu's rows Hex doesn't have: recent dictations to put in again, and My style
/// or Listen for this on the selected text.
extension FullKeyboardView {
    func configureJotRows(of menu: HexStyleMenuView) {
        guard model.hasFullAccess else { return }
        let recent = DictationHistory().entries(limit: 5).map(\.text).filter { !$0.isEmpty }
        var rewrite: (() -> Void)?
        var listenTitle: String?
        var listen: (() -> Void)?
        if let selected = engine.target.selectedText, !selected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            rewrite = { [weak self] in
                self?.dismissStyleMenu()
                self?.rewriteSelection(selected)
            }
            if let word = JotSpeechList.word(from: selected) {
                let picked = JotSpeechList().isPicked(word)
                listenTitle = picked ? String(localized: "Stop listening for this") : String(localized: "Listen for this")
                listen = { [weak self] in
                    self?.dismissStyleMenu()
                    self?.setListening(!picked, for: word)
                }
            }
        }
        menu.jotRows = JotStyleMenu(
            recentDictations: recent,
            onInsertRecent: { [weak self] text in
                self?.dismissStyleMenu()
                self?.insertJotText(text)
            },
            onRewrite: { [weak self] in
                self?.dismissStyleMenu()
                self?.startRewrite()
            },
            onRewriteSelection: rewrite,
            listenTitle: listenTitle,
            onListen: listen,
            onUseApplePasswords: { [weak self] in
                self?.dismissStyleMenu()
                self?.switchToApplePasswords()
            },
            destinationTitle: destinationChoice.title,
            onCycleDestination: { [weak self] in self?.cycleDestination() }
        )
    }

    /// Starts a dictation as a tap on the J. key does, timed from now.
    func dictate(from source: String) {
        model.onHexKeyPress?(Date().timeIntervalSince1970)
        hexKeyHeld(from: source)
    }

    private func setListening(_ listening: Bool, for word: String) {
        let list = JotSpeechList()
        guard listening else {
            list.stopListening(for: word)
            return showJotNote("No longer one of your words to listen for: \(word)")
        }
        switch list.listen(for: word) {
        case .added: showJotNote("Listening for \(word)")
        case .full: showJotNote("Your list is full at \(JotSpeechList.limit) words")
        }
    }

    /// A switch lands on Apple's keyboard only when no Emoji or other keyboard is on, and
    /// iOS's keyboard list needs the globe's own touch, so otherwise say how to get there.
    private func switchToApplePasswords() {
        if KeyboardInputModes.route(numberPad: false) == .next, currentPosture?.splitsKeyboard == false {
            hostController?.advanceToNextInputMode()
        } else {
            showJotNote("Hold the globe and pick Apple's keyboard for saved passwords")
        }
    }

    var destinationField: DictationDestination.Field {
        DictationDestination.Field(
            returnKey: engine.target.returnKeyType == .send ? "send" : engine.target.returnKeyType == .go ? "go" : "\(engine.target.returnKeyType?.rawValue ?? 0)",
            keyboardType: engine.target.keyboardType == .emailAddress ? "emailAddress" : engine.target.keyboardType == .URL ? "URL" : "\(engine.target.keyboardType?.rawValue ?? 0)",
            contentType: engine.target.textContentType?.rawValue ?? "",
            before: JotAutofillPrivacy.blocksHostTextRetention
                ? "" : engine.target.documentContextBeforeInput ?? ""
        )
    }

    private var destinationChoice: DictationDestination {
        DictationDestination.choice(for: destinationField, in: KeyboardBridge.sharedDefaults ?? .standard)
    }

    private func cycleDestination() {
        let next = destinationChoice.next
        DictationDestination.remember(next, for: destinationField, in: KeyboardBridge.sharedDefaults ?? .standard)
        dismissStyleMenu()
        showJotNote(next == .automatic ? "Formatting this kind of box automatically"
            : "Formatting this kind of box as \(next.title.dropFirst(8).lowercased())")
    }

    private func insertJotText(_ text: String) {
        engine.commitHangulComposition()
        let before = engine.target.documentContextBeforeInput
        let after = engine.target.documentContextAfterInput
        let insertion = TranscriptFormatter.insertionText(for: text, beforeContext: before, afterContext: after)
        engine.target.insertText(insertion)
        let retainContext = !JotAutofillPrivacy.blocksHostTextRetention
        let safeBefore = retainContext ? before ?? "" : ""
        let safeAfter = retainContext ? after ?? "" : ""
        didInsertDictation(insertion, before: safeBefore, after: safeAfter)
        JotRewrite.shared.remember(JotLastDictation(text: insertion, before: safeBefore, after: safeAfter))
    }

    private func rewriteSelection(_ selected: String) {
        let language = model.effectiveLanguage ?? "en-US"
        showJotNote("Rewriting…")
        Task { [weak self] in
            let result = await MyStyleRewriter.rewrite(selected, language: language, writer: AppleOnDeviceWriter())
            guard let self else { return }
            switch result {
            case .success(let text):
                // Only over the text it was asked about.
                guard self.engine.target.selectedText == selected else {
                    return self.showJotNote("The selection changed, so nothing was rewritten")
                }
                self.engine.target.insertText(text)
                self.showJotNote(nil)
            case .failure(let error):
                self.showJotNote("Not rewritten: \(error.fallback.reason)")
            }
        }
    }

    /// Records what he wants changed. The text is fixed now: the selection, or else the last
    /// dictation if the field still holds it, so he never speaks for nothing.
    private func startRewrite() {
        guard !JotRewrite.shared.isReplacing else { return }
        engine.commitHangulComposition()
        engine.clearPendingSelectionDictation()
        if let reason = AppleOnDeviceWriter().unavailableReason { return showJotNote("Can't rewrite: \(reason)") }
        // The instruction is recorded here even while Jot's app holds a warm session, whose
        // dictations are formatted and inserted as text.
        guard let record = model.onLocalDictateTap else {
            return showJotNote("The keyboard can't record right now, so nothing was rewritten")
        }
        let selected = engine.target.selectedText
        let selection = selected.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        var last: JotLastDictation?
        if selection == nil {
            switch lastDictationSpot() {
            case .success(let spot): last = spot.last
            case .failure(let refusal): return showJotNote(refusal.note)
            }
        }
        let document = engine.target.documentIdentifier
        model.onHexKeyAbandon?()
        // Timed from this pick, not from when the finger came down on the J. key.
        model.onHexKeyPress?(Date().timeIntervalSince1970)
        showJotNote(nil)
        JotRewrite.shared.listen(start: record) { [weak self] instruction in
            self?.rewrite(selection: selection, last: last, following: instruction, in: document)
        }
    }

    /// Where the last dictation is from the cursor. A nil plan: the field shows only its end,
    /// so it is checked by walking back through it before it is replaced.
    private func lastDictationSpot(of target: JotLastDictation? = nil) -> Result<(last: JotLastDictation, plan: DictationUndo.Plan?), JotRewriteRefusal> {
        guard let last = target ?? JotRewrite.shared.currentDictation else { return .failure(.nothingToRewrite) }
        let before = engine.target.documentContextBeforeInput ?? ""
        let after = engine.target.documentContextAfterInput ?? ""
        let selected = engine.target.selectedText
        // Right before the cursor, even when the same words are also earlier in the field.
        if before.hasSuffix(last.text), after.hasPrefix(last.after) || last.after.hasPrefix(after) {
            return .success((last, DictationUndo.Plan(toEnd: 0, delete: last.text.count, back: 0)))
        }
        let undo = DictationUndo(text: last.text, before: last.before, after: last.after)
        if let plan = undo.plan(before: before, after: after, selected: selected) {
            return .success((last, plan))
        }
        if selected?.isEmpty ?? true, engine.target.hasText,
           JotHiddenText.partlyShown(last.text, after: last.after, in: JotTargetField(engine.target)) {
            return .success((last, nil))
        }
        return .failure(.changed)
    }

    /// Instructions spoken after the mark with no words of their own to change. What they apply
    /// to is fixed in this order: the selection, else the last dictation if the field still holds
    /// it, else nothing is changed and he is told. "Keep the original" puts back what stood
    /// there before the last change.
    func reviseWriting(_ instructions: [String], language: String, record: UUID?) {
        guard !JotRewrite.shared.isReplacing else { return }
        if JotAutofillPrivacy.blocksHostTextRetention, !(engine.target.selectedText ?? "").isEmpty {
            return showJotNote("Spoken revisions can use Gari’s last dictation. For other text, use Rewrite.")
        }
        engine.commitHangulComposition()
        engine.clearPendingSelectionDictation()
        if let bookmark = instructions.first.flatMap(SpokenMark.bookmark) {
            return reviseBookmarked(bookmark, language: language, record: record)
        }
        let selected = engine.target.selectedText
        let selection = selected.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        var last: JotLastDictation?
        if selection == nil {
            switch lastDictationSpot() {
            case .success(let spot): last = spot.last
            case .failure(let refusal): return showJotNote(refusal.note)
            }
        }
        let restores = instructions.allSatisfy(SpokenMark.isKeepOriginal)
        var original: String?
        if restores {
            guard let kept = JotRewrite.shared.keptOriginal(of: selection ?? last?.text ?? "") else {
                return showJotNote("Nothing earlier to keep: this text hasn't been changed")
            }
            original = kept
        } else if let reason = AppleOnDeviceWriter().unavailableReason {
            return showJotNote("Can't revise: \(reason)")
        }
        rewrite(
            selection: selection, last: last,
            following: JotRewrite.Instruction(
                text: instructions.joined(separator: "; then "), language: language, record: record
            ),
            in: engine.target.documentIdentifier, restoring: original
        )
    }

    /// "Mark this paragraph [as the plan]" remembers the last dictation's last paragraph;
    /// "go back to the marked paragraph and …" changes that paragraph where it stands.
    private func reviseBookmarked(_ bookmark: SpokenMark.Bookmark, language: String, record: UUID?) {
        switch bookmark {
        case .mark(let name):
            guard case .success(let spot) = lastDictationSpot(),
                  let paragraph = spot.last.text.components(separatedBy: "\n")
                    .last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
            else { return showJotNote("Nothing to mark. Dictate a paragraph first") }
            JotBookmarks().save(JotBookmarkMark(name: name, paragraph: paragraph), in: spot.last)
            showJotNote(name.map { "Marked this paragraph as “\($0)”" } ?? "Marked this paragraph")
        case .goBack(let name, let then):
            guard let marked = JotBookmarks().find(name) else {
                return showJotNote(name.map { "No paragraph marked “\($0)”" } ?? "No paragraph is marked yet")
            }
            guard !then.isEmpty else { return showJotNote("Say what to change in it, after “go back to the marked paragraph and”") }
            if let reason = AppleOnDeviceWriter().unavailableReason { return showJotNote("Can't revise: \(reason)") }
            guard case .success = lastDictationSpot(of: marked.dictation) else {
                return showJotNote("The marked paragraph isn't here as Gari wrote it")
            }
            rewrite(
                selection: nil, last: marked.dictation,
                following: JotRewrite.Instruction(text: then, language: language, record: record),
                in: engine.target.documentIdentifier, within: marked.paragraph
            )
        }
    }

    private func rewrite(
        selection: String?, last: JotLastDictation?, following instruction: JotRewrite.Instruction, in document: UUID?,
        restoring original: String? = nil, within paragraph: String? = nil
    ) {
        guard let input = selection ?? last?.text else { return }
        showJotNote(original == nil ? "Rewriting…" : "Putting the original back…")
        Task { [weak self] in
            let started = Date()
            // The exact earlier text, never a regenerated one; otherwise the same reading of the
            // instruction as for a mark spoken inside a dictation.
            let result: (output: String?, refusal: String?, declined: String?)
            if let original {
                result = (original, nil, nil)
            } else {
                result = await AppleOnDeviceWriter().revise(
                    (paragraph ?? input).trimmingCharacters(in: .whitespacesAndNewlines),
                    following: instruction.text, language: instruction.language, style: .polished
                )
            }
            guard let self else { return }
            var entry = DictationRecord.Rewrite(
                source: selection == nil ? .lastDictation : .selection,
                instruction: instruction.text, input: input, output: result.output,
                milliseconds: Int((Date().timeIntervalSince(started) * 1000).rounded())
            )
            let ids = [last?.record, instruction.record]
            @MainActor func refuse(_ reason: String, note: String) {
                entry.notApplied = reason
                JotRewrite.shared.refused(entry, records: ids)
                self.showJotNote(note)
            }
            guard let output = result.output, result.refusal == nil else {
                let reason = result.refusal ?? "there was no answer"
                if let errorCase = result.declined {
                    return refuse("\(reason) (\(errorCase))", note: InstructionWriter.declinedNote([instruction.text]))
                }
                return refuse(reason, note: "Not rewritten: \(reason)")
            }
            // Only over the text it was asked about, checked again after the model's seconds.
            let moved = "the text changed meanwhile"
            guard self.engine.target.documentIdentifier == document else {
                return refuse(moved, note: "You moved to another box, so nothing was rewritten")
            }
            // A marked paragraph changes where it stands; the rest of its dictation is untouched.
            var whole = output
            if let paragraph {
                guard let range = input.range(of: paragraph) else {
                    return refuse(moved, note: "The marked paragraph isn't here as Gari wrote it")
                }
                whole = input.replacingCharacters(in: range, with: JotRewrite.replacement(output, for: paragraph))
            }
            let replacement = JotRewrite.replacement(whole, for: input)
            if let selection {
                guard self.engine.target.selectedText == selection else {
                    return refuse(moved, note: "The selection changed, so nothing was rewritten")
                }
                JotRewrite.shared.settleDictationEdits()
                let before = self.engine.target.documentContextBeforeInput ?? ""
                let after = self.engine.target.documentContextAfterInput ?? ""
                self.engine.target.insertText(replacement)
                self.showRewritten(replacement, over: input, before: before, after: after, last: nil, entry: entry, ids: ids)
            } else {
                switch self.lastDictationSpot(of: paragraph == nil ? nil : last) {
                case .failure(let refusal):
                    refuse(moved, note: refusal.note)
                case .success(let spot):
                    guard spot.last == last else { return refuse(moved, note: JotRewriteRefusal.changed.note) }
                    if let plan = spot.plan {
                        JotRewrite.shared.settleDictationEdits()
                        self.replaceDictation(plan, with: replacement)
                    } else {
                        let hidden = JotHiddenText(
                            spot.last.text, before: spot.last.before, after: spot.last.after,
                            in: JotTargetField(self.engine.target)
                        )
                        guard await JotRewrite.shared.replace(hidden, with: replacement) else {
                            return refuse("the field didn't match the dictation all the way", note: JotRewriteRefusal.partlyHidden.note)
                        }
                    }
                    self.showRewritten(
                        replacement, over: input, before: spot.last.before, after: spot.last.after,
                        last: spot.last, entry: entry, ids: ids
                    )
                }
            }
        }
    }

    /// A keyboard can't select text, so the dictation is deleted from its end as Undo does.
    private func replaceDictation(_ plan: DictationUndo.Plan, with text: String) {
        let target = engine.target
        if plan.toEnd != 0 { target.adjustTextPosition(byCharacterOffset: plan.toEnd) }
        for _ in 0..<plan.delete { target.deleteBackward() }
        target.insertText(text)
        // Back to where the cursor was, which for one before the dictation is past the new text.
        let back = plan.back < 0 ? plan.back - text.utf16.count : plan.back
        if back != 0 { target.adjustTextPosition(byCharacterOffset: back) }
    }

    /// The strip's Undo puts the original back.
    private func showRewritten(
        _ text: String, over original: String, before: String, after: String,
        last: JotLastDictation?, entry: DictationRecord.Rewrite, ids: [UUID?]
    ) {
        JotRewrite.shared.wrote(text, over: original, last: last, rewrite: entry, records: ids)
        showJotNote(nil)
        showJotChange(old: original, new: text)
        didInsertDictation(text, before: before, after: after)
    }

    /// Undo has deleted `text`; a rewrite's original goes back where it was.
    func restoreRewritten(_ text: String, plan: DictationUndo.Plan) {
        guard let original = JotRewrite.shared.undone(text) else { return }
        engine.target.insertText(original)
        if plan.back < 0 { engine.target.adjustTextPosition(byCharacterOffset: -original.utf16.count) }
    }

    /// Undo of a rewrite too long for the field to show: checked and replaced the same way.
    /// False for anything else, which Undo takes back as usual.
    func undoHiddenRewrite(_ undo: DictationUndo) -> Bool {
        guard !JotRewrite.shared.isReplacing else { return true }
        let field = JotTargetField(engine.target)
        guard let original = JotRewrite.shared.original(of: undo.text), engine.target.selectedText?.isEmpty ?? true,
              JotHiddenText.partlyShown(undo.text, after: undo.after, in: field)
        else { return false }
        hideUndo()
        let hidden = JotHiddenText(undo.text, before: undo.before, after: undo.after, in: field)
        Task { [weak self] in
            let undone = await JotRewrite.shared.replace(hidden, with: original)
            guard let self else { return }
            if undone {
                JotRewrite.shared.undone(undo.text)
                self.onUndoDictation?()
            } else {
                self.showJotNote("Couldn't check all of the rewrite, so nothing was undone")
            }
            self.engine.forgetTextAroundKeys()
            self.engine.textDidChange()
            self.refreshReturnKey()
        }
        return true
    }

    /// Stays until the next dictation or its ✕.
    func showJotNote(_ note: String?) {
        model.jotNote = note
        refreshStrip()
    }

    /// Shows `new` in place of `old` for a moment (`JotChangeNote`).
    func showJotChange(old: String, new: String) {
        guard model.hasFullAccess else { return }
        JotChangeNote.shared.show(old: old, new: new) { [weak self] in self?.refreshStrip() }
    }

    var jotNotice: KeyboardStripNotice? {
        if model.hasFullAccess, let change = JotChangeNote.shared.current {
            return KeyboardStripNotice(title: change.string, detail: "", button: "", dismissible: true, attributedTitle: change)
        }
        guard model.hasFullAccess, let note = model.jotNote else { return nil }
        return KeyboardStripNotice(title: note, detail: "", button: "", dismissible: true)
    }
}

/// The keyboard's field, for walking through a long text.
@MainActor
private final class JotTargetField: JotField {
    private let target: any KeyboardTextTarget

    init(_ target: any KeyboardTextTarget) { self.target = target }

    var documentContextBeforeInput: String? { target.documentContextBeforeInput }
    var documentContextAfterInput: String? { target.documentContextAfterInput }
    var documentIdentifier: UUID? { target.documentIdentifier }
    func insertText(_ text: String) { target.insertText(text) }
    func deleteBackward() { target.deleteBackward() }
    func adjustTextPosition(byCharacterOffset offset: Int) { target.adjustTextPosition(byCharacterOffset: offset) }
}

/// His own addresses in an email box (`JotEmailChips`).
@MainActor
extension FullKeyboardView {
    /// The addresses to offer now: only in an email box, with nothing selected, and never while
    /// recording.
    func jotEmailChips() -> [String] {
        // Wired here, on first use, so Hex's strip setup keeps its lines.
        stripView.jotEmails.onPick = { [weak self] in self?.jotTypeEmail($0) }
        guard !showsRecording,
              JotSignIn.startsWithEmail(textContentType: engine.target.textContentType, keyboardType: engine.target.keyboardType),
              engine.target.isSecureTextEntry != true,
              (engine.target.selectedText ?? "").isEmpty else { return [] }
        return JotEmailChips.chips(
            typedBefore: engine.target.documentContextBeforeInput ?? "",
            saved: JotEmailChips.saved()
        )
    }

    /// Keep the same route to Passwords while a partial address still has a match.
    func jotEmailPasswords(over offer: KeyboardClipboardOffer?, emails: [String]) -> KeyboardClipboardOffer? {
        guard offer == nil, !emails.isEmpty,
              let route = KeyboardInputModes.route(numberPad: false) else { return offer }
        return .passwords(canPaste: false, opensList: route == .list || currentPosture?.splitsKeyboard != false)
    }

    /// Types the legacy strip chip's remaining address without treating host text as learning or
    /// dictation input. Address values now live in the shared detail store after migration.
    func jotTypeEmail(_ address: String) {
        keyFeedback()
        typingLog?.endSession(reason: "email_address")
        JotCodes.shared.willType?()
        engine.commitHangulComposition()
        engine.forgetTextAroundKeys()
        let target = engine.target
        guard (target.selectedText ?? "").isEmpty else { return refreshStrip() }
        let suffix = JotEmailChips.suffix(of: address, typed: target.documentContextBeforeInput ?? "")
        guard !suffix.isEmpty else { return refreshStrip() }
        guard JotAutofillPrivacy.protectBeforeFill() else {
            return showJotNote("Couldn't protect that email address, so nothing was inserted. Try again.")
        }
        target.insertText(suffix)
        engine.textDidChange()
        refreshStrip()
    }
}
