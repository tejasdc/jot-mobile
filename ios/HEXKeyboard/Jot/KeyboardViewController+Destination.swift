import UIKit

extension KeyboardViewController {
    /// What the keyboard can see of the box it is in, as `DictationDestination` reads it.
    private func jotField(before: String?) -> DictationDestination.Field {
        let proxy = textDocumentProxy
        var field = DictationDestination.Field(before: before ?? "")
        field.returnKey = proxy.returnKeyType == .send ? "send" : proxy.returnKeyType == .go ? "go" : "\(proxy.returnKeyType?.rawValue ?? 0)"
        field.keyboardType = proxy.keyboardType == .emailAddress ? "emailAddress" : proxy.keyboardType == .URL ? "URL" : "\(proxy.keyboardType?.rawValue ?? 0)"
        field.contentType = proxy.textContentType??.rawValue ?? ""
        field.isSecure = proxy.isSecureTextEntry ?? false
        return field
    }

    /// The dictation, formatted for the kind of box it is going into.
    func jotDestinationFormatted(_ text: String, before: String?) -> String {
        let field = jotField(before: before)
        let choice = DictationDestination.choice(for: field, in: KeyboardBridge.sharedDefaults ?? .standard)
        let destination = DictationDestination.resolve(choice, for: field)
        KeyboardProbeLog.shared.write("destination \(destination.rawValue) (\(choice.rawValue)) box \(field.signature)")
        JotLearning.shared.lastDestination = destination.rawValue
        JotLearning.shared.lastBox = field.signature
        return DictationDestination.format(text, as: destination)
    }

    /// The occasion My style writes for in the box he is in now: what he chose for this kind of
    /// box, else what the box shows; its own style when that tells nothing.
    func jotRegister() -> WritingRegister {
        let before = JotAutofillPrivacy.blocksHostTextRetention ? nil : textDocumentProxy.documentContextBeforeInput
        let field = jotField(before: before)
        let choice = DictationDestination.choice(for: field, in: KeyboardBridge.sharedDefaults ?? .standard)
        return WritingRegister(DictationDestination.resolve(choice, for: field))
    }
}
