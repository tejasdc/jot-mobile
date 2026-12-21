/// iOS AutoFill can complete with a different keyboard active and gives the provider no way
/// to identify the receiving field. After Gari fills anything, ambient host text is treated as
/// potentially filled across fields, keyboard processes and app restarts on this device.
@MainActor
enum JotAutofillPrivacy {
    private static let store = JotAutofillStore()
    private static var filledInThisProcess = false

    static var blocksHostTextRetention: Bool {
        if !filledInThisProcess { filledInThisProcess = store.hasExternalInsertion() }
        return filledInThisProcess
    }

    static func protectBeforeFill() -> Bool {
        guard store.markExternalInsertion() else { return false }
        filledInThisProcess = true
        return true
    }
}
