import UIKit

extension KeyboardViewController {
    /// The dictation, formatted for the kind of box it is going into.
    func jotDestinationFormatted(_ text: String, before: String?) -> String {
        let proxy = textDocumentProxy
        var field = DictationDestination.Field(before: before ?? "")
        field.returnKey = proxy.returnKeyType == .send ? "send" : proxy.returnKeyType == .go ? "go" : "\(proxy.returnKeyType?.rawValue ?? 0)"
        field.keyboardType = proxy.keyboardType == .emailAddress ? "emailAddress" : proxy.keyboardType == .URL ? "URL" : "\(proxy.keyboardType?.rawValue ?? 0)"
        field.contentType = proxy.textContentType??.rawValue ?? ""
        field.isSecure = proxy.isSecureTextEntry ?? false
        let choice = DictationDestination.choice(for: field, in: KeyboardBridge.sharedDefaults ?? .standard)
        let destination = DictationDestination.resolve(choice, for: field)
        KeyboardProbeLog.shared.write("destination \(destination.rawValue) (\(choice.rawValue)) box \(field.signature)")
        JotLearning.shared.lastDestination = destination.rawValue
        return DictationDestination.format(text, as: destination)
    }
}
