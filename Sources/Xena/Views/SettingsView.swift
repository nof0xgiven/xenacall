import SwiftUI

@MainActor
struct SettingsView: View {
    @State private var viewModel = SettingsViewModel(
        audioDeviceManager: AudioDeviceManager(),
        storageManager: .shared,
        registry: ModelRegistry.shared
    )

    @Environment(NavigationCoordinator.self) private var navigation

    enum Pane: String, CaseIterable {
        case general = "General", calendar = "Calendar", providers = "Providers"
        case inference = "AI models", automation = "Automation", storage = "Storage"
    }
    @AppStorage(MeetingPreferences.fastAnswersKey) private var fastAnswers = true
    @AppStorage(MeetingPreferences.profileKey) private var coachingProfile = ""
    @State private var pane: Pane

    init(pane: Pane = .general) { _pane = State(initialValue: pane) }

    private var panePicker: some View {
        Picker("Settings", selection: $pane) {
            ForEach(Pane.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.labelsHidden()
    }

    var body: some View {
        VStack(spacing: 0) {
            WorkspaceHeader(title: "Settings") { EmptyView() }
            ViewThatFits(in: .horizontal) {
                panePicker.pickerStyle(.segmented).fixedSize()
                panePicker.pickerStyle(.menu).fixedSize()
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Workspace.inset)
            .padding(.bottom, 18)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let errorMessage = viewModel.errorMessage {
                        ErrorBanner(message: errorMessage)
                    }
                    switch pane {
                    case .general:
                        coachingSection
                        generalSection
                        languageSection
                        audioSection
                    case .calendar: CalendarSettingsSection(viewModel: viewModel)
                    case .providers: ProviderSettingsSection(viewModel: viewModel)
                    case .automation: AutomationSettingsView(viewModel: viewModel)
                    case .inference:
                        modelsSection
                        inferenceSection
                    case .storage: storageSection
                    }
                }
                .frame(maxWidth: 800).padding(.horizontal, Workspace.inset).padding(.bottom, Workspace.inset)
            }.id(pane)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .alert("Clear All Data", isPresented: $viewModel.showClearDataConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Clear Data", role: .destructive) {
                Task {
                    await viewModel.clearAllData()
                }
            }
        } message: {
            Text("This will permanently delete all meetings, transcripts, documents, and chat history. This action cannot be undone.")
        }
    }

