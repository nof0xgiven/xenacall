import XCTest
@testable import Xena

final class ModelRegistryTests: XCTestCase {
    var tempDirectory: URL!
    var storageManager: StorageManager!
    var modelRegistry: ModelRegistry!

    override func setUp() async throws {
        try await super.setUp()

        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)

        storageManager = StorageManager(baseDirectory: tempDirectory)
        modelRegistry = ModelRegistry(storageManager: storageManager)
    }

    override func tearDown() async throws {
        if let tempDirectory = tempDirectory {
            try? FileManager.default.removeItem(at: tempDirectory)
        }

        try await super.tearDown()
    }

    func testIsDownloadedReturnsFalseForModelsNotOnDisk() throws {
        let models = modelRegistry.availableModels()

        for model in models {
            XCTAssertFalse(
                modelRegistry.isDownloaded(model),
                "Model \(model.name) should not be marked as downloaded when not on disk"
            )
        }
    }

    func testDownloadPathReturnsCorrectPathUnderModelsDirectory() throws {
        let models = modelRegistry.availableModels()
        let modelsDirectory = storageManager.modelsDirectory

        for model in models {
            let downloadPath = modelRegistry.downloadPath(for: model)

            XCTAssertTrue(
                downloadPath.path.hasPrefix(modelsDirectory.path),
                "Download path for \(model.name) should be under models directory"
            )

            XCTAssertTrue(
                downloadPath.path.contains(model.id),
                "Download path for \(model.name) should contain model ID"
            )
        }
    }

    func testConfigWithoutWeightsIsNotAnInstalledModel() throws {
        let models = modelRegistry.availableModels()
        guard let firstModel = models.first else {
            XCTFail("No models available")
            return
        }

        let downloadPath = modelRegistry.downloadPath(for: firstModel)
        try FileManager.default.createDirectory(at: downloadPath, withIntermediateDirectories: true)

        let configFile = downloadPath.appendingPathComponent("config.json")
        try "{}".write(to: configFile, atomically: true, encoding: .utf8)

        XCTAssertFalse(
            modelRegistry.isDownloaded(firstModel),
            "Configuration alone cannot run inference"
        )
    }

    func testIsDownloadedReturnsFalseWhenModelDirectoryExistsButIsEmpty() throws {
        let models = modelRegistry.availableModels()
        guard let firstModel = models.first else {
            XCTFail("No models available")
            return
        }

        let downloadPath = modelRegistry.downloadPath(for: firstModel)
        try FileManager.default.createDirectory(at: downloadPath, withIntermediateDirectories: true)

        XCTAssertFalse(
            modelRegistry.isDownloaded(firstModel),
            "Model should not be marked as downloaded when directory is empty"
        )
    }

    @MainActor
    func testSetupOffersLocalModelsAndPersistsIndependentSelections() throws {
        let defaults = UserDefaults.standard
        let keys = [ModelType.stt.selectionKey, ModelType.textGen.selectionKey]
        let originals = keys.map { defaults.string(forKey: $0) }
        defer { for (key, value) in zip(keys, originals) { defaults.set(value, forKey: key) } }
        let setup = OnboardingViewModel(modelManagerViewModel: ModelManagerViewModel(registry: modelRegistry))
        let speech = try XCTUnwrap(setup.modelChoices(for: .stt).first { $0.huggingFaceID == "mlx-community/parakeet-tdt-0.6b-v3" })
        let suggestions = try XCTUnwrap(setup.modelChoices(for: .textGen).first { $0.huggingFaceID == "mlx-community/Qwen4-35B-A3B-4bit-text" })
        XCTAssertEqual(speech.source, .audioRegistry)
        XCTAssertEqual(MLXSTTModelType.from(modelId: speech.id), .parakeet)
        setup.selectModel(speech)
        setup.selectModel(suggestions)
        let reopened = OnboardingViewModel(modelManagerViewModel: ModelManagerViewModel(registry: modelRegistry))
        XCTAssertEqual(reopened.selectedModel(for: .stt)?.id, speech.id)
        XCTAssertEqual(reopened.selectedModel(for: .textGen)?.id, suggestions.id)
        XCTAssertFalse(reopened.canProceed(from: .modelSetup))
    }
}
