import Foundation
import HuggingFace

public final class HuggingFaceDownloader: ModelDownloaderProtocol {
    private static let modelFiles = ["*.safetensors", "*.json", "*.jinja", "*.txt", "*.model", "*.vocab", "*.tiktoken", "*.npz"]

    public init() {}

    public func download(model: ModelDefinition, to destination: URL) -> AsyncStream<DownloadProgress> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let task = Task {
                defer { continuation.finish() }
                let staging = destination.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString)")
                let files = FileManager.default
                defer { try? files.removeItem(at: staging) }
                do {
                    guard let repo = Repo.ID(rawValue: model.huggingFaceID) else {
                        throw ModelDownloadError.invalidDestination
                    }
                    let client = HubClient(cache: nil)
                    try files.createDirectory(at: staging, withIntermediateDirectories: true)
                    _ = try await client.downloadSnapshot(of: repo, to: staging, matching: Self.modelFiles) { progress in
                        let total = progress.totalUnitCount
                        let bytes = Int64(Double(total) * progress.fractionCompleted)
                        continuation.yield(DownloadProgress(model: model, bytesDownloaded: bytes,
                                                            totalBytes: total, status: .downloading))
                    }
                    try Task.checkCancellation()
                    let contents = try files.contentsOfDirectory(at: staging, includingPropertiesForKeys: nil)
                    guard contents.contains(where: { $0.pathExtension == "safetensors" }) else {
                        throw ModelDownloadError.missingWeights
                    }
                    if files.fileExists(atPath: destination.path) {
                        _ = try files.replaceItemAt(destination, withItemAt: staging)
                    } else {
                        try files.moveItem(at: staging, to: destination)
                    }
                    let bytes = Int64((model.approximateSizeGB ?? 0) * 1_000_000_000)
                    continuation.yield(DownloadProgress(model: model, bytesDownloaded: bytes, totalBytes: bytes, status: .completed))
                } catch {
                    continuation.yield(DownloadProgress(model: model, bytesDownloaded: 0, totalBytes: 0,
                                                       status: Task.isCancelled ? .cancelled : .failed(error)))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
