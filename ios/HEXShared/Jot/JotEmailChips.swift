import Foundation

/// His own email addresses, offered as one-tap chips in an email box: iOS gives the contact
/// card's address only to Apple's keyboard. The list lives in the App Group's defaults, edited in
/// the app (Settings › Keyboard), and never leaves this iPhone: nothing here reads Contacts or
/// the network, and no address is written into a dictation record, typing log or learning.
enum JotEmailChips {
    static let maxChips = 2
    static let key = "jot.emailAddresses"

    /// Runtime callers read the shared store. The app's Settings screen migrates the old App Group
    /// array once before edits, then removes the defaults copy after a successful Keychain write.
    static func saved() -> [String] {
        #if canImport(Security)
        let store = JotAutofillStore()
        let migrated = store.details().filter { $0.kind == .email && !$0.isPrivate }
            .compactMap { $0.fields["email"] }
        // Passive compatibility for the update window before the first app launch migrates the
        // old App Group array. The keyboard never writes to that legacy key.
        return migrated.isEmpty ? saved(in: KeyboardBridge.sharedDefaults) : migrated
        #else
        return []
        #endif
    }

    /// Compatibility seam for tests that exercise the legacy defaults encoding only.
    static func saved(in defaults: UserDefaults?) -> [String] {
        defaults?.stringArray(forKey: key) ?? []
    }

    /// Compatibility seam for tests that exercise the legacy defaults encoding only.
    static func save(_ addresses: [String], in defaults: UserDefaults?) {
        defaults?.set(addresses, forKey: key)
    }

    /// What he typed in the list, as one address, or nil when it is not one.
    static func normalized(_ raw: String) -> String? {
        let address = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return isFullAddress(address) ? address : nil
    }

    /// Whether the text is a whole address: something, an @, and a domain with a dot.
    static func isFullAddress(_ text: String) -> Bool {
        guard !text.contains(where: \.isWhitespace) else { return false }
        let parts = text.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty else { return false }
        let domain = parts[1].split(separator: ".", omittingEmptySubsequences: false)
        return domain.count >= 2 && domain.allSatisfy { !$0.isEmpty }
    }

    /// The saved addresses that continue what is typed before the cursor (all of them when the
    /// box is empty), at most two. None once the box holds a whole address.
    static func chips(typedBefore typed: String, saved: [String]) -> [String] {
        guard !isFullAddress(typed), !typed.contains(where: \.isWhitespace) else { return [] }
        let lowered = typed.lowercased()
        var seen = Set<String>()
        var chips: [String] = []
        for address in saved {
            let key = address.lowercased()
            guard key.hasPrefix(lowered), key.count > lowered.count, seen.insert(key).inserted else { continue }
            chips.append(address)
            if chips.count == maxChips { break }
        }
        return chips
    }

    /// What a tap inserts: the part of the address not typed yet.
    static func suffix(of address: String, typed: String) -> String {
        guard address.lowercased().hasPrefix(typed.lowercased()) else { return "" }
        return String(address.dropFirst(typed.count))
    }

    /// The chip's words: the address, cut with … when it is long.
    static func title(_ address: String, limit: Int = 24) -> String {
        address.count > limit ? String(address.prefix(limit - 1)) + "…" : address
    }
}
