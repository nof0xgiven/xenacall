import SwiftUI
import AVFoundation
import EventKit

private typealias SetupStep = OnboardingViewModel.OnboardingStep

private extension OnboardingViewModel.OnboardingStep {
    var name: String {
        switch self {
        case .welcome: "Welcome"
        case .permissions: "Microphone"
        case .language: "Language"
        case .calendar: "Calendar"
        case .modelSetup: "AI models"
        case .done: "Finish"
        }
    }
}

@MainActor
struct OnboardingView: View {
    @State private var viewModel = OnboardingViewModel(modelManagerViewModel: ModelManagerViewModel())
    let onComplete: () -> Void

    private var step: SetupStep { viewModel.currentStep }
    private var isBusy: Bool { viewModel.isCheckingPermissions || viewModel.isConnectingCalendar }

    var body: some View {
        HStack(spacing: 0) {
            SetupSidebar(current: step) { viewModel.currentStep = $0 }
                .disabled(isBusy)
            Divider()
            VStack(spacing: 0) {
                GeometryReader { area in
                    ScrollView {
                        page
                            .frame(maxWidth: 660, alignment: .leading)
                            .padding(32)
                            .frame(maxWidth: .infinity, minHeight: area.size.height)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .id(step)
                }
                Divider()
                footer
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(minWidth: 800, minHeight: 600)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            viewModel.checkPermissions()
        }
    }

    @ViewBuilder private var page: some View {
        switch step {
        case .welcome:
            SetupPage("Welcome to Xena", subtitle: "Get a little help during a call without looking away from the conversation.") {
                WorkspaceCard {
                    SetupRow("Prepare for a meeting", detail: "Group related calls and documents in a folder.", icon: "folder.fill", tint: .blue)
                    Divider()
                    SetupRow("Set a focus", detail: "Tell Xena what you want help with before you start.", icon: "scope", tint: .purple)
                    Divider()
                    SetupRow("Stay in the conversation", detail: "See live suggestions just below your camera.", icon: "waveform", tint: .teal)
                }
            }
        case .permissions:
            SetupPage("Microphone access", subtitle: "Xena uses your microphone to transcribe your side of the conversation when you record a meeting.") {
                WorkspaceCard {
                    SetupRow("Microphone", detail: microphoneStatus, icon: "mic.fill", tint: .teal)
                }
                if viewModel.microphonePermissionStatus == .restricted {
                    Text("Your Mac restricts microphone access. Ask your administrator to allow it for Xena.")
                }
            }
        case .language:
            SetupPage("Meeting language", subtitle: "Choose a language for transcription and suggestions, or let Xena detect it for each meeting.") {
                WorkspaceCard {
                    ForEach(AppLanguage.allCases, id: \.self) { language in
                        if language != AppLanguage.allCases.first { Divider() }
                        Button {
                            viewModel.updateLanguagePreference(language)
                        } label: {
                            HStack {
                                Text(language.displayName)
                                Spacer()
                                if viewModel.languagePreference == language {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                                }
                            }
                            .padding(16).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(viewModel.languagePreference == language ? .isSelected : [])
                    }
                }
            }
        case .calendar:
            SetupPage("Connect your calendar", subtitle: "Choose upcoming meetings in Xena, link them to a folder and write a focus note before the call.") {
                WorkspaceCard {
                    SetupRow("Apple Calendar", detail: calendarStatus, icon: "calendar", tint: .red)
                }
                if let error = viewModel.calendarError, !viewModel.eventKitGranted {
                    Text(error).foregroundStyle(.red)
                }
                Text("You can also connect Google Calendar later in Settings.").foregroundStyle(.secondary)
            }
        case .modelSetup:
            ModelSetupStep(viewModel: viewModel)
        case .done:
            SetupPage("Your meeting setup", subtitle: "You can change these choices later in Models and Settings.") {
                WorkspaceCard {
                    SetupRow("Language", detail: viewModel.languagePreference.displayName, icon: "globe", tint: .blue)
                    Divider()
                    SetupRow("Calendar", detail: viewModel.eventKitGranted ? "Apple Calendar connected" : "Not connected", icon: "calendar", tint: .red)
                    Divider()
                    SetupRow("AI models", detail: viewModel.usesCloud ? "Set up your cloud providers in Settings before using them." : "On this Mac. Add any remaining downloads in Models.", icon: "cpu", tint: .purple)
                }
            }
        }
    }

    private var microphoneStatus: String {
        switch viewModel.microphonePermissionStatus {
        case .authorized: "Access granted"
        case .denied: "Allow Xena in System Settings, then return here."
        case .restricted: "Restricted"
        default: "macOS will ask you to allow access."
        }
    }

    private var calendarStatus: String {
        switch viewModel.calendarStatus {
        case .fullAccess: "Connected"
        case .denied, .writeOnly: "Allow full access in System Settings to see events."
        case .restricted: "Calendar access is restricted on this Mac."
        default: "Optional · Requires full access to read events."
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if step != .welcome {
                Button("Back") { viewModel.previousStep() }
            }
            Spacer()
            if step == .calendar && !viewModel.eventKitGranted && viewModel.calendarStatus != .restricted {
                Button("Skip for now") { viewModel.nextStep() }.buttonStyle(.plain)
            }
            primaryAction
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        }
        .controlSize(.large)
        .disabled(isBusy)
        .padding(.horizontal, 32).padding(.vertical, 18)
    }

    @ViewBuilder private var primaryAction: some View {
        if step == .done {
            Button("Open Xena") {
                viewModel.completeOnboarding()
                onComplete()
            }
        } else if step == .permissions && !viewModel.canProceed(from: step) {
            if viewModel.microphonePermissionStatus == .notDetermined {
                Button("Allow microphone") { Task { await viewModel.requestMicrophonePermission() } }
            } else {
                Button("Open System Settings") { viewModel.openSystemPreferences() }
            }
        } else if step == .calendar && !viewModel.eventKitGranted && viewModel.calendarStatus != .restricted {
            if viewModel.calendarStatus == .notDetermined {
                Button("Connect calendar") { Task { await viewModel.requestEventKitAccess() } }
            } else {
                Button("Open System Settings") { viewModel.openSystemPreferences() }
            }
        } else {
            Button(step == .welcome ? "Get started" : "Continue") { viewModel.nextStep() }
                .disabled(!viewModel.canProceed(from: step))
        }
    }
}

private struct SetupSidebar: View {
    let current: SetupStep
    let goBack: (SetupStep) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            XenaBrand()
            Text("SETUP").font(.caption.weight(.semibold)).tracking(1.3).foregroundStyle(.secondary)
                .padding(.leading, 28).padding(.top, 40).padding(.bottom, 12)
            ForEach(SetupStep.allCases, id: \.self) { step in
                let active = step == current
                let complete = step.rawValue < current.rawValue
                let row = HStack(spacing: 12) {
                    ZStack {
                        Circle().fill(active ? Color.accentColor : Color.secondary.opacity(0.1))
                        if complete {
                            Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.secondary)
                        } else {
                            Text("\(step.rawValue + 1)").font(.callout.weight(.semibold))
                                .foregroundStyle(active ? Color.white : .secondary)
                        }
                    }.frame(width: 23, height: 23)
                    Text(step.name).fontWeight(active ? .semibold : .regular)
                        .foregroundStyle(active ? .primary : .secondary)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12).frame(height: 42)
                .background(active ? Color.accentColor.opacity(0.10) : .clear, in: .rect(cornerRadius: 10))
                if complete {
                    Button { goBack(step) } label: { row.contentShape(Rectangle()) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Return to \(step.name)")
                        .padding(.horizontal, 14).padding(.bottom, 3)
                } else {
                    row
                        .padding(.horizontal, 14).padding(.bottom, 3)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Step \(step.rawValue + 1): \(step.name)")
                        .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
            Spacer()
            XenaWave()
        }
        .xenaSidebar()
    }
}

private struct SetupPage<Content: View>: View {
    let title: String
    let subtitle: String
    let content: Content

    init(_ title: String, subtitle: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Text(subtitle).foregroundStyle(.secondary).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
            content
        }
    }
}

private struct SetupRow: View {
    let title: String
    let detail: String
    let icon: String
    let tint: Color

    init(_ title: String, detail: String, icon: String, tint: Color) {
        self.title = title
        self.detail = detail
        self.icon = icon
        self.tint = tint
    }

    var body: some View {
        HStack(spacing: 12) {
            FeatureIcon(icon: icon, tint: tint)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }.padding(16)
    }
}

private struct ModelSetupStep: View {
    @Bindable var viewModel: OnboardingViewModel

    var body: some View {
        SetupPage("AI models", subtitle: "Choose a model below each feature. Only transcription is required to continue.") {
            WorkspaceCard {
                modelRow(.stt, "Transcription", icon: "waveform", tint: .teal, choice: $viewModel.sttChoice)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Optional features").font(.headline)
                WorkspaceCard {
                    modelRow(.textGen, "Live suggestions", icon: "sparkles", tint: .purple, choice: $viewModel.textGenChoice)
                    Divider()
                    modelRow(.embedding, "Context search", icon: "text.magnifyingglass", tint: .blue, choice: $viewModel.embeddingChoice)
                    Divider()
                    modelRow(.ocr, "Scanned documents", icon: "doc.viewfinder", tint: .orange, choice: $viewModel.visionChoice)
                }
            }
            if viewModel.usesCloud {
                Label("Connect your cloud providers in Settings after setup.", systemImage: "cloud")
                    .foregroundStyle(.secondary)
            } else {
                Label("Local models process your data on this Mac.", systemImage: "lock")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func modelRow(_ type: ModelType, _ title: String, icon: String, tint: Color,
                          choice: Binding<OnboardingViewModel.ProviderChoice>) -> some View {
        let model = viewModel.selectedModel(for: type)
        let progress = model.flatMap { viewModel.downloadProgress(for: $0) }
        let downloading = progress?.status.isTerminal == false
        return HStack(spacing: 12) {
            FeatureIcon(icon: icon, tint: tint)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(title).font(.headline)
                    if choice.wrappedValue == .local, let size = model?.approximateSizeGB {
                        Text("\(size.formatted(.number.precision(.fractionLength(1)))) GB")
                            .font(.caption).foregroundStyle(.secondary).fixedSize()
                    }
                }
                if choice.wrappedValue == .cloud {
                    Text("Connect a provider in Settings").foregroundStyle(.secondary)
                } else if let model {
                    if downloading, let progress {
                        if progress.totalBytes > 0 {
                            let fraction = min(1, max(0, progress.fractionCompleted))
                            HStack {
                                SwiftUI.ProgressView(value: fraction)
                                Text(fraction, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                            }
                        } else {
                            Text("Starting download…").foregroundStyle(.secondary)
                        }
                    } else {
                        Menu {
                            ForEach(viewModel.modelChoices(for: type)) { option in
                                Button { viewModel.selectModel(option) } label: {
                                    let size = option.approximateSizeGB.map { "  ·  \($0.formatted()) GB" } ?? ""
                                    let label = option.name + size
                                    if option.id == model.id { Label(label, systemImage: "checkmark") }
                                    else { Text(label) }
                                }
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Text(model.name).lineLimit(1).minimumScaleFactor(0.85)
                                Image(systemName: "chevron.up.chevron.down").font(.caption2.bold())
                            }.foregroundStyle(Color.accentColor)
                        }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel("\(title) model: \(model.name)")
                        .help("Choose a local model for \(title.lowercased())")
                        if case .failed(let error) = progress?.status {
                            Text(error.localizedDescription).foregroundStyle(.red).textSelection(.enabled)
                        }
                        if let memory = model.memoryUsageGB, memory > Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824 {
                            Text("May need more memory than this Mac has.").foregroundStyle(.orange)
                        }
                    }
                } else {
                    Text("No local model available").foregroundStyle(.secondary)
                }
            }
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
            Picker("\(title) provider", selection: choice) {
                Text("Local").tag(OnboardingViewModel.ProviderChoice.local)
                Text("Cloud").tag(OnboardingViewModel.ProviderChoice.cloud)
            }
            .labelsHidden().pickerStyle(.segmented).frame(width: 128).disabled(downloading)
            Group {
                if choice.wrappedValue == .local, let model {
                    if downloading {
                        Button("Cancel") { viewModel.cancelDownload(model) }
                    } else if viewModel.isDownloaded(model) {
                        Label("Ready", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else if type == .stt {
                        downloadButton(model, retry: progress != nil).buttonStyle(.borderedProminent)
                    } else {
                        downloadButton(model, retry: progress != nil)
                    }
                } else if choice.wrappedValue == .cloud {
                    Image(systemName: "cloud").foregroundStyle(.secondary).accessibilityHidden(true)
                }
            }
            .frame(width: 106)
        }
        .padding(.horizontal, 16).padding(.vertical, 13)
    }

    private func downloadButton(_ model: ModelDefinition, retry: Bool) -> some View {
        let action = retry ? "Retry" : "Download"
        return Button {
            viewModel.downloadModel(model)
        } label: {
            Label(action, systemImage: "arrow.down.circle")
        }
        .accessibilityLabel("\(action) \(model.name)")
        .help("Download \(model.name)")
    }
}

#Preview {
    OnboardingView(onComplete: {})
}
