import UIKit

/// Saved passwords (iOS Passwords, 1Password and other AutoFill apps) show only in the bar
/// above Apple's keyboard, so what Jot can do is get him there. Hex offers that on boxes marked
/// username or password; most sign-ins start with an email box, so Jot offers it there too.
enum JotSignIn {
    static func startsWithEmail(textContentType: UITextContentType?, keyboardType: UIKeyboardType?) -> Bool {
        textContentType == .emailAddress || keyboardType == .emailAddress
    }
}