    private var coachingSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                FeatureIcon(icon: "person.crop.circle", tint: .indigo)
                VStack(alignment: .leading, spacing: 2) {
                    Text("About me").font(.headline)
                    Text("Who are you, and how should Xena help you in meetings?").foregroundStyle(.secondary)
                }
                Spacer()
                if !coachingProfile.isEmpty {
                    Button("Clear") { coachingProfile = "" }.buttonStyle(.link)
                }
            }
            TextField("I’m Mark. I lead product. Flag commitments I’ve made and suggest a follow-up when a decision is unclear.",
                      text: $coachingProfile, axis: .vertical)
                .accessibilityLabel("About me and my coaching preferences")
                .lineLimit(4...9).textFieldStyle(.plain).padding(12)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 9))
            Text("Saved on this Mac. If you use a cloud text model, Xena sends it this profile for live suggestions. A meeting’s focus takes priority.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding().cardSurface()
    }

    private var languageSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Language")
                .font(.headline)

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Picker("Language", selection: $viewModel.languagePreference) {
                    ForEach(AppLanguage.allCases, id: \.self) { language in
                        Text(language.displayName).tag(language)
                    }
                }
                .labelsHidden().pickerStyle(.menu)
                .onChange(of: viewModel.languagePreference) { _, newValue in
                    viewModel.updateLanguagePreference(newValue)
                }

                Text("Choose a language for transcription and suggestions, or let Xena detect it for each meeting.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .cardSurface()
    }

    private var audioSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Audio")
                .font(.headline)

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("Input Device")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Picker("Input Device", selection: $viewModel.selectedDevice) {
                    Text("None").tag(nil as AudioDevice?)
                    ForEach(viewModel.availableInputDevices) { device in
                        Text("\(device.name) (\(Int(device.sampleRate)) Hz)")
                            .tag(device as AudioDevice?)
                    }
                }
                .labelsHidden().pickerStyle(.menu)
                .onChange(of: viewModel.selectedDevice) { _, newDevice in
                    if let device = newDevice {
                        viewModel.selectInputDevice(device)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Toggle("Enable system audio capture", isOn: Binding(
                    get: { viewModel.systemAudioEnabled },
                    set: { enabled in
                        if enabled != viewModel.systemAudioEnabled { viewModel.toggleSystemAudio() }
                    }
                ))

                Text("Capture audio from apps and system sounds")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Voice detection sensitivity")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Spacer()

                    Text(String(format: "%.2f", viewModel.vadSensitivity))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Slider(value: $viewModel.vadSensitivity, in: 0.0...1.0)
                    .onChange(of: viewModel.vadSensitivity) { _, newValue in
                        viewModel.updateVADSensitivity(newValue)
                    }

                Text("Higher values are more sensitive to voice detection")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .cardSurface()
    }

    private var modelsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Model choices").font(.headline)
                Spacer()
                Button("Manage downloads", systemImage: "arrow.down.circle") { navigation.selectedItem = .models }
            }
            WorkspaceCard {
                modelRow(.textGeneration, models: viewModel.availableTextGenModels,
                         selected: viewModel.selectedTextGenModelId, select: viewModel.updateSelectedTextGenModel)
                Divider()
                modelRow(.speechToText, models: viewModel.availableSTTModels,
                         selected: viewModel.selectedSTTModelId, select: viewModel.updateSelectedSTTModel)
                Divider()
                modelRow(.embedding, models: viewModel.availableEmbeddingModels,
                         selected: viewModel.selectedEmbeddingModelId, select: viewModel.updateSelectedEmbeddingModel)
                Divider()
                modelRow(.vision, models: viewModel.availableOCRModels,
                         selected: viewModel.selectedOCRModelId, select: viewModel.updateSelectedOCRModel)
            }
            Button("Change providers", systemImage: "cloud") { pane = .providers }.buttonStyle(.link)
        }
    }

    private func modelRow(_ capability: ProviderCapability, models: [ModelDefinition], selected: String,
                          select: @escaping @MainActor @Sendable (String) -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: capability.icon).foregroundStyle(.indigo).frame(width: 24)
            Text(capability.displayLabel).fixedSize()
            Spacer(minLength: 0)
            if viewModel.isCloudProvider(for: capability) {
                let provider = viewModel.selectedProvider(for: capability)
                let modelID = viewModel.selectedModelIdFor(capability)
                let model = provider?.availableModels.first { $0.capability == capability && $0.id == modelID }
                Button { pane = .providers } label: {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(provider?.name ?? "Choose provider")
                        if !modelID.isEmpty { Text(model?.name ?? modelID).font(.caption).foregroundStyle(.secondary) }
                    }.lineLimit(1).truncationMode(.middle)
                }.buttonStyle(.link)
            } else {
                let installed = models.filter(viewModel.isInstalled)
                if installed.isEmpty {
                    Button("Download a model") { navigation.selectedItem = .models }.buttonStyle(.link)
                } else {
                    Picker(capability.displayLabel, selection: Binding(get: { selected }, set: select)) {
                        if !installed.contains(where: { $0.id == selected }) { Text("Choose installed model").tag(selected) }
                        ForEach(installed) { Text($0.name).tag($0.id) }
                    }.labelsHidden().frame(maxWidth: 300)
                }
            }
        }.frame(minHeight: 44).padding(.horizontal, 14)
    }

    private var inferenceSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Inference")
                .font(.headline)

            Divider()

            // Max Tokens
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Max Tokens (Chat)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Spacer()

                    Text("\(Int(viewModel.inferenceMaxTokens))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Slider(value: $viewModel.inferenceMaxTokens, in: 256...8192, step: 256)
                    .onChange(of: viewModel.inferenceMaxTokens) { _, newValue in
                        viewModel.updateInferenceMaxTokens(newValue)
                    }

                Text("Maximum number of tokens the model generates for chat and suggestion responses")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            // Temperature
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Temperature")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Spacer()

                    Text(String(format: "%.2f", viewModel.inferenceTemperature))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Slider(value: $viewModel.inferenceTemperature, in: 0.0...2.0, step: 0.05)
                    .onChange(of: viewModel.inferenceTemperature) { _, newValue in
                        viewModel.updateInferenceTemperature(newValue)
                    }

                Text("Lower values produce more focused responses, higher values more creative")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            // Thinking toggle
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Thinking for local chat", isOn: $viewModel.thinkingEnabled)
                    .onChange(of: viewModel.thinkingEnabled) { _, newValue in
                        viewModel.updateThinkingEnabled(newValue)
                    }

                Text("Applies to local models that support thinking. Live suggestions prioritize faster responses.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            // OCR Max Tokens
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Max Tokens (OCR)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Spacer()

                    Text("\(Int(viewModel.ocrMaxTokens))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Slider(value: $viewModel.ocrMaxTokens, in: 1024...16384, step: 1024)
                    .onChange(of: viewModel.ocrMaxTokens) { _, newValue in
                        viewModel.updateOCRMaxTokens(newValue)
                    }

                Text("Maximum tokens for OCR text extraction from images and documents")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .cardSurface()
    }

    private var storageSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Storage")
                .font(.headline)

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Database Location")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Spacer()

                    Button("Open in Finder") {
                        viewModel.openDatabaseInFinder()
                    }
                    .buttonStyle(.bordered)
                }

                Text(viewModel.databaseLocation)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Database Storage")
                        .font(.subheadline)

                    Spacer()

                    Text(String(format: "%.2f GB", viewModel.totalStorageGB))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Button("Clear All Data") {
                    viewModel.confirmClearData()
                }
                .buttonStyle(.bordered)
                .foregroundStyle(.red)
            }
        }
        .padding()
        .cardSurface()
    }

    private var generalSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Live suggestions").font(.headline)
            Toggle("Answer questions as they come up", isOn: $fastAnswers)
            Text("Check for factual requests in English between scheduled reviews. This can make extra requests to your selected providers.")
                .font(.caption).foregroundStyle(.secondary)

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Suggestion interval")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Spacer()

                    Text("\(Int(viewModel.autoSuggestInterval))s")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Slider(value: $viewModel.autoSuggestInterval, in: MeetingPreferences.intervalRange, step: 5.0)
                    .onChange(of: viewModel.autoSuggestInterval) { _, newValue in
                        viewModel.updateAutoSuggestInterval(newValue)
                    }

                Text("Check for other useful suggestions when there’s new speech.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .cardSurface()
    }
}

#Preview {
    NavigationStack {
        SettingsView().environment(NavigationCoordinator())
    }
}
