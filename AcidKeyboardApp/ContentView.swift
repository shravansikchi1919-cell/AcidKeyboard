import SwiftUI

struct ContentView: View {
    @State private var endpoint = SharedSettings.endpoint
    @State private var model = SharedSettings.model
    @State private var apiKey = SharedSettings.apiKey
    @State private var tone = SharedSettings.tone
    @State private var theme = SharedSettings.theme

    @State private var testInput = "me and him was going to office yesterday but we was late because traffic were very bad"
    @State private var testOutput = ""
    @State private var isBusy = false
    @State private var errorMessage: String?
    @State private var savedMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("1. Turn the keyboard on") {
                    Text("Settings → General → Keyboard → Keyboards → Add New Keyboard… → AcidKeyboard")
                    Text("Then tap AcidKeyboard in that list and turn on Allow Full Access. Full Access is what lets the keyboard reach the AI service; your text is only sent when you tap an AI tool on the keyboard.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("Open iPhone Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                }

                Section("2. AI provider") {
                    TextField("Endpoint", text: $endpoint)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    TextField("Model", text: $model)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("API key", text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Text("Any OpenAI-compatible chat-completions endpoint works. Leave the key empty if your endpoint is your own proxy that adds the key server-side.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("Save") { save() }
                    if let savedMessage {
                        Text(savedMessage)
                            .font(.footnote)
                            .foregroundStyle(.green)
                    }
                }

                Section("3. Default rephrase tone") {
                    Picker("Tone", selection: $tone) {
                        ForEach(Tone.allCases) { tone in
                            Text(tone.rawValue).tag(tone)
                        }
                    }
                    .pickerStyle(.menu)
                    .onChange(of: tone) { _, newValue in
                        SharedSettings.tone = newValue
                    }
                    Text("Used by the keyboard's Rephrase button. Formal, Casual, Polite, Shorter, Expand and Hinglish → English have their own buttons on the keyboard.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("4. Keyboard theme") {
                    Picker("Theme", selection: $theme) {
                        ForEach(KeyboardTheme.allCases) { theme in
                            Text(theme.rawValue).tag(theme)
                        }
                    }
                    .pickerStyle(.menu)
                    .onChange(of: theme) { _, newValue in
                        SharedSettings.theme = newValue
                    }
                    Text("You can also cycle themes from the keyboard itself with the 🎨 button in its AI toolbar.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Try it here first") {
                    TextEditor(text: $testInput)
                        .frame(minHeight: 80)
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 110), spacing: 8)],
                        spacing: 8
                    ) {
                        Button("Grammar") { run(.fixGrammar) }
                        Button("Rephrase") { run(.rephrase(tone)) }
                        Button("Formal") { run(.formal) }
                        Button("Casual") { run(.casual) }
                        Button("Polite") { run(.polite) }
                        Button("Shorter") { run(.shorter) }
                        Button("Expand") { run(.expand) }
                        Button("Hinglish → English") { run(.hinglishToEnglish) }
                    }
                    .buttonStyle(.bordered)
                    .disabled(isBusy)
                    if isBusy { ProgressView() }
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                    if !testOutput.isEmpty {
                        Text(testOutput)
                            .textSelection(.enabled)
                        Button("Copy result") {
                            UIPasteboard.general.string = testOutput
                        }
                    }
                }

                Section("Privacy") {
                    Text("AcidKeyboard sends text to your AI provider only when you tap an AI tool on the keyboard, and only the current paragraph (or your selection). It never sends anything while you type. Like all third-party keyboards, it is automatically disabled in password fields.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("AcidKeyboard")
            .onAppear {
                // Reflect theme/tone changes made from the keyboard.
                theme = SharedSettings.theme
                tone = SharedSettings.tone
            }
        }
    }

    private func save() {
        endpoint = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        SharedSettings.endpoint = endpoint
        SharedSettings.model = model
        SharedSettings.apiKey = apiKey
        SharedSettings.tone = tone
        SharedSettings.theme = theme
        savedMessage = apiKey.isEmpty
            ? "Saved. Add your API key above, then tap Save again."
            : "Saved. Your keyboard will use these settings."
    }

    private func run(_ action: AIAction) {
        guard !testInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorMessage = "Type a sentence to test first."
            return
        }
        save()
        isBusy = true
        errorMessage = nil
        Task { @MainActor in
            do {
                testOutput = try await AIRephraseService().process(text: testInput, action: action)
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            isBusy = false
        }
    }
}
