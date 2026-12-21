import Foundation

/// Backspace straight after space autocorrected a word puts back what you typed, in one press.
/// Hex does as Apple does (backspace takes the space and the strip offers your word). A
/// correction to an earlier word in the sentence keeps Hex's behaviour.
@MainActor
extension FullKeyboardEngine {
    func jotUndoesCorrection(source: String) -> Bool {
        // `lastSpaceAt` holds only until the next key, so this is the very next press.
        guard source == "key", lastSpaceAt != nil,
              let before = typingContext, before.hasSuffix(" "),
              autocorrect.revertibleCorrection(before: String(before.dropLast())) != nil
        else { return false }
        rememberShadowDelete(before: before, count: 1)
        noteKnownFieldEdit(inserted: "", backspace: true, before: before)
        withOwnEdit { target.deleteBackward() }
        autocorrect.noteDeleteAcrossCorrection(beforeDelete: before, afterDelete: typingContext)
        revertCorrection()
        return true
    }
}
