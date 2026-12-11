import SwiftUI

/// Settings › Dictation: My style's profile and the command word.
struct JotDictationSettingsCard: View {
    @State private var editingStyle = false
    @State private var trigger = SpokenCommandSettings().trigger

    var body: some View {
        SettingsCard {
            Button {
                editingStyle = true
            } label: {
                SettingsLinkLabel(title: String(localized: "My style"))
            }
            .buttonStyle(.plain)

            SettingsDivider()

            HStack(spacing: 12) {
                SettingsRowLabel(
                    title: String(localized: "Command word"),
                    detail: trigger.isEmpty
                        ? String(localized: "Spoken commands are off")
                        : String(localized: "Say “\(trigger) remove that”")
                )
                Spacer(minLength: 8)
                TextField("Off", text: $trigger)
                    .multilineTextAlignment(.trailing)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .frame(maxWidth: 130)
                    .onChange(of: trigger) { _, word in
                        SpokenCommandSettings().trigger = word
                    }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 54)
        }
        .sheet(isPresented: $editingStyle) {
            MyStyleEditorView()
        }
    }
}

/// The guide and samples My style writes by. Saved as the sheet closes with Done.
struct MyStyleEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var profile = MyStyleProfile.current()

    private var wordCount: Int { MyStyleRules.words(profile.guide).count }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $profile.guide)
                        .frame(minHeight: 260)
                } header: {
                    Text("Style guide")
                } footer: {
                    // The on-device model's context is small.
                    Text("\(wordCount) words. Keep it under about 350, or dictations won't fit beside it.")
                }
                Section {
                    TextEditor(text: $profile.samples)
                        .frame(minHeight: 200)
                } header: {
                    Text("Samples of your writing")
                } footer: {
                    Text("Used for shorter dictations.")
                }
                Section {
                    Button("Reset to Gari's starting profile", role: .destructive) {
                        MyStyleProfile.reset()
                        profile = .seed
                    }
                }
            }
            .navigationTitle("My style")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        // An untouched profile keeps following the app's starting one.
                        if profile == .seed {
                            MyStyleProfile.reset()
                        } else {
                            profile.save()
                        }
                        dismiss()
                    }
                }
            }
        }
    }
}
