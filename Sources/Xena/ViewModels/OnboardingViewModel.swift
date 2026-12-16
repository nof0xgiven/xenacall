import Foundation
import Observation
import AVFoundation
import AppKit
import EventKit

@MainActor
@Observable
final class OnboardingViewModel {
    enum OnboardingStep: Int, CaseIterable {
        case welcome = 0
        case permissions = 1
        case language = 2
        case calendar = 3
        case modelSetup = 4
        case done = 5
    }

    enum ProviderChoice: String {
        case local
        case cloud
    }

    var currentStep: OnboardingStep = .welcome
    var microphonePermissionStatus: AVAuthorizationStatus = .notDetermined
    var isCheckingPermissions: Bool = false
    var languagePreference: AppLanguage = .auto
    var isConnectingCalendar: Bool = false
    private(set) var calendarStatus: EKAuthorizationStatus = .notDetermined
    var eventKitGranted: Bool { calendarStatus == .fullAccess }

    // Per-capability provider choices
    var sttChoice: ProviderChoice = .local
    var textGenChoice: ProviderChoice = .local
    var visionChoice: ProviderChoice = .local
    var embeddingChoice: ProviderChoice = .local

    private let modelManagerViewModel: ModelManagerViewModel

    init(modelManagerViewModel: ModelManagerViewModel) {
        self.modelManagerViewModel = modelManagerViewModel
        checkPermissions()
    }

    func selectedModel(for type: ModelType) -> ModelDefinition? {
        let candidates = modelManagerViewModel.models.filter { $0.type == type }
        return candidates.first { modelManagerViewModel.isSelectedModel($0) } ?? candidates.first
    }

    func modelChoices(for type: ModelType) -> [ModelDefinition] {
        modelManagerViewModel.models.filter { model in
            guard model.type == type else { return false }
            if modelManagerViewModel.isSelectedModel(model) { return true }
            return model.source == .curated || model.source == .audioRegistry
        }
    }

    func selectModel(_ model: ModelDefinition) {
        modelManagerViewModel.selectModel(model)
    }

    var usesCloud: Bool {
        [sttChoice, textGenChoice, visionChoice, embeddingChoice].contains(.cloud)
    }

    func isDownloaded(_ model: ModelDefinition) -> Bool {
        !isDownloading(model) && modelManagerViewModel.isDownloaded(model)
    }

    func isDownloading(_ model: ModelDefinition) -> Bool {
        modelManagerViewModel.isDownloading(model)
    }

    func downloadProgress(for model: ModelDefinition) -> DownloadProgress? {
        modelManagerViewModel.downloadProgress[model.id]
    }

    func downloadModel(_ model: ModelDefinition) {
        modelManagerViewModel.downloadModel(model)
    }

    func cancelDownload(_ model: ModelDefinition) {
        modelManagerViewModel.cancelDownload(model)
    }

    func checkPermissions() {
        microphonePermissionStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        calendarStatus = EKEventStore.authorizationStatus(for: .event)
    }

    func requestMicrophonePermission() async {
        isCheckingPermissions = true
        _ = await MicrophoneCaptureService.requestAccessIfNeeded()
        checkPermissions()
        isCheckingPermissions = false
    }

    func openSystemPreferences() {
        let pane = currentStep == .calendar ? "Privacy_Calendars" : "Privacy_Microphone"
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }

    func nextStep() {
        if currentStep.rawValue < OnboardingStep.allCases.count - 1 {
            currentStep = OnboardingStep(rawValue: currentStep.rawValue + 1) ?? .welcome
        }
    }

    func previousStep() {
        if currentStep.rawValue > 0 {
            currentStep = OnboardingStep(rawValue: currentStep.rawValue - 1) ?? .welcome
        }
    }

    func updateLanguagePreference(_ language: AppLanguage) {
        languagePreference = language
        UserDefaults.standard.set(language.rawValue, forKey: "languagePreference")
    }

    func canProceed(from step: OnboardingStep) -> Bool {
        switch step {
        case .welcome:
            return true
        case .permissions:
            return microphonePermissionStatus == .authorized
        case .language:
            return true
        case .calendar:
            return true
        case .modelSetup:
            if sttChoice == .cloud { return true }
            guard let model = selectedModel(for: .stt) else { return false }
            return isDownloaded(model)
        case .done:
            return true
        }
    }

    func completeOnboarding() {
        // Persist provider choices to UserDefaults (matching ProviderRegistry keys)
        let defaults = UserDefaults.standard

        defaults.set(sttChoice.rawValue, forKey: "selectedSTTProvider")
        defaults.set(textGenChoice.rawValue, forKey: "selectedTextGenProvider")
        defaults.set(visionChoice.rawValue, forKey: "selectedVisionProvider")
        defaults.set(embeddingChoice.rawValue, forKey: "selectedEmbeddingProvider")
        defaults.set(true, forKey: "hasCompletedOnboarding")
    }

    static func hasCompletedOnboarding() -> Bool {
        UserDefaults.standard.bool(forKey: "hasCompletedOnboarding")
    }

    static func resetOnboarding() {
        UserDefaults.standard.set(false, forKey: "hasCompletedOnboarding")
    }

    func requestEventKitAccess() async {
        guard !isConnectingCalendar else { return }
        calendarError = nil
        isConnectingCalendar = true
        defer { isConnectingCalendar = false }
        do {
            _ = try await EKEventStore().requestFullAccessToEvents()
            checkPermissions()
        } catch {
            calendarError = error.localizedDescription
        }
    }

    private(set) var calendarError: String?
}
