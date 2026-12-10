extension KeyboardViewController {
    func seedJotVocabulary(in keyboard: FullKeyboardView) {
        keyboard.engine.autocorrect.setSyncedVocabulary(JotVocabulary().keyboardTerms())
    }

    func refreshJotVocabulary(keyboard: @escaping @MainActor @Sendable () -> FullKeyboardView?) {
        JotVocabularySync.runIfDue { terms in
            guard let keyboard = keyboard() else { return }
            keyboard.engine.autocorrect.setSyncedVocabulary(terms)
            keyboard.engine.refreshSuggestions()
        }
    }
}
