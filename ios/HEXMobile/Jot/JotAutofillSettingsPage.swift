import AuthenticationServices
import SwiftUI

/// Settings › Autofill. The app is the only place details are edited; the keyboard and the
/// credential provider read the same on-device store under their separate access groups.
struct JotAutofillSettingsPage: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var details: [JotAutofillDetail] = JotAutofillStore().details()
    @State private var groups: [JotAutofillGroup] = JotAutofillStore().groups()
    @State private var editing: JotAutofillDetail?
    @State private var addingKind: JotAutofillKind?
    @State private var addingGroup = false
    @State private var enablingProvider = false
    @State private var notice: String?
    @State private var unlockAttempt = UUID()
    @State private var privateDetailToDelete: JotAutofillDetail?

    private var store: JotAutofillStore { JotAutofillStore() }

    var body: some View {
        SettingsPageScaffold(title: "Autofill") {
            SettingsCard {
                SettingsRowLabel(
                    title: String(localized: "Your details, ready to fill"),
                    detail: String(localized: "Saved on this iPhone. After your first fill, Gari stops recording text from fields for typing logs and correction learning.")
                )
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)

                SettingsDivider()
                Button(action: enableCredentialProvider) {
                    HStack(spacing: 12) {
                        SettingsRowLabel(
                            title: String(localized: "Use Gari in AutoFill"),
                            detail: String(localized: "Makes your saved details available from iOS AutoFill, including secure fields.")
                        )
                        Spacer(minLength: 8)
                        Image(systemName: "arrow.up.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(JotLedger.amber)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(minHeight: 54)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            if let notice {
                Text(notice)
                    .font(.footnote)
                    .foregroundStyle(HexTheme.textMuted)
                    .padding(.horizontal, 4)
            }

            if !groups.isEmpty {
                SettingsSectionHeader(title: "Groups")
                SettingsCard {
                    ForEach(groups.indices, id: \.self) { index in
                        let group = groups[index]
                        if index > 0 { SettingsDivider() }
                        HStack(spacing: 12) {
                            Image(systemName: group.pinned ? "pin.fill" : "folder")
                                .foregroundStyle(JotLedger.amber)
                                .frame(width: 20)
                            SettingsRowLabel(
                                title: group.title,
                                detail: String(localized: "\(group.detailIDs.count) saved details")
                            )
                            Spacer()
                            Button {
                                remove(group)
                            } label: {
                                Image(systemName: "minus.circle")
                                    .foregroundStyle(HexTheme.textMuted)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(String(localized: "Delete group \(group.title)"))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .frame(minHeight: 50)
                        .contextMenu {
                            Button(group.pinned ? "Unpin" : "Pin", systemImage: group.pinned ? "pin.slash" : "pin") {
                                var changed = group
                                changed.pinned.toggle()
                                if store.save(changed) {
                                    refresh()
                                } else {
                                    notice = String(localized: "Gari could not save that group. Try again.")
                                }
                            }
                        }
                    }
                    SettingsDivider()
                    Button {
                        addingGroup = true
                    } label: {
                        SettingsLinkLabel(title: String(localized: "New group"), icon: "plus")
                    }
                    .buttonStyle(.plain)
                }
            } else {
                SettingsSectionHeader(title: "Groups")
                SettingsCard {
                    Button { addingGroup = true } label: {
                        SettingsLinkLabel(title: String(localized: "Create a group"), icon: "plus")
                    }
                    .buttonStyle(.plain)
                }
            }

            SettingsSectionHeader(title: "Saved details")
            SettingsCard {
                if details.isEmpty {
                    Text("Add details once, then choose which part to fill in any field.")
                        .font(.subheadline)
                        .foregroundStyle(HexTheme.textMuted)
                        .padding(16)
                } else {
                    ForEach(details.indices, id: \.self) { index in
                        let detail = details[index]
                        if index > 0 { SettingsDivider() }
                        Button { open(detail) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: detail.pinned ? "pin.fill" : detail.isPrivate ? "lock.fill" : detail.kind.icon)
                                    .foregroundStyle(detail.isPrivate ? HexTheme.textMuted : JotLedger.amber)
                                    .frame(width: 20)
                                SettingsRowLabel(
                                    title: detail.title,
                                    detail: detailSubtitle(detail)
                                )
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(HexTheme.textMuted)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .frame(minHeight: 52)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(detail.pinned ? "Unpin" : "Pin", systemImage: detail.pinned ? "pin.slash" : "pin") {
                                if store.setPinned(!detail.pinned, id: detail.id) {
                                    refresh()
                                } else {
                                    notice = String(localized: "Gari could not pin that detail. Try again.")
                                }
                            }
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                if detail.isPrivate { privateDetailToDelete = detail }
                                else { delete(detail) }
                            }
                        }
                    }
                }
                SettingsDivider()
                Menu {
                    ForEach(JotAutofillKind.allCases, id: \.self) { kind in
                        Button(kind.label, systemImage: kind.icon) { addingKind = kind }
                    }
                } label: {
                    SettingsLinkLabel(title: String(localized: "Add a detail"), icon: "plus")
                }
                .buttonStyle(.plain)
            }
        }
        .sheet(item: $editing, onDismiss: refresh) { detail in
            JotAutofillDetailEditor(detail: detail, groups: groups) { saved in
                save(saved)
            } onDelete: {
                delete(detail)
            }
        }
        .sheet(item: $addingKind, onDismiss: refresh) { kind in
            JotAutofillDetailEditor(
                detail: JotAutofillDetail(kind: kind, fields: [:]),
                groups: groups,
                onSave: { save($0) },
                onDelete: nil
            )
        }
        .sheet(isPresented: $addingGroup, onDismiss: refresh) {
            JotAutofillGroupEditor { title in
                let group = JotAutofillGroup(title: title, detailIDs: [], pinned: false)
                store.save(group)
                refresh()
            }
        }
        .confirmationDialog("Turn on Gari AutoFill?", isPresented: $enablingProvider, titleVisibility: .visible) {
            Button("Continue") {
                ASSettingsHelper.requestToTurnOnCredentialProviderExtension { opened in
                    DispatchQueue.main.async {
                        notice = opened
                            ? String(localized: "iOS opened its AutoFill settings. Choose Gari to turn it on.")
                            : String(localized: "Open Settings › General › AutoFill & Passwords and choose Gari.")
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("iOS will ask whether Gari can appear in its AutoFill menu. Sensitive details still require Face ID before they are inserted.")
        }
        .onAppear {
            store.migrateLegacyEmails(defaults: UserDefaults(suiteName: "group.com.jot.mobile.shared"))
            refresh()
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .background else { return }
            unlockAttempt = UUID()
            privateDetailToDelete = nil
            if editing?.isPrivate == true { editing = nil }
            addingKind = nil
        }
        .alert("Delete private detail?", isPresented: Binding(
            get: { privateDetailToDelete != nil },
            set: { if !$0 { privateDetailToDelete = nil } }
        )) {
            Button("Delete", role: .destructive) {
                if let privateDetailToDelete { delete(privateDetailToDelete) }
                privateDetailToDelete = nil
            }
            Button("Cancel", role: .cancel) {
                privateDetailToDelete = nil
            }
        } message: {
            Text("This removes the saved detail from Gari even if Face ID can no longer unlock it.")
        }
    }

    private func refresh() {
        details = store.details()
        groups = store.groups()
    }

    private func detailSubtitle(_ detail: JotAutofillDetail) -> String {
        let groupsForDetail = groups.filter { detail.groupIDs.contains($0.id) }.map(\.title)
        let privacy = detail.isPrivate ? String(localized: "Face ID") : nil
        let parts = [detail.kind.label, privacy, groupsForDetail.isEmpty ? nil : groupsForDetail.joined(separator: " · ")]
            .compactMap { $0 }
        return parts.joined(separator: " · ")
    }

    private func remove(_ group: JotAutofillGroup) {
        store.deleteGroup(id: group.id)
        refresh()
    }

    private func open(_ detail: JotAutofillDetail) {
        guard detail.isPrivate else {
            editing = detail
            return
        }
        let id = detail.id
        let attempt = UUID()
        unlockAttempt = attempt
        Task.detached {
            let unlocked = JotAutofillStore().sensitiveDetail(id: id, reason: "Edit a private saved detail")
            await MainActor.run {
                guard unlockAttempt == attempt, scenePhase != .background else { return }
                guard let unlocked else {
                    notice = String(localized: "That private detail stayed locked. Select it again to retry.")
                    return
                }
                editing = unlocked
            }
        }
    }

    private func delete(_ detail: JotAutofillDetail) {
        if !store.deleteDetail(id: detail.id) {
            notice = String(localized: "Gari could not delete that detail. Try again.")
        }
        refresh()
    }

    private func save(_ detail: JotAutofillDetail) -> Bool {
        guard store.save(detail) else {
            notice = String(localized: "Gari could not save that detail. Check that the device passcode and Face ID are available.")
            return false
        }
        refresh()
        return true
    }

    private func enableCredentialProvider() { enablingProvider = true }
}

private struct JotAutofillDetailEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State var detail: JotAutofillDetail
    let groups: [JotAutofillGroup]
    let onSave: (JotAutofillDetail) -> Bool
    let onDelete: (() -> Void)?
    @State private var saveFailed = false

    private var fields: [(String, String)] { detail.kind.editableFields }

    var body: some View {
        NavigationStack {
            Form {
                Section("Privacy") {
                    if detail.kind.isAutofillSensitiveByDefault || (onDelete != nil && detail.isPrivate) {
                        Label("Face ID required", systemImage: "faceid")
                            .foregroundStyle(HexTheme.textMuted)
                    } else {
                        Toggle("Keep private", isOn: $detail.isPrivate)
                    }
                    if detail.isPrivate {
                        Text("Values stay hidden while you edit and require Face ID before AutoFill inserts one.")
                            .font(.footnote)
                            .foregroundStyle(HexTheme.textMuted)
                    }
                }
                if !detail.isPrivate {
                    Section("Name") {
                        TextField("What you'll recognize", text: $detail.title)
                    }
                }
                Section(detail.isPrivate ? "Private details" : "Details") {
                    ForEach(fields.indices, id: \.self) { index in
                        let key = fields[index].0
                        let label = fields[index].1
                        if detail.isPrivate {
                            SecureField(label, text: field(key))
                                .textInputAutocapitalization(key.contains("email") ? .never : .words)
                                .autocorrectionDisabled(key.contains("email"))
                                .keyboardType(key.contains("email") ? .emailAddress : key == "phone" || key == "number" || key == "passportNumber" ? .numbersAndPunctuation : .default)
                        } else if key == "text" || key == "street" || key == "unit" {
                            TextField(label, text: field(key), axis: .vertical)
                                .lineLimit(key == "text" ? 3...6 : 1...3)
                        } else {
                            TextField(label, text: field(key))
                                .textInputAutocapitalization(key.contains("email") ? .never : .words)
                                .autocorrectionDisabled(key.contains("email"))
                                .keyboardType(key.contains("email") ? .emailAddress : key == "phone" || key == "number" ? .numbersAndPunctuation : .default)
                        }
                    }
                }
                if !groups.isEmpty {
                    Section("Groups") {
                        ForEach(groups) { group in
                            Toggle(group.title, isOn: Binding(
                                get: { detail.groupIDs.contains(group.id) },
                                set: { enabled in
                                    if enabled { detail.groupIDs.insert(group.id) }
                                    else { detail.groupIDs.remove(group.id) }
                                }
                            ))
                        }
                    }
                }
                Section {
                    if !detail.isPrivate {
                        Toggle("Pin for quick access", isOn: $detail.pinned)
                    }
                } footer: {
                    Text(detail.kind == .card
                         ? "Card details are protected by Face ID. Gari never stores a security code (CVC)."
                         : "Private details require Face ID each time they are read for AutoFill.")
                }
                if onDelete != nil {
                    Section {
                        Button("Delete detail", role: .destructive) {
                            onDelete?()
                            dismiss()
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(HexTheme.bgDeep)
            .navigationTitle(detail.kind.label)
            .navigationBarTitleDisplayMode(.inline)
            .alert("Could not save detail", isPresented: $saveFailed) {
                Button("OK", role: .cancel) { }
            } message: {
                Text("Private details need a device passcode and Face ID. Check that your device is unlocked and try again.")
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        detail.title = detail.title.trimmingCharacters(in: .whitespacesAndNewlines)
                        if onSave(detail) { dismiss() }
                        else { saveFailed = true }
                    }
                    .disabled(fields.allSatisfy { detail.fields[$0.0, default: ""].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
                }
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .background, detail.isPrivate else { return }
            detail.fields = [:]
            dismiss()
        }
    }

    private func field(_ key: String) -> Binding<String> {
        Binding(
            get: { detail.fields[key, default: ""] },
            set: { detail.fields[key] = $0 }
        )
    }
}

private struct JotAutofillGroupEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    let onSave: (String) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("Group") {
                    TextField("For example, Travel", text: $title)
                        .textInputAutocapitalization(.words)
                }
            }
            .navigationTitle("New group")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(title.trimmingCharacters(in: .whitespacesAndNewlines))
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

private extension JotAutofillKind {
    var isAutofillSensitiveByDefault: Bool {
        self == .birthDate || self == .card || self == .passport
    }

    var label: String {
        switch self {
        case .person: String(localized: "Person")
        case .email: String(localized: "Email")
        case .phone: String(localized: "Phone")
        case .address: String(localized: "Address")
        case .birthDate: String(localized: "Birth date")
        case .loyaltyNumber: String(localized: "Loyalty number")
        case .travellerNumber: String(localized: "Traveller number")
        case .reservationCode: String(localized: "Reservation code")
        case .snippet: String(localized: "Snippet")
        case .card: String(localized: "Payment card")
        case .passport: String(localized: "Passport")
        }
    }

    var icon: String {
        switch self {
        case .person: "person"
        case .email: "envelope"
        case .phone: "phone"
        case .address: "house"
        case .birthDate: "calendar"
        case .loyaltyNumber: "star"
        case .travellerNumber: "airplane"
        case .reservationCode: "ticket"
        case .snippet: "text.alignleft"
        case .card: "creditcard"
        case .passport: "person.text.rectangle"
        }
    }

    var editableFields: [(String, String)] {
        switch self {
        case .person: [("first", "First name"), ("middle", "Middle name"), ("last", "Last name")]
        case .email: [("email", "Email address")]
        case .phone: [("phone", "Phone number"), ("countryCode", "Country code (optional)")]
        case .address: [("street", "Street"), ("unit", "Apartment or unit"), ("city", "City"), ("state", "State or region"), ("postalCode", "Postal code")]
        case .birthDate: [("month", "Month"), ("day", "Day"), ("year", "Year")]
        case .loyaltyNumber: [("number", "Membership number")]
        case .travellerNumber: [("number", "Traveller number")]
        case .reservationCode: [("number", "Confirmation code")]
        case .snippet: [("text", "Text")]
        case .card: [("number", "Card number"), ("expiryMonth", "Expiry month"), ("expiryYear", "Expiry year"), ("name", "Name on card"), ("issuer", "Card name")]
        case .passport: [("passportNumber", "Passport number")]
        }
    }
}

extension JotAutofillKind: Identifiable {
    var id: String { rawValue }
}
