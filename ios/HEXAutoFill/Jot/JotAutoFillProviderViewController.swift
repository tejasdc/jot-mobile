import AuthenticationServices
import SwiftUI
import UIKit

/// iOS AutoFill's native credential-provider surface. It never sees host-app labels or forwards
/// values elsewhere; it lists Gari's local details and asks the system to insert one chosen form.
@MainActor
final class JotAutoFillProviderViewController: ASCredentialProviderViewController {
    private var hostingController: UIHostingController<JotAutoFillPickerView>?
    private var isChoosing = false
    private var requestEnded = false

    override func prepareInterfaceForUserChoosingTextToInsert() {
        let picker = JotAutoFillPickerView(
            details: JotAutofillStore().details(),
            groups: JotAutofillStore().groups(),
            choose: { [weak self] detail, form in
                guard let self else { return }
                Task { await self.insert(detail: detail, form: form) }
            },
            cancel: { [weak self] in
                guard let self, !self.requestEnded else { return }
                self.requestEnded = true
                self.extensionContext.cancelRequest(withError: ASExtensionError(.userCanceled))
            }
        )
        let host = UIHostingController(rootView: picker)
        hostingController = host
        addChild(host)
        view.addSubview(host.view)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
    }

    private func insert(detail: JotAutofillDetail, form: JotAutofillForm) async {
        guard !isChoosing, !requestEnded else { return }
        isChoosing = true
        defer { isChoosing = false }
        let text: String?
        if detail.isPrivate {
            let id = detail.id
            text = await Task.detached {
                JotAutofillStore().sensitiveValue(
                    id: id,
                    form: form,
                    reason: "Use a saved private detail in iOS AutoFill"
                )
            }.value
            guard !requestEnded else { return }
            guard let text, !text.isEmpty else {
                let alert = UIAlertController(
                    title: "Private detail stayed locked",
                    message: "Face ID did not complete. Select the detail again to retry.",
                    preferredStyle: .alert
                )
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                present(alert, animated: true)
                return
            }
        } else {
            text = detail.representations[form]
        }

        guard let text, !text.isEmpty else { return }
        guard JotAutofillStore().markExternalInsertion() else {
            let alert = UIAlertController(
                title: "Could not prepare AutoFill",
                message: "Gari could not prepare a safe insertion. Select the detail again to retry.",
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
            return
        }
        requestEnded = true
        extensionContext.completeRequest(withTextToInsert: text, completionHandler: nil)
    }
}

private struct JotAutoFillPickerView: View {
    let details: [JotAutofillDetail]
    let groups: [JotAutofillGroup]
    let choose: (JotAutofillDetail, JotAutofillForm) -> Void
    let cancel: () -> Void
    @State private var query = ""

    private var visible: [JotAutofillDetail] {
        guard !query.isEmpty else { return details }
        return details.filter { detail in
            detail.title.localizedCaseInsensitiveContains(query)
                || detail.kind.rawValue.localizedCaseInsensitiveContains(query)
                || groups.contains { group in
                    group.detailIDs.contains(detail.id) && group.title.localizedCaseInsensitiveContains(query)
                }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Choose what to insert")
                        .font(.system(size: 15, weight: .medium, design: .serif))
                        .foregroundStyle(Color.white.opacity(0.62))
                        .padding(.horizontal, 18)
                        .padding(.top, 8)

                    if visible.isEmpty {
                        ContentUnavailableView.search(text: query)
                            .padding(.top, 34)
                    } else {
                        ForEach(visible) { detail in
                            detailCard(detail)
                        }
                    }
                }
                .padding(.bottom, 20)
            }
            .background(Color(red: 0.059, green: 0.059, blue: 0.071).ignoresSafeArea())
            .searchable(text: $query, prompt: "Find a saved detail")
            .navigationTitle("Gari AutoFill")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: cancel)
                }
            }
        }
        .tint(Color(red: 1, green: 0.722, blue: 0.102))
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private func detailCard(_ detail: JotAutofillDetail) -> some View {
        let labels = detail.isPrivate ? detail.kind.providerForms : detail.representations.keys.sorted { $0.rawValue < $1.rawValue }
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: detail.isPrivate ? "lock.fill" : "text.cursor")
                    .foregroundStyle(detail.isPrivate ? Color.white.opacity(0.62) : Color(red: 1, green: 0.722, blue: 0.102))
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 3) {
                    Text(detail.title)
                        .font(.system(size: 16, weight: .medium, design: .serif))
                        .foregroundStyle(Color.white.opacity(0.92))
                    Text(detail.kind.providerLabel)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .tracking(1.2)
                        .textCase(.uppercase)
                        .foregroundStyle(Color.white.opacity(0.62))
                }
                Spacer(minLength: 4)
                if detail.pinned { Image(systemName: "pin.fill").foregroundStyle(Color(red: 1, green: 0.722, blue: 0.102)) }
                if detail.isPrivate { Image(systemName: "faceid").foregroundStyle(Color.white.opacity(0.62)) }
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 12)

            ForEach(labels, id: \.self) { form in
                Divider().overlay(Color.white.opacity(0.62).opacity(0.18))
                Button { choose(detail, form) } label: {
                    HStack(spacing: 10) {
                        Text(form.label)
                            .foregroundStyle(Color.white.opacity(0.92))
                        Spacer(minLength: 4)
                        Text(detail.isPrivate ? "••••" : detail.representations[form, default: ""])
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Color.white.opacity(0.62))
                    }
                    .padding(.leading, 47)
                    .padding(.trailing, 14)
                    .frame(minHeight: 42)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(Color.white.opacity(0.07), lineWidth: 1))
        .padding(.horizontal, 14)
    }
}

