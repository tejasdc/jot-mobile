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
            before: engine.target.documentContextBeforeInput ?? ""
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
        didInsertDictation(insertion, before: before ?? "", after: after ?? "")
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

    /// Stays until the next dictation or its ✕.
    func showJotNote(_ note: String?) {
        model.jotNote = note
        refreshStrip()
    }

    var jotNotice: KeyboardStripNotice? {
        guard model.hasFullAccess, let note = model.jotNote else { return nil }
        return KeyboardStripNotice(title: note, detail: "", button: "", dismissible: true)
    }
}
