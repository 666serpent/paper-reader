import Foundation
import KokoroPipeline

/// Validates CoreML model presence for KokoroCoreML.
enum ModelManager {
    /// Suggested model directory for an application.
    static func defaultDirectory(
        for bundleIdentifier: String = Bundle.main.bundleIdentifier ?? "kokoro-coreml"
    ) -> URL {
        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first!
        return
            appSupport
            .appendingPathComponent(bundleIdentifier)
            .appendingPathComponent("models")
            .appendingPathComponent("kokoro")
    }

    /// Check whether models exist to run inference.
    ///
    /// Requires every part of ``KokoroPipeline`` and a `voices/` directory.
    static func modelsAvailable(at directory: URL) -> Bool {
        let fm = FileManager.default
        let hasModels = KokoroPipeline.modelNames.allSatisfy {
            fm.fileExists(atPath: directory.appendingPathComponent("\($0).mlmodelc").path)
        }
        let hasVoices = fm.fileExists(
            atPath: directory.appendingPathComponent("voices").path)
        return hasModels && hasVoices
    }
}