private extension JotAutofillForm {
    var label: String {
        switch self {
        case .firstName: "First name"
        case .middleName: "Middle name"
        case .lastName: "Last name"
        case .fullName: "Full name"
        case .initials: "Initials"
        case .email: "Email"
        case .internationalPhone: "International phone"
        case .nationalPhone: "National phone"
        case .phoneDigits: "Phone digits"
        case .street: "Street"
        case .unit: "Apartment or unit"
        case .city: "City"
        case .state: "State or region"
        case .postalCode: "Postal code"
        case .fullAddress: "Full address"
        case .birthMonth: "Birth month"
        case .birthDay: "Birth day"
        case .birthYear: "Birth year"
        case .birthISO: "Date, YYYY-MM-DD"
        case .birthMMDDYYYY: "Date, MM/DD/YYYY"
        case .birthDDMMYYYY: "Date, DD/MM/YYYY"
        case .loyaltyNumber: "Loyalty number"
        case .travellerNumber: "Traveller number"
        case .reservationCode: "Reservation code"
        case .snippet: "Text"
        case .cardNumber: "Card number"
        case .expiryMonth: "Expiry month"
        case .expiryYY: "Expiry year, two digits"
        case .expiryYear: "Expiry year"
        case .expiryMMYY: "Expiry, MM/YY"
        case .expiryYYYYMM: "Expiry, YYYYMM"
        case .cardholderName: "Name on card"
        case .passportNumber: "Passport number"
        }
    }
}

private extension JotAutofillKind {
    var providerLabel: String {
        switch self {
        case .person: "Person"
        case .email: "Email"
        case .phone: "Phone"
        case .address: "Address"
        case .birthDate: "Birth date"
        case .loyaltyNumber: "Loyalty number"
        case .travellerNumber: "Traveller number"
        case .reservationCode: "Reservation code"
        case .snippet: "Snippet"
        case .card: "Payment card"
        case .passport: "Passport"
        }
    }

    var providerForms: [JotAutofillForm] {
        switch self {
        case .person: [.firstName, .middleName, .lastName, .fullName, .initials]
        case .email: [.email]
        case .phone: [.internationalPhone, .nationalPhone, .phoneDigits]
        case .address: [.street, .unit, .city, .state, .postalCode, .fullAddress]
        case .birthDate: [.birthMonth, .birthDay, .birthYear, .birthISO, .birthMMDDYYYY, .birthDDMMYYYY]
        case .loyaltyNumber: [.loyaltyNumber]
        case .travellerNumber: [.travellerNumber]
        case .reservationCode: [.reservationCode]
        case .snippet: [.snippet]
        case .card: [.cardNumber, .expiryMonth, .expiryYY, .expiryYear, .expiryMMYY, .expiryYYYYMM, .cardholderName]
        case .passport: [.passportNumber]
        }
    }
}
