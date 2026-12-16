import SwiftUI
import os.log

private let logger = Logger(subsystem: "ai.xena.app", category: "MeetingContainer")

@MainActor
struct MeetingContainerView: View {
    @State private var viewModel: MeetingViewModel?
    @State private var ttsPlaybackService: TTSPlaybackService?
    @State private var initError: String?
    let plan: MeetingPlan
    let event: UnifiedCalendarEvent?
    var startOnOpen = false
    var title: String?
    let onDismiss: () -> Void

    var body: some View {
        Group {
            if let errorMessage = initError {
                modelsRequiredView(message: errorMessage)
            } else if let viewModel = viewModel {
                MeetingView(viewModel: viewModel, ttsPlaybackService: ttsPlaybackService, close: onDismiss)
                    .onDisappear { Task { await viewModel.close() } }
            } else {
                VStack(spacing: 16) {
                    SwiftUI.ProgressView()
                        .controlSize(.large)
                    Text("Preparing meeting...")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 780, idealWidth: 880, minHeight: 500, idealHeight: 560)
        .interactiveDismissDisabled(initError == nil && (viewModel?.canDismiss != true))
        .task {
            await initializeViewModel()
        }
    }

    private func modelsRequiredView(message: String) -> some View {
        VStack(spacing: 20) {
            Image(systemName: "cpu")
                .font(.system(size: 64))
                .foregroundStyle(.secondary)

            Text("Models Required")
                .font(.title2)
                .fontWeight(.semibold)

            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)

            Text("Go to Models tab to download the required models.")
                .font(.caption)
                .foregroundStyle(.tertiary)

            Button("Close") {
                onDismiss()
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func initializeViewModel() async {
        guard viewModel == nil, initError == nil else { return }

        do {
            logger.info("Starting meeting initialization...")

            let storageManager = StorageManager()

            let database = try XenaDatabase(storageManager: storageManager)

            let meetingRepo = MeetingRepository(database: database)
            let chatRepo = ChatMessageRepository(database: database)
            let documentRepo = DocumentRepository(database: database)

            // Create engines
            let transcriptionEngine = TranscriptionEngine()
            let textGenerationEngine = TextGenerationEngine()
            let embeddingEngine = EmbeddingEngine()

            // Create MLX STT engine
            let mlxSTTEngine = MLXSTTEngine()

            // Create TTS engine
            let ttsEngine = TTSEngine()


            // Create OCR engine for mode controller
            let ocrEngine = OCREngine()

            // Create provider registry with all engines
            let providerRegistry = ProviderRegistry(
                transcriptionEngine: transcriptionEngine,
                textGenerationEngine: textGenerationEngine,
                embeddingEngine: embeddingEngine,
                ocrEngine: ocrEngine,
                ttsEngine: ttsEngine
            )

            // Create mode controller (must be created before pipeline to resolve engine)
            let modeController = ModeController(
                transcriptionEngine: transcriptionEngine,
                textGenerationEngine: textGenerationEngine,
                embeddingEngine: embeddingEngine,
                ocrEngine: ocrEngine,
                providerRegistry: providerRegistry,
                mlxSTTEngine: mlxSTTEngine,
                ttsEngine: ttsEngine
            )

            // Create audio components (don't start yet - MeetingSessionController will start them)
            let micCapture = MicrophoneCaptureService()

            let systemCapture = MeetingPreferences.systemAudio ? SystemAudioCaptureService() : nil

            // Create transcription pipeline with resolved STT engine
            let transcriptionPipeline = try await modeController.createTranscriptionPipeline(preload: false)

            let vectorSearchService = VectorSearchService(database: database)
            let embeddings: any EmbeddingProviding = providerRegistry.isCloudProvider(for: .embedding)
                ? CloudEmbeddings(provider: providerRegistry.activeEmbeddingProvider()) : embeddingEngine
            let embeddingPipeline = EmbeddingPipeline(
                embeddingEngine: embeddings,
                vectorSearchService: vectorSearchService,
                meetingRepository: meetingRepo,
                documentRepository: documentRepo
            )

            let suggestionEngine = SuggestionEngine(
                textGenProvider: providerRegistry.activeTextGenProvider(),
                vectorSearchService: vectorSearchService,
                embeddingEngine: embeddings,
                meetingRepository: meetingRepo,
                documentRepository: documentRepo,
                chatMessageRepository: chatRepo,
                autoTriggerInterval: MeetingPreferences.interval()
            )

            // Create session controller
            let sessionController = MeetingSessionController(
                modeController: modeController,
                transcriptionPipeline: transcriptionPipeline,
                meetingRepository: meetingRepo,
                embeddingPipeline: embeddingPipeline,
                microphoneCapture: micCapture,
                systemAudioCapture: systemCapture
            )

            // Create TTS playback service
            self.ttsPlaybackService = TTSPlaybackService(ttsEngine: ttsEngine)

            viewModel = MeetingViewModel(
                sessionController: sessionController,
                suggestionEngine: suggestionEngine,
                chatMessageRepository: chatRepo,
                plan: plan,
                event: event
            )
            if let title, !title.isEmpty { viewModel?.title = title }
            if startOnOpen && !Task.isCancelled { await viewModel?.startMeeting() }
            logger.info("Meeting initialization complete!")
        } catch {
            logger.error("Meeting initialization failed: \(error.localizedDescription, privacy: .public)")
            initError = "Failed to initialize meeting: \(error.localizedDescription)"
        }
    }
}
