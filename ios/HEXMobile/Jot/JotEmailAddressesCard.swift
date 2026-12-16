import SwiftUI

/// Settings › Keyboard › Your email addresses: the list the keyboard offers as chips in email
/// boxes (`JotEmailChips`). Kept on this iPhone only.
struct JotEmailAddressesCard: View {
    @State private var addresses = JotEmailChips.saved()
    @State private var draft = ""
    @FocusState private var typing: Bool

    var body: some View {
        SettingsCard {
            SettingsRowLabel(
                title: String(localized: "Your email addresses"),
                detail: String(localized: "In email boxes, the keyboard offers these as one tap. They stay on this iPhone.")
            )
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)

            ForEach(addresses, id: \.self) { address in
                SettingsDivider()
                HStack {
                    Text(address)
                        .font(.body)
                        .foregroundStyle(HexTheme.textBase)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 12)
                    Button {
                        remove(address)
                    } label: {
                        Image(systemName: "minus.circle")
                            .foregroundStyle(HexTheme.textMuted)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(String(localized: "Delete \(address)"))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(minHeight: 44)
            }

            SettingsDivider()
            HStack {
                TextField(String(localized: "name@example.com"), text: $draft)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .focused($typing)
                    .onSubmit(add)
                Button(String(localized: "Add"), action: add)
                    .buttonStyle(.plain)
                    .foregroundStyle(JotEmailChips.normalized(draft) == nil ? HexTheme.textMuted : JotLedger.amber)
                    .disabled(JotEmailChips.normalized(draft) == nil)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
        }
    }

    private func add() {
        guard let address = JotEmailChips.normalized(draft) else { return }
        draft = ""
        guard !addresses.contains(where: { $0.caseInsensitiveCompare(address) == .orderedSame }) else { return }
        addresses.append(address)
        JotEmailChips.save(addresses)
    }

    private func remove(_ address: String) {
        addresses.removeAll { $0 == address }
        JotEmailChips.save(addresses)
    }
}
