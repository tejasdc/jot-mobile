@MainActor
extension FullKeyboardEngine {
    func ownsLiveWord(_ word: String) -> Bool {
        (target.selectedText ?? "").isEmpty && ownsWord(word, before: typingContext)
    }

    /// Carry the keyboard's proof across a rewrite of letters within the current word.
    func noteLiveWordEdit(_ edit: (delete: Int, insert: String), before: String?) {
        guard let token = AutocorrectEngine.currentToken(in: before) else {
            noteKnownFieldEdit(inserted: edit.insert, backspace: false, before: before)
            return
        }
        let rewritten = String(token.dropLast(edit.delete)) + edit.insert
        noteOwnedReplacement(
            before: before, replaced: token, inserted: rewritten,
            wasOwned: ownsWord(token, before: before)
        )
    }
}
